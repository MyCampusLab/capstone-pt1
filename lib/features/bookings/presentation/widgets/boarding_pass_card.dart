import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';

class BoardingPassCard extends StatelessWidget {
  const BoardingPassCard({
    required this.booking,
    required this.nowUtc,
    super.key,
  });

  final CustomerBooking booking;
  final DateTime nowUtc;

  (String label, AppBadgeTone tone) _statusBadge() {
    if (booking.status == 'waiting') {
      if (booking.isPaymentProofSubmitted) return ('MENUNGGU VERIFIKASI', AppBadgeTone.info);
      if (booking.isPaymentRejected) return ('BUKTI DITOLAK', AppBadgeTone.danger);
      if (booking.isUnpaidExpiredAt(nowUtc)) return ('KADALUARSA', AppBadgeTone.danger);
      return ('BELUM BAYAR', AppBadgeTone.warning);
    }
    return switch (booking.status) {
      'checked_in' => booking.arrivedAt != null
          ? ('SUDAH CHECK-IN', AppBadgeTone.success)
          : ('TERJADWAL', AppBadgeTone.primary),
      'on_hold' => ('DIALIHKAN SEMENTARA', AppBadgeTone.danger),
      'cancellation_requested' => ('PROSES REFUND', AppBadgeTone.warning),
      'in_service' => ('SEDANG DICUKUR', AppBadgeTone.info),
      'completed' => ('SELESAI', AppBadgeTone.success),
      _ => ('DIBATALKAN', AppBadgeTone.danger),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (badgeLabel, badgeTone) = _statusBadge();
    String dateLabel;
    try {
      dateLabel = formatIndonesianDateLong(booking.queueDate);
    } on FormatException {
      dateLabel = booking.queueDate;
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.sheetRadius),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    AppStatusBadge(
                      label: badgeLabel,
                      tone: badgeTone,
                      compact: true,
                      showDot: true,
                    ),
                    Text(
                      booking.isSmartDispatch ? 'Smart Dispatch' : 'Kapster Favorit',
                      style: AppTypography.helper.copyWith(
                        color: AppColors.primaryLight,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(booking.tenantName, style: AppTypography.sectionTitle),
                if (booking.tenantAddress != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    booking.tenantAddress!,
                    style: AppTypography.helper,
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('NOMOR TIKET', style: AppTypography.microBadge),
                        const SizedBox(height: 2),
                        Text(
                          booking.ticketNumber,
                          style: AppTypography.monoDisplay.copyWith(
                            fontSize: 30,
                            color: AppColors.primaryLight,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          dateLabel,
                          style: AppTypography.helper.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatTimeWib(booking.estimatedStartTime),
                          style: AppTypography.sectionTitle.copyWith(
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

          // Boarding-pass perforation divider with side notches
          SizedBox(
            height: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18),
                  child: CustomPaint(
                    size: Size(double.infinity, 1),
                    painter: _DashedLinePainter(color: AppColors.border),
                  ),
                ),
                Positioned(
                  left: -12,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  right: -12,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ClipOval(
                      child: AppNetworkImage(
                        url: booking.barberAvatarUrl,
                        width: 48,
                        height: 48,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            booking.barberName,
                            style: AppTypography.cardTitle,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Kursi #${booking.chairNumber} • Est. ~${booking.estimatedDuration} menit',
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
                const Divider(color: AppColors.border, height: 24),
                _DetailRow(label: 'Layanan Utama', value: booking.serviceName),
                for (final addon in booking.additionalServices) ...[
                  const SizedBox(height: 6),
                  _DetailRow(
                    label: '+ ${addon.name}',
                    value: formatRupiah(addon.price),
                    tabular: true,
                  ),
                ],
                if (booking.notes != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                    ),
                    child: Text(
                      'Catatan: ${booking.notes}',
                      style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                ],
                const Divider(color: AppColors.border, height: 24),
                _DetailRow(label: 'Metode Bayar', value: booking.paymentMethod.displayLabel),
                if (booking.uniqueCode > 0) ...[
                  const SizedBox(height: 6),
                  _DetailRow(
                    label: 'Kode Unik',
                    value: '+Rp ${booking.uniqueCode}',
                    valueColor: AppColors.success,
                    tabular: true,
                  ),
                ],
                const SizedBox(height: 8),
                _DetailRow(
                  label: 'Total Tagihan',
                  value: formatRupiah(booking.effectiveTotalAmount),
                  valueColor: AppColors.primaryLight,
                  bold: true,
                  tabular: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
    this.tabular = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: Text(label, style: AppTypography.helper),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    const dashWidth = 7.0;
    const dashSpace = 5.0;
    var startX = 0.0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, size.height / 2),
        Offset((startX + dashWidth).clamp(0, size.width), size.height / 2),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
