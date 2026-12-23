import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/widgets/app_shimmer.dart';

class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({
    required this.url,
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
    this.fallbackIcon = Icons.storefront_rounded,
    this.fallback,
  });

  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;
  final Widget? fallback;

  bool get _isValidHttpUrl {
    final value = url?.trim() ?? '';
    if (value.isEmpty || value.startsWith('data:')) return false;
    final uri = Uri.tryParse(value);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final layoutWidth = (width != null && !width!.isNaN && width! >= 0) ? width : null;
    final layoutHeight = (height != null && !height!.isNaN && height! >= 0) ? height : null;
    final safeWidth = (layoutWidth != null && layoutWidth.isFinite) ? layoutWidth : null;
    final safeHeight = (layoutHeight != null && layoutHeight.isFinite) ? layoutHeight : null;
    final memWidth = (safeWidth != null && safeWidth > 0) ? (safeWidth * dpr).round() : null;
    final memHeight = (safeHeight != null && safeHeight > 0) ? (safeHeight * dpr).round() : null;

    Widget defaultFallback() => ColoredBox(
          color: context.appSurfaceElevated,
          child: SizedBox(
            width: safeWidth,
            height: safeHeight,
            child: Center(
              child: Icon(
                fallbackIcon,
                color: AppColors.textMuted,
                size: 28,
              ),
            ),
          ),
        );

    Widget buildFallback() {
      final resolved = fallback ?? defaultFallback();
      if (safeWidth != null && safeHeight != null) {
        return SizedBox(width: safeWidth, height: safeHeight, child: resolved);
      }
      return LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: safeWidth ?? (constraints.hasBoundedWidth ? constraints.maxWidth : null),
          height: safeHeight ?? (constraints.hasBoundedHeight ? constraints.maxHeight : null),
          child: resolved,
        ),
      );
    }

    final child = _isValidHttpUrl
        ? CachedNetworkImage(
            imageUrl: url!.trim(),
            width: layoutWidth,
            height: layoutHeight,
            fit: fit,
            memCacheWidth: memWidth,
            memCacheHeight: memHeight,
            placeholder: (context, _) => LayoutBuilder(
              builder: (context, constraints) => AppShimmerBox(
                width: safeWidth ?? (constraints.hasBoundedWidth ? constraints.maxWidth : 120),
                height: safeHeight ?? (constraints.hasBoundedHeight ? constraints.maxHeight : 120),
                borderRadius: borderRadius,
              ),
            ),
            errorWidget: (context, _, __) => buildFallback(),
          )
        : buildFallback();

    return ClipRRect(
      borderRadius: borderRadius,
      child: child,
    );
  }
}
