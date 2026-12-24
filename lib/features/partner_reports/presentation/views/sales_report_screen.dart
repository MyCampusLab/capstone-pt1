import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/providers/partner_sales_report_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/widgets/expense_editor_sheet.dart';
import 'package:go_router/go_router.dart';

enum _ExportChoice { csv, copy }

class SalesReportScreen extends ConsumerStatefulWidget {
  const SalesReportScreen({super.key});

  @override
  ConsumerState<SalesReportScreen> createState() => _SalesReportScreenState();
}

class _SalesReportScreenState extends ConsumerState<SalesReportScreen> {
  bool _isModalOpen = false;

  Future<void> _runWithModalGuard(Future<void> Function() action) async {
    if (_isModalOpen) return;
    _isModalOpen = true;
    try {
      await action();
    } finally {
      _isModalOpen = false;
    }
  }

  void _stepAnchor(PartnerSalesReportData data, int direction) {
    final wibNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    final fallback = DateTime(wibNow.year, wibNow.month, wibNow.day);
    final anchor = parseIsoDateOrFallback(data.anchorDate, fallback);
    final today = parseIsoDateOrFallback(data.todayWib, anchor);
    DateTime next;
    switch (data.period) {
      case SalesReportPeriod.daily:
        next = DateTime(anchor.year, anchor.month, anchor.day + direction);
      case SalesReportPeriod.weekly:
        next = DateTime(anchor.year, anchor.month, anchor.day + (7 * direction));
      case SalesReportPeriod.monthly:
        next = DateTime(anchor.year, anchor.month + direction);
    }
    if (next.isAfter(today)) {
      next = today;
    }
    ref.read(salesReportAnchorDateProvider.notifier).state = formatIsoDate(next);
  }

