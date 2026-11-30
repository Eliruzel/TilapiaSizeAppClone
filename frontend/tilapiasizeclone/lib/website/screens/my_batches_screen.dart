import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/web_colors.dart';

class WebMyBatchesScreen extends StatefulWidget {
  const WebMyBatchesScreen({super.key});

  @override
  State<WebMyBatchesScreen> createState() => _WebMyBatchesScreenState();
}

class _WebMyBatchesScreenState extends State<WebMyBatchesScreen> {
  static const _filters = ['All', 'Active', 'Completed'];
  final _query = TextEditingController();
  String _filter = 'All';
  List<Map<String, dynamic>> _batches = const [];
  bool _loading = true;
  bool _creating = false;
  final Set<int> _deletingBatchIds = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBatches();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadBatches() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final batches = await ApiService.listBatches();
      if (mounted) setState(() => _batches = batches);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ServerUnavailableException {
      if (mounted) setState(() => _error = 'Could not reach the database service.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load your batches.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createBatch() async {
    final name = TextEditingController();
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.folder_open, color: context.screenAccent),
              title: Text('Create a batch'),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: 160,
          decoration: const InputDecoration(labelText: 'Batch name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, name.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    name.dispose();
    if (chosen == null || !mounted) return;
    setState(() => _creating = true);
    try {
      await ApiService.createBatch(name: chosen);
      await _loadBatches();
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } on ServerUnavailableException {
      if (mounted) _message('Could not reach the database service.');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _completeBatch(Map<String, dynamic> batch) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.check_circle_outline, color: context.screenAccent),
              title: Text('Complete this batch?'),
        content: Text('“${batch['name'] ?? 'Untitled batch'}” will move to history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Complete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ApiService.completeBatch(batch['id'] as int);
      await _loadBatches();
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } on ServerUnavailableException {
      if (mounted) _message('Could not reach the database service.');
    }
  }

  Future<void> _deleteBatch(Map<String, dynamic> batch) async {
    final name = batch['name'] as String? ?? 'Untitled batch';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.delete_outline, color: context.screenReview),
              title: Text('Delete this batch?'),
        content: Text(
          '“$name” and its saved images and measurements will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.screenReview),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final batchId = batch['id'] as int;
    setState(() => _deletingBatchIds.add(batchId));
    try {
      await ApiService.deleteBatch(batchId);
      if (!mounted) return;
      setState(() {
        _batches = _batches.where((item) => item['id'] != batchId).toList();
      });
      _message('Deleted "$name".');
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } on ServerUnavailableException {
      if (mounted) _message('Could not reach the database service.');
    } finally {
      if (mounted) setState(() => _deletingBatchIds.remove(batchId));
    }
  }

  Future<void> _showDetails(Map<String, dynamic> batch) async {
    try {
      final batchId = batch['id'] as int;
      var detail = await ApiService.getBatch(batchId);
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final images = (detail['images'] as List? ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(growable: false);
            final averageConfidence = detail['average_confidence'];
            final averageCategory = detail['average_size_category'] as String?;
            final completed = detail['status'] == 'completed';

            Future<void> refreshDetails() async {
              final refreshed = await ApiService.getBatch(batchId);
              if (!dialogContext.mounted) return;
              setDialogState(() => detail = refreshed);
              await _loadBatches();
            }

            Future<void> removeFish(
              int imageId,
              int detectionIndex,
              int fishNumber,
            ) async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (confirmContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.delete_outline, color: context.screenReview),
              title: Text('Remove this fish from the batch?'),
                  content: Text(
                    'Fish $fishNumber will be removed from this image’s measurements. The image and other fish will remain.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(confirmContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.screenReview,
                      ),
                      onPressed: () => Navigator.pop(confirmContext, true),
                      child: const Text('Remove fish'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted) return;
              try {
                await ApiService.deleteBatchFish(
                  batchId: batchId,
                  imageId: imageId,
                  detectionIndex: detectionIndex,
                );
                await refreshDetails();
                if (mounted) _message('Fish removed from the batch.');
              } on ApiException catch (error) {
                if (mounted) _message(error.message);
              } on ServerUnavailableException {
                if (mounted) _message('Could not reach the database service.');
              }
            }

            Future<void> removeImage(int imageId) async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (confirmContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.delete_outline, color: context.screenReview),
              title: Text('Remove this image from the batch?'),
                  content: const Text(
                    'The image and all of its fish measurements will be permanently deleted.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(confirmContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.screenReview,
                      ),
                      onPressed: () => Navigator.pop(confirmContext, true),
                      child: const Text('Delete image'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted) return;
              try {
                await ApiService.deleteBatchImage(
                  batchId: batchId,
                  imageId: imageId,
                );
                await refreshDetails();
                if (mounted) _message('Image removed from the batch.');
              } on ApiException catch (error) {
                if (mounted) _message(error.message);
              } on ServerUnavailableException {
                if (mounted) _message('Could not reach the database service.');
              }
            }

            Future<void> reopenForEditing() async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (confirmContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.lock_open, color: context.screenAccent),
              title: Text('Reopen this completed batch?'),
                  content: const Text(
                    'Reopening makes the batch active so you can remove fish or images. This change will be added to your history.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(confirmContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(confirmContext, true),
                      child: const Text('Reopen batch'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted) return;
              try {
                await ApiService.reopenBatch(batchId);
                await refreshDetails();
                if (mounted) _message('Batch reopened for editing.');
              } on ApiException catch (error) {
                if (mounted) _message(error.message);
              } on ServerUnavailableException {
                if (mounted) _message('Could not reach the database service.');
              }
            }

            return AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.folder_open, color: context.screenAccent),
              title: Text(detail['name'] as String? ?? 'Batch details'),
              content: SizedBox(
                width: 520,
                height: 440,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.screenInk.withValues(alpha: .07),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Wrap(
                        spacing: 22,
                        runSpacing: 8,
                        children: [
                          Text('Average confidence: ${averageConfidence is num ? '${(averageConfidence * 100).toStringAsFixed(1)}%' : '—'}'),
                          Text('Average category (most common): ${averageCategory ?? 'Unmeasured'}'),
                          if (detail['size_category_counts'] is Map)
                            Text(
                              (detail['size_category_counts'] as Map).entries
                                  .map((entry) => '${entry.key}: ${entry.value}')
                                  .join(' · '),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: images.isEmpty
                          ? const Center(
                              child: Text(
                                'No images have been saved to this batch yet.',
                              ),
                            )
                          : ListView.separated(
                              itemCount: images.length,
                              separatorBuilder: (_, _) => const Divider(),
                              itemBuilder: (_, index) {
                                final row = images[index];
                                final result = row['result'] is Map
                                    ? Map<String, dynamic>.from(
                                        row['result'] as Map,
                                      )
                                    : const <String, dynamic>{};
                                final detections = result['detections'] is List
                                    ? (result['detections'] as List)
                                          .whereType<Map>()
                                          .map(
                                            (item) =>
                                                Map<String, dynamic>.from(item),
                                          )
                                          .toList(growable: false)
                                    : const <Map<String, dynamic>>[];
                                final imageId = row['id'];
                                return _BatchImageCard(
                                  batchId: batchId,
                                  imageId: imageId is int ? imageId : null,
                                  index: index + 1,
                                  uploadedAt: _date(row['uploaded_at']),
                                  detections: detections,
                                  onTap: imageId is int
                                      ? () => _showBatchImage(
                                          batchId,
                                          imageId,
                                          index + 1,
                                        )
                                      : null,
                                  canEdit: !completed,
                                  onDeleteImage: !completed && imageId is int
                                      ? () => removeImage(imageId)
                                      : null,
                                  onDeleteFish: !completed && imageId is int
                                      ? (detectionIndex, fishNumber) => removeFish(
                                          imageId,
                                          detectionIndex,
                                          fishNumber,
                                        )
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (completed)
                  TextButton.icon(
                    onPressed: reopenForEditing,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Reopen to edit'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        ),
      );
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } on ServerUnavailableException {
      if (mounted) _message('Could not reach the database service.');
    }
  }

  Future<void> _showBatchImage(int batchId, int imageId, int index) async {
    try {
      final bytes = await ApiService.getBatchImage(
        batchId: batchId,
        imageId: imageId,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              backgroundColor: context.screenSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white24)),
              icon: Icon(Icons.folder_open, color: context.screenAccent),
              title: Text('Batch image $index'),
          content: SizedBox(
            width: 560,
            child: InteractiveViewer(
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } on ServerUnavailableException {
      if (mounted) _message('Could not load this image from the server.');
    }
  }

  void _message(String value) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(value)));

  List<Map<String, dynamic>> get _visibleBatches {
    final query = _query.text.trim().toLowerCase();
    return _batches.where((batch) {
      final status = batch['status'] as String? ?? 'in_progress';
      final matchesFilter = switch (_filter) {
        'Active' => status != 'completed',
        'Completed' => status == 'completed',
        _ => true,
      };
      final matchesQuery = (batch['name'] as String? ?? '').toLowerCase().contains(query);
      return matchesFilter && matchesQuery;
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleBatches;
    return RefreshIndicator(
      onRefresh: _loadBatches,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Find and review your saved grading batches.',
                  style: TextStyle(color: context.screenMuted, fontSize: 13),
                ),
              ),
              FilledButton.icon(
                onPressed: _creating ? null : _createBatch,
                icon: _creating
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add),
                label: const Text('New batch'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            style: TextStyle(color: context.screenInk),
            cursorColor: context.screenAccent,
            decoration: InputDecoration(
              hintText: 'Search batches',
              prefixIcon: Icon(Icons.search, color: context.screenAccent),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () => setState(_query.clear),
                      icon: Icon(Icons.close, color: context.screenMuted),
                    ),
              filled: true,
              fillColor: context.screenInk.withValues(alpha: .10),
              border: _border(),
              enabledBorder: _border(),
              focusedBorder: _border(context.screenAccent, 1.5),
            ),
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _filters.map((filter) {
                final selected = _filter == filter;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(filter),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = filter),
                    selectedColor: Colors.white,
                    backgroundColor: context.screenInk.withValues(alpha: .10),
                    side: BorderSide(color: context.screenInk.withValues(alpha: .16)),
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(
                      color: selected ? WebColors.background : Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          Text('${visible.length} ${visible.length == 1 ? 'batch' : 'batches'}', style: TextStyle(color: context.screenMuted, fontSize: 13)),
          const SizedBox(height: 10),
          if (_loading)
            Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(color: context.screenAccent)))
          else if (_error != null)
            _statePanel(icon: Icons.cloud_off_outlined, title: 'Could not load batches', message: _error!, action: TextButton(onPressed: _loadBatches, child: const Text('Try again')))
          else if (visible.isEmpty)
            _statePanel(
              icon: _filter == 'All' && _query.text.isEmpty ? Icons.layers_outlined : Icons.search_off,
              title: _filter == 'All' && _query.text.isEmpty ? 'No batches yet' : 'No matching batches',
              message: _filter == 'All' && _query.text.isEmpty ? 'Create a batch to save your inspections.' : 'Try another search or filter.',
              action: _filter != 'All' || _query.text.isNotEmpty ? TextButton(onPressed: () => setState(() { _query.clear(); _filter = 'All'; }), child: const Text('Clear filters')) : null,
            )
          else
            ...visible.map(_batchCard),
        ],
      ),
    );
  }

  Widget _batchCard(Map<String, dynamic> batch) {
    final complete = batch['status'] == 'completed';
    final detections = batch['detections_count'] as int? ?? 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.screenInk.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.screenInk.withValues(alpha: .14)),
      ),
      child: InkWell(
        hoverColor: context.screenAccent.withValues(alpha: .18),
        onTap: () => _showDetails(batch),
        borderRadius: BorderRadius.circular(12),
        child: Row(
        children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: context.screenInk.withValues(alpha: .12), borderRadius: BorderRadius.circular(13)), child: Icon(Icons.set_meal_outlined, color: context.screenAccent)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(batch['name'] as String? ?? 'Untitled batch', style: TextStyle(color: context.screenInk, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
              Text(
                'Created ${_date(batch['created_at'])} · $detections tilapia',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.screenMuted, fontSize: 12),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          _status(complete ? 'Completed' : 'Active', complete ? context.screenCompleted : context.screenAccent),
          if (!complete) ...[
            const SizedBox(width: 8),
            IconButton(tooltip: 'Complete batch', onPressed: () => _completeBatch(batch), icon: Icon(Icons.check_circle_outline, color: context.screenAccent)),
          ],
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Delete batch',
            onPressed: _deletingBatchIds.contains(batch['id'])
                ? null
                : () => _deleteBatch(batch),
            icon: _deletingBatchIds.contains(batch['id'])
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.delete_outline, color: context.screenReview),
          ),
        ],
        ),
      ),
    );
  }

  Widget _statePanel({required IconData icon, required String title, required String message, Widget? action}) => Container(
    constraints: const BoxConstraints(minHeight: 220),
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: context.screenInk.withValues(alpha: .08), borderRadius: BorderRadius.circular(18), border: Border.all(color: context.screenInk.withValues(alpha: .14))),
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: context.screenAccent, size: 36), const SizedBox(height: 12), Text(title, style: TextStyle(color: context.screenInk, fontWeight: FontWeight.w700)), const SizedBox(height: 6), Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.screenMuted, fontSize: 13)), if (action != null) ...[const SizedBox(height: 8), action]])),
  );

  Widget _status(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(20)),
    child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
  );

  String _date(dynamic raw) {
    final parsed = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (parsed == null) return 'Date unavailable';
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }

  OutlineInputBorder _border([Color? color, double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: color ?? context.screenInk.withValues(alpha: .16), width: width),
  );
}

