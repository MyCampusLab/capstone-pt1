import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:geges_smartbarber/features/bookings/presentation/providers/bookings_providers.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/boarding_pass_card.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/booking_action_sheets.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/booking_timeline_card.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/checkin_qr_card.dart';
import 'package:geges_smartbarber/features/bookings/presentation/widgets/refund_info_card.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:go_router/go_router.dart';

class BookingDetailScreen extends ConsumerStatefulWidget {
  const BookingDetailScreen({
    required this.reservationId,
    super.key,
    this.focusQr = false,
  });

  final String reservationId;
  final bool focusQr;

  @override
  ConsumerState<BookingDetailScreen> createState() => _BookingDetailScreenState();
}

class _BookingDetailScreenState extends ConsumerState<BookingDetailScreen> {
  final GlobalKey _qrCardKey = GlobalKey();
  bool _didFocusQr = false;

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.dangerSolid : AppColors.surfaceElevated,
        ),
      );
  }

  void _maybeScrollToQr(CustomerBooking booking) {
    if (!widget.focusQr || _didFocusQr || !booking.canShowQrCheckIn) return;
    _didFocusQr = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _qrCardKey.currentContext;
      if (!mounted || ctx == null) return;
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: AppMotion.reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          alignment: 0.1,
        ),
      );
    });
  }

  Future<void> _onCancelUnpaid(CustomerBooking booking, DateTime nowUtc) async {
    final confirmed = await showCancelUnpaidDialog(
      context,
      booking.ticketNumber,
      isExpired: booking.isUnpaidExpiredAt(nowUtc),
    );
    if (!confirmed || !mounted) return;
    await ref
        .read(bookingDetailActionProvider(widget.reservationId).notifier)
        .cancelUnpaid();
  }

  Future<void> _onRequestRefund(CustomerBooking booking) async {
    final reason = await showRefundRequestSheet(context, booking);
    if (reason == null || !mounted) return;
    await ref
        .read(bookingDetailActionProvider(widget.reservationId).notifier)
        .requestRefund(reason: reason);
  }

  Future<void> _onReschedule(CustomerBooking booking, DateTime nowUtc) async {
    final newDate = await showRescheduleBookingSheet(
      context,
      booking,
      nowUtc: nowUtc,
    );
    if (newDate == null || !mounted) return;
    await ref
        .read(bookingDetailActionProvider(widget.reservationId).notifier)
        .rescheduleBooking(newQueueDate: newDate);
  }

  Future<void> _onWithdrawRefund() async {
    final confirmed = await showWithdrawRefundDialog(context);
    if (!confirmed || !mounted) return;
    await ref
        .read(bookingDetailActionProvider(widget.reservationId).notifier)
        .withdrawRefund();
  }

  Future<void> _onRate(CustomerBooking booking) async {
    final result = await showBookingRatingSheet(context, booking.tenantName);
    if (result == null || !mounted) return;
    await ref
        .read(bookingDetailActionProvider(widget.reservationId).notifier)
        .submitRating(stars: result.stars, feedback: result.feedback);
  }

  Future<void> _onOpenWhatsApp(CustomerBooking booking) async {
    final uri = booking.resolvedWhatsAppUri;
    if (uri == null) {
      _showSnack('Nomor WhatsApp toko belum tersedia.', isError: true);
      return;
    }
    final opened = await ref.read(externalUrlLauncherProvider)(uri);
    if (!opened && mounted) {
      _showSnack('Tidak dapat membuka WhatsApp di perangkat ini.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(bookingDetailStreamProvider(widget.reservationId));
    final actionState = ref.watch(bookingDetailActionProvider(widget.reservationId));
    final nowUtc = ref.watch(clockNowProvider)().toUtc();
    final loadedBooking = detailAsync.valueOrNull?.booking;
    final showQrTitle = widget.focusQr && (loadedBooking?.canShowQrCheckIn ?? true);

    ref.listen<BookingDetailActionState>(
      bookingDetailActionProvider(widget.reservationId),
      (previous, next) {
        final msg = next.feedbackMessage;
        if (msg != null && msg != previous?.feedbackMessage) {
          _showSnack(msg);
          ref.read(bookingDetailActionProvider(widget.reservationId).notifier).clearMessages();
        }
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          _showSnack(err, isError: true);
          ref.read(bookingDetailActionProvider(widget.reservationId).notifier).clearMessages();
        }
      },
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(showQrTitle ? 'QR Check-In' : 'Detail Tiket'),
      ),
      body: detailAsync.when(
        loading: () => const AppListCardSkeleton(),
        error: (error, _) {
          final msg = error is BookingActionFailure
              ? error.message
              : 'Periksa koneksi internetmu lalu coba muat ulang tiket.';
          return AppErrorView(
            title: 'Gagal Memuat Tiket',
            message: msg,
            onRetry: () => ref.invalidate(bookingDetailStreamProvider(widget.reservationId)),
          );
        },
        data: (detail) {
          if (detail == null) {
            return AppErrorView(
              title: 'Tiket Tidak Ditemukan',
              message: 'Data tiket tidak tersedia atau bukan milik akunmu.',
              retryLabel: 'Kembali ke Beranda',
              onRetry: () => context.go(AppRoutes.home),
            );
          }

          final booking = detail.booking;
          _maybeScrollToQr(booking);

          final showRefundCard = booking.refundStatus != null ||
              booking.status == 'cancellation_requested';
          final waUri = booking.resolvedWhatsAppUri;

          return SafeArea(
            child: RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.surfaceElevated,
              onRefresh: () async {
                ref.invalidate(bookingDetailStreamProvider(widget.reservationId));
                await ref
                    .read(bookingDetailStreamProvider(widget.reservationId).future)
                    .catchError((_) => null);
              },
              child: ListView(
                key: const Key('booking_detail_scroll_list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  BoardingPassCard(booking: booking, nowUtc: nowUtc),
                  const SizedBox(height: 16),
                  if (booking.canShowQrCheckIn) ...[
                    Container(
                      key: _qrCardKey,
                      child: CheckInQrCard(booking: booking, nowUtc: nowUtc),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (showRefundCard) ...[
                    RefundInfoCard(
                      booking: booking,
                      proofSignedUrl: detail.refundProofSignedUrl,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (booking.rating != null) ...[
                    AppCard(
                      child: Row(
                        children: [
                          const Icon(Icons.star_rounded, color: AppColors.primary, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Rating Kamu: ${booking.rating!.stars}/5',
                                  style: AppTypography.cardTitle.copyWith(
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                ),
                                if (booking.rating!.feedback != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    booking.rating!.feedback!,
                                    style: AppTypography.helper.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  BookingTimelineCard(
                    steps: booking.buildTimelineSteps(nowUtc: nowUtc),
                  ),
                  const SizedBox(height: 20),
                  _ActionButtonsSection(
                    booking: booking,
                    nowUtc: nowUtc,
                    isSubmitting: actionState.isSubmitting,
                    hasWhatsApp: waUri != null,
                    onPayNow: () => unawaited(
                      context.push(AppRoutes.paymentPath(booking.id)),
                    ),
                    onReschedule: () => unawaited(_onReschedule(booking, nowUtc)),
                    onCancelUnpaid: () => unawaited(_onCancelUnpaid(booking, nowUtc)),
                    onRequestRefund: () => unawaited(_onRequestRefund(booking)),
                    onWithdrawRefund: () => unawaited(_onWithdrawRefund()),
                    onOpenWhatsApp: () => unawaited(_onOpenWhatsApp(booking)),
                    onRate: () => unawaited(_onRate(booking)),
                    onRebook: () => unawaited(
                      context.push(AppRoutes.bookingCreatePath(booking.tenantId)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ActionButtonsSection extends StatelessWidget {
  const _ActionButtonsSection({
    required this.booking,
    required this.nowUtc,
    required this.isSubmitting,
    required this.hasWhatsApp,
    required this.onPayNow,
    required this.onReschedule,
    required this.onCancelUnpaid,
    required this.onRequestRefund,
    required this.onWithdrawRefund,
    required this.onOpenWhatsApp,
    required this.onRate,
    required this.onRebook,
  });

  final CustomerBooking booking;
  final DateTime nowUtc;
  final bool isSubmitting;
  final bool hasWhatsApp;
  final VoidCallback onPayNow;
  final VoidCallback onReschedule;
  final VoidCallback onCancelUnpaid;
  final VoidCallback onRequestRefund;
  final VoidCallback onWithdrawRefund;
  final VoidCallback onOpenWhatsApp;
  final VoidCallback onRate;
  final VoidCallback onRebook;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[];

    if (booking.canPayNowAt(nowUtc)) {
      actions.add(
        TactileScale(
          enabled: !isSubmitting,
          enableHaptics: true,
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('detail_pay_now_btn'),
              onPressed: isSubmitting ? null : onPayNow,
              icon: const Icon(Icons.qr_code_rounded, size: 20),
              label: Text(booking.isPaymentRejected ? 'Unggah Ulang Bukti' : 'Bayar Sekarang'),
            ),
          ),
        ),
      );
    }

    if (booking.canSubmitRating) {
      actions.add(
        TactileScale(
          enabled: !isSubmitting,
          enableHaptics: true,
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('detail_rate_btn'),
              onPressed: isSubmitting ? null : onRate,
              icon: const Icon(Icons.star_rounded, size: 20),
              label: const Text('Beri Rating'),
            ),
          ),
        ),
      );
    }

    if (booking.canRebook) {
      actions.add(
        OutlinedButton.icon(
          key: const Key('detail_rebook_btn'),
          onPressed: isSubmitting ? null : onRebook,
          icon: const Icon(Icons.replay_rounded, size: 20),
          label: const Text('Pesan Lagi'),
        ),
      );
    }

    if (booking.canWithdrawRefund) {
      actions.add(
        TactileScale(
          enabled: !isSubmitting,
          enableHaptics: true,
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('detail_withdraw_refund_btn'),
              onPressed: isSubmitting ? null : onWithdrawRefund,
              icon: isSubmitting
                  ? const AppLoadingIndicator.button()
                  : const Icon(Icons.undo_rounded, size: 20),
              label: const Text('Tarik Pengajuan'),
            ),
          ),
        ),
      );
    }

    if (booking.canRescheduleAt(nowUtc)) {
      actions.add(
        OutlinedButton.icon(
          key: const Key('booking_reschedule_btn'),
          onPressed: isSubmitting ? null : onReschedule,
          icon: const Icon(Icons.event_repeat_rounded, size: 20),
          label: const Text('Ubah Jadwal Gratis (1x)'),
        ),
      );
    } else if (booking.rescheduleCount >= 1 &&
        (booking.status == 'checked_in' || booking.status == 'on_hold')) {
      actions.add(
        Text(
          'Jadwal sudah pernah diubah 1x.',
          textAlign: TextAlign.center,
          style: AppTypography.helper.copyWith(color: AppColors.textMuted),
        ),
      );
    }

    if (booking.canRequestRefund) {
      actions.add(
        OutlinedButton.icon(
          key: const Key('detail_request_refund_btn'),
          onPressed: isSubmitting ? null : onRequestRefund,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.dangerText,
            side: BorderSide(color: AppColors.danger.withValues(alpha: 0.55)),
          ),
          icon: isSubmitting
              ? const AppLoadingIndicator.button()
              : const Icon(Icons.assignment_return_outlined, size: 20),
          label: const Text('Minta Refund 10%'),
        ),
      );
    }

    if (booking.canCancelUnpaidAt(nowUtc)) {
      actions.add(
        OutlinedButton.icon(
          key: const Key('detail_cancel_unpaid_btn'),
          onPressed: isSubmitting ? null : onCancelUnpaid,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.dangerText,
            side: BorderSide(color: AppColors.danger.withValues(alpha: 0.55)),
          ),
          icon: const Icon(Icons.cancel_outlined, size: 20),
          label: const Text('Batalkan'),
        ),
      );
    }

    if (hasWhatsApp) {
      actions.add(
        OutlinedButton.icon(
          key: const Key('detail_whatsapp_btn'),
          onPressed: onOpenWhatsApp,
          icon: const Icon(Icons.chat_outlined, size: 20),
          label: const Text('Hubungi Admin WA'),
        ),
      );
    }

    if (actions.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          actions[i],
        ],
      ],
    );
  }
}
