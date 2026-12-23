import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_catalog/data/partner_catalog_repository.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/providers/partner_catalog_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';

Future<void> showBarberFormSheet(
  BuildContext context, {
  required String tenantId,
  required PartnerBarbersBoard board,
  PartnerBarberItem? existing,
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
      builder: (_) => _BarberFormSheetBody(
        tenantId: tenantId,
        board: board,
        existing: existing,
      ),
    );

class _BarberFormSheetBody extends ConsumerStatefulWidget {
  const _BarberFormSheetBody({
    required this.tenantId,
    required this.board,
    this.existing,
  });

  final String tenantId;
  final PartnerBarbersBoard board;
  final PartnerBarberItem? existing;

  @override
  ConsumerState<_BarberFormSheetBody> createState() => _BarberFormSheetBodyState();
}

class _BarberFormSheetBodyState extends ConsumerState<_BarberFormSheetBody> {
  late final TextEditingController _nameController;
  late final TextEditingController _chairController;
  late final TextEditingController _ageController;
  late final TextEditingController _quotaController;
  late final TextEditingController _commissionController;

  late double _speedVal;
  late bool _isReserveChair;
  String? _selectedUserId;

  PickedProofImage? _pickedImage;
  UploadedCatalogMedia? _uploadedAvatar;
  PartnerCatalogRepository? _uploadedByRepo;
  bool _canDeleteUploadedAvatar = false;
  bool _removeExistingAvatar = false;
  bool _didCommit = false;
  bool _isPicking = false;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? '');
    _chairController = TextEditingController(
      text: '${e?.chairNumber ?? widget.board.nextSuggestedChairNumber}',
    );
    _ageController = TextEditingController(text: e?.age?.toString() ?? '');
    _quotaController = TextEditingController(text: '${e?.annualLeaveQuota ?? 12}');
    _commissionController = TextEditingController(
      text: e?.commissionRate != null ? _formatNumberCompact(e!.commissionRate!) : '',
    );
    _speedVal = (e?.speedVal ?? 27.5).clamp(15.0, 45.0);
    _isReserveChair = e?.isReserveChair ?? false;
    _selectedUserId = e?.userId;
  }

  String _formatNumberCompact(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();

  @override
  void dispose() {
    final stale = _uploadedAvatar;
    final staleRepo = _uploadedByRepo;
    if (!_didCommit && _canDeleteUploadedAvatar && stale != null && staleRepo != null) {
      unawaited(staleRepo.deletePublicMediaObject(stale.storagePath));
    }
    _nameController.dispose();
    _chairController.dispose();
    _ageController.dispose();
    _quotaController.dispose();
    _commissionController.dispose();
    super.dispose();
  }

  void _discardUploadedAvatarIfAny({bool force = false}) {
    final stale = _uploadedAvatar;
    final staleRepo = _uploadedByRepo;
    final shouldDelete = force || _canDeleteUploadedAvatar;
    _uploadedAvatar = null;
    _uploadedByRepo = null;
    _canDeleteUploadedAvatar = false;
    if (shouldDelete && stale != null && staleRepo != null) {
      unawaited(staleRepo.deletePublicMediaObject(stale.storagePath));
    }
  }

  Future<void> _pickAvatar(ProofImageSource source) async {
    if (_isPicking || _isSubmitting) return;
    setState(() {
      _isPicking = true;
      _inlineError = null;
    });
    try {
      final picked = await ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      if (picked != null) {
        _discardUploadedAvatarIfAny(force: _canDeleteUploadedAvatar);
        setState(() {
          _isPicking = false;
          _pickedImage = picked;
          _removeExistingAvatar = false;
        });
      } else {
        setState(() => _isPicking = false);
      }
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
        _inlineError = 'Gagal mengambil foto kapster. Coba pilih ulang.';
      });
    }
  }

  void _clearAvatar() {
    if (_isSubmitting) return;
    _discardUploadedAvatarIfAny();
    setState(() {
      _pickedImage = null;
      _removeExistingAvatar = true;
      _inlineError = null;
    });
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final cleanName = sanitizeNoteText(_nameController.text, maxChars: 100);
    if (cleanName.isEmpty) {
      setState(() => _inlineError = 'Nama kapster wajib diisi.');
      return;
    }
    final chairNumber = int.tryParse(_chairController.text.trim());
    if (chairNumber == null || chairNumber < 1 || chairNumber > 50) {
      setState(() => _inlineError = 'Nomor kursi harus angka 1 sampai 50.');
      return;
    }
    final rawAge = _ageController.text.trim();
    int? age;
    if (rawAge.isNotEmpty) {
      age = int.tryParse(rawAge);
      if (age == null || age < 15 || age > 85) {
        setState(() => _inlineError = 'Umur harus angka 15 sampai 85 (atau kosongkan).');
        return;
      }
    }
    final quota = int.tryParse(_quotaController.text.trim());
    if (quota == null || quota < 0 || quota > 365) {
      setState(() => _inlineError = 'Kuota cuti tahunan harus angka 0 sampai 365.');
      return;
    }
    final rawComm = _commissionController.text.trim().replaceAll(',', '.');
    double? commission;
    if (rawComm.isNotEmpty) {
      commission = double.tryParse(rawComm);
      if (commission == null || !commission.isFinite || commission < 0 || commission > 100) {
        setState(() => _inlineError = 'Komisi harus angka 0 sampai 100% (atau kosongkan).');
        return;
      }
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });

    final repo = ref.read(partnerCatalogRepositoryProvider);
    final outcome = await ref.read(partnerCatalogActionProvider.notifier).saveBarber(
          tenantId: widget.tenantId,
          barberId: widget.existing?.id,
          name: cleanName,
          chairNumber: chairNumber,
          speedVal: double.parse(_speedVal.toStringAsFixed(1)),
          age: age,
          isReserveChair: _isReserveChair,
          annualLeaveQuota: quota,
          commissionRate: commission,
          existingAvatarUrl: widget.existing?.avatarUrl,
          removeAvatar: _removeExistingAvatar,
          newAvatar: _pickedImage,
          cachedAvatarUpload: _uploadedAvatar,
          userId: _selectedUserId,
        );

    if (!mounted) {
      // Only remove uploaded file on deterministic rejection so timeouts never orphan a committed row.
      if (!outcome.ok && outcome.safeToDeleteUpload && outcome.uploadedAvatar != null) {
        unawaited(repo.deletePublicMediaObject(outcome.uploadedAvatar!.storagePath));
      }
      return;
    }
    if (outcome.ok) {
      _didCommit = true;
      _uploadedAvatar = null;
      _uploadedByRepo = null;
      _canDeleteUploadedAvatar = false;
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _uploadedAvatar = outcome.uploadedAvatar;
      _uploadedByRepo = outcome.uploadedAvatar != null ? repo : null;
      _canDeleteUploadedAvatar = outcome.safeToDeleteUpload;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan data kapster.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isEdit = widget.existing != null;
    final existingAvatarUrl = _removeExistingAvatar ? null : widget.existing?.avatarUrl;
    final speedLabel = _speedVal <= 22.5
        ? 'Cepat'
        : _speedVal <= 32.5
            ? 'Standar'
            : 'Teliti';

    final stackPairs = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    final linkedByOtherIds = <String>{
      for (final b in widget.board.barbers)
        if (b.userId != null && b.id != widget.existing?.id) b.userId!,
    };
    final originalLinkedId = widget.existing?.userId;
    final selectableProfiles = [
      for (final p in widget.board.staffProfiles)
        if (!linkedByOtherIds.contains(p.id) && (!p.isSuspended || p.id == originalLinkedId)) p,
    ];
    final selectableIds = {for (final p in selectableProfiles) p.id};
    final hasHiddenLegacyLink =
        originalLinkedId != null && !selectableIds.contains(originalLinkedId);
    final showUserDropdown = widget.board.staffProfiles.isNotEmpty || originalLinkedId != null;
    final validDropdownIds = {
      ...selectableIds,
      if (hasHiddenLegacyLink) originalLinkedId,
    };
    final safeDropdownValue =
        (_selectedUserId != null && validDropdownIds.contains(_selectedUserId))
            ? _selectedUserId
            : null;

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
                        isEdit ? 'Edit Kapster' : 'Tambah Kapster',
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
                Center(
                  child: ClipOval(
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: _pickedImage != null
                          ? Image.memory(
                              _pickedImage!.bytes,
                              key: const Key('bm_avatar_preview'),
                              width: 96,
                              height: 96,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => ColoredBox(
                                color: context.appSurfaceElevated,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  color: AppColors.textMuted,
                                  size: 32,
                                ),
                              ),
                            )
                          : AppNetworkImage(
                              url: existingAvatarUrl,
                              width: 96,
                              height: 96,
                              fallbackIcon: Icons.person_rounded,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('bm_pick_camera_btn'),
                      onPressed: _isPicking || _isSubmitting
                          ? null
                          : () => unawaited(_pickAvatar(ProofImageSource.camera)),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Kamera'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('bm_pick_gallery_btn'),
                      onPressed: _isPicking || _isSubmitting
                          ? null
                          : () => unawaited(_pickAvatar(ProofImageSource.gallery)),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Galeri'),
                    ),
                    if (_pickedImage != null || existingAvatarUrl != null)
                      TextButton.icon(
                        key: const Key('bm_clear_avatar_btn'),
                        onPressed: _isSubmitting ? null : _clearAvatar,
                        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Hapus Foto'),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('bm_name_field'),
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Nama Kapster (wajib)',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                if (stackPairs) ...[
                  TextField(
                    key: const Key('bm_chair_field'),
                    controller: _chairController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'No. Kursi (1–50)',
                      prefixIcon: Icon(Icons.event_seat_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('bm_age_field'),
                    controller: _ageController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Umur (opsional)',
                      hintText: '15–85',
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('bm_chair_field'),
                          controller: _chairController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'No. Kursi (1–50)',
                            prefixIcon: Icon(Icons.event_seat_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('bm_age_field'),
                          controller: _ageController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Umur (opsional)',
                            hintText: '15–85',
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 14),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Kecepatan Kerja (X2)', style: AppTypography.cardTitle),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: AppStatusBadge(
                              label: '${_speedVal.toStringAsFixed(1)} mnt · $speedLabel',
                              tone: AppBadgeTone.primary,
                              compact: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Dipakai sistem Fuzzy Sugeno untuk menghitung estimasi durasi cukur.',
                        style: AppTypography.helper,
                      ),
                      Slider(
                        key: const Key('bm_speed_slider'),
                        value: _speedVal,
                        min: 15,
                        max: 45,
                        divisions: 60,
                        activeColor: AppColors.primary,
                        onChanged: _isSubmitting
                            ? null
                            : (v) => setState(() => _speedVal = (v * 2).round() / 2),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final preset in const [
                            (label: 'Cepat (20)', val: 20.0),
                            (label: 'Standar (27.5)', val: 27.5),
                            (label: 'Teliti (35)', val: 35.0),
                          ])
                            ChoiceChip(
                              label: Text(preset.label),
                              selected: (_speedVal - preset.val).abs() < 0.25,
                              onSelected: _isSubmitting
                                  ? null
                                  : (_) => setState(() => _speedVal = preset.val),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (stackPairs) ...[
                  TextField(
                    key: const Key('bm_quota_field'),
                    controller: _quotaController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Kuota Cuti/Tahun',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('bm_commission_field'),
                    controller: _commissionController,
                    enabled: !_isSubmitting,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}([.,]\d{0,2})?$')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Komisi % (opsional)',
                      hintText: '0–100',
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('bm_quota_field'),
                          controller: _quotaController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Kuota Cuti/Tahun',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('bm_commission_field'),
                          controller: _commissionController,
                          enabled: !_isSubmitting,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}([.,]\d{0,2})?$')),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Komisi % (opsional)',
                            hintText: '0–100',
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                SwitchListTile.adaptive(
                  key: const Key('bm_reserve_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kursi Cadangan (Walk-in)', style: AppTypography.cardTitle),
                  subtitle: const Text(
                    'Tidak ikut pembagian otomatis antrean online pelanggan.',
                    style: AppTypography.helper,
                  ),
                  value: _isReserveChair,
                  activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                  activeThumbColor: AppColors.primary,
                  onChanged: _isSubmitting ? null : (v) => setState(() => _isReserveChair = v),
                ),
                if (showUserDropdown) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String?>(
                    key: const Key('bm_user_link_dropdown'),
                    initialValue: safeDropdownValue,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Tautkan Akun Login Kapster (opsional)',
                      prefixIcon: Icon(Icons.link_rounded),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        child: Text('Tidak terhubung', overflow: TextOverflow.ellipsis),
                      ),
                      if (hasHiddenLegacyLink)
                        DropdownMenuItem<String?>(
                          value: originalLinkedId,
                          child: const Text(
                            'Akun tertaut tidak aktif / bukan kapster',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      for (final p in selectableProfiles)
                        DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(
                            '${p.fullName}${p.email != null ? ' (${p.email})' : ''}${p.isSuspended ? ' (Dinonaktifkan)' : ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged:
                        _isSubmitting ? null : (v) => setState(() => _selectedUserId = v),
                  ),
                ],
                if (_inlineError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('bm_inline_error_banner'),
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
                const SizedBox(height: 16),
                if (_isSubmitting)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: AppLoadingIndicator(),
                    ),
                  )
                else
                  ElevatedButton.icon(
                    key: const Key('bm_save_barber_btn'),
                    onPressed: () => unawaited(_submit()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(isEdit ? 'Simpan Perubahan' : 'Tambah Kapster'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showBarberScheduleSheet(
  BuildContext context, {
  required PartnerBarberItem barber,
  required String todayWib,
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
      builder: (_) => _BarberScheduleSheetBody(barber: barber, todayWib: todayWib),
    );

class _BarberScheduleSheetBody extends ConsumerStatefulWidget {
  const _BarberScheduleSheetBody({
    required this.barber,
    required this.todayWib,
  });

  final PartnerBarberItem barber;
  final String todayWib;

  @override
  ConsumerState<_BarberScheduleSheetBody> createState() => _BarberScheduleSheetBodyState();
}

class _BarberScheduleSheetBodyState extends ConsumerState<_BarberScheduleSheetBody> {
  late Set<String> _weeklyOffDays;
  late List<PartnerBarberOffDate> _offDates;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _weeklyOffDays = widget.barber.weeklyOffDays.toSet();
    _offDates = List<PartnerBarberOffDate>.from(widget.barber.upcomingOffDates);
  }

  DateTime _todayDate() {
    final parsed = DateTime.tryParse(widget.todayWib);
    if (parsed != null) return DateTime(parsed.year, parsed.month, parsed.day);
    final wib = DateTime.now().toUtc().add(const Duration(hours: 7));
    return DateTime(wib.year, wib.month, wib.day);
  }

  String _formatIsoDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _addOffDate() async {
    final today = _todayDate();
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    final iso = _formatIsoDate(picked);
    if (_offDates.any((d) => d.offDate == iso)) {
      setState(() => _inlineError = 'Tanggal $iso sudah ada di daftar cuti.');
      return;
    }

    final reason = await showDialog<String?>(
      context: context,
      builder: (_) => _AddOffDateReasonDialog(isoDate: iso),
    );
    if (reason == null || !mounted) return;

    setState(() {
      _inlineError = null;
      _offDates
        ..add(PartnerBarberOffDate(offDate: iso, reason: reason.isEmpty ? null : reason))
        ..sort((a, b) => a.offDate.compareTo(b.offDate));
    });
  }

  List<PartnerBarberBookedDate> _computeAffectedBookedDates() {
    if (widget.barber.futureBookedDates.isEmpty) return const [];
    final offDateSet = {for (final d in _offDates) d.offDate};
    final affected = <PartnerBarberBookedDate>[];
    for (final booked in widget.barber.futureBookedDates) {
      final parsed = DateTime.tryParse(booked.queueDate);
      final weekdayKey = parsed != null ? kIndonesianWeekdays[parsed.weekday - 1].key : '';
      if (offDateSet.contains(booked.queueDate) || _weeklyOffDays.contains(weekdayKey)) {
        affected.add(booked);
      }
    }
    return affected;
  }

  Future<void> _save() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final orderedDays = [
      for (final entry in kIndonesianWeekdays)
        if (_weeklyOffDays.contains(entry.key)) entry.key,
    ];
    final outcome = await ref.read(partnerCatalogActionProvider.notifier).saveBarberSchedule(
          barberId: widget.barber.id,
          weeklyOffDays: orderedDays,
          offDates: _offDates,
        );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan jadwal libur.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final affectedBookings = _computeAffectedBookedDates();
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
                        'Jadwal Libur · ${widget.barber.name}',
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
                const Text('Libur Rutin Mingguan', style: AppTypography.cardTitle),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in kIndonesianWeekdays)
                      FilterChip(
                        key: Key('bm_weekday_${entry.key}'),
                        label: Text(entry.label),
                        selected: _weeklyOffDays.contains(entry.key),
                        onSelected: _isSubmitting
                            ? null
                            : (selected) {
                                setState(() {
                                  if (selected) {
                                    _weeklyOffDays.add(entry.key);
                                  } else {
                                    _weeklyOffDays.remove(entry.key);
                                  }
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Tanggal Cuti Khusus', style: AppTypography.cardTitle),
                    ),
                    OutlinedButton.icon(
                      key: const Key('bm_add_offdate_btn'),
                      onPressed: _isSubmitting ? null : () => unawaited(_addOffDate()),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.event_busy_rounded, size: 18),
                      label: const Text('Tambah'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_offDates.isEmpty)
                  const Text(
                    'Belum ada tanggal cuti khusus mendatang.',
                    style: AppTypography.helper,
                  )
                else
                  Column(
                    children: [
                      for (final d in _offDates)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: context.appSurfaceElevated,
                            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            border: Border.all(color: context.appBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.offDate,
                                      style: AppTypography.cardTitle.copyWith(
                                        fontFeatures: AppTypography.tabular,
                                      ),
                                    ),
                                    if (d.reason != null)
                                      Text(d.reason!, style: AppTypography.helper),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: Key('bm_remove_offdate_${d.offDate}'),
                                tooltip: 'Hapus tanggal cuti',
                                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                onPressed: _isSubmitting
                                    ? null
                                    : () => setState(() => _offDates.remove(d)),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                if (affectedBookings.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('bm_schedule_booking_warning'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      'Perhatian: jadwal libur beririsan dengan antrean aktif pada '
                      '${affectedBookings.map((b) => '${b.queueDate} (${b.count})').join(', ')}.',
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                ],
                if (_inlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('bm_schedule_error_banner'),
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
                const SizedBox(height: 16),
                if (_isSubmitting)
                  const Center(child: AppLoadingIndicator())
                else
                  ElevatedButton.icon(
                    key: const Key('bm_save_schedule_btn'),
                    onPressed: () => unawaited(_save()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Simpan Jadwal'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showBarberPricesSheet(
  BuildContext context, {
  required PartnerBarberItem barber,
  required List<PartnerServiceOption> services,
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
      builder: (_) => _BarberPricesSheetBody(barber: barber, services: services),
    );

class _BarberPricesSheetBody extends ConsumerStatefulWidget {
  const _BarberPricesSheetBody({
    required this.barber,
    required this.services,
  });

  final PartnerBarberItem barber;
  final List<PartnerServiceOption> services;

  @override
  ConsumerState<_BarberPricesSheetBody> createState() => _BarberPricesSheetBodyState();
}

class _BarberPricesSheetBodyState extends ConsumerState<_BarberPricesSheetBody> {
  final Map<String, TextEditingController> _controllers = {};
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    final existingMap = {
      for (final o in widget.barber.priceOverrides) o.serviceId: o.price,
    };
    for (final s in widget.services) {
      final preset = existingMap[s.id];
      _controllers[s.id] = TextEditingController(
        text: preset != null ? preset.round().toString() : '',
      );
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSubmitting) return;
    final overrides = <String, double>{};
    for (final s in widget.services) {
      final raw = _controllers[s.id]!.text.trim().replaceAll('.', '').replaceAll(',', '.');
      if (raw.isEmpty) continue;
      final parsed = double.tryParse(raw);
      if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 10000000) {
        setState(
          () => _inlineError = 'Tarif khusus "${s.name}" harus angka Rp 0 hingga Rp 10.000.000.',
        );
        return;
      }
      overrides[s.id] = parsed;
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final outcome = await ref.read(partnerCatalogActionProvider.notifier).saveBarberPriceOverrides(
          barberId: widget.barber.id,
          overridesByServiceId: overrides,
        );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan tarif khusus.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final archivedOverrides =
        widget.barber.priceOverrides.where((o) => !o.serviceIsActive).toList(growable: false);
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
                        'Tarif Khusus · ${widget.barber.name}',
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
                const Text(
                  'Kosongkan kolom jika kapster menggunakan tarif standar layanan.',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: 12),
                if (widget.services.isEmpty)
                  const Text(
                    'Belum ada layanan aktif di toko ini.',
                    style: AppTypography.helper,
                  )
                else
                  for (final s in widget.services) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.name, style: AppTypography.cardTitle),
                                Text(
                                  'Standar: ${formatRupiah(s.price)}',
                                  style: AppTypography.helper.copyWith(
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        key: Key('bm_override_field_${s.id}'),
                                        controller: _controllers[s.id],
                                        enabled: !_isSubmitting,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                        decoration: const InputDecoration(
                                          prefixText: 'Rp ',
                                          hintText: 'Pakai tarif standar',
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Reset ke standar',
                                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => setState(() => _controllers[s.id]!.clear()),
                                      icon: const Icon(Icons.clear_rounded),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                if (archivedOverrides.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('bm_archived_overrides_notice'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.appSurfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(color: context.appBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tarif khusus layanan diarsipkan (tetap tersimpan otomatis):',
                          style: AppTypography.helper,
                        ),
                        const SizedBox(height: 6),
                        for (final ao in archivedOverrides)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${ao.serviceName} · ${formatRupiah(ao.price)}',
                                    style: AppTypography.helper.copyWith(
                                      color: AppColors.textSecondary,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Flexible(
                                  child: AppStatusBadge(
                                    label: 'Diarsipkan',
                                    tone: AppBadgeTone.neutral,
                                    compact: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (_inlineError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('bm_prices_error_banner'),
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
                else if (widget.services.isNotEmpty)
                  ElevatedButton.icon(
                    key: const Key('bm_save_prices_btn'),
                    onPressed: () => unawaited(_save()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Simpan Tarif Khusus'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddOffDateReasonDialog extends StatefulWidget {
  const _AddOffDateReasonDialog({required this.isoDate});

  final String isoDate;

  @override
  State<_AddOffDateReasonDialog> createState() => _AddOffDateReasonDialogState();
}

class _AddOffDateReasonDialogState extends State<_AddOffDateReasonDialog> {
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppModalDialog(
        title: 'Tambah Cuti ${widget.isoDate}',
        content: TextField(
          key: const Key('bm_offdate_reason_field'),
          controller: _reasonController,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: 'Alasan cuti (opsional)',
            hintText: 'Contoh: Acara keluarga',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('bm_offdate_confirm_btn'),
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.of(context).pop(
              sanitizeNoteText(_reasonController.text, maxChars: 120),
            ),
            child: const Text('Tambahkan'),
          ),
        ],
      );
}
