import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:go_router/go_router.dart';

class CustomerProfileTabPlaceholder extends ConsumerWidget {
  const CustomerProfileTabPlaceholder({super.key});

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Keluar dari Akun?',
        content: const Text(
          'Anda perlu masuk kembali untuk memantau antrean aktif dan membuat booking baru.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.background,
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Profil')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            AppCard(
              highlighted: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppStatusBadge(
                    label: user?.role.displayLabel.toUpperCase() ?? 'PELANGGAN',
                    tone: AppBadgeTone.primary,
                    showDot: true,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user?.fullName ?? 'Pelanggan',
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
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => unawaited(context.push(AppRoutes.terms)),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Syarat & Ketentuan'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => unawaited(context.push(AppRoutes.privacy)),
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('Kebijakan Privasi'),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const Key('profile_sign_out_button'),
              onPressed: () => unawaited(_confirmSignOut(context, ref)),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFF87171),
                side: BorderSide(color: AppColors.danger.withValues(alpha: 0.55)),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Keluar'),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomerStagePlaceholderScreen extends StatelessWidget {
  const CustomerStagePlaceholderScreen({
    required this.appBarTitle,
    required this.icon,
    required this.title,
    required this.message,
    super.key,
  });

  final String appBarTitle;
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(appBarTitle)),
      body: SafeArea(
        child: AppEmptyState(
          icon: icon,
          title: title,
          message: message,
          actionLabel: 'Kembali',
          onAction: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.home);
            }
          },
        ),
      ),
    );
  }
}
