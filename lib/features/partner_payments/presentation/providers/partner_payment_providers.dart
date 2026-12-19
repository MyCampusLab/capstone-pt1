import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_payments/data/partner_payment_repository.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';

final partnerPaymentRepositoryProvider = Provider<PartnerPaymentRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerPaymentRepository();
  return SupabasePartnerPaymentRepository(client: client);
});

final partnerPaymentBoardProvider = StreamProvider.autoDispose<PartnerPaymentBoard>((ref) {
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
    return Stream<PartnerPaymentBoard>.error(
      const PartnerPaymentFailure(
        code: 'account_suspended',
        message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      ),
    );
  }
  final role = identity.role;
  final tenantId = identity.tenantId;
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    return Stream<PartnerPaymentBoard>.error(
      const PartnerPaymentFailure(
        code: 'forbidden_tenant_access',
        message: 'Akses verifikasi pembayaran khusus Pemilik Toko dan Kasir.',
      ),
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    return Stream<PartnerPaymentBoard>.error(
      PartnerPaymentFailure.invalidTenantId(),
    );
  }
  return ref.watch(partnerPaymentRepositoryProvider).watchBoard(tenantId);
});

final paymentProofSignedUrlProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, storagePath) async {
  if (storagePath.trim().isEmpty) return null;
  return ref.watch(partnerPaymentRepositoryProvider).createProofSignedUrl(storagePath);
});

@immutable
class PartnerPaymentActionState {
  const PartnerPaymentActionState({
    this.busyItemId,
    this.errorMessage,
    this.infoMessage,
  });

  final String? busyItemId;
  final String? errorMessage;
  final String? infoMessage;

  bool isBusyFor(String id) => busyItemId == id;
  bool get isAnyBusy => busyItemId != null;

  PartnerPaymentActionState copyWith({
    String? busyItemId,
    bool clearBusy = false,
    String? errorMessage,
    String? infoMessage,
    bool clearError = false,
    bool clearInfo = false,
  }) =>
      PartnerPaymentActionState(
        busyItemId: clearBusy ? null : (busyItemId ?? this.busyItemId),
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      );
}

class PartnerPaymentActionController extends StateNotifier<PartnerPaymentActionState> {
  PartnerPaymentActionController(this._ref) : super(const PartnerPaymentActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<bool> _runAction({
    required String itemId,
    required String successMessage,
    required Future<void> Function(PartnerPaymentRepository repo) action,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerPaymentActionState(busyItemId: itemId);
    try {
      await action(_ref.read(partnerPaymentRepositoryProvider));
      final isRealtimeConnected =
          _ref.read(partnerPaymentBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerPaymentBoardProvider);
      }
      if (mounted) {
        state = PartnerPaymentActionState(infoMessage: successMessage);
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerPaymentFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerPaymentBoardProvider);
      }
      if (mounted) {
        state = PartnerPaymentActionState(errorMessage: failure.message);
      }
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> verifyManual({
    required String paymentId,
    String? note,
  }) =>
      _runAction(
        itemId: paymentId,
        successMessage: 'Pembayaran berhasil diverifikasi lunas.',
        action: (repo) => repo.verifyPaymentManual(paymentId: paymentId, note: note),
      );

  Future<bool> rejectProof({
    required String paymentId,
    required String reason,
  }) =>
      _runAction(
        itemId: paymentId,
        successMessage: 'Bukti ditolak. Pelanggan diberi waktu 15 menit untuk unggah ulang.',
        action: (repo) => repo.rejectPaymentProof(paymentId: paymentId, reason: reason),
      );

  Future<bool> reconcileUnmatched({
    required String unmatchedId,
    required String reservationId,
    String? note,
  }) =>
      _runAction(
        itemId: unmatchedId,
        successMessage: 'Mutasi DompetKu berhasil dicocokkan ke tiket.',
        action: (repo) => repo.reconcileUnmatchedPayment(
          unmatchedId: unmatchedId,
          reservationId: reservationId,
          note: note,
        ),
      );

  Future<bool> dismissUnmatched({
    required String unmatchedId,
    required String note,
  }) =>
      _runAction(
        itemId: unmatchedId,
        successMessage: 'Notifikasi uang masuk ditandai selesai.',
        action: (repo) => repo.dismissUnmatchedPayment(unmatchedId: unmatchedId, note: note),
      );
}

final partnerPaymentActionProvider = StateNotifierProvider.autoDispose<
    PartnerPaymentActionController, PartnerPaymentActionState>(
  PartnerPaymentActionController.new,
);
