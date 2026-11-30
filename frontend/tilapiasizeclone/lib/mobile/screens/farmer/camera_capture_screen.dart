import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ultralytics_yolo/ultralytics_yolo.dart';

import '../../../theme/mobile_colors.dart';
import '../../../services/api_service.dart';
import '../../../shared/widgets/batch_name_dialog.dart';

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
  YOLOResult? _trackedFish;
  bool _confirmedTrack = false;
  Map<String, dynamic>? _measuredResult;
  String? _liveFeedback;
  Timer? _previewTimer;
  DateTime? _retryAfter;
  bool _modelAssetAvailable = false;
  bool _modelLoaded = false;
  bool _cameraLoading = true;
  bool _capturing = false;
  bool _torchEnabled = false;

  bool _liveMode = false;
  bool _choosingBatch = false;
  bool _running = false;
  bool _savingFrame = false;
  bool _armed = true;
  DateTime? _emptySince;
  Rect? _previousBox;
  DateTime? _lastSeen;
  DateTime? _firstSeen;
  int _hits = 0;

  void _resetCandidate() {
    _previousBox = null;
    _lastSeen = null;
    _firstSeen = null;
    _hits = 0;
  }
  int _session = 0;
  int _seconds = 0;
  int _saved = 0;
  Timer? _timer;
  Map<String, dynamic>? _batch;

  void _stopLive() {
    _timer?.cancel();
    _session++;
    _resetCandidate();
    _previewTimer?.cancel();
    _trackedFish = null;
    _confirmedTrack = false;
    _measuredResult = null;
    _liveFeedback = null;
    _retryAfter = null;
    _running = false;
    _seconds = 0;
    _emptySince = null;
  }

  Future<void> _chooseBatch() async {
    setState(() => _choosingBatch = true);
    try {
      final batches = await ApiService.listBatches();
      if (!mounted) return;
      final active = batches.where((batch) => batch['status'] != 'completed').toList();
      final chosen = active.isEmpty ? <String, dynamic>{} : await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialog) => SimpleDialog(
          backgroundColor: MobileColors.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Colors.white24),
          ),
          title: const Text('Choose a live batch', style: TextStyle(color: Colors.white)),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: [
            for (final batch in active)
              ListTile(
                textColor: Colors.white,
                iconColor: MobileColors.accent,
                leading: const Icon(Icons.folder_outlined),
                title: Text(batch['name'] as String),
                trailing: _batch?['id'] == batch['id'] ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(dialog, batch),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: MobileColors.accent, foregroundColor: MobileColors.background),
              onPressed: () => Navigator.pop(dialog, <String, dynamic>{}),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Create a new batch'),
            ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      var batch = chosen;
      if (chosen.isEmpty) {
        final value = await askForBatchName(context);
        if (value == null || !mounted) return;
        batch = await ApiService.createBatch(name: value);
      }
      if (mounted) setState(() { _batch = batch; _saved = 0; });
    } catch (error) {
      if (mounted) _showMessage(error is ApiException ? error.message : 'Could not open the batch. Check your connection.');
    } finally {
      if (mounted) setState(() => _choosingBatch = false);
    }
  }

  void _startLive() {
    if (_batch == null || !_modelLoaded || _savingFrame || _seconds > 0 || _running) return;
    setState(() { _seconds = 3; _saved = 0; _armed = true; _emptySince = null; });
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _seconds--;
        if (_seconds == 0) {
          timer.cancel();
          _running = true;
        }
      });
    });
  }

  Future<void> _saveFrame() async {
    final session = _session;
    final id = _batch!['id'] as int;
    setState(() { _savingFrame = true; _armed = false; });
    try {
      final bytes = await _yoloController.capturePhoto(withOverlays: false);
      if (!mounted || session != _session || !_running || ModalRoute.of(context)?.isCurrent != true) return;
      if (bytes == null || bytes.isEmpty) throw StateError('Empty frame');
      final result = await ApiService.analyzeBatchImage(batchId: id, imageBytes: bytes, live: true);
      if (!mounted || session != _session || !_running) return;
      if (result['saved'] == true) {
        setState(() {
          _saved++;
          _confirmedTrack = _trackedFish != null && (result['detections'] as List).length == 1;
          _measuredResult = result;
          _liveFeedback = 'Measured and saved. Clear the view for the next fish.';
        });
        _previewTimer?.cancel();
        _previewTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => _measuredResult = null);
        });
      } else {
        setState(() {
          _liveFeedback = 'Could not confirm the outline. Keep the whole fish in view.';
          _resetCandidate();
          _armed = true;
          _retryAfter = DateTime.now().add(const Duration(seconds: 3));
        });
      }
    } catch (error) {
      if (mounted && session == _session) {
        setState(_stopLive);
        _showMessage(error is ApiException ? error.message : 'Live session stopped. Check the batch before restarting.');
      }
    } finally {
      if (mounted) setState(() => _savingFrame = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_yoloController.setShowOverlays(false));
    unawaited(_prepareCamera());
  }

  Future<void> _prepareCamera() async {
    try {
      await rootBundle.load(CameraCaptureScreen.modelPath);
      _modelAssetAvailable = true;
    } catch (_) {
      _modelAssetAvailable = false;
    }
    if (!mounted) return;
    if (!_modelAssetAvailable) await _initializeRearCamera();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (_seconds > 0 || _running)) setState(_stopLive);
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
    if (!mounted || !_running || ModalRoute.of(context)?.isCurrent != true) return;
    // The bundled detector's metadata maps class 0 to Tilapia.
    final tilapia = results.where((result) =>
        result.classIndex == 0 && result.confidence >= .60 &&
        !result.normalizedBox.isEmpty && !result.boundingBox.isEmpty).toList();
    final previousTrack = _trackedFish;
    if (previousTrack != null) {
      YOLOResult? match;
      var bestOverlap = .5;
      for (final fish in tilapia) {
        final previous = previousTrack.normalizedBox;
        final current = fish.normalizedBox;
        final overlap = previous.intersect(current);
        if (overlap.isEmpty) continue;
        final area = overlap.width * overlap.height;
        final score = area / (previous.width * previous.height + current.width * current.height - area);
        if (score >= bestOverlap) {
          bestOverlap = score;
          match = fish;
        }
      }
      if (_confirmedTrack) {
        setState(() {
          _trackedFish = match;
          _confirmedTrack = match != null;
        });
      } else {
        _trackedFish = match;
      }
    }
    if (_running && !_savingFrame) {
      if (tilapia.isEmpty) {
        final now = DateTime.now();
        _resetCandidate();
        _emptySince ??= now;
        if (now.difference(_emptySince!) >= const Duration(seconds: 1)) _armed = true;
      } else {
        _emptySince = null;
        if (_armed && !(_retryAfter?.isAfter(DateTime.now()) ?? false)) {
          final best = tilapia.reduce((a, b) => a.confidence >= b.confidence ? a : b);
          final box = best.normalizedBox;
          final now = DateTime.now();
          final previous = _previousBox;
          final intersection = previous?.intersect(box);
          final area = intersection == null || intersection.isEmpty ? 0.0 : intersection.width * intersection.height;
          final union = box.width * box.height + (previous?.width ?? 0) * (previous?.height ?? 0) - area;
          if (_lastSeen == null || now.difference(_lastSeen!) > const Duration(milliseconds: 750) ||
              union <= 0 || area / union < .5) {
            _hits = 0;
            _firstSeen = now;
          }
          _previousBox = box;
          _lastSeen = now;
          _hits++;
          if (_hits >= 4 && now.difference(_firstSeen!) >= const Duration(seconds: 1)) {
            _trackedFish = tilapia.length == 1 ? best : null;
            _confirmedTrack = false;
            unawaited(_saveFrame());
          }
        }
      }
    }

  }

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      Uint8List? bytes;
      if (_modelAssetAvailable && _modelError == null) {
        bytes = await _yoloController.capturePhoto(withOverlays: false);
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
    _stopLive();
    WidgetsBinding.instance.removeObserver(this);
    final camera = _cameraController;
    if (camera != null) unawaited(camera.dispose());
    _previewTimer?.cancel();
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
        title: const Text('Tilapia camera'),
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
            if (captured == null) SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Capture')),
                ButtonSegment(value: true, label: Text('Live detection')),
              ],
              selected: {_liveMode},
              onSelectionChanged: _running || _seconds > 0 || _capturing || _savingFrame || _choosingBatch ? null : (m) => setState(() => _liveMode = m.single),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('Place the camera 30 cm above the fish and keep the whole fish in view.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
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
              child: captured != null ? _reviewControls() : _liveMode ? _sessionControls() : _liveControls(),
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
              _stopLive();
              _modelLoaded = false;
              _modelError = error.toString();
              _cameraLoading = true;
            });
            unawaited(_initializeRearCamera());
          }
        },
      ),
      if (_running && _confirmedTrack && _trackedFish != null)
        IgnorePointer(child: LayoutBuilder(builder: (_, bounds) {
          final fish = _trackedFish!;
          final rect = fish.boundingBox;
          final frame = Size(rect.width / fish.normalizedBox.width,
              rect.height / fish.normalizedBox.height);
          final fitted = applyBoxFit(BoxFit.cover, frame, bounds.biggest);
          final crop = Alignment.center.inscribe(fitted.source, Offset.zero & frame);
          final scale = bounds.maxWidth / crop.width;
          return Stack(children: [
            Positioned.fromRect(
              rect: Rect.fromPoints((rect.topLeft - crop.topLeft) * scale,
                  (rect.bottomRight - crop.topLeft) * scale),
              child: DecoratedBox(decoration: BoxDecoration(
                border: Border.all(color: MobileColors.accent, width: 3))),
            ),
          ]);
        })),
      if (_modelLoaded && _running)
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
                _measuredResult != null ? 'Last measured · Length × width\n${(_measuredResult!['detections'] as List).map((fish) => "${fish['length_cm']} × ${fish['width_cm']} cm").join(' · ')}' :
                _savingFrame ? 'Checking fish outline…' : 'Live · Looking for tilapia…',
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

  Widget _sessionControls() {
    final busy = _running || _seconds > 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      TextButton.icon(
        onPressed: busy || _choosingBatch || _savingFrame ? null : _chooseBatch,
        icon: const Icon(Icons.folder_outlined),
        label: Text(_batch?['name'] as String? ?? 'Select or create a batch'),
      ),
      Text(
        _seconds > 0 ? 'Starting in $_seconds…' :
        _savingFrame ? 'Measuring the fish outline…' :
        !_modelLoaded ? 'Waiting for the live detector' :
        _running ? '$_saved saved · ${_liveFeedback ?? 'Hold the camera steady.'}' :
        '$_saved saved · Detected photos are saved during the live session.',
        textAlign: TextAlign.center, style: const TextStyle(color: MobileColors.muted),
      ),
      FilledButton.icon(
        onPressed: busy ? () => setState(_stopLive) :
          _batch == null || !_modelLoaded || _savingFrame || _choosingBatch ? null : _startLive,
        icon: Icon(busy ? Icons.stop : Icons.play_arrow),
        label: Text(_seconds > 0 ? 'Cancel countdown' : _running ? 'Stop live detection' : 'Start live detection'),
      ),
    ]);
  }

  Widget _liveControls() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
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
