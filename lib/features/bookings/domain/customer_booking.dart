import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum BookingTabCategory {
  unpaid('Belum Bayar'),
  scheduled('Terjadwal'),
  inProgress('Sedang Proses'),
  completed('Selesai'),
  cancelled('Dibatalkan');

  const BookingTabCategory(this.label);
  final String label;
}

enum H10CheckInPhase {
  notYetOpen,
  openNow,
  checkedInAtShop,
  lateHold,
}

enum TimelineStepState {
  completed,
  active,
  pending,
  danger,
}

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

String? _cleanStr(Object? value) {
  if (value == null) return null;
  final trimmed = value.toString().trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime? _parseUtc(Object? value) {
  if (value is DateTime) return value.toUtc();
  final raw = _cleanStr(value);
  if (raw == null) return null;
  return DateTime.tryParse(raw)?.toUtc();
}

@immutable
class BookingTimelineStep {
  const BookingTimelineStep({
    required this.title,
    required this.subtitle,
    required this.state,
    this.timestamp,
  });

  final String title;
  final String subtitle;
  final TimelineStepState state;
  final DateTime? timestamp;
}

@immutable
class BookingLogEntry {
  const BookingLogEntry({
    required this.id,
    required this.newStatus,
    required this.createdAt,
    this.oldStatus,
    this.actorName,
    this.note,
  });

  factory BookingLogEntry.fromMap(Map<String, dynamic> map) => BookingLogEntry(
        id: map['id']?.toString() ?? '',
        oldStatus: _cleanStr(map['old_status']),
        newStatus: _cleanStr(map['new_status']) ?? '',
        actorName: _cleanStr(map['actor_name']),
        note: _cleanStr(map['note']),
        createdAt: _parseUtc(map['created_at']) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  final String id;
  final String? oldStatus;
  final String newStatus;
  final String? actorName;
  final String? note;
  final DateTime createdAt;
}

@immutable
class BookingRating {
  const BookingRating({
    required this.id,
    required this.stars,
    this.feedback,
    this.createdAt,
  });

  final String id;
  final int stars;
  final String? feedback;
  final DateTime? createdAt;
}

@immutable
class CustomerBooking {
  const CustomerBooking({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.barberId,
    required this.barberName,
    required this.chairNumber,
    required this.serviceId,
    required this.serviceName,
    required this.queueDate,
    required this.ticketNumber,
    required this.status,
    required this.chargedPrice,
    required this.estimatedDuration,
    required this.estimatedStartTime,
    required this.createdAt,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.paymentAmount,
    required this.proofLocked,
    this.tenantAvatarUrl,
    this.tenantPhone,
    this.tenantAddress,
    this.tenantSocialLinks = const {},
    this.barberAvatarUrl,
    this.additionalServices = const [],
    this.notes,
    this.isSmartDispatch = true,
    this.arrivedAt,
    this.actualStartTime,
    this.actualEndTime,
    this.actualDuration,
    this.checkinQrToken,
    this.expiresAt,
    this.cancellationReason,
    this.refundAmount,
    this.refundAdminFee,
    this.refundStatus,
    this.refundNote,
    this.refundProofPath,
    this.paymentId,
    this.uniqueCode = 0,
    this.paymentRejectionReason,
    this.paymentVerifiedAt,
    this.paymentExpiresAt,
    this.paymentReceivedAmount,
    this.rating,
    this.rescheduleCount = 0,
    this.rescheduledAt,
    this.updatedAt,
  });

  factory CustomerBooking.fromMap(Map<String, dynamic> map) {
    final rawAddons = map['additional_services'];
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

    final rawSocial = map['tenant_social_links'];
    final social = <String, String>{};
    if (rawSocial is Map) {
      for (final entry in rawSocial.entries) {
        final k = entry.key?.toString().trim().toLowerCase() ?? '';
        final v = _cleanStr(entry.value);
        if (k.isNotEmpty && v != null) {
          social[k] = v;
        }
      }
    }

    final ratingId = _cleanStr(map['rating_id']);
    final ratingStars = _numToInt(map['rating_stars']);
    final rating = (ratingId != null && ratingStars >= 1 && ratingStars <= 5)
        ? BookingRating(
            id: ratingId,
            stars: ratingStars,
            feedback: _cleanStr(map['rating_feedback']),
            createdAt: _parseUtc(map['rating_created_at']),
          )
        : null;

    return CustomerBooking(
      id: map['id']?.toString() ?? '',
      tenantId: map['tenant_id']?.toString() ?? '',
      tenantName: _cleanStr(map['tenant_name']) ?? 'Barbershop',
      tenantAvatarUrl: _cleanStr(map['tenant_avatar_url']),
      tenantPhone: _cleanStr(map['tenant_phone']),
      tenantAddress: _cleanStr(map['tenant_address']),
      tenantSocialLinks: Map<String, String>.unmodifiable(social),
      barberId: map['barber_id']?.toString() ?? '',
      barberName: _cleanStr(map['barber_name']) ?? 'Kapster',
      barberAvatarUrl: _cleanStr(map['barber_avatar_url']),
      chairNumber: _numToInt(map['chair_number'], fallback: 1),
      serviceId: map['service_id']?.toString() ?? '',
      serviceName: _cleanStr(map['service_name']) ?? 'Layanan',
      additionalServices: List<PaymentAdditionalService>.unmodifiable(addons),
      queueDate: map['queue_date']?.toString() ?? '',
      ticketNumber: _cleanStr(map['ticket_number']) ?? '-',
      notes: _cleanStr(map['notes']),
      isSmartDispatch: map['is_smart_dispatch'] != false,
      status: (_cleanStr(map['status']) ?? 'waiting').toLowerCase(),
      chargedPrice: _numToDouble(map['charged_price']),
      estimatedDuration: _numToInt(map['estimated_duration'], fallback: 30),
      estimatedStartTime:
          _parseUtc(map['estimated_start_time']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      arrivedAt: _parseUtc(map['arrived_at']),
      actualStartTime: _parseUtc(map['actual_start_time']),
      actualEndTime: _parseUtc(map['actual_end_time']),
      actualDuration: map['actual_duration'] == null ? null : _numToDouble(map['actual_duration']),
      checkinQrToken: _cleanStr(map['checkin_qr_token']),
      expiresAt: _parseUtc(map['expires_at']),
      cancellationReason: _cleanStr(map['cancellation_reason']),
      refundAmount: map['refund_amount'] == null ? null : _numToDouble(map['refund_amount']),
      refundAdminFee: map['refund_admin_fee'] == null ? null : _numToDouble(map['refund_admin_fee']),
      refundStatus: _cleanStr(map['refund_status'])?.toLowerCase(),
      refundNote: _cleanStr(map['refund_note']),
      refundProofPath: _cleanStr(map['refund_proof_path']),
      paymentId: _cleanStr(map['payment_id']),
      paymentMethod: PaymentMethodType.fromRaw(map['payment_method']?.toString()),
      paymentStatus: PaymentStatus.fromRaw(map['payment_status']?.toString()),
      paymentAmount: _numToDouble(map['payment_amount']),
      paymentReceivedAmount: map['payment_received_amount'] == null
          ? null
          : _numToDouble(map['payment_received_amount']),
      uniqueCode: _numToInt(map['unique_code']),
      proofLocked: map['proof_locked'] == true,
      paymentRejectionReason: _cleanStr(map['payment_rejection_reason']),
      paymentVerifiedAt: _parseUtc(map['payment_verified_at']),
      paymentExpiresAt: _parseUtc(map['payment_expires_at']),
      rating: rating,
      rescheduleCount: _numToInt(map['reschedule_count']),
      rescheduledAt: _parseUtc(map['rescheduled_at']),
      createdAt: _parseUtc(map['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: _parseUtc(map['updated_at']),
    );
  }

  final String id;
  final String tenantId;
  final String tenantName;
  final String? tenantAvatarUrl;
  final String? tenantPhone;
  final String? tenantAddress;
  final Map<String, String> tenantSocialLinks;
  final String barberId;
  final String barberName;
  final String? barberAvatarUrl;
  final int chairNumber;
  final String serviceId;
  final String serviceName;
  final List<PaymentAdditionalService> additionalServices;
  final String queueDate;
  final String ticketNumber;
  final String? notes;
  final bool isSmartDispatch;
  final String status;
  final double chargedPrice;
  final int estimatedDuration;
  final DateTime estimatedStartTime;
  final DateTime? arrivedAt;
  final DateTime? actualStartTime;
  final DateTime? actualEndTime;
  final double? actualDuration;
  final String? checkinQrToken;
  final DateTime? expiresAt;
  final String? cancellationReason;
  final double? refundAmount;
  final double? refundAdminFee;
  final String? refundStatus;
  final String? refundNote;
  final String? refundProofPath;
  final String? paymentId;
  final PaymentMethodType paymentMethod;
  final PaymentStatus paymentStatus;
  final double paymentAmount;
  final double? paymentReceivedAmount;
  final int uniqueCode;
  final bool proofLocked;
  final String? paymentRejectionReason;
  final DateTime? paymentVerifiedAt;
  final DateTime? paymentExpiresAt;
  final BookingRating? rating;
  final int rescheduleCount;
  final DateTime? rescheduledAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  double get effectiveTotalAmount {
    final received = paymentReceivedAmount ?? 0;
    if (received > 0) return received;
    return paymentAmount > 0 ? paymentAmount : chargedPrice;
  }

  DateTime? get effectiveExpiresAt => paymentExpiresAt ?? expiresAt;

  bool get isPaymentProofSubmitted =>
      paymentStatus == PaymentStatus.proofSubmitted ||
      (paymentStatus == PaymentStatus.pending && proofLocked);

  bool get isPaymentRejected =>
      status == 'waiting' && paymentStatus == PaymentStatus.rejected;

  bool isUnpaidExpiredAt(DateTime nowUtc) {
    if (status != 'waiting' || isPaymentProofSubmitted) {
      return false;
    }
    if (paymentStatus == PaymentStatus.expired) return true;
    final exp = effectiveExpiresAt;
    return exp != null && !exp.isAfter(nowUtc.toUtc());
  }

  BookingTabCategory tabCategoryAt(DateTime nowUtc) => switch (status) {
        'waiting' => BookingTabCategory.unpaid,
        'checked_in' || 'on_hold' || 'cancellation_requested' => BookingTabCategory.scheduled,
        'in_service' => BookingTabCategory.inProgress,
        'completed' => BookingTabCategory.completed,
        _ => BookingTabCategory.cancelled,
      };

  String get serviceSummary => additionalServices.isEmpty
      ? serviceName
      : '$serviceName +${additionalServices.length}';

  bool get canShowQrCheckIn => status == 'checked_in' || status == 'on_hold';

  H10CheckInPhase checkInPhaseAt(DateTime nowUtc) {
    if (status == 'on_hold') return H10CheckInPhase.lateHold;
    if (arrivedAt != null) return H10CheckInPhase.checkedInAtShop;
    final now = nowUtc.toUtc();
    final target = estimatedStartTime.toUtc();
    if (now.isAfter(target.add(const Duration(minutes: 10)))) {
      return H10CheckInPhase.lateHold;
    }
    if (!now.isBefore(target.subtract(const Duration(minutes: 10)))) {
      return H10CheckInPhase.openNow;
    }
    return H10CheckInPhase.notYetOpen;
  }

  bool canPayNowAt(DateTime nowUtc) {
    if (paymentId == null || status != 'waiting') return false;
    if (isPaymentProofSubmitted) return false;
    if (isUnpaidExpiredAt(nowUtc)) return false;
    return paymentStatus == PaymentStatus.pending || paymentStatus == PaymentStatus.rejected;
  }

  bool get isPendingOnlineCash =>
      status == 'checked_in' &&
      arrivedAt == null &&
      paymentMethod == PaymentMethodType.cash &&
      paymentStatus == PaymentStatus.pending;

  bool canCancelUnpaidAt(DateTime nowUtc) =>
      (status == 'waiting' &&
          !isPaymentProofSubmitted &&
          paymentStatus != PaymentStatus.verified) ||
      isPendingOnlineCash;

  bool canRescheduleAt(DateTime nowUtc) =>
      (status == 'checked_in' || status == 'on_hold') &&
      arrivedAt == null &&
      refundStatus == null &&
      rescheduleCount < 1 &&
      estimatedStartTime.toUtc().isAfter(nowUtc.toUtc().add(const Duration(hours: 2))) &&
      (paymentStatus == PaymentStatus.verified ||
          (paymentMethod == PaymentMethodType.cash && paymentStatus == PaymentStatus.pending));

  bool get canRequestRefund =>
      paymentId != null &&
      (status == 'checked_in' || status == 'on_hold') &&
      arrivedAt == null &&
      paymentStatus == PaymentStatus.verified &&
      paymentMethod != PaymentMethodType.cash &&
      effectiveTotalAmount > 0 &&
      refundStatus != 'requested' &&
      refundStatus != 'approved' &&
      refundStatus != 'completed';

  bool get canWithdrawRefund =>
      status == 'cancellation_requested' && refundStatus == 'requested';

  bool get canSubmitRating => status == 'completed' && rating == null;

  bool get canRebook =>
      tenantId.isNotEmpty && (status == 'completed' || status == 'cancelled');

  ({double total, double adminFee, double netRefund}) previewRefundAmounts() {
    final total = effectiveTotalAmount;
    final adminFee = (total * 0.10).roundToDouble();
    final net = math.max<double>(0, total - adminFee);
    return (total: total, adminFee: adminFee, netRefund: net);
  }

  Uri? get resolvedWhatsAppUri {
    final socialWa = tenantSocialLinks['whatsapp'];
    if (socialWa != null) {
      final parsed = Uri.tryParse(socialWa);
      if (isAllowedWhatsAppUri(parsed)) return parsed;
    }
    final digits = (tenantPhone ?? '').replaceAll(RegExp('[^0-9]'), '');
    if (digits.length < 8) return null;
    final normalized = digits.startsWith('0')
        ? '62${digits.substring(1)}'
        : (digits.startsWith('62') ? digits : '62$digits');
    final candidate = Uri.tryParse('https://wa.me/$normalized');
    return isAllowedWhatsAppUri(candidate) ? candidate : null;
  }

  List<BookingTimelineStep> buildTimelineSteps({DateTime? nowUtc}) {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final isCashPayAtShop = paymentMethod == PaymentMethodType.cash;
    final isPaid = paymentStatus == PaymentStatus.verified ||
        (!isCashPayAtShop &&
            (status == 'checked_in' ||
                status == 'on_hold' ||
                status == 'in_service' ||
                status == 'completed' ||
                status == 'cancellation_requested'));
    final isInService = status == 'in_service';
    final isCompleted = status == 'completed';
    final isCancelled = status == 'cancelled';
    final isRefundFlow = refundStatus != null || status == 'cancellation_requested';

    final payState = isPaid
        ? TimelineStepState.completed
        : (isUnpaidExpiredAt(now) || isCancelled
            ? TimelineStepState.danger
            : TimelineStepState.active);
    final paySubtitle = isPaid
        ? 'Lunas${paymentVerifiedAt != null ? ' • ${formatTimeWib(paymentVerifiedAt!)}' : ''}'
        : isCashPayAtShop
            ? (isCancelled
                ? 'Dibatalkan sebelum bayar di toko'
                : 'Bayar di toko saat tiba (Mode Solo)')
            : (isPaymentProofSubmitted
                ? 'Bukti terkirim — menunggu verifikasi kasir'
                : (isPaymentRejected
                    ? 'Bukti ditolak — unggah ulang'
                    : (isUnpaidExpiredAt(now)
                        ? 'Waktu bayar habis'
                        : 'Menunggu pembayaran QRIS / Transfer')));

    final confirmState = (isCompleted || isInService || arrivedAt != null)
        ? TimelineStepState.completed
        : ((status == 'checked_in' || status == 'on_hold')
            ? TimelineStepState.active
            : TimelineStepState.pending);
    final confirmSubtitle = arrivedAt != null
        ? 'Sudah check-in di lokasi • ${formatTimeWib(arrivedAt!)}'
        : (status == 'on_hold'
            ? 'Dialihkan sementara — hubungi kasir'
            : (status == 'checked_in'
                ? 'Tunjukkan QR Check-In H-10 di kasir'
                : (isCashPayAtShop && isCancelled
                    ? 'Tiket dibatalkan sebelum kedatangan'
                    : 'Menunggu konfirmasi bayar')));

    final serviceState = isCompleted
        ? TimelineStepState.completed
        : (isInService ? TimelineStepState.active : TimelineStepState.pending);
    final serviceSubtitle = isCompleted
        ? (actualDuration != null
            ? 'Durasi aktual ${actualDuration!.round()} menit'
            : 'Selesai dilayani')
        : (isInService
            ? 'Sedang dilayani oleh $barberName'
            : 'Estimasi mulai ${formatTimeWib(estimatedStartTime)}');

    final doneState = isCompleted ? TimelineStepState.completed : TimelineStepState.pending;
    final doneSubtitle = isCompleted
        ? (rating != null ? 'Rating diberikan: ${rating!.stars}/5' : 'Terima kasih telah berkunjung')
        : 'Beri rating setelah layanan selesai';

    final steps = <BookingTimelineStep>[
      BookingTimelineStep(
        title: 'Dibuat',
        subtitle: 'Tiket $ticketNumber diterbitkan',
        state: TimelineStepState.completed,
        timestamp: createdAt,
      ),
      BookingTimelineStep(
        title: 'Bayar',
        subtitle: paySubtitle,
        state: payState,
        timestamp: paymentVerifiedAt,
      ),
      BookingTimelineStep(
        title: 'Terkonfirmasi',
        subtitle: confirmSubtitle,
        state: confirmState,
        timestamp: arrivedAt,
      ),
      BookingTimelineStep(
        title: 'Sedang Dicukur',
        subtitle: serviceSubtitle,
        state: serviceState,
        timestamp: actualStartTime,
      ),
      BookingTimelineStep(
        title: 'Selesai',
        subtitle: doneSubtitle,
        state: doneState,
        timestamp: actualEndTime,
      ),
    ];

    if (isRefundFlow || isCancelled) {
      final branchTitle = isRefundFlow ? 'Refund / Pembatalan' : 'Dibatalkan';
      final branchSubtitle = switch (refundStatus) {
        'requested' => 'Pengajuan refund 10% menunggu persetujuan admin',
        'approved' => 'Refund disetujui — proses pengembalian dana',
        'completed' => 'Dana refund telah dikirim',
        'rejected' => 'Pengajuan refund ditolak admin',
        _ => cancellationReason ?? 'Reservasi telah dibatalkan',
      };
      steps.add(
        BookingTimelineStep(
          title: branchTitle,
          subtitle: branchSubtitle,
          state: refundStatus == 'completed'
              ? TimelineStepState.completed
              : TimelineStepState.danger,
        ),
      );
    }

    return List<BookingTimelineStep>.unmodifiable(steps);
  }
}

@immutable
class CustomerBookingDetail {
  const CustomerBookingDetail({
    required this.booking,
    this.logs = const [],
    this.refundProofSignedUrl,
  });

  final CustomerBooking booking;
  final List<BookingLogEntry> logs;
  final String? refundProofSignedUrl;
}

@immutable
class RescheduleResult {
  const RescheduleResult({
    required this.reservationId,
    required this.ticketNumber,
    required this.queueDate,
    required this.barberId,
    required this.barberName,
    required this.chairNumber,
    required this.estimatedStartTime,
    required this.rescheduleCount,
  });

  factory RescheduleResult.fromMap(Map<String, dynamic> map) => RescheduleResult(
        reservationId: map['reservation_id']?.toString() ?? '',
        ticketNumber: _cleanStr(map['ticket_number']) ?? '-',
        queueDate: map['queue_date']?.toString() ?? '',
        barberId: map['barber_id']?.toString() ?? '',
        barberName: _cleanStr(map['barber_name']) ?? 'Kapster',
        chairNumber: _numToInt(map['chair_number'], fallback: 1),
        estimatedStartTime: _parseUtc(map['estimated_start_time']) ?? DateTime.now().toUtc(),
        rescheduleCount: _numToInt(map['reschedule_count'], fallback: 1),
      );

  final String reservationId;
  final String ticketNumber;
  final String queueDate;
  final String barberId;
  final String barberName;
  final int chairNumber;
  final DateTime estimatedStartTime;
  final int rescheduleCount;
}

class BookingActionFailure implements Exception {
  const BookingActionFailure({
    required this.code,
    required this.message,
  });

  factory BookingActionFailure.fromCode(String rawCode) {
    final normalized = rawCode.trim().toLowerCase();
    return switch (normalized) {
      'unauthenticated' => const BookingActionFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        ),
      'account_suspended' => const BookingActionFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan sementara.',
        ),
      'forbidden_booking_access' => const BookingActionFailure(
          code: 'forbidden_booking_access',
          message: 'Anda tidak memiliki akses ke tiket ini.',
        ),
      'reservation_not_found' || 'invalid_reservation_id' => const BookingActionFailure(
          code: 'reservation_not_found',
          message: 'Data tiket tidak ditemukan.',
        ),
      'cannot_cancel_non_waiting' => const BookingActionFailure(
          code: 'cannot_cancel_non_waiting',
          message: 'Tiket sudah diproses dan tidak dapat dibatalkan langsung.',
        ),
      'payment_already_protected' => const BookingActionFailure(
          code: 'payment_already_protected',
          message: 'Bukti bayar sudah dikirim atau lunas. Gunakan menu Refund jika ingin batal.',
        ),
      'invalid_refund_reason' => const BookingActionFailure(
          code: 'invalid_refund_reason',
          message: 'Alasan refund minimal 5 karakter dan maksimal 500 karakter.',
        ),
      'refund_not_eligible' => const BookingActionFailure(
          code: 'refund_not_eligible',
          message: 'Refund hanya berlaku sebelum check-in fisik di lokasi.',
        ),
      'refund_already_requested' => const BookingActionFailure(
          code: 'refund_already_requested',
          message: 'Pengajuan refund sudah aktif untuk tiket ini.',
        ),
      'refund_payment_not_eligible' => const BookingActionFailure(
          code: 'refund_payment_not_eligible',
          message: 'Hanya pembayaran non-tunai terverifikasi yang dapat diajukan refund.',
        ),
      'withdraw_refund_not_eligible' => const BookingActionFailure(
          code: 'withdraw_refund_not_eligible',
          message: 'Pengajuan refund sudah diproses dan tidak dapat ditarik.',
        ),
      'invalid_rating_stars' => const BookingActionFailure(
          code: 'invalid_rating_stars',
          message: 'Pilih penilaian antara 1 sampai 5 bintang.',
        ),
      'rating_not_eligible' => const BookingActionFailure(
          code: 'rating_not_eligible',
          message: 'Rating hanya dapat diberikan setelah layanan selesai.',
        ),
      'booking_already_rated' => const BookingActionFailure(
          code: 'booking_already_rated',
          message: 'Anda sudah memberikan rating untuk tiket ini.',
        ),
      'reschedule_not_eligible' => const BookingActionFailure(
          code: 'reschedule_not_eligible',
          message: 'Tiket ini tidak memenuhi syarat untuk ubah jadwal.',
        ),
      'reschedule_limit_reached' => const BookingActionFailure(
          code: 'reschedule_limit_reached',
          message: 'Kesempatan ubah jadwal gratis 1x sudah digunakan.',
        ),
      'reschedule_too_late' => const BookingActionFailure(
          code: 'reschedule_too_late',
          message: 'Ubah jadwal gratis hanya berlaku minimal 2 jam sebelum giliran.',
        ),
      'invalid_reschedule_date' => const BookingActionFailure(
          code: 'invalid_reschedule_date',
          message: 'Pilih tanggal baru yang berbeda dalam 14 hari ke depan.',
        ),
      'no_available_barber' => const BookingActionFailure(
          code: 'no_available_barber',
          message: 'Tidak ada kapster aktif pada tanggal baru tersebut.',
        ),
      'tenant_closed' => const BookingActionFailure(
          code: 'tenant_closed',
          message: 'Barbershop sedang tidak menerima perubahan jadwal saat ini.',
        ),
      'network_error' => const BookingActionFailure(
          code: 'network_error',
          message: 'Koneksi internet bermasalah. Periksa jaringan lalu coba lagi.',
        ),
      _ => const BookingActionFailure(
          code: 'booking_action_error',
          message: 'Gagal memproses permintaan tiket. Silakan coba lagi.',
        ),
    };
  }

  factory BookingActionFailure.fromError(Object error) {
    if (error is BookingActionFailure) return error;
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''} ${error.code ?? ''}'.toLowerCase();
      for (final code in _knownCodes) {
        if (raw.contains(code)) return BookingActionFailure.fromCode(code);
      }
      if (error.code == '42501') return BookingActionFailure.fromCode('forbidden_booking_access');
      if (error.code == '23505') return BookingActionFailure.fromCode('booking_already_rated');
      return BookingActionFailure.fromCode('booking_action_error');
    }
    if (error is AuthException) return BookingActionFailure.fromCode('unauthenticated');
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('failed host lookup')) {
      return BookingActionFailure.fromCode('network_error');
    }
    return BookingActionFailure.fromCode('booking_action_error');
  }

  static const List<String> _knownCodes = [
    'reschedule_not_eligible',
    'reschedule_limit_reached',
    'reschedule_too_late',
    'invalid_reschedule_date',
    'no_available_barber',
    'tenant_closed',
    'booking_already_rated',
    'withdraw_refund_not_eligible',
    'refund_payment_not_eligible',
    'refund_already_requested',
    'refund_not_eligible',
    'invalid_refund_reason',
    'payment_already_protected',
    'cannot_cancel_non_waiting',
    'invalid_rating_stars',
    'rating_not_eligible',
    'forbidden_booking_access',
    'invalid_reservation_id',
    'reservation_not_found',
    'account_suspended',
    'unauthenticated',
  ];

  final String code;
  final String message;

  @override
  String toString() => 'BookingActionFailure($code): $message';
}
