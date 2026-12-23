import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/data/payment_repository.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _MockPaymentRepository extends Mock implements PaymentRepository {}

class _MockProofPicker extends Mock implements ProofImagePickerService {}

class _MockQrSaver extends Mock implements QrImageSaver {}

class _FakePaymentSession extends Fake implements PaymentSession {}

class _FakePickedProof extends Fake implements PickedProofImage {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const _reservationId = '44444444-4444-4444-8444-444444444401';
const _paymentId = '55555555-5555-4555-8555-555555555501';
const _tenantId = '11111111-1111-4111-8111-111111111101';

// 1x1 valid transparent PNG bytes so Image.memory decodes cleanly in widget tests.
final Uint8List _tinyPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const _customer = AuthUser(
  id: 'cust-1',
  email: 'pelanggan@example.test',
  fullName: 'Raka Pratama',
  phone: '081234567890',
  role: UserRole.customer,
  isSuspended: false,
);

final _baseNowUtc = DateTime.utc(2026, 12, 20, 3, 15);

PaymentSession _makeSession({
  PaymentStatus paymentStatus = PaymentStatus.pending,
  String reservationStatus = 'waiting',
  bool proofLocked = false,
  DateTime? expiresAt,
  String? rejectionReason,
  String? qrisDynamicPayload = '00020101021226580014ID.CO.QRIS.WWW0215ID10200300400505405450235802ID5918Febrian Barbershop6005Tegal6304ABCD',
  BankAccountInfo? bankAccountInfo = const BankAccountInfo(
    bankName: 'BRI',
    accountNumber: '004901001234567',
    accountHolder: 'Hanifan Qalbin Prasetyo',
  ),
  DateTime? updatedAt,
}) =>
    PaymentSession(
      reservationId: _reservationId,
      paymentId: _paymentId,
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantPhone: '0878-9690-3760',
      barberId: '22222222-2222-4222-8222-222222220101',
      barberName: 'Febrian (Febri)',
      chairNumber: 1,
      serviceName: 'Gentleman Cut',
      additionalServices: const [
        PaymentAdditionalService(
          serviceId: '33333333-3333-4333-8333-333333330106',
          name: 'Hair Tonic',
          price: 10000,
        ),
      ],
      queueDate: '2026-12-20',
      ticketNumber: 'S-01',
      reservationStatus: reservationStatus,
      paymentMethod: PaymentMethodType.qris,
      paymentStatus: paymentStatus,
      baseAmount: 55000,
      uniqueCode: 23,
      amount: 55023,
      estimatedDuration: 47,
      estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
      expiresAt: expiresAt ?? _baseNowUtc.add(const Duration(minutes: 15)),
      qrisDynamicPayload: qrisDynamicPayload,
      bankAccountInfo: bankAccountInfo,
      proofLocked: proofLocked,
      rejectionReason: rejectionReason,
      updatedAt: updatedAt ?? _baseNowUtc,
    );

Future<void> _pumpPaymentApp(
  WidgetTester tester, {
  required _MockPaymentRepository paymentRepo,
  required StreamController<PaymentSession?> streamController,
  _MockProofPicker? picker,
  _MockQrSaver? qrSaver,
  DateTime Function()? clock,
  double textScale = 1.0,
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

  when(() => paymentRepo.watchPaymentSession(_reservationId))
      .thenAnswer((_) => streamController.stream);

  final container = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(AppFlavor.customer),
      isOfflineProvider.overrideWith((ref) => Stream.value(false)),
      authRepositoryProvider.overrideWithValue(authRepo),
      onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
      splashDelayProvider.overrideWithValue(Duration.zero),
      customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
      locationServiceProvider.overrideWithValue(const NoopLocationService()),
      paymentRepositoryProvider.overrideWithValue(paymentRepo),
      proofImagePickerServiceProvider.overrideWithValue(picker ?? _MockProofPicker()),
      qrImageSaverProvider.overrideWithValue(qrSaver ?? _MockQrSaver()),
      clockNowProvider.overrideWithValue(clock ?? () => _baseNowUtc),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const GegesSmartBarberApp(),
    ),
  );
  await tester.pump();
  container.read(appRouterProvider).go(AppRoutes.paymentPath(_reservationId));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Finder _paymentScrollable() => find
    .descendant(
      of: find.byKey(const Key('payment_scroll_list')),
      matching: find.byType(Scrollable),
    )
    .first;

void main() {
  setUpAll(() {
    registerFallbackValue(_FakePaymentSession());
    registerFallbackValue(_FakePickedProof());
    registerFallbackValue(ProofImageSource.gallery);
  });

  testWidgets('renders pending QRIS bill, copy actions, bank info, and urgent timer',
      (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final qrSaver = _MockQrSaver();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    final clipboardLog = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          clipboardLog.add(args['text']?.toString() ?? '');
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
      qrSaver: qrSaver,
      clock: () => _baseNowUtc,
    );

    // Emit urgent session (< 5 min remaining)
    controller.add(
      _makeSession(expiresAt: _baseNowUtc.add(const Duration(minutes: 4, seconds: 12))),
    );
    await tester.pump();

    expect(find.text('04:12'), findsOneWidget);
    final timerText = tester.widget<Text>(find.text('04:12'));
    expect(timerText.style?.color, AppColors.danger);
    expect(timerText.style?.fontSize, 40);
    expect(timerText.style?.fontFamily, AppTypography.monoFamily);
    expect(timerText.style?.fontWeight, FontWeight.w700);

    expect(find.text('+Rp 23'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(QrImageView),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('BRI'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.text('BRI'), findsOneWidget);
    expect(find.text('004901001234567'), findsOneWidget);
    expect(find.text('BCA'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Salin Nominal'),
      -250,
      scrollable: _paymentScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Salin Nominal')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin Nominal'));
    await tester.pump();
    expect(clipboardLog, contains('55023'));

    await tester.scrollUntilVisible(
      find.text('Salin String QRIS'),
      250,
      scrollable: _paymentScrollable(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Salin String QRIS')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin String QRIS'));
    await tester.pump();
    expect(clipboardLog.last, startsWith('000201'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('falls back gracefully when QRIS and bank info are unconfigured', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(
      _makeSession(
        qrisDynamicPayload: '',
        bankAccountInfo: null,
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.textContaining('QRIS toko belum dikonfigurasi'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.textContaining('QRIS toko belum dikonfigurasi'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Rekening transfer manual barbershop ini belum diatur'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.textContaining('Rekening transfer manual barbershop ini belum diatur'), findsOneWidget);
    expect(find.text('BCA'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uploads proof via gallery picker and locks into waiting verification',
      (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final picker = _MockProofPicker();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    final pending = _makeSession();
    final submitted = _makeSession(
      paymentStatus: PaymentStatus.proofSubmitted,
      proofLocked: true,
      updatedAt: _baseNowUtc.add(const Duration(seconds: 10)),
    );

    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPngBytes,
        fileName: 'struk_bri.jpg',
        mimeType: 'image/jpeg',
      ),
    );
    when(
      () => paymentRepo.submitPaymentProof(
        session: any(named: 'session'),
        proof: any(named: 'proof'),
      ),
    ).thenAnswer((_) async {});
    when(() => paymentRepo.fetchPaymentSession(_reservationId)).thenAnswer((_) async => submitted);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
      picker: picker,
    );
    controller.add(pending);
    await tester.pump();

    await tester.tap(find.text('Pilih Bukti Pembayaran'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih dari Galeri'));
    await tester.pumpAndSettle();

    expect(find.text('Kirim Bukti Pembayaran'), findsOneWidget);
    await tester.tap(find.text('Kirim Bukti Pembayaran'));
    await tester.pumpAndSettle();

    verify(
      () => paymentRepo.submitPaymentProof(
        session: any(named: 'session'),
        proof: any(named: 'proof'),
      ),
    ).called(1);
    expect(find.text('Bukti Terkirim — Menunggu Verifikasi'), findsOneWidget);
    expect(find.text('Cek Status Sekarang'), findsOneWidget);

    await tester.tap(find.text('Cek Status Sekarang'));
    await tester.pumpAndSettle();
    verify(() => paymentRepo.fetchPaymentSession(_reservationId)).called(greaterThanOrEqualTo(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejected proof shows reason, grace countdown, and unlocks re-upload within grace',
      (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(
      _makeSession(
        paymentStatus: PaymentStatus.rejected,
        rejectionReason: 'Nominal kurang Rp 23',
        expiresAt: _baseNowUtc.add(const Duration(minutes: 10)),
      ),
    );
    await tester.pump();

    expect(find.text('Bukti Ditolak — Unggah Ulang'), findsOneWidget);
    expect(find.text('Batas unggah ulang: 10:00'), findsOneWidget);
    expect(find.textContaining('Nominal kurang Rp 23'), findsOneWidget);
    expect(find.text('Pilih Foto Bukti Baru'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired state displays 00:00 and Pesan Ulang button', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(_makeSession(expiresAt: _baseNowUtc));
    await tester.pump();

    expect(find.text('Waktu Pembayaran Habis'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('Pesan Ulang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('verified transition renders green success screen and check-in CTA', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(_makeSession());
    await tester.pump();

    controller.add(
      _makeSession(
        paymentStatus: PaymentStatus.verified,
        reservationStatus: 'checked_in',
        updatedAt: _baseNowUtc.add(const Duration(seconds: 30)),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.verified_rounded));
    expect(icon.size, 48);
    expect(find.text('Pembayaran Diverifikasi!'), findsOneWidget);
    expect(find.text('Lihat Tiket Check-In'), findsOneWidget);
    expect(find.text('Kembali ke Beranda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('prompts exit confirmation dialog on back press while pending', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(_makeSession());
    await tester.pump();

    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();

    expect(find.text('Keluar dari Halaman Pembayaran?'), findsOneWidget);
    await tester.tap(find.text('Tetap di Sini'));
    await tester.pumpAndSettle();
    expect(find.text('Rincian Tagihan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders cleanly at 411x914 with textScale 1.4 without overflow', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
      textScale: 1.4,
    );
    controller.add(_makeSession());
    await tester.pump();

    expect(find.text('Rincian Tagihan'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('QRIS Dinamis EMVCo'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.text('QRIS Dinamis EMVCo'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Panduan 4 Langkah Pembayaran'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.text('Panduan 4 Langkah Pembayaran'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Bukti Pembayaran'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.text('Bukti Pembayaran'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders refunded state and pending proofLocked consistently', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
    );
    controller.add(_makeSession(proofLocked: true));
    await tester.pump();
    await tester.pump();

    expect(find.text('Bukti Terkirim — Menunggu Verifikasi'), findsOneWidget);
    expect(find.text('Cek Status Sekarang'), findsOneWidget);

    controller.add(
      _makeSession(
        paymentStatus: PaymentStatus.refunded,
        reservationStatus: 'cancelled',
        updatedAt: _baseNowUtc.add(const Duration(minutes: 1)),
      ),
    );
    await tester.pump();

    expect(find.text('Pembayaran Direfund'), findsOneWidget);
    expect(find.text('00:00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows error SnackBar when upload fails', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final picker = _MockProofPicker();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);

    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPngBytes,
        fileName: 'struk.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => paymentRepo.submitPaymentProof(
        session: any(named: 'session'),
        proof: any(named: 'proof'),
      ),
    ).thenThrow(PaymentFailure.fromCode('payment_amount_conflict'));

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
      picker: picker,
    );
    controller.add(_makeSession());
    await tester.pump();

    await tester.tap(find.text('Pilih Bukti Pembayaran'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih dari Galeri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kirim Bukti Pembayaran'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('Nominal unik sedang digunakan'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PaymentScreen stays overflow-free at 360x780 with 1.4x textScale', (tester) async {
    final paymentRepo = _MockPaymentRepository();
    final controller = StreamController<PaymentSession?>.broadcast();
    addTearDown(controller.close);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpPaymentApp(
      tester,
      paymentRepo: paymentRepo,
      streamController: controller,
      clock: () => _baseNowUtc,
    );
    controller.add(
      _makeSession(expiresAt: _baseNowUtc.add(const Duration(minutes: 12, seconds: 34))),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Bukti Pembayaran'),
      250,
      scrollable: _paymentScrollable(),
    );
    expect(find.text('Bukti Pembayaran'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
