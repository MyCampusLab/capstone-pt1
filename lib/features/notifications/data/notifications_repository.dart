import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/notifications/domain/app_notification.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class NotificationsRepository {
  Future<List<AppNotification>> fetchNotifications(String userId);

  Stream<List<AppNotification>> watchNotifications(String userId);

  Future<void> markAsRead({required String userId, required String notificationId});

  Future<void> markAllAsRead(String userId);
}

class SupabaseNotificationsRepository implements NotificationsRepository {
  SupabaseNotificationsRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const String _columns =
      'id, user_id, tenant_id, reservation_id, category, title, body, is_read, created_at';

  @override
  Future<List<AppNotification>> fetchNotifications(String userId) async {
    if (!isValidUuid(userId)) return const [];
    final rows = await _client
        .from('notifications')
        .select(_columns)
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map(AppNotification.fromMap).toList(growable: false);
  }

  @override
  Stream<List<AppNotification>> watchNotifications(String userId) {
    late final StreamController<List<AppNotification>> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final items = await fetchNotifications(userId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(items);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(error);
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<List<AppNotification>>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(userId)) return;
        try {
          channel = _client
              .channel('notifications-$userId-${DateTime.now().microsecondsSinceEpoch}')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'user_id',
                  value: userId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Keep initial snapshot active if Realtime socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup before closing stream controller.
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
  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  }) async {
    if (!isValidUuid(userId) || !isValidUuid(notificationId)) return;
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('id', notificationId)
        .eq('user_id', userId);
  }

  @override
  Future<void> markAllAsRead(String userId) async {
    if (!isValidUuid(userId)) return;
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', userId)
        .eq('is_read', false);
  }
}

class UnconfiguredNotificationsRepository implements NotificationsRepository {
  const UnconfiguredNotificationsRepository();

  @override
  Future<List<AppNotification>> fetchNotifications(String userId) async => const [];

  @override
  Stream<List<AppNotification>> watchNotifications(String userId) =>
      Stream<List<AppNotification>>.value(const []);

  @override
  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  }) async {}

  @override
  Future<void> markAllAsRead(String userId) async {}
}
