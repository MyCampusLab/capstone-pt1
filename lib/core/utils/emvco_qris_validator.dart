import 'dart:convert';

import 'package:flutter/foundation.dart';

final RegExp _twoDigitsRegex = RegExp(r'^\d{2}$');
final RegExp _fourDigitsRegex = RegExp(r'^\d{4}$');
final RegExp _hex4Regex = RegExp(r'^[0-9A-Fa-f]{4}$');
final RegExp _tenantSlugRegex = RegExp(r'^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$');

const Set<String> _singletonTags = {
  '00',
  '01',
  '52',
  '53',
  '54',
  '58',
  '59',
  '60',
  '63',
};

@immutable
class _TlvNode {
  const _TlvNode({required this.tag, required this.value});

  final String tag;
  final String value;
}

@immutable
class StaticQrisValidationResult {
  const StaticQrisValidationResult({
    required this.isValid,
    this.reason,
    this.merchantName,
    this.merchantCity,
    this.mcc,
    this.nmid,
  });

  final bool isValid;
  final String? reason;
  final String? merchantName;
  final String? merchantCity;
  final String? mcc;
  final String? nmid;
}

/// CRC-16/CCITT-FALSE (polynomial 0x1021, initial value 0xFFFF) over UTF-8 bytes.
/// Matches `supabase/functions/_shared/emvcoQris.ts` and Postgres `private.crc16_ccitt_utf8`.
String computeCrc16CcittUtf8(String input) {
  final bytes = utf8.encode(input);
  var crc = 0xFFFF;
  for (final b in bytes) {
    crc ^= b << 8;
    for (var bit = 0; bit < 8; bit++) {
      if ((crc & 0x8000) != 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      } else {
        crc = (crc << 1) & 0xFFFF;
      }
    }
  }
  return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
}

List<_TlvNode>? _tryParseTlv(String payload) {
  final bytes = utf8.encode(payload);
  final nodes = <_TlvNode>[];
  var offset = 0;
  while (offset < bytes.length) {
    if (offset + 4 > bytes.length) return null;
    String tag;
    String lenStr;
    try {
      tag = utf8.decode(bytes.sublist(offset, offset + 2), allowMalformed: false);
      lenStr = utf8.decode(bytes.sublist(offset + 2, offset + 4), allowMalformed: false);
    } on FormatException {
      return null;
    }
    if (!_twoDigitsRegex.hasMatch(tag) || !_twoDigitsRegex.hasMatch(lenStr)) return null;
    final byteLen = int.parse(lenStr);
    final valueStart = offset + 4;
    final valueEnd = valueStart + byteLen;
    if (valueEnd > bytes.length) return null;
    String value;
    try {
      value = utf8.decode(bytes.sublist(valueStart, valueEnd), allowMalformed: false);
    } on FormatException {
      return null;
    }
    nodes.add(_TlvNode(tag: tag, value: value));
    offset = valueEnd;
  }
  return nodes;
}

String? _extractNmid(List<_TlvNode> nodes) {
  for (final node in nodes) {
    final tagNum = int.tryParse(node.tag);
    if (tagNum == null || tagNum < 26 || tagNum > 51) continue;
    final subNodes = _tryParseTlv(node.value);
    if (subNodes == null) continue;
    for (final sub in subNodes) {
      if (sub.tag == '01' && sub.value.trim().isNotEmpty) {
        return sub.value.trim();
      }
    }
  }
  return null;
}

