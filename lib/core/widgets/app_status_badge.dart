import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';

enum AppBadgeTone {
  primary,
  success,
  warning,
  danger,
  info,
  neutral,
}

class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge({
    required this.label,
    required this.tone,
    super.key,
    this.compact = false,
    this.showDot = false,
  });

  final String label;
  final AppBadgeTone tone;
  final bool compact;
  final bool showDot;

  (Color fg, Color bg) _palette(BuildContext context) => switch (tone) {
        AppBadgeTone.primary => (
            AppColors.primaryLight,
            AppColors.primary.withValues(alpha: 0.16),
          ),
        AppBadgeTone.success => (
            AppColors.success,
            AppColors.successSurface,
          ),
        AppBadgeTone.warning => (
            AppColors.warning,
            AppColors.warningSurface,
          ),
        AppBadgeTone.danger => (
            AppColors.dangerText,
            const Color(0xFF321010),
          ),
        AppBadgeTone.info => (
            AppColors.infoText,
            const Color(0xFF10243D),
          ),
        AppBadgeTone.neutral => (
            AppColors.textSecondary,
            context.appSurfaceElevated,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = _palette(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTheme.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: fg,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.microBadge.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
