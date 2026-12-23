import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

class PaymentStatusHeader extends StatelessWidget {
  const PaymentStatusHeader({
    required this.session,
    required this.nowUtc,
    super.key,
  });

  final PaymentSession session;
  final DateTime nowUtc;

  @override
  Widget build(BuildContext context) {
    if (session.isRefunded) {
      return AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              ),
              child: const Icon(
                Icons.assignment_return_rounded,
                color: AppColors.infoText,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppStatusBadge(
                    label: 'Direfund',
                    tone: AppBadgeTone.info,
                    compact: true,
                    showDot: true,
                  ),
                  const SizedBox(height: 8),
                  const Text('Pembayaran Direfund', style: AppTypography.cardTitle),
                  const SizedBox(height: 4),
                  Text(
                    session.cancellationReason ??
                        'Dana pembayaran untuk tiket ini telah diproses refund oleh admin.',
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (session.isAwaitingVerification) {
      return AppCard(
        highlighted: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              ),
              child: const Icon(
                Icons.hourglass_top_rounded,
                color: AppColors.infoText,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppStatusBadge(
                    label: 'Menunggu Verifikasi',
                    tone: AppBadgeTone.info,
                    compact: true,
                    showDot: true,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Bukti Terkirim — Menunggu Verifikasi',
                    style: AppTypography.cardTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Kasir sedang memeriksa bukti transfermu. Halaman ini diperbarui otomatis tanpa perlu keluar.',
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final isExpired = session.isExpiredAt(nowUtc);
    if (isExpired) {
      final isCancelled = session.isCancelled;
      final subtitle = isCancelled
          ? (session.cancellationReason ?? 'Reservasi ini telah dibatalkan.')
          : session.isRejected
              ? 'Batas waktu unggah ulang bukti sudah berakhir. Buat reservasi baru untuk memesan kembali.'
              : 'Batas waktu pembayaran 15 menit sudah berakhir. Buat reservasi baru untuk memesan kembali.';
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
        ),
        child: Column(
          children: [
            const Icon(Icons.timer_off_rounded, color: AppColors.danger, size: 36),
            const SizedBox(height: 8),
            Text(
              isCancelled ? 'Reservasi Dibatalkan' : 'Waktu Pembayaran Habis',
              textAlign: TextAlign.center,
              style: AppTypography.sectionTitle,
            ),
            const SizedBox(height: 6),
            const Text(
              '00:00',
              style: TextStyle(
                fontFamily: AppTypography.monoFamily,
                fontSize: 40,
                fontWeight: FontWeight.w700,
                height: 1.05,
                letterSpacing: 0.8,
                color: AppColors.danger,
                fontFeatures: AppTypography.tabular,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    if (session.isRejected) {
      final reason = session.rejectionReason?.trim();
      final showCountdown = session.needsCountdownAt(nowUtc);
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      const AppStatusBadge(
                        label: 'Bukti Ditolak',
                        tone: AppBadgeTone.danger,
                        compact: true,
                        showDot: true,
                      ),
                      if (showCountdown)
                        AppStatusBadge(
                          label:
                              'Batas unggah ulang: ${PaymentSession.formatCountdown(session.remainingDuration(nowUtc))}',
                          tone: AppBadgeTone.warning,
                          compact: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Bukti Ditolak — Unggah Ulang',
                    style: AppTypography.cardTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reason != null && reason.isNotEmpty
                        ? 'Alasan kasir: $reason\nSegera unggah ulang foto bukti yang jelas sebelum slot antrean ditutup.'
                        : 'Nominal atau gambar bukti belum sesuai. Segera unggah ulang foto bukti yang lebih jelas.',
                    style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final remaining = session.remainingDuration(nowUtc);
    final isUrgent = session.expiresAt != null && PaymentSession.isCountdownUrgent(remaining);
    final timerColor = isUrgent ? AppColors.danger : AppColors.primaryLight;

    return AppCard(
      highlighted: true,
      child: Column(
        children: [
          AppStatusBadge(
            label: isUrgent ? 'Segera Bayar' : 'Menunggu Pembayaran',
            tone: isUrgent ? AppBadgeTone.danger : AppBadgeTone.warning,
            compact: true,
            showDot: true,
          ),
          const SizedBox(height: 10),
          Text(
            'Selesaikan pembayaran dalam',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            session.expiresAt != null ? PaymentSession.formatCountdown(remaining) : '--:--',
            style: TextStyle(
              fontFamily: AppTypography.monoFamily,
              fontSize: 40,
              fontWeight: FontWeight.w700,
              height: 1.05,
              letterSpacing: 0.8,
              color: timerColor,
              fontFeatures: AppTypography.tabular,
            ),
          ),
          if (session.expiresAt != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              child: LinearProgressIndicator(
                value: (remaining.inSeconds / 900).clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: context.appSurfaceElevated,
                valueColor: AlwaysStoppedAnimation<Color>(timerColor),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            isUrgent
                ? 'Kurang dari 5 menit tersisa sebelum slot antrean dilepas otomatis.'
                : 'Slot kursi diamankan sementara selama batas bayar 15 menit.',
            textAlign: TextAlign.center,
            style: AppTypography.helper.copyWith(
              color: isUrgent ? AppColors.dangerText : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
