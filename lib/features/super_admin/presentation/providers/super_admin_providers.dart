import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/providers/partner_sales_report_providers.dart';
import 'package:geges_smartbarber/features/super_admin/data/super_admin_repository.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';

final superAdminRepositoryProvider = Provider<SuperAdminRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredSuperAdminRepository();
  return SupabaseSuperAdminRepository(client: client);
});

final superAdminRefreshSignalProvider = Provider.autoDispose<StreamController<void>>((ref) {
  final controller = StreamController<void>.broadcast();
  ref.onDispose(() => unawaited(controller.close()));
  return controller;
});

final superAdminSelectedLabTenantProvider = StateProvider.autoDispose<String?>((ref) => null);

final superAdminConsoleProvider = StreamProvider.autoDispose<SuperAdminConsoleData>((ref) async* {
  final repo = ref.watch(superAdminRepositoryProvider);
  final refreshSignal = ref.watch(superAdminRefreshSignalProvider);
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );

  var disposed = false;
  ref.onDispose(() => disposed = true);
  final authFuture = identity.isLoadingWithoutValue ? ref.watch(authUserProvider.future) : null;

  var role = identity.role;
  var isSuspended = identity.isSuspended;
  if (authFuture != null) {
    final loaded = await authFuture;
    if (disposed) return;
    role = loaded?.role;
    isSuspended = loaded?.isSuspended ?? false;
  }

  if (isSuspended) {
    throw const SuperAdminFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan.',
      isAuthBlocked: true,
    );
  }
  if (role == null) {
    throw const SuperAdminFailure(
      code: 'unauthenticated',
      message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
      isAuthBlocked: true,
    );
  }
  if (role != UserRole.superAdmin) {
    throw const SuperAdminFailure(
      code: 'forbidden_super_admin_access',
      message: 'Halaman ini khusus Super Admin platform.',
      isAuthBlocked: true,
    );
  }

  yield* repo.watchConsole(refreshTrigger: refreshSignal.stream);
});

final superAdminThesisLabProvider = FutureProvider.autoDispose<ThesisLabData>((ref) async {
  final repo = ref.watch(superAdminRepositoryProvider);
  final selectedTenantId = ref.watch(superAdminSelectedLabTenantProvider);
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final authFuture = identity.isLoadingWithoutValue ? ref.watch(authUserProvider.future) : null;

  var role = identity.role;
  var isSuspended = identity.isSuspended;
  if (authFuture != null) {
    final loaded = await authFuture;
    if (disposed) {
      throw const SuperAdminFailure(
        code: 'cancelled',
        message: 'Memuat ulang sesi Super Admin.',
      );
    }
    role = loaded?.role;
    isSuspended = loaded?.isSuspended ?? false;
  }
  if (isSuspended) {
    throw const SuperAdminFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan.',
      isAuthBlocked: true,
    );
  }
  if (role != UserRole.superAdmin) {
    throw const SuperAdminFailure(
      code: 'forbidden_super_admin_access',
      message: 'Halaman ini khusus Super Admin platform.',
      isAuthBlocked: true,
    );
  }

  return repo.fetchThesisLab(tenantId: selectedTenantId);
});

