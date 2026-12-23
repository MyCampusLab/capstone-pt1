import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/active_ticket.dart';

class ActiveTicketBanner extends StatelessWidget {
  const ActiveTicketBanner({
    required this.ticket,
    required this.now,
    required this.onTap,
    super.key,
  });

  final ActiveTicket ticket;
  final DateTime now;
  final VoidCallback onTap;

  (String label, AppBadgeTone tone) _urgencyBadge(CheckInUrgency urgency) =>
      switch (urgency) {
        CheckInUrgency.awaitingPayment => ('BELUM BAYAR', AppBadgeTone.warning),
        CheckInUrgency.paymentVerification => ('MENUNGGU VERIFIKASI', AppBadgeTone.info),
        CheckInUrgency.cancellationPending => ('MENUNGGU REFUND', AppBadgeTone.danger),
        CheckInUrgency.upcoming => ('CHECK-IN H-10', AppBadgeTone.info),
        CheckInUrgency.checkInNow => ('WAKTUNYA CHECK-IN', AppBadgeTone.warning),
        CheckInUrgency.alreadyCheckedIn => (
            ticket.status == 'in_service' ? 'SEDANG DICUKUR' : 'SUDAH CHECK-IN',
            AppBadgeTone.success,
          ),
        CheckInUrgency.lateHold => ('LAPOR KASIR', AppBadgeTone.danger),
      };

  (String label, IconData icon) _ctaFor(CheckInUrgency urgency) => switch (urgency) {
        CheckInUrgency.awaitingPayment => ('Bayar Sekarang', Icons.qr_code_scanner_rounded),
        CheckInUrgency.paymentVerification => ('Lihat Detail', Icons.hourglass_top_rounded),
        CheckInUrgency.cancellationPending => ('Lihat Detail', Icons.receipt_long_rounded),
        _ => ('QR Check-in', Icons.qr_code_2_rounded),
      };

  Color _borderColorFor(CheckInUrgency urgency) => switch (urgency) {
        CheckInUrgency.awaitingPayment ||
        CheckInUrgency.checkInNow =>
          AppColors.primary.withValues(alpha: 0.65),
        CheckInUrgency.lateHold ||
        CheckInUrgency.cancellationPending =>
          AppColors.danger.withValues(alpha: 0.55),
        CheckInUrgency.alreadyCheckedIn => AppColors.success.withValues(alpha: 0.50),
        _ => AppColors.primary.withValues(alpha: 0.42),
      };

