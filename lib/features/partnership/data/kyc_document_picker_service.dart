import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/features/partnership/domain/tenant_application.dart';

// Interface boundary for dependency injection and deterministic widget testing.
// ignore: one_member_abstracts
abstract interface class KycDocumentPickerService {
  Future<PickedKycDocument?> pickDocument();
}

class DeviceKycDocumentPickerService implements KycDocumentPickerService {
  const DeviceKycDocumentPickerService();

  static const int maxDocumentBytes = 1024 * 1024; // 1 MB strict cap

  static ({String ext, String mime})? detectDocumentFormat(Uint8List bytes) {
    // PDF magic bytes: %PDF-
    if (bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D) {
      return (ext: 'pdf', mime: 'application/pdf');
    }
    // JPEG
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return (ext: 'jpg', mime: 'image/jpeg');
    }
    // PNG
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
    // WebP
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
  Future<PickedKycDocument?> pickDocument() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;

    final picked = result.files.first;
    if (picked.size > maxDocumentBytes) {
      throw PartnershipFailure.fromCode('file_too_large');
    }
    var bytes = picked.bytes;
    if ((bytes == null || bytes.isEmpty) && picked.path != null) {
      final file = File(picked.path!);
      if (await file.length() > maxDocumentBytes) {
        throw PartnershipFailure.fromCode('file_too_large');
      }
      bytes = await file.readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) {
      throw PartnershipFailure.fromCode('unsupported_format');
    }
    if (bytes.length > maxDocumentBytes) {
      throw PartnershipFailure.fromCode('file_too_large');
    }

    final format = detectDocumentFormat(bytes);
    if (format == null) {
      throw PartnershipFailure.fromCode('unsupported_format');
    }

    final cleaned = picked.name.trim().replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
    final safeName = cleaned.isEmpty ? 'dokumen.${format.ext}' : cleaned;

    return PickedKycDocument(
      bytes: bytes,
      fileName: safeName,
      extension: format.ext,
      mimeType: format.mime,
    );
  }
}
