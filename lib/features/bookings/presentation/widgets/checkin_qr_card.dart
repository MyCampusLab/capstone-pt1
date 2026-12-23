import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:qr_flutter/qr_flutter.dart';

class CheckInQrCard extends StatelessWidget {
  const CheckInQrCard({
    required this.booking,
    required this.nowUtc,
    super.key,
  });

  final CustomerBooking booking;
  final DateTime nowUtc;

  (String text, AppBadgeTone tone, IconData icon) _phaseInfo() {
    return switch (booking.checkInPhaseAt(nowUtc)) {
      H10CheckInPhase.checkedInAtShop => (
          'Sudah Check-in di lokasi',
          AppBadgeTone.success,
          Icons.verified_rounded,
        ),
      H10CheckInPhase.openNow => (
          'Waktunya Check-in! Tunjukkan QR ke kasir',
          AppBadgeTone.warning,
          Icons.qr_code_scanner_rounded,
        ),
      H10CheckInPhase.lateHold => (
          'Dialihkan sementara — hubungi kasir',
          AppBadgeTone.danger,
          Icons.warning_amber_rounded,
        ),
      H10CheckInPhase.notYetOpen => (
          'Check-in dibuka H-10 menit sebelum giliran',
          AppBadgeTone.info,
          Icons.schedule_rounded,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final token = booking.checkinQrToken?.trim() ?? '';
    final (phaseText, phaseTone, phaseIcon) = _phaseInfo();

    return AppCard(
      key: const Key('booking_checkin_qr_card'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Tiket QR Check-In H-10', style: AppTypography.cardTitle),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Kode ini khusus untuk presensi kedatangan di meja kasir (bukan QRIS pembayaran).',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              booking.ticketNumber,
              style: AppTypography.monoDisplay.copyWith(
                fontSize: 34,
                color: AppColors.primaryLight,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (token.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.45)),
              ),
              child: const Text(
                'Token QR check-in belum tersedia. Tunjukkan nomor tiketmu ke kasir.',
                textAlign: TextAlign.center,
                style: AppTypography.helper,
              ),
            )
          else
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QrImageView(
                      key: const Key('booking_checkin_qr_image'),
                      data: token,
                      size: 180,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: AppColors.qrInk,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppColors.qrInk,
                      ),
                      errorStateBuilder: (_, __) => const SizedBox(
                        width: 180,
                        height: 180,
                        child: Center(
                          child: Text(
                            'QR tidak dapat ditampilkan.\nSebutkan nomor tiket ke kasir.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.qrDangerInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Check-in ${formatTimeWib(booking.estimatedStartTime.subtract(const Duration(minutes: 10)))}',
                      style: const TextStyle(
                        fontFamily: AppTypography.monoFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.qrInk,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _toneBg(phaseTone),
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              border: Border.all(color: _toneBorder(phaseTone)),
            ),
            child: Row(
              children: [
                Icon(phaseIcon, color: _toneFg(phaseTone), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    phaseText,
                    style: AppTypography.helper.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _toneFg(AppBadgeTone tone) => switch (tone) {
        AppBadgeTone.success => AppColors.success,
        AppBadgeTone.warning => AppColors.warning,
        AppBadgeTone.danger => AppColors.dangerText,
        AppBadgeTone.info => AppColors.infoText,
        _ => AppColors.primaryLight,
      };

  Color _toneBg(AppBadgeTone tone) => switch (tone) {
        AppBadgeTone.success => AppColors.success.withValues(alpha: 0.14),
        AppBadgeTone.warning => AppColors.warning.withValues(alpha: 0.14),
        AppBadgeTone.danger => AppColors.danger.withValues(alpha: 0.14),
        AppBadgeTone.info => AppColors.info.withValues(alpha: 0.14),
        _ => AppColors.primary.withValues(alpha: 0.14),
      };

  Color _toneBorder(AppBadgeTone tone) => switch (tone) {
        AppBadgeTone.success => AppColors.success.withValues(alpha: 0.45),
        AppBadgeTone.warning => AppColors.warning.withValues(alpha: 0.45),
        AppBadgeTone.danger => AppColors.danger.withValues(alpha: 0.45),
        AppBadgeTone.info => AppColors.info.withValues(alpha: 0.45),
        _ => AppColors.primary.withValues(alpha: 0.45),
      };
}
