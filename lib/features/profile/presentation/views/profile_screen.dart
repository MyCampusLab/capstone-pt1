import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';
import 'package:geges_smartbarber/l10n/generated/app_localizations.dart';
import 'package:go_router/go_router.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: l10n?.profileSignOutTitle ?? 'Keluar dari Akun?',
        content: Text(
          l10n?.profileSignOutBody ??
              'Anda perlu masuk kembali untuk memantau antrean aktif dan membuat booking baru.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n?.btnCancel ?? 'Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerSolid,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 44),
            ),
            child: Text(l10n?.profileSignOutAction ?? 'Keluar'),
          ),
        ],
      ),
    );
    if ((confirmed ?? false) && context.mounted) {
      await ref.read(authActionProvider.notifier).signOut();
    }
  }

  Future<void> _pickLanguage(BuildContext context, WidgetRef ref, String currentCode) async {
    final l10n = AppLocalizations.of(context);
    final selected = await showAppBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n?.profileChooseLanguage ?? 'Pilih Bahasa',
              style: AppTypography.sectionTitle,
            ),
            const SizedBox(height: 12),
            ListTile(
              key: const Key('locale_option_id'),
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                side: BorderSide(
                  color: currentCode == 'id' ? AppColors.primary : AppColors.border,
                ),
              ),
              title: const Text('Bahasa Indonesia', style: AppTypography.cardTitle),
              trailing: currentCode == 'id'
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop('id'),
            ),
            const SizedBox(height: 10),
            ListTile(
              key: const Key('locale_option_en'),
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                side: BorderSide(
                  color: currentCode == 'en' ? AppColors.primary : AppColors.border,
                ),
              ),
              title: const Text('English', style: AppTypography.cardTitle),
              trailing: currentCode == 'en'
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop('en'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || selected == currentCode || !context.mounted) return;
    await ref.read(profileActionProvider.notifier).switchLocale(selected);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authUser = ref.watch(authUserProvider).valueOrNull;
    final profileData = ref.watch(customerProfileProvider).valueOrNull;
    final currentLocale = ref.watch(appLocaleProvider)?.languageCode ?? 'id';

    final displayName = profileData?.fullName ?? authUser?.fullName ?? 'Pelanggan';
    final displayEmail = profileData?.email ?? authUser?.email;
    final avatarUrl = profileData?.avatarUrl ?? authUser?.avatarUrl;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(l10n?.profile ?? 'Profil'),
        actions: [
          IconButton(
            key: const Key('profile_edit_gear_btn'),
            tooltip: l10n?.editProfile ?? 'Edit Profil',
            onPressed: () => unawaited(context.push(AppRoutes.editProfile)),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          key: const Key('profile_scroll_list'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            // Header card
            AppCard(
              highlighted: true,
              child: Row(
                children: [
                  ClipOval(
                    child: AppNetworkImage(
                      url: avatarUrl,
                      width: 64,
                      height: 64,
                      fallbackIcon: Icons.person_rounded,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppStatusBadge(
                          label: authUser?.role.displayLabel.toUpperCase() ?? 'PELANGGAN',
                          tone: AppBadgeTone.primary,
                          compact: true,
                          showDot: true,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.sectionTitle,
                        ),
                        if (displayEmail != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            displayEmail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.helper,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Partner registration promo card
            AppCard(
              key: const Key('profile_partner_promo_card'),
              onTap: () => unawaited(context.push(AppRoutes.tenantRegistration)),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    ),
                    child: const Icon(Icons.storefront_rounded, color: AppColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n?.profilePartnerPromoTitle ?? 'Daftarkan Barbershop Anda',
                          style: AppTypography.cardTitle,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n?.profilePartnerPromoDesc ??
                              'Digitalisasi antrean & QRIS toko Anda gratis sebagai mitra UMKM.',
                          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Menu card
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _ProfileMenuItem(
                    key: const Key('profile_menu_history'),
                    icon: Icons.receipt_long_outlined,
                    title: l10n?.profileMenuQueueHistory ?? 'Riwayat Antrean',
                    onTap: () => context.go(AppRoutes.bookings),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_partnership'),
                    icon: Icons.storefront_outlined,
                    title: l10n?.profileMenuPartnershipStatus ?? 'Status Kemitraan',
                    onTap: () => unawaited(context.push(AppRoutes.specialOrders)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_favorites'),
                    icon: Icons.favorite_outline_rounded,
                    title: l10n?.profileMenuFavoriteBarbershops ?? 'Barbershop Favorit',
                    onTap: () => unawaited(context.push(AppRoutes.favorites)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_language'),
                    icon: Icons.language_rounded,
                    title: l10n?.language ?? 'Bahasa',
                    trailingText: currentLocale.toUpperCase(),
                    onTap: () => unawaited(_pickLanguage(context, ref, currentLocale)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_password'),
                    icon: Icons.lock_outline_rounded,
                    title: l10n?.changePassword ?? 'Ganti Password',
                    onTap: () => unawaited(context.push(AppRoutes.changePassword)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_rating'),
                    icon: Icons.star_outline_rounded,
                    title: l10n?.appRating ?? 'Rating Aplikasi',
                    onTap: () => unawaited(context.push(AppRoutes.appRating)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_terms'),
                    icon: Icons.description_outlined,
                    title: l10n?.termsOfService ?? 'Syarat Layanan',
                    onTap: () => unawaited(context.push(AppRoutes.terms)),
                  ),
                  const Divider(color: AppColors.border, height: 1),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_privacy'),
                    icon: Icons.privacy_tip_outlined,
                    title: l10n?.termFooterPrivacy ?? 'Kebijakan Privasi',
                    onTap: () => unawaited(context.push(AppRoutes.privacy)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            OutlinedButton.icon(
              key: const Key('profile_sign_out_button'),
              onPressed: () => unawaited(_confirmSignOut(context, ref)),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.dangerText,
                side: BorderSide(color: AppColors.danger.withValues(alpha: 0.55)),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: Text(l10n?.profileSignOutAction ?? 'Keluar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileMenuItem extends StatelessWidget {
  const _ProfileMenuItem({
    required this.icon,
    required this.title,
    required this.onTap,
    super.key,
    this.trailingText,
  });

  final IconData icon;
  final String title;
  final String? trailingText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: AppTypography.body.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (trailingText != null) ...[
              Text(
                trailingText!,
                style: AppTypography.helper.copyWith(
                  color: AppColors.primaryLight,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
            ],
            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20),
          ],
        ),
      ),
    );
  }
}
