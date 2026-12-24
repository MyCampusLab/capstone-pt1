import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

double _parseDouble(Object? raw, {double fallback = 0}) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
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

final RegExp _qrTokenPattern = RegExp(r'^[A-Za-z0-9_-]{16,128}$');

String generateWalkInGuestName(DateTime nowUtc) {
  final code = ((nowUtc.toUtc().millisecondsSinceEpoch ~/ 100) % 9000) + 1000;
  return 'Walk-in #$code';
}

({String? token, String? errorMessage}) validateScannedCheckInPayload(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) {
    return (token: null, errorMessage: 'Masukkan atau pindai kode QR check-in terlebih dahulu.');
  }
  if (cleaned.startsWith('000201')) {
    return (
      token: null,
      errorMessage: 'Ini kode QRIS pembayaran, bukan QR Check-In H-10 pelanggan.',
    );
  }
  if (!_qrTokenPattern.hasMatch(cleaned)) {
    return (
      token: null,
      errorMessage: 'Format token QR tidak valid. Pastikan memindai QR tiket di aplikasi pelanggan.',
    );
  }
  return (token: cleaned, errorMessage: null);
}

enum LiveQueueStatusFilter {
  live('Live'),
  waiting('Menunggu'),
  completed('Selesai'),
  cancelled('Batal'),
  all('Semua');

  const LiveQueueStatusFilter(this.label);

  final String label;

  bool matches(LiveQueueItem item) => switch (this) {
        LiveQueueStatusFilter.live =>
          item.status == 'in_service' || item.status == 'checked_in' || item.status == 'on_hold',
        LiveQueueStatusFilter.waiting =>
          item.status == 'waiting' || item.status == 'cancellation_requested',
        LiveQueueStatusFilter.completed => item.status == 'completed',
        LiveQueueStatusFilter.cancelled => item.status == 'cancelled',
        LiveQueueStatusFilter.all => true,
      };
}

const List<({String code, String label})> kBarberBreakReasons = [
  (code: 'shalat', label: 'Shalat'),
  (code: 'makan', label: 'Makan'),
  (code: 'istirahat', label: 'Istirahat'),
  (code: 'urusan_toko', label: 'Urusan Toko'),
];

String? formatBarberBreakReason(String? code) => switch (code) {
      'shalat' => 'Shalat',
      'makan' => 'Makan',
      'istirahat' => 'Istirahat',
      'urusan_toko' => 'Urusan Toko',
      _ => null,
    };

@immutable
class LiveQueueBarber {
  const LiveQueueBarber({
    required this.id,
    required this.name,
    required this.chairNumber,
    required this.isOnDuty,
    required this.isReserveChair,
    required this.speedVal,
    this.breakReason,
    this.breakStartedAt,
    this.avatarUrl,
  });

  factory LiveQueueBarber.fromMap(Map<String, dynamic> map) => LiveQueueBarber(
        id: _parseString(map['id']),
        name: _parseString(map['name'], fallback: 'Kapster'),
        chairNumber: _parseInt(map['chair_number'], fallback: 1),
        isOnDuty: map['is_on_duty'] == true,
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
  final bool isReserveChair;
  final double speedVal;
  final String? breakReason;
  final DateTime? breakStartedAt;
  final String? avatarUrl;

  String? get breakReasonLabel => formatBarberBreakReason(breakReason);

  String get chipLabel {
    final base = 'Kursi #$chairNumber · $name';
    if (isReserveChair) return '$base (Cadangan)';
    if (!isOnDuty) {
      final reason = breakReasonLabel;
      return reason == null ? '$base (Off)' : '$base (Jeda: $reason)';
    }
    return base;
  }
}

@immutable
class LiveQueueItem {
  const LiveQueueItem({
    required this.id,
    required this.tenantId,
    required this.ticketNumber,
    required this.queueDate,
    required this.bookingType,
    required this.isSmartDispatch,
    required this.status,
    required this.customerName,
    required this.barberId,
    required this.serviceId,
    required this.chargedPrice,
    required this.estimatedDuration,
    required this.estimatedStartTime,
    this.customerPhone,
    this.notes,
    this.barberName,
    this.chairNumber,
    this.serviceName,
    this.additionalServiceNames = const [],
    this.arrivedAt,
    this.actualStartTime,
    this.actualEndTime,
    this.actualDurationSeconds,
    this.actualDuration,
    this.cancellationReason,
    this.createdAt,
    this.updatedAt,
    this.paymentId,
    this.paymentMethod,
    this.paymentStatus,
    this.paymentAmount,
    this.paymentExpiresAt,
  });

