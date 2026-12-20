final RegExp _csvControlAndInvisibleRegex = RegExp(
  r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF]',
);

final RegExp _csvLineBreakRegex = RegExp(r'[\r\n]+');
final RegExp _csvLeadingUnicodeWsRegex = RegExp(
  r'^[ \t\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]+',
);
final RegExp _strictNumericLiteralRegex = RegExp(r'^-?\d+(?:\.\d+)?$');

/// Neutralizes spreadsheet formula-injection payloads (OWASP CSV Injection mitigation).
String neutralizeCsvFormulaCell(String raw) {
  final startsRawDangerous = raw.startsWith('\t') || raw.startsWith('\r') || raw.startsWith('\n');
  final flattened = raw
      .replaceAll(_csvControlAndInvisibleRegex, '')
      .replaceAll(_csvLineBreakRegex, ' ');
  if (startsRawDangerous) {
    return "'$flattened";
  }
  final trimmedLeft = flattened.replaceFirst(_csvLeadingUnicodeWsRegex, '');
  if (trimmedLeft.isEmpty) return flattened;
  final first = trimmedLeft[0];
  if (first == '=' ||
      first == '+' ||
      first == '-' ||
      first == '@' ||
      first == '\t' ||
      first == '\r' ||
      first == '\uFF1D' ||
      first == '\uFF0B' ||
      first == '\uFF0D' ||
      first == '\uFF20') {
    return "'$flattened";
  }
  return flattened;
}

/// Escapes a single CSV field following RFC 4180, optionally neutralizing formulas.
String encodeCsvField(String value, {bool neutralizeFormula = true}) {
  final prepared = neutralizeFormula ? neutralizeCsvFormulaCell(value) : value;
  if (prepared.contains('"') ||
      prepared.contains(',') ||
      prepared.contains('\n') ||
      prepared.contains('\r')) {
    return '"${prepared.replaceAll('"', '""')}"';
  }
  return prepared;
}

/// Builds a CRLF-delimited RFC 4180 CSV document with optional UTF-8 BOM for Excel.
/// Numeric cells bypass formula prefixing only when matching a strict decimal literal.
String buildCsvDocument({
  required List<String> headers,
  required List<List<({String value, bool isNumeric})>> rows,
  bool includeUtf8Bom = true,
}) {
  final buf = StringBuffer();
  if (includeUtf8Bom) {
    buf.write('\uFEFF');
  }
  buf.write(headers.map(encodeCsvField).join(','));
  for (final row in rows) {
    buf
      ..write('\r\n')
      ..write(
        row
            .map(
              (cell) => encodeCsvField(
                cell.value,
                neutralizeFormula:
                    !(cell.isNumeric && _strictNumericLiteralRegex.hasMatch(cell.value)),
              ),
            )
            .join(','),
      );
  }
  buf.write('\r\n');
  return buf.toString();
}
