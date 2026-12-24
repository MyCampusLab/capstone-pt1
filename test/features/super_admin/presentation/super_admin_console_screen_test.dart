import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/data/partner_sales_report_repository.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/providers/partner_sales_report_providers.dart';
import 'package:geges_smartbarber/features/super_admin/data/super_admin_repository.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/providers/super_admin_providers.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/views/super_admin_console_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockSuperAdminRepository extends Mock implements SuperAdminRepository {}

class _MockExportService extends Mock implements SalesReportExportService {}

const String _appId = '33333333-3333-4333-8333-333333333301';
const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _staffId = '44444444-4444-4444-8444-444444444401';

AuthUser _superAdminUser({UserRole role = UserRole.superAdmin, bool isSuspended = false}) =>
    AuthUser(
      id: 'user-super-admin',
      email: 'admin@geges.id',
      fullName: 'Irsyad Owner',
      role: role,
      isSuspended: isSuspended,
      tenantId: role == UserRole.barberman ? _tenantId : null,
    );

SuperAdminConsoleData _sampleConsole({bool isRealtimeConnected = true}) => SuperAdminConsoleData(
      serverNow: DateTime.utc(2026, 12, 20, 9),
      todayWib: '2026-12-20',
      isRealtimeConnected: isRealtimeConnected,
      kpis: const SuperAdminKpis(
        totalTenants: 2,
        activeTenants: 1,
        suspendedTenants: 1,
        pendingApplications: 1,
        approvedApplications: 1,
        rejectedApplications: 0,
      ),
      applications: const [
        SuperAdminApplicationItem(
          id: _appId,
          applicantUserId: '55555555-5555-4555-8555-555555555501',
          businessName: 'Maju Jaya Barber',
          legalName: 'CV Maju Jaya',
          ownerName: 'Andi Wijaya',
          ownerEmail: 'andi@majujaya.id',
          ownerPhone: '081234567890',
          address: 'Jl. Kartini No. 12, Tegal',
          taxId: '01.234.567.8-901.000',
          businessDocPath: '55555555-5555-4555-8555-555555555501/izin_usaha.jpg',
          taxDocPath: '55555555-5555-4555-8555-555555555501/npwp.pdf',
          packageCode: 'free_partner',
          packagePrice: 0,
          status: 'pending',
        ),
      ],
      tenants: const [
        SuperAdminTenantItem(
          id: _tenantId,
          slug: 'febrian-barbershop',
          name: 'Febrian Barbershop',
          ownerName: 'Hanifan Prasetyo',
          phone: '087896903760',
          address: 'Jl. Pala Raya, Tegal',
          openTime: '09:00',
          closeTime: '21:00',
          chairsCount: 4,
          isOpen: true,
          isActive: true,
          hasQris: true,
          activeBarbersCount: 3,
          staffCount: 4,
          liveQueueCount: 2,
          completedTodayCount: 7,
        ),
        SuperAdminTenantItem(
          id: '11111111-1111-4111-8111-111111111102',
          slug: 'rr-barber-studio',
          name: 'RR Barber Studio',
          ownerName: 'Riyanto',
          phone: '088226323086',
          address: 'Kaladawa, Tegal',
          openTime: '10:00',
          closeTime: '21:00',
          chairsCount: 2,
          isOpen: false,
          isActive: false,
          hasQris: false,
          activeBarbersCount: 0,
          staffCount: 1,
          liveQueueCount: 0,
          completedTodayCount: 0,
        ),
      ],
    );

