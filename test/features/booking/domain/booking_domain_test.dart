import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/booking/data/booking_repository.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/domain/fuzzy_sugeno.dart';
import 'package:geges_smartbarber/features/booking/presentation/providers/booking_providers.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:mocktail/mocktail.dart';

class _MockBookingRepo extends Mock implements BookingRepository {}

class _FakeRequest extends Fake implements BookingRequest {}

const _febrianShop = Barbershop(
  id: '11111111-1111-4111-8111-111111111101',
  slug: 'febrian-barbershop',
  name: 'Febrian Barbershop',
  ownerName: 'Hanifan Qalbin Prasetyo',
  address: 'Jl. Pala Raya, Kab. Tegal',
  phone: '0878-9690-3760',
  openTime: '09:00',
  closeTime: '21:00',
  chairsCount: 4,
  washChairsCount: 1,
  hasCashierDesk: true,
  barberSelectionFee: 0,
  isOpen: true,
  isActive: true,
);

const _cutOnly = BarbershopService(
  id: '33333333-3333-4333-8333-333333330103',
  tenantId: '11111111-1111-4111-8111-111111111101',
  serviceGroup: 'Haircut',
  name: 'Cut Only',
  price: 40000,
  isStartingPrice: false,
  complexityScore: 2.5,
  complexityClass: 'ringan',
  baseDurationMin: 20,
  isActive: true,
  sortOrder: 3,
);

const _coloringBasic = BarbershopService(
  id: '33333333-3333-4333-8333-333333330106',
  tenantId: '11111111-1111-4111-8111-111111111101',
  serviceGroup: 'Coloring',
  name: 'Coloring Basic',
  price: 70000,
  isStartingPrice: false,
  complexityScore: 6.5,
  complexityClass: 'sedang',
  baseDurationMin: 55,
  isActive: true,
  sortOrder: 6,
);

const _bFebri = BarberOption(
  id: '22222222-2222-4222-8222-222222220101',
  tenantId: '11111111-1111-4111-8111-111111111101',
  name: 'Febrian (Febri)',
  chairNumber: 1,
  speedVal: 32,
  isOnDuty: true,
  isReserveChair: false,
  isActive: true,
);

const _bFerdi = BarberOption(
  id: '22222222-2222-4222-8222-222222220102',
  tenantId: '11111111-1111-4111-8111-111111111101',
  name: 'Ferdi',
  chairNumber: 2,
  speedVal: 22,
  isOnDuty: true,
  isReserveChair: false,
  isActive: true,
);

const _context = BookingContextData(
  barbershop: _febrianShop,
  services: [_cutOnly, _coloringBasic],
  barbers: [_bFebri, _bFerdi],
  offDatesByBarber: {
    '22222222-2222-4222-8222-222222220102': {'2026-12-22'},
  },
  overridesByBarberService: {
    '22222222-2222-4222-8222-222222220101:33333333-3333-4333-8333-333333330103': 45000,
  },
);

