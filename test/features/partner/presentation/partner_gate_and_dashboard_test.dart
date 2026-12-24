import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner/data/partner_dashboard_repository.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_gate.dart';
import 'package:geges_smartbarber/features/partner_account/data/partner_account_repository.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/providers/partner_account_providers.dart';
import 'package:geges_smartbarber/features/partner_barberman/data/barberman_console_repository.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/providers/barberman_console_providers.dart';
import 'package:geges_smartbarber/features/super_admin/data/super_admin_repository.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/providers/super_admin_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockPartnerDashboardRepository extends Mock implements PartnerDashboardRepository {}

class _MockBarbermanConsoleRepository extends Mock implements BarbermanConsoleRepository {}

class _MockPartnerAccountRepository extends Mock implements PartnerAccountRepository {}

class _MockSuperAdminRepository extends Mock implements SuperAdminRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const String _tenantId = '11111111-1111-4111-8111-111111111101';

AuthUser _partnerUser({
  required UserRole role,
  String? tenantId = _tenantId,
  bool isSuspended = false,
}) =>
    AuthUser(
      id: 'user-${role.claimValue}',
      email: '${role.claimValue}@febrian.test',
      fullName: 'Staff ${role.displayLabel}',
      role: role,
      tenantId: tenantId,
      isSuspended: isSuspended,
    );

PartnerDashboardSummary _sampleSummary({
  bool isOpen = true,
  bool isActive = true,
  bool isRealtimeConnected = true,
  bool includeNextSchedule = true,
  int pendingVerificationBadge = 6,
  int pendingRefundsBadge = 1,
  PartnerSetupChecklist? setupChecklist,
  PartnerSubscriptionInfo? subscription,
}) =>
    PartnerDashboardSummary(
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantSlug: 'febrian-barbershop',
      isOpen: isOpen,
      isActive: isActive,
      isRealtimeConnected: isRealtimeConnected,
      openTime: '09:00',
      closeTime: '21:00',
      todayWib: '2026-12-20',
      verificationToday: 2,
      scheduledToday: 5,
      activeToday: 1,
      unpaidToday: 3,
      completedToday: 8,
      cancelledToday: 1,
      proofSubmittedTotal: 4,
      unmatchedPaymentsCount: 2,
      pendingVerificationBadge: pendingVerificationBadge,
      liveQueueBadge: 6,
      pendingRefundsBadge: pendingRefundsBadge,
      setupChecklist: setupChecklist,
      subscription: subscription,
      nextSchedule: includeNextSchedule
          ? PartnerNextSchedule(
              reservationId: 'res-next',
              ticketNumber: 'S-04',
              customerName: 'Bagas Saputra',
              status: 'checked_in',
              estimatedStartTime: DateTime.utc(2026, 12, 20, 6, 30),
              estimatedDuration: 35,
              barberName: 'Febrian',
              chairNumber: 1,
              serviceName: 'Cut Only',
              isSmartDispatch: true,
            )
          : null,
    );

