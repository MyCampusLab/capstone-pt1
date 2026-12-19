import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Resolves the central platform support WhatsApp URI from config (`SUPPORT_WHATSAPP`).
/// Returns null when unconfigured or invalid (zero hardcoded fallback phone numbers).
Uri? resolveSupportWhatsAppUri(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = Uri.tryParse(trimmed);
  if (parsed != null && parsed.hasScheme) {
    if (!isAllowedWhatsAppUri(parsed)) return null;
    if (parsed.host.toLowerCase() == 'wa.me') {
      final pathDigits = parsed.path.replaceAll(RegExp('[^0-9]'), '');
      if (pathDigits.length < 8 || pathDigits.length > 15) return null;
    }
    return parsed;
  }
  final digits = trimmed.replaceAll(RegExp('[^0-9]'), '');
  if (digits.length < 8 || digits.length > 15) return null;
  final normalized = digits.startsWith('0')
      ? '62${digits.substring(1)}'
      : (digits.startsWith('62') ? digits : '62$digits');
  if (normalized.length > 15) return null;
  final candidate = Uri.tryParse('https://wa.me/$normalized');
  return isAllowedWhatsAppUri(candidate) ? candidate : null;
}

@immutable
class CustomerProfileData {
  const CustomerProfileData({
    required this.id,
    required this.fullName,
    this.email,
    this.phone,
    this.avatarUrl,
    this.preferredLocale = 'id',
  });

  factory CustomerProfileData.fromMap(Map<String, dynamic> map) {
    final locale = map['preferred_locale']?.toString().trim().toLowerCase();
    return CustomerProfileData(
      id: map['id']?.toString() ?? '',
      email: _clean(map['email']),
      fullName: _clean(map['full_name']) ?? 'Pelanggan',
      phone: _clean(map['phone']),
      avatarUrl: _clean(map['avatar_url']),
      preferredLocale: (locale == 'en' || locale == 'id') ? locale! : 'id',
    );
  }

  final String id;
  final String? email;
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final String preferredLocale;

  static String? _clean(Object? value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

class ProfileFailure implements Exception {
  const ProfileFailure({required this.code, required this.message});

  factory ProfileFailure.fromCode(String rawCode) {
    return switch (rawCode.trim().toLowerCase()) {
      'unauthenticated' => const ProfileFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        ),
      'account_suspended' => const ProfileFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan sementara.',
        ),
      'invalid_name' => const ProfileFailure(
          code: 'invalid_name',
          message: 'Nama lengkap wajib diisi (minimal 2 karakter).',
        ),
      'invalid_rating' => const ProfileFailure(
          code: 'invalid_rating',
          message: 'Pilih penilaian 1 sampai 5 bintang terlebih dahulu.',
        ),
      'file_too_large' => const ProfileFailure(
          code: 'file_too_large',
          message: 'Ukuran foto maksimal 1,8 MB.',
        ),
      'network_error' => const ProfileFailure(
          code: 'network_error',
          message: 'Koneksi internet bermasalah. Periksa jaringan lalu coba lagi.',
        ),
      _ => const ProfileFailure(
          code: 'profile_error',
          message: 'Gagal menyimpan perubahan. Silakan coba lagi.',
        ),
    };
  }

  factory ProfileFailure.fromError(Object error) {
    if (error is ProfileFailure) return error;
    if (error is PostgrestException) {
      final msg = '${error.message} ${error.code ?? ''}'.toLowerCase();
      if (msg.contains('account_suspended')) return ProfileFailure.fromCode('account_suspended');
      if (error.code == '42501') return ProfileFailure.fromCode('unauthenticated');
      return ProfileFailure.fromCode('profile_error');
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('size') || msg.contains('413')) {
        return ProfileFailure.fromCode('file_too_large');
      }
      return ProfileFailure.fromCode('profile_error');
    }
    if (error is AuthException) return ProfileFailure.fromCode('unauthenticated');
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('failed host lookup')) {
      return ProfileFailure.fromCode('network_error');
    }
    return ProfileFailure.fromCode('profile_error');
  }

  final String code;
  final String message;

  @override
  String toString() => 'ProfileFailure($code): $message';
}
