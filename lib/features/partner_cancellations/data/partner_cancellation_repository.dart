import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnerCancellationRepository {
  Future<PartnerCancellationBoard> fetchBoard(String tenantId);

  Stream<PartnerCancellationBoard> watchBoard(String tenantId);

  Future<String> uploadRefundProof({
    required String tenantId,
    required String reservationId,
    required String? customerId,
    required PickedProofImage image,
  });

  Future<void> approveRefund({
    required String reservationId,
    required String refundNote,
    required String refundProofPath,
  });

  Future<void> rejectRefund({
    required String reservationId,
    required String refundNote,
  });

  Future<void> deleteUnreferencedRefundProof(String storagePath);

  Future<String?> createProofSignedUrl(String storagePath);
}

class SupabasePartnerCancellationRepository implements PartnerCancellationRepository {
  SupabasePartnerCancellationRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const String _proofBucket = 'payment-proofs';
  static const int _signedUrlTtlSeconds = 900;
  static const int _maxUploadBytes = 1800 * 1024;

  @override
  Future<PartnerCancellationBoard> fetchBoard(String tenantId) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      throw PartnerCancellationFailure.invalidTenantId();
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_cancellation_requests',
        params: {'p_tenant_id': cleanTenantId},
      );
      if (result is Map<String, dynamic>) {
        return PartnerCancellationBoard.fromMap(result);
      }
      if (result is Map) {
        return PartnerCancellationBoard.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerCancellationFailure(
        code: 'invalid_response',
        message: 'Format daftar pengajuan batal tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerCancellationFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerCancellationBoard> watchBoard(String tenantId) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<PartnerCancellationBoard>.error(
        PartnerCancellationFailure.invalidTenantId(),
      );
    }

    late final StreamController<PartnerCancellationBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerCancellationBoard? lastBoard;
    var isRealtimeConnected = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detachChannel() {
      debounceTimer?.cancel();
      final active = channel;
      channel = null;
      if (active != null) {
        unawaited(_client.removeChannel(active));
      }
    }

    late void Function() scheduleEmit;

    void emitRealtimeState({required bool connected}) {
      if (cancelled || controller.isClosed || isRealtimeConnected == connected) return;
      final reconnected = !isRealtimeConnected && connected;
      isRealtimeConnected = connected;
      final current = lastBoard;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastBoard = updated;
        controller.add(updated);
      }
      if (reconnected && hasEmitted) {
        scheduleEmit();
      }
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final board = await fetchBoard(cleanTenantId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final decorated = board.copyWith(isRealtimeConnected: isRealtimeConnected);
        lastBoard = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnerCancellationFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detachChannel();
          hasEmitted = true;
          controller.addError(failure);
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<PartnerCancellationBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'partner-cancel-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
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
                  value: cleanTenantId,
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
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                final connected = status == RealtimeSubscribeStatus.subscribed;
                emitRealtimeState(connected: connected);
              });
        } on Object {
          emitRealtimeState(connected: false);
        }
      },
      onCancel: () {
        cancelled = true;
        detachChannel();
      },
    );

    return controller.stream;
  }

  @override
  Future<String> uploadRefundProof({
    required String tenantId,
    required String reservationId,
    required String? customerId,
    required PickedProofImage image,
  }) async {
    final cleanTenantId = tenantId.trim().toLowerCase();
    final cleanResId = reservationId.trim().toLowerCase();
    if (!isValidUuid(cleanTenantId) || !isValidUuid(cleanResId)) {
      throw const PartnerCancellationFailure(
        code: 'invalid_proof_path',
        message: 'ID toko atau tiket tidak valid untuk unggah bukti refund.',
      );
    }
    if (image.bytes.isEmpty) {
      throw const PartnerCancellationFailure(
        code: 'unsupported_format',
        message: 'Foto bukti kosong atau tidak valid.',
      );
    }
    if (image.bytes.length > _maxUploadBytes) {
      throw const PartnerCancellationFailure(
        code: 'file_too_large',
        message: 'Ukuran foto bukti maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
      );
    }
    final detected = DeviceProofImagePickerService.detectImageFormat(image.bytes);
    if (detected == null) {
      throw const PartnerCancellationFailure(
        code: 'unsupported_format',
        message: 'Format file tidak didukung. Gunakan foto JPG, PNG, atau WebP.',
      );
    }

    final cleanCustomerId = customerId?.trim().toLowerCase() ?? '';
    final ownerSegment = isValidUuid(cleanCustomerId) ? cleanCustomerId : 'walkin';
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final storagePath = '$cleanTenantId/$ownerSegment/refund_${cleanResId}_$ts.${detected.ext}';

    try {
      await _client.storage.from(_proofBucket).uploadBinary(
            storagePath,
            image.bytes,
            fileOptions: FileOptions(
              contentType: detected.mime,
            ),
          );
      return storagePath;
    } on Object catch (error) {
      throw PartnerCancellationFailure.fromError(error);
    }
  }

  @override
  Future<void> approveRefund({
    required String reservationId,
    required String refundNote,
    required String refundProofPath,
  }) async {
    final cleanResId = reservationId.trim();
    final cleanNote = sanitizeNoteText(refundNote, maxChars: 300);
    if (!isValidUuid(cleanResId)) {
      throw const PartnerCancellationFailure(
        code: 'reservation_not_found',
        message: 'ID tiket tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'approve_cancellation_refund',
        params: {
          'p_reservation_id': cleanResId,
          'p_refund_note': cleanNote,
          'p_refund_proof_path': refundProofPath.trim(),
        },
      );
    } on Object catch (error) {
      throw PartnerCancellationFailure.fromError(error);
    }
  }

  @override
  Future<void> rejectRefund({
    required String reservationId,
    required String refundNote,
  }) async {
    final cleanResId = reservationId.trim();
    final cleanNote = sanitizeNoteText(refundNote, maxChars: 300);
    if (!isValidUuid(cleanResId)) {
      throw const PartnerCancellationFailure(
        code: 'reservation_not_found',
        message: 'ID tiket tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'reject_cancellation_refund',
        params: {
          'p_reservation_id': cleanResId,
          'p_refund_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerCancellationFailure.fromError(error);
    }
  }

  @override
  Future<void> deleteUnreferencedRefundProof(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty || clean.length > 255 || clean.contains('..') || clean.contains(r'\')) {
      return;
    }
    try {
      await _client.storage.from(_proofBucket).remove([clean]);
    } on Object {
      // Best-effort orphan cleanup; RLS protects committed proofs.
    }
  }

  @override
  Future<String?> createProofSignedUrl(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty ||
        clean.length > 255 ||
        clean.startsWith('/') ||
        clean.contains('..') ||
        clean.contains(r'\')) {
      return null;
    }
    try {
      return await _client.storage
          .from(_proofBucket)
          .createSignedUrl(clean, _signedUrlTtlSeconds);
    } on Object {
      return null;
    }
  }
}

class UnconfiguredPartnerCancellationRepository implements PartnerCancellationRepository {
  const UnconfiguredPartnerCancellationRepository();

  PartnerCancellationFailure _err() => const PartnerCancellationFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<PartnerCancellationBoard> fetchBoard(String tenantId) async => throw _err();

  @override
  Stream<PartnerCancellationBoard> watchBoard(String tenantId) =>
      Stream<PartnerCancellationBoard>.error(_err());

  @override
  Future<String> uploadRefundProof({
    required String tenantId,
    required String reservationId,
    required String? customerId,
    required PickedProofImage image,
  }) async =>
      throw _err();

  @override
  Future<void> approveRefund({
    required String reservationId,
    required String refundNote,
    required String refundProofPath,
  }) async =>
      throw _err();

  @override
  Future<void> rejectRefund({
    required String reservationId,
    required String refundNote,
  }) async =>
      throw _err();

  @override
  Future<void> deleteUnreferencedRefundProof(String storagePath) async {}

  @override
  Future<String?> createProofSignedUrl(String storagePath) async => null;
}
