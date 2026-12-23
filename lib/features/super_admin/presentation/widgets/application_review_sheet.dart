import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ApplicationDecision = ({
  bool approved,
  String slug,
  String note,
});

Future<ApplicationDecision?> showApplicationReviewSheet(
  BuildContext context, {
  required SuperAdminApplicationItem application,
  required Future<String> Function(String storagePath) resolveSignedUrl,
}) {
  return showModalBottomSheet<ApplicationDecision>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.appSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => _ApplicationReviewBody(
      application: application,
      resolveSignedUrl: resolveSignedUrl,
    ),
  );
}

class _ApplicationReviewBody extends StatefulWidget {
  const _ApplicationReviewBody({
    required this.application,
    required this.resolveSignedUrl,
  });

  final SuperAdminApplicationItem application;
  final Future<String> Function(String storagePath) resolveSignedUrl;

  @override
  State<_ApplicationReviewBody> createState() => _ApplicationReviewBodyState();
}

class _ApplicationReviewBodyState extends State<_ApplicationReviewBody> {
  late final TextEditingController _slugCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  String? _inlineError;
  final Map<String, Future<String>> _docUrlFutures = {};

  @override
  void initState() {
    super.initState();
    _slugCtrl = TextEditingController(text: suggestTenantSlug(widget.application.businessName));
    final bPath = widget.application.businessDocPath;
    final tPath = widget.application.taxDocPath;
    if (bPath != null && bPath.isNotEmpty) {
      _docUrlFutures[bPath] = widget.resolveSignedUrl(bPath);
    }
    if (tPath != null && tPath.isNotEmpty) {
      _docUrlFutures[tPath] = widget.resolveSignedUrl(tPath);
    }
  }

