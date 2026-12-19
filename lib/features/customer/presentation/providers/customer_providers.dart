import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/data/customer_discovery_repository.dart';
import 'package:geges_smartbarber/features/customer/data/location_service.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/domain/location_state.dart';
import 'package:geges_smartbarber/features/customer/domain/promo_banner.dart';
import 'package:url_launcher/url_launcher.dart';

final clockNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final locationServiceProvider = Provider<LocationService>(
  (ref) => const GeolocatorLocationService(),
);

final externalUrlLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (uri) async {
    if (!isSafeExternalUri(uri)) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  },
);

final customerDiscoveryRepositoryProvider = Provider<CustomerDiscoveryRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredCustomerDiscoveryRepository();
  return SupabaseCustomerDiscoveryRepository(client: client);
});

class CustomerLocationController extends StateNotifier<CustomerLocation> {
  CustomerLocationController(this._locationService) : super(const CustomerLocation());

  final LocationService _locationService;

  Future<void> refresh() async {
    if (state.isLoading) return;
    final previous = state;
    state = state.copyWith(
      isLoading: true,
      label: previous.hasLocation ? previous.label : 'Menentukan lokasi...',
    );
    final next = await _locationService.resolveCurrentLocation();
    if (!mounted) return;
    if (!next.hasLocation && previous.hasLocation) {
      state = previous.copyWith(isLoading: false);
      return;
    }
    state = next;
  }
}

final customerLocationProvider =
    StateNotifierProvider<CustomerLocationController, CustomerLocation>(
  (ref) => CustomerLocationController(ref.watch(locationServiceProvider)),
);

final barbershopsProvider = FutureProvider<List<Barbershop>>(
  (ref) => ref.watch(customerDiscoveryRepositoryProvider).fetchBarbershops(),
);

final promoBannersProvider = FutureProvider<List<PromoBanner>>(
  (ref) => ref.watch(customerDiscoveryRepositoryProvider).fetchPromoBanners(),
);

final searchQueryProvider = StateProvider<String>((ref) => '');

final filteredBarbershopsProvider = Provider<AsyncValue<List<Barbershop>>>((ref) {
  final shopsAsync = ref.watch(barbershopsProvider);
  final query = ref.watch(searchQueryProvider);
  final location = ref.watch(customerLocationProvider);

  return shopsAsync.whenData((shops) {
    final filtered = query.trim().isEmpty
        ? List<Barbershop>.of(shops)
        : shops.where((shop) => shop.matchesQuery(query)).toList();

    if (location.hasLocation) {
      final originalOrder = <String, int>{
        for (var i = 0; i < filtered.length; i++) filtered[i].id: i,
      };
      filtered.sort((a, b) {
        final da = a.distanceKmFrom(location.latitude, location.longitude);
        final db = b.distanceKmFrom(location.latitude, location.longitude);
        if (da != null && db != null) {
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
        } else if (da != null) {
          return -1;
        } else if (db != null) {
          return 1;
        }
        return (originalOrder[a.id] ?? 0).compareTo(originalOrder[b.id] ?? 0);
      });
    }

    return List<Barbershop>.unmodifiable(filtered);
  });
});

final activeTicketProvider = StreamProvider<ActiveTicket?>((ref) {
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  if (userId == null) return Stream.value(null);
  return ref.watch(customerDiscoveryRepositoryProvider).watchActiveTicket(userId);
});

final unreadNotificationsCountProvider = StreamProvider<int>((ref) {
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  if (userId == null) return Stream.value(0);
  return ref
      .watch(customerDiscoveryRepositoryProvider)
      .watchUnreadNotificationsCount(userId);
});

class FavoritesController extends StateNotifier<AsyncValue<Set<String>>> {
  FavoritesController({
    required CustomerDiscoveryRepository repository,
    required String? userId,
  })  : _repository = repository,
        _userId = userId,
        super(const AsyncValue.loading()) {
    unawaited(load());
  }

  final CustomerDiscoveryRepository _repository;
  final String? _userId;
  final Set<String> _inFlight = {};

  Future<void> load() async {
    final uid = _userId;
    if (uid == null) {
      state = const AsyncValue.data(<String>{});
      return;
    }
    try {
      final ids = await _repository.fetchFavoriteTenantIds(uid);
      if (!mounted) return;
      // Preserve in-flight optimistic toggles if load() completes concurrently.
      if (_inFlight.isEmpty) {
        state = AsyncValue.data(Set<String>.unmodifiable(ids));
      } else {
        final current = state.valueOrNull ?? const <String>{};
        final merged = Set<String>.of(ids);
        for (final tid in _inFlight) {
          if (current.contains(tid)) {
            merged.add(tid);
          } else {
            merged.remove(tid);
          }
        }
        state = AsyncValue.data(Set<String>.unmodifiable(merged));
      }
    } on Object catch (e, st) {
      if (!mounted) return;
      if (!state.hasValue) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<bool> toggleFavorite(String tenantId) async {
    final uid = _userId;
    if (uid == null || tenantId.isEmpty || !state.hasValue || _inFlight.contains(tenantId)) {
      return false;
    }

    _inFlight.add(tenantId);
    final current = Set<String>.of(state.valueOrNull ?? const <String>{});
    final wasFavorite = current.contains(tenantId);
    if (wasFavorite) {
      current.remove(tenantId);
    } else {
      current.add(tenantId);
    }
    state = AsyncValue.data(Set<String>.unmodifiable(current));

    try {
      if (wasFavorite) {
        await _repository.removeFavorite(userId: uid, tenantId: tenantId);
      } else {
        await _repository.addFavorite(userId: uid, tenantId: tenantId);
      }
      return true;
    } on Object {
      if (mounted) {
        // Revert only this tenantId so concurrent toggles on other shops are preserved.
        final latest = Set<String>.of(state.valueOrNull ?? const <String>{});
        if (wasFavorite) {
          latest.add(tenantId);
        } else {
          latest.remove(tenantId);
        }
        state = AsyncValue.data(Set<String>.unmodifiable(latest));
      }
      return false;
    } finally {
      _inFlight.remove(tenantId);
    }
  }
}

final favoriteTenantIdsProvider =
    StateNotifierProvider<FavoritesController, AsyncValue<Set<String>>>((ref) {
  final repository = ref.watch(customerDiscoveryRepositoryProvider);
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  return FavoritesController(repository: repository, userId: userId);
});

final barbershopDetailProvider =
    FutureProvider.autoDispose.family<BarbershopDetail?, String>(
  (ref, tenantId) =>
      ref.watch(customerDiscoveryRepositoryProvider).fetchBarbershopDetail(tenantId),
);
