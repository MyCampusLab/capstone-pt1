import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_state_views.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:go_router/go_router.dart';

class AccessDeniedScreen extends ConsumerWidget {
  const AccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final user = ref.watch(authUserProvider).valueOrNull;

    if (user?.isSuspended ?? false) {
      return Scaffold(
        backgroundColor: context.appBackground,
        body: SafeArea(
          child: AppEmptyState(
            icon: Icons.lock_outline_rounded,
            iconColor: AppColors.danger,
            title: 'Akun Dinonaktifkan',
            message:
                'Akun kamu sedang disuspend oleh pengelola platform. Silakan keluar atau hubungi admin untuk bantuan.',
            actionLabel: 'Keluar & Ganti Akun',
            onAction: () =>
                unawaited(ref.read(authActionProvider.notifier).signOut()),
          ),
        ),
      );
    }

    if (flavor == AppFlavor.customer) {
      return Scaffold(
        backgroundColor: context.appBackground,
        body: SafeArea(
          child: AppEmptyState(
            icon: Icons.lock_outline_rounded,
            iconColor: AppColors.danger,
            title: 'Khusus Aplikasi Mitra',
            message:
                'Akun ini berstatus ${user?.role.displayLabel ?? 'Mitra'} dan hanya bisa digunakan pada aplikasi SmartBarber Partner.',
            actionLabel: 'Keluar & Ganti Akun',
            onAction: () =>
                unawaited(ref.read(authActionProvider.notifier).signOut()),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.appBackground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      color: AppColors.danger,
                      size: 32,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Akses Dibatasi',
                  textAlign: TextAlign.center,
                  style: AppTypography.sectionTitle,
                ),
                const SizedBox(height: 8),
                Text(
                  'Akun ini belum berstatus mitra aktif. Jika kamu pemilik barbershop, ajukan kemitraan atau pantau status pengajuanmu di sini.',
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(color: AppColors.textMuted),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  key: const Key('access_denied_partner_apply_btn'),
                  onPressed: () => context.go(AppRoutes.specialOrders),
                  icon: const Icon(Icons.storefront_outlined, size: 18),
                  label: const Text('Ajukan Kemitraan / Cek Status'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('access_denied_signout_btn'),
                  onPressed: () =>
                      unawaited(ref.read(authActionProvider.notifier).signOut()),
                  child: const Text('Keluar & Ganti Akun Mitra'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