Future<ProviderContainer> _pumpPartnerApp(
  WidgetTester tester, {
  required AuthUser? user,
  required _MockAuthRepository authRepo,
  _MockPartnerDashboardRepository? dashboardRepo,
  AppFlavor flavor = AppFlavor.partner,
  Size physicalSize = const Size(1080, 2400),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = 2.625;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(user));
  when(authRepo.signOut).thenAnswer((_) async {});

  final discoveryRepo = _MockDiscoveryRepository();
  when(discoveryRepo.fetchBarbershops).thenAnswer((_) async => const []);
  when(discoveryRepo.fetchPromoBanners).thenAnswer((_) async => const []);
  when(() => discoveryRepo.fetchFavoriteTenantIds(any())).thenAnswer((_) async => const {});
  when(() => discoveryRepo.watchActiveTicket(any())).thenAnswer((_) => Stream.value(null));
  when(() => discoveryRepo.watchUnreadNotificationsCount(any()))
      .thenAnswer((_) => Stream.value(0));

  final repo = dashboardRepo ?? _MockPartnerDashboardRepository();
  final barbermanRepo = _MockBarbermanConsoleRepository();
  final accountRepo = _MockPartnerAccountRepository();
  final superAdminRepo = _MockSuperAdminRepository();
  when(
    () => superAdminRepo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')),
  ).thenAnswer(
    (_) => Stream<SuperAdminConsoleData>.value(
      SuperAdminConsoleData(
        serverNow: DateTime.utc(2026, 12, 20, 9),
        todayWib: '2026-12-20',
        isRealtimeConnected: true,
        kpis: const SuperAdminKpis(
          totalTenants: 0,
          activeTenants: 0,
          suspendedTenants: 0,
          pendingApplications: 0,
          approvedApplications: 0,
          rejectedApplications: 0,
        ),
        applications: const [],
        tenants: const [],
      ),
    ),
  );
  when(() => superAdminRepo.fetchThesisLab(tenantId: any(named: 'tenantId'))).thenAnswer(
    (_) async => ThesisLabData(
      generatedAt: DateTime.utc(2026, 12, 20, 9),
      accuracy: const ThesisAccuracyMetrics(
        sampleCount: 0,
        meetsMaeTarget: false,
        meetsMapeTarget: false,
        passesThesisTarget: false,
      ),
      latency: const ThesisLatencyMetrics(sampleCount: 0, meetsLatencyTarget: false),
      workloadVariance: const ThesisWorkloadVariance(
        smartDispatch: ThesisDispatchVarianceBucket(
          activeBarbers: 0,
          totalCuts: 0,
          avgMinutesPerBarber: 0,
          varianceMinutesSq: 0,
          stddevMinutes: 0,
          minMinutes: 0,
          maxMinutes: 0,
        ),
        manualDispatch: ThesisDispatchVarianceBucket(
          activeBarbers: 0,
          totalCuts: 0,
          avgMinutesPerBarber: 0,
          varianceMinutesSq: 0,
          stddevMinutes: 0,
          minMinutes: 0,
          maxMinutes: 0,
        ),
        overallVarianceMinutesSq: 0,
        overallStddevMinutes: 0,
      ),
      barberWorkloads: const [],
      tenantSummaries: const [],
    ),
  );
  when(
    () => barbermanRepo.watchChairConsole(
      tenantId: any(named: 'tenantId'),
      refreshTrigger: any(named: 'refreshTrigger'),
    ),
  ).thenAnswer(
    (_) => Stream<BarbermanChairConsole>.value(
      BarbermanChairConsole(
        tenantId: _tenantId,
        tenantName: 'Febrian Barbershop',
        tenantIsOpen: true,
        tenantIsActive: true,
        todayWib: '2026-12-20',
        serverNow: DateTime.utc(2026, 12, 20, 4),
        isRealtimeConnected: true,
        barber: const BarbermanChairProfile(
          id: 'barber-1',
          name: 'Raka Kapster',
          chairNumber: 1,
          isOnDuty: true,
          isActive: true,
          isReserveChair: false,
          speedVal: 27.5,
        ),
        summary: const BarbermanChairSummary(
          completedToday: 3,
          actionableQueueCount: 0,
          waitingCheckInCount: 0,
        ),
        upcomingQueue: const [],
      ),
    ),
  );
  when(accountRepo.fetchMyProfile).thenAnswer(
    (_) async => const PartnerAccountProfile(
      id: 'user-barberman',
      email: 'barberman@febrian.test',
      fullName: 'Raka Kapster',
      role: UserRole.barberman,
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
    ),
  );
  final container = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(flavor),
      isOfflineProvider.overrideWith((ref) => Stream.value(false)),
      authRepositoryProvider.overrideWithValue(authRepo),
      onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
      splashDelayProvider.overrideWithValue(Duration.zero),
      partnerDashboardRepositoryProvider.overrideWithValue(repo),
      barbermanConsoleRepositoryProvider.overrideWithValue(barbermanRepo),
      partnerAccountRepositoryProvider.overrideWithValue(accountRepo),
      superAdminRepositoryProvider.overrideWithValue(superAdminRepo),
      customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
      locationServiceProvider.overrideWithValue(const NoopLocationService()),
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
  return container;
}

