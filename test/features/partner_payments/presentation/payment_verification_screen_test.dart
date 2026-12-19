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
import 'package:geges_smartbarber/features/partner/data/partner_dashboard_repository.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_payments/data/partner_payment_repository.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';
import 'package:geges_smartbarber/features/partner_payments/presentation/providers/partner_payment_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockPartnerDashboardRepository extends Mock implements PartnerDashboardRepository {}

class _MockPartnerPaymentRepository extends Mock implements PartnerPaymentRepository {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _qrisPayId = '55555555-5555-4555-8555-555555555501';
const String _qrisResId = '44444444-4444-4444-8444-444444444401';
const String _manualPayId = '55555555-5555-4555-8555-555555555502';
const String _manualResId = '44444444-4444-4444-8444-444444444402';
const String _unmatchedId = '66666666-6666-4666-8666-666666666601';
const String _proofPath = '$_tenantId/cust-1/proof_1234567890.jpg';

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

PartnerPaymentBoard _sampleBoard({
  bool isRealtimeConnected = true,
  PaymentStatus qrisStatus = PaymentStatus.pending,
  bool qrisExpired = false,
  int? activeQrisTotal,
}) =>
    PartnerPaymentBoard(
      isRealtimeConnected: isRealtimeConnected,
      activeQrisTotal: activeQrisTotal,
      activeQris: [
        PartnerPaymentItem(
          paymentId: _qrisPayId,
          reservationId: _qrisResId,
          tenantId: _tenantId,
          ticketNumber: 'S-01',
          customerName: 'Raka Pratama',
          queueDate: '2026-12-20',
          estimatedStartTime: DateTime.utc(2026, 12, 20, 6, 30),
          estimatedDuration: 35,
          barberName: 'Febrian',
          chairNumber: 1,
          serviceName: 'Cut Only',
          paymentMethod: PaymentMethodType.qris,
          paymentStatus: qrisStatus,
          baseAmount: 45000,
          uniqueCode: 17,
          amount: 45017,
          proofLocked: false,
          rejectionReason: qrisStatus == PaymentStatus.rejected ? 'Kurang Rp 17' : null,
          expiresAt: qrisExpired
              ? DateTime.now().toUtc().subtract(const Duration(minutes: 5))
              : DateTime.now().toUtc().add(const Duration(minutes: 10)),
          createdAt: DateTime.utc(2026, 12, 20, 6, 15),
        ),
      ],
      unmatchedNotifications: [
        UnmatchedPaymentItem(
          id: _unmatchedId,
          tenantId: _tenantId,
          dompetkuTxId: 'DK-8889',
          amount: 45000,
          appSource: 'DANA',
          payerName: 'Budi',
          rawMessage: 'Uang masuk Rp 45.000 dari Budi',
          receivedAt: DateTime.utc(2026, 12, 20, 6, 20),
        ),
      ],
      manualProofs: [
        PartnerPaymentItem(
          paymentId: _manualPayId,
          reservationId: _manualResId,
          tenantId: _tenantId,
          ticketNumber: 'S-02',
          customerName: 'Deni Wijaya',
          queueDate: '2026-12-20',
          estimatedStartTime: DateTime.utc(2026, 12, 20, 7),
          estimatedDuration: 45,
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceName: 'Full Service',
          paymentMethod: PaymentMethodType.transferManual,
          paymentStatus: PaymentStatus.proofSubmitted,
          baseAmount: 40000,
          uniqueCode: 5,
          amount: 40005,
          proofStoragePath: _proofPath,
          proofLocked: true,
          createdAt: DateTime.utc(2026, 12, 20, 6, 18),
        ),
      ],
    );

Future<ProviderContainer> _pumpVerificationScreen(
  WidgetTester tester, {
  required _MockPartnerPaymentRepository payRepo,
  String route = AppRoutes.partnerPayments,
  double textScale = 1.0,
  Future<String?> Function()? signedUrlHandler,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });

