import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';

enum NotificationCategory {
  queue,
  payment,
  refund,
  tenant,
  system;

  static NotificationCategory fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'payment' => NotificationCategory.payment,
      'refund' => NotificationCategory.refund,
      'tenant' => NotificationCategory.tenant,
      'system' => NotificationCategory.system,
      _ => NotificationCategory.queue,
    };
  }
}

@immutable
class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.category,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.tenantId,
    this.reservationId,
  });

  factory AppNotification.fromMap(Map<String, dynamic> map) => AppNotification(
        id: map['id']?.toString() ?? '',
        userId: map['user_id']?.toString() ?? '',
        tenantId: _cleanOptional(map['tenant_id']),
        reservationId: _cleanOptional(map['reservation_id']),
        category: NotificationCategory.fromRaw(map['category']?.toString()),
        title: _cleanOptional(map['title']) ?? 'Notifikasi',
        body: _cleanOptional(map['body']) ?? '',
        isRead: map['is_read'] == true,
        createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  final String id;
  final String userId;
  final String? tenantId;
  final String? reservationId;
  final NotificationCategory category;
  final String title;
  final String body;
  final bool isRead;
  final DateTime createdAt;

  String? get deepLinkPath {
    if (category == NotificationCategory.tenant) {
      return AppRoutes.specialOrders;
    }
    final resId = reservationId;
    if (resId != null && isValidUuid(resId)) {
      return AppRoutes.bookingDetailPath(resId);
    }
    return null;
  }

  static String? _cleanOptional(Object? value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
