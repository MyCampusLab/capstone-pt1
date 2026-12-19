import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/data/payment_repository.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPaymentRepository();
  return SupabasePaymentRepository(client: client);
});

final proofImagePickerServiceProvider = Provider<ProofImagePickerService>(
  (ref) => DeviceProofImagePickerService(),
);

final qrImageSaverProvider = Provider<QrImageSaver>(
  (ref) => const PlatformQrImageSaver(),
);

final paymentSessionStreamProvider =
    StreamProvider.autoDispose.family<PaymentSession?, String>(
  (ref, reservationId) =>
      ref.watch(paymentRepositoryProvider).watchPaymentSession(reservationId),
);

@immutable
class PaymentActionState {
  const PaymentActionState({
    this.pickedProof,
    this.isPicking = false,
    this.isUploading = false,
    this.uploadProgress,
    this.isCheckingStatus = false,
    this.isSavingQr = false,
    this.errorMessage,
    this.feedbackMessage,
    this.overrideSession,
  });

  final PickedProofImage? pickedProof;
  final bool isPicking;
  final bool isUploading;
  final double? uploadProgress;
  final bool isCheckingStatus;
  final bool isSavingQr;
  final String? errorMessage;
  final String? feedbackMessage;
  final PaymentSession? overrideSession;

  PaymentActionState copyWith({
    PickedProofImage? pickedProof,
    bool clearPickedProof = false,
    bool? isPicking,
    bool? isUploading,
    double? uploadProgress,
    bool clearUploadProgress = false,
    bool? isCheckingStatus,
    bool? isSavingQr,
    String? errorMessage,
    bool clearError = false,
    String? feedbackMessage,
    bool clearFeedback = false,
    PaymentSession? overrideSession,
  }) =>
      PaymentActionState(
        pickedProof: clearPickedProof ? null : (pickedProof ?? this.pickedProof),
        isPicking: isPicking ?? this.isPicking,
        isUploading: isUploading ?? this.isUploading,
        uploadProgress: clearUploadProgress ? null : (uploadProgress ?? this.uploadProgress),
        isCheckingStatus: isCheckingStatus ?? this.isCheckingStatus,
        isSavingQr: isSavingQr ?? this.isSavingQr,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        feedbackMessage: clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
        overrideSession: overrideSession ?? this.overrideSession,
      );
}

class PaymentActionController extends StateNotifier<PaymentActionState> {
  PaymentActionController({
    required Ref ref,
    required String reservationId,
  })  : _ref = ref,
        _reservationId = reservationId,
        super(const PaymentActionState());

  final Ref _ref;
  final String _reservationId;

