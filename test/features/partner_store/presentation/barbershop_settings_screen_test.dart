import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_store/data/partner_store_repository.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/providers/partner_store_providers.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/views/barbershop_settings_screen.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockStoreRepo extends Mock implements PartnerStoreRepository {}

class _MockPickerService extends Mock implements ProofImagePickerService {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _testBaseUrl = 'https://demo-project.supabase.co';
const String _demoOldSecret = 'whsec-demo-old-placeholder';
const String _demoNewSecret = 'whsec-demo-new-placeholder';
const String _demoRemoteRotatedSecret = 'whsec-demo-remote-rotated';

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

String _validStaticQris() {
  const body =
      '00020101021126320014ID.CO.QRIS.WWW0110ID100200305204723053033605802ID5912Febrian Cutz6005Tegal6304';
  return '$body${computeCrc16CcittUtf8(body)}';
}

PartnerTenantSettings _sampleSettings({
  bool isRealtimeConnected = true,
  bool isActive = true,
  String? qrisRawPayload,
  String? webhookSecret = _demoOldSecret,
  List<String> allowedAppSources = kDefaultAllowedAppSources,
}) =>
    PartnerTenantSettings(
      id: _tenantId,
      slug: 'febrian-tegal',
      name: 'Febrian Barbershop',
      ownerName: 'Hanifan',
      address: 'Jl. Kapten Ismail No. 12, Tegal',
      phone: '081234567890',
      openTime: '09:00',
      closeTime: '21:00',
      chairsCount: 3,
      washChairsCount: 1,
      hasCashierDesk: true,
      barberSelectionFee: 5000,
      facilities: const ['AC', 'Wi-Fi'],
      qrisRawPayload: qrisRawPayload,
      isOpen: true,
      isActive: isActive,
      webhookSecret: webhookSecret,
      allowedAppSources: allowedAppSources,
      isRealtimeConnected: isRealtimeConnected,
    );

void _stubUpdate(_MockStoreRepo repo, Future<void> Function(Invocation) handler) {
  when(
    () => repo.updateTenantSettings(
      tenantId: any(named: 'tenantId'),
      name: any(named: 'name'),
      ownerName: any(named: 'ownerName'),
      address: any(named: 'address'),
      phone: any(named: 'phone'),
      googleMapsUrl: any(named: 'googleMapsUrl'),
      instagramHandle: any(named: 'instagramHandle'),
      socialLinks: any(named: 'socialLinks'),
      facilities: any(named: 'facilities'),
      avatarUrl: any(named: 'avatarUrl'),
      coverUrl: any(named: 'coverUrl'),
      openTime: any(named: 'openTime'),
      closeTime: any(named: 'closeTime'),
      chairsCount: any(named: 'chairsCount'),
      washChairsCount: any(named: 'washChairsCount'),
      hasCashierDesk: any(named: 'hasCashierDesk'),
      defaultOffDay: any(named: 'defaultOffDay'),
      barberSelectionFee: any(named: 'barberSelectionFee'),
      qrisRawPayload: any(named: 'qrisRawPayload'),
      bankAccountInfo: any(named: 'bankAccountInfo'),
      allowedAppSources: any(named: 'allowedAppSources'),
    ),
  ).thenAnswer(handler);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required _MockStoreRepo repo,
  _MockPickerService? picker,
  AuthUser user = _owner,
  double textScale = 1,
  Size viewport = const Size(390, 844),
  String supabaseBaseUrl = _testBaseUrl,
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
        supabaseBaseUrlProvider.overrideWithValue(supabaseBaseUrl),
        if (picker != null) proofImagePickerServiceProvider.overrideWithValue(picker),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const BarbershopSettingsScreen(),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _scrollToKey(WidgetTester tester, Key key, {double delta = 250}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.binding.focusedEditable = null;
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(key),
    delta,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 120,
  );
  await Scrollable.ensureVisible(tester.element(find.byKey(key)), alignment: 0.5);
  await tester.pump();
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

  testWidgets('blocks non-owner cashier with Keluar button', (tester) async {
    final repo = _MockStoreRepo();
    await _pumpScreen(tester, repo: repo, user: _cashier);

    expect(find.text('Gagal Memuat Profil Toko'), findsOneWidget);
    expect(find.text('Menu ini khusus Pemilik Toko.'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    verifyNever(() => repo.watchTenantSettings(any()));
  });

  testWidgets('shows LIVE indicator when realtime is connected', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleSettings()));

    await _pumpScreen(tester, repo: repo);
    expect(find.text('LIVE'), findsOneWidget);
  });

