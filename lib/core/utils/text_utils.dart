/// Utilities for sanitizing RSS/API text and formatting dates without heavy deps.
class TextUtils {
  const TextUtils._();

  static const Map<String, String> _namedEntities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'mdash': '—',
    'ndash': '–',
    'hellip': '…',
    'lsquo': '‘',
    'rsquo': '’',
    'ldquo': '“',
    'rdquo': '”',
    'times': '×',
  };

  /// Strips HTML tags and decodes up to two passes of HTML entities
  /// (MAL RSS commonly double-encodes entities such as `&amp;#039;`).
  static String cleanHtmlText(String raw) {
    if (raw.isEmpty) return '';
    var text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ');

    for (var pass = 0; pass < 2; pass++) {
      final decoded = _decodeEntitiesOnce(text);
      if (decoded == text) break;
      text = decoded;
    }

    return text
        .replaceAll(RegExp(r'[ \t\r]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static String _decodeEntitiesOnce(String input) {
    return input.replaceAllMapped(
      RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);'),
      (match) {
        final token = match.group(1)!;
        if (token.startsWith('#x') || token.startsWith('#X')) {
          final code = int.tryParse(token.substring(2), radix: 16);
          if (code == null || code < 0 || code > 0x10FFFF) {
            return match.group(0)!;
          }
          return String.fromCharCode(code);
        }
        if (token.startsWith('#')) {
          final code = int.tryParse(token.substring(1));
          if (code == null || code < 0 || code > 0x10FFFF) {
            return match.group(0)!;
          }
          return String.fromCharCode(code);
        }
        return _namedEntities[token.toLowerCase()] ?? match.group(0)!;
      },
    );
  }

  static const Map<String, int> _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Parses an RFC-822 / RSS pubDate such as `Thu, 17 Dec 2026 04:21:23 -0800`.
  static DateTime? parseRssDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso;

    final match = RegExp(
      r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})(?:\s+([+-]\d{4}|GMT|UTC))?',
    ).firstMatch(trimmed);
    if (match == null) return null;

    final day = int.tryParse(match.group(1)!);
    final month = _months[match.group(2)!.toLowerCase()];
    final year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = int.tryParse(match.group(6)!);
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }

    var utc = DateTime.utc(year, month, day, hour, minute, second);
    final tz = match.group(7);
    if (tz != null && (tz.startsWith('+') || tz.startsWith('-'))) {
      final sign = tz.startsWith('-') ? -1 : 1;
      final tzHours = int.tryParse(tz.substring(1, 3)) ?? 0;
      final tzMins = int.tryParse(tz.substring(3, 5)) ?? 0;
      final offset = Duration(hours: tzHours, minutes: tzMins) * sign;
      utc = utc.subtract(offset);
    }
    return utc.toLocal();
  }

  /// Formats a [DateTime] into a compact editorial relative timestamp.
  static String formatRelativeTime(DateTime? date, {DateTime? now}) {
    if (date == null) return '';
    final reference = now ?? DateTime.now();
    final diff = reference.difference(date);
    if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';

    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${monthNames[date.month - 1]} ${date.day}';
  }
}
