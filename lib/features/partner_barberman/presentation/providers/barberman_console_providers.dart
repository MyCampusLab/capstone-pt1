import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_barberman/data/barberman_console_repository.dart';
import 'package:geges_smartbarber/features/partner_barberman/domain/barberman_console_models.dart';

final barbermanConsoleRepositoryProvider = Provider<BarbermanConsoleRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredBarbermanConsoleRepository();
  return SupabaseBarbermanConsoleRepository(client: client);
});

final barbermanConsoleRefreshSignalProvider = Provider.autoDispose<StreamController<void>>((ref) {
  final controller = StreamController<void>.broadcast();
  ref.onDispose(() => unawaited(controller.close()));
  return controller;
});

final barbermanChairConsoleProvider = StreamProvider.autoDispose<BarbermanChairConsole>((ref) async* {
  final repo = ref.watch(barbermanConsoleRepositoryProvider);
  final refreshSignal = ref.watch(barbermanConsoleRefreshSignalProvider);
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        isLoadingWithoutValue: v.isLoading && !v.hasValue,
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );

  var disposed = false;
  ref.onDispose(() => disposed = true);
  final authFuture = identity.isLoadingWithoutValue ? ref.watch(authUserProvider.future) : null;

  var role = identity.role;
  var tenantId = identity.tenantId;
  var isSuspended = identity.isSuspended;
  if (authFuture != null) {
    final loaded = await authFuture;
    if (disposed) return;
    role = loaded?.role;
    tenantId = loaded?.tenantId;
    isSuspended = loaded?.isSuspended ?? false;
  }

  if (isSuspended) {
    throw const BarbermanConsoleFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
      needsSignOutOption: true,
    );
  }
  if (role == null) {
    throw const BarbermanConsoleFailure(
      code: 'unauthenticated',
      message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
      isAuthBlocked: true,
      needsSignOutOption: true,
    );
  }
  if (role != UserRole.barberman) {
    throw const BarbermanConsoleFailure(
      code: 'forbidden_barberman_access',
      message: 'Halaman ini khusus akun kapster yang aktif.',
      isAuthBlocked: true,
      needsSignOutOption: true,
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    throw BarbermanConsoleFailure.invalidTenantId();
  }

  yield* repo.watchChairConsole(
    tenantId: tenantId,
    refreshTrigger: refreshSignal.stream,
  );
});

@immutable
class BarbermanConsoleActionState {
  const BarbermanConsoleActionState({
    this.isTogglingDuty = false,
    this.busyReservationId,
    this.busyTargetStatus,
    this.callingReservationId,
    this.errorMessage,
    this.infoMessage,
  });

  final bool isTogglingDuty;
  final String? busyReservationId;
  final String? busyTargetStatus;
  final String? callingReservationId;
  final String? errorMessage;
  final String? infoMessage;

  bool isBusyFor(String reservationId, {String? status}) =>
      busyReservationId == reservationId && (status == null || busyTargetStatus == status);
  bool isCallingFor(String reservationId) => callingReservationId == reservationId;
  bool get isAnyBusy =>
      isTogglingDuty || busyReservationId != null || callingReservationId != null;
}

class BarbermanConsoleActionController extends StateNotifier<BarbermanConsoleActionState> {
  BarbermanConsoleActionController(this._ref) : super(const BarbermanConsoleActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = BarbermanConsoleActionState(
      isTogglingDuty: state.isTogglingDuty,
      busyReservationId: state.busyReservationId,
      busyTargetStatus: state.busyTargetStatus,
      callingReservationId: state.callingReservationId,
    );
  }

  void _emitRefreshSignal() {
    if (!_ref.exists(barbermanConsoleRefreshSignalProvider)) return;
    final ctrl = _ref.read(barbermanConsoleRefreshSignalProvider);
    if (!ctrl.isClosed) ctrl.add(null);
  }

