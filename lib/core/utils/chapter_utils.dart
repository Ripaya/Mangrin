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

/// Exact per-chapter key used for downloads, bookmarks, and source-specific identity.
String chapterKey(DEpisode episode) =>
    episode.url ?? episode.name ?? episode.episodeNumber;

/// Returns a new list of [chapters] sorted in canonical ascending order
/// (`old → new`). Unparseable chapters (`null`) are placed at the end in their
/// original relative order instead of being treated as chapter `0`.
List<DEpisode> sortChaptersAscending(
  List<DEpisode> chapters, {
  String? title,
}) {
  if (chapters.length <= 1) return List<DEpisode>.from(chapters);
  final indexed = <({int index, double? num, DEpisode ep})>[
    for (var i = 0; i < chapters.length; i++)
      (index: i, num: parseEpisodeNumber(chapters[i], title: title), ep: chapters[i]),
  ];
  indexed.sort((a, b) {
    final na = a.num;
    final nb = b.num;
    if (na == null && nb == null) return a.index.compareTo(b.index);
    if (na == null) return 1;
    if (nb == null) return -1;
    final cmp = na.compareTo(nb);
    return cmp != 0 ? cmp : a.index.compareTo(b.index);
  });
  return [for (final item in indexed) item.ep];
}

/// Returns chapters in canonical ascending order up to and including the
/// highest-ranked chapter present in [selectedKeys].
///
/// Backs the "Read till here" action so marking a chapter covers every earlier
/// chapter regardless of scanlator, language, or source ordering.
List<DEpisode> chaptersUpToSelection(
  List<DEpisode> chapters,
  Set<String> selectedKeys, {
  String? title,
}) {
  if (chapters.isEmpty || selectedKeys.isEmpty) return const [];
  final order = List<int>.generate(chapters.length, (i) => i);
  order.sort((a, b) {
    final na = parseEpisodeNumber(chapters[a], title: title);
    final nb = parseEpisodeNumber(chapters[b], title: title);
    final cmp = (na ?? double.infinity).compareTo(nb ?? double.infinity);
    return cmp != 0 ? cmp : a.compareTo(b);
  });
  var highest = -1;
  for (var rank = 0; rank < order.length; rank++) {
    if (selectedKeys.contains(chapterKey(chapters[order[rank]]))) {
      highest = rank;
    }
  }
  if (highest < 0) return const [];
  return [for (var rank = 0; rank <= highest; rank++) chapters[order[rank]]];
}

/// Canonical chapter number key (e.g. `ch:12` or `ch:12.5`) so read/unread
/// state remains consistent across scanlators, refreshes, and source switches.
String? canonicalChapterNumberKey(DEpisode episode, {String? title}) {
  final n = parseEpisodeNumber(episode, title: title);
  if (n == null || !n.isFinite || n < 0) return null;
  return 'ch:${formatChapterNumber(n)}';
}

/// Canonical number key from a raw parsed chapter number.
String? canonicalNumberKey(double? number) {
  if (number == null || !number.isFinite || number < 0) return null;
  return 'ch:${formatChapterNumber(number)}';
}

/// Returns `true` if [episode] is downloaded under either its exact source key
/// or its canonical chapter number key (`ch:<num>`), so downloads remain
/// visible and usable even after switching sources.
bool isChapterDownloaded(
  DEpisode episode,
  Set<String> downloadedKeys, {
  String? title,
}) {
  if (downloadedKeys.isEmpty) return false;
  if (downloadedKeys.contains(chapterKey(episode))) return true;
  final canonical = canonicalChapterNumberKey(episode, title: title);
  return canonical != null && downloadedKeys.contains(canonical);
}

/// Counts distinct downloaded chapters, avoiding double-counting when both an
/// exact source URL key and its canonical `ch:<num>` alias are stored.
int countOfflineChapters(Set<String> downloadedKeys) {
  if (downloadedKeys.isEmpty) return 0;
  final canonicalCount =
      downloadedKeys.where((k) => k.startsWith('ch:')).length;
  final nonCanonicalCount =
      downloadedKeys.where((k) => !k.startsWith('ch:')).length;
  if (canonicalCount > 0 && nonCanonicalCount > 0) {
    return nonCanonicalCount > canonicalCount ? nonCanonicalCount : canonicalCount;
  }
  return downloadedKeys.length;
}

