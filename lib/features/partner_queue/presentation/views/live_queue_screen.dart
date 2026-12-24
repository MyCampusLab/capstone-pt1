import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/widgets/live_queue_dialogs.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/widgets/qr_checkin_scanner_sheet.dart';
import 'package:go_router/go_router.dart';

class LiveQueueScreen extends ConsumerStatefulWidget {
  const LiveQueueScreen({
    super.key,
    this.scannerBuilder,
  });

  final QrScannerWidgetBuilder? scannerBuilder;

  @override
  ConsumerState<LiveQueueScreen> createState() => _LiveQueueScreenState();
}

class _LiveQueueScreenState extends ConsumerState<LiveQueueScreen> {
  LiveQueueStatusFilter _statusFilter = LiveQueueStatusFilter.live;
  String? _selectedBarberId;
  Timer? _stopwatchTimer;
  DateTime _nowUtc = DateTime.now().toUtc();
  Duration _serverOffset = Duration.zero;

  @override
  void initState() {
    super.initState();
    _nowUtc = ref.read(clockNowProvider)().toUtc();
    final initial = ref.read(partnerLiveQueueBoardProvider);
    if (!initial.hasError && initial.valueOrNull != null) {
      _syncServerOffset(initial.valueOrNull!.serverNow);
      _syncStopwatchTicker(hasInService: initial.valueOrNull!.hasAnyInService);
    }
  }

  void _syncServerOffset(DateTime serverNow) {
    final deviceNow = ref.read(clockNowProvider)().toUtc();
    _serverOffset = serverNow.toUtc().difference(deviceNow);
  }

  DateTime _effectiveNowUtc() => ref.read(clockNowProvider)().toUtc().add(_serverOffset);

  @override
  void dispose() {
    _stopwatchTimer?.cancel();
    _stopwatchTimer = null;
    super.dispose();
  }

