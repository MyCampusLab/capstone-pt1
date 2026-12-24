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
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/bookings/data/customer_bookings_repository.dart';
import 'package:geges_smartbarber/features/bookings/presentation/providers/bookings_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/notifications/data/notifications_repository.dart';
import 'package:geges_smartbarber/features/notifications/domain/app_notification.dart';
import 'package:geges_smartbarber/features/notifications/presentation/providers/notifications_providers.dart';
import 'package:geges_smartbarber/features/partnership/data/kyc_document_picker_service.dart';
import 'package:geges_smartbarber/features/partnership/data/partnership_repository.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/partnership/presentation/providers/partnership_providers.dart';
import 'package:geges_smartbarber/features/profile/data/profile_repository.dart';
import 'package:geges_smartbarber/features/profile/domain/profile_models.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _MockBookingsRepository extends Mock implements CustomerBookingsRepository {}

class _MockNotificationsRepository extends Mock implements NotificationsRepository {}

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockPartnershipRepository extends Mock implements PartnershipRepository {}

class _MockKycPicker extends Mock implements KycDocumentPickerService {}

class _FakeTenantAppRequest extends Fake implements TenantApplicationRequest {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

const _customer = AuthUser(
  id: 'cust-1',
  email: 'pelanggan@example.test',
  fullName: 'Raka Pratama',
  phone: '081234567890',
  role: UserRole.customer,
  isSuspended: false,
);

const _sampleShop = Barbershop(
  id: '11111111-1111-4111-8111-111111111101',
  slug: 'febrian-barbershop',
  name: 'Febrian Barbershop',
  ownerName: 'Hanifan Qalbin Prasetyo',
  address: 'Jl. Pala Raya, Kab. Tegal',
  phone: '0878-9690-3760',
  openTime: '09:00',
  closeTime: '21:00',
  chairsCount: 4,
  washChairsCount: 1,
  hasCashierDesk: true,
  barberSelectionFee: 0,
  isOpen: true,
  isActive: true,
);

final Uint8List _samplePdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 sample'));

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required String initialRoute,
  _MockNotificationsRepository? notificationsRepo,
  _MockProfileRepository? profileRepo,
  _MockPartnershipRepository? partnershipRepo,
  _MockKycPicker? kycPicker,
  List<Barbershop> shops = const [],
  Set<String> favorites = const {},
  Uri? supportWaUri,
  double textScale = 1.0,
  AuthUser authUser = _customer,
  Locale initialLocale = const Locale('id'),
  bool isOffline = false,
  bool localePendingSync = false,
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
  when(authRepo.currentUser).thenAnswer((_) async => authUser);
  when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(authUser));

  final discoveryRepo = _MockDiscoveryRepository();
  when(discoveryRepo.fetchBarbershops).thenAnswer((_) async => shops);
  when(discoveryRepo.fetchPromoBanners).thenAnswer((_) async => const []);
  when(() => discoveryRepo.fetchFavoriteTenantIds(any())).thenAnswer((_) async => favorites);
  when(() => discoveryRepo.watchActiveTicket(any())).thenAnswer((_) => Stream.value(null));
  when(() => discoveryRepo.watchUnreadNotificationsCount(any()))
      .thenAnswer((_) => Stream.value(0));

  final bookingsRepo = _MockBookingsRepository();
  when(() => bookingsRepo.watchMyBookings(any())).thenAnswer((_) => Stream.value(const []));

  final nRepo = notificationsRepo ?? _MockNotificationsRepository();
  final pRepo = profileRepo ?? _MockProfileRepository();
  final mRepo = partnershipRepo ?? _MockPartnershipRepository();

  when(() => pRepo.fetchProfile(any())).thenAnswer(
    (_) async => CustomerProfileData(
      id: authUser.id,
      email: authUser.email ?? 'pelanggan@example.test',
      fullName: authUser.fullName,
      phone: authUser.phone ?? '081234567890',
      preferredLocale: authUser.preferredLocale ?? 'id',
    ),
  );

  final container = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(AppFlavor.customer),
      appLocaleProvider.overrideWith((ref) => initialLocale),
      localePendingSyncProvider.overrideWithValue(localePendingSync),
      isOfflineProvider.overrideWith((ref) => Stream.value(isOffline)),
      authRepositoryProvider.overrideWithValue(authRepo),
      onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
      splashDelayProvider.overrideWithValue(Duration.zero),
      customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
      customerBookingsRepositoryProvider.overrideWithValue(bookingsRepo),
      notificationsRepositoryProvider.overrideWithValue(nRepo),
      profileRepositoryProvider.overrideWithValue(pRepo),
      partnershipRepositoryProvider.overrideWithValue(mRepo),
      kycDocumentPickerServiceProvider.overrideWithValue(kycPicker ?? _MockKycPicker()),
      supportWhatsAppUriProvider.overrideWithValue(supportWaUri),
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
  container.read(appRouterProvider).go(initialRoute);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeTenantAppRequest());
  });

  testWidgets('NotificationsScreen shows unread dot and marks all read', (tester) async {
    final repo = _MockNotificationsRepository();
    final unread = AppNotification(
      id: 'n-1',
      userId: 'cust-1',
      category: NotificationCategory.payment,
      title: 'Pembayaran Lunas',
      body: 'Tiket S-01 sudah dikonfirmasi.',
      isRead: false,
      createdAt: DateTime.utc(2026, 12, 20, 4),
    );
    when(() => repo.watchNotifications('cust-1')).thenAnswer((_) => Stream.value([unread]));
    when(() => repo.markAllAsRead('cust-1')).thenAnswer((_) async {});

    await _pumpApp(
      tester,
      initialRoute: AppRoutes.notifications,
      notificationsRepo: repo,
      textScale: 1.4,
    );
    expect(find.byKey(const Key('notification_unread_dot_n-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('notifications_mark_all_btn')));
    await tester.pumpAndSettle();
    verify(() => repo.markAllAsRead('cust-1')).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SpecialOrdersScreen renders live list and navigates to registration',
      (tester) async {
    final mRepo = _MockPartnershipRepository();
    final app = TenantApplication(
      id: 'app-list-1',
      applicantUserId: 'cust-1',
      businessName: 'Barbershop Jaya Tegal',
      ownerName: 'Raka Pratama',
      ownerEmail: 'owner@jaya.id',
      ownerPhone: '081234567890',
      address: 'Jl. Diponegoro 1',
      packageCode: TenantPackageCode.freePartner,
      packagePrice: 0,
      status: TenantApplicationStatus.pending,
      createdAt: DateTime.utc(2026, 12, 20, 4),
    );
    when(() => mRepo.watchMyApplications('cust-1')).thenAnswer((_) => Stream.value([app]));

    await _pumpApp(
      tester,
      initialRoute: AppRoutes.specialOrders,
      partnershipRepo: mRepo,
      textScale: 1.4,
    );
    expect(find.text('Barbershop Jaya Tegal'), findsOneWidget);
    expect(find.byKey(const Key('special_orders_register_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProfileScreen toggles locale ID/EN and EditProfile saves updates', (tester) async {
    final profileRepo = _MockProfileRepository();
    when(() => profileRepo.updatePreferredLocale(userId: 'cust-1', locale: 'en'))
        .thenAnswer((_) async {});
    when(
      () => profileRepo.updateProfile(
        userId: 'cust-1',
        fullName: 'Raka Baru',
        phone: '08999999999',
      ),
    ).thenAnswer(
      (_) async => const CustomerProfileData(
        id: 'cust-1',
        email: 'pelanggan@example.test',
        fullName: 'Raka Baru',
        phone: '08999999999',
      ),
    );

    final container = await _pumpApp(
      tester,
      initialRoute: AppRoutes.profile,
      profileRepo: profileRepo,
      textScale: 1.4,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('profile_menu_language')),
      200,
      scrollable: find
          .descendant(of: find.byKey(const Key('profile_scroll_list')), matching: find.byType(Scrollable))
          .first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('profile_menu_language'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile_menu_language')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('locale_option_en')));
    await tester.pumpAndSettle();
    expect(container.read(appLocaleProvider)?.languageCode, 'en');
    verify(() => profileRepo.updatePreferredLocale(userId: 'cust-1', locale: 'en')).called(1);
    expect(find.text('Profile'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Preferences & Account'), findsOneWidget);
    expect(find.text('About & Help'), findsOneWidget);
    expect(find.text('Queue History'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('profile_sign_out_button')),
      200,
      scrollable: find
          .descendant(of: find.byKey(const Key('profile_scroll_list')), matching: find.byType(Scrollable))
          .first,
    );
    expect(find.text('Sign Out'), findsOneWidget);

    // EditProfileScreen
    unawaited(container.read(appRouterProvider).push(AppRoutes.editProfile));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('edit_profile_name_field')), 'Raka Baru');
    await tester.enterText(find.byKey(const Key('edit_profile_phone_field')), '08999999999');
    await tester.tap(find.byKey(const Key('edit_profile_save_btn')));
    await tester.pumpAndSettle();
    verify(
      () => profileRepo.updateProfile(
        userId: 'cust-1',
        fullName: 'Raka Baru',
        phone: '08999999999',
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppRatingScreen submits 5 stars and FavoriteBarbershopsScreen renders card',
      (tester) async {
    final profileRepo = _MockProfileRepository();
    when(
      () => profileRepo.submitAppRating(
        userId: 'cust-1',
        stars: 5,
        feedback: 'Cepat dan rapi',
      ),
    ).thenAnswer((_) async {});

    final container = await _pumpApp(
      tester,
      initialRoute: AppRoutes.appRating,
      profileRepo: profileRepo,
      shops: const [_sampleShop],
      favorites: const {'11111111-1111-4111-8111-111111111101'},
    );
    await tester.tap(find.byKey(const Key('app_rating_star_5')));
    await tester.enterText(find.byKey(const Key('app_rating_feedback_field')), 'Cepat dan rapi');
    await tester.tap(find.byKey(const Key('app_rating_submit_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Terima Kasih!'), findsOneWidget);
    verify(
      () => profileRepo.submitAppRating(
        userId: 'cust-1',
        stars: 5,
        feedback: 'Cepat dan rapi',
      ),
    ).called(1);

    container.read(appRouterProvider).go(AppRoutes.favorites);
    await tester.pumpAndSettle();
    expect(find.text('Febrian Barbershop'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TenantOrderDetailScreen shows safe activation guide without temp password',
      (tester) async {
    final mRepo = _MockPartnershipRepository();
    final approvedApp = TenantApplication(
      id: 'app-1',
      applicantUserId: 'cust-1',
      businessName: 'Studio Keren Tegal',
      ownerName: 'Raka Pratama',
      ownerEmail: 'owner@studiokeren.id',
      ownerPhone: '081234567890',
      address: 'Jl. Merdeka 10, Tegal',
      packageCode: TenantPackageCode.freePartner,
      packagePrice: 0,
      status: TenantApplicationStatus.approved,
      createdAt: DateTime.utc(2026, 12, 20, 4),
    );
    when(() => mRepo.watchApplicationById('app-1')).thenAnswer((_) => Stream.value(approvedApp));

    await _pumpApp(
      tester,
      initialRoute: AppRoutes.specialOrderDetailPath('app-1'),
      partnershipRepo: mRepo,
      supportWaUri: Uri.parse('https://wa.me/628111222333'),
    );

    expect(find.text('Aktivasi Login Admin Mitra'), findsOneWidget);
    expect(find.textContaining('Lupa Password'), findsOneWidget);
    expect(find.byKey(const Key('tenant_order_support_wa_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TenantRegistrationScreen 3-step wizard submits KYC PDF and package',
      (tester) async {
    final mRepo = _MockPartnershipRepository();
    final picker = _MockKycPicker();
    final created = TenantApplication(
      id: 'app-created',
      applicantUserId: 'cust-1',
      businessName: 'Gaya Barber Tegal',
      ownerName: 'Raka Pratama',
      ownerEmail: 'pelanggan@example.test',
      ownerPhone: '081234567890',
      address: 'Jl. Ahmad Yani No. 5, Tegal',
      packageCode: TenantPackageCode.monthly,
      packagePrice: 99000,
      status: TenantApplicationStatus.pending,
      createdAt: DateTime.utc(2026, 12, 20, 4),
    );
    when(picker.pickDocument).thenAnswer(
      (_) async => PickedKycDocument(
        bytes: _samplePdfBytes,
        fileName: 'nib_toko.pdf',
        extension: 'pdf',
        mimeType: 'application/pdf',
      ),
    );
    when(() => mRepo.submitApplication(any())).thenAnswer((_) async => created);
    when(() => mRepo.watchApplicationById('app-created'))
        .thenAnswer((_) => Stream.value(created));

    await _pumpApp(
      tester,
      initialRoute: AppRoutes.tenantRegistration,
      partnershipRepo: mRepo,
      kycPicker: picker,
    );

    // Step 0: Business info
    expect(find.text('Lanjut'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('reg_business_name')), 'Gaya Barber Tegal');
    await tester.enterText(find.byKey(const Key('reg_address')), 'Jl. Ahmad Yani No. 5, Tegal');
    await tester.tap(find.byKey(const Key('tenant_reg_cta_btn')));
    await tester.pumpAndSettle();

    // Step 1: Doc & terms
    expect(find.text('Lanjut'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reg_business_doc_card')));
    await tester.pumpAndSettle();
    expect(find.textContaining('nib_toko.pdf'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reg_terms_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tenant_reg_cta_btn')));
    await tester.pumpAndSettle();

    // Step 2: Select Monthly package & submit
    expect(find.text('Kirim Pengajuan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reg_pkg_monthly')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tenant_reg_cta_btn')));
    await tester.pumpAndSettle();

    verify(() => mRepo.submitApplication(any())).called(1);
    expect(find.text('Detail Pengajuan Mitra'), findsOneWidget);
    expect(find.text('Gaya Barber Tegal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AuthUser preferredLocale=en hydrates appLocaleProvider and localizes UI',
      (tester) async {
    const enCustomer = AuthUser(
      id: 'cust-en',
      email: 'english@example.test',
      fullName: 'Raka English',
      phone: '081234567890',
      role: UserRole.customer,
      isSuspended: false,
      preferredLocale: 'en',
    );
    final container = await _pumpApp(
      tester,
      initialRoute: AppRoutes.profile,
      authUser: enCustomer,
    );
    expect(container.read(appLocaleProvider)?.languageCode, 'en');
    expect(find.text('Profile'), findsWidgets);
    expect(find.text('Home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Offline null preferredLocale preserves cached en locale and English banner',
      (tester) async {
    const nullLocaleUser = AuthUser(
      id: 'cust-offline',
      email: 'offline@example.test',
      fullName: 'Raka Offline',
      phone: '081234567890',
      role: UserRole.customer,
      isSuspended: false,
    );
    final offlineContainer = await _pumpApp(
      tester,
      initialRoute: AppRoutes.profile,
      authUser: nullLocaleUser,
      initialLocale: const Locale('en'),
      isOffline: true,
    );
    expect(offlineContainer.read(appLocaleProvider)?.languageCode, 'en');
    expect(find.text('Offline — Queue updates paused'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pending locale sync preserves cached en locale against server id value',
      (tester) async {
    const serverIdUser = AuthUser(
      id: 'cust-pending',
      email: 'pending@example.test',
      fullName: 'Raka Pending',
      phone: '081234567890',
      role: UserRole.customer,
      isSuspended: false,
      preferredLocale: 'id',
    );
    final pendingContainer = await _pumpApp(
      tester,
      initialRoute: AppRoutes.profile,
      authUser: serverIdUser,
      initialLocale: const Locale('en'),
      localePendingSync: true,
    );
    expect(pendingContainer.read(appLocaleProvider)?.languageCode, 'en');
    expect(find.text('Profile'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ProfileScreen removes PELANGGAN badge, shows grouped sections, and stays overflow-free at 360x780 with 1.4x textScale',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpApp(tester, initialRoute: AppRoutes.profile);
    await tester.pumpAndSettle();

    expect(find.text('PELANGGAN'), findsNothing);
    expect(find.text('Aktivitas'), findsOneWidget);
    expect(find.text('Preferensi & Akun'), findsOneWidget);

    final listScroll = find
        .descendant(
          of: find.byKey(const Key('profile_scroll_list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Tentang & Bantuan'),
      250,
      scrollable: listScroll,
    );
    expect(find.text('Tentang & Bantuan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
