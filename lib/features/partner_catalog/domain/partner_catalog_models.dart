import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/app_status_badge.dart';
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

double? _parseNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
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

String complexityClassForScore(double score) {
  if (score <= 3.5) return 'ringan';
  if (score <= 6.5) return 'sedang';
  return 'rumit';
}

double defaultScoreForClass(String cls) => switch (cls.trim().toLowerCase()) {
      'ringan' => 2.5,
      'sedang' => 5.0,
      'rumit' => 8.5,
      _ => 2.5,
    };

final RegExp _malformedPercentRegex = RegExp('%(?![0-9A-Fa-f]{2})');

String? extractPublicMediaPath(String? publicUrl, String tenantId) {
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
      !extracted.startsWith('$cleanTenant/barbers/')) {
    return null;
  }
  return extracted;
}

@immutable
class PartnerBarberBookedDate {
  const PartnerBarberBookedDate({
    required this.queueDate,
    required this.count,
  });

  factory PartnerBarberBookedDate.fromMap(Map<String, dynamic> map) => PartnerBarberBookedDate(
        queueDate: _parseString(map['queue_date']),
        count: _parseInt(map['count']),
      );

  final String queueDate;
  final int count;
}

@immutable
class PartnerBarberOffDate {
  const PartnerBarberOffDate({
    required this.offDate,
    this.id,
    this.reason,
  });

  factory PartnerBarberOffDate.fromMap(Map<String, dynamic> map) => PartnerBarberOffDate(
        id: _parseNullableString(map['id']),
        offDate: _parseString(map['off_date']),
        reason: _parseNullableString(map['reason']),
      );

  final String? id;
  final String offDate;
  final String? reason;

  Map<String, dynamic> toRpcMap() => {
        'off_date': offDate,
        if (reason != null && reason!.trim().isNotEmpty)
          'reason': sanitizeNoteText(reason, maxChars: 120),
      };
}

@immutable
class PartnerBarberPriceOverride {
  const PartnerBarberPriceOverride({
    required this.serviceId,
    required this.serviceName,
    required this.basePrice,
    required this.price,
    this.id,
    this.serviceIsActive = true,
  });

  factory PartnerBarberPriceOverride.fromMap(Map<String, dynamic> map) =>
      PartnerBarberPriceOverride(
        id: _parseNullableString(map['id']),
        serviceId: _parseString(map['service_id']),
        serviceName: _parseString(map['service_name'], fallback: 'Layanan'),
        basePrice: _parseDouble(map['base_price']),
        price: _parseDouble(map['price']),
        serviceIsActive: map['service_is_active'] != false,
      );

  final String? id;
  final String serviceId;
  final String serviceName;
  final double basePrice;
  final double price;
  final bool serviceIsActive;
}

@immutable
class PartnerStaffProfileOption {
  const PartnerStaffProfileOption({
    required this.id,
    required this.fullName,
    this.email,
    this.isSuspended = false,
  });

  factory PartnerStaffProfileOption.fromMap(Map<String, dynamic> map) => PartnerStaffProfileOption(
        id: _parseString(map['id']),
        fullName: _parseString(map['full_name'], fallback: 'Kapster'),
        email: _parseNullableString(map['email']),
        isSuspended: map['is_suspended'] == true,
      );

  final String id;
  final String fullName;
  final String? email;
  final bool isSuspended;
}

@immutable
class PartnerServiceOption {
  const PartnerServiceOption({
    required this.id,
    required this.name,
    required this.serviceGroup,
    required this.price,
    required this.isActive,
    required this.sortOrder,
  });

  factory PartnerServiceOption.fromMap(Map<String, dynamic> map) => PartnerServiceOption(
        id: _parseString(map['id']),
        name: _parseString(map['name'], fallback: 'Layanan'),
        serviceGroup: _parseString(map['service_group'], fallback: 'Haircut'),
        price: _parseDouble(map['price']),
        isActive: map['is_active'] != false,
        sortOrder: _parseInt(map['sort_order']),
      );

  final String id;
  final String name;
  final String serviceGroup;
  final double price;
  final bool isActive;
  final int sortOrder;
}

