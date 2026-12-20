import 'package:flutter/material.dart';

class AppColors {
  const AppColors._();

  static const Color primary = Color(0xFFC3A47B);
  static const Color primaryLight = Color(0xFFD6BC97);
  static const Color primaryDark = Color(0xFFA68558);

  static const Color background = Color(0xFF0C0A09);
  static const Color surface = Color(0xFF1C1917);
  static const Color surfaceElevated = Color(0xFF292524);
  static const Color border = Color(0xFF44403C);

  static const Color textPrimary = Color(0xFFFAFAF9);
  static const Color textSecondary = Color(0xFFE7E5E4);
  static const Color textMuted = Color(0xFF9E9E9E);

  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerText = Color(0xFFF87171);
  static const Color dangerSolid = Color(0xFFB91C1C);
  static const Color info = Color(0xFF3B82F6);
  static const Color infoText = Color(0xFF60A5FA);

  static const Color activeTicketBg = Color(0xFF241E17);
  static const Color splashBackground = Color(0xFF000000);

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF2E2419),
      Color(0xFF1C1917),
    ],
  );
}
