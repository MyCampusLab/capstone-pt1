import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnerSalesReportRepository {
  Future<PartnerSalesReportData> fetchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  });

  Stream<PartnerSalesReportData> watchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  });

  Future<PartnerDailyExpenseItem> createExpense({
    required String tenantId,
    required String expenseDate,
    required String description,
    required double amount,
  });

  Future<PartnerDailyExpenseItem> updateExpense({
    required String expenseId,
    required String expenseDate,
    required String description,
    required double amount,
  });

  Future<void> deleteExpense(String expenseId);
}

// Injectable export boundary for deterministic testing.
// ignore: one_member_abstracts
abstract interface class SalesReportExportService {
  /// Returns the saved file path, or null if the user cancelled the save picker.
  Future<String?> saveCsv({
    required String fileName,
    required String csvContent,
  });
}

class DeviceSalesReportExportService implements SalesReportExportService {
  const DeviceSalesReportExportService();

  static final RegExp _unsafeFileCharRegex = RegExp('[^A-Za-z0-9._-]');

  /// Sanitizes an export filename (public static for unit testing).
  static String sanitizeCsvFileName(String rawName) {
    var safe = p.basename(rawName.trim()).replaceAll(_unsafeFileCharRegex, '_');
    safe = safe.replaceAll(RegExp(r'\.{2,}'), '_');
    safe = safe.replaceFirst(RegExp('^[._]+'), '');
    if (safe.isEmpty) safe = 'laporan_kas';
    if (!safe.toLowerCase().endsWith('.csv')) safe = '$safe.csv';
    if (safe.length > 120) {
      safe = '${safe.substring(0, 116)}.csv';
    }
    return safe;
  }

  @override
  Future<String?> saveCsv({
    required String fileName,
    required String csvContent,
  }) async {
    final safeName = sanitizeCsvFileName(fileName);
    final bytes = utf8.encode(csvContent);
    return FilePicker.platform.saveFile(
      dialogTitle: 'Simpan Laporan Kas (CSV)',
      fileName: safeName,
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      bytes: bytes,
    );
  }
}

class SupabasePartnerSalesReportRepository implements PartnerSalesReportRepository {
  SupabasePartnerSalesReportRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const Duration _realtimeDebounce = Duration(milliseconds: 150);

