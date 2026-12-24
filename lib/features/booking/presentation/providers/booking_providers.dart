import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/booking/data/booking_repository.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';

final bookingRepositoryProvider = Provider<BookingRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredBookingRepository();
  return SupabaseBookingRepository(client: client);
});

final bookingContextProvider =
    FutureProvider.autoDispose.family<BookingContextData?, String>((ref, tenantId) {
  final dates = buildNext14JakartaDates(ref.watch(clockNowProvider)());
  return ref.watch(bookingRepositoryProvider).fetchBookingContext(
        tenantId,
        fromDate: dates.first,
        toDate: dates.last,
      );
});

final bookingAvailabilityProvider = FutureProvider.autoDispose
    .family<Map<String, BarberAvailability>, ({String tenantId, String queueDate})>(
  (ref, args) => ref.watch(bookingRepositoryProvider).fetchDateAvailability(
        tenantId: args.tenantId,
        queueDate: args.queueDate,
      ),
);

@immutable
class BookingWizardState {
  const BookingWizardState({
    required this.selectedDateKey,
    this.currentStep = 0,
    this.selectedServiceIds = const {},
    this.serviceNotes = const {},
    this.generalNote = '',
    this.isSmartDispatch = true,
    this.selectedBarberId,
    this.selectedSlotLabel,
    this.paymentMethod = 'qris',
    this.agreedPolicy = false,
    this.isSubmitting = false,
    this.errorMessage,
  });

  final int currentStep;
  final Set<String> selectedServiceIds;
  final Map<String, String> serviceNotes;
  final String generalNote;
  final bool isSmartDispatch;
  final String? selectedBarberId;
  final String selectedDateKey;
  final String? selectedSlotLabel;
  final String paymentMethod;
  final bool agreedPolicy;
  final bool isSubmitting;
  final String? errorMessage;

  BookingWizardState copyWith({
    int? currentStep,
    Set<String>? selectedServiceIds,
    Map<String, String>? serviceNotes,
    String? generalNote,
    bool? isSmartDispatch,
    String? selectedBarberId,
    bool clearSelectedBarber = false,
    String? selectedDateKey,
    String? selectedSlotLabel,
    bool clearSelectedSlot = false,
    String? paymentMethod,
    bool? agreedPolicy,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) =>
      BookingWizardState(
        currentStep: currentStep ?? this.currentStep,
        selectedServiceIds: selectedServiceIds ?? this.selectedServiceIds,
        serviceNotes: serviceNotes ?? this.serviceNotes,
        generalNote: generalNote ?? this.generalNote,
        isSmartDispatch: isSmartDispatch ?? this.isSmartDispatch,
        selectedBarberId: clearSelectedBarber
            ? null
            : (selectedBarberId ?? this.selectedBarberId),
        selectedDateKey: selectedDateKey ?? this.selectedDateKey,
        selectedSlotLabel: clearSelectedSlot
            ? null
            : (selectedSlotLabel ?? this.selectedSlotLabel),
        paymentMethod: paymentMethod ?? this.paymentMethod,
        agreedPolicy: agreedPolicy ?? this.agreedPolicy,
        isSubmitting: isSubmitting ?? this.isSubmitting,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      );
}

class BookingWizardController extends StateNotifier<BookingWizardState> {
  BookingWizardController({
    required BookingRepository repository,
    required String initialDateKey,
    String? initialStyleNote,
  })  : _repository = repository,
        super(
          BookingWizardState(
            selectedDateKey: initialDateKey,
            generalNote: sanitizeNoteText(initialStyleNote),
          ),
        );

  final BookingRepository _repository;
  static const int maxSelectedServices = 11; // 1 primary + 10 additional (book-queue cap)
  static final Random _secureRandom = Random.secure();
  String? _pendingIdempotencyKey;

  static String _generateIdempotencyKey() {
    final buf = StringBuffer('bk-');
    for (var i = 0; i < 16; i++) {
      buf.write(_secureRandom.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  void toggleService(String serviceId) {
    final next = Set<String>.of(state.selectedServiceIds);
    final nextNotes = Map<String, String>.of(state.serviceNotes);
    if (next.contains(serviceId)) {
      next.remove(serviceId);
      nextNotes.remove(serviceId);
    } else {
      if (next.length >= maxSelectedServices) {
        state = state.copyWith(
          errorMessage: 'Maksimal 11 layanan per transaksi.',
        );
        return;
      }
      next.add(serviceId);
    }
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      selectedServiceIds: Set<String>.unmodifiable(next),
      serviceNotes: Map<String, String>.unmodifiable(nextNotes),
      agreedPolicy: false,
      clearError: true,
    );
  }

  void setServiceNote(String serviceId, String note) {
    final cleaned = sanitizeNoteText(note, maxChars: 120);
    if ((state.serviceNotes[serviceId] ?? '') == cleaned) return;
    _pendingIdempotencyKey = null;
    final next = Map<String, String>.of(state.serviceNotes);
    if (cleaned.isEmpty) {
      next.remove(serviceId);
    } else {
      next[serviceId] = cleaned;
    }
    state = state.copyWith(serviceNotes: Map<String, String>.unmodifiable(next));
  }

  void setGeneralNote(String note) {
    final cleaned = sanitizeNoteText(note);
    if (state.generalNote == cleaned) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(generalNote: cleaned);
  }

  void selectSmartDispatch() {
    if (state.isSmartDispatch && state.selectedBarberId == null && state.selectedSlotLabel == null) {
      return;
    }
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      isSmartDispatch: true,
      clearSelectedBarber: true,
      clearSelectedSlot: true,
      agreedPolicy: false,
      clearError: true,
    );
  }

  void selectFavoriteMode({String? defaultBarberId}) {
    final nextBarber = state.selectedBarberId ?? defaultBarberId;
    if (!state.isSmartDispatch &&
        state.selectedBarberId == nextBarber &&
        state.selectedSlotLabel == null) {
      return;
    }
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      isSmartDispatch: false,
      selectedBarberId: nextBarber,
      clearSelectedSlot: true,
      agreedPolicy: false,
      clearError: true,
    );
  }

