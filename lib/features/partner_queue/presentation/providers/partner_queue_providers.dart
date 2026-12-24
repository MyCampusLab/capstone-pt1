import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner/presentation/providers/partner_dashboard_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/data/partner_queue_repository.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';

final partnerQueueRepositoryProvider = Provider<PartnerQueueRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredPartnerQueueRepository();
  return SupabasePartnerQueueRepository(client: client);
});

final partnerLiveQueueDateProvider = StateProvider.autoDispose<String>(
  (ref) => formatJakartaDateKey(ref.watch(clockNowProvider)()),
);

final partnerLiveQueueBoardProvider = StreamProvider.autoDispose<LiveQueueBoard>((ref) {
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (identity.isSuspended) {
    return Stream<LiveQueueBoard>.error(
      const PartnerQueueFailure(
        code: 'account_suspended',
        message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
        isAuthBlocked: true,
      ),
    );
  }
  final role = identity.role;
  final tenantId = identity.tenantId;
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    return Stream<LiveQueueBoard>.error(
      const PartnerQueueFailure(
        code: 'forbidden_tenant_access',
        message: 'Akses antrean live khusus Pemilik Toko dan Kasir.',
        isAuthBlocked: true,
      ),
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    return Stream<LiveQueueBoard>.error(PartnerQueueFailure.invalidTenantId());
  }
  final queueDate = ref.watch(partnerLiveQueueDateProvider);
  return ref.watch(partnerQueueRepositoryProvider).watchLiveQueueBoard(
        tenantId: tenantId,
        queueDate: queueDate,
      );
});

@immutable
class PartnerQueueActionState {
  const PartnerQueueActionState({
    this.busyReservationId,
    this.isCheckingIn = false,
    this.isUpdatingBreak = false,
    this.errorMessage,
    this.infoMessage,
  });

  final String? busyReservationId;
  final bool isCheckingIn;
  final bool isUpdatingBreak;
  final String? errorMessage;
  final String? infoMessage;

  bool isBusyFor(String reservationId) => busyReservationId == reservationId;
  bool get isAnyBusy => busyReservationId != null || isCheckingIn || isUpdatingBreak;
}

class PartnerQueueActionController extends StateNotifier<PartnerQueueActionState> {
  PartnerQueueActionController(this._ref) : super(const PartnerQueueActionState());

  final Ref _ref;

  void clearMessages() {
    if (!mounted) return;
    state = PartnerQueueActionState(
      busyReservationId: state.busyReservationId,
      isCheckingIn: state.isCheckingIn,
      isUpdatingBreak: state.isUpdatingBreak,
    );
  }

