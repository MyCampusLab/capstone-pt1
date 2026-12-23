import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';

class BookingStepperHeader extends StatelessWidget {
  const BookingStepperHeader({
    required this.currentStep,
    required this.onStepTap,
    super.key,
  });

  final int currentStep;
  final ValueChanged<int> onStepTap;

  static const List<String> _labels = ['Layanan', 'Kapster', 'Jadwal'];

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.reduceMotion(context);
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    final isNarrow = MediaQuery.sizeOf(context).width < 360;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isNarrow ? 10 : 16, vertical: 6),
      decoration: BoxDecoration(
        color: context.appSurface,
        border: Border(bottom: BorderSide(color: context.appBorder)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _labels.length; i++) ...[
            if (i > 0)
              AnimatedContainer(
                duration: animDuration,
                curve: AppMotion.customerCurve,
                width: isNarrow ? 10 : 16,
                height: 2,
                margin: EdgeInsets.symmetric(horizontal: isNarrow ? 2 : 4),
                color: i <= currentStep ? AppColors.primary : context.appBorder,
              ),
            Flexible(
              child: _StepDot(
                index: i,
                label: _labels[i],
                isActive: i == currentStep,
                isCompleted: i < currentStep,
                onTap: i < currentStep
                    ? () {
                        unawaited(HapticFeedback.selectionClick());
                        onStepTap(i);
                      }
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({
    required this.index,
    required this.label,
    required this.isActive,
    required this.isCompleted,
    this.onTap,
  });

  final int index;
  final String label;
  final bool isActive;
  final bool isCompleted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.reduceMotion(context);
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
    final bg = (isActive || isCompleted) ? AppColors.primary : context.appSurfaceElevated;
    final fg = (isActive || isCompleted) ? context.appOnAccent : AppColors.textMuted;
    final border = (isActive || isCompleted) ? AppColors.primary : context.appBorder;

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: animDuration,
            curve: AppMotion.customerCurve,
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(color: border),
            ),
            alignment: Alignment.center,
            child: isCompleted
                ? Icon(Icons.check_rounded, size: 14, color: fg)
                : Text(
                    '${index + 1}',
                    style: AppTypography.microBadge.copyWith(
                      fontFamily: AppTypography.monoFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: fg,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.helper.copyWith(
                color: isActive
                    ? AppColors.primaryLight
                    : (isCompleted ? AppColors.textPrimary : AppColors.textMuted),
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return Semantics(
        selected: isActive,
        label: 'Langkah ${index + 1}: $label',
        child: ExcludeSemantics(child: content),
      );
    }
    return Semantics(
      button: true,
      selected: isActive,
      label: 'Kembali ke langkah ${index + 1}: $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        child: ExcludeSemantics(child: content),
      ),
    );
  }
}
