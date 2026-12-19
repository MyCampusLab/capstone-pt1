import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/access_denied_screen.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/change_password_screen.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/onboarding_screen.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/splash_screen.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/unified_auth_screen.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/presentation/views/appointment_screen.dart';
import 'package:geges_smartbarber/features/bookings/presentation/views/booking_detail_screen.dart';
import 'package:geges_smartbarber/features/bookings/presentation/views/my_bookings_screen.dart';
import 'package:geges_smartbarber/features/customer/presentation/views/barbershop_detail_screen.dart';
import 'package:geges_smartbarber/features/customer/presentation/views/customer_shell_screen.dart';
import 'package:geges_smartbarber/features/customer/presentation/views/home_screen.dart';
import 'package:geges_smartbarber/features/legal/presentation/views/privacy_page.dart';
import 'package:geges_smartbarber/features/legal/presentation/views/terms_page.dart';
import 'package:geges_smartbarber/features/notifications/presentation/views/notifications_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/special_orders_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/tenant_order_detail_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/tenant_registration_screen.dart';
import 'package:geges_smartbarber/features/payment/presentation/views/payment_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/app_rating_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/edit_profile_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/favorite_barbershops_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/profile_screen.dart';
import 'package:go_router/go_router.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

final RegExp _barbershopRoutePattern = RegExp(r'^/barbershops/[^/]+(/book)?$');
final RegExp _bookingDetailRoutePattern = RegExp(r'^/bookings/[^/]+$');
final RegExp _paymentRoutePattern = RegExp(r'^/payments/[^/]+$');
final RegExp _specialOrderDetailPattern = RegExp(r'^/special-orders/[^/]+$');

bool _isAllowedCustomerPath(String path) =>
    path == AppRoutes.home ||
    path == AppRoutes.bookings ||
    _bookingDetailRoutePattern.hasMatch(path) ||
    _paymentRoutePattern.hasMatch(path) ||
    path == AppRoutes.profile ||
    path == AppRoutes.editProfile ||
    path == AppRoutes.favorites ||
    path == AppRoutes.appRating ||
    _barbershopRoutePattern.hasMatch(path) ||
    path == AppRoutes.notifications ||
    path == AppRoutes.specialOrders ||
    _specialOrderDetailPattern.hasMatch(path) ||
    path == AppRoutes.tenantRegistration ||
    path == AppRoutes.changePassword;

