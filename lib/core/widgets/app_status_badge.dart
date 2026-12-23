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

  (Color fg, Color bg, Color border) _palette(BuildContext context) => switch (tone) {
        AppBadgeTone.primary => (
            AppColors.primaryLight,
            AppColors.primary.withValues(alpha: 0.14),
            AppColors.primary.withValues(alpha: 0.45),
          ),
        AppBadgeTone.success => (
            AppColors.success,
            AppColors.success.withValues(alpha: 0.14),
            AppColors.success.withValues(alpha: 0.45),
          ),
        AppBadgeTone.warning => (
            AppColors.warning,
            AppColors.warning.withValues(alpha: 0.14),
            AppColors.warning.withValues(alpha: 0.45),
          ),
        AppBadgeTone.danger => (
            AppColors.dangerText,
            AppColors.danger.withValues(alpha: 0.14),
            AppColors.danger.withValues(alpha: 0.45),
          ),
        AppBadgeTone.info => (
            AppColors.infoText,
            AppColors.info.withValues(alpha: 0.14),
            AppColors.info.withValues(alpha: 0.45),
          ),
        AppBadgeTone.neutral => (
            AppColors.textSecondary,
            context.appSurfaceElevated,
            context.appBorder,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = _palette(context);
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
        borderRadius: BorderRadius.circular(
          compact ? AppTheme.chipRadius : AppTheme.pillRadius,
        ),
        border: Border.all(color: border),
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
                boxShadow: [
                  BoxShadow(
                    color: fg.withValues(alpha: 0.55),
                    blurRadius: 6,
                  ),
                ],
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
