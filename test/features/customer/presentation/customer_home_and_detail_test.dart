import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/onboarding_illustration.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/domain/location_state.dart';
import 'package:geges_smartbarber/features/customer/domain/promo_banner.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/active_ticket_banner.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/barbershop_card.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockDiscoveryRepository extends Mock implements CustomerDiscoveryRepository {}

class _SeenOnboardingStorage implements OnboardingStorage {
  @override
  Future<bool> hasSeenOnboarding() async => true;

  @override
  Future<void> markOnboardingSeen() async {}
}

final _fixedNow = DateTime.utc(2026, 12, 20, 3); // Sunday 10:00 WIB

const _customer = AuthUser(
  id: 'cust-1',
  email: 'pelanggan@example.test',
  fullName: 'Raka Pratama',
  role: UserRole.customer,
  isSuspended: false,
);

const _febrianServices = [
  BarbershopService(
    id: 'svc-trim',
    tenantId: 't-febrian',
    serviceGroup: 'Haircut',
    name: 'Trim & Shav',
    price: 5000,
    priceMax: 15000,
    isStartingPrice: false,
    complexityScore: 1.2,
    complexityClass: 'ringan',
    baseDurationMin: 10,
    isActive: true,
    sortOrder: 1,
  ),
  BarbershopService(
    id: 'svc-cut',
    tenantId: 't-febrian',
    serviceGroup: 'Haircut',
    name: 'Cut Only',
    price: 40000,
    isStartingPrice: false,
    complexityScore: 2.5,
    complexityClass: 'ringan',
    baseDurationMin: 20,
    isActive: true,
    sortOrder: 2,
    barberOverrides: [
      BarberPriceOverride(
        barberId: 'b-febrian',
        barberName: 'Febrian (Febri)',
        serviceId: 'svc-cut',
        price: 45000,
      ),
    ],
  ),
  BarbershopService(
    id: 'svc-keratin',
    tenantId: 't-febrian',
    serviceGroup: 'Treatment',
    name: 'Keratin',
    price: 230000,
    priceMax: 350000,
    isStartingPrice: false,
    complexityScore: 9.5,
    complexityClass: 'rumit',
    baseDurationMin: 80,
    isActive: true,
    sortOrder: 3,
  ),
  BarbershopService(
    id: 'svc-ch',
    tenantId: 't-febrian',
    serviceGroup: 'Treatment',
    name: 'Hair Mask Scalp',
    price: 50000,
    isStartingPrice: true,
    complexityScore: 5.5,
    complexityClass: 'sedang',
    baseDurationMin: 40,
    isActive: true,
    sortOrder: 4,
  ),
  BarbershopService(
    id: 'svc-wash',
    tenantId: 't-febrian',
    serviceGroup: 'Haircut',
    name: 'Wash & Styling',
    price: 20000,
    isStartingPrice: false,
    complexityScore: 1.5,
    complexityClass: 'ringan',
    baseDurationMin: 15,
    isActive: true,
    sortOrder: 5,
  ),
];

const _febrianShop = Barbershop(
  id: 't-febrian',
  slug: 'febrian-barbershop',
  name: 'Febrian Barbershop',
  ownerName: 'Hanifan Qalbin Prasetyo',
  address: 'Jl. Pala Raya, Mejasem Barat, Kab. Tegal',
  phone: '0878-9690-3760',
  instagramHandle: '@febrianbarbershop',
  // Malicious Instagram URL must be rejected and fall back to sanitized handle.
  socialLinks: {
    'whatsapp': 'https://wa.me/6287896903760',
    'instagram': 'https://evil.example/fake',
  },
  openTime: '09:00',
  closeTime: '21:00',
  chairsCount: 4,
  washChairsCount: 1,
  hasCashierDesk: true,
  barberSelectionFee: 0,
  isOpen: true,
  isActive: true,
  latitude: -6.8800,
  longitude: 109.1500,
  services: _febrianServices,
);

