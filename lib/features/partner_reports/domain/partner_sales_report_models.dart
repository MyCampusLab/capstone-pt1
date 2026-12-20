import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/csv_export_formatter.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum SalesReportPeriod {
  daily('daily', 'Harian'),
  weekly('weekly', 'Mingguan'),
  monthly('monthly', 'Bulanan');

  const SalesReportPeriod(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static SalesReportPeriod fromDb(String? raw) => switch (raw?.trim().toLowerCase()) {
        'weekly' => SalesReportPeriod.weekly,
        'monthly' => SalesReportPeriod.monthly,
        _ => SalesReportPeriod.daily,
      };
}

int _parseInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) {
    final asInt = int.tryParse(raw.trim());
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(raw.trim());
    if (asDouble != null && asDouble.isFinite) return asDouble.round();
  }
  return fallback;
}

double _parseDouble(Object? raw, {double fallback = 0}) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

String _parseString(Object? raw, {String fallback = ''}) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is DateTime) return raw.toUtc();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
  return null;
}

final RegExp _isoDateRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String formatIsoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime parseIsoDateOrFallback(String? raw, DateTime fallback) {
  final clean = raw?.trim() ?? '';
  if (!_isoDateRegex.hasMatch(clean)) return DateTime(fallback.year, fallback.month, fallback.day);
  final parsed = DateTime.tryParse(clean);
  if (parsed == null) return DateTime(fallback.year, fallback.month, fallback.day);
  return DateTime(parsed.year, parsed.month, parsed.day);
}

@immutable
class SalesReportSummary {
  const SalesReportSummary({
    required this.completedCount,
    required this.grossServiceRevenue,
    required this.refundFeeRevenue,
    required this.cashTotal,
    required this.qrisTotal,
    required this.transferManualTotal,
    required this.totalExpenses,
    required this.netRevenue,
    required this.unreconciledNotifications,
  });

  factory SalesReportSummary.fromMap(Map<String, dynamic> map) => SalesReportSummary(
        completedCount: _parseInt(map['completed_count']),
        grossServiceRevenue: _parseDouble(map['gross_service_revenue']),
        refundFeeRevenue: _parseDouble(map['refund_fee_revenue']),
        cashTotal: _parseDouble(map['cash_total']),
        qrisTotal: _parseDouble(map['qris_total']),
        transferManualTotal: _parseDouble(map['transfer_manual_total']),
        totalExpenses: _parseDouble(map['total_expenses']),
        netRevenue: _parseDouble(map['net_revenue']),
        unreconciledNotifications: _parseInt(map['unreconciled_notifications']),
      );

  static const SalesReportSummary empty = SalesReportSummary(
    completedCount: 0,
    grossServiceRevenue: 0,
    refundFeeRevenue: 0,
    cashTotal: 0,
    qrisTotal: 0,
    transferManualTotal: 0,
    totalExpenses: 0,
    netRevenue: 0,
    unreconciledNotifications: 0,
  );

  final int completedCount;
  final double grossServiceRevenue;
  final double refundFeeRevenue;
  final double cashTotal;
  final double qrisTotal;
  final double transferManualTotal;
  final double totalExpenses;
  final double netRevenue;
  final int unreconciledNotifications;

  double get grossTotalWithFees => grossServiceRevenue + refundFeeRevenue;
}

@immutable
class SalesReportDailyRow {
  const SalesReportDailyRow({
    required this.queueDate,
    required this.completedCount,
    required this.grossServiceRevenue,
    required this.refundFeeRevenue,
    required this.cashTotal,
    required this.qrisTotal,
    required this.transferManualTotal,
    required this.totalExpenses,
    required this.netRevenue,
    required this.unreconciledNotifications,
  });

