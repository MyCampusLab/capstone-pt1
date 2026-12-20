import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/config/app_env.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:geges_smartbarber/features/profile/data/profile_repository.dart';
import 'package:geges_smartbarber/features/profile/domain/profile_models.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredProfileRepository();
  return SupabaseProfileRepository(client: client);
});

final supportWhatsAppUriProvider = Provider<Uri?>(
  (ref) => resolveSupportWhatsAppUri(AppEnv.supportWhatsapp),
);

final customerProfileProvider = FutureProvider.autoDispose<CustomerProfileData?>((ref) async {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return null;
  final fetched = await ref.watch(profileRepositoryProvider).fetchProfile(user.id);
  if (fetched != null) return fetched;
  return CustomerProfileData(
    id: user.id,
    email: user.email,
    fullName: user.fullName,
    phone: user.phone,
    avatarUrl: user.avatarUrl,
    preferredLocale: user.preferredLocale ?? 'id',
  );
});

@immutable
class ProfileActionState {
  const ProfileActionState({
    this.isSaving = false,
    this.isPickingAvatar = false,
    this.pickedAvatar,
    this.errorMessage,
    this.feedbackMessage,
  });

  final bool isSaving;
  final bool isPickingAvatar;
  final PickedProofImage? pickedAvatar;
  final String? errorMessage;
  final String? feedbackMessage;

  ProfileActionState copyWith({
    bool? isSaving,
    bool? isPickingAvatar,
    PickedProofImage? pickedAvatar,
    bool clearPickedAvatar = false,
    String? errorMessage,
    bool clearError = false,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) =>
      ProfileActionState(
        isSaving: isSaving ?? this.isSaving,
        isPickingAvatar: isPickingAvatar ?? this.isPickingAvatar,
        pickedAvatar: clearPickedAvatar ? null : (pickedAvatar ?? this.pickedAvatar),
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        feedbackMessage: clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
      );
}

class ProfileActionController extends StateNotifier<ProfileActionState> {
  ProfileActionController(this._ref) : super(const ProfileActionState());

  final Ref _ref;

  void clearMessages() {
    if (state.errorMessage == null && state.feedbackMessage == null) return;
    state = state.copyWith(clearError: true, clearFeedback: true);
  }

  Future<void> pickAvatar(ProofImageSource source) async {
    if (state.isPickingAvatar || state.isSaving) return;
    state = state.copyWith(isPickingAvatar: true, clearError: true, clearFeedback: true);
    try {
      final picked = await _ref.read(proofImagePickerServiceProvider).pickAndCompress(source);
      if (!mounted) return;
      state = state.copyWith(
        isPickingAvatar: false,
        pickedAvatar: picked,
      );
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        isPickingAvatar: false,
        errorMessage: PaymentFailure.fromError(error).message,
      );
    }
  }

  Future<bool> saveProfile({
    required String fullName,
    String? phone,
  }) async {
    final userId = _ref.read(authUserProvider).valueOrNull?.id;
    if (userId == null) {
      state = state.copyWith(errorMessage: ProfileFailure.fromCode('unauthenticated').message);
      return false;
    }
    if (state.isSaving) return false;
    final link = _ref.keepAlive();
    state = state.copyWith(isSaving: true, clearError: true, clearFeedback: true);
    try {
      await _ref.read(profileRepositoryProvider).updateProfile(
            userId: userId,
            fullName: fullName,
            phone: phone,
            avatar: state.pickedAvatar,
          );
      _ref
        ..invalidate(customerProfileProvider)
        ..invalidate(authUserProvider);
      if (!mounted) return true;
      state = state.copyWith(
        isSaving: false,
        clearPickedAvatar: true,
        feedbackMessage: 'Profil berhasil diperbarui.',
      );
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        isSaving: false,
        errorMessage: ProfileFailure.fromError(error).message,
      );
      return false;
    } finally {
      link.close();
    }
  }

  Future<void> switchLocale(String languageCode) async {
    final normalized = languageCode == 'en' ? 'en' : 'id';
    _ref.read(appLocaleProvider.notifier).state = Locale(normalized);
    final userId = _ref.read(authUserProvider).valueOrNull?.id;
    if (userId == null) return;
    final link = _ref.keepAlive();
    try {
      await _ref.read(profileRepositoryProvider).updatePreferredLocale(
            userId: userId,
            locale: normalized,
          );
      _ref.invalidate(customerProfileProvider);
    } finally {
      link.close();
    }
  }

  Future<bool> submitRating({
    required int stars,
    String? feedback,
  }) async {
    final userId = _ref.read(authUserProvider).valueOrNull?.id;
    if (userId == null) {
      state = state.copyWith(errorMessage: ProfileFailure.fromCode('unauthenticated').message);
      return false;
    }
    if (stars < 1 || stars > 5) {
      state = state.copyWith(errorMessage: ProfileFailure.fromCode('invalid_rating').message);
      return false;
    }
    if (state.isSaving) return false;
    final link = _ref.keepAlive();
    state = state.copyWith(isSaving: true, clearError: true, clearFeedback: true);
    try {
      await _ref.read(profileRepositoryProvider).submitAppRating(
            userId: userId,
            stars: stars,
            feedback: feedback,
          );
      if (!mounted) return true;
      state = state.copyWith(
        isSaving: false,
        feedbackMessage: 'Terima kasih atas penilaian Anda ($stars/5)!',
      );
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        isSaving: false,
        errorMessage: ProfileFailure.fromError(error).message,
      );
      return false;
    } finally {
      link.close();
    }
  }
}

final profileActionProvider =
    StateNotifierProvider.autoDispose<ProfileActionController, ProfileActionState>(
  ProfileActionController.new,
);
