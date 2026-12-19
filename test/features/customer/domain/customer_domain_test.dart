import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockDiscoveryRepo extends Mock implements CustomerDiscoveryRepository {}

void main() {
  group('Formatters, WIB timezone & URI/UUID guards', () {
    test('formatRupiah formats Indonesian thousands and guards non-finite values', () {
      expect(formatRupiah(0), 'Rp 0');
      expect(formatRupiah(40000), 'Rp 40.000');
      expect(formatRupiah(230000), 'Rp 230.000');
      expect(formatRupiah(1250000), 'Rp 1.250.000');
      expect(formatRupiah(-5000), '-Rp 5.000');
      expect(formatRupiah(double.nan), 'Rp 0');
      expect(formatRupiah(double.infinity), 'Rp 0');
    });

    test('formatPostgresTime converts Postgres time strings to HH.mm', () {
      expect(formatPostgresTime('09:00:00'), '09.00');
      expect(formatPostgresTime('20:30'), '20.30');
      expect(formatPostgresTime(''), '--.--');
    });

    test('indonesianWeekday maps canonical English keys', () {
      expect(indonesianWeekday('monday'), 'Senin');
      expect(indonesianWeekday('SUNDAY'), 'Minggu');
      expect(indonesianWeekday('unknown'), '');
      expect(indonesianWeekday(null), '');
    });

    test('currentWeekdayKeyWib and formatTimeWib handle UTC midnight rollover to WIB', () {
      // Sunday 2026-12-20 18:30 UTC == Monday 2026-12-21 01:30 WIB
      final utcLate = DateTime.utc(2026, 12, 20, 18, 30);
      expect(currentWeekdayKeyWib(utcLate), 'monday');
      expect(formatTimeWib(utcLate), '01.30 WIB');
    });

    test('formatDistanceKm handles meters, kilometers, and invalid inputs', () {
      expect(formatDistanceKm(0.45), '450 m');
      expect(formatDistanceKm(2.34), '2.3 km');
      expect(formatDistanceKm(-1), '');
      expect(formatDistanceKm(double.nan), '');
    });

    test('URI validators enforce HTTPS, empty userInfo, and trusted host allowlists', () {
      expect(isSafeExternalUri(Uri.parse('https://wa.me/6287896903760')), isTrue);
      expect(isSafeExternalUri(Uri.parse('http://example.com')), isFalse);
      expect(isSafeExternalUri(Uri.parse('https://wa.me@evil.example/628')), isFalse);
      expect(isSafeExternalUri(Uri.parse('javascript:alert(1)')), isFalse);
      expect(isSafeExternalUri(Uri.parse('file:///etc/passwd')), isFalse);
      expect(isSafeExternalUri(Uri.parse('data:text/html,hi')), isFalse);
      expect(isSafeExternalUri(Uri.parse('https:///no-host')), isFalse);
      expect(isSafeExternalUri(null), isFalse);

      expect(isAllowedGoogleMapsUri(Uri.parse('https://maps.app.goo.gl/abc123')), isTrue);
      expect(isAllowedGoogleMapsUri(Uri.parse('https://www.google.com/maps/search/?api=1&query=tegal')), isTrue);
      expect(isAllowedGoogleMapsUri(Uri.parse('https://evil.example/maps')), isFalse);
      expect(isAllowedGoogleMapsUri(Uri.parse('https://www.google.com/url?q=evil')), isFalse);

      expect(isAllowedWhatsAppUri(Uri.parse('https://wa.me/6287896903760')), isTrue);
      expect(isAllowedWhatsAppUri(Uri.parse('https://api.whatsapp.com/send?phone=628')), isTrue);
      expect(isAllowedWhatsAppUri(Uri.parse('https://wa.me.evil.example/628')), isFalse);

      expect(isAllowedInstagramUri(Uri.parse('https://instagram.com/febrianbarbershop')), isTrue);
      expect(isAllowedInstagramUri(Uri.parse('https://www.instagram.com/rrbarberstudio4')), isTrue);
      expect(isAllowedInstagramUri(Uri.parse('https://evil-instagram.com/user')), isFalse);
    });

    test('isValidUuid accepts RFC UUIDs and rejects malformed strings', () {
      expect(isValidUuid('11111111-1111-4111-8111-111111111101'), isTrue);
      expect(isValidUuid('not-a-uuid'), isFalse);
      expect(isValidUuid(''), isFalse);
    });
  });

  group('Barbershop & BarbershopService domain models', () {
    test('formats fixed, range, and starting prices accurately', () {
      final fixed = BarbershopService.fromMap(const {
        'id': 's1',
        'tenant_id': 't1',
        'name': 'Cut Only',
        'price': 40000,
        'complexity_score': 2.5,
        'complexity_class': 'ringan',
        'base_duration_min': 20,
      });
      final range = BarbershopService.fromMap(const {
        'id': 's2',
        'tenant_id': 't1',
        'name': 'Trim & Shav',
        'price': 5000,
        'price_max': 15000,
        'complexity_score': 1.2,
        'complexity_class': 'ringan',
        'base_duration_min': 10,
      });
      final starting = BarbershopService.fromMap(const {
        'id': 's3',
        'tenant_id': 't2',
        'name': 'CH + Masker',
        'price': '50000.00',
        'is_starting_price': true,
        'complexity_score': 6.0,
        'complexity_class': 'sedang',
        'base_duration_min': 45,
      });

      expect(fixed.formattedPrice, 'Rp 40.000');
      expect(range.formattedPrice, 'Rp 5.000 – Rp 15.000');
      expect(starting.formattedPrice, 'Mulai Rp 50.000');
    });

    test('parses Barbershop, guards non-finite coords/malicious Maps URL, and matches service query', () {
      final shop = Barbershop.fromMap(const {
        'id': 't1',
        'slug': 'febrian-barbershop',
        'name': 'Febrian Barbershop',
        'owner_name': 'Hanifan Qalbin Prasetyo',
        'address': 'Jl. Pala Raya, Mejasem Barat, Tegal',
        'google_maps_url': 'https://evil.example/phish',
        'phone': '0878-9690-3760',
        'open_time': '09:00:00',
        'close_time': '21:00:00',
        'chairs_count': 'Infinity',
        'wash_chairs_count': 1,
        'has_cashier_desk': true,
        'is_open': true,
        'is_active': true,
        'latitude': -6.8694,
        'longitude': 109.1402,
        'services': [
          {
            'id': 's1',
            'tenant_id': 't1',
            'service_group': 'Treatment',
            'name': 'Keratin',
            'price': 230000,
            'is_active': true,
            'sort_order': 2,
          },
          {
            'id': 's2',
            'tenant_id': 't1',
            'service_group': 'Haircut',
            'name': 'Cut Only',
            'price': 40000,
            'is_active': true,
            'sort_order': 1,
          },
          {
            'id': 's3',
            'tenant_id': 't1',
            'service_group': 'Archive',
            'name': 'Hidden Item',
            'price': 10000,
            'is_active': false,
            'sort_order': 3,
          },
        ],
      });

      expect(shop.chairsCount, 2);
      expect(shop.services.length, 2);
      expect(shop.services.first.name, 'Cut Only');
      expect(shop.formattedHours, '09.00 – 21.00 WIB');
      expect(shop.matchesQuery('keratin'), isTrue);
      expect(shop.matchesQuery('mejasem'), isTrue);
      expect(shop.matchesQuery('hidden'), isFalse);

      final distance = shop.distanceKmFrom(-6.8694, 109.1402);
      expect(distance, isNotNull);
      expect(distance, lessThan(0.01));
      expect(shop.distanceKmFrom(double.nan, 109.1402), isNull);

      final mapsUri = shop.buildGoogleMapsUri();
      expect(isAllowedGoogleMapsUri(mapsUri), isTrue);
      expect(mapsUri.host, 'www.google.com');
    });
  });

  group('ActiveTicket H-10 & payment/refund urgency states', () {
    final target = DateTime.utc(2026, 12, 20, 3); // 10:00 WIB

    ActiveTicket makeTicket({
      required String status,
      DateTime? arrivedAt,
      String? paymentStatus,
    }) =>
        ActiveTicket(
          id: 'q-1',
          tenantId: 't1',
          tenantName: 'Febrian Barbershop',
          ticketNumber: 'S-01',
          status: status,
          barberName: 'Febrian (Febri)',
          chairNumber: 1,
          serviceName: 'Cut Only',
          estimatedDuration: 25,
          estimatedStartTime: target,
          arrivedAt: arrivedAt,
          paymentStatus: paymentStatus,
        );

    test('classifies all 7 urgency states accurately', () {
      expect(
        makeTicket(status: 'waiting').urgencyAt(target),
        CheckInUrgency.awaitingPayment,
      );
      expect(
        makeTicket(status: 'waiting', paymentStatus: 'proof_submitted').urgencyAt(target),
        CheckInUrgency.paymentVerification,
      );
      expect(
        makeTicket(status: 'cancellation_requested').urgencyAt(target),
        CheckInUrgency.cancellationPending,
      );
      expect(
        makeTicket(status: 'checked_in').urgencyAt(target.subtract(const Duration(minutes: 25))),
        CheckInUrgency.upcoming,
      );
      expect(
        makeTicket(status: 'checked_in').urgencyAt(target.subtract(const Duration(minutes: 10))),
        CheckInUrgency.checkInNow,
      );
      expect(
        makeTicket(status: 'checked_in').urgencyAt(target.add(const Duration(minutes: 5))),
        CheckInUrgency.checkInNow,
      );
      expect(
        makeTicket(status: 'checked_in', arrivedAt: target).urgencyAt(target),
        CheckInUrgency.alreadyCheckedIn,
      );
      expect(
        makeTicket(status: 'in_service').urgencyAt(target),
        CheckInUrgency.alreadyCheckedIn,
      );
      expect(
        makeTicket(status: 'checked_in').urgencyAt(target.add(const Duration(minutes: 11))),
        CheckInUrgency.lateHold,
      );
      expect(
        makeTicket(status: 'on_hold').urgencyAt(target),
        CheckInUrgency.lateHold,
      );
    });
  });

  group('FavoritesController concurrency & offline resilience', () {
    test('reverts only failing tenant without clobbering concurrent toggle on another tenant', () async {
      final repo = _MockDiscoveryRepo();
      final failA = Completer<void>();
      when(() => repo.fetchFavoriteTenantIds('u1')).thenAnswer((_) async => <String>{});
      when(() => repo.addFavorite(userId: 'u1', tenantId: 'a'))
          .thenAnswer((_) => failA.future);
      when(() => repo.addFavorite(userId: 'u1', tenantId: 'b'))
          .thenAnswer((_) async {});

      final controller = FavoritesController(repository: repo, userId: 'u1');
      await Future<void>.delayed(Duration.zero);

      final toggleA = controller.toggleFavorite('a');
      final toggleB = controller.toggleFavorite('b');
      // Double-tap on A while in flight is ignored.
      final dupA = await controller.toggleFavorite('a');
      expect(dupA, isFalse);

      failA.completeError(Exception('timeout'));
      expect(await toggleA, isFalse);
      expect(await toggleB, isTrue);
      expect(controller.state.valueOrNull, equals({'b'}));
    });

    test('rejects toggle while initial load pending and preserves data on refresh failure', () async {
      final repo = _MockDiscoveryRepo();
      final initialLoad = Completer<Set<String>>();
      var calls = 0;
      when(() => repo.fetchFavoriteTenantIds('u1')).thenAnswer((_) {
        calls++;
        if (calls == 1) return initialLoad.future;
        return Future.error(Exception('offline'));
      });

      final controller = FavoritesController(repository: repo, userId: 'u1');
      expect(await controller.toggleFavorite('a'), isFalse);

      initialLoad.complete({'a'});
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.valueOrNull, equals({'a'}));

      await controller.load();
      expect(controller.state.valueOrNull, equals({'a'}));
    });
  });
}
