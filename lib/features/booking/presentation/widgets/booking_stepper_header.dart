import 'package:flutter/material.dart';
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _labels.length; i++) ...[
            if (i > 0)
              Container(
                width: 16,
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: i <= currentStep ? AppColors.primary : AppColors.border,
              ),
            Flexible(
              child: _StepDot(
                index: i,
                label: _labels[i],
                isActive: i == currentStep,
                isCompleted: i < currentStep,
                onTap: i < currentStep ? () => onStepTap(i) : null,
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
    final bg = (isActive || isCompleted) ? AppColors.primary : AppColors.surfaceElevated;
    final fg = (isActive || isCompleted) ? AppColors.background : AppColors.textMuted;
    final border = (isActive || isCompleted) ? AppColors.primary : AppColors.border;

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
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

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.pillRadius),
      child: content,
    );
  }
}
