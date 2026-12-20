import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/data/partner_catalog_repository.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/providers/partner_catalog_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/views/barber_management_screen.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockCatalogRepo extends Mock implements PartnerCatalogRepository {}

class _MockPickerService extends Mock implements ProofImagePickerService {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _barber1Id = '22222222-2222-4222-8222-222222220101';
const String _barber2Id = '22222222-2222-4222-8222-222222220102';
const String _barberInactiveId = '22222222-2222-4222-8222-222222220109';
const String _svcCutOnlyId = '33333333-3333-4333-8333-333333330103';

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

PartnerBarbersBoard _sampleBoard({
  bool isRealtimeConnected = true,
  bool tenantIsActive = true,
}) =>
    PartnerBarbersBoard(
      todayWib: '2026-12-20',
      tenantIsActive: tenantIsActive,
      isRealtimeConnected: isRealtimeConnected,
      barbers: const [
        PartnerBarberItem(
          id: _barber1Id,
          tenantId: _tenantId,
          userId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0099',
          name: 'Febrian',
          chairNumber: 1,
          speedVal: 27.5,
          isOnDuty: true,
          isReserveChair: false,
          isActive: true,
          weeklyOffDays: ['monday'],
          annualLeaveQuota: 12,
          monthlyCompletedCuts: 21,
          avgActualDurationMin: 26.5,
          inServiceCount: 1,
          priceOverrides: [
            PartnerBarberPriceOverride(
              serviceId: _svcCutOnlyId,
              serviceName: 'Cut Only',
              basePrice: 40000,
              price: 45000,
            ),
          ],
        ),
        PartnerBarberItem(
          id: _barber2Id,
          tenantId: _tenantId,
          name: 'Ferdi',
          chairNumber: 2,
          speedVal: 22,
          isOnDuty: true,
          isReserveChair: false,
          isActive: true,
          weeklyOffDays: [],
          annualLeaveQuota: 12,
          monthlyCompletedCuts: 14,
          avgActualDurationMin: 21,
          futureBookedDates: [
            PartnerBarberBookedDate(queueDate: '2026-12-22', count: 3),
          ],
          priceOverrides: [
            PartnerBarberPriceOverride(
              serviceId: '33333333-3333-4333-8333-333333330199',
              serviceName: 'Paket Arsip',
              basePrice: 30000,
              price: 35000,
              serviceIsActive: false,
            ),
          ],
        ),
        PartnerBarberItem(
          id: _barberInactiveId,
          tenantId: _tenantId,
          name: 'Rama',
          chairNumber: 3,
          speedVal: 30,
          isOnDuty: false,
          isReserveChair: false,
          isActive: false,
          weeklyOffDays: [],
          annualLeaveQuota: 12,
        ),
      ],
      services: const [
        PartnerServiceOption(
          id: _svcCutOnlyId,
          name: 'Cut Only',
          serviceGroup: 'Haircut',
          price: 40000,
          isActive: true,
          sortOrder: 1,
        ),
      ],
      staffProfiles: const [
        PartnerStaffProfileOption(
          id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006',
          fullName: 'Ferdi Kapster',
          email: 'ferdi@febrian.test',
        ),
      ],
    );

Future<void> _pumpScreen(
  WidgetTester tester, {
  required PartnerCatalogRepository repo,
  required ProofImagePickerService picker,
  AuthUser user = _owner,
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
        authUserProvider.overrideWith((_) => Stream.value(user)),
        partnerCatalogRepositoryProvider.overrideWithValue(repo),
        proofImagePickerServiceProvider.overrideWithValue(picker),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const BarberManagementScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  late _MockCatalogRepo repo;
  late _MockPickerService picker;

  setUpAll(() {
    registerFallbackValue(ProofImageSource.gallery);
    registerFallbackValue(
      PickedProofImage(bytes: _tinyPng, fileName: 'avatar.png', mimeType: 'image/png'),
    );
  });

  setUp(() {
    repo = _MockCatalogRepo();
    picker = _MockPickerService();
    when(() => repo.watchBarbersBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard()));
  });

  testWidgets('blocks non-owner cashier with auth-blocked error and Keluar button', (tester) async {
    await _pumpScreen(tester, repo: repo, picker: picker, user: _cashier);
    expect(find.text('Keluar'), findsOneWidget);
    expect(find.text('Menu ini khusus Pemilik Toko.'), findsOneWidget);
  });

  testWidgets('renders metrics, locks in_service switch, mass off with UNDO, and restore',
      (tester) async {
    when(
      () => repo.bulkSetBarbersDuty(
        tenantId: _tenantId,
        isOnDuty: false,
      ),
    ).thenAnswer(
      (_) async => const PartnerBulkDutyResult(
        updatedIds: [_barber2Id],
        updatedCount: 1,
        skippedInServiceCount: 1,
      ),
    );
    when(
      () => repo.bulkSetBarbersDuty(
        tenantId: _tenantId,
        isOnDuty: true,
        barberIds: [_barber2Id],
      ),
    ).thenAnswer(
      (_) async => const PartnerBulkDutyResult(
        updatedIds: [_barber2Id],
        updatedCount: 1,
        skippedInServiceCount: 0,
      ),
    );
    when(() => repo.setBarberActive(barberId: _barberInactiveId, isActive: true))
        .thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('Bulan ini: 21 potong'), findsOneWidget);
    expect(find.textContaining('Aktual: 26.5 mnt'), findsOneWidget);

    final inServiceSwitch =
        tester.widget<Switch>(find.byKey(const Key('bm_duty_switch_$_barber1Id')));
    expect(inServiceSwitch.onChanged, isNull);

    await tester.tap(find.byKey(const Key('bm_mass_off_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('bm_confirm_mass_off_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('UNDO'), findsOneWidget);
    await tester.tap(find.text('UNDO'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    verify(
      () => repo.bulkSetBarbersDuty(
        tenantId: _tenantId,
        isOnDuty: true,
        barberIds: [_barber2Id],
      ),
    ).called(1);

    final inactiveTab = find.byKey(const Key('bm_tab_inactive'));
    await tester.ensureVisible(inactiveTab);
    await tester.tap(inactiveTab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final restoreBtn = find.byKey(const Key('bm_restore_btn_$_barberInactiveId'));
    await tester.ensureVisible(restoreBtn);
    await tester.tap(restoreBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    verify(() => repo.setBarberActive(barberId: _barberInactiveId, isActive: true)).called(1);
  });

  testWidgets('add barber caches avatar upload on retry, cleans up on clear, suppresses SnackBar',
      (tester) async {
    const uploaded = (
      storagePath: '$_tenantId/barbers/avatar_new_12345.png',
      publicUrl: 'https://example.supabase.co/storage/v1/object/public/public-media/$_tenantId/barbers/avatar_new_12345.png',
    );
    var upsertCalls = 0;

    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'budi.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadBarberAvatar(
        tenantId: _tenantId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploaded);
    when(
      () => repo.upsertBarber(
        tenantId: _tenantId,
        name: 'Budi',
        chairNumber: any(named: 'chairNumber'),
        speedVal: any(named: 'speedVal'),
        isReserveChair: any(named: 'isReserveChair'),
        annualLeaveQuota: any(named: 'annualLeaveQuota'),
        age: any(named: 'age'),
        commissionRate: any(named: 'commissionRate'),
        avatarUrl: uploaded.publicUrl,
      ),
    ).thenAnswer((_) async {
      upsertCalls++;
      if (upsertCalls == 1) {
        throw const PostgrestException(message: 'chair_number_taken', code: '23505');
      }
      return '22222222-2222-4222-8222-222222220199';
    });
    when(() => repo.deletePublicMediaObject(uploaded.storagePath)).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bm_add_barber_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final galleryBtn = find.byKey(const Key('bm_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.enterText(find.byKey(const Key('bm_name_field')), 'Budi');
    final saveBtn = find.byKey(const Key('bm_save_barber_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('bm_inline_error_banner')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => repo.uploadBarberAvatar(
        tenantId: _tenantId,
        image: any(named: 'image'),
      ),
    ).called(1);
    verify(
      () => repo.upsertBarber(
        tenantId: _tenantId,
        name: 'Budi',
        chairNumber: any(named: 'chairNumber'),
        speedVal: any(named: 'speedVal'),
        isReserveChair: any(named: 'isReserveChair'),
        annualLeaveQuota: any(named: 'annualLeaveQuota'),
        age: any(named: 'age'),
        commissionRate: any(named: 'commissionRate'),
        avatarUrl: uploaded.publicUrl,
      ),
    ).called(2);
  });

  testWidgets('clearing uploaded uncommitted avatar calls deletePublicMediaObject',
      (tester) async {
    const uploaded = (
      storagePath: '$_tenantId/barbers/avatar_new_67890.png',
      publicUrl:
          'https://example.supabase.co/storage/v1/object/public/public-media/$_tenantId/barbers/avatar_new_67890.png',
    );
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'budi.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadBarberAvatar(
        tenantId: _tenantId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploaded);
    when(
      () => repo.upsertBarber(
        tenantId: _tenantId,
        name: 'Budi',
        chairNumber: any(named: 'chairNumber'),
        speedVal: any(named: 'speedVal'),
        isReserveChair: any(named: 'isReserveChair'),
        annualLeaveQuota: any(named: 'annualLeaveQuota'),
        age: any(named: 'age'),
        commissionRate: any(named: 'commissionRate'),
        avatarUrl: uploaded.publicUrl,
      ),
    ).thenThrow(const PostgrestException(message: 'chair_number_taken', code: '23505'));
    when(() => repo.deletePublicMediaObject(uploaded.storagePath)).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bm_add_barber_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final galleryBtn = find.byKey(const Key('bm_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.enterText(find.byKey(const Key('bm_name_field')), 'Budi');
    final saveBtn = find.byKey(const Key('bm_save_barber_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final clearBtn = find.byKey(const Key('bm_clear_avatar_btn'));
    await tester.ensureVisible(clearBtn);
    await tester.tap(clearBtn);
    await tester.pump();

    verify(() => repo.deletePublicMediaObject(uploaded.storagePath)).called(1);
  });

  testWidgets('schedule and price override sheets save cleanly at 1.4x textScale',
      (tester) async {
    when(() => repo.watchBarbersBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(isRealtimeConnected: false)));
    when(
      () => repo.setBarberSchedule(
        barberId: _barber2Id,
        weeklyOffDays: ['tuesday'],
        offDates: any(named: 'offDates'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.setBarberPriceOverrides(
        barberId: _barber2Id,
        overridesByServiceId: {_svcCutOnlyId: 48000},
      ),
    ).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, picker: picker, textScale: 1.4);
    expect(find.text('TERJEDA'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -650));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final scheduleBtn = find.byKey(const Key('bm_schedule_btn_$_barber2Id'));
    await tester.ensureVisible(scheduleBtn);
    await tester.tap(scheduleBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    final tuesdayChip = find.byKey(const Key('bm_weekday_tuesday'));
    await tester.ensureVisible(tuesdayChip);
    await tester.tap(tuesdayChip);
    await tester.pump();
    // 2026-12-22 is a Tuesday and has 3 booked reservations.
    expect(find.byKey(const Key('bm_schedule_booking_warning')), findsOneWidget);
    final saveSched = find.byKey(const Key('bm_save_schedule_btn'));
    await tester.ensureVisible(saveSched);
    await tester.tap(saveSched);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    verify(
      () => repo.setBarberSchedule(
        barberId: _barber2Id,
        weeklyOffDays: ['tuesday'],
        offDates: any(named: 'offDates'),
      ),
    ).called(1);

    final pricesBtn = find.byKey(const Key('bm_prices_btn_$_barber2Id'));
    await tester.ensureVisible(pricesBtn);
    await tester.tap(pricesBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.byKey(const Key('bm_archived_overrides_notice')), findsOneWidget);
    final overrideField = find.byKey(const Key('bm_override_field_$_svcCutOnlyId'));
    await tester.ensureVisible(overrideField);
    await tester.enterText(overrideField, '48000');
    final savePrices = find.byKey(const Key('bm_save_prices_btn'));
    await tester.ensureVisible(savePrices);
    await tester.tap(savePrices);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    verify(
      () => repo.setBarberPriceOverrides(
        barberId: _barber2Id,
        overridesByServiceId: {_svcCutOnlyId: 48000},
      ),
    ).called(1);
  });

  testWidgets('ambiguous network failure does not delete uploaded avatar on sheet close',
      (tester) async {
    const uploaded = (
      storagePath: '$_tenantId/barbers/avatar_new_24680.png',
      publicUrl:
          'https://example.supabase.co/storage/v1/object/public/public-media/$_tenantId/barbers/avatar_new_24680.png',
    );
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer(
      (_) async => PickedProofImage(
        bytes: _tinyPng,
        fileName: 'budi.png',
        mimeType: 'image/png',
      ),
    );
    when(
      () => repo.uploadBarberAvatar(
        tenantId: _tenantId,
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => uploaded);
    when(
      () => repo.upsertBarber(
        tenantId: _tenantId,
        name: 'Budi',
        chairNumber: any(named: 'chairNumber'),
        speedVal: any(named: 'speedVal'),
        isReserveChair: any(named: 'isReserveChair'),
        annualLeaveQuota: any(named: 'annualLeaveQuota'),
        age: any(named: 'age'),
        commissionRate: any(named: 'commissionRate'),
        avatarUrl: uploaded.publicUrl,
      ),
    ).thenThrow(const PostgrestException(message: 'connection reset'));

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bm_add_barber_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final galleryBtn = find.byKey(const Key('bm_pick_gallery_btn'));
    await tester.ensureVisible(galleryBtn);
    await tester.tap(galleryBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.enterText(find.byKey(const Key('bm_name_field')), 'Budi');
    final saveBtn = find.byKey(const Key('bm_save_barber_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final closeBtn = find.byTooltip('Tutup');
    await tester.ensureVisible(closeBtn);
    await tester.tap(closeBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    verifyNever(() => repo.deletePublicMediaObject(uploaded.storagePath));
  });

  testWidgets('edit barber sheet shows legacy non-barberman link and renders cleanly at 1.4x',
      (tester) async {
    await _pumpScreen(tester, repo: repo, picker: picker, textScale: 1.4);
    final editBtn = find.byKey(const Key('bm_edit_btn_$_barber1Id'));
    await tester.ensureVisible(editBtn);
    await tester.tap(editBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('Akun tertaut tidak aktif / bukan kapster'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inactive tenant displays warning banner and hides add barber FAB', (tester) async {
    when(() => repo.watchBarbersBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(tenantIsActive: false)));
    await _pumpScreen(tester, repo: repo, picker: picker);
    expect(find.byKey(const Key('bm_inactive_tenant_banner')), findsOneWidget);
    expect(find.byKey(const Key('bm_add_barber_btn')), findsNothing);
  });
}