  factory LiveQueueItem.fromMap(Map<String, dynamic> map) {
    final rawAddons = map['additional_services'];
    final addonNames = <String>[];
    if (rawAddons is List) {
      for (final item in rawAddons) {
        if (item is Map) {
          final name = _parseNullableString(item['name']);
          if (name != null) addonNames.add(name);
        }
      }
    }
    return LiveQueueItem(
      id: _parseString(map['id']),
      tenantId: _parseString(map['tenant_id']),
      ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
      queueDate: _parseString(map['queue_date']),
      bookingType: _parseString(map['booking_type'], fallback: 'online'),
      isSmartDispatch: map['is_smart_dispatch'] == true,
      status: _parseString(map['status'], fallback: 'waiting'),
      customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
      customerPhone: _parseNullableString(map['customer_phone']),
      notes: _parseNullableString(map['notes']),
      barberId: _parseString(map['barber_id']),
      barberName: _parseNullableString(map['barber_name']),
      chairNumber: map['chair_number'] == null ? null : _parseInt(map['chair_number']),
      serviceId: _parseString(map['service_id']),
      serviceName: _parseNullableString(map['service_name']),
      additionalServiceNames: List<String>.unmodifiable(addonNames),
      chargedPrice: _parseDouble(map['charged_price']),
      estimatedDuration: _parseInt(map['estimated_duration'], fallback: 30),
      estimatedStartTime: _parseDateTime(map['estimated_start_time']) ?? DateTime.now().toUtc(),
      arrivedAt: _parseDateTime(map['arrived_at']),
      actualStartTime: _parseDateTime(map['actual_start_time']),
      actualEndTime: _parseDateTime(map['actual_end_time']),
      actualDurationSeconds: map['actual_duration_seconds'] == null
          ? null
          : _parseInt(map['actual_duration_seconds']),
      actualDuration:
          map['actual_duration'] == null ? null : _parseDouble(map['actual_duration']),
      cancellationReason: _parseNullableString(map['cancellation_reason']),
      createdAt: _parseDateTime(map['created_at']),
      updatedAt: _parseDateTime(map['updated_at']),
      paymentId: _parseNullableString(map['payment_id']),
      paymentMethod: _parseNullableString(map['payment_method']),
      paymentStatus: _parseNullableString(map['payment_status']),
      paymentAmount: map['payment_amount'] == null ? null : _parseDouble(map['payment_amount']),
      paymentExpiresAt: _parseDateTime(map['payment_expires_at']),
    );
  }

  final String id;
  final String tenantId;
  final String ticketNumber;
  final String queueDate;
  final String bookingType;
  final bool isSmartDispatch;
  final String status;
  final String customerName;
  final String? customerPhone;
  final String? notes;
  final String barberId;
  final String? barberName;
  final int? chairNumber;
  final String serviceId;
  final String? serviceName;
  final List<String> additionalServiceNames;
  final double chargedPrice;
  final int estimatedDuration;
  final DateTime estimatedStartTime;
  final DateTime? arrivedAt;
  final DateTime? actualStartTime;
  final DateTime? actualEndTime;
  final int? actualDurationSeconds;
  final double? actualDuration;
  final String? cancellationReason;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? paymentId;
  final String? paymentMethod;
  final String? paymentStatus;
  final double? paymentAmount;
  final DateTime? paymentExpiresAt;

  bool get isWalkIn => bookingType == 'walk_in';
  bool get hasArrived => arrivedAt != null;
  bool get isInService => status == 'in_service';
  bool get isWalkInUnpaid =>
      isWalkIn && paymentStatus != null && paymentStatus != 'verified' && paymentStatus != 'expired' && paymentStatus != 'refunded';
  bool get isUnpaidPayAtShop =>
      (isWalkIn || paymentMethod == 'cash') &&
      paymentStatus != null &&
      paymentStatus != 'verified' &&
      paymentStatus != 'expired' &&
      paymentStatus != 'refunded';
  bool get hasPendingProof => paymentStatus == 'proof_submitted';

  String get serviceSummary {
    final main = serviceName ?? 'Layanan';
    if (additionalServiceNames.isEmpty) return main;
    return '$main + ${additionalServiceNames.join(', ')}';
  }

  String get barberLabel {
    final name = barberName ?? 'Kapster';
    if (chairNumber == null) return name;
    return 'Kursi #$chairNumber · $name';
  }

  String get statusLabel => switch (status) {
        'in_service' => 'Sedang Dilayani',
        'checked_in' => 'Siap / Terjadwal',
        'on_hold' => 'Ditunda',
        'waiting' => hasPendingProof ? 'Perlu Verifikasi' : 'Belum Bayar',
        'cancellation_requested' => 'Minta Batal',
        'completed' => 'Selesai',
        'cancelled' => 'Dibatalkan',
        _ => status,
      };

