enum PasswordStrength {
  weak,
  medium,
  strong,
}

class PasswordValidator {
  const PasswordValidator._();

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _hasUpper = RegExp('[A-Z]');
  static final RegExp _hasLower = RegExp('[a-z]');
  static final RegExp _hasDigit = RegExp('[0-9]');
  static final RegExp _hasSymbol = RegExp('[^A-Za-z0-9]');

  static bool isValidEmail(String raw) => _emailRegex.hasMatch(raw.trim());

  static PasswordStrength evaluateStrength(String password) {
    if (password.length < 6) return PasswordStrength.weak;
    var score = 0;
    if (password.length >= 8) score++;
    if (_hasUpper.hasMatch(password) && _hasLower.hasMatch(password)) score++;
    if (_hasDigit.hasMatch(password)) score++;
    if (_hasSymbol.hasMatch(password)) score++;

    if (score >= 3) return PasswordStrength.strong;
    if (score >= 1) return PasswordStrength.medium;
    return PasswordStrength.weak;
  }

  static String? validateLogin({
    required String email,
    required String password,
  }) {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      return 'Email dan kata sandi wajib diisi.';
    }
    if (!isValidEmail(trimmedEmail)) {
      return 'Format email tidak valid.';
    }
    return null;
  }

  static String? validateRegister({
    required String fullName,
    required String email,
    required String password,
    required String confirmPassword,
  }) {
    final trimmedName = fullName.trim();
    final trimmedEmail = email.trim();
    if (trimmedName.isEmpty ||
        trimmedEmail.isEmpty ||
        password.isEmpty ||
        confirmPassword.isEmpty) {
      return 'Semua kolom wajib diisi.';
    }
    if (trimmedName.length < 3) {
      return 'Nama minimal 3 karakter.';
    }
    if (!isValidEmail(trimmedEmail)) {
      return 'Format email tidak valid.';
    }
    if (password.length < 6) {
      return 'Kata sandi minimal 6 karakter.';
    }
    if (password != confirmPassword) {
      return 'Kata sandi dan konfirmasi tidak cocok.';
    }
    return null;
  }

  static String? validateChangePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) {
    if (currentPassword.isEmpty || newPassword.isEmpty || confirmPassword.isEmpty) {
      return 'Semua kolom kata sandi wajib diisi.';
    }
    if (newPassword.length < 6) {
      return 'Kata sandi baru minimal 6 karakter.';
    }
    if (newPassword == currentPassword) {
      return 'Kata sandi baru harus berbeda dari kata sandi lama.';
    }
    if (newPassword != confirmPassword) {
      return 'Konfirmasi kata sandi baru tidak cocok.';
    }
    return null;
  }
}