  final authRepo = _MockAuthRepository();
  when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(_cashier));
  when(authRepo.signOut).thenAnswer((_) async {});

  final dashRepo = _MockPartnerDashboardRepository();
  when(() => dashRepo.watchDashboardSummary(_tenantId)).thenAnswer(
    (_) => Stream.value(
      PartnerDashboardSummary.fromMap(const {
        'tenant_id': _tenantId,
        'tenant_name': 'Febrian Barbershop',
        'tenant_slug': 'febrian-barbershop',
        'is_open': true,
        'is_active': true,
      }),
    ),
  );

  when(() => payRepo.createProofSignedUrl(_proofPath)).thenAnswer(
    (_) => signedUrlHandler != null
        ? signedUrlHandler()
        : Future<String?>.value('https://example.test/proof.jpg'),
  );
  when(
    () => payRepo.verifyPaymentManual(
      paymentId: any(named: 'paymentId'),
      note: any(named: 'note'),
    ),
  ).thenAnswer((_) async {});
  when(
    () => payRepo.rejectPaymentProof(
      paymentId: any(named: 'paymentId'),
      reason: any(named: 'reason'),
    ),
  ).thenAnswer((_) async {});
  when(
    () => payRepo.reconcileUnmatchedPayment(
      unmatchedId: any(named: 'unmatchedId'),
      reservationId: any(named: 'reservationId'),
      note: any(named: 'note'),
    ),
  ).thenAnswer((_) async {});
  when(
    () => payRepo.dismissUnmatchedPayment(
      unmatchedId: any(named: 'unmatchedId'),
      note: any(named: 'note'),
    ),
  ).thenAnswer((_) async {});

  final container = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(AppFlavor.partner),
      isOfflineProvider.overrideWith((ref) => Stream.value(false)),
      authRepositoryProvider.overrideWithValue(authRepo),
      onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
      splashDelayProvider.overrideWithValue(Duration.zero),
      partnerDashboardRepositoryProvider.overrideWithValue(dashRepo),
      partnerPaymentRepositoryProvider.overrideWithValue(payRepo),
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
  container.read(appRouterProvider).go(route);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
      'Tab 1 QRIS Aktif renders live total, truncation banner, Ditolak • Kadaluarsa, & manual verify at 1.4x',
      (tester) async {
    final payRepo = _MockPartnerPaymentRepository();
    when(() => payRepo.watchBoard(_tenantId)).thenAnswer(
      (_) => Stream.value(
        _sampleBoard(
          qrisStatus: PaymentStatus.rejected,
          qrisExpired: true,
          activeQrisTotal: 120,
        ),
      ),
    );

    await _pumpVerificationScreen(tester, payRepo: payRepo, textScale: 1.4);

    expect(find.text('QRIS Aktif (120)'), findsOneWidget);
    expect(find.text('Belum Cocok (1)'), findsOneWidget);
    expect(find.text('Bukti Manual (1)'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.byKey(const Key('pv_truncation_banner')), findsOneWidget);
    expect(find.text('Ditolak • Kadaluarsa'), findsOneWidget);
    expect(find.text('#S-01 • Raka Pratama'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pv_verify_qris_$_qrisPayId')));
    await tester.pumpAndSettle();
    expect(find.text('Verifikasi Pembayaran?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pv_verify_confirm_btn')));
    await tester.pumpAndSettle();

    verify(() => payRepo.verifyPaymentManual(paymentId: _qrisPayId)).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Tab 2 Belum Cocok requires explicit tap on non-exact match, warns delta, reconciles, and dismisses at 1.4x',
      (tester) async {
    final payRepo = _MockPartnerPaymentRepository();
    when(() => payRepo.watchBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard()));

    await _pumpVerificationScreen(tester, payRepo: payRepo, textScale: 1.4);

    await tester.ensureVisible(find.byKey(const Key('pv_tab_unmatched')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pv_tab_unmatched')));
    await tester.pumpAndSettle();
    expect(find.textContaining('DK-8889'), findsOneWidget);

    // Non-exact candidate must NOT be pre-selected; confirm stays disabled until tapped.
    await tester.tap(find.byKey(const Key('pv_reconcile_$_unmatchedId')));
    await tester.pumpAndSettle();
    expect(find.text('Nominal Pokok Cocok'), findsOneWidget);
    final confirmBefore =
        tester.widget<ElevatedButton>(find.byKey(const Key('pv_reconcile_confirm_btn')));
    expect(confirmBefore.onPressed, isNull);

    await tester.tap(find.byKey(const Key('pv_candidate_$_qrisResId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pv_reconcile_delta_warning')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('pv_reconcile_note_field')),
      'Tanpa kode unik',
    );
    await tester.ensureVisible(find.byKey(const Key('pv_reconcile_confirm_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pv_reconcile_confirm_btn')));
    await tester.pumpAndSettle();
    verify(
      () => payRepo.reconcileUnmatchedPayment(
        unmatchedId: _unmatchedId,
        reservationId: _qrisResId,
        note: 'Tanpa kode unik',
      ),
    ).called(1);

    // Dismiss dialog rejects < 3 chars, accepts valid note.
    await tester.tap(find.byKey(const Key('pv_dismiss_$_unmatchedId')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pv_dismiss_note_field')), 'no');
    await tester.tap(find.byKey(const Key('pv_dismiss_confirm_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Catatan wajib diisi minimal 3 karakter.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('pv_dismiss_note_field')), 'Salah kirim');
    await tester.tap(find.byKey(const Key('pv_dismiss_confirm_btn')));
    await tester.pumpAndSettle();
    verify(
      () => payRepo.dismissUnmatchedPayment(
        unmatchedId: _unmatchedId,
        note: 'Salah kirim',
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Tab 3 Bukti Manual supports ?tab=2, zoom dialog, mandatory reject reason, verify error, & signed-URL retry at 1.4x',
      (tester) async {
    final payRepo = _MockPartnerPaymentRepository();
    var signedAttempts = 0;
    when(() => payRepo.watchBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(isRealtimeConnected: false)));

    await _pumpVerificationScreen(
      tester,
      payRepo: payRepo,
      route: '${AppRoutes.partnerPayments}?tab=2',
      textScale: 1.4,
      signedUrlHandler: () async {
        signedAttempts++;
        if (signedAttempts == 1) {
          throw const StorageException('timeout');
        }
        return 'https://example.test/proof.jpg';
      },
    );

    expect(find.text('TERJEDA'), findsOneWidget);
    expect(find.text('#S-02 • Deni Wijaya'), findsOneWidget);
    expect(find.byKey(const Key('pv_proof_retry_$_manualPayId')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pv_proof_retry_$_manualPayId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    // Tap proof thumbnail -> InteractiveViewer zoom dialog opens and closes cleanly.
    await tester.ensureVisible(find.byKey(const Key('pv_proof_preview_$_manualPayId')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pv_proof_preview_$_manualPayId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('pv_proof_interactive_viewer')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pv_zoom_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Reject sheet rejects short reason, accepts quick chip, calls rejectPaymentProof.
    await tester.ensureVisible(find.byKey(const Key('pv_reject_$_manualPayId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('pv_reject_$_manualPayId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('pv_reject_reason_field')), 'no');
    await tester.tap(find.byKey(const Key('pv_reject_confirm_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Alasan penolakan wajib minimal 5 karakter.'), findsOneWidget);

    await tester.tap(find.text('Foto bukti buram / tidak terbaca'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('pv_reject_confirm_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    verify(
      () => payRepo.rejectPaymentProof(
        paymentId: _manualPayId,
        reason: 'Foto bukti buram / tidak terbaca',
      ),
    ).called(1);

    // Verify failure shows #B91C1C SnackBar.
    when(
      () => payRepo.verifyPaymentManual(
        paymentId: _manualPayId,
        note: any(named: 'note'),
      ),
    ).thenThrow(
      const PartnerPaymentFailure(
        code: 'payment_already_verified',
        message: 'Pembayaran ini sudah diverifikasi sebelumnya.',
      ),
    );
    await tester.tap(find.byKey(const Key('pv_verify_manual_$_manualPayId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('pv_verify_confirm_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pembayaran ini sudah diverifikasi sebelumnya.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty board renders clean empty state', (tester) async {
    final payRepo = _MockPartnerPaymentRepository();
    when(() => payRepo.watchBoard(_tenantId)).thenAnswer(
      (_) => Stream.value(
        const PartnerPaymentBoard(
          activeQris: [],
          unmatchedNotifications: [],
          manualProofs: [],
        ),
      ),
    );
    await _pumpVerificationScreen(tester, payRepo: payRepo);
    expect(find.text('Tidak Ada Tagihan Menunggu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error state hides stale pill and shows Coba Lagi', (tester) async {
    final payRepo = _MockPartnerPaymentRepository();
    when(() => payRepo.watchBoard(_tenantId)).thenAnswer(
      (_) => Stream<PartnerPaymentBoard>.error(
        const PartnerPaymentFailure(code: 'unknown', message: 'Koneksi gagal.'),
      ),
    );
    await _pumpVerificationScreen(tester, payRepo: payRepo);
    expect(find.text('Gagal Memuat Verifikasi'), findsOneWidget);
    expect(find.byKey(const Key('pv_live_pill')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
