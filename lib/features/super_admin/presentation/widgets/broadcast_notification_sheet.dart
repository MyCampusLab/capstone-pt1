import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

typedef BroadcastSubmission = ({
  BroadcastScope scope,
  String title,
  String body,
  String? tenantId,
});

Future<BroadcastSubmission?> showBroadcastNotificationSheet(
  BuildContext context, {
  required List<SuperAdminTenantItem> tenants,
}) {
  return showModalBottomSheet<BroadcastSubmission>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.appSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => _BroadcastSheetBody(tenants: tenants),
  );
}

class _BroadcastSheetBody extends StatefulWidget {
  const _BroadcastSheetBody({required this.tenants});

  final List<SuperAdminTenantItem> tenants;

  @override
  State<_BroadcastSheetBody> createState() => _BroadcastSheetBodyState();
}

class _BroadcastSheetBodyState extends State<_BroadcastSheetBody> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  BroadcastScope _scope = BroadcastScope.allPartners;
  String? _selectedTenantId;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    if (widget.tenants.isNotEmpty) {
      _selectedTenantId = widget.tenants.first.id;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final cleanTitle = sanitizeNoteText(_titleCtrl.text, maxChars: 100);
    final cleanBody = sanitizeNoteText(_bodyCtrl.text, maxChars: 400);
    if (_scope == BroadcastScope.tenantStaff &&
        (_selectedTenantId == null || _selectedTenantId!.isEmpty)) {
      setState(() => _inlineError = 'Pilih toko tujuan terlebih dahulu.');
      return;
    }
    if (cleanTitle.runes.length < 3) {
      setState(() => _inlineError = 'Judul wajib diisi minimal 3 karakter.');
      return;
    }
    if (cleanBody.runes.length < 5) {
      setState(() => _inlineError = 'Isi pesan wajib diisi minimal 5 karakter.');
      return;
    }
    Navigator.of(context).pop(
      (
        scope: _scope,
        title: cleanTitle,
        body: cleanBody,
        tenantId: _scope == BroadcastScope.tenantStaff ? _selectedTenantId : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
        child: SingleChildScrollView(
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
              const SizedBox(height: 14),
              const Text('Broadcast Notifikasi', style: AppTypography.sectionTitle),
              const SizedBox(height: 4),
              const Text(
                'Kirim pengumuman sistem ke grup pengguna aktif (maks. 500 akun per kirim).',
                style: AppTypography.helper,
              ),
              const SizedBox(height: 14),
              if (_inlineError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSolid,
                    borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  ),
                  child: Text(
                    _inlineError!,
                    style: AppTypography.helper.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              Text(
                'Target Penerima',
                style: AppTypography.helper.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final scope in BroadcastScope.values)
                    ChoiceChip(
                      key: Key('sa_broadcast_scope_${scope.dbValue}'),
                      label: Text(scope.label),
                      selected: _scope == scope,
                      onSelected: (selected) {
                        if (!selected) return;
                        setState(() {
                          _scope = scope;
                          _inlineError = null;
                        });
                      },
                    ),
                ],
              ),
              if (_scope == BroadcastScope.tenantStaff) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('sa_broadcast_tenant_dropdown'),
                  isExpanded: true,
                  initialValue: widget.tenants.any((t) => t.id == _selectedTenantId)
                      ? _selectedTenantId
                      : null,
                  dropdownColor: context.appSurfaceElevated,
                  decoration: const InputDecoration(labelText: 'Pilih Toko Mitra'),
                  items: [
                    for (final tenant in widget.tenants)
                      DropdownMenuItem(
                        value: tenant.id,
                        child: Text(
                          tenant.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _selectedTenantId = value),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const Key('sa_broadcast_title_field'),
                controller: _titleCtrl,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Judul Pengumuman',
                  hintText: 'Contoh: Jadwal Maintenance Sistem',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('sa_broadcast_body_field'),
                controller: _bodyCtrl,
                minLines: 3,
                maxLines: 5,
                maxLength: 400,
                decoration: const InputDecoration(
                  labelText: 'Isi Pesan',
                  hintText: 'Tulis informasi singkat dan jelas untuk penerima.',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('sa_broadcast_submit_btn'),
                  onPressed: _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: context.appOnAccent,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  label: const Text(
                    'Kirim Broadcast',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
