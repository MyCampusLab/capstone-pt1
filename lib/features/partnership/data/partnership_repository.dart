import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partnership/data/kyc_document_picker_service.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PartnershipRepository {
  Future<List<TenantApplication>> fetchMyApplications(String userId);

  Stream<List<TenantApplication>> watchMyApplications(String userId);

  Future<TenantApplication?> fetchApplicationById(String applicationId);

  Stream<TenantApplication?> watchApplicationById(String applicationId);

  Future<TenantApplication> submitApplication(TenantApplicationRequest request);

  Future<void> cancelApplication(String applicationId);
}

class SupabasePartnershipRepository implements PartnershipRepository {
  SupabasePartnershipRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const Duration _realtimeDebounce = Duration(milliseconds: 150);
  static const String _kycBucket = 'kyc-documents';
  static const String _columns =
      'id, applicant_user_id, business_name, legal_name, owner_name, owner_email, '
      'owner_phone, address, tax_id, business_doc_path, tax_doc_path, package_code, '
      'package_price, status, review_note, reviewed_at, approved_tenant_id, created_at';

  @override
  Future<List<TenantApplication>> fetchMyApplications(String userId) async {
    if (!isValidUuid(userId)) return const [];
    try {
      final rows = await _client
          .from('tenant_applications')
          .select(_columns)
          .eq('applicant_user_id', userId)
          .order('created_at', ascending: false)
          .limit(50);
      return rows.map(TenantApplication.fromMap).toList(growable: false);
    } on Object catch (error) {
      throw PartnershipFailure.fromError(error);
    }
  }

