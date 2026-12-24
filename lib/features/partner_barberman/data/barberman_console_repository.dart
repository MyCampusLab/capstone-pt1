import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class BarbermanConsoleRepository {
  Future<BarbermanChairConsole> fetchChairConsole();

  Stream<BarbermanChairConsole> watchChairConsole({
    required String tenantId,
    Stream<void>? refreshTrigger,
  });

  Future<bool> toggleDutyStatus({required bool isOnDuty});

  Future<void> setBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  });

  Future<void> transitionChairQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  });

  Future<BarbermanCallResult> callCustomer({required String reservationId});
}

class SupabaseBarbermanConsoleRepository implements BarbermanConsoleRepository {
  SupabaseBarbermanConsoleRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const Duration _realtimeDebounce = Duration(milliseconds: 150);

  @override
  Future<BarbermanChairConsole> fetchChairConsole() async {
    try {
      final result = await _client.rpc<dynamic>('get_barberman_chair_console');
      if (result is Map<String, dynamic>) {
        return BarbermanChairConsole.fromMap(result);
      }
      if (result is Map) {
        return BarbermanChairConsole.fromMap(Map<String, dynamic>.from(result));
      }
      throw const BarbermanConsoleFailure(
        code: 'invalid_response',
        message: 'Format data konsol kursi tidak valid.',
      );
    } on Object catch (error) {
      throw BarbermanConsoleFailure.fromError(error);
    }
  }

  @override
  Stream<BarbermanChairConsole> watchChairConsole({
    required String tenantId,
    Stream<void>? refreshTrigger,
  }) {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) {
      return Stream<BarbermanChairConsole>.error(BarbermanConsoleFailure.invalidTenantId());
    }

    late final StreamController<BarbermanChairConsole> controller;
    RealtimeChannel? channel;
    // Cancelled in detach(), which runs on onCancel and auth-blocked termination.
    // ignore: cancel_subscriptions
    StreamSubscription<void>? triggerSub;
    Timer? debounceTimer;
    BarbermanChairConsole? lastSnapshot;
    var channelSubscribed = false;
    var displayConnected = false;
    var hasSubscribedOnce = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detach() {
      debounceTimer?.cancel();
      final sub = triggerSub;
      triggerSub = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
      final active = channel;
      channel = null;
      if (active != null) {
        try {
          unawaited(_client.removeChannel(active).catchError((_) => ''));
        } on Object {
          // Best-effort cleanup on disconnect.
        }
      }
    }

    late void Function() scheduleEmit;

    void setDisplayConnected({required bool connected}) {
      if (cancelled || controller.isClosed || displayConnected == connected) return;
      displayConnected = connected;
      final current = lastSnapshot;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastSnapshot = updated;
        controller.add(updated);
      }
    }

    void setChannelSubscribed({required bool subscribed}) {
      if (cancelled || controller.isClosed) return;
      final reconnected = hasSubscribedOnce && !channelSubscribed && subscribed;
      if (subscribed) hasSubscribedOnce = true;
      channelSubscribed = subscribed;
      setDisplayConnected(connected: subscribed);
      if (reconnected && hasEmitted) scheduleEmit();
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final data = await fetchChairConsole();
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        displayConnected = channelSubscribed;
        final decorated = data.copyWith(isRealtimeConnected: channelSubscribed);
        lastSnapshot = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = BarbermanConsoleFailure.fromError(error);
        if (failure.isAuthBlocked || failure.code == 'barber_chair_not_linked') {
          cancelled = true;
          detach();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        } else {
          // Keep channelSubscribed intact so the next successful fetch restores LIVE.
          setDisplayConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<BarbermanChairConsole>(
      onListen: () {
        if (refreshTrigger != null) {
          triggerSub = refreshTrigger.listen((_) => scheduleEmit());
        }
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'barber-chair-$cleanTenant-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenant,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'barbers',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenant,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: cleanTenant,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                setChannelSubscribed(subscribed: status == RealtimeSubscribeStatus.subscribed);
              });
        } on Object {
          setChannelSubscribed(subscribed: false);
        }
      },
      onCancel: () {
        cancelled = true;
        detach();
      },
    );

    return controller.stream;
  }

  @override
  Future<bool> toggleDutyStatus({required bool isOnDuty}) async {
    try {
      final result = await _client.rpc<dynamic>(
        'toggle_barberman_duty_status',
        params: {'p_is_on_duty': isOnDuty},
      );
      if (result is Map && result['is_on_duty'] is bool) {
        return result['is_on_duty'] as bool;
      }
      return isOnDuty;
    } on Object catch (error) {
      throw BarbermanConsoleFailure.fromError(error);
    }
  }

  @override
  Future<void> setBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  }) async {
    final cleanId = barberId.trim();
    if (!isValidUuid(cleanId)) {
      throw const BarbermanConsoleFailure(
        code: 'barber_chair_not_linked',
        message: 'ID kursi kapster tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_barber_break_status',
        params: {
          'p_barber_id': cleanId,
          'p_is_on_duty': isOnDuty,
          if (!isOnDuty && breakReason != null && breakReason.trim().isNotEmpty)
            'p_break_reason': breakReason.trim(),
        },
      );
    } on Object catch (error) {
      throw BarbermanConsoleFailure.fromError(error);
    }
  }

  @override
  Future<void> transitionChairQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  }) async {
    final cleanId = reservationId.trim();
    if (!isValidUuid(cleanId)) {
      throw const BarbermanConsoleFailure(
        code: 'reservation_not_found',
        message: 'ID antrean tidak valid.',
      );
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'transition_queue_status',
        params: {
          'p_reservation_id': cleanId,
          'p_new_status': newStatus,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw BarbermanConsoleFailure.fromError(error);
    }
  }

  @override
  Future<BarbermanCallResult> callCustomer({required String reservationId}) async {
    final cleanId = reservationId.trim();
    if (!isValidUuid(cleanId)) {
      throw const BarbermanConsoleFailure(
        code: 'reservation_not_found',
        message: 'ID antrean tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'call_barberman_queue_customer',
        params: {'p_reservation_id': cleanId},
      );
      if (result is Map<String, dynamic>) {
        return BarbermanCallResult.fromMap(result);
      }
      if (result is Map) {
        return BarbermanCallResult.fromMap(Map<String, dynamic>.from(result));
      }
      throw const BarbermanConsoleFailure(
        code: 'invalid_response',
        message: 'Format respons panggilan tidak valid.',
      );
    } on Object catch (error) {
      throw BarbermanConsoleFailure.fromError(error);
    }
  }
}

class UnconfiguredBarbermanConsoleRepository implements BarbermanConsoleRepository {
  const UnconfiguredBarbermanConsoleRepository();

  static const _failure = BarbermanConsoleFailure(
    code: 'unconfigured',
    message: 'Koneksi layanan belum dikonfigurasi.',
  );

  @override
  Future<BarbermanChairConsole> fetchChairConsole() async => throw _failure;

  @override
  Stream<BarbermanChairConsole> watchChairConsole({
    required String tenantId,
    Stream<void>? refreshTrigger,
  }) =>
      Stream<BarbermanChairConsole>.error(_failure);

  @override
  Future<bool> toggleDutyStatus({required bool isOnDuty}) async => throw _failure;

  @override
  Future<void> setBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  }) async =>
      throw _failure;

  @override
  Future<void> transitionChairQueueStatus({
    required String reservationId,
    required String newStatus,
    String? note,
  }) async =>
      throw _failure;

  @override
  Future<BarbermanCallResult> callCustomer({required String reservationId}) async => throw _failure;
}
