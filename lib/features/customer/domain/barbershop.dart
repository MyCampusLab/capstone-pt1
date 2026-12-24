import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';

double _toDouble(Object? value, {double fallback = 0}) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

double? _toNullableDouble(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
}

int _toInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  if (value is String) {
    final asInt = int.tryParse(value.trim());
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(value.trim());
    if (asDouble != null && asDouble.isFinite) return asDouble.round();
  }
  return fallback;
}

@immutable
class BarberPriceOverride {
  const BarberPriceOverride({
    required this.barberId,
    required this.barberName,
    required this.serviceId,
    required this.price,
  });

  final String barberId;
  final String barberName;
  final String serviceId;
  final double price;
}

@immutable
class BarbershopService {
  const BarbershopService({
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
    this.barberOverrides = const [],
  });

  factory BarbershopService.fromMap(
    Map<String, dynamic> map, {
    List<BarberPriceOverride> barberOverrides = const [],
  }) =>
      BarbershopService(
        id: map['id']?.toString() ?? '',
        tenantId: map['tenant_id']?.toString() ?? '',
        serviceGroup: (map['service_group'] as String?)?.trim().isNotEmpty ?? false
            ? (map['service_group'] as String).trim()
            : 'Haircut',
        name: (map['name'] as String?)?.trim() ?? '',
        description: (map['description'] as String?)?.trim(),
        price: _toDouble(map['price']),
        priceMax: _toNullableDouble(map['price_max']),
        isStartingPrice: map['is_starting_price'] == true,
        complexityScore: _toDouble(map['complexity_score'], fallback: 2.5),
        complexityClass: (map['complexity_class'] as String?)?.trim().toLowerCase() ?? 'ringan',
        baseDurationMin: _toInt(map['base_duration_min'], fallback: 20),
        isActive: map['is_active'] != false,
        sortOrder: _toInt(map['sort_order']),
        barberOverrides: barberOverrides,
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
  final List<BarberPriceOverride> barberOverrides;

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

  BarbershopService copyWith({
    List<BarberPriceOverride>? barberOverrides,
  }) =>
      BarbershopService(
        id: id,
        tenantId: tenantId,
        serviceGroup: serviceGroup,
        name: name,
        description: description,
        price: price,
        priceMax: priceMax,
        isStartingPrice: isStartingPrice,
        complexityScore: complexityScore,
        complexityClass: complexityClass,
        baseDurationMin: baseDurationMin,
        isActive: isActive,
        sortOrder: sortOrder,
        barberOverrides: barberOverrides ?? this.barberOverrides,
      );
}

@immutable
class GalleryPhoto {
  const GalleryPhoto({
    required this.id,
    required this.tenantId,
    required this.storagePath,
    required this.imageUrl,
    required this.sortOrder,
    this.caption,
  });

  factory GalleryPhoto.fromMap(
    Map<String, dynamic> map, {
    required String Function(String path) resolvePublicUrl,
  }) {
    final rawPath = (map['storage_path'] as String?)?.trim() ?? '';
    final lower = rawPath.toLowerCase();
    final isHttp = lower.startsWith('https://') || lower.startsWith('http://');
    final resolved = rawPath.isEmpty
        ? ''
        : (isHttp ? rawPath : resolvePublicUrl(rawPath));
    return GalleryPhoto(
      id: map['id']?.toString() ?? '',
      tenantId: map['tenant_id']?.toString() ?? '',
      storagePath: rawPath,
      imageUrl: resolved,
      caption: (map['caption'] as String?)?.trim(),
      sortOrder: _toInt(map['sort_order']),
    );
  }

  final String id;
  final String tenantId;
  final String storagePath;
  final String imageUrl;
  final String? caption;
  final int sortOrder;
}

@immutable
class Barbershop {
  const Barbershop({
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
    this.allowPayAtShop = false,
    this.googleMapsUrl,
    this.instagramHandle,
    this.socialLinks = const {},
    this.facilities = const [],
    this.avatarUrl,
    this.coverUrl,
    this.defaultOffDay,
    this.latitude,
    this.longitude,
    this.services = const [],
  });

