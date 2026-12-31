import 'package:geges_smartbarber/features/auth/domain/auth_failure.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

abstract interface class AuthRepository {
  Stream<AuthUser?> authStateChanges();
  Future<AuthUser?> currentUser();
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  });
  Future<AuthUser> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  });
  Future<AuthUser> signInWithGoogle();
  Future<void> sendPasswordResetEmail({required String email});
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<void> deleteAccount({required String confirmation});
  Future<void> signOut();
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required SupabaseClient client,
    GoogleSignIn? googleSignIn,
  })  : _client = client,
        _googleSignIn = googleSignIn ??
            GoogleSignIn(
              scopes: const ['email', 'profile'],
              serverClientId: defaultGoogleWebClientId,
            );

  static const String defaultGoogleWebClientId =
      '51527807075-2jpi3mhgcg8nrcu9snhh1fjhbn747u4r.apps.googleusercontent.com';

  final SupabaseClient _client;
  final GoogleSignIn _googleSignIn;

  static const String _profileColumns =
      'full_name, phone, avatar_url, role, tenant_id, is_suspended, preferred_locale';

  Future<AuthUser> _loadProfile(User user) async {
    Map<String, dynamic>? profileRow;
    try {
      profileRow = await _client
          .from('profiles')
          .select(_profileColumns)
          .eq('id', user.id)
          .maybeSingle();
    } on Object {
      // Fallback strictly to app_metadata claims if profile read is temporarily unavailable.
      profileRow = null;
    }
    return AuthUser.fromSupabase(user: user, profileRow: profileRow);
  }

  AuthFailure _mapAuthException(AuthException error) {
    final msg = error.message.toLowerCase();
    if (msg.contains('unsupported provider') || msg.contains('provider is not enabled')) {
      return AuthFailure.unknown(
        'Login Google belum diaktifkan di server Supabase. Gunakan masuk lewat email di bawah.',
      );
    }
    if (msg.contains('invalid login credentials') || msg.contains('invalid email or password')) {
      return AuthFailure.invalidCredentials();
    }
    if (msg.contains('banned') || msg.contains('not allowed') || msg.contains('suspended')) {
      return AuthFailure.suspended();
    }
    if (msg.contains('already registered') || msg.contains('already exists')) {
      return AuthFailure.emailAlreadyInUse();
    }
    if (msg.contains('same password') || msg.contains('different from the old')) {
      return AuthFailure.unknown('Kata sandi baru harus berbeda dari kata sandi lama.');
    }
    if (msg.contains('weak_password') || msg.contains('weak password') || msg.contains('at least')) {
      return AuthFailure.unknown('Kata sandi belum memenuhi syarat keamanan server.');
    }
    if (msg.contains('network') || msg.contains('socket') || msg.contains('timeout')) {
      return AuthFailure.networkError();
    }
    return AuthFailure.unknown();
  }

  @override
  Stream<AuthUser?> authStateChanges() async* {
    final initial = _client.auth.currentUser;
    yield initial == null ? null : await _loadProfile(initial);
    await for (final state in _client.auth.onAuthStateChange) {
      final user = state.session?.user;
      yield user == null ? null : await _loadProfile(user);
    }
  }

  @override
  Future<AuthUser?> currentUser() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    return _loadProfile(user);
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) throw AuthFailure.invalidCredentials();
      final authUser = await _loadProfile(user);
      if (authUser.isSuspended) {
        await _client.auth.signOut();
        throw AuthFailure.suspended();
      }
      return authUser;
    } on AuthFailure {
      rethrow;
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.networkError();
    }
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      // Never send role or tenant_id from client; DB trigger assigns lowest-privilege customer.
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'full_name': fullName.trim()},
      );
      final user = response.user;
      if (user == null) throw AuthFailure.unknown('Pendaftaran belum selesai. Coba lagi.');
      return await _loadProfile(user);
    } on AuthFailure {
      rethrow;
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.networkError();
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    try {
      final account = await _googleSignIn.signIn();
      if (account == null) throw AuthFailure.googleCancelled();
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw AuthFailure.unknown('Token Google tidak tersedia. Coba masuk dengan email.');
      }
      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: auth.accessToken,
      );
      final user = response.user;
      if (user == null) throw AuthFailure.unknown('Gagal masuk dengan akun Google.');
      final authUser = await _loadProfile(user);
      if (authUser.isSuspended) {
        await signOut();
        throw AuthFailure.suspended();
      }
      return authUser;
    } on AuthFailure {
      rethrow;
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.unknown('Login Google belum tersedia di perangkat ini.');
    }
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim());
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.networkError();
    }
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final currentEmail = _client.auth.currentUser?.email;
    if (currentEmail == null || currentEmail.isEmpty) {
      throw AuthFailure.unknown('Sesi login tidak ditemukan.');
    }
    try {
      // Re-authenticate with current password before allowing password update.
      await _client.auth.signInWithPassword(
        email: currentEmail,
        password: currentPassword,
      );
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.networkError();
    }
  }

  @override
  Future<void> deleteAccount({required String confirmation}) async {
    try {
      final response = await _client.functions.invoke(
        'delete-account',
        body: {'confirmation': confirmation.trim()},
      );
      if (response.status >= 400) {
        final data = response.data;
        final code = data is Map ? data['error']?.toString() ?? '' : '';
        throw _mapDeleteAccountError(code);
      }
      await signOut();
    } on AuthFailure {
      rethrow;
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? details['error']?.toString() ?? '' : '';
      throw _mapDeleteAccountError(code);
    } on AuthException catch (e) {
      throw _mapAuthException(e);
    } on Object {
      throw AuthFailure.networkError();
    }
  }

  AuthFailure _mapDeleteAccountError(String rawCode) {
    return switch (rawCode.trim().toLowerCase()) {
      'active_booking_blocks_delete' => AuthFailure.unknown(
          'Selesaikan atau batalkan booking aktif terlebih dahulu sebelum menghapus akun.',
        ),
      'sole_owner_cannot_delete' => AuthFailure.unknown(
          'Pemilik tunggal toko aktif tidak bisa menghapus akun sendiri. Hubungi Super Admin untuk serah terima atau penonaktifan toko.',
        ),
      'super_admin_cannot_self_delete' => AuthFailure.unknown(
          'Akun Super Admin tidak dapat dihapus mandiri dari aplikasi.',
        ),
      'invalid_confirmation' => AuthFailure.unknown(
          'Ketik kata HAPUS dengan benar untuk mengonfirmasi penghapusan akun.',
        ),
      'account_suspended' => AuthFailure.suspended(),
      _ => AuthFailure.unknown('Gagal menghapus akun. Silakan coba lagi.'),
    };
  }

  @override
  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } on Object {
      // Ignore Google sign-out failure if user signed in via email.
    }
    try {
      await _client.auth.signOut();
    } on Object {
      // Ignore transient network errors during sign-out; local session clears next tick.
    }
  }
}

class UnconfiguredAuthRepository implements AuthRepository {
  const UnconfiguredAuthRepository();

  @override
  Stream<AuthUser?> authStateChanges() => Stream<AuthUser?>.value(null);

  @override
  Future<AuthUser?> currentUser() async => null;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<AuthUser> signUpWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<AuthUser> signInWithGoogle() async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<void> sendPasswordResetEmail({required String email}) async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<void> deleteAccount({required String confirmation}) async =>
      throw AuthFailure.supabaseNotConfigured();

  @override
  Future<void> signOut() async {}
}