  @override
  Stream<List<TenantApplication>> watchMyApplications(String userId) {
    late final StreamController<List<TenantApplication>> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final items = await fetchMyApplications(userId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(items);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(PartnershipFailure.fromError(error));
        }
      }
    }

    void scheduleEmit() {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    }

    controller = StreamController<List<TenantApplication>>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(userId)) return;
        try {
          channel = _client
              .channel('tenant-apps-$userId-${DateTime.now().microsecondsSinceEpoch}')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenant_applications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'applicant_user_id',
                  value: userId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Keep initial snapshot active if socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup before closing stream controller.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<TenantApplication?> fetchApplicationById(String applicationId) async {
    if (!isValidUuid(applicationId)) return null;
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw PartnershipFailure.fromCode('unauthenticated');
    }
    try {
      final row = await _client
          .from('tenant_applications')
          .select(_columns)
          .eq('id', applicationId)
          .eq('applicant_user_id', userId)
          .maybeSingle();
      if (row == null) return null;
      return TenantApplication.fromMap(row);
    } on Object catch (error) {
      throw PartnershipFailure.fromError(error);
    }
  }

  @override
  Stream<TenantApplication?> watchApplicationById(String applicationId) {
    late final StreamController<TenantApplication?> controller;
    RealtimeChannel? channel;
    Timer? debounceTimer;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final item = await fetchApplicationById(applicationId);
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        hasEmitted = true;
        controller.add(item);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = PartnershipFailure.fromError(error);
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

    controller = StreamController<TenantApplication?>(
      onListen: () {
        unawaited(emitLatest());
        if (!isValidUuid(applicationId)) return;
        try {
          channel = _client
              .channel('tenant-app-$applicationId-${DateTime.now().microsecondsSinceEpoch}')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenant_applications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: applicationId,
                ),
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                if (cancelled || controller.isClosed) return;
                if (status == RealtimeSubscribeStatus.subscribed) {
                  scheduleEmit();
                } else if ((status == RealtimeSubscribeStatus.channelError ||
                        status == RealtimeSubscribeStatus.timedOut) &&
                    !hasEmitted) {
                  unawaited(emitLatest());
                }
              });
        } on Object {
          // Keep initial snapshot active if socket fails.
        }
      },
      onCancel: () async {
        cancelled = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final active = channel;
        channel = null;
        if (active != null) {
          try {
            await _client.removeChannel(active);
          } on Object {
            // Best-effort cleanup before closing stream controller.
          }
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  Future<String?> _uploadDoc({
    required String userId,
    required String prefix,
    required PickedKycDocument? doc,
  }) async {
    if (doc == null) return null;
    if (doc.bytes.isEmpty || doc.bytes.length > DeviceKycDocumentPickerService.maxDocumentBytes) {
      throw PartnershipFailure.fromCode('file_too_large');
    }
    final path = '$userId/${prefix}_${DateTime.now().millisecondsSinceEpoch}.${doc.extension}';
    await _client.storage.from(_kycBucket).uploadBinary(
          path,
          doc.bytes,
          fileOptions: FileOptions(contentType: doc.mimeType),
        );
    return path;
  }

  @override
  Future<TenantApplication> submitApplication(TenantApplicationRequest request) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw PartnershipFailure.fromCode('unauthenticated');
    }
    try {
      final businessDocPath = await _uploadDoc(
        userId: userId,
        prefix: 'business',
        doc: request.businessDoc,
      );
      final taxDocPath = await _uploadDoc(
        userId: userId,
        prefix: 'tax',
        doc: request.taxDoc,
      );

      final row = await _client
          .from('tenant_applications')
          .insert({
            'applicant_user_id': userId,
            'business_name': sanitizeNoteText(request.businessName, maxChars: 120),
            if (sanitizeNoteText(request.legalName, maxChars: 120).isNotEmpty)
              'legal_name': sanitizeNoteText(request.legalName, maxChars: 120),
            'owner_name': sanitizeNoteText(request.ownerName, maxChars: 120),
            'owner_email': sanitizeNoteText(request.ownerEmail, maxChars: 120),
            'owner_phone': sanitizeNoteText(request.ownerPhone, maxChars: 32),
            'address': sanitizeNoteText(request.address, maxChars: 300),
            if (sanitizeNoteText(request.taxId, maxChars: 40).isNotEmpty)
              'tax_id': sanitizeNoteText(request.taxId, maxChars: 40),
            if (businessDocPath != null) 'business_doc_path': businessDocPath,
            if (taxDocPath != null) 'tax_doc_path': taxDocPath,
            'package_code': request.packageCode.wireValue,
            'package_price': request.packageCode.priceIdr,
            'status': 'pending',
          })
          .select(_columns)
          .single();
      return TenantApplication.fromMap(row);
    } on Object catch (error) {
      throw PartnershipFailure.fromError(error);
    }
  }

  @override
  Future<void> cancelApplication(String applicationId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || !isValidUuid(userId)) {
      throw PartnershipFailure.fromCode('unauthenticated');
    }
    if (!isValidUuid(applicationId)) {
      throw PartnershipFailure.fromCode('partnership_error');
    }
    try {
      final updated = await _client
          .from('tenant_applications')
          .update({'status': 'cancelled'})
          .eq('id', applicationId)
          .eq('applicant_user_id', userId)
          .eq('status', 'pending')
          .select('id')
          .maybeSingle();
      if (updated == null) {
        throw PartnershipFailure.fromCode('application_update_forbidden');
      }
    } on Object catch (error) {
      throw PartnershipFailure.fromError(error);
    }
  }
}

class UnconfiguredPartnershipRepository implements PartnershipRepository {
  const UnconfiguredPartnershipRepository();

  @override
  Future<List<TenantApplication>> fetchMyApplications(String userId) async => const [];

  @override
  Stream<List<TenantApplication>> watchMyApplications(String userId) =>
      Stream<List<TenantApplication>>.value(const []);

  @override
  Future<TenantApplication?> fetchApplicationById(String applicationId) async => null;

  @override
  Stream<TenantApplication?> watchApplicationById(String applicationId) =>
      const Stream<TenantApplication?>.empty();

  @override
  Future<TenantApplication> submitApplication(TenantApplicationRequest request) async {
    throw PartnershipFailure.fromCode('partnership_error');
  }

  @override
  Future<void> cancelApplication(String applicationId) async {
    throw PartnershipFailure.fromCode('partnership_error');
  }
}
