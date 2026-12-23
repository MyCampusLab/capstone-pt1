import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';
import 'package:geges_smartbarber/features/partner_payments/presentation/providers/partner_payment_providers.dart';
import 'package:geges_smartbarber/features/partner_payments/presentation/widgets/payment_verification_sheets.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

class PaymentVerificationScreen extends ConsumerStatefulWidget {
  const PaymentVerificationScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  ConsumerState<PaymentVerificationScreen> createState() => _PaymentVerificationScreenState();
}

class _PaymentVerificationScreenState extends ConsumerState<PaymentVerificationScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  Timer? _clockTimer;
  DateTime _nowUtc = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    final safeIndex = widget.initialTabIndex.clamp(0, 2);
    _tabController = TabController(length: 3, vsync: this, initialIndex: safeIndex);
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        setState(() => _nowUtc = DateTime.now().toUtc());
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _onRefresh(PartnerPaymentBoard current) async {
    ref.invalidate(partnerPaymentBoardProvider);
    await ref.read(partnerPaymentBoardProvider.future).catchError((_) => current);
  }

  Future<void> _handleVerify(PartnerPaymentItem item) async {
    final confirmed = await showVerifyPaymentDialog(context, item: item);
    if (!confirmed || !mounted) return;
    await ref.read(partnerPaymentActionProvider.notifier).verifyManual(
          paymentId: item.paymentId,
        );
  }

  Future<void> _handleReject(PartnerPaymentItem item) async {
    final reason = await showRejectProofSheet(context, item: item);
    if (reason == null || !mounted) return;
    await ref.read(partnerPaymentActionProvider.notifier).rejectProof(
          paymentId: item.paymentId,
          reason: reason,
        );
  }

  Future<void> _handleReconcile(
    PartnerPaymentBoard board,
    UnmatchedPaymentItem unmatched,
  ) async {
    final candidates = board.rankCandidatesFor(unmatched);
    final result = await showReconcileUnmatchedSheet(
      context,
      unmatched: unmatched,
      candidates: candidates,
    );
    if (result == null || !mounted) return;
    await ref.read(partnerPaymentActionProvider.notifier).reconcileUnmatched(
          unmatchedId: unmatched.id,
          reservationId: result.reservationId,
          note: result.note,
        );
  }

  Future<void> _handleDismiss(UnmatchedPaymentItem unmatched) async {
    final note = await showDismissUnmatchedDialog(context, unmatched: unmatched);
    if (note == null || !mounted) return;
    await ref.read(partnerPaymentActionProvider.notifier).dismissUnmatched(
          unmatchedId: unmatched.id,
          note: note,
        );
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerPaymentBoardProvider);
    final actionState = ref.watch(partnerPaymentActionProvider);

    ref.listen<PartnerPaymentActionState>(
      partnerPaymentActionProvider,
      (previous, next) {
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid),
            );
          ref.read(partnerPaymentActionProvider.notifier).clearMessages();
          return;
        }
        final info = next.infoMessage;
        if (info != null && info != previous?.infoMessage) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
            );
          ref.read(partnerPaymentActionProvider.notifier).clearMessages();
        }
      },
    );

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final qrisCount = board?.activeQrisTotal ?? 0;
    final unmatchedCount = board?.unmatchedTotal ?? 0;
    final manualCount = board?.manualProofsTotal ?? 0;
    final isConnected = board?.isRealtimeConnected ?? false;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text('Verifikasi Bayar'),
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('pv_live_pill'),
                  label: isConnected ? 'LIVE' : 'TERJEDA',
                  tone: isConnected ? AppBadgeTone.success : AppBadgeTone.warning,
                  showDot: true,
                  compact: true,
                ),
              ),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primaryLight,
          unselectedLabelColor: AppColors.textMuted,
          tabs: [
            Tab(key: const Key('pv_tab_qris'), text: 'QRIS Aktif ($qrisCount)'),
            Tab(key: const Key('pv_tab_unmatched'), text: 'Belum Cocok ($unmatchedCount)'),
            Tab(key: const Key('pv_tab_manual'), text: 'Bukti Manual ($manualCount)'),
          ],
        ),
      ),
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerPaymentFailure.fromError(error);
            final authBlocked = failure.isAuthBlocked || failure.code == 'invalid_tenant_id';
            return AppErrorView(
              title: 'Gagal Memuat Verifikasi',
              message: failure.message,
              retryLabel: authBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (authBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerPaymentBoardProvider);
              },
            );
          },
          data: (liveBoard) => TabBarView(
            controller: _tabController,
            children: [
              _KeepAliveTabList(
                listKey: const Key('pv_list_0'),
                onRefresh: () => _onRefresh(liveBoard),
                truncatedShown: liveBoard.activeQris.length < liveBoard.activeQrisTotal
                    ? (shown: liveBoard.activeQris.length, total: liveBoard.activeQrisTotal)
                    : null,
                isEmpty: liveBoard.activeQris.isEmpty,
                emptyView: const AppEmptyState(
                  icon: Icons.qr_code_2_rounded,
                  title: 'Tidak Ada Tagihan Menunggu',
                  message: 'Semua tagihan QRIS aktif sudah lunas atau kedaluwarsa.',
                ),
                itemCount: liveBoard.activeQris.length,
                itemBuilder: (_, index) {
                  final item = liveBoard.activeQris[index];
                  return _ActiveQrisCard(
                    item: item,
                    nowUtc: _nowUtc,
                    isBusy: actionState.isBusyFor(item.paymentId),
                    disableActions: actionState.isAnyBusy,
                    onVerify: () => unawaited(_handleVerify(item)),
                  );
                },
              ),
              _KeepAliveTabList(
                listKey: const Key('pv_list_1'),
                onRefresh: () => _onRefresh(liveBoard),
                truncatedShown:
                    liveBoard.unmatchedNotifications.length < liveBoard.unmatchedTotal
                        ? (
                            shown: liveBoard.unmatchedNotifications.length,
                            total: liveBoard.unmatchedTotal,
                          )
                        : null,
                isEmpty: liveBoard.unmatchedNotifications.isEmpty,
                emptyView: const AppEmptyState(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Semua Mutasi Sudah Cocok',
                  message: 'Belum ada notifikasi DompetKu yang perlu dicocokkan manual.',
                ),
                itemCount: liveBoard.unmatchedNotifications.length,
                itemBuilder: (_, index) {
                  final unmatched = liveBoard.unmatchedNotifications[index];
                  return _UnmatchedNotificationCard(
                    item: unmatched,
                    isBusy: actionState.isBusyFor(unmatched.id),
                    disableActions: actionState.isAnyBusy,
                    onReconcile: () => unawaited(_handleReconcile(liveBoard, unmatched)),
                    onDismiss: () => unawaited(_handleDismiss(unmatched)),
                  );
                },
              ),
              _KeepAliveTabList(
                listKey: const Key('pv_list_2'),
                onRefresh: () => _onRefresh(liveBoard),
                truncatedShown: liveBoard.manualProofs.length < liveBoard.manualProofsTotal
                    ? (
                        shown: liveBoard.manualProofs.length,
                        total: liveBoard.manualProofsTotal,
                      )
                    : null,
                isEmpty: liveBoard.manualProofs.isEmpty,
                emptyView: const AppEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Tidak Ada Bukti Menunggu',
                  message: 'Bukti transfer manual baru akan muncul di tab ini secara langsung.',
                ),
                itemCount: liveBoard.manualProofs.length,
                itemBuilder: (_, index) {
                  final item = liveBoard.manualProofs[index];
                  return _ManualProofCard(
                    item: item,
                    isBusy: actionState.isBusyFor(item.paymentId),
                    disableActions: actionState.isAnyBusy,
                    onVerify: () => unawaited(_handleVerify(item)),
                    onReject: () => unawaited(_handleReject(item)),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeepAliveTabList extends StatefulWidget {
  const _KeepAliveTabList({
    required this.listKey,
    required this.onRefresh,
    required this.isEmpty,
    required this.emptyView,
    required this.itemCount,
    required this.itemBuilder,
    this.truncatedShown,
  });

  final Key listKey;
  final Future<void> Function() onRefresh;
  final bool isEmpty;
  final Widget emptyView;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ({int shown, int total})? truncatedShown;

  @override
  State<_KeepAliveTabList> createState() => _KeepAliveTabListState();
}

class _KeepAliveTabListState extends State<_KeepAliveTabList>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final truncation = widget.truncatedShown;
    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: context.appSurfaceElevated,
      onRefresh: widget.onRefresh,
      child: widget.isEmpty
          ? ListView(
              key: widget.listKey,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 36),
                widget.emptyView,
              ],
            )
          : ListView.separated(
              key: widget.listKey,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              itemCount: widget.itemCount + (truncation != null ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (truncation != null && index == 0) {
                  return Container(
                    key: const Key('pv_truncation_banner'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      'Menampilkan ${truncation.shown} dari ${truncation.total} item teratas. Selesaikan verifikasi agar antrean berikutnya muncul.',
                      style: AppTypography.helper.copyWith(
                        color: AppColors.textPrimary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  );
                }
                final itemIndex = truncation != null ? index - 1 : index;
                return widget.itemBuilder(context, itemIndex);
              },
            ),
    );
  }
}

class _ActiveQrisCard extends StatelessWidget {
  const _ActiveQrisCard({
    required this.item,
    required this.nowUtc,
    required this.isBusy,
    required this.disableActions,
    required this.onVerify,
  });

  final PartnerPaymentItem item;
  final DateTime nowUtc;
  final bool isBusy;
  final bool disableActions;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final isExpired = item.isExpiredAt(nowUtc);
    final isRejected = item.paymentStatus == PaymentStatus.rejected;
    final (badgeLabel, badgeTone) = isRejected && isExpired
        ? ('Ditolak • Kadaluarsa', AppBadgeTone.danger)
        : isRejected
            ? ('Ditolak', AppBadgeTone.danger)
            : isExpired
                ? ('Kadaluarsa', AppBadgeTone.danger)
                : ('Menunggu Bayar', AppBadgeTone.warning);

    return AppCard(
      key: Key('pv_qris_card_${item.paymentId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '#${item.ticketNumber} • ${item.customerName}',
                style: AppTypography.cardTitle,
              ),
              AppStatusBadge(label: badgeLabel, tone: badgeTone, compact: true),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              AppStatusBadge(
                label: item.paymentMethod.displayLabel,
                tone: AppBadgeTone.info,
                compact: true,
              ),
              if (item.expiresAt != null && !isExpired)
                AppStatusBadge(
                  label: 'Sisa ${item.formattedRemainingMinutesAt(nowUtc)}',
                  tone: AppBadgeTone.neutral,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 10),
          _MetaLine(item: item),
          const SizedBox(height: 10),
          _AmountBreakdown(item: item),
          if (item.rejectionReason != null) ...[
            const SizedBox(height: 8),
            Text(
              'Alasan tolak: ${item.rejectionReason}',
              style: AppTypography.helper.copyWith(color: AppColors.dangerText),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: Key('pv_verify_qris_${item.paymentId}'),
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: disableActions ? null : onVerify,
              child: isBusy
                  ? const AppLoadingIndicator.button(size: 20, strokeWidth: 2.2, color: AppColors.primaryLight)
                  : const Text('Konfirmasi Lunas Manual'),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnmatchedNotificationCard extends StatelessWidget {
  const _UnmatchedNotificationCard({
    required this.item,
    required this.isBusy,
    required this.disableActions,
    required this.onReconcile,
    required this.onDismiss,
  });

  final UnmatchedPaymentItem item;
  final bool isBusy;
  final bool disableActions;
  final VoidCallback onReconcile;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: Key('pv_unmatched_card_${item.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatRupiah(item.amount),
                    maxLines: 1,
                    style: AppTypography.monoDisplay.copyWith(
                      fontSize: 20,
                      color: AppColors.primaryLight,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: AppStatusBadge(
                  label: item.appSource,
                  tone: AppBadgeTone.info,
                  compact: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (item.payerName != null)
            Text(
              'Pengirim: ${item.payerName}',
              style: AppTypography.body.copyWith(color: AppColors.textPrimary),
            ),
          Text(
            'TX: ${item.dompetkuTxId} • ${item.formattedReceivedTimeWib} WIB',
            style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
          ),
          if (item.rawMessage != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.appSurfaceElevated,
                borderRadius: BorderRadius.circular(AppTheme.controlRadius),
              ),
              child: Text(
                item.rawMessage!,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: Key('pv_dismiss_${item.id}'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: disableActions ? null : onDismiss,
                  child: const Text('Abaikan'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  key: Key('pv_reconcile_${item.id}'),
                  style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: disableActions ? null : onReconcile,
                  child: isBusy
                      ? const AppLoadingIndicator.button(size: 20, strokeWidth: 2.2, color: AppColors.primaryLight)
                      : const Text('Cocokkan'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ManualProofCard extends ConsumerWidget {
  const _ManualProofCard({
    required this.item,
    required this.isBusy,
    required this.disableActions,
    required this.onVerify,
    required this.onReject,
  });

  final PartnerPaymentItem item;
  final bool isBusy;
  final bool disableActions;
  final VoidCallback onVerify;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = item.proofStoragePath;
    final signedAsync = path == null ? null : ref.watch(paymentProofSignedUrlProvider(path));

    return AppCard(
      key: Key('pv_manual_card_${item.paymentId}'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '#${item.ticketNumber} • ${item.customerName}',
                style: AppTypography.cardTitle,
              ),
              const AppStatusBadge(
                label: 'Menunggu Cek',
                tone: AppBadgeTone.info,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _MetaLine(item: item),
          const SizedBox(height: 10),
          _AmountBreakdown(item: item),
          const SizedBox(height: 12),
          if (path == null || signedAsync == null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.appSurfaceElevated,
                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              ),
              child: const Text(
                'Path bukti pembayaran belum tersedia.',
                style: AppTypography.helper,
              ),
            )
          else
            signedAsync.when(
              loading: () => Container(
                height: 160,
                decoration: BoxDecoration(
                  color: context.appSurfaceElevated,
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                ),
                child: const Center(child: AppLoadingIndicator()),
              ),
              error: (_, __) => Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.appSurfaceElevated,
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Gagal memuat foto bukti.',
                        style: AppTypography.helper,
                      ),
                    ),
                    TextButton(
                      key: Key('pv_proof_retry_${item.paymentId}'),
                      onPressed: () => ref.invalidate(paymentProofSignedUrlProvider(path)),
                      child: const Text('Muat Ulang'),
                    ),
                  ],
                ),
              ),
              data: (url) {
                if (url == null || url.isEmpty) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.appSurfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    ),
                    child: const Text(
                      'Foto bukti tidak ditemukan di penyimpanan.',
                      style: AppTypography.helper,
                    ),
                  );
                }
                return Semantics(
                  button: true,
                  label: 'Perbesar foto bukti pembayaran tiket ${item.ticketNumber}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    child: Stack(
                      children: [
                        AppNetworkImage(
                          url: url,
                          width: double.infinity,
                          height: 170,
                          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                        ),
                        Positioned.fill(
                          child: Material(
                            key: Key('pv_proof_preview_${item.paymentId}'),
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () => unawaited(
                                showProofZoomDialog(context, imageUrl: url, item: item),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: context.appBackground.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                                border: Border.all(color: context.appBorder),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.zoom_in_rounded,
                                    size: 16,
                                    color: AppColors.textPrimary,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Perbesar',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: Key('pv_reject_${item.paymentId}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.dangerSolid,
                    foregroundColor: AppColors.textPrimary,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: disableActions ? null : onReject,
                  child: const Text('Tolak'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TactileScale(
                  isPartner: true,
                  enabled: !disableActions,
                  enableHaptics: true,
                  child: ElevatedButton(
                    key: Key('pv_verify_manual_${item.paymentId}'),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: disableActions ? null : onVerify,
                    child: isBusy
                        ? const AppLoadingIndicator.button(size: 20, strokeWidth: 2.2, color: AppColors.primaryLight)
                        : const Text('Verifikasi'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.item});

  final PartnerPaymentItem item;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (item.serviceName != null) item.serviceName!,
      if (item.barberName != null) item.barberName!,
      if (item.chairNumber != null) 'Kursi ${item.chairNumber}',
      if (item.queueDate.isNotEmpty) item.queueDate,
      '${item.formattedStartTimeWib} WIB',
    ];
    return Text(
      parts.join(' • '),
      style: AppTypography.helper.copyWith(
        color: AppColors.textSecondary,
        fontFeatures: AppTypography.tabular,
      ),
    );
  }
}

class _AmountBreakdown extends StatelessWidget {
  const _AmountBreakdown({required this.item});

  final PartnerPaymentItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.appSurfaceElevated,
        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Pokok ${formatRupiah(item.baseAmount)} + kode ${item.uniqueCode}',
              style: AppTypography.helper.copyWith(
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatRupiah(item.amount),
                maxLines: 1,
                style: AppTypography.monoMetric.copyWith(
                  color: AppColors.primaryLight,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
