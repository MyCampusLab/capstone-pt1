import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnerPaymentRepository {
  Future<PartnerPaymentBoard> fetchBoard(String tenantId);

  Stream<PartnerPaymentBoard> watchBoard(String tenantId);

  Future<String?> createProofSignedUrl(String storagePath);

  Future<void> verifyPaymentManual({
    required String paymentId,
    String? note,
  });

  Future<void> rejectPaymentProof({
    required String paymentId,
    required String reason,
  });

  Future<void> reconcileUnmatchedPayment({
    required String unmatchedId,
    required String reservationId,
    String? note,
  });

  Future<void> dismissUnmatchedPayment({
    required String unmatchedId,
    required String note,
  });
}

class SupabasePartnerPaymentRepository implements PartnerPaymentRepository {
  SupabasePartnerPaymentRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const String _proofBucket = 'payment-proofs';
  static const int _signedUrlTtlSeconds = 900;

  @override
  Future<PartnerPaymentBoard> fetchBoard(String tenantId) async {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      throw PartnerPaymentFailure.invalidTenantId();
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_partner_payment_verification_board',
        params: {'p_tenant_id': cleanTenantId},
      );
      if (result is Map<String, dynamic>) {
        return PartnerPaymentBoard.fromMap(result);
      }
      if (result is Map) {
        return PartnerPaymentBoard.fromMap(Map<String, dynamic>.from(result));
      }
      throw const PartnerPaymentFailure(
        code: 'invalid_response',
        message: 'Format daftar verifikasi pembayaran tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }

  @override
  Stream<PartnerPaymentBoard> watchBoard(String tenantId) {
    final cleanTenantId = tenantId.trim();
    if (!isValidUuid(cleanTenantId)) {
      return Stream<PartnerPaymentBoard>.error(
        PartnerPaymentFailure.invalidTenantId(),
      );
    }

    late final StreamController<PartnerPaymentBoard> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    PartnerPaymentBoard? lastBoard;
    var isRealtimeConnected = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void emitRealtimeState({required bool connected}) {
      if (cancelled || controller.isClosed || isRealtimeConnected == connected) return;
      isRealtimeConnected = connected;
      final current = lastBoard;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastBoard = updated;
        controller.add(updated);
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
        final failure = PartnerPaymentFailure.fromError(error);
        if (!hasEmitted || failure.isAuthBlocked) {
          hasEmitted = true;
          controller.addError(failure);
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<PartnerPaymentBoard>(
      onListen: () {
        unawaited(emitLatest());
        try {
          // Assign before chaining so onCancel always removes partially created channels.
          final created = _client.channel(
            'partner-pay-$cleanTenantId-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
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
                table: 'unmatched_payment_notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'tenant_id',
                  value: cleanTenantId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
            switch (status) {
              case RealtimeSubscribeStatus.subscribed:
                final wasDisconnected = !isRealtimeConnected;
                emitRealtimeState(connected: true);
                if (wasDisconnected && hasEmitted) {
                  scheduleEmit();
                }
              case RealtimeSubscribeStatus.channelError:
              case RealtimeSubscribeStatus.timedOut:
              case RealtimeSubscribeStatus.closed:
                emitRealtimeState(connected: false);
            }
          });
        } on Object {
          emitRealtimeState(connected: false);
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        final activeChannel = channel;
        channel = null;
        if (activeChannel != null) {
          try {
            await _client.removeChannel(activeChannel);
          } on Object {
            // Channel teardown may throw if socket already closed.
          }
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<String?> createProofSignedUrl(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty ||
        clean.length > 255 ||
        clean.contains('..') ||
        clean.contains(r'\') ||
        clean.startsWith('/')) {
      return null;
    }
    try {
      final url = await _client.storage
          .from(_proofBucket)
          .createSignedUrl(clean, _signedUrlTtlSeconds);
      return url.trim().isEmpty ? null : url;
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }

  @override
  Future<void> verifyPaymentManual({
    required String paymentId,
    String? note,
  }) async {
    final cleanPaymentId = paymentId.trim();
    if (!isValidUuid(cleanPaymentId)) {
      throw PartnerPaymentFailure.invalidInput('ID pembayaran tidak valid.');
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'verify_payment_manual',
        params: {
          'p_payment_id': cleanPaymentId,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }

  @override
  Future<void> rejectPaymentProof({
    required String paymentId,
    required String reason,
  }) async {
    final cleanPaymentId = paymentId.trim();
    if (!isValidUuid(cleanPaymentId)) {
      throw PartnerPaymentFailure.invalidInput('ID pembayaran tidak valid.');
    }
    final cleanReason = sanitizeNoteText(reason, maxChars: 300);
    if (cleanReason.length < 5) {
      throw PartnerPaymentFailure.invalidInput(
        'Alasan penolakan wajib diisi minimal 5 karakter.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'reject_payment_proof',
        params: {
          'p_payment_id': cleanPaymentId,
          'p_reason': cleanReason,
        },
      );
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }

  @override
  Future<void> reconcileUnmatchedPayment({
    required String unmatchedId,
    required String reservationId,
    String? note,
  }) async {
    final cleanUnmatchedId = unmatchedId.trim();
    final cleanReservationId = reservationId.trim();
    if (!isValidUuid(cleanUnmatchedId) || !isValidUuid(cleanReservationId)) {
      throw PartnerPaymentFailure.invalidInput('ID transaksi atau reservasi tidak valid.');
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'reconcile_unmatched_payment',
        params: {
          'p_unmatched_id': cleanUnmatchedId,
          'p_reservation_id': cleanReservationId,
          if (cleanNote.isNotEmpty) 'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }

  @override
  Future<void> dismissUnmatchedPayment({
    required String unmatchedId,
    required String note,
  }) async {
    final cleanUnmatchedId = unmatchedId.trim();
    if (!isValidUuid(cleanUnmatchedId)) {
      throw PartnerPaymentFailure.invalidInput('ID notifikasi uang masuk tidak valid.');
    }
    final cleanNote = sanitizeNoteText(note, maxChars: 300);
    if (cleanNote.length < 3) {
      throw PartnerPaymentFailure.invalidInput(
        'Catatan penutupan wajib diisi minimal 3 karakter.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'dismiss_unmatched_payment',
        params: {
          'p_unmatched_id': cleanUnmatchedId,
          'p_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw PartnerPaymentFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnerPaymentRepository implements PartnerPaymentRepository {
  const UnconfiguredPartnerPaymentRepository();

  @override
  Future<PartnerPaymentBoard> fetchBoard(String tenantId) =>
      Future<PartnerPaymentBoard>.error(PartnerPaymentFailure.unconfigured());

  @override
  Stream<PartnerPaymentBoard> watchBoard(String tenantId) =>
      Stream<PartnerPaymentBoard>.error(PartnerPaymentFailure.unconfigured());

  @override
  Future<String?> createProofSignedUrl(String storagePath) =>
      Future<String?>.error(PartnerPaymentFailure.unconfigured());

  @override
  Future<void> verifyPaymentManual({required String paymentId, String? note}) =>
      Future<void>.error(PartnerPaymentFailure.unconfigured());

  @override
  Future<void> rejectPaymentProof({required String paymentId, required String reason}) =>
      Future<void>.error(PartnerPaymentFailure.unconfigured());

  @override
  Future<void> reconcileUnmatchedPayment({
    required String unmatchedId,
    required String reservationId,
    String? note,
  }) =>
      Future<void>.error(PartnerPaymentFailure.unconfigured());

  @override
  Future<void> dismissUnmatchedPayment({required String unmatchedId, required String note}) =>
      Future<void>.error(PartnerPaymentFailure.unconfigured());
}
