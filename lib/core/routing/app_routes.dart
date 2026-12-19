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
  static const String notifications = '/notifications';
  static const String barbershopDetail = '/barbershops/:id';
  static const String bookingCreate = '/barbershops/:id/book';
  static const String bookingDetail = '/bookings/:id';
  static const String partner = '/partner';

  static String barbershopDetailPath(String id) =>
      '/barbershops/${Uri.encodeComponent(id)}';

  static String bookingCreatePath(String id) =>
      '/barbershops/${Uri.encodeComponent(id)}/book';

  static String bookingDetailPath(String id, {bool focusQr = false}) => focusQr
      ? '/bookings/${Uri.encodeComponent(id)}?focusQr=1'
      : '/bookings/${Uri.encodeComponent(id)}';
}
