import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ARB localization parity', () {
    final idMap = jsonDecode(File('lib/l10n/app_id.arb').readAsStringSync()) as Map<String, dynamic>;
    final enMap = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>;

    final idKeys = idMap.keys.where((k) => !k.startsWith('@')).toSet();
    final enKeys = enMap.keys.where((k) => !k.startsWith('@')).toSet();
    final placeholderPattern = RegExp(r'\{([A-Za-z0-9_]+)\}');

    test('app_id.arb and app_en.arb share identical key sets', () {
      expect(idKeys.difference(enKeys), isEmpty, reason: 'Keys missing from app_en.arb');
      expect(enKeys.difference(idKeys), isEmpty, reason: 'Keys missing from app_id.arb');
    });

    test('no translation value is empty or whitespace-only', () {
      for (final key in idKeys) {
        expect(idMap[key].toString().trim(), isNotEmpty, reason: 'Empty app_id value for $key');
        expect(enMap[key].toString().trim(), isNotEmpty, reason: 'Empty app_en value for $key');
      }
    });

    test('placeholders match across locales and @placeholders metadata', () {
      for (final key in idKeys) {
        final idPlaceholders = placeholderPattern
            .allMatches(idMap[key].toString())
            .map((m) => m.group(1)!)
            .toSet();
        final enPlaceholders = placeholderPattern
            .allMatches(enMap[key].toString())
            .map((m) => m.group(1)!)
            .toSet();
        expect(enPlaceholders, equals(idPlaceholders), reason: 'Placeholder mismatch for $key');

        if (idPlaceholders.isNotEmpty) {
          final meta = idMap['@$key'] as Map<String, dynamic>?;
          final declared = (meta?['placeholders'] as Map<String, dynamic>?)?.keys.toSet() ?? <String>{};
          expect(
            declared,
            equals(idPlaceholders),
            reason: 'Missing or mismatched @placeholders metadata for $key in app_id.arb',
          );
        }
      }
    });

    test('inline footer connectors keep trailing whitespace in both locales', () {
      final trailingWhitespace = RegExp(r'\s$');
      expect(trailingWhitespace.hasMatch(idMap['termFooterPre'].toString()), isTrue);
      expect(trailingWhitespace.hasMatch(enMap['termFooterPre'].toString()), isTrue);
      expect(trailingWhitespace.hasMatch(idMap['termFooterAnd'].toString()), isTrue);
      expect(trailingWhitespace.hasMatch(enMap['termFooterAnd'].toString()), isTrue);
    });
  });
}
