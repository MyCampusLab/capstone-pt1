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
    return Shimmer.fromColors(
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
                      borderRadius: const BorderRadius.all(Radius.circular(6)),
                      baseColor: base,
                      highlightColor: highlight,
                    ),
                    AppShimmerBox(
                      width: 86,
                      height: 24,
                      borderRadius: const BorderRadius.all(Radius.circular(6)),
                      baseColor: base,
                      highlightColor: highlight,
                    ),
                    AppShimmerBox(
                      width: 64,
                      height: 24,
                      borderRadius: const BorderRadius.all(Radius.circular(6)),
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