const _rrShopClosed = Barbershop(
  id: 't-rr',
  slug: 'rr-barber-studio',
  name: 'RR Barber Studio',
  ownerName: 'Riyanto',
  address: 'Jl. Projosumarto 1, Kaladawa, Kab. Tegal',
  phone: '0882-2632-3086',
  openTime: '10:00',
  closeTime: '21:00',
  chairsCount: 2,
  washChairsCount: 1,
  hasCashierDesk: true,
  defaultOffDay: 'monday',
  barberSelectionFee: 0,
  isOpen: false,
  isActive: true,
  latitude: -6.8694,
  longitude: 109.1402,
  services: [
    BarbershopService(
      id: 'svc-rr-reg',
      tenantId: 't-rr',
      serviceGroup: 'Hair Cut',
      name: 'Reguler Haircut',
      price: 30000,
      isStartingPrice: false,
      complexityScore: 2.5,
      complexityClass: 'ringan',
      baseDurationMin: 20,
      isActive: true,
      sortOrder: 1,
    ),
    BarbershopService(
      id: 'svc-rr-ch',
      tenantId: 't-rr',
      serviceGroup: 'Hair Cut',
      name: 'CH + Masker',
      price: 50000,
      isStartingPrice: true,
      complexityScore: 6,
      complexityClass: 'sedang',
      baseDurationMin: 45,
      isActive: true,
      sortOrder: 2,
    ),
  ],
);

final _activeTicket = ActiveTicket(
  id: 'q-101',
  tenantId: 't-febrian',
  tenantName: 'Febrian Barbershop',
  ticketNumber: 'S-01',
  status: 'checked_in',
  barberName: 'Febrian (Febri)',
  chairNumber: 1,
  serviceName: 'Cut Only',
  estimatedDuration: 25,
  estimatedStartTime: _fixedNow.add(const Duration(minutes: 5)), // within H-10
);

const _promos = [
  PromoBanner(
    id: 'p-1',
    tenantId: 't-febrian',
    title: 'Promo Akhir Pekan',
    subtitle: 'Diskon perawatan rambut pilihan.',
    imageUrl: '',
    sortOrder: 1,
  ),
  PromoBanner(
    id: 'p-2',
    tenantId: 't-rr',
    title: 'Booking Tanpa Antre',
    subtitle: 'Datang pas giliranmu dengan QR Check-in.',
    imageUrl: '',
    sortOrder: 2,
  ),
];

void _usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625; // ~411x914 dp
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _scrollHomeUntilVisible(WidgetTester tester, Finder target) {
  final homeScrollable = find.descendant(
    of: find.byKey(const Key('home_list_view')),
    matching: find.byType(Scrollable),
  ).first;
  return tester.scrollUntilVisible(target, 300, scrollable: homeScrollable);
}

Future<void> _scrollDetailTabUntilVisible(
  WidgetTester tester,
  String storageKey,
  Finder target,
) {
  final tabScrollable = find.descendant(
    of: find.byKey(PageStorageKey<String>(storageKey)),
    matching: find.byType(Scrollable),
  ).first;
  return tester.scrollUntilVisible(target, 250, scrollable: tabScrollable);
}

Widget _buildApp({
  required AuthRepository authRepo,
  required CustomerDiscoveryRepository discoveryRepo,
  LocationService? locationService,
  Future<bool> Function(Uri)? urlLauncher,
}) =>
    ProviderScope(
      overrides: [
        appFlavorProvider.overrideWithValue(AppFlavor.customer),
        authRepositoryProvider.overrideWithValue(authRepo),
        onboardingStorageProvider.overrideWithValue(_SeenOnboardingStorage()),
        splashDelayProvider.overrideWithValue(Duration.zero),
        isOfflineProvider.overrideWith((ref) => Stream.value(false)),
        customerDiscoveryRepositoryProvider.overrideWithValue(discoveryRepo),
        locationServiceProvider.overrideWithValue(
          locationService ??
              const NoopLocationService(
                fallback: CustomerLocation(
                  label: 'Kab. Tegal, Jawa Tengah',
                  latitude: -6.8694,
                  longitude: 109.1402,
                ),
              ),
        ),
        clockNowProvider.overrideWithValue(() => _fixedNow),
        if (urlLauncher != null)
          externalUrlLauncherProvider.overrideWithValue(urlLauncher),
      ],
      child: const GegesSmartBarberApp(),
    );

