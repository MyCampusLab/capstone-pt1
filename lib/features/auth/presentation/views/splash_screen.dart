import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_loading_indicator.dart';
import 'package:geges_smartbarber/core/widgets/app_status_badge.dart';
import 'package:geges_smartbarber/core/widgets/brand_logo_mark.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:go_router/go_router.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  Timer? _navTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

    final delay = ref.read(splashDelayProvider);
    if (delay == Duration.zero) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => unawaited(_navigateNext()));
    } else {
      _navTimer = Timer(delay, () => unawaited(_navigateNext()));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.reduceMotion(context)) {
      _controller.value = 1;
    } else {
      unawaited(_controller.forward());
    }
  }

  Future<void> _navigateNext() async {
    if (!mounted) return;
    final isPartner = ref.read(appFlavorProvider).isPartner;
    try {
      final user = await ref.read(authUserProvider.future);
      if (!mounted) return;
      if (user != null) {
        if (user.isSuspended) {
          context.go(AppRoutes.accessDenied);
          return;
        }
        if (isPartner) {
          if (!user.role.isPartnerRole) {
            context.go(AppRoutes.accessDenied);
            return;
          }
          final target = switch (user.role) {
            UserRole.adminOwner || UserRole.cashier => AppRoutes.partnerAdmin,
            UserRole.barberman => AppRoutes.partnerBarberman,
            UserRole.superAdmin => AppRoutes.partnerSuperAdmin,
            UserRole.customer => AppRoutes.accessDenied,
          };
          context.go(target);
          return;
        }
        if (user.role != UserRole.customer) {
          context.go(AppRoutes.accessDenied);
        } else {
          context.go(AppRoutes.home);
        }
        return;
      }
    } on Object {
      if (!mounted) return;
    }

    var seen = false;
    try {
      seen = await ref.read(hasSeenOnboardingProvider.future);
    } on Object {
      seen = false;
    }
    if (!mounted) return;
    context.go(seen ? AppRoutes.login : AppRoutes.onboarding);
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPartner = ref.watch(appFlavorProvider).isPartner;
    final bgColor =
        isPartner ? AppColors.partnerBackground : AppColors.background;
    final glowColor = isPartner
        ? const Color(0xFF10B981).withValues(alpha: 0.10)
        : AppColors.primary.withValues(alpha: 0.14);
    final secondaryGlow = isPartner
        ? const Color(0xFF3B82F6).withValues(alpha: 0.08)
        : Colors.transparent;

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: isPartner
                        ? const Alignment(0, -0.35)
                        : const Alignment(0, -0.15),
                    radius: 0.85,
                    colors: [
                      glowColor,
                      secondaryGlow,
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),
                FadeTransition(
                  opacity: _fade,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Motion3dTilt(
                          isPartner: isPartner,
                          interactive: false,
                          child: BrandLogoMark(
                            isPartner: isPartner,
                            size: 112,
                            showFrame: false,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (isPartner) ...[
                          Text(
                            'SmartBarber Partner',
                            textAlign: TextAlign.center,
                            style: AppTypography.partnerDisplay.copyWith(
                              fontSize: 24,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Kendali antrean, kasir, dan kursi barbershop.',
                            textAlign: TextAlign.center,
                            style: AppTypography.helper.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const AppStatusBadge(
                            label: 'OPERASIONAL MITRA',
                            tone: AppBadgeTone.success,
                            showDot: true,
                            compact: true,
                          ),
                        ] else ...[
                          Text(
                            'Geges',
                            style: AppTypography.wordmark.copyWith(
                              fontSize: 32,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Cukur pas waktunya.',
                            style: AppTypography.helper.copyWith(
                              color: AppColors.textMuted,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                const Padding(
                  padding: EdgeInsets.only(bottom: 40),
                  child: AppLoadingIndicator(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
