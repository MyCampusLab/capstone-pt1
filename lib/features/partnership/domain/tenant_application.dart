import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum TenantPackageCode {
  freePartner('free_partner', 'Mitra UMKM Gratis', 0, 'Cocok untuk uji coba & riset mitra awal'),
  monthly('monthly', 'Paket Bulanan', 99000, 'Fleksibel per bulan untuk toko berkembang'),
  yearly('yearly', 'Paket Tahunan', 990000, 'Hemat 2 bulan langganan per tahun');

  const TenantPackageCode(this.wireValue, this.label, this.priceIdr, this.subtitle);

  final String wireValue;
  final String label;
  final double priceIdr;
  final String subtitle;

  static TenantPackageCode fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'monthly' => TenantPackageCode.monthly,
      'yearly' => TenantPackageCode.yearly,
      _ => TenantPackageCode.freePartner,
    };
  }
}

enum TenantApplicationStatus {
  pending('Menunggu Tinjauan'),
  approved('Disetujui'),
  rejected('Ditolak'),
  cancelled('Dibatalkan');

  const TenantApplicationStatus(this.label);
  final String label;

  static TenantApplicationStatus fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'approved' => TenantApplicationStatus.approved,
      'rejected' => TenantApplicationStatus.rejected,
      'cancelled' => TenantApplicationStatus.cancelled,
      _ => TenantApplicationStatus.pending,
    };
  }
}

