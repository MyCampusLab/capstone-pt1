import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

class TenantHealthTab extends StatefulWidget {
  const TenantHealthTab({
    required this.kpis,
    required this.tenants,
    required this.isBusy,
    required this.onToggleActive,
    required this.onInspectStaff,
    required this.onRefresh,
    super.key,
  });

  final SuperAdminKpis kpis;
  final List<SuperAdminTenantItem> tenants;
  final bool isBusy;
  final void Function(SuperAdminTenantItem tenant, {required bool nextActive}) onToggleActive;
  final void Function(SuperAdminTenantItem tenant) onInspectStaff;
  final Future<void> Function() onRefresh;

  @override
  State<TenantHealthTab> createState() => _TenantHealthTabState();
}

class _TenantHealthTabState extends State<TenantHealthTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final normalized = _query.trim().toLowerCase();
    final filtered = widget.tenants.where((t) {
      if (normalized.isEmpty) return true;
      return t.name.toLowerCase().contains(normalized) ||
          t.slug.toLowerCase().contains(normalized) ||
          t.ownerName.toLowerCase().contains(normalized);
    }).toList(growable: false);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: _TenantKpiTile(
                  key: const Key('sa_kpi_total_tenants'),
                  label: 'Total',
                  value: '${widget.kpis.totalTenants}',
                  accent: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TenantKpiTile(
                  key: const Key('sa_kpi_active_tenants'),
                  label: 'Aktif',
                  value: '${widget.kpis.activeTenants}',
                  accent: AppColors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TenantKpiTile(
                  key: const Key('sa_kpi_suspended_tenants'),
                  label: 'Disuspend',
                  value: '${widget.kpis.suspendedTenants}',
                  accent: AppColors.dangerText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sa_tenant_search_field'),
            controller: _searchCtrl,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              labelText: 'Cari nama toko, slug, atau pemilik',
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const AppCard(
              child: AppEmptyState(
                icon: Icons.storefront_outlined,
                title: 'Toko Tidak Ditemukan',
                message: 'Tidak ada mitra yang cocok dengan kata kunci pencarian.',
              ),
            )
          else
            for (final tenant in filtered) ...[
              _TenantCard(
                tenant: tenant,
                isBusy: widget.isBusy,
                onToggleActive: (nextActive) =>
                    widget.onToggleActive(tenant, nextActive: nextActive),
                onInspectStaff: () => widget.onInspectStaff(tenant),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _TenantKpiTile extends StatelessWidget {
  const _TenantKpiTile({
    required this.label,
    required this.value,
    required this.accent,
    super.key,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      radius: 14,
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTypography.sectionTitle.copyWith(
                color: accent,
                fontSize: 22,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _TenantCard extends StatelessWidget {
  const _TenantCard({
    required this.tenant,
    required this.isBusy,
    required this.onToggleActive,
    required this.onInspectStaff,
  });

  final SuperAdminTenantItem tenant;
  final bool isBusy;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback onInspectStaff;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: Key('sa_tenant_card_${tenant.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppStatusBadge(
                label: tenant.isActive ? 'AKTIF' : 'SUSPEND',
                tone: tenant.isActive ? AppBadgeTone.success : AppBadgeTone.danger,
                showDot: true,
              ),
              AppStatusBadge(
                label: tenant.isOpen ? 'BUKA' : 'TUTUP',
                tone: tenant.isOpen ? AppBadgeTone.primary : AppBadgeTone.warning,
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: context.appBackground,
                  borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                  border: Border.all(color: context.appBorder),
                ),
                child: Text(
                  tenant.hasQris ? 'QRIS Siap' : 'Belum QRIS',
                  style: AppTypography.helper.copyWith(
                    color: tenant.hasQris ? AppColors.success : AppColors.warning,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(tenant.name, style: AppTypography.cardTitle),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: context.appBackground,
              borderRadius: BorderRadius.circular(AppTheme.microRadius),
            ),
            child: Text(
              tenant.slug,
              style: const TextStyle(
                fontFamily: AppTypography.monoFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryLight,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${tenant.chairsCount} kursi · ${tenant.activeBarbersCount} kapster aktif',
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
              Text(
                '${tenant.liveQueueCount} live · ${tenant.completedTodayCount} selesai hari ini',
                style: AppTypography.helper.copyWith(
                  color: AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile.adaptive(
              key: Key('sa_tenant_switch_${tenant.id}'),
              contentPadding: EdgeInsets.zero,
              activeTrackColor: AppColors.success.withValues(alpha: 0.45),
              activeThumbColor: AppColors.success,
              title: Text(
                tenant.isActive ? 'Status Toko Aktif' : 'Status Toko Disuspend',
                style: AppTypography.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tenant.isActive ? AppColors.success : AppColors.dangerText,
                ),
              ),
              value: tenant.isActive,
              onChanged: isBusy ? null : onToggleActive,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: Key('sa_inspect_staff_${tenant.id}'),
              onPressed: isBusy ? null : onInspectStaff,
              style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
              icon: const Icon(Icons.groups_outlined, size: 18),
              label: Text('Inspeksi Staff (${tenant.staffCount})'),
            ),
          ),
        ],
      ),
    );
  }
}