  Future<bool> transitionStatus({
    required String reservationId,
    required String newStatus,
    required String successMessage,
    String? note,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerQueueActionState(busyReservationId: reservationId);
    try {
      await _ref.read(partnerQueueRepositoryProvider).transitionQueueStatus(
            reservationId: reservationId,
            newStatus: newStatus,
            note: note,
          );
      final isRealtimeConnected =
          _ref.read(partnerLiveQueueBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(infoMessage: successMessage);
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerQueueFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(errorMessage: failure.message);
      }
      return false;
    } finally {
      link.close();
    }
  }

  Future<({PhysicalCheckInResult? result, String? errorMessage})> recordCheckIn(
    String rawToken,
  ) async {
    final validation = validateScannedCheckInPayload(rawToken);
    if (validation.token == null) {
      return (result: null, errorMessage: validation.errorMessage);
    }
    if (state.isAnyBusy) {
      return (result: null, errorMessage: 'Tunggu aksi antrean sebelumnya selesai terlebih dahulu.');
    }
    final link = _ref.keepAlive();
    state = const PartnerQueueActionState(isCheckingIn: true);
    try {
      final result = await _ref
          .read(partnerQueueRepositoryProvider)
          .recordPhysicalCheckIn(qrToken: validation.token!);
      final isRealtimeConnected =
          _ref.read(partnerLiveQueueBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = const PartnerQueueActionState();
      }
      return (result: result, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerQueueFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = const PartnerQueueActionState();
      }
      return (result: null, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<({bool ok, String? errorMessage})> verifyWalkInPayment({
    required String reservationId,
    required String paymentId,
    String? note,
  }) async {
    if (state.isAnyBusy) {
      return (ok: false, errorMessage: 'Tunggu aksi antrean sebelumnya selesai terlebih dahulu.');
    }
    final link = _ref.keepAlive();
    state = PartnerQueueActionState(busyReservationId: reservationId);
    try {
      await _ref.read(partnerQueueRepositoryProvider).verifyWalkInPaymentManual(
            paymentId: paymentId,
            note: note,
          );
      final isRealtimeConnected =
          _ref.read(partnerLiveQueueBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = const PartnerQueueActionState(
          infoMessage: 'Pembayaran walk-in berhasil ditandai lunas.',
        );
      }
      return (ok: true, errorMessage: null);
    } on Object catch (error) {
      final failure = PartnerQueueFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(errorMessage: failure.message);
      }
      return (ok: false, errorMessage: failure.message);
    } finally {
      link.close();
    }
  }

  Future<bool> completeAndSettlePos({
    required String reservationId,
    required String paymentMethod,
    required String successMessage,
    String? note,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = PartnerQueueActionState(busyReservationId: reservationId);
    try {
      await _ref.read(partnerQueueRepositoryProvider).completeAndSettlePos(
            reservationId: reservationId,
            paymentMethod: paymentMethod,
            note: note,
          );
      final isRealtimeConnected =
          _ref.read(partnerLiveQueueBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(infoMessage: successMessage);
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerQueueFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(errorMessage: failure.message);
      }
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> setBarberBreakStatus({
    required String barberId,
    required bool isOnDuty,
    required String successMessage,
    String? breakReason,
  }) async {
    if (state.isAnyBusy) return false;
    final link = _ref.keepAlive();
    state = const PartnerQueueActionState(isUpdatingBreak: true);
    try {
      await _ref.read(partnerQueueRepositoryProvider).setBarberBreakStatus(
            barberId: barberId,
            isOnDuty: isOnDuty,
            breakReason: breakReason,
          );
      final isRealtimeConnected =
          _ref.read(partnerLiveQueueBoardProvider).valueOrNull?.isRealtimeConnected ?? false;
      _ref.invalidate(partnerDashboardSummaryProvider);
      if (!isRealtimeConnected) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(infoMessage: successMessage);
      }
      return true;
    } on Object catch (error) {
      final failure = PartnerQueueFailure.fromError(error);
      if (failure.isAuthBlocked) {
        _ref.invalidate(partnerLiveQueueBoardProvider);
      }
      if (mounted) {
        state = PartnerQueueActionState(errorMessage: failure.message);
      }
      return false;
    } finally {
      link.close();
    }
  }
}

final partnerQueueActionProvider = StateNotifierProvider.autoDispose<
    PartnerQueueActionController, PartnerQueueActionState>(
  PartnerQueueActionController.new,
);

final manualBookingContextProvider = FutureProvider.autoDispose<BookingContextData?>((ref) async {
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (identity.isSuspended) {
    throw const PartnerQueueFailure(
      code: 'account_suspended',
      message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
      isAuthBlocked: true,
    );
  }
  final role = identity.role;
  final tenantId = identity.tenantId;
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    throw const PartnerQueueFailure(
      code: 'forbidden_tenant_access',
      message: 'Akses booking manual khusus Pemilik Toko dan Kasir.',
      isAuthBlocked: true,
    );
  }
  if (tenantId == null || !isValidUuid(tenantId)) {
    throw PartnerQueueFailure.invalidTenantId();
  }
  final dates = buildNext14JakartaDates(ref.watch(clockNowProvider)());
  return ref.watch(partnerQueueRepositoryProvider).fetchWalkInBookingContext(
        tenantId: tenantId,
        fromDate: dates.first,
        toDate: dates.last,
      );
});

final manualBookingAvailabilityProvider = FutureProvider.autoDispose
    .family<Map<String, BarberAvailability>, String>((ref, queueDate) async {
  final identity = ref.watch(
    authUserProvider.select(
      (v) => (
        role: v.valueOrNull?.role,
        tenantId: v.valueOrNull?.tenantId,
        isSuspended: v.valueOrNull?.isSuspended ?? false,
      ),
    ),
  );
  if (identity.isSuspended) return const {};
  if (identity.role != UserRole.adminOwner && identity.role != UserRole.cashier) {
    return const {};
  }
  final tenantId = identity.tenantId;
  if (tenantId == null || !isValidUuid(tenantId)) return const {};
  return ref.watch(partnerQueueRepositoryProvider).fetchWalkInDateAvailability(
        tenantId: tenantId,
        queueDate: queueDate,
      );
});

@immutable
class ManualBookingWizardState {
  const ManualBookingWizardState({
    required this.selectedDateKey,
    required this.customerName,
    this.currentStep = 0,
    this.selectedServiceIds = const {},
    this.isSmartDispatch = true,
    this.selectedBarberId,
    this.selectedSlotLabel,
    this.customerPhone = '',
    this.notes = '',
    this.paymentMethod = 'cash',
    this.isSubmitting = false,
    this.errorMessage,
  });

  final int currentStep;
  final Set<String> selectedServiceIds;
  final bool isSmartDispatch;
  final String? selectedBarberId;
  final String selectedDateKey;
  final String? selectedSlotLabel;
  final String customerName;
  final String customerPhone;
  final String notes;
  final String paymentMethod;
  final bool isSubmitting;
  final String? errorMessage;

  ManualBookingWizardState copyWith({
    int? currentStep,
    Set<String>? selectedServiceIds,
    bool? isSmartDispatch,
    String? selectedBarberId,
    bool clearSelectedBarber = false,
    String? selectedDateKey,
    String? selectedSlotLabel,
    bool clearSelectedSlot = false,
    String? customerName,
    String? customerPhone,
    String? notes,
    String? paymentMethod,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) =>
      ManualBookingWizardState(
        currentStep: currentStep ?? this.currentStep,
        selectedServiceIds: selectedServiceIds ?? this.selectedServiceIds,
        isSmartDispatch: isSmartDispatch ?? this.isSmartDispatch,
        selectedBarberId:
            clearSelectedBarber ? null : (selectedBarberId ?? this.selectedBarberId),
        selectedDateKey: selectedDateKey ?? this.selectedDateKey,
        selectedSlotLabel:
            clearSelectedSlot ? null : (selectedSlotLabel ?? this.selectedSlotLabel),
        customerName: customerName ?? this.customerName,
        customerPhone: customerPhone ?? this.customerPhone,
        notes: notes ?? this.notes,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        isSubmitting: isSubmitting ?? this.isSubmitting,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      );
}

class ManualBookingWizardController extends StateNotifier<ManualBookingWizardState> {
  ManualBookingWizardController({
    required Ref ref,
    required DateTime Function() clockNow,
  })  : _ref = ref,
        _clockNow = clockNow,
        super(
          ManualBookingWizardState(
            selectedDateKey: formatJakartaDateKey(clockNow()),
            customerName: generateWalkInGuestName(clockNow()),
          ),
        );

  final Ref _ref;
  final DateTime Function() _clockNow;
  static const int maxSelectedServices = 11;
  static final Random _secureRandom = Random.secure();
  String? _pendingIdempotencyKey;
  String? _pendingGuestOverride;

  static String _generateIdempotencyKey() {
    final buf = StringBuffer('wk-');
    for (var i = 0; i < 16; i++) {
      buf.write(_secureRandom.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  void toggleService(String serviceId) {
    final next = Set<String>.of(state.selectedServiceIds);
    if (next.contains(serviceId)) {
      next.remove(serviceId);
    } else {
      if (next.length >= maxSelectedServices) {
        state = state.copyWith(errorMessage: 'Maksimal 11 layanan per transaksi.');
        return;
      }
      next.add(serviceId);
    }
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      selectedServiceIds: Set<String>.unmodifiable(next),
      clearError: true,
    );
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
      clearError: true,
    );
  }

  void selectDate(String dateKey) {
    if (dateKey == state.selectedDateKey) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(
      selectedDateKey: dateKey,
      clearSelectedSlot: true,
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

  void setCustomerName(String value) {
    if (state.customerName == value) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(customerName: value, clearError: true);
  }

  void setCustomerPhone(String value) {
    if (state.customerPhone == value) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(customerPhone: value, clearError: true);
  }

  void setNotes(String value) {
    if (state.notes == value) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(notes: value, clearError: true);
  }

  void setPaymentMethod(String method) {
    if (method != 'cash' && method != 'qris' && method != 'transfer_manual') return;
    if (state.paymentMethod == method) return;
    _pendingIdempotencyKey = null;
    state = state.copyWith(paymentMethod: method, clearError: true);
  }

  void goToStep(int step) {
    state = state.copyWith(currentStep: step.clamp(0, 2), clearError: true);
  }

  void nextStep() => goToStep(state.currentStep + 1);

  void previousStep() => goToStep(state.currentStep - 1);

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void resetForNextWalkIn() {
    _pendingIdempotencyKey = null;
    _pendingGuestOverride = null;
    final now = _clockNow();
    state = ManualBookingWizardState(
      selectedDateKey: formatJakartaDateKey(now),
      customerName: generateWalkInGuestName(now),
    );
  }

  Future<BookingResult?> submit(
    BookingContextData context, {
    String? customerNameOverride,
  }) async {
    if (state.isSubmitting) return null;

    if (!context.barbershop.isActive) {
      state = state.copyWith(
        errorMessage: 'Toko sedang dinonaktifkan oleh pengelola platform.',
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
      state = state.copyWith(errorMessage: 'Pilih kapster terlebih dahulu.');
      return null;
    }

    final summary = computeSelectionSummary(
      context: context,
      selectedServices: selectedServices,
      dateKey: state.selectedDateKey,
      isSmartDispatch: state.isSmartDispatch,
      selectedBarberId: state.selectedBarberId,
      includeReserveChairs: !state.isSmartDispatch,
    );
    if (summary.isDateOff) {
      state = state.copyWith(
        errorMessage: state.isSmartDispatch
            ? 'Tidak ada kapster reguler aktif pada tanggal ini. Pilih kapster cadangan atau hari lain.'
            : 'Kapster yang dipilih sedang libur pada tanggal ini. Pilih kapster atau hari lain.',
      );
      return null;
    }

    final cleanOverride = sanitizeNoteText(customerNameOverride, maxChars: 120);
    final cleanName = sanitizeNoteText(state.customerName, maxChars: 120);
    final guestName = cleanOverride.isNotEmpty
        ? cleanOverride
        : (cleanName.isNotEmpty ? cleanName : generateWalkInGuestName(_clockNow()));
    final cleanPhone = sanitizeNoteText(state.customerPhone, maxChars: 32);
    final combinedNotes = buildCombinedBookingNotes(
      generalNote: state.notes,
      selectedServices: selectedServices,
      serviceNotes: const {},
      selectedSlotLabel: state.selectedSlotLabel,
    );

    if (cleanOverride != _pendingGuestOverride) {
      _pendingIdempotencyKey = null;
      _pendingGuestOverride = cleanOverride;
    }
    final idempotencyKey = _pendingIdempotencyKey ??= _generateIdempotencyKey();

    final (:primary, :additional) = selectPrimaryAndAdditional(selectedServices);
    final request = BookingRequest(
      tenantId: context.barbershop.id,
      serviceId: primary.id,
      additionalServices: [
        for (final s in additional) (serviceId: s.id, name: s.name),
      ],
      queueDate: state.selectedDateKey,
      customerName: guestName,
      customerPhone: cleanPhone.isEmpty ? null : cleanPhone,
      notes: combinedNotes,
      isSmartDispatch: state.isSmartDispatch,
      preferredBarberId: state.isSmartDispatch ? null : state.selectedBarberId,
      paymentMethod: state.paymentMethod,
      bookingType: 'walk_in',
      idempotencyKey: idempotencyKey,
    );

    final link = _ref.keepAlive();
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final result = await _ref.read(partnerQueueRepositoryProvider).createWalkInBooking(request);
      _pendingIdempotencyKey = null;
      _pendingGuestOverride = null;
      _ref
        ..invalidate(partnerDashboardSummaryProvider)
        ..invalidate(partnerLiveQueueBoardProvider)
        ..invalidate(manualBookingAvailabilityProvider(state.selectedDateKey));
      if (mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      return result;
    } on BookingFailure catch (e) {
      if (e.code != 'booking_rpc_failed' && e.code != 'booking_failed') {
        _pendingIdempotencyKey = null;
        _pendingGuestOverride = null;
      }
      if (mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: e.message);
      }
      return null;
    } on Object {
      if (mounted) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: 'Gagal membuat antrean walk-in. Periksa koneksi internet lalu coba lagi.',
        );
      }
      return null;
    } finally {
      link.close();
    }
  }
}

final manualBookingWizardProvider = StateNotifierProvider.autoDispose<
    ManualBookingWizardController, ManualBookingWizardState>(
  (ref) => ManualBookingWizardController(
    ref: ref,
    clockNow: ref.watch(clockNowProvider),
  ),
);
