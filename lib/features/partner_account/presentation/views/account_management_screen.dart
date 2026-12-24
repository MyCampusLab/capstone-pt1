import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/delete_account_dialog.dart';
import 'package:geges_smartbarber/features/partner_account/data/partner_account_repository.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/providers/partner_account_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:go_router/go_router.dart';

class AccountManagementScreen extends ConsumerStatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  ConsumerState<AccountManagementScreen> createState() => _AccountManagementScreenState();
}

class _AccountManagementScreenState extends ConsumerState<AccountManagementScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();

  String? _hydratedUserId;
  DateTime? _lastSeenUpdatedAt;
  bool _hasCommittedAvatarOverride = false;
  String? _committedAvatarUrl;

  PickedProofImage? _pickedAvatar;
  UploadedAccountAvatar? _uploadedAvatar;
  bool _canDeleteUpload = false;
  bool _removeAvatar = false;
  bool _isPickingMedia = false;
  bool _isModalOpen = false;
  String? _inlineError;
  PartnerAccountRepository? _cleanupRepo;

  @override
  void dispose() {
    final repo = _cleanupRepo;
    final stale = _uploadedAvatar;
    if (_canDeleteUpload && stale != null && repo != null) {
      unawaited(repo.deleteAccountAvatar(stale.storagePath));
    }
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _discardUploadIfDeterministic() {
    final stale = _uploadedAvatar;
    final shouldDelete = _canDeleteUpload;
    final repo = _cleanupRepo;
    // Always clear local cached upload ref so Save honors removeAvatar (H3 pattern).
    _uploadedAvatar = null;
    _canDeleteUpload = false;
    if (shouldDelete && stale != null && repo != null) {
      unawaited(repo.deleteAccountAvatar(stale.storagePath));
    }
  }

  void _hydrateFrom(PartnerAccountProfile p) {
    if (_hydratedUserId == p.id) {
      if (p.updatedAt != null && p.updatedAt != _lastSeenUpdatedAt) {
        _hasCommittedAvatarOverride = false;
        _committedAvatarUrl = null;
      }
      _lastSeenUpdatedAt = p.updatedAt;
      return;
    }
    if (_hydratedUserId != null && _hydratedUserId != p.id) {
      // Clear local draft state synchronously without firing network DELETE inside build().
      _uploadedAvatar = null;
      _canDeleteUpload = false;
      _pickedAvatar = null;
      _removeAvatar = false;
      _inlineError = null;
    }
    _hasCommittedAvatarOverride = false;
    _committedAvatarUrl = null;
    _hydratedUserId = p.id;
    _lastSeenUpdatedAt = p.updatedAt;
    _nameCtrl.text = p.fullName;
    _phoneCtrl.text = p.phone ?? '';
  }

  Future<void> _pickAvatar(ProofImageSource source) async {
    if (_isPickingMedia) return;
    setState(() {
      _isPickingMedia = true;
      _inlineError = null;
    });
    try {
      final picked = await ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      if (picked != null) {
        _discardUploadIfDeterministic();
        _pickedAvatar = picked;
        _removeAvatar = false;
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
        _inlineError = 'Gagal mengambil foto profil. Coba pilih ulang.';
      });
    }
  }

  Future<void> _save(PartnerAccountProfile profile) async {
    if (ref.read(partnerAccountActionProvider).isSaving) return;
    FocusScope.of(context).unfocus();
    final cleanName = sanitizeNoteText(_nameCtrl.text, maxChars: 120);
    if (cleanName.runes.length < 2) {
      setState(() => _inlineError = 'Nama lengkap wajib diisi minimal 2 karakter.');
      return;
    }
    final cleanPhone = sanitizeNoteText(_phoneCtrl.text, maxChars: 32);
    if (cleanPhone.length > 32) {
      setState(() => _inlineError = 'Nomor telepon maksimal 32 karakter.');
      return;
    }

    setState(() => _inlineError = null);
    final effectiveAvatarUrl =
        _hasCommittedAvatarOverride ? _committedAvatarUrl : profile.avatarUrl;
    final repo = ref.read(partnerAccountRepositoryProvider);
    _cleanupRepo = repo;
    final outcome = await ref.read(partnerAccountActionProvider.notifier).saveProfile(
          userId: profile.id,
          fullName: cleanName,
          phone: cleanPhone.isEmpty ? null : cleanPhone,
          existingAvatarUrl: effectiveAvatarUrl,
          removeAvatar: _removeAvatar,
          newAvatar: _pickedAvatar,
          cachedAvatarUpload: _uploadedAvatar,
        );

    if (!mounted) {
      if (!outcome.ok && outcome.safeToDeleteUpload && outcome.uploadedAvatar != null) {
        unawaited(repo.deleteAccountAvatar(outcome.uploadedAvatar!.storagePath));
      }
      return;
    }
    if (outcome.ok) {
      setState(() {
        _lastSeenUpdatedAt = outcome.committedProfile?.updatedAt ?? _lastSeenUpdatedAt;
        _hasCommittedAvatarOverride = true;
        _committedAvatarUrl = outcome.committedAvatarUrl;
        _pickedAvatar = null;
        _uploadedAvatar = null;
        _canDeleteUpload = false;
        _removeAvatar = false;
      });
      return;
    }
    setState(() {
      _uploadedAvatar = outcome.uploadedAvatar;
      _canDeleteUpload = outcome.safeToDeleteUpload;
      _inlineError = outcome.errorMessage ?? 'Gagal memperbarui profil akun.';
    });
  }

  Future<void> _confirmSignOut() async {
    if (_isModalOpen) return;
    _isModalOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Keluar dari Akun?',
          content: const Text(
            'Anda perlu masuk kembali untuk mengakses panel operasional.',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('pa_confirm_signout_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dangerSolid,
                foregroundColor: AppColors.textPrimary,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Keluar'),
            ),
          ],
        ),
      );
      if (!(confirmed ?? false) || !mounted) return;
      await ref.read(authActionProvider.notifier).signOut();
    } finally {
      _isModalOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(partnerAccountProfileProvider);
    final actionState = ref.watch(partnerAccountActionProvider);

    ref.listen<PartnerAccountActionState>(partnerAccountActionProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        if (!_isModalOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        }
        ref.read(partnerAccountActionProvider.notifier).clearMessages();
        return;
      }
      final info = next.infoMessage;
      if (info != null && info != previous?.infoMessage) {
        if (!_isModalOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
            );
        }
        ref.read(partnerAccountActionProvider.notifier).clearMessages();
      }
    });

    final profile = profileAsync.hasError ? null : profileAsync.valueOrNull;
    if (profile != null) _hydrateFrom(profile);
    final canEdit = profile != null && !actionState.isSaving && !_isPickingMedia;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Akun Saya')),
      bottomNavigationBar: profile != null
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
                      key: const Key('pa_save_btn'),
                      onPressed: canEdit ? () => unawaited(_save(profile)) : null,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      icon: actionState.isSaving
                          ? const AppLoadingIndicator.button()
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(
                        actionState.isSaving ? 'Menyimpan...' : 'Simpan Profil Akun',
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: profileAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerAccountFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Akun',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerAccountProfileProvider);
              },
            );
          },
          data: (live) {
            final avatarUrl = _removeAvatar
                ? null
                : (_hasCommittedAvatarOverride ? _committedAvatarUrl : live.avatarUrl);
            final roleLabel = partnerRoleLabel(live.role);
            final tenantLabel = live.tenantName;

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(partnerAccountProfileProvider);
                final refreshed =
                    await ref.read(partnerAccountProfileProvider.future).catchError((_) => live);
                if (!mounted) return;
                _discardUploadIfDeterministic();
                setState(() {
                  _hydratedUserId = null;
                  _lastSeenUpdatedAt = null;
                  _hasCommittedAvatarOverride = false;
                  _committedAvatarUrl = null;
                  _pickedAvatar = null;
                  _removeAvatar = false;
                  _inlineError = null;
                  _hydrateFrom(refreshed);
                });
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  if (_inlineError != null) ...[
                    Container(
                      key: const Key('pa_inline_error_banner'),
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
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            AppStatusBadge(
                              key: const Key('pa_role_badge'),
                              label: roleLabel,
                              tone: AppBadgeTone.primary,
                              compact: true,
                            ),
                            if (tenantLabel != null && tenantLabel.isNotEmpty)
                              AppStatusBadge(
                                label: tenantLabel,
                                tone: (live.tenantIsActive ?? true)
                                    ? AppBadgeTone.success
                                    : AppBadgeTone.danger,
                                compact: true,
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: ClipOval(
                            child: SizedBox(
                              width: 96,
                              height: 96,
                              child: _pickedAvatar != null
                                  ? Image.memory(
                                      _pickedAvatar!.bytes,
                                      key: const Key('pa_picked_avatar_preview'),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => ColoredBox(
                                        color: context.appSurfaceElevated,
                                        child: const Icon(Icons.broken_image_outlined),
                                      ),
                                    )
                                  : AppNetworkImage(
                                      url: avatarUrl,
                                      width: 96,
                                      height: 96,
                                      fallbackIcon: Icons.person_rounded,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('pa_avatar_camera_btn'),
                              onPressed: canEdit
                                  ? () => unawaited(_pickAvatar(ProofImageSource.camera))
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.photo_camera_outlined, size: 18),
                              label: const Text('Kamera'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('pa_avatar_gallery_btn'),
                              onPressed: canEdit
                                  ? () => unawaited(_pickAvatar(ProofImageSource.gallery))
                                  : null,
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                              label: const Text('Galeri'),
                            ),
                            if (_pickedAvatar != null || avatarUrl != null)
                              TextButton.icon(
                                key: const Key('pa_clear_avatar_btn'),
                                onPressed: canEdit
                                    ? () {
                                        _discardUploadIfDeterministic();
                                        setState(() {
                                          _pickedAvatar = null;
                                          _removeAvatar = true;
                                        });
                                      }
                                    : null,
                                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                label: const Text('Hapus Foto'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Identitas Akun', style: AppTypography.sectionTitle),
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('pa_name_field'),
                          controller: _nameCtrl,
                          enabled: canEdit,
                          maxLength: 120,
                          decoration: const InputDecoration(
                            labelText: 'Nama Lengkap (wajib)',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('pa_phone_field'),
                          controller: _phoneCtrl,
                          enabled: canEdit,
                          keyboardType: TextInputType.phone,
                          maxLength: 32,
                          decoration: const InputDecoration(
                            labelText: 'Nomor Telepon / WhatsApp',
                            hintText: '08xxxxxxxxxx',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                        ),
                        const SizedBox(height: 8),
                        InputDecorator(
                          key: const Key('pa_email_readonly'),
                          decoration: const InputDecoration(
                            labelText: 'Email (Tidak dapat diubah)',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          child: Text(
                            live.email ?? '-',
                            style: AppTypography.body.copyWith(color: AppColors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Keamanan & Sesi', style: AppTypography.sectionTitle),
                        const SizedBox(height: 8),
                        Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            key: const Key('pa_change_password_tile'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.lock_reset_rounded, color: AppColors.primary),
                            title: const Text('Ganti Password', style: AppTypography.cardTitle),
                            subtitle: const Text(
                              'Perbarui kata sandi akun mitra secara berkala.',
                              style: AppTypography.helper,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => unawaited(context.push(AppRoutes.changePassword)),
                          ),
                        ),
                        Divider(color: context.appBorder, height: 16),
                        OutlinedButton.icon(
                          key: const Key('pa_signout_btn'),
                          onPressed: actionState.isSaving ? null : () => unawaited(_confirmSignOut()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.dangerText,
                            side: const BorderSide(color: AppColors.dangerText),
                            minimumSize: const Size(double.infinity, 48),
                          ),
                          icon: const Icon(Icons.logout_rounded, size: 18),
                          label: const Text('Keluar dari Akun'),
                        ),
                        if (live.role != UserRole.superAdmin) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            key: const Key('pa_delete_account_btn'),
                            onPressed: actionState.isSaving
                                ? null
                                : () => unawaited(showDeleteAccountDialog(context, ref)),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.dangerText,
                              minimumSize: const Size(double.infinity, 48),
                            ),
                            icon: const Icon(Icons.delete_forever_outlined, size: 18),
                            label: const Text('Hapus Akun Permanen'),
                          ),
                        ],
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
