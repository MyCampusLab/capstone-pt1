import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/profile/domain/profile_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class ProfileRepository {
  Future<CustomerProfileData?> fetchProfile(String userId);

  Future<CustomerProfileData> updateProfile({
    required String userId,
    required String fullName,
    String? phone,
    PickedProofImage? avatar,
  });

  Future<void> updatePreferredLocale({
    required String userId,
    required String locale,
  });

  Future<void> submitAppRating({
    required String userId,
    required int stars,
    String? feedback,
  });
}

class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;
  static const String _publicBucket = 'public-media';
  static const String _localePrefKey = 'preferred_locale';
  static const String _localePendingSyncKey = 'preferred_locale_pending_sync';
  static const int _maxAvatarBytes = 1800 * 1024;
  static const String _columns = 'id, email, full_name, phone, avatar_url, preferred_locale';

  @override
  Future<CustomerProfileData?> fetchProfile(String userId) async {
    if (!isValidUuid(userId)) return null;
    try {
      final row = await _client
          .from('profiles')
          .select(_columns)
          .eq('id', userId)
          .maybeSingle();
      if (row == null) return null;
      return CustomerProfileData.fromMap(row);
    } on Object catch (error) {
      throw ProfileFailure.fromError(error);
    }
  }

  @override
  Future<CustomerProfileData> updateProfile({
    required String userId,
    required String fullName,
    String? phone,
    PickedProofImage? avatar,
  }) async {
    if (!isValidUuid(userId)) throw ProfileFailure.fromCode('unauthenticated');
    final cleanName = sanitizeNoteText(fullName, maxChars: 120);
    if (cleanName.runes.length < 2) throw ProfileFailure.fromCode('invalid_name');
    final cleanPhone = sanitizeNoteText(phone, maxChars: 32);

    String? uploadedAvatarPath;
    try {
      String? newAvatarUrl;
      if (avatar != null) {
        if (avatar.bytes.isEmpty || avatar.bytes.length > _maxAvatarBytes) {
          throw ProfileFailure.fromCode('file_too_large');
        }
        final detected = DeviceProofImagePickerService.detectImageFormat(avatar.bytes);
        if (detected == null) {
          throw ProfileFailure.fromCode('invalid_image_format');
        }
        final path =
            'avatars/$userId/avatar_${DateTime.now().millisecondsSinceEpoch}.${detected.ext}';
        await _client.storage.from(_publicBucket).uploadBinary(
              path,
              avatar.bytes,
              fileOptions: FileOptions(contentType: detected.mime),
            );
        uploadedAvatarPath = path;
        newAvatarUrl = _client.storage.from(_publicBucket).getPublicUrl(path);
      }

      // Strictly allowlist mutable profile fields (never email, role, tenant_id, is_suspended).
      final payload = <String, dynamic>{
        'full_name': cleanName,
        'phone': cleanPhone.isEmpty ? null : cleanPhone,
        if (newAvatarUrl != null) 'avatar_url': newAvatarUrl,
      };

      final row = await _client
          .from('profiles')
          .update(payload)
          .eq('id', userId)
          .select(_columns)
          .single();
      return CustomerProfileData.fromMap(row);
    } on Object catch (error) {
      if (uploadedAvatarPath != null) {
        try {
          await _client.storage.from(_publicBucket).remove([uploadedAvatarPath]);
        } on Object {
          // Best-effort cleanup of orphaned avatar.
        }
      }
      throw ProfileFailure.fromError(error);
    }
  }

  @override
  Future<void> updatePreferredLocale({
    required String userId,
    required String locale,
  }) async {
    final normalized = locale == 'en' ? 'en' : 'id';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localePrefKey, normalized);
      await prefs.setBool(_localePendingSyncKey, true);
    } on Object {
      // Best-effort local cache.
    }
    if (!isValidUuid(userId)) return;
    try {
      await _client
          .from('profiles')
          .update({'preferred_locale': normalized})
          .eq('id', userId);
      try {
        await prefs?.setBool(_localePendingSyncKey, false);
      } on Object {
        // Best-effort cache flag update.
      }
    } on Object {
      // Local locale and pending-sync flag stay applied until server sync succeeds.
    }
  }

  @override
  Future<void> submitAppRating({
    required String userId,
    required int stars,
    String? feedback,
  }) async {
    if (!isValidUuid(userId)) throw ProfileFailure.fromCode('unauthenticated');
    if (stars < 1 || stars > 5) throw ProfileFailure.fromCode('invalid_rating');
    final cleanFeedback = sanitizeNoteText(feedback, maxChars: 500);

    try {
      await _client.from('app_ratings').insert({
        'user_id': userId,
        'stars': stars,
        if (cleanFeedback.isNotEmpty) 'feedback': cleanFeedback,
      });
    } on Object catch (error) {
      throw ProfileFailure.fromError(error);
    }
  }
}

class UnconfiguredProfileRepository implements ProfileRepository {
  const UnconfiguredProfileRepository();

  @override
  Future<CustomerProfileData?> fetchProfile(String userId) async => null;

  @override
  Future<CustomerProfileData> updateProfile({
    required String userId,
    required String fullName,
    String? phone,
    PickedProofImage? avatar,
  }) async =>
      CustomerProfileData(id: userId, fullName: fullName, phone: phone);

  @override
  Future<void> updatePreferredLocale({
    required String userId,
    required String locale,
  }) async {}

  @override
  Future<void> submitAppRating({
    required String userId,
    required int stars,
    String? feedback,
  }) async {}
}
