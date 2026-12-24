import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/domain/promo_banner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class CustomerDiscoveryRepository {
  Future<List<Barbershop>> fetchBarbershops();
  Future<BarbershopDetail?> fetchBarbershopDetail(String tenantId);
  Future<List<PromoBanner>> fetchPromoBanners();
  Future<Set<String>> fetchFavoriteTenantIds(String userId);
  Future<void> addFavorite({required String userId, required String tenantId});
  Future<void> removeFavorite({required String userId, required String tenantId});
  Stream<ActiveTicket?> watchActiveTicket(String userId);
  Stream<int> watchUnreadNotificationsCount(String userId);
}

class SupabaseCustomerDiscoveryRepository implements CustomerDiscoveryRepository {
  SupabaseCustomerDiscoveryRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const String _tenantColumns =
      'id, slug, name, owner_name, address, google_maps_url, phone, instagram_handle, '
      'social_links, facilities, avatar_url, cover_url, open_time, close_time, '
      'chairs_count, wash_chairs_count, has_cashier_desk, allow_pay_at_shop, default_off_day, '
      'barber_selection_fee, is_open, is_active, latitude, longitude';

  static const String _serviceColumns =
      'id, tenant_id, service_group, name, description, price, price_max, '
      'is_starting_price, complexity_score, complexity_class, base_duration_min, '
      'is_active, sort_order';

  static const String _activeBoardColumns =
      'id, tenant_id, tenant_name, ticket_number, status, barber_name, chair_number, '
      'service_name, estimated_duration, estimated_start_time, arrived_at, expires_at, '
      'payment_status';

  @override
  Future<List<Barbershop>> fetchBarbershops() async {
    final rows = await _client
        .from('tenants')
        .select('$_tenantColumns, services($_serviceColumns)')
        .eq('is_active', true)
        .eq('services.is_active', true)
        .order('name')
        .order('sort_order', referencedTable: 'services')
        .limit(100);
    return rows.map(Barbershop.fromMap).toList(growable: false);
  }

  @override
  Future<BarbershopDetail?> fetchBarbershopDetail(String tenantId) async {
    if (!isValidUuid(tenantId)) return null;

    final tenantRow = await _client
        .from('tenants')
        .select(_tenantColumns)
        .eq('id', tenantId)
        .eq('is_active', true)
        .maybeSingle();
    if (tenantRow == null) return null;

    final results = await Future.wait<List<Map<String, dynamic>>>([
      _client
          .from('services')
          .select(_serviceColumns)
          .eq('tenant_id', tenantId)
          .eq('is_active', true)
          .order('sort_order'),
      _client
          .from('barbers')
          .select('id, name, is_active, is_reserve_chair')
          .eq('tenant_id', tenantId)
          .eq('is_active', true),
      _client
          .from('barber_service_prices')
          .select('barber_id, service_id, price')
          .eq('tenant_id', tenantId)
          .order('price'),
      _client
          .from('tenant_gallery_photos')
          .select('id, tenant_id, storage_path, caption, sort_order')
          .eq('tenant_id', tenantId)
          .order('sort_order'),
    ]);

    final serviceRows = results[0];
    final barberRows = results[1];
    final overrideRows = results[2];
    final galleryRows = results[3];

    final barberNames = <String, String>{};
    var activeBarbersCount = 0;
    for (final row in barberRows) {
      if (row['is_reserve_chair'] == true) continue;
      final id = row['id']?.toString() ?? '';
      final name = (row['name'] as String?)?.trim() ?? '';
      if (id.isNotEmpty && name.isNotEmpty) {
        barberNames[id] = name;
      }
      activeBarbersCount++;
    }

    final overridesByService = <String, List<BarberPriceOverride>>{};
    for (final row in overrideRows) {
      final barberId = row['barber_id']?.toString() ?? '';
      final serviceId = row['service_id']?.toString() ?? '';
      final barberName = barberNames[barberId] ?? '';
      final rawPrice = row['price'];
      final price = rawPrice is num && rawPrice.isFinite
          ? rawPrice.toDouble()
          : (double.tryParse(rawPrice?.toString() ?? '') ?? -1);
      if (barberId.isEmpty || serviceId.isEmpty || barberName.isEmpty || !price.isFinite || price < 0) {
        continue;
      }
      overridesByService.putIfAbsent(serviceId, () => []).add(
            BarberPriceOverride(
              barberId: barberId,
              barberName: barberName,
              serviceId: serviceId,
              price: price,
            ),
          );
    }

    final services = serviceRows.map((row) {
      final serviceId = row['id']?.toString() ?? '';
      final overrides = List<BarberPriceOverride>.unmodifiable(
        overridesByService[serviceId] ?? const [],
      );
      return BarbershopService.fromMap(row, barberOverrides: overrides);
    }).toList(growable: false);

    final gallery = galleryRows
        .map(
          (row) => GalleryPhoto.fromMap(
            row,
            resolvePublicUrl: (path) =>
                _client.storage.from('public-media').getPublicUrl(path),
          ),
        )
        .toList(growable: false);

    return BarbershopDetail(
      barbershop: Barbershop.fromMap(tenantRow, servicesOverride: services),
      services: services,
      gallery: gallery,
      activeBarbersCount: activeBarbersCount,
    );
  }

