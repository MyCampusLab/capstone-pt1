import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_cancellations/data/partner_cancellation_repository.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

final partnerCancellationRepositoryProvider = Provider<PartnerCancellationRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerCancellationRepository();
  return SupabasePartnerCancellationRepository(client: client);
});

final partnerCancellationBoardProvider =
    StreamProvider.autoDispose<PartnerCancellationBoard>((ref) {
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
    return Stream<PartnerCancellationBoard>.error(
      const PartnerCancellationFailure(
        code: 'account_suspended',
        message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
        isAuthBlocked: true,
      ),
    );
  }
  final role = identity.role;
  final tenantId = identity.tenantId;
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    return Stream<PartnerCancellationBoard>.error(
      const PartnerCancellationFailure(
        code: 'forbidden_tenant_access',
        message: 'Akses pengajuan batal khusus Pemilik Toko dan Kasir.',
        isAuthBlocked: true,
      ),
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    return Stream<PartnerCancellationBoard>.error(
      PartnerCancellationFailure.invalidTenantId(),
    );
  }
  return ref.watch(partnerCancellationRepositoryProvider).watchBoard(tenantId);
});

final refundProofSignedUrlProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, storagePath) async {
  if (storagePath.trim().isEmpty) return null;
  return ref.watch(partnerCancellationRepositoryProvider).createProofSignedUrl(storagePath);
});

@immutable
class PartnerCancellationActionState {
  const PartnerCancellationActionState({
    this.busyReservationId,
    this.errorMessage,
    this.infoMessage,
  });

  final String? busyReservationId;
  final String? errorMessage;
  final String? infoMessage;

  bool isBusyFor(String id) => busyReservationId == id;
  bool get isAnyBusy => busyReservationId != null;
}

class PartnerCancellationActionController
    extends StateNotifier<PartnerCancellationActionState> {
  PartnerCancellationActionController(this._ref)
      : super(const PartnerCancellationActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerCancellationActionState(busyReservationId: state.busyReservationId);
  }

  Future<({bool ok, String? errorMessage, String? uploadedPath})> approveWithProof({
    required PartnerCancellationItem item,
    required String note,
    required PickedProofImage proofImage,
    String? existingProofPath,
  }) async {
    if (state.isAnyBusy) {
      return (
        ok: false,
        errorMessage: 'Tunggu proses refund sebelumnya selesai.',
        uploadedPath: existingProofPath,
      );
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    if (cleanNote.length < 3) {
      return (
        ok: false,
        errorMessage: 'Catatan refund wajib diisi minimal 3 karakter.',
        uploadedPath: existingProofPath,
      );
    }

    final link = _ref.keepAlive();
    state = PartnerCancellationActionState(busyReservationId: item.reservationId);
    var uploadedPath = existingProofPath;
    try {
      final repo = _ref.read(partnerCancellationRepositoryProvider);
      if (uploadedPath == null || uploadedPath.trim().isEmpty) {
        uploadedPath = await repo.uploadRefundProof(
          tenantId: item.tenantId,
          reservationId: item.reservationId,
          customerId: item.customerId,
          image: proofImage,
        );
      }
      await repo.approveRefund(
        reservationId: item.reservationId,
        refundNote: cleanNote,
        refundProofPath: uploadedPath,
      );
      final isRealtimeConnected =
          _ref.read(partnerCancellationBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref
        ..invalidate(partnerDashboardSummaryProvider)
        ..invalidate(partnerLiveQueueBoardProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerCancellationBoardProvider);
      }
      if (mounted) {
        state = PartnerCancellationActionState(
          infoMessage: 'Refund ${item.ticketNumber} disetujui dan bukti tersimpan.',
        );
      }
      return (ok: true, errorMessage: null, uploadedPath: uploadedPath);
    } on Object catch (error) {
      final failure = PartnerCancellationFailure.fromError(error);
      if (failure.code == 'refund_proof_not_found' || failure.code == 'invalid_proof_path') {
        uploadedPath = null;
      }
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerCancellationBoardProvider);
      }
      if (mounted) {
        state = PartnerCancellationActionState(errorMessage: failure.message);
      }
      return (ok: false, errorMessage: failure.message, uploadedPath: uploadedPath);
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> reject({
    required String reservationId,
    required String note,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu proses refund sebelumnya selesai.');
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    if (cleanNote.length < 3) {
      return (ok: false, errorMessage: 'Catatan penolakan wajib diisi minimal 3 karakter.');
    }

    final link = _ref.keepAlive();
    state = PartnerCancellationActionState(busyReservationId: reservationId);
    try {
      await _ref.read(partnerCancellationRepositoryProvider).rejectRefund(
            reservationId: reservationId,
            refundNote: cleanNote,
          );
      final isRealtimeConnected =
          _ref.read(partnerCancellationBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref
        ..invalidate(partnerDashboardSummaryProvider)
        ..invalidate(partnerLiveQueueBoardProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerCancellationBoardProvider);
      }
      if (mounted) {
        state = const PartnerCancellationActionState(
          infoMessage: 'Pengajuan refund ditolak. Tiket dikembalikan ke antrean aktif.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerCancellationFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerCancellationBoardProvider);
      }
      if (mounted) {
        state = PartnerCancellationActionState(errorMessage: failure.message);
      }
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }
}

final partnerCancellationActionProvider = StateNotifierProvider.autoDispose<
    PartnerCancellationActionController, PartnerCancellationActionState>(
  PartnerCancellationActionController.new,
);
