import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/app/app.dart';
import 'package:geges_smartbarber/core/config/app_env.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/widgets/app_state_views.dart';
import 'package:geges_smartbarber/firebase_options.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> bootstrap(AppFlavor flavor) async {
  WidgetsFlutterBinding.ensureInitialized();

  ErrorWidget.builder = (details) => AppErrorView(
        title: 'Terjadi Gangguan Tampilan',
        message: kDebugMode
            ? details.exceptionAsString()
            : 'Mohon muat ulang halaman ini.',
      );

  var savedLocaleCode = 'id';
  var localePendingSync = false;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('preferred_locale') == 'en') {
      savedLocaleCode = 'en';
    }
    localePendingSync = prefs.getBool('preferred_locale_pending_sync') ?? false;
  } on Object {
    // Fall back safely to Indonesian when local preferences are unavailable.
  }

  if (AppEnv.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppEnv.supabaseUrl,
      publishableKey: AppEnv.supabaseAnonKey,
    );
  }

  // Firebase is strictly push-only (FCM); allow boot without failing local/dev builds.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } on Object catch (error) {
    if (kDebugMode) {
      debugPrint('Firebase push init skipped: $error');
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        appFlavorProvider.overrideWithValue(flavor),
        appLocaleProvider.overrideWith((ref) => Locale(savedLocaleCode)),
        localePendingSyncProvider.overrideWithValue(localePendingSync),
      ],
      child: const GegesSmartBarberApp(),
    ),
  );
}
