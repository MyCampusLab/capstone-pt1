import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/partnership/presentation/providers/partnership_providers.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';

class TenantOrderDetailScreen extends ConsumerWidget {
  const TenantOrderDetailScreen({
    required this.applicationId,
    super.key,
  });

  final String applicationId;

  AppBadgeTone _toneFor(TenantApplicationStatus status) => switch (status) {
        TenantApplicationStatus.approved => AppBadgeTone.success,
        TenantApplicationStatus.rejected => AppBadgeTone.danger,
        TenantApplicationStatus.cancelled => AppBadgeTone.neutral,
        TenantApplicationStatus.pending => AppBadgeTone.warning,
      };

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Batalkan Pengajuan Mitra?',
        content: const Text(
          'Pengajuan yang dibatalkan tidak akan diproses oleh tim admin. Kamu dapat mendaftar ulang kapan saja.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Kembali'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerSolid,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 44),
            ),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );
    if ((confirmed ?? false) && context.mounted) {
      await ref.read(partnershipActionProvider.notifier).cancel(applicationId);
    }
  }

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
    final appAsync = ref.watch(applicationDetailStreamProvider(applicationId));
    final actionState = ref.watch(partnershipActionProvider);
    final supportWaUri = ref.watch(supportWhatsAppUriProvider);

    ref.listen<PartnershipActionState>(partnershipActionProvider, (previous, next) {
      final msg = next.feedbackMessage;
      if (msg != null && msg != previous?.feedbackMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
        ref.read(partnershipActionProvider.notifier).clearMessages();
      }
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        ref.read(partnershipActionProvider.notifier).clearMessages();
      }
    });

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Detail Pengajuan Mitra')),
      body: SafeArea(
        child: appAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (_, __) => AppErrorView(
            title: 'Gagal Memuat Detail',
            message: 'Periksa koneksi internetmu lalu coba lagi.',
            onRetry: () => ref.invalidate(applicationDetailStreamProvider(applicationId)),
          ),
          data: (app) {
            if (app == null) {
              return const AppErrorView(
                title: 'Pengajuan Tidak Ditemukan',
                message: 'Data pengajuan tidak tersedia atau bukan milik akunmu.',
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                AppCard(
                  highlighted: app.status == TenantApplicationStatus.approved,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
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
                            app.packageCode.label,
                            style: AppTypography.helper.copyWith(color: AppColors.primaryLight),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(app.businessName, style: AppTypography.sectionTitle),
                      if (app.legalName != null) ...[
                        const SizedBox(height: 2),
                        Text(app.legalName!, style: AppTypography.helper),
                      ],
                      Divider(color: context.appBorder, height: 22),
                      _InfoRow(label: 'Pemilik', value: app.ownerName),
                      const SizedBox(height: 6),
                      _InfoRow(label: 'Email Admin', value: app.ownerEmail),
                      const SizedBox(height: 6),
                      _InfoRow(label: 'Telepon / WA', value: app.ownerPhone),
                      const SizedBox(height: 6),
                      _InfoRow(label: 'Alamat', value: app.address),
                      if (app.taxId != null) ...[
                        const SizedBox(height: 6),
                        _InfoRow(label: 'NPWP', value: app.taxId!),
                      ],
                      Divider(color: context.appBorder, height: 22),
                      _InfoRow(
                        label: 'Biaya Paket',
                        value: formatRupiah(app.packagePrice),
                        valueColor: AppColors.primaryLight,
                        tabular: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                if (app.status == TenantApplicationStatus.approved) ...[
                  AppCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.verified_user_outlined, color: AppColors.success, size: 22),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text('Aktivasi Login Admin Mitra', style: AppTypography.cardTitle),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Akun adminmu telah diaktifkan dengan email ${app.ownerEmail}. Buka aplikasi SmartBarber Partner lalu pilih "Lupa Password" untuk mengatur kata sandi baru secara aman. Sistem tidak menyimpan password sementara dalam bentuk teks biasa.',
                          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                if (app.reviewNote != null) ...[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Catatan Tim Admin', style: AppTypography.cardTitle),
                        const SizedBox(height: 6),
                        Text(
                          app.reviewNote!,
                          style: AppTypography.body.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Dokumen Terlampir', style: AppTypography.cardTitle),
                      const SizedBox(height: 10),
                      _InfoRow(
                        label: 'Dokumen Usaha',
                        value: app.businessDocPath != null ? 'Terunggah (Privat)' : 'Belum dilampirkan',
                      ),
                      const SizedBox(height: 6),
                      _InfoRow(
                        label: 'NPWP / Pajak',
                        value: app.taxDocPath != null ? 'Terunggah (Privat)' : 'Tidak dilampirkan',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                if (app.canCancel) ...[
                  OutlinedButton.icon(
                    key: const Key('tenant_order_cancel_btn'),
                    onPressed: actionState.isSubmitting
                        ? null
                        : () => unawaited(_confirmCancel(context, ref)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.dangerText,
                      side: BorderSide(color: AppColors.danger.withValues(alpha: 0.55)),
                    ),
                    icon: const Icon(Icons.cancel_outlined, size: 20),
                    label: const Text('Batalkan Pengajuan'),
                  ),
                  const SizedBox(height: 10),
                ],

                if (supportWaUri != null)
                  OutlinedButton.icon(
                    key: const Key('tenant_order_support_wa_btn'),
                    onPressed: () => unawaited(_openSupportWa(context, ref, supportWaUri)),
                    icon: const Icon(Icons.support_agent_rounded, size: 20),
                    label: const Text('Hubungi Bantuan WA'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.tabular = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 4, child: Text(label, style: AppTypography.helper)),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              fontFamily: tabular ? AppTypography.monoFamily : null,
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: tabular ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: tabular ? AppTypography.tabular : null,
            ),
          ),
        ),
      ],
    );
  }
}
