import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/password_validator.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

void main() {
  group('UserRole', () {
    test('maps claims and flags accurately', () {
      expect(UserRole.fromClaim('customer'), UserRole.customer);
      expect(UserRole.fromClaim('barberman'), UserRole.barberman);
      expect(UserRole.fromClaim('cashier'), UserRole.cashier);
      expect(UserRole.fromClaim('admin_owner'), UserRole.adminOwner);
      expect(UserRole.fromClaim('owner'), UserRole.adminOwner);
      expect(UserRole.fromClaim('super_admin'), UserRole.superAdmin);
      expect(UserRole.fromClaim('unknown_role'), UserRole.customer);

      expect(UserRole.customer.isPartnerRole, isFalse);
      expect(UserRole.barberman.isPartnerRole, isTrue);
      expect(UserRole.barberman.isAdminOrCashier, isFalse);
      expect(UserRole.cashier.isAdminOrCashier, isTrue);
      expect(UserRole.adminOwner.isAdminOrCashier, isTrue);
      expect(UserRole.superAdmin.isAdminOrCashier, isTrue);
    });
  });

  group('AuthUser.fromSupabase security', () {
    test('ignores spoofed role, tenant_id, and is_suspended in userMetadata', () {
      const fakeUser = User(
        id: 'u-1',
        appMetadata: {
          'role': 'customer',
          'is_suspended': false,
        },
        userMetadata: {
          'role': 'super_admin',
          'tenant_id': 'spoofed-tenant',
          'is_suspended': false,
          'full_name': 'Budi Spoofer',
        },
        aud: 'authenticated',
        email: 'budi@example.test',
        createdAt: '2026-12-19T00:00:00Z',
      );

      final authUser = AuthUser.fromSupabase(user: fakeUser);
      expect(authUser.role, UserRole.customer);
      expect(authUser.tenantId, isNull);
      expect(authUser.isSuspended, isFalse);
      expect(authUser.fullName, 'Budi Spoofer');
    });

    test('prefers authoritative profileRow over appMetadata', () {
      const fakeUser = User(
        id: 'u-2',
        appMetadata: {'role': 'customer', 'is_suspended': false},
        userMetadata: {},
        aud: 'authenticated',
        email: 'owner@example.test',
        createdAt: '2026-12-19T00:00:00Z',
      );

      final authUser = AuthUser.fromSupabase(
        user: fakeUser,
        profileRow: const {
          'full_name': 'Hanifan',
          'role': 'admin_owner',
          'tenant_id': '11111111-1111-4111-8111-111111111101',
          'is_suspended': true,
          'preferred_locale': 'en',
        },
      );
      expect(authUser.fullName, 'Hanifan');
      expect(authUser.role, UserRole.adminOwner);
      expect(authUser.tenantId, '11111111-1111-4111-8111-111111111101');
      expect(authUser.isSuspended, isTrue);
      expect(authUser.preferredLocale, 'en');
    });

    test('fails closed when appMetadata marks user suspended even if profileRow is false', () {
      const fakeUser = User(
        id: 'u-3',
        appMetadata: {'role': 'customer', 'is_suspended': true},
        userMetadata: {},
        aud: 'authenticated',
        email: 'banned@example.test',
        createdAt: '2026-12-19T00:00:00Z',
      );
      final authUser = AuthUser.fromSupabase(
        user: fakeUser,
        profileRow: const {'is_suspended': false},
      );
      expect(authUser.isSuspended, isTrue);
    });
  });

  group('PasswordValidator', () {
    test('evaluates strength tiers', () {
      expect(PasswordValidator.evaluateStrength('12345'), PasswordStrength.weak);
      expect(PasswordValidator.evaluateStrength('abcdef'), PasswordStrength.weak);
      expect(PasswordValidator.evaluateStrength('abcdef12'), PasswordStrength.medium);
      expect(PasswordValidator.evaluateStrength('Abcdef12!'), PasswordStrength.strong);
    });

    test('validates login, register, and change password inputs', () {
      expect(PasswordValidator.validateLogin(email: '', password: ''), isNotNull);
      expect(PasswordValidator.validateLogin(email: 'bad', password: 'secret'), isNotNull);
      expect(PasswordValidator.validateLogin(email: 'a@b.co', password: 'secret'), isNull);

      expect(
        PasswordValidator.validateRegister(
          fullName: 'Ab',
          email: 'a@b.co',
          password: 'password',
          confirmPassword: 'password',
        ),
        isNotNull,
      );
      expect(
        PasswordValidator.validateRegister(
          fullName: 'Budi Santoso',
          email: 'a@b.co',
          password: 'password1',
          confirmPassword: 'password2',
        ),
        isNotNull,
      );
      expect(
        PasswordValidator.validateRegister(
          fullName: 'Budi Santoso',
          email: 'a@b.co',
          password: 'password1',
          confirmPassword: 'password1',
        ),
        isNull,
      );

      expect(
        PasswordValidator.validateChangePassword(
          currentPassword: 'oldPassword',
          newPassword: 'oldPassword',
          confirmPassword: 'oldPassword',
        ),
        isNotNull,
      );
      expect(
        PasswordValidator.validateChangePassword(
          currentPassword: 'oldPassword',
          newPassword: 'newPassword1',
          confirmPassword: 'newPassword1',
        ),
        isNull,
      );
    });
  });
}
