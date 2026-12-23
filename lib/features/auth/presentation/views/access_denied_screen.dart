import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/widgets/app_state_views.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';

class AccessDeniedScreen extends ConsumerWidget {
  const AccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final user = ref.watch(authUserProvider).valueOrNull;

    final String title;
    final String message;
    final String actionLabel;

    if (user?.isSuspended ?? false) {
      title = 'Akun Dinonaktifkan';
      message =
          'Akun Anda sedang disuspend oleh pengelola platform. Silakan keluar atau hubungi admin untuk bantuan.';
      actionLabel = 'Keluar & Ganti Akun';
    } else if (flavor == AppFlavor.customer) {
      title = 'Khusus Aplikasi Mitra';
      message =
          'Akun ini berstatus ${user?.role.displayLabel ?? 'Mitra'} dan hanya bisa digunakan pada aplikasi SmartBarber Partner.';
      actionLabel = 'Keluar & Ganti Akun';
    } else {
      title = 'Akses Dibatasi';
      message =
          'Akun pelanggan tidak dapat mengakses portal mitra. Silakan keluar dan masuk dengan akun mitra yang terdaftar.';
      actionLabel = 'Keluar & Ganti Akun Mitra';
    }

    return Scaffold(
      backgroundColor: context.appBackground,
      body: SafeArea(
        child: AppEmptyState(
          icon: Icons.lock_outline_rounded,
          iconColor: AppColors.danger,
          title: title,
          message: message,
          actionLabel: actionLabel,
          onAction: () => unawaited(ref.read(authActionProvider.notifier).signOut()),
        ),
      ),
    );
  }
}