void main() {
  late _MockAuthRepository authRepo;
  late _MockDiscoveryRepository discoveryRepo;

  setUp(() {
    authRepo = _MockAuthRepository();
    discoveryRepo = _MockDiscoveryRepository();

    when(() => authRepo.authStateChanges()).thenAnswer((_) => Stream.value(_customer));
    when(() => authRepo.signOut()).thenAnswer((_) async {});
    when(() => discoveryRepo.fetchBarbershops())
        .thenAnswer((_) async => const [_febrianShop, _rrShopClosed]);
    when(() => discoveryRepo.fetchPromoBanners()).thenAnswer((_) async => _promos);
    when(() => discoveryRepo.fetchFavoriteTenantIds(_customer.id))
        .thenAnswer((_) async => const <String>{});
    when(() => discoveryRepo.watchActiveTicket(_customer.id))
        .thenAnswer((_) => Stream.value(_activeTicket));
    when(() => discoveryRepo.watchUnreadNotificationsCount(_customer.id))
        .thenAnswer((_) => Stream.value(12));
    when(() => discoveryRepo.fetchBarbershopDetail(_febrianShop.id)).thenAnswer(
      (_) async => const BarbershopDetail(
        barbershop: _febrianShop,
        services: _febrianServices,
        gallery: [
          GalleryPhoto(
            id: 'g-1',
            tenantId: 't-febrian',
            storagePath: '',
            imageUrl: '',
            caption: 'Fade Rapi',
            sortOrder: 1,
          ),
        ],
        activeBarbersCount: 3,
      ),
    );
    when(() => discoveryRepo.fetchBarbershopDetail(_rrShopClosed.id)).thenAnswer(
      (_) async => BarbershopDetail(
        barbershop: _rrShopClosed,
        services: _rrShopClosed.services,
        gallery: const [],
        activeBarbersCount: 1,
      ),
    );
  });

  group('CustomerShellScreen & HomeScreen', () {
    testWidgets(
      'renders 3-tab shell, GPS, 9+ badge, active ticket banner, promos, nearest sort, +1 chip, and logout confirm',
      (tester) async {
        _usePhoneViewport(tester);
        await tester.pumpWidget(
          _buildApp(authRepo: authRepo, discoveryRepo: discoveryRepo),
        );
        await tester.pumpAndSettle();

        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Antrean'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);
        expect(find.text('Kab. Tegal, Jawa Tengah'), findsOneWidget);
        expect(find.text('9+'), findsOneWidget);
        expect(find.text('TIKET'), findsOneWidget);
        expect(find.text('S-01'), findsOneWidget);
        expect(find.text('WAKTUNYA CHECK-IN'), findsOneWidget);
        expect(find.text('QR Check-in'), findsOneWidget);
        expect(find.byKey(const Key('promo_dot_0')), findsOneWidget);
        expect(find.byKey(const Key('promo_dot_1')), findsOneWidget);
        expect(find.text('Barbershop\ndi dekatmu'), findsOneWidget);

        // RR Barber Studio is closer to the mocked GPS coordinate so appears before Febrian.
        final rrCard = find.byKey(const Key('barbershop_card_rr-barber-studio'));
        final febrianCard = find.byKey(const Key('barbershop_card_febrian-barbershop'));
        await _scrollHomeUntilVisible(tester, rrCard);
        final rrY = tester.getTopLeft(rrCard).dy;
        await _scrollHomeUntilVisible(tester, febrianCard);
        final febrianY = tester.getTopLeft(febrianCard).dy;
        expect(rrY, lessThan(febrianY));
        expect(find.descendant(of: febrianCard, matching: find.text('+1 lainnya')), findsOneWidget);

        // Closed shop CTA is disabled.
        await _scrollHomeUntilVisible(tester, rrCard);
        final rrButton = tester.widget<ElevatedButton>(
          find.descendant(of: rrCard, matching: find.byType(ElevatedButton)),
        );
        expect(rrButton.onPressed, isNull);
        expect(find.descendant(of: rrCard, matching: find.text('Tutup')), findsOneWidget);

        // Switch to Antrean tab, then Profil tab and verify logout Cancel & Confirm.
        await tester.tap(find.text('Antrean'));
        await tester.pumpAndSettle();
        expect(find.text('Antrean Saya'), findsOneWidget);

        await tester.tap(find.text('Profil'));
        await tester.pumpAndSettle();
        expect(find.text('Raka Pratama'), findsOneWidget);

        final profileScroll = find
            .descendant(
              of: find.byKey(const Key('profile_scroll_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_sign_out_button')),
          250,
          scrollable: profileScroll,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('profile_sign_out_button')));
        await tester.pumpAndSettle();
        expect(find.text('Keluar dari Akun?'), findsOneWidget);
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        verifyNever(() => authRepo.signOut());

        await tester.tap(find.byKey(const Key('profile_sign_out_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AppModalDialog),
            matching: find.text('Keluar'),
          ),
        );
        await tester.pumpAndSettle();
        verify(() => authRepo.signOut()).called(1);
      },
    );

    testWidgets('auto-collapses PromoCarousel when empty and filters via 100ms debounced search', (tester) async {
      _usePhoneViewport(tester);
      when(() => discoveryRepo.fetchPromoBanners()).thenAnswer((_) async => const []);
      when(() => discoveryRepo.watchActiveTicket(_customer.id))
          .thenAnswer((_) => Stream.value(null));
      when(() => discoveryRepo.watchUnreadNotificationsCount(_customer.id))
          .thenAnswer((_) => Stream.value(0));

      await tester.pumpWidget(
        _buildApp(authRepo: authRepo, discoveryRepo: discoveryRepo),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('promo_dot_0')), findsNothing);
      expect(find.byKey(const Key('home_notif_badge')), findsNothing);
      expect(find.byKey(const Key('home_active_ticket_banner')), findsNothing);

      // Search by service name "Keratin"
      await tester.enterText(find.byKey(const Key('home_search_field')), 'Keratin');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();

      expect(find.text('Ditemukan 1 hasil'), findsOneWidget);
      expect(find.byKey(const Key('barbershop_card_febrian-barbershop')), findsOneWidget);
      expect(find.byKey(const Key('barbershop_card_rr-barber-studio')), findsNothing);

      // Search with no match
      await tester.enterText(find.byKey(const Key('home_search_field')), 'tidakada');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(find.text('Hasil Tidak Ditemukan'), findsOneWidget);
    });

    testWidgets('shows skeletons while loading and retries on error', (tester) async {
      _usePhoneViewport(tester);
      final completer = Completer<List<Barbershop>>();
      var calls = 0;
      when(() => discoveryRepo.fetchBarbershops()).thenAnswer((_) {
        calls++;
        if (calls == 1) return completer.future;
        return Future.value(const [_febrianShop]);
      });
      when(() => discoveryRepo.fetchPromoBanners()).thenAnswer((_) async => const []);
      when(() => discoveryRepo.watchActiveTicket(_customer.id))
          .thenAnswer((_) => Stream.value(null));

      await tester.pumpWidget(
        _buildApp(authRepo: authRepo, discoveryRepo: discoveryRepo),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(BarbershopCardSkeleton), findsNWidgets(2));

      completer.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Gagal memuat barbershop'), findsOneWidget);

      await tester.tap(find.text('Coba Lagi'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('barbershop_card_febrian-barbershop')), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('fails closed to splash when authUserProvider is loading on deep link', (tester) async {
      _usePhoneViewport(tester);
      final authStream = StreamController<AuthUser?>();
      addTearDown(authStream.close);
      when(() => authRepo.authStateChanges()).thenAnswer((_) => authStream.stream);

      await tester.pumpWidget(
        _buildApp(authRepo: authRepo, discoveryRepo: discoveryRepo),
      );
      await tester.pump();

      final router = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      ).read(appRouterProvider);
      unawaited(router.push(AppRoutes.home));
      await tester.pump();
      expect(find.byKey(const Key('home_list_view')), findsNothing);
    });
  });

  group('BarbershopDetailScreen', () {
    testWidgets(
      'displays Tentang (sanitized maps/WA/IG), Layanan (overrides/ranges/starting), Album (InteractiveViewer), and favorite rollback',
      (tester) async {
        _usePhoneViewport(tester);
        final launchedUris = <Uri>[];
        when(
          () => discoveryRepo.addFavorite(
            userId: _customer.id,
            tenantId: _febrianShop.id,
          ),
        ).thenAnswer((_) async => throw Exception('network down'));

        await tester.pumpWidget(
          _buildApp(
            authRepo: authRepo,
            discoveryRepo: discoveryRepo,
            urlLauncher: (uri) async {
              launchedUris.add(uri);
              return true;
            },
          ),
        );
        await tester.pumpAndSettle();

        final febrianCard = find.byKey(const Key('barbershop_card_febrian-barbershop'));
        final febrianTitle = find.descendant(
          of: febrianCard,
          matching: find.text('Febrian Barbershop'),
        );
        await _scrollHomeUntilVisible(tester, febrianTitle);
        await tester.ensureVisible(febrianTitle);
        await tester.pumpAndSettle();
        await tester.tap(febrianTitle);
        await tester.pumpAndSettle();

        expect(find.text('Tentang'), findsOneWidget);
        expect(find.text('Layanan'), findsOneWidget);
        expect(find.text('Album'), findsOneWidget);

        await tester.tap(find.byKey(const Key('detail_maps_button')));
        await tester.pumpAndSettle();
        expect(launchedUris.length, 1);
        expect(launchedUris.last.host, 'www.google.com');
        expect(launchedUris.last.path, startsWith('/maps'));

        final waBtn = find.byKey(const Key('detail_social_whatsapp'));
        await _scrollDetailTabUntilVisible(tester, 'detail_about', waBtn);
        await tester.drag(
          find.byKey(const PageStorageKey<String>('detail_about')),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
        await tester.tap(waBtn);
        await tester.pumpAndSettle();
        expect(launchedUris.length, 2);
        expect(launchedUris.last.toString(), 'https://wa.me/6287896903760');

        // Malicious social_links.instagram falls back safely to @febrianbarbershop.
        final igBtn = find.byKey(const Key('detail_social_instagram'));
        await tester.ensureVisible(igBtn);
        await tester.pumpAndSettle();
        await tester.tap(igBtn);
        await tester.pumpAndSettle();
        expect(launchedUris.length, 3);
        expect(launchedUris.last.toString(), 'https://instagram.com/febrianbarbershop');

        // Favorite rollback & SnackBar + reverted border heart icon when repository throws.
        await tester.tap(find.byKey(const Key('detail_favorite_button')));
        await tester.pumpAndSettle();
        verify(
          () => discoveryRepo.addFavorite(
            userId: _customer.id,
            tenantId: _febrianShop.id,
          ),
        ).called(1);
        expect(find.text('Gagal memperbarui favorit. Coba lagi.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('detail_favorite_button')),
            matching: find.byIcon(Icons.favorite_border_rounded),
          ),
          findsOneWidget,
        );

        // Layanan tab: range, starting price, and Febrian override
        await tester.tap(find.text('Layanan'));
        await tester.pumpAndSettle();
        expect(find.text('Rp 5.000 – Rp 15.000'), findsOneWidget);
        expect(
          find.text('Tarif khusus kapster: Febrian (Febri) Rp 45.000'),
          findsOneWidget,
        );
        await _scrollDetailTabUntilVisible(
          tester,
          'detail_services',
          find.text('Mulai Rp 50.000'),
        );
        expect(find.text('Mulai Rp 50.000'), findsOneWidget);

        // Album tab: InteractiveViewer modal with caption
        await tester.tap(find.text('Album'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('album_tile_0')));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.text('Fade Rapi'), findsWidgets);
        await tester.tap(find.byKey(const Key('album_viewer_close')));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsNothing);
      },
    );

    testWidgets('displays Libur Rutin on Senin row and HARI INI on Minggu row for RR Barber Studio', (tester) async {
      _usePhoneViewport(tester);
      await tester.pumpWidget(
        _buildApp(authRepo: authRepo, discoveryRepo: discoveryRepo),
      );
      await tester.pumpAndSettle();

      final rrCard = find.byKey(const Key('barbershop_card_rr-barber-studio'));
      final rrTitle = find.descendant(
        of: rrCard,
        matching: find.text('RR Barber Studio'),
      );
      await _scrollHomeUntilVisible(tester, rrTitle);
      await tester.ensureVisible(rrTitle);
      await tester.pumpAndSettle();
      await tester.tap(rrTitle);
      await tester.pumpAndSettle();

      await _scrollDetailTabUntilVisible(tester, 'detail_about', find.text('Libur Rutin'));
      final seninRow = find.ancestor(of: find.text('Senin'), matching: find.byType(Row)).first;
      expect(find.descendant(of: seninRow, matching: find.text('Libur Rutin')), findsOneWidget);

      await _scrollDetailTabUntilVisible(tester, 'detail_about', find.text('HARI INI'));
      final mingguRow = find.ancestor(of: find.text('Minggu'), matching: find.byType(Row)).first;
      expect(find.descendant(of: mingguRow, matching: find.text('HARI INI')), findsOneWidget);

      final bookButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('detail_book_button')),
      );
      expect(bookButton.onPressed, isNull);
    });
  });

  group('Gelombang Desain 2 components', () {
    testWidgets('OnboardingIllustration renders all 6 customer and partner variants with distinct semantics', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Column(
              children: [
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.precisionQueue)),
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.partnerNetwork)),
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.smartDispatch)),
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.partnerQueueBoard)),
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.partnerCashierQris)),
                Expanded(child: OnboardingIllustration(variant: OnboardingArtVariant.partnerChairStopwatch)),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel(
          'Ilustrasi dial estimasi waktu Fuzzy Sugeno dan gunting cukur presisi',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Ilustrasi jaringan tiga mitra barbershop di Tegal dengan tiang cukur kuningan',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Ilustrasi konsol antrean tiga kursi mitra dengan indikator live hijau',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Ilustrasi meja kasir QRIS mitra dengan struk dan lencana verifikasi hijau',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Ilustrasi stopwatch kapster oktagon titanium dan grafik beban kerja seimbang',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Ilustrasi tiket antrean QR berperforasi dan penyeimbang beban tiga kursi Smart Dispatch',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('ActiveTicketBanner handles urgencies, tap, and 320px at 1.3x textScale without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var taps = 0;
      final urgencies = <(ActiveTicket, String, String)>[
        (
          ActiveTicket(
            id: 'q-wait',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-00',
            status: 'waiting',
            barberName: 'Febrian (Febri)',
            chairNumber: 1,
            serviceName: 'Cut Only',
            estimatedDuration: 20,
            estimatedStartTime: _fixedNow.add(const Duration(minutes: 20)),
          ),
          'BELUM BAYAR',
          'Bayar Sekarang',
        ),
        (
          ActiveTicket(
            id: 'q-verify',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-02',
            status: 'waiting',
            paymentStatus: 'proof_submitted',
            barberName: 'Febrian (Febri)',
            chairNumber: 2,
            serviceName: 'Cut Only',
            estimatedDuration: 25,
            estimatedStartTime: _fixedNow.add(const Duration(minutes: 25)),
          ),
          'MENUNGGU VERIFIKASI',
          'Lihat Detail',
        ),
        (
          ActiveTicket(
            id: 'q-cancel',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-03',
            status: 'cancellation_requested',
            barberName: 'Ferdi',
            chairNumber: 2,
            serviceName: 'Keratin',
            estimatedDuration: 80,
            estimatedStartTime: _fixedNow.add(const Duration(minutes: 30)),
          ),
          'MENUNGGU REFUND',
          'Lihat Detail',
        ),
        (
          ActiveTicket(
            id: 'q-up',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-04',
            status: 'checked_in',
            barberName: 'Ferdi',
            chairNumber: 2,
            serviceName: 'Cut Only',
            estimatedDuration: 20,
            estimatedStartTime: _fixedNow.add(const Duration(minutes: 40)),
          ),
          'CHECK-IN H-10',
          'QR Check-in',
        ),
        (
          _activeTicket,
          'WAKTUNYA CHECK-IN',
          'QR Check-in',
        ),
        (
          ActiveTicket(
            id: 'q-in',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-05',
            status: 'in_service',
            barberName: 'Febrian (Febri)',
            chairNumber: 1,
            serviceName: 'Cut Only',
            estimatedDuration: 20,
            estimatedStartTime: _fixedNow,
          ),
          'SEDANG DICUKUR',
          'QR Check-in',
        ),
        (
          ActiveTicket(
            id: 'q-hold',
            tenantId: 't-febrian',
            tenantName: 'Febrian Barbershop',
            ticketNumber: 'S-06',
            status: 'on_hold',
            barberName: 'Febrian (Febri)',
            chairNumber: 1,
            serviceName: 'Cut Only',
            estimatedDuration: 20,
            estimatedStartTime: _fixedNow.subtract(const Duration(minutes: 20)),
          ),
          'LAPOR KASIR',
          'QR Check-in',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in urgencies) ...[
                      ActiveTicketBanner(
                        ticket: entry.$1,
                        now: _fixedNow,
                        onTap: () => taps++,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final entry in urgencies) {
        expect(find.text(entry.$2), findsOneWidget);
        expect(find.text(entry.$3), findsWidgets);
      }

      await tester.tap(find.text('S-00'));
      await tester.pump();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BarbershopCard renders starting price, initials fallback, +1 chip, closed state, and fits 320px at 1.3x', (tester) async {
      tester.view.physicalSize = const Size(320, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var booked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BarbershopCard(
                      shop: _febrianShop,
                      isFavorite: true,
                      distanceKm: 1.4,
                      onTap: () {},
                      onBookTap: () => booked++,
                    ),
                    const SizedBox(height: 16),
                    BarbershopCard(
                      shop: _rrShopClosed,
                      isFavorite: false,
                      onTap: () {},
                      onBookTap: () => booked++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('FB'), findsOneWidget);
      expect(tester.widget<Text>(find.text('FB')).style?.decoration, TextDecoration.none);
      expect(find.text('Rp 5.000'), findsOneWidget);
      expect(find.text('+1 lainnya'), findsOneWidget);
      expect(find.text('1.4 km'), findsOneWidget);
      expect(find.text('Pesan Sekarang'), findsOneWidget);
      expect(find.text('Tutup'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Barbershop favorit')), findsOneWidget);

      await tester.tap(find.text('Pesan Sekarang'));
      await tester.pump();
      expect(booked, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'CustomerShellScreen dock stays overflow-free at 320x640 with 1.4x textScale and updates selected Semantics',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _buildApp(
            authRepo: authRepo,
            discoveryRepo: discoveryRepo,
          ),
        );
        await tester.pumpAndSettle();

        final handle = tester.ensureSemantics();
        try {
          final dock = find.byKey(const Key('customer_nav_dock'));
          final homeItem = find.descendant(of: dock, matching: find.text('Beranda'));
          final queueItem = find.descendant(of: dock, matching: find.text('Antrean'));
          final profileItem = find.descendant(of: dock, matching: find.text('Profil'));

          expect(
            tester.getSemantics(homeItem).flagsCollection.isSelected,
            Tristate.isTrue,
          );
          expect(
            tester.getSemantics(queueItem).flagsCollection.isSelected,
            Tristate.isFalse,
          );

          await tester.tap(queueItem);
          await tester.pumpAndSettle();
          expect(
            tester.getSemantics(homeItem).flagsCollection.isSelected,
            Tristate.isFalse,
          );
          expect(
            tester.getSemantics(queueItem).flagsCollection.isSelected,
            Tristate.isTrue,
          );

          await tester.tap(profileItem);
          await tester.pumpAndSettle();
          expect(
            tester.getSemantics(profileItem).flagsCollection.isSelected,
            Tristate.isTrue,
          );
        } finally {
          handle.dispose();
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
