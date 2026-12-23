import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

enum OnboardingArtVariant {
  precisionQueue,
  partnerNetwork,
  smartDispatch,
}

/// Pure-vector onboarding artwork matching `assets/brand/onboarding_*.svg`.
class OnboardingIllustration extends StatelessWidget {
  const OnboardingIllustration({
    required this.variant,
    super.key,
  });

  final OnboardingArtVariant variant;

  String get _semanticLabel => switch (variant) {
        OnboardingArtVariant.precisionQueue =>
          'Ilustrasi dial estimasi waktu Fuzzy Sugeno dan gunting cukur presisi',
        OnboardingArtVariant.partnerNetwork =>
          'Ilustrasi jaringan tiga mitra barbershop di Tegal dengan tiang cukur kuningan',
        OnboardingArtVariant.smartDispatch =>
          'Ilustrasi tiket antrean QR berperforasi dan penyeimbang beban tiga kursi Smart Dispatch',
      };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: _semanticLabel,
      child: CustomPaint(
        painter: _OnboardingArtPainter(variant: variant),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _OnboardingArtPainter extends CustomPainter {
  const _OnboardingArtPainter({required this.variant});

  final OnboardingArtVariant variant;

  static const double _vbW = 320;
  static const double _vbH = 240;

  static const Color _dialFill = Color(0xFF1B1815);
  static const Color _facadeFill = Color(0xFF1E1B18);
  static const Color _trackDark = Color(0xFF2A2622);
  static const Color _ringDashed = Color(0xFF282420);
  static const Color _glassGlint = Color(0xFF2D2926);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = math.min(size.width / _vbW, size.height / _vbH);
    final dx = (size.width - (_vbW * scale)) / 2;
    final dy = (size.height - (_vbH * scale)) / 2;

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = AppColors.surface)
      ..translate(dx, dy)
      ..scale(scale, scale);

    switch (variant) {
      case OnboardingArtVariant.precisionQueue:
        _paintPrecisionQueue(canvas);
      case OnboardingArtVariant.partnerNetwork:
        _paintPartnerNetwork(canvas);
      case OnboardingArtVariant.smartDispatch:
        _paintSmartDispatch(canvas);
    }

    canvas.restore();
  }

