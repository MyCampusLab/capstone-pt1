import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('validateScannedCheckInPayload', () {
    test('accepts valid 32-char hex token and trims whitespace', () {
      const sampleToken = 'aabbccdd00112233aabbccdd00112233';
      final result = validateScannedCheckInPayload('  $sampleToken  ');
      expect(result.token, sampleToken);
      expect(result.errorMessage, isNull);
    });

    test('rejects EMVCo QRIS payload with helpful message', () {
      final result = validateScannedCheckInPayload('00020101021226580014ID.CO.QRIS.WWW');
      expect(result.token, isNull);
      expect(result.errorMessage, contains('QRIS pembayaran'));
    });

    test('rejects empty, short, or URL payloads', () {
      expect(validateScannedCheckInPayload('   ').token, isNull);
      expect(validateScannedCheckInPayload('short123').token, isNull);
      expect(validateScannedCheckInPayload('https://evil.example/qr').token, isNull);
    });
  });

  group('generateWalkInGuestName', () {
    test('produces deterministic 4-digit Walk-in name', () {
      final name = generateWalkInGuestName(DateTime.utc(2026, 12, 20, 3));
      expect(name, matches(RegExp(r'^Walk-in #\d{4}$')));
    });
  });

  group('LiveQueueBoard & LiveQueueItem', () {
    final now = DateTime.utc(2026, 12, 20, 5);
    final board = LiveQueueBoard.fromMap({
      'tenant_id': '11111111-1111-4111-8111-111111111101',
      'tenant_name': 'Febrian Barbershop',
      'tenant_is_open': true,
      'tenant_is_active': true,
      'queue_date': '2026-12-20',
      'server_now': now.toIso8601String(),
      'total_count': 4,
      'barbers': const [
        {
          'id': 'b1',
          'name': 'Febrian',
          'chair_number': 1,
          'is_on_duty': true,
          'is_reserve_chair': false,
          'speed_val': 27.5,
        },
        {
          'id': 'b2',
          'name': 'Cadangan',
          'chair_number': 4,
          'is_on_duty': true,
          'is_reserve_chair': true,
          'speed_val': 30.0,
        },
      ],
      'items': [
        {
          'id': 'q1',
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'ticket_number': 'S-01',
          'queue_date': '2026-12-20',
          'booking_type': 'online',
          'is_smart_dispatch': true,
          'status': 'in_service',
          'customer_name': 'Raka',
          'barber_id': 'b1',
          'barber_name': 'Febrian',
          'chair_number': 1,
          'service_id': 's1',
          'service_name': 'Cut Only',
          'additional_services': const [
            {'name': 'Trim'},
          ],
          'charged_price': 50000,
          'estimated_duration': 30,
          'estimated_start_time': now.subtract(const Duration(minutes: 10)).toIso8601String(),
          'actual_start_time': now.subtract(const Duration(seconds: 75)).toIso8601String(),
          'payment_method': 'qris',
          'payment_status': 'verified',
        },
        {
          'id': 'q2',
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'ticket_number': 'W-01',
          'queue_date': '2026-12-20',
          'booking_type': 'walk_in',
          'is_smart_dispatch': false,
          'status': 'checked_in',
          'customer_name': 'Walk-in #1234',
          'barber_id': 'b1',
          'barber_name': 'Febrian',
          'chair_number': 1,
          'service_id': 's1',
          'service_name': 'Cut Only',
          'charged_price': 45000,
          'estimated_duration': 25,
          'estimated_start_time': now.toIso8601String(),
          'arrived_at': now.toIso8601String(),
          'payment_method': 'qris',
          'payment_status': 'pending',
        },
        {
          'id': 'q3',
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'ticket_number': 'S-02',
          'queue_date': '2026-12-20',
          'booking_type': 'online',
          'is_smart_dispatch': true,
          'status': 'waiting',
          'customer_name': 'Budi',
          'barber_id': 'b2',
          'barber_name': 'Cadangan',
          'chair_number': 4,
          'service_id': 's1',
          'service_name': 'Cut Only',
          'charged_price': 40000,
          'estimated_duration': 30,
          'estimated_start_time': now.add(const Duration(minutes: 30)).toIso8601String(),
          'payment_method': 'transfer_manual',
          'payment_status': 'proof_submitted',
        },
        {
          'id': 'q4',
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'ticket_number': 'S-03',
          'queue_date': '2026-12-20',
          'booking_type': 'online',
          'is_smart_dispatch': true,
          'status': 'completed',
          'customer_name': 'Tono',
          'barber_id': 'b2',
          'service_id': 's1',
          'service_name': 'Cut Only',
          'charged_price': 40000,
          'estimated_duration': 30,
          'estimated_start_time': now.subtract(const Duration(hours: 1)).toIso8601String(),
          'actual_duration_seconds': 1520,
        },
      ],
    });

    test('computes status counts, chair filtering, and active chair lock', () {
      expect(board.totalCount, 4);
      expect(board.hasAnyInService, isTrue);
      expect(board.countForStatus(LiveQueueStatusFilter.live), 2);
      expect(board.countForStatus(LiveQueueStatusFilter.waiting), 1);
      expect(board.countForStatus(LiveQueueStatusFilter.completed), 1);
      expect(board.countForStatus(LiveQueueStatusFilter.cancelled), 0);
      expect(board.countForStatus(LiveQueueStatusFilter.all), 4);

      expect(
        board.filteredItems(statusFilter: LiveQueueStatusFilter.live, barberId: 'b1').length,
        2,
      );
      expect(
        board.filteredItems(statusFilter: LiveQueueStatusFilter.live, barberId: 'b2'),
        isEmpty,
      );
      expect(
        board.hasActiveInServiceForBarber('b1', excludingReservationId: 'q2'),
        isTrue,
      );
      expect(
        board.hasActiveInServiceForBarber('b1', excludingReservationId: 'q1'),
        isFalse,
      );
      expect(board.hasActiveInServiceForBarber('b2'), isFalse);
    });

    test('formats serviceSummary, stopwatch, and unpaid walk-in flags', () {
      expect(board.items[0].serviceSummary, 'Cut Only + Trim');
      expect(board.items[0].formattedStopwatchAt(now), '01:15');
      expect(board.items[1].isWalkInUnpaid, isTrue);
      expect(board.items[2].hasPendingProof, isTrue);
      expect(board.items[3].formattedStopwatchAt(now), '25:20');
      expect(board.barbers[1].chipLabel, 'Kursi #4 · Cadangan (Cadangan)');
    });
  });

  group('PartnerQueueFailure & BookingRequest extensions', () {
    test('maps PostgREST RPC codes accurately', () {
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'x', code: 'PGRST301'))
            .isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'account_suspended'))
            .isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'barber_already_in_service'))
            .code,
        'barber_already_in_service',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'payment_not_verified'))
            .code,
        'payment_not_verified',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'checkin_wrong_date'))
            .code,
        'checkin_wrong_date',
      );
      expect(
        PartnerQueueFailure.fromError(
          const PostgrestException(message: 'cancellation_reason_required'),
        ).code,
        'cancellation_reason_required',
      );
      expect(
        PartnerQueueFailure.fromError(
          const PostgrestException(message: 'payment_proof_pending_review'),
        ).code,
        'payment_proof_pending_review',
      );
      expect(
        PartnerQueueFailure.fromError(
          const PostgrestException(message: 'verified_online_requires_refund'),
        ).code,
        'verified_online_requires_refund',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'invalid_note')).code,
        'invalid_note',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'invalid_payment_state'))
            .code,
        'invalid_payment_state',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'payment_not_found')).code,
        'payment_not_found',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'reservation_not_waiting'))
            .code,
        'reservation_not_waiting',
      );
      expect(
        PartnerQueueFailure.fromError(const AuthException('JWT expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerQueueFailure.fromError(
          const PostgrestException(message: 'JWT expired', code: '42501'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerQueueFailure.fromError(
          const PostgrestException(message: 'permission denied', code: '42501'),
        ).isAuthBlocked,
        isTrue,
      );
    });

    test('BookingRequest emits walk_in and reserve chair eligibility respects flag', () {
      const req = BookingRequest(
        tenantId: '11111111-1111-4111-8111-111111111101',
        serviceId: '33333333-3333-4333-8333-333333330103',
        additionalServices: [],
        queueDate: '2026-12-20',
        customerName: 'Walk-in #001',
        isSmartDispatch: true,
        paymentMethod: 'cash',
        bookingType: 'walk_in',
      );
      expect(req.toJson()['booking_type'], 'walk_in');

      const reserve = BarberOption(
        id: 'b-res',
        tenantId: 't1',
        name: 'Cadangan',
        chairNumber: 4,
        speedVal: 27.5,
        isOnDuty: true,
        isReserveChair: true,
        isActive: true,
      );
      expect(
        reserve.isEligibleOnDate(
          dateKey: '2026-12-20',
          offDates: const {},
          tenantDefaultOffDay: null,
        ),
        isFalse,
      );
      expect(
        reserve.isEligibleOnDate(
          dateKey: '2026-12-20',
          offDates: const {},
          tenantDefaultOffDay: null,
          allowReserveChair: true,
        ),
        isTrue,
      );
    });

    test('parses Sprint 4 break reason, isUnpaidPayAtShop, PosCheckoutResult, and error codes', () {
      const pausedBarber = LiveQueueBarber(
        id: 'b3',
        name: 'Dinar',
        chairNumber: 2,
        isOnDuty: false,
        isReserveChair: false,
        speedVal: 25,
        breakReason: 'shalat',
      );
      expect(pausedBarber.breakReasonLabel, 'Shalat');
      expect(pausedBarber.chipLabel, 'Kursi #2 · Dinar (Jeda: Shalat)');

      final parsedBarber = LiveQueueBarber.fromMap(const {
        'id': 'b4',
        'name': 'Riyanto',
        'chair_number': 1,
        'is_on_duty': false,
        'is_reserve_chair': false,
        'speed_val': 24,
        'break_reason': 'urusan_toko',
        'break_started_at': '2026-12-25T05:00:00Z',
      });
      expect(parsedBarber.breakReasonLabel, 'Urusan Toko');
      expect(parsedBarber.breakStartedAt, DateTime.utc(2026, 12, 25, 5));

      final onlineCashUnpaid = LiveQueueItem.fromMap(const {
        'id': 'q-solo',
        'tenant_id': 't1',
        'ticket_number': 'S-09',
        'queue_date': '2026-12-25',
        'booking_type': 'online',
        'status': 'in_service',
        'customer_name': 'Fajar',
        'barber_id': 'b1',
        'service_id': 's1',
        'charged_price': 35000,
        'estimated_duration': 25,
        'estimated_start_time': '2026-12-25T05:00:00Z',
        'payment_method': 'cash',
        'payment_status': 'pending',
      });
      expect(onlineCashUnpaid.isWalkInUnpaid, isFalse);
      expect(onlineCashUnpaid.isUnpaidPayAtShop, isTrue);

      final onlineQrisPending = LiveQueueItem.fromMap(const {
        'id': 'q-qris',
        'tenant_id': 't1',
        'ticket_number': 'S-10',
        'queue_date': '2026-12-25',
        'booking_type': 'online',
        'status': 'waiting',
        'customer_name': 'Eka',
        'barber_id': 'b1',
        'service_id': 's1',
        'charged_price': 35000,
        'estimated_duration': 25,
        'estimated_start_time': '2026-12-25T05:30:00Z',
        'payment_method': 'qris',
        'payment_status': 'pending',
      });
      expect(onlineQrisPending.isUnpaidPayAtShop, isFalse);

      final checkout = PosCheckoutResult.fromMap(const {
        'reservation_id': 'q-solo',
        'ticket_number': 'S-09',
        'status': 'completed',
        'payment_id': 'p-1',
        'payment_method': 'qris',
        'payment_status': 'verified',
        'amount': 35000,
        'actual_duration': 18.5,
      });
      expect(checkout.paymentMethod, 'qris');
      expect(checkout.amount, 35000);
      expect(checkout.actualDuration, 18.5);

      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'barber_has_active_service'))
            .code,
        'barber_has_active_service',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'invalid_break_reason'))
            .code,
        'invalid_break_reason',
      );
      expect(
        PartnerQueueFailure.fromError(const PostgrestException(message: 'invalid_payment_method'))
            .code,
        'invalid_payment_method',
      );
    });
  });
}