final _canonicalReadKeyPattern = RegExp(r'^ch:(\d+(?:\.\d+)?)$');

/// Advances a contiguous read watermark using [chaptersRead] plus explicit
/// canonical `ch:<num>` read keys. It stops at the first gap and skips any
/// chapter explicitly marked unread, so out-of-order reads never falsely mark
/// earlier chapters as read.
///
/// When [availableNumbers] is supplied (from the loaded chapter list), gap
/// detection uses the actual chapters present rather than assuming a fixed
/// `1.0` step — so missing chapters (e.g. Ch 12 → Ch 14) do not freeze the
/// watermark, and unread decimals (e.g. Ch 12.5) are not silently skipped.
double advanceChapterReadWatermark({
  required double currentWatermark,
  required double chaptersRead,
  required Set<String> readKeys,
  required Set<String> unreadKeys,
  List<double>? availableNumbers,
}) {
  var watermark = currentWatermark.isFinite && currentWatermark > 0
      ? currentWatermark
      : 0.0;
  final unreadCanonical = <String>{
    for (final raw in unreadKeys) raw.trim().toLowerCase(),
  };
  final readCanonical = <String>{
    for (final raw in readKeys) raw.trim().toLowerCase(),
  };
  final unreadNumbers = <double>[];
  for (final raw in unreadCanonical) {
    final match = _canonicalReadKeyPattern.firstMatch(raw);
    if (match == null) continue;
    final val = double.tryParse(match.group(1)!);
    if (val != null && val.isFinite) unreadNumbers.add(val);
  }
  bool hasUnreadBetween(double from, double to) {
    for (final u in unreadNumbers) {
      if (u > from + 1e-9 && u <= to + 1e-9) return true;
    }
    return false;
  }

  if (availableNumbers != null && availableNumbers.isNotEmpty) {
    final sortedAvailable = availableNumbers
        .where((n) => n.isFinite && n > 0)
        .toList()
      ..sort();
    for (final value in sortedAvailable) {
      if (value <= watermark + 1e-9) continue;
      final canonical = 'ch:${formatChapterNumber(value)}';
      if (unreadCanonical.contains(canonical)) break;
      final isRead =
          readCanonical.contains(canonical) || value <= chaptersRead + 1e-9;
      if (!isRead) break;
      watermark = value;
    }
    return watermark;
  }

  if (chaptersRead.isFinite &&
      chaptersRead > watermark + 1e-9 &&
      chaptersRead <= watermark + 1.0 + 1e-9) {
    if (!hasUnreadBetween(watermark, chaptersRead)) {
      watermark = chaptersRead;
    }
  }

  final candidates = <double>[];
  for (final raw in readKeys) {
    final match = _canonicalReadKeyPattern.firstMatch(raw.trim().toLowerCase());
    if (match == null) continue;
    final value = double.tryParse(match.group(1)!);
    if (value == null || !value.isFinite) continue;
    if (value <= watermark + 1e-9) continue;
    final canonical = 'ch:${formatChapterNumber(value)}';
    if (unreadCanonical.contains(canonical)) continue;
    candidates.add(value);
  }
  candidates.sort();
  for (final value in candidates) {
    if (value > watermark + 1.0 + 1e-9) break;
    if (hasUnreadBetween(watermark, value)) break;
    watermark = value;
  }
  return watermark;
}

/// Computes the displayed unread count for a tracked entry consistently across
/// Stack filters, sorting, cards, and list rows.
int computeUnreadCount({
  int? totalChapters,
  required double chaptersRead,
  double? chapterReadWatermark,
  int? explicitUnreadCount,
}) {
  if (explicitUnreadCount != null) return explicitUnreadCount;
  if (totalChapters != null && totalChapters > 0) {
    final baseline = chapterReadWatermark ?? chaptersRead;
    return (totalChapters - baseline).round().clamp(0, 99999);
  }
  return 0;
}

