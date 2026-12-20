import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_catalog/data/partner_catalog_repository.dart';
import 'package:geges_smartbarber/features/partner_catalog/domain/partner_catalog_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

final partnerCatalogRepositoryProvider = Provider<PartnerCatalogRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerCatalogRepository();
  return SupabasePartnerCatalogRepository(client: client);
});

PartnerCatalogFailure? _checkOwnerGate(Ref ref) {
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
    return const PartnerCatalogFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
    );
  }
  if (authState.role != UserRole.adminOwner) {
    return const PartnerCatalogFailure(
      code: 'forbidden_tenant_access',
      message: 'Menu ini khusus Pemilik Toko.',
      isAuthBlocked: true,
    );
  }
  final tenantId = authState.tenantId;
  if (tenantId == null || !isValidUuid(tenantId)) {
    return PartnerCatalogFailure.invalidTenantId();
  }
  return null;
}

final partnerBarbersBoardProvider = StreamProvider.autoDispose<PartnerBarbersBoard>((ref) {
  final gateError = _checkOwnerGate(ref);
  if (gateError != null) return Stream<PartnerBarbersBoard>.error(gateError);
  final user = ref.read(authUserProvider).valueOrNull;
  if (user == null) return const Stream<PartnerBarbersBoard>.empty();
  return ref.watch(partnerCatalogRepositoryProvider).watchBarbersBoard(user.tenantId!);
});

final partnerServicesBoardProvider = StreamProvider.autoDispose<PartnerServicesBoard>((ref) {
  final gateError = _checkOwnerGate(ref);
  if (gateError != null) return Stream<PartnerServicesBoard>.error(gateError);
  final user = ref.read(authUserProvider).valueOrNull;
  if (user == null) return const Stream<PartnerServicesBoard>.empty();
  return ref.watch(partnerCatalogRepositoryProvider).watchServicesBoard(user.tenantId!);
});

@immutable
class PartnerCatalogActionState {
  const PartnerCatalogActionState({
    this.busyKey,
    this.errorMessage,
    this.infoMessage,
    this.lastMassOffIds = const [],
    this.lastMassOffSkippedCount = 0,
  });

  final String? busyKey;
  final String? errorMessage;
  final String? infoMessage;
  final List<String> lastMassOffIds;
  final int lastMassOffSkippedCount;

  bool get isAnyBusy => busyKey != null;
  bool isBusyFor(String key) => busyKey == key;
}

class PartnerCatalogActionController extends StateNotifier<PartnerCatalogActionState> {
  PartnerCatalogActionController(this._ref) : super(const PartnerCatalogActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerCatalogActionState(
      busyKey: state.busyKey,
      lastMassOffIds: state.lastMassOffIds,
      lastMassOffSkippedCount: state.lastMassOffSkippedCount,
    );
  }

  void _invalidateAfterBarberMutation() {
    final hasBarbers = _ref.exists(partnerBarbersBoardProvider);
    final connected = hasBarbers &&
        (_ref.read(partnerBarbersBoardProvider).valueOrNull?.isRealtimeConnected ?? false);
    _ref
      ..invalidate(partnerDashboardSummaryProvider)
      ..invalidate(partnerLiveQueueBoardProvider);
    if (hasBarbers && !connected) {
      _ref.invalidate(partnerBarbersBoardProvider);
    }
  }

  void _invalidateAfterServiceMutation() {
    final hasServices = _ref.exists(partnerServicesBoardProvider);
    final servicesConnected = hasServices &&
        (_ref.read(partnerServicesBoardProvider).valueOrNull?.isRealtimeConnected ?? false);
    _ref
      ..invalidate(partnerDashboardSummaryProvider)
      ..invalidate(partnerLiveQueueBoardProvider);
    if (_ref.exists(partnerBarbersBoardProvider)) {
      _ref.invalidate(partnerBarbersBoardProvider);
    }
    if (hasServices && !servicesConnected) {
      _ref.invalidate(partnerServicesBoardProvider);
    }
  }

