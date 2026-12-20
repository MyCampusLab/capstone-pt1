import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _parseString(Object? raw, {String fallback = ''}) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

String? _parseNullableString(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is DateTime) return raw.toUtc();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
  return null;
}

final RegExp _malformedPercentRegex = RegExp('%(?![0-9A-Fa-f]{2})');
final RegExp _avatarObjectNameRegex = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9._-]*\.(jpg|jpeg|png|webp)$',
  caseSensitive: false,
);

/// Extracts a safe self-scoped avatar path strictly inside `avatars/<userId>/`.
String? extractAccountAvatarStoragePath(String? publicUrl, String userId) {
  final rawUrl = publicUrl?.trim() ?? '';
  final cleanUid = userId.trim().toLowerCase();
  if (rawUrl.isEmpty || !isValidUuid(cleanUid) || _malformedPercentRegex.hasMatch(rawUrl)) {
    return null;
  }
  final uri = Uri.tryParse(rawUrl);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      !uri.host.toLowerCase().endsWith('.supabase.co')) {
    return null;
  }
  const marker = '/storage/v1/object/public/public-media/';
  if (!uri.path.startsWith(marker)) return null;
  String extracted;
  try {
    extracted = Uri.decodeComponent(uri.path.substring(marker.length)).trim();
  } on Object {
    return null;
  }
  final expectedPrefix = 'avatars/$cleanUid/';
  if (extracted.isEmpty ||
      extracted.contains('..') ||
      extracted.contains(r'\') ||
      !extracted.startsWith(expectedPrefix) ||
      !_avatarObjectNameRegex.hasMatch(extracted.substring(expectedPrefix.length))) {
    return null;
  }
  return extracted;
}

String partnerRoleLabel(UserRole role) => role.displayLabel;

@immutable
class PartnerAccountProfile {
  const PartnerAccountProfile({
    required this.id,
    required this.fullName,
    required this.role,
    this.email,
    this.phone,
    this.avatarUrl,
    this.tenantId,
    this.tenantName,
    this.tenantSlug,
    this.tenantIsActive,
    this.updatedAt,
  });

  factory PartnerAccountProfile.fromMap(Map<String, dynamic> map) => PartnerAccountProfile(
        id: _parseString(map['id']),
        email: _parseNullableString(map['email']),
        fullName: _parseString(map['full_name'], fallback: 'Mitra'),
        phone: _parseNullableString(map['phone']),
        avatarUrl: _parseNullableString(map['avatar_url']),
        role: UserRole.fromClaim(map['role'] as String?),
        tenantId: _parseNullableString(map['tenant_id']),
        tenantName: _parseNullableString(map['tenant_name']),
        tenantSlug: _parseNullableString(map['tenant_slug']),
        tenantIsActive: map['tenant_is_active'] is bool ? map['tenant_is_active'] as bool : null,
        updatedAt: _parseDateTime(map['updated_at']),
      );

  final String id;
  final String? email;
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final UserRole role;
  final String? tenantId;
  final String? tenantName;
  final String? tenantSlug;
  final bool? tenantIsActive;
  final DateTime? updatedAt;
}

@immutable
class PartnerAccountFailure implements Exception {
  const PartnerAccountFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerAccountFailure.fromError(Object error) {
    if (error is PartnerAccountFailure) return error;
    if (error is AuthException) {
      return const PartnerAccountFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      final status = error.statusCode ?? '';
      if (status == '413' || msg.contains('size') || msg.contains('large') || msg.contains('413')) {
        return const PartnerAccountFailure(
          code: 'file_too_large',
          message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
        );
      }
      if (status == '401' || msg.contains('unauthorized') || msg.contains('jwt expired')) {
        return const PartnerAccountFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (status == '403' ||
          msg.contains('forbidden') ||
          msg.contains('row-level security') ||
          msg.contains('403')) {
        return const PartnerAccountFailure(
          code: 'storage_forbidden',
          message: 'Akses unggah foto ditolak. Pastikan akun masih aktif dan coba lagi.',
        );
      }
      return const PartnerAccountFailure(
        code: 'upload_failed',
        message: 'Gagal mengunggah foto profil. Periksa koneksi internet lalu coba lagi.',
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerAccountFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerAccountFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_account_access')) {
        return const PartnerAccountFailure(
          code: 'forbidden_account_access',
          message: 'Halaman ini khusus akun mitra yang aktif.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('invalid_full_name')) {
        return const PartnerAccountFailure(
          code: 'invalid_full_name',
          message: 'Nama lengkap wajib 2 sampai 120 karakter.',
        );
      }
      if (raw.contains('invalid_phone')) {
        return const PartnerAccountFailure(
          code: 'invalid_phone',
          message: 'Nomor telepon maksimal 32 karakter.',
        );
      }
      if (raw.contains('invalid_media_url')) {
        return const PartnerAccountFailure(
          code: 'invalid_media_url',
          message: 'URL foto profil harus menggunakan HTTPS yang valid.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerAccountFailure(
          code: 'forbidden_account_access',
          message: 'Anda tidak memiliki izin mengubah profil ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerAccountFailure(
      code: 'account_operation_failed',
      message: 'Gagal memproses data akun. Periksa koneksi internet lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  /// True only when Postgres/Storage definitively rejected the write.
  bool get isDeterministicRejection => const {
        'account_suspended',
        'unauthenticated',
        'forbidden_account_access',
        'invalid_full_name',
        'invalid_phone',
        'invalid_media_url',
        'file_too_large',
        'unsupported_format',
        'storage_forbidden',
      }.contains(code);

  @override
  String toString() => 'PartnerAccountFailure($code): $message';
}
