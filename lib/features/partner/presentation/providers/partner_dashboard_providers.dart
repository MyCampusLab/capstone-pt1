import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/data/partner_dashboard_repository.dart';
import 'package:geges_smartbarber/features/partner/domain/partner_dashboard_models.dart';

final partnerDashboardRepositoryProvider = Provider<PartnerDashboardRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerDashboardRepository();
  return SupabasePartnerDashboardRepository(client: client);
});

final partnerSetupChecklistDismissedProvider = StateProvider<bool>((ref) => false);

final partnerDashboardSummaryProvider =
    StreamProvider.autoDispose<PartnerDashboardSummary>((ref) {
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (identity.isSuspended) {
    return Stream<PartnerDashboardSummary>.error(
      const PartnerDashboardFailure(
        code: 'account_suspended',
        message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      ),
    );
  }
  final role = identity.role;
  final tenantId = identity.tenantId;
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    return Stream<PartnerDashboardSummary>.error(
      const PartnerDashboardFailure(
        code: 'forbidden_tenant_access',
        message: 'Akses dasbor khusus Pemilik Toko dan Kasir.',
      ),
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    return Stream<PartnerDashboardSummary>.error(
      PartnerDashboardFailure.invalidTenantId(),
    );
  }
  return ref.watch(partnerDashboardRepositoryProvider).watchDashboardSummary(tenantId);
});

@immutable
class PartnerOperationalActionState {
  const PartnerOperationalActionState({
    this.isUpdating = false,
    this.optimisticIsOpen,
    this.errorMessage,
    this.infoMessage,
  });

  final bool isUpdating;
  final bool? optimisticIsOpen;
  final String? errorMessage;
  final String? infoMessage;

  PartnerOperationalActionState copyWith({
    bool? isUpdating,
    bool? optimisticIsOpen,
    bool clearOptimistic = false,
    String? errorMessage,
    String? infoMessage,
    bool clearError = false,
    bool clearInfo = false,
  }) =>
      PartnerOperationalActionState(
        isUpdating: isUpdating ?? this.isUpdating,
        optimisticIsOpen: clearOptimistic ? null : (optimisticIsOpen ?? this.optimisticIsOpen),
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      );
}

class PartnerOperationalActionController extends StateNotifier<PartnerOperationalActionState> {
  PartnerOperationalActionController(this._ref) : super(const PartnerOperationalActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  void syncConfirmedState({required bool serverIsOpen}) {
    if (!mounted || state.isUpdating) return;
    if (state.optimisticIsOpen == serverIsOpen) {
      state = state.copyWith(clearOptimistic: true);
    }
  }

  Future<bool> toggleOperationalStatus({
    required String tenantId,
    required bool nextIsOpen,
    required bool isRealtimeConnected,
  }) async {
    if (state.isUpdating) return false;
    final link = _ref.keepAlive();
    state = PartnerOperationalActionState(
      isUpdating: true,
      optimisticIsOpen: nextIsOpen,
    );
    try {
      final confirmed = await _ref.read(partnerDashboardRepositoryProvider).setOperationalStatus(
            tenantId: tenantId,
            isOpen: nextIsOpen,
          );
      // Keep confirmed state until stream emits matching isOpen to eliminate snap-back flicker;
      // only force-invalidate when Realtime is disconnected.
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerDashboardSummaryProvider);
      }
      if (mounted) {
        state = PartnerOperationalActionState(
          optimisticIsOpen: confirmed,
          infoMessage: confirmed
              ? 'Operasional toko dibuka. Pelanggan dapat membuat booking.'
              : 'Operasional toko ditutup sementara.',
        );
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerDashboardFailure.fromError(error);
      if (mounted) {
        state = PartnerOperationalActionState(
          errorMessage: failure.message,
        );
      }
      return false;
    } finally {
      link.close();
    }
  }
}

final partnerOperationalActionProvider = StateNotifierProvider.autoDispose<
    PartnerOperationalActionController, PartnerOperationalActionState>(
  PartnerOperationalActionController.new,
);
