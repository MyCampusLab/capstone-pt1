import 'dart:async';

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class SuperAdminRepository {
  Future<SuperAdminConsoleData> fetchConsole();

  Stream<SuperAdminConsoleData> watchConsole({Stream<void>? refreshTrigger});

  Future<String> createKycDocumentSignedUrl(String storagePath);

  Future<String> approveApplication({
    required String applicationId,
    String? slug,
    String? reviewNote,
  });

  Future<void> rejectApplication({
    required String applicationId,
    required String reviewNote,
  });

  Future<void> setTenantActive({
    required String tenantId,
    required bool isActive,
    String? reason,
  });

  Future<void> updateTenantSubscription({
    required String tenantId,
    required String tier,
    required String status,
    int? maxActiveBarbers,
    int? expiresDays,
  });

  Future<List<SuperAdminStaffMember>> fetchTenantStaff(String tenantId);

  Future<void> setUserSuspended({
    required String userId,
    required bool isSuspended,
  });

  Future<BroadcastResult> sendBroadcast({
    required BroadcastScope scope,
    required String title,
    required String body,
    String? tenantId,
  });

  Future<ThesisLabData> fetchThesisLab({String? tenantId});

  Future<ThesisExportBundle> fetchThesisExportRows({String? tenantId});
}

class SupabaseSuperAdminRepository implements SuperAdminRepository {
  SupabaseSuperAdminRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const Duration _realtimeDebounce = Duration(milliseconds: 200);
  static const String _kycBucket = 'kyc-documents';