/// Formats a calendar reading date (e.g. `Jan 2, 2024`) consistently across
/// Content View, Tracking sheets, and Stack editors.
String formatReadingDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final m = months[(date.month - 1).clamp(0, 11)];
  return '$m ${date.day}, ${date.year}';
}

/// Returns a human-readable upload/added date label for [rawDate], supporting
/// ISO-8601 strings, epoch seconds, and epoch milliseconds.
String? formatChapterUploadDate(String? rawDate, {DateTime? now}) {
  final raw = rawDate?.trim() ?? '';
  if (raw.isEmpty) return null;

  DateTime? parsed;
  final asInt = int.tryParse(raw);
  if (asInt != null) {
    // Heuristic: values >= 1e12 are milliseconds, otherwise seconds.
    final ms = asInt >= 1000000000000 ? asInt : asInt * 1000;
    if (ms > 0) {
      parsed = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    }
  } else {
    parsed = DateTime.tryParse(raw)?.toLocal();
  }

  if (parsed == null) {
    // Return cleaned raw date string if already human-formatted by source.
    return raw.length <= 24 ? raw : raw.substring(0, 24);
  }

  final ref = now ?? DateTime.now();
  final diff = ref.difference(parsed);
  if (!diff.isNegative) {
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
  }

  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final m = months[(parsed.month - 1).clamp(0, 11)];
  return '$m ${parsed.day}, ${parsed.year}';
}

/// Single source of truth for whether [episode] is marked read.
///
/// Priority order:
/// 1. Explicit `unreadKeys` (exact key OR canonical `ch:<num>` key) always wins.
/// 2. Explicit `readKeys` (exact key OR canonical `ch:<num>` key) wins next.
/// 3. Optional numeric baseline: [chapterReadWatermark] if provided (explicit
///    contiguous/imported progress), otherwise [chaptersRead] for legacy/tracker
///    entries. When a user reads out-of-order chapters (e.g. jumps to Ch 10),
///    callers keep [chapterReadWatermark] untouched so Ch 1–9 stay unread!
bool isChapterMarkedRead(
  DEpisode episode, {
  double chaptersRead = 0,
  double? chapterReadWatermark,
  Set<String> readKeys = const {},
  Set<String> unreadKeys = const {},
  String? title,
}) {
  final key = chapterKey(episode);
  final numKey = canonicalChapterNumberKey(episode, title: title);

  if (unreadKeys.contains(key)) return false;
  if (numKey != null && unreadKeys.contains(numKey)) return false;

  if (readKeys.contains(key)) return true;
  if (numKey != null && readKeys.contains(numKey)) return true;

  final baseline = chapterReadWatermark ?? chaptersRead;
  if (baseline <= 0) return false;
  final number = parseEpisodeNumber(episode, title: title);
  return number != null && number > 0 && number <= baseline + 1e-9;
}

/// Counts unread chapters using the exact same [isChapterMarkedRead] logic.
int countUnreadChapters(
  List<DEpisode> chapters, {
  double chaptersRead = 0,
  double? chapterReadWatermark,
  Set<String> readKeys = const {},
  Set<String> unreadKeys = const {},
  String? title,
}) {
  var count = 0;
  for (final ep in chapters) {
    if (!isChapterMarkedRead(
      ep,
      chaptersRead: chaptersRead,
      chapterReadWatermark: chapterReadWatermark,
      readKeys: readKeys,
      unreadKeys: unreadKeys,
      title: title,
    )) {
      count++;
    }
  }
  return count;
}

