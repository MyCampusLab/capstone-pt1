import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_flavor.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/domain/password_validator.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/password_strength_meter.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';
import 'package:go_router/go_router.dart';

enum AuthMode { login, register }

class UnifiedAuthScreen extends ConsumerStatefulWidget {
  const UnifiedAuthScreen({
    super.key,
    this.initialMode = AuthMode.login,
  });

  final AuthMode initialMode;

  @override
  ConsumerState<UnifiedAuthScreen> createState() => _UnifiedAuthScreenState();
}

class _UnifiedAuthScreenState extends ConsumerState<UnifiedAuthScreen> {
  late AuthMode _mode;
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _localError;

  late final TapGestureRecognizer _termsTap;
  late final TapGestureRecognizer _privacyTap;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _nameFocus.addListener(_onFocusChange);
    _emailFocus.addListener(_onFocusChange);
    _passwordFocus.addListener(_onFocusChange);
    _confirmFocus.addListener(_onFocusChange);
    _passwordController.addListener(_onPasswordChange);
    _termsTap = TapGestureRecognizer()..onTap = () => unawaited(context.push(AppRoutes.terms));
    _privacyTap = TapGestureRecognizer()..onTap = () => unawaited(context.push(AppRoutes.privacy));
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  void _onPasswordChange() {
    if (mounted) setState(() {});
  }

  void _switchMode(AuthMode mode) {
    if (_mode == mode || ref.read(authActionProvider).isLoading) return;
    ref.read(authActionProvider.notifier).clearMessages();
    setState(() {
      _mode = mode;
      _localError = null;
    });
  }

  Future<void> _submit() async {
    if (ref.read(authActionProvider).isLoading) return;
    ref.read(authActionProvider.notifier).clearMessages();
    final email = _emailController.text;
    final password = _passwordController.text;

    if (_mode == AuthMode.login) {
      final err = PasswordValidator.validateLogin(email: email, password: password);
      if (err != null) {
        setState(() => _localError = err);
        return;
      }
      setState(() => _localError = null);
      await ref.read(authActionProvider.notifier).signIn(email: email, password: password);
      return;
    }

    final fullName = _nameController.text;
    final confirm = _confirmController.text;
    final err = PasswordValidator.validateRegister(
      fullName: fullName,
      email: email,
      password: password,
      confirmPassword: confirm,
    );
    if (err != null) {
      setState(() => _localError = err);
      return;
    }
    setState(() => _localError = null);
    await ref.read(authActionProvider.notifier).signUp(
          fullName: fullName,
          email: email,
          password: password,
        );
  }

