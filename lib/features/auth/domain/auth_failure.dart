enum AuthFailureCode {
  invalidCredentials,
  emailAlreadyInUse,
  weakPassword,
  suspended,
  googleCancelled,
  networkError,
  supabaseNotConfigured,
  unknown,
}

class AuthFailure implements Exception {
  const AuthFailure({
    required this.code,
    required this.message,
  });

  factory AuthFailure.invalidCredentials() => const AuthFailure(
        code: AuthFailureCode.invalidCredentials,
        message: 'Email atau kata sandi tidak cocok.',
      );

  factory AuthFailure.emailAlreadyInUse() => const AuthFailure(
        code: AuthFailureCode.emailAlreadyInUse,
        message: 'Email ini sudah terdaftar. Silakan masuk.',
      );

  factory AuthFailure.weakPassword() => const AuthFailure(
        code: AuthFailureCode.weakPassword,
        message: 'Kata sandi terlalu lemah. Gunakan minimal 6 karakter.',
      );

  factory AuthFailure.suspended() => const AuthFailure(
        code: AuthFailureCode.suspended,
        message: 'Akun Anda sedang dinonaktifkan. Hubungi admin untuk bantuan.',
      );

  factory AuthFailure.googleCancelled() => const AuthFailure(
        code: AuthFailureCode.googleCancelled,
        message: 'Login Google dibatalkan.',
      );

  factory AuthFailure.networkError() => const AuthFailure(
        code: AuthFailureCode.networkError,
        message: 'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
      );

  factory AuthFailure.supabaseNotConfigured() => const AuthFailure(
        code: AuthFailureCode.supabaseNotConfigured,
        message: 'Layanan server belum dikonfigurasi pada build ini.',
      );

  factory AuthFailure.unknown([String? detail]) => AuthFailure(
        code: AuthFailureCode.unknown,
        message: detail ?? 'Terjadi gangguan saat memproses akun. Coba lagi.',
      );

  final AuthFailureCode code;
  final String message;

  @override
  String toString() => message;
}
