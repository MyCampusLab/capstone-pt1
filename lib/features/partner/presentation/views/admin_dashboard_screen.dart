import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_role_placeholders.dart';
import 'package:go_router/go_router.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);
const Color _infoAccentFg = Color(0xFF60A5FA);
const Color _dangerAccentFg = Color(0xFFF87171);

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  Future<void> _handleOperationalToggle(
    BuildContext context,
    WidgetRef ref, {
    required PartnerDashboardSummary summary,
    required bool currentIsOpen,
    required bool nextIsOpen,
  }) async {
    if (!summary.isActive || currentIsOpen == nextIsOpen) return;
    if (!nextIsOpen) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Tutup Operasional Toko?',
          content: const Text(
            'Pelanggan sementara tidak dapat membuat booking baru selama toko ditandai tutup.',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('confirm_close_store_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _errorSnackBg,
                foregroundColor: AppColors.textPrimary,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Tutup Toko'),
            ),
          ],
        ),
      );
      if (!(confirmed ?? false) || !context.mounted) return;
    }

    await ref.read(partnerOperationalActionProvider.notifier).toggleOperationalStatus(
          tenantId: summary.tenantId,
          nextIsOpen: nextIsOpen,
          isRealtimeConnected: summary.isRealtimeConnected,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;
    final role = user?.role;
    final roleSubtitle = switch (role) {
      UserRole.adminOwner => 'Panel Kontrol Pemilik',
      UserRole.cashier => 'Panel Kasir',
      _ => 'Portal Mitra',
    };
    final summaryAsync = ref.watch(partnerDashboardSummaryProvider);
    final opState = ref.watch(partnerOperationalActionProvider);

    ref
      ..listen<AsyncValue<PartnerDashboardSummary>>(
        partnerDashboardSummaryProvider,
        (_, next) {
          final latest = next.valueOrNull;
          if (latest != null) {
            ref
                .read(partnerOperationalActionProvider.notifier)
                .syncConfirmedState(serverIsOpen: latest.isOpen);
          }
        },
      )
      ..listen<PartnerOperationalActionState>(
        partnerOperationalActionProvider,
        (previous, next) {
          final err = next.errorMessage;
          if (err != null && err != previous?.errorMessage) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(err), backgroundColor: _errorSnackBg),
              );
            ref.read(partnerOperationalActionProvider.notifier).clearMessages();
            return;
          }
          final info = next.infoMessage;
          if (info != null && info != previous?.infoMessage) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(info),
                  backgroundColor: AppColors.surfaceElevated,
                ),
              );
            ref.read(partnerOperationalActionProvider.notifier).clearMessages();
          }
        },
      );

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: summaryAsync.when(
          loading: () => const Center(child: AppLoadingIndicator()),
          error: (error, _) {
            final failure = PartnerDashboardFailure.fromError(error);
            final needsSignOut = failure.isAuthBlocked ||
                failure.code == 'invalid_tenant_id' ||
                failure.code == 'tenant_not_found';
            return Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, right: 8),
                    child: TextButton.icon(
                      key: const Key('partner_error_logout_btn'),
                      onPressed: () => unawaited(showPartnerSignOutDialog(context, ref)),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Keluar'),
                    ),
                  ),
                ),
                Expanded(
                  child: AppErrorView(
                    title: failure.code == 'invalid_tenant_id'
                        ? 'Toko Belum Terhubung'
                        : 'Gagal Memuat Dasbor',
                    message: failure.message,
                    retryLabel: needsSignOut ? 'Keluar' : 'Coba Lagi',
                    onRetry: () {
                      if (needsSignOut) {
                        unawaited(ref.read(authActionProvider.notifier).signOut());
                        return;
                      }
                      ref.invalidate(partnerDashboardSummaryProvider);
                    },
                  ),
                ),
              ],
            );
          },
          data: (summary) {
            final effectiveIsOpen = opState.optimisticIsOpen ?? summary.isOpen;
            final tiles = buildPartnerMenuTiles(
              role: role ?? UserRole.customer,
              summary: summary,
            );
            return RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.surfaceElevated,
              onRefresh: () async {
                ref.invalidate(partnerDashboardSummaryProvider);
                await ref
                    .read(partnerDashboardSummaryProvider.future)
                    .catchError((_) => summary);
              },
              child: ListView(
                key: const Key('admin_dashboard_scroll_list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  _DashboardTopBar(
                    tenantName: summary.tenantName,
                    roleSubtitle: roleSubtitle,
                    isActive: summary.isActive,
                    isRealtimeConnected: summary.isRealtimeConnected,
                    onLogout: () => unawaited(showPartnerSignOutDialog(context, ref)),
                  ),
                  if (!summary.isActive) ...[
                    const SizedBox(height: 12),
                    const _InactiveTenantBanner(),
                  ],
                  const SizedBox(height: 14),
                  _OperationalStatusCard(
                    summary: summary,
                    isOpen: effectiveIsOpen,
                    isUpdating: opState.isUpdating,
                    onChanged: (nextIsOpen) => unawaited(
                      _handleOperationalToggle(
                        context,
                        ref,
                        summary: summary,
                        currentIsOpen: effectiveIsOpen,
                        nextIsOpen: nextIsOpen,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _SectionHeader(
                    title: 'Ringkasan Hari Ini',
                    trailing: summary.todayWib.isNotEmpty ? summary.todayWib : null,
                  ),
                  const SizedBox(height: 10),
                  _KpiStripGrid(summary: summary),
                  if (summary.pendingRefundsBadge > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Terdapat ${summary.pendingRefundsBadge} request batal/refund aktif di menu Request Batal.',
                      style: AppTypography.helper.copyWith(color: AppColors.warning),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _NextScheduleCard(
                    nextSchedule: summary.nextSchedule,
                    onTap: () => unawaited(context.push(AppRoutes.partnerLiveQueue)),
                  ),
                  const SizedBox(height: 20),
                  _SectionHeader(
                    title: role == UserRole.adminOwner ? 'Menu Utama Toko' : 'Menu Operasional Kasir',
                    trailing: '${tiles.length} menu',
                  ),
                  const SizedBox(height: 10),
                  _MenuTilesGrid(tiles: tiles),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DashboardTopBar extends StatelessWidget {
  const _DashboardTopBar({
    required this.tenantName,
    required this.roleSubtitle,
    required this.isActive,
    required this.isRealtimeConnected,
    required this.onLogout,
  });

  final String tenantName;
  final String roleSubtitle;
  final bool isActive;
  final bool isRealtimeConnected;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusTone) = !isActive
        ? ('NONAKTIF', AppBadgeTone.danger)
        : isRealtimeConnected
            ? ('LIVE', AppBadgeTone.success)
            : ('TERJEDA', AppBadgeTone.warning);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: BrandLogoMark.partner(size: 38),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tenantName.toUpperCase(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: AppTypography.displayFamily,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: 0.2,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    roleSubtitle,
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
                  AppStatusBadge(
                    key: const Key('partner_live_pill'),
                    label: statusLabel,
                    tone: statusTone,
                    showDot: true,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const Key('partner_logout_btn'),
          tooltip: 'Keluar',
          onPressed: onLogout,
          style: IconButton.styleFrom(
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.textPrimary,
            side: const BorderSide(color: AppColors.border),
          ),
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    );
  }
}

class _InactiveTenantBanner extends StatelessWidget {
  const _InactiveTenantBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('partner_inactive_banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: _dangerAccentFg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Toko sedang dinonaktifkan oleh Super Admin. Status buka/tutup dikunci hingga toko diaktifkan kembali.',
              style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _OperationalStatusCard extends StatelessWidget {
  const _OperationalStatusCard({
    required this.summary,
    required this.isOpen,
    required this.isUpdating,
    required this.onChanged,
  });

  final PartnerDashboardSummary summary;
  final bool isOpen;
  final bool isUpdating;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final statusColor = isOpen ? AppColors.success : _dangerAccentFg;
    final statusLabel = isOpen ? 'OPERASIONAL BUKA' : 'OPERASIONAL TUTUP';
    final canToggle = summary.isActive && !isUpdating;

    return Container(
      key: const Key('partner_operational_card'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: statusColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Jam reguler ${summary.openTime}–${summary.closeTime} WIB',
                  style: AppTypography.helper.copyWith(
                    color: AppColors.textSecondary,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: 'Status operasional buka tutup toko',
            child: Switch.adaptive(
              key: const Key('partner_operational_switch'),
              value: isOpen,
              activeTrackColor: AppColors.success.withValues(alpha: 0.5),
              activeThumbColor: AppColors.success,
              onChanged: canToggle ? onChanged : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.trailing,
  });

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: AppTypography.sectionTitle.copyWith(fontSize: 16)),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: AppTypography.helper.copyWith(
              fontFeatures: AppTypography.tabular,
            ),
          ),
      ],
    );
  }
}

class _KpiEntry {
  const _KpiEntry({
    required this.keyName,
    required this.label,
    required this.count,
    required this.color,
    required this.route,
  });

  final String keyName;
  final String label;
  final int count;
  final Color color;
  final String route;
}

class _KpiStripGrid extends StatelessWidget {
  const _KpiStripGrid({required this.summary});

  final PartnerDashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final entries = <_KpiEntry>[
      _KpiEntry(
        keyName: 'kpi_verification',
        label: 'Verifikasi',
        count: summary.verificationToday,
        color: _infoAccentFg,
        route: AppRoutes.partnerPayments,
      ),
      _KpiEntry(
        keyName: 'kpi_scheduled',
        label: 'Terjadwal',
        count: summary.scheduledToday,
        color: AppColors.primaryLight,
        route: AppRoutes.partnerLiveQueue,
      ),
      _KpiEntry(
        keyName: 'kpi_active',
        label: 'Aktif',
        count: summary.activeToday,
        color: AppColors.success,
        route: AppRoutes.partnerLiveQueue,
      ),
      _KpiEntry(
        keyName: 'kpi_unpaid',
        label: 'Belum Bayar',
        count: summary.unpaidToday,
        color: AppColors.warning,
        route: AppRoutes.partnerLiveQueue,
      ),
      _KpiEntry(
        keyName: 'kpi_completed',
        label: 'Selesai',
        count: summary.completedToday,
        color: AppColors.textMuted,
        route: AppRoutes.partnerLiveQueue,
      ),
      _KpiEntry(
        keyName: 'kpi_cancelled',
        label: 'Batal',
        count: summary.cancelledToday,
        color: _dangerAccentFg,
        route: AppRoutes.partnerLiveQueue,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 310 ? 2 : 3;
        final rows = <Widget>[];
        for (var i = 0; i < entries.length; i += columns) {
          final slice = entries.skip(i).take(columns).toList(growable: false);
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var col = 0; col < columns; col++) ...[
                    if (col > 0) const SizedBox(width: 8),
                    Expanded(
                      child: col < slice.length
                          ? _KpiCard(entry: slice[col])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
          if (i + columns < entries.length) {
            rows.add(const SizedBox(height: 8));
          }
        }
        return Column(children: rows);
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.entry});

  final _KpiEntry entry;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: Key(entry.keyName),
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => unawaited(context.push(entry.route)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${entry.count}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: entry.color,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                entry.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NextScheduleCard extends StatelessWidget {
  const _NextScheduleCard({
    required this.nextSchedule,
    required this.onTap,
  });

  final PartnerNextSchedule? nextSchedule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final schedule = nextSchedule;
    return Material(
      key: const Key('partner_next_schedule_card'),
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: schedule == null ? null : onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.primary.withValues(alpha: 0.18),
                AppColors.surface,
              ],
            ),
          ),
          child: schedule == null
              ? Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.event_available_rounded,
                        color: AppColors.primaryLight,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'JADWAL BERIKUTNYA',
                            style: AppTypography.microBadge.copyWith(
                              color: AppColors.primaryLight,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Belum ada antrean aktif hari ini',
                            style: AppTypography.cardTitle,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'JADWAL BERIKUTNYA',
                            style: AppTypography.microBadge.copyWith(
                              color: AppColors.primaryLight,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppStatusBadge(
                          label: schedule.statusLabel,
                          tone: schedule.statusTone,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              schedule.formattedStartTimeWib,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: AppColors.textPrimary,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text('WIB', style: AppTypography.helper),
                          ],
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                schedule.customerName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.cardTitle,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '#${schedule.ticketNumber}${schedule.serviceName != null ? ' • ${schedule.serviceName}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.helper.copyWith(
                                  color: AppColors.textSecondary,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                              if (schedule.barberName != null || schedule.chairNumber != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (schedule.barberName != null) schedule.barberName!,
                                    if (schedule.chairNumber != null)
                                      'Kursi ${schedule.chairNumber}',
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.helper,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MenuTilesGrid extends StatelessWidget {
  const _MenuTilesGrid({required this.tiles});

  final List<PartnerMenuTileSpec> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      final left = tiles[i];
      final right = i + 1 < tiles.length ? tiles[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _PartnerMenuTile(tile: left)),
              const SizedBox(width: 10),
              Expanded(
                child: right != null
                    ? _PartnerMenuTile(tile: right)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
      if (i + 2 < tiles.length) {
        rows.add(const SizedBox(height: 10));
      }
    }
    return Column(children: rows);
  }
}

class _PartnerMenuTile extends StatelessWidget {
  const _PartnerMenuTile({required this.tile});

  final PartnerMenuTileSpec tile;

  @override
  Widget build(BuildContext context) {
    final badgeText = tile.badgeCount > 99 ? '99+' : '${tile.badgeCount}';
    return Material(
      key: Key('partner_tile_${tile.id}'),
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => unawaited(context.push(tile.route)),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(tile.icon, color: AppColors.primaryLight, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: tile.badgeCount > 0
                        ? Align(
                            alignment: Alignment.topRight,
                            child: AppStatusBadge(
                              key: Key('partner_tile_badge_${tile.id}'),
                              label: badgeText,
                              tone: tile.badgeTone,
                              compact: true,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tile.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.cardTitle.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 3),
              Text(
                tile.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.helper,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
