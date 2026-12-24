import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _parseNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double _parseDouble(Object? raw, {double fallback = 0}) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

double? _parseNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
}

String _parseString(Object? raw, {String fallback = ''}) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

String? _parseNullableString(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is DateTime) return raw.toUtc();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
  return null;
}

List<String> _parseStringList(Object? raw) {
  if (raw is! List) return const [];
  final result = <String>[];
  for (final item in raw) {
    if (item is String) {
      final clean = sanitizeNoteText(item, maxChars: 120);
      if (clean.isNotEmpty) result.add(clean);
    } else if (item is Map) {
      final name = item['name'];
      if (name is String) {
        final clean = sanitizeNoteText(name, maxChars: 120);
        if (clean.isNotEmpty) result.add(clean);
      }
    }
  }
  return List<String>.unmodifiable(result);
}

String formatChairStopwatch(Duration elapsed) {
  final safeSeconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

String? _formatBreakReasonLabel(String? code) => switch (code) {
      'shalat' => 'Shalat',
      'makan' => 'Makan',
      'istirahat' => 'Istirahat',
      'urusan_toko' => 'Urusan Toko',
      _ => null,
    };

@immutable
class BarbermanChairProfile {
  const BarbermanChairProfile({
    required this.id,
    required this.name,
    required this.chairNumber,
    required this.isOnDuty,
    required this.isActive,
    required this.isReserveChair,
    required this.speedVal,
    this.breakReason,
    this.breakStartedAt,
    this.avatarUrl,
  });

  factory BarbermanChairProfile.fromMap(Map<String, dynamic> map) => BarbermanChairProfile(
        id: _parseString(map['id']),
        name: _parseString(map['name'], fallback: 'Kapster'),
        chairNumber: _parseInt(map['chair_number'], fallback: 1),
        isOnDuty: map['is_on_duty'] == true,
        isActive: map['is_active'] != false,
        isReserveChair: map['is_reserve_chair'] == true,
        speedVal: _parseDouble(map['speed_val'], fallback: 27.5),
        breakReason: _parseNullableString(map['break_reason']),
        breakStartedAt: _parseDateTime(map['break_started_at']),
        avatarUrl: _parseNullableString(map['avatar_url']),
      );

  final String id;
  final String name;
  final int chairNumber;
  final bool isOnDuty;
  final bool isActive;
  final bool isReserveChair;
  final double speedVal;
  final String? breakReason;
  final DateTime? breakStartedAt;
  final String? avatarUrl;

  String? get breakReasonLabel => _formatBreakReasonLabel(breakReason);
  String get chairLabel => 'KURSI #${chairNumber.toString().padLeft(2, '0')}';

  BarbermanChairProfile copyWith({
    bool? isOnDuty,
    bool? isActive,
    String? breakReason,
    bool clearBreak = false,
    DateTime? breakStartedAt,
    String? avatarUrl,
  }) =>
      BarbermanChairProfile(
        id: id,
        name: name,
        chairNumber: chairNumber,
        isOnDuty: isOnDuty ?? this.isOnDuty,
        isActive: isActive ?? this.isActive,
        isReserveChair: isReserveChair,
        speedVal: speedVal,
        breakReason: clearBreak ? null : (breakReason ?? this.breakReason),
        breakStartedAt: clearBreak ? null : (breakStartedAt ?? this.breakStartedAt),
        avatarUrl: avatarUrl ?? this.avatarUrl,
      );
}

@immutable
class BarbermanChairSummary {
  const BarbermanChairSummary({
    required this.completedToday,
    required this.actionableQueueCount,
    required this.waitingCheckInCount,
    this.avgActualDurationMin,
  });

  factory BarbermanChairSummary.fromMap(Map<String, dynamic> map) => BarbermanChairSummary(
        completedToday: _parseInt(map['completed_today']),
        actionableQueueCount: _parseInt(map['actionable_queue_count']),
        waitingCheckInCount: _parseInt(map['waiting_checkin_count']),
        avgActualDurationMin: _parseNullableDouble(map['avg_actual_duration_min']),
      );

  final int completedToday;
  final int actionableQueueCount;
  final int waitingCheckInCount;
  final double? avgActualDurationMin;

  String get avgDurationLabel {
    final avg = avgActualDurationMin;
    if (avg == null || !avg.isFinite || avg <= 0) return '-- mnt';
    return '${avg.round()} mnt';
  }
}

@immutable
class BarbermanQueueItem {
  const BarbermanQueueItem({
    required this.id,
    required this.ticketNumber,
    required this.queueDate,
    required this.bookingType,
    required this.isSmartDispatch,
    required this.status,
    required this.customerName,
    required this.serviceId,
    required this.serviceName,
    required this.additionalServiceNames,
    required this.estimatedDuration,
    required this.fuzzyCrispDuration,
    required this.estimatedStartTime,
    required this.callCount,
    this.notes,
    this.arrivedAt,
    this.actualStartTime,
    this.actualEndTime,
    this.actualDurationSeconds,
    this.actualDuration,
    this.lastCalledAt,
  });

  factory BarbermanQueueItem.fromMap(Map<String, dynamic> map) => BarbermanQueueItem(
        id: _parseString(map['id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        queueDate: _parseString(map['queue_date']),
        bookingType: _parseString(map['booking_type'], fallback: 'online'),
        isSmartDispatch: map['is_smart_dispatch'] == true,
        status: _parseString(map['status'], fallback: 'waiting'),
        customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
        notes: _parseNullableString(map['notes']),
        serviceId: _parseString(map['service_id']),
        serviceName: _parseString(map['service_name'], fallback: 'Layanan'),
        additionalServiceNames: _parseStringList(map['additional_service_names']),
        estimatedDuration: _parseInt(map['estimated_duration'], fallback: 30).clamp(1, 600),
        fuzzyCrispDuration: _parseDouble(map['fuzzy_crisp_duration']),
        estimatedStartTime:
            _parseDateTime(map['estimated_start_time']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        arrivedAt: _parseDateTime(map['arrived_at']),
        actualStartTime: _parseDateTime(map['actual_start_time']),
        actualEndTime: _parseDateTime(map['actual_end_time']),
        actualDurationSeconds: _parseNullableInt(map['actual_duration_seconds']),
        actualDuration: _parseNullableDouble(map['actual_duration']),
        lastCalledAt: _parseDateTime(map['last_called_at']),
        callCount: _parseInt(map['call_count']).clamp(0, 99),
      );

  static const int maxCallsPerReservation = 5;
  static const int callCooldownSeconds = 60;

  final String id;
  final String ticketNumber;
  final String queueDate;
  final String bookingType;
  final bool isSmartDispatch;
  final String status;
  final String customerName;
  final String? notes;
  final String serviceId;
  final String serviceName;
  final List<String> additionalServiceNames;
  final int estimatedDuration;
  final double fuzzyCrispDuration;
  final DateTime estimatedStartTime;
  final DateTime? arrivedAt;
  final DateTime? actualStartTime;
  final DateTime? actualEndTime;
  final int? actualDurationSeconds;
  final double? actualDuration;
  final DateTime? lastCalledAt;
  final int callCount;

  bool get isWalkIn => bookingType == 'walk_in';
  bool get isInService => status == 'in_service';
  bool get isCheckedIn => status == 'checked_in';
  bool get isOnHold => status == 'on_hold';
  bool get isWaitingCheckIn => status == 'waiting';
  bool get isCallLimitReached => callCount >= maxCallsPerReservation;

  String get displayTicketNumber => ticketNumber.startsWith('#') ? ticketNumber : '#$ticketNumber';

  String get bookingTypeLabel => isWalkIn ? 'Walk-In' : 'Online';

  String get serviceDisplayLabel {
    if (additionalServiceNames.isEmpty) return serviceName;
    return '$serviceName + ${additionalServiceNames.join(' + ')}';
  }

  int get targetFuzzyMinutes {
    if (fuzzyCrispDuration.isFinite && fuzzyCrispDuration > 0) {
      return fuzzyCrispDuration.round().clamp(1, 600);
    }
    return estimatedDuration.clamp(1, 600);
  }

  double get _targetSeconds {
    final baseMinutes = (fuzzyCrispDuration.isFinite && fuzzyCrispDuration > 0)
        ? fuzzyCrispDuration
        : estimatedDuration.toDouble();
    final seconds = baseMinutes * 60.0;
    return seconds < 60.0 ? 60.0 : seconds;
  }

  Duration elapsedDurationAt(DateTime nowUtc) {
    final start = actualStartTime;
    if (start == null) return Duration.zero;
    final diff = nowUtc.toUtc().difference(start.toUtc());
    return diff.isNegative ? Duration.zero : diff;
  }

  double progressRatioAt(DateTime nowUtc) {
    final elapsedSeconds = elapsedDurationAt(nowUtc).inSeconds;
    return elapsedSeconds / _targetSeconds;
  }

  int remainingCallCooldownSeconds(DateTime nowUtc, {int cooldownSeconds = callCooldownSeconds}) {
    final last = lastCalledAt;
    if (last == null || cooldownSeconds <= 0) return 0;
    final diffSeconds = nowUtc.toUtc().difference(last.toUtc()).inSeconds;
    if (diffSeconds < 0) return cooldownSeconds;
    final remaining = cooldownSeconds - diffSeconds;
    return remaining > 0 ? remaining : 0;
  }

  BarbermanQueueItem copyWith({
    DateTime? lastCalledAt,
    int? callCount,
  }) =>
      BarbermanQueueItem(
        id: id,
        ticketNumber: ticketNumber,
        queueDate: queueDate,
        bookingType: bookingType,
        isSmartDispatch: isSmartDispatch,
        status: status,
        customerName: customerName,
        notes: notes,
        serviceId: serviceId,
        serviceName: serviceName,
        additionalServiceNames: additionalServiceNames,
        estimatedDuration: estimatedDuration,
        fuzzyCrispDuration: fuzzyCrispDuration,
        estimatedStartTime: estimatedStartTime,
        arrivedAt: arrivedAt,
        actualStartTime: actualStartTime,
        actualEndTime: actualEndTime,
        actualDurationSeconds: actualDurationSeconds,
        actualDuration: actualDuration,
        lastCalledAt: lastCalledAt ?? this.lastCalledAt,
        callCount: callCount ?? this.callCount,
      );
}

@immutable
class BarbermanChairConsole {
  const BarbermanChairConsole({
    required this.tenantId,
    required this.tenantName,
    required this.tenantIsOpen,
    required this.tenantIsActive,
    required this.todayWib,
    required this.serverNow,
    required this.barber,
    required this.summary,
    required this.upcomingQueue,
    this.activeReservation,
    this.isRealtimeConnected = false,
  });

  factory BarbermanChairConsole.fromMap(
    Map<String, dynamic> map, {
    bool isRealtimeConnected = false,
  }) {
    final rawBarber = map['barber'];
    final rawSummary = map['summary'];
    final rawActive = map['active_reservation'];
    final rawUpcoming = map['upcoming_queue'];

    final barberMap = rawBarber is Map<String, dynamic>
        ? rawBarber
        : (rawBarber is Map ? Map<String, dynamic>.from(rawBarber) : const <String, dynamic>{});
    final summaryMap = rawSummary is Map<String, dynamic>
        ? rawSummary
        : (rawSummary is Map ? Map<String, dynamic>.from(rawSummary) : const <String, dynamic>{});
    final activeItem = rawActive is Map<String, dynamic>
        ? BarbermanQueueItem.fromMap(rawActive)
        : (rawActive is Map
            ? BarbermanQueueItem.fromMap(Map<String, dynamic>.from(rawActive))
            : null);

    final upcoming = <BarbermanQueueItem>[];
    if (rawUpcoming is List) {
      for (final elem in rawUpcoming) {
        if (elem is Map<String, dynamic>) {
          upcoming.add(BarbermanQueueItem.fromMap(elem));
        } else if (elem is Map) {
          upcoming.add(BarbermanQueueItem.fromMap(Map<String, dynamic>.from(elem)));
        }
      }
    }

    return BarbermanChairConsole(
      tenantId: _parseString(map['tenant_id']),
      tenantName: _parseString(map['tenant_name'], fallback: 'Barbershop'),
      tenantIsOpen: map['tenant_is_open'] != false,
      tenantIsActive: map['tenant_is_active'] != false,
      todayWib: _parseString(map['today_wib']),
      serverNow: _parseDateTime(map['server_now']) ?? DateTime.now().toUtc(),
      barber: BarbermanChairProfile.fromMap(barberMap),
      summary: BarbermanChairSummary.fromMap(summaryMap),
      activeReservation: activeItem,
      upcomingQueue: List<BarbermanQueueItem>.unmodifiable(upcoming),
      isRealtimeConnected: isRealtimeConnected,
    );
  }

  final String tenantId;
  final String tenantName;
  final bool tenantIsOpen;
  final bool tenantIsActive;
  final String todayWib;
  final DateTime serverNow;
  final BarbermanChairProfile barber;
  final BarbermanChairSummary summary;
  final BarbermanQueueItem? activeReservation;
  final List<BarbermanQueueItem> upcomingQueue;
  final bool isRealtimeConnected;

  List<BarbermanQueueItem> get checkedInQueue =>
      upcomingQueue.where((q) => q.isCheckedIn).toList(growable: false);

  List<BarbermanQueueItem> get onHoldQueue =>
      upcomingQueue.where((q) => q.isOnHold).toList(growable: false);

  List<BarbermanQueueItem> get waitingCheckInQueue =>
      upcomingQueue.where((q) => q.isWaitingCheckIn).toList(growable: false);

  BarbermanQueueItem? get nextReadyReservation =>
      checkedInQueue.isEmpty ? null : checkedInQueue.first;

  List<BarbermanQueueItem> get remainingActionableQueue {
    final heroNextId = activeReservation == null ? nextReadyReservation?.id : null;
    return upcomingQueue
        .where((q) => (q.isCheckedIn || q.isOnHold) && q.id != heroNextId)
        .toList(growable: false);
  }

  bool get hasInService => activeReservation != null;
  bool get canOperate => tenantIsActive && barber.isActive;
  bool get canStartCut => canOperate && barber.isOnDuty && !hasInService;
  bool get isShiftLockActive => barber.isOnDuty && hasInService;

  bool hasActiveCallCooldownAt(DateTime nowUtc) {
    for (final item in upcomingQueue) {
      if ((item.isCheckedIn || item.isOnHold) && item.remainingCallCooldownSeconds(nowUtc) > 0) {
        return true;
      }
    }
    return false;
  }

  BarbermanChairConsole copyWith({
    BarbermanChairProfile? barber,
    bool? isRealtimeConnected,
  }) =>
      BarbermanChairConsole(
        tenantId: tenantId,
        tenantName: tenantName,
        tenantIsOpen: tenantIsOpen,
        tenantIsActive: tenantIsActive,
        todayWib: todayWib,
        serverNow: serverNow,
        barber: barber ?? this.barber,
        summary: summary,
        activeReservation: activeReservation,
        upcomingQueue: upcomingQueue,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class BarbermanCallResult {
  const BarbermanCallResult({
    required this.reservationId,
    required this.ticketNumber,
    required this.customerNotified,
    required this.calledAt,
    required this.callCount,
    required this.cooldownSeconds,
  });

  factory BarbermanCallResult.fromMap(Map<String, dynamic> map) => BarbermanCallResult(
        reservationId: _parseString(map['reservation_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        customerNotified: map['customer_notified'] == true,
        calledAt: _parseDateTime(map['called_at']) ?? DateTime.now().toUtc(),
        callCount: _parseInt(map['call_count'], fallback: 1),
        cooldownSeconds: _parseInt(map['cooldown_seconds'], fallback: 60),
      );

  final String reservationId;
  final String ticketNumber;
  final bool customerNotified;
  final DateTime calledAt;
  final int callCount;
  final int cooldownSeconds;
}

class BarbermanConsoleFailure implements Exception {
  const BarbermanConsoleFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
    this.needsSignOutOption = false,
  });

  factory BarbermanConsoleFailure.invalidTenantId() => const BarbermanConsoleFailure(
        code: 'invalid_tenant_id',
        message: 'Akun kapster belum terhubung ke toko yang valid. Hubungi Pemilik Toko.',
        isAuthBlocked: true,
        needsSignOutOption: true,
      );

  factory BarbermanConsoleFailure.fromError(Object error) {
    if (error is BarbermanConsoleFailure) return error;
    if (error is AuthException) {
      return const BarbermanConsoleFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
        needsSignOutOption: true,
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''} ${error.code ?? ''}'.toLowerCase();
      if (raw.contains('unauthenticated') || error.code == '28000') {
        return const BarbermanConsoleFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
          needsSignOutOption: true,
        );
      }
      if (raw.contains('account_suspended')) {
        return const BarbermanConsoleFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
          needsSignOutOption: true,
        );
      }
      if (raw.contains('forbidden_barberman_access') || raw.contains('forbidden_tenant_access')) {
        return const BarbermanConsoleFailure(
          code: 'forbidden_barberman_access',
          message: 'Halaman ini khusus akun kapster yang terhubung ke toko aktif.',
          isAuthBlocked: true,
          needsSignOutOption: true,
        );
      }
      if (raw.contains('barber_chair_not_linked')) {
        return const BarbermanConsoleFailure(
          code: 'barber_chair_not_linked',
          message: 'Akun Anda belum ditautkan ke kursi kapster oleh Pemilik Toko.',
          needsSignOutOption: true,
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const BarbermanConsoleFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
          needsSignOutOption: true,
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const BarbermanConsoleFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan sementara oleh pengelola platform.',
        );
      }
      if (raw.contains('barber_inactive')) {
        return const BarbermanConsoleFailure(
          code: 'barber_inactive',
          message: 'Kursi kapster Anda sedang dinonaktifkan oleh Pemilik Toko.',
        );
      }
      if (raw.contains('barber_off_duty')) {
        return const BarbermanConsoleFailure(
          code: 'barber_off_duty',
          message: 'Aktifkan shift Anda terlebih dahulu sebelum mulai mencukur.',
        );
      }
      if (raw.contains('barber_has_in_service_queue') ||
          raw.contains('barber_has_active_service')) {
        return const BarbermanConsoleFailure(
          code: 'barber_has_in_service_queue',
          message: 'Selesaikan layanan yang sedang berjalan sebelum mematikan shift.',
        );
      }
      if (raw.contains('reservation_barber_changed')) {
        return const BarbermanConsoleFailure(
          code: 'reservation_barber_changed',
          message: 'Kursi antrean baru saja diubah oleh staf lain. Daftar antrean akan diperbarui.',
        );
      }
      if (raw.contains('barber_already_in_service')) {
        return const BarbermanConsoleFailure(
          code: 'barber_already_in_service',
          message: 'Kursi Anda sedang melayani pelanggan lain.',
        );
      }
      if (raw.contains('cannot_start_future_reservation') ||
          raw.contains('cannot_modify_future_reservation')) {
        return const BarbermanConsoleFailure(
          code: 'future_reservation_blocked',
          message: 'Reservasi untuk tanggal mendatang belum dapat diproses hari ini.',
        );
      }
      if (raw.contains('call_limit_reached')) {
        return const BarbermanConsoleFailure(
          code: 'call_limit_reached',
          message: 'Batas panggilan ulang (5 kali) untuk tiket ini sudah tercapai.',
        );
      }
      if (raw.contains('call_cooldown_active')) {
        return const BarbermanConsoleFailure(
          code: 'call_cooldown_active',
          message: 'Tunggu sebentar sebelum memanggil ulang tamu ini.',
        );
      }
      if (raw.contains('invalid_call_status')) {
        return const BarbermanConsoleFailure(
          code: 'invalid_call_status',
          message: 'Tamu ini tidak dapat dipanggil ulang pada status saat ini.',
        );
      }
      if (raw.contains('invalid_duty_status')) {
        return const BarbermanConsoleFailure(
          code: 'invalid_duty_status',
          message: 'Status shift tidak valid.',
        );
      }
      if (raw.contains('invalid_break_reason')) {
        return const BarbermanConsoleFailure(
          code: 'invalid_break_reason',
          message: 'Alasan jeda tidak valid. Pilih Shalat, Makan, Istirahat, atau Urusan Toko.',
        );
      }
      if (raw.contains('invalid_reservation_id') || raw.contains('reservation not found')) {
        return const BarbermanConsoleFailure(
          code: 'reservation_not_found',
          message: 'Tiket antrean tidak ditemukan pada kursi Anda.',
        );
      }
      if (raw.contains('invalid status transition')) {
        return const BarbermanConsoleFailure(
          code: 'invalid_transition',
          message: 'Status tiket sudah berubah. Daftar antrean akan diperbarui.',
        );
      }
      if (raw.contains('barberman may only start')) {
        return const BarbermanConsoleFailure(
          code: 'forbidden_chair_action',
          message: 'Aksi ini hanya tersedia untuk Kasir atau Pemilik Toko.',
        );
      }
    }
    return const BarbermanConsoleFailure(
      code: 'network_error',
      message: 'Gagal memuat atau menyimpan data kursi. Periksa koneksi lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;
  final bool needsSignOutOption;

  @override
  String toString() => 'BarbermanConsoleFailure($code): $message';
}
