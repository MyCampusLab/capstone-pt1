import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/utils/emvco_qris_validator.dart';

String _tlv(String tag, String value) {
  final byteLen = utf8.encode(value).length.toString().padLeft(2, '0');
  return '$tag$byteLen$value';
}

String _signQris(String bodyWithoutCrc) {
  final payloadPrefix = '${bodyWithoutCrc}6304';
  final crc = computeCrc16CcittUtf8(payloadPrefix);
  return '$payloadPrefix$crc';
}

String _buildValidStaticQris({
  String poi = '11',
  String merchantName = 'Febrian Barbershop',
  String merchantCity = 'Tegal',
  String mcc = '7230',
  String currency = '360',
  String country = 'ID',
  String? nmid = 'ID102003004005',
  String? amountTag54,
  bool includeMerchantTag = true,
  String? extraTail,
}) {
  final buf = StringBuffer()
    ..write(_tlv('00', '01'))
    ..write(_tlv('01', poi));
  if (includeMerchantTag) {
    final sub = StringBuffer()..write(_tlv('00', 'ID.CO.QRIS.WWW'));
    if (nmid != null) sub.write(_tlv('01', nmid));
    buf.write(_tlv('26', sub.toString()));
  }
  buf
    ..write(_tlv('52', mcc))
    ..write(_tlv('53', currency));
  if (amountTag54 != null) {
    buf.write(_tlv('54', amountTag54));
  }
  buf
    ..write(_tlv('58', country))
    ..write(_tlv('59', merchantName))
    ..write(_tlv('60', merchantCity));
  if (extraTail != null) {
    buf.write(extraTail);
  }
  return _signQris(buf.toString());
}

