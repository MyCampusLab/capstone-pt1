import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('formatChairStopwatch', () {
    test('clamps negative duration to 00:00', () {
      expect(formatChairStopwatch(const Duration(seconds: -45)), '00:00');
    });

    test('formats under one hour as MM:SS', () {
      expect(formatChairStopwatch(const Duration(minutes: 4, seconds: 7)), '04:07');
      expect(formatChairStopwatch(const Duration(minutes: 59, seconds: 59)), '59:59');
    });

    test('formats one hour or more as H:MM:SS', () {
      expect(
        formatChairStopwatch(const Duration(hours: 1, minutes: 2, seconds: 9)),
        '1:02:09',
      );
    });
  });

  group('BarbermanChairConsole.fromMap', () {
    test('parses chair data, strips price maps if present, and derives hero/queue splits', () {
      final serverNow = DateTime.utc(2026, 12, 20, 4, 15);
      final console = BarbermanChairConsole.fromMap(
        <String, dynamic>{
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'tenant_name': 'Febrian Barbershop',
          'tenant_is_open': true,
          'tenant_is_active': true,
          'today_wib': '2026-12-20',
          'server_now': serverNow.toIso8601String(),
          'barber': const <String, dynamic>{
            'id': 'b-1',
            'name': 'Raka',
            'chair_number': 2,
            'is_on_duty': true,
            'is_active': true,
            'is_reserve_chair': false,
            'speed_val': 26.5,
          },
          'summary': const <String, dynamic>{
            'completed_today': 4,
            'actionable_queue_count': 3,
            'waiting_checkin_count': 1,
            'avg_actual_duration_min': 24.4,
          },
          'active_reservation': null,
          'upcoming_queue': const <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'q-1',
              'ticket_number': 'S-01',
              'queue_date': '2026-12-20',
              'booking_type': 'online',
              'is_smart_dispatch': true,
              'status': 'checked_in',
              'customer_name': 'Budi',
              'notes': 'Fade tipis',
              'service_id': 's-1',
              'service_name': 'Cut Only',
              'additional_service_names': <Object>[
                'Hair Wash',
                <String, dynamic>{'name': 'Pomade', 'price': 15000},
              ],
              'estimated_duration': 30,
              'fuzzy_crisp_duration': 28.4,
              'estimated_start_time': '2026-12-20T04:10:00Z',
              'last_called_at': '2026-12-20T04:14:40Z',
              'call_count': 2,
            },
            <String, dynamic>{
              'id': 'q-2',
              'ticket_number': 'S-02',
              'queue_date': '2026-12-20',
              'booking_type': 'walk_in',
              'status': 'checked_in',
              'customer_name': 'Walk-in #1234',
              'service_id': 's-1',
              'service_name': 'Cut Only',
              'estimated_duration': 25,
              'fuzzy_crisp_duration': 0,
              'estimated_start_time': '2026-12-20T04:40:00Z',
            },
            <String, dynamic>{
              'id': 'q-3',
              'ticket_number': 'S-03',
              'queue_date': '2026-12-20',
              'booking_type': 'online',
              'status': 'on_hold',
              'customer_name': 'Deni',
              'service_id': 's-1',
              'service_name': 'Cut Only',
              'estimated_duration': 25,
              'fuzzy_crisp_duration': 25,
              'estimated_start_time': '2026-12-20T03:50:00Z',
            },
            <String, dynamic>{
              'id': 'q-4',
              'ticket_number': 'S-04',
              'queue_date': '2026-12-20',
              'booking_type': 'online',
              'status': 'waiting',
              'customer_name': 'Andi',
              'service_id': 's-1',
              'service_name': 'Cut Only',
              'estimated_duration': 30,
              'fuzzy_crisp_duration': 30,
              'estimated_start_time': '2026-12-20T05:10:00Z',
            },
          ],
        },
        isRealtimeConnected: true,
      );

      expect(console.barber.chairLabel, 'KURSI #02');
      expect(console.summary.avgDurationLabel, '24 mnt');
      expect(console.isRealtimeConnected, isTrue);
      expect(console.hasInService, isFalse);
      expect(console.canStartCut, isTrue);
      expect(console.isShiftLockActive, isFalse);
      expect(console.nextReadyReservation?.id, 'q-1');
      expect(console.nextReadyReservation?.additionalServiceNames, ['Hair Wash', 'Pomade']);
      expect(console.nextReadyReservation?.remainingCallCooldownSeconds(serverNow), 40);
      expect(console.nextReadyReservation?.targetFuzzyMinutes, 28);
      expect(console.remainingActionableQueue.map((e) => e.id), ['q-2', 'q-3']);
      expect(console.waitingCheckInQueue.map((e) => e.id), ['q-4']);
      expect(console.hasActiveCallCooldownAt(serverNow), isTrue);
      expect(console.hasActiveCallCooldownAt(serverNow.add(const Duration(seconds: 41))), isFalse);
    });

    test('computes negative elapsed clamp and progress ratios cleanly', () {
      final start = DateTime.utc(2026, 12, 20, 5);
      final item = BarbermanQueueItem(
        id: 'q-1',
        ticketNumber: 'S-01',
        queueDate: '2026-12-20',
        bookingType: 'online',
        isSmartDispatch: true,
        status: 'in_service',
        customerName: 'Tamu',
        serviceId: 's-1',
        serviceName: 'Cut',
        additionalServiceNames: const [],
        estimatedDuration: 20,
        fuzzyCrispDuration: 20,
        estimatedStartTime: start,
        actualStartTime: start,
        callCount: 0,
      );

      expect(item.elapsedDurationAt(start.subtract(const Duration(seconds: 10))), Duration.zero);
      expect(item.progressRatioAt(start.add(const Duration(minutes: 10))), closeTo(0.5, 0.001));
      expect(item.progressRatioAt(start.add(const Duration(minutes: 22))), closeTo(1.1, 0.001));
      expect(item.progressRatioAt(start.add(const Duration(minutes: 26))), closeTo(1.3, 0.001));
      expect(item.displayTicketNumber, '#S-01');
      expect(
        item.copyWith().copyWith(lastCalledAt: start).remainingCallCooldownSeconds(
              start.subtract(const Duration(seconds: 5)),
            ),
        60,
      );
    });
  });

  group('BarbermanConsoleFailure.fromError', () {
    test('maps backend error codes to Indonesian messages and flags', () {
      final unlinked = BarbermanConsoleFailure.fromError(
        const PostgrestException(message: 'barber_chair_not_linked', code: 'P0002'),
      );
      expect(unlinked.code, 'barber_chair_not_linked');
      expect(unlinked.needsSignOutOption, isTrue);

      final suspended = BarbermanConsoleFailure.fromError(
        const PostgrestException(message: 'account_suspended', code: '42501'),
      );
      expect(suspended.isAuthBlocked, isTrue);
      expect(suspended.needsSignOutOption, isTrue);

      expect(
        BarbermanConsoleFailure.fromError(const AuthException('expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'tenant_inactive', code: '42501'),
        ).code,
        'tenant_inactive',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'barber_inactive', code: 'P0001'),
        ).code,
        'barber_inactive',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'barber_off_duty', code: 'P0001'),
        ).code,
        'barber_off_duty',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'barber_has_in_service_queue', code: 'P0001'),
        ).code,
        'barber_has_in_service_queue',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'barber_has_active_service', code: 'P0001'),
        ).code,
        'barber_has_in_service_queue',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'barber_already_in_service', code: 'P0001'),
        ).code,
        'barber_already_in_service',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'reservation_barber_changed', code: '40001'),
        ).code,
        'reservation_barber_changed',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'call_cooldown_active', code: 'P0001'),
        ).code,
        'call_cooldown_active',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'call_limit_reached', code: 'P0001'),
        ).code,
        'call_limit_reached',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'invalid_call_status', code: '22023'),
        ).code,
        'invalid_call_status',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'invalid_duty_status', code: '22023'),
        ).code,
        'invalid_duty_status',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'Reservation not found', code: 'P0002'),
        ).code,
        'reservation_not_found',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'Invalid status transition: waiting -> completed', code: '22023'),
        ).code,
        'invalid_transition',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'cannot_modify_future_reservation', code: '22023'),
        ).code,
        'future_reservation_blocked',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(
            message: 'Barberman may only start, hold, restore, or finish their own chair queue',
            code: '42501',
          ),
        ).code,
        'forbidden_chair_action',
      );
      expect(
        BarbermanConsoleFailure.fromError(
          const PostgrestException(message: 'invalid_break_reason', code: '22023'),
        ).code,
        'invalid_break_reason',
      );
    });

    test('parses break_reason and break_started_at on BarbermanChairProfile', () {
      final profile = BarbermanChairProfile.fromMap(const {
        'id': 'b-1',
        'name': 'Raka',
        'chair_number': 1,
        'is_on_duty': false,
        'is_active': true,
        'is_reserve_chair': false,
        'speed_val': 26.5,
        'break_reason': 'shalat',
        'break_started_at': '2026-12-25T05:10:00Z',
      });
      expect(profile.breakReason, 'shalat');
      expect(profile.breakReasonLabel, 'Shalat');
      expect(profile.breakStartedAt, DateTime.utc(2026, 12, 25, 5, 10));
      expect(profile.copyWith(isOnDuty: true, clearBreak: true).breakReason, isNull);
    });
  });
}