StaticQrisValidationResult validateStaticQris(String rawPayload) {
  final payload = rawPayload.trim();
  if (payload.isEmpty) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Payload QRIS statis masih kosong.',
    );
  }
  final rawBytes = utf8.encode(payload);
  if (rawBytes.length > 1024) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Ukuran payload QRIS melebihi batas 1.024 byte UTF-8.',
    );
  }

  final nodes = _tryParseTlv(payload);
  if (nodes == null || nodes.isEmpty) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Struktur TLV QRIS tidak valid atau terpotong.',
    );
  }

  if (nodes.first.tag != '00' || nodes.first.value != '01') {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 00 ("01") wajib berada di posisi paling awal QRIS.',
    );
  }

  final seenSingletons = <String>{};
  for (final node in nodes) {
    if (_singletonTags.contains(node.tag) && !seenSingletons.add(node.tag)) {
      return StaticQrisValidationResult(
        isValid: false,
        reason: 'Tag EMVCo ${node.tag} muncul lebih dari satu kali.',
      );
    }
  }

  final lastNode = nodes.last;
  if (lastNode.tag != '63' || !_hex4Regex.hasMatch(lastNode.value)) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag checksum CRC (63) di akhir payload tidak ditemukan atau rusak.',
    );
  }

  final bytes = utf8.encode(payload);
  final prefix = utf8.decode(bytes.sublist(0, bytes.length - 4));
  final expectedCrc = computeCrc16CcittUtf8(prefix);
  if (lastNode.value.toUpperCase() != expectedCrc) {
    return StaticQrisValidationResult(
      isValid: false,
      reason: 'Checksum CRC tidak cocok (${lastNode.value.toUpperCase()} != $expectedCrc).',
    );
  }

  String? findTag(String tag) {
    for (final n in nodes) {
      if (n.tag == tag) return n.value;
    }
    return null;
  }

  if (findTag('00') != '01') {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 00 (versi payload) harus bernilai "01".',
    );
  }

  final poi = findTag('01');
  if (poi != null && poi != '11') {
    return StaticQrisValidationResult(
      isValid: false,
      reason: 'QRIS harus statis (Tag 01 bernilai "11"), ditemukan "$poi".',
    );
  }

  if (findTag('54') != null) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'QRIS statis tidak boleh memiliki nominal tetap (Tag 54).',
    );
  }

  final hasMerchant = nodes.any((n) {
    final num = int.tryParse(n.tag);
    return num != null && num >= 26 && num <= 51 && n.value.isNotEmpty;
  });
  if (!hasMerchant) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Informasi merchant (Tag 26–51) tidak ditemukan.',
    );
  }

  final mcc = findTag('52') ?? '';
  if (!_fourDigitsRegex.hasMatch(mcc)) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 52 (MCC 4 digit) tidak valid atau kosong.',
    );
  }

  if (findTag('53') != '360') {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 53 (mata uang) harus bernilai "360" (Rupiah).',
    );
  }

  if (findTag('58') != 'ID') {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 58 (negara) harus bernilai "ID".',
    );
  }

  final merchantName = findTag('59')?.trim() ?? '';
  if (merchantName.isEmpty) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 59 (nama merchant) tidak boleh kosong.',
    );
  }

  final merchantCity = findTag('60')?.trim() ?? '';
  if (merchantCity.isEmpty) {
    return const StaticQrisValidationResult(
      isValid: false,
      reason: 'Tag 60 (kota merchant) tidak boleh kosong.',
    );
  }

  return StaticQrisValidationResult(
    isValid: true,
    merchantName: merchantName,
    merchantCity: merchantCity,
    mcc: mcc,
    nmid: _extractNmid(nodes),
  );
}

final RegExp _privateIpv4Regex = RegExp(
  r'^(0\.0\.0\.0|127\.\d{1,3}\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|169\.254\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})$',
);

final RegExp _blockedIpv6PrefixRegex = RegExp(
  r'^\[?(::|::1|::ffff:|fe[89ab]|fc|fd)',
  caseSensitive: false,
);

/// Builds the permanent HTTPS DompetKu webhook endpoint URL without query-string secrets.
String? buildPermanentDompetkuWebhookUrl({
  required String supabaseUrl,
  required String tenantSlug,
}) {
  final rawUrl = supabaseUrl.trim();
  final slug = tenantSlug.trim().toLowerCase();
  if (rawUrl.isEmpty ||
      rawUrl.contains(r'\') ||
      RegExp(r'\s').hasMatch(rawUrl) ||
      !_tenantSlugRegex.hasMatch(slug)) {
    return null;
  }
  final uri = Uri.tryParse(rawUrl);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (host.startsWith('.') ||
      host.endsWith('.') ||
      host.contains('..') ||
      host == 'localhost' ||
      host.endsWith('.localhost') ||
      _privateIpv4Regex.hasMatch(host) ||
      ((host.contains(':') || host.startsWith('[')) && _blockedIpv6PrefixRegex.hasMatch(host)) ||
      (!host.contains(':') && !host.contains('.'))) {
    return null;
  }
  return '${uri.origin}/functions/v1/dompetku-webhook/$slug';
}
