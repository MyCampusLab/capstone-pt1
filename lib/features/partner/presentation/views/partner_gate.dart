import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/access_denied_screen.dart';
import 'package:geges_smartbarber/features/auth/presentation/views/unified_auth_screen.dart';
import 'package:geges_smartbarber/features/partner/presentation/views/admin_dashboard_screen.dart';
import 'package:geges_smartbarber/features/partner_barberman/presentation/views/barberman_chair_console_screen.dart';
import 'package:geges_smartbarber/features/super_admin/presentation/views/super_admin_console_screen.dart';

/// Strict 3-role gate for the Partner B2B flavor.
class PartnerGate extends ConsumerWidget {
  const PartnerGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authAsync = ref.watch(authUserProvider);

    if (authAsync.isLoading && !authAsync.hasValue) {
      return Scaffold(
        backgroundColor: context.appBackground,
        body: const Center(child: AppLoadingIndicator()),
      );
    }

    final user = authAsync.valueOrNull;
    if (user == null) {
      return const UnifiedAuthScreen();
    }
    if (user.isSuspended || !user.role.isPartnerRole) {
      return const AccessDeniedScreen();
    }

    switch (user.role) {
      case UserRole.adminOwner:
      case UserRole.cashier:
        final tenantId = user.tenantId;
        if (tenantId == null || !isValidUuid(tenantId)) {
          return Scaffold(
            backgroundColor: context.appBackground,
            body: SafeArea(
              child: AppErrorView(
                title: 'Toko Belum Terhubung',
                message: 'Akun mitra belum terhubung ke toko. Hubungi Super Admin.',
                retryLabel: 'Keluar',
                onRetry: () => unawaited(ref.read(authActionProvider.notifier).signOut()),
              ),
            ),
          );
        }
        return const AdminDashboardScreen();
      case UserRole.barberman:
        final tenantId = user.tenantId;
        if (tenantId == null || !isValidUuid(tenantId)) {
          return Scaffold(
            backgroundColor: context.appBackground,
            body: SafeArea(
              child: AppErrorView(
                title: 'Toko Belum Terhubung',
                message: 'Akun kapster belum terhubung ke toko. Hubungi Pemilik Toko.',
                retryLabel: 'Keluar',
                onRetry: () => unawaited(ref.read(authActionProvider.notifier).signOut()),
              ),
            ),
          );
        }
        return const BarbermanChairConsoleScreen();
      case UserRole.superAdmin:
        return const SuperAdminConsoleScreen();
      case UserRole.customer:
        return const AccessDeniedScreen();
    }
  }
}