  String get paymentMethodLabel => switch (paymentMethod) {
        'cash' => 'Tunai',
        'qris' => 'QRIS',
        'transfer_manual' => 'Transfer Manual',
        _ => '-',
      };

  String get paymentStatusLabel => switch (paymentStatus) {
        'verified' => 'Lunas',
        'proof_submitted' => 'Bukti Masuk',
        'rejected' => 'Bukti Ditolak',
        'pending' => 'Menunggu Bayar',
        'expired' => 'Kedaluwarsa',
        'refunded' => 'Refund',
        _ => '-',
      };

  Duration elapsedDurationAt(DateTime nowUtc) {
    final start = actualStartTime;
    if (start == null) return Duration.zero;
    final end = actualEndTime ?? nowUtc.toUtc();
    final diff = end.difference(start);
    return diff.isNegative ? Duration.zero : diff;
  }

  String formattedStopwatchAt(DateTime nowUtc) {
    final elapsed = status == 'completed' && actualDurationSeconds != null
        ? Duration(seconds: actualDurationSeconds!)
        : elapsedDurationAt(nowUtc);
    final totalMinutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds % 60;
    return '${totalMinutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedStartWib => formatTimeWib(estimatedStartTime);
}

@immutable
class LiveQueueBoard {
  const LiveQueueBoard({
    required this.tenantId,
    required this.tenantName,
    required this.tenantIsOpen,
    required this.tenantIsActive,
    required this.queueDate,
    required this.serverNow,
    required this.barbers,
    required this.items,
    int? totalCount,
    this.isRealtimeConnected = false,
  }) : _totalCount = totalCount;

