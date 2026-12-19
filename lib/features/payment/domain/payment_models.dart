import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum PaymentStatus {
  pending,
  proofSubmitted,
  verified,
  rejected,
  expired,
  refunded;

  static PaymentStatus fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'proof_submitted' || 'proofsubmitted' => PaymentStatus.proofSubmitted,
      'verified' || 'paid' => PaymentStatus.verified,
      'rejected' => PaymentStatus.rejected,
      'expired' => PaymentStatus.expired,
      'refunded' => PaymentStatus.refunded,
      _ => PaymentStatus.pending,
    };
  }
}

enum PaymentMethodType {
  qris,
  transferManual,
  cash;

  static PaymentMethodType fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'transfer_manual' || 'transfer' || 'manual_transfer' => PaymentMethodType.transferManual,
      'cash' => PaymentMethodType.cash,
      _ => PaymentMethodType.qris,
    };
  }

  String get displayLabel => switch (this) {
        PaymentMethodType.qris => 'QRIS Dinamis',
        PaymentMethodType.transferManual => 'Transfer Manual',
        PaymentMethodType.cash => 'Tunai',
      };
}

enum ProofImageSource { camera, gallery }

double _toDouble(Object? value, {double fallback = 0}) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

int _toInt(Object? value, {int fallback = 0}) {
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

String? _cleanOptionalString(Object? value) {
  if (value == null) return null;
  final trimmed = value.toString().trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime? _parseUtc(Object? value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString().trim())?.toUtc();
}

@immutable
class BankAccountInfo {
  const BankAccountInfo({
    required this.bankName,
    required this.accountNumber,
    required this.accountHolder,
  });

  factory BankAccountInfo.fromMap(Object? raw) {
    if (raw is! Map) {
      return const BankAccountInfo(bankName: '', accountNumber: '', accountHolder: '');
    }
    final map = Map<String, dynamic>.from(raw);
    String pick(List<String> keys) {
      for (final key in keys) {
        final value = _cleanOptionalString(map[key]);
        if (value != null) return value;
      }
      return '';
    }

    return BankAccountInfo(
      bankName: pick(['bank_name', 'bankName', 'bank']),
      accountNumber: pick(['account_number', 'accountNumber', 'number', 'rekening']),
      accountHolder: pick(['account_holder', 'accountHolder', 'holder_name', 'account_name', 'name']),
    );
  }

  final String bankName;
  final String accountNumber;
  final String accountHolder;

  bool get isComplete => bankName.isNotEmpty && accountNumber.isNotEmpty;
}

@immutable
class PaymentAdditionalService {
  const PaymentAdditionalService({
    required this.serviceId,
    required this.name,
    required this.price,
  });

  factory PaymentAdditionalService.fromMap(Map<String, dynamic> map) => PaymentAdditionalService(
        serviceId: map['service_id']?.toString() ?? '',
        name: _cleanOptionalString(map['name']) ?? 'Layanan Tambahan',
        price: _toDouble(map['price']),
      );

  final String serviceId;
  final String name;
  final double price;
}

@immutable
class PaymentSession {
  const PaymentSession({
    required this.reservationId,
    required this.paymentId,
    required this.tenantId,
    required this.tenantName,
    required this.barberId,
    required this.barberName,
    required this.chairNumber,
    required this.serviceName,
    required this.queueDate,
    required this.ticketNumber,
    required this.reservationStatus,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.baseAmount,
    required this.uniqueCode,
    required this.amount,
    required this.estimatedDuration,
    required this.estimatedStartTime,
    required this.proofLocked,
    this.tenantPhone,
    this.additionalServices = const [],
    this.expiresAt,
    this.qrisDynamicPayload,
    this.bankAccountInfo,
    this.proofStoragePath,
    this.proofSignedUrl,
    this.rejectionReason,
    this.cancellationReason,
    this.appSource,
    this.verifiedAt,
    this.checkinQrToken,
    this.updatedAt,
    this.isOptimisticProofSubmitted = false,
  });

  factory PaymentSession.fromBookingResult(BookingResult result) => PaymentSession(
        reservationId: result.reservationId,
        paymentId: result.paymentId,
        tenantId: result.tenantId,
        tenantName: 'Memuat toko...',
        barberId: result.barberId,
        barberName: result.barberName,
        chairNumber: result.chairNumber,
        serviceName: result.serviceName,
        queueDate: result.queueDate,
        ticketNumber: result.ticketNumber,
        reservationStatus: result.status,
        paymentMethod: PaymentMethodType.qris,
        paymentStatus: PaymentStatus.fromRaw(result.paymentStatus),
        baseAmount: result.baseAmount,
        uniqueCode: result.uniqueCode,
        amount: result.expectedAmount,
        estimatedDuration: result.estimatedDuration,
        estimatedStartTime: result.estimatedStartTime.toUtc(),
        expiresAt: result.expiresAt?.toUtc(),
        qrisDynamicPayload: result.qrisDynamicPayload,
        proofLocked: false,
        checkinQrToken: result.checkinQrToken,
      );

  factory PaymentSession.fromRows({
    required Map<String, dynamic> reservation,
    required Map<String, dynamic> payment,
    Map<String, dynamic>? tenant,
    Map<String, dynamic>? barber,
    Map<String, dynamic>? service,
    String? proofSignedUrl,
  }) {
    final rawAddons = reservation['additional_services'];
    final addons = <PaymentAdditionalService>[];
    if (rawAddons is List) {
      for (final item in rawAddons) {
        if (item is Map<String, dynamic>) {
          addons.add(PaymentAdditionalService.fromMap(item));
        } else if (item is Map) {
          addons.add(PaymentAdditionalService.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }

    final bankRaw = tenant?['bank_account_info'];
    final bankInfo = bankRaw == null ? null : BankAccountInfo.fromMap(bankRaw);

    final paymentUpdated = _parseUtc(payment['updated_at']);
    final resUpdated = _parseUtc(reservation['updated_at']);
    DateTime? latestUpdated;
    if (paymentUpdated != null && resUpdated != null) {
      latestUpdated = paymentUpdated.isAfter(resUpdated) ? paymentUpdated : resUpdated;
    } else {
      latestUpdated = paymentUpdated ?? resUpdated;
    }

    return PaymentSession(
      reservationId: reservation['id']?.toString() ?? '',
      paymentId: payment['id']?.toString() ?? '',
      tenantId: reservation['tenant_id']?.toString() ?? '',
      tenantName: _cleanOptionalString(tenant?['name']) ?? 'Barbershop',
      tenantPhone: _cleanOptionalString(tenant?['phone']),
      barberId: reservation['barber_id']?.toString() ?? '',
      barberName: _cleanOptionalString(barber?['name']) ?? 'Kapster',
      chairNumber: _toInt(barber?['chair_number'], fallback: 1),
      serviceName: _cleanOptionalString(service?['name']) ?? 'Layanan',
      additionalServices: List<PaymentAdditionalService>.unmodifiable(addons),
      queueDate: reservation['queue_date']?.toString() ?? '',
      ticketNumber: _cleanOptionalString(reservation['ticket_number']) ?? '-',
      reservationStatus: (_cleanOptionalString(reservation['status']) ?? 'waiting').toLowerCase(),
      paymentMethod: PaymentMethodType.fromRaw(payment['payment_method']?.toString()),
      paymentStatus: PaymentStatus.fromRaw(payment['status']?.toString()),
      baseAmount: _toDouble(payment['base_amount']),
      uniqueCode: _toInt(payment['unique_code']),
      amount: _toDouble(payment['amount']),
      estimatedDuration: _toInt(reservation['estimated_duration'], fallback: 30),
      estimatedStartTime: _parseUtc(reservation['estimated_start_time']) ?? DateTime.now().toUtc(),
      expiresAt: _parseUtc(payment['expires_at']) ?? _parseUtc(reservation['expires_at']),
      qrisDynamicPayload: _cleanOptionalString(payment['qris_dynamic_payload']),
      bankAccountInfo: bankInfo != null && bankInfo.isComplete ? bankInfo : null,
      proofStoragePath: _cleanOptionalString(payment['proof_storage_path']),
      proofSignedUrl: _cleanOptionalString(proofSignedUrl),
      proofLocked: payment['proof_locked'] == true,
      rejectionReason: _cleanOptionalString(payment['rejection_reason']),
      cancellationReason: _cleanOptionalString(reservation['cancellation_reason']),
      appSource: _cleanOptionalString(payment['app_source']),
      verifiedAt: _parseUtc(payment['verified_at']),
      checkinQrToken: _cleanOptionalString(reservation['checkin_qr_token']),
      updatedAt: latestUpdated,
    );
  }

  final String reservationId;
  final String paymentId;
  final String tenantId;
  final String tenantName;
  final String? tenantPhone;
  final String barberId;
  final String barberName;
  final int chairNumber;
  final String serviceName;
  final List<PaymentAdditionalService> additionalServices;
  final String queueDate;
  final String ticketNumber;
  final String reservationStatus;
  final PaymentMethodType paymentMethod;
  final PaymentStatus paymentStatus;
  final double baseAmount;
  final int uniqueCode;
  final double amount;
  final int estimatedDuration;
  final DateTime estimatedStartTime;
  final DateTime? expiresAt;
  final String? qrisDynamicPayload;
  final BankAccountInfo? bankAccountInfo;
  final String? proofStoragePath;
  final String? proofSignedUrl;
  final bool proofLocked;
  final String? rejectionReason;
  final String? cancellationReason;
  final String? appSource;
  final DateTime? verifiedAt;
  final String? checkinQrToken;
  final DateTime? updatedAt;
  final bool isOptimisticProofSubmitted;

  bool get isRefunded => paymentStatus == PaymentStatus.refunded;

  bool get isVerified {
    if (isRefunded) return false;
    return paymentStatus == PaymentStatus.verified ||
        reservationStatus == 'checked_in' ||
        reservationStatus == 'in_service' ||
        reservationStatus == 'completed';
  }

  bool get isProofSubmitted => !isVerified && paymentStatus == PaymentStatus.proofSubmitted;

  bool get isProofLockedPending =>
      !isVerified && paymentStatus == PaymentStatus.pending && proofLocked;

  bool get isAwaitingVerification => isProofSubmitted || isProofLockedPending;

  bool get isRejected =>
      !isVerified && paymentStatus == PaymentStatus.rejected && reservationStatus == 'waiting';

  bool get isCancelled => !isVerified && !isRefunded && reservationStatus == 'cancelled';

  Duration remainingDuration(DateTime nowUtc) {
    final target = expiresAt?.toUtc();
    if (target == null) return Duration.zero;
    final diff = target.difference(nowUtc.toUtc());
    return diff.isNegative ? Duration.zero : diff;
  }

  bool isExpiredAt(DateTime nowUtc) {
    if (isVerified || isAwaitingVerification || isRefunded) return false;
    if (paymentStatus == PaymentStatus.expired || isCancelled) {
      return true;
    }
    final target = expiresAt?.toUtc();
    return (paymentStatus == PaymentStatus.pending || paymentStatus == PaymentStatus.rejected) &&
        target != null &&
        !target.isAfter(nowUtc.toUtc());
  }

  bool canUploadProofAt(DateTime nowUtc) {
    if (isVerified || isAwaitingVerification || isRefunded || isExpiredAt(nowUtc)) {
      return false;
    }
    return paymentStatus == PaymentStatus.pending || isRejected;
  }

  bool needsCountdownAt(DateTime nowUtc) {
    final target = expiresAt?.toUtc();
    return (paymentStatus == PaymentStatus.pending || paymentStatus == PaymentStatus.rejected) &&
        !proofLocked &&
        !isVerified &&
        !isRefunded &&
        !isCancelled &&
        target != null &&
        target.isAfter(nowUtc.toUtc());
  }

  static String formatCountdown(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final totalSeconds = safe.inSeconds;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  static bool isCountdownUrgent(Duration duration) => duration < const Duration(minutes: 5);

  PaymentSession copyWith({
    PaymentStatus? paymentStatus,
    bool? proofLocked,
    String? proofStoragePath,
    String? proofSignedUrl,
    String? rejectionReason,
    bool clearRejectionReason = false,
    DateTime? updatedAt,
    bool? isOptimisticProofSubmitted,
  }) =>
      PaymentSession(
        reservationId: reservationId,
        paymentId: paymentId,
        tenantId: tenantId,
        tenantName: tenantName,
        tenantPhone: tenantPhone,
        barberId: barberId,
        barberName: barberName,
        chairNumber: chairNumber,
        serviceName: serviceName,
        additionalServices: additionalServices,
        queueDate: queueDate,
        ticketNumber: ticketNumber,
        reservationStatus: reservationStatus,
        paymentMethod: paymentMethod,
        paymentStatus: paymentStatus ?? this.paymentStatus,
        baseAmount: baseAmount,
        uniqueCode: uniqueCode,
        amount: amount,
        estimatedDuration: estimatedDuration,
        estimatedStartTime: estimatedStartTime,
        expiresAt: expiresAt,
        qrisDynamicPayload: qrisDynamicPayload,
        bankAccountInfo: bankAccountInfo,
        proofStoragePath: proofStoragePath ?? this.proofStoragePath,
        proofSignedUrl: proofSignedUrl ?? this.proofSignedUrl,
        proofLocked: proofLocked ?? this.proofLocked,
        rejectionReason: clearRejectionReason ? null : (rejectionReason ?? this.rejectionReason),
        cancellationReason: cancellationReason,
        appSource: appSource,
        verifiedAt: verifiedAt,
        checkinQrToken: checkinQrToken,
        updatedAt: updatedAt ?? this.updatedAt,
        isOptimisticProofSubmitted: isOptimisticProofSubmitted ?? this.isOptimisticProofSubmitted,
      );
}

@immutable
class PickedProofImage {
  const PickedProofImage({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;

  String get sizeLabelKb {
    final kb = bytes.length / 1024;
    if (kb < 1) return '1 KB';
    return '~${kb.round()} KB';
  }
}

class PaymentFailure implements Exception {
  const PaymentFailure({
    required this.code,
    required this.message,
  });

  factory PaymentFailure.fromCode(String rawCode) {
    final normalized = rawCode.trim().toLowerCase();
    return switch (normalized) {
      'payment_expired' => const PaymentFailure(
          code: 'payment_expired',
          message: 'Waktu pembayaran sudah habis. Silakan buat reservasi baru.',
        ),
      'payment_already_verified' => const PaymentFailure(
          code: 'payment_already_verified',
          message: 'Pembayaran sudah diverifikasi. Anda tidak perlu mengunggah bukti lagi.',
        ),
      'proof_already_submitted' => const PaymentFailure(
          code: 'proof_already_submitted',
          message: 'Bukti pembayaran sudah dikirim dan sedang menunggu verifikasi kasir.',
        ),
      'payment_amount_conflict' => const PaymentFailure(
          code: 'payment_amount_conflict',
          message: 'Nominal unik sedang digunakan transaksi lain. Hubungi kasir toko.',
        ),
      'forbidden_payment_access' => const PaymentFailure(
          code: 'forbidden_payment_access',
          message: 'Anda tidak memiliki akses ke tagihan pembayaran ini.',
        ),
      'reservation_not_waiting' => const PaymentFailure(
          code: 'reservation_not_waiting',
          message: 'Status reservasi sudah berubah dan tidak lagi menunggu pembayaran.',
        ),
      'proof_file_not_found' => const PaymentFailure(
          code: 'proof_file_not_found',
          message: 'Berkas bukti tidak ditemukan di server. Silakan pilih foto lalu unggah ulang.',
        ),
      'invalid_proof_path' => const PaymentFailure(
          code: 'invalid_proof_path',
          message: 'Format path berkas bukti tidak valid. Silakan coba unggah kembali.',
        ),
      'file_too_large' => const PaymentFailure(
          code: 'file_too_large',
          message: 'Ukuran foto bukti terlalu besar (maksimal 1,8 MB). Gunakan foto lain.',
        ),
      'invalid_image' => const PaymentFailure(
          code: 'invalid_image',
          message: 'Foto bukti kosong atau rusak. Pilih ulang gambar JPEG/PNG/WebP.',
        ),
      'unauthenticated' => const PaymentFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        ),
      'account_suspended' => const PaymentFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan sementara.',
        ),
      'payment_not_found' || 'reservation_not_found' => const PaymentFailure(
          code: 'payment_not_found',
          message: 'Data tagihan tidak ditemukan. Muat ulang halaman Anda.',
        ),
      'network_error' => const PaymentFailure(
          code: 'network_error',
          message: 'Koneksi internet bermasalah. Periksa jaringan lalu coba lagi.',
        ),
      'save_failed' => const PaymentFailure(
          code: 'save_failed',
          message: 'Gagal menyimpan gambar QRIS ke galeri perangkat.',
        ),
      'permission_denied' => const PaymentFailure(
          code: 'permission_denied',
          message: 'Izin penyimpanan diperlukan untuk menyimpan gambar QRIS ke galeri.',
        ),
      'unsupported_format' => const PaymentFailure(
          code: 'unsupported_format',
          message: 'Format foto tidak didukung. Gunakan gambar JPEG, PNG, atau WebP.',
        ),
      _ => const PaymentFailure(
          code: 'payment_error',
          message: 'Gagal memproses pembayaran. Silakan coba beberapa saat lagi.',
        ),
    };
  }

  factory PaymentFailure.fromError(Object error) {
    if (error is PaymentFailure) return error;
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''} ${error.code ?? ''}'.toLowerCase();
      for (final code in _knownCodes) {
        if (raw.contains(code)) return PaymentFailure.fromCode(code);
      }
      if (error.code == '42501') {
        return PaymentFailure.fromCode('forbidden_payment_access');
      }
      return PaymentFailure.fromCode('payment_error');
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('size') || msg.contains('payload') || msg.contains('413')) {
        return PaymentFailure.fromCode('file_too_large');
      }
      if (msg.contains('unauthorized') || msg.contains('forbidden') || msg.contains('403')) {
        return PaymentFailure.fromCode('forbidden_payment_access');
      }
      return PaymentFailure.fromCode('payment_error');
    }
    if (error is AuthException) {
      return PaymentFailure.fromCode('unauthenticated');
    }
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('failed host lookup')) {
      return PaymentFailure.fromCode('network_error');
    }
    return PaymentFailure.fromCode('payment_error');
  }

  static const List<String> _knownCodes = [
    'payment_expired',
    'payment_already_verified',
    'proof_already_submitted',
    'payment_amount_conflict',
    'forbidden_payment_access',
    'reservation_not_waiting',
    'proof_file_not_found',
    'invalid_proof_path',
    'payment_not_found',
    'reservation_not_found',
    'account_suspended',
    'unauthenticated',
  ];

  final String code;
  final String message;

  @override
  String toString() => 'PaymentFailure($code): $message';
}
