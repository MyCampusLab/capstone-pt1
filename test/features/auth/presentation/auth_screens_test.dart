import 'dart:async';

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
import 'package:geges_smartbarber/features/auth/domain/auth_failure.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/delete_account_dialog.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/password_strength_meter.dart';
import 'package:geges_smartbarber/features/partner_account/data/partner_account_repository.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/providers/partner_account_providers.dart';
import 'package:geges_smartbarber/features/partner_barberman/data/barberman_console_repository.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/providers/barberman_console_providers.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockBarbermanConsoleRepository extends Mock implements BarbermanConsoleRepository {}

class _MockPartnerAccountRepository extends Mock implements PartnerAccountRepository {}

class _FakeOnboardingStorage implements OnboardingStorage {
  _FakeOnboardingStorage({required this.seen});
  bool seen;
  int markedCount = 0;

  @override
  Future<bool> hasSeenOnboarding() async => seen;

  @override
  Future<void> markOnboardingSeen() async {
    seen = true;
    markedCount++;
  }
}

AuthUser _user({
  UserRole role = UserRole.customer,
  bool isSuspended = false,
  String fullName = 'Budi Santoso',
}) =>
    AuthUser(
      id: 'user-1',
      email: 'budi@example.test',
      fullName: fullName,
      role: role,
      isSuspended: isSuspended,
      tenantId: role.isPartnerRole ? '11111111-1111-4111-8111-111111111101' : null,
    );

Widget _buildApp({
  required AppFlavor flavor,
  required AuthRepository authRepo,
  required OnboardingStorage onboarding,
  List<Override> extraOverrides = const [],
}) =>
    ProviderScope(
      overrides: [
        appFlavorProvider.overrideWithValue(flavor),
        authRepositoryProvider.overrideWithValue(authRepo),
        onboardingStorageProvider.overrideWithValue(onboarding),
        splashDelayProvider.overrideWithValue(Duration.zero),
        isOfflineProvider.overrideWith((ref) => Stream.value(false)),
        ...extraOverrides,
      ],
      child: const GegesSmartBarberApp(),
    );

