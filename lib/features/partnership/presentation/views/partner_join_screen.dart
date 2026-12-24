import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';
import 'package:go_router/go_router.dart';

class PartnerJoinScreen extends ConsumerWidget {
  const PartnerJoinScreen({super.key});

  Future<void> _openSupportWa(BuildContext context, WidgetRef ref, Uri uri) async {
    final opened = await ref.read(externalUrlLauncherProvider)(uri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Tidak dapat membuka WhatsApp bantuan di perangkat ini.'),
            backgroundColor: AppColors.dangerSolid,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supportWaUri = ref.watch(supportWhatsAppUriProvider);

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Gabung Jadi Mitra')),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.appSurface,
          border: Border(top: BorderSide(color: context.appBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TactileScale(
                  enableHaptics: true,
                  child: SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      key: const Key('partner_join_register_cta'),
                      onPressed: () => context.go(AppRoutes.register),
                      icon: const Icon(Icons.storefront_outlined, size: 20),
                      label: const Text('Buat Akun & Daftar Mitra'),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  key: const Key('partner_join_login_cta'),
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(AppRoutes.login);
                    }
                  },
                  child: const Text('Sudah punya akun? Masuk untuk cek status'),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            AppCard(
              highlighted: true,
              child: Column(
                children: [
                  const BrandLogoMark(isPartner: true),
                  const SizedBox(height: 14),
                  const AppStatusBadge(
                    label: 'KEMITRAAN BARBERSHOP',
                    tone: AppBadgeTone.info,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Gabung Jadi Mitra Geges',
                    textAlign: TextAlign.center,
                    style: AppTypography.partnerDisplay,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Kelola antrean cerdas, kasir walk-in cepat, dan QRIS 0% biaya gateway untuk barbershopmu.',
                    textAlign: TextAlign.center,
                    style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Alur Pendaftaran Mitra', style: AppTypography.cardTitle),
                  SizedBox(height: 12),
                  _JoinStepRow(
                    number: '1',
                    title: 'Buat akun calon mitra',
                    subtitle: 'Email aktif & kata sandi pribadi',
                  ),
                  SizedBox(height: 12),
                  _JoinStepRow(
                    number: '2',
                    title: 'Isi data toko & unggah dokumen',
                    subtitle: 'Nama usaha, alamat, foto lokasi/KTP (maks.\u00A01\u00A0MB)',
                  ),
                  SizedBox(height: 12),
                  _JoinStepRow(
                    number: '3',
                    title: 'Verifikasi admin & toko aktif',
                    subtitle: 'Pantau status persetujuan langsung di aplikasi',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text('Pilihan Paket Kemitraan', style: AppTypography.sectionTitle),
            const SizedBox(height: 10),
            for (var i = 0; i < TenantPackageCode.values.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _PackagePreviewCard(package: TenantPackageCode.values[i]),
            ],
            if (supportWaUri != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('partner_join_wa_btn'),
                onPressed: () => unawaited(_openSupportWa(context, ref, supportWaUri)),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: const Text('Tanya Admin via WhatsApp'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JoinStepRow extends StatelessWidget {
  const _JoinStepRow({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  final String number;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.info.withValues(alpha: 0.14),
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.info.withValues(alpha: 0.45)),
          ),
          child: Text(
            number,
            style: AppTypography.monoMetric.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.info,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTypography.cardTitle.copyWith(fontSize: 14.5)),
              const SizedBox(height: 2),
              Text(subtitle, style: AppTypography.helper),
            ],
          ),
        ),
      ],
    );
  }
}

class _PackagePreviewCard extends StatelessWidget {
  const _PackagePreviewCard({required this.package});

  final TenantPackageCode package;

  @override
  Widget build(BuildContext context) {
    final isFree = package == TenantPackageCode.freePartner;
    return AppCard(
      radius: AppTheme.bannerRadius,
      highlighted: isFree,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(package.label, style: AppTypography.cardTitle),
                const SizedBox(height: 4),
                Text(package.subtitle, style: AppTypography.helper),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatRupiah(package.priceIdr),
            style: AppTypography.monoMetric.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: isFree ? AppColors.success : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
