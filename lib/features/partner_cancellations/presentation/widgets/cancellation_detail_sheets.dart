import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_cancellations/data/partner_cancellation_repository.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/providers/partner_cancellation_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';

const List<String> _refundQuickNotes = [
  'Dana telah ditransfer kembali ke pelanggan',
  'Pengajuan melewati batas waktu layanan',
  'Data rekening refund belum sesuai',
];

Future<void> showCancellationReviewSheet(
  BuildContext context, {
  required PartnerCancellationItem item,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CancellationReviewSheetBody(item: item),
    );

class _CancellationReviewSheetBody extends ConsumerStatefulWidget {
  const _CancellationReviewSheetBody({required this.item});

  final PartnerCancellationItem item;

  @override
  ConsumerState<_CancellationReviewSheetBody> createState() => _CancellationReviewSheetBodyState();
}

class _CancellationReviewSheetBodyState extends ConsumerState<_CancellationReviewSheetBody> {
  final TextEditingController _noteController = TextEditingController();
  PickedProofImage? _pickedImage;
  String? _uploadedProofPath;
  PartnerCancellationRepository? _uploadedByRepo;
  bool _didCommitApprove = false;
  bool _isPicking = false;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void dispose() {
    final stalePath = _uploadedProofPath;
    final staleRepo = _uploadedByRepo;
    if (!_didCommitApprove && stalePath != null && staleRepo != null) {
      unawaited(staleRepo.deleteUnreferencedRefundProof(stalePath));
    }
    _noteController.dispose();
    super.dispose();
  }

  void _clearPickedProof() {
    final stalePath = _uploadedProofPath;
    final staleRepo = _uploadedByRepo;
    setState(() {
      _pickedImage = null;
      _uploadedProofPath = null;
      _uploadedByRepo = null;
      _inlineError = null;
    });
    if (stalePath != null && staleRepo != null) {
      unawaited(staleRepo.deleteUnreferencedRefundProof(stalePath));
    }
  }

  Future<void> _pickProof(ProofImageSource source) async {
    if (_isPicking || _isSubmitting) return;
    setState(() {
      _isPicking = true;
      _inlineError = null;
    });
    try {
      final picked = await ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        if (picked != null) _pickedImage = picked;
      });
    } on PaymentFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _inlineError = e.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _inlineError = 'Gagal mengambil foto bukti refund. Coba pilih ulang.';
      });
    }
  }

  Future<void> _handleApprove() async {
    if (_isSubmitting) return;
    final cleanNote = sanitizeNoteText(_noteController.text, maxChars: 300);
    if (cleanNote.length < 3) {
      setState(() => _inlineError = 'Isi catatan refund minimal 3 karakter.');
      return;
    }
    final image = _pickedImage;
    if (image == null) {
      setState(() => _inlineError = 'Unggah foto bukti transfer refund terlebih dahulu.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final repo = ref.read(partnerCancellationRepositoryProvider);
    final outcome = await ref.read(partnerCancellationActionProvider.notifier).approveWithProof(
          item: widget.item,
          note: cleanNote,
          proofImage: image,
          existingProofPath: _uploadedProofPath,
        );
    if (!mounted) {
      if (!outcome.ok && outcome.uploadedPath != null) {
        unawaited(repo.deleteUnreferencedRefundProof(outcome.uploadedPath!));
      }
      return;
    }
    if (outcome.ok) {
      _didCommitApprove = true;
      _uploadedProofPath = null;
      _uploadedByRepo = null;
      Navigator.of(context).pop();
      return;
    }
    final nextPath = outcome.uploadedPath;
    setState(() {
      _isSubmitting = false;
      _uploadedProofPath = nextPath;
      _uploadedByRepo = nextPath != null ? repo : null;
      _inlineError = outcome.errorMessage ?? 'Gagal menyetujui refund.';
    });
  }

  Future<void> _handleReject() async {
    if (_isSubmitting) return;
    final cleanNote = sanitizeNoteText(_noteController.text, maxChars: 300);
    if (cleanNote.length < 3) {
      setState(() => _inlineError = 'Isi catatan alasan penolakan minimal 3 karakter.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Tolak Pengajuan Batal?',
        content: Text(
          'Tiket ${widget.item.ticketNumber} (${widget.item.customerName}) akan dikembalikan ke antrean aktif dan status pembayaran tetap lunas.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('cr_confirm_reject_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerSolid,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Tolak'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final outcome = await ref.read(partnerCancellationActionProvider.notifier).reject(
          reservationId: widget.item.reservationId,
          note: cleanNote,
        );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal menolak pengajuan refund.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final image = _pickedImage;

    return PopScope(
      canPop: !_isSubmitting,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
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
                        'Tinjau Refund ${item.ticketNumber}',
                        style: AppTypography.monoMetric.copyWith(
                          fontSize: 18,
                          color: AppColors.primaryLight,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                Text(
                  '${item.customerName} · ${item.barberLabel} · ${item.formattedStartWib}',
                  style: AppTypography.helper.copyWith(
                    color: AppColors.textSecondary,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
                if (item.cancellationReason != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.appSurfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(color: context.appBorder),
                    ),
                    child: Text(
                      'Alasan pelanggan: ${item.cancellationReason}',
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                AppCard(
                  highlighted: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Kalkulasi Potongan Admin 10%', style: AppTypography.cardTitle),
                      const SizedBox(height: 8),
                      _AmountRow(
                        label: 'Total Dibayar (${item.paymentMethodLabel})',
                        value: formatRupiah(item.effectivePaidAmount),
                      ),
                      const SizedBox(height: 4),
                      _AmountRow(
                        label: 'Potongan Admin (10%)',
                        value: '-${formatRupiah(item.effectiveAdminFee)}',
                        color: AppColors.warning,
                      ),
                      Divider(color: context.appBorder, height: 16),
                      _AmountRow(
                        label: 'Dana Dikembalikan ke Tamu',
                        value: formatRupiah(item.effectiveRefundAmount),
                        color: AppColors.success,
                        bold: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Catatan Kasir / Admin (wajib)', style: AppTypography.cardTitle),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in _refundQuickNotes)
                      ActionChip(
                        label: Text(
                          preset,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: _isSubmitting
                            ? null
                            : () {
                                setState(() {
                                  _noteController.text = preset;
                                  _inlineError = null;
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('cr_note_field'),
                  controller: _noteController,
                  enabled: !_isSubmitting,
                  maxLines: 2,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    hintText: 'Contoh: Transfer balik ke Dana 0812xxxx',
                  ),
                  onChanged: (_) {
                    if (_inlineError != null) setState(() => _inlineError = null);
                  },
                ),
                const SizedBox(height: 10),
                const Text(
                  'Bukti Transfer Refund (wajib untuk Setujui)',
                  style: AppTypography.cardTitle,
                ),
                const SizedBox(height: 8),
                if (image != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    child: Image.memory(
                      image.bytes,
                      key: const Key('cr_picked_proof_preview'),
                      height: 150,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        height: 150,
                        width: double.infinity,
                        color: context.appSurfaceElevated,
                        padding: const EdgeInsets.all(12),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.broken_image_outlined, color: AppColors.textMuted, size: 28),
                            SizedBox(height: 6),
                            Text(
                              'Pratinjau foto gagal ditampilkan. Pilih ulang jika file rusak.',
                              textAlign: TextAlign.center,
                              style: AppTypography.helper,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${image.fileName} (${(image.bytes.length / 1024).round()} KB)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
                        ),
                      ),
                      TextButton(
                        key: const Key('cr_clear_proof_btn'),
                        onPressed: _isSubmitting ? null : _clearPickedProof,
                        child: const Text('Hapus'),
                      ),
                    ],
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('cr_pick_camera_btn'),
                          onPressed: _isPicking || _isSubmitting
                              ? null
                              : () => unawaited(_pickProof(ProofImageSource.camera)),
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: const Icon(Icons.photo_camera_outlined, size: 18),
                          label: const Text('Kamera'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('cr_pick_gallery_btn'),
                          onPressed: _isPicking || _isSubmitting
                              ? null
                              : () => unawaited(_pickProof(ProofImageSource.gallery)),
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const Text('Galeri'),
                        ),
                      ),
                    ],
                  ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('cr_inline_error_banner'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSolid,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                    ),
                    child: Text(
                      _inlineError!,
                      style: AppTypography.helper.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_isSubmitting)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: AppLoadingIndicator(),
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!item.isEligibleForRefund) ...[
                        Container(
                          key: const Key('cr_ineligible_hint'),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            'Tiket ini tidak memenuhi syarat refund non-tunai (harus QRIS atau Transfer Manual terverifikasi).',
                            style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                      ElevatedButton.icon(
                        key: const Key('cr_approve_btn'),
                        onPressed: item.isEligibleForRefund ? () => unawaited(_handleApprove()) : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          foregroundColor: context.appOnAccent,
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.verified_rounded, size: 18),
                        label: const Text('Setujui & Kirim Refund'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('cr_reject_btn'),
                        onPressed: () => unawaited(_handleReject()),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.dangerText,
                          side: const BorderSide(color: AppColors.dangerText),
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.block_rounded, size: 18),
                        label: const Text('Tolak Refund'),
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

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.value,
    this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(label, style: AppTypography.helper)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTypography.body.copyWith(
                fontFamily: AppTypography.monoFamily,
                color: color ?? AppColors.textPrimary,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ),
        ],
      );
}

Future<void> showRefundProofZoomDialog(
  BuildContext context, {
  required String imageUrl,
  required PartnerCancellationItem item,
}) =>
    showDialog<void>(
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
                            '${item.ticketNumber} · ${item.customerName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.cardTitle,
                          ),
                          Text(
                            'Refund ${formatRupiah(item.effectiveRefundAmount)}',
                            style: AppTypography.helper.copyWith(
                              color: AppColors.success,
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('cr_zoom_close_btn'),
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
                  key: const Key('cr_proof_interactive_viewer'),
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
                        fallbackIcon: Icons.broken_image_outlined,
                      ),
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text(
                  'Cubit atau geser layar untuk memperbesar bukti. Jika gambar gagal tampil, tutup lalu tekan Lihat Bukti Refund lagi.',
                  textAlign: TextAlign.center,
                  style: AppTypography.helper,
                ),
              ),
            ],
          ),
        ),
      ),
    );
