import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_router.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/widgets/offline_status_banner.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';

class GegesSmartBarberApp extends ConsumerStatefulWidget {
  const GegesSmartBarberApp({super.key});

  @override
  ConsumerState<GegesSmartBarberApp> createState() => _GegesSmartBarberAppState();
}

class _GegesSmartBarberAppState extends ConsumerState<GegesSmartBarberApp> {
  String? _hydratedLocaleUserId;

  void _hydrateLocaleFromUser(AuthUser? user, {required bool postFrame}) {
    if (user == null) {
      _hydratedLocaleUserId = null;
      return;
    }
    if (_hydratedLocaleUserId == user.id) return;
    _hydratedLocaleUserId = user.id;

    final preferred = user.preferredLocale;
    if (preferred != 'en' && preferred != 'id') return;
    if (ref.read(localePendingSyncProvider)) return;

    final targetUserId = user.id;
    final targetLocale = preferred!;

    void applyLocale() {
      if (!mounted || _hydratedLocaleUserId != targetUserId) return;
      if (ref.read(appLocaleProvider)?.languageCode != targetLocale) {
        ref.read(appLocaleProvider.notifier).state = Locale(targetLocale);
      }
    }

    if (postFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) => applyLocale());
    } else {
      applyLocale();
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = ref.watch(appFlavorProvider);
    final router = ref.watch(appRouterProvider);
    final locale = ref.watch(appLocaleProvider);
    final isOffline = ref.watch(isOfflineProvider).valueOrNull ?? false;

    ref.listen<AsyncValue<AuthUser?>>(
      authUserProvider,
      (_, next) {
        if (next is AsyncData<AuthUser?>) {
          _hydrateLocaleFromUser(next.value, postFrame: false);
        }
      },
    );
    final currentUser = ref.read(authUserProvider).valueOrNull;
    if (currentUser != null && _hydratedLocaleUserId != currentUser.id) {
      _hydrateLocaleFromUser(currentUser, postFrame: true);
    }

    return MaterialApp.router(
      title: flavor.displayName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(isPartner: flavor.isPartner),
      darkTheme: AppTheme.dark(isPartner: flavor.isPartner),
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
      builder: (context, child) {
        final l10n = AppLocalizations.of(context);
        return OfflineStatusBanner(
          isOffline: isOffline,
          message: l10n?.offlineStatusBanner ??
              (locale?.languageCode == 'en'
                  ? 'Offline — Queue updates paused'
                  : 'Offline — Status antrean dijeda'),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
