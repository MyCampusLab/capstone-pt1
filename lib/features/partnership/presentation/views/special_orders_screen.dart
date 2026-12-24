import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/partnership/presentation/providers/partnership_providers.dart';
import 'package:go_router/go_router.dart';

class SpecialOrdersScreen extends ConsumerWidget {
  const SpecialOrdersScreen({super.key});

  AppBadgeTone _toneFor(TenantApplicationStatus status) => switch (status) {
        TenantApplicationStatus.approved => AppBadgeTone.success,
        TenantApplicationStatus.rejected => AppBadgeTone.danger,
        TenantApplicationStatus.cancelled => AppBadgeTone.neutral,
        TenantApplicationStatus.pending => AppBadgeTone.warning,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appsAsync = ref.watch(myApplicationsStreamProvider);
    final isPartner = ref.watch(appFlavorProvider).isPartner;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text('Status Kemitraan'),
        actions: isPartner
            ? [
                IconButton(
                  key: const Key('special_orders_partner_signout_btn'),
                  tooltip: 'Keluar',
                  icon: const Icon(Icons.logout_rounded),
                  onPressed: () =>
                      unawaited(ref.read(authActionProvider.notifier).signOut()),
                ),
              ]
            : null,
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.appSurface,
          border: Border(top: BorderSide(color: context.appBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: TactileScale(
              enableHaptics: true,
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('special_orders_register_btn'),
                  onPressed: () => unawaited(context.push(AppRoutes.tenantRegistration)),
                  icon: const Icon(Icons.add_business_outlined, size: 20),
                  label: const Text('Daftar Mitra Baru'),
                ),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: appsAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (_, __) => AppErrorView(
            title: 'Gagal Memuat Pengajuan',
            message: 'Periksa koneksi internetmu lalu coba lagi.',
            onRetry: () => ref.invalidate(myApplicationsStreamProvider),
          ),
          data: (apps) => RefreshIndicator(
            color: AppColors.primary,
            backgroundColor: context.appSurfaceElevated,
            onRefresh: () async {
              ref.invalidate(myApplicationsStreamProvider);
              await ref
                  .read(myApplicationsStreamProvider.future)
                  .catchError((_) => const <TenantApplication>[]);
            },
            child: apps.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      SizedBox(height: 36),
                      AppEmptyState(
                        icon: Icons.storefront_outlined,
                        title: 'Belum Ada Pengajuan Mitra',
                        message:
                            'Punya usaha barbershop? Daftarkan tokomu untuk mengelola antrean online & QRIS dinamis.',
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    itemCount: apps.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final app = apps[index];
                      return TactileScale(
                        child: AppCard(
                          key: Key('tenant_app_card_${app.id}'),
                          onTap: () => unawaited(
                            context.push(AppRoutes.specialOrderDetailPath(app.id)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  AppStatusBadge(
                                    label: app.status.label,
                                    tone: _toneFor(app.status),
                                    compact: true,
                                    showDot: true,
                                  ),
                                  Text(
                                    formatJakartaDateKey(app.createdAt),
                                    style: AppTypography.monoMetric.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(app.businessName, style: AppTypography.cardTitle),
                              const SizedBox(height: 4),
                              Text(
                                '${app.packageCode.label} • ${formatRupiah(app.packagePrice)}',
                                style: AppTypography.monoMetric.copyWith(
                                  fontSize: 12,
                                  color: AppColors.primaryLight,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (app.reviewNote != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Catatan Admin: ${app.reviewNote}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