/// Chooses the chapter that should open when the user taps "Read".
int nextUnreadChapterIndex(
  List<DEpisode> chapters,
  double chaptersRead, {
  double? chapterReadWatermark,
  Set<String> readKeys = const {},
  Set<String> unreadKeys = const {},
  String? title,
}) {
  if (chapters.isEmpty) return 0;

  final numbers = chapters
      .map((e) => parseEpisodeNumber(e, title: title))
      .toList();
  final first = numbers.first;
  final last = numbers.last;
  final isNewestFirst = first != null && last != null && first > last;

  final unread = <int>[];
  for (var i = 0; i < chapters.length; i++) {
    if (!isChapterMarkedRead(
      chapters[i],
      chaptersRead: chaptersRead,
      chapterReadWatermark: chapterReadWatermark,
      readKeys: readKeys,
      unreadKeys: unreadKeys,
      title: title,
    )) {
      unread.add(i);
    }
  }
  if (unread.isEmpty) {
    return isNewestFirst ? 0 : chapters.length - 1;
  }

  final baseline = chapterReadWatermark ?? chaptersRead;
  if (baseline > 0) {
    int? nextAfterProgress;
    double? nextAfterProgressNum;
    for (final i in unread) {
      final n = numbers[i];
      if (n == null || n <= baseline + 1e-9) continue;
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

/// Summary of scanlator coverage and continuation availability beyond the
/// primary scanlator's latest chapter.
class ScanlatorContinuityInfo {
  const ScanlatorContinuityInfo({
    required this.chapterCounts,
    this.primaryScanlator,
    this.primaryMaxChapter,
    this.overallMaxChapter,
    this.continuationScanlators = const [],
  });

  final Map<String, int> chapterCounts;
  final String? primaryScanlator;
  final double? primaryMaxChapter;
  final double? overallMaxChapter;
  final List<String> continuationScanlators;

  bool get hasContinuation =>
      primaryScanlator != null &&
      primaryMaxChapter != null &&
      overallMaxChapter != null &&
      overallMaxChapter! > primaryMaxChapter! + 1e-6 &&
      continuationScanlators.isNotEmpty;
}

/// Analyses raw chapter maps to pick the scanlator with the most distinct
/// chapters and identify other scanlators that posted further ahead.
ScanlatorContinuityInfo analyzeScanlatorContinuity(
  List<Map<String, dynamic>> rawChapters, {
  String? preferredScanlator,
}) {
  final byScanlator = <String, Set<String>>{};
  final maxByScanlator = <String, double>{};
  double? overallMax;

  for (final raw in rawChapters) {
    final scan = (raw['scanlator']?.toString() ?? '').trim();
    final numVal = parseChapterValue(
      raw['number']?.toString(),
      fallbackText: raw['name']?.toString(),
    );
    if (numVal != null && (overallMax == null || numVal > overallMax)) {
      overallMax = numVal;
    }
    if (scan.isEmpty) continue;
    final key = numVal != null
        ? 'ch:${formatChapterNumber(numVal)}'
        : (raw['id']?.toString() ?? raw['name']?.toString() ?? '');
    if (key.isNotEmpty) {
      byScanlator.putIfAbsent(scan, () => <String>{}).add(key);
    }
    if (numVal != null) {
      final prev = maxByScanlator[scan];
      if (prev == null || numVal > prev) maxByScanlator[scan] = numVal;
    }
  }

  final counts = <String, int>{
    for (final e in byScanlator.entries) e.key: e.value.length,
  };

  String? primary;
  final prefTrim = preferredScanlator?.trim();
  if (prefTrim != null && prefTrim.isNotEmpty) {
    for (final s in counts.keys) {
      if (s.toLowerCase() == prefTrim.toLowerCase()) {
        primary = s;
        break;
      }
    }
  }
  if (primary == null && counts.isNotEmpty) {
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        final ma = maxByScanlator[a.key] ?? 0;
        final mb = maxByScanlator[b.key] ?? 0;
        return mb.compareTo(ma);
      });
    primary = sorted.first.key;
  }

  final primaryMax = primary != null ? maxByScanlator[primary] : null;
  final continuations = <String>[];
  if (primary != null && primaryMax != null) {
    final entries = maxByScanlator.entries
        .where((e) => e.key != primary && e.value > primaryMax + 1e-6)
        .toList()
      ..sort((a, b) {
        final byMax = b.value.compareTo(a.value);
        if (byMax != 0) return byMax;
        return (counts[b.key] ?? 0).compareTo(counts[a.key] ?? 0);
      });
    for (final e in entries) {
      continuations.add(e.key);
    }
  }

  return ScanlatorContinuityInfo(
    chapterCounts: counts,
    primaryScanlator: primary,
    primaryMaxChapter: primaryMax,
    overallMaxChapter: overallMax,
    continuationScanlators: continuations,
  );
}
