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
            borderRadius: radius,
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
                  return Semantics(
                    button: widget.onTapBanner != null,
                    label: banner.title,
                    child: GestureDetector(
                      onTap: widget.onTapBanner == null
                          ? null
                          : () => widget.onTapBanner!(banner),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AppNetworkImage(
                            url: banner.imageUrl,
                            width: double.infinity,
                            height: 160,
                            fallbackIcon: Icons.local_offer_outlined,
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.15, 0.55, 1.0],
                                colors: [
                                  Colors.transparent,
                                  AppColors.background.withValues(alpha: 0.58),
                                  AppColors.background.withValues(alpha: 0.94),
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
                        ],
                      ),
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
                height: 6,
                decoration: BoxDecoration(
                  color: active ? AppColors.primary : AppColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}