  factory SalesReportDailyRow.fromMap(Map<String, dynamic> map) => SalesReportDailyRow(
        queueDate: _parseString(map['queue_date']),
        completedCount: _parseInt(map['completed_count']),
        grossServiceRevenue: _parseDouble(map['gross_service_revenue']),
        refundFeeRevenue: _parseDouble(map['refund_fee_revenue']),
        cashTotal: _parseDouble(map['cash_total']),
        qrisTotal: _parseDouble(map['qris_total']),
        transferManualTotal: _parseDouble(map['transfer_manual_total']),
        totalExpenses: _parseDouble(map['total_expenses']),
        netRevenue: _parseDouble(map['net_revenue']),
        unreconciledNotifications: _parseInt(map['unreconciled_notifications']),
      );

  final String queueDate;
  final int completedCount;
  final double grossServiceRevenue;
  final double refundFeeRevenue;
  final double cashTotal;
  final double qrisTotal;
  final double transferManualTotal;
  final double totalExpenses;
  final double netRevenue;
  final int unreconciledNotifications;
}

@immutable
class PartnerDailyExpenseItem {
  const PartnerDailyExpenseItem({
    required this.id,
    required this.tenantId,
    required this.expenseDate,
    required this.description,
    required this.amount,
    this.recordedByUserId,
    this.recordedByName = 'Staf',
    this.createdAt,
  });

  factory PartnerDailyExpenseItem.fromMap(Map<String, dynamic> map) => PartnerDailyExpenseItem(
        id: _parseString(map['id']),
        tenantId: _parseString(map['tenant_id']),
        expenseDate: _parseString(map['expense_date']),
        description: _parseString(map['description']),
        amount: _parseDouble(map['amount']),
        recordedByUserId: map['recorded_by_user_id'] is String
            ? (map['recorded_by_user_id'] as String).trim()
            : null,
        recordedByName: _parseString(map['recorded_by_name'], fallback: 'Staf'),
        createdAt: _parseDateTime(map['created_at']),
      );

  final String id;
  final String tenantId;
  final String expenseDate;
  final String description;
  final double amount;
  final String? recordedByUserId;
  final String recordedByName;
  final DateTime? createdAt;
}

@immutable
class PartnerSalesReportData {
  const PartnerSalesReportData({
    required this.tenantId,
    required this.tenantName,
    required this.tenantSlug,
    required this.tenantIsActive,
    required this.period,
    required this.anchorDate,
    required this.todayWib,
    required this.startDate,
    required this.endDate,
    required this.summary,
    required this.dailyRows,
    required this.expenses,
    this.expensesTruncated = false,
    this.isRealtimeConnected = false,
  });

