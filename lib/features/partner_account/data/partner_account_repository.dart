import 'dart:math' as math;

import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef UploadedAccountAvatar = ({String storagePath, String publicUrl});

abstract interface class PartnerAccountRepository {
  Future<PartnerAccountProfile> fetchMyProfile();

  Future<PartnerAccountProfile> updateMyProfile({
    required String fullName,
    String? phone,
    String? avatarUrl,
  });

  Future<UploadedAccountAvatar> uploadAccountAvatar({
    required String userId,
    required PickedProofImage image,
  });

  Future<void> deleteAccountAvatar(String storagePath);
}

class SupabasePartnerAccountRepository implements PartnerAccountRepository {
  SupabasePartnerAccountRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const String _publicBucket = 'public-media';
  static const int _maxUploadBytes = 1800 * 1024;
  static final math.Random _rng = math.Random.secure();
  static final RegExp _avatarPathRegex = RegExp(
    r'^avatars/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[A-Za-z0-9][A-Za-z0-9._-]*\.(jpg|jpeg|png|webp)$',
    caseSensitive: false,
  );

  @override
  Future<PartnerAccountProfile> fetchMyProfile() async {
    try {
      final result = await _client.rpc<dynamic>('get_my_account_profile');
      if (result is Map<String, dynamic>) return PartnerAccountProfile.fromMap(result);
      if (result is Map) return PartnerAccountProfile.fromMap(Map<String, dynamic>.from(result));
      throw const PartnerAccountFailure(
        code: 'invalid_response',
        message: 'Format data akun tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerAccountFailure.fromError(error);
    }
  }

  @override
  Future<PartnerAccountProfile> updateMyProfile({
    required String fullName,
    String? phone,
    String? avatarUrl,
  }) async {
    try {
      final cleanName = sanitizeNoteText(fullName, maxChars: 120);
      final cleanPhone = sanitizeNoteText(phone, maxChars: 32);
      final result = await _client.rpc<dynamic>(
        'update_my_account_profile',
        params: {
          'p_full_name': cleanName,
          'p_phone': cleanPhone.isEmpty ? null : cleanPhone,
          'p_avatar_url': avatarUrl?.trim().isEmpty ?? true ? null : avatarUrl!.trim(),
        },
      );
      if (result is Map<String, dynamic>) return PartnerAccountProfile.fromMap(result);
      if (result is Map) return PartnerAccountProfile.fromMap(Map<String, dynamic>.from(result));
      throw const PartnerAccountFailure(
        code: 'invalid_response',
        message: 'Format respons pembaruan akun tidak valid.',
      );
    } on Object catch (error) {
      throw PartnerAccountFailure.fromError(error);
    }
  }

  @override
  Future<UploadedAccountAvatar> uploadAccountAvatar({
    required String userId,
    required PickedProofImage image,
  }) async {
    final cleanUid = userId.trim().toLowerCase();
    if (!isValidUuid(cleanUid)) {
      throw const PartnerAccountFailure(
        code: 'unauthenticated',
        message: 'Sesi pengguna tidak valid. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (image.bytes.isEmpty) {
      throw const PartnerAccountFailure(
        code: 'unsupported_format',
        message: 'File foto kosong atau tidak valid.',
      );
    }
    if (image.bytes.length > _maxUploadBytes) {
      throw const PartnerAccountFailure(
        code: 'file_too_large',
        message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
      );
    }
    final detected = DeviceProofImagePickerService.detectImageFormat(image.bytes);
    if (detected == null) {
      throw const PartnerAccountFailure(
        code: 'unsupported_format',
        message: 'Format file tidak didukung. Gunakan foto JPG, PNG, atau WebP.',
      );
    }
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final suffix = _rng.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
    final storagePath = 'avatars/$cleanUid/avatar_${ts}_$suffix.${detected.ext}';

    try {
      await _client.storage.from(_publicBucket).uploadBinary(
            storagePath,
            image.bytes,
            fileOptions: FileOptions(contentType: detected.mime),
          );
      return (
        storagePath: storagePath,
        publicUrl: _client.storage.from(_publicBucket).getPublicUrl(storagePath),
      );
    } on Object catch (error) {
      throw PartnerAccountFailure.fromError(error);
    }
  }

  @override
  Future<void> deleteAccountAvatar(String storagePath) async {
    final clean = storagePath.trim();
    if (clean.isEmpty ||
        clean.length > 255 ||
        clean.contains('..') ||
        !_avatarPathRegex.hasMatch(clean)) {
      return;
    }
    try {
      await _client.storage.from(_publicBucket).remove([clean]);
    } on Object {
      // Best-effort cleanup; never fails primary flow.
    }
  }
}

class UnconfiguredPartnerAccountRepository implements PartnerAccountRepository {
  const UnconfiguredPartnerAccountRepository();

  PartnerAccountFailure _err() => const PartnerAccountFailure(
        code: 'unconfigured',
        message: 'Koneksi server belum tersedia.',
      );

  @override
  Future<PartnerAccountProfile> fetchMyProfile() async => throw _err();

  @override
  Future<PartnerAccountProfile> updateMyProfile({
    required String fullName,
    String? phone,
    String? avatarUrl,
  }) async =>
      throw _err();

  @override
  Future<UploadedAccountAvatar> uploadAccountAvatar({
    required String userId,
    required PickedProofImage image,
  }) async =>
      throw _err();

  @override
  Future<void> deleteAccountAvatar(String storagePath) async {}
}
