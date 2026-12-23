import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';

class BookingTimelineCard extends StatelessWidget {
  const BookingTimelineCard({
    required this.steps,
    super.key,
  });

  final List<BookingTimelineStep> steps;

  Color _dotColor(TimelineStepState state) => switch (state) {
        TimelineStepState.completed => AppColors.success,
        TimelineStepState.active => AppColors.primary,
        TimelineStepState.danger => AppColors.danger,
        TimelineStepState.pending => AppColors.border,
      };

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Linimasa Status', style: AppTypography.cardTitle),
          const SizedBox(height: 14),
          for (var i = 0; i < steps.length; i++)
            _TimelineRow(
              step: steps[i],
              dotColor: _dotColor(steps[i].state),
              isLast: i == steps.length - 1,
            ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.step,
    required this.dotColor,
    required this.isLast,
  });

  final BookingTimelineStep step;
  final Color dotColor;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final isMuted = step.state == TimelineStepState.pending;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                const SizedBox(height: 3),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: step.state == TimelineStepState.active
                        ? Border.all(color: AppColors.primaryLight, width: 2.5)
                        : null,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: step.state == TimelineStepState.completed
                          ? AppColors.success.withValues(alpha: 0.45)
                          : AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        step.title,
                        style: AppTypography.body.copyWith(
                          color: isMuted ? AppColors.textMuted : AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (step.timestamp != null)
                        Text(
                          formatTimeWib(step.timestamp!),
                          style: AppTypography.monoMetric.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    step.subtitle,
                    style: AppTypography.helper.copyWith(
                      color: isMuted ? AppColors.textMuted : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
