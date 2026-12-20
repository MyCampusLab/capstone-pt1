import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_store/data/partner_store_repository.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/providers/partner_store_providers.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/views/barbershop_gallery_screen.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockStoreRepo extends Mock implements PartnerStoreRepository {}

class _MockPickerService extends Mock implements ProofImagePickerService {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _photo1Id = '22222222-2222-4222-8222-222222220001';
const String _photo2Id = '22222222-2222-4222-8222-222222220002';

const AuthUser _owner = AuthUser(
  id: 'owner-1',
  email: 'owner@febrian.test',
  fullName: 'Hanifan Owner',
  role: UserRole.adminOwner,
  tenantId: _tenantId,
  isSuspended: false,
);

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

final Uint8List _tinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

PartnerGalleryBoard _sampleBoard({
  bool tenantIsActive = true,
  bool isRealtimeConnected = true,
  int maxPhotos = 30,
  List<PartnerGalleryPhotoItem>? photos,
}) =>
    PartnerGalleryBoard(
      tenantIsActive: tenantIsActive,
      maxPhotos: maxPhotos,
      isRealtimeConnected: isRealtimeConnected,
      photos: photos ??
          const [
            PartnerGalleryPhotoItem(
              id: _photo1Id,
              tenantId: _tenantId,
              storagePath: '$_tenantId/gallery/cut_1.png',
              imageUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/cut_1.png',
              caption: 'Taper Fade Klasik',
              sortOrder: 1,
            ),
            PartnerGalleryPhotoItem(
              id: _photo2Id,
              tenantId: _tenantId,
              storagePath: '$_tenantId/gallery/cut_2.png',
              imageUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/cut_2.png',
              caption: 'Interior Ruang Tunggu',
              sortOrder: 2,
            ),
          ],
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required _MockStoreRepo repo,
  _MockPickerService? picker,
  AuthUser user = _owner,
  double textScale = 1,
  Size viewport = const Size(390, 844),
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        authUserProvider.overrideWith((ref) => Stream.value(user)),
        partnerStoreRepositoryProvider.overrideWithValue(repo),
        if (picker != null) proofImagePickerServiceProvider.overrideWithValue(picker),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const BarbershopGalleryScreen(),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(() {
    registerFallbackValue(ProofImageSource.gallery);
    registerFallbackValue(
      PickedProofImage(
        bytes: _tinyPng,
        fileName: 'photo.png',
        mimeType: 'image/png',
      ),
    );
  });

  testWidgets('blocks non-owner cashier with Keluar button', (tester) async {
    final repo = _MockStoreRepo();
    await _pumpScreen(tester, repo: repo, user: _cashier);

    expect(find.text('Gagal Memuat Galeri'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    verifyNever(() => repo.watchGalleryBoard(any()));
  });

  testWidgets('renders empty state when no photos exist', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(photos: const [])));

    await _pumpScreen(tester, repo: repo);
    expect(find.text('Belum Ada Foto Galeri'), findsOneWidget);
    expect(find.textContaining('0 / 30 foto tersimpan'), findsOneWidget);
  });

