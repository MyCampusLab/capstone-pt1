import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/notifications/domain/app_notification.dart';
import 'package:geges_smartbarber/features/notifications/presentation/providers/notifications_providers.dart';
import 'package:go_router/go_router.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  (IconData icon, Color color) _iconFor(NotificationCategory category) => switch (category) {
        NotificationCategory.queue => (Icons.confirmation_num_outlined, AppColors.primary),
        NotificationCategory.payment => (Icons.payments_outlined, AppColors.success),
        NotificationCategory.refund => (Icons.assignment_return_outlined, AppColors.warning),
        NotificationCategory.tenant => (Icons.storefront_outlined, AppColors.infoText),
        NotificationCategory.system => (Icons.notifications_none_rounded, AppColors.textSecondary),
      };

  Future<void> _onTapItem(
    BuildContext context,
    WidgetRef ref,
    AppNotification item,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final markFuture = ref.read(notificationsActionProvider.notifier).markAsRead(item);
    final target = item.deepLinkPath;
    if (target != null && context.mounted) {
      await context.push(target);
    }
    final ok = await markFuture;
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Gagal memperbarui status baca notifikasi.'),
            backgroundColor: AppColors.dangerSolid,
          ),
        );
    }
  }

  Future<void> _onMarkAll(BuildContext context, WidgetRef ref) async {
    unawaited(HapticFeedback.selectionClick());
    final ok = await ref.read(notificationsActionProvider.notifier).markAllAsRead();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Semua notifikasi ditandai sudah dibaca.'
                : 'Gagal menandai notifikasi. Periksa koneksi internetmu.',
          ),
          backgroundColor: ok ? AppColors.surfaceElevated : AppColors.dangerSolid,
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(notificationsStreamProvider);
    final isMarkingAll = ref.watch(notificationsActionProvider);
    final items = itemsAsync.valueOrNull ?? const <AppNotification>[];
    final hasUnread = items.any((item) => !item.isRead);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Notifikasi'),
        actions: [
          if (hasUnread)
            IconButton(
              key: const Key('notifications_mark_all_btn'),
              tooltip: 'Tandai Semua Dibaca',
              onPressed: isMarkingAll ? null : () => unawaited(_onMarkAll(context, ref)),
              icon: const Icon(Icons.done_all_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: itemsAsync.when(
          loading: () => const AppListCardSkeleton(itemCount: 4),
          error: (_, __) => AppErrorView(
            title: 'Gagal Memuat Notifikasi',
            message: 'Periksa koneksi internetmu lalu coba lagi.',
            onRetry: () => ref.invalidate(notificationsStreamProvider),
          ),
          data: (notifications) => RefreshIndicator(
            color: AppColors.primary,
            backgroundColor: AppColors.surfaceElevated,
            onRefresh: () async {
              ref.invalidate(notificationsStreamProvider);
              await ref
                  .read(notificationsStreamProvider.future)
                  .catchError((_) => const <AppNotification>[]);
            },
            child: notifications.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      SizedBox(height: 36),
                      AppEmptyState(
                        icon: Icons.notifications_none_rounded,
                        title: 'Belum Ada Notifikasi',
                        message:
                            'Pembaruan antrean, status pembayaran, dan info kemitraan akan muncul di sini.',
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    itemCount: notifications.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final item = notifications[index];
                      final (icon, color) = _iconFor(item.category);
                      final dateStr = formatJakartaDateKey(item.createdAt);
                      final reduceMotion = AppMotion.reduceMotion(context);
                      final animDuration = reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 220);
                      final tileBg =
                          item.isRead ? AppColors.surface : AppColors.activeTicketBg;
                      return TweenAnimationBuilder<Color?>(
                        key: Key('notification_item_${item.id}'),
                        tween: ColorTween(end: tileBg),
                        duration: animDuration,
                        curve: AppMotion.customerCurve,
                        builder: (context, animatedBg, child) => Material(
                          color: animatedBg ?? tileBg,
                          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                          child: child,
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                          onTap: () => unawaited(_onTapItem(context, ref, item)),
                          child: AnimatedContainer(
                            duration: animDuration,
                            curve: AppMotion.customerCurve,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                              border: Border.all(
                                color: item.isRead
                                    ? AppColors.border
                                    : AppColors.primary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                                  ),
                                  child: Icon(icon, color: color, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.title,
                                              style: AppTypography.cardTitle.copyWith(fontSize: 14),
                                            ),
                                          ),
                                          if (!item.isRead) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              key: Key('notification_unread_dot_${item.id}'),
                                              width: 8,
                                              height: 8,
                                              decoration: const BoxDecoration(
                                                color: AppColors.primary,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (item.body.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          item.body,
                                          style: AppTypography.helper.copyWith(
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 6),
                                      Text(
                                        '$dateStr • ${formatTimeWib(item.createdAt)}',
                                        style: AppTypography.monoMetric.copyWith(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