  @override
  Future<PartnerSalesReportData> fetchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerSalesReportFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_sales_report',
        params: {
          'p_tenant_id': cleanTenant,
          'p_period': period.dbValue,
          'p_anchor_date': anchorDate?.trim().isEmpty ?? true ? null : anchorDate!.trim(),
        },
      );
      if (result is Map<String, dynamic>) return PartnerSalesReportData.fromMap(result);
      if (result is Map) {
        return PartnerSalesReportData.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerSalesReportFailure(
        code: 'invalid_response',
        message: 'Format data laporan kas tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerSalesReportFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerSalesReportData> watchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  }) {
    final clean = tenantId.trim();
    if (!isValidUuid(clean)) {
      return Stream<PartnerSalesReportData>.error(PartnerSalesReportFailure.invalidTenantId());
    }

    late final StreamController<PartnerSalesReportData> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerSalesReportData? lastSnapshot;
    var channelSubscribed = false;
    var displayConnected = false;
    var hasSubscribedOnce = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detach() {
      debounceTimer?.cancel();
      final active = channel;
      channel = null;
      if (active != null) {
        try {
          unawaited(_client.removeChannel(active).catchError((_) => ''));
        } on Object {
          // Best-effort cleanup on disconnect.
        }
      }
    }

    late void Function() scheduleEmit;

    void setDisplayConnected({required bool connected}) {
      if (cancelled || controller.isClosed || displayConnected == connected) return;
      displayConnected = connected;
      final current = lastSnapshot;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastSnapshot = updated;
        controller.add(updated);
      }
    }

    void setChannelSubscribed({required bool subscribed}) {
      if (cancelled || controller.isClosed) return;
      final reconnected = hasSubscribedOnce && !channelSubscribed && subscribed;
      if (subscribed) hasSubscribedOnce = true;
      channelSubscribed = subscribed;
      setDisplayConnected(connected: subscribed);
      if (reconnected && hasEmitted) scheduleEmit();
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final data = await fetchSalesReport(
          tenantId: clean,
          period: period,
          anchorDate: anchorDate,
        );
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        displayConnected = channelSubscribed;
        final decorated = data.copyWith(isRealtimeConnected: channelSubscribed);
        lastSnapshot = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerSalesReportFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detach();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        } else {
          // Mark display paused without poisoning channelSubscribed so recovery restores LIVE.
          setDisplayConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<PartnerSalesReportData>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-sales-$clean-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'daily_expenses',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'unmatched_payment_notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: clean,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                setChannelSubscribed(subscribed: status == RealtimeSubscribeStatus.subscribed);
              });
        } on Object {
          setChannelSubscribed(subscribed: false);
        }
      },
      onCancel: () async {
        cancelled = true;
        detach();
        if (!controller.isClosed) await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<PartnerDailyExpenseItem> createExpense({
    required String tenantId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async {
    final cleanTenant = tenantId.trim();
    if (!isValidUuid(cleanTenant)) throw PartnerSalesReportFailure.invalidTenantId();
    try {
      final result = await _client.rpc<dynamic>(
        'create_partner_daily_expense',
        params: {
          'p_tenant_id': cleanTenant,
          'p_expense_date': expenseDate.trim(),
          'p_description': sanitizeNoteText(description, maxChars: 200),
          'p_amount': amount,
        },
      );
      if (result is Map<String, dynamic>) return PartnerDailyExpenseItem.fromMap(result);
      if (result is Map) {
        return PartnerDailyExpenseItem.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerSalesReportFailure(
        code: 'invalid_response',
        message: 'Format respons pengeluaran tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerSalesReportFailure.fromError(error);
    }
  }

  @override
  Future<PartnerDailyExpenseItem> updateExpense({
    required String expenseId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async {
    if (!isValidUuid(expenseId)) {
      throw const PartnerSalesReportFailure(
        code: 'expense_not_found',
        message: 'ID pengeluaran tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'update_partner_daily_expense',
        params: {
          'p_expense_id': expenseId.trim(),
          'p_expense_date': expenseDate.trim(),
          'p_description': sanitizeNoteText(description, maxChars: 200),
          'p_amount': amount,
        },
      );
      if (result is Map<String, dynamic>) return PartnerDailyExpenseItem.fromMap(result);
      if (result is Map) {
        return PartnerDailyExpenseItem.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerSalesReportFailure(
        code: 'invalid_response',
        message: 'Format respons pengeluaran tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerSalesReportFailure.fromError(error);
    }
  }

  @override
  Future<void> deleteExpense(String expenseId) async {
    if (!isValidUuid(expenseId)) {
      throw const PartnerSalesReportFailure(
        code: 'expense_not_found',
        message: 'ID pengeluaran tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'delete_partner_daily_expense',
        params: {'p_expense_id': expenseId.trim()},
      );
    } on Object catch (error) {
      throw PartnerSalesReportFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerSalesReportRepository implements PartnerSalesReportRepository {
  const UnconfiguredPartnerSalesReportRepository();

  PartnerSalesReportFailure _err() => const PartnerSalesReportFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<PartnerSalesReportData> fetchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  }) async =>
      throw _err();

  @override
  Stream<PartnerSalesReportData> watchSalesReport({
    required String tenantId,
    required SalesReportPeriod period,
    String? anchorDate,
  }) =>
      Stream<PartnerSalesReportData>.error(_err());

  @override
  Future<PartnerDailyExpenseItem> createExpense({
    required String tenantId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async =>
      throw _err();

  @override
  Future<PartnerDailyExpenseItem> updateExpense({
    required String expenseId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async =>
      throw _err();

  @override
  Future<void> deleteExpense(String expenseId) async => throw _err();
}
