import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/onboarding_illustration.dart';
import 'package:go_router/go_router.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.variant,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });

  final OnboardingArtVariant variant;
  final String eyebrow;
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
      variant: OnboardingArtVariant.precisionQueue,
      eyebrow: 'Estimasi Waktu Cerdas',
      title: 'Datang pas giliranmu',
      subtitle:
          'Estimasi jam potong dihitung otomatis sesuai layanan, jadi kamu tak perlu antre lama di tempat.',
    ),
    _OnboardingSlide(
      variant: OnboardingArtVariant.partnerNetwork,
      eyebrow: 'Barbershop Tegal',
      title: 'Pilih barbershop favorit',
      subtitle:
          'Pesan kursi di Febrian Barbershop, RR Barber Studio, dan mitra pilihan lainnya di Tegal.',
    ),
    _OnboardingSlide(
      variant: OnboardingArtVariant.smartDispatch,
      eyebrow: 'QRIS & Check-In Cepat',
      title: 'Bayar praktis, langsung duduk',
      subtitle:
          'Bayar lewat QRIS, tunjukkan QR tiket 10 menit sebelum jadwal, dan kapster siap melayanimu.',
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  const BrandLogoMark.customer(size: 32),
                  const SizedBox(width: 10),
                  Text(
                    '0${_index + 1} / 0${_slides.length}',
                    style: AppTypography.microBadge.copyWith(
                      color: AppColors.textMuted,
                      fontFeatures: AppTypography.tabular,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _submitting ? null : () => unawaited(_finishOnboarding()),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 48),
                    ),
                    child: const Text('Lewati'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, idx) {
                  final slide = _slides[idx];
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: double.infinity,
                              height: (constraints.maxHeight * 0.46).clamp(170, 260),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                                border: Border.all(color: AppColors.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: OnboardingIllustration(variant: slide.variant),
                            ),
                            const SizedBox(height: 28),
                            Row(
                              children: [
                                Container(
                                  width: 24,
                                  height: 2,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    slide.eyebrow,
                                    style: AppTypography.microBadge.copyWith(
                                      color: AppColors.primaryLight,
                                      letterSpacing: 1.2,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              slide.title,
                              style: AppTypography.display.copyWith(
                                fontSize: 27,
                                height: 1.16,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              slide.subtitle,
                              style: AppTypography.body.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 14.5,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    label: 'Halaman ${_index + 1} dari ${_slides.length}',
                    child: ExcludeSemantics(
                      child: Row(
                        children: List.generate(_slides.length, (i) {
                          final active = i == _index;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            margin: const EdgeInsets.only(right: 6),
                            width: active ? 28 : 10,
                            height: 4,
                            decoration: BoxDecoration(
                              color: active ? AppColors.primary : AppColors.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _submitting ? null : _next,
                      child: Text(isLast ? 'Mulai Sekarang' : 'Lanjut'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
