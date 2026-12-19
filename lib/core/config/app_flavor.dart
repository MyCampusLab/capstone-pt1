enum AppFlavor {
  customer,
  partner;

  String get displayName => switch (this) {
        AppFlavor.customer => 'Geges SmartBarber',
        AppFlavor.partner => 'SmartBarber Partner',
      };

  String get initialRoute => switch (this) {
        AppFlavor.customer => '/splash',
        AppFlavor.partner => '/login',
      };

  bool get isPartner => this == AppFlavor.partner;
}
