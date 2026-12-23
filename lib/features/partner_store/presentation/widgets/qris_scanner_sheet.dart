import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

Future<String?> showQrisScannerSheet(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _QrisScannerSheetBody(),
    );

class _QrisScannerSheetBody extends StatefulWidget {
  const _QrisScannerSheetBody();

  @override
  State<_QrisScannerSheetBody> createState() => _QrisScannerSheetBodyState();
}

class _QrisScannerSheetBodyState extends State<_QrisScannerSheetBody> with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_handled) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      try {
        unawaited(_controller.stop().catchError((_) {}));
      } on Object {
        // Best-effort camera pause on devices without active preview.
      }
    } else if (state == AppLifecycleState.resumed) {
      try {
        unawaited(_controller.start().catchError((_) {}));
      } on Object {
        // Best-effort camera resume.
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  void _setStatus(String message) {
    if (!mounted || _statusNote == message) return;
    setState(() => _statusNote = message);
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? '';
      if (raw.isEmpty) continue;
      final validation = validateStaticQris(raw);
      if (!validation.isValid) {
        _setStatus(validation.reason ?? 'QR yang terbaca bukan QRIS statis EMVCo yang valid.');
        continue;
      }
      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = math.min<double>(280, MediaQuery.sizeOf(context).height * 0.42);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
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
                const Expanded(
                  child: Text('Scan Stiker QRIS Statis', style: AppTypography.sectionTitle),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const Text(
              'Arahkan kamera ke stiker QRIS statis milik toko untuk mengisi payload otomatis.',
              style: AppTypography.helper,
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
              child: SizedBox(
                height: maxHeight,
                child: MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error, child) => ColoredBox(
                    color: context.appSurfaceElevated,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_off_outlined,
                              color: AppColors.textMuted,
                              size: 36,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Kamera tidak tersedia atau izin ditolak (${error.errorCode.name}). Tempel payload QRIS secara manual.',
                              textAlign: TextAlign.center,
                              style: AppTypography.helper,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_statusNote != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusNote!,
                textAlign: TextAlign.center,
                style: AppTypography.helper.copyWith(color: AppColors.warning),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
