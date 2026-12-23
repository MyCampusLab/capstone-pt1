import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';

class AppFileUploadCard extends StatelessWidget {
  const AppFileUploadCard({
    required this.label,
    required this.onTap,
    super.key,
    this.hint,
    this.fileName,
    this.isLocked = false,
    this.uploadProgress,
  });

  final String label;
  final String? hint;
  final String? fileName;
  final bool isLocked;
  final double? uploadProgress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hasFile = fileName != null && fileName!.trim().isNotEmpty;
    final borderColor = hasFile
        ? AppColors.success.withValues(alpha: 0.6)
        : (isLocked ? context.appBorder : AppColors.primary.withValues(alpha: 0.5));

    return Material(
      color: context.appSurface,
      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      child: InkWell(
        onTap: isLocked ? null : onTap,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: context.appSurfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                    ),
                    child: Icon(
                      isLocked
                          ? Icons.lock_outline_rounded
                          : (hasFile ? Icons.check_circle_outline_rounded : Icons.upload_file_rounded),
                      color: hasFile ? AppColors.success : AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: AppTypography.cardTitle.copyWith(fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(
                          hasFile ? fileName! : (hint ?? 'Ketuk untuk memilih berkas'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.helper,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (uploadProgress != null && uploadProgress!.isFinite) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.microRadius),
                  child: LinearProgressIndicator(
                    value: uploadProgress!.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: context.appSurfaceElevated,
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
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
