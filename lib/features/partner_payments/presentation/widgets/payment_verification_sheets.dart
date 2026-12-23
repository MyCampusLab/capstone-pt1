import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';

const List<String> _rejectQuickReasons = [
  'Nominal transfer tidak sesuai',
  'Foto bukti buram / tidak terbaca',
  'Rekening tujuan tidak sesuai',
];

Future<void> showProofZoomDialog(
  BuildContext context, {
  required String imageUrl,
  required PartnerPaymentItem item,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog.fullscreen(
      backgroundColor: context.appBackground,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              decoration: BoxDecoration(
                color: context.appSurface,
                border: Border(bottom: BorderSide(color: context.appBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#${item.ticketNumber} • ${item.customerName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.cardTitle,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatRupiah(item.amount),
                          style: AppTypography.tabularMetric.copyWith(
                            color: AppColors.primaryLight,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('pv_zoom_close_btn'),
                    tooltip: 'Tutup',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded, color: AppColors.textPrimary),
                  ),
                ],
              ),
            ),
            Expanded(
              child: InteractiveViewer(
                key: const Key('pv_proof_interactive_viewer'),
                minScale: 1,
                maxScale: 5,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: AppNetworkImage(
                      url: imageUrl,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: double.infinity,
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    ),
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text(
                'Cubit atau geser layar untuk memperbesar detail nominal & pengirim.',
                textAlign: TextAlign.center,
                style: AppTypography.helper,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> showVerifyPaymentDialog(
  BuildContext context, {
  required PartnerPaymentItem item,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Verifikasi Pembayaran?',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pastikan dana untuk tiket #${item.ticketNumber} (${item.customerName}) sudah benar-benar masuk ke rekening/QRIS toko.',
            style: AppTypography.body,
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.appSurface,
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              border: Border.all(color: context.appBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Nominal Diharapkan', style: AppTypography.helper),
                const SizedBox(height: 2),
                Text(
                  formatRupiah(item.amount),
                  style: AppTypography.tabularMetric.copyWith(
                    color: AppColors.success,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('pv_verify_confirm_btn'),
          style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Verifikasi Lunas'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

Future<String?> showRejectProofSheet(
  BuildContext context, {
  required PartnerPaymentItem item,
}) {
  return showAppBottomSheet<String>(
    context: context,
    builder: (_) => _RejectProofSheetBody(item: item),
  );
}

class _RejectProofSheetBody extends StatefulWidget {
  const _RejectProofSheetBody({required this.item});

  final PartnerPaymentItem item;

  @override
  State<_RejectProofSheetBody> createState() => _RejectProofSheetBodyState();
}

class _RejectProofSheetBodyState extends State<_RejectProofSheetBody> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyChip(String reason) {
    _controller.text = reason;
    _controller.selection = TextSelection.collapsed(offset: reason.length);
    setState(() => _error = null);
  }

  void _submit() {
    final clean = sanitizeNoteText(_controller.text, maxChars: 300);
    if (clean.length < 5) {
      setState(() => _error = 'Alasan penolakan wajib minimal 5 karakter.');
      return;
    }
    Navigator.of(context).pop(clean);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tolak Bukti #${widget.item.ticketNumber}',
            style: AppTypography.sectionTitle,
          ),
          const SizedBox(height: 6),
          Text(
            'Pelanggan akan mendapat notifikasi alasan penolakan dan waktu 15 menit untuk mengunggah ulang.',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _rejectQuickReasons)
                ActionChip(
                  label: Text(preset),
                  backgroundColor: context.appSurface,
                  side: BorderSide(color: context.appBorder),
                  labelStyle: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                  onPressed: () => _applyChip(preset),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('pv_reject_reason_field'),
            controller: _controller,
            maxLines: 3,
            maxLength: 300,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Alasan Penolakan (Wajib)',
              hintText: 'Contoh: Nominal kurang Rp 23 atau foto terpotong.',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Batal'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  key: const Key('pv_reject_confirm_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.dangerSolid,
                    foregroundColor: AppColors.textPrimary,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _submit,
                  child: const Text('Tolak Bukti'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<({String reservationId, String? note})?> showReconcileUnmatchedSheet(
  BuildContext context, {
  required UnmatchedPaymentItem unmatched,
  required List<ReconcileCandidate> candidates,
}) {
  return showAppBottomSheet<({String reservationId, String? note})>(
    context: context,
    builder: (_) => _ReconcileSheetBody(
      unmatched: unmatched,
      candidates: candidates,
    ),
  );
}

class _ReconcileSheetBody extends StatefulWidget {
  const _ReconcileSheetBody({
    required this.unmatched,
    required this.candidates,
  });

  final UnmatchedPaymentItem unmatched;
  final List<ReconcileCandidate> candidates;

  @override
  State<_ReconcileSheetBody> createState() => _ReconcileSheetBodyState();
}

class _ReconcileSheetBodyState extends State<_ReconcileSheetBody> {
  final TextEditingController _noteController = TextEditingController();
  late String? _selectedReservationId;

  @override
  void initState() {
    super.initState();
    _selectedReservationId =
        widget.candidates.isNotEmpty && widget.candidates.first.isExactAmountMatch
            ? widget.candidates.first.item.reservationId
            : null;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedCandidate = widget.candidates
        .where((c) => c.item.reservationId == _selectedReservationId)
        .firstOrNull;
    final hasAmountDelta = selectedCandidate != null &&
        (selectedCandidate.item.amount - widget.unmatched.amount).abs() >= 0.5;
    final delta = selectedCandidate == null
        ? 0.0
        : widget.unmatched.amount - selectedCandidate.item.amount;

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Cocokkan Mutasi DompetKu', style: AppTypography.sectionTitle),
          const SizedBox(height: 6),
          Text(
            'Uang masuk ${formatRupiah(widget.unmatched.amount)} (${widget.unmatched.appSource}) • TX ${widget.unmatched.dompetkuTxId}',
            style: AppTypography.helper.copyWith(
              color: AppColors.primaryLight,
              fontFeatures: AppTypography.tabular,
            ),
          ),
          const SizedBox(height: 12),
          if (widget.candidates.isEmpty)
            const AppEmptyState(
              icon: Icons.inbox_outlined,
              title: 'Tidak Ada Tiket Menunggu',
              message: 'Belum ada reservasi yang menunggu pembayaran untuk dicocokkan.',
            )
          else ...[
            for (final candidate in widget.candidates) ...[
              _CandidateTile(
                candidate: candidate,
                selected: candidate.item.reservationId == _selectedReservationId,
                onTap: () => setState(
                  () => _selectedReservationId = candidate.item.reservationId,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (hasAmountDelta) ...[
              const SizedBox(height: 4),
              Container(
                key: const Key('pv_reconcile_delta_warning'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Nominal berbeda (${delta > 0 ? '+' : ''}${formatRupiah(delta)}) dari tagihan tiket ${formatRupiah(selectedCandidate.item.amount)}. Selisih akan dicatat otomatis di log kasir.',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textPrimary,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('pv_reconcile_note_field'),
              controller: _noteController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Catatan Kasir (Opsional)',
                hintText: 'Contoh: Pelanggan transfer tanpa kode unik.',
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              key: const Key('pv_reconcile_confirm_btn'),
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _selectedReservationId == null
                  ? null
                  : () {
                      final clean = sanitizeNoteText(_noteController.text, maxChars: 300);
                      Navigator.of(context).pop(
                        (
                          reservationId: _selectedReservationId!,
                          note: clean.isEmpty ? null : clean,
                        ),
                      );
                    },
              child: const Text('Cocokkan & Verifikasi'),
            ),
          ],
        ],
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.selected,
    required this.onTap,
  });

  final ReconcileCandidate candidate;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final item = candidate.item;
    final matchLabel = candidate.isExactAmountMatch
        ? ', cocok persis'
        : candidate.isBaseAmountMatch
            ? ', nominal pokok cocok'
            : '';
    return Semantics(
      selected: selected,
      button: true,
      label: 'Tiket ${item.ticketNumber} ${item.customerName}$matchLabel, ${formatRupiah(item.amount)}',
      child: Material(
        key: Key('pv_candidate_${item.reservationId}'),
        color: selected ? context.appHighlightSurface : context.appSurface,
        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
              border: Border.all(
                color: selected ? AppColors.primary : context.appBorder,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? AppColors.primary : AppColors.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '#${item.ticketNumber} • ${item.customerName}',
                            style: AppTypography.cardTitle.copyWith(fontSize: 14),
                          ),
                          if (candidate.isExactAmountMatch)
                            const AppStatusBadge(
                              label: 'Cocok Persis',
                              tone: AppBadgeTone.success,
                              compact: true,
                            )
                          else if (candidate.isBaseAmountMatch)
                            const AppStatusBadge(
                              label: 'Nominal Pokok Cocok',
                              tone: AppBadgeTone.warning,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatRupiah(item.amount)} (pokok ${formatRupiah(item.baseAmount)}) • ${item.queueDate.isNotEmpty ? '${item.queueDate} ' : ''}${item.formattedStartTimeWib} WIB',
                        style: AppTypography.helper.copyWith(
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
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

Future<String?> showDismissUnmatchedDialog(
  BuildContext context, {
  required UnmatchedPaymentItem unmatched,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DismissUnmatchedDialogBody(unmatched: unmatched),
  );
}

class _DismissUnmatchedDialogBody extends StatefulWidget {
  const _DismissUnmatchedDialogBody({required this.unmatched});

  final UnmatchedPaymentItem unmatched;

  @override
  State<_DismissUnmatchedDialogBody> createState() => _DismissUnmatchedDialogBodyState();
}

class _DismissUnmatchedDialogBodyState extends State<_DismissUnmatchedDialogBody> {
  final TextEditingController _noteController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _submit() {
    final clean = sanitizeNoteText(_noteController.text, maxChars: 300);
    if (clean.length < 3) {
      setState(() => _error = 'Catatan wajib diisi minimal 3 karakter.');
      return;
    }
    Navigator.of(context).pop(clean);
  }

  @override
  Widget build(BuildContext context) {
    return AppModalDialog(
      title: 'Abaikan Mutasi Ini?',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tandai mutasi ${formatRupiah(widget.unmatched.amount)} (${widget.unmatched.appSource}) selesai tanpa mengikat ke tiket.',
            style: AppTypography.body,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('pv_dismiss_note_field'),
            controller: _noteController,
            maxLines: 2,
            maxLength: 300,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Catatan Penutupan (Wajib)',
              hintText: 'Contoh: Transfer salah kirim / sudah dikembalikan.',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('pv_dismiss_confirm_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.dangerSolid,
            foregroundColor: AppColors.textPrimary,
            minimumSize: const Size(0, 48),
          ),
          onPressed: _submit,
          child: const Text('Tandai Selesai'),
        ),
      ],
    );
  }
}
