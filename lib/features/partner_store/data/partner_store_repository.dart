import 'dart:async';
import 'dart:math' as math;

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef UploadedStoreMedia = ({String storagePath, String publicUrl});

abstract interface class PartnerStoreRepository {
  Future<PartnerTenantSettings> fetchTenantSettings(String tenantId);

  Stream<PartnerTenantSettings> watchTenantSettings(String tenantId);

  Future<void> updateTenantSettings({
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
    String? avatarUrl,
    String? coverUrl,
    String? defaultOffDay,
    String? qrisRawPayload,
    BankAccountInfo? bankAccountInfo,
  });

  Future<String> rotateWebhookSecret(String tenantId);

  Future<bool> setPayAtShopMode({
    required String tenantId,
    required bool allowPayAtShop,
  });

  Future<PartnerGalleryBoard> fetchGalleryBoard(String tenantId);

  Stream<PartnerGalleryBoard> watchGalleryBoard(String tenantId);

  Future<UploadedStoreMedia> uploadStoreImage({
    required String tenantId,
    required String folder,
    required PickedProofImage image,
  });

  Future<void> deleteStorePublicMedia(String storagePath);

  Future<PartnerGalleryPhotoItem> addGalleryPhoto({
    required String tenantId,
    required String storagePath,
    String? caption,
    int? sortOrder,
  });

  Future<PartnerGalleryPhotoItem> updateGalleryPhoto({
    required String photoId,
    required int sortOrder,
    String? caption,
  });

  Future<String?> deleteGalleryPhoto(String photoId);
}