  @override
  void dispose() {
    _slugCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _retryDocUrl(String path) {
    setState(() {
      _docUrlFutures[path] = widget.resolveSignedUrl(path);
    });
  }

  Future<void> _approve() async {
    final slug = _slugCtrl.text.trim().toLowerCase();
    if (!isValidTenantSlug(slug)) {
      setState(
        () => _inlineError = 'Slug hanya boleh huruf kecil, angka, dan tanda hubung (3–64 karakter).',
      );
      return;
    }
    final note = sanitizeNoteText(_noteCtrl.text, maxChars: 500);
    final needsExtraConfirm = widget.application.businessDocPath == null ||
        widget.application.packageCode != 'free_partner';
    if (needsExtraConfirm) {
      final warnings = <String>[
        if (widget.application.businessDocPath == null) 'Pemohon belum melampirkan dokumen usaha.',
        if (widget.application.packageCode != 'free_partner')
          'Paket ${widget.application.packageLabel} memerlukan konfirmasi pembayaran di luar sistem.',
      ];
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Konfirmasi Aktivasi Mitra?',
          content: Text(
            '${warnings.join(' ')} Tetap setujui dan aktifkan toko dengan slug "$slug"?',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('sa_confirm_approve_override_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: context.appOnAccent,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Tetap Setujui'),
            ),
          ],
        ),
      );
      if (!(confirmed ?? false) || !mounted) return;
    }
    Navigator.of(context).pop((approved: true, slug: slug, note: note));
  }

  void _reject() {
    final note = sanitizeNoteText(_noteCtrl.text, maxChars: 500);
    if (note.runes.length < 5) {
      setState(() => _inlineError = 'Alasan penolakan wajib diisi minimal 5 karakter.');
      return;
    }
    Navigator.of(context).pop((approved: false, slug: '', note: note));
  }

  Future<void> _openPdf(String url) async {
    if (!isSafeExternalDocUri(url)) {
      if (!mounted) return;
      setState(() => _inlineError = 'Tautan dokumen tidak aman untuk dibuka.');
      return;
    }
    try {
      final launched = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        setState(() => _inlineError = 'Gagal membuka dokumen PDF di browser.');
      }
    } on Object {
      if (!mounted) return;
      setState(() => _inlineError = 'Gagal membuka dokumen PDF di perangkat ini.');
    }
  }

  Future<void> _openImageZoomDialog(String title, String signedUrl) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: context.appBackground,
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: AppTypography.cardTitle)),
                  IconButton(
                    tooltip: 'Tutup',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image.network(
                  signedUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Gagal menampilkan gambar.', style: AppTypography.helper),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.application;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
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
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Review Pengajuan Mitra', style: AppTypography.sectionTitle),
                    AppStatusBadge(
                      label: app.statusLabel,
                      tone: switch (app.status) {
                        'approved' => AppBadgeTone.success,
                        'rejected' => AppBadgeTone.danger,
                        _ => AppBadgeTone.warning,
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_inlineError != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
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
                AppCard(
                  backgroundColor: context.appBackground,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(app.businessName, style: AppTypography.cardTitle),
                      if (app.legalName != null) ...[
                        const SizedBox(height: 2),
                        Text(app.legalName!, style: AppTypography.helper),
                      ],
                      const SizedBox(height: 8),
                      _DetailLine(label: 'Pemilik', value: app.ownerName),
                      _DetailLine(label: 'Email', value: app.ownerEmail),
                      _DetailLine(label: 'Telepon', value: app.ownerPhone),
                      _DetailLine(label: 'Alamat', value: app.address),
                      if (app.taxId != null) _DetailLine(label: 'NPWP / Tax ID', value: app.taxId!),
                      _DetailLine(label: 'Paket', value: app.packageLabel),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Dokumen KYC', style: AppTypography.cardTitle),
                const SizedBox(height: 8),
                if (!app.hasAnyDocument)
                  AppCard(
                    backgroundColor: context.appBackground,
                    child: const Text(
                      'Pemohon tidak melampirkan dokumen usaha atau pajak.',
                      style: AppTypography.helper,
                    ),
                  )
                else ...[
                  if (app.businessDocPath != null)
                    _KycDocPreview(
                      title: 'Dokumen Usaha',
                      path: app.businessDocPath!,
                      urlFuture: _docUrlFutures[app.businessDocPath!],
                      onOpenPdf: _openPdf,
                      onOpenZoom: _openImageZoomDialog,
                      onRetry: () => _retryDocUrl(app.businessDocPath!),
                    ),
                  if (app.businessDocPath != null && app.taxDocPath != null)
                    const SizedBox(height: 10),
                  if (app.taxDocPath != null)
                    _KycDocPreview(
                      title: 'Dokumen Pajak / NPWP',
                      path: app.taxDocPath!,
                      urlFuture: _docUrlFutures[app.taxDocPath!],
                      onOpenPdf: _openPdf,
                      onOpenZoom: _openImageZoomDialog,
                      onRetry: () => _retryDocUrl(app.taxDocPath!),
                    ),
                ],
                if (app.isPending) ...[
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('sa_review_slug_field'),
                    controller: _slugCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Slug Toko (URL unik)',
                      hintText: 'contoh: febrian-barbershop',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('sa_review_note_field'),
                    controller: _noteCtrl,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Catatan Review (wajib min. 5 karakter bila ditolak)',
                      hintText: 'Contoh: Dokumen usaha jelas dan terverifikasi.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ElevatedButton.icon(
                        key: const Key('sa_reject_app_btn'),
                        onPressed: _reject,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.dangerSolid,
                          foregroundColor: AppColors.textPrimary,
                          minimumSize: const Size(120, 48),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Tolak', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      TactileScale(
                        isPartner: true,
                        enableHaptics: true,
                        child: ElevatedButton.icon(
                          key: const Key('sa_approve_app_btn'),
                          onPressed: () => unawaited(_approve()),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: context.appOnAccent,
                            minimumSize: const Size(200, 48),
                          ),
                          icon: const Icon(Icons.verified_outlined, size: 18),
                          label: const Text(
                            'Setujui & Aktifkan',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (app.reviewNote != null) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    backgroundColor: context.appBackground,
                    child: _DetailLine(label: 'Catatan Review', value: app.reviewNote!),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textMuted),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}

class _KycDocPreview extends StatelessWidget {
  const _KycDocPreview({
    required this.title,
    required this.path,
    required this.urlFuture,
    required this.onOpenPdf,
    required this.onOpenZoom,
    required this.onRetry,
  });

  final String title;
  final String path;
  final Future<String>? urlFuture;
  final Future<void> Function(String url) onOpenPdf;
  final Future<void> Function(String title, String url) onOpenZoom;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final future = urlFuture;
    return AppCard(
      backgroundColor: context.appBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.helper.copyWith(
              color: AppColors.primaryLight,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (future == null)
            const Text('Path dokumen tidak tersedia.', style: AppTypography.helper)
          else
            FutureBuilder<String>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SizedBox(
                    height: 96,
                    child: Center(child: AppLoadingIndicator()),
                  );
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Gagal memuat dokumen KYC.',
                        style: AppTypography.helper.copyWith(color: AppColors.dangerText),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        onPressed: onRetry,
                        child: const Text('Muat Ulang'),
                      ),
                    ],
                  );
                }
                final signedUrl = snapshot.data!;
                if (isPdfDocPath(path)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(
                            Icons.picture_as_pdf_outlined,
                            color: AppColors.primary,
                            size: 28,
                          ),
                          Text(
                            'Berkas PDF terverifikasi',
                            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          key: Key('sa_open_pdf_$path'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          onPressed: () => unawaited(onOpenPdf(signedUrl)),
                          child: const Text('Buka Dokumen PDF'),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => unawaited(onOpenZoom(title, signedUrl)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                        child: SizedBox(
                          height: 180,
                          width: double.infinity,
                          child: ColoredBox(
                            color: context.appSurfaceElevated,
                            child: InteractiveViewer(
                              maxScale: 4,
                              child: AppNetworkImage(
                                url: signedUrl,
                                width: double.infinity,
                                height: 180,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Ketuk gambar untuk membuka tampilan zoom penuh.',
                      style: AppTypography.helper,
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