  testWidgets('renders 2-column grid, quota count, and TERJEDA badge', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(isRealtimeConnected: false)));

    await _pumpScreen(tester, repo: repo);

    expect(find.text('TERJEDA'), findsOneWidget);
    expect(find.textContaining('2 / 30 foto tersimpan'), findsOneWidget);
    expect(find.byKey(const Key('bg_tile_$_photo1Id')), findsOneWidget);
    expect(find.byKey(const Key('bg_tile_$_photo2Id')), findsOneWidget);
    expect(find.text('Taper Fade Klasik'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
  });

  testWidgets('locks mutations and hides FAB when tenant is inactive', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(tenantIsActive: false)));

    await _pumpScreen(tester, repo: repo);
    expect(find.byKey(const Key('bg_inactive_tenant_banner')), findsOneWidget);
    expect(find.byKey(const Key('bg_add_photo_btn')), findsNothing);
    expect(
      tester.widget<IconButton>(find.byKey(const Key('bg_edit_btn_$_photo1Id'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<IconButton>(find.byKey(const Key('bg_delete_btn_$_photo1Id'))).onPressed,
      isNull,
    );
  });

  testWidgets('add photo sheet validates sort order, caches upload across retry, suppresses behind-sheet snackbar, and deletes on deterministic failure', (tester) async {
    final repo = _MockStoreRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'new_cut.png',
      mimeType: 'image/png',
    );
    const uploaded = (
      storagePath: '$_tenantId/gallery/img_new.png',
      publicUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/img_new.png',
    );

    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);
    when(
      () => repo.uploadStoreImage(tenantId: _tenantId, folder: 'gallery', image: picked),
    ).thenAnswer((_) async => uploaded);
    when(() => repo.deleteStorePublicMedia(any())).thenAnswer((_) async {});

    var addAttempts = 0;
    when(
      () => repo.addGalleryPhoto(
        tenantId: _tenantId,
        storagePath: uploaded.storagePath,
        caption: any(named: 'caption'),
        sortOrder: any(named: 'sortOrder'),
      ),
    ).thenAnswer((_) async {
      addAttempts++;
      if (addAttempts == 1) throw StateError('network timeout');
      throw const PostgrestException(message: 'gallery_limit_reached');
    });

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bg_add_photo_btn')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('bg_pick_gallery_btn')));
    await _settle(tester);

    // Invalid sort order rejected locally before upload.
    await tester.enterText(find.byKey(const Key('bg_sort_field')), '10000');
    await tester.tap(find.byKey(const Key('bg_save_photo_btn')));
    await tester.pump();
    expect(find.text('Urutan foto harus angka 0 sampai 9999.'), findsOneWidget);
    verifyNever(() => repo.uploadStoreImage(tenantId: _tenantId, folder: 'gallery', image: picked));

    await tester.enterText(find.byKey(const Key('bg_sort_field')), '3');
    await tester.enterText(find.byKey(const Key('bg_caption_field')), 'Mullet Modern');
    await tester.tap(find.byKey(const Key('bg_save_photo_btn')));
    await _settle(tester);

    // Behind-sheet SnackBar suppressed; inline banner visible; upload retained on ambiguous timeout.
    expect(find.byKey(const Key('bg_inline_error_banner')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    verifyNever(() => repo.deleteStorePublicMedia(uploaded.storagePath));

    // Retry reuses cached upload without uploading a second time, hits deterministic error.
    await tester.tap(find.byKey(const Key('bg_save_photo_btn')));
    await _settle(tester);
    verify(() => repo.uploadStoreImage(tenantId: _tenantId, folder: 'gallery', image: picked))
        .called(1);
    expect(addAttempts, 2);

    // Closing sheet after deterministic rejection triggers orphan cleanup.
    await tester.tap(find.byTooltip('Tutup'));
    await _settle(tester);
    verify(() => repo.deleteStorePublicMedia(uploaded.storagePath)).called(1);
  });

  testWidgets('edits caption and sort order through edit sheet', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));
    when(
      () => repo.updateGalleryPhoto(
        photoId: _photo1Id,
        caption: 'Low Taper Fade',
        sortOrder: 4,
      ),
    ).thenAnswer(
      (_) async => const PartnerGalleryPhotoItem(
        id: _photo1Id,
        tenantId: _tenantId,
        storagePath: '$_tenantId/gallery/cut_1.png',
        imageUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/cut_1.png',
        caption: 'Low Taper Fade',
        sortOrder: 4,
      ),
    );

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('bg_edit_btn_$_photo1Id')));
    await _settle(tester);

    await tester.enterText(find.byKey(const Key('bg_edit_caption_field')), 'Low Taper Fade');
    await tester.enterText(find.byKey(const Key('bg_edit_sort_field')), '4');
    await tester.tap(find.byKey(const Key('bg_edit_save_btn')));
    await _settle(tester);

    verify(
      () => repo.updateGalleryPhoto(
        photoId: _photo1Id,
        caption: 'Low Taper Fade',
        sortOrder: 4,
      ),
    ).called(1);
  });

  testWidgets('opens fullscreen zoom dialog and closes cleanly', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('bg_zoom_tap_$_photo1Id')));
    await _settle(tester);

    expect(find.byKey(const Key('bg_zoom_viewer')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bg_zoom_close_btn')));
    await _settle(tester);
    expect(find.byKey(const Key('bg_zoom_viewer')), findsNothing);
  });

  testWidgets('cancels delete and avoids storage delete on RPC failure', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));
    when(() => repo.deleteGalleryPhoto(_photo1Id))
        .thenThrow(const PostgrestException(message: 'tenant_inactive'));

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('bg_delete_btn_$_photo1Id')));
    await _settle(tester);
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(() => repo.deleteGalleryPhoto(any()));

    await tester.tap(find.byKey(const Key('bg_delete_btn_$_photo1Id')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('bg_confirm_delete_btn')));
    await _settle(tester);
    verify(() => repo.deleteGalleryPhoto(_photo1Id)).called(1);
    verifyNever(() => repo.deleteStorePublicMedia(any()));
  });

  testWidgets('deletes photo only after confirmation dialog', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));
    when(() => repo.deleteGalleryPhoto(_photo1Id))
        .thenAnswer((_) async => '$_tenantId/gallery/cut_1.png');
    when(() => repo.deleteStorePublicMedia('$_tenantId/gallery/cut_1.png'))
        .thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('bg_delete_btn_$_photo1Id')));
    await _settle(tester);
    expect(find.text('Hapus Foto Galeri?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bg_confirm_delete_btn')));
    await _settle(tester);

    verify(() => repo.deleteGalleryPhoto(_photo1Id)).called(1);
    verify(() => repo.deleteStorePublicMedia('$_tenantId/gallery/cut_1.png')).called(1);
  });

  testWidgets('disables FAB when quota is full (30/30)', (tester) async {
    final fullPhotos = List.generate(
      30,
      (i) => PartnerGalleryPhotoItem(
        id: '22222222-2222-4222-8222-22222222${i.toString().padLeft(4, '0')}',
        tenantId: _tenantId,
        storagePath: '$_tenantId/gallery/cut_$i.png',
        imageUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/cut_$i.png',
        caption: 'Foto $i',
        sortOrder: i,
      ),
    );
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(photos: fullPhotos)));

    await _pumpScreen(tester, repo: repo);
    expect(find.text('Kuota Penuh'), findsOneWidget);
    final fab = tester.widget<FloatingActionButton>(find.byKey(const Key('bg_add_photo_btn')));
    expect(fab.onPressed, isNull);
  });

  testWidgets('renders cleanly without overflow at 1.4x textScale on 390x844 including add sheet', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchGalleryBoard(_tenantId)).thenAnswer((_) => Stream.value(_sampleBoard()));

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('bg_add_photo_btn')));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });
}
