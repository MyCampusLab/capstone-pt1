import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/providers/partner_sales_report_providers.dart';

Future<void> showExpenseEditorSheet(
  BuildContext context, {
  required String tenantId,
  required String initialDate,
  required String todayWib,
  PartnerDailyExpenseItem? existing,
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
      builder: (_) => _ExpenseEditorSheetBody(
        tenantId: tenantId,
        initialDate: existing?.expenseDate ?? initialDate,
        todayWib: todayWib,
        existing: existing,
      ),
    );

class _ExpenseEditorSheetBody extends ConsumerStatefulWidget {
  const _ExpenseEditorSheetBody({
    required this.tenantId,
    required this.initialDate,
    required this.todayWib,
    this.existing,
  });

  final String tenantId;
  final String initialDate;
  final String todayWib;
  final PartnerDailyExpenseItem? existing;

  @override
  ConsumerState<_ExpenseEditorSheetBody> createState() => _ExpenseEditorSheetBodyState();
}

class _ExpenseEditorSheetBodyState extends ConsumerState<_ExpenseEditorSheetBody> {
  late final TextEditingController _descCtrl;
  late final TextEditingController _amountCtrl;
  late DateTime _selectedDate;
  late final DateTime _maxDate;
  bool _isSubmitting = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    final existingAmount = widget.existing?.amount;
    _amountCtrl = TextEditingController(
      text: existingAmount == null
          ? ''
          : (existingAmount == existingAmount.roundToDouble()
              ? existingAmount.round().toString()
              : existingAmount.toStringAsFixed(2)),
    );
    final wibNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    final fallback = DateTime(wibNow.year, wibNow.month, wibNow.day);
    _maxDate = parseIsoDateOrFallback(widget.todayWib, fallback);
    final parsedInitial = parseIsoDateOrFallback(widget.initialDate, _maxDate);
    _selectedDate = parsedInitial.isAfter(_maxDate) ? _maxDate : parsedInitial;
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: _maxDate,
      helpText: 'Pilih Tanggal Pengeluaran',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
      _inlineError = null;
    });
  }

  Future<void> _save() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final description = sanitizeNoteText(_descCtrl.text, maxChars: 200);
    if (description.length < 2) {
      setState(() => _inlineError = 'Keterangan pengeluaran minimal 2 karakter.');
      return;
    }
    final normalizedAmount = _amountCtrl.text.trim().replaceAll(',', '.');
    final amount = double.tryParse(normalizedAmount);
    if (amount == null || !amount.isFinite || amount <= 0 || amount > 100000000) {
      setState(() => _inlineError = 'Nominal pengeluaran harus Rp1 sampai Rp100.000.000.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });

    final isoDate = formatIsoDate(_selectedDate);
    final notifier = ref.read(partnerSalesReportActionProvider.notifier);
    final existing = widget.existing;
    final outcome = existing == null
        ? await notifier.createExpense(
            tenantId: widget.tenantId,
            expenseDate: isoDate,
            description: description,
            amount: amount,
          )
        : await notifier.updateExpense(
            expenseId: existing.id,
            expenseDate: isoDate,
            description: description,
            amount: amount,
          );

    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = outcome.errorMessage ?? 'Gagal menyimpan catatan pengeluaran.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isEdit = widget.existing != null;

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
                        isEdit ? 'Edit Pengeluaran' : 'Catat Pengeluaran',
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
                OutlinedButton.icon(
                  key: const Key('sr_expense_date_btn'),
                  onPressed: _isSubmitting ? null : () => unawaited(_pickDate()),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text(
                    'Tanggal: ${formatIsoDate(_selectedDate)}',
                    style: const TextStyle(fontFeatures: AppTypography.tabular),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('sr_expense_desc_field'),
                  controller: _descCtrl,
                  enabled: !_isSubmitting,
                  maxLength: 200,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Pengeluaran (wajib)',
                    hintText: 'Contoh: Beli sampo, token listrik, pisau cukur',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('sr_expense_amount_field'),
                  controller: _amountCtrl,
                  enabled: !_isSubmitting,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(?:[.,]\d{0,2})?$')),
                  ],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => unawaited(_save()),
                  decoration: const InputDecoration(
                    labelText: 'Nominal (Rp)',
                    prefixText: 'Rp ',
                  ),
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('sr_expense_inline_error'),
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
                const SizedBox(height: 14),
                if (_isSubmitting)
                  const Center(child: AppLoadingIndicator())
                else
                  ElevatedButton.icon(
                    key: const Key('sr_expense_save_btn'),
                    onPressed: () => unawaited(_save()),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(isEdit ? 'Simpan Perubahan' : 'Simpan Pengeluaran'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
