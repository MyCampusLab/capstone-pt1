import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.size = 20,
    this.strokeWidth = 2.4,
    this.color = AppColors.primary,
    this.centered = true,
  });

  const AppLoadingIndicator.button({
    super.key,
    this.size = 18,
    this.strokeWidth = 2.0,
    this.color = AppColors.primary,
    this.centered = false,
  });

  const AppLoadingIndicator.fullscreen({
    super.key,
    this.size = 28,
    this.strokeWidth = 2.8,
    this.color = AppColors.primary,
    this.centered = true,
  });

  final double size;
  final double strokeWidth;
  final Color? color;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? context.appOnAccent;
    final spinner = SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        valueColor: AlwaysStoppedAnimation<Color>(resolvedColor),
      ),
    );
    return centered ? Center(child: spinner) : spinner;
  }
}
