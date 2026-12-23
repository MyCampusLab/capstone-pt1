import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:geges_smartbarber/features/payment/presentation/widgets/payment_qris_card.dart';
import 'package:geges_smartbarber/features/payment/presentation/widgets/payment_status_header.dart';
import 'package:geges_smartbarber/features/payment/presentation/widgets/payment_success_view.dart';
import 'package:go_router/go_router.dart';

class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({
    required this.reservationId,
    super.key,
    this.initialResult,
  });

  final String reservationId;
  final BookingResult? initialResult;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  final GlobalKey _qrBoundaryKey = GlobalKey();
  Timer? _countdownTimer;
  AppLifecycleListener? _lifecycleListener;
  bool _isSourceSheetOpen = false;
  bool _isExitDialogOpen = false;
  bool _isCapturingQr = false;
  bool _didDismissModalForVerified = false;
  DateTime _nowUtc = DateTime.now().toUtc();

  PaymentSession? get _fallbackSession {
    final result = widget.initialResult;
    if (result == null) return null;
    return PaymentSession.fromBookingResult(result);
  }

  @override
  void initState() {
    super.initState();
    _nowUtc = ref.read(clockNowProvider)().toUtc();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        setState(() {
          _nowUtc = ref.read(clockNowProvider)().toUtc();
        });
        unawaited(
          ref.read(paymentActionProvider(widget.reservationId).notifier).checkStatus(silent: true),
        );
      },
    );
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _lifecycleListener?.dispose();
    super.dispose();
  }

  void _scheduleTimerSync(PaymentSession? session) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncCountdownTimer(session);
    });
  }

  void _syncCountdownTimer(PaymentSession? session) {
    final shouldTick = session != null && session.needsCountdownAt(_nowUtc);
    if (shouldTick) {
      if (_countdownTimer != null) return;
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) {
          _countdownTimer?.cancel();
          _countdownTimer = null;
          return;
        }
        final nextNow = ref.read(clockNowProvider)().toUtc();
        setState(() {
          _nowUtc = nextNow;
        });
        final latest = _resolveCurrentSession();
        if (latest == null || !latest.needsCountdownAt(nextNow)) {
          _countdownTimer?.cancel();
          _countdownTimer = null;
        }
      });
    } else if (_countdownTimer != null) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
    }
  }

  PaymentSession? _resolveCurrentSession() {
    final streamAsync = ref.read(paymentSessionStreamProvider(widget.reservationId));
    final actionState = ref.read(paymentActionProvider(widget.reservationId));
    return pickLatestPaymentSession(
      overrideSession: actionState.overrideSession,
      streamSession: streamAsync.valueOrNull,
      fallbackSession: _fallbackSession,
    );
  }

  Future<void> _copyText(String value, String message) async {
    unawaited(HapticFeedback.selectionClick());
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    _showSnack(message);
  }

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

  Future<void> _captureAndSaveQr(String ticketNumber) async {
    if (_isCapturingQr) return;
    final boundary = _qrBoundaryKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      _showSnack('Gambar QRIS belum siap. Coba beberapa detik lagi.', isError: true);
      return;
    }
    setState(() => _isCapturingQr = true);
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      ByteData? byteData;
      try {
        byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (byteData == null) {
        _showSnack('Gagal membuat gambar PNG dari QRIS.', isError: true);
        return;
      }
      final bytes = byteData.buffer.asUint8List();
      if (!mounted) return;
      await ref
          .read(paymentActionProvider(widget.reservationId).notifier)
          .saveQrPng(bytes: bytes, ticketNumber: ticketNumber);
    } on Object {
      _showSnack('Gagal menangkap gambar QRIS.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isCapturingQr = false);
      }
    }
  }

  Future<void> _openSourcePicker() async {
    if (_isSourceSheetOpen) return;
    _isSourceSheetOpen = true;
    ProofImageSource? chosen;
    try {
      chosen = await showAppBottomSheet<ProofImageSource>(
        context: context,
        builder: (sheetContext) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Pilih Sumber Foto Bukti', style: AppTypography.sectionTitle),
              const SizedBox(height: 6),
              Text(
                'Foto otomatis dikompres agar hemat kuota (~180 KB) dan cepat diunggah.',
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  side: const BorderSide(color: AppColors.border),
                ),
                tileColor: AppColors.surface,
                leading: const Icon(Icons.photo_camera_rounded, color: AppColors.primary),
                title: const Text('Ambil dari Kamera', style: AppTypography.cardTitle),
                subtitle: const Text('Foto langsung struk atau layar bukti bayar', style: AppTypography.helper),
                onTap: () => Navigator.of(sheetContext).pop(ProofImageSource.camera),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  side: const BorderSide(color: AppColors.border),
                ),
                tileColor: AppColors.surface,
                leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
                title: const Text('Pilih dari Galeri', style: AppTypography.cardTitle),
                subtitle: const Text('Unggah screenshot m-banking atau e-wallet', style: AppTypography.helper),
                onTap: () => Navigator.of(sheetContext).pop(ProofImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    } finally {
      _isSourceSheetOpen = false;
    }
    if (chosen == null || !mounted) return;
    await ref.read(paymentActionProvider(widget.reservationId).notifier).pickProof(chosen);
  }

  Future<void> _confirmExit() async {
    if (_isExitDialogOpen) return;
    _isExitDialogOpen = true;
    bool? shouldExit;
    try {
      shouldExit = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Keluar dari Halaman Pembayaran?',
          content: const Text(
            'Slot kursi hanya ditahan selama batas waktu 15 menit. Kamu masih dapat kembali membayar lewat tab Antrean sebelum waktu habis.',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Tetap di Sini'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
              child: const Text('Keluar'),
            ),
          ],
        ),
      );
    } finally {
      _isExitDialogOpen = false;
    }
    if (shouldExit != true || !mounted) return;
    _leaveScreen();
  }

  void _leaveScreen() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  void _navigateToCheckInTicket(String reservationId) {
    final router = GoRouter.of(context)
      ..go(AppRoutes.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(router.push(AppRoutes.bookingDetailPath(reservationId, focusQr: true)));
    });
  }

  void _navigateToRebook(String tenantId) {
    final router = GoRouter.of(context)
      ..go(AppRoutes.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(router.push(AppRoutes.bookingCreatePath(tenantId)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final streamAsync = ref.watch(paymentSessionStreamProvider(widget.reservationId));
    final actionState = ref.watch(paymentActionProvider(widget.reservationId));
    final controller = ref.read(paymentActionProvider(widget.reservationId).notifier);

    ref.listen<PaymentActionState>(
      paymentActionProvider(widget.reservationId),
      (previous, next) {
        final msg = next.feedbackMessage;
        if (msg != null && msg != previous?.feedbackMessage) {
          _showSnack(msg);
          controller.clearFeedback();
        }
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          _showSnack(err, isError: true);
        }
      },
    );

    final session = pickLatestPaymentSession(
      overrideSession: actionState.overrideSession,
      streamSession: streamAsync.valueOrNull,
      fallbackSession: _fallbackSession,
    );

    _scheduleTimerSync(session);

    if (session == null) {
      if (streamAsync.isLoading) {
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Pembayaran')),
          body: const AppListCardSkeleton(),
        );
      }
      if (streamAsync.hasError) {
        final err = streamAsync.error;
        final message = err is PaymentFailure
            ? err.message
            : 'Periksa koneksi internetmu lalu coba muat ulang tagihan.';
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Pembayaran')),
          body: AppErrorView(
            title: 'Gagal Memuat Tagihan',
            message: message,
            onRetry: () => ref.invalidate(paymentSessionStreamProvider(widget.reservationId)),
          ),
        );
      }
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Pembayaran')),
        body: AppErrorView(
          title: 'Tagihan Tidak Ditemukan',
          message: 'Data pembayaran tidak tersedia atau bukan milik akunmu.',
          retryLabel: 'Kembali ke Beranda',
          onRetry: () => context.go(AppRoutes.home),
        ),
      );
    }

    if (session.isVerified) {
      if (!_didDismissModalForVerified && (_isExitDialogOpen || _isSourceSheetOpen)) {
        _didDismissModalForVerified = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final nav = Navigator.of(context);
          if (nav.canPop()) {
            nav.pop();
          }
        });
      }
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.go(AppRoutes.home);
        },
        child: PaymentSuccessView(
          session: session,
          onViewCheckInTicket: () => _navigateToCheckInTicket(session.reservationId),
          onBackHome: () => context.go(AppRoutes.home),
        ),
      );
    }

    final isExpired = session.isExpiredAt(_nowUtc);
    final canUpload = session.canUploadProofAt(_nowUtc);
    final needsExitConfirm =
        !isExpired && !session.isAwaitingVerification && !session.isRefunded;

    return PopScope(
      canPop: !actionState.isUploading && !needsExitConfirm,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (actionState.isUploading) return;
        if (needsExitConfirm) {
          unawaited(_confirmExit());
        } else {
          _leaveScreen();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Kembali',
            onPressed: actionState.isUploading
                ? null
                : () {
                    if (needsExitConfirm) {
                      unawaited(_confirmExit());
                    } else {
                      _leaveScreen();
                    }
                  },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Flexible(
                child: Text(
                  'Pembayaran',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppTheme.microRadius),
                ),
                child: Text(
                  session.ticketNumber,
                  style: AppTypography.microBadge.copyWith(
                    fontFamily: AppTypography.monoFamily,
                    fontWeight: FontWeight.w700,
                    color: AppColors.background,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Cek Status',
              onPressed: actionState.isCheckingStatus
                  ? null
                  : () => unawaited(controller.checkStatus()),
              icon: actionState.isCheckingStatus
                  ? const AppLoadingIndicator.button()
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        bottomNavigationBar: _PaymentBottomBar(
          session: session,
          actionState: actionState,
          canUpload: canUpload,
          isExpired: isExpired,
          onSelectProof: () => unawaited(_openSourcePicker()),
          onSubmitProof: () => unawaited(controller.submitProof(session)),
          onCheckStatus: () => unawaited(controller.checkStatus()),
          onRebook: () => _navigateToRebook(session.tenantId),
          onBackHome: () => context.go(AppRoutes.home),
        ),
        body: SafeArea(
          child: RefreshIndicator(
            color: AppColors.primary,
            backgroundColor: AppColors.surfaceElevated,
            onRefresh: controller.checkStatus,
            child: ListView(
              key: const Key('payment_scroll_list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                PaymentStatusHeader(
                  session: session,
                  nowUtc: _nowUtc,
                ),
                const SizedBox(height: 16),
                _BillBreakdownCard(
                  session: session,
                  onCopyExactAmount: () => unawaited(
                    _copyText(
                      session.amount.round().toString(),
                      'Nominal tepat ${formatRupiah(session.amount)} disalin.',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (session.paymentMethod == PaymentMethodType.qris ||
                    (session.qrisDynamicPayload?.isNotEmpty ?? false)) ...[
                  PaymentQrisCard(
                    session: session,
                    qrBoundaryKey: _qrBoundaryKey,
                    isSavingQr: _isCapturingQr || actionState.isSavingQr,
                    onCopyPayload: () {
                      final payload = session.qrisDynamicPayload?.trim() ?? '';
                      if (payload.isEmpty) return;
                      unawaited(_copyText(payload, 'String QRIS berhasil disalin.'));
                    },
                    onSaveQrImage: () => unawaited(_captureAndSaveQr(session.ticketNumber)),
                  ),
                  const SizedBox(height: 16),
                ],
                _ManualTransferCard(
                  bankInfo: session.bankAccountInfo,
                  onCopyAccountNumber: (number) => unawaited(
                    _copyText(number, 'Nomor rekening disalin.'),
                  ),
                ),
                const SizedBox(height: 16),
                const _PaymentInstructionsCard(),
                const SizedBox(height: 16),
                _ProofUploadSection(
                  session: session,
                  actionState: actionState,
                  canUpload: canUpload,
                  isExpired: isExpired,
                  onTapUpload: () => unawaited(_openSourcePicker()),
                  onClearPicked: controller.clearPickedProof,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BillBreakdownCard extends StatelessWidget {
  const _BillBreakdownCard({
    required this.session,
    required this.onCopyExactAmount,
  });

  final PaymentSession session;
  final VoidCallback onCopyExactAmount;

  @override
  Widget build(BuildContext context) {
    String dateLabel;
    try {
      dateLabel = formatIndonesianDateLong(session.queueDate);
    } on FormatException {
      dateLabel = session.queueDate;
    }

    final addonsSum = session.additionalServices.fold<double>(
      0,
      (sum, item) => sum + item.price,
    );
    final primaryPrice = (session.baseAmount - addonsSum).clamp(0, double.infinity);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Rincian Tagihan', style: AppTypography.cardTitle),
          const SizedBox(height: 10),
          Text(
            session.tenantName,
            style: AppTypography.body.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${session.barberName} (Kursi #${session.chairNumber}) • $dateLabel • ${formatTimeWib(session.estimatedStartTime)} • ~${session.estimatedDuration} mnt',
            style: AppTypography.helper.copyWith(
              color: AppColors.textSecondary,
              fontFeatures: AppTypography.tabular,
            ),
          ),
          const Divider(color: AppColors.border, height: 22),
          _AmountRow(
            label: session.serviceName,
            value: formatRupiah(primaryPrice),
            tabular: true,
          ),
          for (final addon in session.additionalServices) ...[
            const SizedBox(height: 6),
            _AmountRow(
              label: '+ ${addon.name}',
              value: formatRupiah(addon.price),
              tabular: true,
            ),
          ],
          const SizedBox(height: 10),
          _AmountRow(
            label: 'Subtotal Layanan',
            value: formatRupiah(session.baseAmount),
            tabular: true,
          ),
          const SizedBox(height: 6),
          _AmountRow(
            label: 'Kode Unik Verifikasi',
            value: '+Rp ${session.uniqueCode}',
            valueColor: AppColors.success,
            tabular: true,
          ),
          const Divider(color: AppColors.border, height: 22),
          const Text('Total Nominal Tepat', style: AppTypography.helper),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                formatRupiah(session.amount),
                style: AppTypography.monoDisplay.copyWith(
                  color: AppColors.primaryLight,
                ),
              ),
              OutlinedButton.icon(
                onPressed: onCopyExactAmount,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Salin Nominal'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Transfer tepat sampai 3 digit terakhir agar pembayaran cepat dikenali.',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.tabular = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTypography.body.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              fontFamily: tabular ? AppTypography.monoFamily : null,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: valueColor ?? AppColors.textPrimary,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _ManualTransferCard extends StatelessWidget {
  const _ManualTransferCard({
    required this.bankInfo,
    required this.onCopyAccountNumber,
  });

  final BankAccountInfo? bankInfo;
  final ValueChanged<String> onCopyAccountNumber;

  @override
  Widget build(BuildContext context) {
    final info = bankInfo;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.account_balance_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text('Transfer Bank Manual (Opsional)', style: AppTypography.cardTitle),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (info == null)
            Text(
              'Rekening transfer manual barbershop ini belum diatur. Gunakan QRIS Dinamis atau konfirmasi langsung ke kasir.',
              style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
            )
          else ...[
            Text(
              info.bankName,
              style: AppTypography.helper.copyWith(
                color: AppColors.primaryLight,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Text(
                  info.accountNumber,
                  style: AppTypography.monoMetric.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => onCopyAccountNumber(info.accountNumber),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Salin'),
                ),
              ],
            ),
            if (info.accountHolder.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'a.n. ${info.accountHolder}',
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PaymentInstructionsCard extends StatelessWidget {
  const _PaymentInstructionsCard();

  static const List<String> _steps = [
    'Salin nominal tepat termasuk kode unik atau pindai kode QRIS Dinamis di atas.',
    'Selesaikan pembayaran melalui e-wallet atau mobile banking sebelum timer habis.',
    'Jika pembayaran belum terverifikasi otomatis, unggah foto atau screenshot bukti transfer.',
    'Tunggu konfirmasi kasir (layar diperbarui otomatis saat status berubah menjadi Lunas).',
  ];

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Panduan 4 Langkah Pembayaran', style: AppTypography.cardTitle),
          const SizedBox(height: 12),
          for (var i = 0; i < _steps.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: AppTypography.helper.copyWith(
                      color: AppColors.primaryLight,
                      fontWeight: FontWeight.w800,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _steps[i],
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ProofUploadSection extends StatelessWidget {
  const _ProofUploadSection({
    required this.session,
    required this.actionState,
    required this.canUpload,
    required this.isExpired,
    required this.onTapUpload,
    required this.onClearPicked,
  });

  final PaymentSession session;
  final PaymentActionState actionState;
  final bool canUpload;
  final bool isExpired;
  final VoidCallback onTapUpload;
  final VoidCallback onClearPicked;

  static String? _proofDisplayName(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    final parts = path.trim().split('/');
    final base = parts.isNotEmpty ? parts.last.trim() : '';
    return base.isEmpty ? 'bukti_pembayaran.jpg' : base;
  }

  @override
  Widget build(BuildContext context) {
    final picked = actionState.pickedProof;
    final locked = !canUpload || actionState.isUploading;
    final awaiting = session.isAwaitingVerification;
    final cardLabel = awaiting
        ? 'Bukti Pembayaran Terkirim'
        : (session.isRejected
            ? 'Unggah Ulang Bukti Pembayaran'
            : (session.isRefunded
                ? 'Pembayaran Direfund'
                : (isExpired ? 'Unggah Bukti Ditutup' : 'Unggah Bukti Pembayaran')));
    final cardHint = awaiting
        ? 'Sedang diperiksa kasir (terkunci)'
        : (session.isRefunded
            ? 'Tidak perlu mengunggah bukti pembayaran'
            : (isExpired
                ? 'Batas waktu pembayaran sudah berakhir'
                : 'Pilih dari kamera atau galeri (otomatis dikompres)'));
    final fileName = picked?.fileName ??
        (awaiting ? (_proofDisplayName(session.proofStoragePath) ?? 'bukti_pembayaran.jpg') : null);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Bukti Pembayaran', style: AppTypography.cardTitle),
          const SizedBox(height: 10),
          AppFileUploadCard(
            label: cardLabel,
            hint: cardHint,
            fileName: fileName,
            isLocked: locked,
            uploadProgress: actionState.uploadProgress,
            onTap: locked ? null : onTapUpload,
          ),
          if (picked != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              child: Stack(
                children: [
                  Image.memory(
                    picked.bytes,
                    height: 180,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 120,
                      color: AppColors.surfaceElevated,
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.textMuted,
                        size: 32,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                      ),
                      child: Text(
                        picked.sizeLabelKb,
                        style: AppTypography.microBadge.copyWith(
                          color: AppColors.textPrimary,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!actionState.isUploading) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: onTapUpload,
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('Ganti Foto'),
                  ),
                  TextButton.icon(
                    onPressed: onClearPicked,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Hapus Pilihan'),
                  ),
                ],
              ),
            ],
          ] else if (awaiting && (session.proofSignedUrl?.isNotEmpty ?? false)) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              child: AppNetworkImage(
                url: session.proofSignedUrl,
                height: 180,
                width: double.infinity,
              ),
            ),
          ],
          if (actionState.errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      actionState.errorMessage!,
                      style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentBottomBar extends StatelessWidget {
  const _PaymentBottomBar({
    required this.session,
    required this.actionState,
    required this.canUpload,
    required this.isExpired,
    required this.onSelectProof,
    required this.onSubmitProof,
    required this.onCheckStatus,
    required this.onRebook,
    required this.onBackHome,
  });

  final PaymentSession session;
  final PaymentActionState actionState;
  final bool canUpload;
  final bool isExpired;
  final VoidCallback onSelectProof;
  final VoidCallback onSubmitProof;
  final VoidCallback onCheckStatus;
  final VoidCallback onRebook;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    Widget child;
    var primaryEnabled = true;
    if (session.isAwaitingVerification) {
      primaryEnabled = !actionState.isCheckingStatus;
      child = ElevatedButton.icon(
        onPressed: actionState.isCheckingStatus ? null : onCheckStatus,
        icon: actionState.isCheckingStatus
            ? const AppLoadingIndicator.button()
            : const Icon(Icons.sync_rounded, size: 20),
        label: Text(actionState.isCheckingStatus ? 'Memeriksa...' : 'Cek Status Sekarang'),
      );
    } else if (session.isRefunded) {
      child = ElevatedButton(
        onPressed: onBackHome,
        child: const Text('Kembali ke Beranda'),
      );
    } else if (isExpired) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TactileScale(
            enableHaptics: true,
            child: ElevatedButton(
              onPressed: onRebook,
              child: const Text('Pesan Ulang'),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: onBackHome,
            child: const Text('Kembali ke Beranda'),
          ),
        ],
      );
    } else if (actionState.pickedProof != null && canUpload) {
      primaryEnabled = !actionState.isUploading;
      child = ElevatedButton.icon(
        onPressed: actionState.isUploading ? null : onSubmitProof,
        icon: actionState.isUploading
            ? const AppLoadingIndicator.button()
            : const Icon(Icons.cloud_upload_rounded, size: 20),
        label: Text(
          actionState.isUploading ? 'Mengirim Bukti...' : 'Kirim Bukti Pembayaran',
        ),
      );
    } else {
      primaryEnabled = canUpload && !actionState.isPicking;
      child = ElevatedButton.icon(
        onPressed: (!canUpload || actionState.isPicking) ? null : onSelectProof,
        icon: const Icon(Icons.upload_file_rounded, size: 20),
        label: Text(
          actionState.isPicking
              ? 'Membuka Foto...'
              : (session.isRejected ? 'Pilih Foto Bukti Baru' : 'Pilih Bukti Pembayaran'),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appSurface,
        border: Border(top: BorderSide(color: context.appBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: SizedBox(
            width: double.infinity,
            child: isExpired
                ? child
                : TactileScale(
                    enabled: primaryEnabled,
                    enableHaptics: true,
                    child: child,
                  ),
          ),
        ),
      ),
    );
  }
}