class _BatchImageCard extends StatefulWidget {
  const _BatchImageCard({
    required this.batchId,
    required this.imageId,
    required this.index,
    required this.uploadedAt,
    required this.detections,
    required this.onTap,
    required this.canEdit,
    required this.onDeleteImage,
    required this.onDeleteFish,
  });

  final int batchId;
  final int? imageId;
  final int index;
  final String uploadedAt;
  final List<Map<String, dynamic>> detections;
  final VoidCallback? onTap;
  final bool canEdit;
  final VoidCallback? onDeleteImage;
  final Future<void> Function(int detectionIndex, int fishNumber)? onDeleteFish;

  @override
  State<_BatchImageCard> createState() => _BatchImageCardState();
}

class _BatchImageCardState extends State<_BatchImageCard> {
  late Future<Uint8List>? _imageFuture;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _BatchImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.batchId != widget.batchId ||
        oldWidget.imageId != widget.imageId) {
      _loadImage();
    }
  }

  void _loadImage() {
    _imageFuture = widget.imageId == null
        ? null
        : ApiService.getBatchImage(
            batchId: widget.batchId,
            imageId: widget.imageId!,
          );
  }

  num? _dimension(Map<String, dynamic> detection, String centimetersKey,
      String millimetersKey) {
    final cm = detection[centimetersKey];
    if (cm is num) return cm;
    final mm = detection[millimetersKey];
    return mm is num ? mm / 10 : null;
  }

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 4),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: context.screenInk.withValues(alpha: .055),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: context.screenInk.withValues(alpha: .09)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(9),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 112,
              height: 94,
              child: _imageFuture == null
                  ? const Center(
                      child: Icon(Icons.image_not_supported_outlined),
                    )
                  : FutureBuilder<Uint8List>(
                      future: _imageFuture,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: context.screenMuted,
                            ),
                          );
                        }
                        if (!snapshot.hasData) {
                          return Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.screenAccent,
                              ),
                            ),
                          );
                        }
                        return Image.memory(
                          snapshot.data!,
                          fit: BoxFit.cover,
                        );
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Image ${widget.index}',
                      style: TextStyle(
                        color: context.screenInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onDeleteImage != null)
                    IconButton(
                      tooltip: 'Delete image from batch',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      onPressed: widget.onDeleteImage,
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: context.screenReview,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${widget.uploadedAt} · ${widget.detections.length} fish detected${widget.canEdit ? '' : ' · Completed'}',
                style: TextStyle(color: context.screenMuted, fontSize: 11),
              ),
              const SizedBox(height: 7),
              if (widget.detections.isEmpty)
                Text(
                  'No fish measurements available.',
                  style: TextStyle(color: context.screenMuted, fontSize: 12),
                )
              else
                for (var index = 0;
                    index < widget.detections.length;
                    index++)
                  _fishMeasurement(index, widget.detections[index]),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _fishMeasurement(int index, Map<String, dynamic> detection) {
    final length = _dimension(detection, 'length_cm', 'length_mm');
    final width = _dimension(detection, 'width_cm', 'width_mm');
    final category = detection['size_category']?.toString() ?? 'Unmeasured';
    final detectionIndex = detection['detection_index'] is int
        ? detection['detection_index'] as int
        : index;
    final color = switch (category) {
      'Small' => context.screenAccent,
      'Medium' => context.screenCompleted,
      'Large' => context.screenReview,
      _ => context.screenMuted,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 7,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Fish ${index + 1}',
            style: TextStyle(color: context.screenInk, fontSize: 11),
          ),
          Text(
            length is num && width is num
                ? '${length.toStringAsFixed(1)} × ${width.toStringAsFixed(1)} cm'
                : 'Measurement unavailable',
            style: TextStyle(color: context.screenMuted, fontSize: 11),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              category,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (widget.onDeleteFish != null)
            IconButton(
              tooltip: 'Remove fish from batch',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              onPressed: () => widget.onDeleteFish!(detectionIndex, index + 1),
              icon: Icon(
                Icons.close,
                size: 16,
                color: context.screenReview,
              ),
            ),
        ],
      ),
    );
  }
}
