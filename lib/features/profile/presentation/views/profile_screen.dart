import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/widgets/delete_account_dialog.dart';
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
              'Kamu perlu masuk kembali untuk memantau antrean aktif dan membuat booking baru.',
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
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                Navigator.of(sheetContext).pop('id');
              },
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
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                Navigator.of(sheetContext).pop('en');
              },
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
      backgroundColor: context.appBackground,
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
            // Clean user header card (tappable to Edit Profile, no redundant role badge)
            TactileScale(
              enableHaptics: true,
              child: Semantics(
                button: true,
                hint: l10n?.profileEditHint ?? 'Buka Edit Profil',
                child: AppCard(
                highlighted: true,
                onTap: () => unawaited(context.push(AppRoutes.editProfile)),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                      child: ClipOval(
                        child: AppNetworkImage(
                          url: avatarUrl,
                          width: 60,
                          height: 60,
                          fallbackIcon: Icons.person_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                  ],
                ),
              ),
              ),
            ),
            const SizedBox(height: 16),

            // Left-accent partner registration card (no generic 44x44 icon box)
            TactileScale(
              enableHaptics: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                child: Material(
                  key: const Key('profile_partner_promo_card'),
                  color: context.appSurface,
                  child: InkWell(
                    onTap: () => unawaited(context.push(AppRoutes.tenantRegistration)),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                      decoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: AppColors.primary, width: 3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.storefront_outlined,
                                      size: 18,
                                      color: AppColors.primaryLight,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        l10n?.profilePartnerPromoTitle ??
                                            'Daftarkan Barbershop Kamu',
                                        style: AppTypography.cardTitle,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  l10n?.profilePartnerPromoDesc ??
                                      'Digitalisasi antrean & QRIS tokomu gratis sebagai mitra UMKM.',
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.primaryLight,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Group 1: Aktivitas
            _SectionLabel(text: l10n?.profileSectionActivity ?? 'Aktivitas'),
            const SizedBox(height: 8),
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
                  Divider(color: context.appBorder, height: 1, indent: 50),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_favorites'),
                    icon: Icons.favorite_outline_rounded,
                    title: l10n?.profileMenuFavoriteBarbershops ?? 'Barbershop Favorit',
                    onTap: () => unawaited(context.push(AppRoutes.favorites)),
                  ),
                  Divider(color: context.appBorder, height: 1, indent: 50),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_partnership'),
                    icon: Icons.storefront_outlined,
                    title: l10n?.profileMenuPartnershipStatus ?? 'Status Kemitraan',
                    onTap: () => unawaited(context.push(AppRoutes.specialOrders)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Group 2: Preferensi & Akun
            _SectionLabel(text: l10n?.profileSectionPreferences ?? 'Preferensi & Akun'),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _ProfileMenuItem(
                    key: const Key('profile_menu_language'),
                    icon: Icons.language_rounded,
                    title: l10n?.language ?? 'Bahasa',
                    trailingText: currentLocale.toUpperCase(),
                    onTap: () => unawaited(_pickLanguage(context, ref, currentLocale)),
                  ),
                  Divider(color: context.appBorder, height: 1, indent: 50),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_password'),
                    icon: Icons.lock_outline_rounded,
                    title: l10n?.changePassword ?? 'Ganti Password',
                    onTap: () => unawaited(context.push(AppRoutes.changePassword)),
                  ),
                  Divider(color: context.appBorder, height: 1, indent: 50),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_delete_account'),
                    icon: Icons.delete_forever_outlined,
                    title: 'Hapus Akun Permanen',
                    isDestructive: true,
                    onTap: () => unawaited(showDeleteAccountDialog(context, ref)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Group 3: Tentang & Bantuan
            _SectionLabel(text: l10n?.profileSectionAbout ?? 'Tentang & Bantuan'),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _ProfileMenuItem(
                    key: const Key('profile_menu_rating'),
                    icon: Icons.star_outline_rounded,
                    title: l10n?.appRating ?? 'Rating Aplikasi',
                    onTap: () => unawaited(context.push(AppRoutes.appRating)),
                  ),
                  Divider(color: context.appBorder, height: 1, indent: 50),
                  _ProfileMenuItem(
                    key: const Key('profile_menu_terms'),
                    icon: Icons.description_outlined,
                    title: l10n?.termsOfService ?? 'Syarat Layanan',
                    onTap: () => unawaited(context.push(AppRoutes.terms)),
                  ),
                  Divider(color: context.appBorder, height: 1, indent: 50),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: AppTypography.bodyFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: AppColors.textMuted,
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
    this.isDestructive = false,
  });

  final IconData icon;
  final String title;
  final String? trailingText;
  final bool isDestructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = isDestructive ? AppColors.dangerText : AppColors.textSecondary;
    final titleColor = isDestructive ? AppColors.dangerText : AppColors.textPrimary;
    return InkWell(
      onTap: () {
        unawaited(HapticFeedback.selectionClick());
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: tint, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.body.copyWith(
                    color: titleColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailingText != null) ...[
                Text(
                  trailingText!,
                  style: const TextStyle(
                    fontFamily: AppTypography.monoFamily,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryLight,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
