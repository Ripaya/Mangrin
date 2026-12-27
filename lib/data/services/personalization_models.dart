part of 'personalization_service.dart';

/// Descriptor for a targeted remote discovery query derived from the user's
/// active [UserTasteProfile].
class PersonalizedQuery {
  const PersonalizedQuery({
    this.genres = const [],
    this.tags = const [],
    this.formatFilter,
    this.sort = const ['SCORE_DESC', 'POPULARITY_DESC'],
    this.perPage = 36,
  });

  final List<String> genres;
  final List<String> tags;
  final MediaFormat? formatFilter;
  final List<String> sort;
  final int perPage;

  bool get isEmpty => genres.isEmpty && tags.isEmpty && formatFilter == null;

  String get cacheKeyPart {
    final g = ([...genres]..sort()).join(',');
    final t = ([...tags]..sort()).join(',');
    final f = formatFilter?.name ?? 'all';
    final s = sort.join(',');
    return '$f|$g|$t|$s';
  }
}

/// Immutable snapshot of a user's inferred reading taste across genres,
/// genre pairs, tags, formats, creators (staff), recent mood drift, and
/// publishing status.
///
/// Every affinity value is normalized to `[-1.0, 1.0]` using `tanh` so high
/// volume in a single genre cannot drown out secondary preferences, and negative
/// signals (dropped titles, low ratings, "Not interested") actively suppress
/// matching content.
class UserTasteProfile {
  const UserTasteProfile({
    this.genreAffinities = const {},
    this.genreLabels = const {},
    this.pairAffinities = const {},
    this.tagAffinities = const {},
    this.tagLabels = const {},
    this.formatAffinities = const {},
    this.formatShares = const {},
    this.staffAffinities = const {},
    this.statusAffinities = const {},
    this.topGenres = const [],
    this.recentTopGenres = const [],
    this.topTags = const [],
    this.avoidedGenres = const [],
    this.topFormat,
    this.preferredScore,
    this.signalStrength = 0.0,
    this.excludedIds = const {},
    this.droppedIds = const {},
    this.dismissedIds = const {},
    this.signature = 'cold',
  });

  static const UserTasteProfile empty = UserTasteProfile();

  /// Lowercase genre key -> affinity in `[-1.0, 1.0]`.
  final Map<String, double> genreAffinities;

  /// Lowercase genre key -> display/API-cased genre name.
  final Map<String, String> genreLabels;

  /// Sorted lowercase genre-pair key (`"a+b"`) -> synergy affinity in `[-1.0, 1.0]`.
  final Map<String, double> pairAffinities;

  /// Lowercase tag key -> affinity in `[-1.0, 1.0]`.
  final Map<String, double> tagAffinities;

  /// Lowercase tag key -> display/API-cased tag name.
  final Map<String, String> tagLabels;

  /// Media format -> affinity in `[-1.0, 1.0]`.
  final Map<MediaFormat, double> formatAffinities;

  /// Media format -> share of positive format weight in `[0.0, 1.0]`.
  final Map<MediaFormat, double> formatShares;

  /// Lowercase staff/creator name -> affinity in `[-1.0, 1.0]`.
  final Map<String, double> staffAffinities;

  /// Publishing status -> affinity in `[-1.0, 1.0]`.
  final Map<PublishingStatus, double> statusAffinities;

  /// Top positive API-cased genres ordered strongest-first (blended with recent drift).
  final List<String> topGenres;

  /// Strongest API-cased genres active in the recent 14-day mood window.
  final List<String> recentTopGenres;

  /// Top positive API-cased tags ordered strongest-first.
  final List<String> topTags;

  /// Strongly negative API-cased genres ordered most-disliked-first.
  final List<String> avoidedGenres;

  /// Strongest preferred format when clear positive signal exists.
  final MediaFormat? topFormat;

  /// Weighted mean score (`0.0..10.0`) of titles the user liked/completed.
  final double? preferredScore;

  /// Confidence level in `[0.0, 1.0]` reflecting amount of reading signal.
  final double signalStrength;

  /// Titles already in Stack, started (`chaptersRead > 0`), dropped, or dismissed.
  final Set<String> excludedIds;

  /// Titles explicitly dropped (demoted in broad search and excluded from recs).
  final Set<String> droppedIds;

  /// Titles explicitly marked "Not interested" by the user.
  final Set<String> dismissedIds;

  /// Compact fingerprint of the taste seeds used to invalidate cached queries.
  final String signature;

