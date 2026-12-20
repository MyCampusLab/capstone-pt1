import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/providers/partner_cancellation_providers.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/widgets/cancellation_detail_sheets.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class CancellationRequestsScreen extends ConsumerStatefulWidget {
  const CancellationRequestsScreen({super.key});

  @override
  ConsumerState<CancellationRequestsScreen> createState() => _CancellationRequestsScreenState();
}

class _CancellationRequestsScreenState extends ConsumerState<CancellationRequestsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _loadingProofId;
  bool _isReviewSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _onRefresh(PartnerCancellationBoard current) async {
    ref.invalidate(partnerCancellationBoardProvider);
    await ref.read(partnerCancellationBoardProvider.future).catchError((_) => current);
  }

  Future<void> _openReviewSheet(PartnerCancellationItem item) async {
    if (_isReviewSheetOpen) return;
    _isReviewSheetOpen = true;
    try {
      await showCancellationReviewSheet(context, item: item);
    } finally {
      _isReviewSheetOpen = false;
    }
  }

  Future<void> _openProofZoom(PartnerCancellationItem item) async {
    final path = item.refundProofPath;
    if (path == null || path.isEmpty || _loadingProofId != null) return;
    setState(() => _loadingProofId = item.reservationId);
    final url = await ref.read(refundProofSignedUrlProvider(path).future).catchError((_) => null);
    if (!mounted) return;
    setState(() => _loadingProofId = null);
    if (url == null || url.isEmpty) {
      ref.invalidate(refundProofSignedUrlProvider(path));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Gagal memuat foto bukti refund. Silakan coba lagi.'),
            backgroundColor: _errorSnackBg,
          ),
        );
      return;
    }
    await showRefundProofZoomDialog(context, imageUrl: url, item: item);
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerCancellationBoardProvider);
    final actionState = ref.watch(partnerCancellationActionProvider);

    ref.listen<PartnerCancellationActionState>(
      partnerCancellationActionProvider,
      (previous, next) {
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          if (!_isReviewSheetOpen) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(err), backgroundColor: _errorSnackBg),
              );
          }
          ref.read(partnerCancellationActionProvider.notifier).clearMessages();
          return;
        }
        final info = next.infoMessage;
        if (info != null && info != previous?.infoMessage) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: AppColors.surfaceElevated),
            );
          ref.read(partnerCancellationActionProvider.notifier).clearMessages();
        }
      },
    );

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final pendingCount = board?.pendingTotal ?? 0;
    final historyCount = board?.historyTotal ?? 0;
    final isConnected = board?.isRealtimeConnected ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Request Batal'),
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('cr_live_pill'),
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
            Tab(key: const Key('cr_tab_pending'), text: 'Menunggu ($pendingCount)'),
            Tab(key: const Key('cr_tab_history'), text: 'Riwayat ($historyCount)'),
          ],
        ),
      ),
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const Center(child: AppLoadingIndicator()),
          error: (error, _) {
            final failure = PartnerCancellationFailure.fromError(error);
            final authBlocked = failure.isAuthBlocked;
            return AppErrorView(
              title: 'Gagal Memuat Request Batal',
              message: failure.message,
              retryLabel: authBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (authBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerCancellationBoardProvider);
              },
            );
          },
          data: (liveBoard) => TabBarView(
            controller: _tabController,
            children: [
              _RequestTabList(
                onRefresh: () => _onRefresh(liveBoard),
                truncatedShown: liveBoard.pendingRequests.length < liveBoard.pendingTotal
                    ? (shown: liveBoard.pendingRequests.length, total: liveBoard.pendingTotal)
                    : null,
                isEmpty: liveBoard.pendingRequests.isEmpty,
                emptyView: const AppEmptyState(
                  icon: Icons.assignment_turned_in_outlined,
                  title: 'Tidak Ada Pengajuan Batal',
                  message: 'Semua permintaan refund 10% pelanggan sudah selesai ditangani.',
                ),
                itemCount: liveBoard.pendingRequests.length,
                itemBuilder: (_, index) {
                  final item = liveBoard.pendingRequests[index];
                  return _PendingCancellationCard(
                    item: item,
                    isBusy: actionState.isBusyFor(item.reservationId),
                    onReview: () => unawaited(_openReviewSheet(item)),
                  );
                },
              ),
              _RequestTabList(
                onRefresh: () => _onRefresh(liveBoard),
                truncatedShown: liveBoard.history.length < liveBoard.historyTotal
                    ? (shown: liveBoard.history.length, total: liveBoard.historyTotal)
                    : null,
                isEmpty: liveBoard.history.isEmpty,
                emptyView: const AppEmptyState(
                  icon: Icons.history_rounded,
                  title: 'Belum Ada Riwayat Refund',
                  message: 'Pengajuan batal yang sudah disetujui atau ditolak akan tampil di sini.',
                ),
                itemCount: liveBoard.history.length,
                itemBuilder: (_, index) {
                  final item = liveBoard.history[index];
                  return _HistoryCancellationCard(
                    item: item,
                    isLoadingProof: _loadingProofId == item.reservationId,
                    disableProofButtons: _loadingProofId != null,
                    onViewProof: () => unawaited(_openProofZoom(item)),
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

class _RequestTabList extends StatelessWidget {
  const _RequestTabList({
    required this.onRefresh,
    required this.isEmpty,
    required this.emptyView,
    required this.itemCount,
    required this.itemBuilder,
    this.truncatedShown,
  });

  final Future<void> Function() onRefresh;
  final ({int shown, int total})? truncatedShown;
  final bool isEmpty;
  final Widget emptyView;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final truncated = truncatedShown;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
              children: [emptyView],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: itemCount + (truncated != null ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (truncated != null && index == 0) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      'Menampilkan ${truncated.shown} dari ${truncated.total} pengajuan.',
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  );
                }
                return itemBuilder(context, truncated != null ? index - 1 : index);
              },
            ),
    );
  }
}