const _customer = AuthUser(
  id: 'cust-1',
  email: 'cust@example.test',
  fullName: 'Raka',
  role: UserRole.customer,
  isSuspended: false,
);

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeRequest());
  });

  group('Fuzzy Sugeno Eq. 2.1 (Dart parity with Deno & SQL)', () {
    test('matches Golden Vector (6.5, 32.0) -> 46.67 -> 47 min', () {
      final res = calculateFuzzySugeno(6.5, 32);
      expect(res.crispDuration, 46.67);
      expect(res.roundedDuration, 47);
    });

    test('matches all 9 rule corners accurately and clamps out-of-range inputs', () {
      expect(calculateFuzzySugeno(1, 15).roundedDuration, 15);
      expect(calculateFuzzySugeno(2.5, 27.5).roundedDuration, 20);
      expect(calculateFuzzySugeno(2, 42).roundedDuration, 25);
      expect(calculateFuzzySugeno(5, 16).roundedDuration, 25);
      expect(calculateFuzzySugeno(5, 27.5).roundedDuration, 35);
      expect(calculateFuzzySugeno(5, 43).roundedDuration, 45);
      expect(calculateFuzzySugeno(9, 17).roundedDuration, 40);
      expect(calculateFuzzySugeno(9, 27.5).roundedDuration, 50);
      expect(calculateFuzzySugeno(10, 45).roundedDuration, 65);
      expect(calculateFuzzySugeno(-5, 999).roundedDuration, 25);
    });

    test('rejects NaN and Infinity inputs', () {
      expect(() => calculateFuzzySugeno(double.nan, 25), throwsArgumentError);
      expect(() => calculateFuzzySugeno(5, double.infinity), throwsArgumentError);
    });
  });

  group('Booking pricing, eligibility, slots, and sanitization', () {
    test('sanitizeNoteText strips control/bidi chars and clamps by Unicode runes', () {
      const dirty = 'Halo\u202E\x00\nDunia\t💈💈💈';
      expect(sanitizeNoteText(dirty), 'Halo Dunia 💈💈💈');
      expect(sanitizeNoteText('💈💈💈💈', maxChars: 2), '💈💈');
      expect(sanitizeNoteText('a' * 300).runes.length, 250);
    });

    test('selectPrimaryAndAdditional picks highest complexity service as primary', () {
      final res = selectPrimaryAndAdditional(const [_cutOnly, _coloringBasic]);
      expect(res.primary.id, _coloringBasic.id);
      expect(res.additional.map((s) => s.id), [_cutOnly.id]);
      expect(() => selectPrimaryAndAdditional(const []), throwsArgumentError);
    });

    test('computes Smart Dispatch range, favorite override, and barberSelectionFee > 0', () {
      final smartSummary = computeSelectionSummary(
        context: _context,
        selectedServices: const [_cutOnly],
        dateKey: '2026-12-20',
        isSmartDispatch: true,
      );
      expect(smartSummary.minPrice, 40000);
      expect(smartSummary.maxPrice, 45000);
      expect(smartSummary.formattedPrice, 'Rp 40.000 – Rp 45.000');

      final febriSummary = computeSelectionSummary(
        context: _context,
        selectedServices: const [_cutOnly, _coloringBasic],
        dateKey: '2026-12-20',
        isSmartDispatch: false,
        selectedBarberId: _bFebri.id,
      );
      expect(febriSummary.minPrice, 115000);
      expect(febriSummary.previewDurationMinutes, 47);

      const feeShop = Barbershop(
        id: 'fee-shop',
        slug: 'fee-shop',
        name: 'Fee Shop',
        ownerName: 'Owner',
        address: 'Tegal',
        phone: '0812',
        openTime: '09:00',
        closeTime: '21:00',
        chairsCount: 2,
        washChairsCount: 1,
        hasCashierDesk: true,
        barberSelectionFee: 10000,
        isOpen: true,
        isActive: true,
      );
      const feeContext = BookingContextData(
        barbershop: feeShop,
        services: [_cutOnly],
        barbers: [_bFerdi],
        offDatesByBarber: {},
        overridesByBarberService: {},
      );
      expect(
        feeContext.totalPriceForBarber(
          const [_cutOnly],
          isSmartDispatch: false,
          barberId: _bFerdi.id,
        ),
        50000,
      );
    });

    test('enforces default off day, barber_off_dates, and finds next open day', () {
      const rrContext = BookingContextData(
        barbershop: Barbershop(
          id: 'rr',
          slug: 'rr-barber-studio',
          name: 'RR Barber Studio',
          ownerName: 'Riyanto',
          address: 'Tegal',
          phone: '0882',
          openTime: '10:00',
          closeTime: '21:00',
          chairsCount: 2,
          washChairsCount: 1,
          hasCashierDesk: true,
          defaultOffDay: 'monday',
          barberSelectionFee: 0,
          isOpen: true,
          isActive: true,
        ),
        services: [_cutOnly],
        barbers: [
          BarberOption(
            id: 'b-ryan',
            tenantId: 'rr',
            name: 'Riyanto (Ryan)',
            chairNumber: 1,
            speedVal: 27.5,
            isOnDuty: true,
            isReserveChair: false,
            isActive: true,
            weeklyOffDays: ['monday'],
          ),
        ],
        offDatesByBarber: {},
        overridesByBarberService: {},
      );

      expect(rrContext.eligibleBarbersForDate('2026-12-21'), isEmpty);
      expect(
        findNextOpenDateKey(
          context: rrContext,
          dateKeys: const ['2026-12-21', '2026-12-22'],
          currentDateKey: '2026-12-21',
          isSmartDispatch: true,
        ),
        '2026-12-22',
      );
      expect(_context.eligibleBarbersForDate('2026-12-22').map((b) => b.id), [_bFebri.id]);
    });

    test('generates 30-min slots excluding closing-tail overruns and respecting 5-min buffer', () {
      final nowUtc = DateTime.utc(2026, 12, 20, 3, 15); // 10:15 WIB
      final avail = {
        _bFebri.id: BarberAvailability(
          barberId: _bFebri.id,
          activeQueueCount: 1,
          busySlots: [
            BusySlot(
              start: DateTime.utc(2026, 12, 20, 4), // 11:00 WIB
              end: DateTime.utc(2026, 12, 20, 4, 45), // 11:45 WIB
            ),
          ],
        ),
        _bFerdi.id: BarberAvailability(
          barberId: _bFerdi.id,
          activeQueueCount: 1,
          busySlots: [
            BusySlot(
              start: DateTime.utc(2026, 12, 20, 4), // 11:00 WIB
              end: DateTime.utc(2026, 12, 20, 4, 30), // 11:30 WIB
            ),
          ],
        ),
      };

      final smartSlots = generateBookingTimeSlots(
        dateKey: '2026-12-20',
        openTime: '09:00',
        closeTime: '13:00',
        estimatedDurationMinutes: 30,
        nowUtc: nowUtc,
        eligibleBarbers: const [_bFebri, _bFerdi],
        availability: avail,
      );

      expect(smartSlots.firstWhere((s) => s.label == '10.00').isPast, isTrue);
      // 10.30 + 30 min + 5 min buffer overlaps 11.00 WIB for both barbers
      expect(smartSlots.firstWhere((s) => s.label == '10.30').isBusy, isTrue);
      expect(smartSlots.firstWhere((s) => s.label == '11.00').isBusy, isTrue);
      // Only Febri busy at 11.30 WIB -> Smart Dispatch stays open via Ferdi
      expect(smartSlots.firstWhere((s) => s.label == '11.30').isBusy, isFalse);

      final febriSlots = generateBookingTimeSlots(
        dateKey: '2026-12-20',
        openTime: '09:00',
        closeTime: '21:00',
        estimatedDurationMinutes: 65,
        nowUtc: nowUtc,
        eligibleBarbers: const [_bFebri],
        availability: avail,
        preferredBarberId: _bFebri.id,
      );
      expect(febriSlots.firstWhere((s) => s.label == '11.30').isBusy, isTrue);
      // 65-min service cannot start at 20.00 or 20.30 (finishes past 21.00 close)
      expect(febriSlots.any((s) => s.label == '20.00'), isFalse);
      expect(febriSlots.any((s) => s.label == '20.30'), isFalse);
    });

    test('preserves preferred slot note tail when combined notes exceed 500 chars', () {
      final combined = buildCombinedBookingNotes(
        generalNote: 'A' * 300,
        selectedServices: const [_cutOnly],
        serviceNotes: {_cutOnly.id: 'B' * 300},
        selectedSlotLabel: '14.00',
      );
      expect(combined, isNotNull);
      expect(combined!.length, lessThanOrEqualTo(500));
      expect(combined, endsWith('Preferensi jam: 14.00 WIB'));
    });
  });

  group('BookingWizardController guards & BookingResult/Failure', () {
    test('guards 11-service cap, resets agreedPolicy on mutation, and prevents double submit', () async {
      final repo = _MockBookingRepo();
      final completer = Completer<BookingResult>();
      when(() => repo.createOnlineBooking(any())).thenAnswer((_) => completer.future);

      final controller = BookingWizardController(
        repository: repo,
        initialDateKey: '2026-12-20',
        initialStyleNote: 'Fade\n\u202E${'x' * 300}',
      );
      expect(controller.state.generalNote.runes.length, 250);

      for (var i = 0; i < 12; i++) {
        controller.toggleService('svc-$i');
      }
      expect(controller.state.selectedServiceIds.length, 11);
      expect(controller.state.errorMessage, contains('Maksimal 11'));

      controller
        ..toggleService('svc-0') // remove one
        ..toggleService(_cutOnly.id)
        ..setAgreedPolicy(agreed: true);
      expect(controller.state.agreedPolicy, isTrue);

      controller.selectBarber(_bFebri.id);
      expect(controller.state.agreedPolicy, isFalse);

      controller
        ..setAgreedPolicy(agreed: true)
        ..selectSmartDispatch();
      expect(controller.state.agreedPolicy, isFalse);

      controller.setAgreedPolicy(agreed: true);
      final first = controller.submit(context: _context, user: _customer);
      final second = await controller.submit(context: _context, user: _customer);
      expect(second, isNull);

      completer.complete(
        BookingResult(
          reservationId: 'res-1',
          paymentId: 'pay-1',
          tenantId: _febrianShop.id,
          barberId: _bFerdi.id,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceId: _cutOnly.id,
          serviceName: 'Cut Only',
          queueDate: '2026-12-20',
          ticketNumber: 'S-01',
          status: 'waiting',
          paymentStatus: 'pending',
          baseAmount: 40000,
          uniqueCode: 5,
          expectedAmount: 40005,
          estimatedDuration: 20,
          fuzzyCrispDuration: 20,
          estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
        ),
      );
      expect((await first)?.ticketNumber, 'S-01');
      verify(() => repo.createOnlineBooking(any())).called(1);
    });

    test('parses book-queue 201 payload and maps expanded error codes', () {
      final result = BookingResult.fromMap(const {
        'reservation_id': 'res-1',
        'payment_id': 'pay-1',
        'tenant_id': 't-1',
        'barber_id': 'b-1',
        'barber_name': 'Febrian (Febri)',
        'chair_number': 1,
        'service_id': 's-1',
        'service_name': 'Coloring Basic',
        'queue_date': '2026-12-20',
        'ticket_number': 'S-01',
        'status': 'waiting',
        'payment_status': 'pending',
        'base_amount': '115000.00',
        'unique_code': 17,
        'expected_amount': '115017.00',
        'estimated_duration': 47,
        'fuzzy_crisp_duration': '46.67',
        'estimated_start_time': '2026-12-20T04:00:00Z',
        'expires_at': '2026-12-20T03:30:00Z',
        'server_latency_ms': 18.4,
      });

      expect(result.ticketNumber, 'S-01');
      expect(result.expectedAmount, 115017);
      expect(result.fuzzyCrispDuration, 46.67);

      expect(BookingFailure.fromErrorCode('tenant_closed').message, contains('tutup'));
      expect(BookingFailure.fromErrorCode('no_available_barber').message, contains('kapster'));
      expect(BookingFailure.fromErrorCode('unique_code_exhausted').message, contains('unik'));
      expect(BookingFailure.fromErrorCode('invalid_tenant_qris').message, contains('QRIS'));
      expect(BookingFailure.fromErrorCode('invalid_additional_service').message, contains('tambahan'));
      expect(BookingFailure.fromErrorCode('too_many_additional_services').message, contains('10'));
      expect(BookingFailure.fromErrorCode('additional_services_too_large').message, contains('terlalu besar'));
      expect(BookingFailure.fromErrorCode('invalid_qris_amount').message, contains('QRIS'));
      expect(BookingFailure.fromErrorCode('booking_rpc_failed').message, contains('sibuk'));
      expect(BookingFailure.fromErrorCode('idempotency_key_conflict').code, 'idempotency_key_conflict');
      expect(BookingFailure.fromErrorCode('invalid_idempotency_key').code, 'invalid_idempotency_key');
      expect(BookingFailure.fromErrorCode(null, statusCode: 401).code, 'unauthorized');
    });

    test('reuses Idempotency-Key on ambiguous retry and resets on mutation or deterministic error',
        () async {
      final repo = _MockBookingRepo();
      final capturedKeys = <String?>[];
      final capturedJsonKeys = <bool>[];
      var callIndex = 0;

      when(() => repo.createOnlineBooking(any())).thenAnswer((invocation) async {
        final req = invocation.positionalArguments.first as BookingRequest;
        capturedKeys.add(req.idempotencyKey);
        capturedJsonKeys.add(req.toJson().containsKey('idempotency_key'));
        callIndex++;
        if (callIndex == 1) {
          throw BookingFailure.fromErrorCode('booking_rpc_failed');
        }
        if (callIndex == 2) {
          return BookingResult(
            reservationId: 'res-idem',
            paymentId: 'pay-idem',
            tenantId: _febrianShop.id,
            barberId: _bFerdi.id,
            barberName: 'Ferdi',
            chairNumber: 2,
            serviceId: _cutOnly.id,
            serviceName: 'Cut Only',
            queueDate: '2026-12-20',
            ticketNumber: 'S-02',
            status: 'waiting',
            paymentStatus: 'pending',
            baseAmount: 40000,
            uniqueCode: 7,
            expectedAmount: 40007,
            estimatedDuration: 20,
            fuzzyCrispDuration: 20,
            estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
          );
        }
        if (callIndex == 3) {
          throw BookingFailure.fromErrorCode('tenant_closed');
        }
        return BookingResult(
          reservationId: 'res-new',
          paymentId: 'pay-new',
          tenantId: _febrianShop.id,
          barberId: _bFerdi.id,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceId: _cutOnly.id,
          serviceName: 'Cut Only',
          queueDate: '2026-12-20',
          ticketNumber: 'S-03',
          status: 'waiting',
          paymentStatus: 'pending',
          baseAmount: 40000,
          uniqueCode: 8,
          expectedAmount: 40008,
          estimatedDuration: 20,
          fuzzyCrispDuration: 20,
          estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
        );
      });

      final controller = BookingWizardController(
        repository: repo,
        initialDateKey: '2026-12-20',
      )
        ..toggleService(_cutOnly.id)
        ..setAgreedPolicy(agreed: true);

      // Call 1 fails ambiguously (booking_rpc_failed) -> key preserved for retry.
      expect(await controller.submit(context: _context, user: _customer), isNull);
      expect(capturedKeys[0], matches(RegExp(r'^bk-[0-9a-f]{32}$')));
      expect(capturedJsonKeys[0], isFalse);

      // Call 2 retries unchanged -> MUST reuse exact same key.
      expect((await controller.submit(context: _context, user: _customer))?.ticketNumber, 'S-02');
      expect(capturedKeys[1], capturedKeys[0]);

      // Call 3 fails deterministically (tenant_closed) -> key cleared afterwards.
      expect(await controller.submit(context: _context, user: _customer), isNull);
      expect(capturedKeys[2], isNot(capturedKeys[1]));

      // Call 4 gets fresh key.
      expect((await controller.submit(context: _context, user: _customer))?.ticketNumber, 'S-03');
      expect(capturedKeys[3], isNot(capturedKeys[2]));

      // No-op mutators & rejected 12th service must NOT clear pending idempotency key (M6).
      final noopRepo = _MockBookingRepo();
      final noopKeys = <String?>[];
      when(() => noopRepo.createOnlineBooking(any())).thenAnswer((inv) async {
        noopKeys.add((inv.positionalArguments.first as BookingRequest).idempotencyKey);
        throw BookingFailure.fromErrorCode('booking_rpc_failed');
      });
      final fullCtrl = BookingWizardController(
        repository: noopRepo,
        initialDateKey: '2026-12-20',
      );
      for (var i = 0; i < 11; i++) {
        fullCtrl.toggleService(i == 0 ? _cutOnly.id : 'svc-$i');
      }
      fullCtrl.setAgreedPolicy(agreed: true);
      expect(await fullCtrl.submit(context: _context, user: _customer), isNull);
      fullCtrl
        ..setPaymentMethod('qris')
        ..selectSmartDispatch()
        ..toggleService('svc-12th-rejected');
      expect(fullCtrl.state.errorMessage, contains('Maksimal 11'));
      expect(await fullCtrl.submit(context: _context, user: _customer), isNull);
      expect(noopKeys.length, 2);
      expect(noopKeys[1], noopKeys[0]);
    });
  });
}
