import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/data/partner_sales_report_repository.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';

final partnerSalesReportRepositoryProvider = Provider<PartnerSalesReportRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerSalesReportRepository();
  return SupabasePartnerSalesReportRepository(client: client);
});

final salesReportExportServiceProvider = Provider<SalesReportExportService>(
  (ref) => const DeviceSalesReportExportService(),
);

final salesReportPeriodProvider = StateProvider.autoDispose<SalesReportPeriod>(
  (ref) => SalesReportPeriod.daily,
);

/// Null means "today WIB" resolved authoritatively by Postgres.
final salesReportAnchorDateProvider = StateProvider.autoDispose<String?>((ref) => null);

PartnerSalesReportFailure? _checkOwnerGate(Ref ref) {
  final authState = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (authState.isLoadingWithoutValue) return null;
  if (authState.isSuspended) {
    return const PartnerSalesReportFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
    );
  }
  if (authState.role != UserRole.adminOwner) {
    return const PartnerSalesReportFailure(
      code: 'forbidden_tenant_access',
      message: 'Menu Laporan Kas khusus Pemilik Toko.',
      isAuthBlocked: true,
    );
  }
  final tenantId = authState.tenantId;
  if (tenantId == null || !isValidUuid(tenantId)) {
    return PartnerSalesReportFailure.invalidTenantId();
  }
  return null;
}

final partnerSalesReportProvider = StreamProvider.autoDispose<PartnerSalesReportData>((ref) {
  final gateError = _checkOwnerGate(ref);
  if (gateError != null) return Stream<PartnerSalesReportData>.error(gateError);
  final user = ref.read(authUserProvider).valueOrNull;
  if (user == null) return const Stream<PartnerSalesReportData>.empty();
  final period = ref.watch(salesReportPeriodProvider);
  final anchorDate = ref.watch(salesReportAnchorDateProvider);
  return ref.watch(partnerSalesReportRepositoryProvider).watchSalesReport(
        tenantId: user.tenantId!,
        period: period,
        anchorDate: anchorDate,
      );
});

@immutable
class PartnerSalesReportActionState {
  const PartnerSalesReportActionState({
    this.busyKey,
    this.errorMessage,
    this.infoMessage,
  });

  final String? busyKey;
  final String? errorMessage;
  final String? infoMessage;

  bool get isAnyBusy => busyKey != null;
  bool isBusyFor(String key) => busyKey == key;
}

class PartnerSalesReportActionController extends StateNotifier<PartnerSalesReportActionState> {
  PartnerSalesReportActionController(this._ref) : super(const PartnerSalesReportActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerSalesReportActionState(busyKey: state.busyKey);
  }

  void _invalidateReport() {
    _ref.invalidate(partnerDashboardSummaryProvider);
    if (_ref.exists(partnerSalesReportProvider)) {
      _ref.invalidate(partnerSalesReportProvider);
    }
  }

  Future<({bool ok, String? errorMessage})> createExpense({
    required String tenantId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = const PartnerSalesReportActionState(busyKey: 'expense_add');
    try {
      await _ref.read(partnerSalesReportRepositoryProvider).createExpense(
            tenantId: tenantId,
            expenseDate: expenseDate,
            description: description,
            amount: amount,
          );
      _invalidateReport();
      if (mounted) {
        state = const PartnerSalesReportActionState(
          infoMessage: 'Pengeluaran operasional berhasil dicatat.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerSalesReportFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerSalesReportProvider)) {
        _ref.invalidate(partnerSalesReportProvider);
      }
      if (mounted) state = PartnerSalesReportActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> updateExpense({
    required String expenseId,
    required String expenseDate,
    required String description,
    required double amount,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = PartnerSalesReportActionState(busyKey: 'expense_edit_$expenseId');
    try {
      await _ref.read(partnerSalesReportRepositoryProvider).updateExpense(
            expenseId: expenseId,
            expenseDate: expenseDate,
            description: description,
            amount: amount,
          );
      _invalidateReport();
      if (mounted) {
        state = const PartnerSalesReportActionState(
          infoMessage: 'Catatan pengeluaran berhasil diperbarui.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerSalesReportFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerSalesReportProvider)) {
        _ref.invalidate(partnerSalesReportProvider);
      }
      if (mounted) state = PartnerSalesReportActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<bool> deleteExpense(String expenseId) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerSalesReportActionState(busyKey: 'expense_delete_$expenseId');
    try {
      await _ref.read(partnerSalesReportRepositoryProvider).deleteExpense(expenseId);
      _invalidateReport();
      if (mounted) {
        state = const PartnerSalesReportActionState(
          infoMessage: 'Catatan pengeluaran berhasil dihapus.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerSalesReportFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerSalesReportProvider)) {
        _ref.invalidate(partnerSalesReportProvider);
      }
      if (mounted) state = PartnerSalesReportActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }

  Future<String?> exportCsv(PartnerSalesReportData data) async {
    if (state.isAnyBusy) return null;
    final link = _ref.keepAlive();
    state = const PartnerSalesReportActionState(busyKey: 'export_csv');
    try {
      final rawSlug = data.tenantSlug.trim().toLowerCase().replaceAll(RegExp('[^a-z0-9-]'), '_');
      final slug = rawSlug.isEmpty
          ? 'toko'
          : (rawSlug.length > 40 ? rawSlug.substring(0, 40) : rawSlug);
      final fileName = 'laporan_kas_${slug}_${data.period.dbValue}_${data.startDate}_${data.endDate}.csv';
      final csv = buildSalesReportCsv(data);
      final savedPath = await _ref.read(salesReportExportServiceProvider).saveCsv(
            fileName: fileName,
            csvContent: csv,
          );
      if (mounted) {
        if (savedPath != null) {
          state = const PartnerSalesReportActionState(
            infoMessage: 'File CSV laporan kas berhasil disimpan.',
          );
        } else {
          state = const PartnerSalesReportActionState();
        }
      }
      return savedPath;
    } on Object {
      if (mounted) {
        state = const PartnerSalesReportActionState(
          errorMessage: 'Gagal menyimpan file CSV. Coba lagi.',
        );
      }
      return null;
    } finally {
      link.close();
    }
  }
}

final partnerSalesReportActionProvider = StateNotifierProvider.autoDispose<
    PartnerSalesReportActionController, PartnerSalesReportActionState>(
  PartnerSalesReportActionController.new,
);
