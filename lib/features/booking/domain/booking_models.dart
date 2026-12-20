import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/booking/domain/fuzzy_sugeno.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';

const List<String> _shortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

const Map<String, String> _shortWeekdays = {
  'monday': 'Sen',
  'tuesday': 'Sel',
  'wednesday': 'Rab',
  'thursday': 'Kam',
  'friday': 'Jum',
  'saturday': 'Sab',
  'sunday': 'Min',
};

double _numToDouble(Object? value, {double fallback = 0}) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

int _numToInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  if (value is String) {
    final asInt = int.tryParse(value.trim());
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(value.trim());
    if (asDouble != null && asDouble.isFinite) return asDouble.round();
  }
  return fallback;
}

String formatJakartaDateKey(DateTime utcOrLocal) {
  final wib = utcOrLocal.toUtc().add(const Duration(hours: 7));
  final y = wib.year.toString().padLeft(4, '0');
  final m = wib.month.toString().padLeft(2, '0');
  final d = wib.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

DateTime parseJakartaDateNoonUtc(String dateKey) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(dateKey.trim());
  if (match == null) {
    throw FormatException('Invalid dateKey format: $dateKey');
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  // Noon UTC == 19:00 WIB on the same calendar date (safe from midnight shifts).
  return DateTime.utc(year, month, day, 12);
}

List<String> buildNext14JakartaDates(DateTime nowUtc) {
  final todayWib = nowUtc.toUtc().add(const Duration(hours: 7));
  final start = DateTime.utc(todayWib.year, todayWib.month, todayWib.day, 12);
  return List<String>.generate(14, (index) {
    final d = start.add(Duration(days: index));
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }, growable: false,
  );
}

String jakartaWeekdayKey(String dateKey) {
  final noonUtc = parseJakartaDateNoonUtc(dateKey);
  return kIndonesianWeekdays[noonUtc.weekday - 1].key;
}

String shortIndonesianWeekday(String weekdayKey) =>
    _shortWeekdays[weekdayKey.trim().toLowerCase()] ?? '';

String shortIndonesianMonth(int month) {
  if (month < 1 || month > 12) return '';
  return _shortMonths[month - 1];
}

String formatIndonesianDateLong(String dateKey) {
  final noonUtc = parseJakartaDateNoonUtc(dateKey);
  final dayName = indonesianWeekday(kIndonesianWeekdays[noonUtc.weekday - 1].key);
  return '$dayName, ${noonUtc.day} ${shortIndonesianMonth(noonUtc.month)} ${noonUtc.year}';
}

(int hour, int minute)? _parseHourMinute(String rawTime) {
  final parts = rawTime.trim().split(':');
  if (parts.length < 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return null;
  }
  return (hour, minute);
}

@immutable
class BarberOption {
  const BarberOption({
    required this.id,
    required this.tenantId,
    required this.name,
    required this.chairNumber,
    required this.speedVal,
    required this.isOnDuty,
    required this.isReserveChair,
    required this.isActive,
    this.avatarUrl,
    this.weeklyOffDays = const [],
  });

  factory BarberOption.fromMap(Map<String, dynamic> map) {
    final rawOff = map['weekly_off_days'];
    final offDays = <String>[];
    if (rawOff is List) {
      for (final item in rawOff) {
        final v = item?.toString().trim().toLowerCase() ?? '';
        if (v.isNotEmpty) offDays.add(v);
      }
    }
    return BarberOption(
      id: map['id']?.toString() ?? '',
      tenantId: map['tenant_id']?.toString() ?? '',
      name: (map['name'] as String?)?.trim() ?? 'Kapster',
      avatarUrl: (map['avatar_url'] as String?)?.trim(),
      chairNumber: _numToInt(map['chair_number'], fallback: 1),
      speedVal: _numToDouble(map['speed_val'], fallback: 27.5),
      isOnDuty: map['is_on_duty'] == true,
      isReserveChair: map['is_reserve_chair'] == true,
      isActive: map['is_active'] != false,
      weeklyOffDays: List<String>.unmodifiable(offDays),
    );
  }

  final String id;
  final String tenantId;
  final String name;
  final String? avatarUrl;
  final int chairNumber;
  final double speedVal;
  final bool isOnDuty;
  final bool isReserveChair;
  final bool isActive;
  final List<String> weeklyOffDays;

  bool isEligibleOnDate({
    required String dateKey,
    required Set<String> offDates,
    required String? tenantDefaultOffDay,
    bool allowReserveChair = false,
  }) {
    if (!isActive || !isOnDuty || (!allowReserveChair && isReserveChair)) return false;
    if (offDates.contains(dateKey)) return false;
    final weekday = jakartaWeekdayKey(dateKey);
    if (weeklyOffDays.contains(weekday)) return false;
    final tenantOff = tenantDefaultOffDay?.trim().toLowerCase() ?? '';
    if (tenantOff.isNotEmpty && tenantOff == weekday) return false;
    return true;
  }
}

@immutable
class BusySlot {
  const BusySlot({
    required this.start,
    required this.end,
  });

  factory BusySlot.fromMap(Map<String, dynamic> map) {
    final start = DateTime.tryParse(map['start']?.toString() ?? '')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final end = DateTime.tryParse(map['end']?.toString() ?? '')?.toUtc() ?? start;
    return BusySlot(start: start, end: end);
  }

  final DateTime start;
  final DateTime end;

  bool overlaps(DateTime rangeStartUtc, DateTime rangeEndUtc) =>
      rangeStartUtc.isBefore(end) && rangeEndUtc.isAfter(start);
}

@immutable
class BarberAvailability {
  const BarberAvailability({
    required this.barberId,
    required this.activeQueueCount,
    this.busySlots = const [],
  });

  factory BarberAvailability.fromMap(Map<String, dynamic> map) {
    final rawSlots = map['busy_slots'];
    final slots = <BusySlot>[];
    if (rawSlots is List) {
      for (final item in rawSlots) {
        if (item is Map<String, dynamic>) {
          slots.add(BusySlot.fromMap(item));
        } else if (item is Map) {
          slots.add(BusySlot.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }
    return BarberAvailability(
      barberId: map['barber_id']?.toString() ?? '',
      activeQueueCount: _numToInt(map['active_queue_count']),
      busySlots: List<BusySlot>.unmodifiable(slots),
    );
  }

  final String barberId;
  final int activeQueueCount;
  final List<BusySlot> busySlots;

  bool isRangeBusy(DateTime startUtc, DateTime endUtc) =>
      busySlots.any((slot) => slot.overlaps(startUtc, endUtc));
}

@immutable
class BookingContextData {
  const BookingContextData({
    required this.barbershop,
    required this.services,
    required this.barbers,
    required this.offDatesByBarber,
    required this.overridesByBarberService,
  });

  final Barbershop barbershop;
  final List<BarbershopService> services;
  final List<BarberOption> barbers;
  final Map<String, Set<String>> offDatesByBarber;
  final Map<String, double> overridesByBarberService;

  double priceForService(BarbershopService service, {String? barberId}) {
    if (barberId == null || barberId.isEmpty) return service.price;
    return overridesByBarberService['$barberId:${service.id}'] ?? service.price;
  }

  double totalPriceForBarber(
    List<BarbershopService> selectedServices, {
    required bool isSmartDispatch,
    String? barberId,
  }) {
    var sum = 0.0;
    for (final s in selectedServices) {
      sum += priceForService(s, barberId: barberId);
    }
    if (!isSmartDispatch) {
      sum += barbershop.barberSelectionFee;
    }
    return sum;
  }

  List<BarberOption> eligibleBarbersForDate(
    String dateKey, {
    bool includeReserveChairs = false,
  }) =>
      barbers
          .where(
            (b) => b.isEligibleOnDate(
              dateKey: dateKey,
              offDates: offDatesByBarber[b.id] ?? const <String>{},
              tenantDefaultOffDay: barbershop.defaultOffDay,
              allowReserveChair: includeReserveChairs,
            ),
          )
          .toList(growable: false);
}

@immutable
class TimeSlotOption {
  const TimeSlotOption({
    required this.label,
    required this.startUtc,
    required this.endUtc,
    required this.isPast,
    required this.isBusy,
  });

  final String label;
  final DateTime startUtc;
  final DateTime endUtc;
  final bool isPast;
  final bool isBusy;

  bool get isAvailable => !isPast && !isBusy;
}

({BarbershopService primary, List<BarbershopService> additional})
    selectPrimaryAndAdditional(List<BarbershopService> selected) {
  if (selected.isEmpty) {
    throw ArgumentError('At least one service must be selected');
  }
  final sorted = List<BarbershopService>.of(selected)
    ..sort((a, b) {
      final comp = b.complexityScore.compareTo(a.complexityScore);
      if (comp != 0) return comp;
      final price = b.price.compareTo(a.price);
      if (price != 0) return price;
      return a.sortOrder.compareTo(b.sortOrder);
    });
  return (
    primary: sorted.first,
    additional: sorted.length > 1
        ? List<BarbershopService>.unmodifiable(sorted.sublist(1))
        : const [],
  );
}

@immutable
class SelectionSummary {
  const SelectionSummary({
    required this.minPrice,
    required this.maxPrice,
    required this.fuzzyMinMinutes,
    required this.fuzzyMaxMinutes,
    required this.previewDurationMinutes,
    required this.eligibleBarbers,
    required this.isDateOff,
  });

  final double minPrice;
  final double maxPrice;
  final int fuzzyMinMinutes;
  final int fuzzyMaxMinutes;
  final int previewDurationMinutes;
  final List<BarberOption> eligibleBarbers;
  final bool isDateOff;

  bool get hasPriceRange => (maxPrice - minPrice).abs() > 0.01;
  bool get hasDurationRange => fuzzyMaxMinutes > fuzzyMinMinutes;

  String get formattedPrice {
    if (hasPriceRange) {
      return '${formatRupiah(minPrice)} – ${formatRupiah(maxPrice)}';
    }
    return formatRupiah(minPrice);
  }

  String get formattedDuration {
    if (hasDurationRange) {
      return '~$fuzzyMinMinutes–$fuzzyMaxMinutes mnt';
    }
    return '~$previewDurationMinutes mnt';
  }
}

SelectionSummary computeSelectionSummary({
  required BookingContextData context,
  required List<BarbershopService> selectedServices,
  required String dateKey,
  required bool isSmartDispatch,
  String? selectedBarberId,
  bool includeReserveChairs = false,
}) {
  final eligible = context.eligibleBarbersForDate(
    dateKey,
    includeReserveChairs: includeReserveChairs,
  );
  if (selectedServices.isEmpty) {
    return SelectionSummary(
      minPrice: 0,
      maxPrice: 0,
      fuzzyMinMinutes: 0,
      fuzzyMaxMinutes: 0,
      previewDurationMinutes: 0,
      eligibleBarbers: eligible,
      isDateOff: eligible.isEmpty,
    );
  }

  final (:primary, additional: _) = selectPrimaryAndAdditional(selectedServices);

  if (!isSmartDispatch && selectedBarberId != null) {
    final chosen = context.barbers.where((b) => b.id == selectedBarberId).firstOrNull;
    final price = context.totalPriceForBarber(
      selectedServices,
      isSmartDispatch: false,
      barberId: selectedBarberId,
    );
    final fuzzy = chosen != null
        ? calculateFuzzySugeno(primary.complexityScore, chosen.speedVal).roundedDuration
        : primary.baseDurationMin;
    final isSelectedBarberEligible =
        chosen != null && eligible.any((b) => b.id == chosen.id);
    return SelectionSummary(
      minPrice: price,
      maxPrice: price,
      fuzzyMinMinutes: fuzzy,
      fuzzyMaxMinutes: fuzzy,
      previewDurationMinutes: fuzzy,
      eligibleBarbers: eligible,
      isDateOff: !isSelectedBarberEligible,
    );
  }

  final pool = eligible.isNotEmpty
      ? eligible
      : context.barbers
          .where((b) => b.isActive && (includeReserveChairs || !b.isReserveChair))
          .toList();
  if (pool.isEmpty) {
    final base = context.totalPriceForBarber(selectedServices, isSmartDispatch: true);
    return SelectionSummary(
      minPrice: base,
      maxPrice: base,
      fuzzyMinMinutes: primary.baseDurationMin,
      fuzzyMaxMinutes: primary.baseDurationMin,
      previewDurationMinutes: primary.baseDurationMin,
      eligibleBarbers: eligible,
      isDateOff: true,
    );
  }

  var minPrice = double.infinity;
  var maxPrice = 0.0;
  var minDur = 9999;
  var maxDur = 0;

  for (final barber in pool) {
    final p = context.totalPriceForBarber(
      selectedServices,
      isSmartDispatch: true,
      barberId: barber.id,
    );
    minPrice = math.min(minPrice, p);
    maxPrice = math.max(maxPrice, p);

    final dur =
        calculateFuzzySugeno(primary.complexityScore, barber.speedVal).roundedDuration;
    minDur = math.min(minDur, dur);
    maxDur = math.max(maxDur, dur);
  }

  return SelectionSummary(
    minPrice: minPrice.isFinite ? minPrice : 0,
    maxPrice: maxPrice,
    fuzzyMinMinutes: minDur,
    fuzzyMaxMinutes: maxDur,
    previewDurationMinutes: ((minDur + maxDur) / 2).round(),
    eligibleBarbers: eligible,
    isDateOff: eligible.isEmpty,
  );
}

String? findNextOpenDateKey({
  required BookingContextData context,
  required List<String> dateKeys,
  required String currentDateKey,
  required bool isSmartDispatch,
  String? selectedBarberId,
}) {
  final startIndex = dateKeys.indexOf(currentDateKey);
  final from = startIndex >= 0 ? startIndex + 1 : 0;
  for (var i = from; i < dateKeys.length; i++) {
    final candidate = dateKeys[i];
    final eligible = context.eligibleBarbersForDate(candidate);
    if (isSmartDispatch) {
      if (eligible.isNotEmpty) return candidate;
    } else if (selectedBarberId != null &&
        eligible.any((b) => b.id == selectedBarberId)) {
      return candidate;
    }
  }
  return null;
}

List<TimeSlotOption> generateBookingTimeSlots({
  required String dateKey,
  required String openTime,
  required String closeTime,
  required int estimatedDurationMinutes,
  required DateTime nowUtc,
  required List<BarberOption> eligibleBarbers,
  required Map<String, BarberAvailability> availability,
  String? preferredBarberId,
}) {
  final open = _parseHourMinute(openTime);
  final close = _parseHourMinute(closeTime);
  if (open == null || close == null) return const [];

  final noonUtc = parseJakartaDateNoonUtc(dateKey);
  final openTotalMin = open.$1 * 60 + open.$2;
  final closeTotalMin = close.$1 * 60 + close.$2;
  if (closeTotalMin <= openTotalMin) return const [];

  final todayKey = formatJakartaDateKey(nowUtc);
  final isToday = dateKey == todayKey;
  final safeDuration = math.max(15, estimatedDurationMinutes);
  const slotBufferMinutes = 5;
  final slots = <TimeSlotOption>[];

  for (var minuteOfDay = openTotalMin;
      minuteOfDay + safeDuration <= closeTotalMin;
      minuteOfDay += 30) {
    final hh = minuteOfDay ~/ 60;
    final mm = minuteOfDay % 60;
    // Convert WIB wall-clock hour:minute to UTC (subtract 7 hours).
    final slotStartUtc = DateTime.utc(noonUtc.year, noonUtc.month, noonUtc.day, hh, mm)
        .subtract(const Duration(hours: 7));
    final slotEndUtc = slotStartUtc.add(Duration(minutes: safeDuration));
    final slotEndWithBufferUtc = slotEndUtc.add(const Duration(minutes: slotBufferMinutes));
    final label = '${hh.toString().padLeft(2, '0')}.${mm.toString().padLeft(2, '0')}';

    final isPast = isToday && !slotStartUtc.isAfter(nowUtc.toUtc());
    bool isBusy;
    if (eligibleBarbers.isEmpty) {
      isBusy = true;
    } else if (preferredBarberId != null && preferredBarberId.isNotEmpty) {
      final matches = eligibleBarbers.where((b) => b.id == preferredBarberId);
      if (matches.isEmpty) {
        isBusy = true;
      } else {
        final barberAvail = availability[preferredBarberId];
        isBusy = barberAvail != null && barberAvail.isRangeBusy(slotStartUtc, slotEndWithBufferUtc);
      }
    } else {
      // Smart Dispatch slot is unavailable only when EVERY eligible barber is busy.
      isBusy = eligibleBarbers.every((barber) {
        final barberAvail = availability[barber.id];
        return barberAvail != null && barberAvail.isRangeBusy(slotStartUtc, slotEndWithBufferUtc);
      });
    }

    slots.add(
      TimeSlotOption(
        label: label,
        startUtc: slotStartUtc,
        endUtc: slotEndUtc,
        isPast: isPast,
        isBusy: isBusy,
      ),
    );
  }

  return List<TimeSlotOption>.unmodifiable(slots);
}

String? buildCombinedBookingNotes({
  required String generalNote,
  required List<BarbershopService> selectedServices,
  required Map<String, String> serviceNotes,
  String? selectedSlotLabel,
}) {
  final bodyParts = <String>[];
  final gen = sanitizeNoteText(generalNote);
  if (gen.isNotEmpty) {
    bodyParts.add(gen);
  }
  for (final service in selectedServices) {
    final note = sanitizeNoteText(serviceNotes[service.id], maxChars: 120);
    if (note.isNotEmpty) {
      bodyParts.add('${service.name}: $note');
    }
  }
  final slot = sanitizeNoteText(selectedSlotLabel, maxChars: 16);
  final slotPart = slot.isEmpty ? '' : 'Preferensi jam: $slot WIB';
  if (bodyParts.isEmpty && slotPart.isEmpty) return null;

  final body = bodyParts.join(' | ');
  if (slotPart.isEmpty) {
    return sanitizeNoteText(body, maxChars: 500);
  }
  if (body.isEmpty) {
    return slotPart;
  }
  const separator = ' | ';
  final budget = 500 - separator.length - slotPart.runes.length;
  final trimmedBody = budget > 0 ? sanitizeNoteText(body, maxChars: budget) : '';
  return trimmedBody.isEmpty ? slotPart : '$trimmedBody$separator$slotPart';
}

@immutable
class BookingRequest {
  const BookingRequest({
    required this.tenantId,
    required this.serviceId,
    required this.additionalServices,
    required this.queueDate,
    required this.customerName,
    required this.isSmartDispatch,
    required this.paymentMethod,
    this.customerPhone,
    this.notes,
    this.preferredBarberId,
    this.bookingType = 'online',
    this.idempotencyKey,
  });

  final String tenantId;
  final String serviceId;
  final List<({String serviceId, String name})> additionalServices;
  final String queueDate;
  final String customerName;
  final String? customerPhone;
  final String? notes;
  final bool isSmartDispatch;
  final String? preferredBarberId;
  final String paymentMethod;
  final String bookingType;
  /// Sent as HTTP `Idempotency-Key` header (never inside JSON body).
  final String? idempotencyKey;

  Map<String, dynamic> toJson() => {
        'tenant_id': tenantId,
        'service_id': serviceId,
        'additional_services': [
          for (final item in additionalServices)
            {'service_id': item.serviceId, 'name': item.name},
        ],
        'queue_date': queueDate,
        'customer_name': customerName.trim(),
        if (customerPhone != null && customerPhone!.trim().isNotEmpty)
          'customer_phone': customerPhone!.trim(),
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
        'booking_type': bookingType,
        'is_smart_dispatch': isSmartDispatch,
        'preferred_barber_id': isSmartDispatch ? null : preferredBarberId,
        'payment_method': paymentMethod,
      };
}

@immutable
class BookingResult {
  const BookingResult({
    required this.reservationId,
    required this.paymentId,
    required this.tenantId,
    required this.barberId,
    required this.barberName,
    required this.chairNumber,
    required this.serviceId,
    required this.serviceName,
    required this.queueDate,
    required this.ticketNumber,
    required this.status,
    required this.paymentStatus,
    required this.baseAmount,
    required this.uniqueCode,
    required this.expectedAmount,
    required this.estimatedDuration,
    required this.fuzzyCrispDuration,
    required this.estimatedStartTime,
    this.checkinQrToken,
    this.expiresAt,
    this.qrisDynamicPayload,
    this.serverLatencyMs,
  });

  factory BookingResult.fromMap(Map<String, dynamic> map) => BookingResult(
        reservationId: map['reservation_id']?.toString() ?? '',
        paymentId: map['payment_id']?.toString() ?? '',
        tenantId: map['tenant_id']?.toString() ?? '',
        barberId: map['barber_id']?.toString() ?? '',
        barberName: (map['barber_name'] as String?)?.trim() ?? 'Kapster',
        chairNumber: _numToInt(map['chair_number'], fallback: 1),
        serviceId: map['service_id']?.toString() ?? '',
        serviceName: (map['service_name'] as String?)?.trim() ?? 'Layanan',
        queueDate: map['queue_date']?.toString() ?? '',
        ticketNumber: (map['ticket_number'] as String?)?.trim() ?? '-',
        status: (map['status'] as String?)?.trim() ?? 'waiting',
        paymentStatus: (map['payment_status'] as String?)?.trim() ?? 'pending',
        baseAmount: _numToDouble(map['base_amount']),
        uniqueCode: _numToInt(map['unique_code']),
        expectedAmount: _numToDouble(map['expected_amount']),
        estimatedDuration: _numToInt(map['estimated_duration'], fallback: 30),
        fuzzyCrispDuration: _numToDouble(map['fuzzy_crisp_duration'], fallback: 30),
        estimatedStartTime:
            DateTime.tryParse(map['estimated_start_time']?.toString() ?? '')?.toUtc() ??
                DateTime.now().toUtc(),
        checkinQrToken: (map['checkin_qr_token'] as String?)?.trim(),
        expiresAt: DateTime.tryParse(map['expires_at']?.toString() ?? '')?.toUtc(),
        qrisDynamicPayload: (map['qris_dynamic_payload'] as String?)?.trim(),
        serverLatencyMs: map['server_latency_ms'] == null
            ? null
            : _numToDouble(map['server_latency_ms']),
      );

  final String reservationId;
  final String paymentId;
  final String tenantId;
  final String barberId;
  final String barberName;
  final int chairNumber;
  final String serviceId;
  final String serviceName;
  final String queueDate;
  final String ticketNumber;
  final String status;
  final String paymentStatus;
  final double baseAmount;
  final int uniqueCode;
  final double expectedAmount;
  final int estimatedDuration;
  final double fuzzyCrispDuration;
  final DateTime estimatedStartTime;
  final String? checkinQrToken;
  final DateTime? expiresAt;
  final String? qrisDynamicPayload;
  final double? serverLatencyMs;
}

class BookingFailure implements Exception {
  const BookingFailure({
    required this.code,
    required this.message,
  });

  factory BookingFailure.fromErrorCode(String? code, {int? statusCode}) {
    final normalized = code?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'tenant_closed' => const BookingFailure(
          code: 'tenant_closed',
          message: 'Barbershop sedang tutup dan belum menerima pesanan online.',
        ),
      'no_available_barber' => const BookingFailure(
          code: 'no_available_barber',
          message: 'Tidak ada kapster aktif pada tanggal ini. Silakan pilih hari atau kapster lain.',
        ),
      'unique_code_exhausted' => const BookingFailure(
          code: 'unique_code_exhausted',
          message: 'Slot pembayaran unik sedang penuh. Coba beberapa menit lagi.',
        ),
      'invalid_tenant_qris' => const BookingFailure(
          code: 'invalid_tenant_qris',
          message: 'QRIS toko belum dikonfigurasi dengan benar. Pilih metode Transfer Manual.',
        ),
      'past_queue_date_not_allowed' => const BookingFailure(
          code: 'past_queue_date_not_allowed',
          message: 'Tanggal booking tidak boleh di masa lalu.',
        ),
      'invalid_additional_service' => const BookingFailure(
          code: 'invalid_additional_service',
          message: 'Salah satu layanan tambahan tidak tersedia. Muat ulang halaman lalu coba lagi.',
        ),
      'too_many_additional_services' => const BookingFailure(
          code: 'too_many_additional_services',
          message: 'Maksimal 10 layanan tambahan dalam satu transaksi.',
        ),
      'additional_services_too_large' => const BookingFailure(
          code: 'additional_services_too_large',
          message: 'Data layanan tambahan terlalu besar. Kurangi jumlah layanan lalu coba lagi.',
        ),
      'invalid_qris_amount' => const BookingFailure(
          code: 'invalid_qris_amount',
          message: 'Nominal QRIS tidak valid. Pilih metode Transfer Manual atau hubungi kasir.',
        ),
      'resource_not_found' => const BookingFailure(
          code: 'resource_not_found',
          message: 'Barbershop atau layanan sudah tidak aktif. Muat ulang halaman.',
        ),
      'cash_not_allowed_for_online_booking' => const BookingFailure(
          code: 'cash_not_allowed_for_online_booking',
          message: 'Booking online hanya mendukung QRIS atau Transfer Manual.',
        ),
      'invalid_request' => const BookingFailure(
          code: 'invalid_request',
          message: 'Data booking belum lengkap atau tidak valid. Periksa kembali pilihan Anda.',
        ),
      'booking_rpc_failed' => const BookingFailure(
          code: 'booking_rpc_failed',
          message: 'Server sedang sibuk memproses antrean. Silakan coba beberapa saat lagi.',
        ),
      'idempotency_key_conflict' => const BookingFailure(
          code: 'idempotency_key_conflict',
          message: 'Kunci booking sudah dipakai untuk detail pesanan berbeda. Silakan ulangi booking.',
        ),
      'invalid_idempotency_key' => const BookingFailure(
          code: 'invalid_idempotency_key',
          message: 'Kode verifikasi booking tidak valid. Silakan coba kembali.',
        ),
      'preferred_barber_id_required' => const BookingFailure(
          code: 'preferred_barber_id_required',
          message: 'Silakan pilih kapster favorit Anda terlebih dahulu.',
        ),
      'forbidden_walk_in' => const BookingFailure(
          code: 'forbidden_walk_in',
          message: 'Akun Anda tidak memiliki akses untuk membuat booking walk-in di toko ini.',
        ),
      'account_suspended' => const BookingFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
        ),
      'auth_profile_lookup_failed' => const BookingFailure(
          code: 'auth_profile_lookup_failed',
          message: 'Server sedang memeriksa akun Anda. Silakan coba beberapa saat lagi.',
        ),
      'unauthorized' => const BookingFailure(
          code: 'unauthorized',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        ),
      _ when statusCode == 401 => const BookingFailure(
          code: 'unauthorized',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        ),
      _ => const BookingFailure(
          code: 'booking_failed',
          message: 'Gagal membuat antrean. Periksa koneksi internet lalu coba lagi.',
        ),
    };
  }

  final String code;
  final String message;

  @override
  String toString() => 'BookingFailure($code): $message';
}
