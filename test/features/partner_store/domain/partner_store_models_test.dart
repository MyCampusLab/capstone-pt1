import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException, StorageException;

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _otherTenantId = '11111111-1111-4111-8111-111111111199';

String _sampleValidQris() {
  const body = '00020101021126180014ID.CO.QRIS.WWW5204723053033605802ID5907Febrian6005Tegal6304';
  return '$body${computeCrc16CcittUtf8(body)}';
}

void main() {
  group('PartnerTenantSettings.fromMap', () {
    test('parses complete payload with normalized times, social links, and bank info', () {
      final settings = PartnerTenantSettings.fromMap({
        'id': _tenantId,
        'slug': 'febrian-tegal',
        'name': 'Febrian Barbershop',
        'owner_name': 'Hanifan',
        'address': 'Jl. Kapten Ismail No. 12, Tegal',
        'phone': '081234567890',
        'google_maps_url': 'https://maps.app.goo.gl/sample',
        'instagram_handle': '@febrianbarber',
        'social_links': const {
          'Instagram': 'https://instagram.com/febrianbarber',
          'empty': '   ',
        },
        'facilities': const ['AC', 'Wi-Fi', '  '],
        'avatar_url': 'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/avatar.png',
        'cover_url': 'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/cover.png',
        'open_time': '9:5:00',
        'close_time': '21:30:00',
        'chairs_count': '4',
        'wash_chairs_count': 2,
        'has_cashier_desk': true,
        'default_off_day': 'MONDAY',
        'barber_selection_fee': '5000',
        'qris_raw_payload': _sampleValidQris(),
        'bank_account_info': const {
          'bank_name': 'BCA',
          'account_number': '1234567890',
          'account_holder': 'Hanifan',
        },
        'is_open': true,
        'is_active': true,
        'webhook_secret': 'whsec-demo-placeholder',
        'allowed_app_sources': const ['QRIS', 'DANA'],
        'updated_at': '2026-12-20T08:00:00Z',
      });

      expect(settings.id, _tenantId);
      expect(settings.openTime, '09:05');
      expect(settings.closeTime, '21:30');
      expect(settings.chairsCount, 4);
      expect(settings.washChairsCount, 2);
      expect(settings.hasCashierDesk, isTrue);
      expect(settings.defaultOffDay, 'monday');
      expect(settings.barberSelectionFee, 5000);
      expect(settings.socialLinks, {'instagram': 'https://instagram.com/febrianbarber'});
      expect(settings.facilities, ['AC', 'Wi-Fi']);
      expect(settings.allowedAppSources, ['QRIS', 'DANA']);
      expect(settings.bankAccountInfo?.bankName, 'BCA');
      expect(settings.hasValidStaticQris, isTrue);
    });

    test('falls back safely when optional fields are missing or malformed', () {
      final settings = PartnerTenantSettings.fromMap(const {
        'id': _tenantId,
        'slug': 'febrian-tegal',
        'open_time': '99:99',
        'close_time': 'bad',
        'allowed_app_sources': <String>[],
        'bank_account_info': {'bank_name': 'B'},
      });

      expect(settings.name, 'Barbershop');
      expect(settings.openTime, '09:00');
      expect(settings.closeTime, '21:00');
      expect(settings.allowedAppSources, kDefaultAllowedAppSources);
      expect(settings.bankAccountInfo, isNull);
      expect(settings.hasValidStaticQris, isFalse);
    });

    test('preserves fractional fee and custom lowercase allowed_app_sources', () {
      final settings = PartnerTenantSettings.fromMap(const {
        'id': _tenantId,
        'slug': 'febrian-tegal',
        'barber_selection_fee': '2500.5',
        'allowed_app_sources': ['gopay', 'LinkAja'],
      });
      expect(settings.barberSelectionFee, 2500.5);
      expect(settings.allowedAppSources, ['gopay', 'LinkAja']);
    });
  });

  group('PartnerGalleryBoard.fromMap', () {
    test('clamps nextSuggestedSortOrder at 9999', () {
      final board = PartnerGalleryBoard.fromMap(
        const {
          'tenant_is_active': true,
          'max_photos': 30,
          'photos': [
            {
              'id': '22222222-2222-4222-8222-222222220099',
              'tenant_id': _tenantId,
              'storage_path': '$_tenantId/gallery/top.jpg',
              'sort_order': 9999,
            },
          ],
        },
        resolvePublicUrl: (path) => 'https://cdn.example.test/$path',
      );
      expect(board.nextSuggestedSortOrder, 9999);
    });
    test('resolves public URLs, quota helpers, and next sort order', () {
      final board = PartnerGalleryBoard.fromMap(
        const {
          'tenant_is_active': true,
          'max_photos': 3,
          'photos': [
            {
              'id': '22222222-2222-4222-8222-222222220001',
              'tenant_id': _tenantId,
              'storage_path': '$_tenantId/gallery/a.jpg',
              'caption': 'Fade',
              'sort_order': 2,
            },
            {
              'id': '22222222-2222-4222-8222-222222220002',
              'tenant_id': _tenantId,
              'storage_path': '$_tenantId/gallery/b.png',
              'sort_order': 5,
            },
          ],
        },
        resolvePublicUrl: (path) => 'https://cdn.example.test/$path',
      );

      expect(board.tenantIsActive, isTrue);
      expect(board.canAddMore, isTrue);
      expect(board.remainingSlots, 1);
      expect(board.nextSuggestedSortOrder, 6);
      expect(board.photos.first.imageUrl, 'https://cdn.example.test/$_tenantId/gallery/a.jpg');
      expect(board.photos.last.caption, isNull);
    });
  });

  group('extractStorePublicMediaPath', () {
    test('accepts same-tenant /store/ URL and rejects cross-tenant, malformed percent, and external URLs', () {
      const validUrl =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/avatar_1.png';
      expect(extractStorePublicMediaPath(validUrl, _tenantId), '$_tenantId/store/avatar_1.png');

      const wrongTenantUrl =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_otherTenantId/store/avatar_1.png';
      expect(extractStorePublicMediaPath(wrongTenantUrl, _tenantId), isNull);

      const galleryUrl =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/gallery/photo.png';
      expect(extractStorePublicMediaPath(galleryUrl, _tenantId), isNull);

      const traversalUrl =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/../secret.png';
      expect(extractStorePublicMediaPath(traversalUrl, _tenantId), isNull);

      const malformedPercent =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/bad%ZZ.png';
      expect(extractStorePublicMediaPath(malformedPercent, _tenantId), isNull);

      expect(extractStorePublicMediaPath('https://evil.example.test/$_tenantId/store/a.png', _tenantId), isNull);
      expect(extractStorePublicMediaPath(validUrl, 'not-a-uuid'), isNull);
      expect(extractStorePublicMediaPath(validUrl, _tenantId.toUpperCase()), '$_tenantId/store/avatar_1.png');
      const encodedDot =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/%2e%2e/x.png';
      expect(extractStorePublicMediaPath(encodedDot, _tenantId), isNull);
      const encodedSlash =
          'https://demo.supabase.co/storage/v1/object/public/public-media/$_tenantId/store/a%5cb.png';
      expect(extractStorePublicMediaPath(encodedSlash, _tenantId), isNull);
    });
  });

  group('PartnerStoreFailure', () {
    test('maps deterministic Postgrest, Storage, and Auth errors cleanly', () {
      final qrisErr = PartnerStoreFailure.fromError(
        const PostgrestException(message: 'invalid_tenant_qris'),
      );
      expect(qrisErr.code, 'invalid_tenant_qris');
      expect(qrisErr.isDeterministicRejection, isTrue);
      expect(qrisErr.isAuthBlocked, isFalse);

      final galleryLimit = PartnerStoreFailure.fromError(
        const PostgrestException(message: 'gallery_limit_reached'),
      );
      expect(galleryLimit.code, 'gallery_limit_reached');
      expect(galleryLimit.isDeterministicRejection, isTrue);

      final rlsErr = PartnerStoreFailure.fromError(
        const PostgrestException(message: 'permission denied', code: '42501'),
      );
      expect(rlsErr.isAuthBlocked, isTrue);
      expect(rlsErr.isDeterministicRejection, isTrue);

      final storageTooLarge = PartnerStoreFailure.fromError(
        const StorageException('Payload too large', statusCode: '413'),
      );
      expect(storageTooLarge.code, 'file_too_large');
      expect(storageTooLarge.isDeterministicRejection, isTrue);

      final authErr = PartnerStoreFailure.fromError(const AuthException('expired'));
      expect(authErr.code, 'unauthenticated');
      expect(authErr.isAuthBlocked, isTrue);
      expect(authErr.isDeterministicRejection, isTrue);

      // Inactive tenant Storage RLS also returns 403 -> must NOT force sign-out (M7).
      final storage403 = PartnerStoreFailure.fromError(
        const StorageException('row-level security violation', statusCode: '403'),
      );
      expect(storage403.code, 'storage_forbidden');
      expect(storage403.isAuthBlocked, isFalse);
      expect(storage403.isDeterministicRejection, isTrue);

      for (final pgErr in const [
        ('tenant_inactive', false),
        ('account_suspended', true),
        ('forbidden_tenant_access', true),
        ('invalid_webhook_secret', false),
        ('invalid_maps_url', false),
        ('invalid_social_link', false),
        ('invalid_instagram_handle', false),
        ('invalid_bank_info', false),
        ('invalid_operating_hours', false),
        ('invalid_gallery_path', false),
        ('invalid_sort_order', false),
        ('gallery_photo_not_found', false),
      ]) {
        final mapped = PartnerStoreFailure.fromError(PostgrestException(message: pgErr.$1));
        expect(mapped.code, pgErr.$1);
        expect(mapped.isAuthBlocked, pgErr.$2);
        expect(mapped.isDeterministicRejection, isTrue);
      }
    });

    test('treats unknown/network errors as non-deterministic so uploads are not deleted prematurely', () {
      final timeoutErr = PartnerStoreFailure.fromError(StateError('socket timeout'));
      expect(timeoutErr.code, 'store_operation_failed');
      expect(timeoutErr.isDeterministicRejection, isFalse);

      final storageErr = PartnerStoreFailure.fromError(const StorageException('connection reset'));
      expect(storageErr.code, 'upload_failed');
      expect(storageErr.isDeterministicRejection, isFalse);
    });
  });
}
