import 'package:flutter/material.dart';

/// Colors from the web dashboard reference.
abstract final class WebColors {
  static const background = Color(0xFF051A52);
  static const surface = Color(0xFF0B2A75);
  static const card = Color(0xFF1F4496);
  static const accent = Color(0xFF2BB3C0);
  static const muted = Color(0xFFD4DFF6);
  static const completed = Color(0xFF5FD3A0);
  static const review = Color(0xFFFFC857);
}

extension ScreenPalette on BuildContext {
  bool get lightMode => Theme.of(this).brightness == Brightness.light;
  Color get screenInk => lightMode ? const Color(0xFF14254B) : Colors.white;
  Color get screenMuted => lightMode ? const Color(0xFF495B75) : WebColors.muted;
  Color get screenSurface => lightMode ? Colors.white : WebColors.surface;
  Color get screenCard => lightMode ? const Color(0xFFE0EBF6) : WebColors.card;
  Color get screenAccent => lightMode ? const Color(0xFF006C78) : WebColors.accent;
  Color get screenReview => lightMode ? const Color(0xFF875800) : WebColors.review;
  Color get screenCompleted => lightMode ? const Color(0xFF126641) : WebColors.completed;
}
