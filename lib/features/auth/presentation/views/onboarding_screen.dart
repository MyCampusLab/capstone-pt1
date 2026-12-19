import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:go_router/go_router.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const List<_OnboardingSlide> _slides = [
    _OnboardingSlide(
      icon: Icons.schedule_rounded,
      title: 'BEBAS REPOT',
      subtitle:
          'Estimasi durasi potong berbasis Fuzzy Sugeno membantu Anda datang tepat waktu tanpa antre lama di lokasi.',
    ),
    _OnboardingSlide(
      icon: Icons.storefront_rounded,
      title: 'JARINGAN KEMITRAAN',
      subtitle:
          'Hadir bersama Febrian Barbershop, RR Barber Studio, dan Stupid Culture Barbershop di Tegal.',
    ),
    _OnboardingSlide(
      icon: Icons.auto_awesome_rounded,
      title: 'SISTEM CERDAS',
      subtitle:
          'Pembagian kapster adil Smart Dispatch, QRIS dinamis 15 menit, dan tiket check-in QR H-10.',
    ),
  ];

  final _pageController = PageController();
  int _index = 0;
  bool _submitting = false;

  Future<void> _finishOnboarding() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await ref.read(onboardingStorageProvider).markOnboardingSeen();
      ref.invalidate(hasSeenOnboardingProvider);
      await ref.read(hasSeenOnboardingProvider.future);
      if (mounted) {
        context.go(AppRoutes.login);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  void _next() {
    if (_index < _slides.length - 1) {
      unawaited(
        _pageController.nextPage(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      unawaited(_finishOnboarding());
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _slides.length - 1;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: TextButton(
                  onPressed: _submitting ? null : () => unawaited(_finishOnboarding()),
                  child: const Text('Lewati'),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, idx) {
                  final slide = _slides[idx];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 160,
                          height: 160,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppColors.heroGradient,
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.45),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.18),
                                blurRadius: 36,
                              ),
                            ],
                          ),
                          child: Icon(
                            slide.icon,
                            size: 68,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 40),
                        Text(
                          slide.title,
                          style: AppTypography.display.copyWith(letterSpacing: 1.5),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          slide.subtitle,
                          style: AppTypography.body.copyWith(
                            color: AppColors.textMuted,
                            fontSize: 15,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slides.length, (i) {
                final active = i == _index;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: active ? AppColors.primary : AppColors.border,
                    borderRadius: BorderRadius.circular(8),
                  ),
                );
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _next,
                  child: Text(isLast ? 'MULAI SEKARANG' : 'LANJUTKAN'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
