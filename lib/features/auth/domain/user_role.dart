enum UserRole {
  customer,
  barberman,
  cashier,
  adminOwner,
  superAdmin;

  static UserRole fromClaim(String? raw) => switch (raw?.trim().toLowerCase()) {
        'barberman' => UserRole.barberman,
        'cashier' => UserRole.cashier,
        'admin_owner' || 'owner' => UserRole.adminOwner,
        'super_admin' => UserRole.superAdmin,
        _ => UserRole.customer,
      };

  String get claimValue => switch (this) {
        UserRole.customer => 'customer',
        UserRole.barberman => 'barberman',
        UserRole.cashier => 'cashier',
        UserRole.adminOwner => 'admin_owner',
        UserRole.superAdmin => 'super_admin',
      };

  String get displayLabel => switch (this) {
        UserRole.customer => 'Pelanggan',
        UserRole.barberman => 'Kapster',
        UserRole.cashier => 'Kasir',
        UserRole.adminOwner => 'Pemilik Toko',
        UserRole.superAdmin => 'Super Admin',
      };

  bool get isPartnerRole => this != UserRole.customer;

  bool get isAdminOrCashier =>
      this == UserRole.cashier || this == UserRole.adminOwner || this == UserRole.superAdmin;
}
