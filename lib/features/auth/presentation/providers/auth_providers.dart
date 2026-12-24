import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/data/onboarding_storage.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_failure.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';

final splashDelayProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 800),
);

final onboardingStorageProvider = Provider<OnboardingStorage>((ref) {
  final flavor = ref.watch(appFlavorProvider);
  return SharedPreferencesOnboardingStorage(
    key: flavor.isPartner
        ? SharedPreferencesOnboardingStorage.partnerKey
        : SharedPreferencesOnboardingStorage.customerKey,
  );
});

final hasSeenOnboardingProvider = FutureProvider<bool>(
  (ref) => ref.watch(onboardingStorageProvider).hasSeenOnboarding(),
);

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredAuthRepository();
  return SupabaseAuthRepository(client: client);
});

final authUserProvider = StreamProvider<AuthUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

@immutable
class AuthActionState {
  const AuthActionState({
    this.isLoading = false,
    this.errorMessage,
    this.infoMessage,
  });

  final bool isLoading;
  final String? errorMessage;
  final String? infoMessage;

  AuthActionState copyWith({
    bool? isLoading,
    String? errorMessage,
    String? infoMessage,
    bool clearError = false,
    bool clearInfo = false,
  }) =>
      AuthActionState(
        isLoading: isLoading ?? this.isLoading,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      );
}

class AuthActionController extends StateNotifier<AuthActionState> {
  AuthActionController(this._repository) : super(const AuthActionState());

  final AuthRepository _repository;

  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.signInWithEmail(email: email, password: password);
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> signUp({
    required String fullName,
    required String email,
    required String password,
  }) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.signUpWithEmail(
        fullName: fullName,
        email: email,
        password: password,
      );
      state = const AuthActionState(
        infoMessage: 'Akun berhasil dibuat. Silakan cek email jika diminta verifikasi.',
      );
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> signInWithGoogle() async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.signInWithGoogle();
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> sendPasswordReset({required String email}) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.sendPasswordResetEmail(email: email);
      state = AuthActionState(
        infoMessage: 'Link reset kata sandi telah dikirim ke ${email.trim()}.',
      );
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      state = const AuthActionState(infoMessage: 'Kata sandi berhasil diperbarui.');
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> deleteAccount({required String confirmation}) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.deleteAccount(confirmation: confirmation);
      state = const AuthActionState(infoMessage: 'Akun berhasil dihapus permanen.');
      return true;
    } on AuthFailure catch (e) {
      state = AuthActionState(errorMessage: e.message);
      return false;
    } finally {
      if (mounted && state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<void> signOut() async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.signOut();
    } finally {
      if (mounted) {
        state = const AuthActionState();
      }
    }
  }
}

final authActionProvider =
    StateNotifierProvider<AuthActionController, AuthActionState>(
  (ref) => AuthActionController(ref.watch(authRepositoryProvider)),
);
