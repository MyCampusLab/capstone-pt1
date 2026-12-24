import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_role_placeholders.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/providers/super_admin_providers.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/application_review_sheet.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/broadcast_notification_sheet.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/onboarding_tab.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/tenant_health_tab.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/tenant_staff_sheet.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/widgets/thesis_lab_tab.dart';
import 'package:go_router/go_router.dart';

class SuperAdminConsoleScreen extends ConsumerStatefulWidget {
  const SuperAdminConsoleScreen({super.key});

  @override
  ConsumerState<SuperAdminConsoleScreen> createState() => _SuperAdminConsoleScreenState();
}

class _SuperAdminConsoleScreenState extends ConsumerState<SuperAdminConsoleScreen> {
  bool _isModalOpen = false;

  void _showSnack(String message, {required bool isError}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.dangerSolid : context.appSurfaceElevated,
        ),
      );
  }

  void _flushPendingFeedback() {
    if (!mounted || _isModalOpen) return;
    final pending = ref.read(superAdminActionProvider);
    final err = pending.errorMessage;
    if (err != null) {
      _showSnack(err, isError: true);
      ref.read(superAdminActionProvider.notifier).clearMessages();
      return;
    }
    final info = pending.infoMessage;
    if (info != null) {
      _showSnack(info, isError: false);
      ref.read(superAdminActionProvider.notifier).clearMessages();
    }
  }

  Future<T?> _runWithModalGuard<T>(Future<T?> Function() openModal) async {
    if (_isModalOpen) return null;
    _isModalOpen = true;
    try {
      return await openModal();
    } finally {
      _isModalOpen = false;
      _flushPendingFeedback();
    }
  }

  Future<void> _refreshConsole(SuperAdminConsoleData current) async {
    ref.invalidate(superAdminConsoleProvider);
    await ref.read(superAdminConsoleProvider.future).catchError((_) => current);
  }

  Future<void> _refreshLab() async {
    ref.invalidate(superAdminThesisLabProvider);
    await ref.read(superAdminThesisLabProvider.future).catchError(
          (_) => ThesisLabData(
            generatedAt: DateTime.now().toUtc(),
            accuracy: const ThesisAccuracyMetrics(
              sampleCount: 0,
              meetsMaeTarget: false,
              meetsMapeTarget: false,
              passesThesisTarget: false,
            ),
            latency: const ThesisLatencyMetrics(sampleCount: 0, meetsLatencyTarget: false),
            workloadVariance: const ThesisWorkloadVariance(
              smartDispatch: ThesisDispatchVarianceBucket(
                activeBarbers: 0,
                totalCuts: 0,
                avgMinutesPerBarber: 0,
                varianceMinutesSq: 0,
                stddevMinutes: 0,
                minMinutes: 0,
                maxMinutes: 0,
              ),
              manualDispatch: ThesisDispatchVarianceBucket(
                activeBarbers: 0,
                totalCuts: 0,
                avgMinutesPerBarber: 0,
                varianceMinutesSq: 0,
                stddevMinutes: 0,
                minMinutes: 0,
                maxMinutes: 0,
              ),
              overallVarianceMinutesSq: 0,
              overallStddevMinutes: 0,
            ),
            barberWorkloads: const [],
            tenantSummaries: const [],
          ),
        );
  }

  Future<void> _handleSignOut() async {
    await _runWithModalGuard<void>(() => showPartnerSignOutDialog(context, ref));
  }

  Future<void> _openBroadcast(List<SuperAdminTenantItem> tenants) async {
    final submission = await _runWithModalGuard<BroadcastSubmission>(
      () => showBroadcastNotificationSheet(context, tenants: tenants),
    );
    if (submission == null || !mounted) return;
    await ref.read(superAdminActionProvider.notifier).sendBroadcast(
          scope: submission.scope,
          title: submission.title,
          body: submission.body,
          tenantId: submission.tenantId,
        );
  }

  Future<void> _openReview(SuperAdminApplicationItem application) async {
    if (ref.read(superAdminActionProvider).isAnyBusy) {
      _showSnack('Tunggu proses sebelumnya selesai.', isError: false);
      return;
    }
    final repo = ref.read(superAdminRepositoryProvider);
    final decision = await _runWithModalGuard<ApplicationDecision>(
      () => showApplicationReviewSheet(
        context,
        application: application,
        resolveSignedUrl: repo.createKycDocumentSignedUrl,
      ),
    );
    if (decision == null || !mounted) return;
    if (decision.approved) {
      await ref.read(superAdminActionProvider.notifier).approveApplication(
            applicationId: application.id,
            slug: decision.slug,
            reviewNote: decision.note,
          );
    } else {
      await ref.read(superAdminActionProvider.notifier).rejectApplication(
            applicationId: application.id,
            reviewNote: decision.note,
          );
    }
  }

  Future<void> _confirmToggleTenant(SuperAdminTenantItem tenant, bool nextActive) async {
    final outcome = await _runWithModalGuard<({bool confirmed, String? reason})>(
      () => showDialog<({bool confirmed, String? reason})>(
        context: context,
        builder: (_) => _TenantToggleConfirmDialog(
          tenantName: tenant.name,
          nextActive: nextActive,
        ),
      ),
    );
    if (outcome == null || !outcome.confirmed || !mounted) return;
    await ref.read(superAdminActionProvider.notifier).setTenantActive(
          tenantId: tenant.id,
          isActive: nextActive,
          reason: outcome.reason,
        );
  }

  Future<void> _openInspectStaff(SuperAdminTenantItem tenant) async {
    if (ref.read(superAdminActionProvider).isAnyBusy) {
      _showSnack('Tunggu proses sebelumnya selesai.', isError: false);
      return;
    }
    final repo = ref.read(superAdminRepositoryProvider);
    final decision = await _runWithModalGuard<StaffSuspendDecision>(
      () => showTenantStaffSheet(
        context,
        tenant: tenant,
        loadStaff: repo.fetchTenantStaff,
      ),
    );
    if (decision == null || !mounted) return;
    final confirmed = await _runWithModalGuard<bool>(
      () => showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: decision.suspend ? 'Suspend Akun Staf?' : 'Aktifkan Akun Staf?',
          content: Text(
            decision.suspend
                ? '${decision.member.fullName} tidak akan dapat masuk atau memproses operasional toko.'
                : 'Akses ${decision.member.fullName} akan dipulihkan kembali.',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('sa_confirm_staff_toggle_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: decision.suspend ? AppColors.dangerSolid : AppColors.success,
                foregroundColor:
                    decision.suspend ? AppColors.textPrimary : dialogContext.appOnAccent,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(decision.suspend ? 'Suspend' : 'Aktifkan'),
            ),
          ],
        ),
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref.read(superAdminActionProvider.notifier).setUserSuspended(
          userId: decision.member.userId,
          isSuspended: decision.suspend,
        );
  }

  Future<void> _openManageSubscription(SuperAdminTenantItem tenant) async {
    if (ref.read(superAdminActionProvider).isAnyBusy) {
      _showSnack('Tunggu proses sebelumnya selesai.', isError: false);
      return;
    }
    final update = await _runWithModalGuard<TenantSubscriptionUpdate>(
      () => showTenantSubscriptionSheet(context, tenant),
    );
    if (update == null || !mounted) return;
    await ref.read(superAdminActionProvider.notifier).updateTenantSubscription(
          tenantId: tenant.id,
          tier: update.tier,
          status: update.status,
          maxActiveBarbers: update.maxActiveBarbers,
          expiresDays: update.expiresDays,
        );
  }

  String? _selectedTenantSlug(List<SuperAdminTenantItem> tenants, String? tenantId) {
    if (tenantId == null) return null;
    for (final tenant in tenants) {
      if (tenant.id == tenantId) return tenant.slug;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final consoleAsync = ref.watch(superAdminConsoleProvider);
    final actionState = ref.watch(superAdminActionProvider);
    final selectedLabTenantId = ref.watch(superAdminSelectedLabTenantProvider);

    ref.listen<SuperAdminActionState>(superAdminActionProvider, (previous, next) {
      if (_isModalOpen) return;
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        _showSnack(err, isError: true);
        ref.read(superAdminActionProvider.notifier).clearMessages();
        return;
      }
      final info = next.infoMessage;
      if (info != null && info != previous?.infoMessage) {
        _showSnack(info, isError: false);
        ref.read(superAdminActionProvider.notifier).clearMessages();
      }
    });

    final console = consoleAsync.hasError ? null : consoleAsync.valueOrNull;
    final tenants = console?.tenants ?? const <SuperAdminTenantItem>[];

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: Row(
            children: [
              const BrandLogoMark.partner(size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SmartBarber',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.sectionTitle.copyWith(
                        fontSize: 15,
                      ),
                    ),
                    const Text(
                      'Super Admin',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              key: const Key('sa_broadcast_btn'),
              tooltip: 'Broadcast Notifikasi',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: console == null || actionState.isAnyBusy
                  ? null
                  : () => unawaited(_openBroadcast(tenants)),
              icon: const Icon(Icons.campaign_outlined),
            ),
            IconButton(
              key: const Key('sa_account_btn'),
              tooltip: 'Akun Saya',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => unawaited(context.push(AppRoutes.partnerAccount)),
              icon: const Icon(Icons.account_circle_outlined),
            ),
            IconButton(
              key: const Key('sa_logout_btn'),
              tooltip: 'Keluar',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => unawaited(_handleSignOut()),
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
          bottom: TabBar(
            indicatorColor: AppColors.primary,
            labelColor: AppColors.primaryLight,
            unselectedLabelColor: AppColors.textMuted,
            dividerColor: context.appBorder,
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            tabs: const [
              Tab(text: 'Onboarding'),
              Tab(text: 'Tenant'),
              Tab(text: 'Lab Skripsi'),
            ],
          ),
        ),
        body: SafeArea(
          child: consoleAsync.when(
            loading: () => const AppListCardSkeleton(),
            error: (error, _) {
              final failure = SuperAdminFailure.fromError(error);
              return AppErrorView(
                title: 'Konsol Super Admin Tidak Tersedia',
                message: failure.message,
                retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
                onRetry: () {
                  if (failure.isAuthBlocked) {
                    unawaited(ref.read(authActionProvider.notifier).signOut());
                    return;
                  }
                  ref.invalidate(superAdminConsoleProvider);
                },
              );
            },
            data: (live) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppStatusBadge(
                          key: const Key('sa_live_pill'),
                          label: live.isRealtimeConnected ? 'LIVE' : 'TERJEDA',
                          tone: live.isRealtimeConnected
                              ? AppBadgeTone.success
                              : AppBadgeTone.warning,
                          showDot: true,
                        ),
                        if (live.kpis.pendingApplications > 0)
                          AppStatusBadge(
                            label: '${live.kpis.pendingApplications} Menunggu KYC',
                            tone: AppBadgeTone.warning,
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      OnboardingTab(
                        kpis: live.kpis,
                        applications: live.applications,
                        isBusy: actionState.isAnyBusy,
                        onReview: (app) => unawaited(_openReview(app)),
                        onRefresh: () => _refreshConsole(live),
                      ),
                      TenantHealthTab(
                        kpis: live.kpis,
                        tenants: live.tenants,
                        isBusy: actionState.isAnyBusy,
                        onToggleActive: (tenant, {required nextActive}) =>
                            unawaited(_confirmToggleTenant(tenant, nextActive)),
                        onInspectStaff: (tenant) => unawaited(_openInspectStaff(tenant)),
                        onManageSubscription: (tenant) =>
                            unawaited(_openManageSubscription(tenant)),
                        onRefresh: () => _refreshConsole(live),
                      ),
                      Consumer(
                        builder: (context, labRef, _) {
                          final labAsync = labRef.watch(superAdminThesisLabProvider);
                          return ThesisLabTab(
                            tenants: live.tenants,
                            selectedTenantId: selectedLabTenantId,
                            labAsync: labAsync,
                            isExportingCsv: actionState.isBusyFor('export_csv'),
                            isCopyingCsv: actionState.isBusyFor('copy_csv'),
                            onSelectTenant: (tenantId) =>
                                labRef.read(superAdminSelectedLabTenantProvider.notifier).state =
                                    tenantId,
                            onExportCsv: () => unawaited(
                              labRef.read(superAdminActionProvider.notifier).exportThesisCsv(
                                    tenantId: selectedLabTenantId,
                                    tenantSlug:
                                        _selectedTenantSlug(live.tenants, selectedLabTenantId),
                                  ),
                            ),
                            onCopyCsv: () => unawaited(
                              labRef.read(superAdminActionProvider.notifier).copyThesisCsv(
                                    tenantId: selectedLabTenantId,
                                  ),
                            ),
                            onRetry: _refreshLab,
                          );
                        },
                      ),
                    ],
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

class _TenantToggleConfirmDialog extends StatefulWidget {
  const _TenantToggleConfirmDialog({
    required this.tenantName,
    required this.nextActive,
  });

  final String tenantName;
  final bool nextActive;

  @override
  State<_TenantToggleConfirmDialog> createState() => _TenantToggleConfirmDialogState();
}

class _TenantToggleConfirmDialogState extends State<_TenantToggleConfirmDialog> {
  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nextActive = widget.nextActive;
    return AppModalDialog(
      title: nextActive ? 'Aktifkan Kembali Toko?' : 'Suspend Toko Mitra?',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              nextActive
                  ? 'Toko ${widget.tenantName} akan kembali tampil di aplikasi pelanggan dan staf dapat beroperasi.'
                  : 'Toko ${widget.tenantName} akan ditutup otomatis dan staf tidak bisa memproses antrean baru selama disuspend.',
              style: AppTypography.body,
            ),
            if (!nextActive) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('sa_suspend_reason_field'),
                controller: _reasonCtrl,
                maxLength: 300,
                maxLines: 2,
                style: AppTypography.body,
                decoration: const InputDecoration(
                  hintText: 'Alasan suspend (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.of(context).pop((confirmed: false, reason: null)),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('sa_confirm_tenant_toggle_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: nextActive ? AppColors.success : AppColors.dangerSolid,
            foregroundColor: nextActive ? context.appOnAccent : AppColors.textPrimary,
            minimumSize: const Size(0, 48),
          ),
          onPressed: () {
            final clean = _reasonCtrl.text.trim();
            Navigator.of(context).pop(
              (confirmed: true, reason: nextActive || clean.isEmpty ? null : clean),
            );
          },
          child: Text(nextActive ? 'Aktifkan' : 'Ya, Suspend'),
        ),
      ],
    );
  }
}
