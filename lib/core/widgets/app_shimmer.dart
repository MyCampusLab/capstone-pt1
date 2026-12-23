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
    this.baseColor = AppColors.surface,
    this.highlightColor = AppColors.surfaceElevated,
  });

  final double width;
  final double height;
  final BorderRadius borderRadius;
  final Color baseColor;
  final Color highlightColor;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: baseColor,
      highlightColor: highlightColor,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: borderRadius,
        ),
      ),
    );
  }
}

class BarbershopCardSkeleton extends StatelessWidget {
  const BarbershopCardSkeleton({super.key});

  static const Color _base = AppColors.surfaceElevated;
  static const Color _highlight = AppColors.border;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppShimmerBox(
            width: double.infinity,
            height: 176,
            borderRadius: BorderRadius.zero,
            baseColor: _base,
            highlightColor: _highlight,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppShimmerBox(
                  width: 190,
                  height: 20,
                  baseColor: _base,
                  highlightColor: _highlight,
                ),
                SizedBox(height: 8),
                AppShimmerBox(
                  width: double.infinity,
                  height: 14,
                  baseColor: _base,
                  highlightColor: _highlight,
                ),
                SizedBox(height: 6),
                AppShimmerBox(
                  width: 210,
                  height: 13,
                  baseColor: _base,
                  highlightColor: _highlight,
                ),
                SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AppShimmerBox(
                      width: 72,
                      height: 24,
                      borderRadius: BorderRadius.all(Radius.circular(6)),
                      baseColor: _base,
                      highlightColor: _highlight,
                    ),
                    AppShimmerBox(
                      width: 86,
                      height: 24,
                      borderRadius: BorderRadius.all(Radius.circular(6)),
                      baseColor: _base,
                      highlightColor: _highlight,
                    ),
                    AppShimmerBox(
                      width: 64,
                      height: 24,
                      borderRadius: BorderRadius.all(Radius.circular(6)),
                      baseColor: _base,
                      highlightColor: _highlight,
                    ),
                  ],
                ),
                SizedBox(height: 14),
                Divider(height: 1, thickness: 1, color: AppColors.border),
                SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppShimmerBox(
                            width: 68,
                            height: 11,
                            baseColor: _base,
                            highlightColor: _highlight,
                          ),
                          SizedBox(height: 6),
                          AppShimmerBox(
                            width: 96,
                            height: 18,
                            baseColor: _base,
                            highlightColor: _highlight,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 12),
                    Flexible(
                      child: AppShimmerBox(
                        width: 136,
                        height: 48,
                        baseColor: _base,
                        highlightColor: _highlight,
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
