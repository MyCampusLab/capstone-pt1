import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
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
                      context.go(
                        ref.read(appFlavorProvider).isPartner
                            ? AppRoutes.specialOrders
                            : AppRoutes.profile,
                      );
                    }
                  },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: context.appSurface,
            border: Border(top: BorderSide(color: context.appBorder)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: TactileScale(
                enabled: !actionState.isSubmitting,
                enableHaptics: true,
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('tenant_reg_cta_btn'),
                    onPressed: actionState.isSubmitting ? null : _nextStep,
                    child: Text(
                      actionState.isSubmitting
                          ? 'Mengirim...'
                          : (_step < 2 ? 'Lanjut' : 'Kirim Pengajuan'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Animated 3-step stepper header
              Material(
                color: context.appSurface,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: context.appBorder)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        for (var i = 0; i < stepLabels.length; i++)
                          Expanded(
                            child: _RegStepIndicator(
                              index: i,
                              label: stepLabels[i],
                              isActive: i == _step,
                              isCompleted: i < _step,
                              onTap: i < _step && !actionState.isSubmitting
                                  ? () {
                                      unawaited(HapticFeedback.selectionClick());
                                      setState(() {
                                        _step = i;
                                        _stepError = null;
                                      });
                                    }
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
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
                    AnimatedSwitcher(
                      duration: AppMotion.reduceMotion(context)
                          ? Duration.zero
                          : AppMotion.customerFade,
                      switchInCurve: AppMotion.customerCurve,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        if (AppMotion.reduceMotion(context)) return child;
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: animation.drive(
                              Tween<Offset>(
                                begin: const Offset(0, 0.02),
                                end: Offset.zero,
                              ),
                            ),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<int>(_step),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                        Semantics(
                          button: true,
                          selected: _packageCode == pkg,
                          child: AppCard(
                            key: Key('reg_pkg_${pkg.wireValue}'),
                            highlighted: _packageCode == pkg,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() => _packageCode = pkg);
                            },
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
                                        style: AppTypography.monoMetric.copyWith(
                                          color: AppColors.primaryLight,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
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
                            const SizedBox(height: 10),
                            _SummaryRow(label: 'Bisnis', value: _businessNameCtrl.text.trim()),
                            const SizedBox(height: 6),
                            _SummaryRow(label: 'Pemilik', value: _ownerNameCtrl.text.trim()),
                            const SizedBox(height: 6),
                            _SummaryRow(label: 'Email', value: _ownerEmailCtrl.text.trim()),
                            const SizedBox(height: 6),
                            _SummaryRow(label: 'Telepon', value: _ownerPhoneCtrl.text.trim()),
                            const SizedBox(height: 6),
                            _SummaryRow(label: 'Alamat', value: _addressCtrl.text.trim()),
                            if (_taxIdCtrl.text.trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _SummaryRow(label: 'NPWP', value: _taxIdCtrl.text.trim()),
                            ],
                            const SizedBox(height: 6),
                            _SummaryRow(
                              label: 'Dokumen Usaha',
                              value: _businessDoc?.fileName ?? '-',
                            ),
                            if (_taxDoc != null) ...[
                              const SizedBox(height: 6),
                              _SummaryRow(label: 'Foto NPWP', value: _taxDoc!.fileName),
                            ],
                            Divider(color: context.appBorder, height: 18),
                            _SummaryRow(
                              label: 'Paket',
                              value: '${_packageCode.label} (${formatRupiah(_packageCode.priceIdr)})',
                              valueColor: AppColors.primaryLight,
                              tabular: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                          ],
                        ),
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

class _RegStepIndicator extends StatelessWidget {
  const _RegStepIndicator({
    required this.index,
    required this.label,
    required this.isActive,
    required this.isCompleted,
    this.onTap,
  });

  final int index;
  final String label;
  final bool isActive;
  final bool isCompleted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.reduceMotion(context);
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: animDuration,
            curve: AppMotion.customerCurve,
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (isActive || isCompleted)
                  ? AppColors.primary
                  : context.appSurfaceElevated,
              shape: BoxShape.circle,
            ),
            child: isCompleted
                ? Icon(Icons.check_rounded, size: 14, color: context.appOnAccent)
                : Text(
                    '${index + 1}',
                    style: AppTypography.helper.copyWith(
                      fontFamily: AppTypography.monoFamily,
                      fontSize: 12,
                      color: isActive ? context.appOnAccent : AppColors.textMuted,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.helper.copyWith(
                color: isActive
                    ? AppColors.primaryLight
                    : (isCompleted ? AppColors.textPrimary : AppColors.textMuted),
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return Semantics(
        selected: isActive,
        label: 'Langkah ${index + 1}: $label',
        child: ExcludeSemantics(child: content),
      );
    }
    return Semantics(
      button: true,
      selected: isActive,
      label: 'Kembali ke langkah ${index + 1}: $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        child: ExcludeSemantics(child: content),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.tabular = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 4, child: Text(label, style: AppTypography.helper)),
        const SizedBox(width: 10),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.helper.copyWith(
              fontFamily: tabular ? AppTypography.monoFamily : null,
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: tabular ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}
