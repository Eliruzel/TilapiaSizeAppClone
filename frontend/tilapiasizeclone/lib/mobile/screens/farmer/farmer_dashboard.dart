import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../auth/login.dart';
import '../../../website/screens/dashboard_screen.dart';
import '../../../website/screens/admin_panel_screen.dart';
import '../../../website/screens/profile_screen.dart';
import '../../../website/screens/my_batches_screen.dart';
import '../../../website/services/image_selection.dart';
import '../../../services/api_service.dart';
import './history_screen.dart';
import './camera_capture_screen.dart';
import '../../widgets/mobile_bottom_nav.dart';
import '../../../theme/mobile_colors.dart';
import '../../../theme/web_colors.dart';

const _mobileBg = MobileColors.background;


/// Mobile screens with connected profile and UI-only grading workflows.
class MobileFarmerDashboard extends StatefulWidget {
  const MobileFarmerDashboard({super.key, this.account = const {}});
  final Map<String, dynamic> account;

  @override
  State<MobileFarmerDashboard> createState() => _MobileFarmerDashboardState();
}

typedef MobileFarmerShell = MobileFarmerDashboard;

class _MobileFarmerDashboardState extends State<MobileFarmerDashboard> with WidgetsBindingObserver {
  int _tab = 0;
  late Map<String, dynamic> _account = Map.of(widget.account);
  PickedWebImage? _initialImage;
  int _batchRevision = 0;
  int _profileRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshHeader();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshHeader();
  }

  Future<void> _refreshHeader() async {
    if (!ApiService.hasSession) return;
    final request = ++_profileRequest;
    try {
      final latest = await ApiService.getProfile();
      if (mounted && request == _profileRequest) _updateAccount(latest);
    } catch (_) {
      // Keep the signed-in identity while offline.
    }
  }

  void _updateAccount(Map<String, dynamic> value) {
    _profileRequest++;
    setState(() => _account = {..._account, ...value});
  }

  static const _titles = ['Dashboard', 'My Batches', 'History', 'Profile'];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _select(int index) {
    if (_tab == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = index);
    _initialImage = null;
  }

  @override
  Widget build(BuildContext context) {
    final username = _account['username']?.toString().trim() ?? '';
    final avatar = _account['avatar_image'] as String?;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      resizeToAvoidBottomInset: true,
      bottomNavigationBar: MobileBottomNav(
        currentIndex: _tab,
        onDestinationSelected: _select,
        onCameraPressed: _camera,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: context.lightMode ? [Colors.white, Color(0xFFF5F8FC)] : [_mobileBg, Color(0xFF0D2C78), Color(0xFF25479B)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Container(
                height: 68,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: context.lightMode ? Colors.white : _mobileBg,
                  border: Border(bottom: BorderSide(color: context.lightMode ? Colors.black : Colors.white12)),
                ),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/images/app_icon.png',
                      width: 76,
                      height: 52,
                    ),
                    Container(
                      width: 1,
                      height: 26,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      color: context.lightMode ? Colors.black : Colors.white30,
                    ),
                    Expanded(
                      child: Text(
                        _titles[_tab],
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.screenInk,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => _select(3),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.only(left: 6),
                            minimumSize: const Size(48, 48),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  username.isEmpty ? (_account['full_name']?.toString() ?? 'Profile') : username,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: context.screenInk),
                                ),
                              ),
                              const SizedBox(width: 6),
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: context.screenSurface,
                                backgroundImage: avatar == null || avatar.isEmpty ? null : MemoryImage(base64Decode(avatar)),
                                child: avatar == null || avatar.isEmpty ? Icon(Icons.person_outline, color: context.screenInk) : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: switch (_tab) {
                      0 => SizedBox.expand(
                        child: WebDashboardScreen(
                          inspectionOnly: true,
                          batchRevision: _batchRevision,
                          initialImage: _initialImage,
                          onSeeAll: () => _select(1),
                        ),
                      ),
                      1 => const WebMyBatchesScreen(),
                      2 => const WebHistoryScreen(),
                      _ => WebProfileScreen(
                        account: _account,
                        onUpdated: _updateAccount,
                        onLogout: _logout,
                        onAccountDeleted: _returnToLogin,
                        onOpenAdmin: _openAdmin,
                      ),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openAdmin() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: const Text('Admin Panel'),
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          foregroundColor: Colors.white,
        ),
        body: const SafeArea(
          child: Padding(padding: EdgeInsets.all(12), child: WebAdminPanelScreen()),
        ),
      ),
    ));
  }

  Future<void> _camera() async {
    final bytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(builder: (_) => const CameraCaptureScreen()),
    );
    if (!mounted) return;
    setState(() => _batchRevision++);
    if (bytes != null) _inspect(PickedWebImage(name: 'Camera photo.jpg', bytes: bytes));
  }

  void _inspect(PickedWebImage image) => setState(() {
    _tab = 0;
    _initialImage = image;
  });

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: context.screenSurface,
        title: const Text('Log out?'),
        content: const Text('Return to the guest page on this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _returnToLogin();
  }

  Future<void> _returnToLogin() async {
    await ApiService.clearSession();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }
}
