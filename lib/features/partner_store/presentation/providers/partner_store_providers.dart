import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_env.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_store/data/partner_store_repository.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

final supabaseBaseUrlProvider = Provider<String>((ref) => AppEnv.supabaseUrl);

final partnerStoreRepositoryProvider = Provider<PartnerStoreRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerStoreRepository();
  return SupabasePartnerStoreRepository(client: client);
});

PartnerStoreFailure? _checkOwnerGate(Ref ref) {
  final authState = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (authState.isLoadingWithoutValue) return null;
  if (authState.isSuspended) {
    return const PartnerStoreFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
    );
  }
  if (authState.role != UserRole.adminOwner) {
    return const PartnerStoreFailure(
      code: 'forbidden_tenant_access',
      message: 'Menu ini khusus Pemilik Toko.',
      isAuthBlocked: true,
    );
  }
  final tenantId = authState.tenantId;
  if (tenantId == null || !isValidUuid(tenantId)) {
    return PartnerStoreFailure.invalidTenantId();
  }
  return null;
}

final partnerTenantSettingsProvider = StreamProvider.autoDispose<PartnerTenantSettings>((ref) {
  final gateError = _checkOwnerGate(ref);
  if (gateError != null) return Stream<PartnerTenantSettings>.error(gateError);
  final user = ref.read(authUserProvider).valueOrNull;
  if (user == null) return const Stream<PartnerTenantSettings>.empty();
  return ref.watch(partnerStoreRepositoryProvider).watchTenantSettings(user.tenantId!);
});

final partnerGalleryBoardProvider = StreamProvider.autoDispose<PartnerGalleryBoard>((ref) {
  final gateError = _checkOwnerGate(ref);
  if (gateError != null) return Stream<PartnerGalleryBoard>.error(gateError);
  final user = ref.read(authUserProvider).valueOrNull;
  if (user == null) return const Stream<PartnerGalleryBoard>.empty();
  return ref.watch(partnerStoreRepositoryProvider).watchGalleryBoard(user.tenantId!);
});

@immutable
class PartnerStoreActionState {
  const PartnerStoreActionState({
    this.busyKey,
    this.errorMessage,
    this.infoMessage,
  });

  final String? busyKey;
  final String? errorMessage;
  final String? infoMessage;

  bool get isAnyBusy => busyKey != null;
  bool isBusyFor(String key) => busyKey == key;
}

class PartnerStoreActionController extends StateNotifier<PartnerStoreActionState> {
  PartnerStoreActionController(this._ref) : super(const PartnerStoreActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerStoreActionState(busyKey: state.busyKey);
  }

  void _invalidateSettings() {
    final hasSettings = _ref.exists(partnerTenantSettingsProvider);
    final connected = hasSettings &&
        (_ref.read(partnerTenantSettingsProvider).valueOrNull?.isRealtimeConnected ?? false);
    _ref.invalidate(partnerDashboardSummaryProvider);
    if (hasSettings && !connected) _ref.invalidate(partnerTenantSettingsProvider);
  }

  void _invalidateGallery() {
    final hasGallery = _ref.exists(partnerGalleryBoardProvider);
    final connected = hasGallery &&
        (_ref.read(partnerGalleryBoardProvider).valueOrNull?.isRealtimeConnected ?? false);
    if (hasGallery && !connected) _ref.invalidate(partnerGalleryBoardProvider);
  }