  Future<void> pickProof(ProofImageSource source) async {
    if (state.isPicking || state.isUploading) return;
    state = state.copyWith(isPicking: true, clearError: true, clearFeedback: true);
    try {
      final picked = await _ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      if (picked == null) {
        state = state.copyWith(isPicking: false);
        return;
      }
      state = state.copyWith(
        isPicking: false,
        pickedProof: picked,
        feedbackMessage: 'Foto bukti siap dikirim (${picked.sizeLabelKb}).',
      );
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        isPicking: false,
        errorMessage: PaymentFailure.fromError(error).message,
      );
    }
  }

  void clearPickedProof() {
    if (state.isUploading) return;
    state = state.copyWith(clearPickedProof: true, clearError: true);
  }

  void clearFeedback() {
    if (state.feedbackMessage == null) return;
    state = state.copyWith(clearFeedback: true);
  }

  Future<bool> submitProof(PaymentSession session) async {
    final proof = state.pickedProof;
    if (proof == null || state.isUploading) return false;
    state = state.copyWith(
      isUploading: true,
      uploadProgress: 0.35,
      clearError: true,
      clearFeedback: true,
    );
    try {
      await _ref.read(paymentRepositoryProvider).submitPaymentProof(
            session: session,
            proof: proof,
          );
      if (!mounted) return false;
      state = state.copyWith(
        uploadProgress: 0.85,
        overrideSession: session.copyWith(
          paymentStatus: PaymentStatus.proofSubmitted,
          proofLocked: true,
          clearRejectionReason: true,
          updatedAt: DateTime.now().toUtc(),
          isOptimisticProofSubmitted: true,
        ),
      );
      _ref.invalidate(activeTicketProvider);
      PaymentSession? refreshed;
      try {
        refreshed = await _ref
            .read(paymentRepositoryProvider)
            .fetchPaymentSession(_reservationId);
      } on Object {
        // Optimistic proofSubmitted override remains visible until next sync.
      }
      if (!mounted) return true;
      state = state.copyWith(
        isUploading: false,
        clearUploadProgress: true,
        clearPickedProof: true,
        overrideSession: refreshed,
        feedbackMessage: 'Bukti pembayaran berhasil dikirim. Menunggu verifikasi kasir.',
      );
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        isUploading: false,
        clearUploadProgress: true,
        errorMessage: PaymentFailure.fromError(error).message,
      );
      return false;
    }
  }

  Future<void> checkStatus({bool silent = false}) async {
    if (state.isCheckingStatus) return;
    if (!silent) {
      state = state.copyWith(isCheckingStatus: true, clearError: true, clearFeedback: true);
    }
    try {
      final latest = await _ref
          .read(paymentRepositoryProvider)
          .fetchPaymentSession(_reservationId);
      if (!mounted) return;
      if (latest == null) {
        if (!silent) {
          state = state.copyWith(
            isCheckingStatus: false,
            errorMessage: PaymentFailure.fromCode('payment_not_found').message,
          );
        }
        return;
      }
      String? msg;
      if (!silent) {
        if (latest.isVerified) {
          msg = 'Pembayaran sudah diverifikasi!';
        } else if (latest.isProofSubmitted) {
          msg = 'Bukti Anda sedang diperiksa kasir.';
        } else if (latest.isRejected) {
          msg = 'Bukti ditolak. Silakan unggah ulang foto yang lebih jelas.';
        } else {
          msg = 'Status diperbarui: belum ada pembayaran terverifikasi.';
        }
      }
      state = state.copyWith(
        isCheckingStatus: false,
        overrideSession: latest,
        feedbackMessage: msg,
      );
      if (latest.isVerified) {
        _ref.invalidate(activeTicketProvider);
      }
    } on Object catch (error) {
      if (!mounted) return;
      if (!silent) {
        state = state.copyWith(
          isCheckingStatus: false,
          errorMessage: PaymentFailure.fromError(error).message,
        );
      }
    }
  }

  Future<String?> saveQrPng({
    required Uint8List bytes,
    required String ticketNumber,
  }) async {
    if (state.isSavingQr) return null;
    state = state.copyWith(isSavingQr: true, clearError: true, clearFeedback: true);
    final safeTicket = ticketNumber.replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    final fileName = 'QRIS_${safeTicket.isEmpty ? 'Geges' : safeTicket}.png';
    try {
      final savedPath = await _ref.read(qrImageSaverProvider).savePng(
            bytes: bytes,
            fileName: fileName,
          );
      if (!mounted) return savedPath;
      state = state.copyWith(
        isSavingQr: false,
        feedbackMessage: 'Gambar QRIS tersimpan ke Galeri.',
      );
      return savedPath;
    } on Object catch (error) {
      if (!mounted) return null;
      state = state.copyWith(
        isSavingQr: false,
        errorMessage: PaymentFailure.fromError(error).message,
      );
      return null;
    }
  }
}

final paymentActionProvider = StateNotifierProvider.autoDispose
    .family<PaymentActionController, PaymentActionState, String>(
  (ref, reservationId) => PaymentActionController(
    ref: ref,
    reservationId: reservationId,
  ),
);

int _paymentRank(PaymentSession session) {
  if (session.isRefunded) return 5;
  if (session.isVerified) return 4;
  if (session.isRejected) return 3;
  if (session.isAwaitingVerification) return 2;
  if (session.paymentStatus == PaymentStatus.expired || session.isCancelled) return 2;
  return 1;
}

/// Resolves the freshest session between manual refresh/override and Realtime stream.
PaymentSession? pickLatestPaymentSession({
  PaymentSession? overrideSession,
  PaymentSession? streamSession,
  PaymentSession? fallbackSession,
}) {
  if (overrideSession == null && streamSession == null) return fallbackSession;
  if (overrideSession == null) return streamSession;
  if (streamSession == null) return overrideSession;

  // Refunded is terminal and overrides any earlier verified snapshot.
  if (streamSession.isRefunded && !overrideSession.isRefunded) return streamSession;
  if (overrideSession.isRefunded && !streamSession.isRefunded) return overrideSession;

  // Never regress from verified back to pre-verified states.
  if (streamSession.isVerified && !overrideSession.isVerified) return streamSession;
  if (overrideSession.isVerified && !streamSession.isVerified) return overrideSession;

  // Preserve optimistic proofSubmitted over stale pending emissions before server echoes back.
  if (overrideSession.isOptimisticProofSubmitted &&
      streamSession.paymentStatus == PaymentStatus.pending &&
      !streamSession.proofLocked) {
    return overrideSession;
  }

  final oTime = overrideSession.updatedAt;
  final sTime = streamSession.updatedAt;
  if (sTime != null && oTime != null) {
    if (sTime.isAfter(oTime)) return streamSession;
    if (oTime.isAfter(sTime)) return overrideSession;
    // Equal timestamps (same transaction): pick the further-advanced lifecycle state.
    return _paymentRank(streamSession) >= _paymentRank(overrideSession)
        ? streamSession
        : overrideSession;
  }
  if (_paymentRank(overrideSession) > _paymentRank(streamSession)) {
    return overrideSession;
  }
  return streamSession;
}