class SupabasePartnerStoreRepository implements PartnerStoreRepository {
  SupabasePartnerStoreRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const String _publicBucket = 'public-media';
  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const int _maxUploadBytes = 1800 * 1024;
  static final math.Random _rng = math.Random.secure();
  static final RegExp _storeMediaPathRegex = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/(store|gallery)/[A-Za-z0-9._-]+\.(jpg|jpeg|png|webp)$',
    caseSensitive: false,
  );

  String _resolvePublicUrl(String path) =>
      _client.storage.from(_publicBucket).getPublicUrl(path);

  @override
  Future<PartnerTenantSettings> fetchTenantSettings(String tenantId) async {
    final clean = tenantId.trim();
    if (!isValidUuid(clean)) throw PartnerStoreFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_tenant_settings',
        params: {'p_tenant_id': clean},
      );
      if (result is Map<String, dynamic>) return PartnerTenantSettings.fromMap(result);
      if (result is Map) return PartnerTenantSettings.fromMap(Map<String, dynamic>.from(result));
      throw const PartnerStoreFailure(
        code: 'invalid_response',
        message: 'Format data profil toko tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerTenantSettings> watchTenantSettings(String tenantId) {
    final clean = tenantId.trim();
    if (!isValidUuid(clean)) {
      return Stream<PartnerTenantSettings>.error(PartnerStoreFailure.invalidTenantId());
    }

    late final StreamController<PartnerTenantSettings> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerTenantSettings? lastSnapshot;
    var isConnected = false;
    var hasSubscribedOnce = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detach() {
      debounceTimer?.cancel();
      final active = channel;
      channel = null;
      if (active != null) {
        try {
          unawaited(_client.removeChannel(active).catchError((_) => ''));
        } on Object {
          // Best-effort cleanup on disconnect.
        }
      }
    }

    late void Function() scheduleEmit;

    void setConnected({required bool connected}) {
      if (cancelled || controller.isClosed) return;
      final reconnected = hasSubscribedOnce && !isConnected && connected;
      if (connected) hasSubscribedOnce = true;
      if (isConnected == connected) return;
      isConnected = connected;
      final current = lastSnapshot;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastSnapshot = updated;
        controller.add(updated);
      }
      if (reconnected && hasEmitted) scheduleEmit();
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final settings = await fetchTenantSettings(clean);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = settings.copyWith(isRealtimeConnected: isConnected);
        lastSnapshot = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerStoreFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detach();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        } else {
          setConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<PartnerTenantSettings>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-settings-$clean-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                setConnected(connected: status == RealtimeSubscribeStatus.subscribed);
              });
        } on Object {
          setConnected(connected: false);
        }
      },
      onCancel: () async {
        cancelled = true;
        detach();
        if (!controller.isClosed) await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> updateTenantSettings({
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
    String? avatarUrl,
    String? coverUrl,
    String? defaultOffDay,
    String? qrisRawPayload,
    BankAccountInfo? bankAccountInfo,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerStoreFailure.invalidTenantId();
    try {
      await _client.rpc<dynamic>(
        'update_partner_tenant_settings',
        params: {
          'p_tenant_id': cleanTenant,
          'p_name': sanitizeNoteText(name, maxChars: 120),
          'p_owner_name': sanitizeNoteText(ownerName, maxChars: 120),
          'p_address': sanitizeNoteText(address, maxChars: 300),
          'p_phone': sanitizeNoteText(phone, maxChars: 32),
          'p_google_maps_url':
              googleMapsUrl?.trim().isEmpty ?? true ? null : googleMapsUrl!.trim(),
          'p_instagram_handle':
              instagramHandle?.trim().isEmpty ?? true ? null : instagramHandle!.trim(),
          'p_social_links': socialLinks,
          'p_facilities': facilities,
          'p_avatar_url': avatarUrl?.trim().isEmpty ?? true ? null : avatarUrl!.trim(),
          'p_cover_url': coverUrl?.trim().isEmpty ?? true ? null : coverUrl!.trim(),
          'p_open_time': openTime.trim(),
          'p_close_time': closeTime.trim(),
          'p_chairs_count': chairsCount,
          'p_wash_chairs_count': washChairsCount,
          'p_has_cashier_desk': hasCashierDesk,
          'p_default_off_day':
              defaultOffDay?.trim().isEmpty ?? true ? null : defaultOffDay!.trim().toLowerCase(),
          'p_barber_selection_fee': barberSelectionFee,
          'p_qris_raw_payload':
              qrisRawPayload?.trim().isEmpty ?? true ? null : qrisRawPayload!.trim(),
          'p_bank_account_info': bankAccountInfo == null || !bankAccountInfo.isComplete
              ? null
              : {
                  'bank_name': sanitizeNoteText(bankAccountInfo.bankName, maxChars: 60),
                  'account_number': bankAccountInfo.accountNumber.trim(),
                  'account_holder': sanitizeNoteText(bankAccountInfo.accountHolder, maxChars: 100),
                },
          'p_allowed_app_sources': allowedAppSources,
        },
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<String> rotateWebhookSecret(String tenantId) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerStoreFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'rotate_partner_webhook_secret',
        params: {'p_tenant_id': cleanTenant},
      );
      if (result is Map && result['webhook_secret'] is String) {
        return (result['webhook_secret'] as String).trim();
      }
      throw const PartnerStoreFailure(
        code: 'invalid_response',
        message: 'Gagal membaca secret webhook baru dari server.',
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<bool> setPayAtShopMode({
    required String tenantId,
    required bool allowPayAtShop,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerStoreFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'set_partner_pay_at_shop',
        params: {
          'p_tenant_id': cleanTenant,
          'p_allow_pay_at_shop': allowPayAtShop,
        },
      );
      if (result is Map && result['allow_pay_at_shop'] is bool) {
        return result['allow_pay_at_shop'] as bool;
      }
      return allowPayAtShop;
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<PartnerGalleryBoard> fetchGalleryBoard(String tenantId) async {
    final clean = tenantId.trim();
    if (!isValidUuid(clean)) throw PartnerStoreFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_gallery_board',
        params: {'p_tenant_id': clean},
      );
      if (result is Map<String, dynamic>) {
        return PartnerGalleryBoard.fromMap(result, resolvePublicUrl: _resolvePublicUrl);
      }
      if (result is Map) {
        return PartnerGalleryBoard.fromMap(
          Map<String, dynamic>.from(result),
          resolvePublicUrl: _resolvePublicUrl,
        );
      }
      throw const PartnerStoreFailure(
        code: 'invalid_response',
        message: 'Format data galeri tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerGalleryBoard> watchGalleryBoard(String tenantId) {
    final clean = tenantId.trim();
    if (!isValidUuid(clean)) {
      return Stream<PartnerGalleryBoard>.error(PartnerStoreFailure.invalidTenantId());
    }

    late final StreamController<PartnerGalleryBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerGalleryBoard? lastBoard;
    var isConnected = false;
    var hasSubscribedOnce = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detach() {
      debounceTimer?.cancel();
      final active = channel;
      channel = null;
      if (active != null) {
        try {
          unawaited(_client.removeChannel(active).catchError((_) => ''));
        } on Object {
          // Best-effort cleanup on disconnect.
        }
      }
    }

    late void Function() scheduleEmit;

    void setConnected({required bool connected}) {
      if (cancelled || controller.isClosed) return;
      final reconnected = hasSubscribedOnce && !isConnected && connected;
      if (connected) hasSubscribedOnce = true;
      if (isConnected == connected) return;
      isConnected = connected;
      final current = lastBoard;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastBoard = updated;
        controller.add(updated);
      }
      if (reconnected && hasEmitted) scheduleEmit();
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final board = await fetchGalleryBoard(clean);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = board.copyWith(isRealtimeConnected: isConnected);
        lastBoard = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerStoreFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detach();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        } else {
          setConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<PartnerGalleryBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-gallery-$clean-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenant_gallery_photos',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                setConnected(connected: status == RealtimeSubscribeStatus.subscribed);
              });
        } on Object {
          setConnected(connected: false);
        }
      },
      onCancel: () async {
        cancelled = true;
        detach();
        if (!controller.isClosed) await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<UploadedStoreMedia> uploadStoreImage({
    required String tenantId,
    required String folder,
    required PickedProofImage image,
  }) async {
    final cleanTenant = tenantId.trim().toLowerCase();
    final cleanFolder = folder.trim().toLowerCase();
    if (!isValidUuid(cleanTenant)) throw PartnerStoreFailure.invalidTenantId();
    if (cleanFolder != 'store' && cleanFolder != 'gallery') {
      throw const PartnerStoreFailure(
        code: 'invalid_gallery_path',
        message: 'Folder tujuan unggahan tidak valid.',
      );
    }
    if (image.bytes.isEmpty) {
      throw const PartnerStoreFailure(
        code: 'unsupported_format',
        message: 'File foto kosong atau tidak valid.',
      );
    }
    if (image.bytes.length > _maxUploadBytes) {
      throw const PartnerStoreFailure(
        code: 'file_too_large',
        message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
      );
    }
    final detected = DeviceProofImagePickerService.detectImageFormat(image.bytes);
    if (detected == null) {
      throw const PartnerStoreFailure(
        code: 'unsupported_format',
        message: 'Format file tidak didukung. Gunakan foto JPG, PNG, atau WebP.',
      );
    }

    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final suffix = _rng.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
    final storagePath = '$cleanTenant/$cleanFolder/img_${ts}_$suffix.${detected.ext}';

    try {
      await _client.storage.from(_publicBucket).uploadBinary(
            storagePath,
            image.bytes,
            fileOptions: FileOptions(contentType: detected.mime),
          );
      return (storagePath: storagePath, publicUrl: _resolvePublicUrl(storagePath));
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<void> deleteStorePublicMedia(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty ||
        clean.length > 255 ||
        clean.contains('..') ||
        !_storeMediaPathRegex.hasMatch(clean)) {
      return;
    }
    try {
      await _client.storage.from(_publicBucket).remove([clean]);
    } on Object {
      // Best-effort cleanup; never fails primary flow.
    }
  }

  @override
  Future<PartnerGalleryPhotoItem> addGalleryPhoto({
    required String tenantId,
    required String storagePath,
    String? caption,
    int? sortOrder,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerStoreFailure.invalidTenantId();
    final cleanCaption = sanitizeNoteText(caption, maxChars: 160);
    try {
      final result = await _client.rpc<dynamic>(
        'add_partner_gallery_photo',
        params: {
          'p_tenant_id': cleanTenant,
          'p_storage_path': storagePath.trim(),
          'p_caption': cleanCaption.isEmpty ? null : cleanCaption,
          'p_sort_order': sortOrder,
        },
      );
      if (result is Map<String, dynamic>) {
        return PartnerGalleryPhotoItem.fromMap(result, resolvePublicUrl: _resolvePublicUrl);
      }
      if (result is Map) {
        return PartnerGalleryPhotoItem.fromMap(
          Map<String, dynamic>.from(result),
          resolvePublicUrl: _resolvePublicUrl,
        );
      }
      throw const PartnerStoreFailure(
        code: 'invalid_response',
        message: 'Format respons galeri tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<PartnerGalleryPhotoItem> updateGalleryPhoto({
    required String photoId,
    required int sortOrder,
    String? caption,
  }) async {
    if (!isValidUuid(photoId)) {
      throw const PartnerStoreFailure(
        code: 'gallery_photo_not_found',
        message: 'ID foto galeri tidak valid.',
      );
    }
    final cleanCaption = sanitizeNoteText(caption, maxChars: 160);
    try {
      final result = await _client.rpc<dynamic>(
        'update_partner_gallery_photo',
        params: {
          'p_photo_id': photoId.trim(),
          'p_caption': cleanCaption.isEmpty ? null : cleanCaption,
          'p_sort_order': sortOrder,
        },
      );
      if (result is Map<String, dynamic>) {
        return PartnerGalleryPhotoItem.fromMap(result, resolvePublicUrl: _resolvePublicUrl);
      }
      if (result is Map) {
        return PartnerGalleryPhotoItem.fromMap(
          Map<String, dynamic>.from(result),
          resolvePublicUrl: _resolvePublicUrl,
        );
      }
      throw const PartnerStoreFailure(
        code: 'invalid_response',
        message: 'Format respons galeri tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }

  @override
  Future<String?> deleteGalleryPhoto(String photoId) async {
    if (!isValidUuid(photoId)) {
      throw const PartnerStoreFailure(
        code: 'gallery_photo_not_found',
        message: 'ID foto galeri tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'delete_partner_gallery_photo',
        params: {'p_photo_id': photoId.trim()},
      );
      if (result is Map && result['storage_path'] is String) {
        return (result['storage_path'] as String).trim();
      }
      return null;
    } on Object catch (error) {
      throw PartnerStoreFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerStoreRepository implements PartnerStoreRepository {
  const UnconfiguredPartnerStoreRepository();

  PartnerStoreFailure _err() => const PartnerStoreFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<PartnerTenantSettings> fetchTenantSettings(String tenantId) async => throw _err();

  @override
  Stream<PartnerTenantSettings> watchTenantSettings(String tenantId) =>
      Stream<PartnerTenantSettings>.error(_err());

  @override
  Future<void> updateTenantSettings({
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
    String? avatarUrl,
    String? coverUrl,
    String? defaultOffDay,
    String? qrisRawPayload,
    BankAccountInfo? bankAccountInfo,
  }) async =>
      throw _err();

  @override
  Future<String> rotateWebhookSecret(String tenantId) async => throw _err();

  @override
  Future<bool> setPayAtShopMode({
    required String tenantId,
    required bool allowPayAtShop,
  }) async =>
      throw _err();

  @override
  Future<PartnerGalleryBoard> fetchGalleryBoard(String tenantId) async => throw _err();

  @override
  Stream<PartnerGalleryBoard> watchGalleryBoard(String tenantId) =>
      Stream<PartnerGalleryBoard>.error(_err());

  @override
  Future<UploadedStoreMedia> uploadStoreImage({
    required String tenantId,
    required String folder,
    required PickedProofImage image,
  }) async =>
      throw _err();

  @override
  Future<void> deleteStorePublicMedia(String storagePath) async {}

  @override
  Future<PartnerGalleryPhotoItem> addGalleryPhoto({
    required String tenantId,
    required String storagePath,
    String? caption,
    int? sortOrder,
  }) async =>
      throw _err();

  @override
  Future<PartnerGalleryPhotoItem> updateGalleryPhoto({
    required String photoId,
    required int sortOrder,
    String? caption,
  }) async =>
      throw _err();

  @override
  Future<String?> deleteGalleryPhoto(String photoId) async => throw _err();
}