@immutable
class PickedKycDocument {
  const PickedKycDocument({
    required this.bytes,
    required this.fileName,
    required this.extension,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String extension;
  final String mimeType;

  String get sizeLabelKb {
    final kb = bytes.length / 1024;
    if (kb < 1) return '1 KB';
    return '~${kb.round()} KB';
  }
}

@immutable
class TenantApplication {
  const TenantApplication({
    required this.id,
    required this.applicantUserId,
    required this.businessName,
    required this.ownerName,
    required this.ownerEmail,
    required this.ownerPhone,
    required this.address,
    required this.packageCode,
    required this.packagePrice,
    required this.status,
    required this.createdAt,
    this.legalName,
    this.taxId,
    this.businessDocPath,
    this.taxDocPath,
    this.reviewNote,
    this.reviewedAt,
    this.approvedTenantId,
  });

  factory TenantApplication.fromMap(Map<String, dynamic> map) => TenantApplication(
        id: map['id']?.toString() ?? '',
        applicantUserId: map['applicant_user_id']?.toString() ?? '',
        businessName: _clean(map['business_name']) ?? 'Calon Mitra',
        legalName: _clean(map['legal_name']),
        ownerName: _clean(map['owner_name']) ?? '-',
        ownerEmail: _clean(map['owner_email']) ?? '-',
        ownerPhone: _clean(map['owner_phone']) ?? '-',
        address: _clean(map['address']) ?? '-',
        taxId: _clean(map['tax_id']),
        businessDocPath: _clean(map['business_doc_path']),
        taxDocPath: _clean(map['tax_doc_path']),
        packageCode: TenantPackageCode.fromRaw(map['package_code']?.toString()),
        packagePrice: _toDouble(map['package_price']),
        status: TenantApplicationStatus.fromRaw(map['status']?.toString()),
        reviewNote: _clean(map['review_note']),
        reviewedAt: DateTime.tryParse(map['reviewed_at']?.toString() ?? '')?.toUtc(),
        approvedTenantId: _clean(map['approved_tenant_id']),
        createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  final String id;
  final String applicantUserId;
  final String businessName;
  final String? legalName;
  final String ownerName;
  final String ownerEmail;
  final String ownerPhone;
  final String address;
  final String? taxId;
  final String? businessDocPath;
  final String? taxDocPath;
  final TenantPackageCode packageCode;
  final double packagePrice;
  final TenantApplicationStatus status;
  final String? reviewNote;
  final DateTime? reviewedAt;
  final String? approvedTenantId;
  final DateTime createdAt;

  bool get canCancel => status == TenantApplicationStatus.pending;

  static String? _clean(Object? value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static double _toDouble(Object? value) {
    if (value is num && value.isFinite) return value.toDouble();
    if (value is String) return double.tryParse(value.trim()) ?? 0;
    return 0;
  }
}

@immutable
class TenantApplicationRequest {
  const TenantApplicationRequest({
    required this.businessName,
    required this.ownerName,
    required this.ownerEmail,
    required this.ownerPhone,
    required this.address,
    required this.packageCode,
    this.legalName,
    this.taxId,
    this.businessDoc,
    this.taxDoc,
  });

  final String businessName;
  final String? legalName;
  final String ownerName;
  final String ownerEmail;
  final String ownerPhone;
  final String address;
  final String? taxId;
  final TenantPackageCode packageCode;
  final PickedKycDocument? businessDoc;
  final PickedKycDocument? taxDoc;
}

class PartnershipFailure implements Exception {
  const PartnershipFailure({required this.code, required this.message});

  factory PartnershipFailure.fromCode(String rawCode) {
    return switch (rawCode.trim().toLowerCase()) {
      'unauthenticated' => const PartnershipFailure(
          code: 'unauthenticated',
          message: 'Sesi kamu telah berakhir. Silakan masuk kembali.',
        ),
      'account_suspended' => const PartnershipFailure(
          code: 'account_suspended',
          message: 'Akun kamu sedang dinonaktifkan sementara.',
        ),
      'invalid_kyc_doc_path' => const PartnershipFailure(
          code: 'invalid_kyc_doc_path',
          message: 'Path dokumen tidak valid. Pilih ulang file PDF/gambar lalu coba lagi.',
        ),
      'file_too_large' => const PartnershipFailure(
          code: 'file_too_large',
          message: 'Ukuran dokumen maksimal 1 MB.',
        ),
      'unsupported_format' => const PartnershipFailure(
          code: 'unsupported_format',
          message: 'Format dokumen tidak didukung. Gunakan PDF, JPEG, PNG, atau WebP.',
        ),
      'application_update_forbidden' || 'application_fields_immutable' => const PartnershipFailure(
          code: 'application_update_forbidden',
          message: 'Pengajuan sudah diproses dan tidak dapat diubah lagi.',
        ),
      'network_error' => const PartnershipFailure(
          code: 'network_error',
          message: 'Koneksi internet bermasalah. Periksa jaringan lalu coba lagi.',
        ),
      _ => const PartnershipFailure(
          code: 'partnership_error',
          message: 'Gagal memproses pengajuan kemitraan. Silakan coba lagi.',
        ),
    };
  }

  factory PartnershipFailure.fromError(Object error) {
    if (error is PartnershipFailure) return error;
    if (error is PostgrestException) {
      final msg = '${error.message} ${error.code ?? ''}'.toLowerCase();
      for (final code in _knownCodes) {
        if (msg.contains(code)) return PartnershipFailure.fromCode(code);
      }
      if (error.code == '42501') return PartnershipFailure.fromCode('application_update_forbidden');
      return PartnershipFailure.fromCode('partnership_error');
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('size') || msg.contains('413')) {
        return PartnershipFailure.fromCode('file_too_large');
      }
      return PartnershipFailure.fromCode('partnership_error');
    }
    if (error is AuthException) return PartnershipFailure.fromCode('unauthenticated');
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('network') ||
        text.contains('timeout') ||
        text.contains('failed host lookup')) {
      return PartnershipFailure.fromCode('network_error');
    }
    return PartnershipFailure.fromCode('partnership_error');
  }

  static const List<String> _knownCodes = [
    'account_suspended',
    'invalid_kyc_doc_path',
    'application_update_forbidden',
    'application_fields_immutable',
    'unauthenticated',
  ];

  final String code;
  final String message;

  @override
  String toString() => 'PartnershipFailure($code): $message';
}
