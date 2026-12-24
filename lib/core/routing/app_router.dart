import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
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
import 'package:geges_smartbarber/features/partner/presentation/views/admin_dashboard_screen.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/partner_gate.dart';
import 'package:geges_smartbarber/features/partner_account/presentation/views/account_management_screen.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/views/barberman_chair_console_screen.dart';
import 'package:geges_smartbarber/features/partner_cancellations/presentation/views/cancellation_requests_screen.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/views/barber_management_screen.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/views/service_management_screen.dart';
import 'package:geges_smartbarber/features/partner_payments/presentation/views/payment_verification_screen.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/views/live_queue_screen.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/views/manual_booking_screen.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/views/sales_report_screen.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/views/barbershop_gallery_screen.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/views/barbershop_settings_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/partner_join_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/special_orders_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/tenant_order_detail_screen.dart';
import 'package:geges_smartbarber/features/partnership/presentation/views/tenant_registration_screen.dart';
import 'package:geges_smartbarber/features/payment/presentation/views/payment_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/app_rating_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/edit_profile_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/favorite_barbershops_screen.dart';
import 'package:geges_smartbarber/features/profile/presentation/views/profile_screen.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/views/super_admin_console_screen.dart';
import 'package:go_router/go_router.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

final RegExp _barbershopRoutePattern = RegExp(r'^/barbershops/[^/]+(/book)?$');
final RegExp _bookingDetailRoutePattern = RegExp(r'^/bookings/[^/]+$');
final RegExp _paymentRoutePattern = RegExp(r'^/payments/[^/]+$');
final RegExp _specialOrderDetailPattern = RegExp(r'^/special-orders/[^/]+$');

const Set<String> _cashierAllowedPaths = {
  AppRoutes.partnerAdmin,
  AppRoutes.partnerPayments,
  AppRoutes.partnerLiveQueue,
  AppRoutes.partnerCancellations,
  AppRoutes.partnerManualBooking,
  AppRoutes.partnerAccount,
};

const Set<String> _adminOwnerAllowedPaths = {
  ..._cashierAllowedPaths,
  AppRoutes.partnerBarbers,
  AppRoutes.partnerServices,
  AppRoutes.partnerSettings,
  AppRoutes.partnerGallery,
  AppRoutes.partnerSalesReport,
};

const Set<String> _barbermanAllowedPaths = {
  AppRoutes.partnerBarberman,
  AppRoutes.partnerAccount,
};

const Set<String> _superAdminAllowedPaths = {
  AppRoutes.partnerSuperAdmin,
  AppRoutes.partnerAccount,
};

String _canonicalPartnerHome(UserRole role) => switch (role) {
      UserRole.adminOwner || UserRole.cashier => AppRoutes.partnerAdmin,
      UserRole.barberman => AppRoutes.partnerBarberman,
      UserRole.superAdmin => AppRoutes.partnerSuperAdmin,
      UserRole.customer => AppRoutes.accessDenied,
    };

String? _redirectPartnerRole(UserRole role, String path) {
  if (path == AppRoutes.changePassword) return null;
  return switch (role) {
    UserRole.adminOwner =>
      _adminOwnerAllowedPaths.contains(path) ? null : AppRoutes.partnerAdmin,
    UserRole.cashier =>
      _cashierAllowedPaths.contains(path) ? null : AppRoutes.partnerAdmin,
    UserRole.barberman =>
      _barbermanAllowedPaths.contains(path) ? null : AppRoutes.partnerBarberman,
    UserRole.superAdmin =>
      _superAdminAllowedPaths.contains(path) ? null : AppRoutes.partnerSuperAdmin,
    UserRole.customer => AppRoutes.accessDenied,
  };
}

