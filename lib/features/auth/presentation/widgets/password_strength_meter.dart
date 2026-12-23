import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/features/auth/domain/password_validator.dart';

class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({
    required this.password,
    super.key,
  });

  final String password;

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox.shrink();

    final strength = PasswordValidator.evaluateStrength(password);
    final (label, color, fraction) = switch (strength) {
      PasswordStrength.weak => ('Lemah', AppColors.dangerText, 0.33),
      PasswordStrength.medium => ('Sedang', AppColors.warning, 0.66),
      PasswordStrength.strong => ('Kuat', AppColors.success, 1.0),
    };

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.microRadius),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 5,
              backgroundColor: context.appSurfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Kekuatan kata sandi: $label',
            style: AppTypography.helper.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
