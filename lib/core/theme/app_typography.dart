import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

class AppTypography {
  const AppTypography._();

  static const String displayFamily = 'BricolageGrotesque';
  static const String bodyFamily = 'PlusJakartaSans';
  static const String monoFamily = 'JetBrainsMono';

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontFamily: displayFamily,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    height: 1.18,
    letterSpacing: -0.45,
    color: AppColors.textPrimary,
  );

  static const TextStyle partnerDisplay = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 24,
    fontWeight: FontWeight.w800,
    height: 1.2,
    letterSpacing: -0.35,
    color: AppColors.textPrimary,
  );

  static const TextStyle wordmark = TextStyle(
    fontFamily: displayFamily,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.5,
    color: AppColors.textPrimary,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.2,
    color: AppColors.textPrimary,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: AppColors.textPrimary,
  );

  static const TextStyle cta = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
  );

  static const TextStyle body = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.5,
    color: AppColors.textSecondary,
  );

  static const TextStyle helper = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.38,
    color: AppColors.textMuted,
  );

  static const TextStyle microBadge = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.35,
  );

  static const TextStyle tabularMetric = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    fontFeatures: tabular,
    color: AppColors.textPrimary,
  );

  static const TextStyle monoMetric = TextStyle(
    fontFamily: monoFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.15,
    fontFeatures: tabular,
    color: AppColors.textPrimary,
  );

  static const TextStyle monoDisplay = TextStyle(
    fontFamily: monoFamily,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.3,
    fontFeatures: tabular,
    color: AppColors.textPrimary,
  );
}