void main() {
  group('computeCrc16CcittUtf8', () {
    test('matches standard CRC-16/CCITT-FALSE vector', () {
      expect(computeCrc16CcittUtf8('123456789'), '29B1');
    });

    test('computes CRC over UTF-8 bytes for non-ASCII characters', () {
      final crc = computeCrc16CcittUtf8('Kafe Élite');
      expect(crc.length, 4);
      expect(RegExp(r'^[0-9A-F]{4}$').hasMatch(crc), isTrue);
      expect(crc, isNot(computeCrc16CcittUtf8('Kafe Elite')));
    });
  });

  group('validateStaticQris', () {
    test('accepts valid static QRIS and parses metadata including NMID', () {
      final payload = _buildValidStaticQris(
        merchantName: 'Febrian Café',
        merchantCity: 'Kota Tegal',
      );
      final result = validateStaticQris(payload);
      expect(result.isValid, isTrue);
      expect(result.reason, isNull);
      expect(result.merchantName, 'Febrian Café');
      expect(result.merchantCity, 'Kota Tegal');
      expect(result.mcc, '7230');
      expect(result.nmid, 'ID102003004005');
    });

    test('rejects empty and oversized payloads', () {
      expect(validateStaticQris('   ').isValid, isFalse);
      final tooLong = '000201${'A' * 1025}';
      expect(validateStaticQris(tooLong).isValid, isFalse);
    });

    test('rejects CRC mismatch', () {
      final payload = _buildValidStaticQris();
      final corrupted = '${payload.substring(0, payload.length - 1)}${payload.endsWith('0') ? '1' : '0'}';
      final result = validateStaticQris(corrupted);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('CRC'));
    });

    test('rejects dynamic Tag 01 == 12', () {
      final payload = _buildValidStaticQris(poi: '12');
      final result = validateStaticQris(payload);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('statis'));
    });

    test('rejects Tag 54 fixed amount presence', () {
      final payload = _buildValidStaticQris(amountTag54: '40000');
      final result = validateStaticQris(payload);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('Tag 54'));
    });

    test('rejects wrong currency Tag 53 and country Tag 58', () {
      expect(validateStaticQris(_buildValidStaticQris(currency: '840')).isValid, isFalse);
      expect(validateStaticQris(_buildValidStaticQris(country: 'SG')).isValid, isFalse);
    });

    test('rejects missing merchant account Tag 26..51', () {
      final payload = _buildValidStaticQris(includeMerchantTag: false);
      final result = validateStaticQris(payload);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('Tag 26'));
    });

    test('rejects truncated TLV and duplicate singleton tags', () {
      expect(validateStaticQris('00020101').isValid, isFalse);
      final duplicate = _buildValidStaticQris(extraTail: _tlv('59', 'Duplikat'));
      final dupResult = validateStaticQris(duplicate);
      expect(dupResult.isValid, isFalse);
      expect(dupResult.reason, contains('59'));
    });

    test('rejects missing CRC tag 63 at end', () {
      final withoutCrc = '${_tlv('00', '01')}${_tlv('01', '11')}${_tlv('52', '7230')}';
      final result = validateStaticQris(withoutCrc);
      expect(result.isValid, isFalse);
      expect(result.reason, contains('63'));
    });

    test('rejects non-4-digit MCC and empty merchant name or city', () {
      expect(validateStaticQris(_buildValidStaticQris(mcc: '72A0')).isValid, isFalse);
      expect(validateStaticQris(_buildValidStaticQris(merchantName: '   ')).isValid, isFalse);
      expect(validateStaticQris(_buildValidStaticQris(merchantCity: '   ')).isValid, isFalse);
    });

    test('accepts omitted Tag 01 and lowercase hex CRC', () {
      final body = StringBuffer()
        ..write(_tlv('00', '01'))
        ..write(_tlv('26', _tlv('00', 'ID.CO.QRIS.WWW')))
        ..write(_tlv('52', '7230'))
        ..write(_tlv('53', '360'))
        ..write(_tlv('58', 'ID'))
        ..write(_tlv('59', 'Febrian'))
        ..write(_tlv('60', 'Tegal'));
      final prefix = '${body}6304';
      final lowerCrc = computeCrc16CcittUtf8(prefix).toLowerCase();
      final result = validateStaticQris('$prefix$lowerCrc');
      expect(result.isValid, isTrue);
    });

    test('rejects Tag 00 not first, trailing chars after CRC, duplicate Tag 53, and UTF-8 byte cap overflow', () {
      final nonFirst = StringBuffer()
        ..write(_tlv('01', '11'))
        ..write(_tlv('00', '01'))
        ..write(_tlv('26', _tlv('00', 'ID.CO.QRIS.WWW')))
        ..write(_tlv('52', '7230'))
        ..write(_tlv('53', '360'))
        ..write(_tlv('58', 'ID'))
        ..write(_tlv('59', 'Febrian'))
        ..write(_tlv('60', 'Tegal'));
      expect(validateStaticQris(_signQris(nonFirst.toString())).isValid, isFalse);

      final valid = _buildValidStaticQris();
      expect(validateStaticQris('${valid}00').isValid, isFalse);

      final dup53 = _buildValidStaticQris(extraTail: _tlv('53', '360'));
      expect(validateStaticQris(dup53).isValid, isFalse);

      // 300 4-byte emoji = 600 UTF-16 code units (<1024), yet 1200 UTF-8 bytes (>1024).
      final utf8Oversized = '000201${'😀' * 300}';
      expect(utf8Oversized.length, lessThan(1024));
      expect(validateStaticQris(utf8Oversized).reason, contains('byte UTF-8'));
    });
  });

  group('buildPermanentDompetkuWebhookUrl', () {
    test('builds HTTPS path endpoint without query parameters', () {
      final url = buildPermanentDompetkuWebhookUrl(
        supabaseUrl: 'https://demo-project.supabase.co/',
        tenantSlug: 'Febrian-Tegal',
      );
      expect(url, 'https://demo-project.supabase.co/functions/v1/dompetku-webhook/febrian-tegal');
      expect(url, isNot(contains('?secret=')));
    });

    test('rejects http, localhost, loopback, query strings, fragments, userinfo, and bad slugs', () {
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'http://demo-project.supabase.co',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://127.0.0.1:54321',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://localhost:54321',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://[::1]:54321',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://demo-project.supabase.co?secret=abc',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://user:pass@demo-project.supabase.co',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://demo-project.supabase.co#frag',
          tenantSlug: 'febrian-tegal',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://demo-project.supabase.co',
          tenantSlug: 'bad/slug?secret=1',
        ),
        isNull,
      );
      expect(
        buildPermanentDompetkuWebhookUrl(
          supabaseUrl: 'https://demo-project.supabase.co',
          tenantSlug: 'ab',
        ),
        isNull,
      );
      for (final badUrl in [
        'https://localhost.',
        'https://sub.localhost',
        'https://127.0.0.2',
        'https://0.0.0.0',
        'https://10.0.0.1',
        'https://172.16.0.1',
        'https://192.168.1.1',
        'https://169.254.169.254',
        'https://[::ffff:127.0.0.1]',
        'https://demo-project.supabase.co.',
        'https://intranet',
        r'https://demo-project.supabase.co\@evil.test',
      ]) {
        expect(
          buildPermanentDompetkuWebhookUrl(supabaseUrl: badUrl, tenantSlug: 'febrian-tegal'),
          isNull,
          reason: 'Expected rejection for $badUrl',
        );
      }
    });

    test('accepts uppercase scheme and custom HTTPS port', () {
      final url = buildPermanentDompetkuWebhookUrl(
        supabaseUrl: 'HTTPS://demo-project.supabase.co:8443',
        tenantSlug: 'febrian-tegal',
      );
      expect(url, 'https://demo-project.supabase.co:8443/functions/v1/dompetku-webhook/febrian-tegal');
    });
  });
}
