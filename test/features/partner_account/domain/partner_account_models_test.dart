import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/partner_account/domain/partner_account_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException, StorageException;

const String _uid = '44444444-4444-4444-8444-444444440001';
const String _otherUid = '44444444-4444-4444-8444-444444440099';

void main() {
  group('PartnerAccountProfile.fromMap', () {
    test('parses staff profile with role label and tenant metadata', () {
      final profile = PartnerAccountProfile.fromMap(const {
        'id': _uid,
        'email': 'owner@febrian.test',
        'full_name': 'Hanifan Owner',
        'phone': '081234567890',
        'avatar_url': 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/a.png',
        'role': 'admin_owner',
        'tenant_id': '11111111-1111-4111-8111-111111111101',
        'tenant_name': 'Febrian Barbershop',
        'tenant_slug': 'febrian-tegal',
        'tenant_is_active': true,
        'updated_at': '2026-12-20T09:00:00Z',
      });
      expect(profile.role, UserRole.adminOwner);
      expect(partnerRoleLabel(profile.role), 'Pemilik Toko');
      expect(partnerRoleLabel(UserRole.cashier), 'Kasir');
      expect(partnerRoleLabel(UserRole.barberman), 'Kapster');
      expect(profile.tenantName, 'Febrian Barbershop');
      expect(profile.tenantIsActive, isTrue);
    });
  });

  group('extractAccountAvatarStoragePath', () {
    test('accepts strictly self avatars/<uid>/ paths and rejects cross-user, traversal, and malformed percent', () {
      const valid = 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/avatar_1.png';
      expect(extractAccountAvatarStoragePath(valid, _uid), 'avatars/$_uid/avatar_1.png');
      expect(extractAccountAvatarStoragePath(valid, _uid.toUpperCase()), 'avatars/$_uid/avatar_1.png');

      const otherUser = 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_otherUid/avatar_1.png';
      expect(extractAccountAvatarStoragePath(otherUser, _uid), isNull);

      const tenantStore = 'https://demo.supabase.co/storage/v1/object/public/public-media/$_uid/store/a.png';
      expect(extractAccountAvatarStoragePath(tenantStore, _uid), isNull);

      const traversal = 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/../x.png';
      expect(extractAccountAvatarStoragePath(traversal, _uid), isNull);

      const badPercent = 'https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/a%ZZ.png';
      expect(extractAccountAvatarStoragePath(badPercent, _uid), isNull);

      expect(extractAccountAvatarStoragePath('https://evil.example.test/avatars/$_uid/a.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath('http://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/a.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath('https://evil.example.test/x/storage/v1/object/public/public-media/avatars/$_uid/a.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath('https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/sub/a.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath('https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/%252e%252e.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath('https://demo.supabase.co/storage/v1/object/public/public-media/avatars/$_uid/a%5cb.png', _uid), isNull);
      expect(extractAccountAvatarStoragePath(valid, 'not-a-uuid'), isNull);
    });
  });

  group('PartnerAccountFailure.fromError', () {
    test('maps SQL, Auth, and Storage errors including non-signout 403', () {
      final storage403 = PartnerAccountFailure.fromError(
        const StorageException('row-level security', statusCode: '403'),
      );
      expect(storage403.code, 'storage_forbidden');
      expect(storage403.isAuthBlocked, isFalse);
      expect(storage403.isDeterministicRejection, isTrue);

      final tooLarge = PartnerAccountFailure.fromError(
        const StorageException('Payload too large', statusCode: '413'),
      );
      expect(tooLarge.code, 'file_too_large');
      expect(tooLarge.isDeterministicRejection, isTrue);

      expect(
        PartnerAccountFailure.fromError(const AuthException('expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerAccountFailure.fromError(
          const StorageException('unauthorized', statusCode: '401'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerAccountFailure.fromError(
          const PostgrestException(message: 'account_suspended'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerAccountFailure.fromError(
          const PostgrestException(message: 'denied', code: '42501'),
        ).isAuthBlocked,
        isTrue,
      );
      for (final code in const ['invalid_full_name', 'invalid_phone', 'invalid_media_url']) {
        final f = PartnerAccountFailure.fromError(PostgrestException(message: code));
        expect(f.code, code);
        expect(f.isDeterministicRejection, isTrue);
        expect(f.isAuthBlocked, isFalse);
      }
      expect(
        PartnerAccountFailure.fromError(StateError('socket timeout')).isDeterministicRejection,
        isFalse,
      );
    });
  });
}
