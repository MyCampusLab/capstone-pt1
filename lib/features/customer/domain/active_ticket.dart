import 'package:flutter/foundation.dart';

enum CheckInUrgency {
  awaitingPayment,
  paymentVerification,
  cancellationPending,
  upcoming,
  checkInNow,
  alreadyCheckedIn,
  lateHold,
}

DateTime? _parseDate(Object? value) {
  if (value is DateTime) return value.toUtc();
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim())?.toUtc();
  }
  return null;
}

int _parseInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

@immutable
class ActiveTicket {
  const ActiveTicket({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.ticketNumber,
    required this.status,
    required this.barberName,
    required this.chairNumber,
    required this.serviceName,
    required this.estimatedDuration,
    required this.estimatedStartTime,
    this.arrivedAt,
    this.expiresAt,
    this.paymentStatus,
  });

  factory ActiveTicket.fromMap(Map<String, dynamic> map) => ActiveTicket(
        id: map['id']?.toString() ?? '',
        tenantId: map['tenant_id']?.toString() ?? '',
        tenantName: (map['tenant_name'] as String?)?.trim() ?? 'Barbershop',
        ticketNumber: (map['ticket_number'] as String?)?.trim() ?? '-',
        status: (map['status'] as String?)?.trim() ?? 'waiting',
        barberName: (map['barber_name'] as String?)?.trim() ?? 'Kapster',
        chairNumber: _parseInt(map['chair_number'], fallback: 1),
        serviceName: (map['service_name'] as String?)?.trim() ?? 'Layanan',
        estimatedDuration: _parseInt(map['estimated_duration'], fallback: 30),
        estimatedStartTime:
            _parseDate(map['estimated_start_time']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        arrivedAt: _parseDate(map['arrived_at']),
        expiresAt: _parseDate(map['expires_at']),
        paymentStatus: (map['payment_status'] as String?)?.trim(),
      );

  final String id;
  final String tenantId;
  final String tenantName;
  final String ticketNumber;
  final String status;
  final String barberName;
  final int chairNumber;
  final String serviceName;
  final int estimatedDuration;
  final DateTime estimatedStartTime;
  final DateTime? arrivedAt;
  final DateTime? expiresAt;
  final String? paymentStatus;

  static int statusPriority(String status) => switch (status) {
        'in_service' => 0,
        'on_hold' => 1,
        'checked_in' => 2,
        'waiting' => 3,
        'cancellation_requested' => 4,
        _ => 5,
      };

  CheckInUrgency urgencyAt(DateTime now) {
    final nowUtc = now.toUtc();
    final targetUtc = estimatedStartTime.toUtc();
    if (status == 'cancellation_requested') {
      return CheckInUrgency.cancellationPending;
    }
    if (status == 'waiting') {
      if (paymentStatus == 'proof_submitted') {
        return CheckInUrgency.paymentVerification;
      }
      return CheckInUrgency.awaitingPayment;
    }
    if (status == 'in_service' || arrivedAt != null) {
      return CheckInUrgency.alreadyCheckedIn;
    }
    if (status == 'on_hold') return CheckInUrgency.lateHold;
    if (nowUtc.isAfter(targetUtc.add(const Duration(minutes: 10)))) {
      return CheckInUrgency.lateHold;
    }
    if (!nowUtc.isBefore(targetUtc.subtract(const Duration(minutes: 10)))) {
      return CheckInUrgency.checkInNow;
    }
    return CheckInUrgency.upcoming;
  }

  bool get canShowQrCheckIn =>
      status == 'checked_in' || status == 'on_hold' || status == 'in_service';
}
