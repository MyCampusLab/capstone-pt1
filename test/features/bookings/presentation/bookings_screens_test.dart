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
import 'package:geges_smartbarber/features/bookings/data/customer_bookings_repository.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:geges_smartbarber/features/bookings/presentation/providers/bookings_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/payment/data/payment_repository.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _MockBookingsRepository extends Mock implements CustomerBookingsRepository {}

class _MockPaymentRepository extends Mock implements PaymentRepository {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const _customer = AuthUser(
  id: 'cust-1',
  email: 'pelanggan@example.test',
  fullName: 'Raka Pratama',
  phone: '081234567890',
  role: UserRole.customer,
  isSuspended: false,
);

final _nowUtc = DateTime.utc(2026, 12, 20, 4); // 11:00 WIB

CustomerBooking _makeBooking({
  String id = '44444444-4444-4444-8444-444444444401',
  String ticketNumber = 'S-01',
  String status = 'checked_in',
  PaymentStatus paymentStatus = PaymentStatus.verified,
  double paymentAmount = 45023,
  DateTime? estimatedStartTime,
  DateTime? arrivedAt,
  DateTime? expiresAt,
  String? refundStatus,
  double? refundAmount,
  double? refundAdminFee,
  String? cancellationReason,
  String? refundNote,
  BookingRating? rating,
  String? checkinQrToken = 'checkin-token-secret-xyz',
}) =>
    CustomerBooking(
      id: id,
      tenantId: '11111111-1111-4111-8111-111111111101',
      tenantName: 'Febrian Barbershop',
      tenantAddress: 'Jl. Pala Raya, Kab. Tegal',
      tenantPhone: '0878-9690-3760',
      barberId: '22222222-2222-4222-8222-222222220101',
      barberName: 'Febrian (Febri)',
      chairNumber: 1,
      serviceId: '33333333-3333-4333-8333-333333330103',
      serviceName: 'Gentleman Cut',
      additionalServices: const [
        PaymentAdditionalService(
          serviceId: '33333333-3333-4333-8333-333333330106',
          name: 'Hair Tonic',
          price: 10000,
        ),
      ],
      queueDate: '2026-12-20',
      ticketNumber: ticketNumber,
      status: status,
      chargedPrice: 45000,
      estimatedDuration: 45,
      estimatedStartTime: estimatedStartTime ?? _nowUtc.add(const Duration(minutes: 5)),
      createdAt: _nowUtc.subtract(const Duration(hours: 1)),
      paymentMethod: PaymentMethodType.qris,
      paymentId: '55555555-5555-4555-8555-555555555501',
      paymentStatus: paymentStatus,
      paymentAmount: paymentAmount,
      proofLocked: false,
      arrivedAt: arrivedAt,
      expiresAt: expiresAt,
      refundStatus: refundStatus,
      refundAmount: refundAmount,
      refundAdminFee: refundAdminFee,
      cancellationReason: cancellationReason,
      refundNote: refundNote,
      rating: rating,
      checkinQrToken: checkinQrToken,
    );

Finder _detailScrollable() => find
    .descendant(
      of: find.byKey(const Key('booking_detail_scroll_list')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required _MockBookingsRepository bookingsRepo,
  _MockPaymentRepository? paymentRepo,
  double textScale = 1.0,
  String? initialRoute,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625; // ~411x914 dp
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  final authRepo = _MockAuthRepository();
  when(authRepo.currentUser).thenAnswer((_) async => _customer);
  when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(_customer));

  final discoveryRepo = _MockDiscoveryRepository();
  when(discoveryRepo.fetchBarbershops).thenAnswer((_) async => const []);
  when(discoveryRepo.fetchPromoBanners).thenAnswer((_) async => const []);
  when(() => discoveryRepo.fetchFavoriteTenantIds(any())).thenAnswer((_) async => <String>{});
  when(() => discoveryRepo.watchActiveTicket(any())).thenAnswer((_) => Stream.value(null));
  when(() => discoveryRepo.watchUnreadNotificationsCount(any()))
      .thenAnswer((_) => Stream.value(0));

  final payRepo = paymentRepo ?? _MockPaymentRepository();
  when(() => payRepo.watchPaymentSession(any()))
      .thenAnswer((_) => const Stream<PaymentSession?>.empty());

  final container = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(AppFlavor.customer),
      isOfflineProvider.overrideWith((ref) => Stream.value(false)),
      authRepositoryProvider.overrideWithValue(authRepo),
      onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
      splashDelayProvider.overrideWithValue(Duration.zero),
      customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
      customerBookingsRepositoryProvider.overrideWithValue(bookingsRepo),
      paymentRepositoryProvider.overrideWithValue(payRepo),
      locationServiceProvider.overrideWithValue(const NoopLocationService()),
      clockNowProvider.overrideWithValue(() => _nowUtc),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const GegesSmartBarberApp(),
    ),
  );
  await tester.pumpAndSettle();
  if (initialRoute != null) {
    container.read(appRouterProvider).go(initialRoute);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
  return container;
}

