import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import './mobile/screens/guest/landing_screen.dart';
import './mobile/screens/farmer/farmer_dashboard.dart';
import './theme/mobile_theme.dart';
import './theme/web_theme.dart';

import 'package:flutter/foundation.dart';

import './mobile/screens/auth/login.dart';
import './website/screens/farmer_dashboard.dart';

class TilapiaSizeApp extends StatefulWidget {
  final Map<String, dynamic>? restoredAccount;

  const TilapiaSizeApp({super.key, this.restoredAccount});

  @override
  State<TilapiaSizeApp> createState() => _TilapiaSizeAppState();
}

class _TilapiaSizeAppState extends State<TilapiaSizeApp> {
  static const _storage = FlutterSecureStorage();
  ThemeMode _mode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _restore();
  }

  Future<void> _restore() async {
    try {
      final value = await _storage.read(key: 'mobile_theme');
      if (mounted && value != null) {
        setState(() => _mode = value == 'light' ? ThemeMode.light : ThemeMode.system);
      }
    } catch (_) {
      // Use the system setting if no preference is available.
    }
  }

  Future<void> _selectMode(ThemeMode mode) async {
    setState(() => _mode = mode);
    await _storage.write(key: 'mobile_theme', value: mode.name);
  }

  @override
  Widget build(BuildContext context) {
    final isNativeMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    final restoredAccount = widget.restoredAccount;
    return MaterialApp(
      title: 'TilapiaSize',
      debugShowCheckedModeBanner: false,

      builder: (context, child) => isNativeMobile
          ? ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(top: false, left: false, right: false, child: MobileAppearance(mode: _mode, onChanged: _selectMode, child: child!)),
            )
          : child!,

      // Main app theme.
      theme: isNativeMobile ? MobileTheme.light : WebTheme.data,
      darkTheme: isNativeMobile ? MobileTheme.data : WebTheme.data,
      themeMode: isNativeMobile ? _mode : ThemeMode.dark,

      // Starting screen.
      home: isNativeMobile
          ? restoredAccount == null
                ? const LoginScreen()
                : MobileFarmerDashboard(account: restoredAccount)
          : kIsWeb && restoredAccount != null
          ? WebFarmerDashboard(account: restoredAccount)
          : const LandingScreen(),
    );
  }
}