final appRouterProvider = Provider<GoRouter>((ref) {
  final flavor = ref.watch(appFlavorProvider);
  final refreshNotifier = _RouterRefreshNotifier();
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  ref
    ..listen(authUserProvider, (_, __) => refreshNotifier.notify())
    ..listen(hasSeenOnboardingProvider, (_, __) => refreshNotifier.notify());

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: flavor == AppFlavor.partner ? AppRoutes.login : AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final path = state.uri.path;
      if (path == AppRoutes.terms || path == AppRoutes.privacy) {
        return null;
      }

      final authAsync = ref.read(authUserProvider);
      final user = authAsync.valueOrNull;

      if (user == null) {
        if (authAsync.isLoading) {
          final loadingPath = flavor == AppFlavor.partner ? AppRoutes.login : AppRoutes.splash;
          return path == loadingPath ? null : loadingPath;
        }
        if (flavor == AppFlavor.partner) {
          return path == AppRoutes.login ? null : AppRoutes.login;
        }
        final allowedUnauth = path == AppRoutes.splash ||
            path == AppRoutes.onboarding ||
            path == AppRoutes.login ||
            path == AppRoutes.register;
        if (allowedUnauth) return null;
        final seen = ref.read(hasSeenOnboardingProvider).valueOrNull ?? true;
        return seen ? AppRoutes.login : AppRoutes.onboarding;
      }

      if (user.isSuspended) {
        return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
      }

      if (flavor == AppFlavor.customer) {
        if (user.role != UserRole.customer) {
          return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
        }
        if (_isAllowedCustomerPath(path)) {
          return null;
        }
        return AppRoutes.home;
      }

      // Partner flavor strictly blocks customer accounts.
      if (!user.role.isPartnerRole) {
        return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
      }
      if (path == AppRoutes.partner ||
          path.startsWith('${AppRoutes.partner}/') ||
          path == AppRoutes.changePassword) {
        return null;
      }
      return AppRoutes.partner;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (_, __) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, __) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, __) => const UnifiedAuthScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, __) => const UnifiedAuthScreen(initialMode: AuthMode.register),
      ),
      GoRoute(
        path: AppRoutes.changePassword,
        builder: (_, __) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.terms,
        builder: (_, __) => const TermsPage(),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        builder: (_, __) => const PrivacyPage(),
      ),
      GoRoute(
        path: AppRoutes.accessDenied,
        builder: (_, __) => const AccessDeniedScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, __, navigationShell) =>
            CustomerShellScreen(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (_, __) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.bookings,
                builder: (_, __) => const MyBookingsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.profile,
                builder: (_, __) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.barbershopDetail,
        builder: (_, state) => BarbershopDetailScreen(
          tenantId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.bookingCreate,
        builder: (_, state) => AppointmentScreen(
          tenantId: state.pathParameters['id'] ?? '',
          initialStyleNote: state.uri.queryParameters['styleNote'],
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.payment,
        builder: (_, state) {
          final reservationId = state.pathParameters['reservationId'] ?? '';
          final extra = state.extra;
          final matched =
              extra is BookingResult && extra.reservationId == reservationId ? extra : null;
          return PaymentScreen(
            reservationId: reservationId,
            initialResult: matched,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.bookingDetail,
        builder: (_, state) => BookingDetailScreen(
          reservationId: state.pathParameters['id'] ?? '',
          focusQr: state.uri.queryParameters['focusQr'] == '1',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.specialOrders,
        builder: (_, __) => const SpecialOrdersScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.specialOrderDetail,
        builder: (_, state) => TenantOrderDetailScreen(
          applicationId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.tenantRegistration,
        builder: (_, __) => const TenantRegistrationScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.notifications,
        builder: (_, __) => const NotificationsScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.editProfile,
        builder: (_, __) => const EditProfileScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.favorites,
        builder: (_, __) => const FavoriteBarbershopsScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.appRating,
        builder: (_, __) => const AppRatingScreen(),
      ),
      GoRoute(
        path: AppRoutes.partner,
        builder: (_, __) => const _AuthenticatedPlaceholder(flavor: AppFlavor.partner),
      ),
    ],
    errorBuilder: (context, state) => AppErrorView(
      title: 'Halaman Tidak Ditemukan',
      message: 'Rute yang diminta tidak tersedia.',
      retryLabel: 'Kembali',
      onRetry: () {
        final currentUser = ref.read(authUserProvider).valueOrNull;
        if (currentUser != null && !currentUser.isSuspended) {
          context.go(
            flavor == AppFlavor.partner ? AppRoutes.partner : AppRoutes.home,
          );
          return;
        }
        context.go(
          flavor == AppFlavor.partner ? AppRoutes.login : AppRoutes.splash,
        );
      },
    ),
  );
  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });
  return router;
});

class _AuthenticatedPlaceholder extends ConsumerWidget {
  const _AuthenticatedPlaceholder({required this.flavor});

  final AppFlavor flavor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(flavor.displayName),
        actions: [
          IconButton(
            tooltip: 'Keluar',
            onPressed: () => unawaited(ref.read(authActionProvider.notifier).signOut()),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppStatusBadge(
                      label: user?.role.displayLabel.toUpperCase() ?? 'USER',
                      tone: AppBadgeTone.primary,
                      showDot: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      user?.fullName ?? 'Pengguna',
                      style: AppTypography.display,
                    ),
                    if (user?.email != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        user!.email!,
                        style: AppTypography.body.copyWith(color: AppColors.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => unawaited(context.push(AppRoutes.changePassword)),
                icon: const Icon(Icons.lock_outline_rounded),
                label: const Text('Ganti Password'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
