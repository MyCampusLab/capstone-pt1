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
import 'package:geges_smartbarber/features/partner_catalog/presentation/views/service_management_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockCatalogRepo extends Mock implements PartnerCatalogRepository {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _svc1Id = '33333333-3333-4333-8333-333333330101';
const String _svc2Id = '33333333-3333-4333-8333-333333330102';
const String _svcArchivedId = '33333333-3333-4333-8333-333333330109';

const AuthUser _owner = AuthUser(
  id: 'owner-1',
  email: 'owner@febrian.test',
  fullName: 'Hanifan Owner',
  role: UserRole.adminOwner,
  tenantId: _tenantId,
  isSuspended: false,
);

PartnerServicesBoard _sampleBoard({bool isRealtimeConnected = true}) => PartnerServicesBoard(
      tenantIsActive: true,
      isRealtimeConnected: isRealtimeConnected,
      services: const [
        PartnerServiceItem(
          id: _svc1Id,
          tenantId: _tenantId,
          serviceGroup: 'Haircut',
          name: 'Cut Only',
          description: 'Potong rambut rapi',
          price: 40000,
          isStartingPrice: false,
          complexityScore: 2.5,
          complexityClass: 'ringan',
          baseDurationMin: 20,
          isActive: true,
          sortOrder: 1,
          overrideCount: 1,
        ),
        PartnerServiceItem(
          id: _svc2Id,
          tenantId: _tenantId,
          serviceGroup: 'Treatment',
          name: 'Hair Mask',
          price: 50000,
          priceMax: 75000,
          isStartingPrice: false,
          complexityScore: 5.5,
          complexityClass: 'sedang',
          baseDurationMin: 40,
          isActive: true,
          sortOrder: 2,
        ),
        PartnerServiceItem(
          id: _svcArchivedId,
          tenantId: _tenantId,
          serviceGroup: 'Add-on',
          name: 'Serum Lama',
          price: 25000,
          isStartingPrice: false,
          complexityScore: 1.5,
          complexityClass: 'ringan',
          baseDurationMin: 10,
          isActive: false,
          sortOrder: 9,
        ),
      ],
    );

Future<void> _pumpScreen(
  WidgetTester tester, {
  required PartnerCatalogRepository repo,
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
        authUserProvider.overrideWith((_) => Stream.value(_owner)),
        partnerCatalogRepositoryProvider.overrideWithValue(repo),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const ServiceManagementScreen(),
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

  setUp(() {
    repo = _MockCatalogRepo();
    when(() => repo.watchServicesBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard()));
  });

  testWidgets('filters by group, validates priceMax, and saves new Fuzzy rumit service',
      (tester) async {
    when(
      () => repo.upsertService(
        tenantId: _tenantId,
        serviceGroup: 'Coloring',
        name: 'Fashion Color',
        description: any(named: 'description'),
        price: 200000,
        priceMax: 350000,
        isStartingPrice: true,
        complexityScore: 8.5,
        complexityClass: 'rumit',
        baseDurationMin: 90,
        sortOrder: 10,
      ),
    ).thenAnswer((_) async => '33333333-3333-4333-8333-333333330150');

    await _pumpScreen(tester, repo: repo);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Cut Only'), findsOneWidget);
    expect(find.text('Hair Mask'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sm_group_chip_Treatment')));
    await tester.pump();
    expect(find.text('Cut Only'), findsNothing);
    expect(find.text('Hair Mask'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sm_group_chip_all')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('sm_add_service_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(find.byKey(const Key('sm_name_field')), 'Fashion Color');
    await tester.enterText(find.byKey(const Key('sm_group_field')), 'Coloring');
    await tester.enterText(find.byKey(const Key('sm_price_field')), '200000');
    await tester.enterText(find.byKey(const Key('sm_price_max_field')), '100000');

    final saveBtn = find.byKey(const Key('sm_save_btn'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    expect(
      find.text('Harga maksimum harus lebih besar atau sama dengan harga dasar.'),
      findsOneWidget,
    );

    final maxField = find.byKey(const Key('sm_price_max_field'));
    await tester.ensureVisible(maxField);
    await tester.enterText(maxField, '350000');

    final startingSwitch = find.byKey(const Key('sm_starting_switch'));
    await tester.ensureVisible(startingSwitch);
    await tester.tap(startingSwitch);
    await tester.pump();

    final rumitChip = find.byKey(const Key('sm_class_rumit'));
    await tester.ensureVisible(rumitChip);
    await tester.tap(rumitChip);
    await tester.pump();

    final durField = find.byKey(const Key('sm_duration_field'));
    await tester.ensureVisible(durField);
    await tester.enterText(durField, '90');

    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => repo.upsertService(
        tenantId: _tenantId,
        serviceGroup: 'Coloring',
        name: 'Fashion Color',
        description: any(named: 'description'),
        price: 200000,
        priceMax: 350000,
        isStartingPrice: true,
        complexityScore: 8.5,
        complexityClass: 'rumit',
        baseDurationMin: 90,
        sortOrder: 10,
      ),
    ).called(1);
  });

  testWidgets('archive shows last-service error, archive tab restores, and renders at 1.4x',
      (tester) async {
    when(() => repo.watchServicesBoard(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleBoard(isRealtimeConnected: false)));
    when(() => repo.setServiceActive(serviceId: _svc1Id, isActive: false))
        .thenThrow(const PostgrestException(message: 'cannot_archive_last_service', code: 'P0001'));
    when(() => repo.setServiceActive(serviceId: _svcArchivedId, isActive: true))
        .thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(find.text('TERJEDA'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final archiveBtn = find.byKey(const Key('sm_archive_btn_$_svc1Id'));
    await tester.ensureVisible(archiveBtn);
    await tester.tap(archiveBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('sm_confirm_archive_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('Minimal satu layanan aktif harus tetap tersedia agar toko bisa menerima booking.'),
      findsOneWidget,
    );
    // Let the error SnackBar auto-dismiss so it does not cover the archive tab action button.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));

    final archiveTab = find.byKey(const Key('sm_tab_archived'));
    await tester.ensureVisible(archiveTab);
    await tester.tap(archiveTab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final restoreBtn = find.byKey(const Key('sm_restore_btn_$_svcArchivedId'));
    await tester.ensureVisible(restoreBtn);
    await tester.tap(restoreBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    verify(() => repo.setServiceActive(serviceId: _svcArchivedId, isActive: true)).called(1);

    await tester.tap(find.byKey(const Key('sm_add_service_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('disables archive button for last active service and merges shop group chips',
      (tester) async {
    when(() => repo.watchServicesBoard(_tenantId)).thenAnswer(
      (_) => Stream.value(
        const PartnerServicesBoard(
          tenantIsActive: true,
          isRealtimeConnected: true,
          services: [
            PartnerServiceItem(
              id: _svc1Id,
              tenantId: _tenantId,
              serviceGroup: 'Anak & Pangkas',
              name: 'Hanya Cukur',
              price: 30000,
              isStartingPrice: false,
              complexityScore: 2.5,
              complexityClass: 'ringan',
              baseDurationMin: 25,
              isActive: true,
              sortOrder: 1,
            ),
          ],
        ),
      ),
    );

    await _pumpScreen(tester, repo: repo);
    final archiveBtn =
        tester.widget<OutlinedButton>(find.byKey(const Key('sm_archive_btn_$_svc1Id')));
    expect(archiveBtn.onPressed, isNull);
    expect(
      find.text('Minimal satu layanan aktif wajib tersedia agar toko bisa menerima booking.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('sm_add_service_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(ActionChip, 'Anak & Pangkas'), findsOneWidget);
  });
}
