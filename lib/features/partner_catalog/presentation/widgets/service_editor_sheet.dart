import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_catalog/presentation/providers/partner_catalog_providers.dart';

const List<String> _quickServiceGroups = [
  'Haircut',
  'Treatment',
  'Coloring',
  'Add-on',
];

Future<void> showServiceFormSheet(
  BuildContext context, {
  required String tenantId,
  required int suggestedSortOrder,
  List<String> existingGroups = const [],
  PartnerServiceItem? existing,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ServiceFormSheetBody(
        tenantId: tenantId,
        suggestedSortOrder: suggestedSortOrder,
        existingGroups: existingGroups,
        existing: existing,
      ),
    );

class _ServiceFormSheetBody extends ConsumerStatefulWidget {
  const _ServiceFormSheetBody({
    required this.tenantId,
    required this.suggestedSortOrder,
    this.existingGroups = const [],
    this.existing,
  });

  final String tenantId;
  final int suggestedSortOrder;
  final List<String> existingGroups;
  final PartnerServiceItem? existing;

  @override
  ConsumerState<_ServiceFormSheetBody> createState() => _ServiceFormSheetBodyState();
}

class _ServiceFormSheetBodyState extends ConsumerState<_ServiceFormSheetBody> {
  late final TextEditingController _nameController;
  late final TextEditingController _groupController;
  late final TextEditingController _descController;
  late final TextEditingController _priceController;
  late final TextEditingController _priceMaxController;
  late final TextEditingController _durationController;
  late final TextEditingController _sortController;

  late bool _isStartingPrice;
  late double _complexityScore;
  late String _complexityClass;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final defaultGroup =
        widget.existingGroups.isNotEmpty ? widget.existingGroups.first : 'Haircut';
    _nameController = TextEditingController(text: e?.name ?? '');
    _groupController = TextEditingController(text: e?.serviceGroup ?? defaultGroup);
    _descController = TextEditingController(text: e?.description ?? '');
    _priceController = TextEditingController(text: e != null ? e.price.round().toString() : '');
    _priceMaxController = TextEditingController(
      text: e?.priceMax != null ? e!.priceMax!.round().toString() : '',
    );
    _durationController = TextEditingController(text: '${e?.baseDurationMin ?? 25}');
    _sortController = TextEditingController(text: '${e?.sortOrder ?? widget.suggestedSortOrder}');
    _isStartingPrice = e?.isStartingPrice ?? false;
    _complexityScore = (e?.complexityScore ?? 2.5).clamp(1.0, 10.0);
    _complexityClass = e?.complexityClass ?? complexityClassForScore(_complexityScore);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _groupController.dispose();
    _descController.dispose();
    _priceController.dispose();
    _priceMaxController.dispose();
    _durationController.dispose();
    _sortController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final cleanName = sanitizeNoteText(_nameController.text, maxChars: 120);
    if (cleanName.isEmpty) {
      setState(() => _inlineError = 'Nama layanan wajib diisi.');
      return;
    }
    final cleanGroup = sanitizeNoteText(_groupController.text, maxChars: 60);
    if (cleanGroup.isEmpty) {
      setState(() => _inlineError = 'Kategori layanan wajib diisi.');
      return;
    }
    final rawPrice = _priceController.text.trim().replaceAll('.', '');
    final price = double.tryParse(rawPrice);
    if (price == null || !price.isFinite || price < 0 || price > 10000000) {
      setState(() => _inlineError = 'Harga layanan harus angka Rp 0 hingga Rp 10.000.000.');
      return;
    }
    final rawMax = _priceMaxController.text.trim().replaceAll('.', '');
    double? priceMax;
    if (rawMax.isNotEmpty) {
      priceMax = double.tryParse(rawMax);
      if (priceMax == null || !priceMax.isFinite || priceMax < price || priceMax > 10000000) {
        setState(
          () => _inlineError = 'Harga maksimum harus lebih besar atau sama dengan harga dasar.',
        );
        return;
      }
    }
    final duration = int.tryParse(_durationController.text.trim());
    if (duration == null || duration < 5 || duration > 300) {
      setState(() => _inlineError = 'Durasi dasar harus antara 5 hingga 300 menit.');
      return;
    }
    final sortOrder = int.tryParse(_sortController.text.trim());
    if (sortOrder == null || sortOrder < 0 || sortOrder > 9999) {
      setState(() => _inlineError = 'Urutan tampil harus angka 0 sampai 9999.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });
    final outcome = await ref.read(partnerCatalogActionProvider.notifier).saveService(
          tenantId: widget.tenantId,
          serviceId: widget.existing?.id,
          serviceGroup: cleanGroup,
          name: cleanName,
          description: _descController.text,
          price: price,
          priceMax: priceMax,
          isStartingPrice: _isStartingPrice,
          complexityScore: double.parse(_complexityScore.toStringAsFixed(1)),
          complexityClass: _complexityClass,
          baseDurationMin: duration,
          sortOrder: sortOrder,
        );
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan layanan.';
    });
  }

  List<String> _mergedGroupChips() {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in [...widget.existingGroups, ..._quickServiceGroups]) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      if (seen.add(clean.toLowerCase())) out.add(clean);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final stackPairs = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    final groupChips = _mergedGroupChips();
    final isEdit = widget.existing != null;
    final classLabel = switch (_complexityClass) {
      'sedang' => 'Sedang',
      'rumit' => 'Rumit',
      _ => 'Ringan',
    };

    return PopScope(
      canPop: !_isSubmitting,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isEdit ? 'Edit Layanan' : 'Tambah Layanan',
                        style: AppTypography.sectionTitle.copyWith(color: AppColors.primaryLight),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('sm_name_field'),
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Nama Layanan (wajib)',
                    prefixIcon: Icon(Icons.content_cut_rounded),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final g in groupChips)
                      ActionChip(
                        label: Text(g),
                        onPressed: _isSubmitting
                            ? null
                            : () => setState(() => _groupController.text = g),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('sm_group_field'),
                  controller: _groupController,
                  enabled: !_isSubmitting,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Kategori / Grup',
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('sm_desc_field'),
                  controller: _descController,
                  enabled: !_isSubmitting,
                  maxLines: 2,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: 'Deskripsi Singkat (opsional)',
                  ),
                ),
                const SizedBox(height: 8),
                if (stackPairs) ...[
                  TextField(
                    key: const Key('sm_price_field'),
                    controller: _priceController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Harga Dasar (Rp)',
                      prefixText: 'Rp ',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('sm_price_max_field'),
                    controller: _priceMaxController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Harga Maks (opsional)',
                      prefixText: 'Rp ',
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('sm_price_field'),
                          controller: _priceController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Harga Dasar (Rp)',
                            prefixText: 'Rp ',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('sm_price_max_field'),
                          controller: _priceMaxController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Harga Maks (opsional)',
                            prefixText: 'Rp ',
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 4),
                SwitchListTile.adaptive(
                  key: const Key('sm_starting_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Harga "Mulai Dari"', style: AppTypography.cardTitle),
                  subtitle: const Text(
                    'Aktifkan jika tarif bisa naik mengikuti panjang/kondisi rambut.',
                    style: AppTypography.helper,
                  ),
                  value: _isStartingPrice,
                  activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                  activeThumbColor: AppColors.primary,
                  onChanged: _isSubmitting ? null : (v) => setState(() => _isStartingPrice = v),
                ),
                const SizedBox(height: 8),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Kerumitan Fuzzy (X1)', style: AppTypography.cardTitle),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: AppStatusBadge(
                              label: '${_complexityScore.toStringAsFixed(1)} · $classLabel',
                              tone: switch (_complexityClass) {
                                'sedang' => AppBadgeTone.warning,
                                'rumit' => AppBadgeTone.danger,
                                _ => AppBadgeTone.success,
                              },
                              compact: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final cls in const [
                            (key: 'ringan', label: 'Ringan'),
                            (key: 'sedang', label: 'Sedang'),
                            (key: 'rumit', label: 'Rumit'),
                          ])
                            ChoiceChip(
                              key: Key('sm_class_${cls.key}'),
                              label: Text(cls.label),
                              selected: _complexityClass == cls.key,
                              onSelected: _isSubmitting
                                  ? null
                                  : (_) {
                                      setState(() {
                                        _complexityClass = cls.key;
                                        _complexityScore = defaultScoreForClass(cls.key);
                                      });
                                    },
                            ),
                        ],
                      ),
                      Slider(
                        key: const Key('sm_complexity_slider'),
                        value: _complexityScore,
                        min: 1,
                        max: 10,
                        divisions: 90,
                        activeColor: AppColors.primary,
                        onChanged: _isSubmitting
                            ? null
                            : (v) {
                                final snapped = (v * 10).round() / 10;
                                setState(() {
                                  _complexityScore = snapped;
                                  _complexityClass = complexityClassForScore(snapped);
                                });
                              },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (stackPairs) ...[
                  TextField(
                    key: const Key('sm_duration_field'),
                    controller: _durationController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Durasi Dasar (mnt)',
                      hintText: '5–300',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('sm_sort_field'),
                    controller: _sortController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Urutan Tampil',
                      hintText: '0–9999',
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('sm_duration_field'),
                          controller: _durationController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Durasi Dasar (mnt)',
                            hintText: '5–300',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('sm_sort_field'),
                          controller: _sortController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Urutan Tampil',
                            hintText: '0–9999',
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('sm_inline_error_banner'),
                    padding: const EdgeInsets.all(10),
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
                const SizedBox(height: 16),
                if (_isSubmitting)
                  const Center(child: AppLoadingIndicator())
                else
                  ElevatedButton.icon(
                    key: const Key('sm_save_btn'),
                    onPressed: () => unawaited(_submit()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(isEdit ? 'Simpan Perubahan' : 'Simpan Layanan'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