  factory Barbershop.fromMap(
    Map<String, dynamic> map, {
    List<BarbershopService>? servicesOverride,
  }) {
    final rawSocial = map['social_links'];
    final socialLinks = <String, String>{};
    if (rawSocial is Map) {
      for (final entry in rawSocial.entries) {
        final key = entry.key.toString().trim().toLowerCase();
        final value = entry.value?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          socialLinks[key] = value;
        }
      }
    }

    final rawFacilities = map['facilities'];
    final facilities = <String>[];
    if (rawFacilities is List) {
      for (final item in rawFacilities) {
        final label = item?.toString().trim() ?? '';
        if (label.isNotEmpty) facilities.add(label);
      }
    }

    final parsedServices = servicesOverride ?? _parseEmbeddedServices(map['services']);

    return Barbershop(
      id: map['id']?.toString() ?? '',
      slug: map['slug']?.toString() ?? '',
      name: (map['name'] as String?)?.trim() ?? '',
      ownerName: (map['owner_name'] as String?)?.trim() ?? '',
      address: (map['address'] as String?)?.trim() ?? '',
      googleMapsUrl: (map['google_maps_url'] as String?)?.trim(),
      phone: (map['phone'] as String?)?.trim() ?? '',
      instagramHandle: (map['instagram_handle'] as String?)?.trim(),
      socialLinks: socialLinks,
      facilities: facilities,
      avatarUrl: (map['avatar_url'] as String?)?.trim(),
      coverUrl: (map['cover_url'] as String?)?.trim(),
      openTime: (map['open_time'] as String?)?.trim() ?? '09:00',
      closeTime: (map['close_time'] as String?)?.trim() ?? '21:00',
      chairsCount: _toInt(map['chairs_count'], fallback: 2),
      washChairsCount: _toInt(map['wash_chairs_count'], fallback: 1),
      hasCashierDesk: map['has_cashier_desk'] == true,
      allowPayAtShop: map['allow_pay_at_shop'] == true,
      defaultOffDay: (map['default_off_day'] as String?)?.trim(),
      barberSelectionFee: _toDouble(map['barber_selection_fee']),
      isOpen: map['is_open'] != false,
      isActive: map['is_active'] != false,
      latitude: _toNullableDouble(map['latitude']),
      longitude: _toNullableDouble(map['longitude']),
      services: parsedServices,
    );
  }

  static List<BarbershopService> _parseEmbeddedServices(Object? raw) {
    if (raw is! List) return const [];
    final list = <BarbershopService>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final service = BarbershopService.fromMap(item);
        if (service.isActive) list.add(service);
      } else if (item is Map) {
        final service = BarbershopService.fromMap(Map<String, dynamic>.from(item));
        if (service.isActive) list.add(service);
      }
    }
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  final String id;
  final String slug;
  final String name;
  final String ownerName;
  final String address;
  final String? googleMapsUrl;
  final String phone;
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
  final bool allowPayAtShop;
  final String? defaultOffDay;
  final double barberSelectionFee;
  final bool isOpen;
  final bool isActive;
  final double? latitude;
  final double? longitude;
  final List<BarbershopService> services;

  String? get heroImageUrl {
    if (coverUrl != null && coverUrl!.isNotEmpty) return coverUrl;
    if (avatarUrl != null && avatarUrl!.isNotEmpty) return avatarUrl;
    return null;
  }

  String get formattedHours =>
      '${formatPostgresTime(openTime)} – ${formatPostgresTime(closeTime)} WIB';

  String? get defaultOffDayLabel {
    final label = indonesianWeekday(defaultOffDay);
    return label.isEmpty ? null : label;
  }

  double? distanceKmFrom(double? userLat, double? userLng) {
    if (userLat == null ||
        userLng == null ||
        latitude == null ||
        longitude == null ||
        !userLat.isFinite ||
        !userLng.isFinite ||
        !latitude!.isFinite ||
        !longitude!.isFinite) {
      return null;
    }
    const earthRadiusKm = 6371.0;
    final dLat = _degToRad(latitude! - userLat);
    final dLon = _degToRad(longitude! - userLng);
    final lat1 = _degToRad(userLat);
    final lat2 = _degToRad(latitude!);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.sin(dLon / 2) * math.sin(dLon / 2) * math.cos(lat1) * math.cos(lat2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    final distance = earthRadiusKm * c;
    return distance.isFinite ? distance : null;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (name.toLowerCase().contains(q)) return true;
    if (address.toLowerCase().contains(q)) return true;
    if (slug.toLowerCase().contains(q)) return true;
    return services.any(
      (s) =>
          s.name.toLowerCase().contains(q) ||
          s.serviceGroup.toLowerCase().contains(q),
    );
  }

  Uri buildGoogleMapsUri() {
    final parsed = googleMapsUrl != null ? Uri.tryParse(googleMapsUrl!.trim()) : null;
    if (isAllowedGoogleMapsUri(parsed)) return parsed!;
    final query = (latitude != null && longitude != null)
        ? '$latitude,$longitude'
        : '$name $address'.trim();
    return Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
  }
}

