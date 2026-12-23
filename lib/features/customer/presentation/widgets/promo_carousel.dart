import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/promo_banner.dart';

class PromoCarousel extends StatefulWidget {
  const PromoCarousel({
    required this.banners,
    super.key,
    this.onTapBanner,
    this.autoSlideInterval = const Duration(seconds: 4),
  });

  final List<PromoBanner> banners;
  final ValueChanged<PromoBanner>? onTapBanner;
  final Duration autoSlideInterval;

  @override
  State<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends State<PromoCarousel> {
  final PageController _pageController = PageController();
  AppLifecycleListener? _lifecycleListener;
  Timer? _autoSlideTimer;
  int _currentIndex = 0;
  bool _isDragging = false;
  bool _isAppActive = true;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (state) {
        _isAppActive = state == AppLifecycleState.resumed;
      },
    );
    _syncAutoSlideTimer();
  }

  @override
  void didUpdateWidget(covariant PromoCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.banners.isEmpty) {
      _currentIndex = 0;
    } else if (_currentIndex >= widget.banners.length) {
      _currentIndex = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    }
    if (oldWidget.banners.length != widget.banners.length ||
        oldWidget.autoSlideInterval != widget.autoSlideInterval) {
      _syncAutoSlideTimer();
    }
  }

  void _syncAutoSlideTimer() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = null;
    if (widget.banners.length <= 1) return;
    _autoSlideTimer = Timer.periodic(widget.autoSlideInterval, (_) {
      if (!mounted ||
          !_isAppActive ||
          _isDragging ||
          !_pageController.hasClients ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      final nextIndex = (_currentIndex + 1) % widget.banners.length;
      unawaited(
        _pageController.animateToPage(
          nextIndex,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _lifecycleListener?.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.banners.isEmpty) {
      return const SizedBox.shrink();
    }

    final radius = BorderRadius.circular(AppTheme.cardRadius);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 160,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: radius,
            border: Border.all(color: AppColors.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.cardRadius - 1),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollStartNotification &&
                    notification.dragDetails != null) {
                  _isDragging = true;
                } else if (notification is ScrollEndNotification) {
                  _isDragging = false;
                  _syncAutoSlideTimer();
                }
                return false;
              },
              child: PageView.builder(
                controller: _pageController,
                itemCount: widget.banners.length,
                onPageChanged: (index) => setState(() => _currentIndex = index),
                itemBuilder: (context, index) {
                  final banner = widget.banners[index];
                  final semanticLabel = banner.subtitle != null && banner.subtitle!.isNotEmpty
                      ? '${banner.title}. ${banner.subtitle}'
                      : banner.title;
                  return Semantics(
                    button: widget.onTapBanner != null,
                    excludeSemantics: true,
                    label: semanticLabel,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AppNetworkImage(
                          url: banner.imageUrl,
                          width: double.infinity,
                          height: 160,
                          fallback: const _PromoFallbackBackdrop(),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.38, 0.72, 1.0],
                              colors: [
                                Colors.transparent,
                                AppColors.background.withValues(alpha: 0.62),
                                AppColors.background.withValues(alpha: 0.85),
                                AppColors.background.withValues(alpha: 0.96),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 22,
                                height: 2,
                                color: AppColors.primary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                banner.title,
                                style: AppTypography.cardTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (banner.subtitle != null &&
                                  banner.subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  banner.subtitle!,
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (widget.onTapBanner != null)
                          Positioned.fill(
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                onTap: () => widget.onTapBanner!(banner),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (widget.banners.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.banners.length, (index) {
              final active = index == _currentIndex;
              return AnimatedContainer(
                key: Key('promo_dot_$index'),
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 20 : 6,
                height: 4,
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : AppColors.border,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

class _PromoFallbackBackdrop extends StatelessWidget {
  const _PromoFallbackBackdrop();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(
      painter: _PromoBackdropPainter(),
      child: SizedBox.expand(),
    );
  }
}

class _PromoBackdropPainter extends CustomPainter {
  const _PromoBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const bg = AppColors.surface;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = bg);

    final linePaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.14)
      ..strokeWidth = 1;
    const step = 28.0;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        linePaint,
      );
    }

    final framePaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final topRight = Path()
      ..moveTo(size.width - 36, 16)
      ..lineTo(size.width - 16, 16)
      ..lineTo(size.width - 16, 36);
    final bottomLeft = Path()
      ..moveTo(16, size.height - 36)
      ..lineTo(16, size.height - 16)
      ..lineTo(36, size.height - 16);

    canvas
      ..drawPath(topRight, framePaint)
      ..drawPath(bottomLeft, framePaint)
      ..drawCircle(
        Offset(size.width - 32, 32),
        3,
        Paint()..color = AppColors.primary.withValues(alpha: 0.55),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _PromoBackdropPainter oldDelegate) => false;
}
