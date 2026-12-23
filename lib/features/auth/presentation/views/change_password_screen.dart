import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/password_validator.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/password_strength_meter.dart';
import 'package:go_router/go_router.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _newController.addListener(_onNewPasswordChange);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(authActionProvider.notifier).clearMessages();
    });
  }

  void _onNewPasswordChange() {
    if (mounted) setState(() {});
  }

  Future<void> _submit() async {
    if (ref.read(authActionProvider).isLoading) return;
    ref.read(authActionProvider.notifier).clearMessages();
    final err = PasswordValidator.validateChangePassword(
      currentPassword: _currentController.text,
      newPassword: _newController.text,
      confirmPassword: _confirmController.text,
    );
    if (err != null) {
      setState(() => _localError = err);
      return;
    }
    setState(() => _localError = null);

    final ok = await ref.read(authActionProvider.notifier).changePassword(
          currentPassword: _currentController.text,
          newPassword: _newController.text,
        );
    if (!mounted || !ok) return;

    _currentController.clear();
    _newController.clear();
    _confirmController.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kata sandi berhasil diperbarui.')),
    );
    if (context.canPop()) {
      context.pop();
    }
  }

  @override
  void dispose() {
    _newController
      ..removeListener(_onNewPasswordChange)
      ..dispose();
    _currentController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actionState = ref.watch(authActionProvider);
    final errorText = _localError ?? actionState.errorMessage;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Ganti Password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppCard(
                highlighted: true,
                radius: AppTheme.bannerRadius,
                child: Row(
                  children: [
                    Icon(Icons.shield_outlined, color: AppColors.primary),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Gunakan minimal 6 karakter dan kombinasikan huruf besar, kecil, serta angka untuk keamanan akun Anda.',
                        style: AppTypography.body,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (errorText != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                    border: Border.all(
                      color: const Color(0xFFF87171).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    errorText,
                    style: AppTypography.helper.copyWith(
                      color: const Color(0xFFF87171),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                key: const Key('cp_current_field'),
                controller: _currentController,
                obscureText: _obscureCurrent,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: 'Kata sandi lama',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscureCurrent ? 'Tampilkan' : 'Sembunyikan',
                    onPressed: () => setState(() => _obscureCurrent = !_obscureCurrent),
                    icon: Icon(
                      _obscureCurrent
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cp_new_field'),
                controller: _newController,
                obscureText: _obscureNew,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: 'Kata sandi baru',
                  prefixIcon: const Icon(Icons.key_outlined),
                  suffixIcon: IconButton(
                    tooltip: _obscureNew ? 'Tampilkan' : 'Sembunyikan',
                    onPressed: () => setState(() => _obscureNew = !_obscureNew),
                    icon: Icon(
                      _obscureNew
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              PasswordStrengthMeter(password: _newController.text),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cp_confirm_field'),
                controller: _confirmController,
                obscureText: _obscureConfirm,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_submit()),
                decoration: InputDecoration(
                  hintText: 'Konfirmasi kata sandi baru',
                  prefixIcon: const Icon(Icons.lock_reset_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscureConfirm ? 'Tampilkan' : 'Sembunyikan',
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                    icon: Icon(
                      _obscureConfirm
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  key: const Key('cp_submit_button'),
                  onPressed: actionState.isLoading ? null : () => unawaited(_submit()),
                  child: actionState.isLoading
                      ? const AppLoadingIndicator.button()
                      : const Text('UPDATE PASSWORD'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
