import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/providers/partner_catalog_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/widgets/service_editor_sheet.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class ServiceManagementScreen extends ConsumerStatefulWidget {
  const ServiceManagementScreen({super.key});

  @override
  ConsumerState<ServiceManagementScreen> createState() => _ServiceManagementScreenState();
}

class _ServiceManagementScreenState extends ConsumerState<ServiceManagementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _selectedGroup;
  bool _isSheetOpen = false;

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

  Future<void> _openFormSheet(
    PartnerServicesBoard board,
    String tenantId, {
    PartnerServiceItem? existing,
  }) async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    try {
      await showServiceFormSheet(
        context,
        tenantId: tenantId,
        suggestedSortOrder: board.nextSuggestedSortOrder,
        existingGroups: board.serviceGroups,
        existing: existing,
      );
    } finally {
      _isSheetOpen = false;
    }
  }

  Future<void> _onRefresh(PartnerServicesBoard current) async {
    ref.invalidate(partnerServicesBoardProvider);
    await ref.read(partnerServicesBoardProvider.future).catchError((_) => current);
  }

  Future<void> _confirmArchive(PartnerServiceItem service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Arsipkan ${service.name}?',
        content: const Text(
          'Layanan disembunyikan dari daftar booking pelanggan, tetapi riwayat transaksi lama tetap aman.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('sm_confirm_archive_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _errorSnackBg,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Arsipkan'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref
        .read(partnerCatalogActionProvider.notifier)
        .setServiceActive(service: service, isActive: false);
  }

  List<PartnerServiceItem> _filterByGroup(List<PartnerServiceItem> items, String? group) {
    if (group == null) return items;
    final target = group.trim().toLowerCase();
    return items
        .where((s) => s.serviceGroup.trim().toLowerCase() == target)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerServicesBoardProvider);
    final actionState = ref.watch(partnerCatalogActionProvider);
    final tenantId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.tenantId));

    ref.listen<PartnerCatalogActionState>(
      partnerCatalogActionProvider,
      (previous, next) {
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          if (!_isSheetOpen) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(err), backgroundColor: _errorSnackBg));
          }
          ref.read(partnerCatalogActionProvider.notifier).clearMessages();
          return;
        }
        final info = next.infoMessage;
        if (info != null && info != previous?.infoMessage) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: AppColors.surfaceElevated),
            );
          ref.read(partnerCatalogActionProvider.notifier).clearMessages();
        }
      },
    );

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final activeList = board?.activeServices ?? const [];
    final archivedList = board?.archivedServices ?? const [];
    final isConnected = board?.isRealtimeConnected ?? false;
    final canMutate = (board?.tenantIsActive ?? false) && tenantId != null;

    final effectiveGroup = board != null &&
            _selectedGroup != null &&
            board.serviceGroups.any(
              (g) => g.trim().toLowerCase() == _selectedGroup!.trim().toLowerCase(),
            )
        ? _selectedGroup
        : null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Layanan'),
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('sm_live_pill'),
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
            Tab(key: const Key('sm_tab_active'), text: 'Aktif (${activeList.length})'),
            Tab(key: const Key('sm_tab_archived'), text: 'Arsip (${archivedList.length})'),
          ],
        ),
      ),
      floatingActionButton: board != null && canMutate
          ? FloatingActionButton.extended(
              key: const Key('sm_add_service_btn'),
              backgroundColor:
                  actionState.isAnyBusy ? AppColors.surfaceElevated : AppColors.primary,
              foregroundColor:
                  actionState.isAnyBusy ? AppColors.textMuted : AppColors.background,
              onPressed: actionState.isAnyBusy
                  ? null
                  : () => unawaited(_openFormSheet(board, tenantId)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah Layanan'),
            )
          : null,
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const Center(child: AppLoadingIndicator()),
          error: (error, _) {
            final failure = PartnerCatalogFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Layanan',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerServicesBoardProvider);
              },
            );
          },
          data: (liveBoard) {
            final filteredActive = _filterByGroup(activeList, effectiveGroup);
            final filteredArchived = _filterByGroup(archivedList, effectiveGroup);
            final isLastActiveService = activeList.length <= 1;
            return TabBarView(
              controller: _tabController,
              children: [
                _ServiceTabList(
                  onRefresh: () => _onRefresh(liveBoard),
                  tenantIsActive: liveBoard.tenantIsActive,
                  groups: liveBoard.serviceGroups,
                  selectedGroup: effectiveGroup,
                  onSelectGroup: (g) => setState(() => _selectedGroup = g),
                  items: filteredActive,
                  emptyTitle: 'Belum Ada Layanan Aktif',
                  emptyMessage: 'Tambahkan layanan pertama agar pelanggan dapat mulai memesan.',
                  cardBuilder: (service) => _ServiceCard(
                    service: service,
                    canMutate: canMutate && !actionState.isAnyBusy,
                    archiveBlockedAsLast: isLastActiveService,
                    isBusy: actionState.isBusyFor('service_active_${service.id}'),
                    onEdit: () => unawaited(
                      _openFormSheet(liveBoard, tenantId!, existing: service),
                    ),
                    onArchive: () => unawaited(_confirmArchive(service)),
                    onRestore: () {},
                  ),
                ),
                _ServiceTabList(
                  onRefresh: () => _onRefresh(liveBoard),
                  tenantIsActive: liveBoard.tenantIsActive,
                  groups: liveBoard.serviceGroups,
                  selectedGroup: effectiveGroup,
                  onSelectGroup: (g) => setState(() => _selectedGroup = g),
                  items: filteredArchived,
                  emptyTitle: 'Belum Ada Layanan di Arsip',
                  emptyMessage: 'Layanan yang diarsipkan dapat diaktifkan kembali kapan saja.',
                  cardBuilder: (service) => _ServiceCard(
                    service: service,
                    canMutate: canMutate && !actionState.isAnyBusy,
                    archiveBlockedAsLast: false,
                    isBusy: actionState.isBusyFor('service_active_${service.id}'),
                    onEdit: () => unawaited(
                      _openFormSheet(liveBoard, tenantId!, existing: service),
                    ),
                    onArchive: () {},
                    onRestore: () => unawaited(
                      ref.read(partnerCatalogActionProvider.notifier).setServiceActive(
                            service: service,
                            isActive: true,
                          ),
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

class _ServiceTabList extends StatelessWidget {
  const _ServiceTabList({
    required this.onRefresh,
    required this.tenantIsActive,
    required this.groups,
    required this.selectedGroup,
    required this.onSelectGroup,
    required this.items,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.cardBuilder,
  });

  final Future<void> Function() onRefresh;
  final bool tenantIsActive;
  final List<String> groups;
  final String? selectedGroup;
  final ValueChanged<String?> onSelectGroup;
  final List<PartnerServiceItem> items;
  final String emptyTitle;
  final String emptyMessage;
  final Widget Function(PartnerServiceItem service) cardBuilder;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (!tenantIsActive) ...[
              Container(
                key: const Key('sm_inactive_tenant_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
                ),
                child: Text(
                  'Toko sedang dinonaktifkan oleh Super Admin. Perubahan layanan dikunci sementara.',
                  style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (groups.length > 1) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('sm_group_chip_all'),
                    label: const Text('Semua'),
                    selected: selectedGroup == null,
                    onSelected: (_) => onSelectGroup(null),
                  ),
                  for (final g in groups)
                    ChoiceChip(
                      key: Key('sm_group_chip_$g'),
                      label: Text(g),
                      selected: selectedGroup == g,
                      onSelected: (_) => onSelectGroup(selectedGroup == g ? null : g),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (items.isEmpty)
              AppEmptyState(
                icon: Icons.content_cut_rounded,
                title: emptyTitle,
                message: emptyMessage,
              )
            else
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                cardBuilder(items[i]),
              ],
          ],
        ),
      );
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.canMutate,
    required this.archiveBlockedAsLast,
    required this.isBusy,
    required this.onEdit,
    required this.onArchive,
    required this.onRestore,
  });

  final PartnerServiceItem service;
  final bool canMutate;
  final bool archiveBlockedAsLast;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final canArchive = canMutate && !isBusy && !archiveBlockedAsLast;
    return AppCard(
        key: Key('sm_card_${service.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(service.name, style: AppTypography.cardTitle),
                      const SizedBox(height: 4),
                      Text(
                        service.formattedPrice,
                        style: AppTypography.tabularMetric.copyWith(color: AppColors.primaryLight),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: AppStatusBadge(
                    label: '#${service.sortOrder}',
                    tone: AppBadgeTone.neutral,
                    compact: true,
                  ),
                ),
              ],
            ),
            if (service.description != null) ...[
              const SizedBox(height: 6),
              Text(
                service.description!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AppStatusBadge(
                  label: service.serviceGroup,
                  tone: AppBadgeTone.info,
                  compact: true,
                ),
                AppStatusBadge(
                  label: '${service.complexityLabel} · X1 ${service.complexityScore.toStringAsFixed(1)}',
                  tone: service.complexityTone,
                  compact: true,
                ),
                AppStatusBadge(
                  label: '${service.baseDurationMin} mnt',
                  tone: AppBadgeTone.neutral,
                  compact: true,
                ),
                if (service.overrideCount > 0)
                  AppStatusBadge(
                    label: '${service.overrideCount} tarif khusus',
                    tone: AppBadgeTone.primary,
                    compact: true,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: Key('sm_edit_btn_${service.id}'),
                  onPressed: canMutate ? onEdit : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
                if (service.isActive)
                  OutlinedButton.icon(
                    key: Key('sm_archive_btn_${service.id}'),
                    onPressed: canArchive ? onArchive : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFF87171),
                      side: BorderSide(
                        color: canArchive ? const Color(0xFFF87171) : AppColors.border,
                      ),
                      minimumSize: const Size(0, 48),
                    ),
                    icon: isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.archive_outlined, size: 18),
                    label: const Text('Arsipkan'),
                  )
                else
                  ElevatedButton.icon(
                    key: Key('sm_restore_btn_${service.id}'),
                    onPressed: canMutate && !isBusy ? onRestore : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: AppColors.background,
                      minimumSize: const Size(0, 48),
                    ),
                    icon: isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.unarchive_outlined, size: 18),
                    label: const Text('Aktifkan'),
                  ),
              ],
            ),
            if (service.isActive && archiveBlockedAsLast) ...[
              const SizedBox(height: 8),
              const Text(
                'Minimal satu layanan aktif wajib tersedia agar toko bisa menerima booking.',
                style: AppTypography.helper,
              ),
            ],
          ],
        ),
      );
  }
}