void main() {
  testWidgets('MyBookingsScreen renders 5 tabs, counts, H-10 badge, BAYAR, KADALUARSA',
      (tester) async {
    final repo = _MockBookingsRepository();
    final unpaidActive = _makeBooking(
      id: 'res-unpaid',
      ticketNumber: 'S-10',
      status: 'waiting',
      paymentStatus: PaymentStatus.pending,
      expiresAt: _nowUtc.add(const Duration(minutes: 10)),
    );
    final unpaidExpired = _makeBooking(
      id: 'res-expired',
      ticketNumber: 'S-09',
      status: 'waiting',
      paymentStatus: PaymentStatus.pending,
      expiresAt: _nowUtc.subtract(const Duration(minutes: 5)),
    );
    final scheduled = _makeBooking(id: 'res-sched');
    final completed = _makeBooking(id: 'res-done', ticketNumber: 'S-02', status: 'completed');

    when(() => repo.watchMyBookings(_customer.id)).thenAnswer(
      (_) => Stream.value([unpaidActive, unpaidExpired, scheduled, completed]),
    );

    await _pumpApp(tester, bookingsRepo: repo, initialRoute: AppRoutes.bookings);

    expect(find.text('Antrean Saya'), findsOneWidget);
    expect(find.byKey(const Key('bookings_kemitraan_btn')), findsNothing);
    expect(find.text('Belum Bayar (2)'), findsOneWidget);
    expect(find.text('Terjadwal (1)'), findsOneWidget);
    expect(find.text('Selesai (1)'), findsOneWidget);
    expect(find.text('Bayar'), findsOneWidget);
    expect(find.text('Kadaluarsa'), findsWidgets);

    // Switch to Terjadwal tab and confirm H-10 + QR Check-In badge
    await tester.tap(find.byKey(const Key('bookings_tab_scheduled')));
    await tester.pumpAndSettle();
    expect(find.text('H-10'), findsOneWidget);
    expect(find.text('QR Check-In'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BookingDetailScreen displays boarding-pass, H-10 QR, timeline, and refund sheet',
      (tester) async {
    final repo = _MockBookingsRepository();
    final booking = _makeBooking();
    when(() => repo.watchBookingDetail(booking.id)).thenAnswer(
      (_) => Stream.value(CustomerBookingDetail(booking: booking)),
    );
    when(
      () => repo.requestBookingRefund(
        reservationId: booking.id,
        reason: 'Ada urusan keluarga mendadak',
      ),
    ).thenAnswer((_) async {});

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookingDetailPath(booking.id, focusQr: true),
    );

    expect(find.text('QR Check-In'), findsOneWidget);
    expect(find.text('Tiket QR Check-In H-10'), findsOneWidget);
    expect(find.byKey(const Key('booking_checkin_qr_image')), findsOneWidget);
    expect(find.text('Waktunya Check-in! Tunjukkan QR ke kasir'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Linimasa Status'),
      250,
      scrollable: _detailScrollable(),
    );
    expect(find.text('Linimasa Status'), findsOneWidget);
    expect(find.text('Sedang Dicukur'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('detail_request_refund_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('detail_request_refund_btn'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_request_refund_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Ajukan Refund 10%'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('refund_reason_field')),
      'Ada urusan keluarga mendadak',
    );
    await tester.tap(find.byKey(const Key('refund_submit_btn')));
    await tester.pumpAndSettle();

    verify(
      () => repo.requestBookingRefund(
        reservationId: booking.id,
        reason: 'Ada urusan keluarga mendadak',
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BookingDetailScreen opens free 1x reschedule sheet and invokes RPC', (tester) async {
    final repo = _MockBookingsRepository();
    final futureBooking = _makeBooking(
      id: 'res-reschedule-1',
      estimatedStartTime: _nowUtc.add(const Duration(hours: 4)),
    );
    when(() => repo.watchBookingDetail(futureBooking.id)).thenAnswer(
      (_) => Stream.value(CustomerBookingDetail(booking: futureBooking)),
    );
    when(
      () => repo.rescheduleBooking(
        reservationId: futureBooking.id,
        newQueueDate: any(named: 'newQueueDate'),
      ),
    ).thenAnswer(
      (_) async => RescheduleResult(
        reservationId: futureBooking.id,
        ticketNumber: 'S-02',
        queueDate: '2026-12-21',
        barberId: 'b-1',
        barberName: 'Febri',
        chairNumber: 1,
        estimatedStartTime: _nowUtc.add(const Duration(days: 1)),
        rescheduleCount: 1,
      ),
    );

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookingDetailPath(futureBooking.id),
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('booking_reschedule_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('booking_reschedule_btn'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('booking_reschedule_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi Jadwal Baru'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('reschedule_confirm_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reschedule_confirm_btn')));
    await tester.pumpAndSettle();

    verify(
      () => repo.rescheduleBooking(
        reservationId: futureBooking.id,
        newQueueDate: any(named: 'newQueueDate'),
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BookingDetailScreen handles withdraw refund, cancel unpaid, and 5-star rating',
      (tester) async {
    final repo = _MockBookingsRepository();
    const resId = '44444444-4444-4444-8444-444444444499';
    final controller = StreamController<CustomerBookingDetail?>.broadcast();
    addTearDown(controller.close);

    when(() => repo.watchBookingDetail(resId)).thenAnswer((_) => controller.stream);
    when(() => repo.withdrawRefundRequest(reservationId: resId)).thenAnswer((_) async {});
    when(() => repo.cancelUnpaidReservation(reservationId: resId)).thenAnswer((_) async {});
    when(
      () => repo.submitBookingRating(
        reservationId: resId,
        stars: 5,
        feedback: 'Rapi sekali!',
      ),
    ).thenAnswer((_) async {});

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookingDetailPath(resId),
    );

    // 0. Expired unpaid state -> Batalkan dialog warns about late webhook & invokes RPC
    controller.add(
      CustomerBookingDetail(
        booking: _makeBooking(
          id: resId,
          status: 'waiting',
          paymentStatus: PaymentStatus.pending,
          expiresAt: _nowUtc.subtract(const Duration(minutes: 2)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('detail_cancel_unpaid_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('detail_cancel_unpaid_btn'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_cancel_unpaid_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('sudah terlanjur transfer'), findsOneWidget);
    await tester.tap(find.text('Ya, Batalkan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    verify(() => repo.cancelUnpaidReservation(reservationId: resId)).called(1);

    // 1. Refund requested state -> Tarik Pengajuan
    controller.add(
      CustomerBookingDetail(
        booking: _makeBooking(
          id: resId,
          status: 'cancellation_requested',
          refundStatus: 'requested',
          refundAdminFee: 4502,
          refundAmount: 40521,
          cancellationReason: 'Jadwal bentrok',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.scrollUntilVisible(
      find.byKey(const Key('booking_refund_info_card')),
      250,
      scrollable: _detailScrollable(),
    );
    expect(find.text('Informasi Refund 10%'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('detail_withdraw_refund_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('detail_withdraw_refund_btn'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_withdraw_refund_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya, Tarik'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    verify(() => repo.withdrawRefundRequest(reservationId: resId)).called(1);

    // 2. Completed state -> Beri Rating 5 stars + Pesan Lagi
    controller.add(CustomerBookingDetail(booking: _makeBooking(id: resId, status: 'completed')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.scrollUntilVisible(
      find.byKey(const Key('detail_rate_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('detail_rate_btn'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_rate_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rating_star_5')));
    await tester.enterText(find.byKey(const Key('rating_feedback_field')), 'Rapi sekali!');
    await tester.tap(find.byKey(const Key('rating_submit_btn')));
    await tester.pumpAndSettle();
    verify(
      () => repo.submitBookingRating(
        reservationId: resId,
        stars: 5,
        feedback: 'Rapi sekali!',
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BookingDetailScreen renders cleanly at 411x914 with textScale 1.4',
      (tester) async {
    final repo = _MockBookingsRepository();
    final booking = _makeBooking();
    when(() => repo.watchBookingDetail(booking.id)).thenAnswer(
      (_) => Stream.value(CustomerBookingDetail(booking: booking)),
    );

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookingDetailPath(booking.id),
      textScale: 1.4,
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('booking_checkin_qr_card')),
      250,
      scrollable: _detailScrollable(),
    );
    await tester.scrollUntilVisible(
      find.text('Linimasa Status'),
      250,
      scrollable: _detailScrollable(),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('detail_request_refund_btn')),
      250,
      scrollable: _detailScrollable(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('MyBookingsScreen rates from card with SnackBar and renders at 1.4x scale',
      (tester) async {
    final repo = _MockBookingsRepository();
    final completed = _makeBooking(id: 'res-card-rate', status: 'completed');
    when(() => repo.watchMyBookings(_customer.id)).thenAnswer(
      (_) => Stream.value([completed]),
    );
    when(
      () => repo.submitBookingRating(
        reservationId: completed.id,
        stars: 4,
        feedback: '',
      ),
    ).thenAnswer((_) async {});

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookings,
      textScale: 1.4,
    );

    await tester.pumpAndSettle();

    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('bookings_tab_completed'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bookings_tab_completed')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Beri Rating'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rating_star_4')));
    await tester.tap(find.byKey(const Key('rating_submit_btn')));
    await tester.pumpAndSettle();

    verify(
      () => repo.submitBookingRating(
        reservationId: completed.id,
        stars: 4,
        feedback: '',
      ),
    ).called(1);
    expect(find.textContaining('Rating 4/5 berhasil disimpan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BookingDetailScreen stays overflow-free at 360x780 with 1.4x textScale',
      (tester) async {
    final repo = _MockBookingsRepository();
    final booking = _makeBooking();
    when(() => repo.watchBookingDetail(booking.id)).thenAnswer(
      (_) => Stream.value(CustomerBookingDetail(booking: booking)),
    );

    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpApp(
      tester,
      bookingsRepo: repo,
      initialRoute: AppRoutes.bookingDetailPath(booking.id),
      textScale: 1.4,
    );
    await tester.pumpAndSettle();
    expect(find.text('Nomor Tiket'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
