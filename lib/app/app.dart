import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/widgets/offline_status_banner.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';

class GegesSmartBarberApp extends ConsumerWidget {
  const GegesSmartBarberApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final router = ref.watch(appRouterProvider);
    final locale = ref.watch(appLocaleProvider);
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;

    return MaterialApp.router(
      title: flavor.displayName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (context, child) => OfflineStatusBanner(
        isOffline: isOffline,
        message: locale?.languageCode == 'en'
            ? 'Offline — Queue updates paused'
            : 'Offline — Status antrean dijeda',
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
