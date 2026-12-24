import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_role_placeholders.dart';
import 'package:go_router/go_router.dart';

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
                backgroundColor: AppColors.dangerSolid,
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
      UserRole.adminOwner => 'Pemilik',
      UserRole.cashier => 'Kasir',
      _ => 'Mitra',
    };
    final summaryAsync = ref.watch(partnerDashboardSummaryProvider);
    final opState = ref.watch(partnerOperationalActionProvider);
    final checklistDismissed = ref.watch(partnerSetupChecklistDismissedProvider);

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
                SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid),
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
                  backgroundColor: context.appSurfaceElevated,
                ),
              );
            ref.read(partnerOperationalActionProvider.notifier).clearMessages();
          }
        },
      );

    return Scaffold(
      backgroundColor: context.appBackground,
      body: SafeArea(
        child: summaryAsync.when(
          loading: () => const AppListCardSkeleton(),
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
            final operationalTiles = tiles
                .where((t) => !t.ownerOnly && t.id != 'account')
                .toList(growable: false);
            final managementTiles =
                tiles.where((t) => t.ownerOnly).toList(growable: false);
            final accountTiles =
                tiles.where((t) => t.id == 'account').toList(growable: false);

            return RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: context.appSurfaceElevated,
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
                  if (role == UserRole.adminOwner &&
                      summary.subscription != null &&
                      (summary.subscription!.isGracePeriod ||
                          summary.subscription!.isSuspendedReadOnly)) ...[
                    const SizedBox(height: 12),
                    _SubscriptionStatusBanner(subscription: summary.subscription!),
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
                  if (role == UserRole.adminOwner &&
                      summary.isActive &&
                      summary.setupChecklist != null &&
                      !summary.setupChecklist!.isAllComplete &&
                      !checklistDismissed) ...[
                    const SizedBox(height: 14),
                    _SetupChecklistCard(
                      checklist: summary.setupChecklist!,
                      onDismiss: () => ref
                          .read(partnerSetupChecklistDismissedProvider.notifier)
                          .state = true,
                      onOpenRoute: (route) => unawaited(context.push(route)),
                    ),
                  ],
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
                      '${summary.pendingRefundsBadge} pengajuan batal menunggu di menu Request Batal.',
                      style: AppTypography.helper.copyWith(color: AppColors.warning),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _NextScheduleCard(
                    nextSchedule: summary.nextSchedule,
                    onTap: () => unawaited(context.push(AppRoutes.partnerLiveQueue)),
                  ),
                  if (operationalTiles.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    _SectionHeader(
                      title: role == UserRole.adminOwner
                          ? 'Operasional Harian'
                          : 'Operasional Kasir',
                      trailing: '${operationalTiles.length} menu',
                    ),
                    const SizedBox(height: 8),
                    _ActionLedgerGroup(tiles: operationalTiles),
                  ],
                  if (managementTiles.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _SectionHeader(
                      title: 'Manajemen Toko & Kas',
                      trailing: '${managementTiles.length} menu',
                    ),
                    const SizedBox(height: 8),
                    _ActionLedgerGroup(tiles: managementTiles),
                  ],
                  if (accountTiles.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const _SectionHeader(title: 'Akun'),
                    const SizedBox(height: 8),
                    _ActionLedgerGroup(tiles: accountTiles),
                  ],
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
                tenantName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.partnerDisplay.copyWith(
                  fontSize: 20,
                  height: 1.2,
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
            backgroundColor: context.appSurface,
            foregroundColor: AppColors.textPrimary,
            side: BorderSide(color: context.appBorder),
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            ),
          ),
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    );
  }
}

class _SubscriptionStatusBanner extends StatelessWidget {
  const _SubscriptionStatusBanner({required this.subscription});

  final PartnerSubscriptionInfo subscription;

