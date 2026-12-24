import 'dart:convert';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class BookingRepository {
  Future<BookingContextData?> fetchBookingContext(
    String tenantId, {
    required String fromDate,
    required String toDate,
  });

  Future<Map<String, BarberAvailability>> fetchDateAvailability({
    required String tenantId,
    required String queueDate,
  });

  Future<BookingResult> createOnlineBooking(BookingRequest request);
}

class SupabaseBookingRepository implements BookingRepository {
  SupabaseBookingRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const String _tenantColumns =
      'id, slug, name, owner_name, address, google_maps_url, phone, instagram_handle, '
      'social_links, facilities, avatar_url, cover_url, open_time, close_time, '
      'chairs_count, wash_chairs_count, has_cashier_desk, allow_pay_at_shop, default_off_day, '
      'barber_selection_fee, is_open, is_active, latitude, longitude';

  static const String _serviceColumns =
      'id, tenant_id, service_group, name, description, price, price_max, '
      'is_starting_price, complexity_score, complexity_class, base_duration_min, '
      'is_active, sort_order';

  static const String _barberColumns =
      'id, tenant_id, name, avatar_url, chair_number, speed_val, is_on_duty, '
      'is_reserve_chair, is_active, weekly_off_days';

  @override
  Future<BookingContextData?> fetchBookingContext(
    String tenantId, {
    required String fromDate,
    required String toDate,
  }) async {
    if (!isValidUuid(tenantId)) return null;

    final tenantRow = await _client
        .from('tenants')
        .select(_tenantColumns)
        .eq('id', tenantId)
        .eq('is_active', true)
        .maybeSingle();
    if (tenantRow == null) return null;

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
          .eq('is_reserve_chair', false)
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
  Future<Map<String, BarberAvailability>> fetchDateAvailability({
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
  Future<BookingResult> createOnlineBooking(BookingRequest request) async {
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
}

class UnconfiguredBookingRepository implements BookingRepository {
  const UnconfiguredBookingRepository();

  @override
  Future<BookingResult> createOnlineBooking(BookingRequest request) async {
    throw const BookingFailure(
      code: 'unconfigured',
      message: 'Koneksi server belum tersedia.',
    );
  }

  @override
  Future<BookingContextData?> fetchBookingContext(
    String tenantId, {
    required String fromDate,
    required String toDate,
  }) async =>
      null;

  @override
  Future<Map<String, BarberAvailability>> fetchDateAvailability({
    required String tenantId,
    required String queueDate,
  }) async =>
      const {};
}
