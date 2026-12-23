import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_store/data/partner_store_repository.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/providers/partner_store_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';

Future<void> showAddGalleryPhotoSheet(
  BuildContext context, {
  required String tenantId,
  required int suggestedSortOrder,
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
      builder: (_) => _AddGalleryPhotoSheetBody(
        tenantId: tenantId,
        suggestedSortOrder: suggestedSortOrder,
      ),
    );

class _AddGalleryPhotoSheetBody extends ConsumerStatefulWidget {
  const _AddGalleryPhotoSheetBody({
    required this.tenantId,
    required this.suggestedSortOrder,
  });

  final String tenantId;
  final int suggestedSortOrder;

  @override
  ConsumerState<_AddGalleryPhotoSheetBody> createState() => _AddGalleryPhotoSheetBodyState();
}

class _AddGalleryPhotoSheetBodyState extends ConsumerState<_AddGalleryPhotoSheetBody> {
  final TextEditingController _captionCtrl = TextEditingController();
  late final TextEditingController _sortCtrl;

  PickedProofImage? _pickedImage;
  UploadedStoreMedia? _uploaded;
  PartnerStoreRepository? _uploadedByRepo;
  bool _canDeleteUpload = false;
  bool _didCommit = false;
  bool _isPicking = false;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _sortCtrl = TextEditingController(text: '${widget.suggestedSortOrder}');
  }

  @override
  void dispose() {
    final stale = _uploaded;
    final repo = _uploadedByRepo;
    if (!_didCommit && _canDeleteUpload && stale != null && repo != null) {
      unawaited(repo.deleteStorePublicMedia(stale.storagePath));
    }
    _captionCtrl.dispose();
    _sortCtrl.dispose();
    super.dispose();
  }

  void _discardUploadIfDeterministic() {
    final stale = _uploaded;
    final repo = _uploadedByRepo;
    final shouldDelete = _canDeleteUpload;
    _uploaded = null;
    _uploadedByRepo = null;
    _canDeleteUpload = false;
    if (shouldDelete && stale != null && repo != null) {
      unawaited(repo.deleteStorePublicMedia(stale.storagePath));
    }
  }

  Future<void> _pick(ProofImageSource source) async {
    if (_isPicking || _isSubmitting) return;
    setState(() {
      _isPicking = true;
      _inlineError = null;
    });
    try {
      final picked = await ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      if (picked != null) {
        _discardUploadIfDeterministic();
        _pickedImage = picked;
      }
      setState(() => _isPicking = false);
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
        _inlineError = 'Gagal mengambil foto. Coba pilih ulang.';
      });
    }
  }

  Future<void> _save() async {
    if (_isSubmitting) return;
    final image = _pickedImage;
    if (image == null) {
      setState(() => _inlineError = 'Pilih foto galeri terlebih dahulu.');
      return;
    }
    final sortOrder = int.tryParse(_sortCtrl.text.trim());
    if (sortOrder == null || sortOrder < 0 || sortOrder > 9999) {
      setState(() => _inlineError = 'Urutan foto harus angka 0 sampai 9999.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final repo = ref.read(partnerStoreRepositoryProvider);
    final outcome = await ref.read(partnerStoreActionProvider.notifier).addGalleryPhoto(
          tenantId: widget.tenantId,
          image: image,
          caption: sanitizeNoteText(_captionCtrl.text, maxChars: 160),
          sortOrder: sortOrder,
          cachedUpload: _uploaded,
        );
    if (!mounted) {
      if (!outcome.ok && outcome.safeToDeleteUpload && outcome.uploaded != null) {
        unawaited(repo.deleteStorePublicMedia(outcome.uploaded!.storagePath));
      }
      return;
    }
    if (outcome.ok) {
      _didCommit = true;
      _uploaded = null;
      _uploadedByRepo = null;
      _canDeleteUpload = false;
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _uploaded = outcome.uploaded;
      _uploadedByRepo = outcome.uploaded != null ? repo : null;
      _canDeleteUpload = outcome.safeToDeleteUpload;
      _inlineError = outcome.errorMessage ?? 'Gagal menambahkan foto galeri.';
    });
  }

  @override
  Widget build(BuildContext context) {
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
                        'Tambah Foto Galeri',
                        style: AppTypography.sectionTitle.copyWith(color: AppColors.primaryLight),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (image != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    child: Image.memory(
                      image.bytes,
                      key: const Key('bg_picked_preview'),
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => SizedBox(
                        height: 180,
                        child: ColoredBox(
                          color: context.appSurfaceElevated,
                          child: const Icon(Icons.broken_image_outlined, size: 36),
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
                        key: const Key('bg_clear_picked_btn'),
                        onPressed: _isSubmitting
                            ? null
                            : () {
                                _discardUploadIfDeterministic();
                                setState(() => _pickedImage = null);
                              },
                        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: const Text('Hapus'),
                      ),
                    ],
                  ),
                ] else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('bg_pick_camera_btn'),
                        onPressed: _isPicking || _isSubmitting
                            ? null
                            : () => unawaited(_pick(ProofImageSource.camera)),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('Kamera'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('bg_pick_gallery_btn'),
                        onPressed: _isPicking || _isSubmitting
                            ? null
                            : () => unawaited(_pick(ProofImageSource.gallery)),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('Galeri'),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('bg_caption_field'),
                  controller: _captionCtrl,
                  enabled: !_isSubmitting,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Foto (opsional)',
                    hintText: 'Contoh: Hasil Taper Fade',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('bg_sort_field'),
                  controller: _sortCtrl,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Urutan Tampil (0–9999)',
                  ),
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('bg_inline_error_banner'),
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
                  const Center(child: AppLoadingIndicator())
                else
                  ElevatedButton.icon(
                    key: const Key('bg_save_photo_btn'),
                    onPressed: () => unawaited(_save()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: const Text('Unggah ke Galeri'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showEditGalleryPhotoSheet(
  BuildContext context, {
  required PartnerGalleryPhotoItem photo,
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
      builder: (_) => _EditGalleryPhotoSheetBody(photo: photo),
    );

class _EditGalleryPhotoSheetBody extends ConsumerStatefulWidget {
  const _EditGalleryPhotoSheetBody({required this.photo});

  final PartnerGalleryPhotoItem photo;

  @override
  ConsumerState<_EditGalleryPhotoSheetBody> createState() => _EditGalleryPhotoSheetBodyState();
}

class _EditGalleryPhotoSheetBodyState extends ConsumerState<_EditGalleryPhotoSheetBody> {
  late final TextEditingController _captionCtrl;
  late final TextEditingController _sortCtrl;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _captionCtrl = TextEditingController(text: widget.photo.caption ?? '');
    _sortCtrl = TextEditingController(text: '${widget.photo.sortOrder}');
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    _sortCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSubmitting) return;
    final sortOrder = int.tryParse(_sortCtrl.text.trim());
    if (sortOrder == null || sortOrder < 0 || sortOrder > 9999) {
      setState(() => _inlineError = 'Urutan foto harus angka 0 sampai 9999.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final outcome = await ref.read(partnerStoreActionProvider.notifier).updateGalleryPhoto(
          photoId: widget.photo.id,
          caption: sanitizeNoteText(_captionCtrl.text, maxChars: 160),
          sortOrder: sortOrder,
        );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal memperbarui foto.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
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
                    const Expanded(
                      child: Text('Edit Detail Foto', style: AppTypography.sectionTitle),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                TextField(
                  key: const Key('bg_edit_caption_field'),
                  controller: _captionCtrl,
                  enabled: !_isSubmitting,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Keterangan Foto (opsional)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('bg_edit_sort_field'),
                  controller: _sortCtrl,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Urutan Tampil (0–9999)'),
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSolid,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                    ),
                    child: Text(
                      _inlineError!,
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_isSubmitting)
                  const Center(child: AppLoadingIndicator())
                else
                  ElevatedButton.icon(
                    key: const Key('bg_edit_save_btn'),
                    onPressed: () => unawaited(_save()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Simpan Perubahan'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showGalleryPhotoZoomDialog(
  BuildContext context, {
  required PartnerGalleryPhotoItem photo,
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
                      child: Text(
                        photo.caption ?? 'Foto #${photo.sortOrder}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cardTitle,
                      ),
                    ),
                    IconButton(
                      key: const Key('bg_zoom_close_btn'),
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
                  key: const Key('bg_zoom_viewer'),
                  minScale: 1,
                  maxScale: 5,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: AppNetworkImage(
                        url: photo.imageUrl,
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
            ],
          ),
        ),
      ),
    );