  Future<void> _confirmAndDeleteExpense(PartnerDailyExpenseItem expense) async {
    var confirmed = false;
    await _runWithModalGuard(() async {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppModalDialog(
          title: 'Hapus Pengeluaran?',
          content: Text(
            'Hapus "${expense.description}" sebesar ${formatRupiah(expense.amount)} dari pembukuan?',
            style: AppTypography.body,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              key: const Key('sr_confirm_delete_expense_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dangerSolid,
                foregroundColor: AppColors.textPrimary,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      confirmed = result ?? false;
    });
    // Execute AFTER modal guard clears so success/error SnackBars are never suppressed (H2).
    if (!confirmed || !mounted) return;
    await ref.read(partnerSalesReportActionProvider.notifier).deleteExpense(expense.id);
  }

  Future<void> _openAndRunExport(PartnerSalesReportData data) async {
    _ExportChoice? choice;
    await _runWithModalGuard(() async {
      choice = await showModalBottomSheet<_ExportChoice>(
        context: context,
        backgroundColor: context.appSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetContext) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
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
                const Text('Ekspor Laporan Kas', style: AppTypography.sectionTitle),
                const SizedBox(height: 4),
                const Text(
                  'File CSV dilengkapi BOM UTF-8 dan proteksi formula spreadsheet.',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: 14),
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    key: const Key('sr_export_csv_tile'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                      side: BorderSide(color: context.appBorder),
                    ),
                    leading: const Icon(Icons.table_chart_outlined, color: AppColors.primary),
                    title: const Text('Simpan File CSV', style: AppTypography.cardTitle),
                    subtitle: const Text(
                      'Untuk dibuka di Excel / Google Sheets',
                      style: AppTypography.helper,
                    ),
                    onTap: () => Navigator.of(sheetContext).pop(_ExportChoice.csv),
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    key: const Key('sr_copy_summary_tile'),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                      side: BorderSide(color: context.appBorder),
                    ),
                    leading: const Icon(Icons.copy_rounded, color: AppColors.primary),
                    title: const Text('Salin Ringkasan Teks', style: AppTypography.cardTitle),
                    subtitle: const Text(
                      'Siap ditempel ke WhatsApp pemilik',
                      style: AppTypography.helper,
                    ),
                    onTap: () => Navigator.of(sheetContext).pop(_ExportChoice.copy),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
    if (!mounted || choice == null) return;
    if (choice == _ExportChoice.csv) {
      await ref.read(partnerSalesReportActionProvider.notifier).exportCsv(data);
      return;
    }
    final summaryText = buildSalesReportPlainSummary(data);
    await Clipboard.setData(ClipboardData(text: summaryText));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Ringkasan laporan kas disalin ke clipboard.'),
          backgroundColor: context.appSurfaceElevated,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final reportAsync = ref.watch(partnerSalesReportProvider);
    final actionState = ref.watch(partnerSalesReportActionProvider);
    final selectedPeriod = ref.watch(salesReportPeriodProvider);

    ref.listen<PartnerSalesReportActionState>(partnerSalesReportActionProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        if (!_isModalOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        }
        ref.read(partnerSalesReportActionProvider.notifier).clearMessages();
        return;
      }
      final info = next.infoMessage;
      if (info != null && info != previous?.infoMessage) {
        if (!_isModalOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
            );
        }
        ref.read(partnerSalesReportActionProvider.notifier).clearMessages();
      }
    });

    final report = reportAsync.hasError ? null : reportAsync.valueOrNull;
    final isConnected = report?.isRealtimeConnected ?? false;
    final canMutate = (report?.tenantIsActive ?? false) && !actionState.isAnyBusy;
    final stackPairs = MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text('Laporan Kas'),
        actions: [
          if (report != null) ...[
            Center(
              child: AppStatusBadge(
                key: const Key('sr_live_pill'),
                label: isConnected ? 'LIVE' : 'TERJEDA',
                tone: isConnected ? AppBadgeTone.success : AppBadgeTone.warning,
                showDot: true,
                compact: true,
              ),
            ),
            IconButton(
              key: const Key('sr_export_btn'),
              tooltip: 'Ekspor laporan',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: actionState.isAnyBusy
                  ? null
                  : () => unawaited(_openAndRunExport(report)),
              icon: const Icon(Icons.ios_share_rounded),
            ),
          ],
        ],
      ),
      floatingActionButton: report != null && report.tenantIsActive
          ? FloatingActionButton.extended(
              key: const Key('sr_add_expense_btn'),
              backgroundColor: canMutate ? AppColors.primary : context.appSurfaceElevated,
              foregroundColor: canMutate ? context.appOnAccent : AppColors.textMuted,
              onPressed: canMutate
                  ? () => unawaited(
                        _runWithModalGuard(
                          () => showExpenseEditorSheet(
                            context,
                            tenantId: report.tenantId,
                            initialDate: report.anchorDate,
                            todayWib: report.todayWib,
                          ),
                        ),
                      )
                  : null,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Catat Pengeluaran'),
            )
          : null,
      body: SafeArea(
        child: reportAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerSalesReportFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Laporan Kas',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerSalesReportProvider);
              },
            );
          },
          data: (data) {
            final s = data.summary;
            final dateLabel = data.startDate == data.endDate
                ? data.startDate
                : '${data.startDate} – ${data.endDate}';

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(partnerSalesReportProvider);
                await ref.read(partnerSalesReportProvider.future).catchError((_) => data);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                children: [
                  if (!data.tenantIsActive) ...[
                    Container(
                      key: const Key('sr_inactive_tenant_banner'),
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                        border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
                      ),
                      child: Text(
                        'Toko sedang dinonaktifkan oleh Super Admin. Pencatatan pengeluaran dikunci sementara, laporan tetap dapat dilihat dan diekspor.',
                        style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                  // 1. Period & Date Controls
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final period in SalesReportPeriod.values)
                        ChoiceChip(
                          key: Key('sr_period_${period.dbValue}'),
                          label: Text(period.label),
                          selected: selectedPeriod == period,
                          onSelected: (_) {
                            ref.read(salesReportPeriodProvider.notifier).state = period;
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AppCard(
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('sr_prev_date_btn'),
                          tooltip: 'Periode sebelumnya',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: () => _stepAnchor(data, -1),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                dateLabel,
                                textAlign: TextAlign.center,
                                style: AppTypography.monoMetric.copyWith(
                                  fontSize: 15,
                                ),
                              ),
                              if (data.canStepNext)
                                TextButton(
                                  key: const Key('sr_today_btn'),
                                  onPressed: () =>
                                      ref.read(salesReportAnchorDateProvider.notifier).state = null,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                  ),
                                  child: const Text('Kembali ke Hari Ini'),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('sr_next_date_btn'),
                          tooltip: 'Periode berikutnya',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: data.canStepNext ? () => _stepAnchor(data, 1) : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 2. Hero Net Revenue Card
                  AppCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Laba Bersih (${data.period.label})',
                          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatRupiah(s.netRevenue),
                            key: const Key('sr_net_revenue_text'),
                            maxLines: 1,
                            style: AppTypography.monoDisplay.copyWith(
                              fontSize: 28,
                              color: s.netRevenue < 0
                                  ? AppColors.dangerText
                                  : AppColors.primaryLight,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (stackPairs) ...[
                          _MetricLine(
                            label: 'Omzet Layanan (${s.completedCount} selesai)',
                            value: formatRupiah(s.grossServiceRevenue),
                          ),
                          const SizedBox(height: 6),
                          _MetricLine(
                            label: 'Biaya Admin Refund',
                            value: formatRupiah(s.refundFeeRevenue),
                          ),
                          const SizedBox(height: 6),
                          _MetricLine(
                            label: 'Total Pengeluaran',
                            value: formatRupiah(s.totalExpenses),
                            valueColor: AppColors.dangerText,
                          ),
                        ] else ...[
                          Row(
                            children: [
                              Expanded(
                                child: _MetricChip(
                                  label: 'Omzet (${s.completedCount})',
                                  value: formatRupiah(s.grossServiceRevenue),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _MetricChip(
                                  label: 'Admin Refund',
                                  value: formatRupiah(s.refundFeeRevenue),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _MetricLine(
                            label: 'Total Pengeluaran Operasional',
                            value: '- ${formatRupiah(s.totalExpenses)}',
                            valueColor: AppColors.dangerText,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (s.unreconciledNotifications > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      key: const Key('sr_unreconciled_banner'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                        border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${s.unreconciledNotifications} notifikasi QRIS belum cocok pada periode ini. Periksa di menu Verifikasi Pembayaran.',
                              style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // 3. Payment Method Breakdown
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Rincian Metode Pembayaran', style: AppTypography.sectionTitle),
                        const SizedBox(height: 10),
                        _MetricLine(label: 'Tunai', value: formatRupiah(s.cashTotal)),
                        Divider(color: context.appBorder, height: 16),
                        _MetricLine(label: 'QRIS', value: formatRupiah(s.qrisTotal)),
                        Divider(color: context.appBorder, height: 16),
                        _MetricLine(
                          label: 'Transfer Manual',
                          value: formatRupiah(s.transferManualTotal),
                        ),
                      ],
                    ),
                  ),
                  if (data.barberCommissions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _BarberCommissionCard(
                      commissions: data.barberCommissions,
                      totalCommission: s.totalBarberCommission,
                      netAfterCommission: s.netAfterCommission,
                      onManageBarbers: () =>
                          unawaited(context.push(AppRoutes.partnerBarbers)),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // 4. Daily Recap Breakdown (for multi-day or single-day transparency)
                  if (data.dailyRows.isNotEmpty) ...[
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Rekap Harian', style: AppTypography.sectionTitle),
                          const SizedBox(height: 8),
                          for (var i = 0; i < data.dailyRows.length; i++) ...[
                            if (i > 0) Divider(color: context.appBorder, height: 16),
                            _DailyRowTile(row: data.dailyRows[i]),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 5. Operational Expenses Ledger
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Pengeluaran Operasional', style: AppTypography.sectionTitle),
                            ),
                            Text(
                              '${data.expenses.length} item',
                              style: AppTypography.helper.copyWith(
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (data.expensesTruncated) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                            ),
                            child: Text(
                              'Menampilkan 500 pengeluaran terbaru. Total laba bersih tetap dihitung dari seluruh data.',
                              style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                            ),
                          ),
                        ],
                        if (data.expenses.isEmpty)
                          const AppEmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'Belum Ada Pengeluaran',
                            message: 'Catat biaya operasional seperti listrik, sampo, atau perlengkapan.',
                          )
                        else
                          for (var i = 0; i < data.expenses.length; i++) ...[
                            if (i > 0) Divider(color: context.appBorder, height: 16),
                            _ExpenseRowTile(
                              expense: data.expenses[i],
                              canMutate: canMutate,
                              isDeleting:
                                  actionState.isBusyFor('expense_delete_${data.expenses[i].id}'),
                              onEdit: () => unawaited(
                                _runWithModalGuard(
                                  () => showExpenseEditorSheet(
                                    context,
                                    tenantId: data.tenantId,
                                    initialDate: data.anchorDate,
                                    todayWib: data.todayWib,
                                    existing: data.expenses[i],
                                  ),
                                ),
                              ),
                              onDelete: () => unawaited(
                                _confirmAndDeleteExpense(data.expenses[i]),
                              ),
                            ),
                          ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.appSurfaceElevated,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          border: Border.all(color: context.appBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.helper),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: AppTypography.monoMetric.copyWith(fontSize: 15),
              ),
            ),
          ],
        ),
      );
}

class _MetricLine extends StatelessWidget {
  const _MetricLine({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(label, style: AppTypography.body.copyWith(color: AppColors.textSecondary)),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: AppTypography.monoMetric.copyWith(
                  fontSize: 15,
                  color: valueColor ?? AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      );
}

class _DailyRowTile extends StatelessWidget {
  const _DailyRowTile({required this.row});

  final SalesReportDailyRow row;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.queueDate,
                  style: AppTypography.monoMetric.copyWith(fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatRupiah(row.netRevenue),
                    maxLines: 1,
                    style: AppTypography.monoMetric.copyWith(
                      fontSize: 15,
                      color: row.netRevenue < 0 ? AppColors.dangerText : AppColors.primaryLight,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${row.completedCount} selesai · Omzet ${formatRupiah(row.grossServiceRevenue)} · Biaya ${formatRupiah(row.totalExpenses)}',
            style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
          ),
        ],
      );
}

class _ExpenseRowTile extends StatelessWidget {
  const _ExpenseRowTile({
    required this.expense,
    required this.canMutate,
    required this.isDeleting,
    required this.onEdit,
    required this.onDelete,
  });

  final PartnerDailyExpenseItem expense;
  final bool canMutate;
  final bool isDeleting;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expense.description, style: AppTypography.cardTitle),
                const SizedBox(height: 2),
                Text(
                  '${expense.expenseDate} · ${expense.recordedByName}',
                  style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
                ),
                const SizedBox(height: 4),
                Text(
                  formatRupiah(expense.amount),
                  style: AppTypography.monoMetric.copyWith(
                    fontSize: 15,
                    color: AppColors.dangerText,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('sr_edit_expense_${expense.id}'),
            tooltip: 'Edit pengeluaran',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: canMutate ? onEdit : null,
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
          IconButton(
            key: Key('sr_delete_expense_${expense.id}'),
            tooltip: 'Hapus pengeluaran',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: canMutate && !isDeleting ? onDelete : null,
            icon: isDeleting
                ? const AppLoadingIndicator.button(size: 16)
                : const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.dangerText,
                  ),
          ),
        ],
      );
}

class _BarberCommissionCard extends StatelessWidget {
  const _BarberCommissionCard({
    required this.commissions,
    required this.totalCommission,
    required this.netAfterCommission,
    required this.onManageBarbers,
  });

  final List<BarberCommissionItem> commissions;
  final double totalCommission;
  final double netAfterCommission;
  final VoidCallback onManageBarbers;

  @override
  Widget build(BuildContext context) {
    final hasUnsetRate =
        commissions.any((b) => b.isActive && b.commissionRate == null);
    return AppCard(
      key: const Key('sr_commission_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              const Text('Rekap Komisi Kapster', style: AppTypography.sectionTitle),
              if (hasUnsetRate)
                TextButton(
                  key: const Key('sr_manage_barbers_commission_btn'),
                  onPressed: onManageBarbers,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Atur Komisi'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _MetricLine(
            label: 'Total Kewajiban Komisi',
            value: formatRupiah(totalCommission),
            valueColor: AppColors.warning,
          ),
          const SizedBox(height: 6),
          _MetricLine(
            label: 'Sisa Kas Setelah Komisi',
            value: formatRupiah(netAfterCommission),
            valueColor: netAfterCommission < 0
                ? AppColors.dangerText
                : AppColors.primaryLight,
          ),
          Divider(color: context.appBorder, height: 20),
          for (var i = 0; i < commissions.length; i++) ...[
            if (i > 0) Divider(color: context.appBorder, height: 16),
            _BarberCommissionRow(item: commissions[i]),
          ],
        ],
      ),
    );
  }
}

class _BarberCommissionRow extends StatelessWidget {
  const _BarberCommissionRow({required this.item});

  final BarberCommissionItem item;

  @override
  Widget build(BuildContext context) {
    final rate = item.commissionRate;
    final rateText = rate == null
        ? 'Komisi belum diatur'
        : '${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 1)}%';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: context.appSurfaceElevated,
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            border: Border.all(color: context.appBorder),
          ),
          child: Text(
            'K${item.chairNumber}',
            style: AppTypography.monoMetric.copyWith(fontSize: 12),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(item.barberName, style: AppTypography.cardTitle),
                  AppStatusBadge(
                    label: rateText,
                    tone: rate == null ? AppBadgeTone.warning : AppBadgeTone.info,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${item.completedCount} selesai • Omzet ${formatRupiah(item.grossServiceRevenue)}',
                style: AppTypography.helper,
              ),
              const SizedBox(height: 2),
              Text(
                'Hak Kapster: ${formatRupiah(item.commissionAmount)}',
                style: AppTypography.monoMetric.copyWith(
                  fontSize: 13,
                  color: rate == null ? AppColors.textMuted : AppColors.success,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
