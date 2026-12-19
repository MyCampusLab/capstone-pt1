import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PaymentRepository {
  Future<PaymentSession?> fetchPaymentSession(String reservationId);

  Stream<PaymentSession?> watchPaymentSession(String reservationId);

  Future<void> submitPaymentProof({
    required PaymentSession session,
    required PickedProofImage proof,
  });
}

class SupabasePaymentRepository implements PaymentRepository {
  SupabasePaymentRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const int _maxProofBytes = 1800 * 1024;
  static const String _proofBucket = 'payment-proofs';
  static const int _signedUrlTtlSeconds = 3600;
  static const Duration _realtimeDebounce = Duration(milliseconds: 150);

  static const String _reservationColumns =
      'id, tenant_id, customer_id, barber_id, service_id, additional_services, '
      'queue_date, ticket_number, status, estimated_duration, estimated_start_time, '
      'checkin_qr_token, expires_at, cancellation_reason, updated_at';

  static const String _paymentColumns =
      'id, tenant_id, reservation_id, payment_method, base_amount, unique_code, '
      'amount, qris_dynamic_payload, status, proof_storage_path, proof_locked, '
      'rejection_reason, app_source, verified_at, expires_at, updated_at';

  // Intentionally omits qris_raw_payload to avoid pulling tenant static QR secrets.
  static const String _tenantColumns = 'id, name, phone, bank_account_info';

  static String _resolveExtension(PickedProofImage proof) {
    final mime = proof.mimeType.trim().toLowerCase();
    if (mime == 'image/png') return 'png';
    if (mime == 'image/webp') return 'webp';
    return 'jpg';
  }

  static String _resolveMimeType(PickedProofImage proof) {
    final mime = proof.mimeType.trim().toLowerCase();
    if (mime == 'image/png' || mime == 'image/webp' || mime == 'image/jpeg') {
      return mime;
    }
    return 'image/jpeg';
  }

  @override
  Future<PaymentSession?> fetchPaymentSession(String reservationId) async {
    if (!isValidUuid(reservationId)) return null;
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw PaymentFailure.fromCode('unauthenticated');
    }

    final initial = await Future.wait<Object?>([
      _client
          .from('queue_reservations')
          .select(_reservationColumns)
          .eq('id', reservationId)
          .eq('customer_id', userId)
          .maybeSingle(),
      _client
          .from('payments')
          .select(_paymentColumns)
          .eq('reservation_id', reservationId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle(),
    ]);

    final reservation = initial[0] as Map<String, dynamic>?;
    final payment = initial[1] as Map<String, dynamic>?;
    if (reservation == null || payment == null) return null;

    final tenantId = reservation['tenant_id']?.toString() ?? '';
    final paymentTenantId = payment['tenant_id']?.toString() ?? '';
    if (tenantId.isEmpty || paymentTenantId != tenantId) return null;

    final barberId = reservation['barber_id']?.toString() ?? '';
    final serviceId = reservation['service_id']?.toString() ?? '';
    final proofPath = payment['proof_storage_path']?.toString().trim() ?? '';

    final details = await Future.wait<Object?>([
      if (isValidUuid(tenantId))
        _client.from('tenants').select(_tenantColumns).eq('id', tenantId).maybeSingle()
      else
        Future<Map<String, dynamic>?>.value(),
      if (isValidUuid(barberId))
        _client
            .from('barbers')
            .select('id, name, chair_number')
            .eq('id', barberId)
            .eq('tenant_id', tenantId)
            .maybeSingle()
      else
        Future<Map<String, dynamic>?>.value(),
      if (isValidUuid(serviceId))
        _client
            .from('services')
            .select('id, name')
            .eq('id', serviceId)
            .eq('tenant_id', tenantId)
            .maybeSingle()
      else
        Future<Map<String, dynamic>?>.value(),
      _resolveSignedProofUrl(proofPath),
    ]);

    return PaymentSession.fromRows(
      reservation: reservation,
      payment: payment,
      tenant: details[0] as Map<String, dynamic>?,
      barber: details[1] as Map<String, dynamic>?,
      service: details[2] as Map<String, dynamic>?,
      proofSignedUrl: details[3] as String?,
    );
  }

  Future<String?> _resolveSignedProofUrl(String path) async {
    if (path.isEmpty) return null;
    try {
      return await _client.storage
          .from(_proofBucket)
          .createSignedUrl(path, _signedUrlTtlSeconds);
    } on Object {
      return null;
    }
  }

  @override
  Stream<PaymentSession?> watchPaymentSession(String reservationId) {
    late final StreamController<PaymentSession?> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final session = await fetchPaymentSession(reservationId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(session);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PaymentFailure.fromError(error);
        // Surface terminal auth errors even after initial emit; keep last bill on transient drops.
        if (!hasEmitted || failure.code == 'unauthenticated') {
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

    controller = StreamController<PaymentSession?>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(reservationId)) return;
        try {
          channel = _client
              .channel(
                'payment-session-$reservationId-${DateTime.now().microsecondsSinceEpoch}',
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'payments',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'reservation_id',
                  value: reservationId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: reservationId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, error) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  // Re-sync after initial connect or automatic reconnect.
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Initial snapshot + manual "Cek Status" remain usable if socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (!controller.isClosed) {
          await controller.close();
        }
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup on dispose.
          }
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<void> submitPaymentProof({
    required PaymentSession session,
    required PickedProofImage proof,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw PaymentFailure.fromCode('unauthenticated');
    }
    if (!isValidUuid(session.tenantId) || !isValidUuid(session.paymentId)) {
      throw PaymentFailure.fromCode('payment_not_found');
    }
    if (proof.bytes.isEmpty) {
      throw PaymentFailure.fromCode('invalid_image');
    }
    if (proof.bytes.length > _maxProofBytes) {
      throw PaymentFailure.fromCode('file_too_large');
    }

    final ext = _resolveExtension(proof);
    final mime = _resolveMimeType(proof);
    final storagePath =
        '${session.tenantId}/$userId/${session.paymentId}_${DateTime.now().millisecondsSinceEpoch}.$ext';

    try {
      await _client.storage.from(_proofBucket).uploadBinary(
            storagePath,
            proof.bytes,
            fileOptions: FileOptions(contentType: mime),
          );
      await _client.rpc<dynamic>(
        'submit_payment_proof',
        params: {
          'p_payment_id': session.paymentId,
          'p_proof_storage_path': storagePath,
        },
      );
    } on Object catch (error) {
      throw PaymentFailure.fromError(error);
    }
  }
}

class UnconfiguredPaymentRepository implements PaymentRepository {
  const UnconfiguredPaymentRepository();

  @override
  Future<PaymentSession?> fetchPaymentSession(String reservationId) async => null;

  @override
  Stream<PaymentSession?> watchPaymentSession(String reservationId) =>
      const Stream<PaymentSession?>.empty();

  @override
  Future<void> submitPaymentProof({
    required PaymentSession session,
    required PickedProofImage proof,
  }) async {
    throw PaymentFailure.fromCode('payment_error');
  }
}
