import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:qr_flutter/qr_flutter.dart';

class PaymentQrisCard extends StatelessWidget {
  const PaymentQrisCard({
    required this.session,
    required this.qrBoundaryKey,
    required this.isSavingQr,
    required this.onCopyPayload,
    required this.onSaveQrImage,
    super.key,
  });

  final PaymentSession session;
  final GlobalKey qrBoundaryKey;
  final bool isSavingQr;
  final VoidCallback onCopyPayload;
  final VoidCallback onSaveQrImage;

  @override
  Widget build(BuildContext context) {
    final payload = session.qrisDynamicPayload?.trim() ?? '';
    final hasPayload = payload.isNotEmpty;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.qr_code_2_rounded, color: AppColors.primary, size: 22),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text('QRIS Dinamis EMVCo', style: AppTypography.cardTitle),
                  ),
                ],
              ),
              AppStatusBadge(
                label: '0% Biaya Admin',
                tone: AppBadgeTone.success,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!hasPayload)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'QRIS toko belum dikonfigurasi untuk pesanan ini. Gunakan Transfer Manual di bawah atau hubungi kasir.',
                      style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Text(
              'Pindai menggunakan DANA, GoPay, OVO, ShopeePay, atau aplikasi mobile banking apa pun. Nominal sudah terisi otomatis.',
              style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            Center(
              child: RepaintBoundary(
                key: qrBoundaryKey,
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
                      Text(
                        session.tenantName,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.qrInk,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tiket ${session.ticketNumber}',
                        style: const TextStyle(
                          fontFamily: AppTypography.monoFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.qrInkMuted,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                      const SizedBox(height: 10),
                      QrImageView(
                        data: payload,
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
                              'QRIS tidak valid.\nGunakan Transfer Manual.',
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
                      const SizedBox(height: 8),
                      Text(
                        formatRupiah(session.amount),
                        style: const TextStyle(
                          fontFamily: AppTypography.monoFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.qrInk,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: isSavingQr ? null : onSaveQrImage,
                  icon: isSavingQr
                      ? const AppLoadingIndicator.button(size: 16)
                      : const Icon(Icons.download_rounded, size: 18),
                  label: Text(isSavingQr ? 'Menyimpan...' : 'Simpan Gambar QRIS'),
                ),
                OutlinedButton.icon(
                  onPressed: onCopyPayload,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Salin String QRIS'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
