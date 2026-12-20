import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final appFlavorProvider = Provider<AppFlavor>((ref) => AppFlavor.customer);

final appLocaleProvider = StateProvider<Locale?>((ref) => const Locale('id'));

final localePendingSyncProvider = Provider<bool>((ref) => false);

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  if (!Supabase.instance.isInitialized) return null;
  return Supabase.instance.client;
});

final isOfflineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  final initial = await connectivity.checkConnectivity();
  yield _isDisconnected(initial);
  await for (final results in connectivity.onConnectivityChanged) {
    yield _isDisconnected(results);
  }
});

bool _isDisconnected(List<ConnectivityResult> results) {
  if (results.isEmpty) return true;
  return results.every((result) => result == ConnectivityResult.none);
}
