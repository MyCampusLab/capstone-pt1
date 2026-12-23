import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_card.dart';
import 'package:geges_smartbarber/core/widgets/app_status_badge.dart';

class AdminQueueCard extends StatelessWidget {
  const AdminQueueCard({
    required this.ticketNumber,
    required this.customerName,
    required this.serviceSummary,
    required this.barberName,
    required this.statusLabel,
    required this.statusTone,
    super.key,
    this.estimatedMinutes,
    this.reservationId,
    this.onTap,
    this.trailingAction,
  });

  final String ticketNumber;
  final String customerName;
  final String serviceSummary;
  final String barberName;
  final String statusLabel;
  final AppBadgeTone statusTone;
  final int? estimatedMinutes;
  final String? reservationId;
  final VoidCallback? onTap;
  final Widget? trailingAction;

  static String safeShortId(String? id) {
    final trimmed = id?.trim() ?? '';
    if (trimmed.isEmpty) return '-';
    return trimmed.length <= 8 ? trimmed.toUpperCase() : trimmed.substring(0, 8).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppTheme.bannerRadius,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                ),
                child: Text(
                  ticketNumber,
                  style: AppTypography.tabularMetric.copyWith(
                    color: context.appOnAccent,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cardTitle,
                ),
              ),
              AppStatusBadge(
                label: statusLabel,
                tone: statusTone,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            serviceSummary,
            style: AppTypography.body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.content_cut_rounded, size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  barberName,
                  style: AppTypography.helper,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (estimatedMinutes != null) ...[
                Text(
                  '~$estimatedMinutes mnt',
                  style: AppTypography.helper.copyWith(
                    color: AppColors.primaryLight,
                    fontFeatures: AppTypography.tabular,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              if (reservationId != null)
                Text(
                  '#${safeShortId(reservationId)}',
                  style: AppTypography.helper.copyWith(
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
            ],
          ),
          if (trailingAction != null) ...[
            const SizedBox(height: 12),
            trailingAction!,
          ],
        ],
      ),
    );
  }
}