  testWidgets('shows TERJEDA indicator when realtime is disconnected', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleSettings(isRealtimeConnected: false)));

    await _pumpScreen(tester, repo: repo);
    expect(find.text('TERJEDA'), findsOneWidget);
  });

  testWidgets('validates static QRIS live, blocks invalid save, and saves valid QRIS', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer((_) => Stream.value(_sampleSettings()));
    _stubUpdate(repo, (_) async {});

    await _pumpScreen(tester, repo: repo);
    await _scrollToKey(tester, const Key('bs_qris_field'));

    await tester.enterText(find.byKey(const Key('bs_qris_field')), '000201010212BROKEN');
    await tester.pump();
    expect(find.text('QRIS Tidak Valid'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);

    // Inline error banner is rendered at the top of the ListView.
    await _scrollToKey(tester, const Key('bs_inline_error_banner'), delta: -250);
    expect(find.byKey(const Key('bs_inline_error_banner')), findsOneWidget);
    verifyNever(
      () => repo.updateTenantSettings(
        tenantId: any(named: 'tenantId'),
        name: any(named: 'name'),
        ownerName: any(named: 'ownerName'),
        address: any(named: 'address'),
        phone: any(named: 'phone'),
        googleMapsUrl: any(named: 'googleMapsUrl'),
        instagramHandle: any(named: 'instagramHandle'),
        socialLinks: any(named: 'socialLinks'),
        facilities: any(named: 'facilities'),
        avatarUrl: any(named: 'avatarUrl'),
        coverUrl: any(named: 'coverUrl'),
        openTime: any(named: 'openTime'),
        closeTime: any(named: 'closeTime'),
        chairsCount: any(named: 'chairsCount'),
        washChairsCount: any(named: 'washChairsCount'),
        hasCashierDesk: any(named: 'hasCashierDesk'),
        defaultOffDay: any(named: 'defaultOffDay'),
        barberSelectionFee: any(named: 'barberSelectionFee'),
        qrisRawPayload: any(named: 'qrisRawPayload'),
        bankAccountInfo: any(named: 'bankAccountInfo'),
        allowedAppSources: any(named: 'allowedAppSources'),
      ),
    );

    final validQris = _validStaticQris();
    await _scrollToKey(tester, const Key('bs_qris_field'));
    await tester.enterText(find.byKey(const Key('bs_qris_field')), validQris);
    await tester.pump();
    expect(find.text('QRIS Statis Valid'), findsOneWidget);
    final statusCard = find.byKey(const Key('bs_qris_status_card'));
    expect(
      find.descendant(of: statusCard, matching: find.textContaining('Febrian Cutz')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: statusCard, matching: find.textContaining('Tegal')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);

    verify(
      () => repo.updateTenantSettings(
        tenantId: _tenantId,
        name: 'Febrian Barbershop',
        ownerName: 'Hanifan',
        address: 'Jl. Kapten Ismail No. 12, Tegal',
        phone: '081234567890',
        socialLinks: const <String, String>{},
        facilities: const ['AC', 'Wi-Fi'],
        openTime: '09:00',
        closeTime: '21:00',
        chairsCount: 3,
        washChairsCount: 1,
        hasCashierDesk: true,
        barberSelectionFee: 5000,
        qrisRawPayload: validQris,
        allowedAppSources: kDefaultAllowedAppSources,
      ),
    ).called(1);
  });

  testWidgets('copies permanent webhook URL without ?secret=, cancels or confirms rotate, and resets override on remote update', (tester) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedText = args['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final settingsController = StreamController<PartnerTenantSettings>();
    addTearDown(settingsController.close);
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer((_) => settingsController.stream);
    when(() => repo.rotateWebhookSecret(_tenantId)).thenAnswer((_) async => _demoNewSecret);

    settingsController.add(_sampleSettings());
    await _pumpScreen(tester, repo: repo);
    await _scrollToKey(tester, const Key('bs_copy_webhook_url_btn'));

    expect(find.text('$_testBaseUrl/functions/v1/dompetku-webhook/febrian-tegal'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bs_copy_webhook_url_btn')));
    await tester.pump();
    expect(copiedText, '$_testBaseUrl/functions/v1/dompetku-webhook/febrian-tegal');
    expect(copiedText, isNot(contains('?secret=')));

    await _scrollToKey(tester, const Key('bs_rotate_secret_btn'));
    expect(find.text('••••••••••••••••••••••••'), findsOneWidget);
    expect(find.text(_demoOldSecret), findsNothing);

    await tester.tap(find.byKey(const Key('bs_toggle_secret_btn')));
    await tester.pump();
    expect(find.text(_demoOldSecret), findsOneWidget);

    // Cancel rotation dialog -> RPC must NOT be called.
    await tester.tap(find.byKey(const Key('bs_rotate_secret_btn')));
    await _settle(tester);
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(() => repo.rotateWebhookSecret(_tenantId));

    // Confirm rotation -> displays new secret.
    await tester.tap(find.byKey(const Key('bs_rotate_secret_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('bs_confirm_rotate_secret_btn')));
    await _settle(tester);
    verify(() => repo.rotateWebhookSecret(_tenantId)).called(1);
    expect(find.text(_demoNewSecret), findsOneWidget);

    // Remote rotation supersedes local _latestSecretOverride (H4).
    settingsController.add(_sampleSettings(webhookSecret: _demoRemoteRotatedSecret));
    await _settle(tester);
    expect(find.text(_demoRemoteRotatedSecret), findsOneWidget);
    expect(find.text(_demoNewSecret), findsNothing);
  });

  testWidgets('caches avatar upload on direct retry and never deletes ambiguous upload', (tester) async {
    final repo = _MockStoreRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'avatar.png',
      mimeType: 'image/png',
    );
    const uploaded = (
      storagePath: '$_tenantId/store/img_1.png',
      publicUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/img_1.png',
    );

    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer((_) => Stream.value(_sampleSettings()));
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);
    when(
      () => repo.uploadStoreImage(tenantId: _tenantId, folder: 'store', image: picked),
    ).thenAnswer((_) async => uploaded);
    when(() => repo.deleteStorePublicMedia(any())).thenAnswer((_) async {});

    var attempts = 0;
    _stubUpdate(repo, (_) async {
      attempts++;
      if (attempts == 1) throw StateError('network timeout');
    });

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bs_avatar_gallery_btn')));
    await _settle(tester);

    // First save fails with ambiguous network timeout -> uploaded file MUST NOT be deleted.
    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);
    verifyNever(() => repo.deleteStorePublicMedia(uploaded.storagePath));

    // Direct retry reuses cached upload without re-uploading.
    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);
    verify(() => repo.uploadStoreImage(tenantId: _tenantId, folder: 'store', image: picked))
        .called(1);
    expect(attempts, 2);
  });

  testWidgets('clears discarded upload after ambiguous timeout so Save sends avatarUrl null (H3)', (tester) async {
    final repo = _MockStoreRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'avatar.png',
      mimeType: 'image/png',
    );
    const uploaded = (
      storagePath: '$_tenantId/store/img_ambiguous.png',
      publicUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/img_ambiguous.png',
    );

    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer((_) => Stream.value(_sampleSettings()));
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);
    when(
      () => repo.uploadStoreImage(tenantId: _tenantId, folder: 'store', image: picked),
    ).thenAnswer((_) async => uploaded);
    when(() => repo.deleteStorePublicMedia(any())).thenAnswer((_) async {});

    String? savedAvatarUrl = 'sentinel';
    var attempts = 0;
    _stubUpdate(repo, (invocation) async {
      attempts++;
      savedAvatarUrl = invocation.namedArguments[#avatarUrl] as String?;
      if (attempts == 1) throw StateError('socket timeout');
    });

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bs_avatar_gallery_btn')));
    await _settle(tester);

    // Attempt 1 hits ambiguous timeout.
    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);
    verifyNever(() => repo.deleteStorePublicMedia(uploaded.storagePath));

    // User clears avatar -> remote ambiguous object stays untouched, local ref is cleared.
    await tester.tap(find.byKey(const Key('bs_clear_avatar_btn')));
    await _settle(tester);
    verifyNever(() => repo.deleteStorePublicMedia(uploaded.storagePath));

    // Attempt 2 saves with avatarUrl: null (must NOT silently re-save img_ambiguous.png).
    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);
    expect(attempts, 2);
    expect(savedAvatarUrl, isNull);
  });

  testWidgets('deletes uploaded avatar on unmount after deterministic rejection', (tester) async {
    final repo = _MockStoreRepo();
    final picker = _MockPickerService();
    final picked = PickedProofImage(
      bytes: _tinyPng,
      fileName: 'avatar.png',
      mimeType: 'image/png',
    );
    const uploaded = (
      storagePath: '$_tenantId/store/img_det.png',
      publicUrl: 'https://demo-project.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/img_det.png',
    );

    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer((_) => Stream.value(_sampleSettings()));
    when(() => picker.pickAndCompress(ProofImageSource.gallery)).thenAnswer((_) async => picked);
    when(
      () => repo.uploadStoreImage(tenantId: _tenantId, folder: 'store', image: picked),
    ).thenAnswer((_) async => uploaded);
    when(() => repo.deleteStorePublicMedia(any())).thenAnswer((_) async {});
    _stubUpdate(repo, (_) async => throw const PostgrestException(message: 'invalid_tenant_qris'));

    await _pumpScreen(tester, repo: repo, picker: picker);
    await tester.tap(find.byKey(const Key('bs_avatar_gallery_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('bs_save_btn')));
    await _settle(tester);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    verify(() => repo.deleteStorePublicMedia(uploaded.storagePath)).called(1);
  });

  testWidgets('renders custom allowed_app_sources chip and matches lowercase presets (M5)', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId)).thenAnswer(
      (_) => Stream.value(_sampleSettings(allowedAppSources: const ['gopay', 'LinkAja'])),
    );

    await _pumpScreen(tester, repo: repo);
    await _scrollToKey(tester, const Key('bs_custom_source_chip_LinkAja'));

    expect(find.byKey(const Key('bs_custom_source_chip_LinkAja')), findsOneWidget);
    final goPayChip = tester.widget<FilterChip>(
      find.ancestor(of: find.text('GoPay'), matching: find.byType(FilterChip)),
    );
    expect(goPayChip.selected, isTrue);
  });

  testWidgets('locks form fields and action buttons when tenant is inactive', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleSettings(isActive: false)));

    await _pumpScreen(tester, repo: repo);
    expect(find.byKey(const Key('bs_inactive_tenant_banner')), findsOneWidget);

    expect(tester.widget<ElevatedButton>(find.byKey(const Key('bs_save_btn'))).onPressed, isNull);
    expect(tester.widget<TextField>(find.byKey(const Key('bs_name_field'))).enabled, isFalse);

    await _scrollToKey(tester, const Key('bs_scan_qris_btn'));
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('bs_scan_qris_btn'))).onPressed, isNull);

    await _scrollToKey(tester, const Key('bs_rotate_secret_btn'));
    expect(
      tester.widget<OutlinedButton>(find.byKey(const Key('bs_rotate_secret_btn'))).onPressed,
      isNull,
    );
  });

  testWidgets('renders cleanly without overflow at 1.4x textScale on 390x844', (tester) async {
    final repo = _MockStoreRepo();
    when(() => repo.watchTenantSettings(_tenantId))
        .thenAnswer((_) => Stream.value(_sampleSettings(qrisRawPayload: _validStaticQris())));

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(tester.takeException(), isNull);

    await _scrollToKey(tester, const Key('bs_qris_status_card'), delta: 300);
    expect(tester.takeException(), isNull);

    await _scrollToKey(tester, const Key('bs_rotate_secret_btn'), delta: 300);
    expect(tester.takeException(), isNull);
  });
}
