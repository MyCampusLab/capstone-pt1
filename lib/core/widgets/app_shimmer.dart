import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:shimmer/shimmer.dart';

class AppShimmerBox extends StatelessWidget {
  const AppShimmerBox({
    required this.width,
    required this.height,
    super.key,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppTheme.controlRadius)),
    this.baseColor,
    this.highlightColor,
  });

  final double width;
  final double height;
  final BorderRadius borderRadius;
  final Color? baseColor;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final resolvedBase = baseColor ?? context.appSurface;
    final resolvedHighlight = highlightColor ?? context.appSurfaceElevated;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Shimmer.fromColors(
      enabled: !reduceMotion,
      baseColor: resolvedBase,
      highlightColor: resolvedHighlight,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: resolvedBase,
          borderRadius: borderRadius,
        ),
      ),
    );
  }
}

class BarbershopCardSkeleton extends StatelessWidget {
  const BarbershopCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final base = context.appSurfaceElevated;
    final highlight = context.appBorder;
    return Container(
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: context.appBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShimmerBox(
            width: double.infinity,
            height: 176,
            borderRadius: BorderRadius.zero,
            baseColor: base,
            highlightColor: highlight,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppShimmerBox(
                  width: 190,
                  height: 20,
                  baseColor: base,
                  highlightColor: highlight,
                ),
                const SizedBox(height: 8),
                AppShimmerBox(
                  width: double.infinity,
                  height: 14,
                  baseColor: base,
                  highlightColor: highlight,
                ),
                const SizedBox(height: 6),
                AppShimmerBox(
                  width: 210,
                  height: 13,
                  baseColor: base,
                  highlightColor: highlight,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AppShimmerBox(
                      width: 72,
                      height: 24,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(AppTheme.microRadius),
                      ),
                      baseColor: base,
                      highlightColor: highlight,
                    ),
                    AppShimmerBox(
                      width: 86,
                      height: 24,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(AppTheme.microRadius),
                      ),
                      baseColor: base,
                      highlightColor: highlight,
                    ),
                    AppShimmerBox(
                      width: 64,
                      height: 24,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(AppTheme.microRadius),
                      ),
                      baseColor: base,
                      highlightColor: highlight,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, thickness: 1, color: context.appBorder),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppShimmerBox(
                            width: 68,
                            height: 11,
                            baseColor: base,
                            highlightColor: highlight,
                          ),
                          const SizedBox(height: 6),
                          AppShimmerBox(
                            width: 96,
                            height: 18,
                            baseColor: base,
                            highlightColor: highlight,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: AppShimmerBox(
                        width: 136,
                        height: 48,
                        baseColor: base,
                        highlightColor: highlight,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AppDetailSkeleton extends StatelessWidget {
  const AppDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final base = context.appSurfaceElevated;
    final highlight = context.appBorder;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        AppShimmerBox(
          width: double.infinity,
          height: 260,
          borderRadius: BorderRadius.zero,
          baseColor: base,
          highlightColor: highlight,
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: context.appBackground,
            border: Border(bottom: BorderSide(color: context.appBorder)),
          ),
          child: Row(
            children: [
              Expanded(
                child: AppShimmerBox(
                  width: double.infinity,
                  height: 18,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppTheme.pillRadius),
                  ),
                  baseColor: base,
                  highlightColor: highlight,
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: AppShimmerBox(
                  width: double.infinity,
                  height: 18,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppTheme.pillRadius),
                  ),
                  baseColor: base,
                  highlightColor: highlight,
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: AppShimmerBox(
                  width: double.infinity,
                  height: 18,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppTheme.pillRadius),
                  ),
                  baseColor: base,
                  highlightColor: highlight,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            children: [
              AppShimmerBox(
                width: double.infinity,
                height: 132,
                borderRadius: const BorderRadius.all(
                  Radius.circular(AppTheme.bannerRadius),
                ),
                baseColor: context.appSurface,
                highlightColor: base,
              ),
              const SizedBox(height: 12),
              AppShimmerBox(
                width: double.infinity,
                height: 170,
                borderRadius: const BorderRadius.all(
                  Radius.circular(AppTheme.bannerRadius),
                ),
                baseColor: context.appSurface,
                highlightColor: base,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AppListCardSkeleton extends StatelessWidget {
  const AppListCardSkeleton({
    super.key,
    this.itemCount = 3,
  });

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final base = context.appSurfaceElevated;
    final highlight = context.appBorder;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, _) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.appSurface,
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          border: Border.all(color: context.appBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppShimmerBox(
              width: 140,
              height: 16,
              baseColor: base,
              highlightColor: highlight,
            ),
            const SizedBox(height: 10),
            AppShimmerBox(
              width: double.infinity,
              height: 13,
              baseColor: base,
              highlightColor: highlight,
            ),
            const SizedBox(height: 6),
            AppShimmerBox(
              width: 196,
              height: 13,
              baseColor: base,
              highlightColor: highlight,
            ),
            const SizedBox(height: 14),
            AppShimmerBox(
              width: 112,
              height: 20,
              baseColor: base,
              highlightColor: highlight,
            ),
          ],
        ),
      ),
    );
  }
}
