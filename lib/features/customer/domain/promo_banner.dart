import 'package:flutter/foundation.dart';

@immutable
class PromoBanner {
  const PromoBanner({
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.sortOrder,
    this.tenantId,
    this.subtitle,
  });

  factory PromoBanner.fromMap(Map<String, dynamic> map) => PromoBanner(
        id: map['id']?.toString() ?? '',
        tenantId: map['tenant_id']?.toString(),
        title: (map['title'] as String?)?.trim() ?? '',
        subtitle: (map['subtitle'] as String?)?.trim(),
        imageUrl: (map['image_url'] as String?)?.trim() ?? '',
        sortOrder: map['sort_order'] is num ? (map['sort_order'] as num).round() : 0,
      );

  final String id;
  final String? tenantId;
  final String title;
  final String? subtitle;
  final String imageUrl;
  final int sortOrder;
}
