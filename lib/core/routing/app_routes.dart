import 'package:geges_smartbarber/core/utils/formatters.dart';

class AppRoutes {
  const AppRoutes._();

  static const String splash = '/splash';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String register = '/register';
  static const String changePassword = '/change-password';
  static const String terms = '/terms';
  static const String privacy = '/privacy';
  static const String accessDenied = '/access-denied';
  static const String home = '/home';
  static const String bookings = '/bookings';
  static const String profile = '/profile';
  static const String editProfile = '/profile/edit';
  static const String favorites = '/favorites';
  static const String appRating = '/app-rating';
  static const String notifications = '/notifications';
  static const String specialOrders = '/special-orders';
  static const String specialOrderDetail = '/special-orders/:id';
  static const String tenantRegistration = '/tenant-registration';
  static const String barbershopDetail = '/barbershops/:id';
  static const String bookingCreate = '/barbershops/:id/book';
  static const String bookingDetail = '/bookings/:id';
  static const String payment = '/payments/:reservationId';
  static const String partner = '/partner';
  static const String partnerJoin = '/partner/join';
  static const String partnerAdmin = '/partner/admin';
  static const String partnerPayments = '/partner/admin/payments';
  static const String partnerLiveQueue = '/partner/admin/live-queue';
  static const String partnerCancellations = '/partner/admin/cancellations';
  static const String partnerManualBooking = '/partner/admin/manual-booking';
  static const String partnerBarbers = '/partner/admin/barbers';
  static const String partnerServices = '/partner/admin/services';
  static const String partnerSettings = '/partner/admin/settings';
  static const String partnerGallery = '/partner/admin/gallery';
  static const String partnerSalesReport = '/partner/admin/sales-report';
  static const String partnerAccount = '/partner/admin/account';
  static const String partnerBarberman = '/partner/barberman';
  static const String partnerSuperAdmin = '/partner/super-admin';

  static String barbershopDetailPath(String id) =>
      '/barbershops/${Uri.encodeComponent(id)}';

  static String bookingCreatePath(String id, {String? styleNote}) {
    final base = '/barbershops/${Uri.encodeComponent(id)}/book';
    final clean = sanitizeNoteText(styleNote);
    if (clean.isEmpty) return base;
    return '$base?styleNote=${Uri.encodeQueryComponent(clean)}';
  }

  static String bookingDetailPath(String id, {bool focusQr = false}) => focusQr
      ? '/bookings/${Uri.encodeComponent(id)}?focusQr=1'
      : '/bookings/${Uri.encodeComponent(id)}';

  static String paymentPath(String reservationId) =>
      '/payments/${Uri.encodeComponent(reservationId)}';

  static String specialOrderDetailPath(String id) =>
      '/special-orders/${Uri.encodeComponent(id)}';
}
