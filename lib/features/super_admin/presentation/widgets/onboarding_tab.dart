import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

class OnboardingTab extends StatefulWidget {
  const OnboardingTab({
    required this.kpis,
    required this.applications,
    required this.isBusy,
    required this.onReview,
    required this.onRefresh,
    super.key,
  });

  final SuperAdminKpis kpis;
  final List<SuperAdminApplicationItem> applications;
  final bool isBusy;
  final void Function(SuperAdminApplicationItem item) onReview;
  final Future<void> Function() onRefresh;

  @override
  State<OnboardingTab> createState() => _OnboardingTabState();
}

class _OnboardingTabState extends State<OnboardingTab> {
  ApplicationFilterStatus _filter = ApplicationFilterStatus.pending;

  int _chipCountFor(ApplicationFilterStatus status) => switch (status) {
        ApplicationFilterStatus.pending => widget.kpis.pendingApplications,
        ApplicationFilterStatus.approved => widget.kpis.approvedApplications,
        ApplicationFilterStatus.rejected => widget.kpis.rejectedApplications,
        ApplicationFilterStatus.all => widget.applications.length,
      };

  @override
  Widget build(BuildContext context) {
    final filtered = widget.applications.where(_filter.matches).toList(growable: false);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final status in ApplicationFilterStatus.values) ...[
                  ChoiceChip(
                    key: Key('sa_app_filter_${status.name}'),
                    label: Text('${status.label} (${_chipCountFor(status)})'),
                    selected: _filter == status,
                    onSelected: (selected) {
                      if (!selected) return;
                      setState(() => _filter = status);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (widget.applications.length >= 100) ...[
            const SizedBox(height: 8),
            const Text(
              'Menampilkan 100 pengajuan terbaru. Pengajuan menunggu tetap diprioritaskan di atas.',
              style: AppTypography.helper,
            ),
          ],
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const AppCard(
              child: AppEmptyState(
                icon: Icons.fact_check_outlined,
                title: 'Belum Ada Pengajuan',
                message: 'Tidak ada pengajuan mitra pada filter status ini.',
              ),
            )
          else
            for (final app in filtered) ...[
              _ApplicationCard(
                item: app,
                onTap: () => widget.onReview(app),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({required this.item, required this.onTap});

  final SuperAdminApplicationItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = switch (item.status) {
      'approved' => AppBadgeTone.success,
      'rejected' => AppBadgeTone.danger,
      _ => AppBadgeTone.warning,
    };

    return AppCard(
      key: Key('sa_app_card_${item.id}'),
      highlighted: item.isPending,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppStatusBadge(label: item.statusLabel.toUpperCase(), tone: tone, showDot: true),
              Text(
                item.packageLabel,
                style: AppTypography.helper.copyWith(color: AppColors.primaryLight),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(item.businessName, style: AppTypography.cardTitle),
          const SizedBox(height: 4),
          Text(
            '${item.ownerName} · ${item.ownerEmail}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            item.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _MiniTag(
                icon: item.businessDocPath != null
                    ? Icons.description_outlined
                    : Icons.warning_amber_rounded,
                label: item.businessDocPath != null ? 'Dok. Usaha' : 'Tanpa Dok. Usaha',
              ),
              if (item.taxDocPath != null)
                const _MiniTag(icon: Icons.receipt_long_outlined, label: 'Dok. Pajak'),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.appBackground,
        borderRadius: BorderRadius.circular(AppTheme.chipRadius),
        border: Border.all(color: context.appBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 4),
          Text(label, style: AppTypography.helper),
        ],
      ),
    );
  }
}
