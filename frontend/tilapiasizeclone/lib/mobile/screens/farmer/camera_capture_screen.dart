import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ultralytics_yolo/ultralytics_yolo.dart';

import '../../../theme/mobile_colors.dart';

/// Live rear-camera capture. If the exported model is present, YOLO runs on
/// the live preview; otherwise the camera and torch still work for capture.
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key});

  static const modelPath = 'assets/models/tilapia_detector.tflite';

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen>
    with WidgetsBindingObserver {
  final YOLOViewController _yoloController = YOLOViewController();
  CameraController? _cameraController;
  Uint8List? _capturedBytes;
  String? _modelError;
  String? _cameraError;
  String? _detectionMessage;
  bool _modelAssetAvailable = false;
  bool _modelLoaded = false;
  bool _cameraLoading = true;
  bool _capturing = false;
  bool _torchEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_prepareCamera());
  }

  Future<void> _prepareCamera() async {
    try {
      await rootBundle.load(CameraCaptureScreen.modelPath);
      _modelAssetAvailable = true;
    } catch (_) {
      _modelAssetAvailable = false;
    }
    if (!_modelAssetAvailable) await _initializeRearCamera();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_modelAssetAvailable && _modelError == null) {
      return; // YOLOView manages its own camera.
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final controller = _cameraController;
      _cameraController = null;
      if (controller != null) unawaited(controller.dispose());
    } else if (state == AppLifecycleState.resumed && _capturedBytes == null) {
      unawaited(_initializeRearCamera());
    }
  }

  Future<void> _initializeRearCamera() async {
    if (!mounted) return;
    setState(() {
      _cameraLoading = true;
      _cameraError = null;
    });
    try {
      final cameras = await availableCameras();
      final rearCamera = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      if (rearCamera.isEmpty) {
        throw CameraException('NoRearCamera', 'No rear camera was found.');
      }

      final previous = _cameraController;
      _cameraController = null;
      if (previous != null) await previous.dispose();

      final controller = CameraController(
        rearCamera.first,
        ResolutionPreset.high,
        enableAudio: false,
      );
      _cameraController = controller;
      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _cameraLoading = false;
        _torchEnabled = false;
      });
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraLoading = false;
        _cameraError = switch (error.code) {
          'CameraAccessDenied' => 'Camera access is off. Allow camera access in your device settings, then try again.',
          'CameraAccessDeniedWithoutPrompt' => 'Camera access is blocked. Allow it in your device settings, then try again.',
          'CameraAccessRestricted' =>
            'Camera access is restricted on this device.',
          'NoRearCamera' => 'This device does not have a rear camera.',
          _ => 'Could not start the rear camera. Please try again.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cameraLoading = false;
        _cameraError = 'Could not start the rear camera. Please try again.';
      });
    }
  }

  Future<void> _toggleTorch() async {
    if (_modelAssetAvailable && _modelError == null) {
      await _yoloController.toggleTorch();
      if (!mounted) return;
      setState(() => _torchEnabled = _yoloController.isTorchEnabled);
      return;
    }

    final camera = _cameraController;
    if (camera == null || !camera.value.isInitialized) return;
    final enable = !_torchEnabled;
    try {
      await camera.setFlashMode(enable ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchEnabled = enable);
    } on CameraException catch (error) {
      if (!mounted) return;
      _showMessage(
        error.code.contains('NotSupported')
            ? 'This rear camera does not support flash.'
            : 'Could not change the flash. Try again.',
      );
    } catch (_) {
      if (mounted) _showMessage('Could not change the flash. Try again.');
    }
  }

  void _onResults(List<YOLOResult> results) {
    if (!mounted) return;
    final tilapia = results
        .where((result) => result.className.toLowerCase() == 'tilapia')
        .toList(growable: false);
    final message = tilapia.isEmpty
        ? 'No tilapia detected'
        : '${tilapia.length} tilapia detected · ${(tilapia.first.confidence * 100).round()}% confidence';
    if (message != _detectionMessage) {
      setState(() => _detectionMessage = message);
    }
  }

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      Uint8List? bytes;
      if (_modelAssetAvailable && _modelError == null) {
        bytes = await _yoloController.capturePhoto(withOverlays: true);
      } else {
        final camera = _cameraController;
        if (camera == null || !camera.value.isInitialized) return;
        final photo = await camera.takePicture();
        bytes = await photo.readAsBytes();
      }
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _showMessage('Could not capture the camera frame. Try again.');
        return;
      }
      setState(() => _capturedBytes = bytes);
    } catch (_) {
      if (mounted) {
        _showMessage('Could not capture the camera frame. Try again.');
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final camera = _cameraController;
    if (camera != null) unawaited(camera.dispose());
    _yoloController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captured = _capturedBytes;
    final yoloOwnsCamera = _modelAssetAvailable && _modelError == null;
    return Scaffold(
      backgroundColor: MobileColors.background,
      appBar: AppBar(
        backgroundColor: MobileColors.background,
        foregroundColor: Colors.white,
        title: const Text('Live Tilapia Detection'),
        actions: [
          if (captured == null)
            IconButton(
              tooltip: _torchEnabled ? 'Turn flash off' : 'Turn flash on',
              onPressed: _cameraLoading ? null : _toggleTorch,
              icon: Icon(
                _torchEnabled ? Icons.flash_on : Icons.flash_off,
                color: _torchEnabled ? MobileColors.accent : Colors.white,
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: ColoredBox(
                    color: const Color(0xFF020A20),
                    child: SizedBox.expand(
                      child: captured == null
                          ? yoloOwnsCamera
                                ? _liveDetectorView()
                                : _plainCameraView()
                          : Image.memory(captured, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: captured == null ? _liveControls() : _reviewControls(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _plainCameraView() {
    final camera = _cameraController;
    if (_cameraLoading) {
      return const Center(
        child: CircularProgressIndicator(color: MobileColors.accent),
      );
    }
    if (_cameraError != null || camera == null || !camera.value.isInitialized) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_outlined,
                color: MobileColors.muted,
                size: 46,
              ),
              const SizedBox(height: 14),
              Text(
                _cameraError ?? 'Camera is unavailable.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: MobileColors.muted, height: 1.5),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _cameraLoading
                    ? null
                    : () => unawaited(_initializeRearCamera()),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(camera),
        const Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Text(
            'Camera is ready. Add the exported model to enable live Tilapia detection.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              shadows: [Shadow(blurRadius: 8, color: Colors.black)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _liveDetectorView() => Stack(
    fit: StackFit.expand,
    children: [
      YOLOView(
        modelPath: CameraCaptureScreen.modelPath,
        task: YOLOTask.detect,
        controller: _yoloController,
        lensFacing: LensFacing.back,
        confidenceThreshold: .35,
        onResult: _onResults,
        onModelLoad: (_, task) {
          if (mounted) {
            setState(() {
              _modelLoaded = task == YOLOTask.detect;
              _modelError = null;
              _cameraLoading = false;
            });
          }
        },
        onModelError: (error, _, _) {
          if (mounted) {
            setState(() {
              _modelLoaded = false;
              _modelError = error.toString();
              _cameraLoading = true;
            });
            unawaited(_initializeRearCamera());
          }
        },
      ),
      if (_modelLoaded)
        Positioned(
          top: 14,
          left: 14,
          right: 14,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xD9020A20),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(
                _detectionMessage ?? 'Looking for tilapia…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _liveControls() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        _modelLoaded
            ? 'Keep the whole fish visible and centered.'
            : _cameraError != null
            ? _cameraError!
            : _modelAssetAvailable
            ? 'Loading the local Tilapia detector…'
            : 'Rear camera ready · flash available above · detector needs the exported model',
        textAlign: TextAlign.center,
        style: const TextStyle(color: MobileColors.muted),
      ),
      const SizedBox(height: 16),
      Semantics(
        button: true,
        label: 'Capture tilapia photo',
        child: InkWell(
          onTap: _cameraLoading || _capturing ? null : _capture,
          customBorder: const CircleBorder(),
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _cameraLoading ? MobileColors.card : MobileColors.accent,
              border: Border.all(color: Colors.white, width: 5),
            ),
            child: _capturing
                ? const Padding(
                    padding: EdgeInsets.all(22),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(
                    Icons.camera_alt,
                    color: MobileColors.background,
                    size: 30,
                  ),
          ),
        ),
      ),
    ],
  );

  Widget _reviewControls() => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => setState(() => _capturedBytes = null),
          icon: const Icon(Icons.refresh),
          label: const Text('Retake'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: MobileColors.accent),
            minimumSize: const Size.fromHeight(52),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(_capturedBytes),
          icon: const Icon(Icons.check),
          label: const Text('Use photo'),
          style: FilledButton.styleFrom(
            backgroundColor: MobileColors.accent,
            foregroundColor: MobileColors.background,
            minimumSize: const Size.fromHeight(52),
          ),
        ),
      ),
    ],
  );
}
