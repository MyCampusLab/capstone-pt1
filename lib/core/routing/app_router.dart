import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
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
import 'package:geges_smartbarber/features/partner/presentation/views/partner_role_placeholders.dart';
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
      path == AppRoutes.partnerBarberman ? null : AppRoutes.partnerBarberman,
    UserRole.superAdmin =>
      path == AppRoutes.partnerSuperAdmin ? null : AppRoutes.partnerSuperAdmin,
    UserRole.customer => AppRoutes.accessDenied,
  };
}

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
    initialLocation: flavor == AppFlavor.partner ? AppRoutes.partner : AppRoutes.splash,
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
          final loadingPath = flavor == AppFlavor.partner ? AppRoutes.partner : AppRoutes.splash;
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

      // Partner flavor strictly blocks customer accounts and enforces 3-role allowlists.
      if (!user.role.isPartnerRole) {
        return path == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;
      }
      return _redirectPartnerRole(user.role, path);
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
        builder: (_, __) => const PartnerGate(),
      ),
      GoRoute(
        path: AppRoutes.partnerAdmin,
        builder: (_, __) => const AdminDashboardScreen(),
      ),
      GoRoute(
        path: AppRoutes.partnerPayments,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Verifikasi Bayar',
          description:
              'Verifikasi QRIS dinamis, uang masuk belum cocok DompetKu, dan bukti transfer manual akan aktif pada Tahap 3.2.',
          ownerOnly: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerLiveQueue,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Antrean Live',
          description:
              'Papan antrean per kursi dan pemindai QR check-in H-10 akan aktif pada Tahap 3.3.',
          ownerOnly: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerCancellations,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Request Batal',
          description:
              'Pengelolaan pengajuan refund 10% dan unggah bukti pengembalian dana akan aktif pada Tahap 3.4.',
          ownerOnly: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerManualBooking,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Booking Manual',
          description:
              'Wizard walk-in 3 langkah cepat (target < 15 detik) akan aktif pada Tahap 3.3.',
          ownerOnly: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerBarbers,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Karyawan',
          description:
              'Manajemen kapster, jadwal libur, kecepatan kerja, dan tarif khusus akan aktif pada Tahap 3.5.',
          ownerOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerServices,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Layanan',
          description:
              'Pengaturan katalog layanan, tarif, dan kelas kerumitan Fuzzy akan aktif pada Tahap 3.5.',
          ownerOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerSettings,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Profil Toko',
          description:
              'Pengaturan jam buka, QRIS statis EMVCo, dan webhook DompetKu akan aktif pada Tahap 3.5.',
          ownerOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerGallery,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Galeri Album',
          description:
              'Pengelolaan foto galeri toko terkompresi ke Supabase Storage akan aktif pada Tahap 3.5.',
          ownerOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerSalesReport,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Laporan Kas',
          description:
              'Rekap omzet Tunai, QRIS, Transfer Manual, pengeluaran harian, dan laba bersih akan aktif pada Tahap 3.5.',
          ownerOnly: true,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerAccount,
        builder: (_, __) => const PartnerModuleComingSoonScreen(
          title: 'Akun Saya',
          description:
              'Edit profil akun mitra dan pengaturan keamanan kata sandi akan aktif pada Tahap 3.5.',
          ownerOnly: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.partnerBarberman,
        builder: (_, __) => const BarbermanChairPlaceholderScreen(),
      ),
      GoRoute(
        path: AppRoutes.partnerSuperAdmin,
        builder: (_, __) => const SuperAdminPlaceholderScreen(),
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
            flavor == AppFlavor.partner
                ? _canonicalPartnerHome(currentUser.role)
                : AppRoutes.home,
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