  Future<({bool ok, bool safeToDeleteUpload, String? errorMessage, UploadedCatalogMedia? uploadedAvatar})>
      saveBarber({
    required String tenantId,
    required String name,
    required int chairNumber,
    required double speedVal,
    required bool isReserveChair,
    required int annualLeaveQuota,
    String? barberId,
    int? age,
    double? commissionRate,
    String? existingAvatarUrl,
    bool removeAvatar = false,
    PickedProofImage? newAvatar,
    UploadedCatalogMedia? cachedAvatarUpload,
    String? userId,
  }) async {
    if (state.isAnyBusy) {
      return (
        ok: false,
        safeToDeleteUpload: false,
        errorMessage: 'Tunggu proses sebelumnya selesai.',
        uploadedAvatar: cachedAvatarUpload,
      );
    }
    final link = _ref.keepAlive();
    final busyKey = barberId == null ? 'barber_create' : 'barber_edit_$barberId';
    state = PartnerCatalogActionState(busyKey: busyKey);
    var uploaded = cachedAvatarUpload;
    try {
      final repo = _ref.read(partnerCatalogRepositoryProvider);
      if (newAvatar != null && uploaded == null) {
        uploaded = await repo.uploadBarberAvatar(
          tenantId: tenantId,
          image: newAvatar,
          barberId: barberId,
        );
      }
      final nextAvatarUrl = uploaded?.publicUrl ?? (removeAvatar ? null : existingAvatarUrl);
      await repo.upsertBarber(
        tenantId: tenantId,
        barberId: barberId,
        name: name,
        chairNumber: chairNumber,
        speedVal: speedVal,
        age: age,
        isReserveChair: isReserveChair,
        annualLeaveQuota: annualLeaveQuota,
        commissionRate: commissionRate,
        avatarUrl: nextAvatarUrl,
        userId: userId,
      );

      // Isolate post-commit cleanup so a malformed legacy URL never marks a saved row failed.
      try {
        final oldPath = extractPublicMediaPath(existingAvatarUrl, tenantId);
        if (oldPath != null &&
            (removeAvatar || uploaded != null) &&
            oldPath != uploaded?.storagePath) {
          unawaited(repo.deletePublicMediaObject(oldPath));
        }
      } on Object {
        // Best-effort orphan cleanup only.
      }

      _invalidateAfterBarberMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: barberId == null
              ? 'Kapster baru berhasil ditambahkan.'
              : 'Data kapster berhasil diperbarui.',
        );
      }
      return (
        ok: true,
        safeToDeleteUpload: false,
        errorMessage: null,
        uploadedAvatar: uploaded,
      );
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked && _ref.exists(partnerBarbersBoardProvider)) {
        _ref.invalidate(partnerBarbersBoardProvider);
      }
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return (
        ok: false,
        safeToDeleteUpload: failure.isDeterministicRejection,
        errorMessage: failure.message,
        uploadedAvatar: uploaded,
      );
    } finally {
      link.close();
    }
  }

  Future<bool> toggleSingleBarberDuty({
    required String tenantId,
    required PartnerBarberItem barber,
    required bool nextOnDuty,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(busyKey: 'barber_duty_${barber.id}');
    try {
      await _ref.read(partnerCatalogRepositoryProvider).bulkSetBarbersDuty(
            tenantId: tenantId,
            isOnDuty: nextOnDuty,
            barberIds: [barber.id],
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: nextOnDuty
              ? '${barber.name} kembali aktif bertugas.'
              : '${barber.name} ditandai libur / OFF.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }

  Future<PartnerBulkDutyResult?> massOffActiveBarbers(String tenantId) async {
    if (state.isAnyBusy) return null;
    final link = _ref.keepAlive();
    state = const PartnerCatalogActionState(busyKey: 'barbers_mass_off');
    try {
      final result = await _ref.read(partnerCatalogRepositoryProvider).bulkSetBarbersDuty(
            tenantId: tenantId,
            isOnDuty: false,
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        if (result.updatedCount == 0 && result.skippedInServiceCount == 0) {
          state = const PartnerCatalogActionState(
            infoMessage: 'Tidak ada kapster aktif yang sedang bertugas.',
          );
        } else {
          final skippedNote = result.skippedInServiceCount > 0
              ? ' (${result.skippedInServiceCount} sedang melayani pelanggan dilewati).'
              : '.';
          state = PartnerCatalogActionState(
            lastMassOffIds: result.updatedIds,
            lastMassOffSkippedCount: result.skippedInServiceCount,
            infoMessage: '${result.updatedCount} kapster diliburkan$skippedNote',
          );
        }
      }
      return result;
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return null;
    } finally {
      link.close();
    }
  }

  Future<bool> undoMassOff({
    required String tenantId,
    required List<String> barberIds,
  }) async {
    if (state.isAnyBusy || barberIds.isEmpty) return false;
    final link = _ref.keepAlive();
    state = const PartnerCatalogActionState(busyKey: 'barbers_mass_undo');
    try {
      final result = await _ref.read(partnerCatalogRepositoryProvider).bulkSetBarbersDuty(
            tenantId: tenantId,
            isOnDuty: true,
            barberIds: barberIds,
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: '${result.updatedCount} kapster dikembalikan ke status bertugas.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> setBarberActive({
    required PartnerBarberItem barber,
    required bool isActive,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(busyKey: 'barber_active_${barber.id}');
    try {
      await _ref.read(partnerCatalogRepositoryProvider).setBarberActive(
            barberId: barber.id,
            isActive: isActive,
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: isActive
              ? '${barber.name} diaktifkan kembali.'
              : '${barber.name} dipindahkan ke tab Non-Aktif.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> saveBarberSchedule({
    required String barberId,
    required List<String> weeklyOffDays,
    required List<PartnerBarberOffDate> offDates,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(busyKey: 'barber_schedule_$barberId');
    try {
      await _ref.read(partnerCatalogRepositoryProvider).setBarberSchedule(
            barberId: barberId,
            weeklyOffDays: weeklyOffDays,
            offDates: offDates,
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        state = const PartnerCatalogActionState(
          infoMessage: 'Jadwal libur kapster berhasil disimpan.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> saveBarberPriceOverrides({
    required String barberId,
    required Map<String, double> overridesByServiceId,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(busyKey: 'barber_prices_$barberId');
    try {
      await _ref.read(partnerCatalogRepositoryProvider).setBarberPriceOverrides(
            barberId: barberId,
            overridesByServiceId: overridesByServiceId,
          );
      _invalidateAfterBarberMutation();
      if (mounted) {
        state = const PartnerCatalogActionState(
          infoMessage: 'Tarif khusus kapster berhasil disimpan.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerBarbersBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> saveService({
    required String tenantId,
    required String serviceGroup,
    required String name,
    required double price,
    required bool isStartingPrice,
    required double complexityScore,
    required String complexityClass,
    required int baseDurationMin,
    required int sortOrder,
    String? serviceId,
    String? description,
    double? priceMax,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses sebelumnya selesai.');
    }
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(
      busyKey: serviceId == null ? 'service_create' : 'service_edit_$serviceId',
    );
    try {
      await _ref.read(partnerCatalogRepositoryProvider).upsertService(
            tenantId: tenantId,
            serviceId: serviceId,
            serviceGroup: serviceGroup,
            name: name,
            description: description,
            price: price,
            priceMax: priceMax,
            isStartingPrice: isStartingPrice,
            complexityScore: complexityScore,
            complexityClass: complexityClass,
            baseDurationMin: baseDurationMin,
            sortOrder: sortOrder,
          );
      _invalidateAfterServiceMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: serviceId == null
              ? 'Layanan baru berhasil ditambahkan.'
              : 'Data layanan berhasil diperbarui.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerServicesBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<bool> setServiceActive({
    required PartnerServiceItem service,
    required bool isActive,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerCatalogActionState(busyKey: 'service_active_${service.id}');
    try {
      await _ref.read(partnerCatalogRepositoryProvider).setServiceActive(
            serviceId: service.id,
            isActive: isActive,
          );
      _invalidateAfterServiceMutation();
      if (mounted) {
        state = PartnerCatalogActionState(
          infoMessage: isActive
              ? '${service.name} diaktifkan kembali.'
              : '${service.name} dipindahkan ke arsip.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerCatalogFailure.fromError(error);
      if (failure.isAuthBlocked) _ref.invalidate(partnerServicesBoardProvider);
      if (mounted) state = PartnerCatalogActionState(errorMessage: failure.message);
      return false;
    } finally {
      link.close();
    }
  }
}

final partnerCatalogActionProvider =
    StateNotifierProvider.autoDispose<PartnerCatalogActionController, PartnerCatalogActionState>(
  PartnerCatalogActionController.new,
);
