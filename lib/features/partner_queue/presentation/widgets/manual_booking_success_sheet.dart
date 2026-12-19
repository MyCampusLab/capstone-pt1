import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum ManualBookingSuccessAction {
  createAnother,
  openLiveQueue,
}

const Color _dangerBg = Color(0xFFB91C1C);

Future<ManualBookingSuccessAction?> showManualBookingSuccessSheet(
  BuildContext context, {
  required BookingResult result,
  required String paymentMethod,
  required String customerName,
}) =>
    showModalBottomSheet<ManualBookingSuccessAction>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ManualBookingSuccessSheet(
        result: result,
        paymentMethod: paymentMethod,
        customerName: customerName,
      ),
    );

class _ManualBookingSuccessSheet extends ConsumerStatefulWidget {
  const _ManualBookingSuccessSheet({
    required this.result,
    required this.paymentMethod,
    required this.customerName,
  });

  final BookingResult result;
  final String paymentMethod;
  final String customerName;

  @override
  ConsumerState<_ManualBookingSuccessSheet> createState() => _ManualBookingSuccessSheetState();
}

class _ManualBookingSuccessSheetState extends ConsumerState<_ManualBookingSuccessSheet> {
  late bool _isVerified;
  bool _isMarkingPaid = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _isVerified = widget.result.paymentStatus == 'verified';
  }

  String get _methodLabel => switch (widget.paymentMethod) {
        'cash' => 'Tunai',
        'qris' => 'QRIS',
        'transfer_manual' => 'Transfer Manual',
        _ => widget.paymentMethod,
      };

  Future<void> _markPaid() async {
    if (_isMarkingPaid || _isVerified) return;
    setState(() {
      _isMarkingPaid = true;
      _error = null;
    });
    final outcome = await ref.read(partnerQueueActionProvider.notifier).verifyWalkInPayment(
          reservationId: widget.result.reservationId,
          paymentId: widget.result.paymentId,
          note: 'Pelunasan walk-in di kasir ($_methodLabel)',
        );
    if (!mounted) return;
    setState(() {
      _isMarkingPaid = false;
      if (outcome.ok) {
        _isVerified = true;
      } else {
        _error = outcome.errorMessage ?? 'Gagal memverifikasi pembayaran.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final hasQrisPayload =
        result.qrisDynamicPayload != null && result.qrisDynamicPayload!.trim().isNotEmpty;
    final showDynamicQris = !_isVerified && widget.paymentMethod == 'qris' && hasQrisPayload;
    final showQrisMissingHint =
        !_isVerified && widget.paymentMethod == 'qris' && !hasQrisPayload;

    return PopScope(
      canPop: !_isMarkingPaid,
      child: SafeArea(
        child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: AppColors.success, size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Tiket Walk-In Berhasil Dibuat', style: AppTypography.sectionTitle),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppCard(
                highlighted: true,
                child: Column(
                  children: [
                    Text(
                      result.ticketNumber,
                      key: const Key('mb_success_ticket_number'),
                      style: AppTypography.display.copyWith(
                        fontSize: 40,
                        color: AppColors.primaryLight,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(widget.customerName, style: AppTypography.cardTitle),
                    const SizedBox(height: 8),
                    AppStatusBadge(
                      key: const Key('mb_success_payment_badge'),
                      label: _isVerified
                          ? 'Lunas ($_methodLabel)'
                          : 'Menunggu Bayar ($_methodLabel)',
                      tone: _isVerified ? AppBadgeTone.success : AppBadgeTone.warning,
                      showDot: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Kursi #${result.chairNumber} · ${result.barberName}',
                      style: AppTypography.body,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Mulai ${formatTimeWib(result.estimatedStartTime)} · ~${result.estimatedDuration} mnt',
                      style: AppTypography.helper.copyWith(
                        color: AppColors.textPrimary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatRupiah(result.expectedAmount),
                      style: AppTypography.sectionTitle.copyWith(
                        color: AppColors.primary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ],
                ),
              ),
              if (showDynamicQris) ...[
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: QrImageView(
                      key: const Key('mb_success_qris_image'),
                      data: result.qrisDynamicPayload!.trim(),
                      size: 180,
                      backgroundColor: Colors.white,
                      errorStateBuilder: (_, __) => const SizedBox(
                        width: 180,
                        height: 180,
                        child: Center(
                          child: Text(
                            'QRIS tidak dapat ditampilkan.\nGunakan nominal pas atau Transfer.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFF991B1B), fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Tunjukkan QRIS dinamis ini agar tamu dapat langsung membayar nominal pas.',
                  textAlign: TextAlign.center,
                  style: AppTypography.helper,
                ),
              ],
              if (showQrisMissingHint) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                  ),
                  child: const Text(
                    'QRIS toko belum dikonfigurasi — arahkan tamu membayar sesuai nominal atau gunakan Transfer Manual.',
                    style: AppTypography.helper,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _dangerBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error!,
                    style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                  ),
                ),
              ],
              if (!_isVerified) ...[
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  key: const Key('mb_mark_paid_btn'),
                  onPressed: _isMarkingPaid ? null : () => unawaited(_markPaid()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: AppColors.background,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: _isMarkingPaid
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_rounded),
                  label: Text(_isMarkingPaid ? 'Memproses...' : 'Tandai Sudah Lunas'),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('mb_create_another_btn'),
                      onPressed: _isMarkingPaid
                          ? null
                          : () => Navigator.of(context)
                              .pop(ManualBookingSuccessAction.createAnother),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      child: const Text('Buat Lagi'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('mb_open_live_queue_btn'),
                      onPressed: _isMarkingPaid
                          ? null
                          : () => Navigator.of(context)
                              .pop(ManualBookingSuccessAction.openLiveQueue),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                      child: const Text('Antrean Live'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
