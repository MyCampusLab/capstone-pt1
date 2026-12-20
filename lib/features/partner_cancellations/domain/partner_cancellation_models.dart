import 'dart:math' as math;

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

@immutable
class PartnerCancellationItem {
  const PartnerCancellationItem({
    required this.reservationId,
    required this.tenantId,
    required this.ticketNumber,
    required this.queueDate,
    required this.bookingType,
    required this.status,
    required this.customerName,
    required this.estimatedDuration,
    required this.estimatedStartTime,
    required this.chargedPrice,
    this.customerId,
    this.preRefundStatus,
    this.customerPhone,
    this.barberName,
    this.chairNumber,
    this.serviceName,
    this.cancellationReason,
    this.refundStatus,
    this.refundAdminFee,
    this.refundAmount,
    this.refundNote,
    this.refundProofPath,
    this.paymentId,
    this.paymentMethod,
    this.paymentStatus,
    this.paymentAmount,
    this.paymentReceivedAmount,
    this.createdAt,
    this.updatedAt,
  });

  factory PartnerCancellationItem.fromMap(Map<String, dynamic> map) => PartnerCancellationItem(
        reservationId: _parseString(map['reservation_id']),
        tenantId: _parseString(map['tenant_id']),
        customerId: _parseNullableString(map['customer_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        queueDate: _parseString(map['queue_date']),
        bookingType: _parseString(map['booking_type'], fallback: 'online'),
        status: _parseString(map['status'], fallback: 'cancellation_requested'),
        preRefundStatus: _parseNullableString(map['pre_refund_status']),
        customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
        customerPhone: _parseNullableString(map['customer_phone']),
        barberName: _parseNullableString(map['barber_name']),
        chairNumber: map['chair_number'] == null ? null : _parseInt(map['chair_number']),
        serviceName: _parseNullableString(map['service_name']),
        estimatedStartTime: _parseDateTime(map['estimated_start_time']) ?? DateTime.now().toUtc(),
        estimatedDuration: _parseInt(map['estimated_duration'], fallback: 30),
        chargedPrice: _parseDouble(map['charged_price']),
        cancellationReason: _parseNullableString(map['cancellation_reason']),
        refundStatus: _parseNullableString(map['refund_status'])?.toLowerCase(),
        refundAdminFee:
            map['refund_admin_fee'] == null ? null : _parseDouble(map['refund_admin_fee']),
        refundAmount: map['refund_amount'] == null ? null : _parseDouble(map['refund_amount']),
        refundNote: _parseNullableString(map['refund_note']),
        refundProofPath: _parseNullableString(map['refund_proof_path']),
        paymentId: _parseNullableString(map['payment_id']),
        paymentMethod: _parseNullableString(map['payment_method']),
        paymentStatus: _parseNullableString(map['payment_status']),
        paymentAmount: map['payment_amount'] == null ? null : _parseDouble(map['payment_amount']),
        paymentReceivedAmount: map['payment_received_amount'] == null
            ? null
            : _parseDouble(map['payment_received_amount']),
        createdAt: _parseDateTime(map['created_at']),
        updatedAt: _parseDateTime(map['updated_at']),
      );

  final String reservationId;
  final String tenantId;
  final String? customerId;
  final String ticketNumber;
  final String queueDate;
  final String bookingType;
  final String status;
  final String? preRefundStatus;
  final String customerName;
  final String? customerPhone;
  final String? barberName;
  final int? chairNumber;
  final String? serviceName;
  final DateTime estimatedStartTime;
  final int estimatedDuration;
  final double chargedPrice;
  final String? cancellationReason;
  final String? refundStatus;
  final double? refundAdminFee;
  final double? refundAmount;
  final String? refundNote;
  final String? refundProofPath;
  final String? paymentId;
  final String? paymentMethod;
  final String? paymentStatus;
  final double? paymentAmount;
  final double? paymentReceivedAmount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  double get effectivePaidAmount => paymentReceivedAmount ?? paymentAmount ?? chargedPrice;
  // Derive pending preview strictly from effectivePaidAmount so math never contradicts.
  double get effectiveAdminFee =>
      isPending ? (effectivePaidAmount * 0.10).roundToDouble() : (refundAdminFee ?? (effectivePaidAmount * 0.10).roundToDouble());
  double get effectiveRefundAmount =>
      isPending ? math.max(0, effectivePaidAmount - effectiveAdminFee) : (refundAmount ?? math.max(0, effectivePaidAmount - effectiveAdminFee));

  bool get isPending => status == 'cancellation_requested';
  bool get isCompleted => refundStatus == 'completed';
  bool get isRejected => refundStatus == 'rejected';
  bool get isEligibleForRefund =>
      paymentStatus == 'verified' &&
      (paymentMethod == 'qris' || paymentMethod == 'transfer_manual') &&
      effectivePaidAmount > 0;

  String get barberLabel {
    final name = barberName ?? 'Kapster';
    if (chairNumber == null) return name;
    return 'Kursi #$chairNumber · $name';
  }

  String get paymentMethodLabel => switch (paymentMethod) {
        'qris' => 'QRIS',
        'transfer_manual' => 'Transfer Manual',
        'cash' => 'Tunai',
        _ => '-',
      };

  String get formattedStartWib => formatTimeWib(estimatedStartTime);
}

@immutable
class PartnerCancellationBoard {
  const PartnerCancellationBoard({
    required this.pendingRequests,
    required this.history,
    int? pendingTotal,
    int? historyTotal,
    this.isRealtimeConnected = false,
  })  : _pendingTotal = pendingTotal,
        _historyTotal = historyTotal;

  factory PartnerCancellationBoard.fromMap(Map<String, dynamic> map) {
    List<PartnerCancellationItem> parseList(Object? raw) {
      if (raw is! List) return const [];
      final list = <PartnerCancellationItem>[];
      for (final row in raw) {
        if (row is Map<String, dynamic>) {
          list.add(PartnerCancellationItem.fromMap(row));
        } else if (row is Map) {
          list.add(PartnerCancellationItem.fromMap(Map<String, dynamic>.from(row)));
        }
      }
      return List<PartnerCancellationItem>.unmodifiable(list);
    }

    return PartnerCancellationBoard(
      pendingRequests: parseList(map['pending_requests']),
      history: parseList(map['history']),
      pendingTotal: map['pending_total'] == null ? null : _parseInt(map['pending_total']),
      historyTotal: map['history_total'] == null ? null : _parseInt(map['history_total']),
    );
  }

  final List<PartnerCancellationItem> pendingRequests;
  final List<PartnerCancellationItem> history;
  final int? _pendingTotal;
  final int? _historyTotal;
  final bool isRealtimeConnected;

  int get pendingTotal => _pendingTotal ?? pendingRequests.length;
  int get historyTotal => _historyTotal ?? history.length;

  PartnerCancellationBoard copyWith({
    bool? isRealtimeConnected,
  }) =>
      PartnerCancellationBoard(
        pendingRequests: pendingRequests,
        history: history,
        pendingTotal: _pendingTotal,
        historyTotal: _historyTotal,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerCancellationFailure implements Exception {
  const PartnerCancellationFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerCancellationFailure.invalidTenantId() => const PartnerCancellationFailure(
        code: 'invalid_tenant_id',
        message: 'Akun mitra belum terhubung ke toko yang valid.',
        isAuthBlocked: true,
      );

  factory PartnerCancellationFailure.fromError(Object error) {
    if (error is PartnerCancellationFailure) return error;
    if (error is AuthException) {
      return const PartnerCancellationFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      final status = error.statusCode ?? '';
      if (status == '413' || msg.contains('size') || msg.contains('large') || msg.contains('413')) {
        return const PartnerCancellationFailure(
          code: 'file_too_large',
          message: 'Ukuran foto bukti maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
        );
      }
      if (status == '401' ||
          status == '403' ||
          msg.contains('unauthorized') ||
          msg.contains('forbidden') ||
          msg.contains('row-level security') ||
          msg.contains('403')) {
        return const PartnerCancellationFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengunggah bukti refund di toko ini.',
          isAuthBlocked: true,
        );
      }
      return const PartnerCancellationFailure(
        code: 'upload_failed',
        message: 'Gagal mengunggah bukti refund. Periksa koneksi internet lalu coba lagi.',
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerCancellationFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerCancellationFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_tenant_access')) {
        return const PartnerCancellationFailure(
          code: 'forbidden_tenant_access',
          message: 'Akses pengajuan batal bukan milik toko Anda.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const PartnerCancellationFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan oleh pengelola platform.',
        );
      }
      if (raw.contains('invalid_tenant_id')) {
        return PartnerCancellationFailure.invalidTenantId();
      }
      if (raw.contains('refund_note_required')) {
        return const PartnerCancellationFailure(
          code: 'refund_note_required',
          message: 'Catatan refund wajib diisi minimal 3 karakter dan maksimal 300 karakter.',
        );
      }
      if (raw.contains('refund_proof_not_found')) {
        return const PartnerCancellationFailure(
          code: 'refund_proof_not_found',
          message: 'File bukti refund tidak ditemukan di server. Silakan unggah ulang.',
        );
      }
      if (raw.contains('invalid_proof_path')) {
        return const PartnerCancellationFailure(
          code: 'invalid_proof_path',
          message: 'Format path bukti refund tidak valid.',
        );
      }
      if (raw.contains('refund_already_completed')) {
        return const PartnerCancellationFailure(
          code: 'refund_already_completed',
          message: 'Refund untuk tiket ini sudah selesai diproses sebelumnya.',
        );
      }
      if (raw.contains('reservation_not_cancellation_requested')) {
        return const PartnerCancellationFailure(
          code: 'reservation_not_cancellation_requested',
          message: 'Status pengajuan tiket sudah berubah. Muat ulang daftar.',
        );
      }
      if (raw.contains('refund_payment_not_eligible')) {
        return const PartnerCancellationFailure(
          code: 'refund_payment_not_eligible',
          message: 'Pembayaran tiket ini tidak memenuhi syarat refund non-tunai.',
        );
      }
      if (raw.contains('reservation_not_found') || raw.contains('invalid_reservation_id')) {
        return const PartnerCancellationFailure(
          code: 'reservation_not_found',
          message: 'Pengajuan batal tidak ditemukan atau bukan milik toko Anda.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerCancellationFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin untuk memproses refund ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerCancellationFailure(
      code: 'refund_operation_failed',
      message: 'Gagal memproses pengajuan batal. Periksa koneksi internet lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  @override
  String toString() => 'PartnerCancellationFailure($code): $message';
}
