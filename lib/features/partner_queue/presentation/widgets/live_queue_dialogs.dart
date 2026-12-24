import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';

Future<String?> showCancelQueueDialog(
  BuildContext context, {
  required LiveQueueItem item,
  bool isRefundRequest = false,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _CancelQueueDialog(item: item, isRefundRequest: isRefundRequest),
    );

class _CancelQueueDialog extends StatefulWidget {
  const _CancelQueueDialog({
    required this.item,
    this.isRefundRequest = false,
  });

  final LiveQueueItem item;
  final bool isRefundRequest;

  @override
  State<_CancelQueueDialog> createState() => _CancelQueueDialogState();
}

class _CancelQueueDialogState extends State<_CancelQueueDialog> {
  final TextEditingController _reasonController = TextEditingController();
  String? _error;

  static const List<String> _presets = [
    'Tamu tidak datang (No-show)',
    'Permintaan tamu batal',
    'Kendala operasional',
  ];

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _submit() {
    final cleaned = sanitizeNoteText(_reasonController.text, maxChars: 300);
    if (cleaned.length < 3) {
      setState(() => _error = 'Isi alasan pembatalan minimal 3 karakter.');
      return;
    }
    Navigator.of(context).pop(cleaned);
  }

  @override
  Widget build(BuildContext context) {
    final isPaid = widget.item.paymentStatus == 'verified';
    final title = widget.isRefundRequest
        ? 'Ajukan Batal & Refund ${widget.item.ticketNumber}?'
        : 'Batalkan ${widget.item.ticketNumber}?';
    final description = widget.isRefundRequest
        ? 'Tiket online atas nama ${widget.item.customerName} sudah lunas. Status akan dipindahkan ke Request Batal agar refund diproses aman.'
        : isPaid
            ? 'PERHATIAN: Pembayaran tiket ${widget.item.ticketNumber} sudah berstatus LUNAS. Pastikan pengembalian dana ditangani secara terpisah sebelum membatalkan.'
            : 'Antrean atas nama ${widget.item.customerName} akan dibatalkan dan tagihan yang belum lunas ikut ditutup.';

    return AppModalDialog(
      title: title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            description,
            style: AppTypography.body.copyWith(
              color: isPaid ? AppColors.warning : AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _presets)
                ActionChip(
                  label: Text(preset),
                  onPressed: () {
                    setState(() {
                      _reasonController.text = preset;
                      _error = null;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cancel_queue_reason_field'),
            controller: _reasonController,
            maxLines: 3,
            maxLength: 300,
            decoration: InputDecoration(
              labelText: 'Alasan pembatalan (wajib)',
              hintText: 'Contoh: Tamu mengabari tidak jadi hadir',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('confirm_cancel_queue_btn'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.dangerSolid,
            foregroundColor: AppColors.textPrimary,
            minimumSize: const Size(0, 48),
          ),
          child: Text(widget.isRefundRequest ? 'Ajukan Refund' : 'Batalkan Tiket'),
        ),
      ],
    );
  }
}

Future<bool> showEarlyFinishConfirmDialog(
  BuildContext context, {
  required LiveQueueItem item,
  required Duration elapsed,
  bool isUnpaidWalkIn = false,
}) async {
  final mins = elapsed.inMinutes.toString().padLeft(2, '0');
  final secs = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
  final msg = isUnpaidWalkIn
      ? 'Durasi ${item.ticketNumber} baru berjalan $mins:$secs dan tagihan ${item.paymentMethodLabel} BELUM LUNAS. Tetap tandai selesai?'
      : 'Durasi layanan ${item.ticketNumber} baru berjalan $mins:$secs (kurang dari 2 menit). Yakin sudah selesai?';
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: isUnpaidWalkIn ? 'Selesaikan Tagihan Belum Lunas?' : 'Selesaikan Lebih Cepat?',
      content: Text(msg, style: AppTypography.body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Belum'),
        ),
        ElevatedButton(
          key: const Key('confirm_early_finish_btn'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Ya, Selesai'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> showUnpaidFinishConfirmDialog(
  BuildContext context, {
  required LiveQueueItem item,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Tagihan Walk-In Belum Lunas',
      content: Text(
        'Tiket ${item.ticketNumber} (${item.customerName}) masih berstatus Belum Lunas via ${item.paymentMethodLabel}. Anda tetap bisa melunasinya setelah selesai.',
        style: AppTypography.body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Belum'),
        ),
        ElevatedButton(
          key: const Key('confirm_early_finish_btn'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Tetap Selesai'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> showConfirmMarkWalkInPaidDialog(
  BuildContext context, {
  required LiveQueueItem item,
}) async {
  final amount = item.paymentAmount ?? item.chargedPrice;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Tandai ${item.ticketNumber} Lunas?',
      content: Text(
        'Pastikan pembayaran ${formatRupiah(amount)} via ${item.paymentMethodLabel} dari ${item.customerName} sudah diterima.',
        style: AppTypography.body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('confirm_mark_walkin_paid_btn'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.success,
            foregroundColor: context.appOnAccent,
            minimumSize: const Size(0, 48),
          ),
          child: const Text('Ya, Sudah Lunas'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> showPosCheckoutSheet(
  BuildContext context, {
  required LiveQueueItem item,
  Duration? elapsed,
}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PosCheckoutSheet(item: item, elapsed: elapsed),
    );

class _PosCheckoutSheet extends StatefulWidget {
  const _PosCheckoutSheet({
    required this.item,
    this.elapsed,
  });

  final LiveQueueItem item;
  final Duration? elapsed;

  @override
  State<_PosCheckoutSheet> createState() => _PosCheckoutSheetState();
}

class _PosCheckoutSheetState extends State<_PosCheckoutSheet> {
  static const List<({String code, String label, IconData icon})> _methods = [
    (code: 'cash', label: 'Tunai', icon: Icons.payments_outlined),
    (code: 'qris', label: 'QRIS', icon: Icons.qr_code_2_rounded),
    (code: 'transfer_manual', label: 'Transfer', icon: Icons.account_balance_outlined),
  ];

  late String _selectedMethod;

  @override
  void initState() {
    super.initState();
    final initial = widget.item.paymentMethod;
    _selectedMethod = (initial == 'qris' || initial == 'transfer_manual' || initial == 'cash')
        ? initial!
        : 'cash';
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final amount = item.paymentAmount ?? item.chargedPrice;
    final elapsed = widget.elapsed;
    final showEarlyHint = item.isInService && elapsed != null && elapsed.inSeconds < 120;
    final mins = elapsed == null ? '00' : elapsed.inMinutes.toString().padLeft(2, '0');
    final secs = elapsed == null ? '00' : (elapsed.inSeconds % 60).toString().padLeft(2, '0');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.appBorder,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              item.isInService ? 'Selesai & Terima Bayar' : 'Terima Bayar Kasir',
              style: AppTypography.sectionTitle,
            ),
            const SizedBox(height: 4),
            Text(
              '${item.ticketNumber} · ${item.customerName}',
              style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: context.appBackground,
                borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                border: Border.all(color: context.appBorder),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Total Tagihan', style: AppTypography.helper),
                  ),
                  Text(
                    formatRupiah(amount),
                    style: AppTypography.sectionTitle.copyWith(
                      color: AppColors.primaryLight,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
                ],
              ),
            ),
            if (showEarlyHint) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                ),
                child: Text(
                  'Durasi baru berjalan $mins:$secs. Pastikan layanan benar-benar sudah selesai sebelum konfirmasi.',
                  style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                ),
              ),
            ],
            const SizedBox(height: 14),
            const Text('Metode Pembayaran', style: AppTypography.cardTitle),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final method in _methods)
                  ChoiceChip(
                    key: Key('pos_checkout_method_${method.code}'),
                    avatar: Icon(method.icon, size: 18),
                    label: Text(method.label),
                    selected: _selectedMethod == method.code,
                    onSelected: (_) => setState(() => _selectedMethod = method.code),
                    selectedColor: AppColors.primary.withValues(alpha: 0.22),
                    side: BorderSide(
                      color: _selectedMethod == method.code ? AppColors.primary : context.appBorder,
                    ),
                    labelStyle: AppTypography.body.copyWith(
                      color: _selectedMethod == method.code
                          ? AppColors.primaryLight
                          : AppColors.textPrimary,
                      fontWeight:
                          _selectedMethod == method.code ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              key: const Key('pos_checkout_confirm_btn'),
              onPressed: () => Navigator.of(context).pop(_selectedMethod),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: context.appOnAccent,
                minimumSize: const Size(0, 48),
              ),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
              label: Text(item.isInService ? 'Selesai & Terima Bayar' : 'Terima Bayar'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showChairBreakStatusSheet(
  BuildContext context, {
  required List<LiveQueueBarber> barbers,
  required Future<bool> Function(
    LiveQueueBarber barber, {
    required bool isOnDuty,
    String? breakReason,
  }) onApply,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ChairBreakStatusSheet(barbers: barbers, onApply: onApply),
    );

class _ChairBreakStatusSheet extends StatefulWidget {
  const _ChairBreakStatusSheet({
    required this.barbers,
    required this.onApply,
  });

  final List<LiveQueueBarber> barbers;
  final Future<bool> Function(
    LiveQueueBarber barber, {
    required bool isOnDuty,
    String? breakReason,
  }) onApply;

  @override
  State<_ChairBreakStatusSheet> createState() => _ChairBreakStatusSheetState();
}

class _ChairBreakStatusSheetState extends State<_ChairBreakStatusSheet> {
  String? _busyBarberId;

  Future<void> _select(LiveQueueBarber barber, {required bool isOnDuty, String? reason}) async {
    if (_busyBarberId != null) return;
    setState(() => _busyBarberId = barber.id);
    final ok = await widget.onApply(barber, isOnDuty: isOnDuty, breakReason: reason);
    if (!mounted) return;
    setState(() => _busyBarberId = null);
    if (ok) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.appBorder,
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text('Atur Jeda Kursi', style: AppTypography.sectionTitle),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const Text(
                'Jeda ibadah, makan, atau istirahat tidak mengurangi penilaian kecepatan kapster.',
                style: AppTypography.helper,
              ),
              const SizedBox(height: 12),
              if (widget.barbers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Belum ada kursi kapster aktif.', style: AppTypography.body),
                )
              else
                for (final barber in widget.barbers) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.appBackground,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(color: context.appBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Kursi #${barber.chairNumber} · ${barber.name}',
                                style: AppTypography.cardTitle,
                              ),
                            ),
                            AppStatusBadge(
                              label: barber.isOnDuty
                                  ? 'Siap'
                                  : 'Jeda: ${barber.breakReasonLabel ?? 'Off'}',
                              tone: barber.isOnDuty ? AppBadgeTone.success : AppBadgeTone.warning,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              key: Key('lq_break_chip_${barber.id}_ready'),
                              label: const Text('Siap'),
                              selected: barber.isOnDuty,
                              onSelected: _busyBarberId != null
                                  ? null
                                  : (_) => _select(barber, isOnDuty: true),
                              selectedColor: AppColors.success.withValues(alpha: 0.22),
                              side: BorderSide(
                                color: barber.isOnDuty ? AppColors.success : context.appBorder,
                              ),
                              labelStyle: AppTypography.helper.copyWith(
                                color: barber.isOnDuty ? AppColors.success : AppColors.textPrimary,
                                fontWeight: barber.isOnDuty ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                            for (final reason in kBarberBreakReasons)
                              ChoiceChip(
                                key: Key('lq_break_chip_${barber.id}_${reason.code}'),
                                label: Text(reason.label),
                                selected: !barber.isOnDuty &&
                                    (barber.breakReason ?? 'istirahat') == reason.code,
                                onSelected: _busyBarberId != null
                                    ? null
                                    : (_) => _select(barber, isOnDuty: false, reason: reason.code),
                                selectedColor: AppColors.warning.withValues(alpha: 0.22),
                                side: BorderSide(
                                  color: !barber.isOnDuty &&
                                          (barber.breakReason ?? 'istirahat') == reason.code
                                      ? AppColors.warning
                                      : context.appBorder,
                                ),
                                labelStyle: AppTypography.helper.copyWith(
                                  color: !barber.isOnDuty &&
                                          (barber.breakReason ?? 'istirahat') == reason.code
                                      ? AppColors.warning
                                      : AppColors.textPrimary,
                                  fontWeight: !barber.isOnDuty &&
                                          (barber.breakReason ?? 'istirahat') == reason.code
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showQueueItemDetailSheet(
  BuildContext context, {
  required LiveQueueItem item,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.appBorder,
                      borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${item.ticketNumber} · ${item.customerName}',
                        style: AppTypography.sectionTitle.copyWith(
                          color: AppColors.primaryLight,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _DetailRow(label: 'Tipe', value: item.isWalkIn ? 'Walk-in (Kasir)' : 'Online'),
                _DetailRow(label: 'Status', value: item.statusLabel),
                _DetailRow(label: 'Kursi & Kapster', value: item.barberLabel),
                _DetailRow(label: 'Layanan', value: item.serviceSummary),
                _DetailRow(
                  label: 'Mode Pemilihan',
                  value: item.isSmartDispatch ? 'Smart Dispatch' : 'Pilih Kapster',
                ),
                _DetailRow(
                  label: 'Tarif',
                  value: formatRupiah(item.chargedPrice),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Pembayaran',
                  value: '${item.paymentMethodLabel} · ${item.paymentStatusLabel}',
                ),
                if (item.customerPhone != null)
                  _DetailRow(label: 'No. HP / WA', value: item.customerPhone!, tabular: true),
                _DetailRow(
                  label: 'Estimasi Mulai',
                  value: '${item.formattedStartWib} (~${item.estimatedDuration} mnt)',
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Check-In H-10',
                  value: item.arrivedAt == null
                      ? 'Belum hadir di lokasi'
                      : formatTimeWib(item.arrivedAt!),
                  tabular: true,
                ),
                if (item.actualStartTime != null)
                  _DetailRow(
                    label: 'Mulai Potong',
                    value: formatTimeWib(item.actualStartTime!),
                    tabular: true,
                  ),
                if (item.actualEndTime != null)
                  _DetailRow(
                    label: 'Selesai Potong',
                    value: formatTimeWib(item.actualEndTime!),
                    tabular: true,
                  ),
                if (item.actualDurationSeconds != null)
                  _DetailRow(
                    label: 'Durasi Aktual',
                    value: item.formattedStopwatchAt(item.actualEndTime ?? DateTime.now().toUtc()),
                    tabular: true,
                  ),
                if (item.notes != null) _DetailRow(label: 'Catatan', value: item.notes!),
                if (item.cancellationReason != null &&
                    (item.status == 'cancelled' || item.status == 'cancellation_requested'))
                  _DetailRow(label: 'Alasan Batal', value: item.cancellationReason!),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                  child: const Text('Tutup'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 124,
              child: Text(label, style: AppTypography.helper),
            ),
            Expanded(
              child: Text(
                value,
                style: AppTypography.body.copyWith(
                  fontFeatures: tabular ? AppTypography.tabular : null,
                ),
              ),
            ),
          ],
        ),
      );
}
