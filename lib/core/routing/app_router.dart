import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:go_router/go_router.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final flavor = ref.watch(appFlavorProvider);
  final router = GoRouter(
    initialLocation: flavor.initialRoute,
    redirect: (context, state) {
      final path = state.uri.path;
      if (flavor == AppFlavor.partner && path.startsWith(AppRoutes.splash)) {
        return AppRoutes.partner;
      }
      if (flavor == AppFlavor.customer && path.startsWith(AppRoutes.partner)) {
        return AppRoutes.splash;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const _FoundationScreen(
          flavor: AppFlavor.customer,
          subtitle: 'Ekosistem Antrean & Kasir Multi-Tenant',
          badgeLabel: 'B2C CUSTOMER',
        ),
      ),
      GoRoute(
        path: AppRoutes.partner,
        builder: (context, state) => const _FoundationScreen(
          flavor: AppFlavor.partner,
          subtitle: 'Panel Pemilik, Kasir, Kapster & Super Admin',
          badgeLabel: 'B2B PARTNER',
        ),
      ),
    ],
    errorBuilder: (context, state) => AppErrorView(
      title: 'Halaman Tidak Ditemukan',
      message: state.error?.toString() ?? 'Rute tidak tersedia.',
      retryLabel: 'Kembali',
      onRetry: () => context.go(flavor.initialRoute),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

class _FoundationScreen extends StatelessWidget {
  const _FoundationScreen({
    required this.flavor,
    required this.subtitle,
    required this.badgeLabel,
  });

  final AppFlavor flavor;
  final String subtitle;
  final String badgeLabel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    gradient: AppColors.heroGradient,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Icon(
                    Icons.content_cut_rounded,
                    color: AppColors.primary,
                    size: 38,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  flavor.displayName,
                  style: AppTypography.display,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: AppTypography.body.copyWith(color: AppColors.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                AppStatusBadge(
                  label: badgeLabel,
                  tone: AppBadgeTone.primary,
                  showDot: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
