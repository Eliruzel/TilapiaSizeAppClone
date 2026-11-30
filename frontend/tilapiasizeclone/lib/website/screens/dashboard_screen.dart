import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../shared/widgets/batch_name_dialog.dart';
import '../../theme/web_colors.dart';
import '../services/image_picker.dart';
import '../services/image_selection.dart';

class WebDashboardScreen extends StatefulWidget {
  const WebDashboardScreen({super.key, required this.onSeeAll, this.initialImage, this.inspectionOnly = false, this.batchRevision = 0});

  final PickedWebImage? initialImage;
  final bool inspectionOnly;
  final int batchRevision;

  final VoidCallback onSeeAll;

  @override
  State<WebDashboardScreen> createState() => _WebDashboardScreenState();
}
class _WebDashboardScreenState extends State<WebDashboardScreen> {
  final _uploadKey = GlobalKey();
  late final VoidCallback _stopImageDrops;
  PickedWebImage? _image;
  Map<String, dynamic>? _analysis;
  Map<String, dynamic>? _detectionCheck;
  String? _analysisError;
  bool _picking = false;
  bool _analyzing = false;
  bool _saving = false;
  bool _tilapiaVerified = false;
  List<Map<String, dynamic>> _batches = const [];
  List<Map<String, dynamic>> _resultHistory = const [];
  bool get _measurementReady {
    final detections = _analysis?['detections'];
    return !_analyzing && detections is List && detections.isNotEmpty;
  }

