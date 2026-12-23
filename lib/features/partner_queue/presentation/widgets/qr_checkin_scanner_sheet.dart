import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

typedef QrScannerWidgetBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onDetect,
);

Future<PhysicalCheckInResult?> showQrCheckInScannerSheet(
  BuildContext context, {
  QrScannerWidgetBuilder? scannerBuilder,
}) =>
    showModalBottomSheet<PhysicalCheckInResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => QrCheckInScannerSheet(scannerBuilder: scannerBuilder),
    );

class QrCheckInScannerSheet extends ConsumerStatefulWidget {
  const QrCheckInScannerSheet({
    super.key,
    this.scannerBuilder,
  });

  final QrScannerWidgetBuilder? scannerBuilder;

  @override
  ConsumerState<QrCheckInScannerSheet> createState() => _QrCheckInScannerSheetState();
}

class _QrCheckInScannerSheetState extends ConsumerState<QrCheckInScannerSheet> {
  final TextEditingController _manualController = TextEditingController();
  MobileScannerController? _cameraController;
  Timer? _cooldownTimer;
  bool _isSubmitting = false;
  bool _inCooldown = false;
  String? _errorMessage;
  PhysicalCheckInResult? _lastResult;

  @override
  void initState() {
    super.initState();
    if (widget.scannerBuilder == null) {
      _cameraController = MobileScannerController();
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _manualController.dispose();
    final cam = _cameraController;
    _cameraController = null;
    if (cam != null) {
      unawaited(cam.dispose());
    }
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _inCooldown = true;
    _cooldownTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        _inCooldown = false;
      }
    });
  }

  Future<void> _submitToken(String raw, {bool fromCamera = false}) async {
    if (_isSubmitting) return;
    if (fromCamera && (_inCooldown || _lastResult != null)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final outcome = await ref.read(partnerQueueActionProvider.notifier).recordCheckIn(raw);
    if (!mounted) return;

    if (outcome.result != null) {
      setState(() {
        _isSubmitting = false;
        _lastResult = outcome.result;
        _errorMessage = null;
        _manualController.clear();
      });
      return;
    }

    _startCooldown();
    setState(() {
      _isSubmitting = false;
      _errorMessage = outcome.errorMessage ?? 'Check-in gagal. Coba ulangi pemindaian.';
    });
  }

  void _resetForNextScan() {
    _cooldownTimer?.cancel();
    _inCooldown = false;
    setState(() {
      _lastResult = null;
      _errorMessage = null;
      _manualController.clear();
    });
  }

  Widget _buildScannerArea() {
    final customBuilder = widget.scannerBuilder;
    if (customBuilder != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
        child: SizedBox(
          height: 220,
          width: double.infinity,
          child: customBuilder(
            context,
            (raw) => unawaited(_submitToken(raw, fromCamera: true)),
          ),
        ),
      );
    }

    final controller = _cameraController;
    if (controller == null) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
      child: SizedBox(
        height: 240,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: controller,
              onDetect: (capture) {
                for (final barcode in capture.barcodes) {
                  final value = barcode.rawValue;
                  if (value != null && value.trim().isNotEmpty) {
                    unawaited(_submitToken(value, fromCamera: true));
                    break;
                  }
                }
              },
              errorBuilder: (_, error, __) => ColoredBox(
                color: context.appSurfaceElevated,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.videocam_off_outlined,
                        color: AppColors.dangerText,
                        size: 36,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        error.errorCode == MobileScannerErrorCode.permissionDenied
                            ? 'Izin kamera belum diaktifkan. Aktifkan di Pengaturan atau ketik token manual di bawah.'
                            : 'Kamera tidak tersedia. Gunakan input token manual di bawah.',
                        textAlign: TextAlign.center,
                        style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Row(
                children: [
                  _CameraOverlayButton(
                    icon: Icons.flashlight_on_rounded,
                    tooltip: 'Nyalakan/Matikan Lampu',
                    onPressed: () => unawaited(controller.toggleTorch()),
                  ),
                  const SizedBox(width: 8),
                  _CameraOverlayButton(
                    icon: Icons.cameraswitch_rounded,
                    tooltip: 'Ganti Kamera',
                    onPressed: () => unawaited(controller.switchCamera()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final result = _lastResult;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.appBorder,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Scan QR Check-In H-10', style: AppTypography.sectionTitle),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: () => Navigator.of(context).pop(result),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Arahkan kamera ke tiket QR Check-In di HP pelanggan (bukan QRIS pembayaran).',
              style: AppTypography.helper,
            ),
            const SizedBox(height: 12),
            if (result != null) ...[
              Container(
                key: const Key('qr_checkin_success_banner'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  border: Border.all(color: AppColors.success.withValues(alpha: 0.55)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified_rounded, color: AppColors.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            result.alreadyCheckedIn
                                ? 'Sudah Pernah Check-In'
                                : 'Check-In Berhasil!',
                            style: AppTypography.cardTitle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${result.ticketNumber} · ${result.customerName}',
                      style: AppTypography.sectionTitle.copyWith(
                        color: AppColors.primaryLight,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${result.chairLabel} · ${result.serviceName ?? "Layanan"}',
                      style: AppTypography.body,
                    ),
                    if (result.arrivedAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Tercatat hadir: ${formatTimeWib(result.arrivedAt!)}',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textPrimary,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('qr_scan_next_btn'),
                      onPressed: _resetForNextScan,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text('Scan Berikutnya'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('qr_done_btn'),
                      onPressed: () => Navigator.of(context).pop(result),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text('Selesai'),
                    ),
                  ),
                ],
              ),
            ] else ...[
              _buildScannerArea(),
              if (_isSubmitting) ...[
                const SizedBox(height: 12),
                const Center(child: AppLoadingIndicator()),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('qr_checkin_error_banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSolid,
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.textPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: AppTypography.helper.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'Atau masukkan token QR manual',
                style: AppTypography.helper,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('qr_manual_token_field'),
                      controller: _manualController,
                      enabled: !_isSubmitting,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (value) => unawaited(_submitToken(value)),
                      decoration: const InputDecoration(
                        hintText: 'Tempel atau ketik kode tiket QR',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    key: const Key('qr_manual_submit_btn'),
                    onPressed: _isSubmitting
                        ? null
                        : () => unawaited(_submitToken(_manualController.text)),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(88, 48),
                    ),
                    child: const Text('Cek'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CameraOverlayButton extends StatelessWidget {
  const _CameraOverlayButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: context.appBackground.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(icon, color: AppColors.textPrimary),
        ),
      );
}
