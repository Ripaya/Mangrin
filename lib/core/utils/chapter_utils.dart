import '../../data/models/source_models.dart';

final _volumePattern = RegExp(
  r'\b(?:v|ver|version|vol|volume|season|s)\.?\s*\d+',
  caseSensitive: false,
);
final _chapterPattern = RegExp(
  r'(?:chapter|chap|ch|episode|ep)\.?\s*[#:\-]?\s*(\d+(?:[.,]\d+)?)',
  caseSensitive: false,
);
final _numberPattern = RegExp(r'(\d+(?:[.,]\d+)?)');

double? _parseToken(String raw) {
  final text = raw.replaceAll(',', '.').trim();
  if (text.isEmpty) return null;
  final direct = double.tryParse(text);
  if (direct != null && direct.isFinite) return direct;
  var cleaned = text.replaceAll(_volumePattern, ' ');
  final chapterMatch = _chapterPattern.firstMatch(cleaned);
  final candidate = chapterMatch?.group(1) ?? _numberPattern.firstMatch(cleaned)?.group(1);
  if (candidate == null) return null;
  final value = double.tryParse(candidate.replaceAll(',', '.'));
  if (value == null || !value.isFinite) return null;
  return value;
}

/// Parses a chapter/episode number from an extension's episode number field,
/// tolerating labels such as `Chapter 12.5`, `Ch. 4`, or comma decimals.
double? parseChapterValue(String? episodeNumber, {String? fallbackText}) {
  final primary = _parseToken(episodeNumber?.trim() ?? '');
  if (primary != null) return primary;
  final fallback = _parseToken(fallbackText?.trim() ?? '');
  if (fallback != null) return fallback;
  return null;
}

/// Resolves the chapter number for [episode], falling back to the episode title
/// and the bridge's chapter-number recognition when the number field is empty.
double? parseEpisodeNumber(DEpisode episode, {String? title}) {
  final parsed = parseChapterValue(episode.episodeNumber, fallbackText: episode.name);
  if (parsed != null && parsed >= 0) return parsed;
  final name = episode.name?.trim() ?? '';
  if (name.isNotEmpty) {
    final byName = _parseToken(name);
    if (byName != null && byName >= 0) return byName;
    if (title != null && title.trim().isNotEmpty) {
      final escaped = RegExp.escape(title.trim());
      final stripped = name.replaceFirst(RegExp('^$escaped\\s*[:\\-–—]?\\s*', caseSensitive: false), '');
      final byStripped = _parseToken(stripped);
      if (byStripped != null && byStripped >= 0) return byStripped;
    }
  }
  return parsed;
}

String formatChapterNumber(double? value) {
  if (value == null || !value.isFinite) return '';
  if ((value - value.roundToDouble()).abs() < 1e-9) {
    return value.round().toString();
  }
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String formatChapterValue(double? value) => formatChapterNumber(value);

String chapterKey(DEpisode episode) =>
    episode.url ?? episode.name ?? episode.episodeNumber;

bool isChapterMarkedRead(
  DEpisode episode, {
  double chaptersRead = 0,
  Set<String> readKeys = const {},
  Set<String> unreadKeys = const {},
}) {
  final key = chapterKey(episode);
  if (unreadKeys.contains(key)) return false;
  if (readKeys.contains(key)) return true;
  final number = parseChapterValue(episode.episodeNumber, fallbackText: episode.name);
  return number != null && number > 0 && number <= chaptersRead + 1e-9;
}

/// Chooses the chapter that should open when the user taps "Read".
int nextUnreadChapterIndex(
  List<DEpisode> chapters,
  double chaptersRead, {
  Set<String> readKeys = const {},
  Set<String> unreadKeys = const {},
}) {
  if (chapters.isEmpty) return 0;

  final numbers = chapters
      .map((e) => parseChapterValue(e.episodeNumber, fallbackText: e.name))
      .toList();
  final first = numbers.first;
  final last = numbers.last;
  final isNewestFirst = first != null && last != null && first > last;

  final unread = <int>[];
  for (var i = 0; i < chapters.length; i++) {
    if (!isChapterMarkedRead(
      chapters[i],
      chaptersRead: chaptersRead,
      readKeys: readKeys,
      unreadKeys: unreadKeys,
    )) {
      unread.add(i);
    }
  }
  if (unread.isEmpty) {
    return isNewestFirst ? 0 : chapters.length - 1;
  }

  if (chaptersRead > 0) {
    int? nextAfterProgress;
    double? nextAfterProgressNum;
    for (final i in unread) {
      final n = numbers[i];
      if (n == null || n <= chaptersRead + 1e-9) continue;
      if (nextAfterProgressNum == null || n < nextAfterProgressNum) {
        nextAfterProgressNum = n;
        nextAfterProgress = i;
      }
    }
    if (nextAfterProgress != null) return nextAfterProgress;
  }

  int? firstByNumber;
  double? firstByNumberValue;
  for (final i in unread) {
    final n = numbers[i];
    if (n == null) continue;
    if (firstByNumberValue == null || n < firstByNumberValue) {
      firstByNumberValue = n;
      firstByNumber = i;
    }
  }
  if (firstByNumber != null) return firstByNumber;
  return unread.first;
}
