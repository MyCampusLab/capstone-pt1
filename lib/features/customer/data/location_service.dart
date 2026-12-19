import 'package:geges_smartbarber/features/customer/domain/location_state.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

// Interface boundary for dependency injection and deterministic widget testing.
// ignore: one_member_abstracts
abstract interface class LocationService {
  Future<CustomerLocation> resolveCurrentLocation();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<CustomerLocation> resolveCurrentLocation() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        return const CustomerLocation(label: 'GPS belum aktif');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return const CustomerLocation(label: 'Izin lokasi belum aktif');
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );

      var label = 'Lokasi ditemukan';
      try {
        final placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        if (placemarks.isNotEmpty) {
          final place = placemarks.first;
          final parts = <String>[
            if ((place.subAdministrativeArea ?? '').trim().isNotEmpty)
              place.subAdministrativeArea!.trim()
            else if ((place.locality ?? '').trim().isNotEmpty)
              place.locality!.trim(),
            if ((place.administrativeArea ?? '').trim().isNotEmpty)
              place.administrativeArea!.trim(),
          ];
          if (parts.isNotEmpty) {
            label = parts.join(', ');
          }
        }
      } on Object {
        label = 'Lokasi ditemukan';
      }

      return CustomerLocation(
        label: label,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on Object {
      return const CustomerLocation();
    }
  }
}

class NoopLocationService implements LocationService {
  const NoopLocationService({this.fallback = const CustomerLocation()});

  final CustomerLocation fallback;

  @override
  Future<CustomerLocation> resolveCurrentLocation() async => fallback;
}
