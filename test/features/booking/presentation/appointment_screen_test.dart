import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/data/booking_repository.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/presentation/providers/booking_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _MockBookingRepository extends Mock implements BookingRepository {}

class _FakeBookingRequest extends Fake implements BookingRequest {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const _tenantId = '11111111-1111-4111-8111-111111111101';
const _svcCutId = '33333333-3333-4333-8333-333333330103';
const _svcColorId = '33333333-3333-4333-8333-333333330106';
const _barberFebriId = '22222222-2222-4222-8222-222222220101';
const _barberFerdiId = '22222222-2222-4222-8222-222222220102';

// Sunday 2026-12-20 10:15 WIB == 03:15 UTC
final _morningNowUtc = DateTime.utc(2026, 12, 20, 3, 15);
// Sunday 2026-12-20 21:15 WIB == 14:15 UTC (past closing)
final _lateNowUtc = DateTime.utc(2026, 12, 20, 14, 15);
// Monday 2026-12-21 10:00 WIB == 03:00 UTC (RR Barber Studio routine off day)
final _mondayNowUtc = DateTime.utc(2026, 12, 21, 3);

const _customer = AuthUser(
  id: 'cust-1',
  email: 'pelanggan@example.test',
  fullName: 'Raka Pratama',
  phone: '081234567890',
  role: UserRole.customer,
  isSuspended: false,
);

const _febrianShop = Barbershop(
  id: _tenantId,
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

const _closedShop = Barbershop(
  id: _tenantId,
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
  isOpen: false,
  isActive: true,
);

const _rrShopOpen = Barbershop(
  id: _tenantId,
  slug: 'rr-barber-studio',
  name: 'RR Barber Studio',
  ownerName: 'Riyanto',
  address: 'Kaladawa, Kab. Tegal',
  phone: '0882-2632-3086',
  openTime: '10:00',
  closeTime: '21:00',
  chairsCount: 2,
  washChairsCount: 1,
  hasCashierDesk: true,
  defaultOffDay: 'monday',
  barberSelectionFee: 0,
  isOpen: true,
  isActive: true,
);

const _services = [
  BarbershopService(
    id: _svcCutId,
    tenantId: _tenantId,
    serviceGroup: 'Haircut',
    name: 'Cut Only',
    price: 40000,
    isStartingPrice: false,
    complexityScore: 2.5,
    complexityClass: 'ringan',
    baseDurationMin: 20,
    isActive: true,
    sortOrder: 1,
    barberOverrides: [
      BarberPriceOverride(
        barberId: _barberFebriId,
        barberName: 'Febrian (Febri)',
        serviceId: _svcCutId,
        price: 45000,
      ),
    ],
  ),
  BarbershopService(
    id: _svcColorId,
    tenantId: _tenantId,
    serviceGroup: 'Coloring',
    name: 'Coloring Basic',
    price: 70000,
    isStartingPrice: false,
    complexityScore: 6.5,
    complexityClass: 'sedang',
    baseDurationMin: 55,
    isActive: true,
    sortOrder: 2,
  ),
];

const _contextData = BookingContextData(
  barbershop: _febrianShop,
  services: _services,
  barbers: [
    BarberOption(
      id: _barberFebriId,
      tenantId: _tenantId,
      name: 'Febrian (Febri)',
      chairNumber: 1,
      speedVal: 32,
      isOnDuty: true,
      isReserveChair: false,
      isActive: true,
    ),
    BarberOption(
      id: _barberFerdiId,
      tenantId: _tenantId,
      name: 'Ferdi',
      chairNumber: 2,
      speedVal: 22,
      isOnDuty: true,
      isReserveChair: false,
      isActive: true,
    ),
  ],
  offDatesByBarber: {},
  overridesByBarberService: {
    '$_barberFebriId:$_svcCutId': 45000,
  },
);

void _usePhoneViewport(WidgetTester tester, {double textScale = 1.0}) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625; // ~411x914 dp
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

Widget _buildApp({
  required AuthRepository authRepo,
  required CustomerDiscoveryRepository discoveryRepo,
  required BookingRepository bookingRepo,
  required DateTime nowUtc,
}) =>
    ProviderScope(
      overrides: [
        appFlavorProvider.overrideWithValue(AppFlavor.customer),
        authRepositoryProvider.overrideWithValue(authRepo),
        onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
        splashDelayProvider.overrideWithValue(Duration.zero),
        isOfflineProvider.overrideWith((ref) => Stream.value(false)),
        customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
        bookingRepositoryProvider.overrideWithValue(bookingRepo),
        locationServiceProvider.overrideWithValue(const NoopLocationService()),
        clockNowProvider.overrideWithValue(() => nowUtc),
      ],
      child: const GegesSmartBarberApp(),
    );

Future<void> _openBookingRoute(
  WidgetTester tester, {
  String? styleNote,
}) async {
  final router = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  ).read(appRouterProvider);
  unawaited(router.push(AppRoutes.bookingCreatePath(_tenantId, styleNote: styleNote)));
  await tester.pumpAndSettle();
}

Future<void> _scrollSheetToCheckbox(WidgetTester tester) async {
  final sheetScroll = find.descendant(
    of: find.byKey(const Key('booking_confirm_scroll')),
    matching: find.byType(Scrollable),
  ).first;
  await tester.scrollUntilVisible(
    find.byKey(const Key('booking_policy_checkbox')),
    200,
    scrollable: sheetScroll,
  );
  await tester.pumpAndSettle();
}

void main() {
  late _MockAuthRepository authRepo;
  late _MockDiscoveryRepository discoveryRepo;
  late _MockBookingRepository bookingRepo;

  setUpAll(() {
    registerFallbackValue(_FakeBookingRequest());
  });

  setUp(() {
    authRepo = _MockAuthRepository();
    discoveryRepo = _MockDiscoveryRepository();
    bookingRepo = _MockBookingRepository();

    when(() => authRepo.authStateChanges()).thenAnswer((_) => Stream.value(_customer));
    when(() => discoveryRepo.fetchBarbershops()).thenAnswer((_) async => const [_febrianShop]);
    when(() => discoveryRepo.fetchPromoBanners()).thenAnswer((_) async => const []);
    when(() => discoveryRepo.fetchFavoriteTenantIds(_customer.id))
        .thenAnswer((_) async => const <String>{});
    when(() => discoveryRepo.watchActiveTicket(_customer.id))
        .thenAnswer((_) => Stream.value(null));
    when(() => discoveryRepo.watchUnreadNotificationsCount(_customer.id))
        .thenAnswer((_) => Stream.value(0));

    when(
      () => bookingRepo.fetchBookingContext(
        _tenantId,
        fromDate: any(named: 'fromDate'),
        toDate: any(named: 'toDate'),
      ),
    ).thenAnswer((_) async => _contextData);

    when(
      () => bookingRepo.fetchDateAvailability(
        tenantId: _tenantId,
        queueDate: any(named: 'queueDate'),
      ),
    ).thenAnswer(
      (_) async => {
        _barberFebriId: BarberAvailability(
          barberId: _barberFebriId,
          activeQueueCount: 2,
          busySlots: [
            BusySlot(
              start: DateTime.utc(2026, 12, 20, 4), // 11:00 WIB
              end: DateTime.utc(2026, 12, 20, 4, 45), // 11:45 WIB
            ),
          ],
        ),
        _barberFerdiId: const BarberAvailability(
          barberId: _barberFerdiId,
          activeQueueCount: 1,
        ),
      },
    );
  });

  group('AppointmentScreen guards & accessibility', () {
    testWidgets('shows full-screen closed state when barbershop is closed', (tester) async {
      _usePhoneViewport(tester);
      when(
        () => bookingRepo.fetchBookingContext(
          _tenantId,
          fromDate: any(named: 'fromDate'),
          toDate: any(named: 'toDate'),
        ),
      ).thenAnswer(
        (_) async => const BookingContextData(
          barbershop: _closedShop,
          services: _services,
          barbers: [],
          offDatesByBarber: {},
          overridesByBarberService: {},
        ),
      );

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _morningNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);

      expect(find.text('Febrian Barbershop Sedang Tutup'), findsOneWidget);
      expect(find.text('Kembali ke Beranda'), findsOneWidget);
    });

    testWidgets('shows empty state and disables LANJUT when service catalog is empty', (tester) async {
      _usePhoneViewport(tester);
      when(
        () => bookingRepo.fetchBookingContext(
          _tenantId,
          fromDate: any(named: 'fromDate'),
          toDate: any(named: 'toDate'),
        ),
      ).thenAnswer(
        (_) async => const BookingContextData(
          barbershop: _febrianShop,
          services: [],
          barbers: [],
          offDatesByBarber: {},
          overridesByBarberService: {},
        ),
      );

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _morningNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);

      expect(find.text('Katalog Layanan Kosong'), findsOneWidget);
      final cta = tester.widget<ElevatedButton>(find.byKey(const Key('booking_footer_cta')));
      expect(cta.onPressed, isNull);
    });

    testWidgets('shows availability warning banner on error and supports retry', (tester) async {
      _usePhoneViewport(tester, textScale: 1.4);
      var calls = 0;
      when(
        () => bookingRepo.fetchDateAvailability(
          tenantId: _tenantId,
          queueDate: any(named: 'queueDate'),
        ),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('rpc timeout');
        return const {
          _barberFebriId: BarberAvailability(barberId: _barberFebriId, activeQueueCount: 3),
        };
      });

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _morningNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);

      await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();

      final barberScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('booking_step_barber')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('booking_availability_warning')),
        200,
        scrollable: barberScroll,
      );
      await tester.drag(barberScroll, const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('booking_availability_warning')), findsOneWidget);
      await tester.tap(find.text('Muat Ulang'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('booking_availability_warning')), findsNothing);
      expect(find.text('3 antrean aktif'), findsOneWidget);
    });
  });

  group('AppointmentScreen 3-step wizard', () {
    testWidgets(
      'completes multi-service -> favorite override -> schedule -> transfer manual -> payment page',
      (tester) async {
        _usePhoneViewport(tester);
        BookingRequest? capturedRequest;
        when(() => bookingRepo.createOnlineBooking(any())).thenAnswer((inv) async {
          capturedRequest = inv.positionalArguments.first as BookingRequest;
          return BookingResult(
            reservationId: 'res-99',
            paymentId: 'pay-99',
            tenantId: _tenantId,
            barberId: _barberFebriId,
            barberName: 'Febrian (Febri)',
            chairNumber: 1,
            serviceId: _svcColorId,
            serviceName: 'Coloring Basic',
            queueDate: '2026-12-20',
            ticketNumber: 'S-01',
            status: 'waiting',
            paymentStatus: 'pending',
            baseAmount: 115000,
            uniqueCode: 12,
            expectedAmount: 115012,
            estimatedDuration: 47,
            fuzzyCrispDuration: 46.67,
            estimatedStartTime: DateTime.utc(2026, 12, 20, 5),
            expiresAt: DateTime.utc(2026, 12, 20, 3, 30),
          );
        });

        await tester.pumpWidget(
          _buildApp(
            authRepo: authRepo,
            discoveryRepo: discoveryRepo,
            bookingRepo: bookingRepo,
            nowUtc: _morningNowUtc,
          ),
        );
        await tester.pumpAndSettle();
        await _openBookingRoute(tester, styleNote: 'Fade tipis');

        // Step 0: initialStyleNote pre-filled, LANJUT disabled until >=1 service selected
        expect(find.text('Fade tipis'), findsOneWidget);
        expect(
          tester.widget<ElevatedButton>(find.byKey(const Key('booking_footer_cta'))).onPressed,
          isNull,
        );

        await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('booking_service_note_$_svcCutId')),
          'Samping 1mm',
        );
        await tester.tap(find.byKey(const Key('booking_service_$_svcColorId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();

        // Step 1: Smart Dispatch is default; tap Febrian to pick Favorite mode w/ override price Rp 115.000
        expect(find.byKey(const Key('booking_mode_smart')), findsOneWidget);
        expect(find.text('2 antrean aktif'), findsOneWidget);
        await tester.tap(find.byKey(const Key('booking_barber_1')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Rp 115.000'), findsWidgets);
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();

        // Step 2: Fuzzy Golden Vector (~47 mnt), busy 11.00 slot disabled, pick 12.00
        expect(find.text('~47 mnt'), findsWidgets);
        final busy11 = tester.widget<InkWell>(find.byKey(const Key('booking_slot_11.00')));
        expect(busy11.onTap, isNull);
        await tester.tap(find.byKey(const Key('booking_slot_12.00')));
        await tester.pumpAndSettle();

        // Open confirmation sheet; pinned submit button is disabled until policy checkbox checked
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Konfirmasi Booking'),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<ElevatedButton>(find.byKey(const Key('booking_confirm_submit_btn'))).onPressed,
          isNull,
        );

        // Scroll to Transfer Manual, select it, then scroll to check policy checkbox
        final sheetScroll = find.descendant(
          of: find.byKey(const Key('booking_confirm_scroll')),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('booking_pay_transfer')),
          200,
          scrollable: sheetScroll,
        );
        await tester.drag(sheetScroll, const Offset(0, -140));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking_pay_transfer')));
        await tester.pumpAndSettle();
        await _scrollSheetToCheckbox(tester);
        await tester.drag(sheetScroll, const Offset(0, -120));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking_policy_checkbox')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking_confirm_submit_btn')));
        await tester.pumpAndSettle();

        expect(capturedRequest, isNotNull);
        expect(capturedRequest!.tenantId, _tenantId);
        expect(capturedRequest!.queueDate, '2026-12-20');
        expect(capturedRequest!.customerName, 'Raka Pratama');
        expect(capturedRequest!.customerPhone, '081234567890');
        expect(capturedRequest!.paymentMethod, 'transfer_manual');
        expect(capturedRequest!.serviceId, _svcColorId);
        expect(capturedRequest!.additionalServices.map((e) => e.serviceId), [_svcCutId]);
        expect(capturedRequest!.isSmartDispatch, isFalse);
        expect(capturedRequest!.preferredBarberId, _barberFebriId);
        expect(capturedRequest!.notes, contains('Fade tipis'));
        expect(capturedRequest!.notes, contains('Samping 1mm'));
        expect(capturedRequest!.notes, contains('Preferensi jam: 12.00 WIB'));

        expect(find.text('S-01'), findsWidgets);
        expect(find.text('Rp 115.012'), findsOneWidget);
        expect(find.text('Rincian Tagihan'), findsOneWidget);
      },
    );

    testWidgets('shows Pilih Besok past closing and inline error on booking failure', (tester) async {
      _usePhoneViewport(tester);
      BookingRequest? captured;
      when(() => bookingRepo.createOnlineBooking(any())).thenAnswer((inv) {
        captured = inv.positionalArguments.first as BookingRequest;
        throw BookingFailure.fromErrorCode('no_available_barber');
      });

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _lateNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);

      await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();

      final scheduleList = find.descendant(
        of: find.byKey(const PageStorageKey<String>('booking_step_schedule')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('booking_pick_tomorrow_btn')),
        250,
        scrollable: scheduleList,
      );
      await tester.drag(scheduleList, const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_pick_tomorrow_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();
      await _scrollSheetToCheckbox(tester);
      await tester.tap(find.byKey(const Key('booking_policy_checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_confirm_submit_btn')));
      await tester.pumpAndSettle();

      expect(captured?.queueDate, '2026-12-21');
      expect(find.byKey(const Key('booking_confirm_error')), findsOneWidget);
      expect(find.textContaining('Tidak ada kapster aktif'), findsOneWidget);
    });

    testWidgets('shows LIBUR card on Monday for RR Barber Studio and jumps to Tuesday', (tester) async {
      _usePhoneViewport(tester);
      when(
        () => bookingRepo.fetchBookingContext(
          _tenantId,
          fromDate: any(named: 'fromDate'),
          toDate: any(named: 'toDate'),
        ),
      ).thenAnswer(
        (_) async => BookingContextData(
          barbershop: _rrShopOpen,
          services: [_services.first],
          barbers: const [
            BarberOption(
              id: 'b-ryan',
              tenantId: _tenantId,
              name: 'Riyanto (Ryan)',
              chairNumber: 1,
              speedVal: 27.5,
              isOnDuty: true,
              isReserveChair: false,
              isActive: true,
              weeklyOffDays: ['monday'],
            ),
          ],
          offDatesByBarber: const {},
          overridesByBarberService: const {},
        ),
      );

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _mondayNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);

      await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();

      expect(find.text('Tidak ada kapster aktif pada tanggal ini.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('booking_pick_next_open_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada kapster aktif pada tanggal ini.'), findsNothing);
      expect(find.byKey(const Key('booking_slot_10.00')), findsOneWidget);
    });

    testWidgets(
      'wizard and confirmation sheet stay overflow-free at 360x780 with 1.4x textScale and sentence-case CTAs',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _buildApp(
            authRepo: authRepo,
            discoveryRepo: discoveryRepo,
            bookingRepo: bookingRepo,
            nowUtc: _morningNowUtc,
          ),
        );
        await tester.pumpAndSettle();
        await _openBookingRoute(tester);

        expect(find.text('Lanjut'), findsOneWidget);
        await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();

        expect(find.text('Lanjut'), findsOneWidget);
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();

        expect(find.text('Konfirmasi Booking'), findsOneWidget);
        await tester.tap(find.byKey(const Key('booking_footer_cta')));
        await tester.pumpAndSettle();

        expect(find.text('Buat Booking & Tagihan'), findsOneWidget);
        expect(find.byKey(const Key('booking_pay_cash')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows Bayar di Toko chip when solo barber enables allowPayAtShop', (tester) async {
      _usePhoneViewport(tester);
      const soloShop = Barbershop(
        id: _tenantId,
        slug: 'rr-barber-studio',
        name: 'RR Barber Studio',
        ownerName: 'Riyanto',
        address: 'Kaladawa, Kab. Tegal',
        phone: '081234567890',
        openTime: '09:00',
        closeTime: '21:00',
        chairsCount: 1,
        washChairsCount: 0,
        hasCashierDesk: false,
        allowPayAtShop: true,
        barberSelectionFee: 0,
        isOpen: true,
        isActive: true,
      );
      when(
        () => bookingRepo.fetchBookingContext(
          _tenantId,
          fromDate: any(named: 'fromDate'),
          toDate: any(named: 'toDate'),
        ),
      ).thenAnswer(
        (_) async => BookingContextData(
          barbershop: soloShop,
          services: _services,
          barbers: _contextData.barbers,
          offDatesByBarber: const {},
          overridesByBarberService: const {},
        ),
      );

      await tester.pumpWidget(
        _buildApp(
          authRepo: authRepo,
          discoveryRepo: discoveryRepo,
          bookingRepo: bookingRepo,
          nowUtc: _morningNowUtc,
        ),
      );
      await tester.pumpAndSettle();
      await _openBookingRoute(tester);
      await tester.tap(find.byKey(const Key('booking_service_$_svcCutId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('booking_footer_cta')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('booking_pay_cash')), findsOneWidget);
      await tester.tap(find.byKey(const Key('booking_pay_cash')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Mode Solo aktif'), findsOneWidget);
      expect(
        find.textContaining('pembayaran dilakukan saat tiba (Mode Solo)'),
        findsOneWidget,
      );
      expect(find.text('Buat Tiket (Bayar di Toko)'), findsOneWidget);
      expect(find.textContaining('kode unik Rp 1–50'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('groupServicesPrioritizingHaircut places haircut before treatment and coloring', () {
      const treatment = BarbershopService(
        id: 's1',
        tenantId: 't1',
        serviceGroup: 'Treatment',
        name: 'Keratin',
        price: 230000,
        isStartingPrice: false,
        complexityScore: 9,
        complexityClass: 'rumit',
        baseDurationMin: 80,
        isActive: true,
        sortOrder: 1,
      );
      const coloring = BarbershopService(
        id: 's2',
        tenantId: 't1',
        serviceGroup: 'Coloring',
        name: 'Fashion Color',
        price: 200000,
        isStartingPrice: false,
        complexityScore: 9,
        complexityClass: 'rumit',
        baseDurationMin: 110,
        isActive: true,
        sortOrder: 2,
      );
      const haircut = BarbershopService(
        id: 's3',
        tenantId: 't1',
        serviceGroup: 'Hair Cut',
        name: 'Cut Only',
        price: 40000,
        isStartingPrice: false,
        complexityScore: 2,
        complexityClass: 'ringan',
        baseDurationMin: 20,
        isActive: true,
        sortOrder: 3,
      );
      final ordered = groupServicesPrioritizingHaircut([treatment, coloring, haircut]);
      expect(ordered.keys.toList(), ['Hair Cut', 'Treatment', 'Coloring']);
    });
  });
}
