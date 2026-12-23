import 'package:flutter/material.dart';

class AppColors {
  const AppColors._();

  // Warm obsidian & brushed brass tokens (Customer flagship app).
  static const Color primary = Color(0xFFCFA76E);
  static const Color primaryLight = Color(0xFFE2C191);
  static const Color primaryDark = Color(0xFFA6824E);

  static const Color background = Color(0xFF0B0A09);
  static const Color surface = Color(0xFF161412);
  static const Color surfaceElevated = Color(0xFF221F1D);
  static const Color border = Color(0xFF332F2B);
  static const Color controlBorder = Color(0xFF47423D);

  // Cool carbon-steel operational tokens (Partner B2B app).
  static const Color partnerBackground = Color(0xFF0E1318);
  static const Color partnerSurface = Color(0xFF151C23);
  static const Color partnerSurfaceElevated = Color(0xFF1E2731);
  static const Color partnerBorder = Color(0xFF2A3644);
  static const Color partnerControlBorder = Color(0xFF3D4E60);

  static const Color textPrimary = Color(0xFFF7F4EE);
  static const Color textSecondary = Color(0xFFDBD6CE);
  static const Color textMuted = Color(0xFF9C968D);

  static const Color success = Color(0xFF10B981);
  static const Color successSurface = Color(0xFF052E16);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningSurface = Color(0xFF451A03);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerText = Color(0xFFF87171);
  // Dark red keeps textPrimary (#F7F4EE) at 5.89:1 contrast (WCAG AA >= 4.5:1).
  static const Color dangerSolid = Color(0xFFB91C1C);
  static const Color info = Color(0xFF3B82F6);
  static const Color infoText = Color(0xFF60A5FA);

  // Light-paper QR/QRIS ink tokens (always rendered on Colors.white).
  static const Color qrInk = Color(0xFF0C0A09);
  static const Color qrInkMuted = Color(0xFF57534E);
  static const Color qrDangerInk = Color(0xFF991B1B);

  static const Color activeTicketBg = Color(0xFF1E1913);
  static const Color splashBackground = Color(0xFF0B0A09);
}

extension AppSurfaceColors on BuildContext {
  Color get appBackground => Theme.of(this).scaffoldBackgroundColor;
  Color get appSurface => Theme.of(this).colorScheme.surface;
  Color get appSurfaceElevated => Theme.of(this).colorScheme.surfaceContainerHighest;
  Color get appBorder => Theme.of(this).colorScheme.outline;
  Color get appControlBorder => Theme.of(this).colorScheme.outlineVariant;
  Color get appOnAccent => Theme.of(this).colorScheme.onPrimary;
  Color get appHighlightSurface =>
      Color.alphaBlend(AppColors.primary.withValues(alpha: 0.08), appSurface);
}
