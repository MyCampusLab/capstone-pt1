import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/features/notifications/domain/app_notification.dart';
import 'package:geges_smartbarber/features/partnership/data/kyc_document_picker_service.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';
import 'package:geges_smartbarber/features/profile/domain/profile_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AppNotification', () {
    test('resolves deepLinkPath for tenant and booking notifications safely', () {
      const resId = '44444444-4444-4444-8444-444444444401';
      final queueNotif = AppNotification(
        id: 'n-1',
        userId: 'u-1',
        category: NotificationCategory.queue,
        title: 'Giliran Anda',
        body: 'H-10 menit',
        isRead: false,
        createdAt: DateTime.utc(2026, 12, 20, 4),
        reservationId: resId,
      );
      expect(queueNotif.deepLinkPath, AppRoutes.bookingDetailPath(resId));

      final tenantNotif = AppNotification(
        id: 'n-2',
        userId: 'u-1',
        category: NotificationCategory.tenant,
        title: 'Mitra Disetujui',
        body: 'Selamat!',
        isRead: false,
        createdAt: DateTime.utc(2026, 12, 20, 4),
      );
      expect(tenantNotif.deepLinkPath, AppRoutes.specialOrders);

      final invalidNotif = AppNotification(
        id: 'n-3',
        userId: 'u-1',
        category: NotificationCategory.system,
        title: 'Info',
        body: 'Sistem',
        isRead: true,
        createdAt: DateTime.utc(2026, 12, 20, 4),
        reservationId: 'not-a-uuid',
      );
      expect(invalidNotif.deepLinkPath, isNull);
    });
  });

  group('resolveSupportWhatsAppUri', () {
    test('rejects blank and phishing hosts and normalizes digits to 62', () {
      expect(resolveSupportWhatsAppUri(''), isNull);
      expect(resolveSupportWhatsAppUri('https://evil.example/wa'), isNull);
      expect(
        resolveSupportWhatsAppUri('0812-3456-7890').toString(),
        'https://wa.me/6281234567890',
      );
      expect(
        resolveSupportWhatsAppUri('https://wa.me/6281234567890').toString(),
        'https://wa.me/6281234567890',
      );
    });
  });

  group('KYC document format detection & package pricing', () {
    test('detects PDF, JPEG, PNG, and WebP magic bytes and rejects invalid payloads', () {
      expect(
        DeviceKycDocumentPickerService.detectDocumentFormat(
          Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]),
        )?.mime,
        'application/pdf',
      );
      expect(
        DeviceKycDocumentPickerService.detectDocumentFormat(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
        )?.mime,
        'image/jpeg',
      );
      expect(
        DeviceKycDocumentPickerService.detectDocumentFormat(
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        )?.mime,
        'image/png',
      );
      expect(
        DeviceKycDocumentPickerService.detectDocumentFormat(
          Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
        )?.mime,
        'image/webp',
      );
      expect(
        DeviceKycDocumentPickerService.detectDocumentFormat(Uint8List.fromList([1, 2, 3, 4])),
        isNull,
      );
    });

    test('matches authoritative Migration 12 package pricing', () {
      expect(TenantPackageCode.freePartner.priceIdr, 0);
      expect(TenantPackageCode.monthly.priceIdr, 99000);
      expect(TenantPackageCode.yearly.priceIdr, 990000);
    });
  });

  group('ProfileFailure & PartnershipFailure', () {
    test('maps SQL & storage errors cleanly', () {
      expect(
        ProfileFailure.fromError(const StorageException('413 size')).code,
        'file_too_large',
      );
      expect(
        ProfileFailure.fromError(const PostgrestException(message: 'account_suspended', code: '42501')).code,
        'account_suspended',
      );
      expect(
        ProfileFailure.fromError(const PostgrestException(message: 'permission denied', code: '42501')).code,
        'forbidden',
      );
      expect(
        ProfileFailure.fromError(const PostgrestException(message: 'invalid_phone', code: '22023')).code,
        'invalid_phone',
      );
      expect(
        ProfileFailure.fromError(const PostgrestException(message: 'full_name check', code: '23514')).code,
        'invalid_name',
      );
      expect(
        ProfileFailure.fromCode('invalid_image_format').message,
        contains('JPG, PNG, atau WEBP'),
      );
      expect(
        PartnershipFailure.fromError(const PostgrestException(message: 'invalid_kyc_doc_path', code: '22023')).code,
        'invalid_kyc_doc_path',
      );
      expect(
        PartnershipFailure.fromError(const PostgrestException(message: 'application_fields_immutable', code: '42501')).code,
        'application_update_forbidden',
      );
    });
  });
}