  @override
  Widget build(BuildContext context) {
    final isReadOnly = subscription.isSuspendedReadOnly;
    final accent = isReadOnly ? AppColors.dangerText : AppColors.warning;
    final bg = isReadOnly ? AppColors.dangerSolid.withValues(alpha: 0.16) : AppColors.warningSurface;
    final title = isReadOnly
        ? 'Langganan Mode Baca Saja (${subscription.tierLabel})'
        : 'Masa Tenggang 7 Hari (${subscription.tierLabel})';
    final body = isReadOnly
        ? 'Booking baru dan penambahan kapster ditahan sementara. Data riwayat tetap aman. Hubungi admin Geges untuk mengaktifkan kembali.'
        : 'Operasional toko tetap berjalan penuh selama masa tenggang. Perpanjang paket sebelum masa tenggang berakhir agar booking tetap terbuka.';
    return Container(
      key: const Key('partner_subscription_banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.cardTitle.copyWith(color: accent),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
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
        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.dangerText, size: 20),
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
    final statusColor = isOpen ? AppColors.success : AppColors.dangerText;
    final statusLabel = isOpen ? 'Toko Buka' : 'Toko Tutup';
    final canToggle = summary.isActive && !isUpdating;
    final radius = BorderRadius.circular(AppTheme.bannerRadius);

    return AnimatedContainer(
      key: const Key('partner_operational_card'),
      duration: AppMotion.reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: AppMotion.partnerCurve,
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: radius,
        border: Border.all(
          color: isOpen
              ? AppColors.success.withValues(alpha: 0.32)
              : context.appBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 12, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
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
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: statusColor),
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
          child: Text(
            title,
            style: AppTypography.sectionTitle.copyWith(fontSize: 15),
          ),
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
        color: AppColors.infoText,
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
        color: AppColors.dangerText,
        route: AppRoutes.partnerLiveQueue,
      ),
    ];

    final radius = BorderRadius.circular(AppTheme.bannerRadius);
    final dividerColor = context.appBorder;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 340 ? 2 : 3;
        final rows = <Widget>[];
        for (var i = 0; i < entries.length; i += columns) {
          final slice = entries.skip(i).take(columns).toList(growable: false);
          if (i > 0) {
            rows.add(Divider(height: 1, thickness: 1, color: dividerColor));
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var col = 0; col < columns; col++) ...[
                    if (col > 0)
                      VerticalDivider(width: 1, thickness: 1, color: dividerColor),
                    Expanded(
                      child: col < slice.length
                          ? _KpiCell(entry: slice[col])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Container(
          decoration: BoxDecoration(
            color: context.appSurface,
            borderRadius: radius,
            border: Border.all(color: dividerColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: Column(children: rows),
          ),
        );
      },
    );
  }
}

class _KpiCell extends StatelessWidget {
  const _KpiCell({required this.entry});

  final _KpiEntry entry;

  @override
  Widget build(BuildContext context) {
    final accentRule = entry.count > 0 ? entry.color : context.appControlBorder;
    return TactileScale(
      isPartner: true,
      child: InkWell(
        key: Key(entry.keyName),
        onTap: () => unawaited(context.push(entry.route)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(width: 18, height: 2, color: accentRule),
                const SizedBox(height: 8),
                Text(
                  '${entry.count}',
                  style: AppTypography.monoDisplay.copyWith(
                    fontSize: 22,
                    height: 1.05,
                    color: entry.count > 0 ? entry.color : AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  entry.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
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
    final radius = BorderRadius.circular(AppTheme.bannerRadius);
    final borderColor = schedule == null
        ? context.appBorder
        : AppColors.primary.withValues(alpha: 0.38);

    return TactileScale(
      isPartner: true,
      enabled: schedule != null,
      child: Container(
        key: const Key('partner_next_schedule_card'),
        decoration: BoxDecoration(
          color: context.appSurface,
          borderRadius: radius,
          border: Border.all(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: schedule == null ? null : onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(17, 14, 14, 14),
                child: schedule == null
                    ? Row(
                        children: [
                          const Icon(
                            Icons.event_available_rounded,
                            size: 20,
                            color: AppColors.primaryLight,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Jadwal Berikutnya',
                                  style: AppTypography.microBadge.copyWith(
                                    color: AppColors.primaryLight,
                                  ),
                                ),
                                const SizedBox(height: 3),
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
                                  'Jadwal Berikutnya',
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
                          IntrinsicHeight(
                            child: Row(
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      schedule.formattedStartTimeWib,
                                      style: AppTypography.monoDisplay.copyWith(
                                        fontSize: 24,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    const Text('WIB', style: AppTypography.helper),
                                  ],
                                ),
                                const SizedBox(width: 14),
                                VerticalDivider(
                                  width: 1,
                                  thickness: 1,
                                  color: context.appBorder,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        schedule.customerName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.cardTitle,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '#${schedule.ticketNumber}${schedule.serviceName != null ? ' • ${schedule.serviceName}' : ''}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.helper.copyWith(
                                          fontFamily: AppTypography.monoFamily,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                          fontFeatures: AppTypography.tabular,
                                        ),
                                      ),
                                      if (schedule.barberName != null ||
                                          schedule.chairNumber != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if (schedule.barberName != null)
                                              schedule.barberName!,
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
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: AppColors.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: AppColors.primary),
          ),
        ],
      ),
      ),
    );
  }
}

class _ActionLedgerGroup extends StatelessWidget {
  const _ActionLedgerGroup({required this.tiles});

  final List<PartnerMenuTileSpec> tiles;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.bannerRadius);
    final dividerColor = context.appBorder;
    return Container(
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: radius,
        border: Border.all(color: dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: dividerColor),
              _PartnerMenuRow(tile: tiles[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _PartnerMenuRow extends StatelessWidget {
  const _PartnerMenuRow({required this.tile});

  final PartnerMenuTileSpec tile;

  @override
  Widget build(BuildContext context) {
    final badgeText = tile.badgeCount > 99 ? '99+' : '${tile.badgeCount}';
    return TactileScale(
      isPartner: true,
      child: InkWell(
        key: Key('partner_tile_${tile.id}'),
        onTap: () => unawaited(context.push(tile.route)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(tile.icon, color: AppColors.primaryLight, size: 20),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        tile.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cardTitle.copyWith(fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tile.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.helper,
                      ),
                    ],
                  ),
                ),
                if (tile.badgeCount > 0) ...[
                  const SizedBox(width: 8),
                  AppStatusBadge(
                    key: Key('partner_tile_badge_${tile.id}'),
                    label: badgeText,
                    tone: tile.badgeTone,
                    compact: true,
                  ),
                ],
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupChecklistCard extends StatelessWidget {
  const _SetupChecklistCard({
    required this.checklist,
    required this.onDismiss,
    required this.onOpenRoute,
  });

  final PartnerSetupChecklist checklist;
  final VoidCallback onDismiss;
  final ValueChanged<String> onOpenRoute;

  @override
  Widget build(BuildContext context) {
    final completed = checklist.completedSteps;
    final steps = [
      (
        label: 'Akun mitra disetujui & toko aktif',
        done: true,
        route: null,
        key: 'setup_step_approved',
      ),
      (
        label: 'Tambahkan minimal 1 layanan',
        done: checklist.hasServices,
        route: AppRoutes.partnerServices,
        key: 'setup_step_services',
      ),
      (
        label: 'Tambahkan kapster aktif',
        done: checklist.hasBarbers,
        route: AppRoutes.partnerBarbers,
        key: 'setup_step_barbers',
      ),
      (
        label: 'Pasang QRIS statis toko',
        done: checklist.hasQrisConfigured,
        route: AppRoutes.partnerSettings,
        key: 'setup_step_qris',
      ),
      (
        label: 'Catat transaksi pertama',
        done: checklist.hasAnyBooking,
        route: AppRoutes.partnerManualBooking,
        key: 'setup_step_booking',
      ),
    ];

    return AppCard(
      key: const Key('partner_setup_checklist_card'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Checklist Aktivasi Toko',
                  style: AppTypography.cardTitle,
                ),
              ),
              Text(
                '$completed/5 selesai',
                style: AppTypography.monoMetric.copyWith(
                  fontSize: 12,
                  color: AppColors.primaryLight,
                ),
              ),
              IconButton(
                key: const Key('partner_setup_checklist_dismiss_btn'),
                tooltip: 'Sembunyikan sementara',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            child: LinearProgressIndicator(
              value: (completed / 5).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: context.appSurfaceElevated,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.success),
            ),
          ),
          const SizedBox(height: 10),
          for (final step in steps)
            InkWell(
              key: Key(step.key),
              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
              onTap: (!step.done && step.route != null)
                  ? () => onOpenRoute(step.route!)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      step.done
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: step.done ? AppColors.success : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        step.label,
                        style: AppTypography.body.copyWith(
                          fontSize: 13.5,
                          color: step.done
                              ? AppColors.textMuted
                              : AppColors.textPrimary,
                          decoration: step.done
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),
                    ),
                    if (!step.done && step.route != null)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