@immutable
class PartnerBarberItem {
  const PartnerBarberItem({
    required this.id,
    required this.tenantId,
    required this.name,
    required this.chairNumber,
    required this.speedVal,
    required this.isOnDuty,
    required this.isReserveChair,
    required this.isActive,
    required this.weeklyOffDays,
    required this.annualLeaveQuota,
    this.userId,
    this.avatarUrl,
    this.age,
    this.commissionRate,
    this.updatedAt,
    this.monthlyCompletedCuts = 0,
    this.avgActualDurationMin,
    this.activeQueueCount = 0,
    this.inServiceCount = 0,
    this.upcomingOffDates = const [],
    this.futureBookedDates = const [],
    this.priceOverrides = const [],
  });

  factory PartnerBarberItem.fromMap(Map<String, dynamic> map) {
    final rawDays = map['weekly_off_days'];
    final days = <String>[];
    if (rawDays is List) {
      for (final d in rawDays) {
        final key = d?.toString().trim().toLowerCase() ?? '';
        if (key.isNotEmpty) days.add(key);
      }
    }

    final rawOffDates = map['upcoming_off_dates'];
    final offDates = <PartnerBarberOffDate>[];
    if (rawOffDates is List) {
      for (final row in rawOffDates) {
        if (row is Map<String, dynamic>) {
          offDates.add(PartnerBarberOffDate.fromMap(row));
        } else if (row is Map) {
          offDates.add(PartnerBarberOffDate.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    final rawBooked = map['future_booked_dates'];
    final bookedDates = <PartnerBarberBookedDate>[];
    if (rawBooked is List) {
      for (final row in rawBooked) {
        if (row is Map<String, dynamic>) {
          bookedDates.add(PartnerBarberBookedDate.fromMap(row));
        } else if (row is Map) {
          bookedDates.add(PartnerBarberBookedDate.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    final rawOverrides = map['price_overrides'];
    final overrides = <PartnerBarberPriceOverride>[];
    if (rawOverrides is List) {
      for (final row in rawOverrides) {
        if (row is Map<String, dynamic>) {
          overrides.add(PartnerBarberPriceOverride.fromMap(row));
        } else if (row is Map) {
          overrides.add(PartnerBarberPriceOverride.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }

    return PartnerBarberItem(
      id: _parseString(map['id']),
      tenantId: _parseString(map['tenant_id']),
      userId: _parseNullableString(map['user_id']),
      name: _parseString(map['name'], fallback: 'Kapster'),
      avatarUrl: _parseNullableString(map['avatar_url']),
      age: map['age'] == null ? null : _parseInt(map['age']),
      chairNumber: _parseInt(map['chair_number'], fallback: 1),
      speedVal: _parseDouble(map['speed_val'], fallback: 27.5),
      isOnDuty: map['is_on_duty'] == true,
      isReserveChair: map['is_reserve_chair'] == true,
      isActive: map['is_active'] != false,
      weeklyOffDays: List<String>.unmodifiable(days),
      annualLeaveQuota: _parseInt(map['annual_leave_quota'], fallback: 12),
      commissionRate: _parseNullableDouble(map['commission_rate']),
      updatedAt: _parseDateTime(map['updated_at']),
      monthlyCompletedCuts: _parseInt(map['monthly_completed_cuts']),
      avgActualDurationMin: _parseNullableDouble(map['avg_actual_duration_min']),
      activeQueueCount: _parseInt(map['active_queue_count']),
      inServiceCount: _parseInt(map['in_service_count']),
      upcomingOffDates: List<PartnerBarberOffDate>.unmodifiable(offDates),
      futureBookedDates: List<PartnerBarberBookedDate>.unmodifiable(bookedDates),
      priceOverrides: List<PartnerBarberPriceOverride>.unmodifiable(overrides),
    );
  }

  final String id;
  final String tenantId;
  final String? userId;
  final String name;
  final String? avatarUrl;
  final int? age;
  final int chairNumber;
  final double speedVal;
  final bool isOnDuty;
  final bool isReserveChair;
  final bool isActive;
  final List<String> weeklyOffDays;
  final int annualLeaveQuota;
  final double? commissionRate;
  final DateTime? updatedAt;
  final int monthlyCompletedCuts;
  final double? avgActualDurationMin;
  final int activeQueueCount;
  final int inServiceCount;
  final List<PartnerBarberOffDate> upcomingOffDates;
  final List<PartnerBarberBookedDate> futureBookedDates;
  final List<PartnerBarberPriceOverride> priceOverrides;

  String get speedCategoryLabel {
    if (speedVal <= 22.5) return 'Cepat';
    if (speedVal <= 32.5) return 'Standar';
    return 'Teliti';
  }

  String get weeklyOffLabel {
    if (weeklyOffDays.isEmpty) return 'Tidak ada libur rutin';
    return weeklyOffDays
        .map(indonesianWeekday)
        .where((label) => label.isNotEmpty)
        .join(', ');
  }

  bool get canDeactivate => inServiceCount == 0;
  bool get canToggleOff => inServiceCount == 0;
}

@immutable
class PartnerBarbersBoard {
  const PartnerBarbersBoard({
    required this.todayWib,
    required this.tenantIsActive,
    required this.barbers,
    required this.services,
    required this.staffProfiles,
    this.isRealtimeConnected = false,
  });

  factory PartnerBarbersBoard.fromMap(Map<String, dynamic> map) {
    List<T> parseList<T>(Object? raw, T Function(Map<String, dynamic>) mapper) {
      if (raw is! List) return const [];
      final out = <T>[];
      for (final row in raw) {
        if (row is Map<String, dynamic>) {
          out.add(mapper(row));
        } else if (row is Map) {
          out.add(mapper(Map<String, dynamic>.from(row)));
        }
      }
      return List<T>.unmodifiable(out);
    }

    return PartnerBarbersBoard(
      todayWib: _parseString(map['today_wib']),
      tenantIsActive: map['tenant_is_active'] != false,
      barbers: parseList(map['barbers'], PartnerBarberItem.fromMap),
      services: parseList(map['services'], PartnerServiceOption.fromMap),
      staffProfiles: parseList(map['staff_profiles'], PartnerStaffProfileOption.fromMap),
    );
  }

  final String todayWib;
  final bool tenantIsActive;
  final List<PartnerBarberItem> barbers;
  final List<PartnerServiceOption> services;
  final List<PartnerStaffProfileOption> staffProfiles;
  final bool isRealtimeConnected;

  List<PartnerBarberItem> get activeBarbers =>
      barbers.where((b) => b.isActive).toList(growable: false);

  List<PartnerBarberItem> get inactiveBarbers =>
      barbers.where((b) => !b.isActive).toList(growable: false);

  int get onDutyNonReserveCount =>
      barbers.where((b) => b.isActive && !b.isReserveChair && b.isOnDuty).length;

  int get nextSuggestedChairNumber {
    final used = barbers.map((b) => b.chairNumber).toSet();
    for (var chair = 1; chair <= 50; chair++) {
      if (!used.contains(chair)) return chair;
    }
    return 50;
  }

  PartnerBarbersBoard copyWith({bool? isRealtimeConnected}) => PartnerBarbersBoard(
        todayWib: todayWib,
        tenantIsActive: tenantIsActive,
        barbers: barbers,
        services: services,
        staffProfiles: staffProfiles,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerServiceItem {
  const PartnerServiceItem({
    required this.id,
    required this.tenantId,
    required this.serviceGroup,
    required this.name,
    required this.price,
    required this.isStartingPrice,
    required this.complexityScore,
    required this.complexityClass,
    required this.baseDurationMin,
    required this.isActive,
    required this.sortOrder,
    this.description,
    this.priceMax,
    this.updatedAt,
    this.overrideCount = 0,
    this.usageCount = 0,
  });

  factory PartnerServiceItem.fromMap(Map<String, dynamic> map) => PartnerServiceItem(
        id: _parseString(map['id']),
        tenantId: _parseString(map['tenant_id']),
        serviceGroup: _parseString(map['service_group'], fallback: 'Haircut'),
        name: _parseString(map['name'], fallback: 'Layanan'),
        description: _parseNullableString(map['description']),
        price: _parseDouble(map['price']),
        priceMax: _parseNullableDouble(map['price_max']),
        isStartingPrice: map['is_starting_price'] == true,
        complexityScore: _parseDouble(map['complexity_score'], fallback: 2.5),
        complexityClass: _parseString(map['complexity_class'], fallback: 'ringan').toLowerCase(),
        baseDurationMin: _parseInt(map['base_duration_min'], fallback: 20),
        isActive: map['is_active'] != false,
        sortOrder: _parseInt(map['sort_order']),
        updatedAt: _parseDateTime(map['updated_at']),
        overrideCount: _parseInt(map['override_count']),
        usageCount: _parseInt(map['usage_count']),
      );

  final String id;
  final String tenantId;
  final String serviceGroup;
  final String name;
  final String? description;
  final double price;
  final double? priceMax;
  final bool isStartingPrice;
  final double complexityScore;
  final String complexityClass;
  final int baseDurationMin;
  final bool isActive;
  final int sortOrder;
  final DateTime? updatedAt;
  final int overrideCount;
  final int usageCount;

  String get formattedPrice {
    if (priceMax != null && priceMax! > price) {
      return '${formatRupiah(price)} – ${formatRupiah(priceMax!)}';
    }
    if (isStartingPrice) {
      return 'Mulai ${formatRupiah(price)}';
    }
    return formatRupiah(price);
  }

  String get complexityLabel => switch (complexityClass) {
        'sedang' => 'Sedang',
        'rumit' => 'Rumit',
        _ => 'Ringan',
      };

  AppBadgeTone get complexityTone => switch (complexityClass) {
        'sedang' => AppBadgeTone.warning,
        'rumit' => AppBadgeTone.danger,
        _ => AppBadgeTone.success,
      };
}

@immutable
class PartnerServicesBoard {
  const PartnerServicesBoard({
    required this.tenantIsActive,
    required this.services,
    this.isRealtimeConnected = false,
  });

  factory PartnerServicesBoard.fromMap(Map<String, dynamic> map) {
    final raw = map['services'];
    final list = <PartnerServiceItem>[];
    if (raw is List) {
      for (final row in raw) {
        if (row is Map<String, dynamic>) {
          list.add(PartnerServiceItem.fromMap(row));
        } else if (row is Map) {
          list.add(PartnerServiceItem.fromMap(Map<String, dynamic>.from(row)));
        }
      }
    }
    return PartnerServicesBoard(
      tenantIsActive: map['tenant_is_active'] != false,
      services: List<PartnerServiceItem>.unmodifiable(list),
    );
  }

  final bool tenantIsActive;
  final List<PartnerServiceItem> services;
  final bool isRealtimeConnected;

  List<PartnerServiceItem> get activeServices =>
      services.where((s) => s.isActive).toList(growable: false);

  List<PartnerServiceItem> get archivedServices =>
      services.where((s) => !s.isActive).toList(growable: false);

  List<String> get serviceGroups {
    final groups = <String>{};
    for (final s in services) {
      if (s.serviceGroup.trim().isNotEmpty) groups.add(s.serviceGroup.trim());
    }
    final sorted = groups.toList()..sort();
    return List<String>.unmodifiable(sorted);
  }

  int get nextSuggestedSortOrder {
    var maxOrder = 0;
    for (final s in services) {
      if (s.sortOrder > maxOrder) maxOrder = s.sortOrder;
    }
    return maxOrder < 9999 ? maxOrder + 1 : 9999;
  }

  PartnerServicesBoard copyWith({bool? isRealtimeConnected}) => PartnerServicesBoard(
        tenantIsActive: tenantIsActive,
        services: services,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerBulkDutyResult {
  const PartnerBulkDutyResult({
    required this.updatedIds,
    required this.updatedCount,
    required this.skippedInServiceCount,
  });

  factory PartnerBulkDutyResult.fromMap(Map<String, dynamic> map) {
    final rawIds = map['updated_ids'];
    final ids = <String>[];
    if (rawIds is List) {
      for (final id in rawIds) {
        final s = id?.toString().trim() ?? '';
        if (s.isNotEmpty) ids.add(s);
      }
    }
    return PartnerBulkDutyResult(
      updatedIds: List<String>.unmodifiable(ids),
      updatedCount: _parseInt(map['updated_count'], fallback: ids.length),
      skippedInServiceCount: _parseInt(map['skipped_in_service_count']),
    );
  }

  final List<String> updatedIds;
  final int updatedCount;
  final int skippedInServiceCount;
}

@immutable
class PartnerCatalogFailure implements Exception {
  const PartnerCatalogFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory PartnerCatalogFailure.invalidTenantId() => const PartnerCatalogFailure(
        code: 'invalid_tenant_id',
        message: 'Akun pemilik belum terhubung ke toko yang valid.',
        isAuthBlocked: true,
      );

  factory PartnerCatalogFailure.fromError(Object error) {
    if (error is PartnerCatalogFailure) return error;
    if (error is AuthException) {
      return const PartnerCatalogFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is StorageException) {
      final msg = error.message.toLowerCase();
      final status = error.statusCode ?? '';
      if (status == '413' || msg.contains('size') || msg.contains('large') || msg.contains('413')) {
        return const PartnerCatalogFailure(
          code: 'file_too_large',
          message: 'Ukuran foto maksimal 1,8 MB. Pilih foto lain yang lebih kecil.',
        );
      }
      if (status == '401' ||
          status == '403' ||
          msg.contains('unauthorized') ||
          msg.contains('forbidden') ||
          msg.contains('row-level security') ||
          msg.contains('403')) {
        return const PartnerCatalogFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengunggah foto untuk toko ini.',
          isAuthBlocked: true,
        );
      }
      return const PartnerCatalogFailure(
        code: 'upload_failed',
        message: 'Gagal mengunggah foto kapster. Periksa koneksi internet lalu coba lagi.',
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''}'.toLowerCase();
      final pgCode = error.code ?? '';
      if (raw.contains('account_suspended')) {
        return const PartnerCatalogFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('unauthenticated') ||
          raw.contains('jwt expired') ||
          pgCode == '28000' ||
          pgCode == 'PGRST301') {
        return const PartnerCatalogFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_tenant_access')) {
        return const PartnerCatalogFailure(
          code: 'forbidden_tenant_access',
          message: 'Menu ini khusus Pemilik Toko yang aktif.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('tenant_inactive')) {
        return const PartnerCatalogFailure(
          code: 'tenant_inactive',
          message: 'Toko sedang dinonaktifkan oleh pengelola platform.',
        );
      }
      if (raw.contains('barber_seat_limit_reached')) {
        return const PartnerCatalogFailure(
          code: 'barber_seat_limit_reached',
          message: 'Batas kapster aktif paket saat ini sudah penuh. Upgrade paket untuk menambah kapster.',
        );
      }
      if (raw.contains('subscription_readonly')) {
        return const PartnerCatalogFailure(
          code: 'subscription_readonly',
          message: 'Langganan toko sedang dalam mode baca saja. Perpanjang langganan untuk mengubah data.',
        );
      }
      if (raw.contains('invalid_tenant_id')) return PartnerCatalogFailure.invalidTenantId();
      if (raw.contains('chair_number_taken') || raw.contains('uq_barbers_tenant_chair')) {
        return const PartnerCatalogFailure(
          code: 'chair_number_taken',
          message: 'Nomor kursi sudah dipakai kapster lain di toko ini.',
        );
      }
      if (raw.contains('barber_has_active_service')) {
        return const PartnerCatalogFailure(
          code: 'barber_has_active_service',
          message: 'Kapster sedang melayani pelanggan. Selesaikan layanan terlebih dahulu.',
        );
      }
      if (raw.contains('barber_inactive')) {
        return const PartnerCatalogFailure(
          code: 'barber_inactive',
          message: 'Kapster sedang nonaktif dan tidak dapat memulai layanan.',
        );
      }
      if (raw.contains('barber_user_already_linked') || raw.contains('barbers_user_id_key')) {
        return const PartnerCatalogFailure(
          code: 'barber_user_already_linked',
          message: 'Akun login kapster ini sudah terhubung ke kursi lain.',
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const PartnerCatalogFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
        );
      }
      if (raw.contains('invalid_input')) {
        return const PartnerCatalogFailure(
          code: 'invalid_input',
          message: 'Permintaan tidak valid. Periksa kembali data yang dimasukkan.',
        );
      }
      if (raw.contains('invalid_barber_user_link')) {
        return const PartnerCatalogFailure(
          code: 'invalid_barber_user_link',
          message: 'Akun yang dipilih bukan akun kapster aktif milik toko ini.',
        );
      }
      if (raw.contains('barber_not_found')) {
        return const PartnerCatalogFailure(
          code: 'barber_not_found',
          message: 'Data kapster tidak ditemukan atau bukan milik toko Anda.',
        );
      }
      if (raw.contains('service_not_found')) {
        return const PartnerCatalogFailure(
          code: 'service_not_found',
          message: 'Layanan tidak ditemukan atau bukan milik toko Anda.',
        );
      }
      if (raw.contains('cannot_archive_last_service')) {
        return const PartnerCatalogFailure(
          code: 'cannot_archive_last_service',
          message: 'Minimal satu layanan aktif harus tetap tersedia agar toko bisa menerima booking.',
        );
      }
      if (raw.contains('invalid_avatar_url')) {
        return const PartnerCatalogFailure(
          code: 'invalid_avatar_url',
          message: 'URL foto kapster harus menggunakan HTTPS yang valid.',
        );
      }
      if (raw.contains('invalid_weekday')) {
        return const PartnerCatalogFailure(
          code: 'invalid_weekday',
          message: 'Pilihan hari libur rutin tidak valid.',
        );
      }
      if (raw.contains('invalid_off_date')) {
        return const PartnerCatalogFailure(
          code: 'invalid_off_date',
          message: 'Tanggal cuti tidak valid, terduplikasi, atau sudah lewat.',
        );
      }
      if (raw.contains('invalid_price_override')) {
        return const PartnerCatalogFailure(
          code: 'invalid_price_override',
          message: 'Tarif khusus harus antara Rp 0 hingga Rp 10.000.000.',
        );
      }
      if (raw.contains('invalid_barber_name') ||
          raw.contains('invalid_chair_number') ||
          raw.contains('invalid_speed_val') ||
          raw.contains('invalid_age') ||
          raw.contains('invalid_leave_quota') ||
          raw.contains('invalid_commission_rate')) {
        return const PartnerCatalogFailure(
          code: 'invalid_barber_input',
          message: 'Periksa kembali nama, nomor kursi (1–50), kecepatan (15–45 mnt), dan kolom angka kapster.',
        );
      }
      if (raw.contains('invalid_service_name') ||
          raw.contains('invalid_service_group') ||
          raw.contains('invalid_price') ||
          raw.contains('invalid_price_max') ||
          raw.contains('invalid_complexity') ||
          raw.contains('invalid_duration') ||
          raw.contains('invalid_sort_order')) {
        return const PartnerCatalogFailure(
          code: 'invalid_service_input',
          message: 'Periksa kembali nama, kategori, rentang harga, skor kerumitan (1–10), dan durasi layanan.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerCatalogFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengubah data toko ini.',
          isAuthBlocked: true,
        );
      }
    }
    return const PartnerCatalogFailure(
      code: 'catalog_operation_failed',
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
        'chair_number_taken',
        'barber_has_active_service',
        'barber_inactive',
        'barber_user_already_linked',
        'invalid_barber_user_link',
        'barber_not_found',
        'service_not_found',
        'cannot_archive_last_service',
        'invalid_avatar_url',
        'invalid_weekday',
        'invalid_off_date',
        'invalid_price_override',
        'invalid_barber_input',
        'invalid_service_input',
        'invalid_input',
        'file_too_large',
        'unsupported_format',
      }.contains(code);

  @override
  String toString() => 'PartnerCatalogFailure($code): $message';
}
