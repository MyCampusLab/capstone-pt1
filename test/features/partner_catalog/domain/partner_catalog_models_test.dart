import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, PostgrestException, StorageException;

void main() {
  const tenantId = '11111111-1111-4111-8111-111111111101';

  group('PartnerBarbersBoard & PartnerBarberItem', () {
    test('parses board, computes active/inactive splits, next chair, and speed label', () {
      final board = PartnerBarbersBoard.fromMap(const {
        'today_wib': '2026-12-20',
        'tenant_is_active': true,
        'barbers': [
          {
            'id': '22222222-2222-4222-8222-222222220101',
            'tenant_id': tenantId,
            'name': 'Febrian',
            'chair_number': 1,
            'speed_val': 27.5,
            'is_on_duty': true,
            'is_reserve_chair': false,
            'is_active': true,
            'weekly_off_days': ['monday'],
            'annual_leave_quota': 12,
            'monthly_completed_cuts': 18,
            'avg_actual_duration_min': 26.4,
            'active_queue_count': 2,
            'in_service_count': 1,
            'upcoming_off_dates': [
              {'id': 'off-1', 'off_date': '2026-12-25', 'reason': 'Libur'},
            ],
            'future_booked_dates': [
              {'queue_date': '2026-12-25', 'count': 2},
            ],
            'price_overrides': [
              {
                'id': 'ovr-1',
                'service_id': '33333333-3333-4333-8333-333333330103',
                'service_name': 'Cut Only',
                'base_price': 40000,
                'price': 45000,
                'service_is_active': false,
              },
            ],
          },
          {
            'id': '22222222-2222-4222-8222-222222220102',
            'tenant_id': tenantId,
            'name': 'Ferdi',
            'chair_number': 2,
            'speed_val': 20.0,
            'is_on_duty': false,
            'is_reserve_chair': false,
            'is_active': false,
            'weekly_off_days': <String>[],
            'annual_leave_quota': 12,
          },
          {
            'id': '22222222-2222-4222-8222-222222220103',
            'tenant_id': tenantId,
            'name': 'Hakim',
            'chair_number': 4,
            'speed_val': 35.0,
            'is_on_duty': true,
            'is_reserve_chair': true,
            'is_active': true,
            'weekly_off_days': <String>[],
            'annual_leave_quota': 12,
          },
        ],
        'services': [
          {
            'id': '33333333-3333-4333-8333-333333330103',
            'name': 'Cut Only',
            'service_group': 'Haircut',
            'price': 40000,
            'is_active': true,
            'sort_order': 1,
          },
        ],
        'staff_profiles': [
          {
            'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006',
            'full_name': 'Ferdi Kapster',
            'email': 'ferdi@febrian.test',
            'is_suspended': false,
          },
        ],
      });

      expect(board.activeBarbers.length, 2);
      expect(board.inactiveBarbers.length, 1);
      expect(board.onDutyNonReserveCount, 1);
      // Chairs 1, 2 (inactive still reserves chair_number), and 4 are taken -> suggests 3.
      expect(board.nextSuggestedChairNumber, 3);
      expect(board.activeBarbers.first.speedCategoryLabel, 'Standar');
      expect(board.activeBarbers.first.weeklyOffLabel, 'Senin');
      expect(board.activeBarbers.first.canDeactivate, isFalse);
      expect(board.activeBarbers.first.canToggleOff, isFalse);
      expect(board.activeBarbers.first.futureBookedDates.single.count, 2);
      expect(board.activeBarbers.first.priceOverrides.single.serviceIsActive, isFalse);
      expect(board.inactiveBarbers.first.speedCategoryLabel, 'Cepat');
      expect(board.activeBarbers.last.speedCategoryLabel, 'Teliti');
    });

    test('extractPublicMediaPath only accepts same-tenant barber avatar URLs', () {
      expect(
        extractPublicMediaPath(
          'https://example.supabase.co/storage/v1/object/public/public-media/$tenantId/barbers/avatar_new_123.png',
          tenantId,
        ),
        '$tenantId/barbers/avatar_new_123.png',
      );
      expect(
        extractPublicMediaPath(
          'https://example.supabase.co/storage/v1/object/public/public-media/99999999-9999-4999-8999-999999999999/barbers/avatar_new_123.png',
          tenantId,
        ),
        isNull,
      );
      expect(
        extractPublicMediaPath('https://cdn.other.test/avatar.png', tenantId),
        isNull,
      );
      expect(
        extractPublicMediaPath(
          'https://example.supabase.co/storage/v1/object/public/public-media/$tenantId/barbers/bad%ZZ.png',
          tenantId,
        ),
        isNull,
      );
    });
  });

  group('PartnerServicesBoard & Fuzzy helpers', () {
    test('maps complexity classes and price formats accurately', () {
      expect(complexityClassForScore(1), 'ringan');
      expect(complexityClassForScore(3.5), 'ringan');
      expect(complexityClassForScore(5), 'sedang');
      expect(complexityClassForScore(6.5), 'sedang');
      expect(complexityClassForScore(7), 'rumit');
      expect(complexityClassForScore(7.5), 'rumit');
      expect(defaultScoreForClass('ringan'), 2.5);
      expect(defaultScoreForClass('sedang'), 5.0);
      expect(defaultScoreForClass('rumit'), 8.5);

      final board = PartnerServicesBoard.fromMap(const {
        'tenant_is_active': true,
        'services': [
          {
            'id': '33333333-3333-4333-8333-333333330101',
            'tenant_id': tenantId,
            'service_group': 'Haircut',
            'name': 'Trim & Shav',
            'price': 5000,
            'price_max': 15000,
            'is_starting_price': false,
            'complexity_score': 1.2,
            'complexity_class': 'ringan',
            'base_duration_min': 10,
            'is_active': true,
            'sort_order': 1,
          },
          {
            'id': '33333333-3333-4333-8333-333333330102',
            'tenant_id': tenantId,
            'service_group': 'Treatment',
            'name': 'Hair Mask',
            'price': 30000,
            'is_starting_price': true,
            'complexity_score': 5.5,
            'complexity_class': 'sedang',
            'base_duration_min': 35,
            'is_active': true,
            'sort_order': 2,
          },
          {
            'id': '33333333-3333-4333-8333-333333330103',
            'tenant_id': tenantId,
            'service_group': 'Haircut',
            'name': 'Cut Only',
            'price': 40000,
            'is_starting_price': false,
            'complexity_score': 2.5,
            'complexity_class': 'ringan',
            'base_duration_min': 20,
            'is_active': false,
            'sort_order': 5,
          },
        ],
      });

      expect(board.activeServices.length, 2);
      expect(board.archivedServices.length, 1);
      expect(board.serviceGroups, ['Haircut', 'Treatment']);
      expect(board.nextSuggestedSortOrder, 6);
      expect(board.activeServices[0].formattedPrice, 'Rp 5.000 – Rp 15.000');
      expect(board.activeServices[1].formattedPrice, 'Mulai Rp 30.000');
      expect(board.archivedServices[0].formattedPrice, 'Rp 40.000');
    });
  });

  group('PartnerCatalogFailure.fromError', () {
    test('maps Auth, Storage, and domain RPC errors accurately', () {
      expect(
        PartnerCatalogFailure.fromError(const AuthException('expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'account_suspended'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'chair_number_taken', code: '23505'),
        ).code,
        'chair_number_taken',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'barber_has_active_service', code: 'P0001'),
        ).code,
        'barber_has_active_service',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'cannot_archive_last_service', code: 'P0001'),
        ).code,
        'cannot_archive_last_service',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const StorageException('Payload too large', statusCode: '413'),
        ).code,
        'file_too_large',
      );
      final rls403 = PartnerCatalogFailure.fromError(
        const StorageException('new row violates row-level security policy', statusCode: '403'),
      );
      expect(rls403.code, 'forbidden_tenant_access');
      expect(rls403.isAuthBlocked, isTrue);
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'duplicate key value violates unique constraint "barbers_user_id_key"', code: '23505'),
        ).code,
        'barber_user_already_linked',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'duplicate key value violates unique constraint "uq_barbers_tenant_chair"', code: '23505'),
        ).code,
        'chair_number_taken',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'barber_inactive', code: 'P0001'),
        ).isDeterministicRejection,
        isTrue,
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'connection reset'),
        ).isDeterministicRejection,
        isFalse,
      );
      expect(
        PartnerCatalogFailure.fromError(
          const StorageException('network timeout'),
        ).isDeterministicRejection,
        isFalse,
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'tenant_not_found'),
        ).code,
        'tenant_not_found',
      );
      expect(
        PartnerCatalogFailure.fromError(
          const PostgrestException(message: 'invalid_input'),
        ).code,
        'invalid_input',
      );
    });
  });
}
