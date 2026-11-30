import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/web_colors.dart';

class WebAdminPanelScreen extends StatefulWidget {
  const WebAdminPanelScreen({super.key});

  @override
  State<WebAdminPanelScreen> createState() => _WebAdminPanelScreenState();
}

class _WebAdminPanelScreenState extends State<WebAdminPanelScreen> {
  List<Map<String, dynamic>> _users = const [];
  Map<String, dynamic> _summary = const {};
  final TextEditingController _search = TextEditingController();
  int? _currentAdminId;
  String _roleFilter = 'All';
  bool _loading = true;
  String? _error;
  bool _showSecurity = false;
  List<Map<String, dynamic>>? _activity;

  List<Map<String, dynamic>> get _visibleUsers {
    final query = _search.text.trim().toLowerCase();
    return _users
        .where((user) {
          final role = user['role']?.toString().trim().toLowerCase() ?? '';
          if (_roleFilter != 'All' && role != _roleFilter.toLowerCase()) {
            return false;
          }
          if (query.isEmpty) return true;
          final searchable = [
            user['full_name'],
            user['username'],
            user['email'],
            user['role'],
          ].whereType<Object>().join(' ').toLowerCase();
          return searchable.contains(query);
        })
        .toList(growable: false);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final overview = await ApiService.getAdminOverview();
      if (!mounted) return;
      final users = overview['users'];
      final summary = overview['summary'];
      final activity = overview['recent_logins'];
      setState(() {
        _activity = activity is List
            ? activity
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : null;
        _currentAdminId = overview['current_admin_id'] as int?;
        _users = users is List
            ? users
                  .whereType<Map>()
                  .map((user) => Map<String, dynamic>.from(user))
                  .toList(growable: false)
            : const [];
        _summary = summary is Map
            ? Map<String, dynamic>.from(summary)
            : const {};
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } on ServerUnavailableException {
      if (!mounted) return;
      setState(() => _error = 'Could not connect to the server.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not load registered users.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: context.screenSurface.withValues(alpha: .88),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.screenInk.withValues(alpha: .12)),
    ),
    child: CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final security in [false, true])
                  ChoiceChip(
                    label: Text(security ? 'Security' : 'Users'),
                    selected: _showSecurity == security,
                    onSelected: (_) => setState(() => _showSecurity = security),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _showSecurity ? 'Login history' : 'Registered users',
                        style: TextStyle(
                          color: context.screenInk,
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _showSecurity
                            ? 'Latest 50 successful sign-ins.'
                            : 'View account details and assigned roles.',
                        style: TextStyle(
                          color: context.screenMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _showSecurity
                      ? 'Refresh login history'
                      : 'Refresh users',
                  onPressed: _loading ? null : _loadUsers,
                  icon: Icon(Icons.refresh, color: context.screenAccent),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
        if (_loading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: CircularProgressIndicator(color: context.screenAccent),
            ),
          )
        else if (_error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.screenReview),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loadUsers,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  ),
                ],
              ),
            ),
          )
        else if (_showSecurity)
          _securityActivity(context)
        else ...[
          SliverList.list(
            children: [
              _summaryCards(),
              const SizedBox(height: 16),
              Text(
                '${_visibleUsers.length} of ${_users.length} users',
                style: TextStyle(
                  color: context.screenMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: context.screenInk),
                decoration: InputDecoration(
                  hintText: 'Search by name, username, email, or role',
                  hintStyle: TextStyle(color: context.screenMuted),
                  prefixIcon: Icon(Icons.search, color: context.screenMuted),
                  filled: true,
                  fillColor: context.screenInk.withValues(alpha: .05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: ['All', 'Admin', 'Farmer']
                    .map((filter) {
                      final selected = filter == _roleFilter;
                      return ChoiceChip(
                        label: Text(filter),
                        selected: selected,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _roleFilter = filter),
                        selectedColor: context.screenAccent.withValues(alpha: .22),
                        backgroundColor: Colors.transparent,
                        side: BorderSide(
                          color: context.screenInk.withValues(alpha: .14),
                        ),
                        labelStyle: TextStyle(
                          color: selected ? Colors.white : context.screenMuted,
                          fontSize: 12,
                        ),
                      );
                    })
                    .toList(growable: false),
              ),
              const SizedBox(height: 8),
            ],
          ),
          if (_visibleUsers.isEmpty)
            SliverToBoxAdapter(
              child: Center(
                child: Text(
                  'No users match these filters.',
                  style: TextStyle(color: context.screenMuted),
                ),
              ),
            )
          else
            SliverList.separated(
              itemCount: _visibleUsers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) => _userCard(_visibleUsers[index]),
            ),
        ],
      ],
    ),
  );

  Widget _securityActivity(BuildContext context) {
    final events = _activity;
    if (events == null || events.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            events == null
                ? 'Login history is unavailable on this server.'
                : 'No sign-ins recorded yet.',
            style: TextStyle(color: context.screenMuted),
          ),
        ),
      );
    }
    return SliverList.builder(
      itemCount: events.length,
      itemBuilder: (context, index) {
        final event = events[index];
        final raw = event['created_at']?.toString() ?? '';
        final parsed = DateTime.tryParse(raw);
        // Older database rows store UTC timestamps without a timezone suffix.
        final date = parsed == null || parsed.isUtc
            ? parsed
            : DateTime.tryParse('${raw}Z');
        final local = date?.toLocal();
        final strings = MaterialLocalizations.of(context);
        final time = local == null
            ? ''
            : '${strings.formatMediumDate(local)} · ${strings.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
        return ListTile(
          leading: Icon(Icons.login, color: context.screenAccent),
          title: Text(
            event['account'] as String,
            style: TextStyle(color: context.screenInk),
          ),
          subtitle: Text(time, style: TextStyle(color: context.screenMuted)),
        );
      },
    );
  }

  Widget _summaryCards() {
    final confidence = _summary['average_confidence'];
    final length = _summary['average_length_cm'];
    final width = _summary['average_width_cm'];
    final confidenceCount = _summary['confidence_detection_count'] as int? ?? 0;
    final measuredCount = _summary['measured_fish_count'] as int? ?? 0;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _summaryCard(
              'Average confidence',
              confidence is num
                  ? '${(confidence * 100).toStringAsFixed(1)}%'
                  : '—',
              'Across $confidenceCount fish detections',
              Icons.track_changes_outlined,
              context.screenAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _summaryCard(
              'Average size',
              length is num && width is num
                  ? '${length.toStringAsFixed(1)} × ${width.toStringAsFixed(1)} cm'
                  : '—',
              'Length × width across $measuredCount measured fish',
              Icons.straighten,
              context.screenCompleted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(
    String title,
    String value,
    String note,
    IconData icon,
    Color color,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: context.screenInk.withValues(alpha: .055),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.screenInk.withValues(alpha: .08)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 8),
        Text(
          title,
          style: TextStyle(color: context.screenMuted, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: context.screenInk,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          note,
          style: TextStyle(color: context.screenMuted, fontSize: 11),
        ),
      ],
    ),
  );

  Widget _userCard(Map<String, dynamic> user) {
    final name = user['full_name']?.toString().trim();
    final username = user['username']?.toString().trim() ?? '';
    final email = user['email']?.toString() ?? '';
    final role = user['role']?.toString().trim();
    final roleLabel = role == null || role.isEmpty ? 'Unknown' : role;
    final isAdmin = roleLabel.toLowerCase() == 'admin';
    final active = user['account_status']?.toString() == 'active';
    final isCurrentAdmin = user['id'] == _currentAdminId;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.screenInk.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.screenInk.withValues(alpha: .08)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: context.screenAccent.withValues(alpha: .15),
            foregroundColor: context.screenAccent,
            child: Text(
              name != null && name.isNotEmpty ? name[0].toUpperCase() : '?',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name == null || name.isEmpty ? 'Unnamed user' : name,
                  style: TextStyle(
                    color: context.screenInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [if (username.isNotEmpty) '@$username', email].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.screenMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _badge(
                roleLabel,
                isAdmin ? context.screenAccent : context.screenCompleted,
              ),
              const SizedBox(height: 5),
              Text(
                active
                    ? 'Active'
                    : (user['account_status']?.toString() ?? 'Unknown'),
                style: TextStyle(
                  color: active ? context.screenCompleted : context.screenReview,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          if (!isCurrentAdmin)
            PopupMenuButton<String>(
              tooltip: 'Manage user',
              icon: Icon(Icons.more_vert, color: context.screenMuted),
              onSelected: (action) {
                if (action == 'role') _changeUserRole(user);
                if (action == 'delete') _deleteUser(user);
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'role', child: Text('Change role')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete account',
                    style: TextStyle(color: Color(0xFFB23A48)),
                  ),
                ),
              ],
            )
          else
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'You',
                style: TextStyle(color: context.screenMuted, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _changeUserRole(Map<String, dynamic> user) async {
    final id = user['id'];
    if (id is! int) return;
    final currentRole = user['role']?.toString().toLowerCase() == 'admin'
        ? 'admin'
        : 'farmer';
    var selectedRole = currentRole;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.screenSurface,
          title: const Text('Change user role'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choose a role for ${user['full_name'] ?? 'this user'}.',
                  style: TextStyle(color: context.screenMuted),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: selectedRole,
                  dropdownColor: context.screenSurface,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const [
                    DropdownMenuItem(value: 'farmer', child: Text('Farmer')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedRole = value);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save role'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || selectedRole == currentRole || !mounted) return;
    try {
      await ApiService.updateAdminUserRole(userId: id, role: selectedRole);
      await _loadUsers();
      if (mounted) _showNotice('User role updated.');
    } on ApiException catch (error) {
      if (mounted) _showNotice(error.message);
    } on ServerUnavailableException {
      if (mounted) _showNotice('Could not connect to the server.');
    } catch (_) {
      if (mounted) _showNotice('Could not update this user role.');
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> user) async {
    final id = user['id'];
    if (id is! int) return;
    final email = user['email']?.toString() ?? '';
    final typedEmail = TextEditingController();
    var canConfirm = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.screenSurface,
          title: const Text('Delete this account?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'This permanently removes ${user['full_name'] ?? 'this user'}, their batches, images, measurements, and history. To verify, type their email address.',
                  style: TextStyle(color: context.screenMuted, height: 1.45),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: typedEmail,
                  autofocus: true,
                  onChanged: (value) {
                    final matches = value.trim() == email;
                    if (matches != canConfirm) {
                      setDialogState(() => canConfirm = matches);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Type $email to confirm',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB23A48),
                foregroundColor: Colors.white,
              ),
              onPressed: canConfirm
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('Permanently delete'),
            ),
          ],
        ),
      ),
    );
    typedEmail.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await ApiService.deleteAdminUser(id);
      await _loadUsers();
      if (mounted) _showNotice('User account deleted.');
    } on ApiException catch (error) {
      if (mounted) _showNotice(error.message);
    } on ServerUnavailableException {
      if (mounted) _showNotice('Could not connect to the server.');
    } catch (_) {
      if (mounted) _showNotice('Could not delete this user account.');
    }
  }

  void _showNotice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _badge(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}
