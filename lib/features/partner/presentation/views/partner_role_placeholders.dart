import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:go_router/go_router.dart';

const Color _dangerConfirmBg = Color(0xFFB91C1C);

Future<void> showPartnerSignOutDialog(BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Keluar dari Portal Mitra?',
      content: const Text(
        'Anda perlu masuk kembali untuk memantau antrean dan mengelola operasional toko.',
        style: AppTypography.body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('partner_logout_confirm_btn'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: _dangerConfirmBg,
            foregroundColor: AppColors.textPrimary,
            minimumSize: const Size(0, 48),
          ),
          child: const Text('Keluar'),
        ),
      ],
    ),
  );
  if ((confirmed ?? false) && context.mounted) {
    await ref.read(authActionProvider.notifier).signOut();
  }
}

class BarbermanChairPlaceholderScreen extends ConsumerWidget {
  const BarbermanChairPlaceholderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Konsol Kursi Kapster'),
        actions: [
          IconButton(
            key: const Key('barberman_logout_btn'),
            tooltip: 'Keluar',
            onPressed: () => unawaited(showPartnerSignOutDialog(context, ref)),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            AppCard(
              highlighted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppStatusBadge(
                    label: 'KAPSTER',
                    tone: AppBadgeTone.primary,
                    showDot: true,
                  ),
                  const SizedBox(height: 12),
                  Text(user?.fullName ?? 'Kapster', style: AppTypography.display),
                  if (user?.email != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      user!.email!,
                      style: AppTypography.body.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    'Konsol khusus kursi kapster dengan stopwatch layanan dan toggle shift akan aktif pada Tahap 3.6.',
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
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
    );
  }
}

class SuperAdminPlaceholderScreen extends ConsumerWidget {
  const SuperAdminPlaceholderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('SMARTBARBER ECOSYSTEM'),
        actions: [
          IconButton(
            key: const Key('super_admin_logout_btn'),
            tooltip: 'Keluar',
            onPressed: () => unawaited(showPartnerSignOutDialog(context, ref)),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            AppCard(
              highlighted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppStatusBadge(
                    label: 'SUPER ADMIN',
                    tone: AppBadgeTone.info,
                    showDot: true,
                  ),
                  const SizedBox(height: 12),
                  Text(user?.fullName ?? 'Super Admin', style: AppTypography.display),
                  if (user?.email != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      user!.email!,
                      style: AppTypography.body.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    'Panel Onboarding Mitra, Pengawasan Tenant, dan Lab Skripsi CSV Hub akan aktif pada Tahap 3.7.',
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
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
    );
  }
}

class PartnerModuleComingSoonScreen extends StatelessWidget {
  const PartnerModuleComingSoonScreen({
    required this.title,
    required this.description,
    required this.ownerOnly,
    super.key,
  });

  final String title;
  final String description;
  final bool ownerOnly;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppStatusBadge(
                  label: ownerOnly ? 'KHUSUS PEMILIK' : 'OPERASIONAL MITRA',
                  tone: ownerOnly ? AppBadgeTone.primary : AppBadgeTone.info,
                ),
                const SizedBox(height: 16),
                AppEmptyState(
                  icon: Icons.construction_rounded,
                  title: title,
                  message: description,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
