import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_cancellations/data/partner_cancellation_repository.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/providers/partner_cancellation_providers.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/views/cancellation_requests_screen.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockCancellationRepo extends Mock implements PartnerCancellationRepository {}

class _MockPickerService extends Mock implements ProofImagePickerService {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _pendingResId = '44444444-4444-4444-8444-444444444401';
const String _completedResId = '44444444-4444-4444-8444-444444444402';
const String _rejectedResId = '44444444-4444-4444-8444-444444444403';
const String _customerId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001';
const String _proofPath = '$_tenantId/$_customerId/refund_${_completedResId}_1766190000000.jpg';

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

// Valid 1x1 PNG bytes for Image.memory preview in widget tests.
final Uint8List _tinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

PartnerCancellationBoard _sampleBoard({
  bool isRealtimeConnected = true,
  int? pendingTotal,
  String? pendingPaymentMethod = 'qris',
}) =>
    PartnerCancellationBoard(
      isRealtimeConnected: isRealtimeConnected,
      pendingTotal: pendingTotal,
      pendingRequests: [
        PartnerCancellationItem(
          reservationId: _pendingResId,
          tenantId: _tenantId,
          customerId: _customerId,
          ticketNumber: 'S-01',
          queueDate: '2026-12-20',
          bookingType: 'online',
          status: 'cancellation_requested',
          preRefundStatus: 'checked_in',
          customerName: 'Raka Pratama',
          barberName: 'Febrian',
          chairNumber: 1,
          serviceName: 'Cut Only',
          estimatedStartTime: DateTime.utc(2026, 12, 20, 6),
          estimatedDuration: 30,
          chargedPrice: 45000,
          cancellationReason: 'Ada urusan mendadak di kantor',
          refundStatus: 'requested',
          refundAdminFee: 4502,
          refundAmount: 40515,
          paymentId: '55555555-5555-4555-8555-555555555501',
          paymentMethod: pendingPaymentMethod,
          paymentStatus: 'verified',
          paymentAmount: 45017,
          paymentReceivedAmount: 45017,
        ),
      ],
      history: [
        PartnerCancellationItem(
          reservationId: _completedResId,
          tenantId: _tenantId,
          customerId: _customerId,
          ticketNumber: 'S-02',
          queueDate: '2026-12-19',
          bookingType: 'online',
          status: 'cancelled',
          customerName: 'Dimas Saputra',
          barberName: 'Ferdi',
          chairNumber: 2,
          serviceName: 'Full Service',
          estimatedStartTime: DateTime.utc(2026, 12, 19, 5),
          estimatedDuration: 35,
          chargedPrice: 50000,
          refundStatus: 'completed',
          refundAdminFee: 5000,
          refundAmount: 45000,
          refundNote: 'Transfer balik via BRI',
          refundProofPath: _proofPath,
          paymentMethod: 'transfer_manual',
          paymentStatus: 'refunded',
        ),
        PartnerCancellationItem(
          reservationId: _rejectedResId,
          tenantId: _tenantId,
          customerId: _customerId,
          ticketNumber: 'S-03',
          queueDate: '2026-12-19',
          bookingType: 'online',
          status: 'checked_in',
          customerName: 'Tono Wijaya',
          barberName: 'Hakim',
          chairNumber: 3,
          serviceName: 'Cut Only',
          estimatedStartTime: DateTime.utc(2026, 12, 19, 7),
          estimatedDuration: 30,
          chargedPrice: 40000,
          refundStatus: 'rejected',
          refundNote: 'Pengajuan melewati batas waktu layanan',
          paymentMethod: 'qris',
          paymentStatus: 'verified',
        ),
      ],
    );

Future<void> _pumpScreen(
  WidgetTester tester, {
  required PartnerCancellationRepository repo,
  required ProofImagePickerService picker,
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
        partnerCancellationRepositoryProvider.overrideWithValue(repo),
        proofImagePickerServiceProvider.overrideWithValue(picker),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const CancellationRequestsScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  late _MockCancellationRepo repo;
  late _MockPickerService picker;

  setUpAll(() {
    registerFallbackValue(ProofImageSource.gallery);
    registerFallbackValue(
      PickedProofImage(
        bytes: _tinyPng,
        fileName: 'bukti.png',
        mimeType: 'image/png',
      ),
    );
  });

  setUp(() {
    repo = _MockCancellationRepo();
    picker = _MockPickerService();
    when(() => repo.watchBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(pendingTotal: 105)));
  });

  testWidgets('approve flow validates note & proof, uploads photo, and calls approveRefund',
      (tester) async {
    const uploadedPath = '$_tenantId/$_customerId/refund_${_pendingResId}_1766191111000.png';
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'bukti_refund.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadRefundProof(
        tenantId: _tenantId,
        reservationId: _pendingResId,
        customerId: _customerId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploadedPath);
    when(
      () => repo.approveRefund(
        reservationId: _pendingResId,
        refundNote: 'Dana telah ditransfer kembali ke pelanggan',
        refundProofPath: uploadedPath,
      ),
    ).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);

    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Menampilkan 1 dari 105 pengajuan.'), findsOneWidget);
    expect(find.textContaining('Rp 40.515'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cr_review_btn_$_pendingResId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final approveBtn = find.byKey(const Key('cr_approve_btn'));
    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    expect(find.text('Isi catatan refund minimal 3 karakter.'), findsOneWidget);

    final quickChip = find.text('Dana telah ditransfer kembali ke pelanggan');
    await tester.ensureVisible(quickChip);
    await tester.tap(quickChip);
    await tester.pump();

    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    expect(find.text('Unggah foto bukti transfer refund terlebih dahulu.'), findsOneWidget);

    final galleryBtn = find.byKey(const Key('cr_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('cr_picked_proof_preview')), findsOneWidget);

    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => repo.uploadRefundProof(
        tenantId: _tenantId,
        reservationId: _pendingResId,
        customerId: _customerId,
        image: any(named: 'image'),
      ),
    ).called(1);
    verify(
      () => repo.approveRefund(
        reservationId: _pendingResId,
        refundNote: 'Dana telah ditransfer kembali ke pelanggan',
        refundProofPath: uploadedPath,
      ),
    ).called(1);
  });

  testWidgets('reject flow requires note, confirms dialog, and calls rejectRefund', (tester) async {
    when(
      () => repo.rejectRefund(
        reservationId: _pendingResId,
        refundNote: 'Pengajuan melewati batas waktu layanan',
      ),
    ).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('cr_review_btn_$_pendingResId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final preset = find.text('Pengajuan melewati batas waktu layanan');
    await tester.ensureVisible(preset);
    await tester.tap(preset);
    await tester.pump();

    final rejectBtn = find.byKey(const Key('cr_reject_btn'));
    await tester.ensureVisible(rejectBtn);
    await tester.tap(rejectBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Tolak Pengajuan Batal?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cr_confirm_reject_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => repo.rejectRefund(
        reservationId: _pendingResId,
        refundNote: 'Pengajuan melewati batas waktu layanan',
      ),
    ).called(1);
  });

  testWidgets('history tab opens refund proof zoom dialog cleanly at 1.4x textScale',
      (tester) async {
    when(() => repo.createProofSignedUrl(_proofPath))
        .thenAnswer((_) async => 'https://example.test/signed-proof.jpg');

    await _pumpScreen(tester, repo: repo, picker: picker, textScale: 1.4);

    final historyTab = find.byKey(const Key('cr_tab_history'));
    await tester.ensureVisible(historyTab);
    await tester.pump();
    await tester.tap(historyTab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Refund Selesai'), findsOneWidget);
    expect(find.text('Refund Ditolak'), findsOneWidget);

    final viewProofBtn = find.byKey(const Key('cr_view_proof_btn_$_completedResId'));
    await tester.ensureVisible(viewProofBtn);
    await tester.tap(viewProofBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('cr_proof_interactive_viewer')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('cr_zoom_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('auth-blocked error state offers Keluar action', (tester) async {
    when(() => repo.watchBoard(_tenantId)).thenAnswer(
      (_) => Stream.error(
        const PartnerCancellationFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        ),
      ),
    );
    await _pumpScreen(tester, repo: repo, picker: picker);
    expect(find.text('Keluar'), findsOneWidget);
  });

  testWidgets('retry reuses uploaded proof without duplicate upload and suppresses behind-sheet SnackBar',
      (tester) async {
    const uploadedPath = '$_tenantId/$_customerId/refund_${_pendingResId}_1766192222000.png';
    var approveAttempts = 0;
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'bukti_retry.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadRefundProof(
        tenantId: _tenantId,
        reservationId: _pendingResId,
        customerId: _customerId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploadedPath);
    when(
      () => repo.approveRefund(
        reservationId: _pendingResId,
        refundNote: 'Dana telah ditransfer kembali ke pelanggan',
        refundProofPath: uploadedPath,
      ),
    ).thenAnswer((_) async {
      approveAttempts++;
      if (approveAttempts == 1) {
        throw const PostgrestException(message: 'connection reset');
      }
    });

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('cr_review_btn_$_pendingResId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final quickChip = find.text('Dana telah ditransfer kembali ke pelanggan');
    await tester.ensureVisible(quickChip);
    await tester.tap(quickChip);
    await tester.pump();

    final galleryBtn = find.byKey(const Key('cr_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final approveBtn = find.byKey(const Key('cr_approve_btn'));
    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('cr_inline_error_banner')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => repo.uploadRefundProof(
        tenantId: _tenantId,
        reservationId: _pendingResId,
        customerId: _customerId,
        image: any(named: 'image'),
      ),
    ).called(1);
    verify(
      () => repo.approveRefund(
        reservationId: _pendingResId,
        refundNote: 'Dana telah ditransfer kembali ke pelanggan',
        refundProofPath: uploadedPath,
      ),
    ).called(2);
  });

  testWidgets('clearing uploaded uncommitted proof calls deleteUnreferencedRefundProof',
      (tester) async {
    const uploadedPath = '$_tenantId/$_customerId/refund_${_pendingResId}_1766193333000.png';
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'bukti_clear.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadRefundProof(
        tenantId: _tenantId,
        reservationId: _pendingResId,
        customerId: _customerId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploadedPath);
    when(
      () => repo.approveRefund(
        reservationId: _pendingResId,
        refundNote: 'Dana telah ditransfer kembali ke pelanggan',
        refundProofPath: uploadedPath,
      ),
    ).thenThrow(const PostgrestException(message: 'connection reset'));
    when(() => repo.deleteUnreferencedRefundProof(uploadedPath)).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('cr_review_btn_$_pendingResId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final quickChip = find.text('Dana telah ditransfer kembali ke pelanggan');
    await tester.ensureVisible(quickChip);
    await tester.tap(quickChip);
    await tester.pump();

    final galleryBtn = find.byKey(const Key('cr_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final approveBtn = find.byKey(const Key('cr_approve_btn'));
    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final clearBtn = find.byKey(const Key('cr_clear_proof_btn'));
    await tester.ensureVisible(clearBtn);
    await tester.tap(clearBtn);
    await tester.pump();

    verify(() => repo.deleteUnreferencedRefundProof(uploadedPath)).called(1);
  });

  testWidgets('pending tab and review sheet render cleanly at 1.4x textScale with TERJEDA and ineligible cash state',
      (tester) async {
    when(() => repo.watchBoard(_tenantId)).thenAnswer(
      (_) => Stream.value(
        _sampleBoard(
          isRealtimeConnected: false,
          pendingPaymentMethod: 'cash',
        ),
      ),
    );

    await _pumpScreen(tester, repo: repo, picker: picker, textScale: 1.4);

    expect(find.text('TERJEDA'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final reviewBtn = find.byKey(const Key('cr_review_btn_$_pendingResId'));
    await tester.ensureVisible(reviewBtn);
    await tester.tap(reviewBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('cr_ineligible_hint')), findsOneWidget);
    final approveBtn = tester.widget<ElevatedButton>(find.byKey(const Key('cr_approve_btn')));
    expect(approveBtn.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
