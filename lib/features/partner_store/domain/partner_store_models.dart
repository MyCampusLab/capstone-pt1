import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) {
    final asInt = int.tryParse(raw.trim());
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(raw.trim());
    if (asDouble != null && asDouble.isFinite) return asDouble.round();
  }
  return fallback;
}

double _parseDouble(Object? raw, {double fallback = 0}) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

String _parseString(Object? raw, {String fallback = ''}) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

String? _parseNullableString(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is DateTime) return raw.toUtc();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
  return null;
}

String _formatHm(String rawTime, {String fallback = '09:00'}) {
  final parts = rawTime.trim().split(':');
  if (parts.length < 2) return fallback;
  final hh = int.tryParse(parts[0]);
  final mm = int.tryParse(parts[1]);
  if (hh == null || mm == null || hh < 0 || hh > 23 || mm < 0 || mm > 59) return fallback;
  return '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
}

final RegExp _malformedPercentRegex = RegExp('%(?![0-9A-Fa-f]{2})');

String? extractStorePublicMediaPath(String? publicUrl, String tenantId) {
  final rawUrl = publicUrl?.trim() ?? '';
  final cleanTenant = tenantId.trim().toLowerCase();
  if (rawUrl.isEmpty || !isValidUuid(cleanTenant) || _malformedPercentRegex.hasMatch(rawUrl)) {
    return null;
  }
  final uri = Uri.tryParse(rawUrl);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return null;
  const marker = '/storage/v1/object/public/public-media/';
  final idx = uri.path.indexOf(marker);
  if (idx < 0) return null;
  String extracted;
  try {
    extracted = Uri.decodeComponent(uri.path.substring(idx + marker.length)).trim();
  } on Object {
    return null;
  }
  if (extracted.isEmpty ||
      extracted.contains('..') ||
      extracted.contains(r'\') ||
      extracted.startsWith('/') ||
      !extracted.startsWith('$cleanTenant/store/')) {
    return null;
  }
  return extracted;
}

const List<String> kDefaultAllowedAppSources = [
  'QRIS',
  'DANA',
  'OVO',
  'GoPay',
  'ShopeePay',
  'BCA',
  'BRI',
  'Mandiri',
  'BNI',
  'BSI',
  'SeaBank',
  'Jago',
];

const List<String> kPresetStoreFacilities = [
  'AC',
  'Wi-Fi',
  'Parkir Luas',
  'Ruang Tunggu',
  'Kursi Keramas',
  'Musik',
  'Kopi / Minuman',
  'Mushola',
];

@immutable
class PartnerTenantSettings {
  const PartnerTenantSettings({
    required this.id,
    required this.slug,
    required this.name,
    required this.ownerName,
    required this.address,
    required this.phone,
    required this.openTime,
    required this.closeTime,
    required this.chairsCount,
    required this.washChairsCount,
    required this.hasCashierDesk,
    required this.barberSelectionFee,
    required this.isOpen,
    required this.isActive,
    this.googleMapsUrl,
    this.instagramHandle,
    this.socialLinks = const {},
    this.facilities = const [],
    this.avatarUrl,
    this.coverUrl,
    this.defaultOffDay,
    this.qrisRawPayload,
    this.bankAccountInfo,
    this.webhookSecret,
    this.allowedAppSources = kDefaultAllowedAppSources,
    this.allowPayAtShop = false,
    this.updatedAt,
    this.isRealtimeConnected = false,
  });

  factory PartnerTenantSettings.fromMap(Map<String, dynamic> map) {
    final rawSocial = map['social_links'];
    final social = <String, String>{};
    if (rawSocial is Map) {
      for (final entry in rawSocial.entries) {
        final k = entry.key.toString().trim().toLowerCase();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) social[k] = v;
      }
    }

    final rawFac = map['facilities'];
    final facilities = <String>[];
    if (rawFac is List) {
      for (final item in rawFac) {
        final clean = item?.toString().trim() ?? '';
        if (clean.isNotEmpty) facilities.add(clean);
      }
    }

    final rawSources = map['allowed_app_sources'];
    final sources = <String>[];
    if (rawSources is List) {
      for (final item in rawSources) {
        final clean = item?.toString().trim() ?? '';
        if (clean.isNotEmpty) sources.add(clean);
      }
    }

    final rawBank = map['bank_account_info'];
    final parsedBank = rawBank == null ? null : BankAccountInfo.fromMap(rawBank);

    return PartnerTenantSettings(
      id: _parseString(map['id']),
      slug: _parseString(map['slug']),
      name: _parseString(map['name'], fallback: 'Barbershop'),
      ownerName: _parseString(map['owner_name']),
      address: _parseString(map['address']),
      phone: _parseString(map['phone']),
      googleMapsUrl: _parseNullableString(map['google_maps_url']),
      instagramHandle: _parseNullableString(map['instagram_handle']),
      socialLinks: Map<String, String>.unmodifiable(social),
      facilities: List<String>.unmodifiable(facilities),
      avatarUrl: _parseNullableString(map['avatar_url']),
      coverUrl: _parseNullableString(map['cover_url']),
      openTime: _formatHm(_parseString(map['open_time'], fallback: '09:00')),
      closeTime: _formatHm(_parseString(map['close_time'], fallback: '21:00'), fallback: '21:00'),
      chairsCount: _parseInt(map['chairs_count'], fallback: 2),
      washChairsCount: _parseInt(map['wash_chairs_count'], fallback: 1),
      hasCashierDesk: map['has_cashier_desk'] == true,
      defaultOffDay: _parseNullableString(map['default_off_day'])?.toLowerCase(),
      barberSelectionFee: _parseDouble(map['barber_selection_fee']),
      qrisRawPayload: _parseNullableString(map['qris_raw_payload']),
      bankAccountInfo: parsedBank != null && parsedBank.isComplete ? parsedBank : null,
      isOpen: map['is_open'] == true,
      isActive: map['is_active'] == true,
      webhookSecret: _parseNullableString(map['webhook_secret']),
      allowedAppSources: List<String>.unmodifiable(
        sources.isEmpty ? kDefaultAllowedAppSources : sources,
      ),
      allowPayAtShop: map['allow_pay_at_shop'] == true,
      updatedAt: _parseDateTime(map['updated_at']),
    );
  }

  final String id;
  final String slug;
  final String name;
  final String ownerName;
  final String address;
  final String phone;
  final String? googleMapsUrl;
  final String? instagramHandle;
  final Map<String, String> socialLinks;
  final List<String> facilities;
  final String? avatarUrl;
  final String? coverUrl;
  final String openTime;
  final String closeTime;
  final int chairsCount;
  final int washChairsCount;
  final bool hasCashierDesk;
  final String? defaultOffDay;
  final double barberSelectionFee;
  final String? qrisRawPayload;
  final BankAccountInfo? bankAccountInfo;
  final bool isOpen;
  final bool isActive;
  final String? webhookSecret;
  final List<String> allowedAppSources;
  final bool allowPayAtShop;
  final DateTime? updatedAt;
  final bool isRealtimeConnected;

  StaticQrisValidationResult? get qrisValidation {
    final raw = qrisRawPayload;
    if (raw == null || raw.trim().isEmpty) return null;
    return validateStaticQris(raw);
  }

  bool get hasValidStaticQris => qrisValidation?.isValid ?? false;

  PartnerTenantSettings copyWith({
    bool? isRealtimeConnected,
    String? webhookSecret,
  }) =>
      PartnerTenantSettings(
        id: id,
        slug: slug,
        name: name,
        ownerName: ownerName,
        address: address,
        phone: phone,
        googleMapsUrl: googleMapsUrl,
        instagramHandle: instagramHandle,
        socialLinks: socialLinks,
        facilities: facilities,
        avatarUrl: avatarUrl,
        coverUrl: coverUrl,
        openTime: openTime,
        closeTime: closeTime,
        chairsCount: chairsCount,
        washChairsCount: washChairsCount,
        hasCashierDesk: hasCashierDesk,
        defaultOffDay: defaultOffDay,
        barberSelectionFee: barberSelectionFee,
        qrisRawPayload: qrisRawPayload,
        bankAccountInfo: bankAccountInfo,
        isOpen: isOpen,
        isActive: isActive,
        webhookSecret: webhookSecret ?? this.webhookSecret,
        allowedAppSources: allowedAppSources,
        allowPayAtShop: allowPayAtShop,
        updatedAt: updatedAt,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerGalleryPhotoItem {
  const PartnerGalleryPhotoItem({
    required this.id,
    required this.tenantId,
    required this.storagePath,
    required this.imageUrl,
    required this.sortOrder,
    this.caption,
    this.createdAt,
  });

  factory PartnerGalleryPhotoItem.fromMap(
    Map<String, dynamic> map, {
    required String Function(String path) resolvePublicUrl,
  }) {
    final path = _parseString(map['storage_path']);
    return PartnerGalleryPhotoItem(
      id: _parseString(map['id']),
      tenantId: _parseString(map['tenant_id']),
      storagePath: path,
      imageUrl: path.isEmpty ? '' : resolvePublicUrl(path),
      caption: _parseNullableString(map['caption']),
      sortOrder: _parseInt(map['sort_order']),
      createdAt: _parseDateTime(map['created_at']),
    );
  }

  final String id;
  final String tenantId;
  final String storagePath;
  final String imageUrl;
  final String? caption;
  final int sortOrder;
  final DateTime? createdAt;
}

@immutable
class PartnerGalleryBoard {
  const PartnerGalleryBoard({
    required this.tenantIsActive,
    required this.maxPhotos,
    required this.photos,
    this.isRealtimeConnected = false,
  });

  factory PartnerGalleryBoard.fromMap(
    Map<String, dynamic> map, {
    required String Function(String path) resolvePublicUrl,
  }) {
    final raw = map['photos'];
    final list = <PartnerGalleryPhotoItem>[];
    if (raw is List) {
      for (final row in raw) {
        if (row is Map<String, dynamic>) {
          list.add(PartnerGalleryPhotoItem.fromMap(row, resolvePublicUrl: resolvePublicUrl));
        } else if (row is Map) {
          list.add(
            PartnerGalleryPhotoItem.fromMap(
              Map<String, dynamic>.from(row),
              resolvePublicUrl: resolvePublicUrl,
            ),
          );
        }
      }
    }
    return PartnerGalleryBoard(
      tenantIsActive: map['tenant_is_active'] == true,
      maxPhotos: _parseInt(map['max_photos'], fallback: 30),
      photos: List<PartnerGalleryPhotoItem>.unmodifiable(list),
    );
  }

  final bool tenantIsActive;
  final int maxPhotos;
  final List<PartnerGalleryPhotoItem> photos;
  final bool isRealtimeConnected;

  bool get canAddMore => photos.length < maxPhotos;
  int get remainingSlots => (maxPhotos - photos.length).clamp(0, maxPhotos);

  int get nextSuggestedSortOrder {
    var maxOrder = 0;
    for (final p in photos) {
      if (p.sortOrder > maxOrder) maxOrder = p.sortOrder;
    }
    return maxOrder < 9999 ? maxOrder + 1 : 9999;
  }

  PartnerGalleryBoard copyWith({bool? isRealtimeConnected}) => PartnerGalleryBoard(
        tenantIsActive: tenantIsActive,
        maxPhotos: maxPhotos,
        photos: photos,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerStoreFailure implements Exception {
  const PartnerStoreFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerStoreFailure.invalidTenantId() => const PartnerStoreFailure(
        code: 'invalid_tenant_id',
        message: 'Akun pemilik belum terhubung ke toko yang valid.',
        isAuthBlocked: true,
      );

  factory PartnerStoreFailure.fromError(Object error) {
    if (error is PartnerStoreFailure) return error;
    if (error is AuthException) {
      return const PartnerStoreFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      final status = error.statusCode ?? '';
      if (status == '413' || msg.contains('size') || msg.contains('large') || msg.contains('413')) {
        return const PartnerStoreFailure(
          code: 'file_too_large',
          message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
        );
      }
      if (status == '401' || msg.contains('unauthorized') || msg.contains('jwt expired')) {
        return const PartnerStoreFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (status == '403' ||
          msg.contains('forbidden') ||
          msg.contains('row-level security') ||
          msg.contains('403')) {
        // Storage RLS also returns 403 when tenants.is_active is false, so avoid forcing sign-out.
        return const PartnerStoreFailure(
          code: 'storage_forbidden',
          message: 'Akses media toko ditolak. Pastikan toko masih aktif dan sesi Anda valid.',
        );
      }
      return const PartnerStoreFailure(
        code: 'upload_failed',
        message: 'Gagal mengunggah foto. Periksa koneksi internet lalu coba lagi.',
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerStoreFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerStoreFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_tenant_access')) {
        return const PartnerStoreFailure(
          code: 'forbidden_tenant_access',
          message: 'Menu ini khusus Pemilik Toko yang aktif.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const PartnerStoreFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan oleh pengelola platform.',
        );
      }
      if (raw.contains('subscription_readonly')) {
        return const PartnerStoreFailure(
          code: 'subscription_readonly',
          message: 'Langganan toko sedang dalam mode baca saja. Perpanjang langganan untuk mengubah data.',
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const PartnerStoreFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
        );
      }
      if (raw.contains('invalid_tenant_id')) return PartnerStoreFailure.invalidTenantId();
      if (raw.contains('invalid_webhook_secret')) {
        return const PartnerStoreFailure(
          code: 'invalid_webhook_secret',
          message: 'Secret webhook tidak memenuhi standar keamanan (min. 32 karakter acak).',
        );
      }
      if (raw.contains('invalid_tenant_qris')) {
        return const PartnerStoreFailure(
          code: 'invalid_tenant_qris',
          message: 'Payload QRIS statis EMVCo tidak valid. Periksa kode QRIS atau scan ulang.',
        );
      }
      if (raw.contains('invalid_operating_hours')) {
        return const PartnerStoreFailure(
          code: 'invalid_operating_hours',
          message: 'Jam tutup harus lebih akhir dari jam buka.',
        );
      }
      if (raw.contains('invalid_maps_url')) {
        return const PartnerStoreFailure(
          code: 'invalid_maps_url',
          message: 'Tautan Google Maps harus URL HTTPS resmi Google Maps.',
        );
      }
      if (raw.contains('invalid_instagram_handle')) {
        return const PartnerStoreFailure(
          code: 'invalid_instagram_handle',
          message: 'Username Instagram hanya boleh huruf, angka, titik, dan garis bawah.',
        );
      }
      if (raw.contains('invalid_social_link')) {
        return const PartnerStoreFailure(
          code: 'invalid_social_link',
          message: 'Tautan media sosial harus URL HTTPS resmi yang valid.',
        );
      }
      if (raw.contains('invalid_bank_info')) {
        return const PartnerStoreFailure(
          code: 'invalid_bank_info',
          message: 'Lengkapi nama bank (min. 2 karakter) dan nomor rekening yang valid.',
        );
      }
      if (raw.contains('invalid_media_url')) {
        return const PartnerStoreFailure(
          code: 'invalid_media_url',
          message: 'URL foto toko harus menggunakan HTTPS yang valid.',
        );
      }
      if (raw.contains('invalid_weekday')) {
        return const PartnerStoreFailure(
          code: 'invalid_weekday',
          message: 'Pilihan hari libur rutin tidak valid.',
        );
      }
      if (raw.contains('invalid_gallery_path')) {
        return const PartnerStoreFailure(
          code: 'invalid_gallery_path',
          message: 'Path file galeri tidak valid. Silakan unggah ulang foto.',
        );
      }
      if (raw.contains('gallery_limit_reached')) {
        return const PartnerStoreFailure(
          code: 'gallery_limit_reached',
          message: 'Batas maksimal 30 foto galeri tercapai. Hapus foto lama terlebih dahulu.',
        );
      }
      if (raw.contains('gallery_photo_not_found')) {
        return const PartnerStoreFailure(
          code: 'gallery_photo_not_found',
          message: 'Foto galeri tidak ditemukan atau sudah dihapus.',
        );
      }
      if (raw.contains('invalid_sort_order')) {
        return const PartnerStoreFailure(
          code: 'invalid_sort_order',
          message: 'Urutan foto harus angka 0 sampai 9999.',
        );
      }
      if (raw.contains('invalid_tenant_name') ||
          raw.contains('invalid_owner_name') ||
          raw.contains('invalid_address') ||
          raw.contains('invalid_phone') ||
          raw.contains('invalid_input')) {
        return const PartnerStoreFailure(
          code: 'invalid_input',
          message: 'Periksa kembali data toko, nomor telepon, dan angka kapasitas kursi.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerStoreFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengubah pengaturan toko ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerStoreFailure(
      code: 'store_operation_failed',
      message: 'Gagal memproses data toko. Periksa koneksi internet lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  /// True only for deterministic rejections where Postgres could not have committed.
  bool get isDeterministicRejection => const {
        'account_suspended',
        'unauthenticated',
        'forbidden_tenant_access',
        'tenant_inactive',
        'tenant_not_found',
        'invalid_tenant_id',
        'invalid_webhook_secret',
        'invalid_tenant_qris',
        'storage_forbidden',
        'invalid_operating_hours',
        'invalid_maps_url',
        'invalid_instagram_handle',
        'invalid_social_link',
        'invalid_bank_info',
        'invalid_media_url',
        'invalid_weekday',
        'invalid_gallery_path',
        'gallery_limit_reached',
        'gallery_photo_not_found',
        'invalid_sort_order',
        'invalid_input',
        'file_too_large',
        'unsupported_format',
      }.contains(code);

  @override
  String toString() => 'PartnerStoreFailure($code): $message';
}
