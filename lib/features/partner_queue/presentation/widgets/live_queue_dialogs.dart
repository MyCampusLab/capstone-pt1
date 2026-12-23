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
