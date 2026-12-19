import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

// Interface boundary for dependency injection and deterministic widget testing.
// ignore: one_member_abstracts
abstract interface class ProofImagePickerService {
  Future<PickedProofImage?> pickAndCompress(ProofImageSource source);
}

class DeviceProofImagePickerService implements ProofImagePickerService {
  DeviceProofImagePickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  static const int _targetSoftBytes = 180 * 1024;
  static const int _maxUploadBytes = 1800 * 1024;

  static ({String ext, String mime})? detectImageFormat(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return (ext: 'jpg', mime: 'image/jpeg');
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return (ext: 'png', mime: 'image/png');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return (ext: 'webp', mime: 'image/webp');
    }
    return null;
  }

  @override
  Future<PickedProofImage?> pickAndCompress(ProofImageSource source) async {
    final picked = await _picker.pickImage(
      source: source == ProofImageSource.camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final rawBytes = await picked.readAsBytes();
    if (rawBytes.isEmpty) {
      throw PaymentFailure.fromCode('invalid_image');
    }

    Uint8List outputBytes;
    var ext = 'jpg';
    var mimeType = 'image/jpeg';
    try {
      outputBytes = await FlutterImageCompress.compressWithList(
        rawBytes,
        quality: 72,
      );
      if (outputBytes.length > _targetSoftBytes) {
        // Re-compress from original rawBytes (not already-lossy pass 1) to preserve receipt text.
        outputBytes = await FlutterImageCompress.compressWithList(
          rawBytes,
          minWidth: 800,
          minHeight: 800,
          quality: 52,
        );
      }
    } on Object {
      final detected = detectImageFormat(rawBytes);
      if (detected == null) {
        throw PaymentFailure.fromCode('unsupported_format');
      }
      outputBytes = rawBytes;
      ext = detected.ext;
      mimeType = detected.mime;
    }

    if (outputBytes.isEmpty) {
      throw PaymentFailure.fromCode('invalid_image');
    }
    if (outputBytes.length > _maxUploadBytes) {
      throw PaymentFailure.fromCode('file_too_large');
    }

    final rawName = picked.name.trim().replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
    final dotIdx = rawName.lastIndexOf('.');
    final stem = (dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName)
        .replaceAll(RegExp(r'^\.+'), '');
    final safeStem = stem.isEmpty ? 'bukti_bayar' : stem;

    return PickedProofImage(
      bytes: outputBytes,
      fileName: '$safeStem.$ext',
      mimeType: mimeType,
    );
  }
}

// Interface boundary for dependency injection and deterministic widget testing.
// ignore: one_member_abstracts
abstract interface class QrImageSaver {
  Future<String> savePng({
    required Uint8List bytes,
    required String fileName,
  });
}

class PlatformQrImageSaver implements QrImageSaver {
  const PlatformQrImageSaver();

  static const MethodChannel _channel = MethodChannel('com.geges.smartbarber/media_store');

  @override
  Future<String> savePng({
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.isEmpty) {
      throw PaymentFailure.fromCode('save_failed');
    }
    try {
      final result = await _channel.invokeMethod<String>(
        'savePngToGallery',
        {
          'bytes': bytes,
          'fileName': fileName,
        },
      );
      if (result == null || result.trim().isEmpty) {
        throw PaymentFailure.fromCode('save_failed');
      }
      return result.trim();
    } on MissingPluginException {
      try {
        final dir = await getApplicationDocumentsDirectory();
        var clean = fileName
            .trim()
            .replaceAll(RegExp('[^A-Za-z0-9._-]'), '_')
            .replaceAll(RegExp(r'^\.+'), '');
        if (clean.isEmpty) clean = 'qris_payment.png';
        if (!clean.toLowerCase().endsWith('.png')) clean = '$clean.png';
        final file = File('${dir.path}/$clean');
        await file.writeAsBytes(bytes, flush: true);
        return 'Pictures/GegesSmartBarber/$clean';
      } on Object {
        throw PaymentFailure.fromCode('save_failed');
      }
    } on PlatformException catch (error) {
      if (error.code == 'file_too_large') {
        throw PaymentFailure.fromCode('file_too_large');
      }
      if (error.code == 'permission_denied') {
        throw PaymentFailure.fromCode('permission_denied');
      }
      throw PaymentFailure.fromCode('save_failed');
    }
  }
}
