import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/presentation/providers/booking_providers.dart';

Future<BookingResult?> showBookingConfirmationSheet({
  required BuildContext context,
  required ({String tenantId, String? initialStyleNote}) wizardArgs,
  required BookingContextData bookingContext,
}) {
  return showAppBottomSheet<BookingResult>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (sheetContext) => _BookingConfirmationBody(
      wizardArgs: wizardArgs,
      bookingContext: bookingContext,
    ),
  );
}

class _BookingConfirmationBody extends ConsumerWidget {
  const _BookingConfirmationBody({
    required this.wizardArgs,
    required this.bookingContext,
  });

  final ({String tenantId, String? initialStyleNote}) wizardArgs;
  final BookingContextData bookingContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bookingWizardProvider(wizardArgs));
    final controller = ref.read(bookingWizardProvider(wizardArgs).notifier);
    final user = ref.watch(authUserProvider).valueOrNull;

    final selectedServices = bookingContext.services
        .where((s) => state.selectedServiceIds.contains(s.id))
        .toList(growable: false);
    final summary = computeSelectionSummary(
      context: bookingContext,
      selectedServices: selectedServices,
      dateKey: state.selectedDateKey,
      isSmartDispatch: state.isSmartDispatch,
      selectedBarberId: state.selectedBarberId,
    );

    final selectedBarber = !state.isSmartDispatch && state.selectedBarberId != null
        ? bookingContext.barbers.where((b) => b.id == state.selectedBarberId).firstOrNull
        : null;
    final barberLabel = state.isSmartDispatch
        ? 'Dipilihkan Sistem (Smart Dispatch)'
        : (selectedBarber != null
            ? '${selectedBarber.name} (Kursi #${selectedBarber.chairNumber})'
            : 'Belum dipilih');

    final notePreview = buildCombinedBookingNotes(
      generalNote: state.generalNote,
      selectedServices: selectedServices,
      serviceNotes: state.serviceNotes,
      selectedSlotLabel: state.selectedSlotLabel,
    );

    return PopScope(
      canPop: !state.isSubmitting,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Konfirmasi Booking', style: AppTypography.sectionTitle),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: state.isSubmitting ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Flexible(
              child: SingleChildScrollView(
                key: const Key('booking_confirm_scroll'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Periksa ringkasan antrean dan kebijakan pembayaran sebelum melanjutkan.',
                      style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 14),

                    // Summary card
                    AppCard(
                      radius: AppTheme.bannerRadius,
                      backgroundColor: AppColors.surface,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _SummaryRow(label: 'Barbershop', value: bookingContext.barbershop.name),
                          const Divider(color: AppColors.border, height: 18),
                          _SummaryRow(
                            label: 'Tanggal',
                            value: formatIndonesianDateLong(state.selectedDateKey),
                          ),
                          if (state.selectedSlotLabel != null) ...[
                            const SizedBox(height: 8),
                            _SummaryRow(
                              label: 'Preferensi Jam',
                              value: '${state.selectedSlotLabel} WIB (catatan kapster)',
                              tabular: true,
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Urutan mulai aktual dihitung otomatis oleh sistem dari antrean aktif.',
                              style: AppTypography.helper,
                            ),
                          ],
                          const SizedBox(height: 8),
                          _SummaryRow(label: 'Kapster', value: barberLabel),
                          const SizedBox(height: 8),
                          _SummaryRow(
                            label: 'Layanan',
                            value: selectedServices.map((s) => s.name).join(', '),
                          ),
                          if (notePreview != null) ...[
                            const SizedBox(height: 8),
                            _SummaryRow(label: 'Catatan', value: notePreview),
                          ],
                          const Divider(color: AppColors.border, height: 18),
                          _SummaryRow(
                            label: 'Estimasi Fuzzy',
                            value: summary.formattedDuration,
                            tabular: true,
                            valueColor: AppColors.primaryLight,
                          ),
                          const SizedBox(height: 8),
                          _SummaryRow(
                            label: 'Total Layanan',
                            value: summary.formattedPrice,
                            tabular: true,
                            valueColor: AppColors.primaryLight,
                            bold: true,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            state.paymentMethod == 'cash'
                                ? (summary.hasPriceRange
                                    ? 'Nominal akhir mengikuti kapster terpilih Smart Dispatch, dibayar langsung di barbershop tanpa kode unik.'
                                    : 'Tanpa kode unik atau transfer di muka. Bayar langsung saat tiba di barbershop.')
                                : (summary.hasPriceRange
                                    ? 'Nominal akhir mengikuti kapster terpilih Smart Dispatch + kode unik Rp 1–50 (atau hingga Rp 999 saat jam sibuk).'
                                    : 'Saat tagihan dibuat, sistem menambahkan kode unik Rp 1–50 (atau hingga Rp 999 saat jam sibuk) untuk verifikasi otomatis.'),
                            style: AppTypography.helper,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Payment method selector
                    const Text('Metode Pembayaran', style: AppTypography.cardTitle),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MethodChip(
                          key: const Key('booking_pay_qris'),
                          label: 'QRIS Dinamis (0% Admin)',
                          icon: Icons.qr_code_2_rounded,
                          selected: state.paymentMethod == 'qris',
                          onTap: state.isSubmitting
                              ? null
                              : () => controller.setPaymentMethod('qris'),
                        ),
                        _MethodChip(
                          key: const Key('booking_pay_transfer'),
                          label: 'Transfer Manual',
                          icon: Icons.account_balance_outlined,
                          selected: state.paymentMethod == 'transfer_manual',
                          onTap: state.isSubmitting
                              ? null
                              : () => controller.setPaymentMethod('transfer_manual'),
                        ),
                        if (bookingContext.barbershop.allowPayAtShop)
                          _MethodChip(
                            key: const Key('booking_pay_cash'),
                            label: 'Bayar di Toko (Mode Solo)',
                            icon: Icons.payments_outlined,
                            selected: state.paymentMethod == 'cash',
                            onTap: state.isSubmitting
                                ? null
                                : () => controller.setPaymentMethod('cash'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Policy warning card
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.08),
                          border: const Border(
                            left: BorderSide(color: AppColors.warning, width: 3),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.info_outline_rounded, size: 18, color: AppColors.warning),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Ketentuan Penting',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              state.paymentMethod == 'cash'
                                  ? '• Mode Solo aktif: tidak perlu transfer di muka atau batas 15 menit.\n'
                                      '• Hadir H-10 menit sebelum giliran untuk QR Check-In di toko.\n'
                                      '• Pembatalan sebelum tiba gratis tanpa potongan 10%.'
                                  : '• Batas bayar QRIS 15 menit (pesanan otomatis batal jika lewat).\n'
                                      '• Hadir H-10 menit sebelum giliran untuk QR Check-In di kasir.\n'
                                      '• Pembatalan setelah lunas dikenakan potongan admin refund 10%.',
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Policy agreement checkbox
                    CheckboxListTile(
                      key: const Key('booking_policy_checkbox'),
                      value: state.agreedPolicy,
                      onChanged: state.isSubmitting
                          ? null
                          : (checked) => controller.setAgreedPolicy(agreed: checked ?? false),
                      activeColor: AppColors.primary,
                      checkColor: AppColors.background,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        state.paymentMethod == 'cash'
                            ? 'Saya memahami hadir H-10 menit di toko dan pembayaran dilakukan saat tiba (Mode Solo).'
                            : 'Saya memahami batas bayar 15 menit, hadir H-10, dan potongan admin refund 10%.',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (state.errorMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('booking_confirm_error'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  border: Border.all(
                    color: AppColors.dangerText.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: AppColors.dangerText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: AppTypography.helper.copyWith(
                          color: AppColors.dangerText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Pinned CTA stays always reachable without scrolling
            TactileScale(
              enabled: state.agreedPolicy && !state.isSubmitting && user != null,
              enableHaptics: true,
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('booking_confirm_submit_btn'),
                  onPressed: (!state.agreedPolicy || state.isSubmitting || user == null)
                      ? null
                      : () => unawaited(() async {
                            final result = await controller.submit(
                              context: bookingContext,
                              user: user,
                            );
                            if (result != null && context.mounted) {
                              Navigator.of(context).pop(result);
                            }
                          }()),
                  child: state.isSubmitting
                      ? const AppLoadingIndicator.button()
                      : Text(
                          state.paymentMethod == 'cash'
                              ? 'Buat Tiket (Bayar di Toko)'
                              : 'Buat Booking & Tagihan',
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.tabular = false,
    this.valueColor,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool tabular;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 108,
          child: Text(label, style: AppTypography.helper),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              fontFamily: tabular ? AppTypography.monoFamily : null,
              fontSize: 13,
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _MethodChip extends StatelessWidget {
  const _MethodChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.reduceMotion(context);
    final borderColor = selected ? AppColors.primary : AppColors.border;
    final bgColor =
        selected ? AppColors.primary.withValues(alpha: 0.14) : AppColors.surface;
    final fgColor = selected ? AppColors.primaryLight : AppColors.textSecondary;

    final animDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: bgColor),
        duration: animDuration,
        curve: AppMotion.customerCurve,
        builder: (context, animatedBg, child) => Material(
          color: animatedBg ?? bgColor,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          child: child,
        ),
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  unawaited(HapticFeedback.selectionClick());
                  onTap!();
                },
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          child: AnimatedContainer(
            duration: animDuration,
            curve: AppMotion.customerCurve,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
              border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fgColor),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.helper.copyWith(
                      color: fgColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
