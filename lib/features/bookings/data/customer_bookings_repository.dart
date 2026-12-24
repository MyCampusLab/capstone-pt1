import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class CustomerBookingsRepository {
  Future<List<CustomerBooking>> fetchMyBookings(String userId);

  Stream<List<CustomerBooking>> watchMyBookings(String userId);

  Future<CustomerBookingDetail?> fetchBookingDetail(String reservationId);

  Stream<CustomerBookingDetail?> watchBookingDetail(String reservationId);

  Future<void> cancelUnpaidReservation({
    required String reservationId,
    String? reason,
  });

  Future<void> requestBookingRefund({
    required String reservationId,
    required String reason,
  });

  Future<void> withdrawRefundRequest({required String reservationId});

  Future<void> submitBookingRating({
    required String reservationId,
    required int stars,
    String? feedback,
  });

  Future<RescheduleResult> rescheduleBooking({
    required String reservationId,
    required String newQueueDate,
  });
}

class SupabaseCustomerBookingsRepository implements CustomerBookingsRepository {
  SupabaseCustomerBookingsRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const int _signedUrlTtlSeconds = 3600;
  static const String _proofBucket = 'payment-proofs';

  static const String _viewColumns =
      'id, tenant_id, tenant_name, tenant_avatar_url, tenant_phone, tenant_address, '
      'tenant_social_links, customer_id, barber_id, barber_name, barber_avatar_url, '
      'chair_number, service_id, service_name, additional_services, queue_date, '
      'ticket_number, notes, is_smart_dispatch, status, charged_price, '
      'estimated_duration, estimated_start_time, arrived_at, actual_start_time, '
      'actual_end_time, actual_duration, checkin_qr_token, expires_at, '
      'cancellation_reason, refund_amount, refund_admin_fee, refund_status, '
      'refund_note, refund_proof_path, created_at, updated_at, payment_id, '
      'payment_method, unique_code, payment_amount, payment_received_amount, payment_status, proof_locked, '
      'payment_rejection_reason, payment_verified_at, payment_expires_at, '
      'rating_id, rating_stars, rating_feedback, rating_created_at, '
      'reschedule_count, rescheduled_at';

