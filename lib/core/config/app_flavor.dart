enum AppFlavor {
  customer,
  partner;

  String get displayName => switch (this) {
        AppFlavor.customer => 'Geges SmartBarber',
        AppFlavor.partner => 'SmartBarber Partner',
      };

  String get initialRoute => '/splash';

  bool get isPartner => this == AppFlavor.partner;
}