  Future<void> _showForgotPasswordDialog() async {
    final target = await showDialog<String>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(initialEmail: _emailController.text.trim()),
    );
    if (!mounted || target == null || target.isEmpty) return;
    await ref.read(authActionProvider.notifier).sendPasswordReset(email: target);
  }

  @override
  void dispose() {
    _nameFocus
      ..removeListener(_onFocusChange)
      ..dispose();
    _emailFocus
      ..removeListener(_onFocusChange)
      ..dispose();
    _passwordFocus
      ..removeListener(_onFocusChange)
      ..dispose();
    _confirmFocus
      ..removeListener(_onFocusChange)
      ..dispose();
    _passwordController
      ..removeListener(_onPasswordChange)
      ..dispose();
    _nameController.dispose();
    _emailController.dispose();
    _confirmController.dispose();
    _termsTap.dispose();
    _privacyTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flavor = ref.watch(appFlavorProvider);
    final isPartner = flavor == AppFlavor.partner;
    final effectiveMode = _mode;
    final actionState = ref.watch(authActionProvider);
    final l10n = AppLocalizations.of(context)!;
    final errorText = _localError ?? actionState.errorMessage;
    final infoText = actionState.infoMessage;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isPartner && effectiveMode == AuthMode.register) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: actionState.isLoading
                        ? null
                        : () {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go(AppRoutes.partnerJoin);
                            }
                          },
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Kembali'),
                  ),
                ),
                const SizedBox(height: 4),
              ] else
                const SizedBox(height: 16),
              Center(
                child: Motion3dTilt(
                  isPartner: isPartner,
                  maxTilt: 0.16,
                  child: BrandLogoMark(
                    isPartner: isPartner,
                    size: 86,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: AppMotion.reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                switchInCurve: AppMotion.customerCurve,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.08),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey<String>(
                    '${isPartner ? 'partner' : 'customer'}_${effectiveMode.name}',
                  ),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isPartner
                          ? (effectiveMode == AuthMode.register
                              ? 'Daftar Akun Calon Mitra'
                              : 'Masuk Akun Mitra')
                          : (effectiveMode == AuthMode.login
                              ? 'Masuk ke Geges'
                              : 'Buat Akun Geges'),
                      textAlign: TextAlign.center,
                      style: isPartner
                          ? AppTypography.partnerDisplay
                          : AppTypography.display,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isPartner
                          ? (effectiveMode == AuthMode.register
                              ? 'Buat akun dulu untuk mengisi formulir barbershop dan mengunggah dokumen kemitraan.'
                              : 'Khusus pemilik barbershop, kasir, kapster, dan admin.')
                          : (effectiveMode == AuthMode.login
                              ? 'Pesan kursi dan pantau antrean langsung dari HP.'
                              : 'Daftar gratis untuk pesan antrean tanpa tunggu lama.'),
                      textAlign: TextAlign.center,
                      style:
                          AppTypography.body.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (!isPartner) ...[
                _ModeTabs(
                  mode: effectiveMode,
                  onChanged: _switchMode,
                ),
                const SizedBox(height: 20),
              ],
              if (errorText != null) ...[
                _StatusBanner(
                  message: errorText,
                  isError: true,
                ),
                const SizedBox(height: 16),
              ],
              if (infoText != null) ...[
                _StatusBanner(
                  message: infoText,
                  isError: false,
                ),
                const SizedBox(height: 16),
              ],
              if (effectiveMode == AuthMode.register) ...[
                _FocusedField(
                  isFocused: _nameFocus.hasFocus,
                  child: TextField(
                    key: const Key('auth_name_field'),
                    controller: _nameController,
                    focusNode: _nameFocus,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      hintText: 'Nama lengkap',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _FocusedField(
                isFocused: _emailFocus.hasFocus,
                child: TextField(
                  key: const Key('auth_email_field'),
                  controller: _emailController,
                  focusNode: _emailFocus,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'Email',
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _FocusedField(
                isFocused: _passwordFocus.hasFocus,
                child: TextField(
                  key: const Key('auth_password_field'),
                  controller: _passwordController,
                  focusNode: _passwordFocus,
                  obscureText: _obscurePassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: effectiveMode == AuthMode.login
                      ? const [AutofillHints.password]
                      : const [AutofillHints.newPassword],
                  textInputAction: effectiveMode == AuthMode.login
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: (_) {
                    if (effectiveMode == AuthMode.login) {
                      unawaited(_submit());
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Kata sandi',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword ? 'Tampilkan' : 'Sembunyikan',
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
              ),
              if (effectiveMode == AuthMode.register) ...[
                PasswordStrengthMeter(password: _passwordController.text),
                const SizedBox(height: 12),
                _FocusedField(
                  isFocused: _confirmFocus.hasFocus,
                  child: TextField(
                    key: const Key('auth_confirm_field'),
                    controller: _confirmController,
                    focusNode: _confirmFocus,
                    obscureText: _obscureConfirm,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => unawaited(_submit()),
                    decoration: InputDecoration(
                      hintText: 'Konfirmasi kata sandi',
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
                ),
              ],
              if (effectiveMode == AuthMode.login)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: actionState.isLoading
                        ? null
                        : () => unawaited(_showForgotPasswordDialog()),
                    child: const Text('Lupa Kata Sandi?'),
                  ),
                )
              else
                const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  key: const Key('auth_submit_button'),
                  onPressed: actionState.isLoading ? null : () => unawaited(_submit()),
                  child: actionState.isLoading
                      ? const AppLoadingIndicator.button()
                      : Text(
                          effectiveMode == AuthMode.login
                              ? 'Masuk'
                              : (isPartner ? 'Buat Akun & Lanjut' : 'Daftar Akun'),
                        ),
                ),
              ),
              if (!isPartner) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(child: Divider(color: context.appBorder)),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'atau lanjutkan dengan',
                        style: AppTypography.helper,
                      ),
                    ),
                    Expanded(child: Divider(color: context.appBorder)),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 52,
                  child: OutlinedButton.icon(
                    key: const Key('auth_google_button'),
                    onPressed: actionState.isLoading
                        ? null
                        : () {
                            setState(() => _localError = null);
                            unawaited(
                              ref.read(authActionProvider.notifier).signInWithGoogle(),
                            );
                          },
                    icon: const GoogleMarkIcon(),
                    label: const Text('Lanjutkan dengan Google'),
                  ),
                ),
                const SizedBox(height: 24),
                Text.rich(
                  TextSpan(
                    style: AppTypography.helper,
                    children: [
                      TextSpan(text: l10n.termFooterPre),
                      TextSpan(
                        text: l10n.termFooterService,
                        recognizer: _termsTap,
                        style: const TextStyle(
                          color: AppColors.primaryLight,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      TextSpan(text: l10n.termFooterAnd),
                      TextSpan(
                        text: l10n.termFooterPrivacy,
                        recognizer: _privacyTap,
                        style: const TextStyle(
                          color: AppColors.primaryLight,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ] else if (effectiveMode == AuthMode.register) ...[
                const SizedBox(height: 20),
                Text.rich(
                  TextSpan(
                    style: AppTypography.helper,
                    children: [
                      TextSpan(text: l10n.termFooterPre),
                      TextSpan(
                        text: l10n.termFooterService,
                        recognizer: _termsTap,
                        style: const TextStyle(
                          color: AppColors.primaryLight,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      TextSpan(text: l10n.termFooterAnd),
                      TextSpan(
                        text: l10n.termFooterPrivacy,
                        recognizer: _privacyTap,
                        style: const TextStyle(
                          color: AppColors.primaryLight,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('partner_register_back_login_btn'),
                  onPressed: actionState.isLoading
                      ? null
                      : () => context.go(AppRoutes.login),
                  child: const Text('Sudah punya akun? Masuk'),
                ),
              ] else ...[
                const SizedBox(height: 20),
                AppCard(
                  key: const Key('partner_join_card'),
                  radius: AppTheme.bannerRadius,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Punya barbershop sendiri?',
                        style: AppTypography.cardTitle,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Daftarkan tokomu untuk antrean cerdas, kasir cepat, dan QRIS 0% biaya gateway.',
                        style: AppTypography.helper,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const Key('partner_join_cta_button'),
                        onPressed: () =>
                            unawaited(context.push(AppRoutes.partnerJoin)),
                        icon: const Icon(Icons.storefront_outlined, size: 18),
                        label: const Text('Gabung Jadi Mitra Geges'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppModalDialog(
      title: 'Reset Kata Sandi',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Masukkan email akun untuk menerima tautan reset kata sandi.',
            style: AppTypography.body,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              hintText: 'nama@email.com',
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () {
            final target = _controller.text.trim();
            if (!PasswordValidator.isValidEmail(target)) {
              setState(() => _error = 'Format email tidak valid.');
              return;
            }
            Navigator.of(context).pop(target);
          },
          child: const Text('Kirim'),
        ),
      ],
    );
  }
}

class _ModeTabs extends StatelessWidget {
  const _ModeTabs({
    required this.mode,
    required this.onChanged,
  });

  final AuthMode mode;
  final ValueChanged<AuthMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(String label, AuthMode target, Key key) {
      final selected = mode == target;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            child: InkWell(
              key: key,
              onTap: () => onChanged(target),
              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppTypography.cta.copyWith(
                    fontSize: 14,
                    color: selected ? context.appOnAccent : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        border: Border.all(color: context.appBorder),
      ),
      child: Row(
        children: [
          tab('Masuk', AuthMode.login, const Key('auth_tab_login')),
          tab('Daftar', AuthMode.register, const Key('auth_tab_register')),
        ],
      ),
    );
  }
}

class _FocusedField extends StatelessWidget {
  const _FocusedField({
    required this.isFocused,
    required this.child,
  });

  final bool isFocused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        boxShadow: isFocused
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  blurRadius: 10,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppColors.dangerText : AppColors.success;
    final bg = (isError ? AppColors.danger : AppColors.success).withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.helper.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
