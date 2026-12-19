import 'package:flutter/foundation.dart';

@immutable
class CustomerLocation {
  const CustomerLocation({
    this.label = 'Lokasi belum aktif',
    this.latitude,
    this.longitude,
    this.isLoading = false,
  });

  final String label;
  final double? latitude;
  final double? longitude;
  final bool isLoading;

  bool get hasLocation => latitude != null && longitude != null;

  CustomerLocation copyWith({
    String? label,
    double? latitude,
    double? longitude,
    bool? isLoading,
    bool clearCoords = false,
  }) =>
      CustomerLocation(
        label: label ?? this.label,
        latitude: clearCoords ? null : (latitude ?? this.latitude),
        longitude: clearCoords ? null : (longitude ?? this.longitude),
        isLoading: isLoading ?? this.isLoading,
      );
}
