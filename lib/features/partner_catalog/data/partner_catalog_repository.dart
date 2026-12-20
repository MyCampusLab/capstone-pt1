import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef UploadedCatalogMedia = ({String storagePath, String publicUrl});

abstract interface class PartnerCatalogRepository {
  Future<PartnerBarbersBoard> fetchBarbersBoard(String tenantId);

  Stream<PartnerBarbersBoard> watchBarbersBoard(String tenantId);

  Future<PartnerServicesBoard> fetchServicesBoard(String tenantId);

  Stream<PartnerServicesBoard> watchServicesBoard(String tenantId);

  Future<UploadedCatalogMedia> uploadBarberAvatar({
    required String tenantId,
    required PickedProofImage image,
    String? barberId,
  });

  Future<void> deletePublicMediaObject(String storagePath);

  Future<String> upsertBarber({
    required String tenantId,
    required String name,
    required int chairNumber,
    required double speedVal,
    required bool isReserveChair,
    required int annualLeaveQuota,
    String? barberId,
    int? age,
    double? commissionRate,
    String? avatarUrl,
    String? userId,
  });

  Future<void> setBarberActive({
    required String barberId,
    required bool isActive,
  });

  Future<PartnerBulkDutyResult> bulkSetBarbersDuty({
    required String tenantId,
    required bool isOnDuty,
    List<String>? barberIds,
  });

  Future<void> setBarberSchedule({
    required String barberId,
    required List<String> weeklyOffDays,
    required List<PartnerBarberOffDate> offDates,
  });

  Future<void> setBarberPriceOverrides({
    required String barberId,
    required Map<String, double> overridesByServiceId,
  });

  Future<String> upsertService({
    required String tenantId,
    required String serviceGroup,
    required String name,
    required double price,
    required bool isStartingPrice,
    required double complexityScore,
    required String complexityClass,
    required int baseDurationMin,
    required int sortOrder,
    String? serviceId,
    String? description,
    double? priceMax,
  });

  Future<void> setServiceActive({
    required String serviceId,
    required bool isActive,
  });
}

class SupabasePartnerCatalogRepository implements PartnerCatalogRepository {
  SupabasePartnerCatalogRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const String _publicBucket = 'public-media';
  static const int _maxUploadBytes = 1800 * 1024;

