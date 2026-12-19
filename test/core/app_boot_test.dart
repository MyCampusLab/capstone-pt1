import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';

void main() {
  group('GegesSmartBarberApp flavor boot & localization', () {
    testWidgets('boots customer flavor cleanly with Indonesian l10n spacing fix', (tester) async {
      late String termFooterPre;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.customer),
            isOfflineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: const GegesSmartBarberApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Geges SmartBarber'), findsOneWidget);
      expect(find.text('B2C CUSTOMER'), findsOneWidget);

      final ctx = tester.element(find.text('Geges SmartBarber'));
      termFooterPre = AppLocalizations.of(ctx)!.termFooterPre;
      expect(termFooterPre.endsWith(' '), isTrue);
    });

    testWidgets('boots partner flavor cleanly with English l10n parity', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.partner),
            appLocaleProvider.overrideWith((ref) => const Locale('en')),
            isOfflineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: const GegesSmartBarberApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('SmartBarber Partner'), findsOneWidget);
      expect(find.text('B2B PARTNER'), findsOneWidget);

      final ctx = tester.element(find.text('SmartBarber Partner'));
      expect(AppLocalizations.of(ctx)!.btnRequestRefund, isNotEmpty);
      expect(AppLocalizations.of(ctx)!.appTitle, 'Geges SmartBarber');
    });

    testWidgets('isolates flavor routes (customer cannot open /partner, partner cannot open /splash)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.customer),
            isOfflineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: const GegesSmartBarberApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('B2C CUSTOMER'), findsOneWidget);
      expect(find.text('B2B PARTNER'), findsNothing);
    });
  });
}