  void _syncStopwatchTicker({required bool hasInService}) {
    if (hasInService) {
      if (_stopwatchTimer != null) return;
      _stopwatchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _nowUtc = _effectiveNowUtc());
      });
    } else if (_stopwatchTimer != null) {
      _stopwatchTimer?.cancel();
      _stopwatchTimer = null;
    }
  }

  void _shiftDate(int deltaDays) {
    final currentKey = ref.read(partnerLiveQueueDateProvider);
    final shifted = parseJakartaDateNoonUtc(currentKey).add(Duration(days: deltaDays));
    ref.read(partnerLiveQueueDateProvider.notifier).state = formatJakartaDateKey(shifted);
    setState(() => _selectedBarberId = null);
  }

  void _resetToToday() {
    final todayKey = formatJakartaDateKey(ref.read(clockNowProvider)());
    ref.read(partnerLiveQueueDateProvider.notifier).state = todayKey;
    setState(() => _selectedBarberId = null);
  }

  Future<void> _onRefresh(LiveQueueBoard current) async {
    ref.invalidate(partnerLiveQueueBoardProvider);
    await ref.read(partnerLiveQueueBoardProvider.future).catchError((_) => current);
  }

  Future<void> _openScanner() async {
    final result = await showQrCheckInScannerSheet(
      context,
      scannerBuilder: widget.scannerBuilder,
    );
    if (result == null || !mounted) return;
    final msg = result.alreadyCheckedIn
        ? '${result.ticketNumber} sudah tercatat hadir sebelumnya.'
        : 'Check-in berhasil: ${result.ticketNumber} (${result.chairLabel}).';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: context.appSurfaceElevated),
      );
  }

  Future<void> _handleTransition(
    LiveQueueItem item, {
    required String newStatus,
    required String successMessage,
    String? note,
  }) async {
    await ref.read(partnerQueueActionProvider.notifier).transitionStatus(
          reservationId: item.id,
          newStatus: newStatus,
          successMessage: successMessage,
          note: note,
        );
  }

  Future<void> _handleFinish(LiveQueueItem item) async {
    final elapsed = item.elapsedDurationAt(_effectiveNowUtc());
    if (elapsed.inSeconds < 120) {
      final confirmed = await showEarlyFinishConfirmDialog(
        context,
        item: item,
        elapsed: elapsed,
        isUnpaidWalkIn: item.isWalkInUnpaid,
      );
      if (!confirmed || !mounted) return;
    } else if (item.isWalkInUnpaid) {
      final confirmed = await showUnpaidFinishConfirmDialog(context, item: item);
      if (!confirmed || !mounted) return;
    }
    await _handleTransition(
      item,
      newStatus: 'completed',
      successMessage: 'Layanan ${item.ticketNumber} ditandai selesai.',
    );
  }

  Future<void> _handleCancel(LiveQueueItem item) async {
    final isRefundFlow = !item.isWalkIn &&
        item.paymentStatus == 'verified' &&
        (item.status == 'checked_in' || item.status == 'on_hold');
    final reason = await showCancelQueueDialog(
      context,
      item: item,
      isRefundRequest: isRefundFlow,
    );
    if (reason == null || !mounted) return;
    await _handleTransition(
      item,
      newStatus: isRefundFlow ? 'cancellation_requested' : 'cancelled',
      successMessage: isRefundFlow
          ? 'Tiket ${item.ticketNumber} diajukan untuk batal & refund.'
          : 'Tiket ${item.ticketNumber} dibatalkan.',
      note: reason,
    );
  }

  Future<void> _handleMarkWalkInPaid(LiveQueueItem item) async {
    final paymentId = item.paymentId;
    if (paymentId == null || paymentId.isEmpty) return;
    final confirmed = await showConfirmMarkWalkInPaidDialog(context, item: item);
    if (!confirmed || !mounted) return;
    await ref.read(partnerQueueActionProvider.notifier).verifyWalkInPayment(
          reservationId: item.id,
          paymentId: paymentId,
          note: 'Pelunasan di toko (${item.paymentMethodLabel})',
        );
  }

  Future<void> _handleFinishAndPay(LiveQueueItem item) async {
    final elapsed = item.isInService ? item.elapsedDurationAt(_effectiveNowUtc()) : null;
    final method = await showPosCheckoutSheet(
      context,
      item: item,
      elapsed: elapsed,
    );
    if (method == null || !mounted) return;
    final methodLabel = switch (method) {
      'qris' => 'QRIS',
      'transfer_manual' => 'Transfer',
      _ => 'Tunai',
    };
    await ref.read(partnerQueueActionProvider.notifier).completeAndSettlePos(
          reservationId: item.id,
          paymentMethod: method,
          successMessage: item.isInService
              ? '${item.ticketNumber} selesai & lunas ($methodLabel).'
              : 'Pembayaran ${item.ticketNumber} lunas ($methodLabel).',
        );
  }

  Future<void> _openChairBreakSheet(List<LiveQueueBarber> barbers) async {
    await showChairBreakStatusSheet(
      context,
      barbers: barbers,
      onApply: (barber, {required isOnDuty, breakReason}) {
        final reasonLabel = formatBarberBreakReason(breakReason) ?? 'Istirahat';
        return ref.read(partnerQueueActionProvider.notifier).setBarberBreakStatus(
              barberId: barber.id,
              isOnDuty: isOnDuty,
              breakReason: breakReason,
              successMessage: isOnDuty
                  ? 'Kursi #${barber.chairNumber} (${barber.name}) siap melayani.'
                  : 'Kursi #${barber.chairNumber} jeda: $reasonLabel.',
            );
      },
    );
  }

  String _formatDateLabel(String dateKey, String todayKey) {
    final noon = parseJakartaDateNoonUtc(dateKey);
    final shortDate = '${noon.day} ${shortIndonesianMonth(noon.month)}';
    if (dateKey == todayKey) return 'Hari Ini · $shortDate';
    final weekday = shortIndonesianWeekday(jakartaWeekdayKey(dateKey));
    return '$weekday, $shortDate';
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerLiveQueueBoardProvider);
    final actionState = ref.watch(partnerQueueActionProvider);
    final selectedDateKey = ref.watch(partnerLiveQueueDateProvider);
    final todayKey = formatJakartaDateKey(ref.watch(clockNowProvider)());

    ref
      ..listen<AsyncValue<LiveQueueBoard>>(
        partnerLiveQueueBoardProvider,
        (_, next) {
          final latest = next.hasError ? null : next.valueOrNull;
          if (latest != null) {
            _syncServerOffset(latest.serverNow);
          }
          _syncStopwatchTicker(hasInService: latest?.hasAnyInService ?? false);
        },
      )
      ..listen<PartnerQueueActionState>(
        partnerQueueActionProvider,
        (previous, next) {
          final err = next.errorMessage;
          if (err != null && err != previous?.errorMessage) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid),
              );
            ref.read(partnerQueueActionProvider.notifier).clearMessages();
            return;
          }
          final info = next.infoMessage;
          if (info != null && info != previous?.infoMessage) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
              );
            ref.read(partnerQueueActionProvider.notifier).clearMessages();
          }
        },
      );

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final isConnected = board?.isRealtimeConnected ?? false;
    _syncStopwatchTicker(hasInService: board?.hasAnyInService ?? false);

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text(
          'Antrean Live',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (board != null)
            Center(
              child: AppStatusBadge(
                key: const Key('lq_live_pill'),
                label: isConnected ? 'LIVE' : 'TERJEDA',
                tone: isConnected ? AppBadgeTone.success : AppBadgeTone.warning,
                showDot: true,
                compact: true,
              ),
            ),
          const SizedBox(width: 2),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              key: const Key('lq_scan_qr_btn'),
              onPressed: () => unawaited(_openScanner()),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryLight,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
              label: const Text('Scan QR'),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('lq_fab_walk_in'),
        backgroundColor: AppColors.primary,
        foregroundColor: context.appOnAccent,
        onPressed: () => unawaited(context.push('${AppRoutes.partnerManualBooking}?from=live')),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Walk-In'),
      ),
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerQueueFailure.fromError(error);
            final authBlocked = failure.isAuthBlocked;
            return AppErrorView(
              title: 'Gagal Memuat Antrean',
              message: failure.message,
              retryLabel: authBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (authBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerLiveQueueBoardProvider);
              },
            );
          },
          data: (liveBoard) {
            final filtered = liveBoard.filteredItems(
              statusFilter: _statusFilter,
              barberId: _selectedBarberId,
            );
            final isFutureDate = selectedDateKey.compareTo(todayKey) > 0;
            final isTruncated = liveBoard.items.length < liveBoard.totalCount;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DateSwitcherBar(
                  label: _formatDateLabel(selectedDateKey, todayKey),
                  showTodayButton: selectedDateKey != todayKey,
                  onPrevious: () => _shiftDate(-1),
                  onNext: () => _shiftDate(1),
                  onToday: _resetToToday,
                ),
                _StatusFilterRow(
                  selected: _statusFilter,
                  board: liveBoard,
                  onSelect: (filter) => setState(() => _statusFilter = filter),
                ),
                _ChairFilterRow(
                  barbers: liveBoard.barbers,
                  selectedBarberId: _selectedBarberId,
                  onSelect: (id) => setState(() => _selectedBarberId = id),
                  onOpenBreakSheet: () => unawaited(_openChairBreakSheet(liveBoard.barbers)),
                ),
                if (isTruncated)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      'Menampilkan ${liveBoard.items.length} dari ${liveBoard.totalCount} antrean hari ini.',
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                const SizedBox(height: 6),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _onRefresh(liveBoard),
                    child: filtered.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(24, 48, 24, 96),
                            children: [
                              AppEmptyState(
                                icon: Icons.event_busy_rounded,
                                title: 'Tidak Ada Antrean',
                                message: _selectedBarberId != null
                                    ? 'Belum ada antrean untuk filter status dan kursi ini.'
                                    : 'Belum ada antrean pada filter ${_statusFilter.label}.',
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (_, index) {
                              final item = filtered[index];
                              final chairBusy = liveBoard.hasActiveInServiceForBarber(
                                item.barberId,
                                excludingReservationId: item.id,
                              );
                              return _LiveQueueItemCard(
                                item: item,
                                nowUtc: _nowUtc,
                                chairBusy: chairBusy,
                                isFutureDate: isFutureDate,
                                isBusy: actionState.isBusyFor(item.id),
                                disableActions: actionState.isAnyBusy,
                                onTap: () => unawaited(
                                  showQueueItemDetailSheet(context, item: item),
                                ),
                                onStart: () => unawaited(
                                  _handleTransition(
                                    item,
                                    newStatus: 'in_service',
                                    successMessage: 'Giliran ${item.ticketNumber} dimulai.',
                                  ),
                                ),
                                onHold: () => unawaited(
                                  _handleTransition(
                                    item,
                                    newStatus: 'on_hold',
                                    successMessage:
                                        '${item.ticketNumber} ditunda (tamu belum hadir).',
                                    note: 'Tamu belum hadir di lokasi',
                                  ),
                                ),
                                onRecall: () => unawaited(
                                  _handleTransition(
                                    item,
                                    newStatus: 'checked_in',
                                    successMessage:
                                        '${item.ticketNumber} dipanggil ulang ke antrean siap.',
                                    note: 'Dipanggil ulang oleh kasir',
                                  ),
                                ),
                                onFinish: () => unawaited(_handleFinish(item)),
                                onFinishAndPay: () => unawaited(_handleFinishAndPay(item)),
                                onCancel: () => unawaited(_handleCancel(item)),
                                onMarkWalkInPaid: () => unawaited(_handleMarkWalkInPaid(item)),
                                onVerifyPayment: () => unawaited(
                                  context.push(
                                    '${AppRoutes.partnerPayments}?tab=${item.hasPendingProof ? 2 : 0}',
                                  ),
                                ),
                                onProcessRefund: () => unawaited(
                                  context.push(AppRoutes.partnerCancellations),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DateSwitcherBar extends StatelessWidget {
  const _DateSwitcherBar({
    required this.label,
    required this.showTodayButton,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
  });

  final String label;
  final bool showTodayButton;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.appSurface,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: [
          IconButton(
            key: const Key('lq_date_prev_btn'),
            tooltip: 'Hari sebelumnya',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Center(
              child: Text(
                label,
                key: const Key('lq_date_label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.cardTitle.copyWith(fontFeatures: AppTypography.tabular),
              ),
            ),
          ),
          if (showTodayButton)
            TextButton(
              key: const Key('lq_date_today_btn'),
              onPressed: onToday,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: AppColors.primaryLight,
              ),
              child: const Text('Hari Ini'),
            ),
          IconButton(
            key: const Key('lq_date_next_btn'),
            tooltip: 'Hari berikutnya',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _StatusFilterRow extends StatelessWidget {
  const _StatusFilterRow({
    required this.selected,
    required this.board,
    required this.onSelect,
  });

  final LiveQueueStatusFilter selected;
  final LiveQueueBoard board;
  final ValueChanged<LiveQueueStatusFilter> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(
          children: [
            for (final filter in LiveQueueStatusFilter.values) ...[
              ChoiceChip(
                key: Key('lq_status_chip_${filter.name}'),
                label: Text('${filter.label} (${board.countForStatus(filter)})'),
                selected: selected == filter,
                onSelected: (_) => onSelect(filter),
                selectedColor: AppColors.primary.withValues(alpha: 0.22),
                side: BorderSide(
                  color: selected == filter ? AppColors.primary : context.appBorder,
                ),
                labelStyle: AppTypography.helper.copyWith(
                  color: selected == filter ? AppColors.primaryLight : AppColors.textPrimary,
                  fontWeight: selected == filter ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      );
}

class _ChairFilterRow extends StatelessWidget {
  const _ChairFilterRow({
    required this.barbers,
    required this.selectedBarberId,
    required this.onSelect,
    required this.onOpenBreakSheet,
  });

  final List<LiveQueueBarber> barbers;
  final String? selectedBarberId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onOpenBreakSheet;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 6),
              child: Row(
                children: [
                  ChoiceChip(
                    key: const Key('lq_chair_chip_all'),
                    label: const Text('Semua Kursi'),
                    selected: selectedBarberId == null,
                    onSelected: (_) => onSelect(null),
                    selectedColor: context.appSurfaceElevated,
                    side: BorderSide(
                      color: selectedBarberId == null ? AppColors.primaryLight : context.appBorder,
                    ),
                    labelStyle: AppTypography.helper.copyWith(
                      color:
                          selectedBarberId == null ? AppColors.primaryLight : AppColors.textSecondary,
                      fontWeight: selectedBarberId == null ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final barber in barbers) ...[
                    ChoiceChip(
                      key: Key('lq_chair_chip_${barber.id}'),
                      label: Text(barber.chipLabel),
                      selected: selectedBarberId == barber.id,
                      onSelected: (_) => onSelect(barber.id),
                      selectedColor: context.appSurfaceElevated,
                      side: BorderSide(
                        color: selectedBarberId == barber.id
                            ? AppColors.primaryLight
                            : (!barber.isOnDuty && !barber.isReserveChair
                                ? AppColors.warning.withValues(alpha: 0.55)
                                : context.appBorder),
                      ),
                      labelStyle: AppTypography.helper.copyWith(
                        color: selectedBarberId == barber.id
                            ? AppColors.primaryLight
                            : (!barber.isOnDuty && !barber.isReserveChair
                                ? AppColors.warning
                                : AppColors.textSecondary),
                        fontWeight:
                            selectedBarberId == barber.id ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              key: const Key('lq_chair_break_btn'),
              onPressed: onOpenBreakSheet,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.warning,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
              label: const Text('Jeda Kursi'),
            ),
          ),
        ],
      );
}

class _LiveQueueItemCard extends StatelessWidget {
  const _LiveQueueItemCard({
    required this.item,
    required this.nowUtc,
    required this.chairBusy,
    required this.isFutureDate,
    required this.isBusy,
    required this.disableActions,
    required this.onTap,
    required this.onStart,
    required this.onHold,
    required this.onRecall,
    required this.onFinish,
    required this.onFinishAndPay,
    required this.onCancel,
    required this.onMarkWalkInPaid,
    required this.onVerifyPayment,
    required this.onProcessRefund,
  });

  final LiveQueueItem item;
  final DateTime nowUtc;
  final bool chairBusy;
  final bool isFutureDate;
  final bool isBusy;
  final bool disableActions;
  final VoidCallback onTap;
  final VoidCallback onStart;
  final VoidCallback onHold;
  final VoidCallback onRecall;
  final VoidCallback onFinish;
  final VoidCallback onFinishAndPay;
  final VoidCallback onCancel;
  final VoidCallback onMarkWalkInPaid;
  final VoidCallback onVerifyPayment;
  final VoidCallback onProcessRefund;

  AppBadgeTone _statusTone() => switch (item.status) {
        'in_service' => AppBadgeTone.success,
        'checked_in' => AppBadgeTone.primary,
        'on_hold' => AppBadgeTone.warning,
        'waiting' => item.hasPendingProof ? AppBadgeTone.info : AppBadgeTone.warning,
        'cancellation_requested' => AppBadgeTone.danger,
        'completed' => AppBadgeTone.neutral,
        'cancelled' => AppBadgeTone.danger,
        _ => AppBadgeTone.neutral,
      };

  @override
  Widget build(BuildContext context) {
    final canStart = !disableActions && !chairBusy && !isFutureDate;
    final stopwatchLabel = item.isInService ? item.formattedStopwatchAt(nowUtc) : null;

    return AppCard(
      key: Key('lq_card_${item.id}'),
      highlighted: item.isInService,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
                ),
                child: Text(
                  item.ticketNumber,
                  style: AppTypography.monoMetric.copyWith(
                    fontSize: 15,
                    color: AppColors.primaryLight,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AppStatusBadge(
                    label: item.statusLabel,
                    tone: _statusTone(),
                    compact: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.customerName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.cardTitle,
          ),
          const SizedBox(height: 2),
          Text(
            '${item.barberLabel} · ${item.formattedStartWib}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(
              fontFeatures: AppTypography.tabular,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${item.serviceSummary} · ~${item.estimatedDuration} mnt · ${formatRupiah(item.chargedPrice)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body.copyWith(
              color: AppColors.textSecondary,
              fontFeatures: AppTypography.tabular,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _TinyInfoPill(
                label: item.isWalkIn ? 'Walk-in' : 'Online',
                color: item.isWalkIn ? AppColors.primaryLight : AppColors.infoText,
              ),
              if (item.status == 'checked_in' || item.status == 'on_hold' || item.status == 'in_service')
                _TinyInfoPill(
                  label: item.hasArrived ? 'H-10 Hadir' : 'Belum Hadir',
                  color: item.hasArrived ? AppColors.success : AppColors.warning,
                ),
              if (item.isUnpaidPayAtShop)
                _TinyInfoPill(
                  label: 'Belum Lunas (${item.paymentMethodLabel})',
                  color: AppColors.warning,
                ),
              if (stopwatchLabel != null)
                _TinyInfoPill(
                  label: 'Jalan $stopwatchLabel',
                  color: AppColors.success,
                  tabular: true,
                ),
              if (item.status == 'completed' && item.actualDurationSeconds != null)
                _TinyInfoPill(
                  label: 'Aktual ${item.formattedStopwatchAt(nowUtc)}',
                  color: AppColors.textSecondary,
                  tabular: true,
                ),
            ],
          ),
          if (item.status == 'checked_in' || item.status == 'on_hold') ...[
            if (chairBusy)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Kursi sedang melayani tamu lain.',
                  style: AppTypography.helper.copyWith(color: AppColors.warning),
                ),
              )
            else if (isFutureDate)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Jadwal tanggal mendatang belum bisa dimulai hari ini.',
                  style: AppTypography.helper.copyWith(color: AppColors.textMuted),
                ),
              ),
          ],
          if (item.cancellationReason != null && item.status == 'cancelled')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Alasan: ${item.cancellationReason}',
                style: AppTypography.helper.copyWith(color: AppColors.dangerText),
              ),
            ),
          if (_hasActions) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: context.appBorder),
            const SizedBox(height: 10),
            if (isBusy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: AppLoadingIndicator(size: 24),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _buildActionButtons(context, canStart: canStart),
              ),
          ],
        ],
      ),
    );
  }

  bool get _hasActions =>
      item.status == 'in_service' ||
      item.status == 'checked_in' ||
      item.status == 'on_hold' ||
      item.status == 'waiting' ||
      item.status == 'cancellation_requested' ||
      item.isUnpaidPayAtShop;

  List<Widget> _buildActionButtons(BuildContext context, {required bool canStart}) {
    final isPaidOnline = !item.isWalkIn && item.paymentStatus == 'verified';
    final markPaidButton = item.isUnpaidPayAtShop &&
            item.paymentId != null &&
            item.status != 'in_service' &&
            item.status != 'completed'
        ? OutlinedButton.icon(
            key: Key('lq_mark_paid_btn_${item.id}'),
            onPressed: disableActions ? null : onMarkWalkInPaid,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.success,
              side: const BorderSide(color: AppColors.success),
              minimumSize: const Size(0, 48),
            ),
            icon: const Icon(Icons.verified_rounded, size: 18),
            label: const Text('Tandai Lunas'),
          )
        : null;

    final buttons = switch (item.status) {
      'in_service' => item.isUnpaidPayAtShop
          ? [
              ElevatedButton.icon(
                key: Key('lq_finish_and_pay_btn_${item.id}'),
                onPressed: disableActions ? null : onFinishAndPay,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: context.appOnAccent,
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                label: const Text('Selesai & Bayar'),
              ),
              OutlinedButton(
                key: Key('lq_finish_btn_${item.id}'),
                onPressed: disableActions ? null : onFinish,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Selesai Saja'),
              ),
            ]
          : [
              ElevatedButton.icon(
                key: Key('lq_finish_btn_${item.id}'),
                onPressed: disableActions ? null : onFinish,
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Selesai Potong'),
              ),
            ],
      'completed' => item.isUnpaidPayAtShop
          ? [
              ElevatedButton.icon(
                key: Key('lq_mark_paid_btn_${item.id}'),
                onPressed: disableActions ? null : onFinishAndPay,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: context.appOnAccent,
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Terima Bayar'),
              ),
            ]
          : <Widget>[],
      'checked_in' => [
          ElevatedButton.icon(
            key: Key('lq_start_btn_${item.id}'),
            onPressed: canStart ? onStart : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: context.appOnAccent,
              minimumSize: const Size(0, 48),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: const Text('Mulai Potong'),
          ),
          OutlinedButton(
            key: Key('lq_hold_btn_${item.id}'),
            onPressed: disableActions ? null : onHold,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Tunda'),
          ),
          TextButton(
            key: Key('lq_cancel_btn_${item.id}'),
            onPressed: disableActions ? null : onCancel,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              minimumSize: const Size(0, 48),
            ),
            child: Text(isPaidOnline ? 'Ajukan Batal' : 'Batalkan'),
          ),
        ],
      'on_hold' => [
          ElevatedButton.icon(
            key: Key('lq_start_btn_${item.id}'),
            onPressed: canStart ? onStart : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: context.appOnAccent,
              minimumSize: const Size(0, 48),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: const Text('Mulai Potong'),
          ),
          OutlinedButton(
            key: Key('lq_recall_btn_${item.id}'),
            onPressed: disableActions ? null : onRecall,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Panggil Lagi'),
          ),
          TextButton(
            key: Key('lq_cancel_btn_${item.id}'),
            onPressed: disableActions ? null : onCancel,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              minimumSize: const Size(0, 48),
            ),
            child: Text(isPaidOnline ? 'Ajukan Batal' : 'Batalkan'),
          ),
        ],
      'waiting' => [
          ElevatedButton.icon(
            key: Key('lq_verify_payment_btn_${item.id}'),
            onPressed: onVerifyPayment,
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: Text(item.hasPendingProof ? 'Tinjau Bukti' : 'Verifikasi Bayar'),
          ),
          if (!item.hasPendingProof)
            TextButton(
              key: Key('lq_cancel_btn_${item.id}'),
              onPressed: disableActions ? null : onCancel,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.dangerText,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Batalkan'),
            ),
        ],
      'cancellation_requested' => [
          OutlinedButton.icon(
            key: Key('lq_refund_btn_${item.id}'),
            onPressed: onProcessRefund,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.assignment_return_outlined, size: 18),
            label: const Text('Proses Refund'),
          ),
        ],
      _ => <Widget>[],
    };

    if (markPaidButton != null && item.status != 'waiting') {
      return [...buttons, markPaidButton];
    }
    return buttons;
  }
}

class _TinyInfoPill extends StatelessWidget {
  const _TinyInfoPill({
    required this.label,
    required this.color,
    this.tabular = false,
  });

  final String label;
  final Color color;
  final bool tabular;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppTheme.chipRadius),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          label,
          style: AppTypography.microBadge.copyWith(
            fontFamily: tabular ? AppTypography.monoFamily : AppTypography.bodyFamily,
            fontWeight: tabular ? FontWeight.w600 : FontWeight.w700,
            fontSize: 12,
            color: AppColors.textPrimary,
            fontFeatures: tabular ? AppTypography.tabular : null,
          ),
        ),
      );
}