  @override
  Future<SuperAdminConsoleData> fetchConsole() async {
    try {
      final result = await _client.rpc<dynamic>('get_super_admin_console');
      if (result is Map<String, dynamic>) {
        return SuperAdminConsoleData.fromMap(result);
      }
      if (result is Map) {
        return SuperAdminConsoleData.fromMap(Map<String, dynamic>.from(result));
      }
      throw const SuperAdminFailure(
        code: 'invalid_response',
        message: 'Format data konsol Super Admin tidak valid.',
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Stream<SuperAdminConsoleData> watchConsole({Stream<void>? refreshTrigger}) {
    late final StreamController<SuperAdminConsoleData> controller;
    RealtimeChannel? channel;
    // Cancelled inside detach(), invoked on onCancel and auth-blocked termination.
    // ignore: cancel_subscriptions
    StreamSubscription<void>? triggerSub;
    Timer? debounceTimer;
    SuperAdminConsoleData? lastSnapshot;
    var channelSubscribed = false;
    var displayConnected = false;
    var hasSubscribedOnce = false;
    var hasEmitted = false;
    var cancelled = false;
    var seq = 0;

    void detach() {
      debounceTimer?.cancel();
      final sub = triggerSub;
      triggerSub = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
      final active = channel;
      channel = null;
      if (active != null) {
        try {
          unawaited(_client.removeChannel(active).catchError((_) => ''));
        } on Object {
          // Best-effort cleanup on disconnect.
        }
      }
    }

    late void Function() scheduleEmit;

    void setDisplayConnected({required bool connected}) {
      if (cancelled || controller.isClosed || displayConnected == connected) return;
      displayConnected = connected;
      final current = lastSnapshot;
      if (current != null) {
        final updated = current.copyWith(isRealtimeConnected: connected);
        lastSnapshot = updated;
        controller.add(updated);
      }
    }

    void setChannelSubscribed({required bool subscribed}) {
      if (cancelled || controller.isClosed) return;
      final reconnected = hasSubscribedOnce && !channelSubscribed && subscribed;
      if (subscribed) hasSubscribedOnce = true;
      channelSubscribed = subscribed;
      setDisplayConnected(connected: subscribed);
      if (reconnected && hasEmitted) scheduleEmit();
    }

    Future<void> emitLatest() async {
      if (cancelled || controller.isClosed) return;
      final currentSeq = ++seq;
      try {
        final data = await fetchConsole();
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        displayConnected = channelSubscribed;
        final decorated = data.copyWith(isRealtimeConnected: channelSubscribed);
        lastSnapshot = decorated;
        hasEmitted = true;
        controller.add(decorated);
      } on Object catch (error) {
        if (cancelled || controller.isClosed || currentSeq != seq) return;
        final failure = SuperAdminFailure.fromError(error);
        if (failure.isAuthBlocked) {
          cancelled = true;
          detach();
          hasEmitted = true;
          controller.addError(failure);
          unawaited(controller.close());
          return;
        }
        if (!hasEmitted) {
          hasEmitted = true;
          controller.addError(failure);
        } else {
          setDisplayConnected(connected: false);
        }
      }
    }

    scheduleEmit = () {
      if (cancelled) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(_realtimeDebounce, () => unawaited(emitLatest()));
    };

    controller = StreamController<SuperAdminConsoleData>(
      onListen: () {
        if (refreshTrigger != null) {
          triggerSub = refreshTrigger.listen((_) => scheduleEmit());
        }
        unawaited(emitLatest());
        try {
          final created = _client.channel(
            'super-admin-console-${DateTime.now().microsecondsSinceEpoch}',
          );
          channel = created;
          created
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenant_applications',
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'tenants',
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'queue_reservations',
                callback: (_) => scheduleEmit(),
              )
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'barbers',
                callback: (_) => scheduleEmit(),
              )
              .subscribe((status, _) {
                setChannelSubscribed(subscribed: status == RealtimeSubscribeStatus.subscribed);
              });
        } on Object {
          setChannelSubscribed(subscribed: false);
        }
      },
      onCancel: () {
        cancelled = true;
        detach();
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<String> createKycDocumentSignedUrl(String storagePath) async {
    final cleanPath = storagePath.trim();
    if (!isSafeKycDocPath(cleanPath)) {
      throw const SuperAdminFailure(
        code: 'invalid_doc_path',
        message: 'Path dokumen KYC tidak valid.',
      );
    }
    try {
      return await _client.storage.from(_kycBucket).createSignedUrl(cleanPath, 300);
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<String> approveApplication({
    required String applicationId,
    String? slug,
    String? reviewNote,
  }) async {
    final cleanId = applicationId.trim();
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID pengajuan tidak valid.',
      );
    }
    final cleanSlug = slug?.trim().toLowerCase() ?? '';
    if (cleanSlug.isNotEmpty && !isValidTenantSlug(cleanSlug)) {
      throw const SuperAdminFailure(
        code: 'invalid_tenant_slug',
        message: 'Slug hanya boleh huruf kecil, angka, dan tanda hubung (3–64 karakter).',
      );
    }
    final cleanNote = sanitizeNoteText(reviewNote, maxChars: 500);
    try {
      final result = await _client.rpc<dynamic>(
        'approve_tenant_application',
        params: {
          'p_application_id': cleanId,
          if (cleanSlug.isNotEmpty) 'p_slug': cleanSlug,
          if (cleanNote.isNotEmpty) 'p_review_note': cleanNote,
        },
      );
      if (result is Map && result['tenant_slug'] is String) {
        return result['tenant_slug'] as String;
      }
      return cleanSlug;
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<void> rejectApplication({
    required String applicationId,
    required String reviewNote,
  }) async {
    final cleanId = applicationId.trim();
    final cleanNote = sanitizeNoteText(reviewNote, maxChars: 500);
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID pengajuan tidak valid.',
      );
    }
    if (cleanNote.runes.length < 5) {
      throw const SuperAdminFailure(
        code: 'rejection_note_required',
        message: 'Alasan penolakan wajib diisi minimal 5 karakter.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'reject_tenant_application',
        params: {
          'p_application_id': cleanId,
          'p_review_note': cleanNote,
        },
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<void> setTenantActive({
    required String tenantId,
    required bool isActive,
    String? reason,
  }) async {
    final cleanId = tenantId.trim();
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID toko mitra tidak valid.',
      );
    }
    final cleanReason = sanitizeNoteText(reason, maxChars: 300);
    try {
      await _client.rpc<dynamic>(
        'set_super_admin_tenant_active',
        params: {
          'p_tenant_id': cleanId,
          'p_is_active': isActive,
          if (cleanReason.isNotEmpty) 'p_reason': cleanReason,
        },
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<void> updateTenantSubscription({
    required String tenantId,
    required String tier,
    required String status,
    int? maxActiveBarbers,
    int? expiresDays,
  }) async {
    final cleanId = tenantId.trim();
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID toko mitra tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_super_admin_tenant_subscription',
        params: {
          'p_tenant_id': cleanId,
          'p_subscription_tier': tier,
          'p_subscription_status': status,
          if (maxActiveBarbers != null) 'p_max_active_barbers': maxActiveBarbers,
          if (expiresDays != null) 'p_expires_days': expiresDays,
        },
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<List<SuperAdminStaffMember>> fetchTenantStaff(String tenantId) async {
    final cleanId = tenantId.trim();
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID toko mitra tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_super_admin_tenant_staff',
        params: {'p_tenant_id': cleanId},
      );
      if (result is Map && result['staff'] is List) {
        final rawStaff = result['staff'] as List;
        return rawStaff
            .whereType<Map<dynamic, dynamic>>()
            .map((e) => SuperAdminStaffMember.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false);
      }
      return const [];
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<void> setUserSuspended({
    required String userId,
    required bool isSuspended,
  }) async {
    final cleanId = userId.trim();
    if (!isValidUuid(cleanId)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'ID staf tidak valid.',
      );
    }
    try {
      await _client.rpc<dynamic>(
        'set_super_admin_user_suspended',
        params: {
          'p_user_id': cleanId,
          'p_is_suspended': isSuspended,
        },
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<BroadcastResult> sendBroadcast({
    required BroadcastScope scope,
    required String title,
    required String body,
    String? tenantId,
  }) async {
    final cleanTitle = sanitizeNoteText(title, maxChars: 100);
    final cleanBody = sanitizeNoteText(body, maxChars: 400);
    if (cleanTitle.runes.length < 3 || cleanBody.runes.length < 5) {
      throw const SuperAdminFailure(
        code: 'invalid_broadcast_content',
        message: 'Judul minimal 3 karakter dan isi pesan minimal 5 karakter.',
      );
    }
    final cleanTenant = tenantId?.trim() ?? '';
    if (scope == BroadcastScope.tenantStaff && !isValidUuid(cleanTenant)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'Pilih toko tujuan terlebih dahulu.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'send_super_admin_broadcast',
        params: {
          'p_target_scope': scope.dbValue,
          'p_title': cleanTitle,
          'p_body': cleanBody,
          if (scope == BroadcastScope.tenantStaff) 'p_tenant_id': cleanTenant,
        },
      );
      if (result is Map<String, dynamic>) return BroadcastResult.fromMap(result);
      if (result is Map) return BroadcastResult.fromMap(Map<String, dynamic>.from(result));
      throw const SuperAdminFailure(
        code: 'invalid_response',
        message: 'Format respons broadcast tidak valid.',
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<ThesisLabData> fetchThesisLab({String? tenantId}) async {
    final cleanTenant = tenantId?.trim() ?? '';
    if (cleanTenant.isNotEmpty && !isValidUuid(cleanTenant)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'Filter toko tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_super_admin_thesis_lab',
        params: {
          'p_tenant_id': cleanTenant.isEmpty ? null : cleanTenant,
        },
      );
      if (result is Map<String, dynamic>) return ThesisLabData.fromMap(result);
      if (result is Map) return ThesisLabData.fromMap(Map<String, dynamic>.from(result));
      throw const SuperAdminFailure(
        code: 'invalid_response',
        message: 'Format data Lab Skripsi tidak valid.',
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }

  @override
  Future<ThesisExportBundle> fetchThesisExportRows({String? tenantId}) async {
    final cleanTenant = tenantId?.trim() ?? '';
    if (cleanTenant.isNotEmpty && !isValidUuid(cleanTenant)) {
      throw const SuperAdminFailure(
        code: 'invalid_input',
        message: 'Filter toko tidak valid.',
      );
    }
    try {
      final result = await _client.rpc<dynamic>(
        'get_super_admin_thesis_export_rows',
        params: {
          'p_tenant_id': cleanTenant.isEmpty ? null : cleanTenant,
        },
      );
      if (result is Map<String, dynamic>) return ThesisExportBundle.fromMap(result);
      if (result is Map) return ThesisExportBundle.fromMap(Map<String, dynamic>.from(result));
      throw const SuperAdminFailure(
        code: 'invalid_response',
        message: 'Format ekspor CSV Lab Skripsi tidak valid.',
      );
    } on Object catch (error) {
      throw SuperAdminFailure.fromError(error);
    }
  }
}

class UnconfiguredSuperAdminRepository implements SuperAdminRepository {
  const UnconfiguredSuperAdminRepository();

  static const _failure = SuperAdminFailure(
    code: 'unconfigured',
    message: 'Koneksi layanan belum dikonfigurasi.',
  );

  @override
  Future<SuperAdminConsoleData> fetchConsole() async => throw _failure;

  @override
  Stream<SuperAdminConsoleData> watchConsole({Stream<void>? refreshTrigger}) =>
      Stream<SuperAdminConsoleData>.error(_failure);

  @override
  Future<String> createKycDocumentSignedUrl(String storagePath) async => throw _failure;

  @override
  Future<String> approveApplication({
    required String applicationId,
    String? slug,
    String? reviewNote,
  }) async =>
      throw _failure;

  @override
  Future<void> rejectApplication({
    required String applicationId,
    required String reviewNote,
  }) async =>
      throw _failure;

  @override
  Future<void> setTenantActive({
    required String tenantId,
    required bool isActive,
    String? reason,
  }) async =>
      throw _failure;

  @override
  Future<void> updateTenantSubscription({
    required String tenantId,
    required String tier,
    required String status,
    int? maxActiveBarbers,
    int? expiresDays,
  }) async =>
      throw _failure;

  @override
  Future<List<SuperAdminStaffMember>> fetchTenantStaff(String tenantId) async => throw _failure;

  @override
  Future<void> setUserSuspended({
    required String userId,
    required bool isSuspended,
  }) async =>
      throw _failure;

  @override
  Future<BroadcastResult> sendBroadcast({
    required BroadcastScope scope,
    required String title,
    required String body,
    String? tenantId,
  }) async =>
      throw _failure;

  @override
  Future<ThesisLabData> fetchThesisLab({String? tenantId}) async => throw _failure;

  @override
  Future<ThesisExportBundle> fetchThesisExportRows({String? tenantId}) async => throw _failure;
}
