import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partnership/data/kyc_document_picker_service.dart';
import 'package:geges_smartbarber/features/partnership/data/partnership_repository.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';

final partnershipRepositoryProvider = Provider<PartnershipRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnershipRepository();
  return SupabasePartnershipRepository(client: client);
});

final kycDocumentPickerServiceProvider = Provider<KycDocumentPickerService>(
  (ref) => const DeviceKycDocumentPickerService(),
);

final myApplicationsStreamProvider = StreamProvider.autoDispose<List<TenantApplication>>((ref) {
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  if (userId == null) return Stream<List<TenantApplication>>.value(const []);
  return ref.watch(partnershipRepositoryProvider).watchMyApplications(userId);
});

final applicationDetailStreamProvider =
    StreamProvider.autoDispose.family<TenantApplication?, String>(
  (ref, applicationId) =>
      ref.watch(partnershipRepositoryProvider).watchApplicationById(applicationId),
);

@immutable
class PartnershipActionState {
  const PartnershipActionState({
    this.isSubmitting = false,
    this.errorMessage,
    this.feedbackMessage,
  });

  final bool isSubmitting;
  final String? errorMessage;
  final String? feedbackMessage;

  PartnershipActionState copyWith({
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) =>
      PartnershipActionState(
        isSubmitting: isSubmitting ?? this.isSubmitting,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        feedbackMessage: clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
      );
}

class PartnershipActionController extends StateNotifier<PartnershipActionState> {
  PartnershipActionController(this._ref) : super(const PartnershipActionState());

  final Ref _ref;

  void clearMessages() {
    if (state.errorMessage == null && state.feedbackMessage == null) return;
    state = state.copyWith(clearError: true, clearFeedback: true);
  }

  Future<TenantApplication?> submit(TenantApplicationRequest request) async {
    if (state.isSubmitting) return null;
    final link = _ref.keepAlive();
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);
    try {
      final created = await _ref.read(partnershipRepositoryProvider).submitApplication(request);
      _ref.invalidate(myApplicationsStreamProvider);
      if (!mounted) return created;
      state = state.copyWith(
        isSubmitting: false,
        feedbackMessage: 'Pengajuan kemitraan berhasil dikirim.',
      );
      return created;
    } on Object catch (error) {
      if (!mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: PartnershipFailure.fromError(error).message,
      );
      return null;
    } finally {
      link.close();
    }
  }

  Future<bool> cancel(String applicationId) async {
    if (state.isSubmitting) return false;
    final link = _ref.keepAlive();
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);
    try {
      await _ref.read(partnershipRepositoryProvider).cancelApplication(applicationId);
      _ref
        ..invalidate(myApplicationsStreamProvider)
        ..invalidate(applicationDetailStreamProvider(applicationId));
      if (!mounted) return true;
      state = state.copyWith(
        isSubmitting: false,
        feedbackMessage: 'Pengajuan kemitraan berhasil dibatalkan.',
      );
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: PartnershipFailure.fromError(error).message,
      );
      return false;
    } finally {
      link.close();
    }
  }
}

final partnershipActionProvider =
    StateNotifierProvider.autoDispose<PartnershipActionController, PartnershipActionState>(
  PartnershipActionController.new,
);
