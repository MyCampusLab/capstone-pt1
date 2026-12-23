import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

double _relativeLuminance(Color c) {
  double linearize(double channel) =>
      channel <= 0.04045 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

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
  const allSurfaces = <String, Color>{
    'background': AppColors.background,
    'surface': AppColors.surface,
    'surfaceElevated': AppColors.surfaceElevated,
    'activeTicketBg': AppColors.activeTicketBg,
    'partnerBackground': AppColors.partnerBackground,
    'partnerSurface': AppColors.partnerSurface,
    'partnerSurfaceElevated': AppColors.partnerSurfaceElevated,
  };

  group('AppColors WCAG 2.1 AA contrast', () {
    test('primary, secondary, and muted text exceed 4.5:1 on Customer & Partner surfaces', () {
      for (final entry in allSurfaces.entries) {
        expect(
          _contrastRatio(AppColors.textPrimary, entry.value),
          greaterThanOrEqualTo(4.5),
          reason: 'textPrimary on ${entry.key}',
        );
        expect(
          _contrastRatio(AppColors.textSecondary, entry.value),
          greaterThanOrEqualTo(4.5),
          reason: 'textSecondary on ${entry.key}',
        );
        expect(
          _contrastRatio(AppColors.textMuted, entry.value),
          greaterThanOrEqualTo(4.5),
          reason: 'textMuted on ${entry.key}',
        );
      }
    });

    test('CTA dark text on brushed brass primary and light brass exceeds 7:1 AAA', () {
      expect(_contrastRatio(AppColors.background, AppColors.primary), greaterThanOrEqualTo(7.0));
      expect(_contrastRatio(AppColors.partnerBackground, AppColors.primary), greaterThanOrEqualTo(7.0));
      expect(_contrastRatio(AppColors.primaryLight, AppColors.background), greaterThanOrEqualTo(7.0));
      expect(_contrastRatio(AppColors.primaryLight, AppColors.partnerBackground), greaterThanOrEqualTo(7.0));
    });

    test('semantic danger and info text tokens pass AA >= 4.5:1 on dark and tinted surfaces', () {
      for (final elevated in <Color>[AppColors.surfaceElevated, AppColors.partnerSurfaceElevated]) {
        final dangerBadgeBg = Color.alphaBlend(
          AppColors.danger.withValues(alpha: 0.14),
          elevated,
        );
        final infoBadgeBg = Color.alphaBlend(
          AppColors.info.withValues(alpha: 0.14),
          elevated,
        );

        expect(_contrastRatio(AppColors.dangerText, elevated), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(AppColors.dangerText, dangerBadgeBg), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(AppColors.infoText, elevated), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(AppColors.infoText, infoBadgeBg), greaterThanOrEqualTo(4.5));
      }

      final infoWellBg = Color.alphaBlend(
        AppColors.info.withValues(alpha: 0.16),
        AppColors.activeTicketBg,
      );
      expect(_contrastRatio(AppColors.dangerText, AppColors.activeTicketBg), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.infoText, AppColors.activeTicketBg), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.infoText, infoWellBg), greaterThanOrEqualTo(4.5));
    });

    test('primary, success, and warning badge foregrounds pass AA >= 4.5:1 on 0.14 tinted surfaces', () {
      for (final elevated in <Color>[AppColors.surfaceElevated, AppColors.partnerSurfaceElevated]) {
        final primaryBadgeBg = Color.alphaBlend(
          AppColors.primary.withValues(alpha: 0.14),
          elevated,
        );
        final successBadgeBg = Color.alphaBlend(
          AppColors.success.withValues(alpha: 0.14),
          elevated,
        );
        final warningBadgeBg = Color.alphaBlend(
          AppColors.warning.withValues(alpha: 0.14),
          elevated,
        );

        expect(_contrastRatio(AppColors.primaryLight, primaryBadgeBg), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(AppColors.success, successBadgeBg), greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(AppColors.warning, warningBadgeBg), greaterThanOrEqualTo(4.5));
      }
    });

    test('solid destructive button and onError pairs pass AA >= 4.5:1', () {
      expect(_contrastRatio(AppColors.textPrimary, AppColors.dangerSolid), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.background, AppColors.danger), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.partnerBackground, AppColors.danger), greaterThanOrEqualTo(4.5));
    });

    test('Partner onAccent pairs, highlightSurface, and disabled ElevatedButton pass AA >= 4.5:1', () {
      expect(_contrastRatio(AppColors.partnerBackground, AppColors.success), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.partnerBackground, AppColors.warning), greaterThanOrEqualTo(4.5));

      final partnerHighlight = Color.alphaBlend(
        AppColors.primary.withValues(alpha: 0.08),
        AppColors.partnerSurface,
      );
      expect(_contrastRatio(AppColors.textPrimary, partnerHighlight), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textSecondary, partnerHighlight), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textMuted, partnerHighlight), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.dangerText, partnerHighlight), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.infoText, partnerHighlight), greaterThanOrEqualTo(4.5));

      expect(_contrastRatio(AppColors.textMuted, AppColors.surfaceElevated), greaterThanOrEqualTo(4.5));
      expect(
        _contrastRatio(AppColors.textMuted, AppColors.partnerSurfaceElevated),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('semantic banner surfaces and light-paper QR ink pairs pass AA >= 4.5:1', () {
      expect(_contrastRatio(AppColors.success, AppColors.successSurface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textPrimary, AppColors.successSurface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.warning, AppColors.warningSurface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.textPrimary, AppColors.warningSurface), greaterThanOrEqualTo(4.5));

      expect(_contrastRatio(AppColors.qrInk, Colors.white), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.qrInkMuted, Colors.white), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(AppColors.qrDangerInk, Colors.white), greaterThanOrEqualTo(4.5));
    });
  });
}
