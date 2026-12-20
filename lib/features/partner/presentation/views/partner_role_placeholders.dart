import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';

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
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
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
