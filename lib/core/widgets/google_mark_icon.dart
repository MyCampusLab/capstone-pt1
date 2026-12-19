import 'package:flutter/material.dart';

class GoogleMarkIcon extends StatelessWidget {
  const GoogleMarkIcon({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _GoogleMarkPainter(),
    );
  }
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.width * 0.2;
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Classic 4-quadrant vector G mark (crisp at any DPR)
    canvas
      ..drawArc(rect, -0.7, 1.35, false, arcPaint(const Color(0xFF4285F4)))
      ..drawArc(rect, 0.65, 1.5, false, arcPaint(const Color(0xFF34A853)))
      ..drawArc(rect, 2.15, 1.5, false, arcPaint(const Color(0xFFFBBC05)))
      ..drawArc(rect, 3.65, 1.95, false, arcPaint(const Color(0xFFEA4335)))
      ..drawLine(
        Offset(center.dx, center.dy),
        Offset(size.width - stroke * 0.15, center.dy),
        Paint()
          ..color = const Color(0xFF4285F4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
