import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/providers/partner_catalog_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/widgets/barber_editor_sheets.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class BarberManagementScreen extends ConsumerStatefulWidget {
  const BarberManagementScreen({super.key});

  @override
  ConsumerState<BarberManagementScreen> createState() => _BarberManagementScreenState();
}

class _BarberManagementScreenState extends ConsumerState<BarberManagementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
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

  Future<void> _runWithSheetGuard(Future<void> Function() action) async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    try {
      await action();
    } finally {
      _isSheetOpen = false;
    }
  }

  Future<void> _onRefresh(PartnerBarbersBoard current) async {
    ref.invalidate(partnerBarbersBoardProvider);
    await ref.read(partnerBarbersBoardProvider.future).catchError((_) => current);
  }

  Future<void> _confirmMassOff(String tenantId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Liburkan Semua Kapster?',
        content: const Text(
          'Semua kapster aktif yang sedang bertugas akan ditandai OFF. Kapster yang sedang mencukur pelanggan akan dilewati.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('bm_confirm_mass_off_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _errorSnackBg,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Liburkan'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref.read(partnerCatalogActionProvider.notifier).massOffActiveBarbers(tenantId);
  }

  Future<void> _confirmDeactivate(PartnerBarberItem barber) async {
    final queueNotice = barber.activeQueueCount > 0
        ? '\n\nPerhatian: masih ada ${barber.activeQueueCount} antrean aktif untuk kapster ini. Tiket pelanggan tetap tampil di aplikasi pelanggan.'
        : '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Nonaktifkan ${barber.name}?',
        content: Text(
          'Kapster akan dipindahkan ke tab Non-Aktif dan disembunyikan dari pemesanan pelanggan. Data riwayat tetap tersimpan.$queueNotice',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('bm_confirm_deactivate_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _errorSnackBg,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Nonaktifkan'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref
        .read(partnerCatalogActionProvider.notifier)
        .setBarberActive(barber: barber, isActive: false);
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerBarbersBoardProvider);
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
          final undoIds = next.lastMassOffIds;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(info),
                backgroundColor: AppColors.surfaceElevated,
                duration: undoIds.isNotEmpty
                    ? const Duration(seconds: 8)
                    : const Duration(seconds: 4),
                action: undoIds.isNotEmpty && tenantId != null
                    ? SnackBarAction(
                        label: 'UNDO',
                        textColor: AppColors.primaryLight,
                        onPressed: () {
                          if (!mounted) return;
                          unawaited(
                            ref.read(partnerCatalogActionProvider.notifier).undoMassOff(
                                  tenantId: tenantId,
                                  barberIds: undoIds,
                                ),
                          );
                        },
                      )
                    : null,
              ),
            );
          ref.read(partnerCatalogActionProvider.notifier).clearMessages();
        }
      },
    );

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final activeList = board?.activeBarbers ?? const [];
    final inactiveList = board?.inactiveBarbers ?? const [];
    final isConnected = board?.isRealtimeConnected ?? false;
    final canMutate = (board?.tenantIsActive ?? false) && tenantId != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Karyawan'),
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('bm_live_pill'),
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
            Tab(key: const Key('bm_tab_active'), text: 'Aktif (${activeList.length})'),
            Tab(key: const Key('bm_tab_inactive'), text: 'Non-Aktif (${inactiveList.length})'),
          ],
        ),
      ),
      floatingActionButton: board != null && canMutate
          ? FloatingActionButton.extended(
              key: const Key('bm_add_barber_btn'),
              backgroundColor:
                  actionState.isAnyBusy ? AppColors.surfaceElevated : AppColors.primary,
              foregroundColor:
                  actionState.isAnyBusy ? AppColors.textMuted : AppColors.background,
              onPressed: actionState.isAnyBusy
                  ? null
                  : () => unawaited(
                        _runWithSheetGuard(
                          () => showBarberFormSheet(context, tenantId: tenantId, board: board),
                        ),
                      ),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Tambah Kapster'),
            )
          : null,
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const Center(child: AppLoadingIndicator()),
          error: (error, _) {
            final failure = PartnerCatalogFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Karyawan',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerBarbersBoardProvider);
              },
            );
          },
          data: (liveBoard) => TabBarView(
            controller: _tabController,
            children: [
              RefreshIndicator(
                onRefresh: () => _onRefresh(liveBoard),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  children: [
                    if (!liveBoard.tenantIsActive) ...[
                      const _InactiveTenantWarning(),
                      const SizedBox(height: 12),
                    ],
                    _MassOffSummaryCard(
                      onDutyCount: liveBoard.onDutyNonReserveCount,
                      isBusy: actionState.isBusyFor('barbers_mass_off') ||
                          actionState.isBusyFor('barbers_mass_undo'),
                      enabled: canMutate && !actionState.isAnyBusy && liveBoard.onDutyNonReserveCount > 0,
                      onMassOff: () => unawaited(_confirmMassOff(tenantId!)),
                    ),
                    const SizedBox(height: 12),
                    if (activeList.isEmpty)
                      const AppEmptyState(
                        icon: Icons.badge_outlined,
                        title: 'Belum Ada Kapster Aktif',
                        message: 'Tambahkan kapster agar toko bisa menerima antrean pelanggan.',
                      )
                    else
                      for (var i = 0; i < activeList.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _BarberCard(
                          barber: activeList[i],
                          canMutate: canMutate && !actionState.isAnyBusy,
                          isBusy: actionState.isBusyFor('barber_duty_${activeList[i].id}') ||
                              actionState.isBusyFor('barber_active_${activeList[i].id}'),
                          onToggleDuty: (next) => unawaited(
                            ref.read(partnerCatalogActionProvider.notifier).toggleSingleBarberDuty(
                                  tenantId: tenantId!,
                                  barber: activeList[i],
                                  nextOnDuty: next,
                                ),
                          ),
                          onEdit: () => unawaited(
                            _runWithSheetGuard(
                              () => showBarberFormSheet(
                                context,
                                tenantId: tenantId!,
                                board: liveBoard,
                                existing: activeList[i],
                              ),
                            ),
                          ),
                          onSchedule: () => unawaited(
                            _runWithSheetGuard(
                              () => showBarberScheduleSheet(
                                context,
                                barber: activeList[i],
                                todayWib: liveBoard.todayWib,
                              ),
                            ),
                          ),
                          onPrices: () => unawaited(
                            _runWithSheetGuard(
                              () => showBarberPricesSheet(
                                context,
                                barber: activeList[i],
                                services: liveBoard.services,
                              ),
                            ),
                          ),
                          onDeactivate: () => unawaited(_confirmDeactivate(activeList[i])),
                          onRestore: () {},
                        ),
                      ],
                  ],
                ),
              ),
              RefreshIndicator(
                onRefresh: () => _onRefresh(liveBoard),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  children: [
                    if (!liveBoard.tenantIsActive) ...[
                      const _InactiveTenantWarning(),
                      const SizedBox(height: 12),
                    ],
                    if (inactiveList.isEmpty)
                      const AppEmptyState(
                        icon: Icons.person_off_outlined,
                        title: 'Tidak Ada Kapster Non-Aktif',
                        message: 'Kapster yang dinonaktifkan sementara akan muncul di sini.',
                      )
                    else
                      for (var i = 0; i < inactiveList.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _BarberCard(
                          barber: inactiveList[i],
                          canMutate: canMutate && !actionState.isAnyBusy,
                          isBusy: actionState.isBusyFor('barber_active_${inactiveList[i].id}'),
                          onToggleDuty: (_) {},
                          onEdit: () => unawaited(
                            _runWithSheetGuard(
                              () => showBarberFormSheet(
                                context,
                                tenantId: tenantId!,
                                board: liveBoard,
                                existing: inactiveList[i],
                              ),
                            ),
                          ),
                          onSchedule: () {},
                          onPrices: () {},
                          onDeactivate: () {},
                          onRestore: () => unawaited(
                            ref.read(partnerCatalogActionProvider.notifier).setBarberActive(
                                  barber: inactiveList[i],
                                  isActive: true,
                                ),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InactiveTenantWarning extends StatelessWidget {
  const _InactiveTenantWarning();

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('bm_inactive_tenant_banner'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
        ),
        child: Text(
          'Toko sedang dinonaktifkan oleh Super Admin. Perubahan data kapster dikunci sementara.',
          style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
        ),
      );
}

class _MassOffSummaryCard extends StatelessWidget {
  const _MassOffSummaryCard({
    required this.onDutyCount,
    required this.isBusy,
    required this.enabled,
    required this.onMassOff,
  });

  final int onDutyCount;
  final bool isBusy;
  final bool enabled;
  final VoidCallback onMassOff;

  @override
  Widget build(BuildContext context) => AppCard(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Status Shift Hari Ini', style: AppTypography.cardTitle),
                const SizedBox(height: 2),
                Text(
                  '$onDutyCount kapster reguler sedang bertugas',
                  style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
                ),
              ],
            ),
            OutlinedButton.icon(
              key: const Key('bm_mass_off_btn'),
              onPressed: enabled ? onMassOff : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFF87171),
                side: BorderSide(
                  color: enabled ? const Color(0xFFF87171) : AppColors.border,
                ),
                minimumSize: const Size(0, 48),
              ),
              icon: isBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.beach_access_outlined, size: 18),
              label: const Text('Libur Massal'),
            ),
          ],
        ),
      );
}

