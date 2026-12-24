import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _baseNow = DateTime.utc(2026, 12, 20, 4); // 11:00 WIB

CustomerBooking _makeBooking({
  String id = 'res-1',
  String status = 'checked_in',
  PaymentStatus paymentStatus = PaymentStatus.verified,
  PaymentMethodType paymentMethod = PaymentMethodType.qris,
  bool proofLocked = false,
  double paymentAmount = 45023,
  DateTime? estimatedStartTime,
  DateTime? arrivedAt,
  DateTime? expiresAt,
  String? refundStatus,
  String? tenantPhone = '0878-9690-3760',
  Map<String, String> tenantSocialLinks = const {},
  BookingRating? rating,
  String? paymentId = '55555555-5555-4555-8555-555555555501',
  String? checkinQrToken = 'qr-token-abc123',
}) =>
    CustomerBooking(
      id: id,
      tenantId: '11111111-1111-4111-8111-111111111101',
      tenantName: 'Febrian Barbershop',
      barberId: '22222222-2222-4222-8222-222222220101',
      barberName: 'Febrian (Febri)',
      chairNumber: 1,
      serviceId: '33333333-3333-4333-8333-333333330103',
      serviceName: 'Gentleman Cut',
      queueDate: '2026-12-20',
      ticketNumber: 'S-01',
      status: status,
      chargedPrice: 45000,
      estimatedDuration: 45,
      estimatedStartTime: estimatedStartTime ?? _baseNow,
      createdAt: _baseNow.subtract(const Duration(hours: 1)),
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      paymentAmount: paymentAmount,
      proofLocked: proofLocked,
      arrivedAt: arrivedAt,
      expiresAt: expiresAt,
      refundStatus: refundStatus,
      paymentId: paymentId,
      tenantPhone: tenantPhone,
      tenantSocialLinks: tenantSocialLinks,
      rating: rating,
      checkinQrToken: checkinQrToken,
    );

