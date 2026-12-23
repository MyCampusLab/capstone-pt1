import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/partnership/presentation/providers/partnership_providers.dart';
import 'package:go_router/go_router.dart';

class TenantRegistrationScreen extends ConsumerStatefulWidget {
  const TenantRegistrationScreen({super.key});

  @override
  ConsumerState<TenantRegistrationScreen> createState() => _TenantRegistrationScreenState();
}

class _TenantRegistrationScreenState extends ConsumerState<TenantRegistrationScreen> {
  int _step = 0;
  final _businessNameCtrl = TextEditingController();
  final _legalNameCtrl = TextEditingController();
  final _ownerNameCtrl = TextEditingController();
  final _ownerEmailCtrl = TextEditingController();
  final _ownerPhoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _taxIdCtrl = TextEditingController();

  PickedKycDocument? _businessDoc;
  PickedKycDocument? _taxDoc;
  bool _agreedTerms = false;
  TenantPackageCode _packageCode = TenantPackageCode.freePartner;
  String? _stepError;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authUserProvider).valueOrNull;
    if (user != null) {
      _ownerNameCtrl.text = user.fullName;
      _ownerEmailCtrl.text = user.email ?? '';
      _ownerPhoneCtrl.text = user.phone ?? '';
    }
  }

  @override
  void dispose() {
    _businessNameCtrl.dispose();
    _legalNameCtrl.dispose();
    _ownerNameCtrl.dispose();
    _ownerEmailCtrl.dispose();
    _ownerPhoneCtrl.dispose();
    _addressCtrl.dispose();
    _taxIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDoc({required bool isBusinessDoc}) async {
    try {
      final doc = await ref.read(kycDocumentPickerServiceProvider).pickDocument();
      if (doc == null || !mounted) return;
      setState(() {
        if (isBusinessDoc) {
          _businessDoc = doc;
        } else {
          _taxDoc = doc;
        }
        _stepError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _stepError = PartnershipFailure.fromError(error).message);
    }
  }

  bool _validateStep0() {
    if (sanitizeNoteText(_businessNameCtrl.text, maxChars: 120).runes.length < 2) {
      setState(() => _stepError = 'Nama barbershop minimal 2 karakter.');
      return false;
    }
    if (sanitizeNoteText(_ownerNameCtrl.text, maxChars: 120).runes.length < 2) {
      setState(() => _stepError = 'Nama pemilik wajib diisi.');
      return false;
    }
    final email = _ownerEmailCtrl.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _stepError = 'Masukkan email aktif pemilik.');
      return false;
    }
    if (sanitizeNoteText(_ownerPhoneCtrl.text, maxChars: 32).replaceAll(RegExp('[^0-9]'), '').length < 8) {
      setState(() => _stepError = 'Masukkan nomor telepon / WA yang valid.');
      return false;
    }
    if (sanitizeNoteText(_addressCtrl.text, maxChars: 300).runes.length < 6) {
      setState(() => _stepError = 'Alamat lengkap barbershop wajib diisi.');
      return false;
    }
    return true;
  }

  bool _validateStep1() {
    if (_businessDoc == null) {
      setState(() => _stepError = 'Unggah dokumen usaha atau foto KTP/lokasi (maks. 1 MB).');
      return false;
    }
    if (!_agreedTerms) {
      setState(() => _stepError = 'Centang persetujuan syarat kemitraan terlebih dahulu.');
      return false;
    }
    return true;
  }

  void _nextStep() {
    setState(() => _stepError = null);
    if (_step == 0 && !_validateStep0()) return;
    if (_step == 1 && !_validateStep1()) return;
    if (_step < 2) {
      setState(() => _step++);
    } else {
      unawaited(_submit());
    }
  }

  Future<void> _submit() async {
    final created = await ref.read(partnershipActionProvider.notifier).submit(
          TenantApplicationRequest(
            businessName: _businessNameCtrl.text,
            legalName: _legalNameCtrl.text,
            ownerName: _ownerNameCtrl.text,
            ownerEmail: _ownerEmailCtrl.text,
            ownerPhone: _ownerPhoneCtrl.text,
            address: _addressCtrl.text,
            taxId: _taxIdCtrl.text,
            packageCode: _packageCode,
            businessDoc: _businessDoc,
            taxDoc: _taxDoc,
          ),
        );
    if (created != null && mounted) {
      context.pushReplacement(AppRoutes.specialOrderDetailPath(created.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final actionState = ref.watch(partnershipActionProvider);

    ref.listen<PartnershipActionState>(partnershipActionProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        ref.read(partnershipActionProvider.notifier).clearMessages();
      }
    });

    const stepLabels = ['Bisnis', 'Dokumen', 'Paket'];

    return PopScope(
      canPop: _step == 0 && !actionState.isSubmitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !actionState.isSubmitting && _step > 0) {
          setState(() {
            _step--;
            _stepError = null;
          });
        }
      },
      child: Scaffold(
        backgroundColor: context.appBackground,
        appBar: AppBar(
          title: const Text('Daftar Mitra Barbershop'),
          leading: IconButton(
            tooltip: 'Kembali',
            onPressed: actionState.isSubmitting
                ? null
                : () {
                    if (_step > 0) {
                      setState(() {
                        _step--;
                        _stepError = null;
                      });
                    } else if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(AppRoutes.profile);
                    }
                  },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: context.appSurface,
              border: Border(top: BorderSide(color: context.appBorder)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('tenant_reg_cta_btn'),
                onPressed: actionState.isSubmitting ? null : _nextStep,
                child: Text(
                  actionState.isSubmitting
                      ? 'Mengirim...'
                      : (_step < 2 ? 'LANJUT' : 'KIRIM PENGAJUAN'),
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              // 3-step gold header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: context.appSurface,
                  border: Border(bottom: BorderSide(color: context.appBorder)),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < stepLabels.length; i++)
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: i <= _step ? AppColors.primary : context.appSurfaceElevated,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${i + 1}',
                                style: AppTypography.helper.copyWith(
                                  color: i <= _step ? context.appOnAccent : AppColors.textMuted,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                stepLabels[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.helper.copyWith(
                                  color: i == _step ? AppColors.primaryLight : AppColors.textMuted,
                                  fontWeight: i == _step ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  key: const Key('tenant_reg_scroll_list'),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  children: [
                    if (_stepError != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                          border: Border.all(color: AppColors.danger.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          _stepError!,
                          style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                        ),
                      ),
                    ],
                    if (_step == 0) ...[
                      const Text('Informasi Bisnis & Pemilik', style: AppTypography.sectionTitle),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('reg_business_name'),
                        controller: _businessNameCtrl,
                        maxLength: 120,
                        decoration: const InputDecoration(labelText: 'Nama Barbershop *'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _legalNameCtrl,
                        maxLength: 120,
                        decoration: const InputDecoration(labelText: 'Nama Badan Usaha (Opsional)'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('reg_owner_name'),
                        controller: _ownerNameCtrl,
                        maxLength: 120,
                        decoration: const InputDecoration(labelText: 'Nama Pemilik *'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('reg_owner_email'),
                        controller: _ownerEmailCtrl,
                        maxLength: 120,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email Admin Toko *'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('reg_owner_phone'),
                        controller: _ownerPhoneCtrl,
                        maxLength: 32,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Nomor Telepon / WA *'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('reg_address'),
                        controller: _addressCtrl,
                        maxLength: 300,
                        maxLines: 3,
                        decoration: const InputDecoration(labelText: 'Alamat Lengkap Toko *'),
                      ),
                    ] else if (_step == 1) ...[
                      const Text('Dokumen & Persetujuan', style: AppTypography.sectionTitle),
                      const SizedBox(height: 6),
                      Text(
                        'Unggah dokumen dalam format PDF, JPEG, PNG, atau WebP (maksimal 1 MB per berkas). Disimpan privat hanya untuk verifikasi admin.',
                        style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      AppFileUploadCard(
                        key: const Key('reg_business_doc_card'),
                        label: 'Dokumen Usaha / NIB / Foto Toko *',
                        hint: 'Maks. 1 MB (PDF/JPG/PNG/WebP)',
                        fileName: _businessDoc != null
                            ? '${_businessDoc!.fileName} (${_businessDoc!.sizeLabelKb})'
                            : null,
                        onTap: () => unawaited(_pickDoc(isBusinessDoc: true)),
                      ),
                      if (_businessDoc != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() => _businessDoc = null),
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('Hapus Dokumen Usaha'),
                          ),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _taxIdCtrl,
                        maxLength: 40,
                        decoration: const InputDecoration(labelText: 'Nomor NPWP (Opsional)'),
                      ),
                      const SizedBox(height: 12),
                      AppFileUploadCard(
                        key: const Key('reg_tax_doc_card'),
                        label: 'Foto NPWP (Opsional)',
                        hint: 'Maks. 1 MB (PDF/JPG/PNG/WebP)',
                        fileName: _taxDoc != null
                            ? '${_taxDoc!.fileName} (${_taxDoc!.sizeLabelKb})'
                            : null,
                        onTap: () => unawaited(_pickDoc(isBusinessDoc: false)),
                      ),
                      if (_taxDoc != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() => _taxDoc = null),
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('Hapus Foto NPWP'),
                          ),
                        ),
                      const SizedBox(height: 14),
                      CheckboxListTile(
                        key: const Key('reg_terms_checkbox'),
                        value: _agreedTerms,
                        activeColor: AppColors.primary,
                        checkColor: context.appOnAccent,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (value) => setState(() {
                          _agreedTerms = value ?? false;
                          _stepError = null;
                        }),
                        title: Text(
                          'Saya menyetujui Syarat Layanan & Kebijakan Privasi kemitraan Geges SmartBarber.',
                          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => unawaited(context.push(AppRoutes.terms)),
                          child: const Text('Baca Syarat Layanan'),
                        ),
                      ),
                    ] else ...[
                      const Text('Pilih Paket Kemitraan', style: AppTypography.sectionTitle),
                      const SizedBox(height: 12),
                      for (final pkg in TenantPackageCode.values) ...[
                        AppCard(
                          key: Key('reg_pkg_${pkg.wireValue}'),
                          highlighted: _packageCode == pkg,
                          onTap: () => setState(() => _packageCode = pkg),
                          child: Row(
                            children: [
                              Icon(
                                _packageCode == pkg
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                color: _packageCode == pkg ? AppColors.primary : AppColors.textMuted,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(pkg.label, style: AppTypography.cardTitle),
                                    const SizedBox(height: 2),
                                    Text(pkg.subtitle, style: AppTypography.helper),
                                    const SizedBox(height: 6),
                                    Text(
                                      formatRupiah(pkg.priceIdr),
                                      style: AppTypography.tabularMetric.copyWith(
                                        color: AppColors.primaryLight,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 8),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Ringkasan Pengajuan', style: AppTypography.cardTitle),
                            const SizedBox(height: 8),
                            Text('Bisnis: ${_businessNameCtrl.text.trim()}', style: AppTypography.helper),
                            Text('Pemilik: ${_ownerNameCtrl.text.trim()}', style: AppTypography.helper),
                            Text('Email: ${_ownerEmailCtrl.text.trim()}', style: AppTypography.helper),
                            Text('Telepon: ${_ownerPhoneCtrl.text.trim()}', style: AppTypography.helper),
                            Text('Alamat: ${_addressCtrl.text.trim()}', style: AppTypography.helper),
                            if (_taxIdCtrl.text.trim().isNotEmpty)
                              Text('NPWP: ${_taxIdCtrl.text.trim()}', style: AppTypography.helper),
                            Text(
                              'Dokumen Usaha: ${_businessDoc?.fileName ?? "-"}',
                              style: AppTypography.helper,
                            ),
                            if (_taxDoc != null)
                              Text(
                                'Foto NPWP: ${_taxDoc!.fileName}',
                                style: AppTypography.helper,
                              ),
                            Text(
                              'Paket: ${_packageCode.label} (${formatRupiah(_packageCode.priceIdr)})',
                              style: AppTypography.helper.copyWith(
                                color: AppColors.primaryLight,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
