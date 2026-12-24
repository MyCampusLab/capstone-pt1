import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/data/partner_queue_repository.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/views/live_queue_screen.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/widgets/qr_checkin_scanner_sheet.dart';
import 'package:mocktail/mocktail.dart';

class _MockPartnerQueueRepository extends Mock implements PartnerQueueRepository {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _barber1 = '22222222-2222-4222-8222-222222220101';
const String _barber2 = '22222222-2222-4222-8222-222222220102';
const String _resInService = '44444444-4444-4444-8444-444444444401';
const String _resCheckedInBusyChair = '44444444-4444-4444-8444-444444444402';
const String _resCheckedInFreeChair = '44444444-4444-4444-8444-444444444403';
const String _resWaitingProof = '44444444-4444-4444-8444-444444444404';
const String _resCompletedUnpaidWalkIn = '44444444-4444-4444-8444-444444444405';
const String _payCompletedUnpaidWalkIn = '55555555-5555-4555-8555-555555555505';
const String _validQr = 'abcdef0123456789abcdef0123456789';

final DateTime _fixedNow = DateTime.utc(2026, 12, 20, 4);

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

LiveQueueBoard _sampleBoard({bool isRealtimeConnected = true}) => LiveQueueBoard(
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantIsOpen: true,
      tenantIsActive: true,
      queueDate: '2026-12-20',
      serverNow: _fixedNow,
      isRealtimeConnected: isRealtimeConnected,
      barbers: const [
        LiveQueueBarber(
          id: _barber1,
          name: 'Febrian',
          chairNumber: 1,
          isOnDuty: true,
          isReserveChair: false,
          speedVal: 27.5,
        ),
        LiveQueueBarber(
          id: _barber2,
          name: 'Ferdi',
          chairNumber: 2,
          isOnDuty: true,
          isReserveChair: false,
          speedVal: 22,
        ),
      ],
      items: [
        LiveQueueItem(
          id: _resInService,
          tenantId: _tenantId,
          ticketNumber: 'S-01',
          queueDate: '2026-12-20',
          bookingType: 'online',
          isSmartDispatch: true,
          status: 'in_service',
          customerName: 'Raka Pratama',
          barberId: _barber1,
          barberName: 'Febrian',
          chairNumber: 1,
          serviceId: 's1',
          serviceName: 'Cut Only',
          chargedPrice: 45000,
          estimatedDuration: 30,
          estimatedStartTime: _fixedNow.subtract(const Duration(minutes: 5)),
          actualStartTime: _fixedNow.subtract(const Duration(seconds: 65)),
          arrivedAt: _fixedNow.subtract(const Duration(minutes: 10)),
          paymentMethod: 'qris',
          paymentStatus: 'verified',
        ),
        LiveQueueItem(
          id: _resCheckedInBusyChair,
          tenantId: _tenantId,
          ticketNumber: 'W-01',
          queueDate: '2026-12-20',
          bookingType: 'walk_in',
          isSmartDispatch: false,
          status: 'checked_in',
          customerName: 'Walk-in #1111',
          barberId: _barber1,
          barberName: 'Febrian',
          chairNumber: 1,
          serviceId: 's1',
          serviceName: 'Cut Only',
          chargedPrice: 45000,
          estimatedDuration: 25,
          estimatedStartTime: _fixedNow.add(const Duration(minutes: 25)),
          arrivedAt: _fixedNow,
          paymentMethod: 'qris',
          paymentStatus: 'pending',
        ),
        LiveQueueItem(
          id: _resCheckedInFreeChair,
          tenantId: _tenantId,
          ticketNumber: 'S-02',
          queueDate: '2026-12-20',
          bookingType: 'online',
          isSmartDispatch: true,
          status: 'checked_in',
          customerName: 'Dimas Saputra',
          barberId: _barber2,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceId: 's1',
          serviceName: 'Full Service',
          chargedPrice: 45000,
          estimatedDuration: 35,
          estimatedStartTime: _fixedNow,
          paymentMethod: 'qris',
          paymentStatus: 'verified',
        ),
        LiveQueueItem(
          id: _resWaitingProof,
          tenantId: _tenantId,
          ticketNumber: 'S-03',
          queueDate: '2026-12-20',
          bookingType: 'online',
          isSmartDispatch: true,
          status: 'waiting',
          customerName: 'Budi Santoso',
          barberId: _barber2,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceId: 's1',
          serviceName: 'Cut Only',
          chargedPrice: 40000,
          estimatedDuration: 30,
          estimatedStartTime: _fixedNow.add(const Duration(minutes: 40)),
          paymentMethod: 'transfer_manual',
          paymentStatus: 'proof_submitted',
        ),
        LiveQueueItem(
          id: _resCompletedUnpaidWalkIn,
          tenantId: _tenantId,
          ticketNumber: 'W-02',
          queueDate: '2026-12-20',
          bookingType: 'walk_in',
          isSmartDispatch: true,
          status: 'completed',
          customerName: 'Walk-in Belum Lunas',
          barberId: _barber2,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceId: 's1',
          serviceName: 'Cut Only',
          chargedPrice: 40000,
          estimatedDuration: 25,
          estimatedStartTime: _fixedNow.subtract(const Duration(minutes: 45)),
          actualStartTime: _fixedNow.subtract(const Duration(minutes: 40)),
          actualEndTime: _fixedNow.subtract(const Duration(minutes: 15)),
          actualDurationSeconds: 1500,
          paymentId: _payCompletedUnpaidWalkIn,
          paymentMethod: 'qris',
          paymentStatus: 'pending',
          paymentAmount: 40011,
        ),
      ],
    );

Future<void> _pumpScreen(
  WidgetTester tester, {
  required PartnerQueueRepository repo,
  double textScale = 1.0,
  QrScannerWidgetBuilder? scannerBuilder,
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
          home: LiveQueueScreen(scannerBuilder: scannerBuilder),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  late _MockPartnerQueueRepository repo;

  setUp(() {
    repo = _MockPartnerQueueRepository();
    when(
      () => repo.watchLiveQueueBoard(
        tenantId: any(named: 'tenantId'),
        queueDate: any(named: 'queueDate'),
      ),
    ).thenAnswer((_) => Stream.value(_sampleBoard()));
    when(
      () => repo.transitionQueueStatus(
        reservationId: any(named: 'reservationId'),
        newStatus: any(named: 'newStatus'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
  });

  testWidgets('filters by status and chair chips and locks busy chair Start button', (tester) async {
    await _pumpScreen(tester, repo: repo);

    expect(find.text('LIVE'), findsOneWidget);
    expect(find.byKey(const Key('lq_card_$_resInService')), findsOneWidget);
    expect(find.byKey(const Key('lq_card_$_resCheckedInBusyChair')), findsOneWidget);
    expect(find.byKey(const Key('lq_card_$_resWaitingProof')), findsNothing);

    final busyStartBtn = tester.widget<ElevatedButton>(
      find.byKey(const Key('lq_start_btn_$_resCheckedInBusyChair')),
    );
    expect(busyStartBtn.onPressed, isNull);

    final freeChairChip = find.byKey(const Key('lq_chair_chip_$_barber2'));
    await tester.ensureVisible(freeChairChip);
    await tester.pump();
    await tester.tap(freeChairChip);
    await tester.pump();
    expect(find.byKey(const Key('lq_card_$_resCheckedInFreeChair')), findsOneWidget);
    expect(find.byKey(const Key('lq_card_$_resInService')), findsNothing);

    await tester.tap(find.byKey(const Key('lq_status_chip_waiting')));
    await tester.pump();
    expect(find.byKey(const Key('lq_card_$_resWaitingProof')), findsOneWidget);
    expect(find.byKey(const Key('lq_cancel_btn_$_resWaitingProof')), findsNothing);
    expect(find.text('Tinjau Bukti'), findsOneWidget);
  });

  testWidgets('early finish (< 2 min) prompts confirmation before calling RPC', (tester) async {
    await _pumpScreen(tester, repo: repo);

    await tester.tap(find.byKey(const Key('lq_finish_btn_$_resInService')));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Selesaikan Lebih Cepat?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_early_finish_btn')));
    await tester.pump(const Duration(milliseconds: 250));

    verify(
      () => repo.transitionQueueStatus(
        reservationId: _resInService,
        newStatus: 'completed',
      ),
    ).called(1);
  });

  testWidgets('cancel dialog requires reason and supports quick preset chip', (tester) async {
    await _pumpScreen(tester, repo: repo);

    final cancelBtn = find.byKey(const Key('lq_cancel_btn_$_resCheckedInBusyChair'));
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pump();
    await tester.ensureVisible(cancelBtn);
    await tester.pump();
    await tester.tap(cancelBtn);
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byKey(const Key('confirm_cancel_queue_btn')));
    await tester.pump();
    expect(find.text('Isi alasan pembatalan minimal 3 karakter.'), findsOneWidget);

    await tester.tap(find.text('Tamu tidak datang (No-show)'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm_cancel_queue_btn')));
    await tester.pump(const Duration(milliseconds: 250));

    verify(
      () => repo.transitionQueueStatus(
        reservationId: _resCheckedInBusyChair,
        newStatus: 'cancelled',
        note: 'Tamu tidak datang (No-show)',
      ),
    ).called(1);
  });

  testWidgets('QR scanner sheet rejects EMVCo QRIS and accepts valid check-in token', (tester) async {
    when(() => repo.recordPhysicalCheckIn(qrToken: _validQr)).thenAnswer(
      (_) async => PhysicalCheckInResult(
        reservationId: _resCheckedInFreeChair,
        tenantId: _tenantId,
        ticketNumber: 'S-02',
        customerName: 'Dimas Saputra',
        barberName: 'Ferdi',
        chairNumber: 2,
        serviceName: 'Full Service',
        status: 'checked_in',
        arrivedAt: _fixedNow,
        alreadyCheckedIn: false,
      ),
    );

    await _pumpScreen(
      tester,
      repo: repo,
      scannerBuilder: (_, onDetect) => Center(
        child: Wrap(
          spacing: 8,
          children: [
            ElevatedButton(
              key: const Key('fake_scan_qris'),
              onPressed: () => onDetect('00020101021226580014ID.CO.QRIS.WWW'),
              child: const Text('Scan QRIS'),
            ),
            ElevatedButton(
              key: const Key('fake_scan_valid'),
              onPressed: () => onDetect(_validQr),
              child: const Text('Scan Valid'),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('lq_scan_qr_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final scanQrisBtn = find.byKey(const Key('fake_scan_qris'));
    await tester.ensureVisible(scanQrisBtn);
    await tester.pump();
    await tester.tap(scanQrisBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('qr_checkin_error_banner')), findsOneWidget);
    expect(
      find.text('Ini kode QRIS pembayaran, bukan QR Check-In H-10 pelanggan.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('qr_manual_token_field')), _validQr);
    await tester.tap(find.byKey(const Key('qr_manual_submit_btn')));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const Key('qr_checkin_success_banner')), findsOneWidget);
    expect(find.textContaining('Check-In Berhasil!'), findsOneWidget);
    verify(() => repo.recordPhysicalCheckIn(qrToken: _validQr)).called(1);

    await tester.tap(find.byKey(const Key('qr_done_btn')));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('unpaid completed walk-in opens POS sheet and paid online uses Ajukan Batal',
      (tester) async {
    when(
      () => repo.completeAndSettlePos(
        reservationId: _resCompletedUnpaidWalkIn,
        paymentMethod: 'qris',
        note: any(named: 'note'),
      ),
    ).thenAnswer(
      (_) async => const PosCheckoutResult(
        reservationId: _resCompletedUnpaidWalkIn,
        ticketNumber: 'W-02',
        status: 'completed',
        paymentId: _payCompletedUnpaidWalkIn,
        paymentMethod: 'qris',
        paymentStatus: 'verified',
        amount: 40011,
      ),
    );

    await _pumpScreen(tester, repo: repo);

    // Paid online checked_in item uses Ajukan Batal (cancellation_requested).
    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pump();
    expect(find.text('Ajukan Batal'), findsOneWidget);
    await tester.tap(find.byKey(const Key('lq_cancel_btn_$_resCheckedInFreeChair')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Permintaan tamu batal'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm_cancel_queue_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    verify(
      () => repo.transitionQueueStatus(
        reservationId: _resCheckedInFreeChair,
        newStatus: 'cancellation_requested',
        note: 'Permintaan tamu batal',
      ),
    ).called(1);

    // Switch to Selesai tab and verify unpaid completed walk-in opens POS checkout sheet.
    final completedChip = find.byKey(const Key('lq_status_chip_completed'));
    await tester.ensureVisible(completedChip);
    await tester.pump();
    await tester.tap(completedChip);
    await tester.pump();
    final markPaidBtn = find.byKey(const Key('lq_mark_paid_btn_$_resCompletedUnpaidWalkIn'));
    expect(markPaidBtn, findsOneWidget);
    await tester.tap(markPaidBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('pos_checkout_method_qris')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pos_checkout_confirm_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    verify(
      () => repo.completeAndSettlePos(
        reservationId: _resCompletedUnpaidWalkIn,
        paymentMethod: 'qris',
        note: any(named: 'note'),
      ),
    ).called(1);
  });

  testWidgets('in_service pay-at-shop exposes Selesai & Bayar POS and chair break sheet works',
      (tester) async {
    final soloBoard = LiveQueueBoard(
      tenantId: _tenantId,
      tenantName: 'RR Barber Studio',
      tenantIsOpen: true,
      tenantIsActive: true,
      queueDate: '2026-12-20',
      serverNow: _fixedNow,
      isRealtimeConnected: true,
      barbers: const [
        LiveQueueBarber(
          id: _barber1,
          name: 'Riyanto',
          chairNumber: 1,
          isOnDuty: true,
          isReserveChair: false,
          speedVal: 24,
        ),
        LiveQueueBarber(
          id: _barber2,
          name: 'Dinar',
          chairNumber: 2,
          isOnDuty: false,
          breakReason: 'shalat',
          isReserveChair: false,
          speedVal: 25,
        ),
      ],
      items: [
        LiveQueueItem(
          id: _resInService,
          tenantId: _tenantId,
          ticketNumber: 'S-11',
          queueDate: '2026-12-20',
          bookingType: 'online',
          isSmartDispatch: true,
          status: 'in_service',
          customerName: 'Fajar Nugroho',
          barberId: _barber1,
          barberName: 'Riyanto',
          chairNumber: 1,
          serviceId: 's1',
          serviceName: 'Cut Only',
          chargedPrice: 35000,
          estimatedDuration: 25,
          estimatedStartTime: _fixedNow.subtract(const Duration(minutes: 20)),
          actualStartTime: _fixedNow.subtract(const Duration(minutes: 15)),
          paymentId: _payCompletedUnpaidWalkIn,
          paymentMethod: 'cash',
          paymentStatus: 'pending',
          paymentAmount: 35000,
        ),
      ],
    );

    when(
      () => repo.watchLiveQueueBoard(
        tenantId: any(named: 'tenantId'),
        queueDate: any(named: 'queueDate'),
      ),
    ).thenAnswer((_) => Stream.value(soloBoard));
    when(
      () => repo.completeAndSettlePos(
        reservationId: _resInService,
        paymentMethod: 'cash',
        note: any(named: 'note'),
      ),
    ).thenAnswer(
      (_) async => const PosCheckoutResult(
        reservationId: _resInService,
        ticketNumber: 'S-11',
        status: 'completed',
        paymentId: _payCompletedUnpaidWalkIn,
        paymentMethod: 'cash',
        paymentStatus: 'verified',
        amount: 35000,
        actualDuration: 15,
      ),
    );
    when(
      () => repo.setBarberBreakStatus(
        barberId: _barber2,
        isOnDuty: true,
      ),
    ).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo);

    expect(find.byKey(const Key('lq_finish_and_pay_btn_$_resInService')), findsOneWidget);
    expect(find.textContaining('Jeda: Shalat'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lq_finish_and_pay_btn_$_resInService')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('pos_checkout_confirm_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    verify(
      () => repo.completeAndSettlePos(
        reservationId: _resInService,
        paymentMethod: 'cash',
        note: any(named: 'note'),
      ),
    ).called(1);

    await tester.tap(find.byKey(const Key('lq_chair_break_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final readyChip = find.byKey(const Key('lq_break_chip_${_barber2}_ready'));
    await tester.ensureVisible(readyChip);
    await tester.tap(readyChip);
    await tester.pump(const Duration(milliseconds: 300));
    verify(
      () => repo.setBarberBreakStatus(
        barberId: _barber2,
        isOnDuty: true,
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders TERJEDA state without overflow at 1.4x textScale', (tester) async {
    when(
      () => repo.watchLiveQueueBoard(
        tenantId: any(named: 'tenantId'),
        queueDate: any(named: 'queueDate'),
      ),
    ).thenAnswer((_) => Stream.value(_sampleBoard(isRealtimeConnected: false)));
    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(find.text('TERJEDA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