void main() {
  group('CustomerBooking tabs and status flags', () {
    test('classifies all 5 tabs accurately', () {
      expect(
        _makeBooking(status: 'waiting', paymentStatus: PaymentStatus.pending)
            .tabCategoryAt(_baseNow),
        BookingTabCategory.unpaid,
      );
      expect(_makeBooking().tabCategoryAt(_baseNow), BookingTabCategory.scheduled);
      expect(
        _makeBooking(status: 'on_hold').tabCategoryAt(_baseNow),
        BookingTabCategory.scheduled,
      );
      expect(
        _makeBooking(status: 'cancellation_requested', refundStatus: 'requested')
            .tabCategoryAt(_baseNow),
        BookingTabCategory.scheduled,
      );
      expect(
        _makeBooking(status: 'in_service').tabCategoryAt(_baseNow),
        BookingTabCategory.inProgress,
      );
      expect(
        _makeBooking(status: 'completed').tabCategoryAt(_baseNow),
        BookingTabCategory.completed,
      );
      expect(
        _makeBooking(status: 'cancelled').tabCategoryAt(_baseNow),
        BookingTabCategory.cancelled,
      );
    });

    test('computes unpaid expiry and payment/cancel eligibility', () {
      final activeUnpaid = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.pending,
        expiresAt: _baseNow.add(const Duration(minutes: 10)),
      );
      expect(activeUnpaid.isUnpaidExpiredAt(_baseNow), isFalse);
      expect(activeUnpaid.canPayNowAt(_baseNow), isTrue);
      expect(activeUnpaid.canCancelUnpaidAt(_baseNow), isTrue);

      final expiredUnpaid = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.pending,
        expiresAt: _baseNow,
      );
      expect(expiredUnpaid.isUnpaidExpiredAt(_baseNow), isTrue);
      expect(expiredUnpaid.canPayNowAt(_baseNow), isFalse);
      expect(expiredUnpaid.canCancelUnpaidAt(_baseNow), isTrue);

      final awaitingProof = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.proofSubmitted,
        proofLocked: true,
        expiresAt: _baseNow.subtract(const Duration(minutes: 5)),
      );
      expect(awaitingProof.isUnpaidExpiredAt(_baseNow), isFalse);
      expect(awaitingProof.canPayNowAt(_baseNow), isFalse);
      expect(awaitingProof.canCancelUnpaidAt(_baseNow), isFalse);

      final rejectedWithinGrace = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.rejected,
        expiresAt: _baseNow.add(const Duration(minutes: 8)),
      );
      expect(rejectedWithinGrace.isUnpaidExpiredAt(_baseNow), isFalse);
      expect(rejectedWithinGrace.canPayNowAt(_baseNow), isTrue);

      final rejectedPastGrace = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.rejected,
        expiresAt: _baseNow.subtract(const Duration(minutes: 1)),
      );
      expect(rejectedPastGrace.isUnpaidExpiredAt(_baseNow), isTrue);
      expect(rejectedPastGrace.canPayNowAt(_baseNow), isFalse);
    });

    test('computes all 4 H-10 check-in phases', () {
      // 30 minutes before start -> notYetOpen
      expect(
        _makeBooking(estimatedStartTime: _baseNow.add(const Duration(minutes: 30)))
            .checkInPhaseAt(_baseNow),
        H10CheckInPhase.notYetOpen,
      );
      // Exactly H-10 -> openNow
      expect(
        _makeBooking(estimatedStartTime: _baseNow.add(const Duration(minutes: 10)))
            .checkInPhaseAt(_baseNow),
        H10CheckInPhase.openNow,
      );
      // Already scanned -> checkedInAtShop
      expect(
        _makeBooking(
          estimatedStartTime: _baseNow,
          arrivedAt: _baseNow.subtract(const Duration(minutes: 3)),
        ).checkInPhaseAt(_baseNow),
        H10CheckInPhase.checkedInAtShop,
      );
      // Past T+10 or on_hold -> lateHold
      expect(
        _makeBooking(estimatedStartTime: _baseNow.subtract(const Duration(minutes: 11)))
            .checkInPhaseAt(_baseNow),
        H10CheckInPhase.lateHold,
      );
      expect(
        _makeBooking(status: 'on_hold', estimatedStartTime: _baseNow.add(const Duration(minutes: 30)))
            .checkInPhaseAt(_baseNow),
        H10CheckInPhase.lateHold,
      );
      // on_hold MUST win over arrivedAt != null
      expect(
        _makeBooking(
          status: 'on_hold',
          arrivedAt: _baseNow.subtract(const Duration(minutes: 5)),
          estimatedStartTime: _baseNow,
        ).checkInPhaseAt(_baseNow),
        H10CheckInPhase.lateHold,
      );
    });

    test('computes 10% refund preview, action guards, and WhatsApp allowlist', () {
      final eligible = _makeBooking();
      final preview = eligible.previewRefundAmounts();
      expect(preview.adminFee, 4502);
      expect(preview.netRefund, 40521);
      expect(eligible.canRequestRefund, isTrue);
      expect(eligible.canWithdrawRefund, isFalse);

      // Whole-Rupiah rounding preserves exact sum on half-Rupiah amounts (45025)
      final halfPreview = _makeBooking(paymentAmount: 45025).previewRefundAmounts();
      expect(halfPreview.adminFee + halfPreview.netRefund, 45025);

      // Missing paymentId blocks pay now & refund
      final orphanUnpaid = _makeBooking(
        status: 'waiting',
        paymentStatus: PaymentStatus.pending,
        paymentId: null,
      );
      expect(orphanUnpaid.canPayNowAt(_baseNow), isFalse);
      expect(_makeBooking(paymentId: null).canRequestRefund, isFalse);

      final arrived = _makeBooking(arrivedAt: _baseNow);
      expect(arrived.canRequestRefund, isFalse);

      final cash = _makeBooking(paymentMethod: PaymentMethodType.cash);
      expect(cash.canRequestRefund, isFalse);

      final pendingRefund = _makeBooking(
        status: 'cancellation_requested',
        refundStatus: 'requested',
      );
      expect(pendingRefund.canRequestRefund, isFalse);
      expect(pendingRefund.canWithdrawRefund, isTrue);

      final completed = _makeBooking(status: 'completed');
      expect(completed.canSubmitRating, isTrue);
      expect(completed.canRebook, isTrue);

      final rated = _makeBooking(
        status: 'completed',
        rating: const BookingRating(id: 'r-1', stars: 5, feedback: 'Mantap'),
      );
      expect(rated.canSubmitRating, isFalse);

      // Sanitizes phishing WhatsApp links and builds valid wa.me fallback from phone
      final fallbackWa = _makeBooking(
        tenantSocialLinks: const {'whatsapp': 'https://evil.example/wa'},
      );
      expect(fallbackWa.resolvedWhatsAppUri.toString(), 'https://wa.me/6287896903760');
    });

    test('evaluates 1x free reschedule eligibility and pending online cash cancellation', () {
      final farFuture = _baseNow.add(const Duration(hours: 3));
      final soonFuture = _baseNow.add(const Duration(minutes: 90));

      expect(_makeBooking(estimatedStartTime: farFuture).canRescheduleAt(_baseNow), isTrue);
      expect(_makeBooking(estimatedStartTime: soonFuture).canRescheduleAt(_baseNow), isFalse);
      expect(
        _makeBooking(
          estimatedStartTime: farFuture,
          arrivedAt: _baseNow,
        ).canRescheduleAt(_baseNow),
        isFalse,
      );
      expect(
        CustomerBooking.fromMap({
          'id': 'res-used',
          'tenant_id': 't-1',
          'tenant_name': 'Febrian',
          'barber_id': 'b-1',
          'barber_name': 'Febri',
          'service_id': 's-1',
          'service_name': 'Cut Only',
          'queue_date': '2026-12-25',
          'status': 'checked_in',
          'estimated_start_time': farFuture.toIso8601String(),
          'payment_method': 'qris',
          'payment_status': 'verified',
          'reschedule_count': 1,
        }).canRescheduleAt(_baseNow),
        isFalse,
      );

      final pendingCash = _makeBooking(
        estimatedStartTime: farFuture,
        paymentMethod: PaymentMethodType.cash,
        paymentStatus: PaymentStatus.pending,
      );
      expect(pendingCash.canRescheduleAt(_baseNow), isTrue);
      expect(pendingCash.canCancelUnpaidAt(_baseNow), isTrue);
    });

    test('builds 5-point timeline and appends refund branch when applicable', () {
      final normalSteps = _makeBooking().buildTimelineSteps(nowUtc: _baseNow);
      expect(normalSteps.length, 5);
      expect(normalSteps.map((s) => s.title).toList(), [
        'Dibuat',
        'Bayar',
        'Terkonfirmasi',
        'Sedang Dicukur',
        'Selesai',
      ]);

      final refundSteps = _makeBooking(
        status: 'cancellation_requested',
        refundStatus: 'requested',
      ).buildTimelineSteps(nowUtc: _baseNow);
      expect(refundSteps.length, 6);
      expect(refundSteps.last.title, 'Refund / Pembatalan');
      expect(refundSteps.last.state, TimelineStepState.danger);

      final cashPendingSteps = _makeBooking(
        paymentMethod: PaymentMethodType.cash,
        paymentStatus: PaymentStatus.pending,
      ).buildTimelineSteps(nowUtc: _baseNow);
      expect(cashPendingSteps[1].state, TimelineStepState.active);
      expect(cashPendingSteps[1].subtitle, 'Bayar di toko saat tiba (Mode Solo)');

      final cashCancelledSteps = _makeBooking(
        status: 'cancelled',
        paymentMethod: PaymentMethodType.cash,
        paymentStatus: PaymentStatus.pending,
      ).buildTimelineSteps(nowUtc: _baseNow);
      expect(cashCancelledSteps[1].state, TimelineStepState.danger);
      expect(cashCancelledSteps[1].subtitle, 'Dibatalkan sebelum bayar di toko');
      expect(cashCancelledSteps[2].subtitle, 'Tiket dibatalkan sebelum kedatangan');
    });
  });

  group('BookingActionFailure.fromError', () {
    test('maps every Migration 10 SQL error code cleanly', () {
      final codes = [
        'unauthenticated',
        'account_suspended',
        'forbidden_booking_access',
        'reservation_not_found',
        'cannot_cancel_non_waiting',
        'payment_already_protected',
        'invalid_refund_reason',
        'refund_not_eligible',
        'refund_already_requested',
        'refund_payment_not_eligible',
        'withdraw_refund_not_eligible',
        'invalid_rating_stars',
        'rating_not_eligible',
        'booking_already_rated',
        'reschedule_not_eligible',
        'reschedule_limit_reached',
        'reschedule_too_late',
        'invalid_reschedule_date',
        'no_available_barber',
        'tenant_closed',
      ];
      for (final code in codes) {
        final failure = BookingActionFailure.fromError(
          PostgrestException(message: code, code: 'P0001'),
        );
        expect(failure.code, code);
        expect(failure.message, isNotEmpty);
      }
      expect(
        BookingActionFailure.fromError(const AuthException('expired')).code,
        'unauthenticated',
      );
      expect(
        BookingActionFailure.fromError(const PostgrestException(message: 'dup', code: '23505')).code,
        'booking_already_rated',
      );
      expect(
        BookingActionFailure.fromError(const PostgrestException(message: 'denied', code: '42501')).code,
        'forbidden_booking_access',
      );
      expect(
        BookingActionFailure.fromError(const PostgrestException(message: 'invalid_reservation_id', code: '22023')).code,
        'reservation_not_found',
      );
    });
  });
}