  bool get isEmpty => signalStrength < 0.01;

  /// Concise list of up to 4 inferred traits suitable for compact UI pills.
  List<String> get topTraits {
    final out = <String>[];
    for (final g in topGenres.take(2)) {
      if (!out.contains(g)) out.add(g);
    }
    if (topFormat != null && (formatShares[topFormat!] ?? 0.0) >= 0.48) {
      final label = topFormat!.label;
      if (!out.contains(label)) out.add(label);
    }
    for (final t in topTags) {
      if (out.length >= 4) break;
      if (!out.contains(t)) out.add(t);
    }
    for (final g in topGenres.skip(2)) {
      if (out.length >= 4) break;
      if (!out.contains(g)) out.add(g);
    }
    return out;
  }
}

class _DecayedBucket {
  const _DecayedBucket({
    required this.weight,
    required this.updatedAtMs,
    this.label,
  });

  final double weight;
  final int updatedAtMs;
  final String? label;

  double decayedAt(int nowMs, double halfLifeDays) {
    final elapsedDays = (nowMs - updatedAtMs) / Duration.millisecondsPerDay;
    if (elapsedDays <= 0) return weight;
    return weight * _halfLifeFactor(elapsedDays, halfLifeDays);
  }

  Map<String, dynamic> toJson() => {
        'w': double.parse(weight.toStringAsFixed(4)),
        't': updatedAtMs,
        if (label != null && label!.isNotEmpty) 'l': label,
      };

  static _DecayedBucket? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final w = (raw['w'] as num?)?.toDouble();
    final t = (raw['t'] as num?)?.toInt();
    if (w == null || !w.isFinite || t == null) return null;
    final label = raw['l']?.toString().trim();
    return _DecayedBucket(
      weight: w,
      updatedAtMs: t,
      label: (label == null || label.isEmpty) ? null : label,
    );
  }
}

double _halfLifeFactor(double elapsedDays, double halfLifeDays) {
  if (elapsedDays <= 0 || halfLifeDays <= 0) return 1.0;
  final ratio = elapsedDays / halfLifeDays;
  return _powHalf(ratio).clamp(0.0, 1.0);
}

double _powHalf(double exponent) {
  if (exponent <= 0) return 1.0;
  if (exponent >= 30) return 0.0;
  // ln(2) = 0.6931471805599453
  return _expImpl(-0.6931471805599453 * exponent);
}

/// Exact persisted snapshot of a user's upvote (`+1`) or downvote (`-1`) on a
/// title so unvoting or flipping applies exact delta reversal without drift.
class _TitleVoteRecord {
  const _TitleVoteRecord({
    required this.direction,
    required this.genres,
    required this.genreLabels,
    required this.pairs,
    required this.tags,
    required this.tagLabels,
    required this.format,
    required this.updatedAtMs,
  });

  /// `+1` for upvote, `-1` for downvote.
  final int direction;
  final List<String> genres;
  final Map<String, String> genreLabels;
  final List<String> pairs;
  final List<String> tags;
  final Map<String, String> tagLabels;
  final MediaFormat format;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
        'd': direction,
        'g': genres,
        if (genreLabels.isNotEmpty) 'gl': genreLabels,
        if (pairs.isNotEmpty) 'p': pairs,
        'tg': tags,
        if (tagLabels.isNotEmpty) 'tl': tagLabels,
        'f': format.name,
        't': updatedAtMs,
      };

  static _TitleVoteRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final d = (raw['d'] as num?)?.toInt();
    if (d == null || (d != 1 && d != -1)) return null;
    final t = (raw['t'] as num?)?.toInt() ?? 0;
    final genres = (raw['g'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final rawGenreLabels = raw['gl'];
    final genreLabels = <String, String>{
      if (rawGenreLabels is Map)
        for (final e in rawGenreLabels.entries)
          e.key.toString(): e.value.toString(),
    };
    final pairs = (raw['p'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final tags = (raw['tg'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final rawTagLabels = raw['tl'];
    final tagLabels = <String, String>{
      if (rawTagLabels is Map)
        for (final e in rawTagLabels.entries)
          e.key.toString(): e.value.toString(),
    };
    return _TitleVoteRecord(
      direction: d,
      genres: genres,
      genreLabels: genreLabels,
      pairs: pairs,
      tags: tags,
      tagLabels: tagLabels,
      format: MediaFormat.fromKey(raw['f']?.toString()),
      updatedAtMs: t,
    );
  }
}
