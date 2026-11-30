import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/web_colors.dart';

class WebHistoryScreen extends StatefulWidget {
  const WebHistoryScreen({super.key});

  @override
  State<WebHistoryScreen> createState() => _WebHistoryScreenState();
}

class _WebHistoryScreenState extends State<WebHistoryScreen> {
  List<Map<String, dynamic>> _events = const [];
  final _selected = <int>{};
  bool _selecting = false;
  bool _removing = false;

  Future<void> _removeSelected() async {
    final ids = _selected.toList();
    if (ids.isEmpty || _removing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete selected history?'),
        content: Text('Remove ${ids.length} selected entries from your history? Your batches and fish measurements will stay saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _removing = true);
    try {
      await ApiService.deleteHistory(ids);
      if (!mounted) return;
      setState(() {
        _events = _events.where((event) => !ids.contains(event['id'])).toList();
        _selected.clear();
        _selecting = false;
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not delete history. Try again.')));
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await ApiService.listBatchHistory();
      if (mounted) setState(() { _events = rows; _selected.retainAll(rows.map((row) => row['id'] as int)); });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ServerUnavailableException {
      if (mounted) setState(() => _error = 'Could not reach the database service.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load your history.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        Text('Your recent batch and account activity.', style: TextStyle(color: context.screenMuted, fontSize: 13)),
        const SizedBox(height: 18),
        if (_loading)
          Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(color: context.screenAccent)))
        else if (_error != null)
          _empty(Icons.cloud_off_outlined, 'Could not load history', _error!, TextButton(onPressed: _load, child: const Text('Try again')))
        else if (_events.isEmpty)
          _empty(Icons.history, 'No history yet', 'Batch, image, password, and username activity will appear here.', null)
        else
          ...[
            Wrap(spacing: 8, children: [
              TextButton.icon(icon: const Icon(Icons.checklist), label: Text(_selecting ? 'Cancel selection' : 'Select'),
                onPressed: _removing ? null : () => setState(() { _selecting = !_selecting; _selected.clear(); })),
              if (_selecting) ...[
                TextButton(child: Text(_selected.length == _events.length ? 'Deselect all' : 'Select all'),
                  onPressed: _removing ? null : () => setState(() {
                    if (_selected.length == _events.length) { _selected.clear(); } else { _selected.addAll(_events.map((e) => e['id'] as int)); }
                  })),
                TextButton.icon(icon: const Icon(Icons.delete_outline), label: Text('Delete (${_selected.length})'),
                  onPressed: _selected.isEmpty || _removing ? null : _removeSelected),
              ],
            ]),
            for (final event in _events)
              if (!_selecting) _historyCard(event) else Row(children: [
                Checkbox(value: _selected.contains(event['id']), onChanged: _removing ? null : (checked) => setState(() {
                  if (checked == true) { _selected.add(event['id'] as int); } else { _selected.remove(event['id']); }
                })),
                Expanded(child: _historyCard(event)),
              ]),
          ],
      ],
    ),
  );

  Widget _historyCard(Map<String, dynamic> event) {
    final type = event['event_type'] as String? ?? '';
    final isDeleted = type == 'batch_deleted';
    final isComplete = type == 'batch_completed';
    final isReopened = type == 'batch_reopened';
    final isUsernameChange = type == 'username_changed';
    final isPasswordReset = type == 'password_reset';
    final isPasswordChange = type == 'password_changed';
    final isImageSaved = type == 'image_saved';
    final isImageDeleted = type == 'image_deleted';
    final isImageMoved = type == 'image_moved';
    final isFishRemoved = type == 'fish_removed_from_batch';
    final details = event['details'] as String? ?? '';
    var batchName = details;
    if (isDeleted || isUsernameChange || isImageSaved || isImageDeleted || isImageMoved || isFishRemoved || isReopened) {
      try {
        final decoded = jsonDecode(details);
        if (decoded is Map && isDeleted && decoded['name'] is String) {
          batchName = decoded['name'] as String;
        } else if (decoded is Map && isUsernameChange && decoded['new'] is String) {
          batchName = decoded['old'] is String && (decoded['old'] as String).isNotEmpty
              ? 'Changed username from ${decoded['old']} to ${decoded['new']}'
              : 'Set username to ${decoded['new']}';
        } else if (decoded is Map && isImageSaved && decoded['batch_name'] is String) {
          batchName = 'Saved an image to ${decoded['batch_name']}';
        } else if (decoded is Map && isImageDeleted && decoded['batch_name'] is String) {
          batchName = 'Deleted a scan from ${decoded['batch_name']}';
        } else if (decoded is Map && isImageMoved && decoded['to'] is String) {
          batchName = 'Moved a scan to ${decoded['to']}';
        } else if (decoded is Map && isFishRemoved && decoded['batch_name'] is String) {
          batchName = 'Removed a fish from ${decoded['batch_name']}';
        } else if (decoded is Map && isReopened && decoded['batch_name'] is String) {
          batchName = 'Reopened ${decoded['batch_name']} for editing';
        }
      } catch (_) {}
    }
    final date = _formatDate(event['created_at']);
    final title = isDeleted
        ? 'Batch deleted'
        : isComplete
        ? 'Batch completed'
        : isReopened
        ? 'Batch reopened for editing'
        : isUsernameChange
        ? 'Username changed'
        : isPasswordReset
        ? 'Password reset'
        : isPasswordChange
        ? 'Password changed'
        : isImageSaved
        ? 'Image saved to batch'
        : isImageDeleted
        ? 'Scan deleted'
        : isImageMoved
        ? 'Scan moved to batch'
        : isFishRemoved
        ? 'Fish removed from batch'
        : 'Batch created';
    final icon = isDeleted
        ? Icons.delete_outline
        : isComplete
        ? Icons.check_circle_outline
        : isReopened
        ? Icons.edit_outlined
        : isPasswordReset || isPasswordChange
        ? Icons.lock_outline
        : isUsernameChange
        ? Icons.person_outline
        : isImageSaved
        ? Icons.image_outlined
        : isImageDeleted
        ? Icons.delete_outline
        : isImageMoved
        ? Icons.drive_file_move_outline
        : isFishRemoved
        ? Icons.set_meal_outlined
        : Icons.add_circle_outline;
    final color = isDeleted || isImageDeleted
        ? context.screenReview
        : isComplete || isReopened
        ? context.screenCompleted
        : isPasswordReset || isPasswordChange || isUsernameChange
        ? context.screenReview
        : context.screenAccent;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: context.screenInk.withValues(alpha: .08), borderRadius: BorderRadius.circular(16), border: Border.all(color: context.screenInk.withValues(alpha: .14))),
      child: Row(
        children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: color)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: context.screenInk, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text('$batchName · $date', style: TextStyle(color: context.screenMuted, fontSize: 12)),
          ])),
          _status(
            isDeleted || isImageDeleted ? 'Deleted' : isComplete ? 'Completed' : isUsernameChange ? 'Updated' : isPasswordReset || isPasswordChange ? 'Security' : isImageSaved || isImageMoved ? 'Saved' : 'Created',
            color,
          ),
        ],
      ),
    );
  }

  Widget _empty(IconData icon, String title, String message, Widget? action) => Container(
    constraints: const BoxConstraints(minHeight: 240),
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: context.screenInk.withValues(alpha: .08), borderRadius: BorderRadius.circular(18), border: Border.all(color: context.screenInk.withValues(alpha: .14))),
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: context.screenAccent, size: 38), const SizedBox(height: 12), Text(title, style: TextStyle(color: context.screenInk, fontSize: 17, fontWeight: FontWeight.w700)), const SizedBox(height: 8), Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.screenMuted, fontSize: 13)), if (action != null) ...[const SizedBox(height: 8), action]])),
  );

  Widget _status(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(20)),
    child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
  );

  String _formatDate(dynamic raw) {
    final parsed = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (parsed == null) return 'date unavailable';
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
  }
}
