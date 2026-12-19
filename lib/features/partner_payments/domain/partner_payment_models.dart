import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}

double _parseDouble(Object? raw) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return 0;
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

String _formatWibClock(DateTime? utc) {
  if (utc == null) return '--:--';
  final wib = utc.toUtc().add(const Duration(hours: 7));
  final hh = wib.hour.toString().padLeft(2, '0');
  final mm = wib.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

@immutable
class PartnerPaymentItem {
  const PartnerPaymentItem({
    required this.paymentId,
    required this.reservationId,
    required this.tenantId,
    required this.ticketNumber,
    required this.customerName,
    required this.queueDate,
    required this.estimatedDuration,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.baseAmount,
    required this.uniqueCode,
    required this.amount,
    required this.proofLocked,
    this.customerPhone,
    this.estimatedStartTime,
    this.barberName,
    this.chairNumber,
    this.serviceName,
    this.proofStoragePath,
    this.rejectionReason,
    this.expiresAt,
    this.createdAt,
    this.updatedAt,
  });

  factory PartnerPaymentItem.fromMap(Map<String, dynamic> map) => PartnerPaymentItem(
        paymentId: _parseString(map['payment_id']),
        reservationId: _parseString(map['reservation_id']),
        tenantId: _parseString(map['tenant_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
        customerPhone: _parseNullableString(map['customer_phone']),
        queueDate: _parseString(map['queue_date']),
        estimatedStartTime: _parseDateTime(map['estimated_start_time']),
        estimatedDuration: _parseInt(map['estimated_duration']),
        barberName: _parseNullableString(map['barber_name']),
        chairNumber: map['chair_number'] == null ? null : _parseInt(map['chair_number']),
        serviceName: _parseNullableString(map['service_name']),
        paymentMethod: PaymentMethodType.fromRaw(_parseNullableString(map['payment_method'])),
        paymentStatus: PaymentStatus.fromRaw(_parseNullableString(map['payment_status'])),
        baseAmount: _parseDouble(map['base_amount']),
        uniqueCode: _parseInt(map['unique_code']),
        amount: _parseDouble(map['amount']),
        proofStoragePath: _parseNullableString(map['proof_storage_path']),
        proofLocked: map['proof_locked'] == true,
        rejectionReason: _parseNullableString(map['rejection_reason']),
        expiresAt: _parseDateTime(map['expires_at']),
        createdAt: _parseDateTime(map['created_at']),
        updatedAt: _parseDateTime(map['updated_at']),
      );

  final String paymentId;
  final String reservationId;
  final String tenantId;
  final String ticketNumber;
  final String customerName;
  final String? customerPhone;
  final String queueDate;
  final DateTime? estimatedStartTime;
  final int estimatedDuration;
  final String? barberName;
  final int? chairNumber;
  final String? serviceName;
  final PaymentMethodType paymentMethod;
  final PaymentStatus paymentStatus;
  final double baseAmount;
  final int uniqueCode;
  final double amount;
  final String? proofStoragePath;
  final bool proofLocked;
  final String? rejectionReason;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get formattedStartTimeWib => _formatWibClock(estimatedStartTime);

  bool isExpiredAt(DateTime nowUtc) {
    final target = expiresAt?.toUtc();
    if (target == null) return false;
    return !target.isAfter(nowUtc.toUtc());
  }

  Duration remainingDurationAt(DateTime nowUtc) {
    final target = expiresAt?.toUtc();
    if (target == null) return Duration.zero;
    final diff = target.difference(nowUtc.toUtc());
    return diff.isNegative ? Duration.zero : diff;
  }

  String formattedRemainingMinutesAt(DateTime nowUtc) {
    final rem = remainingDurationAt(nowUtc);
    if (rem <= Duration.zero) return '0 mnt';
    final totalSeconds = rem.inSeconds;
    if (totalSeconds < 60) return '< 1 mnt';
    final mins = (totalSeconds + 59) ~/ 60;
    return '$mins mnt';
  }
}

@immutable
class UnmatchedPaymentItem {
  const UnmatchedPaymentItem({
    required this.id,
    required this.tenantId,
    required this.dompetkuTxId,
    required this.amount,
    required this.appSource,
    this.payerName,
    this.rawMessage,
    this.receivedAt,
  });

  factory UnmatchedPaymentItem.fromMap(Map<String, dynamic> map) => UnmatchedPaymentItem(
        id: _parseString(map['id']),
        tenantId: _parseString(map['tenant_id']),
        dompetkuTxId: _parseString(map['dompetku_tx_id'], fallback: '-'),
        amount: _parseDouble(map['amount']),
        appSource: _parseString(map['app_source'], fallback: 'QRIS'),
        payerName: _parseNullableString(map['payer_name']),
        rawMessage: _parseNullableString(map['raw_message']),
        receivedAt: _parseDateTime(map['received_at']),
      );

  final String id;
  final String tenantId;
  final String dompetkuTxId;
  final double amount;
  final String appSource;
  final String? payerName;
  final String? rawMessage;
  final DateTime? receivedAt;

  String get formattedReceivedTimeWib => _formatWibClock(receivedAt);
}

@immutable
class ReconcileCandidate {
  const ReconcileCandidate({
    required this.item,
    required this.isExactAmountMatch,
    required this.isBaseAmountMatch,
  });

  final PartnerPaymentItem item;
  final bool isExactAmountMatch;
  final bool isBaseAmountMatch;
}

@immutable
class PartnerPaymentBoard {
  const PartnerPaymentBoard({
    required this.activeQris,
    required this.unmatchedNotifications,
    required this.manualProofs,
    int? activeQrisTotal,
    int? unmatchedTotal,
    int? manualProofsTotal,
    this.isRealtimeConnected = true,
  })  : _activeQrisTotal = activeQrisTotal,
        _unmatchedTotal = unmatchedTotal,
        _manualProofsTotal = manualProofsTotal;

  factory PartnerPaymentBoard.fromMap(
    Map<String, dynamic> map, {
    bool isRealtimeConnected = true,
  }) {
    List<T> decodeList<T>(Object? raw, T Function(Map<String, dynamic>) parser) {
      if (raw is! List) return const [];
      final out = <T>[];
      for (final entry in raw) {
        if (entry is Map<String, dynamic>) {
          out.add(parser(entry));
        } else if (entry is Map) {
          out.add(parser(Map<String, dynamic>.from(entry)));
        }
      }
      return List<T>.unmodifiable(out);
    }

    final active = decodeList(map['active_qris'], PartnerPaymentItem.fromMap);
    final unmatched = decodeList(
      map['unmatched_notifications'],
      UnmatchedPaymentItem.fromMap,
    );
    final manual = decodeList(map['manual_proofs'], PartnerPaymentItem.fromMap);

    return PartnerPaymentBoard(
      activeQris: active,
      activeQrisTotal: map['active_qris_total'] == null
          ? active.length
          : _parseInt(map['active_qris_total']),
      unmatchedNotifications: unmatched,
      unmatchedTotal: map['unmatched_total'] == null
          ? unmatched.length
          : _parseInt(map['unmatched_total']),
      manualProofs: manual,
      manualProofsTotal: map['manual_proofs_total'] == null
          ? manual.length
          : _parseInt(map['manual_proofs_total']),
      isRealtimeConnected: isRealtimeConnected,
    );
  }

  final List<PartnerPaymentItem> activeQris;
  final int? _activeQrisTotal;
  final List<UnmatchedPaymentItem> unmatchedNotifications;
  final int? _unmatchedTotal;
  final List<PartnerPaymentItem> manualProofs;
  final int? _manualProofsTotal;
  final bool isRealtimeConnected;

  int get activeQrisTotal => _activeQrisTotal ?? activeQris.length;
  int get unmatchedTotal => _unmatchedTotal ?? unmatchedNotifications.length;
  int get manualProofsTotal => _manualProofsTotal ?? manualProofs.length;

  PartnerPaymentBoard copyWith({
    bool? isRealtimeConnected,
  }) =>
      PartnerPaymentBoard(
        activeQris: activeQris,
        activeQrisTotal: _activeQrisTotal,
        unmatchedNotifications: unmatchedNotifications,
        unmatchedTotal: _unmatchedTotal,
        manualProofs: manualProofs,
        manualProofsTotal: _manualProofsTotal,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );

  /// Ranks all unpaid/proof-submitted reservations for manual DompetKu reconciliation:
  /// exact total match -> base amount match -> earliest createdAt.
  List<ReconcileCandidate> rankCandidatesFor(UnmatchedPaymentItem unmatched) {
    final combined = <PartnerPaymentItem>[...activeQris, ...manualProofs];
    final seen = <String>{};
    final candidates = <ReconcileCandidate>[];
    for (final item in combined) {
      if (!seen.add(item.reservationId)) continue;
      final exact = (item.amount - unmatched.amount).abs() < 0.5;
      final base = !exact && (item.baseAmount - unmatched.amount).abs() < 0.5;
      candidates.add(
        ReconcileCandidate(
          item: item,
          isExactAmountMatch: exact,
          isBaseAmountMatch: base,
        ),
      );
    }

    int score(ReconcileCandidate c) => c.isExactAmountMatch
        ? 0
        : c.isBaseAmountMatch
            ? 1
            : 2;

    candidates.sort((a, b) {
      final scoreDiff = score(a).compareTo(score(b));
      if (scoreDiff != 0) return scoreDiff;
      final aTime = a.item.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final bTime = b.item.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final timeDiff = aTime.compareTo(bTime);
      if (timeDiff != 0) return timeDiff;
      return a.item.reservationId.compareTo(b.item.reservationId);
    });
    return List<ReconcileCandidate>.unmodifiable(candidates);
  }
}

class PartnerPaymentFailure implements Exception {
  const PartnerPaymentFailure({
    required this.code,
    required this.message,
  });

  factory PartnerPaymentFailure.unconfigured() => const PartnerPaymentFailure(
        code: 'unconfigured',
        message: 'Koneksi Supabase belum dikonfigurasi.',
      );

  factory PartnerPaymentFailure.invalidInput([String? customMessage]) => PartnerPaymentFailure(
        code: 'invalid_input',
        message: customMessage ?? 'Data permintaan tidak valid. Silakan periksa kembali.',
      );

  factory PartnerPaymentFailure.invalidTenantId() => const PartnerPaymentFailure(
        code: 'invalid_tenant_id',
        message: 'Identitas toko tidak valid. Silakan hubungi Super Admin.',
      );

  factory PartnerPaymentFailure.fromError(Object error) {
    if (error is PartnerPaymentFailure) return error;

    if (error is PostgrestException) {
      final pgCode = error.code?.trim().toUpperCase() ?? '';
      final msg = error.message.toLowerCase();
      for (final entry in _knownCodes.entries) {
        if (msg.contains(entry.key)) {
          return PartnerPaymentFailure(code: entry.key, message: entry.value);
        }
      }
      if (pgCode == '28000' || pgCode == 'PGRST301' || msg.contains('jwt expired')) {
        return PartnerPaymentFailure(
          code: 'unauthenticated',
          message: _knownCodes['unauthenticated']!,
        );
      }
      if (pgCode == '42501') {
        return PartnerPaymentFailure(
          code: 'forbidden_tenant_access',
          message: _knownCodes['forbidden_tenant_access']!,
        );
      }
      if (pgCode == 'P0002') {
        return const PartnerPaymentFailure(
          code: 'payment_not_found',
          message: 'Data pembayaran atau reservasi tidak ditemukan.',
        );
      }
      if (pgCode == '22023') {
        return PartnerPaymentFailure.invalidInput();
      }
    }

    if (error is AuthException) {
      return PartnerPaymentFailure(
        code: 'unauthenticated',
        message: _knownCodes['unauthenticated']!,
      );
    }

    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      final statusCode = error.statusCode?.trim() ?? '';
      if (statusCode == '403' ||
          msg.contains('unauthorized') ||
          msg.contains('forbidden') ||
          msg.contains('403')) {
        return PartnerPaymentFailure(
          code: 'forbidden_tenant_access',
          message: _knownCodes['forbidden_tenant_access']!,
        );
      }
      return const PartnerPaymentFailure(
        code: 'storage_error',
        message: 'Gagal memuat gambar bukti pembayaran.',
      );
    }

    final raw = error.toString().toLowerCase();
    if (raw.contains('jwt expired') || raw.contains('pgrst301')) {
      return PartnerPaymentFailure(
        code: 'unauthenticated',
        message: _knownCodes['unauthenticated']!,
      );
    }
    for (final entry in _knownCodes.entries) {
      if (raw.contains(entry.key)) {
        return PartnerPaymentFailure(code: entry.key, message: entry.value);
      }
    }
    return const PartnerPaymentFailure(
      code: 'unknown',
      message: 'Gagal memproses verifikasi pembayaran. Periksa koneksi lalu coba lagi.',
    );
  }

  static const Map<String, String> _knownCodes = {
    'unauthenticated': 'Sesi Anda telah berakhir. Silakan masuk kembali.',
    'account_suspended': 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
    'forbidden_tenant_access': 'Anda tidak memiliki izin mengelola pembayaran toko ini.',
    'tenant_inactive': 'Toko sedang dinonaktifkan sehingga transaksi tidak dapat diubah.',
    'invalid_tenant_id': 'Identitas toko tidak valid. Silakan hubungi Super Admin.',
    'invalid_payment_id': 'ID pembayaran tidak valid.',
    'invalid_note': 'Catatan maksimal 300 karakter.',
    'invalid_rejection_reason': 'Alasan penolakan wajib diisi antara 5 hingga 300 karakter.',
    'invalid_reconciliation_note': 'Catatan rekonsiliasi wajib diisi antara 3 hingga 300 karakter.',
    'invalid_input': 'Data permintaan tidak valid. Silakan periksa kembali.',
    'payment_not_found': 'Data pembayaran tidak ditemukan.',
    'reservation_not_found': 'Data reservasi tidak ditemukan.',
    'unmatched_not_found': 'Notifikasi uang masuk tidak ditemukan.',
    'payment_already_verified': 'Pembayaran ini sudah diverifikasi sebelumnya.',
    'already_reconciled': 'Notifikasi uang masuk ini sudah dicocokkan sebelumnya.',
    'reservation_not_waiting': 'Status tiket sudah berubah dan tidak lagi menunggu pembayaran.',
    'invalid_payment_state': 'Status pembayaran saat ini tidak mendukung tindakan ini.',
    'dompetku_tx_already_used': 'ID transaksi DompetKu ini sudah terpakai pada pembayaran lain.',
    'unconfigured': 'Koneksi Supabase belum dikonfigurasi.',
  };

  final String code;
  final String message;

  bool get isAuthBlocked =>
      code == 'unauthenticated' ||
      code == 'account_suspended' ||
      code == 'forbidden_tenant_access';

  @override
  String toString() => 'PartnerPaymentFailure($code): $message';
}
