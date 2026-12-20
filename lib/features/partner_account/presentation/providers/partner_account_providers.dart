import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_account/data/partner_account_repository.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/providers/barberman_console_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/providers/super_admin_providers.dart';

final partnerAccountRepositoryProvider = Provider<PartnerAccountRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerAccountRepository();
  return SupabasePartnerAccountRepository(client: client);
});

PartnerAccountFailure? _checkPartnerAccountGate(Ref ref) {
  final authState = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (authState.isLoadingWithoutValue) return null;
  if (authState.isSuspended) {
    return const PartnerAccountFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
    );
  }
  final role = authState.role;
  if (role == null) {
    return const PartnerAccountFailure(
      code: 'unauthenticated',
      message: 'Silakan masuk terlebih dahulu.',
      isAuthBlocked: true,
    );
  }
  if (role == UserRole.customer) {
    return const PartnerAccountFailure(
      code: 'forbidden_account_access',
      message: 'Halaman ini khusus akun mitra yang aktif.',
      isAuthBlocked: true,
    );
  }
  return null;
}

final partnerAccountProfileProvider = FutureProvider.autoDispose<PartnerAccountProfile>((ref) async {
  final gateError = _checkPartnerAccountGate(ref);
  if (gateError != null) throw gateError;

  var authUser = ref.read(authUserProvider).valueOrNull;
  if (authUser == null) {
    authUser = await ref.watch(authUserProvider.future);
    if (authUser == null) {
      throw const PartnerAccountFailure(
        code: 'unauthenticated',
        message: 'Silakan masuk terlebih dahulu.',
        isAuthBlocked: true,
      );
    }
    if (authUser.isSuspended) {
      throw const PartnerAccountFailure(
        code: 'account_suspended',
        message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
        isAuthBlocked: true,
      );
    }
    if (authUser.role == UserRole.customer) {
      throw const PartnerAccountFailure(
        code: 'forbidden_account_access',
        message: 'Halaman ini khusus akun mitra yang aktif.',
        isAuthBlocked: true,
      );
    }
  }

  return ref.watch(partnerAccountRepositoryProvider).fetchMyProfile();
});

@immutable
class PartnerAccountActionState {
  const PartnerAccountActionState({
    this.isSaving = false,
    this.errorMessage,
    this.infoMessage,
  });

  final bool isSaving;
  final String? errorMessage;
  final String? infoMessage;
}

class PartnerAccountActionController extends StateNotifier<PartnerAccountActionState> {
  PartnerAccountActionController(this._ref) : super(const PartnerAccountActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerAccountActionState(isSaving: state.isSaving);
  }

  Future<
      ({
        bool ok,
        bool safeToDeleteUpload,
        String? errorMessage,
        UploadedAccountAvatar? uploadedAvatar,
        String? committedAvatarUrl,
        PartnerAccountProfile? committedProfile,
      })> saveProfile({
    required String userId,
    required String fullName,
    String? phone,
    String? existingAvatarUrl,
    bool removeAvatar = false,
    PickedProofImage? newAvatar,
    UploadedAccountAvatar? cachedAvatarUpload,
  }) async {
    if (state.isSaving) {
      return (
        ok: false,
        safeToDeleteUpload: false,
        errorMessage: 'Tunggu proses penyimpanan sebelumnya selesai.',
        uploadedAvatar: cachedAvatarUpload,
        committedAvatarUrl: null,
        committedProfile: null,
      );
    }
    final link = _ref.keepAlive();
    state = const PartnerAccountActionState(isSaving: true);
    var uploadedAvatar = cachedAvatarUpload;
    try {
      final repo = _ref.read(partnerAccountRepositoryProvider);
      if (newAvatar != null && uploadedAvatar == null) {
        uploadedAvatar = await repo.uploadAccountAvatar(
          userId: userId,
          image: newAvatar,
        );
      }

      final nextAvatarUrl = uploadedAvatar?.publicUrl ?? (removeAvatar ? null : existingAvatarUrl);

      final updatedProfile = await repo.updateMyProfile(
        fullName: fullName,
        phone: phone,
        avatarUrl: nextAvatarUrl,
      );

      // Post-commit best-effort cleanup of replaced/removed self avatar.
      try {
        final oldPath = extractAccountAvatarStoragePath(existingAvatarUrl, userId);
        final nextPath = extractAccountAvatarStoragePath(nextAvatarUrl, userId);
        if (oldPath != null &&
            (removeAvatar || uploadedAvatar != null) &&
            oldPath != nextPath &&
            oldPath != uploadedAvatar?.storagePath) {
          unawaited(repo.deleteAccountAvatar(oldPath));
        }
      } on Object {
        // Best-effort cleanup only.
      }

      _ref
        ..invalidate(partnerAccountProfileProvider)
        ..invalidate(authUserProvider)
        ..invalidate(customerProfileProvider);
      if (_ref.exists(barbermanConsoleRefreshSignalProvider)) {
        final signal = _ref.read(barbermanConsoleRefreshSignalProvider);
        if (!signal.isClosed) signal.add(null);
      }
      if (_ref.exists(superAdminRefreshSignalProvider)) {
        final signal = _ref.read(superAdminRefreshSignalProvider);
        if (!signal.isClosed) signal.add(null);
      }

      if (mounted) {
        state = const PartnerAccountActionState(
          infoMessage: 'Profil akun berhasil diperbarui.',
        );
      }
      return (
        ok: true,
        safeToDeleteUpload: false,
        errorMessage: null,
        uploadedAvatar: uploadedAvatar,
        committedAvatarUrl: nextAvatarUrl,
        committedProfile: updatedProfile,
      );
    } on Object catch (error) {
      final failure = PartnerAccountFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerAccountProfileProvider)) {
        _ref.invalidate(partnerAccountProfileProvider);
      }
      if (mounted) state = PartnerAccountActionState(errorMessage: failure.message);
      return (
        ok: false,
        safeToDeleteUpload: failure.isDeterministicRejection,
        errorMessage: failure.message,
        uploadedAvatar: uploadedAvatar,
        committedAvatarUrl: null,
        committedProfile: null,
      );
    } finally {
      link.close();
    }
  }
}

final partnerAccountActionProvider =
    StateNotifierProvider.autoDispose<PartnerAccountActionController, PartnerAccountActionState>(
  PartnerAccountActionController.new,
);