  @override
  Widget build(BuildContext context) {
    final urgency = ticket.urgencyAt(now);
    final (badgeLabel, badgeTone) = _urgencyBadge(urgency);
    final (ctaLabel, ctaIcon) = _ctaFor(urgency);
    final borderColor = _borderColorFor(urgency);
    final borderRadius = BorderRadius.circular(AppTheme.bannerRadius);
    final timeSummary =
        '${formatTimeWib(ticket.estimatedStartTime)} • ~${ticket.estimatedDuration} mnt';

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Tiket aktif ${ticket.ticketNumber}, ${ticket.tenantName}, ${ticket.barberName} kursi ${ticket.chairNumber}, ${ticket.serviceName}, $timeSummary, $badgeLabel. $ctaLabel.',
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomPaint(
                painter: _TicketCapPainter(
                  isTop: true,
                  radius: AppTheme.bannerRadius,
                  fillColor: AppColors.activeTicketBg,
                  borderColor: borderColor,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'TIKET',
                              style: AppTypography.microBadge.copyWith(
                                color: AppColors.background,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              ticket.ticketNumber,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.tabularMetric.copyWith(
                                fontFamily: AppTypography.displayFamily,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryLight,
                                height: 1.05,
                              ),
                            ),
                          ),
                        ],
                      ),
                      AppStatusBadge(
                        label: badgeLabel,
                        tone: badgeTone,
                        compact: true,
                        showDot: true,
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 18,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TicketPerforationPainter(
                    fillColor: AppColors.activeTicketBg,
                    borderColor: borderColor,
                  ),
                ),
              ),
              CustomPaint(
                painter: _TicketCapPainter(
                  isTop: false,
                  radius: AppTheme.bannerRadius,
                  fillColor: AppColors.activeTicketBg,
                  borderColor: borderColor,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        ticket.tenantName,
                        style: AppTypography.cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${ticket.barberName} (Kursi ${ticket.chairNumber}) • ${ticket.serviceName}',
                        style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 16,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  timeSummary,
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.textSecondary,
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  ctaIcon,
                                  size: 16,
                                  color: AppColors.background,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    ctaLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.helper.copyWith(
                                      color: AppColors.background,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              borderRadius: borderRadius,
              child: InkWell(
                key: const Key('home_active_ticket_banner'),
                onTap: onTap,
                borderRadius: borderRadius,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TicketCapPainter extends CustomPainter {
  const _TicketCapPainter({
    required this.isTop,
    required this.radius,
    required this.fillColor,
    required this.borderColor,
  });

  final bool isTop;
  final double radius;
  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 24 || h <= 2) return;

    final r = math.min(radius, math.min(w / 2, h));
    const halfStroke = 0.5;
    const skirtInset = 10.0;

    final fillPath = Path();
    final strokePath = Path();

    if (isTop) {
      // Bleed vertical fill only across the inner span clear of both notch arcs.
      fillPath
        ..moveTo(halfStroke, h)
        ..lineTo(halfStroke, r)
        ..arcToPoint(Offset(r, halfStroke), radius: Radius.circular(r))
        ..lineTo(w - r, halfStroke)
        ..arcToPoint(Offset(w - halfStroke, r), radius: Radius.circular(r))
        ..lineTo(w - halfStroke, h)
        ..lineTo(w - skirtInset, h)
        ..lineTo(w - skirtInset, h + 0.5)
        ..lineTo(skirtInset, h + 0.5)
        ..lineTo(skirtInset, h)
        ..close();

      strokePath
        ..moveTo(halfStroke, h - halfStroke)
        ..lineTo(halfStroke, r)
        ..arcToPoint(Offset(r, halfStroke), radius: Radius.circular(r))
        ..lineTo(w - r, halfStroke)
        ..arcToPoint(Offset(w - halfStroke, r), radius: Radius.circular(r))
        ..lineTo(w - halfStroke, h - halfStroke);
    } else {
      fillPath
        ..moveTo(halfStroke, 0)
        ..lineTo(skirtInset, 0)
        ..lineTo(skirtInset, -0.5)
        ..lineTo(w - skirtInset, -0.5)
        ..lineTo(w - skirtInset, 0)
        ..lineTo(w - halfStroke, 0)
        ..lineTo(w - halfStroke, h - r)
        ..arcToPoint(Offset(w - r, h - halfStroke), radius: Radius.circular(r))
        ..lineTo(r, h - halfStroke)
        ..arcToPoint(Offset(halfStroke, h - r), radius: Radius.circular(r))
        ..close();

      strokePath
        ..moveTo(halfStroke, halfStroke)
        ..lineTo(halfStroke, h - r)
        ..arcToPoint(Offset(r, h - halfStroke), radius: Radius.circular(r), clockwise: false)
        ..lineTo(w - r, h - halfStroke)
        ..arcToPoint(Offset(w - halfStroke, h - r), radius: Radius.circular(r), clockwise: false)
        ..lineTo(w - halfStroke, halfStroke);
    }

    canvas
      ..drawPath(fillPath, Paint()..color = fillColor)
      ..drawPath(
        strokePath,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(covariant _TicketCapPainter oldDelegate) =>
      oldDelegate.isTop != isTop ||
      oldDelegate.radius != radius ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}

class _TicketPerforationPainter extends CustomPainter {
  const _TicketPerforationPainter({
    required this.fillColor,
    required this.borderColor,
  });

  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 28 || h <= 0) return;

    const halfStroke = 0.5;
    final notchRadius = h / 2;

    final bodyPath = Path()
      ..moveTo(halfStroke, 0)
      ..arcToPoint(
        Offset(halfStroke, h),
        radius: Radius.circular(notchRadius),
      )
      ..lineTo(w - halfStroke, h)
      ..arcToPoint(
        Offset(w - halfStroke, 0),
        radius: Radius.circular(notchRadius),
      )
      ..close();

    final leftNotch = Path()
      ..moveTo(halfStroke, 0)
      ..arcToPoint(
        Offset(halfStroke, h),
        radius: Radius.circular(notchRadius),
      );
    final rightNotch = Path()
      ..moveTo(w - halfStroke, 0)
      ..arcToPoint(
        Offset(w - halfStroke, h),
        radius: Radius.circular(notchRadius),
        clockwise: false,
      );

    final notchStroke = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    canvas
      ..drawPath(bodyPath, Paint()..color = fillColor)
      ..drawPath(leftNotch, notchStroke)
      ..drawPath(rightNotch, notchStroke);

    final dashPaint = Paint()
      ..color = borderColor.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final midY = h / 2;
    const dash = 5.0;
    const gap = 4.0;
    final endX = w - 14;
    var x = 14.0;
    while (x < endX) {
      canvas.drawLine(Offset(x, midY), Offset(math.min(x + dash, endX), midY), dashPaint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketPerforationPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor || oldDelegate.borderColor != borderColor;
}