void main() {
  group('PartnerGate direct widget & cold-start loading', () {
    testWidgets('shows loading spinner while auth stream is pending, then routes to role screen',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final barbermanRepo = _MockBarbermanConsoleRepository();
      when(
    () => barbermanRepo.watchChairConsole(
      tenantId: any(named: 'tenantId'),
      refreshTrigger: any(named: 'refreshTrigger'),
    ),
  ).thenAnswer(
        (_) => Stream<BarbermanChairConsole>.value(
          BarbermanChairConsole(
            tenantId: _tenantId,
            tenantName: 'Febrian Barbershop',
            tenantIsOpen: true,
            tenantIsActive: true,
            todayWib: '2026-12-20',
            serverNow: DateTime.utc(2026, 12, 20, 4),
            isRealtimeConnected: true,
            barber: const BarbermanChairProfile(
              id: 'barber-1',
              name: 'Raka Kapster',
              chairNumber: 1,
              isOnDuty: true,
              isActive: true,
              isReserveChair: false,
              speedVal: 27.5,
            ),
            summary: const BarbermanChairSummary(
              completedToday: 0,
              actionableQueueCount: 0,
              waitingCheckInCount: 0,
            ),
            upcomingQueue: const [],
          ),
        ),
      );
      final controller = StreamController<AuthUser?>();
      addTearDown(controller.close);
      when(authRepo.authStateChanges).thenAnswer((_) => controller.stream);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.partner),
            authRepositoryProvider.overrideWithValue(authRepo),
            barbermanConsoleRepositoryProvider.overrideWithValue(barbermanRepo),
          ],
          child: const MaterialApp(home: PartnerGate()),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      controller.add(_partnerUser(role: UserRole.barberman));
      await tester.pumpAndSettle();
      expect(find.text('KURSI #01'), findsOneWidget);

      controller.add(_partnerUser(role: UserRole.barberman, tenantId: null));
      await tester.pumpAndSettle();
      expect(find.text('Toko Belum Terhubung'), findsOneWidget);
      expect(find.text('Keluar'), findsOneWidget);

      controller.add(_partnerUser(role: UserRole.adminOwner, tenantId: null));
      await tester.pumpAndSettle();
      expect(find.text('Toko Belum Terhubung'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('PartnerGate 3-role RBAC & Router Guards', () {
    testWidgets('customer on partner flavor sees Akses Dibatasi with partner action label',
        (tester) async {
      final authRepo = _MockAuthRepository();
      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.customer, tenantId: null),
        authRepo: authRepo,
      );
      expect(find.text('Akses Dibatasi'), findsOneWidget);
      expect(find.text('Keluar & Ganti Akun Mitra'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('suspended partner sees Akun Dinonaktifkan on partner flavor', (tester) async {
      final authRepo = _MockAuthRepository();
      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner, isSuspended: true),
        authRepo: authRepo,
      );
      expect(find.text('Akun Dinonaktifkan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('customer flavor redirects /partner/admin to /home', (tester) async {
      final authRepo = _MockAuthRepository();
      final container = await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.customer, tenantId: null),
        authRepo: authRepo,
        flavor: AppFlavor.customer,
      );
      container.read(appRouterProvider).go(AppRoutes.partnerAdmin);
      await tester.pumpAndSettle();
      expect(
        container.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoutes.home,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('adminOwner renders title-case store, 6 KPIs, next schedule, and 10 tiles at 1.4x',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId))
          .thenAnswer((_) => Stream.value(_sampleSummary(pendingVerificationBadge: 120)));

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
        textScale: 1.4,
      );

      expect(find.text('Febrian Barbershop'), findsOneWidget);
      expect(find.text('Pemilik'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Toko Buka'), findsOneWidget);
      expect(find.textContaining('pengajuan batal menunggu'), findsOneWidget);
      expect(find.byKey(const Key('kpi_verification')), findsOneWidget);
      expect(find.byKey(const Key('kpi_scheduled')), findsOneWidget);
      expect(find.byKey(const Key('kpi_active')), findsOneWidget);
      expect(find.byKey(const Key('kpi_unpaid')), findsOneWidget);
      expect(find.byKey(const Key('kpi_completed')), findsOneWidget);
      expect(find.byKey(const Key('kpi_cancelled')), findsOneWidget);
      expect(find.text('Jadwal Berikutnya'), findsOneWidget);
      expect(find.text('13:30'), findsOneWidget);

      final scrollable = find
          .descendant(
            of: find.byKey(const Key('admin_dashboard_scroll_list')),
            matching: find.byType(Scrollable),
          )
          .first;

      await tester.scrollUntilVisible(
        find.byKey(const Key('partner_tile_payments')),
        200,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('99+'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('partner_tile_account')),
        250,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      for (final id in [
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
      ]) {
        expect(find.byKey(Key('partner_tile_$id')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('cashier sees only 5 tiles and ALL owner-only routes redirect to partnerAdmin',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId))
          .thenAnswer((_) => Stream.value(_sampleSummary()));

      final container = await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.cashier),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );

      expect(find.text('Kasir'), findsOneWidget);
      final scrollable = find
          .descendant(
            of: find.byKey(const Key('admin_dashboard_scroll_list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('partner_tile_account')),
        200,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      for (final allowed in [
        'payments',
        'live_queue',
        'cancellations',
        'manual_booking',
        'account',
      ]) {
        expect(find.byKey(Key('partner_tile_$allowed')), findsOneWidget);
      }
      for (final forbidden in ['barbers', 'services', 'settings', 'gallery', 'sales_report']) {
        expect(find.byKey(Key('partner_tile_$forbidden')), findsNothing);
      }

      for (final ownerRoute in [
        AppRoutes.partnerBarbers,
        AppRoutes.partnerServices,
        AppRoutes.partnerSettings,
        AppRoutes.partnerGallery,
        AppRoutes.partnerSalesReport,
      ]) {
        container.read(appRouterProvider).go(ownerRoute);
        await tester.pumpAndSettle();
        expect(
          container.read(appRouterProvider).routeInformationProvider.value.uri.path,
          AppRoutes.partnerAdmin,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('barberman stays locked to partnerBarberman and partnerAccount', (tester) async {
      final authRepo = _MockAuthRepository();
      final container = await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.barberman),
        authRepo: authRepo,
      );
      expect(find.text('KURSI #01'), findsOneWidget);
      for (final blocked in [
        AppRoutes.partnerAdmin,
        AppRoutes.partnerPayments,
        AppRoutes.partnerSalesReport,
        AppRoutes.partnerSuperAdmin,
      ]) {
        container.read(appRouterProvider).go(blocked);
        await tester.pumpAndSettle();
        expect(
          container.read(appRouterProvider).routeInformationProvider.value.uri.path,
          AppRoutes.partnerBarberman,
        );
      }
      container.read(appRouterProvider).go(AppRoutes.partnerAccount);
      await tester.pumpAndSettle();
      expect(
        container.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoutes.partnerAccount,
      );
      expect(find.text('Akun Saya'), findsOneWidget);

      container.read(appRouterProvider).go(AppRoutes.changePassword);
      await tester.pumpAndSettle();
      expect(
        container.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoutes.changePassword,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('superAdmin stays locked to partnerSuperAdmin and partnerAccount', (tester) async {
      final authRepo = _MockAuthRepository();
      final container = await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.superAdmin, tenantId: null),
        authRepo: authRepo,
      );
      expect(find.text('SmartBarber'), findsOneWidget);
      expect(find.text('SMARTBARBER ECOSYSTEM'), findsNothing);
      for (final blocked in [AppRoutes.partnerAdmin, AppRoutes.partnerBarberman]) {
        container.read(appRouterProvider).go(blocked);
        await tester.pumpAndSettle();
        expect(
          container.read(appRouterProvider).routeInformationProvider.value.uri.path,
          AppRoutes.partnerSuperAdmin,
        );
      }
      container.read(appRouterProvider).go(AppRoutes.partnerAccount);
      await tester.pumpAndSettle();
      expect(
        container.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoutes.partnerAccount,
      );
      container.read(appRouterProvider).go(AppRoutes.changePassword);
      await tester.pumpAndSettle();
      expect(
        container.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoutes.changePassword,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('error state always offers Keluar button including tenant_not_found',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream<PartnerDashboardSummary>.error(
          const PartnerDashboardFailure(
            code: 'tenant_not_found',
            message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.text('Gagal Memuat Dasbor'), findsOneWidget);
      expect(find.byKey(const Key('partner_error_logout_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AdminDashboardScreen Interactions & Edge States', () {
    testWidgets(
        'closing store asks confirmation; opening store calls RPC directly; failure shows SnackBar',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId))
          .thenAnswer((_) => Stream.value(_sampleSummary()));
      when(() => dashRepo.setOperationalStatus(tenantId: _tenantId, isOpen: false))
          .thenAnswer((_) async => false);
      when(() => dashRepo.setOperationalStatus(tenantId: _tenantId, isOpen: true)).thenThrow(
        const PartnerDashboardFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan sehingga operasional tidak dapat diubah.',
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );

      await tester.tap(find.byKey(const Key('partner_operational_switch')));
      await tester.pumpAndSettle();
      expect(find.text('Tutup Operasional Toko?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await tester.pumpAndSettle();
      verifyNever(() => dashRepo.setOperationalStatus(tenantId: _tenantId, isOpen: false));

      await tester.tap(find.byKey(const Key('partner_operational_switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_close_store_btn')));
      await tester.pumpAndSettle();
      verify(() => dashRepo.setOperationalStatus(tenantId: _tenantId, isOpen: false)).called(1);
      // Confirmed state persists visually instead of snapping back.
      expect(find.text('Toko Tutup'), findsOneWidget);

      await tester.tap(find.byKey(const Key('partner_operational_switch')));
      await tester.pumpAndSettle();
      expect(
        find.text('Toko sedang dinonaktifkan sehingga operasional tidak dapat diubah.'),
        findsOneWidget,
      );
      verify(() => dashRepo.setOperationalStatus(tenantId: _tenantId, isOpen: true)).called(1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inactive tenant shows NONAKTIF pill & disables switch', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            isOpen: false,
            isActive: false,
            includeNextSchedule: false,
            pendingRefundsBadge: 0,
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );

      expect(find.text('NONAKTIF'), findsOneWidget);
      expect(find.byKey(const Key('partner_inactive_banner')), findsOneWidget);
      expect(find.text('Belum ada antrean aktif hari ini'), findsOneWidget);
      final sw = tester.widget<Switch>(find.byKey(const Key('partner_operational_switch')));
      expect(sw.onChanged, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('disconnected realtime shows TERJEDA pill cleanly on narrow 320dp screen',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(_sampleSummary(isRealtimeConnected: false)),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
        physicalSize: const Size(840, 2000), // 320dp narrow screen fallback
      );
      expect(find.text('TERJEDA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('logout requires confirmation dialog before calling signOut', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId))
          .thenAnswer((_) => Stream.value(_sampleSummary()));

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );

      await tester.tap(find.byKey(const Key('partner_logout_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Keluar dari Portal Mitra?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await tester.pumpAndSettle();
      verifyNever(authRepo.signOut);

      await tester.tap(find.byKey(const Key('partner_logout_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('partner_logout_confirm_btn')));
      await tester.pumpAndSettle();
      verify(authRepo.signOut).called(1);
    });

    testWidgets(
        'renders carbon-steel palette and grouped Operate-Mode ledger without overflow at 320dp 1.4x',
        (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId))
          .thenAnswer((_) => Stream.value(_sampleSummary()));

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
        physicalSize: const Size(840, 2200), // 320dp width at 2.625 dpr
        textScale: 1.4,
      );

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, AppColors.partnerBackground);

      final opCard = tester.widget<AnimatedContainer>(
        find.byKey(const Key('partner_operational_card')),
      );
      final opDeco = opCard.decoration! as BoxDecoration;
      expect(opDeco.color, AppColors.partnerSurface);

      final scrollable = find
          .descendant(
            of: find.byKey(const Key('admin_dashboard_scroll_list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Operasional Harian'),
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Operasional Harian'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Manajemen Toko & Kas'),
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Manajemen Toko & Kas'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('partner_tile_account')),
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Akun'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows dismissible 5-step setup checklist for owner when incomplete', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            setupChecklist: const PartnerSetupChecklist(
              activeServicesCount: 3,
              activeBarbersCount: 0,
              hasQrisConfigured: false,
              hasAnyBooking: false,
            ),
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.byKey(const Key('partner_setup_checklist_card')), findsOneWidget);
      expect(find.text('2/5 selesai'), findsOneWidget);

      await tester.tap(find.byKey(const Key('partner_setup_checklist_dismiss_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('partner_setup_checklist_card')), findsNothing);
    });

    testWidgets('hides 5-step setup checklist for cashier', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            setupChecklist: const PartnerSetupChecklist(
              activeServicesCount: 3,
              activeBarbersCount: 0,
              hasQrisConfigured: false,
              hasAnyBooking: false,
            ),
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.cashier),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.byKey(const Key('partner_setup_checklist_card')), findsNothing);
    });

    testWidgets('hides 5-step setup checklist for owner when all 5 steps complete', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            setupChecklist: const PartnerSetupChecklist(
              activeServicesCount: 3,
              activeBarbersCount: 2,
              hasQrisConfigured: true,
              hasAnyBooking: true,
            ),
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.byKey(const Key('partner_setup_checklist_card')), findsNothing);
    });

    testWidgets('shows subscription grace_period banner for owner only', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            subscription: const PartnerSubscriptionInfo(
              tier: 'pro',
              status: 'grace_period',
              maxActiveBarbers: 6,
              activeBarbersCount: 3,
            ),
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.adminOwner),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.byKey(const Key('partner_subscription_banner')), findsOneWidget);
      expect(find.textContaining('Masa Tenggang 7 Hari'), findsOneWidget);
    });

    testWidgets('hides subscription banner for cashier role', (tester) async {
      final authRepo = _MockAuthRepository();
      final dashRepo = _MockPartnerDashboardRepository();
      when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
        (_) => Stream.value(
          _sampleSummary(
            subscription: const PartnerSubscriptionInfo(
              tier: 'pro',
              status: 'suspended_readonly',
              maxActiveBarbers: 6,
              activeBarbersCount: 3,
            ),
          ),
        ),
      );

      await _pumpPartnerApp(
        tester,
        user: _partnerUser(role: UserRole.cashier),
        authRepo: authRepo,
        dashboardRepo: dashRepo,
      );
      expect(find.byKey(const Key('partner_subscription_banner')), findsNothing);
    });
  });
}
