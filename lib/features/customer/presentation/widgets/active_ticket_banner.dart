import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';

class ActiveTicketBanner extends StatelessWidget {
  const ActiveTicketBanner({
    required this.ticket,
    required this.now,
    required this.onTap,
    super.key,
  });

  final ActiveTicket ticket;
  final DateTime now;
  final VoidCallback onTap;

  (String label, AppBadgeTone tone) _urgencyBadge(CheckInUrgency urgency) =>
      switch (urgency) {
        CheckInUrgency.awaitingPayment => ('BELUM BAYAR', AppBadgeTone.warning),
        CheckInUrgency.paymentVerification => ('MENUNGGU VERIFIKASI', AppBadgeTone.info),
        CheckInUrgency.cancellationPending => ('MENUNGGU REFUND', AppBadgeTone.danger),
        CheckInUrgency.upcoming => ('CHECK-IN H-10', AppBadgeTone.info),
        CheckInUrgency.checkInNow => ('WAKTUNYA CHECK-IN', AppBadgeTone.warning),
        CheckInUrgency.alreadyCheckedIn => (
            ticket.status == 'in_service' ? 'SEDANG DICUKUR' : 'SUDAH CHECK-IN',
            AppBadgeTone.success,
          ),
        CheckInUrgency.lateHold => ('LAPOR KASIR', AppBadgeTone.danger),
      };

  (String label, IconData icon) _ctaFor(CheckInUrgency urgency) => switch (urgency) {
        CheckInUrgency.awaitingPayment => ('Bayar Sekarang', Icons.qr_code_scanner_rounded),
        CheckInUrgency.paymentVerification => ('Lihat Detail', Icons.hourglass_top_rounded),
        CheckInUrgency.cancellationPending => ('Lihat Detail', Icons.receipt_long_rounded),
        _ => ('QR Check-in', Icons.qr_code_2_rounded),
      };

  @override
  Widget build(BuildContext context) {
    final urgency = ticket.urgencyAt(now);
    final (badgeLabel, badgeTone) = _urgencyBadge(urgency);
    final (ctaLabel, ctaIcon) = _ctaFor(urgency);

    return AppCard(
      key: const Key('home_active_ticket_banner'),
      highlighted: true,
      radius: AppTheme.bannerRadius,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'TIKET',
                      style: AppTypography.microBadge.copyWith(
                        color: AppColors.background,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    ticket.ticketNumber,
                    style: AppTypography.tabularMetric.copyWith(
                      color: AppColors.primaryLight,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              AppStatusBadge(
                label: badgeLabel,
                tone: badgeTone,
                compact: true,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            ticket.tenantName,
            style: AppTypography.cardTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            '${ticket.barberName} (Kursi ${ticket.chairNumber}) • ${ticket.serviceName}',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${formatTimeWib(ticket.estimatedStartTime)} • ~${ticket.estimatedDuration} mnt',
                  style: AppTypography.helper.copyWith(
                    color: AppColors.textSecondary,
                    fontFeatures: AppTypography.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ctaIcon,
                      size: 16,
                      color: AppColors.background,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ctaLabel,
                      style: AppTypography.helper.copyWith(
                        color: AppColors.background,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
