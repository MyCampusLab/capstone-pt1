import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/providers/app_providers.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/bookings/data/customer_bookings_repository.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';

final customerBookingsRepositoryProvider = Provider<CustomerBookingsRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const UnconfiguredCustomerBookingsRepository();
  return SupabaseCustomerBookingsRepository(client: client);
});

final myBookingsStreamProvider = StreamProvider.autoDispose<List<CustomerBooking>>((ref) {
  final userId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.id));
  if (userId == null) return Stream<List<CustomerBooking>>.value(const []);
  return ref.watch(customerBookingsRepositoryProvider).watchMyBookings(userId);
});

final bookingDetailStreamProvider =
    StreamProvider.autoDispose.family<CustomerBookingDetail?, String>(
  (ref, reservationId) =>
      ref.watch(customerBookingsRepositoryProvider).watchBookingDetail(reservationId),
);

@immutable
class BookingDetailActionState {
  const BookingDetailActionState({
    this.isSubmitting = false,
    this.errorMessage,
    this.feedbackMessage,
  });

  final bool isSubmitting;
  final String? errorMessage;
  final String? feedbackMessage;

  BookingDetailActionState copyWith({
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) =>
      BookingDetailActionState(
        isSubmitting: isSubmitting ?? this.isSubmitting,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        feedbackMessage: clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
      );
}

class BookingDetailActionController extends StateNotifier<BookingDetailActionState> {
  BookingDetailActionController({
    required Ref ref,
    required String reservationId,
  })  : _ref = ref,
        _reservationId = reservationId,
        super(const BookingDetailActionState());

  final Ref _ref;
  final String _reservationId;

  void clearMessages() {
    if (state.errorMessage == null && state.feedbackMessage == null) return;
    state = state.copyWith(clearError: true, clearFeedback: true);
  }

  void _invalidateRelated() {
    _ref
      ..invalidate(activeTicketProvider)
      ..invalidate(myBookingsStreamProvider)
      ..invalidate(bookingDetailStreamProvider(_reservationId));
  }

  Future<bool> _runMutation({
    required Future<void> Function() action,
    required String successMessage,
  }) async {
    if (state.isSubmitting) return false;
    final link = _ref.keepAlive();
    state = state.copyWith(isSubmitting: true, clearError: true, clearFeedback: true);
    try {
      await action();
      _invalidateRelated();
      if (!mounted) return true;
      state = state.copyWith(
        isSubmitting: false,
        feedbackMessage: successMessage,
      );
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: BookingActionFailure.fromError(error).message,
      );
      return false;
    } finally {
      link.close();
    }
  }

  Future<bool> cancelUnpaid({String? reason}) => _runMutation(
        action: () => _ref.read(customerBookingsRepositoryProvider).cancelUnpaidReservation(
              reservationId: _reservationId,
              reason: reason,
            ),
        successMessage: 'Reservasi berhasil dibatalkan.',
      );

  Future<bool> requestRefund({required String reason}) => _runMutation(
        action: () => _ref.read(customerBookingsRepositoryProvider).requestBookingRefund(
              reservationId: _reservationId,
              reason: reason,
            ),
        successMessage: 'Pengajuan refund 10% terkirim. Menunggu tinjauan admin.',
      );

  Future<bool> withdrawRefund() => _runMutation(
        action: () => _ref.read(customerBookingsRepositoryProvider).withdrawRefundRequest(
              reservationId: _reservationId,
            ),
        successMessage: 'Pengajuan refund dibatalkan. Tiket kembali aktif.',
      );

  Future<bool> submitRating({
    required int stars,
    String? feedback,
  }) =>
      _runMutation(
        action: () => _ref.read(customerBookingsRepositoryProvider).submitBookingRating(
              reservationId: _reservationId,
              stars: stars,
              feedback: feedback,
            ),
        successMessage: 'Terima kasih! Rating $stars/5 berhasil disimpan.',
      );

  Future<bool> rescheduleBooking({required String newQueueDate}) => _runMutation(
        action: () async {
          await _ref.read(customerBookingsRepositoryProvider).rescheduleBooking(
                reservationId: _reservationId,
                newQueueDate: newQueueDate,
              );
        },
        successMessage: 'Jadwal berhasil dipindahkan ke $newQueueDate.',
      );
}

final bookingDetailActionProvider = StateNotifierProvider.autoDispose
    .family<BookingDetailActionController, BookingDetailActionState, String>(
  (ref, reservationId) => BookingDetailActionController(
    ref: ref,
    reservationId: reservationId,
  ),
);
