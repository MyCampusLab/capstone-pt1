import 'dart:async';
import 'dart:convert';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnerQueueRepository {
  Future<LiveQueueBoard> fetchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  });

  Stream<LiveQueueBoard> watchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  });

  Future<void> transitionQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  });

  Future<PhysicalCheckInResult> recordPhysicalCheckIn({
    required String qrToken,
  });

  Future<BookingContextData?> fetchWalkInBookingContext({
    required String tenantId,
    required String fromDate,
    required String toDate,
  });

  Future<Map<String, BarberAvailability>> fetchWalkInDateAvailability({
    required String tenantId,
    required String queueDate,
  });

  Future<BookingResult> createWalkInBooking(BookingRequest request);

  Future<void> verifyWalkInPaymentManual({
    required String paymentId,
    String? note,
  });

  Future<PosCheckoutResult> completeAndSettlePos({
    required String reservationId,
    required String paymentMethod,
    String? note,
  });

  Future<void> setBarberBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  });
}

class SupabasePartnerQueueRepository implements PartnerQueueRepository {
  SupabasePartnerQueueRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);

  static const String _tenantColumns =
      'id, slug, name, owner_name, address, google_maps_url, phone, instagram_handle, '
      'social_links, facilities, avatar_url, cover_url, open_time, close_time, '
      'chairs_count, wash_chairs_count, has_cashier_desk, default_off_day, '
      'barber_selection_fee, is_open, is_active, latitude, longitude';

  static const String _serviceColumns =
      'id, tenant_id, service_group, name, description, price, price_max, '
      'is_starting_price, complexity_score, complexity_class, base_duration_min, '
      'is_active, sort_order';

  static const String _barberColumns =
      'id, tenant_id, name, avatar_url, chair_number, speed_val, is_on_duty, '
      'is_reserve_chair, is_active, weekly_off_days';

  @override
  Future<LiveQueueBoard> fetchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  }) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      throw PartnerQueueFailure.invalidTenantId();
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_live_queue_board',
        params: {
          'p_tenant_id': cleanTenantId,
          'p_queue_date': queueDate,
        },
      );
      if (result is Map<String, dynamic>) {
        return LiveQueueBoard.fromMap(result);
      }
      if (result is Map) {
        return LiveQueueBoard.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerQueueFailure(
        code: 'invalid_response',
        message: 'Format data antrean live tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }

  @override
  Stream<LiveQueueBoard> watchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  }) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<LiveQueueBoard>.error(PartnerQueueFailure.invalidTenantId());
    }

    late final StreamController<LiveQueueBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    LiveQueueBoard? lastBoard;
    var isRealtimeConnected = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detachChannel() {
      debounceTimer?.cancel();
      final activeChannel = channel;
      channel = null;
      if (activeChannel != null) {
        unawaited(_client.removeChannel(activeChannel));
      }
    }

    late void Function() scheduleEmit;

    void emitRealtimeState({required bool connected}) {
      if (cancelled || controller.isClosed || isRealtimeConnected == connected) return;
      final reconnected = !isRealtimeConnected && connected;
      isRealtimeConnected = connected;
      final current = lastBoard;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastBoard = updated;
        controller.add(updated);
      }
      if (reconnected && hasEmitted) {
        scheduleEmit();
      }
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final board = await fetchLiveQueueBoard(
          tenantId: cleanTenantId,
          queueDate: queueDate,
        );
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = board.copyWith(isRealtimeConnected: isRealtimeConnected);
        lastBoard = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerQueueFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detachChannel();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<LiveQueueBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-queue-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'barbers',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                final connected = status == RealtimeSubscribeStatus.subscribed;
                emitRealtimeState(connected: connected);
              });
        } on Object {
          emitRealtimeState(connected: false);
        }
      },
      onCancel: () {
        cancelled = true;
        detachChannel();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> transitionQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  }) async {
    final cleanId = reservationId.trim();
    if (!isValidUuid(cleanId)) {
      throw const PartnerQueueFailure(
        code: 'reservation_not_found',
        message: 'ID antrean tidak valid.',
      );
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'transition_queue_status',
        params: {
          'p_reservation_id': cleanId,
          'p_new_status': newStatus,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }

  @override
  Future<PhysicalCheckInResult> recordPhysicalCheckIn({
    required String qrToken,
  }) async {
    final checked = validateScannedCheckInPayload(qrToken);
    final token = checked.token;
    if (token == null) {
      throw PartnerQueueFailure(
        code: 'invalid_qr_token',
        message: checked.errorMessage ?? 'Format kode QR check-in tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'record_physical_checkin',
        params: {'p_qr_token': token},
      );
      if (result is Map<String, dynamic>) {
        return PhysicalCheckInResult.fromMap(result);
      }
      if (result is Map) {
        return PhysicalCheckInResult.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerQueueFailure(
        code: 'invalid_response',
        message: 'Format respons check-in tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }

  @override
  Future<BookingContextData?> fetchWalkInBookingContext({
    required String tenantId,
    required String fromDate,
    required String toDate,
  }) async {
    if (!isValidUuid(tenantId)) return null;

    final tenantRow = await _client
        .from('tenants')
        .select(_tenantColumns)
        .eq('id', tenantId)
        .maybeSingle();
    if (tenantRow == null) return null;

    // Staff walk-in booking includes reserve chairs (unlike customer booking).
    final results = await Future.wait<List<Map<String, dynamic>>>([
      _client
          .from('services')
          .select(_serviceColumns)
          .eq('tenant_id', tenantId)
          .eq('is_active', true)
          .order('sort_order'),
      _client
          .from('barbers')
          .select(_barberColumns)
          .eq('tenant_id', tenantId)
          .eq('is_active', true)
          .order('chair_number'),
      _client
          .from('barber_service_prices')
          .select('barber_id, service_id, price')
          .eq('tenant_id', tenantId)
          .order('price'),
      _client
          .from('barber_off_dates')
          .select('barber_id, off_date')
          .eq('tenant_id', tenantId)
          .gte('off_date', fromDate)
          .lte('off_date', toDate),
    ]);

    final serviceRows = results[0];
    final barberRows = results[1];
    final overrideRows = results[2];
    final offDateRows = results[3];

    final barbers = barberRows.map(BarberOption.fromMap).toList(growable: false);
    final barberNames = <String, String>{
      for (final b in barbers) b.id: b.name,
    };

    final overridesByService = <String, List<BarberPriceOverride>>{};
    final overridesByBarberService = <String, double>{};
    for (final row in overrideRows) {
      final barberId = row['barber_id']?.toString() ?? '';
      final serviceId = row['service_id']?.toString() ?? '';
      final barberName = barberNames[barberId];
      final rawPrice = row['price'];
      final price = rawPrice is num && rawPrice.isFinite
          ? rawPrice.toDouble()
          : (double.tryParse(rawPrice?.toString() ?? '') ?? -1);
      if (barberId.isEmpty ||
          serviceId.isEmpty ||
          barberName == null ||
          !price.isFinite ||
          price < 0) {
        continue;
      }
      overridesByBarberService['$barberId:$serviceId'] = price;
      overridesByService.putIfAbsent(serviceId, () => []).add(
            BarberPriceOverride(
              barberId: barberId,
              barberName: barberName,
              serviceId: serviceId,
              price: price,
            ),
          );
    }

    final offDatesByBarber = <String, Set<String>>{};
    for (final row in offDateRows) {
      final barberId = row['barber_id']?.toString() ?? '';
      final offDate = row['off_date']?.toString().trim() ?? '';
      if (barberId.isNotEmpty && offDate.isNotEmpty) {
        offDatesByBarber.putIfAbsent(barberId, () => <String>{}).add(offDate);
      }
    }

    final services = serviceRows.map((row) {
      final serviceId = row['id']?.toString() ?? '';
      return BarbershopService.fromMap(
        row,
        barberOverrides: List<BarberPriceOverride>.unmodifiable(
          overridesByService[serviceId] ?? const [],
        ),
      );
    }).toList(growable: false);

    return BookingContextData(
      barbershop: Barbershop.fromMap(tenantRow, servicesOverride: services),
      services: services,
      barbers: barbers,
      offDatesByBarber: {
        for (final entry in offDatesByBarber.entries)
          entry.key: Set<String>.unmodifiable(entry.value),
      },
      overridesByBarberService: Map<String, double>.unmodifiable(overridesByBarberService),
    );
  }

  @override
  Future<Map<String, BarberAvailability>> fetchWalkInDateAvailability({
    required String tenantId,
    required String queueDate,
  }) async {
    if (!isValidUuid(tenantId)) return const {};
    final raw = await _client.rpc<Object?>(
      'get_tenant_booking_availability',
      params: {
        'p_tenant_id': tenantId,
        'p_queue_date': queueDate,
      },
    );
    if (raw is! List) return const {};
    final map = <String, BarberAvailability>{};
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final avail = BarberAvailability.fromMap(item);
        if (avail.barberId.isNotEmpty) map[avail.barberId] = avail;
      } else if (item is Map) {
        final avail = BarberAvailability.fromMap(Map<String, dynamic>.from(item));
        if (avail.barberId.isNotEmpty) map[avail.barberId] = avail;
      }
    }
    return Map<String, BarberAvailability>.unmodifiable(map);
  }

  String? _extractErrorCode(Object? details) {
    if (details is Map) {
      final err = details['error'];
      final detail = details['detail'];
      final errStr = err is String ? err.trim() : '';
      final detailStr = detail is String ? detail.trim() : '';
      if (errStr == 'invalid_request' || errStr.isEmpty) {
        if (detailStr.contains('invalid_additional_service')) {
          return 'invalid_additional_service';
        }
        if (detailStr.contains('invalid_qris_amount')) {
          return 'invalid_qris_amount';
        }
        if (detailStr.contains('past_queue_date_not_allowed')) {
          return 'past_queue_date_not_allowed';
        }
      }
      if (errStr.isNotEmpty) return errStr;
    }
    if (details is String && details.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(details);
        if (decoded is Map) return _extractErrorCode(decoded);
      } on Object {
        return null;
      }
    }
    return null;
  }

  @override
  Future<BookingResult> createWalkInBooking(BookingRequest request) async {
    if (request.bookingType != 'walk_in') {
      throw const BookingFailure(
        code: 'invalid_request',
        message: 'Tipe booking harus walk_in untuk pemesanan manual kasir.',
      );
    }
    try {
      final rawKey = request.idempotencyKey?.trim();
      final response = await _client.functions.invoke(
        'book-queue',
        body: request.toJson(),
        headers: rawKey != null && rawKey.isNotEmpty
            ? {'Idempotency-Key': rawKey}
            : null,
      );
      if (response.status != 200 && response.status != 201) {
        throw BookingFailure.fromErrorCode(
          _extractErrorCode(response.data),
          statusCode: response.status,
        );
      }
      final data = response.data;
      Map<String, dynamic>? payload;
      if (data is Map<String, dynamic>) {
        payload = data;
      } else if (data is Map) {
        payload = Map<String, dynamic>.from(data);
      } else if (data is String && data.trim().isNotEmpty) {
        final decoded = jsonDecode(data);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      }
      if (payload == null) {
        throw BookingFailure.fromErrorCode('booking_failed', statusCode: response.status);
      }
      final result = BookingResult.fromMap(payload);
      if (result.reservationId.isEmpty) {
        throw BookingFailure.fromErrorCode('booking_failed', statusCode: response.status);
      }
      return result;
    } on BookingFailure {
      rethrow;
    } on FunctionException catch (e) {
      throw BookingFailure.fromErrorCode(
        _extractErrorCode(e.details),
        statusCode: e.status,
      );
    } on Object {
      throw BookingFailure.fromErrorCode('booking_failed');
    }
  }

  @override
  Future<void> verifyWalkInPaymentManual({
    required String paymentId,
    String? note,
  }) async {
    final cleanId = paymentId.trim();
    if (!isValidUuid(cleanId)) {
      throw const PartnerQueueFailure(
        code: 'invalid_payment_id',
        message: 'ID pembayaran tidak valid.',
      );
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'verify_payment_manual',
        params: {
          'p_payment_id': cleanId,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }

  @override
  Future<PosCheckoutResult> completeAndSettlePos({
    required String reservationId,
    required String paymentMethod,
    String? note,
  }) async {
    final cleanId = reservationId.trim();
    if (!isValidUuid(cleanId)) {
      throw const PartnerQueueFailure(
        code: 'reservation_not_found',
        message: 'ID antrean tidak valid.',
      );
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      final result = await _client.rpc<dynamic>(
        'complete_and_settle_queue_pos',
        params: {
          'p_reservation_id': cleanId,
          'p_payment_method': paymentMethod,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
      if (result is Map<String, dynamic>) {
        return PosCheckoutResult.fromMap(result);
      }
      if (result is Map) {
        return PosCheckoutResult.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerQueueFailure(
        code: 'invalid_response',
        message: 'Format respons penyelesaian kasir tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }

  @override
  Future<void> setBarberBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  }) async {
    final cleanId = barberId.trim();
    if (!isValidUuid(cleanId)) {
      throw const PartnerQueueFailure(
        code: 'barber_not_found',
        message: 'ID kursi kapster tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_barber_break_status',
        params: {
          'p_barber_id': cleanId,
          'p_is_on_duty': isOnDuty,
          if (!isOnDuty && breakReason != null && breakReason.trim().isNotEmpty)
            'p_break_reason': breakReason.trim(),
        },
      );
    } on Object catch (error) {
      throw PartnerQueueFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerQueueRepository implements PartnerQueueRepository {
  const UnconfiguredPartnerQueueRepository();

  PartnerQueueFailure _err() => const PartnerQueueFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<LiveQueueBoard> fetchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  }) async =>
      throw _err();

  @override
  Stream<LiveQueueBoard> watchLiveQueueBoard({
    required String tenantId,
    required String queueDate,
  }) =>
      Stream<LiveQueueBoard>.error(_err());

  @override
  Future<void> transitionQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  }) async =>
      throw _err();

  @override
  Future<PhysicalCheckInResult> recordPhysicalCheckIn({
    required String qrToken,
  }) async =>
      throw _err();

  @override
  Future<BookingContextData?> fetchWalkInBookingContext({
    required String tenantId,
    required String fromDate,
    required String toDate,
  }) async =>
      null;

  @override
  Future<Map<String, BarberAvailability>> fetchWalkInDateAvailability({
    required String tenantId,
    required String queueDate,
  }) async =>
      const {};

  @override
  Future<BookingResult> createWalkInBooking(BookingRequest request) async =>
      throw const BookingFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<void> verifyWalkInPaymentManual({
    required String paymentId,
    String? note,
  }) async =>
      throw _err();

  @override
  Future<PosCheckoutResult> completeAndSettlePos({
    required String reservationId,
    required String paymentMethod,
    String? note,
  }) async =>
      throw _err();

  @override
  Future<void> setBarberBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  }) async =>
      throw _err();
}