  void _handleFailure(BarbermanConsoleFailure failure) {
    if (failure.isAuthBlocked || failure.code == 'barber_chair_not_linked') {
      if (_ref.exists(barbermanChairConsoleProvider)) {
        _ref.invalidate(barbermanChairConsoleProvider);
      }
    } else if (failure.code == 'reservation_barber_changed' ||
        failure.code == 'invalid_transition') {
      _emitRefreshSignal();
    }
    if (!mounted) return;
    state = BarbermanConsoleActionState(errorMessage: failure.message);
  }

  Future<bool> toggleDuty({required bool isOnDuty}) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = const BarbermanConsoleActionState(isTogglingDuty: true);
    try {
      final repo = _ref.read(barbermanConsoleRepositoryProvider);
      final updated = await repo.toggleDutyStatus(isOnDuty: isOnDuty);
      _emitRefreshSignal();
      if (mounted) {
        state = BarbermanConsoleActionState(
          infoMessage: updated
              ? 'Shift aktif — siap menerima dan mencukur antrean.'
              : 'Shift dijeda — sedang off / istirahat.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(BarbermanConsoleFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> setBreakStatus({
    required String barberId,
    required bool isOnDuty,
    String? breakReason,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = const BarbermanConsoleActionState(isTogglingDuty: true);
    try {
      final repo = _ref.read(barbermanConsoleRepositoryProvider);
      await repo.setBreakStatus(
        barberId: barberId,
        isOnDuty: isOnDuty,
        breakReason: breakReason,
      );
      _emitRefreshSignal();
      if (mounted) {
        final label = switch (breakReason) {
          'shalat' => 'Shalat',
          'makan' => 'Makan',
          'urusan_toko' => 'Urusan Toko',
          _ => 'Istirahat',
        };
        state = BarbermanConsoleActionState(
          infoMessage: isOnDuty
              ? 'Shift aktif — siap menerima dan mencukur antrean.'
              : 'Jeda $label aktif — waktu ibadah/istirahat tidak mengurangi penilaian kecepatan.',
        );
      }
      return true;
    } on Object catch (error) {
      _handleFailure(BarbermanConsoleFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> transitionStatus({
    required String reservationId,
    required String newStatus,
    required String successMessage,
    String? note,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = BarbermanConsoleActionState(
      busyReservationId: reservationId,
      busyTargetStatus: newStatus,
    );
    try {
      final repo = _ref.read(barbermanConsoleRepositoryProvider);
      await repo.transitionChairQueueStatus(
        reservationId: reservationId,
        newStatus: newStatus,
        note: note,
      );
      _emitRefreshSignal();
      if (mounted) {
        state = BarbermanConsoleActionState(infoMessage: successMessage);
      }
      return true;
    } on Object catch (error) {
      _handleFailure(BarbermanConsoleFailure.fromError(error));
      return false;
    } finally {
      link.close();
    }
  }

  Future<BarbermanCallResult?> callCustomer({required String reservationId}) async {
    if (state.isAnyBusy) return null;
    final link = _ref.keepAlive();
    state = BarbermanConsoleActionState(callingReservationId: reservationId);
    try {
      final repo = _ref.read(barbermanConsoleRepositoryProvider);
      final result = await repo.callCustomer(reservationId: reservationId);
      _emitRefreshSignal();
      if (mounted) {
        final msg = result.customerNotified
            ? 'Notifikasi panggilan ulang dikirim ke tamu ${result.ticketNumber}.'
            : 'Panggilan ulang ${result.ticketNumber} dicatat (tamu walk-in, panggil langsung).';
        state = BarbermanConsoleActionState(infoMessage: msg);
      }
      return result;
    } on Object catch (error) {
      _handleFailure(BarbermanConsoleFailure.fromError(error));
      return null;
    } finally {
      link.close();
    }
  }
}

final barbermanConsoleActionProvider =
    StateNotifierProvider.autoDispose<BarbermanConsoleActionController, BarbermanConsoleActionState>(
  BarbermanConsoleActionController.new,
);
