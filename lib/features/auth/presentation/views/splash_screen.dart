import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_loading_indicator.dart';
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
  late final Animation<double> _scale;
  late final Animation<double> _fade;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _scale = Tween<double>(begin: 0.88, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    unawaited(_controller.forward());

    final delay = ref.read(splashDelayProvider);
    if (delay == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_navigateNext()));
    } else {
      _navTimer = Timer(delay, () => unawaited(_navigateNext()));
    }
  }

  Future<void> _navigateNext() async {
    if (!mounted) return;
    try {
      final user = await ref.read(authUserProvider.future);
      if (!mounted) return;
      if (user != null) {
        if (user.isSuspended || user.role != UserRole.customer) {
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
    return Scaffold(
      backgroundColor: AppColors.splashBackground,
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 0.65,
                colors: [
                  AppColors.primary.withValues(alpha: 0.08),
                  AppColors.splashBackground,
                ],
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
                  child: ScaleTransition(
                    scale: _scale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/images/ivon_high.png',
                          width: 90,
                          height: 90,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 20),
                        const Text('SMARTBARBER', style: AppTypography.wordmark),
                        const SizedBox(height: 8),
                        const Text(
                          'Ekosistem Antrean & Kasir Multi-Tenant',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.primaryLight,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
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
