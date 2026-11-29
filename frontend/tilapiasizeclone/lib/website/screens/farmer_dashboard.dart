import 'dart:convert';
import 'package:flutter/material.dart';

import '../../mobile/screens/guest/landing_screen.dart';
import '../../shared/widgets/page_entrance.dart';
import '../../services/api_service.dart';
import '../../theme/web_colors.dart';
import 'admin_panel_screen.dart';
import 'dashboard_screen.dart';
import 'history_screen.dart';
import 'my_batches_screen.dart';
import 'profile_screen.dart';
import '../widgets/web_sidebar.dart';

class WebFarmerDashboard extends StatefulWidget {
  const WebFarmerDashboard({super.key, required this.account});

  final Map<String, dynamic> account;

  @override
  State<WebFarmerDashboard> createState() => _WebFarmerDashboardState();
}

class _WebFarmerDashboardState extends State<WebFarmerDashboard> {
  static const _titles = [
    'Dashboard',
    'My Batches',
    'History',
    'Profile',
    'Admin Panel',
  ];
  int _tab = 0;
  late Map<String, dynamic> _account = Map.of(widget.account);

  bool get _isAdmin =>
      _account['role']?.toString().trim().toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    _refreshAccountRole();
  }

  Future<void> _refreshAccountRole() async {
    try {
      final profile = await ApiService.getProfile();
      if (mounted) setState(() => _account = {..._account, ...profile});
    } catch (_) {
      // Keep using the role returned during login if profile refresh fails.
    }
  }

  void _select(int index) {
    if (_tab == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = index);
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: const Text('Log out?'),
        content: const Text(
          'You will need to log in again to see your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await ApiService.clearSession();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LandingScreen()),
      (_) => false,
    );
  }

  void _returnAfterAccountDeletion() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LandingScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compactSidebar = constraints.maxWidth <= 900;
      return Scaffold(
        backgroundColor: WebColors.background,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF071D58), Color(0xFF12338A), Color(0xFF25479B)],
            ),
          ),
          child: SafeArea(
            child: Row(
              children: [
                WebSidebar(
                  compact: compactSidebar,
                  selectedIndex: _tab,
                  onNavigate: _select,
                  isAdmin: _isAdmin,
                ),
                Expanded(
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1064),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                constraints.maxWidth <= 600 ? 18 : 32,
                                12,
                                constraints.maxWidth <= 600 ? 18 : 32,
                                24,
                              ),
                              child: PageEntrance(
                                key: ValueKey('website-tab-$_tab'),
                                // Keep tab changes immediate: fade the new
                                // view in with a small downward drop instead
                                // of covering it with the logo loading screen.
                                showLogoLoader: false,
                                distance: -18,
                                child: SizedBox.expand(
                                  child: switch (_tab) {
                                    0 => WebDashboardScreen(
                                      onSeeAll: () => _select(1),
                                    ),
                                    1 => const WebMyBatchesScreen(),
                                    2 => const WebHistoryScreen(),
                                    3 => WebProfileScreen(
                                      account: _account,
                                      onUpdated: (value) => setState(() => _account = {..._account, ...value}),
                                      onLogout: _logout,
                                      onAccountDeleted: _returnAfterAccountDeletion,
                                    ),
                                    4 when _isAdmin => const WebAdminPanelScreen(),
                                    _ => WebDashboardScreen(
                                      onSeeAll: () => _select(1),
                                    ),
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _header() => Container(
    height: 76,
    padding: const EdgeInsets.symmetric(horizontal: 32),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: Colors.white.withValues(alpha: .10)),
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _titles[_tab],
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if ((_account['username'] as String?)?.trim().isNotEmpty == true)
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  (_account['username'] as String).trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        IconButton(
          tooltip: 'Open profile',
          onPressed: () => _select(3),
          icon: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: WebColors.card,
              border: Border.all(color: Colors.white54, width: 2),
            ),
            child: CircleAvatar(
              backgroundColor: WebColors.card,
              foregroundColor: Colors.white,
              backgroundImage: _account['avatar_image'] is String
                  ? MemoryImage(base64Decode(_account['avatar_image'] as String)) : null,
              child: _account['avatar_image'] != null ? null :
                  (_account['username'] ?? '').toString().isEmpty ? const Icon(Icons.person_outline)
                  : Text(_account['username'].toString().characters.first.toUpperCase()),
            ),
          ),
        ),
      ],
    ),
  );
}
