import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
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
  static const List<_OnboardingSlide> _customerSlides = [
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

  static const List<_OnboardingSlide> _partnerSlides = [
    _OnboardingSlide(
      variant: OnboardingArtVariant.partnerQueueBoard,
      eyebrow: 'Kendali Antrean Live',
      title: 'Antrean kursi selalu teratur',
      subtitle:
          'Pantau booking online dan tamu walk-in dalam satu layar tanpa tumpuk antrean.',
    ),
    _OnboardingSlide(
      variant: OnboardingArtVariant.partnerCashierQris,
      eyebrow: 'Verifikasi QRIS & Kasir',
      title: 'Pembayaran tercatat otomatis',
      subtitle:
          'Cek bukti transfer, validasi QRIS, dan rekap omzet harian langsung dari meja kasir.',
    ),
    _OnboardingSlide(
      variant: OnboardingArtVariant.partnerChairStopwatch,
      eyebrow: 'Konsol Kapster & Smart Dispatch',
      title: 'Bagi giliran kapster lebih adil',
      subtitle:
          'Stopwatch durasi potong di tiap kursi membantu bagi beban kerja tim secara seimbang.',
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

  void _next(int totalSlides) {
    if (_index < totalSlides - 1) {
      if (AppMotion.reduceMotion(context)) {
        _pageController.jumpToPage(_index + 1);
      } else {
        unawaited(
          _pageController.nextPage(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      }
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
    final isPartner = ref.watch(appFlavorProvider).isPartner;
    final slides = isPartner ? _partnerSlides : _customerSlides;
    final isLast = _index == slides.length - 1;
    final reduceMotion = AppMotion.reduceMotion(context);
    final accentRuleColor =
        isPartner ? AppColors.success : AppColors.primary;
    final eyebrowColor =
        isPartner ? AppColors.success : AppColors.primaryLight;

    return Scaffold(
      backgroundColor: context.appBackground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  BrandLogoMark(isPartner: isPartner, size: 34),
                  const SizedBox(width: 10),
                  Text(
                    '0${_index + 1} / 0${slides.length}',
                    style: AppTypography.monoMetric.copyWith(
                      fontSize: 12,
                      color: AppColors.textMuted,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed:
                        _submitting ? null : () => unawaited(_finishOnboarding()),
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
                itemCount: slides.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, idx) {
                  final slide = slides[idx];
                  final isCurrent = idx == _index;
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (constraints.maxHeight - 32)
                              .clamp(0, double.infinity),
                        ),
                        child: AnimatedBuilder(
                          animation: _pageController,
                          builder: (context, _) {
                            var delta = 0.0;
                            if (!reduceMotion &&
                                _pageController.hasClients &&
                                _pageController.position.haveDimensions) {
                              final currentPage =
                                  _pageController.page ?? _index.toDouble();
                              delta = (currentPage - idx).clamp(-1.0, 1.0);
                            }
                            final stageMatrix = Matrix4.identity()
                              ..setEntry(3, 2, 0.0014)
                              ..rotateY(delta * 0.32);
                            final scale =
                                reduceMotion ? 1.0 : 1.0 - (delta.abs() * 0.08);
                            final textShiftX =
                                reduceMotion ? 0.0 : -delta * 20;

                            return Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Transform(
                                  alignment: Alignment.center,
                                  transform: stageMatrix,
                                  child: Transform.translate(
                                    offset: Offset(-delta * 24, 0),
                                    child: Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: double.infinity,
                                        height: (constraints.maxHeight * 0.48)
                                            .clamp(190, 290),
                                        decoration: BoxDecoration(
                                          color: context.appSurface,
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.cardRadius,
                                          ),
                                          border: Border.all(
                                            color: context.appBorder,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: isCurrent && !reduceMotion
                                            ? Motion3dTilt(
                                                isPartner: isPartner,
                                                interactive: false,
                                                maxTilt: 0.14,
                                                child: OnboardingIllustration(
                                                  variant: slide.variant,
                                                ),
                                              )
                                            : OnboardingIllustration(
                                                variant: slide.variant,
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 28),
                                Transform.translate(
                                  offset: Offset(textShiftX, 0),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 24,
                                            height: 2,
                                            color: accentRuleColor,
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              slide.eyebrow,
                                              style: AppTypography.microBadge
                                                  .copyWith(
                                                color: eyebrowColor,
                                                letterSpacing: 0.8,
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
                                        style: isPartner
                                            ? AppTypography.partnerDisplay
                                                .copyWith(
                                                fontSize: 25,
                                                height: 1.18,
                                              )
                                            : AppTypography.display.copyWith(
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
                              ],
                            );
                          },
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
                    label: 'Halaman ${_index + 1} dari ${slides.length}',
                    child: ExcludeSemantics(
                      child: Row(
                        children: List.generate(slides.length, (i) {
                          final active = i == _index;
                          return AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(right: 6),
                            width: active ? 28 : 10,
                            height: 4,
                            decoration: BoxDecoration(
                              color: active
                                  ? accentRuleColor
                                  : context.appBorder,
                              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TactileScale(
                    isPartner: isPartner,
                    enabled: !_submitting,
                    enableHaptics: true,
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: const Key('onboarding_next_btn'),
                        onPressed:
                            _submitting ? null : () => _next(slides.length),
                        child: Text(
                          isLast
                              ? (isPartner
                                  ? 'Masuk Akun Mitra'
                                  : 'Mulai Sekarang')
                              : 'Lanjut',
                        ),
                      ),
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
