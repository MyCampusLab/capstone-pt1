import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

typedef StaffSuspendDecision = ({SuperAdminStaffMember member, bool suspend});

Future<StaffSuspendDecision?> showTenantStaffSheet(
  BuildContext context, {
  required SuperAdminTenantItem tenant,
  required Future<List<SuperAdminStaffMember>> Function(String tenantId) loadStaff,
}) {
  return showModalBottomSheet<StaffSuspendDecision>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.appSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => _TenantStaffBody(tenant: tenant, loadStaff: loadStaff),
  );
}

class _TenantStaffBody extends StatefulWidget {
  const _TenantStaffBody({required this.tenant, required this.loadStaff});

  final SuperAdminTenantItem tenant;
  final Future<List<SuperAdminStaffMember>> Function(String tenantId) loadStaff;

  @override
  State<_TenantStaffBody> createState() => _TenantStaffBodyState();
}

class _TenantStaffBodyState extends State<_TenantStaffBody> {
  late final Future<List<SuperAdminStaffMember>> _staffFuture;

  @override
  void initState() {
    super.initState();
    _staffFuture = widget.loadStaff(widget.tenant.id);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.appBorder,
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text('Inspeksi Staf — ${widget.tenant.name}', style: AppTypography.sectionTitle),
              const SizedBox(height: 4),
              const Text(
                'Pantau akun pemilik, kasir, dan kapster yang terhubung ke toko ini.',
                style: AppTypography.helper,
              ),
              const SizedBox(height: 12),
              Flexible(
                child: FutureBuilder<List<SuperAdminStaffMember>>(
                  future: _staffFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(
                        height: 140,
                        child: Center(child: AppLoadingIndicator()),
                      );
                    }
                    if (snapshot.hasError) {
                      return AppErrorView(
                        title: 'Gagal Memuat Staf',
                        message: SuperAdminFailure.fromError(snapshot.error!).message,
                      );
                    }
                    final members = snapshot.data ?? const [];
                    if (members.isEmpty) {
                      return AppCard(
                        backgroundColor: context.appBackground,
                        child: const Text(
                          'Belum ada akun staf terdaftar pada toko ini.',
                          style: AppTypography.helper,
                        ),
                      );
                    }
                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: members.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final member = members[index];
                        return AppCard(
                          key: Key('sa_staff_card_${member.userId}'),
                          backgroundColor: context.appBackground,
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  AppStatusBadge(
                                    label: member.roleLabel.toUpperCase(),
                                    tone: member.isSuspended
                                        ? AppBadgeTone.danger
                                        : AppBadgeTone.primary,
                                  ),
                                  if (member.chairNumber != null)
                                    Text(
                                      'KURSI #${member.chairNumber.toString().padLeft(2, '0')}',
                                      style: AppTypography.helper.copyWith(
                                        color: AppColors.primaryLight,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(member.fullName, style: AppTypography.cardTitle),
                              if (member.email != null)
                                Text(member.email!, style: AppTypography.helper),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton(
                                  key: Key('sa_staff_toggle_${member.userId}'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: member.isSuspended
                                        ? AppColors.success
                                        : AppColors.dangerText,
                                    side: BorderSide(
                                      color: member.isSuspended
                                          ? AppColors.success
                                          : AppColors.dangerText,
                                    ),
                                    minimumSize: const Size(0, 48),
                                  ),
                                  onPressed: () => Navigator.of(context).pop(
                                    (member: member, suspend: !member.isSuspended),
                                  ),
                                  child: Text(member.isSuspended ? 'Aktifkan' : 'Suspend'),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
