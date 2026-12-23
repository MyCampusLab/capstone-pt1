import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

class PaymentSuccessView extends StatelessWidget {
  const PaymentSuccessView({
    required this.session,
    required this.onViewCheckInTicket,
    required this.onBackHome,
    super.key,
  });

  final PaymentSession session;
  final VoidCallback onViewCheckInTicket;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final serviceSummary = session.additionalServices.isEmpty
        ? session.serviceName
        : '${session.serviceName} +${session.additionalServices.length} layanan';

    String dateLabel;
    try {
      dateLabel = formatIndonesianDateLong(session.queueDate);
    } on FormatException {
      dateLabel = session.queueDate;
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Pembayaran Berhasil'),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.appSurface,
          border: Border(top: BorderSide(color: context.appBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TactileScale(
                  enableHaptics: true,
                  child: ElevatedButton.icon(
                    onPressed: onViewCheckInTicket,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                    label: const Text('Lihat Tiket Check-In'),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: onBackHome,
                  child: const Text('Kembali ke Beranda'),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              StaggeredReveal(
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.success.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.verified_rounded,
                          size: 48,
                          color: AppColors.success,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Pembayaran Diverifikasi!',
                      textAlign: TextAlign.center,
                      style: AppTypography.display,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Slot kursimu sudah dikonfirmasi. Tunjukkan QR Check-In di lokasi minimal H-10 menit sebelum giliran dimulai.',
                      textAlign: TextAlign.center,
                      style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              StaggeredReveal(
                index: 1,
                child: AppCard(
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
                              borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                            ),
                            child: Text(
                              'TIKET ${session.ticketNumber}',
                              style: AppTypography.microBadge.copyWith(
                                fontFamily: AppTypography.monoFamily,
                                fontWeight: FontWeight.w700,
                                color: AppColors.background,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ),
                          const AppStatusBadge(
                            label: 'Lunas',
                            tone: AppBadgeTone.success,
                            compact: true,
                            showDot: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(session.tenantName, style: AppTypography.sectionTitle),
                      const SizedBox(height: 4),
                      Text(
                        '${session.barberName} (Kursi #${session.chairNumber})',
                        style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                      ),
                      const Divider(color: AppColors.border, height: 24),
                      _SummaryRow(label: 'Layanan', value: serviceSummary),
                      const SizedBox(height: 8),
                      _SummaryRow(label: 'Tanggal', value: dateLabel),
                      const SizedBox(height: 8),
                      _SummaryRow(
                        label: 'Estimasi Mulai',
                        value: formatTimeWib(session.estimatedStartTime),
                        tabular: true,
                      ),
                      const SizedBox(height: 8),
                      _SummaryRow(
                        label: 'Estimasi Durasi',
                        value: '~${session.estimatedDuration} menit',
                        tabular: true,
                      ),
                      const Divider(color: AppColors.border, height: 24),
                      _SummaryRow(
                        label: 'Total Dibayar',
                        value: formatRupiah(session.amount),
                        valueColor: AppColors.success,
                        bold: true,
                        tabular: true,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.notifications_active_outlined, color: AppColors.warning, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Datang maksimal H-10 menit sebelum giliran. Keterlambatan lebih dari 10 menit saat dipanggil dapat dialihkan ke antrean berikutnya.',
                        style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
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
              fontFamily: tabular ? AppTypography.monoFamily : null,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}
