import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';

class BarbershopCard extends StatelessWidget {
  const BarbershopCard({
    required this.shop,
    required this.isFavorite,
    required this.onTap,
    super.key,
    this.distanceKm,
    this.onBookTap,
  });

  final Barbershop shop;
  final double? distanceKm;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback? onBookTap;

  double? _startingPrice() {
    double? minPrice;
    for (final service in shop.services) {
      if (service.isActive &&
          service.price.isFinite &&
          service.price > 0 &&
          (minPrice == null || service.price < minPrice)) {
        minPrice = service.price;
      }
    }
    return minPrice;
  }

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(AppTheme.cardRadius);
    final displayedServices = shop.services.take(4).toList(growable: false);
    final extraCount = shop.services.length - displayedServices.length;
    final hoursBase = shop.defaultOffDayLabel == null
        ? shop.formattedHours
        : '${shop.formattedHours} • Libur ${shop.defaultOffDayLabel}';
    final hoursLine =
        shop.chairsCount > 0 ? '$hoursBase • ${shop.chairsCount} kursi' : hoursBase;
    final minPrice = _startingPrice();

    return TactileScale(
      child: Material(
        color: AppColors.surface,
        borderRadius: borderRadius,
        child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTheme.cardRadius - 1),
                ),
                child: SizedBox(
                  height: 176,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: 'barbershop-hero-${shop.id}',
                        child: AppNetworkImage(
                          url: shop.heroImageUrl,
                          width: double.infinity,
                          height: 176,
                          fallback: BarbershopPhotoFallback(shopName: shop.name),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 76,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.58, 1.0],
                                colors: [
                                  Colors.transparent,
                                  AppColors.surface.withValues(alpha: 0.72),
                                  AppColors.surface,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        left: 12,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                          ),
                          child: AppStatusBadge(
                            label: shop.isOpen ? 'BUKA' : 'TUTUP',
                            tone: shop.isOpen ? AppBadgeTone.success : AppBadgeTone.danger,
                            showDot: shop.isOpen,
                          ),
                        ),
                      ),
                      if (isFavorite)
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Semantics(
                            label: 'Barbershop favorit',
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppColors.background.withValues(alpha: 0.94),
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.border),
                              ),
                              child: const Icon(
                                Icons.favorite_rounded,
                                size: 18,
                                color: AppColors.dangerText,
                              ),
                            ),
                          ),
                        ),
                      if (distanceKm != null)
                        Positioned(
                          bottom: 10,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.background.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(AppTheme.microRadius),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.near_me_rounded,
                                  size: 12,
                                  color: AppColors.primaryLight,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formatDistanceKm(distanceKm!),
                                  style: AppTypography.microBadge.copyWith(
                                    color: AppColors.textPrimary,
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shop.name,
                      style: AppTypography.sectionTitle.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.location_on_outlined,
                            size: 14,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            shop.address,
                            style: AppTypography.helper.copyWith(
                              color: AppColors.textSecondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            hoursLine,
                            style: AppTypography.helper.copyWith(
                              fontFeatures: AppTypography.tabular,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (displayedServices.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final service in displayedServices)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(AppTheme.microRadius),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                service.name,
                                style: AppTypography.helper.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          if (extraCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(AppTheme.microRadius),
                                border: Border.all(
                                  color: AppColors.primary.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                '+$extraCount lainnya',
                                style: AppTypography.helper.copyWith(
                                  color: AppColors.primaryLight,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Divider(height: 1, thickness: 1, color: AppColors.border),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                minPrice != null ? 'MULAI DARI' : 'KAPASITAS',
                                style: AppTypography.microBadge.copyWith(
                                  color: AppColors.textMuted,
                                  letterSpacing: 0.8,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                minPrice != null
                                    ? formatRupiah(minPrice)
                                    : '${shop.chairsCount} Kursi',
                                style: AppTypography.tabularMetric,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                          ElevatedButton(
                            onPressed: shop.isOpen ? onBookTap : null,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(116, 48),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            child: Text(
                              !shop.isOpen
                                  ? 'Tutup'
                                  : (onBookTap == null ? 'Tidak Tersedia' : 'Pesan Sekarang'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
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

class BarbershopPhotoFallback extends StatelessWidget {
  const BarbershopPhotoFallback({required this.shopName, super.key});

  final String shopName;

  String get _initials {
    final parts = shopName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return 'GS';
    if (parts.length == 1) {
      final word = parts.first.toUpperCase();
      return word.length >= 2 ? word.substring(0, 2) : word;
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const CustomPaint(painter: _BarbershopBackdropPainter()),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _initials,
                style: AppTypography.display.copyWith(
                  fontSize: 44,
                  letterSpacing: 3.2,
                  decoration: TextDecoration.none,
                  color: AppColors.primaryLight.withValues(alpha: 0.22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarbershopBackdropPainter extends CustomPainter {
  const _BarbershopBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const bg = AppColors.surface;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = bg);

    final linePaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    const step = 30.0;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        linePaint,
      );
    }

    canvas
      ..drawLine(
        Offset(0, size.height * 0.5),
        Offset(size.width, size.height * 0.5),
        Paint()
          ..color = AppColors.border.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _BarbershopBackdropPainter oldDelegate) => false;
}
