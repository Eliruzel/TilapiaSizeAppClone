import 'package:flutter/material.dart';

import '../../theme/web_colors.dart';

class WebSidebar extends StatelessWidget {
  const WebSidebar({
    super.key,
    required this.compact,
    required this.selectedIndex,
    required this.onNavigate,
    required this.isAdmin,
  });

  final bool compact;
  final int selectedIndex;
  final ValueChanged<int> onNavigate;
  final bool isAdmin;

  static const _destinations = [
    (label: 'Dashboard', icon: Icons.dashboard_outlined),
    (label: 'My Batches', icon: Icons.layers_outlined),
    (label: 'History', icon: Icons.history),
    (label: 'Profile', icon: Icons.person_outline),
  ];

  @override
  Widget build(BuildContext context) {
    final destinations = [
      ..._destinations,
      if (isAdmin)
        (label: 'Admin Panel', icon: Icons.admin_panel_settings_outlined),
    ];
    return Container(
      width: compact ? 76 : 264,
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16, vertical: 22),
      decoration: const BoxDecoration(
        color: WebColors.background,
        border: Border(right: BorderSide(color: Colors.white12)),
      ),
      child: Column(
        children: [
          Image.asset(
            'assets/images/app_icon.png',
            width: compact ? 50 : 150,
            height: 56,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 24),
          for (var i = 0; i < destinations.length; i++) ...[
            _navItem(context, i, destinations[i]),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          if (!compact)
            const Text(
              'Tilapia Size',
              style: TextStyle(color: WebColors.muted, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _navItem(
    BuildContext context,
    int index,
    ({String label, IconData icon}) item,
  ) {
    final active = selectedIndex == index;
    return Tooltip(
      message: compact ? item.label : '',
      child: Material(
        color: active
            ? Colors.white.withValues(alpha: .14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => onNavigate(index),
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 46,
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (!compact) const SizedBox(width: 14),
                Icon(
                  item.icon,
                  size: 21,
                  color: active ? WebColors.accent : Colors.white,
                ),
                if (!compact) ...[
                  const SizedBox(width: 14),
                  Text(
                    item.label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
