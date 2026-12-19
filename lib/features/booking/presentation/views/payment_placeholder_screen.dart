import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:go_router/go_router.dart';

/// Temporary V2 summary page until Tahap 2.4 implements the full EMVCo QRIS PaymentScreen.
class PaymentPlaceholderScreen extends StatelessWidget {
  const PaymentPlaceholderScreen({
    required this.reservationId,
    super.key,
    this.initialResult,
  });

  final String reservationId;
  final BookingResult? initialResult;

  @override
  Widget build(BuildContext context) {
    final result = initialResult;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Tagihan Pembayaran')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (result != null) ...[
              AppCard(
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'TIKET ${result.ticketNumber}',
                            style: AppTypography.microBadge.copyWith(
                              color: AppColors.background,
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                        ),
                        const AppStatusBadge(
                          label: 'MENUNGGU BAYAR',
                          tone: AppBadgeTone.warning,
                          compact: true,
                          showDot: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('Nominal Pembayaran', style: AppTypography.helper),
                    const SizedBox(height: 4),
                    Text(
                      formatRupiah(result.expectedAmount),
                      style: AppTypography.display.copyWith(
                        color: AppColors.primaryLight,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Termasuk kode unik +Rp ${result.uniqueCode}',
                      style: AppTypography.helper.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const Divider(color: AppColors.border, height: 24),
                    Text(
                      '${result.barberName} (Kursi #${result.chairNumber})',
                      style: AppTypography.cardTitle,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${result.serviceName} • ~${result.estimatedDuration} mnt • ${formatTimeWib(result.estimatedStartTime)}',
                      style: AppTypography.helper.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    if (result.expiresAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Batas bayar: ${formatTimeWib(result.expiresAt!)}',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            const AppEmptyState(
              icon: Icons.qr_code_2_rounded,
              title: 'Layar QRIS Dinamis Lengkap',
              message:
                  'Countdown 15 menit, QRIS EMVCo dinamis, unggah bukti ke Supabase Storage, dan pembaruan status realtime hadir di Tahap 2.4.',
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => context.go(AppRoutes.home),
                child: const Text('Kembali ke Beranda'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