  @override
  void dispose() {
    _stopImageDrops();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _stopImageDrops = listenForImageDrops((x, y) {
      if (ModalRoute.of(context)?.isCurrent != true) return false;
      final box = _uploadKey.currentContext?.findRenderObject() as RenderBox?;
      return box != null && box.hasSize &&
          (Offset.zero & box.size).contains(box.globalToLocal(Offset(x, y)));
    }, (selection) {
      if (_picking || _analyzing || _saving) {
        selection.ignore();
        return;
      }
      _selectImage(() => selection);
    });
    _loadBatches();
    if (!widget.inspectionOnly) _loadResultHistory();
    final initial = widget.initialImage;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selectImage(() async => initial);
      });
    }
  }

  @override
  void didUpdateWidget(WebDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final captured = widget.initialImage;
    if (captured != null && captured != oldWidget.initialImage) {
      _selectImage(() async => captured);
    }
    if (widget.batchRevision != oldWidget.batchRevision) _loadBatches();
  }

  Future<void> _loadResultHistory() async {
    try {
      final results = await ApiService.listBatchResults();
      if (mounted) setState(() => _resultHistory = results);
    } catch (_) {
      // Keep the scan panel available even if history cannot load.
    }
  }

  Future<void> _loadBatches() async {
    try {
      final batches = await ApiService.listBatches();
      if (!mounted) return;
      setState(() => _batches = batches);
    } catch (_) {
      // The rest of the dashboard remains usable if batch loading fails.
    }
  }

  Future<void> _chooseImage() => _selectImage(pickWebImage);

  Future<void> _selectImage(Future<PickedWebImage?> Function() select) async {
    setState(() => _picking = true);
    try {
      final picked = await select();
      if (!mounted) return;
      if (picked != null) {
        setState(() {
          _image = picked;
          _tilapiaVerified = false;
          _analysis = null;
          _detectionCheck = null;
          _analysisError = null;
        });
        if (mounted) setState(() => _picking = false);
        await _detectSelectedImage(picked);
      }
    } on FormatException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open the image. Choose a supported file under 10 MB.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _saveMeasuredImage() async {
    final image = _image;
    if (image == null || !_measurementReady || _saving) return;
    final List<Map<String, dynamic>> activeBatches;
    try {
      final batches = await ApiService.listBatches();
      if (!mounted) return;
      activeBatches = batches.where((batch) => batch['status'] != 'completed').toList();
      setState(() => _batches = batches);
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
      return;
    } on ServerUnavailableException {
      if (mounted) _showMessage('Could not reach the database service.');
      return;
    }
    final selected = activeBatches.isEmpty ? -1 : await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        backgroundColor: WebColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.white24),
        ),
        title: Row(children: [
          Icon(Icons.folder_open_rounded, color: context.screenAccent),
          SizedBox(width: 12),
          Expanded(child: Text('Save to batch', style: TextStyle(color: context.screenInk))),
        ]),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.screenAccent.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(Icons.image_outlined, color: context.screenAccent),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(image.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: context.screenInk, fontWeight: FontWeight.w600)),
                    Text('${_detections.length} fish measured', style: TextStyle(color: context.screenMuted)),
                  ])),
                ]),
              ),
              const SizedBox(height: 18),
              Text('Choose a batch to save this inspection.',
                  style: TextStyle(color: context.screenMuted)),
              for (final batch in activeBatches)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ListTile(
                    tileColor: context.screenInk.withValues(alpha: .07),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(Icons.folder_outlined, color: context.screenAccent),
                    trailing: Icon(Icons.chevron_right, color: context.screenMuted),
                    title: Text(batch['name'] as String? ?? 'Untitled batch',
                        style: TextStyle(color: context.screenInk)),
                    onTap: () => Navigator.pop(dialogContext, batch['id'] as int),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(dialogContext, -1),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Create a new batch'),
                style: OutlinedButton.styleFrom(foregroundColor: context.screenAccent,
                    side: BorderSide(color: context.screenAccent)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: TextStyle(color: context.screenMuted)),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;

    var batchId = selected;
    if (selected == -1) {
      final name = await askForBatchName(context);
      if (name == null || !mounted) return;
      try {
        final batch = await ApiService.createBatch(name: name);
        batchId = batch['id'] as int;
        if (mounted) setState(() => _batches = [batch, ..._batches]);
      } on ApiException catch (error) {
        if (mounted) _showMessage(error.message);
        return;
      } on ServerUnavailableException {
        if (mounted) _showMessage('Could not reach the database service.');
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final saved = await ApiService.analyzeBatchImage(
        batchId: batchId,
        imageBytes: image.bytes,
      );
      if (!mounted) return;
      setState(() {
        _analysis = saved;
      });
      await _loadBatches();
      await _loadResultHistory();
      if (mounted) _showMessage('Measurement saved to the selected batch.');
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } on ServerUnavailableException {
      if (mounted) _showMessage('Could not reach the database service.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }



  void _showMessage(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _detectSelectedImage(PickedWebImage image) async {
    if (!mounted) return;
    setState(() {
      _analyzing = true;
      _analysis = null;
      _analysisError = null;
      _tilapiaVerified = false;
    });
    try {
      final result = await ApiService.detectTilapia(image.bytes);
      if (!mounted || _image != image) return;
      setState(() {
        _analysis = result;
        _detectionCheck = result;
        _analyzing = false;
        _tilapiaVerified = _detections.isNotEmpty;
      });
      if (!_tilapiaVerified) {
        setState(() => _analysisError = 'No tilapia detected. Upload a clear photo showing the whole tilapia.');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() {
        _analysisError = error.message;
        _analyzing = false;
      });
    } on ServerUnavailableException {
      if (mounted) setState(() {
        _analysisError = 'Cannot reach the detection service. Make sure the backend is running.';
        _analyzing = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _analysisError = 'Image detection failed. Please try again.';
        _analyzing = false;
      });
    }
  }

  List<Map<String, dynamic>> get _detections {
    final source = _measurementReady ? _analysis : _detectionCheck;
    final values = source?['detections'];
    if (values is! List) return const [];
    return values
        .whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 620;
      return SingleChildScrollView(
        padding: EdgeInsets.only(bottom: compact ? 18 : 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _summary(compact),
            SizedBox(height: widget.inspectionOnly ? 16 : 22),
            if (constraints.maxWidth >= 820)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _sizeInspectionBlock(compact)),
                  const SizedBox(width: 16),
                  Expanded(child: _resultPanel(compact)),
                ],
              )
            else ...[
              _sizeInspectionBlock(compact),
              const SizedBox(height: 14),
              _resultPanel(compact),
            ],
          ],
        ),
      );
    },
  );

  Widget _inspectionHeader(bool compact) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: context.screenAccent.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.center_focus_weak_outlined,
          color: context.screenAccent,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Size Inspection',
              style: TextStyle(
                color: context.screenInk,
                fontSize: compact ? 19 : 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Measure your tilapia’s size with the camera 30 cm above the fish.',
              style: TextStyle(color: context.screenMuted, fontSize: 13),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: context.screenInk.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 7, color: context.screenAccent),
            SizedBox(width: 6),
            Text(
              'Tilapia only',
              style: TextStyle(color: context.screenMuted, fontSize: 11),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _sizeInspectionBlock(bool compact) => Container(
    padding: EdgeInsets.all(compact ? 14 : 18),
    decoration: BoxDecoration(
      color: context.screenInk.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.screenInk.withValues(alpha: .14)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _inspectionHeader(compact),
        const SizedBox(height: 8),
        const SizedBox(height: 16),
        KeyedSubtree(key: _uploadKey, child: _uploadPanel(compact)),
      ],
    ),
  );

  Widget _uploadPanel(bool compact) {
    final image = _image;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (image != null && _analysisError != null && !_tilapiaVerified)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.redAccent.withValues(alpha: .35)),
            ),
            child: Semantics(liveRegion: true, child: Text(_analysisError!, style: TextStyle(color: context.screenInk, fontSize: 13))),
          ),
        if (image == null)
          CustomPaint(
            painter: _DashedBorderPainter(
              color: context.screenInk.withValues(alpha: .32),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _picking ? null : _chooseImage,
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: compact ? 190 : 220,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: context.screenInk.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: _picking
                                ? Padding(
                                    padding: EdgeInsets.all(15),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: context.screenAccent,
                                    ),
                                  )
                                : Icon(
                                    Icons.upload_file_outlined,
                                    color: context.screenAccent,
                                    size: 27,
                                  ),
                          ),
                          const SizedBox(height: 13),
                          Text(
                            _picking
                                ? 'Opening your files…'
                                : 'Choose an image to inspect',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: context.screenInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            widget.inspectionOnly ? 'Tap to choose a tilapia photo' : 'Drag a tilapia photo here or click to browse',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: context.screenMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              color: Colors.black.withValues(alpha: .16),
              child: SizedBox(
                height: compact ? 240 : 320,
                child: LayoutBuilder(builder: (context, bounds) {
                  final width = (_analysis?['image_width'] ?? _detectionCheck?['image_width']) as num?;
                  final height = (_analysis?['image_height'] ?? _detectionCheck?['image_height']) as num?;
                  final preview = Image.memory(image.bytes, fit: BoxFit.contain);
                  if (!_measurementReady || width == null || height == null || width <= 0 || height <= 0) {
                    return preview;
                  }
                  final source = Size(width.toDouble(), height.toDouble());
                  final fitted = applyBoxFit(BoxFit.contain, source, bounds.biggest).destination;
                  return Center(
                    child: SizedBox.fromSize(
                      size: fitted,
                      child: Stack(fit: StackFit.expand, children: [
                        preview,
                        for (final entry in _detections.asMap().entries)
                          if (entry.value['box'] is Map)
                            ..._fishOverlay(entry.key, entry.value['box'] as Map, source, fitted),
                      ]),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.image_outlined,
                color: context.screenAccent,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  image.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.screenMuted),
                ),
              ),
              TextButton.icon(
                onPressed: _picking || _analyzing ? null : _chooseImage,
                icon: const Icon(Icons.change_circle_outlined, size: 18),
                label: const Text('Replace'),
              ),
              IconButton(
                tooltip: 'Remove image',
                onPressed: _analyzing
                    ? null
                    : () => setState(() {
                        _image = null;
                        _tilapiaVerified = false;
                        _analysis = null;
                        _detectionCheck = null;
                        _analysisError = null;
                      }),
                icon: Icon(Icons.close, color: context.screenMuted),
              ),
            ],
          ),
        ],
        if (image != null) ...[
        if (_analyzing) ...[
          const SizedBox(height: 14),
          LinearProgressIndicator(minHeight: 3, color: context.screenAccent),
          const SizedBox(height: 8),
          Text(
            'Detecting tilapia and estimating its size in centimeters…',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.screenMuted, fontSize: 12),
          ),
        ],
        const SizedBox(height: 14),
        ],
      ],
    );
  }

  List<Widget> _fishOverlay(int index, Map box, Size source, Size fitted) {
    final coords = [box['x1'], box['y1'], box['x2'], box['y2']];
    if (!coords.every((value) => value is num && value.isFinite)) return [];
    final xScale = fitted.width / source.width;
    final yScale = fitted.height / source.height;
    final rect = Rect.fromLTRB(coords[0] * xScale, coords[1] * yScale,
        coords[2] * xScale, coords[3] * yScale).intersect(Offset.zero & fitted);
    if (rect.isEmpty) return [];
    return [
      Positioned.fromRect(rect: rect, child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: Colors.greenAccent, width: 2)),
      )),
      Positioned(
        left: rect.left.clamp(0.0, (fitted.width - 54).clamp(0.0, fitted.width)).toDouble(),
        top: (rect.top >= 20 ? rect.top - 20 : rect.top)
            .clamp(0.0, (fitted.height - 20).clamp(0.0, fitted.height)).toDouble(),
        child: Container(
          color: Colors.black87,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text('Fish ${index + 1}', style: TextStyle(color: context.screenInk, fontSize: 12)),
        ),
      ),
    ];
  }

  Widget _resultPanel(bool compact) {
    final count = _analysis == null ? null : _detections.length;
    final calibration = _analysis?['calibration'];
    final calibrationSource = calibration is Map ? calibration['source'] : null;
    final showMeasurements = _measurementReady && _analysisError == null;

    return Container(
      padding: EdgeInsets.all(compact ? 15 : 18),
      decoration: BoxDecoration(
        color: context.screenInk.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.screenInk.withValues(alpha: .14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: context.screenAccent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.fact_check_outlined,
                  size: 19,
                  color: context.screenAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Inspection result',
                  style: TextStyle(
                    color: context.screenInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (showMeasurements)
                _statusChip(label: 'Tilapia found', color: context.screenAccent),
            ],
          ),
          if (showMeasurements) ...[
            const SizedBox(height: 17),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tilapia detected',
                    style: TextStyle(color: context.screenMuted, fontSize: 13),
                  ),
                ),
                Text(
                  count?.toString() ?? '—',
                  style: TextStyle(
                    color: context.screenAccent.withValues(alpha: .8),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _measurementResults(),
            const SizedBox(height: 12),
            if (_measurementReady && _analysis?['saved'] != true) ...[
              FilledButton.icon(
                onPressed: _saving ? null : _saveMeasuredImage,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.folder_outlined, size: 18),
                label: Text(_saving ? 'Saving…' : 'Save to batch'),
                style: FilledButton.styleFrom(
                  backgroundColor: context.screenAccent,
                  foregroundColor: WebColors.background,
                  minimumSize: const Size(148, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              _analysis?['saved'] == true
                  ? 'Fish measurements in centimeters saved to your selected batch.'
                  : _measurementReady
                  ? 'Automatic size estimates are ready. Saving is optional.'
                  : 'Upload an image of a tilapia to continue.',
              style: TextStyle(color: context.screenMuted, fontSize: 12),
            ),
            if (_measurementReady) ...[
              const SizedBox(height: 6),
              Text(
                switch (calibrationSource) {
                  'fixed_camera_30cm_432' => 'Scale assumes a 30 cm camera height and the calibrated 432 × 432 framing.',
                  'fixed_camera_30cm_portrait' => 'Scale assumes a 30 cm camera height and the calibrated 2976 × 3968 framing.',
                  'aruco_marker' => 'Scale measured from the marker in this photo.',
                  'image_reference' => 'Scale measured from the ruler in this photo.',
                  _ => 'Estimated using the default camera scale.',
                },
                style: TextStyle(
                  color: context.screenMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _measurementResults() {
    if (_detections.isEmpty) {
      return Text(
        _analysisError ?? 'Please upload an image of a tilapia.',
        style: TextStyle(color: context.screenMuted, fontSize: 13),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < _detections.length; index++) ...[
          if (index > 0) const Divider(color: Colors.white24, height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Fish ${index + 1}',
                  style: TextStyle(
                    color: context.screenInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _statusChip(
                label: 'Category: ${_detections[index]['size_category'] ?? 'Unmeasured'}',
                color: context.screenAccent,
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            _detections[index]['length_cm'] is num &&
                    _detections[index]['width_cm'] is num
                ? 'Estimated length ${(_detections[index]['length_cm'] as num).toStringAsFixed(1)} cm\nEstimated width ${(_detections[index]['width_cm'] as num).toStringAsFixed(1)} cm'
                : 'Could not estimate dimensions for this fish.',
            style: TextStyle(color: context.screenMuted, fontSize: 12),
          ),
          if (_detections[index]['confidence'] case final num confidence) ...[
            const SizedBox(height: 8),
            Text('Detection confidence  ${(confidence * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: context.screenInk, fontSize: 12)),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: confidence.clamp(0, 1).toDouble(),
              color: context.screenAccent,
              backgroundColor: Colors.white12,
              minHeight: 5,
            ),
          ],
        ],
      ],
    );
  }

  Widget _statusChip({required String label, required Color color}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _summary(bool compact) {
    final active = _batches.where((batch) => batch['status'] != 'completed').length;
    final complete = _batches.where((batch) => batch['status'] == 'completed').length;
    if (widget.inspectionOnly) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _summaryCard('Active', '$active', 'Active batches', Icons.layers_outlined, context.screenAccent)),
        const SizedBox(width: 12),
        Expanded(child: _summaryCard('Completed', '$complete', 'Completed batches', Icons.check_circle_outline, context.screenCompleted)),
      ]);
    }
    final lengths = _resultHistory.map((item) => item['length_cm']).whereType<num>().toList();
    final widths = _resultHistory.map((item) => item['width_cm']).whereType<num>().toList();
    final confidence = _resultHistory.map((item) => item['confidence']).whereType<num>().toList();
    final avgLength = lengths.isEmpty ? null : lengths.reduce((a, b) => a + b) / lengths.length;
    final avgWidth = widths.isEmpty ? null : widths.reduce((a, b) => a + b) / widths.length;
    final avgConfidence = confidence.isEmpty ? null : confidence.reduce((a, b) => a + b) / confidence.length;
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth < 620 ? 2 : 4;
      final cardWidth = (constraints.maxWidth - (columns - 1) * 12) / columns;
      final cards = [
        _summaryCard('Total Active', '$active', 'Active batches', Icons.monitor_heart_outlined, context.screenAccent),
        _summaryCard('Total Completed', '$complete', 'Completed batches', Icons.check_circle_outline, context.screenCompleted),
        if (!widget.inspectionOnly) _summaryCard('Avg. Size', avgLength == null || avgWidth == null ? '—' : '${avgLength.toStringAsFixed(1)} × ${avgWidth.toStringAsFixed(1)} cm', '${_resultHistory.length} saved scans', Icons.straighten, context.screenAccent),
        if (!widget.inspectionOnly) _summaryCard('Avg. Confidence', avgConfidence == null ? '—' : '${(avgConfidence * 100).toStringAsFixed(1)}%', 'Across saved scans', Icons.track_changes_outlined, context.screenAccent),
      ];
      return GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        // The card has three text rows plus padding; keep its height stable
        // instead of squeezing it as the dashboard width changes.
        childAspectRatio: cardWidth / 132,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        children: cards,
      );
    });
  }

  Widget _summaryCard(String label, String value, String note, IconData icon, Color color) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.screenSurface.withValues(alpha: .88),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.screenInk.withValues(alpha: .12)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Expanded(child: Text(label, style: TextStyle(color: context.screenInk, fontSize: 13))), Container(width: 32, height: 32, decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: color, size: 18))]),
      const SizedBox(height: 6),
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: TextStyle(color: context.screenInk, fontSize: 23, fontWeight: FontWeight.w600))),
      const SizedBox(height: 2),
      Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.screenMuted, fontSize: 11)),
    ]),
  );

  Widget _summaryDivider() => Container(
    width: 1,
    height: 56,
    color: context.screenInk.withValues(alpha: .18),
  );

  Widget _recentBatches(BuildContext context, bool compact) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Recent batches',
              style: TextStyle(
                color: context.screenInk,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            onPressed: widget.onSeeAll,
            child: const Text(
              'See all',
              style: TextStyle(
                color: Color(0xFF7FE0EA),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Container(
        constraints: BoxConstraints(minHeight: compact ? 120 : 130),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.screenInk.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.screenInk.withValues(alpha: .14)),
        ),
        child: _batches.isEmpty
            ? Center(
                child: Text('No batches yet. Analyze an image to create your first batch.', textAlign: TextAlign.center, style: TextStyle(color: context.screenMuted, fontSize: 13)),
              )
            : Column(
                children: _batches.take(3).map((batch) {
                  final count = batch['image_count'] as int? ?? 0;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Icon(Icons.set_meal_outlined, color: context.screenAccent, size: 20),
                        const SizedBox(width: 12),
                        Expanded(child: Text(batch['name'] as String? ?? 'Untitled batch', style: TextStyle(color: context.screenInk, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 10),
                        Text('$count images', style: TextStyle(color: context.screenMuted, fontSize: 12)),
                        const SizedBox(width: 12),
                        _statusChip(label: batch['status'] == 'completed' ? 'Completed' : 'Active', color: batch['status'] == 'completed' ? context.screenCompleted : context.screenAccent),
                      ],
                    ),
                  );
                }).toList(growable: false),
              ),
      ),
    ],
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 22),
      const SizedBox(height: 6),
      Text(
        value,
        style: TextStyle(
          color: context.screenInk,
          fontSize: 28,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: TextStyle(color: context.screenMuted, fontSize: 12),
        ),
      ),
    ],
  );
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = 16.0;
    const dashLength = 8.0;
    const gapLength = 6.0;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dashLength).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}