  @override
  Future<List<PromoBanner>> fetchPromoBanners() async {
    final rows = await _client
        .from('promo_banners')
        .select('id, tenant_id, title, subtitle, image_url, sort_order')
        .eq('is_active', true)
        .order('sort_order');
    return rows.map(PromoBanner.fromMap).toList(growable: false);
  }

  @override
  Future<Set<String>> fetchFavoriteTenantIds(String userId) async {
    final rows = await _client
        .from('favorite_tenants')
        .select('tenant_id')
        .eq('user_id', userId);
    return rows
        .map((row) => row['tenant_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  @override
  Future<void> addFavorite({
    required String userId,
    required String tenantId,
  }) async {
    // ignoreDuplicates avoids ON CONFLICT DO UPDATE (favorite_tenants has no UPDATE RLS grant).
    await _client.from('favorite_tenants').upsert(
      {'user_id': userId, 'tenant_id': tenantId},
      onConflict: 'user_id,tenant_id',
      ignoreDuplicates: true,
    );
  }

  @override
  Future<void> removeFavorite({
    required String userId,
    required String tenantId,
  }) async {
    await _client
        .from('favorite_tenants')
        .delete()
        .eq('user_id', userId)
        .eq('tenant_id', tenantId);
  }

  @override
  Stream<ActiveTicket?> watchActiveTicket(String userId) {
    late final StreamController<ActiveTicket?> controller;
    RealtimeChannel? channel;
    var hasEmitted = false;
    var seq = 0;

    Future<void> emitLatest() async {
      final currentSeq = ++seq;
      try {
        // Defense-in-depth filter alongside security_invoker RLS on queue_reservations.
        final rows = await _client
            .from('v_active_queue_board')
            .select(_activeBoardColumns)
            .eq('customer_id', userId)
            .order('estimated_start_time', ascending: true);
        if (controller.isClosed || currentSeq != seq) return;
        final tickets = rows.map(ActiveTicket.fromMap).toList()
          ..sort((a, b) {
            final prio = ActiveTicket.statusPriority(a.status)
                .compareTo(ActiveTicket.statusPriority(b.status));
            if (prio != 0) return prio;
            return a.estimatedStartTime.compareTo(b.estimatedStartTime);
          });
        hasEmitted = true;
        controller.add(tickets.isEmpty ? null : tickets.first);
      } on Object {
        // Preserve already-shown ticket/QR shortcut during transient network drops.
        if (!hasEmitted && !controller.isClosed && currentSeq == seq) {
          hasEmitted = true;
          controller.add(null);
        }
      }
    }

    controller = StreamController<ActiveTicket?>(
      onListen: () {
        unawaited(emitLatest());
        try {
          channel = _client
              .channel(
                'customer-active-ticket-$userId-${DateTime.now().microsecondsSinceEpoch}',
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'customer_id',
                  value: userId,
                ),
                callback: (_) => unawaited(emitLatest()),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                callback: (_) => unawaited(emitLatest()),
              )
              .subscribe();
        } on Object {
          // Keep initial snapshot active even if Realtime socket fails.
        }
      },
      onCancel: () async {
        final activeChannel = channel;
        channel = null;
        if (activeChannel != null) {
          try {
            await _client.removeChannel(activeChannel);
          } on Object {
            // Best-effort cleanup on disconnect.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Stream<int> watchUnreadNotificationsCount(String userId) {
    late final StreamController<int> controller;
    RealtimeChannel? channel;
    var hasEmitted = false;
    var seq = 0;

    Future<void> emitCount() async {
      final currentSeq = ++seq;
      try {
        final response = await _client
            .from('notifications')
            .select('id')
            .eq('user_id', userId)
            .eq('is_read', false)
            .count(CountOption.exact);
        if (controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(response.count);
      } on Object {
        // Preserve already-shown unread badge during transient network drops.
        if (!hasEmitted && !controller.isClosed && currentSeq == seq) {
          hasEmitted = true;
          controller.add(0);
        }
      }
    }

    controller = StreamController<int>(
      onListen: () {
        unawaited(emitCount());
        try {
          channel = _client
              .channel(
                'customer-unread-notif-$userId-${DateTime.now().microsecondsSinceEpoch}',
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'user_id',
                  value: userId,
                ),
                callback: (_) => unawaited(emitCount()),
              )
              .subscribe();
        } on Object {
          // Keep initial count active even if Realtime socket fails.
        }
      },
      onCancel: () async {
        final activeChannel = channel;
        channel = null;
        if (activeChannel != null) {
          try {
            await _client.removeChannel(activeChannel);
          } on Object {
            // Best-effort cleanup on disconnect.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }
}

class UnconfiguredCustomerDiscoveryRepository implements CustomerDiscoveryRepository {
  const UnconfiguredCustomerDiscoveryRepository();

  @override
  Future<void> addFavorite({required String userId, required String tenantId}) async {}

  @override
  Future<BarbershopDetail?> fetchBarbershopDetail(String tenantId) async => null;

  @override
  Future<List<Barbershop>> fetchBarbershops() async => const [];

  @override
  Future<Set<String>> fetchFavoriteTenantIds(String userId) async => const {};

  @override
  Future<List<PromoBanner>> fetchPromoBanners() async => const [];

  @override
  Future<void> removeFavorite({required String userId, required String tenantId}) async {}

  @override
  Stream<ActiveTicket?> watchActiveTicket(String userId) => Stream.value(null);

  @override
  Stream<int> watchUnreadNotificationsCount(String userId) => Stream.value(0);
}