void main() {
  late _MockAuthRepository repo;

  setUp(() {
    repo = _MockAuthRepository();
    when(() => repo.signOut()).thenAnswer((_) async {});
  });

  group('Splash & Onboarding', () {
    testWidgets('unseen customer routes Splash -> Onboarding -> Login and persists flag', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      final storage = _FakeOnboardingStorage(seen: false);

      await tester.pumpWidget(_buildApp(flavor: AppFlavor.customer, authRepo: repo, onboarding: storage));
      await tester.pumpAndSettle();

      expect(find.text('Datang pas giliranmu'), findsOneWidget);
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      expect(find.text('Pilih barbershop favorit'), findsOneWidget);

      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      expect(find.text('Bayar praktis, langsung duduk'), findsOneWidget);

      await tester.tap(find.text('Mulai Sekarang'));
      await tester.pumpAndSettle();

      expect(storage.markedCount, 1);
      expect(find.text('Masuk ke Geges'), findsOneWidget);
      expect(find.text('PORTAL PELANGGAN'), findsNothing);
    });

    testWidgets('seen customer routes Splash directly to Login', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      final storage = _FakeOnboardingStorage(seen: true);

      await tester.pumpWidget(_buildApp(flavor: AppFlavor.customer, authRepo: repo, onboarding: storage));
      await tester.pumpAndSettle();

      expect(find.text('Masuk ke Geges'), findsOneWidget);
      expect(find.text('PORTAL PELANGGAN'), findsNothing);
    });

    testWidgets('unseen partner routes Partner Splash -> Partner Onboarding -> Login and persists flag', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      final storage = _FakeOnboardingStorage(seen: false);

      await tester.pumpWidget(_buildApp(flavor: AppFlavor.partner, authRepo: repo, onboarding: storage));
      await tester.pumpAndSettle();

      expect(find.text('Antrean kursi selalu teratur'), findsOneWidget);
      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      expect(find.text('Pembayaran tercatat otomatis'), findsOneWidget);

      await tester.tap(find.text('Lanjut'));
      await tester.pumpAndSettle();
      expect(find.text('Bagi giliran kapster lebih adil'), findsOneWidget);

      await tester.tap(find.text('Masuk Akun Mitra'));
      await tester.pumpAndSettle();

      expect(storage.markedCount, 1);
      expect(find.text('Masuk Akun Mitra'), findsOneWidget);
      expect(find.text('PORTAL MITRA B2B'), findsNothing);
    });

    testWidgets('seen partner routes Partner Splash directly to Login', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      final storage = _FakeOnboardingStorage(seen: true);

      await tester.pumpWidget(_buildApp(flavor: AppFlavor.partner, authRepo: repo, onboarding: storage));
      await tester.pumpAndSettle();

      expect(find.text('Masuk Akun Mitra'), findsOneWidget);
      expect(find.byKey(const Key('auth_tab_register')), findsNothing);
    });

    test('onboardingStorageProvider uses distinct keys per flavor', () {
      final customerContainer = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.customer)],
      );
      final partnerContainer = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.partner)],
      );
      addTearDown(customerContainer.dispose);
      addTearDown(partnerContainer.dispose);

      final custStorage = customerContainer.read(onboardingStorageProvider)
          as SharedPreferencesOnboardingStorage;
      final partStorage = partnerContainer.read(onboardingStorageProvider)
          as SharedPreferencesOnboardingStorage;
      expect(custStorage.key, 'seen_onboarding_v2');
      expect(partStorage.key, 'seen_onboarding_partner_v1');
      expect(custStorage.key, isNot(partStorage.key));
    });
  });

  group('UnifiedAuthScreen', () {
    testWidgets('customer login, register strength meter, reset dialog, and legal navigation', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      when(() => repo.signInWithEmail(email: 'budi@example.test', password: 'password123'))
          .thenAnswer((_) async => _user());
      when(() => repo.sendPasswordResetEmail(email: 'budi@example.test'))
          .thenAnswer((_) async {});

      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.customer,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      // Google Sign-In button must sit above email input on Customer app
      expect(find.byKey(const Key('auth_google_button')), findsOneWidget);
      final googleDy = tester.getTopLeft(find.byKey(const Key('auth_google_button'))).dy;
      final emailDy = tester.getTopLeft(find.byKey(const Key('auth_email_field'))).dy;
      expect(googleDy, lessThan(emailDy));

      // Switch to Daftar and verify PasswordStrengthMeter only appears when non-empty
      await tester.tap(find.byKey(const Key('auth_tab_register')));
      await tester.pumpAndSettle();
      expect(find.byType(PasswordStrengthMeter), findsOneWidget);
      expect(find.textContaining('Kekuatan kata sandi:'), findsNothing);
      await tester.enterText(find.byKey(const Key('auth_password_field')), 'StrongPass1!');
      await tester.pump();
      expect(find.textContaining('Kuat'), findsOneWidget);

      // Switch back to Masuk and submit login
      await tester.tap(find.byKey(const Key('auth_tab_login')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('auth_email_field')), 'budi@example.test');
      await tester.enterText(find.byKey(const Key('auth_password_field')), 'password123');
      await tester.tap(find.byKey(const Key('auth_submit_button')));
      await tester.pumpAndSettle();
      verify(() => repo.signInWithEmail(email: 'budi@example.test', password: 'password123')).called(1);

      // Forgot password dialog sends reset email and clears loading spinner
      await tester.tap(find.text('Lupa Kata Sandi?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim'));
      await tester.pumpAndSettle();
      verify(() => repo.sendPasswordResetEmail(email: 'budi@example.test')).called(1);
      expect(find.byKey(const Key('auth_submit_button')), findsOneWidget);

      // Legal pages reachable from footer
      final router = ProviderScope.containerOf(
        tester.element(find.text('Masuk ke Geges')),
      ).read(appRouterProvider);
      unawaited(router.push(AppRoutes.terms));
      await tester.pumpAndSettle();
      expect(find.text('1. Layanan & Multi-Cabang'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      unawaited(router.push(AppRoutes.privacy));
      await tester.pumpAndSettle();
      expect(find.text('3. Penyimpanan Bukti Pembayaran 90 Hari'), findsOneWidget);
    });

    testWidgets('partner flavor hides register tab and Google button', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk Akun Mitra'), findsOneWidget);
      expect(find.text('PORTAL MITRA B2B'), findsNothing);
      expect(find.byKey(const Key('auth_tab_register')), findsNothing);
      expect(find.byKey(const Key('auth_google_button')), findsNothing);
    });
  });

  group('Strict Flavor Gates & ChangePassword', () {
    testWidgets('adminOwner on customer flavor hits AccessDeniedScreen', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user(role: UserRole.adminOwner)));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.customer,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Khusus Aplikasi Mitra'), findsOneWidget);
    });

    testWidgets('customer on partner flavor hits AccessDeniedScreen', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user()));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Akses Dibatasi'), findsOneWidget);
    });

    testWidgets('suspended user hits AccessDeniedScreen', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user(isSuspended: true)));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.customer,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Akun Dinonaktifkan'), findsOneWidget);
    });

    testWidgets('barberman on partner flavor reaches partner shell and can update password', (tester) async {
      final barbermanRepo = _MockBarbermanConsoleRepository();
      final accountRepo = _MockPartnerAccountRepository();
      when(
        () => barbermanRepo.watchChairConsole(
          tenantId: any(named: 'tenantId'),
          refreshTrigger: any(named: 'refreshTrigger'),
        ),
      ).thenAnswer(
        (_) => Stream<BarbermanChairConsole>.value(
          BarbermanChairConsole(
            tenantId: '11111111-1111-4111-8111-111111111101',
            tenantName: 'Febrian Barbershop',
            tenantIsOpen: true,
            tenantIsActive: true,
            todayWib: '2026-12-20',
            serverNow: DateTime.utc(2026, 12, 20, 4),
            isRealtimeConnected: true,
            barber: const BarbermanChairProfile(
              id: 'barber-1',
              name: 'Budi Santoso',
              chairNumber: 1,
              isOnDuty: true,
              isActive: true,
              isReserveChair: false,
              speedVal: 27.5,
            ),
            summary: const BarbermanChairSummary(
              completedToday: 0,
              actionableQueueCount: 0,
              waitingCheckInCount: 0,
            ),
            upcomingQueue: const [],
          ),
        ),
      );
      when(accountRepo.fetchMyProfile).thenAnswer(
        (_) async => const PartnerAccountProfile(
          id: 'user-1',
          email: 'budi@example.test',
          fullName: 'Budi Santoso',
          role: UserRole.barberman,
          tenantId: '11111111-1111-4111-8111-111111111101',
          tenantName: 'Febrian Barbershop',
        ),
      );
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user(role: UserRole.barberman)));
      when(() => repo.changePassword(currentPassword: 'oldPassword', newPassword: 'newPassword1'))
          .thenAnswer((_) async {});

      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
          extraOverrides: [
            barbermanConsoleRepositoryProvider.overrideWithValue(barbermanRepo),
            partnerAccountRepositoryProvider.overrideWithValue(accountRepo),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('KURSI #01'), findsOneWidget);

      await tester.tap(find.byKey(const Key('bc_account_btn')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ganti Password'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Ganti Password'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('cp_current_field')), 'oldPassword');
      await tester.enterText(find.byKey(const Key('cp_new_field')), 'newPassword1');
      await tester.enterText(find.byKey(const Key('cp_confirm_field')), 'mismatch');
      await tester.tap(find.byKey(const Key('cp_submit_button')));
      await tester.pump();
      expect(find.text('Konfirmasi kata sandi baru tidak cocok.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('cp_confirm_field')), 'newPassword1');
      await tester.tap(find.byKey(const Key('cp_submit_button')));
      await tester.pumpAndSettle();
      verify(() => repo.changePassword(currentPassword: 'oldPassword', newPassword: 'newPassword1')).called(1);
    });

    testWidgets('partner login opens PartnerJoinScreen and applicant register without Google or tabs', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('partner_join_cta_button')));
      expect(find.text('Gabung Jadi Mitra Geges'), findsOneWidget);
      await tester.tap(find.byKey(const Key('partner_join_cta_button')));
      await tester.pumpAndSettle();

      expect(find.text('Gabung Jadi Mitra'), findsOneWidget);
      expect(find.text('Alur Pendaftaran Mitra'), findsOneWidget);
      expect(find.byKey(const Key('partner_join_register_cta')), findsOneWidget);

      await tester.tap(find.byKey(const Key('partner_join_register_cta')));
      await tester.pumpAndSettle();

      expect(find.text('Daftar Akun Calon Mitra'), findsOneWidget);
      expect(find.byKey(const Key('auth_tab_register')), findsNothing);
      expect(find.byKey(const Key('auth_google_button')), findsNothing);
    });

    testWidgets('customer on partner flavor can open SpecialOrders while partnerAdmin stays blocked', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user()));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Akses Dibatasi'), findsOneWidget);
      expect(find.byKey(const Key('access_denied_partner_apply_btn')), findsOneWidget);

      ProviderScope.containerOf(
        tester.element(find.text('Akses Dibatasi')),
      ).read(appRouterProvider).go(AppRoutes.partnerAdmin);
      await tester.pumpAndSettle();
      expect(find.text('Akses Dibatasi'), findsOneWidget);

      await tester.tap(find.byKey(const Key('access_denied_partner_apply_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Status Kemitraan'), findsOneWidget);
      expect(find.byKey(const Key('special_orders_partner_signout_btn')), findsOneWidget);
    });

    testWidgets('suspended customer on partner flavor hides apply CTA', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user(isSuspended: true)));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Akun Dinonaktifkan'), findsOneWidget);
      expect(find.byKey(const Key('access_denied_partner_apply_btn')), findsNothing);
    });

    testWidgets('partner applicant signup from /register redirects to TenantRegistrationScreen', (tester) async {
      final authStream = StreamController<AuthUser?>.broadcast();
      addTearDown(authStream.close);
      when(() => repo.authStateChanges()).thenAnswer((_) async* {
        yield null;
        yield* authStream.stream;
      });
      when(
        () => repo.signUpWithEmail(
          fullName: 'Riyan Pemilik',
          email: 'riyan@example.test',
          password: 'Password1!',
        ),
      ).thenAnswer((_) async {
        final created = _user(fullName: 'Riyan Pemilik');
        authStream.add(created);
        return created;
      });

      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.partner,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('partner_join_cta_button')));
      await tester.tap(find.byKey(const Key('partner_join_cta_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('partner_join_register_cta')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('auth_name_field')), 'Riyan Pemilik');
      await tester.enterText(find.byKey(const Key('auth_email_field')), 'riyan@example.test');
      await tester.enterText(find.byKey(const Key('auth_password_field')), 'Password1!');
      await tester.enterText(find.byKey(const Key('auth_confirm_field')), 'Password1!');
      await tester.ensureVisible(find.byKey(const Key('auth_submit_button')));
      await tester.tap(find.byKey(const Key('auth_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Daftar Mitra Barbershop'), findsOneWidget);
    });

    testWidgets('TermsPage and PrivacyPage expose scalable multi-tenant terms, SLA refund, and KYC UU PDP disclosure', (tester) async {
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(null));
      await tester.pumpWidget(
        _buildApp(
          flavor: AppFlavor.customer,
          authRepo: repo,
          onboarding: _FakeOnboardingStorage(seen: true),
        ),
      );
      await tester.pumpAndSettle();

      final router = ProviderScope.containerOf(
        tester.element(find.text('Masuk ke Geges')),
      ).read(appRouterProvider);
      unawaited(router.push(AppRoutes.terms));
      await tester.pumpAndSettle();
      expect(find.textContaining('Febrian Barbershop'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('3×24 jam kerja'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('3×24 jam kerja'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      unawaited(router.push(AppRoutes.privacy));
      await tester.pumpAndSettle();
      expect(find.textContaining('KTP/KYC'), findsWidgets);
      expect(find.textContaining('UU No. 27 Tahun 2022'), findsWidgets);
    });

    testWidgets('delete account dialog requires HAPUS, displays server error, and submits on confirm', (tester) async {
      var failFirst = true;
      when(() => repo.authStateChanges()).thenAnswer((_) => Stream.value(_user()));
      when(() => repo.deleteAccount(confirmation: 'HAPUS')).thenAnswer((_) async {
        if (failFirst) {
          failFirst = false;
          throw AuthFailure.unknown('Selesaikan booking aktif terlebih dahulu.');
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  key: const Key('open_delete_dialog_btn'),
                  onPressed: () => unawaited(showDeleteAccountDialog(context, ref)),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_delete_dialog_btn')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<ElevatedButton>(find.byKey(const Key('delete_account_submit_btn'))).onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('delete_account_confirm_field')), 'HAPUS');
      await tester.pump();
      expect(
        tester.widget<ElevatedButton>(find.byKey(const Key('delete_account_submit_btn'))).onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('delete_account_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Selesaikan booking aktif terlebih dahulu.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete_account_submit_btn')));
      await tester.pumpAndSettle();
      verify(() => repo.deleteAccount(confirmation: 'HAPUS')).called(2);
    });
  });
}
