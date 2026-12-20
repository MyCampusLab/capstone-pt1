import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/data/partner_queue_repository.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/views/manual_booking_screen.dart';
import 'package:mocktail/mocktail.dart';

class _MockPartnerQueueRepository extends Mock implements PartnerQueueRepository {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _barberFebrian = '22222222-2222-4222-8222-222222220101';
const String _barberReserve = '22222222-2222-4222-8222-222222220104';
const String _serviceCut = '33333333-3333-4333-8333-333333330103';
const String _paymentId = '55555555-5555-4555-8555-555555555501';

final DateTime _fixedNow = DateTime.utc(2026, 12, 20, 4);

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

BookingContextData _sampleContext({bool isOpen = true}) {
  const service = BarbershopService(
    id: _serviceCut,
    tenantId: _tenantId,
    serviceGroup: 'Haircut',
    name: 'Cut Only',
    price: 40000,
    isStartingPrice: false,
    complexityScore: 2.5,
    complexityClass: 'ringan',
    baseDurationMin: 25,
    isActive: true,
    sortOrder: 1,
    barberOverrides: [
      BarberPriceOverride(
        barberId: _barberFebrian,
        barberName: 'Febrian',
        serviceId: _serviceCut,
        price: 45000,
      ),
    ],
  );

  return BookingContextData(
    barbershop: Barbershop(
      id: _tenantId,
      slug: 'febrian-barbershop',
      name: 'Febrian Barbershop',
      ownerName: 'Hanifan',
      address: 'Tegal',
      phone: '087896903760',
      openTime: '09:00',
      closeTime: '21:00',
      chairsCount: 4,
      washChairsCount: 1,
      hasCashierDesk: true,
      barberSelectionFee: 0,
      isOpen: isOpen,
      isActive: true,
      services: const [service],
    ),
    services: const [service],
    barbers: const [
      BarberOption(
        id: _barberFebrian,
        tenantId: _tenantId,
        name: 'Febrian',
        chairNumber: 1,
        speedVal: 27.5,
        isOnDuty: true,
        isReserveChair: false,
        isActive: true,
      ),
      BarberOption(
        id: _barberReserve,
        tenantId: _tenantId,
        name: 'Kursi 4 Cadangan',
        chairNumber: 4,
        speedVal: 30,
        isOnDuty: true,
        isReserveChair: true,
        isActive: true,
      ),
    ],
    offDatesByBarber: const {},
    overridesByBarberService: const {'$_barberFebrian:$_serviceCut': 45000},
  );
}

Future<void> _pumpManualBooking(
  WidgetTester tester, {
  required PartnerQueueRepository repo,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authUserProvider.overrideWith((_) => Stream.value(_cashier)),
        clockNowProvider.overrideWithValue(() => _fixedNow),
        partnerQueueRepositoryProvider.overrideWithValue(repo),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const ManualBookingScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  late _MockPartnerQueueRepository repo;

  setUpAll(() {
    registerFallbackValue(
      const BookingRequest(
        tenantId: _tenantId,
        serviceId: _serviceCut,
        additionalServices: [],
        queueDate: '2026-12-20',
        customerName: 'Fallback',
        isSmartDispatch: true,
        paymentMethod: 'cash',
        bookingType: 'walk_in',
      ),
    );
  });

  setUp(() {
    repo = _MockPartnerQueueRepository();
    when(
      () => repo.fetchWalkInBookingContext(
        tenantId: any(named: 'tenantId'),
        fromDate: any(named: 'fromDate'),
        toDate: any(named: 'toDate'),
      ),
    ).thenAnswer((_) async => _sampleContext());
    when(
      () => repo.fetchWalkInDateAvailability(
        tenantId: any(named: 'tenantId'),
        queueDate: any(named: 'queueDate'),
      ),
    ).thenAnswer(
      (_) async => const {
        _barberFebrian: BarberAvailability(barberId: _barberFebrian, activeQueueCount: 2),
        _barberReserve: BarberAvailability(barberId: _barberReserve, activeQueueCount: 0),
      },
    );
  });

  testWidgets('completes 3-step cash walk-in wizard and sends booking_type=walk_in', (tester) async {
    BookingRequest? captured;
    when(() => repo.createWalkInBooking(any())).thenAnswer((inv) async {
      captured = inv.positionalArguments.first as BookingRequest;
      return BookingResult(
        reservationId: '44444444-4444-4444-8444-444444444499',
        paymentId: _paymentId,
        tenantId: _tenantId,
        barberId: _barberFebrian,
        barberName: 'Febrian',
        chairNumber: 1,
        serviceId: _serviceCut,
        serviceName: 'Cut Only',
        queueDate: '2026-12-20',
        ticketNumber: 'W-01',
        status: 'checked_in',
        paymentStatus: 'verified',
        baseAmount: 45000,
        uniqueCode: 0,
        expectedAmount: 45000,
        estimatedDuration: 20,
        fuzzyCrispDuration: 20,
        estimatedStartTime: _fixedNow,
      );
    });

    await _pumpManualBooking(tester, repo: repo);

    await tester.tap(find.byKey(const Key('mb_service_$_serviceCut')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('mb_smart_dispatch_card')), findsOneWidget);
    expect(find.text('Cadangan'), findsOneWidget);
    expect(find.text('Rp 45.000'), findsWidgets);

    await tester.tap(find.byKey(const Key('mb_barber_$_barberReserve')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.drag(find.byType(ListView), const Offset(0, -550));
    await tester.pump();
    expect(find.textContaining('Dicatat oleh: Irma Kasir'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mb_submit_btn')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(captured, isNotNull);
    expect(captured!.bookingType, 'walk_in');
    expect(captured!.paymentMethod, 'cash');
    expect(captured!.preferredBarberId, _barberReserve);
    expect(captured!.customerName, startsWith('Walk-in #'));

    expect(find.byKey(const Key('mb_success_ticket_number')), findsOneWidget);
    expect(find.text('W-01'), findsOneWidget);
    expect(find.text('Lunas (Tunai)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mb_create_another_btn')));
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('QRIS walk-in renders dynamic QR and 1-tap Tandai Sudah Lunas updates badge',
      (tester) async {
    when(
      () => repo.fetchWalkInBookingContext(
        tenantId: any(named: 'tenantId'),
        fromDate: any(named: 'fromDate'),
        toDate: any(named: 'toDate'),
      ),
    ).thenAnswer((_) async => _sampleContext(isOpen: false));
    when(() => repo.createWalkInBooking(any())).thenAnswer(
      (_) async => BookingResult(
        reservationId: '44444444-4444-4444-8444-444444444498',
        paymentId: _paymentId,
        tenantId: _tenantId,
        barberId: _barberFebrian,
        barberName: 'Febrian',
        chairNumber: 1,
        serviceId: _serviceCut,
        serviceName: 'Cut Only',
        queueDate: '2026-12-20',
        ticketNumber: 'W-02',
        status: 'checked_in',
        paymentStatus: 'pending',
        baseAmount: 45000,
        uniqueCode: 12,
        expectedAmount: 45012,
        estimatedDuration: 20,
        fuzzyCrispDuration: 20,
        estimatedStartTime: _fixedNow,
        qrisDynamicPayload: '0002010102125405450125802ID5910FEBRIAN6304ABCD',
      ),
    );
    when(
      () => repo.verifyWalkInPaymentManual(
        paymentId: _paymentId,
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});

    await _pumpManualBooking(tester, repo: repo);

    expect(find.textContaining('Toko ditandai Tutup untuk online'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mb_service_$_serviceCut')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pump();
    final qrisCard = find.byKey(const Key('mb_pay_qris'));
    await tester.ensureVisible(qrisCard);
    await tester.pump();
    await tester.tap(qrisCard);
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_submit_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('mb_success_qris_image')), findsOneWidget);
    expect(find.text('Menunggu Bayar (QRIS)'), findsOneWidget);

    final markPaidBtn = find.byKey(const Key('mb_mark_paid_btn'));
    await tester.ensureVisible(markPaidBtn);
    await tester.pump();
    await tester.tap(markPaidBtn);
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Lunas (QRIS)'), findsOneWidget);
    verify(
      () => repo.verifyWalkInPaymentManual(
        paymentId: _paymentId,
        note: any(named: 'note'),
      ),
    ).called(1);
  });

  testWidgets('Smart Dispatch blocks submit when only reserve chair is available', (tester) async {
    final base = _sampleContext();
    final reserveOnlyContext = BookingContextData(
      barbershop: base.barbershop,
      services: base.services,
      barbers: [base.barbers.last],
      offDatesByBarber: const {},
      overridesByBarberService: const {},
    );
    when(
      () => repo.fetchWalkInBookingContext(
        tenantId: any(named: 'tenantId'),
        fromDate: any(named: 'fromDate'),
        toDate: any(named: 'toDate'),
      ),
    ).thenAnswer((_) async => reserveOnlyContext);

    await _pumpManualBooking(tester, repo: repo);
    await tester.tap(find.byKey(const Key('mb_service_$_serviceCut')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_submit_btn')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('Tidak ada kapster reguler aktif'), findsOneWidget);
    verifyNever(() => repo.createWalkInBooking(any()));
  });

  testWidgets('renders without overflow at 1.4x textScale', (tester) async {
    await _pumpManualBooking(tester, repo: repo, textScale: 1.4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sends wk- Idempotency-Key and reuses it on ambiguous retry (M3)', (tester) async {
    final keys = <String?>[];
    var attempt = 0;
    when(() => repo.createWalkInBooking(any())).thenAnswer((inv) async {
      keys.add((inv.positionalArguments.first as BookingRequest).idempotencyKey);
      attempt++;
      if (attempt == 1) throw BookingFailure.fromErrorCode('booking_rpc_failed');
      return BookingResult(
        reservationId: '44444444-4444-4444-8444-444444444498',
        paymentId: _paymentId,
        tenantId: _tenantId,
        barberId: _barberFebrian,
        barberName: 'Febrian',
        chairNumber: 1,
        serviceId: _serviceCut,
        serviceName: 'Cut Only',
        queueDate: '2026-12-20',
        ticketNumber: 'W-03',
        status: 'checked_in',
        paymentStatus: 'verified',
        baseAmount: 45000,
        uniqueCode: 0,
        expectedAmount: 45000,
        estimatedDuration: 25,
        fuzzyCrispDuration: 25,
        estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
      );
    });

    await _pumpManualBooking(tester, repo: repo);
    await tester.tap(find.byKey(const Key('mb_service_$_serviceCut')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_next_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mb_submit_btn')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(keys.length, 1);
    expect(keys[0], matches(RegExp(r'^wk-[0-9a-f]{32}$')));

    await tester.tap(find.byKey(const Key('mb_submit_btn')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(keys.length, 2);
    expect(keys[1], keys[0]);
  });
}