  @override
  Future<PartnerBarbersBoard> fetchBarbersBoard(String tenantId) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) throw PartnerCatalogFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_barbers_board',
        params: {'p_tenant_id': cleanTenantId},
      );
      if (result is Map<String, dynamic>) return PartnerBarbersBoard.fromMap(result);
      if (result is Map) {
        return PartnerBarbersBoard.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerCatalogFailure(
        code: 'invalid_response',
        message: 'Format data kapster tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerBarbersBoard> watchBarbersBoard(String tenantId) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<PartnerBarbersBoard>.error(PartnerCatalogFailure.invalidTenantId());
    }

    late final StreamController<PartnerBarbersBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerBarbersBoard? lastBoard;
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
        final board = await fetchBarbersBoard(cleanTenantId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = board.copyWith(isRealtimeConnected: isConnected);
        lastBoard = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerCatalogFailure.fromError(error);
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
          // Surface sync loss by switching the pill off LIVE instead of pretending data is fresh.
          setConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<PartnerBarbersBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-barbers-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          for (final table in const [
            'barbers',
            'barber_off_dates',
            'barber_service_prices',
            'queue_reservations',
            'services',
          ]) {
            created.onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'tenant_id',
                value: cleanTenantId,
              ),
              callback: (_) => scheduleEmit(),
            );
          }
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: cleanTenantId,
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
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<PartnerServicesBoard> fetchServicesBoard(String tenantId) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) throw PartnerCatalogFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_services_board',
        params: {'p_tenant_id': cleanTenantId},
      );
      if (result is Map<String, dynamic>) return PartnerServicesBoard.fromMap(result);
      if (result is Map) {
        return PartnerServicesBoard.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerCatalogFailure(
        code: 'invalid_response',
        message: 'Format data layanan tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerServicesBoard> watchServicesBoard(String tenantId) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<PartnerServicesBoard>.error(PartnerCatalogFailure.invalidTenantId());
    }

    late final StreamController<PartnerServicesBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerServicesBoard? lastBoard;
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
        final board = await fetchServicesBoard(cleanTenantId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = board.copyWith(isRealtimeConnected: isConnected);
        lastBoard = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerCatalogFailure.fromError(error);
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

    controller = StreamController<PartnerServicesBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-services-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          for (final table in const ['services', 'barber_service_prices']) {
            created.onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'tenant_id',
                value: cleanTenantId,
              ),
              callback: (_) => scheduleEmit(),
            );
          }
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: cleanTenantId,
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
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<UploadedCatalogMedia> uploadBarberAvatar({
    required String tenantId,
    required PickedProofImage image,
    String? barberId,
  }) async {
    final cleanTenant = tenantId.trim().toLowerCase();
    if (!isValidUuid(cleanTenant)) throw PartnerCatalogFailure.invalidTenantId();
    if (image.bytes.isEmpty) {
      throw const PartnerCatalogFailure(
        code: 'unsupported_format',
        message: 'Foto kapster kosong atau tidak valid.',
      );
    }
    if (image.bytes.length > _maxUploadBytes) {
      throw const PartnerCatalogFailure(
        code: 'file_too_large',
        message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
      );
    }
    final detected = DeviceProofImagePickerService.detectImageFormat(image.bytes);
    if (detected == null) {
      throw const PartnerCatalogFailure(
        code: 'unsupported_format',
        message: 'Format file tidak didukung. Gunakan foto JPG, PNG, atau WebP.',
      );
    }

    final cleanBarber = barberId?.trim().toLowerCase() ?? '';
    final idSegment = isValidUuid(cleanBarber) ? cleanBarber : 'new';
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final path = '$cleanTenant/barbers/avatar_${idSegment}_$ts.${detected.ext}';

    try {
      await _client.storage.from(_publicBucket).uploadBinary(
            path,
            image.bytes,
            fileOptions: FileOptions(contentType: detected.mime),
          );
      final publicUrl = _client.storage.from(_publicBucket).getPublicUrl(path);
      return (storagePath: path, publicUrl: publicUrl);
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  static final RegExp _barberAvatarPathRegex = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/barbers/[^\s/\\]+$',
  );

  @override
  Future<void> deletePublicMediaObject(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty ||
        clean.length > 255 ||
        clean.contains('..') ||
        !_barberAvatarPathRegex.hasMatch(clean)) {
      return;
    }
    try {
      await _client.storage.from(_publicBucket).remove([clean]);
    } on Object {
      // Best-effort cleanup; never blocks primary user action.
    }
  }

  @override
  Future<String> upsertBarber({
    required String tenantId,
    required String name,
    required int chairNumber,
    required double speedVal,
    required bool isReserveChair,
    required int annualLeaveQuota,
    String? barberId,
    int? age,
    double? commissionRate,
    String? avatarUrl,
    String? userId,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerCatalogFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'upsert_partner_barber',
        params: {
          'p_tenant_id': cleanTenant,
          'p_barber_id': (barberId != null && isValidUuid(barberId)) ? barberId.trim() : null,
          'p_name': sanitizeNoteText(name, maxChars: 100),
          'p_chair_number': chairNumber,
          'p_speed_val': speedVal,
          'p_age': age,
          'p_is_reserve_chair': isReserveChair,
          'p_annual_leave_quota': annualLeaveQuota,
          'p_commission_rate': commissionRate,
          'p_avatar_url': avatarUrl?.trim().isEmpty ?? true ? null : avatarUrl!.trim(),
          'p_user_id': (userId != null && isValidUuid(userId)) ? userId.trim() : null,
        },
      );
      if (result is Map && result['id'] != null) return result['id'].toString();
      return barberId ?? '';
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<void> setBarberActive({
    required String barberId,
    required bool isActive,
  }) async {
    if (!isValidUuid(barberId)) {
      throw const PartnerCatalogFailure(
        code: 'barber_not_found',
        message: 'ID kapster tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_partner_barber_active',
        params: {
          'p_barber_id': barberId.trim(),
          'p_is_active': isActive,
        },
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<PartnerBulkDutyResult> bulkSetBarbersDuty({
    required String tenantId,
    required bool isOnDuty,
    List<String>? barberIds,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerCatalogFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'bulk_set_barbers_duty',
        params: {
          'p_tenant_id': cleanTenant,
          'p_is_on_duty': isOnDuty,
          'p_barber_ids': barberIds,
        },
      );
      if (result is Map<String, dynamic>) return PartnerBulkDutyResult.fromMap(result);
      if (result is Map) {
        return PartnerBulkDutyResult.fromMap(Map<String, dynamic>.from(result));
      }
      return const PartnerBulkDutyResult(
        updatedIds: [],
        updatedCount: 0,
        skippedInServiceCount: 0,
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<void> setBarberSchedule({
    required String barberId,
    required List<String> weeklyOffDays,
    required List<PartnerBarberOffDate> offDates,
  }) async {
    if (!isValidUuid(barberId)) {
      throw const PartnerCatalogFailure(
        code: 'barber_not_found',
        message: 'ID kapster tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_barber_schedule',
        params: {
          'p_barber_id': barberId.trim(),
          'p_weekly_off_days': weeklyOffDays,
          'p_off_dates': offDates.map((d) => d.toRpcMap()).toList(growable: false),
        },
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<void> setBarberPriceOverrides({
    required String barberId,
    required Map<String, double> overridesByServiceId,
  }) async {
    if (!isValidUuid(barberId)) {
      throw const PartnerCatalogFailure(
        code: 'barber_not_found',
        message: 'ID kapster tidak valid.',
      );
    }
    try {
      final payload = overridesByServiceId.entries
          .map((e) => {'service_id': e.key, 'price': e.value})
          .toList(growable: false);
      await _client.rpc<dynamic>(
        'set_barber_price_overrides',
        params: {
          'p_barber_id': barberId.trim(),
          'p_overrides': payload,
        },
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<String> upsertService({
    required String tenantId,
    required String serviceGroup,
    required String name,
    required double price,
    required bool isStartingPrice,
    required double complexityScore,
    required String complexityClass,
    required int baseDurationMin,
    required int sortOrder,
    String? serviceId,
    String? description,
    double? priceMax,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerCatalogFailure.invalidTenantId();
    try {
      final cleanDesc = sanitizeNoteText(description, maxChars: 300);
      final result = await _client.rpc<dynamic>(
        'upsert_partner_service',
        params: {
          'p_tenant_id': cleanTenant,
          'p_service_id': (serviceId != null && isValidUuid(serviceId)) ? serviceId.trim() : null,
          'p_service_group': sanitizeNoteText(serviceGroup, maxChars: 60),
          'p_name': sanitizeNoteText(name, maxChars: 120),
          'p_description': cleanDesc.isEmpty ? null : cleanDesc,
          'p_price': price,
          'p_price_max': priceMax,
          'p_is_starting_price': isStartingPrice,
          'p_complexity_score': complexityScore,
          'p_complexity_class': complexityClass.trim().toLowerCase(),
          'p_base_duration_min': baseDurationMin,
          'p_sort_order': sortOrder,
        },
      );
      if (result is Map && result['id'] != null) return result['id'].toString();
      return serviceId ?? '';
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }

  @override
  Future<void> setServiceActive({
    required String serviceId,
    required bool isActive,
  }) async {
    if (!isValidUuid(serviceId)) {
      throw const PartnerCatalogFailure(
        code: 'service_not_found',
        message: 'ID layanan tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_partner_service_active',
        params: {
          'p_service_id': serviceId.trim(),
          'p_is_active': isActive,
        },
      );
    } on Object catch (error) {
      throw PartnerCatalogFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerCatalogRepository implements PartnerCatalogRepository {
  const UnconfiguredPartnerCatalogRepository();

  PartnerCatalogFailure _err() => const PartnerCatalogFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<PartnerBarbersBoard> fetchBarbersBoard(String tenantId) async => throw _err();

  @override
  Stream<PartnerBarbersBoard> watchBarbersBoard(String tenantId) =>
      Stream<PartnerBarbersBoard>.error(_err());

  @override
  Future<PartnerServicesBoard> fetchServicesBoard(String tenantId) async => throw _err();

  @override
  Stream<PartnerServicesBoard> watchServicesBoard(String tenantId) =>
      Stream<PartnerServicesBoard>.error(_err());

  @override
  Future<UploadedCatalogMedia> uploadBarberAvatar({
    required String tenantId,
    required PickedProofImage image,
    String? barberId,
  }) async =>
      throw _err();

  @override
  Future<void> deletePublicMediaObject(String storagePath) async {}

  @override
  Future<String> upsertBarber({
    required String tenantId,
    required String name,
    required int chairNumber,
    required double speedVal,
    required bool isReserveChair,
    required int annualLeaveQuota,
    String? barberId,
    int? age,
    double? commissionRate,
    String? avatarUrl,
    String? userId,
  }) async =>
      throw _err();

  @override
  Future<void> setBarberActive({required String barberId, required bool isActive}) async =>
      throw _err();

  @override
  Future<PartnerBulkDutyResult> bulkSetBarbersDuty({
    required String tenantId,
    required bool isOnDuty,
    List<String>? barberIds,
  }) async =>
      throw _err();

  @override
  Future<void> setBarberSchedule({
    required String barberId,
    required List<String> weeklyOffDays,
    required List<PartnerBarberOffDate> offDates,
  }) async =>
      throw _err();

  @override
  Future<void> setBarberPriceOverrides({
    required String barberId,
    required Map<String, double> overridesByServiceId,
  }) async =>
      throw _err();

  @override
  Future<String> upsertService({
    required String tenantId,
    required String serviceGroup,
    required String name,
    required double price,
    required bool isStartingPrice,
    required double complexityScore,
    required String complexityClass,
    required int baseDurationMin,
    required int sortOrder,
    String? serviceId,
    String? description,
    double? priceMax,
  }) async =>
      throw _err();

  @override
  Future<void> setServiceActive({required String serviceId, required bool isActive}) async =>
      throw _err();
}
