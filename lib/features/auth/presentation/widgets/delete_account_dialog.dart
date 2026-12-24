import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';

Future<bool> showDeleteAccountDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeleteAccountDialog(ref: ref),
  );
  return deleted ?? false;
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.ref});

  final WidgetRef ref;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _isSubmitting = false;
  String? _errorText;

  bool get _isConfirmed => _confirmCtrl.text.trim().toUpperCase() == 'HAPUS';

  @override
  void dispose() {
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_isConfirmed || _isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    final ok = await widget.ref
        .read(authActionProvider.notifier)
        .deleteAccount(confirmation: _confirmCtrl.text.trim());
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final err = widget.ref.read(authActionProvider).errorMessage;
    setState(() {
      _isSubmitting = false;
      _errorText = err ?? 'Gagal menghapus akun. Silakan coba lagi.';
    });
    widget.ref.read(authActionProvider.notifier).clearMessages();
  }

  @override
  Widget build(BuildContext context) {
    return AppModalDialog(
      title: 'Hapus Akun Permanen?',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Tindakan ini tidak dapat dibatalkan. Profil, foto avatar, dan dokumen KYC milikmu akan dihapus permanen. Catatan transaksi toko yang sudah selesai tetap disimpan secara anonim tanpa nama atau nomor telepon pribadi.',
            style: AppTypography.body,
          ),
          const SizedBox(height: 12),
          const Text(
            'Ketik HAPUS untuk mengonfirmasi:',
            style: AppTypography.helper,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('delete_account_confirm_field'),
            controller: _confirmCtrl,
            enabled: !_isSubmitting,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            onChanged: (_) => setState(() => _errorText = null),
            decoration: const InputDecoration(
              hintText: 'HAPUS',
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              key: const Key('delete_account_error_text'),
              style: AppTypography.helper.copyWith(
                color: AppColors.dangerText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          key: const Key('delete_account_submit_btn'),
          onPressed: (_isConfirmed && !_isSubmitting) ? () => unawaited(_submit()) : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.dangerSolid,
            foregroundColor: AppColors.textPrimary,
            minimumSize: const Size(0, 44),
          ),
          child: _isSubmitting
              ? const AppLoadingIndicator.button()
              : const Text('Hapus Akun Permanen'),
        ),
      ],
    );
  }
}
