const List<({String key, String label})> kIndonesianWeekdays = [
  (key: 'monday', label: 'Senin'),
  (key: 'tuesday', label: 'Selasa'),
  (key: 'wednesday', label: 'Rabu'),
  (key: 'thursday', label: 'Kamis'),
  (key: 'friday', label: 'Jumat'),
  (key: 'saturday', label: 'Sabtu'),
  (key: 'sunday', label: 'Minggu'),
];

String formatRupiah(num amount) {
  if (!amount.isFinite) return 'Rp 0';
  final rounded = amount.round();
  final isNegative = rounded < 0;
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromRight = digits.length - i;
    buffer.write(digits[i]);
    if (fromRight > 1 && fromRight % 3 == 1) {
      buffer.write('.');
    }
  }
  return isNegative ? '-Rp $buffer' : 'Rp $buffer';
}

String formatPostgresTime(String rawTime) {
  final trimmed = rawTime.trim();
  if (trimmed.isEmpty) return '--.--';
  final parts = trimmed.split(':');
  if (parts.length < 2) return trimmed;
  final hour = parts[0].padLeft(2, '0');
  final minute = parts[1].padLeft(2, '0');
  return '$hour.$minute';
}

String indonesianWeekday(String? day) {
  final key = day?.trim().toLowerCase() ?? '';
  for (final entry in kIndonesianWeekdays) {
    if (entry.key == key) return entry.label;
  }
  return '';
}

String currentWeekdayKeyWib([DateTime? nowUtc]) {
  final wib = (nowUtc ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  // DateTime.weekday: 1 = Monday .. 7 = Sunday
  return kIndonesianWeekdays[wib.weekday - 1].key;
}

String formatTimeWib(DateTime utcOrLocal) {
  final wib = utcOrLocal.toUtc().add(const Duration(hours: 7));
  final hh = wib.hour.toString().padLeft(2, '0');
  final mm = wib.minute.toString().padLeft(2, '0');
  return '$hh.$mm WIB';
}

String formatDistanceKm(double km) {
  if (!km.isFinite || km < 0) return '';
  if (km < 1.0) return '${(km * 1000).round()} m';
  return '${km.toStringAsFixed(1)} km';
}

bool isSafeExternalUri(Uri? uri) {
  if (uri == null) return false;
  if (uri.scheme.toLowerCase() != 'https') return false;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return false;
  final raw = uri.toString();
  if (raw.contains(r'\') || raw.contains(' ') || raw.contains('\n') || raw.contains('\r')) {
    return false;
  }
  return true;
}

bool isAllowedGoogleMapsUri(Uri? uri) {
  if (!isSafeExternalUri(uri)) return false;
  final host = uri!.host.toLowerCase();
  final path = uri.path.toLowerCase();
  if (host == 'maps.app.goo.gl' || host == 'maps.google.com') return true;
  final isMapsPath = path == '/maps' || path.startsWith('/maps/');
  if (host == 'goo.gl') return isMapsPath;
  if (host == 'google.com' ||
      host == 'www.google.com' ||
      host == 'google.co.id' ||
      host == 'www.google.co.id') {
    return isMapsPath;
  }
  return false;
}

bool isAllowedWhatsAppUri(Uri? uri) {
  if (!isSafeExternalUri(uri)) return false;
  final host = uri!.host.toLowerCase();
  return host == 'wa.me' || host == 'api.whatsapp.com';
}

bool isAllowedInstagramUri(Uri? uri) {
  if (!isSafeExternalUri(uri)) return false;
  final host = uri!.host.toLowerCase();
  return host == 'instagram.com' || host == 'www.instagram.com';
}

final RegExp _uuidRegex = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

bool isValidUuid(String value) => _uuidRegex.hasMatch(value.trim());

final RegExp _controlAndBidiRegex = RegExp(
  r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]',
);

final RegExp _whitespaceRunRegex = RegExp(r'[ \r\n\t]+');

/// Strips control/bidi characters, collapses line breaks, trims, and clamps by Unicode runes.
String sanitizeNoteText(String? raw, {int maxChars = 250}) {
  if (raw == null || raw.isEmpty || maxChars <= 0) return '';
  final cleaned = raw
      .replaceAll(_controlAndBidiRegex, '')
      .replaceAll(_whitespaceRunRegex, ' ')
      .trim();
  final runes = cleaned.runes;
  if (runes.length <= maxChars) return cleaned;
  return String.fromCharCodes(runes.take(maxChars)).trimRight();
}
