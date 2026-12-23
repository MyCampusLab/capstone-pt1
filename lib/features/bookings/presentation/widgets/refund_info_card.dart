import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';

class RefundInfoCard extends StatelessWidget {
  const RefundInfoCard({
    required this.booking,
    super.key,
    this.proofSignedUrl,
  });

  final CustomerBooking booking;
  final String? proofSignedUrl;

  (String label, AppBadgeTone tone) _badgeFor(String? status) => switch (status) {
        'requested' => ('MENUNGGU TINJAUAN', AppBadgeTone.warning),
        'approved' => ('REFUND DISETUJUI', AppBadgeTone.info),
        'completed' => ('DANA DIKIRIM', AppBadgeTone.success),
        'rejected' => ('REFUND DITOLAK', AppBadgeTone.danger),
        _ => ('PROSES REFUND', AppBadgeTone.warning),
      };

  Future<void> _openProofZoom(BuildContext context, String url) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: AppColors.background,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Center(
                child: AppNetworkImage(
                  url: url,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                tooltip: 'Tutup',
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: IconButton.styleFrom(backgroundColor: AppColors.surfaceElevated),
                icon: const Icon(Icons.close_rounded, color: AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (badgeLabel, badgeTone) = _badgeFor(booking.refundStatus);
    final preview = booking.previewRefundAmounts();
    final adminFee = booking.refundAdminFee ?? preview.adminFee;
    final refundNet = booking.refundAmount ?? preview.netRefund;
    final proofUrl = proofSignedUrl?.trim() ?? '';

    return AppCard(
      key: const Key('booking_refund_info_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              const Text('Informasi Refund 10%', style: AppTypography.cardTitle),
              AppStatusBadge(label: badgeLabel, tone: badgeTone, compact: true, showDot: true),
            ],
          ),
          const SizedBox(height: 12),
          if (booking.refundStatus != 'rejected') ...[
            _RefundRow(label: 'Total Dibayar', value: formatRupiah(booking.effectiveTotalAmount)),
            const SizedBox(height: 6),
            _RefundRow(
              label: 'Potongan Admin (10%)',
              value: '-${formatRupiah(adminFee)}',
              valueColor: AppColors.warning,
            ),
            const Divider(color: AppColors.border, height: 18),
            _RefundRow(
              label: 'Estimasi Dana Kembali',
              value: formatRupiah(refundNet),
              valueColor: AppColors.success,
              bold: true,
            ),
          ] else
            Text(
              'Pengajuan refund ditolak oleh pihak barbershop. Tiket Anda kembali aktif.',
              style: AppTypography.body.copyWith(color: AppColors.textSecondary),
            ),
          if (booking.cancellationReason != null) ...[
            const SizedBox(height: 10),
            Text(
              'Alasan Anda: ${booking.cancellationReason}',
              style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (booking.refundNote != null) ...[
            const SizedBox(height: 6),
            Text(
              'Catatan Admin: ${booking.refundNote}',
              style: AppTypography.helper.copyWith(color: AppColors.primaryLight),
            ),
          ],
          if (proofUrl.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Bukti Pengembalian Dana (ketuk untuk zoom):',
              style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Semantics(
              button: true,
              label: 'Buka pratinjau bukti pengembalian dana',
              child: InkWell(
                key: const Key('booking_refund_proof_thumb'),
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                onTap: () => _openProofZoom(context, proofUrl),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  child: AppNetworkImage(
                    url: proofUrl,
                    height: 160,
                    width: double.infinity,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RefundRow extends StatelessWidget {
  const _RefundRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppTypography.helper)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: AppTypography.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
