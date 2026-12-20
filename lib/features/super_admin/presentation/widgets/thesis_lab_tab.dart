import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

const Color _infoAccentFg = Color(0xFF60A5FA);
const Color _dangerAccentFg = Color(0xFFF87171);

class ThesisLabTab extends StatelessWidget {
  const ThesisLabTab({
    required this.tenants,
    required this.selectedTenantId,
    required this.labAsync,
    required this.isExportingCsv,
    required this.isCopyingCsv,
    required this.onSelectTenant,
    required this.onExportCsv,
    required this.onCopyCsv,
    required this.onRetry,
    super.key,
  });

  final List<SuperAdminTenantItem> tenants;
  final String? selectedTenantId;
  final AsyncValue<ThesisLabData> labAsync;
  final bool isExportingCsv;
  final bool isCopyingCsv;
  final ValueChanged<String?> onSelectTenant;
  final VoidCallback onExportCsv;
  final VoidCallback onCopyCsv;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRetry,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  key: const Key('sa_lab_filter_all'),
                  label: const Text('Semua Tenant'),
                  selected: selectedTenantId == null,
                  onSelected: (selected) {
                    if (selected) onSelectTenant(null);
                  },
                ),
                const SizedBox(width: 8),
                for (final tenant in tenants) ...[
                  ChoiceChip(
                    key: Key('sa_lab_filter_${tenant.id}'),
                    label: Text(tenant.name),
                    selected: selectedTenantId == tenant.id,
                    onSelected: (selected) {
                      if (selected) onSelectTenant(tenant.id);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          labAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: AppLoadingIndicator()),
            ),
            error: (error, _) => AppCard(
              child: AppErrorView(
                title: 'Gagal Memuat Lab Skripsi',
                message: SuperAdminFailure.fromError(error).message,
                onRetry: onRetry,
              ),
            ),
            data: (lab) => _ThesisLabContent(
              lab: lab,
              isExportingCsv: isExportingCsv,
              isCopyingCsv: isCopyingCsv,
              onExportCsv: onExportCsv,
              onCopyCsv: onCopyCsv,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThesisLabContent extends StatelessWidget {
  const _ThesisLabContent({
    required this.lab,
    required this.isExportingCsv,
    required this.isCopyingCsv,
    required this.onExportCsv,
    required this.onCopyCsv,
  });

  final ThesisLabData lab;
  final bool isExportingCsv;
  final bool isCopyingCsv;
  final VoidCallback onExportCsv;
  final VoidCallback onCopyCsv;

  @override
  Widget build(BuildContext context) {
    final acc = lab.accuracy;
    final lat = lab.latency;
    final variance = lab.workloadVariance;
    final maxMinutes = lab.barberWorkloads.isEmpty
        ? 1.0
        : math.max<double>(
            1,
            lab.barberWorkloads.map((b) => b.totalMinutesWorked).reduce(math.max),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ThesisPassBanner(accuracy: acc),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _LabMetricCard(
                key: const Key('sa_lab_mae_card'),
                label: 'MAE',
                value: acc.maeMinutesRounded == null
                    ? '-- mnt'
                    : '${acc.maeMinutesRounded!.toStringAsFixed(2)} mnt',
                sublabel: 'Target < 4.00',
                accent: acc.sampleCount == 0
                    ? AppColors.textMuted
                    : (acc.meetsMaeTarget ? AppColors.success : AppColors.warning),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _LabMetricCard(
                key: const Key('sa_lab_mape_card'),
                label: 'MAPE',
                value: acc.mapePercentage == null
                    ? '--%'
                    : '${acc.mapePercentage!.toStringAsFixed(1)}%',
                sublabel: 'Target < 15.0%',
                accent: acc.sampleCount == 0
                    ? AppColors.textMuted
                    : (acc.meetsMapeTarget ? AppColors.success : AppColors.warning),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _LabMetricCard(
                key: const Key('sa_lab_sample_card'),
                label: 'Sampel n',
                value: '${acc.sampleCount}',
                sublabel: acc.maeMinutesCrisp == null
                    ? 'Layanan selesai'
                    : 'Crisp ${acc.maeMinutesCrisp!.toStringAsFixed(2)}',
                accent: _infoAccentFg,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppCard(
          key: const Key('sa_lab_workload_card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Distribusi Beban Kerja Kapster', style: AppTypography.cardTitle),
              const SizedBox(height: 4),
              Text(
                'Variansi keseluruhan (σ²): ${variance.overallVarianceMinutesSq.toStringAsFixed(2)} mnt² · '
                'σ: ${variance.overallStddevMinutes.toStringAsFixed(2)} mnt',
                style: AppTypography.helper.copyWith(
                  color: AppColors.primaryLight,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _VariancePill(
                    title: 'Smart Dispatch',
                    bucket: variance.smartDispatch,
                    accent: AppColors.success,
                  ),
                  _VariancePill(
                    title: 'Manual / Pilih Kapster',
                    bucket: variance.manualDispatch,
                    accent: AppColors.primary,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (lab.barberWorkloads.isEmpty)
                const Text(
                  'Belum ada data layanan selesai dengan durasi aktual.',
                  style: AppTypography.helper,
                )
              else ...[
                for (final b in lab.barberWorkloads) ...[
                  _BarberWorkloadBar(item: b, maxMinutes: maxMinutes),
                  const SizedBox(height: 10),
                ],
                const Text(
                  'Hijau: dominan Smart Dispatch · Merah: dominan Manual',
                  style: AppTypography.helper,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          key: const Key('sa_lab_latency_card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Latensi Booking API', style: AppTypography.cardTitle),
                  AppStatusBadge(
                    label: lat.sampleCount == 0
                        ? 'BELUM ADA DATA'
                        : (lat.meetsLatencyTarget ? 'P95 < 50 ms' : 'P95 >= 50 ms'),
                    tone: lat.sampleCount == 0
                        ? AppBadgeTone.info
                        : (lat.meetsLatencyTarget ? AppBadgeTone.success : AppBadgeTone.warning),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                children: [
                  _StatMini(
                    label: 'Sampel',
                    value: '${lat.sampleCount}',
                  ),
                  _StatMini(
                    label: 'Rata-rata',
                    value: lat.avgLatencyMs == null ? '--' : '${lat.avgLatencyMs!.toStringAsFixed(1)} ms',
                  ),
                  _StatMini(
                    label: 'P95',
                    value: lat.p95LatencyMs == null ? '--' : '${lat.p95LatencyMs!.toStringAsFixed(1)} ms',
                  ),
                  _StatMini(
                    label: 'Maks',
                    value: lat.maxLatencyMs == null ? '--' : '${lat.maxLatencyMs!.toStringAsFixed(1)} ms',
                  ),
                  _StatMini(
                    label: '< 50 ms',
                    value: lat.pctUnder50Ms == null ? '--' : '${lat.pctUnder50Ms!.toStringAsFixed(1)}%',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ElevatedButton.icon(
              key: const Key('sa_lab_export_csv_btn'),
              onPressed: (isExportingCsv || isCopyingCsv) ? null : onExportCsv,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.background,
                disabledBackgroundColor: AppColors.surfaceElevated,
                disabledForegroundColor: AppColors.textSecondary,
                minimumSize: const Size(180, 48),
              ),
              icon: isExportingCsv
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textSecondary,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(
                isExportingCsv ? 'Menyiapkan...' : 'Ekspor CSV Bab 4',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            OutlinedButton.icon(
              key: const Key('sa_lab_copy_csv_btn'),
              onPressed: (isExportingCsv || isCopyingCsv) ? null : onCopyCsv,
              style: OutlinedButton.styleFrom(
                disabledForegroundColor: AppColors.textSecondary,
                minimumSize: const Size(120, 48),
              ),
              icon: isCopyingCsv
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textSecondary,
                      ),
                    )
                  : const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Salin CSV'),
            ),
          ],
        ),
        if (lab.tenantId == null && lab.tenantSummaries.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text('Ringkasan Per Mitra', style: AppTypography.cardTitle),
          const SizedBox(height: 8),
          for (final ts in lab.tenantSummaries) ...[
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ts.tenantName,
                    style: AppTypography.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    ts.tenantSlug,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'n=${ts.sampleCount} · MAE ${ts.maeMinutesRounded?.toStringAsFixed(1) ?? '--'}',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'MAPE ${ts.mapePercentage?.toStringAsFixed(1) ?? '--'}%',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.primaryLight,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _ThesisPassBanner extends StatelessWidget {
  const _ThesisPassBanner({required this.accuracy});

  final ThesisAccuracyMetrics accuracy;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color border;
    final Color fg;
    final IconData icon;
    final String text;
    if (accuracy.sampleCount == 0) {
      bg = AppColors.surface;
      border = AppColors.border;
      fg = AppColors.textSecondary;
      icon = Icons.science_outlined;
      text = 'BELUM ADA SAMPEL SELESAI — Lakukan pengujian layanan untuk menghitung MAE & MAPE.';
    } else if (accuracy.passesThesisTarget) {
      bg = const Color(0xFF052E16);
      border = AppColors.success;
      fg = AppColors.success;
      icon = Icons.verified_rounded;
      text = 'LULUS TARGET SKRIPSI — MAE < 4.0 mnt & MAPE < 15.0% tercapai.';
    } else {
      bg = const Color(0xFF451A03);
      border = AppColors.warning;
      fg = AppColors.warning;
      icon = Icons.tune_rounded;
      text = 'PERLU KALIBRASI FUZZY — Nilai MAE atau MAPE masih di atas batas target skripsi.';
    }

    return Container(
      key: const Key('sa_lab_status_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTypography.helper.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _LabMetricCard extends StatelessWidget {
  const _LabMetricCard({
    required this.label,
    required this.value,
    required this.sublabel,
    required this.accent,
    super.key,
  });

  final String label;
  final String value;
  final String sublabel;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      radius: 14,
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: AppTypography.sectionTitle.copyWith(
                color: accent,
                fontSize: 18,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _VariancePill extends StatelessWidget {
  const _VariancePill({
    required this.title,
    required this.bucket,
    required this.accent,
  });

  final String title;
  final ThesisDispatchVarianceBucket bucket;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.helper.copyWith(color: accent, fontWeight: FontWeight.w700, fontSize: 11),
          ),
          Text(
            'σ² ${bucket.varianceMinutesSq.toStringAsFixed(1)} · ${bucket.totalCuts} potong',
            style: AppTypography.helper.copyWith(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _BarberWorkloadBar extends StatelessWidget {
  const _BarberWorkloadBar({
    required this.item,
    required this.maxMinutes,
  });

  final ThesisBarberWorkload item;
  final double maxMinutes;

  @override
  Widget build(BuildContext context) {
    final ratio = (item.totalMinutesWorked / maxMinutes).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              '${item.barberName} (${item.tenantName})',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.helper.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              '${item.totalMinutesWorked.toStringAsFixed(0)} mnt (${item.completedCuts}x)',
              style: AppTypography.helper.copyWith(
                color: AppColors.primaryLight,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            backgroundColor: AppColors.background,
            valueColor: AlwaysStoppedAnimation<Color>(
              item.smartDispatchCuts >= item.manualCuts ? AppColors.success : _dangerAccentFg,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatMini extends StatelessWidget {
  const _StatMini({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.helper.copyWith(fontSize: 10)),
        Text(
          value,
          style: AppTypography.body.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
