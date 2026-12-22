import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

/// Pure-vector brand mark matching `assets/brand/logo_{customer,partner}.svg`.
class BrandLogoMark extends StatelessWidget {
  const BrandLogoMark({
    required this.isPartner,
    super.key,
    this.size = 64,
    this.showFrame = true,
  });

  const BrandLogoMark.customer({
    super.key,
    this.size = 64,
    this.showFrame = true,
  }) : isPartner = false;

  const BrandLogoMark.partner({
    super.key,
    this.size = 64,
    this.showFrame = true,
  }) : isPartner = true;

  final bool isPartner;
  final double size;
  final bool showFrame;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: isPartner ? 'Logo SmartBarber Partner' : 'Logo Geges SmartBarber',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _BrandLogoPainter(
            isPartner: isPartner,
            showFrame: showFrame,
          ),
        ),
      ),
    );
  }
}

class _BrandLogoPainter extends CustomPainter {
  const _BrandLogoPainter({
    required this.isPartner,
    required this.showFrame,
  });

  final bool isPartner;
  final bool showFrame;

  static const double _vb = 512;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final scale = side / _vb;
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(scale, scale);

    if (isPartner) {
      _paintPartner(canvas);
    } else {
      _paintCustomer(canvas);
    }

    canvas.restore();
  }

  void _paintCustomer(Canvas canvas) {
    if (showFrame) {
      final bgRect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, _vb, _vb),
        const Radius.circular(112),
      );
      canvas
        ..drawRRect(bgRect, Paint()..color = AppColors.background)
        ..drawRRect(
          bgRect.deflate(6),
          Paint()
            ..color = AppColors.border
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10,
        );
    }
    _drawMonogram(canvas, ivory: AppColors.textPrimary);
  }

  void _paintPartner(Canvas canvas) {
    final outer = _octagon(inset: 68, cut: 86);
    if (showFrame) {
      final bgRect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, _vb, _vb),
        const Radius.circular(112),
      );
      canvas.drawRRect(bgRect, Paint()..color = AppColors.partnerBackground);
    }

    canvas
      ..drawPath(outer, Paint()..color = AppColors.partnerSurface)
      ..drawPath(
        outer,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeJoin = StrokeJoin.miter,
      );

    if (showFrame) {
      canvas.drawPath(
        _octagon(inset: 94, cut: 72),
        Paint()
          ..color = AppColors.partnerBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
    }

    canvas
      ..save()
      ..translate(256, 256)
      ..scale(0.66)
      ..translate(-256, -256);
    _drawMonogram(canvas, ivory: const Color(0xFFEEF2F5));
    canvas
      ..restore()
      ..drawCircle(
        const Offset(401, 111),
        20,
        Paint()..color = AppColors.partnerBackground,
      )
      ..drawCircle(
        const Offset(401, 111),
        14,
        Paint()..color = AppColors.success,
      );
  }

  Path _octagon({required double inset, required double cut}) {
    final min = inset;
    final max = _vb - inset;
    return Path()
      ..moveTo(min + cut, min)
      ..lineTo(max - cut, min)
      ..lineTo(max, min + cut)
      ..lineTo(max, max - cut)
      ..lineTo(max - cut, max)
      ..lineTo(min + cut, max)
      ..lineTo(min, max - cut)
      ..lineTo(min, min + cut)
      ..close();
  }

  void _drawMonogram(Canvas canvas, {required Color ivory}) {
    // Seamless single closed contour matching assets/brand/logo_*.svg.
    const center = Offset(256, 256);
    final outerRect = Rect.fromCircle(center: center, radius: 146);
    final innerRect = Rect.fromCircle(center: center, radius: 86);

    final startOuterAngle = math.atan2(158.31 - 256, 364.50 - 256);
    final endOuterAngle = math.atan2(324.40 - 256, 384.99 - 256);
    final outerSweep = endOuterAngle - startOuterAngle - (2 * math.pi);

    final startInnerAngle = math.atan2(324.40 - 256, 308.13 - 256);
    final endInnerAngle = math.atan2(198.45 - 256, 319.91 - 256);
    final innerSweep = (2 * math.pi) - (startInnerAngle - endInnerAngle);

    final gPath = Path()
      ..moveTo(364.50, 158.31)
      ..arcTo(outerRect, startOuterAngle, outerSweep, false)
      ..lineTo(411.99, 274)
      ..lineTo(242, 274)
      ..lineTo(216, 324.40)
      ..lineTo(308.13, 324.40)
      ..arcTo(innerRect, startInnerAngle, innerSweep, false)
      ..close();

    final upperBlade = Path()
      ..moveTo(248, 238)
      ..lineTo(446, 218)
      ..lineTo(424, 256)
      ..lineTo(232, 256)
      ..close();

    final lowerEdge = Path()
      ..moveTo(232, 256)
      ..lineTo(424, 256)
      ..lineTo(412, 274)
      ..lineTo(242, 274)
      ..close();

    final leftTang = Path()
      ..moveTo(64, 274)
      ..lineTo(114, 252)
      ..lineTo(118, 274)
      ..close();

    canvas
      ..drawPath(gPath, Paint()..color = ivory)
      ..drawPath(upperBlade, Paint()..color = AppColors.primary)
      ..drawPath(lowerEdge, Paint()..color = AppColors.primaryLight)
      ..drawPath(leftTang, Paint()..color = AppColors.primary);
  }

  @override
  bool shouldRepaint(covariant _BrandLogoPainter oldDelegate) =>
      oldDelegate.isPartner != isPartner || oldDelegate.showFrame != showFrame;
}