  factory LiveQueueBoard.fromMap(Map<String, dynamic> map) {
    final rawBarbers = map['barbers'];
    final barbers = <LiveQueueBarber>[];
    if (rawBarbers is List) {
      for (final row in rawBarbers) {
        if (row is Map<String, dynamic>) {
          barbers.add(LiveQueueBarber.fromMap(row));
        } else if (row is Map) {
          barbers.add(LiveQueueBarber.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    final rawItems = map['items'];
    final items = <LiveQueueItem>[];
    if (rawItems is List) {
      for (final row in rawItems) {
        if (row is Map<String, dynamic>) {
          items.add(LiveQueueItem.fromMap(row));
        } else if (row is Map) {
          items.add(LiveQueueItem.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    return LiveQueueBoard(
      tenantId: _parseString(map['tenant_id']),
      tenantName: _parseString(map['tenant_name'], fallback: 'Barbershop'),
      tenantIsOpen: map['tenant_is_open'] == true,
      tenantIsActive: map['tenant_is_active'] != false,
      queueDate: _parseString(map['queue_date']),
      serverNow: _parseDateTime(map['server_now']) ?? DateTime.now().toUtc(),
      barbers: List<LiveQueueBarber>.unmodifiable(barbers),
      items: List<LiveQueueItem>.unmodifiable(items),
      totalCount: map['total_count'] == null ? null : _parseInt(map['total_count']),
    );
  }

  final String tenantId;
  final String tenantName;
  final bool tenantIsOpen;
  final bool tenantIsActive;
  final String queueDate;
  final DateTime serverNow;
  final List<LiveQueueBarber> barbers;
  final List<LiveQueueItem> items;
  final int? _totalCount;
  final bool isRealtimeConnected;

  int get totalCount => _totalCount ?? items.length;
  bool get hasAnyInService => items.any((item) => item.isInService);

  int countForStatus(LiveQueueStatusFilter filter) {
    if (filter == LiveQueueStatusFilter.all) return items.length;
    var count = 0;
    for (final item in items) {
      if (filter.matches(item)) count++;
    }
    return count;
  }

  List<LiveQueueItem> filteredItems({
    required LiveQueueStatusFilter statusFilter,
    String? barberId,
  }) =>
      items.where((item) {
        if (!statusFilter.matches(item)) return false;
        if (barberId != null && barberId.isNotEmpty && item.barberId != barberId) {
          return false;
        }
        return true;
      }).toList(growable: false);

  bool hasActiveInServiceForBarber(
    String barberId, {
    String? excludingReservationId,
  }) =>
      items.any(
        (item) =>
            item.barberId == barberId &&
            item.status == 'in_service' &&
            item.id != excludingReservationId,
      );

  LiveQueueBoard copyWith({
    bool? isRealtimeConnected,
  }) =>
      LiveQueueBoard(
        tenantId: tenantId,
        tenantName: tenantName,
        tenantIsOpen: tenantIsOpen,
        tenantIsActive: tenantIsActive,
        queueDate: queueDate,
        serverNow: serverNow,
        barbers: barbers,
        items: items,
        totalCount: _totalCount,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PhysicalCheckInResult {
  const PhysicalCheckInResult({
    required this.reservationId,
    required this.tenantId,
    required this.ticketNumber,
    required this.customerName,
    required this.status,
    required this.alreadyCheckedIn,
    this.barberName,
    this.chairNumber,
    this.serviceName,
    this.arrivedAt,
  });

  factory PhysicalCheckInResult.fromMap(Map<String, dynamic> map) => PhysicalCheckInResult(
        reservationId: _parseString(map['reservation_id']),
        tenantId: _parseString(map['tenant_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
        barberName: _parseNullableString(map['barber_name']),
        chairNumber: map['chair_number'] == null ? null : _parseInt(map['chair_number']),
        serviceName: _parseNullableString(map['service_name']),
        status: _parseString(map['status'], fallback: 'checked_in'),
        arrivedAt: _parseDateTime(map['arrived_at']),
        alreadyCheckedIn: map['already_checked_in'] == true,
      );

  final String reservationId;
  final String tenantId;
  final String ticketNumber;
  final String customerName;
  final String? barberName;
  final int? chairNumber;
  final String? serviceName;
  final String status;
  final DateTime? arrivedAt;
  final bool alreadyCheckedIn;

  String get chairLabel {
    final name = barberName ?? 'Kapster';
    if (chairNumber == null) return name;
    return 'Kursi #$chairNumber · $name';
  }
}

@immutable
class PosCheckoutResult {
  const PosCheckoutResult({
    required this.reservationId,
    required this.ticketNumber,
    required this.status,
    required this.paymentId,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.amount,
    this.actualDuration,
  });

  factory PosCheckoutResult.fromMap(Map<String, dynamic> map) => PosCheckoutResult(
        reservationId: _parseString(map['reservation_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        status: _parseString(map['status'], fallback: 'completed'),
        paymentId: _parseString(map['payment_id']),
        paymentMethod: _parseString(map['payment_method'], fallback: 'cash'),
        paymentStatus: _parseString(map['payment_status'], fallback: 'verified'),
        amount: _parseDouble(map['amount']),
        actualDuration:
            map['actual_duration'] == null ? null : _parseDouble(map['actual_duration']),
      );

  final String reservationId;
  final String ticketNumber;
  final String status;
  final String paymentId;
  final String paymentMethod;
  final String paymentStatus;
  final double amount;
  final double? actualDuration;
}

@immutable
class PartnerQueueFailure implements Exception {
  const PartnerQueueFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerQueueFailure.invalidTenantId() => const PartnerQueueFailure(
        code: 'invalid_tenant_id',
        message: 'Akun mitra belum terhubung ke toko yang valid.',
        isAuthBlocked: true,
      );

  factory PartnerQueueFailure.fromError(Object error) {
    if (error is PartnerQueueFailure) return error;
    if (error is AuthException) {
      return const PartnerQueueFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerQueueFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerQueueFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_tenant_access') ||
          raw.contains('forbidden to check in') ||
          raw.contains('barberman may only')) {
        return const PartnerQueueFailure(
          code: 'forbidden_tenant_access',
          message: 'Tiket ini bukan milik toko Anda atau akses tidak diizinkan.',
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const PartnerQueueFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan oleh pengelola platform.',
        );
      }
      if (raw.contains('invalid_tenant_id')) {
        return PartnerQueueFailure.invalidTenantId();
      }
      if (raw.contains('invalid_qr_token')) {
        return const PartnerQueueFailure(
          code: 'invalid_qr_token',
          message: 'Format kode QR check-in tidak valid.',
        );
      }
      if (raw.contains('qr_token_not_found')) {
        return const PartnerQueueFailure(
          code: 'qr_token_not_found',
          message: 'Token QR tidak ditemukan. Pastikan pelanggan menunjukkan tiket aktif.',
        );
      }
      if (raw.contains('payment_not_verified')) {
        return const PartnerQueueFailure(
          code: 'payment_not_verified',
          message: 'Pembayaran tiket ini belum lunas. Verifikasi bayar terlebih dahulu.',
        );
      }
      if (raw.contains('checkin_wrong_date')) {
        return const PartnerQueueFailure(
          code: 'checkin_wrong_date',
          message: 'Tiket ini bukan untuk jadwal hari ini atau kemarin.',
        );
      }
      if (raw.contains('not eligible for physical check-in')) {
        return const PartnerQueueFailure(
          code: 'checkin_ineligible',
          message: 'Status tiket ini sudah tidak dapat melakukan check-in.',
        );
      }
      if (raw.contains('barber_already_in_service')) {
        return const PartnerQueueFailure(
          code: 'barber_already_in_service',
          message: 'Kursi kapster ini sedang melayani tamu lain. Selesaikan dulu sebelum memulai.',
        );
      }
      if (raw.contains('barber_has_active_service') ||
          raw.contains('barber_has_in_service_queue')) {
        return const PartnerQueueFailure(
          code: 'barber_has_active_service',
          message: 'Kursi masih melayani tamu aktif. Selesaikan layanan sebelum jeda.',
        );
      }
      if (raw.contains('invalid_break_reason')) {
        return const PartnerQueueFailure(
          code: 'invalid_break_reason',
          message: 'Alasan jeda tidak valid. Pilih Shalat, Makan, Istirahat, atau Urusan Toko.',
        );
      }
      if (raw.contains('invalid_payment_method')) {
        return const PartnerQueueFailure(
          code: 'invalid_payment_method',
          message: 'Metode pembayaran tidak valid.',
        );
      }
      if (raw.contains('invalid_reservation_status')) {
        return const PartnerQueueFailure(
          code: 'invalid_reservation_status',
          message: 'Status antrean belum siap untuk penyelesaian kasir.',
        );
      }
      if (raw.contains('barber_not_found')) {
        return const PartnerQueueFailure(
          code: 'barber_not_found',
          message: 'Kursi kapster tidak ditemukan.',
        );
      }
      if (raw.contains('barber_inactive')) {
        return const PartnerQueueFailure(
          code: 'barber_inactive',
          message: 'Kursi kapster sedang nonaktif.',
        );
      }
      if (raw.contains('cannot_start_future_reservation')) {
        return const PartnerQueueFailure(
          code: 'cannot_start_future_reservation',
          message: 'Antrean tanggal mendatang belum dapat dimulai hari ini.',
        );
      }
      if (raw.contains('cancellation_reason_required')) {
        return const PartnerQueueFailure(
          code: 'cancellation_reason_required',
          message: 'Alasan pembatalan wajib diisi minimal 3 karakter.',
        );
      }
      if (raw.contains('payment_proof_pending_review')) {
        return const PartnerQueueFailure(
          code: 'payment_proof_pending_review',
          message: 'Pelanggan sudah mengunggah bukti transfer. Tinjau di menu Verifikasi Bayar dulu.',
        );
      }
      if (raw.contains('verified_online_requires_refund')) {
        return const PartnerQueueFailure(
          code: 'verified_online_requires_refund',
          message: 'Tiket online yang sudah lunas wajib melalui tombol Ajukan Batal / Refund.',
        );
      }
      if (raw.contains('invalid_note')) {
        return const PartnerQueueFailure(
          code: 'invalid_note',
          message: 'Catatan terlalu panjang. Maksimal 300 karakter.',
        );
      }
      if (raw.contains('invalid_payment_state')) {
        return const PartnerQueueFailure(
          code: 'invalid_payment_state',
          message: 'Status pembayaran tiket ini tidak dapat diverifikasi ulang.',
        );
      }
      if (raw.contains('payment_not_found')) {
        return const PartnerQueueFailure(
          code: 'payment_not_found',
          message: 'Data pembayaran tiket tidak ditemukan.',
        );
      }
      if (raw.contains('reservation_not_waiting')) {
        return const PartnerQueueFailure(
          code: 'reservation_not_waiting',
          message: 'Status tiket sudah berubah. Muat ulang papan antrean.',
        );
      }
      if (raw.contains('reservation not found')) {
        return const PartnerQueueFailure(
          code: 'reservation_not_found',
          message: 'Antrean tidak ditemukan atau bukan milik toko Anda.',
        );
      }
      if (raw.contains('invalid status transition')) {
        return const PartnerQueueFailure(
          code: 'invalid_transition',
          message: 'Perubahan status tidak sesuai urutan antrean terbaru. Muat ulang papan.',
        );
      }
      if (raw.contains('payment_already_verified')) {
        return const PartnerQueueFailure(
          code: 'payment_already_verified',
          message: 'Pembayaran tiket ini sudah berstatus lunas.',
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const PartnerQueueFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerQueueFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin untuk melakukan aksi ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerQueueFailure(
      code: 'queue_operation_failed',
      message: 'Gagal memproses antrean. Periksa koneksi internet lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  @override
  String toString() => 'PartnerQueueFailure($code): $message';
}
