import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';

enum OnboardingArtVariant {
  precisionQueue,
  partnerNetwork,
  smartDispatch,
  partnerQueueBoard,
  partnerCashierQris,
  partnerChairStopwatch,
}

/// Studio-lit 3D onboarding stage backed by Blender WebP renders.
class OnboardingIllustration extends StatelessWidget {
  const OnboardingIllustration({
    required this.variant,
    super.key,
  });

  final OnboardingArtVariant variant;

  bool get _isPartner => switch (variant) {
        OnboardingArtVariant.partnerQueueBoard ||
        OnboardingArtVariant.partnerCashierQris ||
        OnboardingArtVariant.partnerChairStopwatch =>
          true,
        _ => false,
      };

  String get _assetPath => switch (variant) {
        OnboardingArtVariant.precisionQueue =>
          'assets/onboarding/onboarding_3d_customer_1.webp',
        OnboardingArtVariant.partnerNetwork =>
          'assets/onboarding/onboarding_3d_customer_2.webp',
        OnboardingArtVariant.smartDispatch =>
          'assets/onboarding/onboarding_3d_customer_3.webp',
        OnboardingArtVariant.partnerQueueBoard =>
          'assets/onboarding/onboarding_3d_partner_1.webp',
        OnboardingArtVariant.partnerCashierQris =>
          'assets/onboarding/onboarding_3d_partner_2.webp',
        OnboardingArtVariant.partnerChairStopwatch =>
          'assets/onboarding/onboarding_3d_partner_3.webp',
      };

  String get _semanticLabel => switch (variant) {
        OnboardingArtVariant.precisionQueue =>
          'Ilustrasi dial estimasi waktu Fuzzy Sugeno dan gunting cukur presisi',
        OnboardingArtVariant.partnerNetwork =>
          'Ilustrasi jaringan tiga mitra barbershop di Tegal dengan tiang cukur kuningan',
        OnboardingArtVariant.smartDispatch =>
          'Ilustrasi tiket antrean QR berperforasi dan penyeimbang beban tiga kursi Smart Dispatch',
        OnboardingArtVariant.partnerQueueBoard =>
          'Ilustrasi konsol antrean tiga kursi mitra dengan indikator live hijau',
        OnboardingArtVariant.partnerCashierQris =>
          'Ilustrasi meja kasir QRIS mitra dengan struk dan lencana verifikasi hijau',
        OnboardingArtVariant.partnerChairStopwatch =>
          'Ilustrasi stopwatch kapster oktagon titanium dan grafik beban kerja seimbang',
      };

  @override
  Widget build(BuildContext context) {
    final glowColor = _isPartner
        ? AppColors.success.withValues(alpha: 0.14)
        : AppColors.primary.withValues(alpha: 0.18);
    final edgeTint = _isPartner
        ? AppColors.partnerSurfaceElevated.withValues(alpha: 0.35)
        : AppColors.activeTicketBg.withValues(alpha: 0.45);

    return Semantics(
      image: true,
      label: _semanticLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, 0.08),
            radius: 0.85,
            colors: [glowColor, edgeTint, context.appSurface],
            stops: const [0.0, 0.58, 1.0],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Image.asset(
            _assetPath,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            isAntiAlias: true,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}
