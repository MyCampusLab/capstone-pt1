import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';

class _MemoryOnboardingStorage implements OnboardingStorage {
  _MemoryOnboardingStorage({required this.seen});
  bool seen;

  @override
  Future<bool> hasSeenOnboarding() async => seen;

  @override
  Future<void> markOnboardingSeen() async => seen = true;
}

void main() {
  group('GegesSmartBarberApp flavor boot & localization', () {
    testWidgets('boots customer flavor cleanly with Indonesian l10n spacing fix', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.customer),
            authRepositoryProvider.overrideWithValue(const UnconfiguredAuthRepository()),
            onboardingStorageProvider.overrideWithValue(_MemoryOnboardingStorage(seen: true)),
            splashDelayProvider.overrideWithValue(Duration.zero),
            isOfflineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: const GegesSmartBarberApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Geges SmartBarber'), findsOneWidget);
      expect(find.text('PORTAL PELANGGAN'), findsOneWidget);

      final ctx = tester.element(find.text('Geges SmartBarber'));
      expect(AppLocalizations.of(ctx)!.termFooterPre.endsWith(' '), isTrue);
    });

    testWidgets('boots partner flavor cleanly with English l10n parity', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.partner),
            appLocaleProvider.overrideWith((ref) => const Locale('en')),
            authRepositoryProvider.overrideWithValue(const UnconfiguredAuthRepository()),
            onboardingStorageProvider.overrideWithValue(_MemoryOnboardingStorage(seen: true)),
            splashDelayProvider.overrideWithValue(Duration.zero),
            isOfflineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: const GegesSmartBarberApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('SmartBarber Partner'), findsOneWidget);
      expect(find.text('PORTAL MITRA B2B'), findsOneWidget);

      final ctx = tester.element(find.text('SmartBarber Partner'));
      expect(AppLocalizations.of(ctx)!.btnRequestRefund, isNotEmpty);
      expect(AppLocalizations.of(ctx)!.appTitle, 'Geges SmartBarber');
    });
  });
}