bool _isAllowedPartnerApplicantPath(String path) =>
    path == AppRoutes.specialOrders ||
    _specialOrderDetailPattern.hasMatch(path) ||
    path == AppRoutes.tenantRegistration;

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
  final isPartner = flavor.isPartner;
  final refreshNotifier = _RouterRefreshNotifier();
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  ref
    ..listen(authUserProvider, (_, __) => refreshNotifier.notify())
    ..listen(hasSeenOnboardingProvider, (_, __) => refreshNotifier.notify());

  Page<dynamic> page(
    GoRouterState state,
    Widget child, {
    bool fadeOnly = false,
  }) =>
      AppRouteTransitions.buildPage(
        key: state.pageKey,
        child: child,
        isPartner: isPartner,
        fadeOnly: fadeOnly,
      );

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.splash,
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
          return path == AppRoutes.splash ? null : AppRoutes.splash;
        }
        final allowedUnauth = path == AppRoutes.splash ||
            path == AppRoutes.onboarding ||
            path == AppRoutes.login ||
            path == AppRoutes.register ||
            (isPartner && path == AppRoutes.partnerJoin);
        if (allowedUnauth) return null;
        final seen = ref.read(hasSeenOnboardingProvider).valueOrNull ?? true;
        return seen ? AppRoutes.login : AppRoutes.onboarding;
      }

      if (user.isSuspended) {
        return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
      }

      if (!isPartner) {
        if (user.role != UserRole.customer) {
          return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
        }
        if (_isAllowedCustomerPath(path)) {
          return null;
        }
        return AppRoutes.home;
      }

      // Partner flavor lets applicant customers submit/track KYC while blocking all store consoles.
      if (!user.role.isPartnerRole) {
        if (_isAllowedPartnerApplicantPath(path)) return null;
        if (path == AppRoutes.register || path == AppRoutes.partnerJoin) {
          return AppRoutes.tenantRegistration;
        }
        return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
      }
      return _redirectPartnerRole(user.role, path);
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        pageBuilder: (_, state) =>
            page(state, const SplashScreen(), fadeOnly: true),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        pageBuilder: (_, state) =>
            page(state, const OnboardingScreen(), fadeOnly: true),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (_, state) =>
            page(state, const UnifiedAuthScreen(), fadeOnly: true),
      ),
      GoRoute(
        path: AppRoutes.register,
        pageBuilder: (_, state) => page(
          state,
          const UnifiedAuthScreen(initialMode: AuthMode.register),
          fadeOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.changePassword,
        pageBuilder: (_, state) => page(state, const ChangePasswordScreen()),
      ),
      GoRoute(
        path: AppRoutes.terms,
        pageBuilder: (_, state) => page(state, const TermsPage()),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        pageBuilder: (_, state) => page(state, const PrivacyPage()),
      ),
      GoRoute(
        path: AppRoutes.accessDenied,
        pageBuilder: (_, state) =>
            page(state, const AccessDeniedScreen(), fadeOnly: true),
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
        pageBuilder: (_, state) => page(
          state,
          BarbershopDetailScreen(tenantId: state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.bookingCreate,
        pageBuilder: (_, state) => page(
          state,
          AppointmentScreen(
            tenantId: state.pathParameters['id'] ?? '',
            initialStyleNote: state.uri.queryParameters['styleNote'],
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.payment,
        pageBuilder: (_, state) {
          final reservationId = state.pathParameters['reservationId'] ?? '';
          final extra = state.extra;
          final matched = extra is BookingResult &&
                  extra.reservationId == reservationId
              ? extra
              : null;
          return page(
            state,
            PaymentScreen(
              reservationId: reservationId,
              initialResult: matched,
            ),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.bookingDetail,
        pageBuilder: (_, state) => page(
          state,
          BookingDetailScreen(
            reservationId: state.pathParameters['id'] ?? '',
            focusQr: state.uri.queryParameters['focusQr'] == '1',
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.specialOrders,
        pageBuilder: (_, state) => page(state, const SpecialOrdersScreen()),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.specialOrderDetail,
        pageBuilder: (_, state) => page(
          state,
          TenantOrderDetailScreen(
            applicationId: state.pathParameters['id'] ?? '',
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.tenantRegistration,
        pageBuilder: (_, state) =>
            page(state, const TenantRegistrationScreen()),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.notifications,
        pageBuilder: (_, state) => page(state, const NotificationsScreen()),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.editProfile,
        pageBuilder: (_, state) => page(state, const EditProfileScreen()),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.favorites,
        pageBuilder: (_, state) =>
            page(state, const FavoriteBarbershopsScreen()),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.appRating,
        pageBuilder: (_, state) => page(state, const AppRatingScreen()),
      ),
      GoRoute(
        path: AppRoutes.partner,
        pageBuilder: (_, state) =>
            page(state, const PartnerGate(), fadeOnly: true),
      ),
      GoRoute(
        path: AppRoutes.partnerJoin,
        pageBuilder: (_, state) => page(state, const PartnerJoinScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerAdmin,
        pageBuilder: (_, state) => page(state, const AdminDashboardScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerPayments,
        pageBuilder: (_, state) => page(
          state,
          PaymentVerificationScreen(
            initialTabIndex:
                int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerLiveQueue,
        pageBuilder: (_, state) => page(state, const LiveQueueScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerCancellations,
        pageBuilder: (_, state) =>
            page(state, const CancellationRequestsScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerManualBooking,
        pageBuilder: (_, state) => page(
          state,
          ManualBookingScreen(
            openedFromLiveQueue: state.uri.queryParameters['from'] == 'live',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerBarbers,
        pageBuilder: (_, state) => page(state, const BarberManagementScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerServices,
        pageBuilder: (_, state) =>
            page(state, const ServiceManagementScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerSettings,
        pageBuilder: (_, state) =>
            page(state, const BarbershopSettingsScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerGallery,
        pageBuilder: (_, state) => page(state, const BarbershopGalleryScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerSalesReport,
        pageBuilder: (_, state) => page(state, const SalesReportScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerAccount,
        pageBuilder: (_, state) => page(state, const AccountManagementScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerBarberman,
        pageBuilder: (_, state) =>
            page(state, const BarbermanChairConsoleScreen()),
      ),
      GoRoute(
        path: AppRoutes.partnerSuperAdmin,
        pageBuilder: (_, state) =>
            page(state, const SuperAdminConsoleScreen()),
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
            isPartner
                ? _canonicalPartnerHome(currentUser.role)
                : AppRoutes.home,
          );
          return;
        }
        context.go(AppRoutes.splash);
      },
    ),
  );
  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });
  return router;
});
