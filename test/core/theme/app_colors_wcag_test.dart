import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

double _relativeLuminance(Color c) {
  double linearize(double channel) =>
      channel <= 0.03928 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

  final r = linearize(c.r);
  final g = linearize(c.g);
  final b = linearize(c.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('AppColors WCAG 2.1 AA contrast', () {
    test('primary text pairs exceed 4.5:1 on background and surface', () {
      expect(_contrastRatio(AppColors.textPrimary, AppColors.background), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textPrimary, AppColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textSecondary, AppColors.background), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textSecondary, AppColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textMuted, AppColors.background), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textMuted, AppColors.surface), greaterThanOrEqualTo(4.5));
    });

    test('CTA dark text on gold primary and light gold exceeds 7:1 AAA', () {
      expect(_contrastRatio(AppColors.background, AppColors.primary), greaterThanOrEqualTo(7.0));
      expect(_contrastRatio(AppColors.primaryLight, AppColors.background), greaterThanOrEqualTo(7.0));
    });

    test('onError and badge danger/info foregrounds pass WCAG 2.1 AA >= 4.5:1', () {
      expect(_contrastRatio(AppColors.background, AppColors.danger), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(const Color(0xFFF87171), AppColors.surfaceElevated), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(const Color(0xFF60A5FA), AppColors.surfaceElevated), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textMuted, AppColors.surfaceElevated), greaterThanOrEqualTo(4.5));
    });
  });
}
