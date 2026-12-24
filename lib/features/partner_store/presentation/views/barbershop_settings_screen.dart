import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_store/data/partner_store_repository.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/providers/partner_store_providers.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/widgets/qris_scanner_sheet.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';

class BarbershopSettingsScreen extends ConsumerStatefulWidget {
  const BarbershopSettingsScreen({super.key});

  @override
  ConsumerState<BarbershopSettingsScreen> createState() => _BarbershopSettingsScreenState();
}

class _BarbershopSettingsScreenState extends ConsumerState<BarbershopSettingsScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _ownerCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _addressCtrl = TextEditingController();
  final TextEditingController _mapsCtrl = TextEditingController();
  final TextEditingController _chairsCtrl = TextEditingController();
  final TextEditingController _washChairsCtrl = TextEditingController();
  final TextEditingController _selectionFeeCtrl = TextEditingController();
  final TextEditingController _customFacilityCtrl = TextEditingController();
  final TextEditingController _igHandleCtrl = TextEditingController();
  final TextEditingController _waUrlCtrl = TextEditingController();
  final TextEditingController _igUrlCtrl = TextEditingController();
  final TextEditingController _tiktokUrlCtrl = TextEditingController();
  final TextEditingController _websiteUrlCtrl = TextEditingController();
  final TextEditingController _qrisCtrl = TextEditingController();
  final TextEditingController _bankNameCtrl = TextEditingController();
  final TextEditingController _bankNumCtrl = TextEditingController();
  final TextEditingController _bankHolderCtrl = TextEditingController();

  String? _hydratedTenantId;
  DateTime? _lastSeenUpdatedAt;
  String? _lastSeenRemoteSecret;
  bool _hasCommittedAvatarOverride = false;
  String? _committedAvatarUrl;
  bool _hasCommittedCoverOverride = false;
  String? _committedCoverUrl;
  bool _isPickingMedia = false;
  bool _isModalOpen = false;
  bool _revealSecret = false;
  String? _latestSecretOverride;
  StaticQrisValidationResult? _qrisCheck;
  String? _inlineError;

  String _openTime = '09:00';
  String _closeTime = '21:00';
  bool _hasCashierDesk = false;
  bool _allowPayAtShop = false;
  String? _defaultOffDay;
  List<String> _facilities = [];
  Set<String> _allowedSources = {...kDefaultAllowedAppSources};

  PickedProofImage? _pickedAvatar;
  UploadedStoreMedia? _uploadedAvatar;
  bool _canDeleteAvatar = false;
  bool _removeAvatar = false;

  PickedProofImage? _pickedCover;
  UploadedStoreMedia? _uploadedCover;
  bool _canDeleteCover = false;
  bool _removeCover = false;

  PartnerStoreRepository? _cleanupRepo;

  @override
  void dispose() {
    final repo = _cleanupRepo;
    if (repo != null) {
      if (_canDeleteAvatar && _uploadedAvatar != null) {
        unawaited(repo.deleteStorePublicMedia(_uploadedAvatar!.storagePath));
      }
      if (_canDeleteCover && _uploadedCover != null) {
        unawaited(repo.deleteStorePublicMedia(_uploadedCover!.storagePath));
      }
    }
    for (final c in [
      _nameCtrl,
      _ownerCtrl,
      _phoneCtrl,
      _addressCtrl,
      _mapsCtrl,
      _chairsCtrl,
      _washChairsCtrl,
      _selectionFeeCtrl,
      _customFacilityCtrl,
      _igHandleCtrl,
      _waUrlCtrl,
      _igUrlCtrl,
      _tiktokUrlCtrl,
      _websiteUrlCtrl,
      _qrisCtrl,
      _bankNameCtrl,
      _bankNumCtrl,
      _bankHolderCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _updateQrisValidation(String raw) {
    final trimmed = raw.trim();
    _qrisCheck = trimmed.isEmpty ? null : validateStaticQris(trimmed);
  }

  void _discardUploadIfDeterministic({required bool isAvatar}) {
    final repo = _cleanupRepo;
    if (isAvatar) {
      final stale = _uploadedAvatar;
      final shouldDelete = _canDeleteAvatar;
      _uploadedAvatar = null;
      _canDeleteAvatar = false;
      if (shouldDelete && stale != null && repo != null) {
        unawaited(repo.deleteStorePublicMedia(stale.storagePath));
      }
    } else {
      final stale = _uploadedCover;
      final shouldDelete = _canDeleteCover;
      _uploadedCover = null;
      _canDeleteCover = false;
      if (shouldDelete && stale != null && repo != null) {
        unawaited(repo.deleteStorePublicMedia(stale.storagePath));
      }
    }
  }

  void _hydrateFrom(PartnerTenantSettings s) {
    if (_hydratedTenantId == s.id) {
      if (s.updatedAt != null && s.updatedAt != _lastSeenUpdatedAt) {
        _hasCommittedAvatarOverride = false;
        _committedAvatarUrl = null;
        _hasCommittedCoverOverride = false;
        _committedCoverUrl = null;
      }
      _lastSeenUpdatedAt = s.updatedAt;
      // Clear local secret override once Realtime delivers a newer server secret.
      if (_latestSecretOverride != null &&
          s.webhookSecret != null &&
          s.webhookSecret != _lastSeenRemoteSecret) {
        _latestSecretOverride = null;
      }
      _lastSeenRemoteSecret = s.webhookSecret;
      return;
    }
    if (_hydratedTenantId != null && _hydratedTenantId != s.id) {
      _discardUploadIfDeterministic(isAvatar: true);
      _discardUploadIfDeterministic(isAvatar: false);
      _pickedAvatar = null;
      _removeAvatar = false;
      _pickedCover = null;
      _removeCover = false;
      _latestSecretOverride = null;
      _revealSecret = false;
      _inlineError = null;
    }
    _hasCommittedAvatarOverride = false;
    _committedAvatarUrl = null;
    _hasCommittedCoverOverride = false;
    _committedCoverUrl = null;
    _hydratedTenantId = s.id;
    _lastSeenUpdatedAt = s.updatedAt;
    _lastSeenRemoteSecret = s.webhookSecret;
    _nameCtrl.text = s.name;
    _ownerCtrl.text = s.ownerName;
    _phoneCtrl.text = s.phone;
    _addressCtrl.text = s.address;
    _mapsCtrl.text = s.googleMapsUrl ?? '';
    _openTime = s.openTime;
    _closeTime = s.closeTime;
    _chairsCtrl.text = '${s.chairsCount}';
    _washChairsCtrl.text = '${s.washChairsCount}';
    _hasCashierDesk = s.hasCashierDesk;
    _allowPayAtShop = s.allowPayAtShop;
    _defaultOffDay = s.defaultOffDay;
    _selectionFeeCtrl.text = s.barberSelectionFee == s.barberSelectionFee.roundToDouble()
        ? s.barberSelectionFee.round().toString()
        : s.barberSelectionFee.toString();
    _facilities = List<String>.from(s.facilities);
    _igHandleCtrl.text = s.instagramHandle ?? '';
    _waUrlCtrl.text = s.socialLinks['whatsapp'] ?? '';
    _igUrlCtrl.text = s.socialLinks['instagram'] ?? '';
    _tiktokUrlCtrl.text = s.socialLinks['tiktok'] ?? '';
    _websiteUrlCtrl.text = s.socialLinks['website'] ?? '';
    _qrisCtrl.text = s.qrisRawPayload ?? '';
    _updateQrisValidation(_qrisCtrl.text);
    _bankNameCtrl.text = s.bankAccountInfo?.bankName ?? '';
    _bankNumCtrl.text = s.bankAccountInfo?.accountNumber ?? '';
    _bankHolderCtrl.text = s.bankAccountInfo?.accountHolder ?? '';
    _allowedSources = _normalizeAllowedSources(s.allowedAppSources);
  }

  Set<String> _normalizeAllowedSources(List<String> raw) {
    final result = <String>{};
    for (final item in raw) {
      final clean = item.trim();
      if (clean.isEmpty) continue;
      final presetMatch = kDefaultAllowedAppSources.cast<String?>().firstWhere(
            (p) => p!.toLowerCase() == clean.toLowerCase(),
            orElse: () => null,
          );
      result.add(presetMatch ?? clean);
    }
    return result;
  }

  Future<void> _runWithModalGuard(Future<void> Function() action) async {
    if (_isModalOpen) return;
    _isModalOpen = true;
    try {
      await action();
    } finally {
      _isModalOpen = false;
    }
  }

  Future<void> _pickImage({required bool isAvatar, required ProofImageSource source}) async {
    if (_isPickingMedia) return;
    setState(() {
      _isPickingMedia = true;
      _inlineError = null;
    });
    try {
      final picked = await ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      if (picked != null) {
        final repo = _cleanupRepo;
        if (isAvatar) {
          if (_canDeleteAvatar && _uploadedAvatar != null && repo != null) {
            unawaited(repo.deleteStorePublicMedia(_uploadedAvatar!.storagePath));
          }
          _uploadedAvatar = null;
          _canDeleteAvatar = false;
          _pickedAvatar = picked;
          _removeAvatar = false;
        } else {
          if (_canDeleteCover && _uploadedCover != null && repo != null) {
            unawaited(repo.deleteStorePublicMedia(_uploadedCover!.storagePath));
          }
          _uploadedCover = null;
          _canDeleteCover = false;
          _pickedCover = picked;
          _removeCover = false;
        }
      }
      setState(() => _isPickingMedia = false);
    } on PaymentFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _isPickingMedia = false;
        _inlineError = e.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isPickingMedia = false;
        _inlineError = 'Gagal mengambil gambar. Coba pilih ulang.';
      });
    }
  }

  Future<void> _pickTime({required bool isOpenTime}) async {
    final current = (isOpenTime ? _openTime : _closeTime).split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(current.first) ?? (isOpenTime ? 9 : 21),
      minute: current.length > 1 ? (int.tryParse(current[1]) ?? 0) : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (isOpenTime) {
        _openTime = formatted;
      } else {
        _closeTime = formatted;
      }
      _inlineError = null;
    });
  }

  void _addCustomFacility() {
    final clean = sanitizeNoteText(_customFacilityCtrl.text, maxChars: 60);
    if (clean.isEmpty) return;
    if (_facilities.length >= 20) {
      setState(() => _inlineError = 'Maksimal 20 fasilitas per toko.');
      return;
    }
    if (!_facilities.any((f) => f.toLowerCase() == clean.toLowerCase())) {
      setState(() {
        _facilities.add(clean);
        _customFacilityCtrl.clear();
        _inlineError = null;
      });
    } else {
      _customFacilityCtrl.clear();
    }
  }

  Future<void> _scanQris() async => _runWithModalGuard(() async {
        final scanned = await showQrisScannerSheet(context);
        if (scanned == null || !mounted) return;
        setState(() {
          _qrisCtrl.text = scanned;
          _updateQrisValidation(scanned);
          _inlineError = null;
        });
      });

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$label disalin ke clipboard.'),
          backgroundColor: context.appSurfaceElevated,
        ),
      );
  }

  Future<void> _confirmRotateSecret(String tenantId) async => _runWithModalGuard(() async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AppModalDialog(
            title: 'Putar Secret Webhook?',
            content: const Text(
              'Secret lama langsung tidak berlaku. Anda harus memperbarui secret di aplikasi DompetKu agar verifikasi QRIS otomatis tetap berjalan.',
              style: AppTypography.body,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                key: const Key('bs_confirm_rotate_secret_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dangerSolid,
                  foregroundColor: AppColors.textPrimary,
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Ya, Putar Secret'),
              ),
            ],
          ),
        );
        if (!(confirmed ?? false) || !mounted) return;
        final res =
            await ref.read(partnerStoreActionProvider.notifier).rotateWebhookSecret(tenantId);
        if (!mounted) return;
        if (res.ok && res.newSecret != null) {
          setState(() {
            _latestSecretOverride = res.newSecret;
            _revealSecret = true;
          });
        }
      });

  Future<void> _save(PartnerTenantSettings settings) async {
    FocusScope.of(context).unfocus();
    final name = sanitizeNoteText(_nameCtrl.text, maxChars: 120);
    final owner = sanitizeNoteText(_ownerCtrl.text, maxChars: 120);
    final phone = sanitizeNoteText(_phoneCtrl.text, maxChars: 32);
    final address = sanitizeNoteText(_addressCtrl.text, maxChars: 300);

    if (name.length < 2 || owner.length < 2 || phone.length < 6 || address.length < 5) {
      setState(
        () => _inlineError = 'Nama toko, pemilik, telepon (min. 6 digit), dan alamat wajib diisi lengkap.',
      );
      return;
    }

    if (_openTime.compareTo(_closeTime) >= 0) {
      setState(() => _inlineError = 'Jam tutup harus lebih akhir dari jam buka.');
      return;
    }

    final chairs = int.tryParse(_chairsCtrl.text.trim());
    final washChairs = int.tryParse(_washChairsCtrl.text.trim());
    final fee = double.tryParse(_selectionFeeCtrl.text.trim().replaceAll('.', ''));
    if (chairs == null ||
        chairs < 1 ||
        chairs > 50 ||
        washChairs == null ||
        washChairs < 0 ||
        washChairs > 20 ||
        fee == null ||
        fee < 0 ||
        fee > 1000000) {
      setState(
        () => _inlineError = 'Periksa jumlah kursi potong (1–50), kursi keramas (0–20), dan biaya pilih kapster.',
      );
      return;
    }

    final rawQris = _qrisCtrl.text.trim();
    if (rawQris.isNotEmpty) {
      final check = validateStaticQris(rawQris);
      if (!check.isValid) {
        setState(() => _inlineError = 'QRIS statis tidak valid: ${check.reason}');
        return;
      }
    }

    final bankName = sanitizeNoteText(_bankNameCtrl.text, maxChars: 60);
    final bankNum = _bankNumCtrl.text.trim();
    final bankHolder = sanitizeNoteText(_bankHolderCtrl.text, maxChars: 100);
    BankAccountInfo? bankInfo;
    if (bankName.isNotEmpty || bankNum.isNotEmpty || bankHolder.isNotEmpty) {
      if (bankName.length < 2 || !RegExp(r'^[0-9][0-9 -]{3,31}$').hasMatch(bankNum)) {
        setState(
          () => _inlineError = 'Lengkapi nama bank (min. 2 huruf) dan nomor rekening angka yang valid.',
        );
        return;
      }
      bankInfo = BankAccountInfo(
        bankName: bankName,
        accountNumber: bankNum,
        accountHolder: bankHolder,
      );
    }

    if (_allowedSources.isEmpty) {
      setState(() => _inlineError = 'Pilih minimal satu sumber aplikasi webhook DompetKu.');
      return;
    }

    final socialLinks = <String, String>{};
    void putSocial(String key, String raw) {
      final clean = raw.trim();
      if (clean.isNotEmpty) socialLinks[key] = clean;
    }

    putSocial('whatsapp', _waUrlCtrl.text);
    putSocial('instagram', _igUrlCtrl.text);
    putSocial('tiktok', _tiktokUrlCtrl.text);
    putSocial('website', _websiteUrlCtrl.text);

    setState(() => _inlineError = null);
    final effectiveAvatarUrl =
        _hasCommittedAvatarOverride ? _committedAvatarUrl : settings.avatarUrl;
    final effectiveCoverUrl = _hasCommittedCoverOverride ? _committedCoverUrl : settings.coverUrl;
    final repo = ref.read(partnerStoreRepositoryProvider);
    _cleanupRepo = repo;
    final outcome = await ref.read(partnerStoreActionProvider.notifier).saveSettings(
          tenantId: settings.id,
          name: name,
          ownerName: owner,
          address: address,
          phone: phone,
          googleMapsUrl: _mapsCtrl.text.trim().isEmpty ? null : _mapsCtrl.text.trim(),
          instagramHandle: _igHandleCtrl.text.trim().isEmpty ? null : _igHandleCtrl.text.trim(),
          socialLinks: socialLinks,
          facilities: _facilities,
          existingAvatarUrl: effectiveAvatarUrl,
          removeAvatar: _removeAvatar,
          newAvatar: _pickedAvatar,
          cachedAvatarUpload: _uploadedAvatar,
          existingCoverUrl: effectiveCoverUrl,
          removeCover: _removeCover,
          newCover: _pickedCover,
          cachedCoverUpload: _uploadedCover,
          openTime: _openTime,
          closeTime: _closeTime,
          chairsCount: chairs,
          washChairsCount: washChairs,
          hasCashierDesk: _hasCashierDesk,
          defaultOffDay: _defaultOffDay,
          barberSelectionFee: fee,
          qrisRawPayload: rawQris.isEmpty ? null : rawQris,
          bankAccountInfo: bankInfo,
          allowedAppSources: _allowedSources.toList(growable: false),
        );

    if (!mounted) {
      if (!outcome.ok && outcome.safeToDeleteUploads) {
        if (outcome.uploadedAvatar != null) {
          unawaited(repo.deleteStorePublicMedia(outcome.uploadedAvatar!.storagePath));
        }
        if (outcome.uploadedCover != null) {
          unawaited(repo.deleteStorePublicMedia(outcome.uploadedCover!.storagePath));
        }
      }
      return;
    }
    if (outcome.ok) {
      setState(() {
        _hasCommittedAvatarOverride = true;
        _committedAvatarUrl = outcome.committedAvatarUrl;
        _hasCommittedCoverOverride = true;
        _committedCoverUrl = outcome.committedCoverUrl;
        _pickedAvatar = null;
        _uploadedAvatar = null;
        _canDeleteAvatar = false;
        _removeAvatar = false;
        _pickedCover = null;
        _uploadedCover = null;
        _canDeleteCover = false;
        _removeCover = false;
      });
      return;
    }
    setState(() {
      _uploadedAvatar = outcome.uploadedAvatar;
      _canDeleteAvatar = outcome.safeToDeleteUploads;
      _uploadedCover = outcome.uploadedCover;
      _canDeleteCover = outcome.safeToDeleteUploads;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan pengaturan toko.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(partnerTenantSettingsProvider);
    final actionState = ref.watch(partnerStoreActionProvider);
    final supabaseBaseUrl = ref.watch(supabaseBaseUrlProvider);

    ref.listen<PartnerStoreActionState>(partnerStoreActionProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        ref.read(partnerStoreActionProvider.notifier).clearMessages();
        return;
      }
      final info = next.infoMessage;
      if (info != null && info != previous?.infoMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
          );
        ref.read(partnerStoreActionProvider.notifier).clearMessages();
      }
    });

    final settings = settingsAsync.hasError ? null : settingsAsync.valueOrNull;
    if (settings != null) _hydrateFrom(settings);
    final isConnected = settings?.isRealtimeConnected ?? false;
    final canEdit = (settings?.isActive ?? false) && !actionState.isAnyBusy && !_isPickingMedia;
    final stackPairs = MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text('Profil Toko'),
        actions: [
          if (settings != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('bs_live_pill'),
                  label: isConnected ? 'LIVE' : 'TERJEDA',
                  tone: isConnected ? AppBadgeTone.success : AppBadgeTone.warning,
                  showDot: true,
                  compact: true,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: settings != null
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: context.appSurface,
                border: Border(top: BorderSide(color: context.appBorder)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: TactileScale(
                    isPartner: true,
                    enabled: canEdit,
                    enableHaptics: true,
                    child: ElevatedButton.icon(
                      key: const Key('bs_save_btn'),
                      onPressed: canEdit ? () => unawaited(_save(settings)) : null,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      icon: actionState.isBusyFor('save_settings')
                          ? const AppLoadingIndicator.button()
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(
                        actionState.isBusyFor('save_settings')
                            ? 'Menyimpan...'
                            : 'Simpan Profil Toko',
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: settingsAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerStoreFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Profil Toko',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerTenantSettingsProvider);
              },
            );
          },
          data: (live) {
            final rawQris = _qrisCtrl.text.trim();
            final qrisCheck = _qrisCheck;
            final webhookUrl = buildPermanentDompetkuWebhookUrl(
              supabaseUrl: supabaseBaseUrl,
              tenantSlug: live.slug,
            );
            final displaySecret = _latestSecretOverride ?? live.webhookSecret ?? '';
            final avatarUrl = _removeAvatar
                ? null
                : (_hasCommittedAvatarOverride ? _committedAvatarUrl : live.avatarUrl);
            final coverUrl = _removeCover
                ? null
                : (_hasCommittedCoverOverride ? _committedCoverUrl : live.coverUrl);

            return RefreshIndicator(
              onRefresh: () async {
                _hydratedTenantId = null;
                _lastSeenUpdatedAt = null;
                _hasCommittedAvatarOverride = false;
                _committedAvatarUrl = null;
                _hasCommittedCoverOverride = false;
                _committedCoverUrl = null;
                _latestSecretOverride = null;
                ref.invalidate(partnerTenantSettingsProvider);
                await ref.read(partnerTenantSettingsProvider.future).catchError((_) => live);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  if (!live.isActive) ...[
                    Container(
                      key: const Key('bs_inactive_tenant_banner'),
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                        border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
                      ),
                      child: Text(
                        'Toko sedang dinonaktifkan oleh Super Admin. Perubahan pengaturan dikunci sementara.',
                        style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                  if (_inlineError != null) ...[
                    Container(
                      key: const Key('bs_inline_error_banner'),
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSolid,
                        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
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
                  // 1. Foto & Identitas Toko
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Foto & Identitas Toko', style: AppTypography.sectionTitle),
                        const SizedBox(height: 12),
                        Center(
                          child: ClipOval(
                            child: SizedBox(
                              width: 88,
                              height: 88,
                              child: _pickedAvatar != null
                                  ? Image.memory(
                                      _pickedAvatar!.bytes,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => ColoredBox(
                                        color: context.appSurfaceElevated,
                                        child: const Icon(Icons.broken_image_outlined),
                                      ),
                                    )
                                  : AppNetworkImage(
                                      url: avatarUrl,
                                      width: 88,
                                      height: 88,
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
                              key: const Key('bs_avatar_camera_btn'),
                              onPressed: canEdit && !_isPickingMedia
                                  ? () => unawaited(
                                        _pickImage(
                                          isAvatar: true,
                                          source: ProofImageSource.camera,
                                        ),
                                      )
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.photo_camera_outlined, size: 18),
                              label: const Text('Avatar Kamera'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('bs_avatar_gallery_btn'),
                              onPressed: canEdit && !_isPickingMedia
                                  ? () => unawaited(
                                        _pickImage(
                                          isAvatar: true,
                                          source: ProofImageSource.gallery,
                                        ),
                                      )
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                              label: const Text('Avatar Galeri'),
                            ),
                            if (_pickedAvatar != null || avatarUrl != null)
                              TextButton.icon(
                                key: const Key('bs_clear_avatar_btn'),
                                onPressed: canEdit
                                    ? () {
                                        // Always clear cached upload reference so Save honors removeAvatar;
                                        // only delete the remote object if failure was deterministic (H3).
                                        _discardUploadIfDeterministic(isAvatar: true);
                                        setState(() {
                                          _pickedAvatar = null;
                                          _removeAvatar = true;
                                        });
                                      }
                                    : null,
                                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                label: const Text('Hapus'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                          child: SizedBox(
                            height: 110,
                            width: double.infinity,
                            child: _pickedCover != null
                                ? Image.memory(
                                    _pickedCover!.bytes,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => ColoredBox(
                                      color: context.appSurfaceElevated,
                                      child: const Icon(Icons.broken_image_outlined),
                                    ),
                                  )
                                : AppNetworkImage(
                                    url: coverUrl,
                                    height: 110,
                                    width: double.infinity,
                                    fallbackIcon: Icons.panorama_outlined,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: canEdit && !_isPickingMedia
                                  ? () => unawaited(
                                        _pickImage(
                                          isAvatar: false,
                                          source: ProofImageSource.gallery,
                                        ),
                                      )
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.image_outlined, size: 18),
                              label: const Text('Ubah Banner'),
                            ),
                            if (_pickedCover != null || coverUrl != null)
                              TextButton.icon(
                                key: const Key('bs_clear_cover_btn'),
                                onPressed: canEdit
                                    ? () {
                                        _discardUploadIfDeterministic(isAvatar: false);
                                        setState(() {
                                          _pickedCover = null;
                                          _removeCover = true;
                                        });
                                      }
                                    : null,
                                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                label: const Text('Hapus Banner'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const Key('bs_name_field'),
                          controller: _nameCtrl,
                          enabled: canEdit,
                          maxLength: 120,
                          decoration: const InputDecoration(labelText: 'Nama Barbershop (wajib)'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_owner_field'),
                          controller: _ownerCtrl,
                          enabled: canEdit,
                          maxLength: 120,
                          decoration: const InputDecoration(labelText: 'Nama Pemilik (wajib)'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_phone_field'),
                          controller: _phoneCtrl,
                          enabled: canEdit,
                          maxLength: 32,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Telepon / WhatsApp Toko',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_address_field'),
                          controller: _addressCtrl,
                          enabled: canEdit,
                          maxLines: 2,
                          maxLength: 300,
                          decoration: const InputDecoration(labelText: 'Alamat Lengkap'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_maps_field'),
                          controller: _mapsCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL Google Maps (opsional)',
                            hintText: 'https://maps.app.goo.gl/...',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 2. Jam Operasional & Kapasitas
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Jam Buka, Kapasitas & Libur', style: AppTypography.sectionTitle),
                        const SizedBox(height: 12),
                        if (stackPairs) ...[
                          OutlinedButton.icon(
                            key: const Key('bs_open_time_btn'),
                            onPressed: canEdit ? () => unawaited(_pickTime(isOpenTime: true)) : null,
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                            icon: const Icon(Icons.schedule_rounded, size: 18),
                            label: Text('Buka: $_openTime WIB'),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: const Key('bs_close_time_btn'),
                            onPressed: canEdit ? () => unawaited(_pickTime(isOpenTime: false)) : null,
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                            icon: const Icon(Icons.schedule_outlined, size: 18),
                            label: Text('Tutup: $_closeTime WIB'),
                          ),
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('bs_open_time_btn'),
                                  onPressed: canEdit
                                      ? () => unawaited(_pickTime(isOpenTime: true))
                                      : null,
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                  icon: const Icon(Icons.schedule_rounded, size: 18),
                                  label: Text('Buka $_openTime'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('bs_close_time_btn'),
                                  onPressed: canEdit
                                      ? () => unawaited(_pickTime(isOpenTime: false))
                                      : null,
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                  icon: const Icon(Icons.schedule_outlined, size: 18),
                                  label: Text('Tutup $_closeTime'),
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 12),
                        const Text('Hari Libur Rutin Mingguan', style: AppTypography.cardTitle),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('Tidak Ada'),
                              selected: _defaultOffDay == null,
                              onSelected: canEdit ? (_) => setState(() => _defaultOffDay = null) : null,
                            ),
                            for (final d in kIndonesianWeekdays)
                              ChoiceChip(
                                label: Text(d.label),
                                selected: _defaultOffDay == d.key,
                                onSelected: canEdit
                                    ? (_) => setState(() => _defaultOffDay = d.key)
                                    : null,
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (stackPairs) ...[
                          TextField(
                            key: const Key('bs_chairs_field'),
                            controller: _chairsCtrl,
                            enabled: canEdit,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(labelText: 'Kursi Potong (1–50)'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('bs_wash_chairs_field'),
                            controller: _washChairsCtrl,
                            enabled: canEdit,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(labelText: 'Kursi Keramas (0–20)'),
                          ),
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('bs_chairs_field'),
                                  controller: _chairsCtrl,
                                  enabled: canEdit,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  decoration: const InputDecoration(labelText: 'Kursi Potong (1–50)'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('bs_wash_chairs_field'),
                                  controller: _washChairsCtrl,
                                  enabled: canEdit,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  decoration: const InputDecoration(labelText: 'Kursi Keramas (0–20)'),
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 8),
                        Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Memiliki Meja Kasir', style: AppTypography.cardTitle),
                            value: _hasCashierDesk,
                            activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                            activeThumbColor: AppColors.primary,
                            onChanged: canEdit ? (v) => setState(() => _hasCashierDesk = v) : null,
                          ),
                        ),
                        Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile.adaptive(
                            key: const Key('settings_allow_pay_at_shop_switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Mode Solo: Izinkan Bayar di Toko',
                              style: AppTypography.cardTitle,
                            ),
                            subtitle: const Text(
                              'Pelanggan langsung mendapat tiket terjadwal dan bayar saat tiba tanpa verifikasi bukti transfer manual.',
                              style: AppTypography.helper,
                            ),
                            value: _allowPayAtShop,
                            activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                            activeThumbColor: AppColors.primary,
                            onChanged: canEdit
                                ? (v) async {
                                    final tenantId = _hydratedTenantId;
                                    if (tenantId == null) return;
                                    setState(() => _allowPayAtShop = v);
                                    final ok = await ref
                                        .read(partnerStoreActionProvider.notifier)
                                        .setPayAtShopMode(
                                          tenantId: tenantId,
                                          allowPayAtShop: v,
                                        );
                                    if (!ok && mounted) {
                                      setState(() => _allowPayAtShop = !v);
                                    }
                                  }
                                : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        TextField(
                          key: const Key('bs_selection_fee_field'),
                          controller: _selectionFeeCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Biaya Pilih Kapster Manual (Rp)',
                            prefixText: 'Rp ',
                            helperText: 'Isi 0 jika pelanggan bebas memilih kapster tanpa biaya tambahan.',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 3. Fasilitas & Media Sosial
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Fasilitas & Media Sosial', style: AppTypography.sectionTitle),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final preset in kPresetStoreFacilities)
                              FilterChip(
                                label: Text(preset),
                                selected: _facilities.any(
                                  (f) => f.toLowerCase() == preset.toLowerCase(),
                                ),
                                onSelected: canEdit
                                    ? (selected) {
                                        setState(() {
                                          if (selected) {
                                            if (_facilities.length < 20) _facilities.add(preset);
                                          } else {
                                            _facilities.removeWhere(
                                              (f) => f.toLowerCase() == preset.toLowerCase(),
                                            );
                                          }
                                        });
                                      }
                                    : null,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('bs_custom_facility_field'),
                                controller: _customFacilityCtrl,
                                enabled: canEdit,
                                maxLength: 60,
                                decoration: const InputDecoration(
                                  labelText: 'Tambah Fasilitas Lain',
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              key: const Key('bs_add_facility_btn'),
                              onPressed: canEdit ? _addCustomFacility : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              child: const Text('Tambah'),
                            ),
                          ],
                        ),
                        if (_facilities.any(
                          (f) => !kPresetStoreFacilities.any(
                            (p) => p.toLowerCase() == f.toLowerCase(),
                          ),
                        )) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final custom in _facilities.where(
                                (f) => !kPresetStoreFacilities.any(
                                  (p) => p.toLowerCase() == f.toLowerCase(),
                                ),
                              ))
                                InputChip(
                                  label: Text(custom),
                                  onDeleted: canEdit
                                      ? () => setState(() => _facilities.remove(custom))
                                      : null,
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: _igHandleCtrl,
                          enabled: canEdit,
                          decoration: const InputDecoration(
                            labelText: 'Username Instagram (opsional)',
                            hintText: '@namabarbershop',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _waUrlCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL WhatsApp (opsional)',
                            hintText: 'https://wa.me/628...',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _igUrlCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL Instagram (opsional)',
                            hintText: 'https://instagram.com/...',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tiktokUrlCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL TikTok (opsional)',
                            hintText: 'https://tiktok.com/@...',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _websiteUrlCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL Website (opsional)',
                            hintText: 'https://...',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 4. QRIS Statis EMVCo & Transfer Bank
                  AppCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('QRIS Statis EMVCo & Rekening', style: AppTypography.sectionTitle),
                        const SizedBox(height: 4),
                        const Text(
                          'Payload QRIS statis dipakai server untuk menghasilkan QRIS dinamis ber-kode unik setiap transaksi.',
                          style: AppTypography.helper,
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('bs_qris_field'),
                          controller: _qrisCtrl,
                          enabled: canEdit,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 1024,
                          onChanged: (value) => setState(() {
                            _updateQrisValidation(value);
                            _inlineError = null;
                          }),
                          decoration: const InputDecoration(
                            labelText: 'Payload String QRIS Statis (000201...)',
                            hintText: 'Tempel string QRIS atau tekan Scan QRIS',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('bs_scan_qris_btn'),
                              onPressed: canEdit ? () => unawaited(_scanQris()) : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                              label: const Text('Scan QRIS'),
                            ),
                            if (rawQris.isNotEmpty)
                              TextButton.icon(
                                key: const Key('bs_clear_qris_btn'),
                                onPressed: canEdit
                                    ? () => setState(() {
                                          _qrisCtrl.clear();
                                          _qrisCheck = null;
                                          _inlineError = null;
                                        })
                                    : null,
                                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                label: const Text('Kosongkan'),
                              ),
                          ],
                        ),
                        if (qrisCheck != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            key: const Key('bs_qris_status_card'),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: qrisCheck.isValid
                                  ? AppColors.success.withValues(alpha: 0.14)
                                  : AppColors.danger.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                              border: Border.all(
                                color: qrisCheck.isValid
                                    ? AppColors.success.withValues(alpha: 0.5)
                                    : AppColors.danger.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AppStatusBadge(
                                  label: qrisCheck.isValid
                                      ? 'QRIS Statis Valid'
                                      : 'QRIS Tidak Valid',
                                  tone: qrisCheck.isValid
                                      ? AppBadgeTone.success
                                      : AppBadgeTone.danger,
                                  compact: true,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  qrisCheck.isValid
                                      ? 'Merchant: ${qrisCheck.merchantName} · ${qrisCheck.merchantCity} · MCC ${qrisCheck.mcc}'
                                          '${qrisCheck.nmid != null ? '\nNMID: ${qrisCheck.nmid}' : ''}'
                                      : (qrisCheck.reason ?? 'Format QRIS tidak dikenali.'),
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.textPrimary,
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        Divider(color: context.appBorder, height: 24),
                        const Text('Rekening Transfer Manual (opsional)', style: AppTypography.cardTitle),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_bank_name_field'),
                          controller: _bankNameCtrl,
                          enabled: canEdit,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Nama Bank / E-Wallet',
                            hintText: 'Contoh: BCA / BRI / Mandiri',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_bank_num_field'),
                          controller: _bankNumCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.number,
                          maxLength: 32,
                          decoration: const InputDecoration(
                            labelText: 'Nomor Rekening',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('bs_bank_holder_field'),
                          controller: _bankHolderCtrl,
                          enabled: canEdit,
                          maxLength: 100,
                          decoration: const InputDecoration(
                            labelText: 'Atas Nama Pemilik Rekening',
                            counterText: '',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 5. Webhook DompetKu Permanen
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Webhook DompetKu Permanen', style: AppTypography.sectionTitle),
                        const SizedBox(height: 4),
                        const Text(
                          'Tempel URL ini di aplikasi pembaca notifikasi DompetKu. Jangan tambahkan ?secret= di URL karena ditolak server.',
                          style: AppTypography.helper,
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.appSurfaceElevated,
                            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            border: Border.all(color: context.appBorder),
                          ),
                          child: SelectableText(
                            webhookUrl ??
                                'URL webhook belum tersedia (SUPABASE_URL belum dikonfigurasi HTTPS publik).',
                            key: const Key('bs_webhook_url_text'),
                            style: AppTypography.helper.copyWith(
                              color: AppColors.textPrimary,
                              fontFamily: AppTypography.monoFamily,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const Key('bs_copy_webhook_url_btn'),
                          onPressed: webhookUrl != null
                              ? () => unawaited(_copyText(webhookUrl, 'URL Webhook DompetKu'))
                              : null,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Salin URL Webhook'),
                        ),
                        const SizedBox(height: 12),
                        const Text('HMAC Webhook Secret (Header Signature)', style: AppTypography.cardTitle),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.appSurfaceElevated,
                            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            border: Border.all(color: context.appBorder),
                          ),
                          child: Text(
                            displaySecret.isEmpty
                                ? 'Belum dibuat'
                                : (_revealSecret ? displaySecret : '••••••••••••••••••••••••'),
                            key: const Key('bs_webhook_secret_text'),
                            style: AppTypography.helper.copyWith(
                              color: AppColors.textPrimary,
                              fontFamily: AppTypography.monoFamily,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('bs_toggle_secret_btn'),
                              onPressed: displaySecret.isNotEmpty
                                  ? () => setState(() => _revealSecret = !_revealSecret)
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: Icon(
                                _revealSecret ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                size: 18,
                              ),
                              label: Text(_revealSecret ? 'Sembunyikan' : 'Tampilkan'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('bs_copy_secret_btn'),
                              onPressed: displaySecret.isNotEmpty
                                  ? () => unawaited(_copyText(displaySecret, 'Webhook Secret'))
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.key_rounded, size: 18),
                              label: const Text('Salin Secret'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('bs_rotate_secret_btn'),
                              onPressed: canEdit
                                  ? () => unawaited(_confirmRotateSecret(live.id))
                                  : null,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.dangerText,
                                side: BorderSide(
                                  color: canEdit ? AppColors.dangerText : context.appBorder,
                                ),
                                minimumSize: const Size(0, 48),
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Putar Secret'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text('Sumber Notifikasi yang Diizinkan', style: AppTypography.cardTitle),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final src in kDefaultAllowedAppSources)
                              FilterChip(
                                label: Text(src),
                                selected: _allowedSources.any(
                                  (s) => s.toLowerCase() == src.toLowerCase(),
                                ),
                                onSelected: canEdit
                                    ? (selected) {
                                        setState(() {
                                          if (selected) {
                                            _allowedSources.add(src);
                                          } else {
                                            _allowedSources.removeWhere(
                                              (s) => s.toLowerCase() == src.toLowerCase(),
                                            );
                                          }
                                        });
                                      }
                                    : null,
                              ),
                            for (final custom in _allowedSources.where(
                              (s) => !kDefaultAllowedAppSources.any(
                                (p) => p.toLowerCase() == s.toLowerCase(),
                              ),
                            ))
                              InputChip(
                                key: Key('bs_custom_source_chip_$custom'),
                                label: Text(custom),
                                onDeleted: canEdit
                                    ? () => setState(() => _allowedSources.remove(custom))
                                    : null,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
