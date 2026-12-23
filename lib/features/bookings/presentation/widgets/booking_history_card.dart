import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';

class BookingHistoryCard extends StatelessWidget {
  const BookingHistoryCard({
    required this.booking,
    required this.nowUtc,
    required this.onTap,
    super.key,
    this.onPayNow,
    this.onRate,
  });

  final CustomerBooking booking;
  final DateTime nowUtc;
  final VoidCallback onTap;
  final VoidCallback? onPayNow;
  final VoidCallback? onRate;

  (String day, String month) _dateParts() {
    try {
      final noon = parseJakartaDateNoonUtc(booking.queueDate);
      return (noon.day.toString().padLeft(2, '0'), shortIndonesianMonth(noon.month).toUpperCase());
    } on FormatException {
      return ('--', '---');
    }
  }

  (String label, AppBadgeTone tone) _statusBadge() {
    if (booking.status == 'waiting') {
      if (booking.isPaymentProofSubmitted) {
        return ('Verifikasi', AppBadgeTone.info);
      }
      if (booking.isPaymentRejected) {
        return ('Ditolak', AppBadgeTone.danger);
      }
      if (booking.isUnpaidExpiredAt(nowUtc)) {
        return ('Kadaluarsa', AppBadgeTone.danger);
      }
      return ('Belum Bayar', AppBadgeTone.warning);
    }
    return switch (booking.status) {
      'checked_in' => booking.arrivedAt != null
          ? ('Sudah Check-In', AppBadgeTone.success)
          : ('Terjadwal', AppBadgeTone.primary),
      'on_hold' => ('Ditunda', AppBadgeTone.danger),
      'cancellation_requested' => ('Proses Refund', AppBadgeTone.warning),
      'in_service' => ('Sedang Dicukur', AppBadgeTone.info),
      'completed' => ('Selesai', AppBadgeTone.success),
      _ => ('Dibatalkan', AppBadgeTone.danger),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (dayStr, monthStr) = _dateParts();
    final (badgeLabel, badgeTone) = _statusBadge();
    final showPayBtn = booking.canPayNowAt(nowUtc) && onPayNow != null;
    final showH10Badge = booking.canShowQrCheckIn && booking.arrivedAt == null;

    return TactileScale(
      child: AppCard(
        key: Key('booking_card_${booking.id}'),
        highlighted: booking.status == 'in_service' || showPayBtn,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Tier 1: Date badge, shop name, ticket, status pill
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        dayStr,
                        style: AppTypography.monoMetric.copyWith(
                          color: AppColors.primaryLight,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          monthStr,
                          maxLines: 1,
                          style: AppTypography.microBadge.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        booking.tenantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cardTitle,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(AppTheme.microRadius),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              booking.ticketNumber,
                              style: AppTypography.microBadge.copyWith(
                                fontFamily: AppTypography.monoFamily,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ),
                          AppStatusBadge(
                            label: badgeLabel,
                            tone: badgeTone,
                            compact: true,
                            showDot: true,
                          ),
                          if (showH10Badge)
                            const AppStatusBadge(
                              label: 'H-10',
                              tone: AppBadgeTone.info,
                              compact: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(color: AppColors.border, height: 22),

            // Tier 2: Barber avatar, name/chair, service summary, WIB time
            Row(
              children: [
                ClipOval(
                  child: AppNetworkImage(
                    url: booking.barberAvatarUrl,
                    width: 40,
                    height: 40,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${booking.barberName} (Kursi #${booking.chairNumber})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${booking.serviceSummary} • ${formatTimeWib(booking.estimatedStartTime)} • ~${booking.estimatedDuration} mnt',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textSecondary,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Tier 3: Gold price + contextual CTA
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Text(
                  formatRupiah(booking.effectiveTotalAmount),
                  style: AppTypography.monoMetric.copyWith(
                    color: AppColors.primaryLight,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (showPayBtn)
                  ElevatedButton(
                    onPressed: onPayNow,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    child: Text(booking.isPaymentRejected ? 'Unggah Ulang' : 'Bayar'),
                  )
                else if (booking.canShowQrCheckIn)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.qr_code_2_rounded, color: AppColors.primaryLight, size: 18),
                      SizedBox(width: 4),
                      Text(
                        'QR Check-In',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryLight,
                        ),
                      ),
                    ],
                  )
                else if (booking.canSubmitRating && onRate != null)
                  OutlinedButton.icon(
                    onPressed: onRate,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      side: const BorderSide(color: AppColors.primary),
                      foregroundColor: AppColors.primaryLight,
                    ),
                    icon: const Icon(Icons.star_rounded, size: 16),
                    label: const Text('Beri Rating'),
                  )
                else if (booking.rating != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, color: AppColors.primary, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        '${booking.rating!.stars}/5',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.primaryLight,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