  Future<
      ({
        bool ok,
        bool safeToDeleteUploads,
        String? errorMessage,
        UploadedStoreMedia? uploadedAvatar,
        UploadedStoreMedia? uploadedCover,
        String? committedAvatarUrl,
        String? committedCoverUrl,
      })> saveSettings({
    required String tenantId,
    required String name,
    required String ownerName,
    required String address,
    required String phone,
    required String openTime,
    required String closeTime,
    required int chairsCount,
    required int washChairsCount,
    required bool hasCashierDesk,
    required double barberSelectionFee,
    required List<String> facilities,
    required Map<String, String> socialLinks,
    required List<String> allowedAppSources,
    String? googleMapsUrl,
    String? instagramHandle,
    String? existingAvatarUrl,
    bool removeAvatar = false,
    PickedProofImage? newAvatar,
    UploadedStoreMedia? cachedAvatarUpload,
    String? existingCoverUrl,
    bool removeCover = false,
    PickedProofImage? newCover,
    UploadedStoreMedia? cachedCoverUpload,
    String? defaultOffDay,
    String? qrisRawPayload,
    BankAccountInfo? bankAccountInfo,
  }) async {
    if (state.isAnyBusy) {
      return (
        ok: false,
        safeToDeleteUploads: false,
        errorMessage: 'Tunggu proses sebelumnya selesai.',
        uploadedAvatar: cachedAvatarUpload,
        uploadedCover: cachedCoverUpload,
        committedAvatarUrl: null,
        committedCoverUrl: null,
      );
    }
    final link = _ref.keepAlive();
    state = const PartnerStoreActionState(busyKey: 'save_settings');
    var uploadedAvatar = cachedAvatarUpload;
    var uploadedCover = cachedCoverUpload;
    try {
      final repo = _ref.read(partnerStoreRepositoryProvider);
      if (newAvatar != null && uploadedAvatar == null) {
        uploadedAvatar = await repo.uploadStoreImage(
          tenantId: tenantId,
          folder: 'store',
          image: newAvatar,
        );
      }
      if (newCover != null && uploadedCover == null) {
        uploadedCover = await repo.uploadStoreImage(
          tenantId: tenantId,
          folder: 'store',
          image: newCover,
        );
      }

      final nextAvatarUrl = uploadedAvatar?.publicUrl ?? (removeAvatar ? null : existingAvatarUrl);
      final nextCoverUrl = uploadedCover?.publicUrl ?? (removeCover ? null : existingCoverUrl);

      await repo.updateTenantSettings(
        tenantId: tenantId,
        name: name,
        ownerName: ownerName,
        address: address,
        phone: phone,
        googleMapsUrl: googleMapsUrl,
        instagramHandle: instagramHandle,
        socialLinks: socialLinks,
        facilities: facilities,
        avatarUrl: nextAvatarUrl,
        coverUrl: nextCoverUrl,
        openTime: openTime,
        closeTime: closeTime,
        chairsCount: chairsCount,
        washChairsCount: washChairsCount,
        hasCashierDesk: hasCashierDesk,
        defaultOffDay: defaultOffDay,
        barberSelectionFee: barberSelectionFee,
        qrisRawPayload: qrisRawPayload,
        bankAccountInfo: bankAccountInfo,
        allowedAppSources: allowedAppSources,
      );

      // Isolate post-commit Storage cleanup so errors never mark a saved row failed.
      try {
        final nextAvatarPath = extractStorePublicMediaPath(nextAvatarUrl, tenantId);
        final nextCoverPath = extractStorePublicMediaPath(nextCoverUrl, tenantId);
        final oldAvatarPath = extractStorePublicMediaPath(existingAvatarUrl, tenantId);
        if (oldAvatarPath != null &&
            (removeAvatar || uploadedAvatar != null) &&
            oldAvatarPath != nextAvatarPath &&
            oldAvatarPath != nextCoverPath &&
            oldAvatarPath != uploadedCover?.storagePath) {
          unawaited(repo.deleteStorePublicMedia(oldAvatarPath));
        }
        final oldCoverPath = extractStorePublicMediaPath(existingCoverUrl, tenantId);
        if (oldCoverPath != null &&
            (removeCover || uploadedCover != null) &&
            oldCoverPath != nextCoverPath &&
            oldCoverPath != nextAvatarPath &&
            oldCoverPath != uploadedAvatar?.storagePath) {
          unawaited(repo.deleteStorePublicMedia(oldCoverPath));
        }
      } on Object {
        // Best-effort cleanup only.
      }

      _invalidateSettings();
      if (mounted) {
        state = const PartnerStoreActionState(
          infoMessage: 'Profil toko & konfigurasi pembayaran berhasil disimpan.',
        );
      }
      return (
        ok: true,
        safeToDeleteUploads: false,
        errorMessage: null,
        uploadedAvatar: uploadedAvatar,
        uploadedCover: uploadedCover,
        committedAvatarUrl: nextAvatarUrl,
        committedCoverUrl: nextCoverUrl,
      );
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerTenantSettingsProvider)) {
        _ref.invalidate(partnerTenantSettingsProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return (
        ok: false,
        safeToDeleteUploads: failure.isDeterministicRejection,
        errorMessage: failure.message,
        uploadedAvatar: uploadedAvatar,
        uploadedCover: uploadedCover,
        committedAvatarUrl: null,
        committedCoverUrl: null,
      );
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? newSecret, String? errorMessage})> rotateWebhookSecret(
    String tenantId,
  ) async {
    if (state.isAnyBusy) {
      return (ok: false, newSecret: null, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = const PartnerStoreActionState(busyKey: 'rotate_secret');
    try {
      final newSecret = await _ref.read(partnerStoreRepositoryProvider).rotateWebhookSecret(tenantId);
      _invalidateSettings();
      if (mounted) {
        state = const PartnerStoreActionState(
          infoMessage: 'Secret webhook baru aktif. Segera perbarui aplikasi DompetKu Anda.',
        );
      }
      return (ok: true, newSecret: newSecret, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerTenantSettingsProvider)) {
        _ref.invalidate(partnerTenantSettingsProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return (ok: false, newSecret: null, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<bool> setPayAtShopMode({
    required String tenantId,
    required bool allowPayAtShop,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = const PartnerStoreActionState(busyKey: 'pay_at_shop');
    try {
      await _ref.read(partnerStoreRepositoryProvider).setPayAtShopMode(
            tenantId: tenantId,
            allowPayAtShop: allowPayAtShop,
          );
      _invalidateSettings();
      if (mounted) {
        state = PartnerStoreActionState(
          infoMessage: allowPayAtShop
              ? 'Mode Solo aktif: pelanggan dapat memesan dan bayar di toko.'
              : 'Mode Solo nonaktif: booking online wajib QRIS atau transfer manual.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerTenantSettingsProvider)) {
        _ref.invalidate(partnerTenantSettingsProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }

  Future<({bool ok, bool safeToDeleteUpload, String? errorMessage, UploadedStoreMedia? uploaded})>
      addGalleryPhoto({
    required String tenantId,
    required PickedProofImage image,
    String? caption,
    int? sortOrder,
    UploadedStoreMedia? cachedUpload,
  }) async {
    if (state.isAnyBusy) {
      return (
        ok: false,
        safeToDeleteUpload: false,
        errorMessage: 'Tunggu proses sebelumnya selesai.',
        uploaded: cachedUpload,
      );
    }
    final link = _ref.keepAlive();
    state = const PartnerStoreActionState(busyKey: 'gallery_add');
    var uploaded = cachedUpload;
    try {
      final repo = _ref.read(partnerStoreRepositoryProvider);
      uploaded ??= await repo.uploadStoreImage(
        tenantId: tenantId,
        folder: 'gallery',
        image: image,
      );
      await repo.addGalleryPhoto(
        tenantId: tenantId,
        storagePath: uploaded.storagePath,
        caption: caption,
        sortOrder: sortOrder,
      );
      _invalidateGallery();
      if (mounted) {
        state = const PartnerStoreActionState(
          infoMessage: 'Foto berhasil ditambahkan ke galeri toko.',
        );
      }
      return (
        ok: true,
        safeToDeleteUpload: false,
        errorMessage: null,
        uploaded: uploaded,
      );
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerGalleryBoardProvider)) {
        _ref.invalidate(partnerGalleryBoardProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return (
        ok: false,
        safeToDeleteUpload: failure.isDeterministicRejection,
        errorMessage: failure.message,
        uploaded: uploaded,
      );
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> updateGalleryPhoto({
    required String photoId,
    required int sortOrder,
    String? caption,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = PartnerStoreActionState(busyKey: 'gallery_edit_$photoId');
    try {
      await _ref.read(partnerStoreRepositoryProvider).updateGalleryPhoto(
            photoId: photoId,
            caption: caption,
            sortOrder: sortOrder,
          );
      _invalidateGallery();
      if (mounted) {
        state = const PartnerStoreActionState(
          infoMessage: 'Detail foto galeri berhasil diperbarui.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerGalleryBoardProvider)) {
        _ref.invalidate(partnerGalleryBoardProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<bool> deleteGalleryPhoto(PartnerGalleryPhotoItem photo) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerStoreActionState(busyKey: 'gallery_delete_${photo.id}');
    try {
      final repo = _ref.read(partnerStoreRepositoryProvider);
      final removedPath = await repo.deleteGalleryPhoto(photo.id);
      if (removedPath != null && removedPath.isNotEmpty) {
        unawaited(repo.deleteStorePublicMedia(removedPath));
      }
      _invalidateGallery();
      if (mounted) {
        state = const PartnerStoreActionState(
          infoMessage: 'Foto berhasil dihapus dari galeri.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerStoreFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerGalleryBoardProvider)) {
        _ref.invalidate(partnerGalleryBoardProvider);
      }
      if (mounted) state = PartnerStoreActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }
}

final partnerStoreActionProvider =
    StateNotifierProvider.autoDispose<PartnerStoreActionController, PartnerStoreActionState>(
  PartnerStoreActionController.new,
);
