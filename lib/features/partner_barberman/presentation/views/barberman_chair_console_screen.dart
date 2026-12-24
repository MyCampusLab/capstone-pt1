import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_role_placeholders.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/providers/barberman_console_providers.dart';
import 'package:go_router/go_router.dart';

class BarbermanChairConsoleScreen extends ConsumerStatefulWidget {
  const BarbermanChairConsoleScreen({super.key});

  @override
  ConsumerState<BarbermanChairConsoleScreen> createState() =>
      _BarbermanChairConsoleScreenState();
}

class _BarbermanChairConsoleScreenState extends ConsumerState<BarbermanChairConsoleScreen> {
  Timer? _tickTimer;
  DateTime _nowUtc = DateTime.now().toUtc();
  Duration _serverOffset = Duration.zero;
  bool _isModalOpen = false;
  final Map<String, ({DateTime calledAt, int callCount, int cooldownSeconds})>
      _localCallOverrides = {};

  @override
  void initState() {
    super.initState();
    _nowUtc = ref.read(clockNowProvider)().toUtc();
    final initial = ref.read(barbermanChairConsoleProvider);
    final console = initial.hasError ? null : initial.valueOrNull;
    if (console != null) {
      _syncServerOffset(console.serverNow);
      _nowUtc = _effectiveNowUtc();
      _syncTicker(console);
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _tickTimer = null;
    super.dispose();
  }

  void _syncServerOffset(DateTime serverNow) {
    final deviceNow = ref.read(clockNowProvider)().toUtc();
    _serverOffset = serverNow.toUtc().difference(deviceNow);
  }

  DateTime _effectiveNowUtc() => ref.read(clockNowProvider)().toUtc().add(_serverOffset);

  int _cooldownSecondsFor(BarbermanQueueItem item) =>
      _localCallOverrides[item.id]?.cooldownSeconds ?? BarbermanQueueItem.callCooldownSeconds;

  BarbermanQueueItem _applyLocalCallOverride(BarbermanQueueItem item) {
    final override = _localCallOverrides[item.id];
    if (override == null) return item;
    final serverNewer = item.lastCalledAt != null && !item.lastCalledAt!.isBefore(override.calledAt);
    if (serverNewer && item.callCount >= override.callCount) {
      return item;
    }
    return item.copyWith(
      lastCalledAt: override.calledAt,
      callCount: override.callCount > item.callCount ? override.callCount : item.callCount,
    );
  }

  bool _needsTicker(BarbermanChairConsole console) {
    if (console.hasInService) return true;
    final now = _effectiveNowUtc();
    for (final item in console.upcomingQueue) {
      if ((item.isCheckedIn || item.isOnHold) &&
          _applyLocalCallOverride(item).remainingCallCooldownSeconds(
                now,
                cooldownSeconds: _cooldownSecondsFor(item),
              ) >
              0) {
        return true;
      }
    }
    return false;
  }

  void _syncTicker(BarbermanChairConsole? console) {
    final active = console != null && _needsTicker(console);
    if (active) {
      if (_tickTimer != null) return;
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final currentAsync = ref.read(barbermanChairConsoleProvider);
        final current = currentAsync.hasError ? null : currentAsync.valueOrNull;
        final nextNow = _effectiveNowUtc();
        setState(() => _nowUtc = nextNow);
        if (current == null || !_needsTicker(current)) {
          _tickTimer?.cancel();
          _tickTimer = null;
        }
      });
    } else if (_tickTimer != null) {
      _tickTimer?.cancel();
      _tickTimer = null;
    }
  }

  void _pruneOverrides(BarbermanChairConsole console) {
    final byId = <String, BarbermanQueueItem>{
      for (final item in console.upcomingQueue) item.id: item,
    };
    _localCallOverrides.removeWhere((id, override) {
      final serverItem = byId[id];
      if (serverItem == null) return true;
      return serverItem.lastCalledAt != null &&
          !serverItem.lastCalledAt!.isBefore(override.calledAt) &&
          serverItem.callCount >= override.callCount;
    });
  }

  void _showActionSnack(String message, {required bool isError}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.dangerSolid : context.appSurfaceElevated,
        ),
      );
  }

  void _flushPendingActionFeedback() {
    if (!mounted || _isModalOpen) return;
    final pending = ref.read(barbermanConsoleActionProvider);
    final err = pending.errorMessage;
    if (err != null) {
      _showActionSnack(err, isError: true);
      ref.read(barbermanConsoleActionProvider.notifier).clearMessages();
      return;
    }
    final info = pending.infoMessage;
    if (info != null) {
      _showActionSnack(info, isError: false);
      ref.read(barbermanConsoleActionProvider.notifier).clearMessages();
    }
  }

  Future<T?> _runWithModalGuard<T>(Future<T?> Function() openModal) async {
    if (_isModalOpen) return null;
    _isModalOpen = true;
    try {
      return await openModal();
    } finally {
      _isModalOpen = false;
      _flushPendingActionFeedback();
    }
  }

  Future<void> _onRefresh(BarbermanChairConsole current) async {
    ref.invalidate(barbermanChairConsoleProvider);
    await ref.read(barbermanChairConsoleProvider.future).catchError((_) => current);
  }

  Future<void> _handleSignOut() async {
    await _runWithModalGuard<void>(() => showPartnerSignOutDialog(context, ref));
  }

  Future<void> _handleToggleShift(bool nextValue) async {
    await ref.read(barbermanConsoleActionProvider.notifier).toggleDuty(isOnDuty: nextValue);
  }

  Future<void> _handleSelectBreak(BarbermanChairConsole console, String reason) async {
    await ref.read(barbermanConsoleActionProvider.notifier).setBreakStatus(
          barberId: console.barber.id,
          isOnDuty: false,
          breakReason: reason,
        );
  }

  Future<void> _handleResumeShift(BarbermanChairConsole console) async {
    await ref.read(barbermanConsoleActionProvider.notifier).setBreakStatus(
          barberId: console.barber.id,
          isOnDuty: true,
        );
  }

  Future<void> _handleStartCut(BarbermanQueueItem item) async {
    await ref.read(barbermanConsoleActionProvider.notifier).transitionStatus(
          reservationId: item.id,
          newStatus: 'in_service',
          successMessage: 'Layanan ${item.ticketNumber} dimulai. Selamat bekerja.',
        );
  }

  Future<void> _handleFinishCut(BarbermanQueueItem item) async {
    final elapsed = item.elapsedDurationAt(_effectiveNowUtc());
    if (elapsed.inSeconds < 120) {
      final confirmed = await _runWithModalGuard<bool>(
        () => showDialog<bool>(
          context: context,
          builder: (dialogContext) => AppModalDialog(
            title: 'Selesaikan Lebih Cepat?',
            content: Text(
              'Durasi ${item.displayTicketNumber} (${item.customerName}) baru '
              '${formatChairStopwatch(elapsed)}. Pastikan layanan benar-benar '
              'sudah selesai karena durasi ini dicatat untuk akurasi jadwal.',
              style: AppTypography.body,
            ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                key: const Key('bc_confirm_early_finish_btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: dialogContext.appOnAccent,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Ya, Selesai'),
              ),
            ],
          ),
        ),
      );
      if (!(confirmed ?? false) || !mounted) return;
    }
    await ref.read(barbermanConsoleActionProvider.notifier).transitionStatus(
          reservationId: item.id,
          newStatus: 'completed',
          successMessage: 'Layanan ${item.ticketNumber} ditandai selesai.',
        );
  }

  Future<void> _handleHoldCustomer(BarbermanQueueItem item) async {
    final confirmed = await _runWithModalGuard<bool>(
      () => showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Tandai Belum Hadir?',
          content: Text(
            'Tiket ${item.displayTicketNumber} (${item.customerName}) akan dipindahkan '
            'ke daftar tunda sementara agar Anda bisa melayani tamu berikutnya.',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('bc_confirm_hold_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
                foregroundColor: dialogContext.appOnAccent,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Tunda'),
            ),
          ],
        ),
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref.read(barbermanConsoleActionProvider.notifier).transitionStatus(
          reservationId: item.id,
          newStatus: 'on_hold',
          successMessage: 'Tiket ${item.ticketNumber} ditunda sementara.',
          note: 'Tamu belum hadir saat dipanggil di kursi.',
        );
  }

  Future<void> _handleRestoreCustomer(BarbermanQueueItem item) async {
    await ref.read(barbermanConsoleActionProvider.notifier).transitionStatus(
          reservationId: item.id,
          newStatus: 'checked_in',
          successMessage: 'Tiket ${item.ticketNumber} dikembalikan ke antrean.',
          note: 'Tamu sudah siap di ruang tunggu.',
        );
  }

  Future<void> _handleCallCustomer(BarbermanQueueItem item) async {
    final result = await ref
        .read(barbermanConsoleActionProvider.notifier)
        .callCustomer(reservationId: item.id);
    if (result == null || !mounted) return;
    setState(() {
      _localCallOverrides[item.id] = (
        calledAt: result.calledAt,
        callCount: result.callCount,
        cooldownSeconds: result.cooldownSeconds > 0
            ? result.cooldownSeconds
            : BarbermanQueueItem.callCooldownSeconds,
      );
      _nowUtc = _effectiveNowUtc();
    });
    final currentAsync = ref.read(barbermanChairConsoleProvider);
    final current = currentAsync.hasError ? null : currentAsync.valueOrNull;
    _syncTicker(current);
  }

  @override
  Widget build(BuildContext context) {
    final consoleAsync = ref.watch(barbermanChairConsoleProvider);
    final actionState = ref.watch(barbermanConsoleActionProvider);
    final fallbackUser = ref.watch(authUserProvider).valueOrNull;

    ref
      ..listen<AsyncValue<BarbermanChairConsole>>(
        barbermanChairConsoleProvider,
        (_, next) {
          final latest = next.hasError ? null : next.valueOrNull;
          if (latest != null) {
            _syncServerOffset(latest.serverNow);
            _pruneOverrides(latest);
            _nowUtc = _effectiveNowUtc();
          }
          _syncTicker(latest);
        },
      )
      ..listen<BarbermanConsoleActionState>(
        barbermanConsoleActionProvider,
        (previous, next) {
          if (_isModalOpen) return;
          final err = next.errorMessage;
          if (err != null && err != previous?.errorMessage) {
            _showActionSnack(err, isError: true);
            ref.read(barbermanConsoleActionProvider.notifier).clearMessages();
            return;
          }
          final info = next.infoMessage;
          if (info != null && info != previous?.infoMessage) {
            _showActionSnack(info, isError: false);
            ref.read(barbermanConsoleActionProvider.notifier).clearMessages();
          }
        },
      );

    final console = consoleAsync.hasError ? null : consoleAsync.valueOrNull;
    final appBarName = console?.barber.name ?? fallbackUser?.fullName ?? 'Konsol Kapster';
    final avatarUrl = console?.barber.avatarUrl;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: Row(
          children: [
            const BrandLogoMark.partner(size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                appBarName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.sectionTitle,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('bc_account_btn'),
            tooltip: 'Akun Saya',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => unawaited(context.push(AppRoutes.partnerAccount)),
            icon: avatarUrl != null && avatarUrl.isNotEmpty
                ? ClipOval(
                    child: AppNetworkImage(
                      url: avatarUrl,
                      width: 28,
                      height: 28,
                    ),
                  )
                : const Icon(Icons.account_circle_outlined),
          ),
          IconButton(
            key: const Key('bc_logout_btn'),
            tooltip: 'Keluar',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => unawaited(_handleSignOut()),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: consoleAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = BarbermanConsoleFailure.fromError(error);
            return AppErrorView(
              title: 'Konsol Kursi Tidak Tersedia',
              message: failure.message,
              retryLabel: failure.needsSignOutOption ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.needsSignOutOption) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(barbermanChairConsoleProvider);
              },
            );
          },
          data: (live) {
            final nowUtc = _nowUtc;
            final active = live.activeReservation;
            final nextReadyRaw = active == null ? live.nextReadyReservation : null;
            final nextReady = nextReadyRaw == null ? null : _applyLocalCallOverride(nextReadyRaw);
            final remainingActionable = live.remainingActionableQueue
                .map(_applyLocalCallOverride)
                .toList(growable: false);
            final waitingCheckIn = live.waitingCheckInQueue;

            return RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: context.appSurfaceElevated,
              onRefresh: () => _onRefresh(live),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _ChairHeaderStrip(console: live),
                  if (!live.tenantIsActive) ...[
                    const SizedBox(height: 12),
                    const _InlineBanner(
                      key: Key('bc_tenant_inactive_banner'),
                      backgroundColor: AppColors.dangerSolid,
                      icon: Icons.block_rounded,
                      text: 'Toko sedang dinonaktifkan sementara oleh pengelola platform.',
                    ),
                  ] else if (!live.barber.isActive) ...[
                    const SizedBox(height: 12),
                    const _InlineBanner(
                      key: Key('bc_barber_inactive_banner'),
                      backgroundColor: AppColors.dangerSolid,
                      icon: Icons.person_off_outlined,
                      text: 'Kursi Anda sedang dinonaktifkan oleh Pemilik Toko.',
                    ),
                  ] else if (!live.tenantIsOpen) ...[
                    const SizedBox(height: 12),
                    const _InlineBanner(
                      key: Key('bc_tenant_closed_banner'),
                      backgroundColor: AppColors.warningSurface,
                      borderColor: AppColors.warning,
                      icon: Icons.storefront_outlined,
                      text: 'Status toko sedang tutup. Anda tetap dapat menyelesaikan antrean aktif.',
                    ),
                  ],
                  const SizedBox(height: 12),
                  _ShiftToggleCard(
                    console: live,
                    isBusy: actionState.isAnyBusy,
                    onChanged: (value) => unawaited(_handleToggleShift(value)),
                    onSelectBreak: (reason) => unawaited(_handleSelectBreak(live, reason)),
                    onResume: () => unawaited(_handleResumeShift(live)),
                  ),
                  const SizedBox(height: 12),
                  _TodayKpiStrip(summary: live.summary),
                  const SizedBox(height: 16),
                  AnimatedSwitcher(
                    duration: AppMotion.reduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: AppMotion.partnerCurve,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.985, end: 1).animate(anim),
                        child: child,
                      ),
                    ),
                    child: active != null
                        ? _ActiveCuttingHeroCard(
                            key: ValueKey<String>('active_${active.id}'),
                            item: active,
                            nowUtc: nowUtc,
                            isBusy: actionState.isAnyBusy,
                            isFinishingThis:
                                actionState.isBusyFor(active.id, status: 'completed'),
                            onFinish: () => unawaited(_handleFinishCut(active)),
                          )
                        : nextReady != null
                            ? _NextGuestHeroCard(
                                key: ValueKey<String>('ready_${nextReady.id}'),
                                item: nextReady,
                                console: live,
                                nowUtc: nowUtc,
                                cooldownSeconds: _cooldownSecondsFor(nextReady),
                                isBusy: actionState.isAnyBusy,
                                isStartingThis: actionState.isBusyFor(
                                  nextReady.id,
                                  status: 'in_service',
                                ),
                                isCallingThis:
                                    actionState.isCallingFor(nextReady.id),
                                onStart: () =>
                                    unawaited(_handleStartCut(nextReady)),
                                onCall: () =>
                                    unawaited(_handleCallCustomer(nextReady)),
                                onHold: () =>
                                    unawaited(_handleHoldCustomer(nextReady)),
                              )
                            : _EmptyChairHeroCard(
                                key: const ValueKey<String>('empty_chair'),
                                console: live,
                              ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Antrean Saya Berikutnya',
                    style: AppTypography.cardTitle,
                  ),
                  const SizedBox(height: 10),
                  if (remainingActionable.isEmpty)
                    const AppCard(
                      child: Text(
                        'Belum ada tamu berikutnya yang sudah check-in pada kursi ini.',
                        style: AppTypography.helper,
                      ),
                    )
                  else
                    for (final item in remainingActionable) ...[
                      _UpcomingQueueCard(
                        item: item,
                        console: live,
                        nowUtc: nowUtc,
                        cooldownSeconds: _cooldownSecondsFor(item),
                        isBusy: actionState.isAnyBusy,
                        isRestoringThis: actionState.isBusyFor(item.id, status: 'checked_in'),
                        isStartingThis: actionState.isBusyFor(item.id, status: 'in_service'),
                        isCallingThis: actionState.isCallingFor(item.id),
                        onCall: () => unawaited(_handleCallCustomer(item)),
                        onHold: () => unawaited(_handleHoldCustomer(item)),
                        onRestore: () => unawaited(_handleRestoreCustomer(item)),
                        onStart: () => unawaited(_handleStartCut(item)),
                      ),
                      const SizedBox(height: 10),
                    ],
                  if (waitingCheckIn.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Menunggu Check-In Kasir (${waitingCheckIn.length})',
                      style: AppTypography.cardTitle.copyWith(
                        fontSize: 14,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final item in waitingCheckIn) ...[
                      _WaitingCheckInCard(item: item),
                      const SizedBox(height: 8),
                    ],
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

class _ChairHeaderStrip extends StatelessWidget {
  const _ChairHeaderStrip({required this.console});

  final BarbermanChairConsole console;

  @override
  Widget build(BuildContext context) {
    final isLive = console.isRealtimeConnected;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          key: const Key('bc_chair_pill'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppTheme.microRadius),
          ),
          child: Text(
            console.barber.chairLabel,
            style: TextStyle(
              color: context.appOnAccent,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(
            console.tenantName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        AppStatusBadge(
          key: const Key('bc_live_pill'),
          label: isLive ? 'LIVE' : 'TERJEDA',
          tone: isLive ? AppBadgeTone.success : AppBadgeTone.warning,
          showDot: true,
        ),
      ],
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({
    required this.backgroundColor,
    required this.icon,
    required this.text,
    this.borderColor,
    super.key,
  });

  final Color backgroundColor;
  final Color? borderColor;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.textPrimary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTypography.helper.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShiftToggleCard extends StatelessWidget {
  const _ShiftToggleCard({
    required this.console,
    required this.isBusy,
    required this.onChanged,
    required this.onSelectBreak,
    required this.onResume,
  });

  static const List<({String code, String label})> _breakReasons = [
    (code: 'shalat', label: 'Shalat'),
    (code: 'makan', label: 'Makan'),
    (code: 'istirahat', label: 'Istirahat'),
    (code: 'urusan_toko', label: 'Urusan Toko'),
  ];

  final BarbermanChairConsole console;
  final bool isBusy;
  final ValueChanged<bool> onChanged;
  final ValueChanged<String> onSelectBreak;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final isOnDuty = console.barber.isOnDuty;
    final locked = console.isShiftLockActive;
    final canSwitch = console.canOperate && !isBusy && !locked;
    final statusColor = isOnDuty ? AppColors.success : AppColors.warning;
    final breakLabel = console.barber.breakReasonLabel ?? 'Istirahat';
    final radius = BorderRadius.circular(AppTheme.bannerRadius);

    return Container(
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: radius,
        border: Border.all(color: context.appBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 4, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile.adaptive(
                    key: const Key('bc_shift_switch'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    activeTrackColor: AppColors.success.withValues(alpha: 0.45),
                    activeThumbColor: AppColors.success,
                    title: Text(
                      isOnDuty ? 'SHIFT AKTIF — SIAP MENCUKUR' : 'Sedang Jeda: $breakLabel',
                      style: AppTypography.body.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      isOnDuty
                          ? 'Kursi terbuka untuk antrean berikutnya.'
                          : 'Waktu jeda ibadah/istirahat tidak mengurangi penilaian kecepatanmu.',
                      style: AppTypography.helper,
                    ),
                    value: isOnDuty,
                    onChanged: canSwitch ? onChanged : null,
                  ),
                ),
                if (isOnDuty && !locked && console.canOperate)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Jeda Cepat:',
                          style: AppTypography.helper.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final reason in _breakReasons)
                              ActionChip(
                                key: Key('bc_break_${reason.code}'),
                                label: Text(reason.label),
                                onPressed: isBusy ? null : () => onSelectBreak(reason.code),
                                side: BorderSide(color: context.appBorder),
                                labelStyle: AppTypography.helper.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (!isOnDuty && console.canOperate)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                    child: ElevatedButton.icon(
                      key: const Key('bc_resume_shift_btn'),
                      onPressed: isBusy ? null : onResume,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: context.appOnAccent,
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text('Lanjut Cukur'),
                    ),
                  ),
                if (locked)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Shift terkunci saat sedang melayani pelanggan. Selesaikan layanan terlebih dahulu.',
                            style: AppTypography.helper.copyWith(
                              color: AppColors.primaryLight,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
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

class _TodayKpiStrip extends StatelessWidget {
  const _TodayKpiStrip({required this.summary});

  final BarbermanChairSummary summary;

  @override
  Widget build(BuildContext context) {
    final dividerColor = context.appBorder;
    return Container(
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
        border: Border.all(color: dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder.symmetric(
          inside: BorderSide(color: dividerColor),
        ),
        children: [
          TableRow(
            children: [
              _KpiTile(
                key: const Key('bc_kpi_completed'),
                label: 'Selesai',
                value: '${summary.completedToday}',
                accent: AppColors.success,
              ),
              _KpiTile(
                key: const Key('bc_kpi_queue'),
                label: 'Antrean Saya',
                value: '${summary.actionableQueueCount}',
                accent: AppColors.primary,
                caption: summary.waitingCheckInCount > 0
                    ? '+${summary.waitingCheckInCount} blm check-in'
                    : null,
              ),
              _KpiTile(
                key: const Key('bc_kpi_avg_duration'),
                label: 'Rata Durasi',
                value: summary.avgDurationLabel,
                accent: AppColors.infoText,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.accent,
    this.caption,
    super.key,
  });

  final String label;
  final String value;
  final Color accent;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: AppTypography.sectionTitle.copyWith(
                color: accent,
                fontSize: 20,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppTypography.helper.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 2),
            Text(
              caption!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.helper,
            ),
          ],
        ],
      ),
    );
  }
}

class _ActiveCuttingHeroCard extends StatelessWidget {
  const _ActiveCuttingHeroCard({
    required this.item,
    required this.nowUtc,
    required this.isBusy,
    required this.isFinishingThis,
    required this.onFinish,
    super.key,
  });

  final BarbermanQueueItem item;
  final DateTime nowUtc;
  final bool isBusy;
  final bool isFinishingThis;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final elapsed = item.elapsedDurationAt(nowUtc);
    final ratio = item.progressRatioAt(nowUtc);
    final clampedProgress = ratio.clamp(0.0, 1.0);
    final Color barColor;
    final String? overrunNote;
    if (ratio > 1.2) {
      barColor = AppColors.danger;
      overrunNote = 'Melewati 120% target durasi';
    } else if (ratio > 1.0) {
      barColor = AppColors.warning;
      overrunNote = 'Mendekati / lewat target durasi';
    } else {
      barColor = AppColors.success;
      overrunNote = null;
    }

    return AppCard(
      key: const Key('bc_hero_in_service'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _TicketPill(ticketNumber: item.displayTicketNumber),
              const AppStatusBadge(
                label: 'Sedang Dilayani',
                tone: AppBadgeTone.success,
                showDot: true,
              ),
              _MetaChip(label: item.bookingTypeLabel),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            item.customerName,
            style: AppTypography.partnerDisplay.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 8),
          _ServiceAndNoteChips(item: item),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.appBackground,
              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
              border: Border.all(color: context.appBorder),
            ),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatChairStopwatch(elapsed),
                    key: const Key('bc_stopwatch_text'),
                    style: AppTypography.monoDisplay.copyWith(
                      fontSize: 36,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Target Fuzzy: ~${item.targetFuzzyMinutes} mnt',
                  style: AppTypography.helper.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  child: LinearProgressIndicator(
                    key: const Key('bc_progress_bar'),
                    value: clampedProgress,
                    minHeight: 6,
                    backgroundColor: context.appSurfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                  ),
                ),
                if (overrunNote != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    overrunNote,
                    key: const Key('bc_overrun_note'),
                    style: AppTypography.helper.copyWith(
                      color: ratio > 1.2 ? AppColors.dangerText : AppColors.warning,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          TactileScale(
            isPartner: true,
            enabled: !isBusy,
            enableHaptics: true,
            child: ElevatedButton.icon(
              key: const Key('bc_finish_cut_btn'),
              onPressed: isBusy ? null : onFinish,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: context.appOnAccent,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                ),
              ),
              icon: isFinishingThis
                  ? const AppLoadingIndicator.button()
                  : const Icon(Icons.check_circle_outline_rounded),
              label: Text(
                isFinishingThis ? 'Menyimpan...' : 'Selesai Potong',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NextGuestHeroCard extends StatelessWidget {
  const _NextGuestHeroCard({
    required this.item,
    required this.console,
    required this.nowUtc,
    required this.cooldownSeconds,
    required this.isBusy,
    required this.isStartingThis,
    required this.isCallingThis,
    required this.onStart,
    required this.onCall,
    required this.onHold,
    super.key,
  });

  final BarbermanQueueItem item;
  final BarbermanChairConsole console;
  final DateTime nowUtc;
  final int cooldownSeconds;
  final bool isBusy;
  final bool isStartingThis;
  final bool isCallingThis;
  final VoidCallback onStart;
  final VoidCallback onCall;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final cooldownLeft = item.remainingCallCooldownSeconds(
      nowUtc,
      cooldownSeconds: cooldownSeconds,
    );
    final canCall = console.canOperate &&
        console.barber.isOnDuty &&
        !isBusy &&
        !item.isCallLimitReached &&
        cooldownLeft == 0;
    final canStart = console.canStartCut && !isBusy;

    return AppCard(
      key: const Key('bc_hero_ready'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _TicketPill(ticketNumber: item.displayTicketNumber),
              const AppStatusBadge(
                label: 'TAMU BERIKUTNYA SIAP',
                tone: AppBadgeTone.primary,
                showDot: true,
              ),
              _MetaChip(label: item.bookingTypeLabel),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            item.customerName,
            style: AppTypography.partnerDisplay.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 6),
          Text(
            'Est. ${formatTimeWib(item.estimatedStartTime)} · ~${item.targetFuzzyMinutes} mnt',
            style: AppTypography.helper.copyWith(
              color: AppColors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          _ServiceAndNoteChips(item: item),
          if (!console.barber.isOnDuty) ...[
            const SizedBox(height: 12),
            Text(
              'Aktifkan shift Anda terlebih dahulu untuk memulai layanan atau memanggil tamu.',
              style: AppTypography.helper.copyWith(
                color: AppColors.dangerText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          TactileScale(
            isPartner: true,
            enabled: canStart,
            enableHaptics: true,
            child: ElevatedButton.icon(
              key: const Key('bc_start_cut_btn'),
              onPressed: canStart ? onStart : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: context.appOnAccent,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                ),
              ),
              icon: isStartingThis
                  ? const AppLoadingIndicator.button()
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(
                isStartingThis ? 'Memulai...' : 'Mulai Potong',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('bc_hero_call_btn'),
                onPressed: canCall ? onCall : null,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: isCallingThis
                    ? const AppLoadingIndicator.button(size: 16)
                    : const Icon(Icons.campaign_outlined, size: 18),
                label: Text(_callButtonLabel(item, cooldownLeft, isCallingThis)),
              ),
              OutlinedButton.icon(
                key: const Key('bc_hero_hold_btn'),
                onPressed: (console.canOperate && !isBusy) ? onHold : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.warning,
                  side: const BorderSide(color: AppColors.warning),
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.person_off_outlined, size: 18),
                label: const Text('Tamu Belum Hadir'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyChairHeroCard extends StatelessWidget {
  const _EmptyChairHeroCard({required this.console, super.key});

  final BarbermanChairConsole console;

  @override
  Widget build(BuildContext context) {
    final waitingCount = console.summary.waitingCheckInCount;
    final subtitle = !console.barber.isOnDuty
        ? 'Shift Anda sedang off. Nyalakan toggle shift saat siap menerima tamu.'
        : waitingCount > 0
            ? 'Ada $waitingCount tamu terjadwal yang belum check-in di meja kasir.'
            : 'Saat tamu check-in di kasir, tiket akan muncul otomatis di sini.';

    return AppCard(
      key: const Key('bc_hero_empty'),
      child: Column(
        children: [
          const Icon(Icons.chair_outlined, size: 40, color: AppColors.primary),
          const SizedBox(height: 10),
          Text(
            'Kursi Kosong — Menunggu Antrean',
            textAlign: TextAlign.center,
            style: AppTypography.sectionTitle.copyWith(fontSize: 17),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }
}

class _UpcomingQueueCard extends StatelessWidget {
  const _UpcomingQueueCard({
    required this.item,
    required this.console,
    required this.nowUtc,
    required this.cooldownSeconds,
    required this.isBusy,
    required this.isRestoringThis,
    required this.isStartingThis,
    required this.isCallingThis,
    required this.onCall,
    required this.onHold,
    required this.onRestore,
    required this.onStart,
  });

  final BarbermanQueueItem item;
  final BarbermanChairConsole console;
  final DateTime nowUtc;
  final int cooldownSeconds;
  final bool isBusy;
  final bool isRestoringThis;
  final bool isStartingThis;
  final bool isCallingThis;
  final VoidCallback onCall;
  final VoidCallback onHold;
  final VoidCallback onRestore;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final cooldownLeft = item.remainingCallCooldownSeconds(
      nowUtc,
      cooldownSeconds: cooldownSeconds,
    );
    final canCall = console.canOperate &&
        console.barber.isOnDuty &&
        !isBusy &&
        !item.isCallLimitReached &&
        cooldownLeft == 0;

    return AppCard(
      key: Key('bc_queue_item_${item.id}'),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _TicketPill(ticketNumber: item.displayTicketNumber),
              AppStatusBadge(
                label: item.isOnHold ? 'Ditunda' : 'Check-In',
                tone: item.isOnHold ? AppBadgeTone.warning : AppBadgeTone.success,
              ),
              _MetaChip(label: item.bookingTypeLabel),
              Text(
                formatTimeWib(item.estimatedStartTime),
                style: AppTypography.helper.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.customerName,
            style: AppTypography.cardTitle.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 6),
          _ServiceAndNoteChips(item: item),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: Key('bc_call_btn_${item.id}'),
                onPressed: canCall ? onCall : null,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: isCallingThis
                    ? const AppLoadingIndicator.button(size: 16)
                    : const Icon(Icons.campaign_outlined, size: 18),
                label: Text(_callButtonLabel(item, cooldownLeft, isCallingThis)),
              ),
              if (item.isCheckedIn)
                OutlinedButton.icon(
                  key: Key('bc_hold_btn_${item.id}'),
                  onPressed: (console.canOperate && !isBusy) ? onHold : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.warning,
                    side: const BorderSide(color: AppColors.warning),
                    minimumSize: const Size(0, 48),
                  ),
                  icon: const Icon(Icons.person_off_outlined, size: 18),
                  label: const Text('Tamu Belum Hadir'),
                )
              else ...[
                OutlinedButton.icon(
                  key: Key('bc_restore_btn_${item.id}'),
                  onPressed: (console.canOperate && !isBusy) ? onRestore : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: isRestoringThis
                      ? const AppLoadingIndicator.button(size: 16)
                      : const Icon(Icons.replay_rounded, size: 18),
                  label: const Text('Kembalikan ke Antrean'),
                ),
                if (console.canStartCut)
                  ElevatedButton.icon(
                    key: Key('bc_start_hold_btn_${item.id}'),
                    onPressed: isBusy ? null : onStart,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: context.appOnAccent,
                      minimumSize: const Size(0, 48),
                    ),
                    icon: isStartingThis
                        ? const AppLoadingIndicator.button(size: 16)
                        : const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(isStartingThis ? 'Memulai...' : 'Mulai Potong'),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _WaitingCheckInCard extends StatelessWidget {
  const _WaitingCheckInCard({required this.item});

  final BarbermanQueueItem item;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: Key('bc_waiting_item_${item.id}'),
      padding: const EdgeInsets.all(12),
      radius: 12,
      child: Row(
        children: [
          _TicketPill(ticketNumber: item.displayTicketNumber),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${item.serviceDisplayLabel} · Est. ${formatTimeWib(item.estimatedStartTime)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceAndNoteChips extends StatelessWidget {
  const _ServiceAndNoteChips({required this.item});

  final BarbermanQueueItem item;

  @override
  Widget build(BuildContext context) {
    final cleanNote = sanitizeNoteText(item.notes, maxChars: 200);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _MetaChip(label: item.serviceName),
        for (final extra in item.additionalServiceNames) _MetaChip(label: '+ $extra'),
        if (cleanNote.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(AppTheme.chipRadius),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.5)),
            ),
            child: Text(
              'Catatan: $cleanNote',
              style: AppTypography.helper.copyWith(
                color: AppColors.primaryLight,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _TicketPill extends StatelessWidget {
  const _TicketPill({required this.ticketNumber});

  final String ticketNumber;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: context.appSurfaceElevated,
        borderRadius: BorderRadius.circular(AppTheme.microRadius),
        border: Border.all(color: context.appBorder),
      ),
      child: Text(
        ticketNumber,
        style: const TextStyle(
          fontFamily: AppTypography.monoFamily,
          color: AppColors.primaryLight,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFeatures: AppTypography.tabular,
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: context.appBackground,
        borderRadius: BorderRadius.circular(AppTheme.microRadius),
        border: Border.all(color: context.appBorder),
      ),
      child: Text(
        label,
        style: AppTypography.helper.copyWith(
          color: AppColors.textSecondary,
          fontSize: 12,
        ),
      ),
    );
  }
}

String _callButtonLabel(BarbermanQueueItem item, int cooldownLeft, bool isCallingThis) {
  if (isCallingThis) return 'Memanggil...';
  if (item.isCallLimitReached) return 'Batas ${BarbermanQueueItem.maxCallsPerReservation}x';
  if (cooldownLeft > 0) return 'Tunggu ${cooldownLeft}d';
  return 'Panggil Ulang';
}