  factory PartnerSalesReportData.fromMap(Map<String, dynamic> map) {
    final rawSummary = map['summary'];
    final summary = rawSummary is Map<String, dynamic>
        ? SalesReportSummary.fromMap(rawSummary)
        : rawSummary is Map
            ? SalesReportSummary.fromMap(Map<String, dynamic>.from(rawSummary))
            : SalesReportSummary.empty;

    final dailyRows = <SalesReportDailyRow>[];
    final rawDaily = map['daily_rows'];
    if (rawDaily is List) {
      for (final row in rawDaily) {
        if (row is Map<String, dynamic>) {
          dailyRows.add(SalesReportDailyRow.fromMap(row));
        } else if (row is Map) {
          dailyRows.add(SalesReportDailyRow.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    final expenses = <PartnerDailyExpenseItem>[];
    final rawExpenses = map['expenses'];
    if (rawExpenses is List) {
      for (final row in rawExpenses) {
        if (row is Map<String, dynamic>) {
          expenses.add(PartnerDailyExpenseItem.fromMap(row));
        } else if (row is Map) {
          expenses.add(PartnerDailyExpenseItem.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    return PartnerSalesReportData(
      tenantId: _parseString(map['tenant_id']),
      tenantName: _parseString(map['tenant_name'], fallback: 'Barbershop'),
      tenantSlug: _parseString(map['tenant_slug']),
      tenantIsActive: map['tenant_is_active'] == true,
      period: SalesReportPeriod.fromDb(map['period'] as String?),
      anchorDate: _parseString(map['anchor_date']),
      todayWib: _parseString(map['today_wib']),
      startDate: _parseString(map['start_date']),
      endDate: _parseString(map['end_date']),
      summary: summary,
      dailyRows: List<SalesReportDailyRow>.unmodifiable(dailyRows),
      expenses: List<PartnerDailyExpenseItem>.unmodifiable(expenses),
      expensesTruncated: map['expenses_truncated'] == true,
    );
  }

  final String tenantId;
  final String tenantName;
  final String tenantSlug;
  final bool tenantIsActive;
  final SalesReportPeriod period;
  final String anchorDate;
  final String todayWib;
  final String startDate;
  final String endDate;
  final SalesReportSummary summary;
  final List<SalesReportDailyRow> dailyRows;
  final List<PartnerDailyExpenseItem> expenses;
  final bool expensesTruncated;
  final bool isRealtimeConnected;

  bool get canStepNext => endDate.compareTo(todayWib) < 0;

  PartnerSalesReportData copyWith({bool? isRealtimeConnected}) => PartnerSalesReportData(
        tenantId: tenantId,
        tenantName: tenantName,
        tenantSlug: tenantSlug,
        tenantIsActive: tenantIsActive,
        period: period,
        anchorDate: anchorDate,
        todayWib: todayWib,
        startDate: startDate,
        endDate: endDate,
        summary: summary,
        dailyRows: dailyRows,
        expenses: expenses,
        expensesTruncated: expensesTruncated,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

String buildSalesReportPlainSummary(PartnerSalesReportData data) {
  final range = data.startDate == data.endDate
      ? data.startDate
      : '${data.startDate} s.d. ${data.endDate}';
  final s = data.summary;
  final buf = StringBuffer()
    ..writeln('Laporan Kas ${data.tenantName}')
    ..writeln('Periode: ${data.period.label} ($range)')
    ..writeln('Antrean Selesai: ${s.completedCount}')
    ..writeln('Omzet Layanan: ${formatRupiah(s.grossServiceRevenue)}')
    ..writeln('Biaya Admin Refund: ${formatRupiah(s.refundFeeRevenue)}')
    ..writeln('  - Tunai: ${formatRupiah(s.cashTotal)}')
    ..writeln('  - QRIS: ${formatRupiah(s.qrisTotal)}')
    ..writeln('  - Transfer Manual: ${formatRupiah(s.transferManualTotal)}')
    ..writeln('Total Pengeluaran: ${formatRupiah(s.totalExpenses)}')
    ..write('Laba Bersih: ${formatRupiah(s.netRevenue)}');
  if (s.unreconciledNotifications > 0) {
    buf.write('\nNotifikasi QRIS Belum Cocok: ${s.unreconciledNotifications}');
  }
  return buf.toString();
}

String buildSalesReportCsv(PartnerSalesReportData data) {
  String numStr(double v) => v.toStringAsFixed(2);
  final headers = <String>[
    'jenis_baris',
    'tanggal',
    'toko',
    'keterangan',
    'antrean_selesai',
    'omzet_layanan',
    'biaya_admin_refund',
    'tunai',
    'qris',
    'transfer_manual',
    'pengeluaran',
    'laba_bersih',
    'notifikasi_belum_cocok',
    'dicatat_oleh',
  ];

  final rows = <List<({String value, bool isNumeric})>>[
    [
      (value: 'RINGKASAN', isNumeric: false),
      (value: '${data.startDate}..${data.endDate}', isNumeric: false),
      (value: data.tenantName, isNumeric: false),
      (value: 'Periode ${data.period.label}', isNumeric: false),
      (value: '${data.summary.completedCount}', isNumeric: true),
      (value: numStr(data.summary.grossServiceRevenue), isNumeric: true),
      (value: numStr(data.summary.refundFeeRevenue), isNumeric: true),
      (value: numStr(data.summary.cashTotal), isNumeric: true),
      (value: numStr(data.summary.qrisTotal), isNumeric: true),
      (value: numStr(data.summary.transferManualTotal), isNumeric: true),
      (value: numStr(data.summary.totalExpenses), isNumeric: true),
      (value: numStr(data.summary.netRevenue), isNumeric: true),
      (value: '${data.summary.unreconciledNotifications}', isNumeric: true),
      (value: '', isNumeric: false),
    ],
    for (final r in data.dailyRows)
      [
        (value: 'REKAP_HARIAN', isNumeric: false),
        (value: r.queueDate, isNumeric: false),
        (value: data.tenantName, isNumeric: false),
        (value: '', isNumeric: false),
        (value: '${r.completedCount}', isNumeric: true),
        (value: numStr(r.grossServiceRevenue), isNumeric: true),
        (value: numStr(r.refundFeeRevenue), isNumeric: true),
        (value: numStr(r.cashTotal), isNumeric: true),
        (value: numStr(r.qrisTotal), isNumeric: true),
        (value: numStr(r.transferManualTotal), isNumeric: true),
        (value: numStr(r.totalExpenses), isNumeric: true),
        (value: numStr(r.netRevenue), isNumeric: true),
        (value: '${r.unreconciledNotifications}', isNumeric: true),
        (value: '', isNumeric: false),
      ],
    for (final e in data.expenses)
      [
        (value: 'PENGELUARAN', isNumeric: false),
        (value: e.expenseDate, isNumeric: false),
        (value: data.tenantName, isNumeric: false),
        (value: e.description, isNumeric: false),
        (value: '0', isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: numStr(e.amount), isNumeric: true),
        (value: '0.00', isNumeric: true),
        (value: '0', isNumeric: true),
        (value: e.recordedByName, isNumeric: false),
      ],
  ];

  return buildCsvDocument(headers: headers, rows: rows);
}

@immutable
class PartnerSalesReportFailure implements Exception {
  const PartnerSalesReportFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerSalesReportFailure.invalidTenantId() => const PartnerSalesReportFailure(
        code: 'invalid_tenant_id',
        message: 'Akun pemilik belum terhubung ke toko yang valid.',
        isAuthBlocked: true,
      );

  factory PartnerSalesReportFailure.fromError(Object error) {
    if (error is PartnerSalesReportFailure) return error;
    if (error is AuthException) {
      return const PartnerSalesReportFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerSalesReportFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerSalesReportFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_tenant_access')) {
        return const PartnerSalesReportFailure(
          code: 'forbidden_tenant_access',
          message: 'Menu Laporan Kas khusus Pemilik Toko yang aktif.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const PartnerSalesReportFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan. Pencatatan pengeluaran dikunci sementara.',
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const PartnerSalesReportFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
        );
      }
      if (raw.contains('invalid_tenant_id')) return PartnerSalesReportFailure.invalidTenantId();
      if (raw.contains('invalid_period')) {
        return const PartnerSalesReportFailure(
          code: 'invalid_period',
          message: 'Pilihan periode laporan tidak valid.',
        );
      }
      if (raw.contains('invalid_expense_description')) {
        return const PartnerSalesReportFailure(
          code: 'invalid_expense_description',
          message: 'Keterangan pengeluaran wajib 2 sampai 200 karakter.',
        );
      }
      if (raw.contains('invalid_expense_amount')) {
        return const PartnerSalesReportFailure(
          code: 'invalid_expense_amount',
          message: 'Nominal pengeluaran harus lebih dari Rp0 hingga Rp100.000.000.',
        );
      }
      if (raw.contains('invalid_expense_date')) {
        return const PartnerSalesReportFailure(
          code: 'invalid_expense_date',
          message: 'Tanggal pengeluaran tidak valid atau melampaui hari ini.',
        );
      }
      if (raw.contains('expense_not_found')) {
        return const PartnerSalesReportFailure(
          code: 'expense_not_found',
          message: 'Catatan pengeluaran tidak ditemukan atau sudah dihapus.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerSalesReportFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengelola laporan kas toko ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerSalesReportFailure(
      code: 'sales_report_failed',
      message: 'Gagal memuat laporan kas. Periksa koneksi internet lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  @override
  String toString() => 'PartnerSalesReportFailure($code): $message';
}
