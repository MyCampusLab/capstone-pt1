import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner_barberman/data/barberman_console_repository.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/providers/barberman_console_providers.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/views/barberman_chair_console_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockBarbermanConsoleRepository extends Mock implements BarbermanConsoleRepository {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _resActiveId = '22222222-2222-4222-8222-222222222201';
const String _resNextId = '22222222-2222-4222-8222-222222222202';
const String _resHoldId = '22222222-2222-4222-8222-222222222203';
const String _resWaitingId = '22222222-2222-4222-8222-222222222204';

AuthUser _barberUser({bool isSuspended = false, UserRole role = UserRole.barberman}) => AuthUser(
      id: 'user-barberman',
      email: 'raka@febrian.test',
      fullName: 'Raka Pratama',
      role: role,
      tenantId: _tenantId,
      isSuspended: isSuspended,
    );

BarbermanQueueItem _sampleItem({
  required String id,
  required String ticketNumber,
  required String status,
  String bookingType = 'online',
  String customerName = 'Budi Santoso',
  String? notes,
  int estimatedDuration = 20,
  double fuzzyCrispDuration = 20,
  DateTime? actualStartTime,
  DateTime? lastCalledAt,
  int callCount = 0,
}) =>
    BarbermanQueueItem(
      id: id,
      ticketNumber: ticketNumber,
      queueDate: '2026-12-20',
      bookingType: bookingType,
      isSmartDispatch: true,
      status: status,
      customerName: customerName,
      notes: notes,
      serviceId: 'svc-1',
      serviceName: 'Cut Only',
      additionalServiceNames: const ['Hair Wash'],
      estimatedDuration: estimatedDuration,
      fuzzyCrispDuration: fuzzyCrispDuration,
      estimatedStartTime: DateTime.utc(2026, 12, 20, 4, 30),
      actualStartTime: actualStartTime,
      lastCalledAt: lastCalledAt,
      callCount: callCount,
    );

BarbermanChairConsole _sampleConsole({
  required DateTime serverNow,
  bool isOnDuty = true,
  String? breakReason,
  bool isActive = true,
  bool tenantIsOpen = true,
  bool tenantIsActive = true,
  bool isRealtimeConnected = true,
  BarbermanQueueItem? activeReservation,
  List<BarbermanQueueItem> upcomingQueue = const [],
  int completedToday = 5,
  int actionableQueueCount = 0,
  int waitingCheckInCount = 0,
  double? avgActualDurationMin = 24.0,
}) =>
    BarbermanChairConsole(
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantIsOpen: tenantIsOpen,
      tenantIsActive: tenantIsActive,
      todayWib: '2026-12-20',
      serverNow: serverNow,
      isRealtimeConnected: isRealtimeConnected,
      barber: BarbermanChairProfile(
        id: 'barber-1',
        name: 'Raka Pratama',
        chairNumber: 1,
        isOnDuty: isOnDuty,
        breakReason: breakReason,
        isActive: isActive,
        isReserveChair: false,
        speedVal: 27.5,
      ),
      summary: BarbermanChairSummary(
        completedToday: completedToday,
        actionableQueueCount: actionableQueueCount,
        waitingCheckInCount: waitingCheckInCount,
        avgActualDurationMin: avgActualDurationMin,
      ),
      activeReservation: activeReservation,
      upcomingQueue: upcomingQueue,
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _scrollToKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  for (var i = 0; i < 8 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pump(const Duration(milliseconds: 100));
  }
  for (var i = 0; i < 8 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, 320));
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (finder.evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpConsole(
  WidgetTester tester, {
  required _MockBarbermanConsoleRepository repo,
  required _MockAuthRepository authRepo,
  required DateTime Function() clockNow,
  AuthUser? user,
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
      .thenAnswer((_) => Stream<AuthUser?>.value(user ?? _barberUser()));
  when(authRepo.signOut).thenAnswer((_) async {});

  final router = GoRouter(
    initialLocation: AppRoutes.partnerBarberman,
    routes: [
      GoRoute(
        path: AppRoutes.partnerBarberman,
        builder: (_, __) => const BarbermanChairConsoleScreen(),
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
      barbermanConsoleRepositoryProvider.overrideWithValue(repo),
      clockNowProvider.overrideWithValue(clockNow),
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
  testWidgets('Hero in_service ticks stopwatch, switches progress bands, and locks shift',
      (tester) async {
    var now = DateTime.utc(2026, 12, 20, 5, 0, 45);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          activeReservation: _sampleItem(
            id: _resActiveId,
            ticketNumber: 'S-01',
            status: 'in_service',
            notes: 'Low fade rapi',
            actualStartTime: DateTime.utc(2026, 12, 20, 5),
          ),
          actionableQueueCount: 1,
          waitingCheckInCount: 2,
        ),
      ),
    );
    when(
      () => repo.transitionChairQueueStatus(
        reservationId: _resActiveId,
        newStatus: 'completed',
      ),
    ).thenAnswer((_) async {});

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);

    expect(find.text('KURSI #01'), findsOneWidget);
    expect(find.text('#S-01'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('SHIFT AKTIF — SIAP MENCUKUR'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('24 mnt'), findsOneWidget);
    expect(find.text('+2 blm check-in'), findsOneWidget);
    expect(find.text('00:45'), findsOneWidget);

    final shiftSwitch = tester.widget<SwitchListTile>(find.byKey(const Key('bc_shift_switch')));
    expect(shiftSwitch.onChanged, isNull);
    expect(find.textContaining('Shift terkunci'), findsOneWidget);

    final greenBar =
        tester.widget<LinearProgressIndicator>(find.byKey(const Key('bc_progress_bar')));
    expect((greenBar.valueColor! as AlwaysStoppedAnimation<Color>).value, AppColors.success);

    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:47'), findsOneWidget);

    await _scrollToKey(tester, const Key('bc_finish_cut_btn'));
    await tester.tap(find.byKey(const Key('bc_finish_cut_btn')));
    await _settle(tester);
    expect(find.text('Selesaikan Lebih Cepat?'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(
      () => repo.transitionChairQueueStatus(
        reservationId: _resActiveId,
        newStatus: 'completed',
      ),
    );

    await tester.tap(find.byKey(const Key('bc_finish_cut_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('bc_confirm_early_finish_btn')));
    await _settle(tester);

    verify(
      () => repo.transitionChairQueueStatus(
        reservationId: _resActiveId,
        newStatus: 'completed',
      ),
    ).called(1);
    expect(find.text('Layanan S-01 ditandai selesai.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Overrun progress bar shows warning (>100%) and danger (>120%) and skips <2m modal',
      (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 25);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          activeReservation: _sampleItem(
            id: _resActiveId,
            ticketNumber: 'S-01',
            status: 'in_service',
            actualStartTime: DateTime.utc(2026, 12, 20, 5),
          ),
        ),
      ),
    );
    when(
      () => repo.transitionChairQueueStatus(
        reservationId: _resActiveId,
        newStatus: 'completed',
      ),
    ).thenAnswer((_) async {});

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    final redBar = tester.widget<LinearProgressIndicator>(find.byKey(const Key('bc_progress_bar')));
    expect((redBar.valueColor! as AlwaysStoppedAnimation<Color>).value, AppColors.danger);
    expect(find.text('Melewati 120% target durasi'), findsOneWidget);

    await _scrollToKey(tester, const Key('bc_finish_cut_btn'));
    await tester.tap(find.byKey(const Key('bc_finish_cut_btn')));
    await _settle(tester);
    expect(find.text('Selesaikan Lebih Cepat?'), findsNothing);
    verify(
      () => repo.transitionChairQueueStatus(
        reservationId: _resActiveId,
        newStatus: 'completed',
      ),
    ).called(1);
  });

  testWidgets('Warning progress band applies between 100% and 120%', (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 22);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          activeReservation: _sampleItem(
            id: _resActiveId,
            ticketNumber: 'S-01',
            status: 'in_service',
            actualStartTime: DateTime.utc(2026, 12, 20, 5),
          ),
        ),
      ),
    );

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    final bar = tester.widget<LinearProgressIndicator>(find.byKey(const Key('bc_progress_bar')));
    expect((bar.valueColor! as AlwaysStoppedAnimation<Color>).value, AppColors.warning);
    expect(find.text('Mendekati / lewat target durasi'), findsOneWidget);
  });

  testWidgets('Ready hero, off-duty guard, call cooldown tick, hold cancel/confirm, and restore',
      (tester) async {
    var now = DateTime.utc(2026, 12, 20, 4, 20);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();
    final streamCtrl = StreamController<BarbermanChairConsole>.broadcast();
    addTearDown(streamCtrl.close);

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer((_) => streamCtrl.stream);
    when(() => repo.toggleDutyStatus(isOnDuty: false)).thenAnswer((_) async => false);
    when(() => repo.callCustomer(reservationId: _resNextId)).thenAnswer(
      (_) async => BarbermanCallResult(
        reservationId: _resNextId,
        ticketNumber: 'S-02',
        customerNotified: true,
        calledAt: now,
        callCount: 1,
        cooldownSeconds: 60,
      ),
    );
    when(
      () => repo.transitionChairQueueStatus(
        reservationId: _resNextId,
        newStatus: 'on_hold',
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.transitionChairQueueStatus(
        reservationId: _resHoldId,
        newStatus: 'checked_in',
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    streamCtrl.add(
      _sampleConsole(
        serverNow: now,
        actionableQueueCount: 2,
        waitingCheckInCount: 1,
        upcomingQueue: [
          _sampleItem(
            id: _resNextId,
            ticketNumber: 'S-02',
            status: 'checked_in',
            notes: 'Trim atas tipis',
          ),
          _sampleItem(
            id: _resHoldId,
            ticketNumber: 'S-03',
            status: 'on_hold',
            bookingType: 'walk_in',
            customerName: 'Walk-in #8899',
            callCount: 5,
          ),
          _sampleItem(
            id: _resWaitingId,
            ticketNumber: 'S-04',
            status: 'waiting',
            customerName: 'Belum Datang',
          ),
        ],
      ),
    );
    await _settle(tester);

    expect(find.text('TAMU BERIKUTNYA SIAP'), findsOneWidget);
    await _scrollToKey(tester, const Key('bc_hero_call_btn'));
    await tester.tap(find.byKey(const Key('bc_hero_call_btn')));
    await _settle(tester);
    verify(() => repo.callCustomer(reservationId: _resNextId)).called(1);
    expect(find.text('Tunggu 60d'), findsOneWidget);

    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Tunggu 58d'), findsOneWidget);

    await _scrollToKey(tester, const Key('bc_shift_switch'));
    await tester.tap(find.byKey(const Key('bc_shift_switch')));
    await _settle(tester);
    verify(() => repo.toggleDutyStatus(isOnDuty: false)).called(1);

    // Emit off-duty update and verify both MULAI POTONG and Panggil Ulang lock (M5).
    streamCtrl.add(
      _sampleConsole(
        serverNow: now,
        isOnDuty: false,
        actionableQueueCount: 2,
        waitingCheckInCount: 1,
        upcomingQueue: [
          _sampleItem(
            id: _resNextId,
            ticketNumber: 'S-02',
            status: 'checked_in',
            notes: 'Trim atas tipis',
          ),
          _sampleItem(
            id: _resHoldId,
            ticketNumber: 'S-03',
            status: 'on_hold',
            bookingType: 'walk_in',
            customerName: 'Walk-in #8899',
            callCount: 5,
          ),
          _sampleItem(
            id: _resWaitingId,
            ticketNumber: 'S-04',
            status: 'waiting',
            customerName: 'Belum Datang',
          ),
        ],
      ),
    );
    await _settle(tester);
    expect(
      find.text('Aktifkan shift Anda terlebih dahulu untuk memulai layanan atau memanggil tamu.'),
      findsOneWidget,
    );
    expect(
      tester.widget<ElevatedButton>(find.byKey(const Key('bc_start_cut_btn'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(find.byKey(const Key('bc_hero_call_btn'))).onPressed,
      isNull,
    );

    await _scrollToKey(tester, const Key('bc_hero_hold_btn'));
    await tester.tap(find.byKey(const Key('bc_hero_hold_btn')));
    await _settle(tester);
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(
      () => repo.transitionChairQueueStatus(
        reservationId: _resNextId,
        newStatus: 'on_hold',
        note: any(named: 'note'),
      ),
    );

    await tester.tap(find.byKey(const Key('bc_hero_hold_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('bc_confirm_hold_btn')));
    await _settle(tester);
    verify(
      () => repo.transitionChairQueueStatus(
        reservationId: _resNextId,
        newStatus: 'on_hold',
        note: any(named: 'note'),
      ),
    ).called(1);

    await _scrollToKey(tester, const Key('bc_restore_btn_$_resHoldId'));
    expect(find.text('Batas 5x'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bc_restore_btn_$_resHoldId')));
    await _settle(tester);
    verify(
      () => repo.transitionChairQueueStatus(
        reservationId: _resHoldId,
        newStatus: 'checked_in',
        note: any(named: 'note'),
      ),
    ).called(1);

    await _scrollToKey(tester, const Key('bc_waiting_item_$_resWaitingId'));
    expect(find.text('Menunggu Check-In Kasir (1)'), findsOneWidget);
    expect(find.text('Belum Datang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inactive banners render when tenant or barber is deactivated', (tester) async {
    final now = DateTime.utc(2026, 12, 20, 4);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();
    final streamCtrl = StreamController<BarbermanChairConsole>.broadcast();
    addTearDown(streamCtrl.close);

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer((_) => streamCtrl.stream);

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    streamCtrl.add(_sampleConsole(serverNow: now, tenantIsActive: false));
    await _settle(tester);
    expect(find.byKey(const Key('bc_tenant_inactive_banner')), findsOneWidget);

    streamCtrl.add(_sampleConsole(serverNow: now, isActive: false));
    await _settle(tester);
    expect(find.byKey(const Key('bc_barber_inactive_banner')), findsOneWidget);
  });

  testWidgets('Empty chair state, banners, Account push, and deferred Sign Out feedback',
      (tester) async {
    final now = DateTime.utc(2026, 12, 20, 4);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();
    final toggleCompleter = Completer<bool>();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          tenantIsOpen: false,
          isRealtimeConnected: false,
          completedToday: 0,
          avgActualDurationMin: null,
        ),
      ),
    );
    when(() => repo.toggleDutyStatus(isOnDuty: false)).thenAnswer((_) => toggleCompleter.future);

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    expect(find.text('TERJEDA'), findsOneWidget);
    expect(find.text('-- mnt'), findsOneWidget);
    expect(find.byKey(const Key('bc_tenant_closed_banner')), findsOneWidget);
    expect(find.text('Kursi Kosong — Menunggu Antrean'), findsOneWidget);

    // M7: Trigger shift toggle, open Logout modal mid-flight, finish RPC, cancel modal -> SnackBar flushes.
    await tester.tap(find.byKey(const Key('bc_shift_switch')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('bc_logout_btn')));
    await _settle(tester);
    expect(find.text('Keluar dari Portal Mitra?'), findsOneWidget);

    toggleCompleter.complete(false);
    await tester.pump();
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    expect(find.text('Shift dijeda — sedang off / istirahat.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bc_account_btn')));
    await _settle(tester);
    expect(find.text('AKUN_PAGE'), findsOneWidget);
  });

  testWidgets('Error state offers Keluar for barber_chair_not_linked', (tester) async {
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.error(
        const BarbermanConsoleFailure(
          code: 'barber_chair_not_linked',
          message: 'Akun Anda belum ditautkan ke kursi kapster oleh Pemilik Toko.',
          needsSignOutOption: true,
        ),
      ),
    );

    await _pumpConsole(
      tester,
      repo: repo,
      authRepo: authRepo,
      clockNow: () => DateTime.utc(2026, 12, 20, 4),
    );

    expect(find.text('Konsol Kursi Tidak Tersedia'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    await tester.tap(find.text('Keluar'));
    await _settle(tester);
    verify(authRepo.signOut).called(1);
  });

  testWidgets('Zero overflow at 1.4x textScale on 390x844 (ready hero + on_hold Mulai Potong)',
      (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 10);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          actionableQueueCount: 2,
          waitingCheckInCount: 1,
          upcomingQueue: [
            _sampleItem(
              id: _resNextId,
              ticketNumber: 'S-02',
              status: 'checked_in',
              customerName: 'Agus Setiawan Putra',
              notes: 'Low taper bersih dengan trim tipis atas',
            ),
            _sampleItem(
              id: _resHoldId,
              ticketNumber: 'S-03',
              status: 'on_hold',
              customerName: 'Rendi Kurniawan',
            ),
            _sampleItem(
              id: _resWaitingId,
              ticketNumber: 'S-04',
              status: 'waiting',
              customerName: 'Dimas Arya Pratama',
            ),
          ],
        ),
      ),
    );

    await _pumpConsole(
      tester,
      repo: repo,
      authRepo: authRepo,
      clockNow: () => now,
      logicalSize: const Size(390, 844),
      textScale: 1.4,
    );

    await _scrollToKey(tester, const Key('bc_start_hold_btn_$_resHoldId'));
    expect(find.byKey(const Key('bc_start_hold_btn_$_resHoldId')), findsOneWidget);
    await _scrollToKey(tester, const Key('bc_waiting_item_$_resWaitingId'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Zero overflow at 1.4x textScale on 390x844 (in_service + queue)', (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 10);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          activeReservation: _sampleItem(
            id: _resActiveId,
            ticketNumber: 'S-01',
            status: 'in_service',
            customerName: 'Muhammad Fathurrahman',
            notes: 'Side part rapi dengan gradasi tipis bagian belakang',
            actualStartTime: DateTime.utc(2026, 12, 20, 5),
          ),
          actionableQueueCount: 2,
          waitingCheckInCount: 1,
          upcomingQueue: [
            _sampleItem(
              id: _resNextId,
              ticketNumber: 'S-02',
              status: 'checked_in',
              customerName: 'Agus Setiawan Putra',
            ),
            _sampleItem(
              id: _resHoldId,
              ticketNumber: 'S-03',
              status: 'on_hold',
              customerName: 'Rendi Kurniawan',
            ),
            _sampleItem(
              id: _resWaitingId,
              ticketNumber: 'S-04',
              status: 'waiting',
              customerName: 'Dimas Arya Pratama',
            ),
          ],
        ),
      ),
    );

    await _pumpConsole(
      tester,
      repo: repo,
      authRepo: authRepo,
      clockNow: () => now,
      logicalSize: const Size(390, 844),
      textScale: 1.4,
    );

    await _scrollToKey(tester, const Key('bc_waiting_item_$_resWaitingId'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick break chips pause with reason and paused card exposes Lanjut Cukur',
      (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 10);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();
    final streamCtrl = StreamController<BarbermanChairConsole>();
    addTearDown(streamCtrl.close);

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer((_) => streamCtrl.stream);
    when(
      () => repo.setBreakStatus(
        barberId: 'barber-1',
        isOnDuty: false,
        breakReason: 'shalat',
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.setBreakStatus(
        barberId: 'barber-1',
        isOnDuty: true,
      ),
    ).thenAnswer((_) async {});

    await _pumpConsole(tester, repo: repo, authRepo: authRepo, clockNow: () => now);
    streamCtrl.add(_sampleConsole(serverNow: now));
    await _settle(tester);

    await _scrollToKey(tester, const Key('bc_break_shalat'));
    await tester.tap(find.byKey(const Key('bc_break_shalat')));
    await _settle(tester);
    verify(
      () => repo.setBreakStatus(
        barberId: 'barber-1',
        isOnDuty: false,
        breakReason: 'shalat',
      ),
    ).called(1);

    streamCtrl.add(_sampleConsole(serverNow: now, isOnDuty: false, breakReason: 'shalat'));
    await _settle(tester);
    expect(find.text('Sedang Jeda: Shalat'), findsOneWidget);
    expect(find.textContaining('tidak mengurangi penilaian kecepatanmu'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bc_resume_shift_btn')));
    await _settle(tester);
    verify(
      () => repo.setBreakStatus(
        barberId: 'barber-1',
        isOnDuty: true,
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  group('barberman providers unit tests', () {
    test('blocks non-barberman and suspended users cleanly', () async {
      final authRepo = _MockAuthRepository();
      when(authRepo.authStateChanges)
          .thenAnswer((_) => Stream<AuthUser?>.value(_barberUser(role: UserRole.cashier)));

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          barbermanConsoleRepositoryProvider.overrideWithValue(
            const UnconfiguredBarbermanConsoleRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(barbermanChairConsoleProvider, (_, __) {});
      addTearDown(sub.close);

      await expectLater(
        container.read(barbermanChairConsoleProvider.future),
        throwsA(isA<BarbermanConsoleFailure>().having((e) => e.isAuthBlocked, 'authBlocked', isTrue)),
      );

      final suspendedAuth = _MockAuthRepository();
      when(suspendedAuth.authStateChanges)
          .thenAnswer((_) => Stream<AuthUser?>.value(_barberUser(isSuspended: true)));

      final suspendedContainer = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(suspendedAuth),
          barbermanConsoleRepositoryProvider.overrideWithValue(
            const UnconfiguredBarbermanConsoleRepository(),
          ),
        ],
      );
      addTearDown(suspendedContainer.dispose);

      final suspendedSub = suspendedContainer.listen(barbermanChairConsoleProvider, (_, __) {});
      addTearDown(suspendedSub.close);

      await expectLater(
        suspendedContainer.read(barbermanChairConsoleProvider.future),
        throwsA(
          isA<BarbermanConsoleFailure>()
              .having((e) => e.code, 'code', 'account_suspended')
              .having((e) => e.isAuthBlocked, 'authBlocked', isTrue),
        ),
      );
    });

    test('action controller fires refresh signal instead of invalidating stream on success',
        () async {
      final repo = _MockBarbermanConsoleRepository();
      final authRepo = _MockAuthRepository();
      var watchCount = 0;

      when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(_barberUser()));
      when(
        () => repo.watchChairConsole(
          tenantId: _tenantId,
          refreshTrigger: any(named: 'refreshTrigger'),
        ),
      ).thenAnswer((_) {
        watchCount++;
        return Stream<BarbermanChairConsole>.value(
          _sampleConsole(serverNow: DateTime.utc(2026, 12, 20, 5)),
        );
      });
      final completer = Completer<bool>();
      when(() => repo.toggleDutyStatus(isOnDuty: false)).thenAnswer((_) => completer.future);

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          barbermanConsoleRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(barbermanChairConsoleProvider, (_, __) {});
      addTearDown(sub.close);
      await container.read(barbermanChairConsoleProvider.future);
      expect(watchCount, 1);

      var refreshEvents = 0;
      final signalSub =
          container.read(barbermanConsoleRefreshSignalProvider).stream.listen((_) => refreshEvents++);
      addTearDown(signalSub.cancel);

      final firstCall = container.read(barbermanConsoleActionProvider.notifier).toggleDuty(isOnDuty: false);
      expect(container.read(barbermanConsoleActionProvider).isAnyBusy, isTrue);
      // Concurrent mutation is ignored while busy.
      final ignored = await container
          .read(barbermanConsoleActionProvider.notifier)
          .callCustomer(reservationId: _resNextId);
      expect(ignored, isNull);

      completer.complete(false);
      await firstCall;
      await Future<void>.delayed(Duration.zero);

      expect(watchCount, 1);
      expect(refreshEvents, 1);
      expect(container.read(barbermanConsoleActionProvider).isAnyBusy, isFalse);
    });
  });

  testWidgets('uses carbon-steel theme and fits 320dp at 1.4x without overflow', (tester) async {
    final now = DateTime.utc(2026, 12, 20, 5, 10);
    final repo = _MockBarbermanConsoleRepository();
    final authRepo = _MockAuthRepository();

    when(
      () => repo.watchChairConsole(
        tenantId: _tenantId,
        refreshTrigger: any(named: 'refreshTrigger'),
      ),
    ).thenAnswer(
      (_) => Stream<BarbermanChairConsole>.value(
        _sampleConsole(
          serverNow: now,
          activeReservation: _sampleItem(
            id: _resActiveId,
            ticketNumber: 'S-01',
            status: 'in_service',
            customerName: 'Muhammad Fathurrahman',
            actualStartTime: DateTime.utc(2026, 12, 20, 5),
          ),
          actionableQueueCount: 1,
          waitingCheckInCount: 2,
        ),
      ),
    );
    when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(_barberUser()));
    when(authRepo.signOut).thenAnswer((_) async {});

    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          barbermanConsoleRepositoryProvider.overrideWithValue(repo),
          clockNowProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(isPartner: true),
          home: const BarbermanChairConsoleScreen(),
        ),
      ),
    );
    await _settle(tester);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, AppColors.partnerBackground);
    expect(find.byKey(const Key('bc_kpi_completed')), findsOneWidget);
    expect(find.byKey(const Key('bc_kpi_queue')), findsOneWidget);
    expect(find.byKey(const Key('bc_kpi_avg_duration')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
