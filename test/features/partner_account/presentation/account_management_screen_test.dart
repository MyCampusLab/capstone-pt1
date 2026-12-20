import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_account/data/partner_account_repository.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/providers/partner_account_providers.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/views/account_management_screen.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/providers/super_admin_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockAccountRepo extends Mock implements PartnerAccountRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockPickerService extends Mock implements ProofImagePickerService {}

const String _uid = '44444444-4444-4444-8444-444444440001';
const String _tenantId = '11111111-1111-4111-8111-111111111101';

const AuthUser _cashier = AuthUser(
  id: _uid,
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

const AuthUser _customer = AuthUser(
  id: _uid,
  email: 'cust@example.test',
  fullName: 'Pelanggan',
  role: UserRole.customer,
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

PartnerAccountProfile _sampleProfile({String? avatarUrl}) => PartnerAccountProfile(
      id: _uid,
      email: 'kasir@febrian.test',
      fullName: 'Irma Kasir',
      phone: '081234567890',
      avatarUrl: avatarUrl,
      role: UserRole.cashier,
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantIsActive: true,
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _scrollToKey(WidgetTester tester, Key key, {double delta = 250}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.binding.focusedEditable = null;
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(key),
    delta,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 100,
  );
  await Scrollable.ensureVisible(tester.element(find.byKey(key)), alignment: 0.5);
  await tester.pump();
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required _MockAccountRepo repo,
  _MockAuthRepo? authRepo,
  _MockPickerService? picker,
  AuthUser user = _cashier,
  double textScale = 1,
  Size viewport = const Size(390, 844),
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final effectiveAuth = authRepo ?? _MockAuthRepo();
  when(effectiveAuth.authStateChanges).thenAnswer((_) => Stream.value(user));
  when(effectiveAuth.signOut).thenAnswer((_) async {});

  final router = GoRouter(
    initialLocation: AppRoutes.partnerAccount,
    routes: [
      GoRoute(
        path: AppRoutes.partnerAccount,
        builder: (_, __) => const AccountManagementScreen(),
      ),
      GoRoute(
        path: AppRoutes.changePassword,
        builder: (_, __) => const Scaffold(body: Text('CHANGE_PASSWORD_ROUTE')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        authRepositoryProvider.overrideWithValue(effectiveAuth),
        authUserProvider.overrideWith((ref) => Stream.value(user)),
        partnerAccountRepositoryProvider.overrideWithValue(repo),
        if (picker != null) proofImagePickerServiceProvider.overrideWithValue(picker),
      ],
      child: MaterialApp.router(
        theme: AppTheme.dark(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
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
        fileName: 'avatar.png',
        mimeType: 'image/png',
      ),
    );
  });

  testWidgets('blocks customer role with Keluar button', (tester) async {
    final repo = _MockAccountRepo();
    await _pumpScreen(tester, repo: repo, user: _customer);

    expect(find.text('Gagal Memuat Akun'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    verifyNever(repo.fetchMyProfile);
  });

  testWidgets('renders cashier role badge, store name, read-only email, and validates short name', (tester) async {
    final repo = _MockAccountRepo();
    when(repo.fetchMyProfile).thenAnswer((_) async => _sampleProfile());

    await _pumpScreen(tester, repo: repo);
    expect(find.text('Kasir'), findsOneWidget);
    expect(find.text('Febrian Barbershop'), findsOneWidget);
    expect(find.text('kasir@febrian.test'), findsOneWidget);

    await _scrollToKey(tester, const Key('pa_name_field'));
    await tester.enterText(find.byKey(const Key('pa_name_field')), 'A');
    await tester.tap(find.byKey(const Key('pa_save_btn')));
    await _settle(tester);

    await _scrollToKey(tester, const Key('pa_inline_error_banner'), delta: -250);
    expect(find.byKey(const Key('pa_inline_error_banner')), findsOneWidget);
    verifyNever(
      () => repo.updateMyProfile(
        fullName: any(named: 'fullName'),
        phone: any(named: 'phone'),
        avatarUrl: any(named: 'avatarUrl'),
      ),
    );
  });

  testWidgets('caches avatar upload on retry, honors clear after ambiguous timeout, and cleans up deterministic rejection', (tester) async {
    final repo = _MockAccountRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'me.png',
      mimeType: 'image/png',
    );
    const uploaded = (
      storagePath: 'avatars/$_uid/avatar_1.png',
      publicUrl: 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/avatar_1.png',
    );

    when(repo.fetchMyProfile).thenAnswer((_) async => _sampleProfile());
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);
    when(() => repo.uploadAccountAvatar(userId: _uid, image: picked)).thenAnswer((_) async => uploaded);
    when(() => repo.deleteAccountAvatar(any())).thenAnswer((_) async {});

    String? savedAvatarUrl = 'sentinel';
    var attempts = 0;
    when(
      () => repo.updateMyProfile(
        fullName: any(named: 'fullName'),
        phone: any(named: 'phone'),
        avatarUrl: any(named: 'avatarUrl'),
      ),
    ).thenAnswer((invocation) async {
      attempts++;
      savedAvatarUrl = invocation.namedArguments[#avatarUrl] as String?;
      if (attempts == 1) throw StateError('network timeout');
      return _sampleProfile(avatarUrl: savedAvatarUrl);
    });

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('pa_avatar_gallery_btn')));
    await _settle(tester);

    // Attempt 1 hits ambiguous timeout -> uploaded avatar retained.
    await tester.tap(find.byKey(const Key('pa_save_btn')));
    await _settle(tester);
    verifyNever(() => repo.deleteAccountAvatar(uploaded.storagePath));

    // User clears avatar -> remote ambiguous object untouched, Save sends avatarUrl: null (H3 pattern).
    await tester.tap(find.byKey(const Key('pa_clear_avatar_btn')));
    await _settle(tester);
    verifyNever(() => repo.deleteAccountAvatar(uploaded.storagePath));

    await tester.tap(find.byKey(const Key('pa_save_btn')));
    await _settle(tester);
    expect(attempts, 2);
    expect(savedAvatarUrl, isNull);
    verify(() => repo.uploadAccountAvatar(userId: _uid, image: picked)).called(1);

    // Deterministic rejection triggers cleanup on unmount.
    when(
      () => repo.updateMyProfile(
        fullName: any(named: 'fullName'),
        phone: any(named: 'phone'),
        avatarUrl: any(named: 'avatarUrl'),
      ),
    ).thenThrow(const PostgrestException(message: 'invalid_full_name'));

    await tester.tap(find.byKey(const Key('pa_avatar_gallery_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pa_save_btn')));
    await _settle(tester);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    verify(() => repo.deleteAccountAvatar(uploaded.storagePath)).called(1);
  });

  testWidgets('navigates to change password and confirms sign out via dialog', (tester) async {
    final repo = _MockAccountRepo();
    final authRepo = _MockAuthRepo();
    when(repo.fetchMyProfile).thenAnswer((_) async => _sampleProfile());

    await _pumpScreen(tester, repo: repo, authRepo: authRepo);
    await _scrollToKey(tester, const Key('pa_signout_btn'));

    // Cancel sign out -> does not call signOut.
    await tester.tap(find.byKey(const Key('pa_signout_btn')));
    await _settle(tester);
    expect(
      find.text('Anda perlu masuk kembali untuk mengakses panel operasional.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(authRepo.signOut);

    // Confirm sign out -> calls signOut.
    await tester.tap(find.byKey(const Key('pa_signout_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pa_confirm_signout_btn')));
    await _settle(tester);
    verify(authRepo.signOut).called(1);

    // Navigate to Ganti Password.
    await _scrollToKey(tester, const Key('pa_change_password_tile'), delta: -150);
    await tester.tap(find.byKey(const Key('pa_change_password_tile')));
    await _settle(tester);
    expect(find.text('CHANGE_PASSWORD_ROUTE'), findsOneWidget);
  });

  testWidgets('renders inactive tenant danger badge cleanly', (tester) async {
    final repo = _MockAccountRepo();
    when(repo.fetchMyProfile).thenAnswer(
      (_) async => const PartnerAccountProfile(
        id: _uid,
        email: 'kasir@febrian.test',
        fullName: 'Irma Kasir',
        role: UserRole.cashier,
        tenantId: _tenantId,
        tenantName: 'Febrian Barbershop',
        tenantIsActive: false,
      ),
    );
    await _pumpScreen(tester, repo: repo);
    expect(find.text('Febrian Barbershop'), findsOneWidget);
  });

  testWidgets('clears pending avatar draft on pull-to-refresh (M12)', (tester) async {
    final repo = _MockAccountRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'draft.png',
      mimeType: 'image/png',
    );
    when(repo.fetchMyProfile).thenAnswer((_) async => _sampleProfile());
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('pa_avatar_gallery_btn')));
    await _settle(tester);
    expect(find.byKey(const Key('pa_picked_avatar_preview')), findsOneWidget);

    await tester.fling(find.byType(ListView), const Offset(0, 350), 1000);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('pa_picked_avatar_preview')), findsNothing);
  });

  testWidgets('renders cleanly without overflow at 1.4x textScale on 390x844', (tester) async {
    final repo = _MockAccountRepo();
    when(repo.fetchMyProfile).thenAnswer((_) async => _sampleProfile());

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(tester.takeException(), isNull);

    await _scrollToKey(tester, const Key('pa_signout_btn'), delta: 300);
    expect(tester.takeException(), isNull);
  });

  test('saveProfile pulses superAdminRefreshSignalProvider when active (L11)', () async {
    final repo = _MockAccountRepo();
    final authRepo = _MockAuthRepo();
    when(authRepo.authStateChanges).thenAnswer(
      (_) => Stream<AuthUser?>.value(
        const AuthUser(
          id: _uid,
          email: 'sa@geges.test',
          role: UserRole.superAdmin,
          fullName: 'Super Admin',
          isSuspended: false,
        ),
      ),
    );
    when(
      () => repo.updateMyProfile(
        fullName: 'Super Admin Baru',
      ),
    ).thenAnswer(
      (_) async => const PartnerAccountProfile(
        id: _uid,
        email: 'sa@geges.test',
        fullName: 'Super Admin Baru',
        role: UserRole.superAdmin,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        partnerAccountRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    var pulseCount = 0;
    final sub =
        container.read(superAdminRefreshSignalProvider).stream.listen((_) => pulseCount++);
    addTearDown(sub.cancel);

    final result = await container.read(partnerAccountActionProvider.notifier).saveProfile(
          userId: _uid,
          fullName: 'Super Admin Baru',
        );
    await Future<void>.delayed(Duration.zero);
    expect(result.ok, isTrue);
    expect(pulseCount, 1);
  });
}