  void _paintRegistrationTicks(Canvas canvas, {required double bottomY}) {
    final basePaint = Paint()
      ..color = _trackDark
      ..strokeWidth = 1;
    final cornerPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final topLeft = Path()
      ..moveTo(24, 38)
      ..lineTo(24, 24)
      ..lineTo(38, 24);
    final topRight = Path()
      ..moveTo(282, 24)
      ..lineTo(296, 24)
      ..lineTo(296, 38);

    canvas
      ..drawLine(Offset(24, bottomY), Offset(296, bottomY), basePaint)
      ..drawPath(topLeft, cornerPaint)
      ..drawPath(topRight, cornerPaint);
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    double dash = 4,
    double gap = 4,
  }) {
    final delta = end - start;
    final length = delta.distance;
    if (length <= 0) return;
    final dir = delta / length;
    var cursor = 0.0;
    while (cursor < length) {
      final segEnd = math.min(cursor + dash, length);
      canvas.drawLine(start + dir * cursor, start + dir * segEnd, paint);
      cursor += dash + gap;
    }
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint, {
    double dash = 3,
    double gap = 4,
  }) {
    final circumference = 2 * math.pi * radius;
    final step = dash + gap;
    final count = (circumference / step).floor();
    final sweep = (dash / circumference) * 2 * math.pi;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < count; i++) {
      final start = (i / count) * 2 * math.pi;
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  void _paintPrecisionQueue(Canvas canvas) {
    final gridPaint = Paint()
      ..color = AppColors.surfaceElevated
      ..strokeWidth = 1;
    canvas
      ..drawLine(const Offset(24, 118), const Offset(296, 118), gridPaint)
      ..drawLine(const Offset(118, 20), const Offset(118, 220), gridPaint);
    _paintRegistrationTicks(canvas, bottomY: 210);

    const dialCenter = Offset(118, 118);
    canvas
      ..drawCircle(dialCenter, 80, Paint()..color = _dialFill)
      ..drawCircle(
        dialCenter,
        80,
        Paint()
          ..color = AppColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..drawCircle(
        dialCenter,
        59,
        Paint()
          ..color = _trackDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      );

    _drawDashedCircle(
      canvas,
      dialCenter,
      44,
      Paint()
        ..color = _ringDashed
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    final majorTick = Paint()
      ..color = AppColors.textMuted
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final minorTick = Paint()
      ..color = AppColors.controlBorder
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 12; i++) {
      final angle = -math.pi / 2 + (i * math.pi / 6);
      final isMajor = i % 3 == 0;
      final inner = isMajor ? 69.0 : 70.0;
      const outer = 76.0;
      final p1 = Offset(
        dialCenter.dx + outer * math.cos(angle),
        dialCenter.dy + outer * math.sin(angle),
      );
      final p2 = Offset(
        dialCenter.dx + inner * math.cos(angle),
        dialCenter.dy + inner * math.sin(angle),
      );
      canvas.drawLine(p1, p2, isMajor ? majorTick : minorTick);
    }

    final arcRect = Rect.fromCircle(center: dialCenter, radius: 59);
    const arcSweep = 150 * math.pi / 180;
    const endAngle = -math.pi / 2 + arcSweep;
    final arcEnd = Offset(
      dialCenter.dx + 59 * math.cos(endAngle),
      dialCenter.dy + 59 * math.sin(endAngle),
    );

    canvas
      ..drawArc(
        arcRect,
        -math.pi / 2,
        arcSweep,
        false,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        dialCenter,
        Offset(
          dialCenter.dx + 47 * math.cos(endAngle),
          dialCenter.dy + 47 * math.sin(endAngle),
        ),
        Paint()
          ..color = AppColors.primaryLight
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        dialCenter,
        const Offset(118, 74),
        Paint()
          ..color = AppColors.textPrimary
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(arcEnd, 5, Paint()..color = AppColors.primaryLight)
      ..drawCircle(
        arcEnd,
        5,
        Paint()
          ..color = AppColors.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      )
      ..drawCircle(dialCenter, 6, Paint()..color = AppColors.surface)
      ..drawCircle(
        dialCenter,
        6,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );

    final chipRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(218, 42, 62, 24),
      const Radius.circular(5),
    );
    canvas
      ..drawRRect(chipRect, Paint()..color = AppColors.surfaceElevated)
      ..drawRRect(
        chipRect,
        Paint()
          ..color = AppColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      )
      ..drawCircle(const Offset(229.5, 54), 3.5, Paint()..color = AppColors.success)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(239, 50, 30, 3),
          const Radius.circular(1.5),
        ),
        Paint()..color = AppColors.textPrimary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(239, 56, 19, 2.5),
          const Radius.circular(1.25),
        ),
        Paint()..color = AppColors.primary,
      );

    final backBlade = Path()
      ..moveTo(238, 140)
      ..lineTo(276, 86)
      ..lineTo(250, 144)
      ..close();
    final frontBlade = Path()
      ..moveTo(246, 140)
      ..lineTo(208, 86)
      ..lineTo(234, 144)
      ..close();

    canvas
      ..drawLine(
        const Offset(242, 142),
        const Offset(268, 182),
        Paint()
          ..color = AppColors.primary
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        const Offset(242, 142),
        const Offset(216, 182),
        Paint()
          ..color = AppColors.textPrimary
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      )
      ..drawPath(backBlade, Paint()..color = AppColors.primary)
      ..drawPath(frontBlade, Paint()..color = AppColors.textPrimary)
      ..drawLine(
        const Offset(242, 138),
        const Offset(210, 89),
        Paint()
          ..color = AppColors.primaryLight
          ..strokeWidth = 1.2,
      )
      ..drawCircle(const Offset(274, 191), 11, Paint()..color = AppColors.surface)
      ..drawCircle(
        const Offset(274, 191),
        11,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2,
      )
      ..drawCircle(const Offset(210, 191), 11, Paint()..color = AppColors.surface)
      ..drawCircle(
        const Offset(210, 191),
        11,
        Paint()
          ..color = AppColors.textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2,
      )
      ..drawCircle(const Offset(242, 142), 5, Paint()..color = AppColors.surface)
      ..drawCircle(
        const Offset(242, 142),
        5,
        Paint()
          ..color = AppColors.primaryLight
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      )
      ..drawCircle(const Offset(242, 142), 1.8, Paint()..color = AppColors.primaryLight);
  }

  void _paintPartnerNetwork(Canvas canvas) {
    final horizonPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1.5;
    final cornerPaint = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final topLeft = Path()
      ..moveTo(24, 38)
      ..lineTo(24, 24)
      ..lineTo(38, 24);
    final topRight = Path()
      ..moveTo(282, 24)
      ..lineTo(296, 24)
      ..lineTo(296, 38);

    canvas
      ..drawLine(const Offset(24, 196), const Offset(296, 196), horizonPaint)
      ..drawPath(topLeft, cornerPaint)
      ..drawPath(topRight, cornerPaint);

    final brassRoute = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 1.5;
    final mutedRoute = Paint()
      ..color = AppColors.controlBorder
      ..strokeWidth = 1.2;

    _drawDashedLine(canvas, const Offset(82, 146), const Offset(114, 134), brassRoute);
    _drawDashedLine(canvas, const Offset(206, 108), const Offset(240, 86), brassRoute);
    _drawDashedLine(canvas, const Offset(60, 172), const Offset(60, 210), mutedRoute, dash: 3);
    _drawDashedLine(canvas, const Offset(60, 210), const Offset(260, 210), mutedRoute, dash: 3);
    _drawDashedLine(canvas, const Offset(260, 210), const Offset(260, 98), mutedRoute, dash: 3);

    final diamond = Path()
      ..moveTo(160, 205)
      ..lineTo(165, 210)
      ..lineTo(160, 215)
      ..lineTo(155, 210)
      ..close();
    canvas.drawPath(diamond, Paint()..color = AppColors.primary);

    // Center main architectural barbershop facade
    const facade = Rect.fromLTWH(114, 88, 92, 108);
    final cornice = RRect.fromRectAndRadius(
      const Rect.fromLTWH(108, 68, 104, 20),
      const Radius.circular(2),
    );
    canvas
      ..drawRect(facade, Paint()..color = _facadeFill)
      ..drawRect(
        facade,
        Paint()
          ..color = AppColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..drawRRect(cornice, Paint()..color = AppColors.surfaceElevated)
      ..drawRRect(
        cornice,
        Paint()
          ..color = AppColors.controlBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..drawLine(
        const Offset(108, 73),
        const Offset(212, 73),
        Paint()
          ..color = AppColors.primary
          ..strokeWidth = 2.5,
      );

    const awningXs = <double>[114, 127, 140, 153, 167, 180, 193, 206];
    for (var i = 0; i < awningXs.length - 1; i++) {
      final isBrass = i.isEven;
      canvas.drawRect(
        Rect.fromLTRB(awningXs[i], 88, awningXs[i + 1], 104),
        Paint()..color = isBrass ? AppColors.primary : AppColors.surfaceElevated,
      );
    }
    canvas.drawLine(
      const Offset(114, 104),
      const Offset(206, 104),
      Paint()
        ..color = AppColors.primaryLight
        ..strokeWidth = 1.2,
    );

    final leftGlass = RRect.fromRectAndRadius(
      const Rect.fromLTWH(123, 116, 27, 44),
      const Radius.circular(2),
    );
    final rightGlass = RRect.fromRectAndRadius(
      const Rect.fromLTWH(170, 116, 27, 44),
      const Radius.circular(2),
    );
    const door = Rect.fromLTWH(154, 128, 12, 68);
    const leftPanel = Rect.fromLTWH(123, 168, 27, 22);
    const rightPanel = Rect.fromLTWH(170, 168, 27, 22);
    final panelStroke = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final glassStroke = Paint()
      ..color = AppColors.controlBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final glintPaint = Paint()
      ..color = _glassGlint
      ..strokeWidth = 1.5;

    canvas
      ..drawRRect(leftGlass, Paint()..color = AppColors.surface)
      ..drawRRect(leftGlass, glassStroke)
      ..drawLine(const Offset(127, 122), const Offset(143, 138), glintPaint)
      ..drawRRect(rightGlass, Paint()..color = AppColors.surface)
      ..drawRRect(rightGlass, glassStroke)
      ..drawLine(const Offset(174, 122), const Offset(190, 138), glintPaint)
      ..drawRect(door, Paint()..color = AppColors.surface)
      ..drawRect(
        door,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      )
      ..drawCircle(const Offset(162.5, 162), 1.4, Paint()..color = AppColors.primaryLight)
      ..drawRect(leftPanel, Paint()..color = AppColors.surface)
      ..drawRect(leftPanel, panelStroke)
      ..drawRect(rightPanel, Paint()..color = AppColors.surface)
      ..drawRect(rightPanel, panelStroke);

    // Mounted brass barber pole on right facade flank
    final bracketPaint = Paint()
      ..color = AppColors.controlBorder
      ..strokeWidth = 2;
    const poleBody = Rect.fromLTWH(213.5, 133, 9, 44);
    final stripe1 = Path()
      ..moveTo(213.5, 141)
      ..lineTo(222.5, 134)
      ..lineTo(222.5, 140)
      ..lineTo(213.5, 147)
      ..close();
    final stripe2 = Path()
      ..moveTo(213.5, 154)
      ..lineTo(222.5, 147)
      ..lineTo(222.5, 153)
      ..lineTo(213.5, 160)
      ..close();
    final stripe3 = Path()
      ..moveTo(213.5, 167)
      ..lineTo(222.5, 160)
      ..lineTo(222.5, 166)
      ..lineTo(213.5, 173)
      ..close();

    canvas
      ..drawLine(const Offset(206, 130.5), const Offset(212, 130.5), bracketPaint)
      ..drawLine(const Offset(206, 179.5), const Offset(212, 179.5), bracketPaint)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(212, 128, 12, 5), const Radius.circular(2)),
        Paint()..color = AppColors.primary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(212, 177, 12, 5), const Radius.circular(2)),
        Paint()..color = AppColors.primary,
      )
      ..drawRect(poleBody, Paint()..color = AppColors.surfaceElevated)
      ..drawRect(
        poleBody,
        Paint()
          ..color = AppColors.controlBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      )
      ..drawPath(stripe1, Paint()..color = AppColors.primary)
      ..drawPath(stripe2, Paint()..color = AppColors.textPrimary)
      ..drawPath(stripe3, Paint()..color = AppColors.primary)
      ..drawCircle(const Offset(212, 68), 7, Paint()..color = AppColors.surface)
      ..drawCircle(const Offset(212, 68), 4.5, Paint()..color = AppColors.success);

    _drawPartnerNode(canvas, center: const Offset(60, 150), doorLeft: true);
    _drawPartnerNode(canvas, center: const Offset(260, 76), doorLeft: false);
  }

  void _drawPartnerNode(
    Canvas canvas, {
    required Offset center,
    required bool doorLeft,
  }) {
    final cx = center.dx;
    final cy = center.dy;
    final octagon = Path()
      ..moveTo(cx - 12, cy - 22)
      ..lineTo(cx + 12, cy - 22)
      ..lineTo(cx + 22, cy - 12)
      ..lineTo(cx + 22, cy + 12)
      ..lineTo(cx + 12, cy + 22)
      ..lineTo(cx - 12, cy + 22)
      ..lineTo(cx - 22, cy + 12)
      ..lineTo(cx - 22, cy - 12)
      ..close();

    final house = Path()
      ..moveTo(cx - 11, cy + 6)
      ..lineTo(cx - 11, cy - 3)
      ..lineTo(cx, cy - 10)
      ..lineTo(cx + 11, cy - 3)
      ..lineTo(cx + 11, cy + 6)
      ..close();

    final doorRect = Rect.fromLTWH(doorLeft ? cx - 5 : cx + 1, cy - 0.5, 4, 6);
    final liveDotCenter = Offset(cx + 18, cy - 16);

    canvas
      ..drawPath(octagon, Paint()..color = AppColors.surfaceElevated)
      ..drawPath(
        octagon,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      )
      ..drawPath(house, Paint()..color = AppColors.surface)
      ..drawPath(
        house,
        Paint()
          ..color = AppColors.textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawRect(doorRect, Paint()..color = AppColors.primary)
      ..drawCircle(liveDotCenter, 5, Paint()..color = AppColors.surface)
      ..drawCircle(liveDotCenter, 3, Paint()..color = AppColors.success);
  }

  void _paintSmartDispatch(Canvas canvas) {
    _paintRegistrationTicks(canvas, bottomY: 210);

    final ticketPath = Path()
      ..moveTo(54, 34)
      ..lineTo(170, 34)
      ..arcToPoint(const Offset(182, 46), radius: const Radius.circular(12))
      ..lineTo(182, 105)
      ..arcToPoint(
        const Offset(182, 123),
        radius: const Radius.circular(9),
        clockwise: false,
      )
      ..lineTo(182, 192)
      ..arcToPoint(const Offset(170, 204), radius: const Radius.circular(12))
      ..lineTo(54, 204)
      ..arcToPoint(const Offset(42, 192), radius: const Radius.circular(12))
      ..lineTo(42, 123)
      ..arcToPoint(
        const Offset(42, 105),
        radius: const Radius.circular(9),
        clockwise: false,
      )
      ..lineTo(42, 46)
      ..arcToPoint(const Offset(54, 34), radius: const Radius.circular(12))
      ..close();

    canvas
      ..drawPath(ticketPath, Paint()..color = AppColors.surfaceElevated)
      ..drawPath(
        ticketPath,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );

    _drawDashedLine(
      canvas,
      const Offset(56, 114),
      const Offset(168, 114),
      Paint()
        ..color = AppColors.controlBorder
        ..strokeWidth = 1.4,
    );

    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(58, 50, 40, 14), const Radius.circular(3)),
        Paint()..color = AppColors.primary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(65, 55.5, 26, 3), const Radius.circular(1.5)),
        Paint()..color = AppColors.surface,
      )
      ..drawCircle(const Offset(162, 57), 4.5, Paint()..color = AppColors.success)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(58, 76, 54, 9), const Radius.circular(2.5)),
        Paint()..color = AppColors.textPrimary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(118, 76, 22, 9), const Radius.circular(2.5)),
        Paint()..color = AppColors.primaryLight,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(58, 92, 76, 4), const Radius.circular(2)),
        Paint()..color = AppColors.textMuted,
      );

    // Geometric QR check-in block
    final qrFrame = RRect.fromRectAndRadius(
      const Rect.fromLTWH(58, 132, 54, 54),
      const Radius.circular(4),
    );
    canvas
      ..drawRRect(qrFrame, Paint()..color = AppColors.surface)
      ..drawRRect(
        qrFrame,
        Paint()
          ..color = AppColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    _drawQrFinder(canvas, const Offset(64, 138));
    _drawQrFinder(canvas, const Offset(92, 138));
    _drawQrFinder(canvas, const Offset(64, 166));

    final modules = <(Rect, Color)>[
      (const Rect.fromLTWH(83, 138, 4, 4), AppColors.primary),
      (const Rect.fromLTWH(83, 146, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(64, 157, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(73, 157, 4, 4), AppColors.primary),
      (const Rect.fromLTWH(83, 157, 5, 5), AppColors.primaryLight),
      (const Rect.fromLTWH(92, 157, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(102, 157, 4, 4), AppColors.primary),
      (const Rect.fromLTWH(83, 166, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(92, 166, 6, 6), AppColors.primary),
      (const Rect.fromLTWH(102, 166, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(83, 176, 6, 4), AppColors.primary),
      (const Rect.fromLTWH(94, 176, 4, 4), AppColors.textPrimary),
      (const Rect.fromLTWH(102, 174, 4, 6), AppColors.primaryLight),
    ];
    for (final (rect, color) in modules) {
      canvas.drawRect(rect, Paint()..color = color);
    }

    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(122, 137, 42, 5), const Radius.circular(2)),
        Paint()..color = AppColors.textPrimary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(122, 148, 32, 4), const Radius.circular(2)),
        Paint()..color = AppColors.textMuted,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(122, 162, 44, 16), const Radius.circular(4)),
        Paint()..color = AppColors.primary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(131, 168.5, 26, 3), const Radius.circular(1.5)),
        Paint()..color = AppColors.surface,
      );

    _drawDashedLine(
      canvas,
      const Offset(184, 88),
      const Offset(206, 88),
      Paint()
        ..color = AppColors.primary
        ..strokeWidth = 1.5,
      dash: 3,
      gap: 3,
    );

    // Smart Dispatch 3-chair load equalizer
    final eqCard = RRect.fromRectAndRadius(
      const Rect.fromLTWH(206, 54, 74, 136),
      const Radius.circular(10),
    );
    canvas
      ..drawRRect(eqCard, Paint()..color = _dialFill)
      ..drawRRect(
        eqCard,
        Paint()
          ..color = AppColors.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..drawLine(
        const Offset(216, 66),
        const Offset(270, 66),
        Paint()
          ..color = AppColors.primary
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        const Offset(216, 172),
        const Offset(270, 172),
        Paint()
          ..color = AppColors.controlBorder
          ..strokeWidth = 1.2,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(217, 110, 14, 62), const Radius.circular(3)),
        Paint()..color = AppColors.primary,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(236, 96, 14, 76), const Radius.circular(3)),
        Paint()..color = AppColors.primaryLight,
      )
      ..drawCircle(const Offset(243, 84), 4, Paint()..color = AppColors.success)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(255, 122, 14, 50), const Radius.circular(3)),
        Paint()..color = AppColors.border,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(255, 122, 14, 5), const Radius.circular(2)),
        Paint()..color = AppColors.primary,
      )
      ..drawCircle(const Offset(224, 180), 2, Paint()..color = AppColors.textMuted)
      ..drawCircle(const Offset(243, 180), 2, Paint()..color = AppColors.primaryLight)
      ..drawCircle(const Offset(262, 180), 2, Paint()..color = AppColors.textMuted)
      // Dispatch target dot layered on top of equalizer border
      ..drawCircle(const Offset(206, 88), 4.5, Paint()..color = AppColors.surface)
      ..drawCircle(const Offset(206, 88), 3, Paint()..color = AppColors.primaryLight);
  }

  void _drawQrFinder(Canvas canvas, Offset origin) {
    canvas
      ..drawRect(
        Rect.fromLTWH(origin.dx, origin.dy, 14, 14),
        Paint()
          ..color = AppColors.textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      )
      ..drawRect(
        Rect.fromLTWH(origin.dx + 4.5, origin.dy + 4.5, 5, 5),
        Paint()..color = AppColors.primary,
      );
  }

  @override
  bool shouldRepaint(covariant _OnboardingArtPainter oldDelegate) =>
      oldDelegate.variant != variant;
}