class _PendingCancellationCard extends StatelessWidget {
  const _PendingCancellationCard({
    required this.item,
    required this.isBusy,
    required this.onReview,
  });

  final PartnerCancellationItem item;
  final bool isBusy;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) => AppCard(
        key: Key('cr_card_${item.reservationId}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    item.ticketNumber,
                    style: AppTypography.cardTitle.copyWith(
                      color: AppColors.warning,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: AppStatusBadge(
                      label: 'Menunggu Refund',
                      tone: AppBadgeTone.warning,
                      compact: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(item.customerName, style: AppTypography.cardTitle),
            const SizedBox(height: 2),
            Text(
              '${item.barberLabel} · ${item.formattedStartWib}',
              style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
            ),
            if (item.cancellationReason != null) ...[
              const SizedBox(height: 8),
              Text(
                'Alasan: ${item.cancellationReason}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body.copyWith(color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                AppStatusBadge(
                  label: 'Dana Kembali: ${formatRupiah(item.effectiveRefundAmount)}',
                  tone: AppBadgeTone.success,
                  compact: true,
                ),
                AppStatusBadge(
                  label: 'Potongan 10%: ${formatRupiah(item.effectiveAdminFee)}',
                  tone: AppBadgeTone.neutral,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              key: Key('cr_review_btn_${item.reservationId}'),
              onPressed: isBusy ? null : onReview,
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: isBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.rate_review_outlined, size: 18),
              label: Text(isBusy ? 'Memproses...' : 'Tinjau & Proses'),
            ),
          ],
        ),
      );
}

class _HistoryCancellationCard extends StatelessWidget {
  const _HistoryCancellationCard({
    required this.item,
    required this.isLoadingProof,
    required this.disableProofButtons,
    required this.onViewProof,
  });

  final PartnerCancellationItem item;
  final bool isLoadingProof;
  final bool disableProofButtons;
  final VoidCallback onViewProof;

  @override
  Widget build(BuildContext context) {
    final completed = item.isCompleted;
    return AppCard(
      key: Key('cr_history_card_${item.reservationId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                item.ticketNumber,
                style: AppTypography.cardTitle.copyWith(
                  color: AppColors.primaryLight,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AppStatusBadge(
                    label: completed ? 'Refund Selesai' : 'Refund Ditolak',
                    tone: completed ? AppBadgeTone.success : AppBadgeTone.danger,
                    compact: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(item.customerName, style: AppTypography.cardTitle),
          const SizedBox(height: 2),
          Text(
            completed
                ? 'Kembali ${formatRupiah(item.effectiveRefundAmount)} (potongan ${formatRupiah(item.effectiveAdminFee)})'
                : 'Dikembalikan ke antrean aktif',
            style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
          ),
          if (item.refundNote != null) ...[
            const SizedBox(height: 6),
            Text(
              'Catatan: ${item.refundNote}',
              style: AppTypography.body.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (completed && item.refundProofPath != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: Key('cr_view_proof_btn_${item.reservationId}'),
              onPressed: (isLoadingProof || disableProofButtons) ? null : onViewProof,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: isLoadingProof
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.image_search_rounded, size: 18),
              label: Text(isLoadingProof ? 'Memuat Bukti...' : 'Lihat Bukti Refund'),
            ),
          ],
        ],
      ),
    );
  }
}