class _BarberCard extends StatelessWidget {
  const _BarberCard({
    required this.barber,
    required this.canMutate,
    required this.isBusy,
    required this.onToggleDuty,
    required this.onEdit,
    required this.onSchedule,
    required this.onPrices,
    required this.onDeactivate,
    required this.onRestore,
  });

  final PartnerBarberItem barber;
  final bool canMutate;
  final bool isBusy;
  final ValueChanged<bool> onToggleDuty;
  final VoidCallback onEdit;
  final VoidCallback onSchedule;
  final VoidCallback onPrices;
  final VoidCallback onDeactivate;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final switchEnabled = canMutate &&
        !isBusy &&
        barber.isActive &&
        (!barber.isOnDuty || barber.canToggleOff);

    return AppCard(
      key: Key('bm_card_${barber.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipOval(
                child: AppNetworkImage(
                  url: barber.avatarUrl,
                  width: 52,
                  height: 52,
                  fallbackIcon: Icons.person_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(barber.name, style: AppTypography.cardTitle),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        AppStatusBadge(
                          label: 'Kursi #${barber.chairNumber}',
                          tone: AppBadgeTone.primary,
                          compact: true,
                        ),
                        if (barber.isReserveChair)
                          const AppStatusBadge(
                            label: 'Cadangan',
                            tone: AppBadgeTone.neutral,
                            compact: true,
                          ),
                        AppStatusBadge(
                          label: !barber.isActive
                              ? 'Non-Aktif'
                              : barber.isOnDuty
                                  ? 'Bertugas'
                                  : 'Libur / OFF',
                          tone: !barber.isActive
                              ? AppBadgeTone.danger
                              : barber.isOnDuty
                                  ? AppBadgeTone.success
                                  : AppBadgeTone.warning,
                          compact: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (barber.isActive)
                Semantics(
                  label: 'Shift bertugas ${barber.name}',
                  child: Switch.adaptive(
                    key: Key('bm_duty_switch_${barber.id}'),
                    value: barber.isOnDuty,
                    activeTrackColor: AppColors.success.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.success,
                    onChanged: switchEnabled ? onToggleDuty : null,
                  ),
                ),
            ],
          ),
          if (barber.inServiceCount > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Sedang melayani pelanggan (shift & nonaktif dikunci sementara).',
              style: AppTypography.helper.copyWith(color: AppColors.warning),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AppStatusBadge(
                label: 'X2: ${barber.speedVal.toStringAsFixed(1)} mnt (${barber.speedCategoryLabel})',
                tone: AppBadgeTone.info,
                compact: true,
              ),
              AppStatusBadge(
                label: barber.avgActualDurationMin != null
                    ? 'Aktual: ${barber.avgActualDurationMin!.toStringAsFixed(1)} mnt'
                    : 'Aktual: -',
                tone: AppBadgeTone.neutral,
                compact: true,
              ),
              AppStatusBadge(
                label: 'Bulan ini: ${barber.monthlyCompletedCuts} potong',
                tone: AppBadgeTone.neutral,
                compact: true,
              ),
              if (barber.priceOverrides.isNotEmpty)
                AppStatusBadge(
                  label: '${barber.priceOverrides.length} tarif khusus',
                  tone: AppBadgeTone.primary,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Libur rutin: ${barber.weeklyOffLabel}'
            '${barber.upcomingOffDates.isNotEmpty ? ' · ${barber.upcomingOffDates.length} tanggal cuti' : ''}',
            style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: Key('bm_edit_btn_${barber.id}'),
                onPressed: canMutate ? onEdit : null,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit'),
              ),
              if (barber.isActive) ...[
                OutlinedButton.icon(
                  key: Key('bm_schedule_btn_${barber.id}'),
                  onPressed: canMutate ? onSchedule : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: const Text('Jadwal Libur'),
                ),
                OutlinedButton.icon(
                  key: Key('bm_prices_btn_${barber.id}'),
                  onPressed: canMutate ? onPrices : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.sell_outlined, size: 18),
                  label: const Text('Tarif Khusus'),
                ),
                OutlinedButton.icon(
                  key: Key('bm_deactivate_btn_${barber.id}'),
                  onPressed: canMutate && barber.canDeactivate && !isBusy ? onDeactivate : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFF87171),
                    side: BorderSide(
                      color: canMutate && barber.canDeactivate
                          ? const Color(0xFFF87171)
                          : AppColors.border,
                    ),
                    minimumSize: const Size(0, 48),
                  ),
                  icon: isBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.person_off_outlined, size: 18),
                  label: const Text('Nonaktifkan'),
                ),
              ] else
                ElevatedButton.icon(
                  key: Key('bm_restore_btn_${barber.id}'),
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
                      : const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('Aktifkan Kembali'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