ThesisLabData _sampleLab({bool passes = true, int sampleCount = 15}) => ThesisLabData(
      generatedAt: DateTime.utc(2026, 12, 20, 9),
      accuracy: ThesisAccuracyMetrics(
        sampleCount: sampleCount,
        maeMinutesRounded: sampleCount == 0 ? null : (passes ? 2.4 : 5.2),
        maeMinutesCrisp: sampleCount == 0 ? null : (passes ? 2.1 : 4.9),
        mapePercentage: sampleCount == 0 ? null : (passes ? 9.5 : 19.3),
        meetsMaeTarget: passes && sampleCount > 0,
        meetsMapeTarget: passes && sampleCount > 0,
        passesThesisTarget: passes && sampleCount > 0,
      ),
      latency: ThesisLatencyMetrics(
        sampleCount: sampleCount,
        avgLatencyMs: sampleCount == 0 ? null : 16.5,
        p95LatencyMs: sampleCount == 0 ? null : 31.2,
        maxLatencyMs: sampleCount == 0 ? null : 44.0,
        pctUnder50Ms: sampleCount == 0 ? null : 100.0,
        meetsLatencyTarget: sampleCount > 0,
      ),
      workloadVariance: const ThesisWorkloadVariance(
        smartDispatch: ThesisDispatchVarianceBucket(
          activeBarbers: 3,
          totalCuts: 10,
          avgMinutesPerBarber: 85,
          varianceMinutesSq: 18,
          stddevMinutes: 4.24,
          minMinutes: 80,
          maxMinutes: 91,
        ),
        manualDispatch: ThesisDispatchVarianceBucket(
          activeBarbers: 2,
          totalCuts: 5,
          avgMinutesPerBarber: 60,
          varianceMinutesSq: 169,
          stddevMinutes: 13,
          minMinutes: 47,
          maxMinutes: 73,
        ),
        overallVarianceMinutesSq: 25,
        overallStddevMinutes: 5,
      ),
      barberWorkloads: const [
        ThesisBarberWorkload(
          barberId: 'b-1',
          barberName: 'Febrian',
          tenantName: 'Febrian Barbershop',
          chairNumber: 1,
          completedCuts: 8,
          totalMinutesWorked: 210,
          smartDispatchCuts: 6,
          manualCuts: 2,
        ),
        ThesisBarberWorkload(
          barberId: 'b-2',
          barberName: 'Ferdi',
          tenantName: 'Febrian Barbershop',
          chairNumber: 2,
          completedCuts: 7,
          totalMinutesWorked: 195,
          smartDispatchCuts: 6,
          manualCuts: 1,
        ),
      ],
      tenantSummaries: const [
        ThesisTenantSummary(
          tenantId: _tenantId,
          tenantSlug: 'febrian-barbershop',
          tenantName: 'Febrian Barbershop',
          sampleCount: 15,
          maeMinutesRounded: 2.4,
          mapePercentage: 9.5,
          avgLatencyMs: 16.5,
        ),
      ],
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _pumpSuperAdmin(
  WidgetTester tester, {
  required _MockSuperAdminRepository repo,
  required _MockAuthRepository authRepo,
  _MockExportService? exportService,
  Size logicalSize = const Size(412, 915),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  when(authRepo.authStateChanges)
      .thenAnswer((_) => Stream<AuthUser?>.value(_superAdminUser()));
  when(authRepo.signOut).thenAnswer((_) async {});

  final router = GoRouter(
    initialLocation: AppRoutes.partnerSuperAdmin,
    routes: [
      GoRoute(
        path: AppRoutes.partnerSuperAdmin,
        builder: (_, __) => const SuperAdminConsoleScreen(),
      ),
      GoRoute(
        path: AppRoutes.partnerAccount,
        builder: (_, __) => const Scaffold(body: Center(child: Text('AKUN_PAGE'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(authRepo),
      superAdminRepositoryProvider.overrideWithValue(repo),
      salesReportExportServiceProvider.overrideWithValue(exportService ?? _MockExportService()),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.dark(),
        routerConfig: router,
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(() {
    registerFallbackValue(BroadcastScope.allPartners);
  });

  testWidgets('Tab 1 Onboarding reviews KYC image/PDF, validates reject note, and approves',
      (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());
    when(() => repo.createKycDocumentSignedUrl(any()))
        .thenAnswer((_) async => 'https://example.supabase.co/storage/v1/object/sign/doc');
    when(
      () => repo.approveApplication(
        applicationId: _appId,
        slug: 'maju-jaya-barber',
        reviewNote: any(named: 'reviewNote'),
      ),
    ).thenAnswer((_) async => 'maju-jaya-barber');
    when(
      () => repo.rejectApplication(
        applicationId: _appId,
        reviewNote: 'Dokumen buram tidak terbaca',
      ),
    ).thenAnswer((_) async {});

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);

    expect(find.text('SmartBarber'), findsOneWidget);
    expect(find.text('SMARTBARBER ECOSYSTEM'), findsNothing);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Maju Jaya Barber'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sa_app_card_$_appId')));
    await _settle(tester);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Buka Dokumen PDF'), findsOneWidget);

    // Short reject note shows inline error.
    await tester.enterText(find.byKey(const Key('sa_review_note_field')), 'No');
    await tester.ensureVisible(find.byKey(const Key('sa_reject_app_btn')));
    await tester.tap(find.byKey(const Key('sa_reject_app_btn')));
    await _settle(tester);
    expect(find.text('Alasan penolakan wajib diisi minimal 5 karakter.'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('sa_approve_app_btn')));
    await tester.tap(find.byKey(const Key('sa_approve_app_btn')));
    await _settle(tester);

    verify(
      () => repo.approveApplication(
        applicationId: _appId,
        slug: 'maju-jaya-barber',
        reviewNote: any(named: 'reviewNote'),
      ),
    ).called(1);
    expect(find.textContaining('maju-jaya-barber'), findsOneWidget);
  });

  testWidgets('Tab 2 Tenant shows KPIs, search, suspend confirmation, and Inspeksi Staff sheet',
      (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());
    when(
      () => repo.setTenantActive(
        tenantId: _tenantId,
        isActive: false,
      ),
    ).thenAnswer((_) async {});
    when(() => repo.fetchTenantStaff(_tenantId)).thenAnswer(
      (_) async => const [
        SuperAdminStaffMember(
          userId: _staffId,
          fullName: 'Irma Kasir',
          email: 'irma@febrian.id',
          role: 'cashier',
          isSuspended: false,
        ),
      ],
    );
    when(
      () => repo.setUserSuspended(userId: _staffId, isSuspended: true),
    ).thenAnswer((_) async {});

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);
    await tester.tap(find.text('Tenant'));
    await _settle(tester);

    expect(find.text('2'), findsWidgets);
    expect(find.text('febrian-barbershop'), findsOneWidget);
    expect(find.text('QRIS Siap'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('sa_tenant_search_field')), 'rr barber');
    await _settle(tester);
    expect(find.text('RR Barber Studio'), findsOneWidget);
    expect(find.text('Febrian Barbershop'), findsNothing);

    await tester.enterText(find.byKey(const Key('sa_tenant_search_field')), '');
    await _settle(tester);

    await tester.tap(find.byKey(const Key('sa_tenant_switch_$_tenantId')));
    await _settle(tester);
    expect(find.text('Suspend Toko Mitra?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sa_confirm_tenant_toggle_btn')));
    await _settle(tester);
    verify(() => repo.setTenantActive(tenantId: _tenantId, isActive: false)).called(1);

    await tester.ensureVisible(find.byKey(const Key('sa_inspect_staff_$_tenantId')));
    await tester.tap(find.byKey(const Key('sa_inspect_staff_$_tenantId')));
    await _settle(tester);
    expect(find.text('Irma Kasir'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sa_staff_toggle_$_staffId')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_confirm_staff_toggle_btn')));
    await _settle(tester);
    verify(() => repo.setUserSuspended(userId: _staffId, isSuspended: true)).called(1);

    when(
      () => repo.updateTenantSubscription(
        tenantId: _tenantId,
        tier: 'pro',
        status: 'grace_period',
        maxActiveBarbers: 6,
      ),
    ).thenAnswer((_) async {});
    await tester.ensureVisible(find.byKey(const Key('sa_tenant_sub_btn_$_tenantId')));
    await tester.tap(find.byKey(const Key('sa_tenant_sub_btn_$_tenantId')));
    await _settle(tester);
    await tester.tap(find.text('Pro (6)'));
    await _settle(tester);
    await tester.tap(find.text('Masa Tenggang 7h'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_sub_save_btn')));
    await _settle(tester);
    verify(
      () => repo.updateTenantSubscription(
        tenantId: _tenantId,
        tier: 'pro',
        status: 'grace_period',
        maxActiveBarbers: 6,
      ),
    ).called(1);
  });

  testWidgets('Tab 3 Lab Skripsi displays pass/calibrate banners, bars, latency, and exports CSV',
      (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();
    final exportService = _MockExportService();
    String? savedCsv;

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(repo.fetchThesisLab).thenAnswer((_) async => _sampleLab());
    when(() => repo.fetchThesisLab(tenantId: _tenantId))
        .thenAnswer((_) async => _sampleLab(passes: false));
    when(() => repo.fetchThesisExportRows(tenantId: any(named: 'tenantId'))).thenAnswer(
      (_) async => const ThesisExportBundle(
        totalCount: 1,
        truncated: false,
        rows: [
          ThesisExportRow(
            reservationId: 'r-1',
            tenantSlug: 'febrian-barbershop',
            tenantName: 'Febrian Barbershop',
            queueDate: '2026-12-20',
            ticketNumber: 'S-01',
            customerName: '=EVIL()',
            barberName: 'Febrian',
            chairNumber: 1,
            serviceName: 'Cut Only',
            x1Complexity: 2.5,
            x2BarberSpeed: 27.5,
            zCrispMin: 26,
            estDurationMin: 26,
            actualDurationMin: 25,
            isSmartDispatch: true,
            bookingType: 'online',
          ),
        ],
      ),
    );
    when(
      () => exportService.saveCsv(
        fileName: any(named: 'fileName'),
        csvContent: any(named: 'csvContent'),
      ),
    ).thenAnswer((invocation) async {
      savedCsv = invocation.namedArguments[#csvContent] as String;
      return '/tmp/lab_skripsi_bab4_semua_tenant.csv';
    });

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo, exportService: exportService);
    await tester.tap(find.text('Lab Skripsi'));
    await _settle(tester);

    expect(find.textContaining('LULUS TARGET SKRIPSI'), findsOneWidget);
    expect(find.text('2.40 mnt'), findsOneWidget);
    expect(find.text('9.5%'), findsOneWidget);
    expect(find.text('P95 < 50 ms'), findsOneWidget);
    expect(find.text('Febrian (Febrian Barbershop)'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await _settle(tester);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('sa_lab_export_csv_btn'))),
      alignment: 0.5,
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_lab_export_csv_btn')));
    await _settle(tester);
    expect(savedCsv, isNotNull);
    expect(savedCsv, contains("'=EVIL()"));

    await tester.drag(find.byType(ListView).last, const Offset(0, 400));
    await _settle(tester);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('sa_lab_filter_$_tenantId'))),
      alignment: 0.5,
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_lab_filter_$_tenantId')));
    await _settle(tester);
    expect(find.textContaining('PERLU KALIBRASI FUZZY'), findsOneWidget);
  });

  testWidgets('Broadcast sheet validates input and sends notification; Account & Logout work',
      (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());
    when(
      () => repo.sendBroadcast(
        scope: BroadcastScope.allPartners,
        title: 'Pemeliharaan',
        body: 'Sistem diperbarui pukul 23.00 WIB.',
      ),
    ).thenAnswer(
      (_) async => BroadcastResult(
        recipientsCount: 12,
        totalMatching: 12,
        truncated: false,
        targetScope: 'all_partners',
        sentAt: DateTime.utc(2026, 12, 20, 9),
      ),
    );

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);
    await tester.tap(find.byKey(const Key('sa_broadcast_btn')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('sa_broadcast_submit_btn')));
    await _settle(tester);
    expect(find.text('Judul wajib diisi minimal 3 karakter.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('sa_broadcast_title_field')), 'Pemeliharaan');
    await tester.enterText(
      find.byKey(const Key('sa_broadcast_body_field')),
      'Sistem diperbarui pukul 23.00 WIB.',
    );
    await tester.ensureVisible(find.byKey(const Key('sa_broadcast_submit_btn')));
    await tester.tap(find.byKey(const Key('sa_broadcast_submit_btn')));
    await _settle(tester);
    expect(find.text('Broadcast terkirim ke 12 akun.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sa_logout_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('partner_logout_confirm_btn')));
    await _settle(tester);
    verify(authRepo.signOut).called(1);

    await tester.tap(find.byKey(const Key('sa_account_btn')));
    await _settle(tester);
    expect(find.text('AKUN_PAGE'), findsOneWidget);
  });

  testWidgets('Zero overflow at 1.4x textScale on 390x844 across all 3 tabs', (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());

    await _pumpSuperAdmin(
      tester,
      repo: repo,
      authRepo: authRepo,
      logicalSize: const Size(390, 844),
      textScale: 1.4,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tenant'));
    await _settle(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Lab Skripsi'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Valid reject flow and copyThesisCsv 500-row clipboard guard work', (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());
    when(() => repo.createKycDocumentSignedUrl(any()))
        .thenAnswer((_) async => 'https://example.supabase.co/storage/v1/object/sign/doc');
    when(
      () => repo.rejectApplication(
        applicationId: _appId,
        reviewNote: 'Dokumen buram tidak terbaca',
      ),
    ).thenAnswer((_) async {});
    when(() => repo.fetchThesisExportRows(tenantId: any(named: 'tenantId'))).thenAnswer(
      (_) async => ThesisExportBundle(
        totalCount: 501,
        truncated: false,
        rows: List<ThesisExportRow>.generate(
          501,
          (i) => ThesisExportRow(
            reservationId: 'r-$i',
            tenantSlug: 'febrian-barbershop',
            tenantName: 'Febrian Barbershop',
            queueDate: '2026-12-20',
            ticketNumber: 'S-$i',
            customerName: 'Tamu-$i',
            barberName: 'Febrian',
            chairNumber: 1,
            serviceName: 'Cut Only',
            x1Complexity: 2.5,
            x2BarberSpeed: 27.5,
            zCrispMin: 26,
            estDurationMin: 26,
            actualDurationMin: 25,
            isSmartDispatch: true,
            bookingType: 'online',
          ),
        ),
      ),
    );

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);
    await tester.tap(find.byKey(const Key('sa_app_card_$_appId')));
    await _settle(tester);
    await tester.enterText(
      find.byKey(const Key('sa_review_note_field')),
      'Dokumen buram tidak terbaca',
    );
    await tester.ensureVisible(find.byKey(const Key('sa_reject_app_btn')));
    await tester.tap(find.byKey(const Key('sa_reject_app_btn')));
    await _settle(tester);
    verify(
      () => repo.rejectApplication(
        applicationId: _appId,
        reviewNote: 'Dokumen buram tidak terbaca',
      ),
    ).called(1);

    await tester.tap(find.text('Lab Skripsi'));
    await _settle(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await _settle(tester);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('sa_lab_copy_csv_btn'))),
      alignment: 0.5,
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_lab_copy_csv_btn')));
    await _settle(tester);
    expect(find.textContaining('Ukuran CSV terlalu besar'), findsOneWidget);
  });

  testWidgets('Auth-blocked error state offers Keluar button', (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();

    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger'))).thenAnswer(
      (_) => Stream<SuperAdminConsoleData>.error(
        const SuperAdminFailure(
          code: 'forbidden_super_admin_access',
          message: 'Halaman ini khusus Super Admin platform.',
          isAuthBlocked: true,
        ),
      ),
    );
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);
    expect(find.text('Konsol Super Admin Tidak Tersedia'), findsOneWidget);
    await tester.tap(find.text('Keluar'));
    await _settle(tester);
    verify(authRepo.signOut).called(1);
  });

  test('provider blocks non-superAdmin and emits refresh signal without stream teardown',
      () async {
    final authNonAdmin = _MockAuthRepository();
    when(authNonAdmin.authStateChanges)
        .thenAnswer((_) => Stream<AuthUser?>.value(_superAdminUser(role: UserRole.barberman)));

    final blockedContainer = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authNonAdmin),
        superAdminRepositoryProvider.overrideWithValue(const UnconfiguredSuperAdminRepository()),
      ],
    );
    addTearDown(blockedContainer.dispose);
    final blockedSub = blockedContainer.listen(superAdminConsoleProvider, (_, __) {});
    addTearDown(blockedSub.close);

    await expectLater(
      blockedContainer.read(superAdminConsoleProvider.future),
      throwsA(isA<SuperAdminFailure>().having((e) => e.isAuthBlocked, 'authBlocked', isTrue)),
    );

    final authAdmin = _MockAuthRepository();
    final repo = _MockSuperAdminRepository();
    var watchCount = 0;
    when(authAdmin.authStateChanges)
        .thenAnswer((_) => Stream<AuthUser?>.value(_superAdminUser()));
    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger'))).thenAnswer((_) {
      watchCount++;
      return Stream<SuperAdminConsoleData>.value(_sampleConsole());
    });
    when(() => repo.rejectApplication(applicationId: _appId, reviewNote: 'Kurang lengkap'))
        .thenAnswer((_) async {});

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authAdmin),
        superAdminRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(superAdminConsoleProvider, (_, __) {});
    addTearDown(sub.close);
    await container.read(superAdminConsoleProvider.future);
    expect(watchCount, 1);

    var refreshEvents = 0;
    final sigSub =
        container.read(superAdminRefreshSignalProvider).stream.listen((_) => refreshEvents++);
    addTearDown(sigSub.cancel);

    await container.read(superAdminActionProvider.notifier).rejectApplication(
          applicationId: _appId,
          reviewNote: 'Kurang lengkap',
        );
    await Future<void>.delayed(Duration.zero);
    expect(watchCount, 1);
    expect(refreshEvents, 1);
  });

  testWidgets('Tenant suspend dialog sends optional reason and maps cannot_suspend_non_staff',
      (tester) async {
    expect(
      SuperAdminFailure.fromError(
        const PostgrestException(message: 'cannot_suspend_non_staff', code: '42501'),
      ).code,
      'cannot_suspend_non_staff',
    );

    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();
    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());
    when(
      () => repo.setTenantActive(
        tenantId: _tenantId,
        isActive: false,
        reason: 'Audit dokumen ulang',
      ),
    ).thenAnswer((_) async {});

    await _pumpSuperAdmin(tester, repo: repo, authRepo: authRepo);
    await tester.tap(find.text('Tenant'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa_tenant_switch_$_tenantId')));
    await _settle(tester);
    await tester.enterText(
      find.byKey(const Key('sa_suspend_reason_field')),
      'Audit dokumen ulang',
    );
    await tester.tap(find.byKey(const Key('sa_confirm_tenant_toggle_btn')));
    await _settle(tester);
    verify(
      () => repo.setTenantActive(
        tenantId: _tenantId,
        isActive: false,
        reason: 'Audit dokumen ulang',
      ),
    ).called(1);
  });

  test('auth-blocked action failure invalidates authUserProvider (L6)', () async {
    final authRepo = _MockAuthRepository();
    final repo = _MockSuperAdminRepository();
    var authSubBuilds = 0;
    when(authRepo.authStateChanges).thenAnswer((_) {
      authSubBuilds++;
      return Stream<AuthUser?>.value(_superAdminUser());
    });
    when(
      () => repo.setTenantActive(
        tenantId: _tenantId,
        isActive: false,
        reason: any(named: 'reason'),
      ),
    ).thenThrow(const PostgrestException(message: 'forbidden_super_admin_access', code: '42501'));

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        superAdminRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final authSub = container.listen(authUserProvider, (_, __) {});
    addTearDown(authSub.close);
    await container.read(authUserProvider.future);
    expect(authSubBuilds, 1);

    final ok = await container.read(superAdminActionProvider.notifier).setTenantActive(
          tenantId: _tenantId,
          isActive: false,
        );
    expect(ok, isFalse);
    await container.read(authUserProvider.future);
    expect(authSubBuilds, 2);
  });

  testWidgets('Tenant suspend dialog stays overflow-free at 1.4x textScale with keyboard open (M5)',
      (tester) async {
    final repo = _MockSuperAdminRepository();
    final authRepo = _MockAuthRepository();
    when(() => repo.watchConsole(refreshTrigger: any(named: 'refreshTrigger')))
        .thenAnswer((_) => Stream<SuperAdminConsoleData>.value(_sampleConsole()));
    when(() => repo.fetchThesisLab(tenantId: any(named: 'tenantId')))
        .thenAnswer((_) async => _sampleLab());

    addTearDown(tester.view.resetViewInsets);
    await _pumpSuperAdmin(
      tester,
      repo: repo,
      authRepo: authRepo,
      logicalSize: const Size(390, 844),
      textScale: 1.4,
    );
    await tester.tap(find.text('Tenant'));
    await _settle(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.tap(find.byKey(const Key('sa_tenant_switch_$_tenantId')));
    await _settle(tester);
    expect(find.byKey(const Key('sa_suspend_reason_field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