@immutable
class BarbershopDetail {
  const BarbershopDetail({
    required this.barbershop,
    required this.services,
    required this.gallery,
    required this.activeBarbersCount,
  });

  final Barbershop barbershop;
  final List<BarbershopService> services;
  final List<GalleryPhoto> gallery;
  final int activeBarbersCount;
}

int _serviceGroupPriorityTier(String groupName) {
  final lower = groupName.trim().toLowerCase();
  if (lower.contains('haircut') ||
      lower.contains('hair cut') ||
      lower.contains('pangkas') ||
      lower.contains('cukur') ||
      lower.contains('cut') ||
      lower.contains('reguler')) {
    return 0;
  }
  if (lower.contains('color') || lower.contains('semir') || lower.contains('cat')) {
    return 3;
  }
  if (lower.contains('treatment') ||
      lower.contains('perawatan') ||
      lower.contains('mask') ||
      lower.contains('perm') ||
      lower.contains('keratin')) {
    return 2;
  }
  if (lower.contains('styling') ||
      lower.contains('shav') ||
      lower.contains('trim') ||
      lower.contains('wash') ||
      lower.contains('keramas') ||
      lower.contains('paket') ||
      lower.contains('groom') ||
      lower.contains('basic')) {
    return 1;
  }
  return 1;
}

/// Groups services by [BarbershopService.serviceGroup] while placing core
/// haircut groups ahead of add-ons, treatments, and coloring.
Map<String, List<BarbershopService>> groupServicesPrioritizingHaircut(
  List<BarbershopService> services,
) {
  final grouped = <String, List<BarbershopService>>{};
  final insertionOrder = <String, int>{};
  for (final service in services) {
    final key = service.serviceGroup;
    if (!grouped.containsKey(key)) {
      insertionOrder[key] = insertionOrder.length;
      grouped[key] = [];
    }
    grouped[key]!.add(service);
  }
  for (final list in grouped.values) {
    list.sort((a, b) {
      final sortCmp = a.sortOrder.compareTo(b.sortOrder);
      return sortCmp != 0 ? sortCmp : a.price.compareTo(b.price);
    });
  }
  final sortedKeys = grouped.keys.toList(growable: false)
    ..sort((a, b) {
      final tierCmp =
          _serviceGroupPriorityTier(a).compareTo(_serviceGroupPriorityTier(b));
      if (tierCmp != 0) return tierCmp;
      return (insertionOrder[a] ?? 0).compareTo(insertionOrder[b] ?? 0);
    });
  return {
    for (final key in sortedKeys) key: grouped[key]!,
  };
}
