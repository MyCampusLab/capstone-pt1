import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/notifications/data/notifications_repository.dart';
import 'package:geges_smartbarber/features/notifications/domain/app_notification.dart';

final notificationsRepositoryProvider = Provider<NotificationsRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredNotificationsRepository();
  return SupabaseNotificationsRepository(client: client);
});

final notificationsStreamProvider = StreamProvider.autoDispose<List<AppNotification>>((ref) {
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  if (userId == null) return Stream<List<AppNotification>>.value(const []);
  return ref.watch(notificationsRepositoryProvider).watchNotifications(userId);
});

class NotificationsActionController extends StateNotifier<bool> {
  NotificationsActionController(this._ref) : super(false);

  final Ref _ref;

  Future<bool> markAsRead(AppNotification notification) async {
    if (notification.isRead) return true;
    final userId = _ref.read(authUserProvider).valueOrNull?.id;
    if (userId == null) return false;
    final link = _ref.keepAlive();
    try {
      await _ref.read(notificationsRepositoryProvider).markAsRead(
            userId: userId,
            notificationId: notification.id,
          );
      _ref
        ..invalidate(unreadNotificationsCountProvider)
        ..invalidate(notificationsStreamProvider);
      return true;
    } on Object {
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> markAllAsRead() async {
    if (state) return false;
    final userId = _ref.read(authUserProvider).valueOrNull?.id;
    if (userId == null) return false;
    final link = _ref.keepAlive();
    state = true;
    try {
      await _ref.read(notificationsRepositoryProvider).markAllAsRead(userId);
      _ref
        ..invalidate(unreadNotificationsCountProvider)
        ..invalidate(notificationsStreamProvider);
      return true;
    } on Object {
      return false;
    } finally {
      if (mounted) {
        state = false;
      }
      link.close();
    }
  }
}

final notificationsActionProvider =
    StateNotifierProvider.autoDispose<NotificationsActionController, bool>(
  NotificationsActionController.new,
);