  @override
  Future<List<CustomerBooking>> fetchMyBookings(String userId) async {
    if (!isValidUuid(userId)) return const [];
    try {
      // Single joined query from v_customer_bookings (zero N+1 queries).
      final rows = await _client
          .from('v_customer_bookings')
          .select(_viewColumns)
          .eq('customer_id', userId)
          .order('created_at', ascending: false)
          .limit(100);
      return rows.map(CustomerBooking.fromMap).toList(growable: false);
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  @override
  Stream<List<CustomerBooking>> watchMyBookings(String userId) {
    late final StreamController<List<CustomerBooking>> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final items = await fetchMyBookings(userId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(items);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = BookingActionFailure.fromError(error);
        if (!hasEmitted || failure.code == 'unauthenticated') {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<List<CustomerBooking>>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(userId)) return;
        try {
          channel = _client
              .channel('my-bookings-$userId-${DateTime.now().microsecondsSinceEpoch}')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'customer_id',
                  value: userId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Keep initial snapshot active if Realtime socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup before closing stream controller.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<CustomerBookingDetail?> fetchBookingDetail(String reservationId) async {
    if (!isValidUuid(reservationId)) return null;
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw BookingActionFailure.fromCode('unauthenticated');
    }

    try {
      final bookingRow = await _client
          .from('v_customer_bookings')
          .select(_viewColumns)
          .eq('id', reservationId)
          .eq('customer_id', userId)
          .maybeSingle();
      if (bookingRow == null) return null;

      final booking = CustomerBooking.fromMap(bookingRow);
      final proofUrl = await _resolveRefundProofUrl(
        tenantId: booking.tenantId,
        rawPath: booking.refundProofPath,
      );

      return CustomerBookingDetail(
        booking: booking,
        refundProofSignedUrl: proofUrl,
      );
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  Future<String?> _resolveRefundProofUrl({
    required String tenantId,
    required String? rawPath,
  }) async {
    final path = rawPath?.trim() ?? '';
    if (path.isEmpty || path.contains('..') || path.contains(r'\')) return null;
    final parsed = Uri.tryParse(path);
    if (parsed != null && parsed.hasScheme) {
      // Never load arbitrary external URLs from a database path field.
      return null;
    }
    if (!isValidUuid(tenantId) || !path.startsWith('$tenantId/')) {
      return null;
    }
    try {
      return await _client.storage
          .from(_proofBucket)
          .createSignedUrl(path, _signedUrlTtlSeconds);
    } on Object {
      return null;
    }
  }

  @override
  Stream<CustomerBookingDetail?> watchBookingDetail(String reservationId) {
    late final StreamController<CustomerBookingDetail?> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final detail = await fetchBookingDetail(reservationId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(detail);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = BookingActionFailure.fromError(error);
        if (!hasEmitted || failure.code == 'unauthenticated') {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<CustomerBookingDetail?>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(reservationId)) return;
        try {
          channel = _client
              .channel(
                'booking-detail-$reservationId-${DateTime.now().microsecondsSinceEpoch}',
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: reservationId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'reservation_id',
                  value: reservationId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Keep initial snapshot active if Realtime socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup before closing stream controller.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<void> cancelUnpaidReservation({
    required String reservationId,
    String? reason,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'cancel_unpaid_reservation',
        params: {
          'p_reservation_id': reservationId,
          if (reason != null && reason.trim().isNotEmpty) 'p_reason': reason.trim(),
        },
      );
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  @override
  Future<void> requestBookingRefund({
    required String reservationId,
    required String reason,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'request_booking_refund',
        params: {
          'p_reservation_id': reservationId,
          'p_reason': reason.trim(),
        },
      );
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  @override
  Future<void> withdrawRefundRequest({required String reservationId}) async {
    try {
      await _client.rpc<dynamic>(
        'withdraw_refund_request',
        params: {'p_reservation_id': reservationId},
      );
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  @override
  Future<void> submitBookingRating({
    required String reservationId,
    required int stars,
    String? feedback,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'submit_booking_rating',
        params: {
          'p_reservation_id': reservationId,
          'p_stars': stars,
          if (feedback != null && feedback.trim().isNotEmpty)
            'p_feedback': feedback.trim(),
        },
      );
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }

  @override
  Future<RescheduleResult> rescheduleBooking({
    required String reservationId,
    required String newQueueDate,
  }) async {
    try {
      final raw = await _client.rpc<Object?>(
        'reschedule_customer_booking',
        params: {
          'p_reservation_id': reservationId,
          'p_new_queue_date': newQueueDate.trim(),
        },
      );
      if (raw is Map<String, dynamic>) {
        return RescheduleResult.fromMap(raw);
      }
      if (raw is Map) {
        return RescheduleResult.fromMap(Map<String, dynamic>.from(raw));
      }
      throw BookingActionFailure.fromCode('booking_action_error');
    } on Object catch (error) {
      throw BookingActionFailure.fromError(error);
    }
  }
}

class UnconfiguredCustomerBookingsRepository implements CustomerBookingsRepository {
  const UnconfiguredCustomerBookingsRepository();

  @override
  Future<List<CustomerBooking>> fetchMyBookings(String userId) async => const [];

  @override
  Stream<List<CustomerBooking>> watchMyBookings(String userId) =>
      Stream<List<CustomerBooking>>.value(const []);

  @override
  Future<CustomerBookingDetail?> fetchBookingDetail(String reservationId) async => null;

  @override
  Stream<CustomerBookingDetail?> watchBookingDetail(String reservationId) =>
      const Stream<CustomerBookingDetail?>.empty();

  @override
  Future<void> cancelUnpaidReservation({
    required String reservationId,
    String? reason,
  }) async {
    throw BookingActionFailure.fromCode('booking_action_error');
  }

  @override
  Future<void> requestBookingRefund({
    required String reservationId,
    required String reason,
  }) async {
    throw BookingActionFailure.fromCode('booking_action_error');
  }

  @override
  Future<void> withdrawRefundRequest({required String reservationId}) async {
    throw BookingActionFailure.fromCode('booking_action_error');
  }

  @override
  Future<void> submitBookingRating({
    required String reservationId,
    required int stars,
    String? feedback,
  }) async {
    throw BookingActionFailure.fromCode('booking_action_error');
  }

  @override
  Future<RescheduleResult> rescheduleBooking({
    required String reservationId,
    required String newQueueDate,
  }) async {
    throw BookingActionFailure.fromCode('booking_action_error');
  }
}
