import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnerDashboardRepository {
  Future<PartnerDashboardSummary> fetchDashboardSummary(String tenantId);

  Stream<PartnerDashboardSummary> watchDashboardSummary(String tenantId);

  Future<bool> setOperationalStatus({
    required String tenantId,
    required bool isOpen,
  });
}

class SupabasePartnerDashboardRepository implements PartnerDashboardRepository {
  SupabasePartnerDashboardRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);

  @override
  Future<PartnerDashboardSummary> fetchDashboardSummary(String tenantId) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      throw PartnerDashboardFailure.invalidTenantId();
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_dashboard_summary',
        params: {'p_tenant_id': cleanTenantId},
      );
      if (result is Map<String, dynamic>) {
        return PartnerDashboardSummary.fromMap(result);
      }
      if (result is Map) {
        return PartnerDashboardSummary.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerDashboardFailure(
        code: 'invalid_response',
        message: 'Format data dasbor tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerDashboardFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerDashboardSummary> watchDashboardSummary(String tenantId) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<PartnerDashboardSummary>.error(
        PartnerDashboardFailure.invalidTenantId(),
      );
    }

    late final StreamController<PartnerDashboardSummary> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerDashboardSummary? lastSummary;
    var isRealtimeConnected = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void emitRealtimeState({required bool connected}) {
      if (cancelled || controller.isClosed || isRealtimeConnected == connected) return;
      isRealtimeConnected = connected;
      final current = lastSummary;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastSummary = updated;
        controller.add(updated);
      }
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final summary = await fetchDashboardSummary(cleanTenantId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = summary.copyWith(isRealtimeConnected: isRealtimeConnected);
        lastSummary = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerDashboardFailure.fromError(error);
        if (!hasEmitted || failure.isAuthBlocked) {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<PartnerDashboardSummary>(
      onListen: () {
        unawaited(emitLatest());
        try {
          // Assign before chaining so onCancel always removes partially created channels.
          final created = _client.channel(
            'partner-dash-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'unmatched_payment_notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
            switch (status) {
              case RealtimeSubscribeStatus.subscribed:
                final wasDisconnected = !isRealtimeConnected;
                emitRealtimeState(connected: true);
                if (wasDisconnected && hasEmitted) {
                  scheduleEmit();
                }
              case RealtimeSubscribeStatus.channelError:
              case RealtimeSubscribeStatus.timedOut:
              case RealtimeSubscribeStatus.closed:
                emitRealtimeState(connected: false);
            }
          });
        } on Object {
          emitRealtimeState(connected: false);
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        final activeChannel = channel;
        channel = null;
        if (activeChannel != null) {
          await _client.removeChannel(activeChannel);
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<bool> setOperationalStatus({
    required String tenantId,
    required bool isOpen,
  }) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      throw PartnerDashboardFailure.invalidTenantId();
    }
    try {
      final result = await _client.rpc<dynamic>(
        'set_tenant_operational_status',
        params: {
          'p_tenant_id': cleanTenantId,
          'p_is_open': isOpen,
        },
      );
      if (result is Map && result.containsKey('is_open')) {
        return result['is_open'] == true;
      }
      return isOpen;
    } on Object catch (error) {
      throw PartnerDashboardFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerDashboardRepository implements PartnerDashboardRepository {
  const UnconfiguredPartnerDashboardRepository();

  @override
  Future<PartnerDashboardSummary> fetchDashboardSummary(String tenantId) =>
      Future<PartnerDashboardSummary>.error(PartnerDashboardFailure.unconfigured());

  @override
  Stream<PartnerDashboardSummary> watchDashboardSummary(String tenantId) =>
      Stream<PartnerDashboardSummary>.error(PartnerDashboardFailure.unconfigured());

  @override
  Future<bool> setOperationalStatus({
    required String tenantId,
    required bool isOpen,
  }) =>
      Future<bool>.error(PartnerDashboardFailure.unconfigured());
}
