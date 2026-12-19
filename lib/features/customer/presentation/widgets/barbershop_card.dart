import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(AppTheme.cardRadius);
    final displayedServices = shop.services.take(4).toList(growable: false);
    final extraCount = shop.services.length - displayedServices.length;
    final hoursLine = shop.defaultOffDayLabel == null
        ? shop.formattedHours
        : '${shop.formattedHours} • Libur ${shop.defaultOffDayLabel}';

    return Material(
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
              Stack(
                children: [
                  Hero(
                    tag: 'barbershop-hero-${shop.id}',
                    child: AppNetworkImage(
                      url: shop.heroImageUrl,
                      width: double.infinity,
                      height: 180,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(AppTheme.cardRadius),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(20),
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
                            color: Color(0xFFF87171),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            shop.name,
                            style: AppTypography.sectionTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (distanceKm != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              formatDistanceKm(distanceKm!),
                              style: AppTypography.microBadge.copyWith(
                                color: AppColors.textSecondary,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.location_on_outlined,
                            size: 15,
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
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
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
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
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
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: shop.isOpen ? onBookTap : null,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                        ),
                        child: Text(
                          !shop.isOpen
                              ? 'Tutup'
                              : (onBookTap == null ? 'Tidak Tersedia' : 'Pesan Sekarang'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
