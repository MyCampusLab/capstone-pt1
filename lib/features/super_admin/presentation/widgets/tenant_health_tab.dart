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
    required this.onManageSubscription,
    required this.onRefresh,
    super.key,
  });

  final SuperAdminKpis kpis;
  final List<SuperAdminTenantItem> tenants;
  final bool isBusy;
  final void Function(SuperAdminTenantItem tenant, {required bool nextActive}) onToggleActive;
  final void Function(SuperAdminTenantItem tenant) onInspectStaff;
  final void Function(SuperAdminTenantItem tenant) onManageSubscription;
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
                onManageSubscription: () => widget.onManageSubscription(tenant),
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
              style: AppTypography.monoDisplay.copyWith(
                color: accent,
                fontSize: 22,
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
    required this.onManageSubscription,
  });

  final SuperAdminTenantItem tenant;
  final bool isBusy;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback onInspectStaff;
  final VoidCallback onManageSubscription;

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
                label: tenant.isActive ? 'Aktif' : 'Suspend',
                tone: tenant.isActive ? AppBadgeTone.success : AppBadgeTone.danger,
                showDot: true,
              ),
              AppStatusBadge(
                label: tenant.isOpen ? 'Buka' : 'Tutup',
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
              AppStatusBadge(
                label: tenant.subscriptionTierLabel.toLowerCase() ==
                        tenant.subscriptionStatusLabel.toLowerCase()
                    ? tenant.subscriptionTierLabel
                    : '${tenant.subscriptionTierLabel} · ${tenant.subscriptionStatusLabel}',
                tone: switch (tenant.subscriptionStatus) {
                  'suspended_readonly' => AppBadgeTone.danger,
                  'grace_period' => AppBadgeTone.warning,
                  'active' => AppBadgeTone.success,
                  _ => AppBadgeTone.info,
                },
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
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('sa_inspect_staff_${tenant.id}'),
                  onPressed: isBusy ? null : onInspectStaff,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.groups_outlined, size: 18),
                  label: Text('Staff (${tenant.staffCount})'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('sa_tenant_sub_btn_${tenant.id}'),
                  onPressed: isBusy ? null : onManageSubscription,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                  label: const Text('Atur Paket'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef TenantSubscriptionUpdate = ({
  String tier,
  String status,
  int maxActiveBarbers,
  int? expiresDays,
});

Future<TenantSubscriptionUpdate?> showTenantSubscriptionSheet(
  BuildContext context,
  SuperAdminTenantItem tenant,
) {
  return showAppBottomSheet<TenantSubscriptionUpdate>(
    context: context,
    builder: (_) => _TenantSubscriptionForm(tenant: tenant),
  );
}

class _TenantSubscriptionForm extends StatefulWidget {
  const _TenantSubscriptionForm({required this.tenant});

  final SuperAdminTenantItem tenant;

  @override
  State<_TenantSubscriptionForm> createState() => _TenantSubscriptionFormState();
}

class _TenantSubscriptionFormState extends State<_TenantSubscriptionForm> {
  late String _tier = widget.tenant.subscriptionTier;
  late String _status = widget.tenant.subscriptionStatus;
  late final TextEditingController _seatsCtrl =
      TextEditingController(text: '${widget.tenant.maxActiveBarbers}');
  final TextEditingController _daysCtrl = TextEditingController();

  @override
  void dispose() {
    _seatsCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  int _defaultSeatsForTier(String tier) => switch (tier) {
        'starter' => 1,
        'pro' => 6,
        'enterprise' => 20,
        _ => 10,
      };

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Atur Paket — ${widget.tenant.name}', style: AppTypography.sectionTitle),
          const SizedBox(height: 12),
          const Text('Paket', style: AppTypography.cardTitle),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in const [
                ('trial_pilot', 'Trial'),
                ('starter', 'Starter (1)'),
                ('pro', 'Pro (6)'),
                ('enterprise', 'Ekspansi (20)'),
              ])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: _tier == entry.$1,
                  onSelected: (_) => setState(() {
                    _tier = entry.$1;
                    _seatsCtrl.text = '${_defaultSeatsForTier(_tier)}';
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Status Langganan', style: AppTypography.cardTitle),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in const [
                ('trial', 'Trial'),
                ('active', 'Aktif'),
                ('grace_period', 'Masa Tenggang 7h'),
                ('suspended_readonly', 'Baca Saja'),
              ])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: _status == entry.$1,
                  onSelected: (_) => setState(() => _status = entry.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sa_sub_seats_field'),
            controller: _seatsCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Batas Kapster Aktif (1–50)',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('sa_sub_days_field'),
            controller: _daysCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Perpanjang Masa Aktif (hari, opsional)',
              hintText: 'Mis. 30',
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            key: const Key('sa_sub_save_btn'),
            onPressed: () {
              final seats = (int.tryParse(_seatsCtrl.text.trim()) ??
                      _defaultSeatsForTier(_tier))
                  .clamp(1, 50);
              final rawDays = _daysCtrl.text.trim();
              final days = rawDays.isEmpty ? null : int.tryParse(rawDays);
              Navigator.of(context).pop((
                tier: _tier,
                status: _status,
                maxActiveBarbers: seats,
                expiresDays: days,
              ),);
            },
            child: const Text('Simpan Paket'),
          ),
        ],
      ),
    );
  }
}
