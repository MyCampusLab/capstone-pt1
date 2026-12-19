import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:geges_smartbarber/features/bookings/presentation/providers/bookings_providers.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/booking_action_sheets.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/booking_history_card.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:go_router/go_router.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class MyBookingsScreen extends ConsumerWidget {
  const MyBookingsScreen({super.key});

  Future<void> _rateFromCard(
    BuildContext context,
    WidgetRef ref,
    CustomerBooking booking,
  ) async {
    final result = await showBookingRatingSheet(context, booking.tenantName);
    if (result == null || !context.mounted) return;
    final sub = ref.listenManual(bookingDetailActionProvider(booking.id), (_, __) {});
    try {
      final notifier = ref.read(bookingDetailActionProvider(booking.id).notifier);
      final ok = await notifier.submitRating(
        stars: result.stars,
        feedback: result.feedback,
      );
      if (!context.mounted) return;
      final actionState = ref.read(bookingDetailActionProvider(booking.id));
      final message = ok ? actionState.feedbackMessage : actionState.errorMessage;
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              backgroundColor: ok ? AppColors.surfaceElevated : _errorSnackBg,
            ),
          );
        notifier.clearMessages();
      }
    } finally {
      sub.close();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookingsAsync = ref.watch(myBookingsStreamProvider);
    final nowUtc = ref.watch(clockNowProvider)().toUtc();
    final bookings = bookingsAsync.valueOrNull ?? const <CustomerBooking>[];

    final grouped = <BookingTabCategory, List<CustomerBooking>>{
      for (final cat in BookingTabCategory.values) cat: <CustomerBooking>[],
    };
    for (final booking in bookings) {
      grouped[booking.tabCategoryAt(nowUtc)]!.add(booking);
    }

    return DefaultTabController(
      length: BookingTabCategory.values.length,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Antrean Saya'),
          actions: [
            TextButton.icon(
              key: const Key('bookings_kemitraan_btn'),
              onPressed: () => unawaited(context.push(AppRoutes.specialOrders)),
              icon: const Icon(Icons.storefront_outlined, size: 18),
              label: const Text('Kemitraan'),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: AppColors.primary,
            labelColor: AppColors.primaryLight,
            unselectedLabelColor: AppColors.textMuted,
            dividerColor: AppColors.border,
            tabs: [
              for (final category in BookingTabCategory.values)
                Tab(
                  key: Key('bookings_tab_${category.name}'),
                  text: grouped[category]!.isEmpty
                      ? category.label
                      : '${category.label} (${grouped[category]!.length})',
                ),
            ],
          ),
        ),
        body: bookingsAsync.when(
          loading: () => const Center(child: AppLoadingIndicator()),
          error: (error, _) {
            final msg = error is BookingActionFailure
                ? error.message
                : 'Periksa koneksi internet Anda lalu coba muat ulang riwayat antrean.';
            return AppErrorView(
              title: 'Gagal Memuat Antrean',
              message: msg,
              onRetry: () => ref.invalidate(myBookingsStreamProvider),
            );
          },
          data: (_) => TabBarView(
            children: [
              for (final category in BookingTabCategory.values)
                _BookingsTabPane(
                  category: category,
                  items: grouped[category]!,
                  nowUtc: nowUtc,
                  onRefresh: () async {
                    ref.invalidate(myBookingsStreamProvider);
                    await ref.read(myBookingsStreamProvider.future).catchError(
                          (_) => const <CustomerBooking>[],
                        );
                  },
                  onOpenDetail: (booking) => unawaited(
                    context.push(AppRoutes.bookingDetailPath(booking.id)),
                  ),
                  onPayNow: (booking) => unawaited(
                    context.push(AppRoutes.paymentPath(booking.id)),
                  ),
                  onRate: (booking) => unawaited(_rateFromCard(context, ref, booking)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingsTabPane extends StatefulWidget {
  const _BookingsTabPane({
    required this.category,
    required this.items,
    required this.nowUtc,
    required this.onRefresh,
    required this.onOpenDetail,
    required this.onPayNow,
    required this.onRate,
  });

  final BookingTabCategory category;
  final List<CustomerBooking> items;
  final DateTime nowUtc;
  final Future<void> Function() onRefresh;
  final ValueChanged<CustomerBooking> onOpenDetail;
  final ValueChanged<CustomerBooking> onPayNow;
  final ValueChanged<CustomerBooking> onRate;

  @override
  State<_BookingsTabPane> createState() => _BookingsTabPaneState();
}

class _BookingsTabPaneState extends State<_BookingsTabPane>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  (IconData icon, String title, String message) _emptyMeta() => switch (widget.category) {
        BookingTabCategory.unpaid => (
            Icons.payments_outlined,
            'Tidak Ada Tagihan Aktif',
            'Semua reservasi yang menunggu pembayaran akan muncul di sini.',
          ),
        BookingTabCategory.scheduled => (
            Icons.qr_code_2_rounded,
            'Belum Ada Jadwal Terkonfirmasi',
            'Tiket QR Check-In H-10 akan tampil otomatis setelah pembayaran lunas.',
          ),
        BookingTabCategory.inProgress => (
            Icons.content_cut_rounded,
            'Belum Ada Layanan Berjalan',
            'Antrean yang sedang dikerjakan kapster akan tampil di sini.',
          ),
        BookingTabCategory.completed => (
            Icons.history_rounded,
            'Belum Ada Riwayat Selesai',
            'Setelah kunjungan selesai, Anda dapat memberi rating dan pesan ulang dari sini.',
          ),
        BookingTabCategory.cancelled => (
            Icons.event_busy_outlined,
            'Tidak Ada Tiket Dibatalkan',
            'Riwayat pembatalan atau refund tiket akan dicatat di tab ini.',
          ),
      };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final (icon, title, message) = _emptyMeta();

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceElevated,
      onRefresh: widget.onRefresh,
      child: widget.items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 28),
                AppEmptyState(
                  icon: icon,
                  title: title,
                  message: message,
                  actionLabel: widget.category == BookingTabCategory.unpaid ||
                          widget.category == BookingTabCategory.scheduled
                      ? 'Cari Barbershop'
                      : null,
                  onAction: widget.category == BookingTabCategory.unpaid ||
                          widget.category == BookingTabCategory.scheduled
                      ? () => context.go(AppRoutes.home)
                      : null,
                ),
              ],
            )
          : ListView.separated(
              key: PageStorageKey<String>('bookings_list_${widget.category.name}'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              itemCount: widget.items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, index) {
                final booking = widget.items[index];
                return BookingHistoryCard(
                  booking: booking,
                  nowUtc: widget.nowUtc,
                  onTap: () => widget.onOpenDetail(booking),
                  onPayNow: booking.canPayNowAt(widget.nowUtc)
                      ? () => widget.onPayNow(booking)
                      : null,
                  onRate: booking.canSubmitRating ? () => widget.onRate(booking) : null,
                );
              },
            ),
    );
  }
}
