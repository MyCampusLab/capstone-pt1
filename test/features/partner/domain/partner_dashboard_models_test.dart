import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/partner/data/partner_dashboard_repository.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockSupabaseClient extends Mock implements SupabaseClient {}

void main() {
  group('PartnerDashboardSummary.fromMap', () {
    test('parses valid payload including next_schedule and WIB HH:mm formatting', () {
      final summary = PartnerDashboardSummary.fromMap(const {
        'tenant_id': '11111111-1111-4111-8111-111111111101',
        'tenant_name': 'Febrian Barbershop',
        'tenant_slug': 'febrian-barbershop',
        'is_open': true,
        'is_active': true,
        'open_time': '09:00',
        'close_time': '21:00',
        'default_off_day': null,
        'today_wib': '2026-12-20',
        'verification_today': 2,
        'scheduled_today': 5,
        'active_today': 1,
        'unpaid_today': 3,
        'completed_today': 8,
        'cancelled_today': 1,
        'proof_submitted_total': 4,
        'unmatched_payments_count': 2,
        'pending_verification_badge': 6,
        'live_queue_badge': 6,
        'pending_refunds_badge': 1,
        'next_schedule': {
          'reservation_id': 'res-1',
          'ticket_number': 'S-04',
          'customer_name': 'Bagas Saputra',
          'status': 'checked_in',
          'estimated_start_time': '2026-12-20T06:30:00Z',
          'estimated_duration': 35,
          'barber_name': 'Febrian',
          'chair_number': 1,
          'service_name': 'Cut Only',
          'arrived_at': '2026-12-20T06:18:00Z',
          'is_smart_dispatch': true,
        },
      });

      expect(summary.tenantName, 'Febrian Barbershop');
      expect(summary.isOpen, isTrue);
      expect(summary.isActive, isTrue);
      expect(summary.isRealtimeConnected, isTrue);
      expect(summary.verificationToday, 2);
      expect(summary.scheduledToday, 5);
      expect(summary.activeToday, 1);
      expect(summary.unpaidToday, 3);
      expect(summary.completedToday, 8);
      expect(summary.cancelledToday, 1);
      expect(summary.pendingVerificationBadge, 6);
      expect(summary.liveQueueBadge, 6);
      expect(summary.pendingRefundsBadge, 1);
      expect(summary.nextSchedule, isNotNull);
      expect(summary.nextSchedule!.formattedStartTimeWib, '13:30');
      expect(summary.nextSchedule!.statusLabel, 'Siap Dicukur');
      expect(summary.nextSchedule!.chairNumber, 1);
    });

    test('fails closed on missing is_active and handles null/blank fields safely', () {
      final summary = PartnerDashboardSummary.fromMap(const {
        'next_schedule': {
          'reservation_id': 'res-2',
          'ticket_number': 'W-01',
          'customer_name': 'Tamu Walk-in',
          'barber_name': '   ',
          'service_name': '',
          'estimated_start_time': null,
        },
      });
      expect(summary.tenantName, 'Mitra Barbershop');
      expect(summary.isOpen, isFalse);
      expect(summary.isActive, isFalse);
      expect(summary.nextSchedule, isNotNull);
      expect(summary.nextSchedule!.formattedStartTimeWib, '--:--');
      expect(summary.nextSchedule!.barberName, isNull);
      expect(summary.nextSchedule!.serviceName, isNull);
    });

    test('formats UTC midnight rollover correctly in WIB (+7)', () {
      final schedule = PartnerNextSchedule.fromMap(const {
        'reservation_id': 'res-roll',
        'ticket_number': 'S-01',
        'customer_name': 'Andi',
        'estimated_start_time': '2026-12-19T18:15:00Z',
      });
      expect(schedule.formattedStartTimeWib, '01:15');
    });
  });

  group('buildPartnerMenuTiles', () {
    final summary = PartnerDashboardSummary.fromMap(const {
      'tenant_id': '11111111-1111-4111-8111-111111111101',
      'tenant_name': 'Febrian Barbershop',
      'tenant_slug': 'febrian-barbershop',
      'is_open': true,
      'is_active': true,
      'pending_verification_badge': 3,
      'live_queue_badge': 4,
      'pending_refunds_badge': 1,
    });

    test('returns 10 tiles for adminOwner', () {
      final tiles = buildPartnerMenuTiles(role: UserRole.adminOwner, summary: summary);
      expect(tiles.length, 10);
      expect(
        tiles.map((t) => t.id).toList(),
        [
          'payments',
          'live_queue',
          'cancellations',
          'manual_booking',
          'barbers',
          'services',
          'settings',
          'gallery',
          'sales_report',
          'account',
        ],
      );
      expect(tiles.first.badgeCount, 3);
    });

    test('returns strictly 5 operational tiles for cashier', () {
      final tiles = buildPartnerMenuTiles(role: UserRole.cashier, summary: summary);
      expect(tiles.length, 5);
      expect(
        tiles.map((t) => t.id).toList(),
        ['payments', 'live_queue', 'cancellations', 'manual_booking', 'account'],
      );
      expect(tiles.every((t) => !t.ownerOnly), isTrue);
    });

    test('returns empty list for barberman, superAdmin, and customer', () {
      expect(buildPartnerMenuTiles(role: UserRole.barberman, summary: summary), isEmpty);
      expect(buildPartnerMenuTiles(role: UserRole.superAdmin, summary: summary), isEmpty);
      expect(buildPartnerMenuTiles(role: UserRole.customer, summary: summary), isEmpty);
    });
  });

  group('PartnerDashboardFailure.fromError', () {
    test('maps SQL codes and PostgrestException without leaking raw errors', () {
      expect(
        PartnerDashboardFailure.fromError(
          const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        ).code,
        'unauthenticated',
      );
      expect(
        PartnerDashboardFailure.fromError(
          const PostgrestException(message: 'permission denied', code: '42501'),
        ).code,
        'forbidden_tenant_access',
      );
      expect(
        PartnerDashboardFailure.fromError(
          const PostgrestException(message: 'not found', code: 'P0002'),
        ).code,
        'tenant_not_found',
      );
      expect(
        PartnerDashboardFailure.fromError(Exception('tenant_inactive')).message,
        contains('dinonaktifkan'),
      );
      expect(
        PartnerDashboardFailure.fromError(Exception('account_suspended')).isAuthBlocked,
        isTrue,
      );
      final unknown = PartnerDashboardFailure.fromError(
        Exception('secret postgres column password_hash'),
      );
      expect(unknown.code, 'unknown');
      expect(unknown.message, isNot(contains('password_hash')));
    });
  });

  group('Repository guards', () {
    test('SupabasePartnerDashboardRepository rejects invalid UUID before calling RPC', () async {
      final client = _MockSupabaseClient();
      final repo = SupabasePartnerDashboardRepository(client: client);

      await expectLater(
        repo.fetchDashboardSummary('not-a-uuid'),
        throwsA(isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'invalid_tenant_id')),
      );
      await expectLater(
        repo.setOperationalStatus(tenantId: 'bad-id', isOpen: false),
        throwsA(isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'invalid_tenant_id')),
      );
      await expectLater(
        repo.watchDashboardSummary('bad-id'),
        emitsError(
          isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'invalid_tenant_id'),
        ),
      );
      verifyZeroInteractions(client);
    });

    test('UnconfiguredPartnerDashboardRepository returns unconfigured failure', () async {
      const repo = UnconfiguredPartnerDashboardRepository();
      await expectLater(
        repo.fetchDashboardSummary('11111111-1111-4111-8111-111111111101'),
        throwsA(isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'unconfigured')),
      );
      await expectLater(
        repo.setOperationalStatus(
          tenantId: '11111111-1111-4111-8111-111111111101',
          isOpen: true,
        ),
        throwsA(isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'unconfigured')),
      );
      await expectLater(
        repo.watchDashboardSummary('11111111-1111-4111-8111-111111111101'),
        emitsError(isA<PartnerDashboardFailure>().having((e) => e.code, 'code', 'unconfigured')),
      );
    });
  });
}