@immutable
class SuperAdminActionState {
  const SuperAdminActionState({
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

class SuperAdminActionController extends StateNotifier<SuperAdminActionState> {
  SuperAdminActionController(this._ref) : super(const SuperAdminActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = SuperAdminActionState(busyKey: state.busyKey);
  }

  void _emitRefreshSignal() {
    if (!_ref.exists(superAdminRefreshSignalProvider)) return;
    final ctrl = _ref.read(superAdminRefreshSignalProvider);
    if (!ctrl.isClosed) ctrl.add(null);
  }

  void _handleFailure(SuperAdminFailure failure) {
    if (failure.isAuthBlocked) {
      if (_ref.exists(authUserProvider)) {
        _ref.invalidate(authUserProvider);
      }
      if (_ref.exists(superAdminConsoleProvider)) {
        _ref.invalidate(superAdminConsoleProvider);
      }
      if (_ref.exists(superAdminThesisLabProvider)) {
        _ref.invalidate(superAdminThesisLabProvider);
      }
    }
    if (!mounted) return;
    state = SuperAdminActionState(errorMessage: failure.message);
  }

  Future<bool> approveApplication({
    required String applicationId,
    String? slug,
    String? reviewNote,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = SuperAdminActionState(busyKey: 'approve_$applicationId');
    try {
      final createdSlug = await _ref.read(superAdminRepositoryProvider).approveApplication(
            applicationId: applicationId,
            slug: slug,
            reviewNote: reviewNote,
          );
      _emitRefreshSignal();
      if (_ref.exists(superAdminThesisLabProvider)) {
        _ref.invalidate(superAdminThesisLabProvider);
      }
      if (mounted) {
        state = SuperAdminActionState(
          infoMessage: 'Mitra disetujui dan diaktifkan dengan slug "$createdSlug".',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> rejectApplication({
    required String applicationId,
    required String reviewNote,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = SuperAdminActionState(busyKey: 'reject_$applicationId');
    try {
      await _ref.read(superAdminRepositoryProvider).rejectApplication(
            applicationId: applicationId,
            reviewNote: reviewNote,
          );
      _emitRefreshSignal();
      if (mounted) {
        state = const SuperAdminActionState(infoMessage: 'Pengajuan mitra ditolak.');
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> setTenantActive({
    required String tenantId,
    required bool isActive,
    String? reason,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = SuperAdminActionState(busyKey: 'tenant_$tenantId');
    try {
      await _ref.read(superAdminRepositoryProvider).setTenantActive(
            tenantId: tenantId,
            isActive: isActive,
            reason: reason,
          );
      _emitRefreshSignal();
      if (mounted) {
        state = SuperAdminActionState(
          infoMessage: isActive ? 'Toko mitra diaktifkan kembali.' : 'Toko mitra disuspend.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> updateTenantSubscription({
    required String tenantId,
    required String tier,
    required String status,
    int? maxActiveBarbers,
    int? expiresDays,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = SuperAdminActionState(busyKey: 'sub_$tenantId');
    try {
      await _ref.read(superAdminRepositoryProvider).updateTenantSubscription(
            tenantId: tenantId,
            tier: tier,
            status: status,
            maxActiveBarbers: maxActiveBarbers,
            expiresDays: expiresDays,
          );
      _emitRefreshSignal();
      if (mounted) {
        state = const SuperAdminActionState(
          infoMessage: 'Paket langganan toko berhasil diperbarui.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> setUserSuspended({
    required String userId,
    required bool isSuspended,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = SuperAdminActionState(busyKey: 'staff_$userId');
    try {
      await _ref.read(superAdminRepositoryProvider).setUserSuspended(
            userId: userId,
            isSuspended: isSuspended,
          );
      _emitRefreshSignal();
      if (mounted) {
        state = SuperAdminActionState(
          infoMessage: isSuspended ? 'Akun staf dinonaktifkan.' : 'Akun staf diaktifkan kembali.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<BroadcastResult?> sendBroadcast({
    required BroadcastScope scope,
    required String title,
    required String body,
    String? tenantId,
  }) async {
    if (state.isAnyBusy) return null;
    final link = _ref.keepAlive();
    state = const SuperAdminActionState(busyKey: 'broadcast');
    try {
      final result = await _ref.read(superAdminRepositoryProvider).sendBroadcast(
            scope: scope,
            title: title,
            body: body,
            tenantId: tenantId,
          );
      if (mounted) {
        final truncNote = result.truncated
            ? ' (dibatasi 500 dari ${result.totalMatching} akun)'
            : '';
        state = SuperAdminActionState(
          infoMessage: 'Broadcast terkirim ke ${result.recipientsCount} akun$truncNote.',
        );
      }
      return result;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return null;
    } finally {
      link.close();
    }
  }

  Future<String?> exportThesisCsv({String? tenantId, String? tenantSlug}) async {
    if (state.isAnyBusy) return null;
    final link = _ref.keepAlive();
    state = const SuperAdminActionState(busyKey: 'export_csv');
    try {
      final bundle =
          await _ref.read(superAdminRepositoryProvider).fetchThesisExportRows(tenantId: tenantId);
      final csv = buildThesisLabCsv(bundle);
      final scopeTag = tenantId == null
          ? 'semua_tenant'
          : ((tenantSlug != null && tenantSlug.trim().isNotEmpty) ? tenantSlug.trim() : 'tenant');
      final fileName = 'lab_skripsi_bab4_$scopeTag.csv';
      final savedPath = await _ref.read(salesReportExportServiceProvider).saveCsv(
            fileName: fileName,
            csvContent: csv,
          );
      if (mounted) {
        if (savedPath != null) {
          final truncNote = bundle.truncated
              ? ' (dibatasi 5.000 dari ${bundle.totalCount} baris)'
              : '';
          state = SuperAdminActionState(
            infoMessage: 'CSV Bab 4 disimpan (${bundle.rows.length} baris)$truncNote.',
          );
        } else {
          state = const SuperAdminActionState();
        }
      }
      return savedPath;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return null;
    } finally {
      link.close();
    }
  }

  Future<bool> copyThesisCsv({String? tenantId}) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = const SuperAdminActionState(busyKey: 'copy_csv');
    try {
      final bundle =
          await _ref.read(superAdminRepositoryProvider).fetchThesisExportRows(tenantId: tenantId);
      final csv = buildThesisLabCsv(bundle);
      final byteLen = utf8.encode(csv).length;
      if (bundle.rows.length > 500 || byteLen > 512 * 1024) {
        if (mounted) {
          state = const SuperAdminActionState(
            errorMessage:
                'Ukuran CSV terlalu besar untuk disalin ke clipboard. Gunakan tombol Ekspor CSV Bab 4.',
          );
        }
        return false;
      }
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        final truncNote = bundle.truncated
            ? ' (dibatasi 5.000 dari ${bundle.totalCount} baris)'
            : '';
        state = SuperAdminActionState(
          infoMessage: 'CSV Bab 4 disalin (${bundle.rows.length} baris)$truncNote.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(SuperAdminFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }
}

final superAdminActionProvider =
    StateNotifierProvider.autoDispose<SuperAdminActionController, SuperAdminActionState>(
  SuperAdminActionController.new,
);