  void selectBarber(String barberId) {
    if (!state.isSmartDispatch &&
        state.selectedBarberId == barberId &&
        state.selectedSlotLabel == null) {
      return;
    }
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      isSmartDispatch: false,
      selectedBarberId: barberId,
      clearSelectedSlot: true,
      agreedPolicy: false,
      clearError: true,
    );
  }

  void selectDate(String dateKey) {
    if (dateKey == state.selectedDateKey) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      selectedDateKey: dateKey,
      clearSelectedSlot: true,
      agreedPolicy: false,
      clearError: true,
    );
  }

  void selectSlot(String? label) {
    if (state.selectedSlotLabel == label) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      selectedSlotLabel: label,
      clearSelectedSlot: label == null,
      clearError: true,
    );
  }

  void setPaymentMethod(String method) {
    if (method != 'qris' && method != 'transfer_manual' && method != 'cash') return;
    if (state.paymentMethod == method) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(paymentMethod: method, clearError: true);
  }

  void setAgreedPolicy({required bool agreed}) {
    state = state.copyWith(agreedPolicy: agreed, clearError: true);
  }

  void goToStep(int step) {
    final clamped = step.clamp(0, 2);
    state = state.copyWith(currentStep: clamped, clearError: true);
  }

  void nextStep() => goToStep(state.currentStep + 1);

  void previousStep() => goToStep(state.currentStep - 1);

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<BookingResult?> submit({
    required BookingContextData context,
    required AuthUser user,
  }) async {
    if (state.isSubmitting) return null;
    if (!state.agreedPolicy) {
      state = state.copyWith(
        errorMessage: 'Setujui ketentuan booking terlebih dahulu.',
      );
      return null;
    }

    final selectedServices = context.services
        .where((s) => state.selectedServiceIds.contains(s.id))
        .toList(growable: false);
    if (selectedServices.isEmpty) {
      state = state.copyWith(errorMessage: 'Pilih minimal satu layanan.');
      return null;
    }
    if (!state.isSmartDispatch &&
        (state.selectedBarberId == null || state.selectedBarberId!.isEmpty)) {
      state = state.copyWith(
        errorMessage: 'Silakan pilih kapster favorit Anda terlebih dahulu.',
      );
      return null;
    }

    final summary = computeSelectionSummary(
      context: context,
      selectedServices: selectedServices,
      dateKey: state.selectedDateKey,
      isSmartDispatch: state.isSmartDispatch,
      selectedBarberId: state.selectedBarberId,
    );
    if (summary.isDateOff) {
      state = state.copyWith(
        errorMessage: 'Tanggal atau kapster yang dipilih sedang libur. Pilih jadwal lain.',
      );
      return null;
    }

    final (:primary, :additional) = selectPrimaryAndAdditional(selectedServices);
    final combinedNotes = buildCombinedBookingNotes(
      generalNote: state.generalNote,
      selectedServices: selectedServices,
      serviceNotes: state.serviceNotes,
      selectedSlotLabel: state.selectedSlotLabel,
    );

    final fallbackName = user.fullName.trim().isNotEmpty
        ? user.fullName.trim()
        : ((user.email ?? 'Pelanggan').split('@').first);

    final idempotencyKey = _pendingIdempotencyKey ??= _generateIdempotencyKey();

    final request = BookingRequest(
      tenantId: context.barbershop.id,
      serviceId: primary.id,
      additionalServices: [
        for (final s in additional) (serviceId: s.id, name: s.name),
      ],
      queueDate: state.selectedDateKey,
      customerName: fallbackName,
      customerPhone: user.phone,
      notes: combinedNotes,
      isSmartDispatch: state.isSmartDispatch,
      preferredBarberId: state.isSmartDispatch ? null : state.selectedBarberId,
      paymentMethod: state.paymentMethod,
      idempotencyKey: idempotencyKey,
    );

    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final result = await _repository.createOnlineBooking(request);
      _pendingIdempotencyKey = null;
      if (!mounted) return result;
      state = state.copyWith(isSubmitting: false);
      return result;
    } on BookingFailure catch (e) {
      // Keep idempotency key on ambiguous/transient failures so retry replays safely.
      if (e.code != 'booking_rpc_failed' && e.code != 'booking_failed') {
        _pendingIdempotencyKey = null;
      }
      if (mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: e.message);
      }
      return null;
    } on Object {
      if (mounted) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: 'Gagal membuat antrean. Periksa koneksi internet lalu coba lagi.',
        );
      }
      return null;
    }
  }
}

final bookingWizardProvider = StateNotifierProvider.autoDispose.family<
    BookingWizardController,
    BookingWizardState,
    ({String tenantId, String? initialStyleNote})>((ref, args) {
  final initialDateKey = formatJakartaDateKey(ref.watch(clockNowProvider)());
  return BookingWizardController(
    repository: ref.watch(bookingRepositoryProvider),
    initialDateKey: initialDateKey,
    initialStyleNote: args.initialStyleNote,
  );
});
