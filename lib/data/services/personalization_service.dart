import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../models/publishing_status.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../repositories/library_repository.dart';
import 'history_service.dart';
import 'voting/vote_models.dart';

part 'personalization_models.dart';

double _expImpl(double x) => math.exp(x);

double _tanh(double x) {
  if (x >= 10.0) return 1.0;
  if (x <= -10.0) return -1.0;
  final e2x = math.exp(2.0 * x);
  return (e2x - 1.0) / (e2x + 1.0);
}

/// On-device, privacy-respecting personalization engine that learns what the
/// user reads, rates, drops, dismisses, searches, opens, and taps.
///
/// Signals combined:
/// - Live explicit signals from [LibraryRepository] (`status`, `rating`,
///   chapter depth, re-reads, bookmarks, recency, and negative `dropped` /
///   low-rating signals).
/// - Genre-pair synergy (learns combinations like `Action+Fantasy` vs
///   `Romance+Comedy` instead of scoring genres strictly independently).
/// - Recent 14-day mood drift blended softly with long-term taste.
/// - Corpus ubiquity lift damping (prevents common mainstream genres from
///   drowning out distinctive preferences).
/// - Existing [HistoryService] activity for titles not yet in the library.
/// - Persisted decayed behavioral signals (search filters, views, reads,
///   carousel taps, "More like this" boosts, "Not interested" dismissals, and
///   impression fatigue) completely paused while incognito or disabled.
class PersonalizationService extends ChangeNotifier {
  PersonalizationService({
    this._prefs,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static final PersonalizationService shared = PersonalizationService();

  static const double _behaviorHalfLifeDays = 30.0;
  static const double _recentHalfLifeDays = 10.0;
  static const double _libraryHalfLifeDays = 90.0;
  static const double _fatigueHalfLifeDays = 14.0;
  static const double _minBucketEpsilon = 0.02;

  static const int _maxGenreBuckets = 48;
  static const int _maxPairBuckets = 96;
  static const int _maxTagBuckets = 96;
  static const int _maxFormatBuckets = 12;
  static const int _maxStaffBuckets = 96;
  static const int _maxFatigueBuckets = 140;
  static const int _maxDismissedEntries = 200;
  static const int _maxCooldownEntries = 140;
  static const int _maxRecentBannerEntries = 48;

  static const Duration _viewCooldown = Duration(hours: 6);
  static const Duration _readCooldown = Duration(minutes: 45);
  static const Duration _carouselTapCooldown = Duration(minutes: 20);
  static const Duration _impressionCooldown = Duration(hours: 8);
  static const Duration _recentBannerExpiry = Duration(days: 14);
  static const Duration _dismissExpiry = Duration(days: 90);
  static const Duration _recentWindow = Duration(days: 14);

  SharedPreferences? _prefs;
  final DateTime Function() _clock;
  Future<void>? _loadFuture;
  bool _loaded = false;

  Map<String, _DecayedBucket> _genreEvents = {};
  Map<String, _DecayedBucket> _pairEvents = {};
  Map<String, _DecayedBucket> _tagEvents = {};
  Map<String, _DecayedBucket> _formatEvents = {};
  Map<String, _DecayedBucket> _staffEvents = {};
  Map<String, _DecayedBucket> _carouselImpressions = {};
  Map<String, int> _recentBannerShownAt = {};
  Map<String, int> _dismissedIds = {};
  Map<String, int> _eventCooldowns = {};
  Map<String, _TitleVoteRecord> _titleVotes = {};

  static const double voteGenreWeight = 0.95;
  static const double votePairWeight = 0.75;
  static const double voteTagWeight = 0.68;
  static const double voteFormatWeight = 0.50;

  /// Loads persisted behavioral taste weights from local storage.
  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.personalizationStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final nowMs = _clock().millisecondsSinceEpoch;
          _genreEvents = _decodeBuckets(decoded['genres']);
          _pairEvents = _decodeBuckets(decoded['pairs']);
          _tagEvents = _decodeBuckets(decoded['tags']);
          _formatEvents = _decodeBuckets(decoded['formats']);
          _staffEvents = _decodeBuckets(decoded['staff']);
          _carouselImpressions = _decodeBuckets(decoded['impressions']);

          final rawRecentBanners = decoded['recentBanners'];
          if (rawRecentBanners is Map) {
            final cutoff = nowMs - _recentBannerExpiry.inMilliseconds;
            _recentBannerShownAt = {};
            for (final entry in rawRecentBanners.entries) {
              final ts = (entry.value as num?)?.toInt();
              if (ts != null && ts >= cutoff) {
                _recentBannerShownAt[entry.key.toString()] = ts;
              }
            }
          }

          final rawDismissed = decoded['dismissed'];
          if (rawDismissed is Map) {
            final cutoff = nowMs - _dismissExpiry.inMilliseconds;
            _dismissedIds = {};
            for (final entry in rawDismissed.entries) {
              final ts = (entry.value as num?)?.toInt();
              if (ts != null && ts >= cutoff) {
                _dismissedIds[entry.key.toString()] = ts;
              }
            }
          }

          final rawCooldowns = decoded['cooldowns'];
          if (rawCooldowns is Map) {
            final cutoff = nowMs - const Duration(days: 7).inMilliseconds;
            _eventCooldowns = {};
            for (final entry in rawCooldowns.entries) {
              final ts = (entry.value as num?)?.toInt();
              if (ts != null && ts >= cutoff) {
                _eventCooldowns[entry.key.toString()] = ts;
              }
            }
          }

          final rawVotes = decoded['votes'];
          if (rawVotes is Map) {
            _titleVotes = {};
            for (final entry in rawVotes.entries) {
              final rec = _TitleVoteRecord.fromJson(entry.value);
              if (rec != null) {
                _titleVotes[entry.key.toString()] = rec;
              }
            }
          }
        }
      }
    } catch (_) {
      // Never block app startup on corrupt personalization cache.
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Map<String, _DecayedBucket> _decodeBuckets(dynamic raw) {
    if (raw is! Map) return {};
    final out = <String, _DecayedBucket>{};
    for (final entry in raw.entries) {
      final bucket = _DecayedBucket.fromJson(entry.value);
      if (bucket != null) {
        out[entry.key.toString()] = bucket;
      }
    }
    return out;
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final nowMs = _clock().millisecondsSinceEpoch;
      _pruneAll(nowMs);
      await _prefs!.setString(
        AppConstants.personalizationStorageKey,
        jsonEncode({
          'v': 3,
          'genres': {
            for (final e in _genreEvents.entries) e.key: e.value.toJson(),
          },
          'pairs': {
            for (final e in _pairEvents.entries) e.key: e.value.toJson(),
          },
          'tags': {
            for (final e in _tagEvents.entries) e.key: e.value.toJson(),
          },
          'formats': {
            for (final e in _formatEvents.entries) e.key: e.value.toJson(),
          },
          'staff': {
            for (final e in _staffEvents.entries) e.key: e.value.toJson(),
          },
          'impressions': {
            for (final e in _carouselImpressions.entries)
              e.key: e.value.toJson(),
          },
          'recentBanners': _recentBannerShownAt,
          'dismissed': _dismissedIds,
          'cooldowns': _eventCooldowns,
          'votes': {
            for (final e in _titleVotes.entries) e.key: e.value.toJson(),
          },
        }),
      );
    } catch (_) {}
  }

  void _pruneAll(int nowMs) {
    _pruneBucketMap(_genreEvents, nowMs, _behaviorHalfLifeDays, _maxGenreBuckets);
    _pruneBucketMap(_pairEvents, nowMs, _behaviorHalfLifeDays, _maxPairBuckets);
    _pruneBucketMap(_tagEvents, nowMs, _behaviorHalfLifeDays, _maxTagBuckets);
    _pruneBucketMap(
      _formatEvents,
      nowMs,
      _behaviorHalfLifeDays,
      _maxFormatBuckets,
    );
    _pruneBucketMap(_staffEvents, nowMs, _behaviorHalfLifeDays, _maxStaffBuckets);
    _pruneBucketMap(
      _carouselImpressions,
      nowMs,
      _fatigueHalfLifeDays,
      _maxFatigueBuckets,
    );
    final bannerCutoff = nowMs - _recentBannerExpiry.inMilliseconds;
    _recentBannerShownAt.removeWhere((_, ts) => ts < bannerCutoff);
    if (_recentBannerShownAt.length > _maxRecentBannerEntries) {
      final entries = _recentBannerShownAt.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      _recentBannerShownAt = {
        for (final e in entries.take(_maxRecentBannerEntries)) e.key: e.value,
      };
    }
    final dismissCutoff = nowMs - _dismissExpiry.inMilliseconds;
    _dismissedIds.removeWhere((_, ts) => ts < dismissCutoff);
    if (_dismissedIds.length > _maxDismissedEntries) {
      final entries = _dismissedIds.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      _dismissedIds = {
        for (final e in entries.take(_maxDismissedEntries)) e.key: e.value,
      };
    }
    if (_eventCooldowns.length > _maxCooldownEntries) {
      final entries = _eventCooldowns.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      _eventCooldowns = {
        for (final e in entries.take(_maxCooldownEntries)) e.key: e.value,
      };
    }
  }

  void _pruneBucketMap(
    Map<String, _DecayedBucket> map,
    int nowMs,
    double halfLifeDays,
    int maxEntries,
  ) {
    map.removeWhere(
      (_, b) => b.decayedAt(nowMs, halfLifeDays).abs() < _minBucketEpsilon,
    );
    if (map.length <= maxEntries) return;
    final sorted = map.entries.toList()
      ..sort(
        (a, b) => b.value
            .decayedAt(nowMs, halfLifeDays)
            .abs()
            .compareTo(a.value.decayedAt(nowMs, halfLifeDays).abs()),
      );
    map
      ..clear()
      ..addEntries(sorted.take(maxEntries));
  }

  bool _checkAndStampCooldown(String key, Duration cooldown, int nowMs) {
    final prev = _eventCooldowns[key];
    if (prev != null && nowMs - prev < cooldown.inMilliseconds) {
      return false;
    }
    _eventCooldowns[key] = nowMs;
    return true;
  }

  void _bump(
    Map<String, _DecayedBucket> map,
    String rawKey,
    double delta,
    int nowMs, {
    String? label,
    double halfLifeDays = _behaviorHalfLifeDays,
    double maxAbs = 24.0,
  }) {
    final key = rawKey.trim().toLowerCase();
    if (key.isEmpty || delta == 0.0 || !delta.isFinite) return;
    final existing = map[key];
    final current = existing?.decayedAt(nowMs, halfLifeDays) ?? 0.0;
    final next = (current + delta).clamp(-maxAbs, maxAbs);
    final resolvedLabel =
        (label != null && label.trim().isNotEmpty)
            ? label.trim()
            : existing?.label;
    map[key] = _DecayedBucket(
      weight: next,
      updatedAtMs: nowMs,
      label: resolvedLabel,
    );
  }

  List<String> _genrePairs(List<String> genres) {
    final normalized = genres
        .map((g) => g.trim().toLowerCase())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (normalized.length < 2) return const [];
    final capped = normalized.take(5).toList(growable: false);
    final pairs = <String>[];
    for (var i = 0; i < capped.length; i++) {
      for (var j = i + 1; j < capped.length; j++) {
        pairs.add('${capped[i]}+${capped[j]}');
      }
    }
    return pairs;
  }

  void _bumpMediaFeatures(
    MediaItem media, {
    required int nowMs,
    required double genreWeight,
    required double pairWeight,
    required double tagWeight,
    required double formatWeight,
    required double staffWeight,
  }) {
    for (final g in media.genres) {
      _bump(_genreEvents, g, genreWeight, nowMs, label: g);
    }
    for (final p in _genrePairs(media.genres)) {
      _bump(_pairEvents, p, pairWeight, nowMs);
    }
    for (final t in media.tags) {
      _bump(_tagEvents, t, tagWeight, nowMs, label: t);
    }
    _bump(_formatEvents, media.format.name, formatWeight, nowMs);
    for (final s in media.staff) {
      _bump(_staffEvents, s.name, staffWeight, nowMs, label: s.name);
    }
  }

  bool isDismissed(String mediaId) {
    final ts = _dismissedIds[mediaId];
    if (ts == null) return false;
    return _clock().millisecondsSinceEpoch - ts < _dismissExpiry.inMilliseconds;
  }

  /// Clears all persisted behavioral taste signals, votes, dismissals, and fatigue.
  Future<void> clearAll() async {
    _genreEvents.clear();
    _pairEvents.clear();
    _tagEvents.clear();
    _formatEvents.clear();
    _staffEvents.clear();
    _carouselImpressions.clear();
    _recentBannerShownAt.clear();
    _dismissedIds.clear();
    _eventCooldowns.clear();
    _titleVotes.clear();
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.remove(AppConstants.personalizationStorageKey);
    } catch (_) {}
  }

  /// Returns the locally persisted personalization vote for [mediaId].
  TitleVote voteFor(String mediaId) {
    final rec = _titleVotes[mediaId];
    if (rec == null) return TitleVote.none;
    return rec.direction > 0 ? TitleVote.up : TitleVote.down;
  }

  /// Applies or reverses an explicit upvote/downvote on [media] using exact
  /// per-title state replacement (no decay drift or repeated-toggle inflation).
  ///
  /// - Upvote increases affinity weights for genres, genre pairs, tags, and
  ///   content format ([MediaFormat]).
  /// - Downvote decreases those affinity weights symmetrically.
  /// - Unvoting (`TitleVote.none`) removes the title's record completely,
  ///   restoring raw weights to their exact pre-vote values.
  /// - Flipping (`up <-> down`) atomically reverses the prior vote and applies
  ///   the opposite sign.
  Future<void> recordVote(
    MediaItem media,
    TitleVote vote, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();

    final prev = _titleVotes[media.id];
    if (vote == TitleVote.none) {
      if (prev == null) return;
      _titleVotes.remove(media.id);
      notifyListeners();
      await _persist();
      return;
    }

    if (prev != null && prev.direction == vote.direction) {
      // Idempotent repeat of the same vote: never double-count.
      return;
    }

    final genreKeys = <String>[];
    final genreLabels = <String, String>{};
    for (final raw in media.genres) {
      final trimmed = raw.trim();
      final key = trimmed.toLowerCase();
      if (key.isNotEmpty && !genreKeys.contains(key)) {
        genreKeys.add(key);
        genreLabels[key] = trimmed;
      }
    }
    final tagKeys = <String>[];
    final tagLabels = <String, String>{};
    for (final raw in media.tags) {
      final trimmed = raw.trim();
      final key = trimmed.toLowerCase();
      if (key.isNotEmpty && !tagKeys.contains(key)) {
        tagKeys.add(key);
        tagLabels[key] = trimmed;
      }
    }

    _titleVotes[media.id] = _TitleVoteRecord(
      direction: vote.direction,
      genres: List.unmodifiable(genreKeys),
      genreLabels: Map.unmodifiable(genreLabels),
      pairs: List.unmodifiable(_genrePairs(media.genres)),
      tags: List.unmodifiable(tagKeys),
      tagLabels: Map.unmodifiable(tagLabels),
      format: media.format,
      updatedAtMs: _clock().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _persist();
  }

  /// Explicitly marks [media] as "Not interested", excluding it from
  /// recommendations and nudging its genres, genre pairs, tags, and creators
  /// gently downward.
  Future<void> dismissItem(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    _dismissedIds[media.id] = nowMs;
    _bumpMediaFeatures(
      media,
      nowMs: nowMs,
      genreWeight: -0.42,
      pairWeight: -0.38,
      tagWeight: -0.28,
      formatWeight: -0.06,
      staffWeight: -0.30,
    );
    notifyListeners();
    await _persist();
  }

  /// Explicitly signals "More like this", boosting [media]'s genres, genre
  /// pairs, tags, format, and creators while clearing any prior dismissal.
  Future<void> boostItem(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    _dismissedIds.remove(media.id);
    _carouselImpressions.remove(media.id);
    _bumpMediaFeatures(
      media,
      nowMs: nowMs,
      genreWeight: 1.05,
      pairWeight: 0.90,
      tagWeight: 0.72,
      formatWeight: 0.36,
      staffWeight: 0.65,
    );
    notifyListeners();
    await _persist();
  }

  /// Records opening a title's detail screen as a mild curiosity signal.
  Future<void> recordView(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    if (!_checkAndStampCooldown('view:${media.id}', _viewCooldown, nowMs)) {
      return;
    }
    _bumpMediaFeatures(
      media,
      nowMs: nowMs,
      genreWeight: 0.35,
      pairWeight: 0.28,
      tagWeight: 0.24,
      formatWeight: 0.16,
      staffWeight: 0.22,
    );
    notifyListeners();
    await _persist();
  }

  /// Records reading activity (opening a chapter or marking chapters read).
  Future<void> recordRead(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    if (!_checkAndStampCooldown('read:${media.id}', _readCooldown, nowMs)) {
      return;
    }
    _bumpMediaFeatures(
      media,
      nowMs: nowMs,
      genreWeight: 0.72,
      pairWeight: 0.62,
      tagWeight: 0.50,
      formatWeight: 0.28,
      staffWeight: 0.45,
    );
    notifyListeners();
    await _persist();
  }

  /// Records tapping a recommendation card in the Home banner carousel.
  Future<void> recordCarouselTap(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    if (!_checkAndStampCooldown(
      'btap:${media.id}',
      _carouselTapCooldown,
      nowMs,
    )) {
      return;
    }
    _bumpMediaFeatures(
      media,
      nowMs: nowMs,
      genreWeight: 0.55,
      pairWeight: 0.46,
      tagWeight: 0.38,
      formatWeight: 0.20,
      staffWeight: 0.30,
    );
    final prevImp = _carouselImpressions[media.id];
    if (prevImp != null) {
      final decayed = prevImp.decayedAt(nowMs, _fatigueHalfLifeDays);
      _carouselImpressions[media.id] = _DecayedBucket(
        weight: math.max(0.0, decayed - 1.2),
        updatedAtMs: nowMs,
      );
    }
    notifyListeners();
    await _persist();
  }

  /// Records a resting impression in the Home banner carousel so repeatedly
  /// shown banners rotate out in favor of fresh picks. When [enabled] is false,
  /// only the non-repetitive display history is updated (still skipped while
  /// [incognito] is true).
  Future<void> recordCarouselImpression(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    final prevShown = _recentBannerShownAt[media.id] ?? 0;
    final shouldPersistShown =
        nowMs - prevShown >= const Duration(minutes: 15).inMilliseconds;
    if (shouldPersistShown) {
      _recentBannerShownAt[media.id] = nowMs;
    }
    var bumpedTaste = false;
    if (enabled &&
        _checkAndStampCooldown(
          'bimp:${media.id}',
          _impressionCooldown,
          nowMs,
        )) {
      _bump(
        _carouselImpressions,
        media.id,
        1.0,
        nowMs,
        halfLifeDays: _fatigueHalfLifeDays,
        maxAbs: 12.0,
      );
      bumpedTaste = true;
    }
    if (shouldPersistShown || bumpedTaste) {
      await _persist();
    }
  }

  /// Records explicit Home search intent (selected genre/tag/format filters,
  /// multi-genre pair intent, plus free-text matches on known taxonomy terms).
  Future<void> recordSearch({
    required String query,
    List<String> genres = const [],
    List<String> tags = const [],
    MediaFormat? formatFilter,
    List<String> knownGenres = const [],
    List<String> knownTags = const [],
    bool enabled = true,
    bool incognito = false,
  }) async {
    if (!enabled || incognito) return;
    final trimmed = query.trim().toLowerCase();
    final matchedGenres = <String>[];
    final matchedTags = <String>[];
    if (trimmed.isNotEmpty) {
      for (final g in knownGenres) {
        if (g.trim().toLowerCase() == trimmed) matchedGenres.add(g);
      }
      for (final t in knownTags) {
        if (t.trim().toLowerCase() == trimmed) matchedTags.add(t);
      }
    }
    if (genres.isEmpty &&
        tags.isEmpty &&
        formatFilter == null &&
        matchedGenres.isEmpty &&
        matchedTags.isEmpty) {
      return;
    }
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    final sigParts = [
      trimmed,
      ([...genres]..sort()).join(','),
      ([...tags]..sort()).join(','),
      formatFilter?.name ?? '',
    ].join('|');
    if (!_checkAndStampCooldown(
      'search:$sigParts',
      const Duration(minutes: 10),
      nowMs,
    )) {
      return;
    }
    for (final g in genres) {
      _bump(_genreEvents, g, 0.85, nowMs, label: g);
    }
    for (final p in _genrePairs(genres)) {
      _bump(_pairEvents, p, 0.72, nowMs);
    }
    for (final t in tags) {
      _bump(_tagEvents, t, 0.78, nowMs, label: t);
    }
    if (formatFilter != null) {
      _bump(_formatEvents, formatFilter.name, 0.45, nowMs);
    }
    for (final g in matchedGenres) {
      _bump(_genreEvents, g, 0.42, nowMs, label: g);
    }
    for (final t in matchedTags) {
      _bump(_tagEvents, t, 0.40, nowMs, label: t);
    }
    notifyListeners();
    await _persist();
  }

  /// Computes a live normalized [UserTasteProfile] blending long-term taste,
  /// genre-pair synergy, and recent 14-day mood drift.
  UserTasteProfile buildProfile({
    required LibraryRepository library,
    HistoryService? history,
  }) {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final dismissCutoff = nowMs - _dismissExpiry.inMilliseconds;

    final rawGenres = <String, double>{};
    final recentGenres = <String, double>{};
    final genreLabels = <String, String>{};
    final rawPairs = <String, double>{};
    final rawTags = <String, double>{};
    final recentTags = <String, double>{};
    final tagLabels = <String, String>{};
    final rawFormats = <MediaFormat, double>{};
    final posFormats = <MediaFormat, double>{};
    final rawStaff = <String, double>{};
    final rawStatuses = <PublishingStatus, double>{};
    final excludedIds = <String>{};
    final droppedIds = <String>{};
    final dismissedIds = <String>{};
    final libraryIds = <String>{};

    for (final entry in _dismissedIds.entries) {
      if (entry.value >= dismissCutoff) {
        dismissedIds.add(entry.key);
        excludedIds.add(entry.key);
      }
    }

    var weightedScoreSum = 0.0;
    var weightedScoreDenom = 0.0;
    var totalAbsSignal = 0.0;

    void addFeature(
      Map<String, double> target,
      String rawKey,
      double value, {
      Map<String, String>? labels,
      String? label,
    }) {
      final key = rawKey.trim().toLowerCase();
      if (key.isEmpty || value == 0.0 || !value.isFinite) return;
      target[key] = (target[key] ?? 0.0) + value;
      if (labels != null && label != null && label.trim().isNotEmpty) {
        labels.putIfAbsent(key, () => label.trim());
      }
    }

    // 1. Live Library signals (edits, drops, ratings, removals reflect immediately).
    for (final entry in library.allRecords) {
      libraryIds.add(entry.id);
      if (entry.status == ReadingStatus.dropped) {
        droppedIds.add(entry.id);
        excludedIds.add(entry.id);
      } else if (entry.inStack || entry.chaptersRead > 0) {
        excludedIds.add(entry.id);
      }

      final weight = _entryTasteWeight(entry, now);
      if (weight == 0.0) continue;
      totalAbsSignal += weight.abs();

      final ref = entry.lastReadAt ?? entry.updatedAt;
      final isRecent = now.difference(ref) <= _recentWindow;
      final media = entry.media;
      for (final g in media.genres) {
        addFeature(rawGenres, g, weight, labels: genreLabels, label: g);
        if (isRecent) addFeature(recentGenres, g, weight);
      }
      for (final p in _genrePairs(media.genres)) {
        addFeature(rawPairs, p, weight * 0.90);
      }
      for (final t in media.tags) {
        addFeature(rawTags, t, weight * 0.80, labels: tagLabels, label: t);
        if (isRecent) addFeature(recentTags, t, weight * 0.80);
      }
      rawFormats[media.format] =
          (rawFormats[media.format] ?? 0.0) + weight * 0.90;
      if (weight > 0) {
        posFormats[media.format] = (posFormats[media.format] ?? 0.0) + weight;
      }
      for (final s in media.staff) {
        addFeature(rawStaff, s.name, weight * 0.85);
      }
      rawStatuses[media.publishingStatus] =
          (rawStatuses[media.publishingStatus] ?? 0.0) + weight * 0.45;

      if (weight > 0 && media.averageScore != null && media.averageScore! > 0) {
        weightedScoreSum += media.averageScore! * weight;
        weightedScoreDenom += weight;
      }
    }

    // 1b. Explicit per-title upvote/downvote signals (non-decaying exact deltas).
    for (final rec in _titleVotes.values) {
      final sign = rec.direction.toDouble();
      totalAbsSignal += voteGenreWeight;
      for (final g in rec.genres) {
        addFeature(
          rawGenres,
          g,
          sign * voteGenreWeight,
          labels: genreLabels,
          label: rec.genreLabels[g],
        );
      }
      for (final p in rec.pairs) {
        addFeature(rawPairs, p, sign * votePairWeight);
      }
      for (final t in rec.tags) {
        addFeature(
          rawTags,
          t,
          sign * voteTagWeight,
          labels: tagLabels,
          label: rec.tagLabels[t],
        );
      }
      rawFormats[rec.format] =
          (rawFormats[rec.format] ?? 0.0) + (sign * voteFormatWeight);
      if (rec.direction > 0) {
        posFormats[rec.format] =
            (posFormats[rec.format] ?? 0.0) + voteFormatWeight;
      }
    }

    // 2. Existing History entries not already represented in LibraryRepository.
    final hist = history;
    if (hist != null) {
      for (final h in hist.entries) {
        if (libraryIds.contains(h.media.id)) continue;
        final ageDays =
            math.max(0.0, now.difference(h.timestamp).inMinutes / 1440.0);
        final decay = _halfLifeFactor(ageDays, _behaviorHalfLifeDays);
        final base = switch (h.type) {
          HistoryEventType.read => 0.72,
          HistoryEventType.tracked => 0.50,
          HistoryEventType.visited => 0.25,
        };
        final w = base * decay;
        if (w < _minBucketEpsilon) continue;
        totalAbsSignal += w * 0.6;
        final isRecent = now.difference(h.timestamp) <= _recentWindow;
        for (final g in h.media.genres) {
          addFeature(rawGenres, g, w, labels: genreLabels, label: g);
          if (isRecent) addFeature(recentGenres, g, w);
        }
        for (final p in _genrePairs(h.media.genres)) {
          addFeature(rawPairs, p, w * 0.85);
        }
        for (final t in h.media.tags) {
          addFeature(rawTags, t, w * 0.75, labels: tagLabels, label: t);
          if (isRecent) addFeature(recentTags, t, w * 0.75);
        }
        rawFormats[h.media.format] =
            (rawFormats[h.media.format] ?? 0.0) + w * 0.55;
        posFormats[h.media.format] =
            (posFormats[h.media.format] ?? 0.0) + w * 0.55;
        for (final s in h.media.staff) {
          addFeature(rawStaff, s.name, w * 0.65);
        }
      }
    }

    // 3. Persisted behavioral events (search filters, views, reads, boosts, dismissals).
    for (final e in _genreEvents.entries) {
      final w = e.value.decayedAt(nowMs, _behaviorHalfLifeDays);
      if (w.abs() < _minBucketEpsilon) continue;
      totalAbsSignal += w.abs() * 0.5;
      addFeature(rawGenres, e.key, w, labels: genreLabels, label: e.value.label);
      final rw = e.value.decayedAt(nowMs, _recentHalfLifeDays);
      if (rw.abs() >= _minBucketEpsilon) {
        addFeature(recentGenres, e.key, rw);
      }
    }
    for (final e in _pairEvents.entries) {
      final w = e.value.decayedAt(nowMs, _behaviorHalfLifeDays);
      if (w.abs() < _minBucketEpsilon) continue;
      addFeature(rawPairs, e.key, w);
    }
    for (final e in _tagEvents.entries) {
      final w = e.value.decayedAt(nowMs, _behaviorHalfLifeDays);
      if (w.abs() < _minBucketEpsilon) continue;
      totalAbsSignal += w.abs() * 0.35;
      addFeature(rawTags, e.key, w, labels: tagLabels, label: e.value.label);
      final rw = e.value.decayedAt(nowMs, _recentHalfLifeDays);
      if (rw.abs() >= _minBucketEpsilon) {
        addFeature(recentTags, e.key, rw);
      }
    }
    for (final e in _formatEvents.entries) {
      final w = e.value.decayedAt(nowMs, _behaviorHalfLifeDays);
      if (w.abs() < _minBucketEpsilon) continue;
      final fmt = MediaFormat.fromKey(e.key);
      rawFormats[fmt] = (rawFormats[fmt] ?? 0.0) + w * 0.75;
      if (w > 0) posFormats[fmt] = (posFormats[fmt] ?? 0.0) + w * 0.75;
    }
    for (final e in _staffEvents.entries) {
      final w = e.value.decayedAt(nowMs, _behaviorHalfLifeDays);
      if (w.abs() < _minBucketEpsilon) continue;
      addFeature(rawStaff, e.key, w);
    }

    if (totalAbsSignal < 0.05 &&
        rawGenres.isEmpty &&
        rawTags.isEmpty &&
        rawFormats.isEmpty) {
      return UserTasteProfile(
        excludedIds: excludedIds,
        droppedIds: droppedIds,
        dismissedIds: dismissedIds,
      );
    }

    // Blend long-term taste with recent 14-day mood drift when recent activity exists.
    final hasRecentMood = recentGenres.values.any((v) => v.abs() >= 0.6);
    final genreAffinities = <String, double>{};
    for (final key in {...rawGenres.keys, ...recentGenres.keys}) {
      final longVal = _tanh((rawGenres[key] ?? 0.0) / 2.2);
      if (!hasRecentMood) {
        genreAffinities[key] = longVal;
      } else {
        final recentVal = _tanh((recentGenres[key] ?? 0.0) / 1.8);
        genreAffinities[key] = (0.68 * longVal) + (0.32 * recentVal);
      }
    }

    final hasRecentTags = recentTags.values.any((v) => v.abs() >= 0.5);
    final tagAffinities = <String, double>{};
    for (final key in {...rawTags.keys, ...recentTags.keys}) {
      final longVal = _tanh((rawTags[key] ?? 0.0) / 2.4);
      if (!hasRecentTags) {
        tagAffinities[key] = longVal;
      } else {
        final recentVal = _tanh((recentTags[key] ?? 0.0) / 2.0);
        tagAffinities[key] = (0.72 * longVal) + (0.28 * recentVal);
      }
    }

    final pairAffinities = {
      for (final e in rawPairs.entries) e.key: _tanh(e.value / 2.0),
    };
    final formatAffinities = {
      for (final e in rawFormats.entries) e.key: _tanh(e.value / 2.8),
    };
    final staffAffinities = {
      for (final e in rawStaff.entries) e.key: _tanh(e.value / 1.8),
    };
    final statusAffinities = {
      for (final e in rawStatuses.entries) e.key: _tanh(e.value / 3.0),
    };

    final totalPosFormat =
        posFormats.values.fold<double>(0.0, (sum, v) => sum + v);
    final formatShares = totalPosFormat <= 0
        ? const <MediaFormat, double>{}
        : {
            for (final e in posFormats.entries) e.key: e.value / totalPosFormat,
          };

    final sortedPosGenres = genreAffinities.entries
        .where((e) => e.value >= 0.14)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topGenres = sortedPosGenres
        .take(4)
        .map((e) => genreLabels[e.key] ?? _titleCase(e.key))
        .toList(growable: false);

    final sortedRecentGenres = recentGenres.entries
        .where((e) => e.value >= 0.45)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final recentTopGenres = sortedRecentGenres
        .take(2)
        .map((e) => genreLabels[e.key] ?? _titleCase(e.key))
        .toList(growable: false);

    final sortedNegGenres = genreAffinities.entries
        .where((e) => e.value <= -0.25)
        .toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    final avoidedGenres = sortedNegGenres
        .take(3)
        .map((e) => genreLabels[e.key] ?? _titleCase(e.key))
        .toList(growable: false);

    final sortedPosTags = tagAffinities.entries
        .where((e) => e.value >= 0.16)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topTags = sortedPosTags
        .take(4)
        .map((e) => tagLabels[e.key] ?? _titleCase(e.key))
        .toList(growable: false);

    MediaFormat? topFormat;
    if (formatAffinities.isNotEmpty) {
      final sortedFmts = formatAffinities.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      if (sortedFmts.first.value >= 0.18) {
        topFormat = sortedFmts.first.key;
      }
    }

    final preferredScore = weightedScoreDenom > 0
        ? (weightedScoreSum / weightedScoreDenom).clamp(0.0, 10.0)
        : null;
    final signalStrength =
        (1.0 - math.exp(-totalAbsSignal / 3.5)).clamp(0.0, 1.0);

    final sigPayload = [
      topGenres.take(3).join(','),
      recentTopGenres.take(2).join(','),
      topTags.take(2).join(','),
      topFormat != null && (formatShares[topFormat] ?? 0) >= 0.55
          ? topFormat.name
          : 'any',
      avoidedGenres.take(2).join(','),
    ].join('::');

    return UserTasteProfile(
      genreAffinities: genreAffinities,
      genreLabels: genreLabels,
      pairAffinities: pairAffinities,
      tagAffinities: tagAffinities,
      tagLabels: tagLabels,
      formatAffinities: formatAffinities,
      formatShares: formatShares,
      staffAffinities: staffAffinities,
      statusAffinities: statusAffinities,
      topGenres: topGenres,
      recentTopGenres: recentTopGenres,
      topTags: topTags,
      avoidedGenres: avoidedGenres,
      topFormat: topFormat,
      preferredScore: preferredScore,
      signalStrength: signalStrength,
      excludedIds: excludedIds,
      droppedIds: droppedIds,
      dismissedIds: dismissedIds,
      signature: sigPayload.isEmpty ? 'cold' : sigPayload,
    );
  }

  double _entryTasteWeight(TrackedEntry entry, DateTime now) {
    final hasNonStackActivity = entry.chaptersRead > 0 ||
        entry.rating != null ||
        entry.rereads > 0 ||
        entry.bookmarkedChapterKeys.isNotEmpty;
    if (!entry.inStack && !hasNonStackActivity) return 0.0;

    final base = !entry.inStack
        ? (entry.status == ReadingStatus.dropped ? -1.1 : 0.45)
        : switch (entry.status) {
            ReadingStatus.completed => 1.6,
            ReadingStatus.reading => 1.5,
            ReadingStatus.planToRead => 0.55,
            ReadingStatus.onHold => 0.35,
            ReadingStatus.dropped => -1.2,
          };

    final ratingDelta = (entry.rating != null && entry.rating! > 0)
        ? ((entry.rating! - 6.0) / 4.0) * 1.6
        : 0.0;

    var weight = base + ratingDelta;
    if (weight >= 0) {
      final chapterBoost = math.min(
        0.65,
        math.log(1.0 + math.max(0.0, entry.chaptersRead)) / 9.0,
      );
      final rereadBoost = 0.55 * math.min(entry.rereads, 3);
      final bookmarkBoost = entry.bookmarkedChapterKeys.isNotEmpty ? 0.25 : 0.0;
      final completionBoost =
          (entry.progressFraction ?? 0.0) >= 0.7 ? 0.30 : 0.0;
      weight += chapterBoost + rereadBoost + bookmarkBoost + completionBoost;
    } else if (entry.status == ReadingStatus.dropped) {
      final frac = entry.progressFraction;
      if (frac != null && frac < 0.2) {
        weight -= 0.20;
      }
    }

    weight = weight.clamp(-2.8, 3.8);
    final ref = entry.lastReadAt ?? entry.updatedAt;
    final ageDays = math.max(0.0, now.difference(ref).inHours / 24.0);
    final decay = 0.35 + 0.65 * _halfLifeFactor(ageDays, _libraryHalfLifeDays);
    return weight * decay;
  }

  String _titleCase(String raw) {
    if (raw.isEmpty) return raw;
    return raw
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  /// Builds targeted AniList discovery queries seeded by long-term taste,
  /// recent 14-day mood drift, and tags across refresh cycles.
  List<PersonalizedQuery> buildTargetedQueries(
    UserTasteProfile profile, {
    int rotationOffset = 0,
  }) {
    if (profile.isEmpty) return const [];
    final dominantFormat = profile.topFormat != null &&
            (profile.formatShares[profile.topFormat!] ?? 0.0) >= 0.58 &&
            profile.signalStrength >= 0.35
        ? profile.topFormat
        : null;
    final sort = rotationOffset.isEven
        ? const ['SCORE_DESC', 'POPULARITY_DESC']
        : const ['TRENDING_DESC', 'SCORE_DESC'];

    final phase = rotationOffset.abs() % 3;
    final recentDiverges = profile.recentTopGenres.isNotEmpty &&
        (profile.topGenres.isEmpty ||
            profile.recentTopGenres.first.toLowerCase() !=
                profile.topGenres.first.toLowerCase());

    if (phase == 1 && profile.topTags.isNotEmpty) {
      return [
        PersonalizedQuery(
          tags: profile.topTags.take(2).toList(growable: false),
          formatFilter: dominantFormat,
          sort: sort,
        ),
      ];
    }
    if ((phase == 2 || (rotationOffset.isOdd && recentDiverges)) &&
        profile.recentTopGenres.isNotEmpty) {
      return [
        PersonalizedQuery(
          genres: profile.recentTopGenres.take(2).toList(growable: false),
          formatFilter: dominantFormat,
          sort: const ['TRENDING_DESC', 'SCORE_DESC'],
        ),
      ];
    }
    if (profile.topGenres.isNotEmpty) {
      return [
        PersonalizedQuery(
          genres: profile.topGenres.take(2).toList(growable: false),
          formatFilter: dominantFormat,
          sort: sort,
        ),
      ];
    }
    if (profile.topTags.isNotEmpty) {
      return [
        PersonalizedQuery(
          tags: profile.topTags.take(2).toList(growable: false),
          formatFilter: dominantFormat,
          sort: sort,
        ),
      ];
    }
    if (dominantFormat != null) {
      return [
        PersonalizedQuery(
          formatFilter: dominantFormat,
          sort: sort,
        ),
      ];
    }
    return const [];
  }

  Map<String, double> _buildCorpusGenreFrequencies(List<MediaItem> corpus) {
    if (corpus.length < 4) return const {};
    final counts = <String, int>{};
    for (final item in corpus) {
      final seen = <String>{};
      for (final raw in item.genres) {
        final key = raw.trim().toLowerCase();
        if (key.isNotEmpty && seen.add(key)) {
          counts[key] = (counts[key] ?? 0) + 1;
        }
      }
    }
    final total = corpus.length.toDouble();
    return {for (final e in counts.entries) e.key: e.value / total};
  }

  /// Scores [item] against [profile] across genres (with optional ubiquity
  /// lift damping), genre-pair synergy, tags, format, creators, and status.
  double affinityScore(
    MediaItem item,
    UserTasteProfile profile, {
    Map<String, double> corpusGenreFreq = const {},
  }) {
    if (profile.isEmpty) return 0.0;
    final genreScore = _taxonomyAffinity(
      item.genres,
      profile.genreAffinities,
      corpusFreq: corpusGenreFreq,
    );
    final pairScore = _pairAffinity(item.genres, profile.pairAffinities);
    final tagScore = _taxonomyAffinity(item.tags, profile.tagAffinities);
    final formatScore = profile.formatAffinities[item.format] ?? 0.0;
    final staffScore = _staffAffinity(item.staff, profile.staffAffinities);
    final statusScore =
        profile.statusAffinities[item.publishingStatus] ?? 0.0;

    return (0.36 * genreScore) +
        (0.12 * pairScore) +
        (0.24 * tagScore) +
        (0.14 * formatScore) +
        (0.10 * staffScore) +
        (0.04 * statusScore);
  }

  double _pairAffinity(List<String> genres, Map<String, double> weights) {
    if (genres.length < 2 || weights.isEmpty) return 0.0;
    final pairs = _genrePairs(genres);
    if (pairs.isEmpty) return 0.0;
    var bestPos = 0.0;
    var worstNeg = 0.0;
    for (final p in pairs) {
      final w = weights[p] ?? 0.0;
      if (w > bestPos) bestPos = w;
      if (w < worstNeg) worstNeg = w;
    }
    return (bestPos + worstNeg).clamp(-1.0, 1.0);
  }

  double _taxonomyAffinity(
    List<String> terms,
    Map<String, double> weights, {
    Map<String, double> corpusFreq = const {},
  }) {
    if (terms.isEmpty || weights.isEmpty) return 0.0;
    final pos = <double>[];
    final neg = <double>[];
    for (final raw in terms) {
      final key = raw.trim().toLowerCase();
      final w = weights[key];
      if (w == null) continue;
      if (w > 0) {
        final freq = corpusFreq[key];
        final lift = freq == null
            ? 1.0
            : (1.0 / (0.65 + 0.70 * freq)).clamp(0.75, 1.35);
        pos.add((w * lift).clamp(0.0, 1.15));
      } else if (w < 0) {
        neg.add(w);
      }
    }
    pos.sort((a, b) => b.compareTo(a));
    neg.sort();
    var posScore = 0.0;
    if (pos.isNotEmpty) {
      final top = pos.take(3).toList();
      final denom = math.min(terms.length, 3).clamp(1, 3);
      posScore = top.fold<double>(0.0, (s, v) => s + v) / denom;
      posScore += math.min(0.15, 0.05 * pos.length);
    }
    var negScore = 0.0;
    if (neg.isNotEmpty) {
      final worst = neg.first;
      final avg = neg.fold<double>(0.0, (s, v) => s + v) / neg.length;
      negScore = (0.65 * worst) + (0.35 * avg);
    }
    return (posScore + negScore).clamp(-1.0, 1.0);
  }

  double _staffAffinity(
    List<MediaStaffMember> staff,
    Map<String, double> weights,
  ) {
    if (staff.isEmpty || weights.isEmpty) return 0.0;
    var bestPos = 0.0;
    var worstNeg = 0.0;
    for (final member in staff) {
      final w = weights[member.name.trim().toLowerCase()] ?? 0.0;
      if (w > bestPos) bestPos = w;
      if (w < worstNeg) worstNeg = w;
    }
    return (bestPos + worstNeg).clamp(-1.0, 1.0);
  }

  double _qualityPrior(MediaItem item) {
    final score = item.averageScore;
    if (score == null || score <= 0) return 0.0;
    return ((score - 6.5) / 3.5).clamp(-0.6, 1.0);
  }

  double _scoreBandAffinity(MediaItem item, UserTasteProfile profile) {
    final pref = profile.preferredScore;
    final score = item.averageScore;
    if (pref == null || score == null || score <= 0 || profile.signalStrength < 0.40) {
      return 0.0;
    }
    final diff = score - pref;
    return math.exp(-(diff * diff) / (2.0 * 1.4 * 1.4)) * 0.06;
  }

  double _fatiguePenalty(String mediaId, int nowMs) {
    final bucket = _carouselImpressions[mediaId];
    if (bucket == null) return 0.0;
    final count = bucket.decayedAt(nowMs, _fatigueHalfLifeDays);
    if (count <= 0) return 0.0;
    if (count >= 3.0) {
      return math.min(0.55, 0.24 + ((count - 3.0) * 0.09));
    }
    return math.min(0.45, count * 0.08);
  }

  /// Overall recommendation score for [item].
  double scoreItem(
    MediaItem item,
    UserTasteProfile profile, {
    bool forBanner = false,
    bool applyFatigue = false,
    int rotationSeed = 0,
    Map<String, double> corpusGenreFreq = const {},
  }) {
    final quality = _qualityPrior(item);
    final affinity = affinityScore(
      item,
      profile,
      corpusGenreFreq: corpusGenreFreq,
    );
    final bandBonus = _scoreBandAffinity(item, profile);
    final bannerBonus =
        forBanner && item.bannerUrl != null && item.bannerUrl!.isNotEmpty
            ? 0.08
            : 0.0;
    final fatigue = applyFatigue
        ? _fatiguePenalty(item.id, _clock().millisecondsSinceEpoch)
        : 0.0;
    final jitter = rotationSeed == 0
        ? 0.0
        : (((item.id.hashCode ^ (rotationSeed * 0x9e3779b1)) & 0xFF) / 255.0 -
                0.5) *
            0.015;
    return affinity + (0.16 * quality) + bandBonus + bannerBonus - fatigue + jitter;
  }

  List<MediaItem> _dedupeAndFilterCandidates(
    List<MediaItem> candidates,
    UserTasteProfile profile,
  ) {
    final byId = <String, MediaItem>{};
    for (final item in candidates) {
      if (item.id.isEmpty) continue;
      byId.putIfAbsent(item.id, () => item);
    }
    final fresh = byId.values
        .where((item) => !profile.excludedIds.contains(item.id))
        .toList();
    if (fresh.isNotEmpty) return fresh;
    final nonDroppedOrDismissed = byId.values
        .where(
          (item) =>
              !profile.droppedIds.contains(item.id) &&
              !profile.dismissedIds.contains(item.id),
        )
        .toList();
    return nonDroppedOrDismissed.isNotEmpty
        ? nonDroppedOrDismissed
        : byId.values.toList();
  }

  List<MediaItem> _selectDiverse({
    required List<MediaItem> pool,
    required UserTasteProfile profile,
    required int limit,
    required bool forBanner,
    required bool applyFatigue,
    required int rotationSeed,
    required Set<int> explorationSlots,
  }) {
    if (pool.isEmpty || limit <= 0) return const [];
    final corpusFreq = _buildCorpusGenreFrequencies(pool);
    final scored = [
      for (final item in pool)
        (
          item: item,
          base: scoreItem(
            item,
            profile,
            forBanner: forBanner,
            applyFatigue: applyFatigue,
            rotationSeed: rotationSeed,
            corpusGenreFreq: corpusFreq,
          ),
          affinity: affinityScore(
            item,
            profile,
            corpusGenreFreq: corpusFreq,
          ),
        ),
    ];

    final remaining = List.of(scored);
    final selected = <MediaItem>[];
    final genreCounts = <String, int>{};
    final creatorCounts = <String, int>{};
    final topTwoGenres = profile.topGenres
        .take(2)
        .map((g) => g.trim().toLowerCase())
        .toSet();
    final allowExploration =
        !profile.isEmpty && remaining.length >= limit + 4;

    while (selected.length < limit && remaining.isNotEmpty) {
      final slot = selected.length;
      final wantExploration = allowExploration && explorationSlots.contains(slot);

      var bestIdx = 0;
      var bestScore = double.negativeInfinity;

      for (var i = 0; i < remaining.length; i++) {
        final cand = remaining[i];
        final item = cand.item;

        double candidateScore;
        if (wantExploration) {
          final primaryGenre = item.genres.isEmpty
              ? ''
              : item.genres.first.trim().toLowerCase();
          final isNewGenre =
              primaryGenre.isNotEmpty && !topTwoGenres.contains(primaryGenre);
          if (!isNewGenre || cand.affinity < -0.20) {
            candidateScore = -10.0 + cand.base;
          } else {
            candidateScore = 0.55 * _qualityPrior(item) + 0.45 * cand.base;
          }
        } else {
          final primaryGenre = item.genres.isEmpty
              ? ''
              : item.genres.first.trim().toLowerCase();
          final genrePenalty = primaryGenre.isEmpty
              ? 0.0
              : math.min(0.28, 0.065 * (genreCounts[primaryGenre] ?? 0));
          var creatorPenalty = 0.0;
          for (final s in item.staff) {
            final c = creatorCounts[s.name.trim().toLowerCase()] ?? 0;
            if (c > 0) creatorPenalty = math.max(creatorPenalty, 0.25 * c);
          }
          candidateScore = cand.base - genrePenalty - creatorPenalty;
        }

        if (candidateScore > bestScore) {
          bestScore = candidateScore;
          bestIdx = i;
        }
      }

      final chosen = remaining.removeAt(bestIdx).item;
      selected.add(chosen);
      if (chosen.genres.isNotEmpty) {
        final key = chosen.genres.first.trim().toLowerCase();
        genreCounts[key] = (genreCounts[key] ?? 0) + 1;
      }
      for (final s in chosen.staff) {
        final key = s.name.trim().toLowerCase();
        creatorCounts[key] = (creatorCounts[key] ?? 0) + 1;
      }
    }

    return selected;
  }

  /// Selects a personalized, diverse list for the Home `"For You"` section.
  List<MediaItem> selectForYou({
    required List<MediaItem> candidates,
    required LibraryRepository library,
    HistoryService? history,
    bool enabled = true,
    int limit = 20,
    int rotationSeed = 0,
  }) {
    final profile = enabled
        ? buildProfile(library: library, history: history)
        : UserTasteProfile(
            excludedIds: {
              for (final e in library.allRecords)
                if (e.inStack || e.chaptersRead > 0) e.id,
            },
            droppedIds: {
              for (final e in library.allRecords)
                if (e.status == ReadingStatus.dropped) e.id,
            },
          );
    final pool = _dedupeAndFilterCandidates(candidates, profile);
    return _selectDiverse(
      pool: pool,
      profile: profile,
      limit: limit,
      forBanner: false,
      applyFatigue: false,
      rotationSeed: rotationSeed,
      explorationSlots: const {5, 11},
    );
  }

  /// Selects best-of-season recommendations for the Home banner carousel with
  /// hard non-repetition: unseen / not-recently-shown picks fill slots first,
  /// followed by oldest-shown items when the fresh pool runs out. Enforces
  /// genre, format, and creator diversity so consecutive cards stay varied.
  List<MediaItem> selectBannerItems({
    required List<MediaItem> candidates,
    required LibraryRepository library,
    HistoryService? history,
    bool enabled = true,
    int limit = 8,
    int rotationSeed = 0,
    Set<String> seasonalIds = const {},
  }) {
    if (candidates.isEmpty || limit <= 0) return const [];
    final profile = enabled
        ? buildProfile(library: library, history: history)
        : UserTasteProfile(
            excludedIds: {
              for (final e in library.allRecords)
                if (e.inStack || e.chaptersRead > 0) e.id,
            },
            droppedIds: {
              for (final e in library.allRecords)
                if (e.status == ReadingStatus.dropped) e.id,
            },
            dismissedIds: {
              for (final entry in _dismissedIds.entries)
                if (entry.value >=
                    _clock().millisecondsSinceEpoch -
                        _dismissExpiry.inMilliseconds)
                  entry.key,
            },
          );
    final pool = _dedupeAndFilterCandidates(candidates, profile);
    if (pool.isEmpty) return const [];

    final nowMs = _clock().millisecondsSinceEpoch;
    final cutoffMs = nowMs - _recentBannerExpiry.inMilliseconds;
    final corpusFreq = _buildCorpusGenreFrequencies(pool);

    bool isFreshBanner(MediaItem item) {
      final shownAt = _recentBannerShownAt[item.id];
      return shownAt == null || shownAt < cutoffMs;
    }

    double baseScore(MediaItem item) {
      final quality = _qualityPrior(item);
      final seasonBonus = seasonalIds.contains(item.id) ? 0.42 : 0.0;
      final bannerBonus =
          item.bannerUrl != null && item.bannerUrl!.isNotEmpty ? 0.12 : 0.0;
      final jitter = rotationSeed == 0
          ? 0.0
          : (((item.id.hashCode ^ (rotationSeed * 0x9e3779b1)) & 0xFF) /
                      255.0 -
                  0.5) *
              0.08;
      if (!enabled || profile.isEmpty) {
        return seasonBonus + (0.65 * quality) + bannerBonus + jitter;
      }
      final affinity = affinityScore(
        item,
        profile,
        corpusGenreFreq: corpusFreq,
      );
      final bandBonus = _scoreBandAffinity(item, profile);
      final fatigue = _fatiguePenalty(item.id, nowMs);
      return seasonBonus +
          (0.38 * quality) +
          (0.62 * affinity) +
          bandBonus +
          bannerBonus -
          fatigue +
          jitter;
    }

    final freshPool = <MediaItem>[];
    final seenPool = <MediaItem>[];
    for (final item in pool) {
      if (isFreshBanner(item)) {
        freshPool.add(item);
      } else {
        seenPool.add(item);
      }
    }
    // Sort recycled items oldest-shown first (tie-broken by quality/score) so
    // the carousel never repeats the exact same recent items immediately.
    seenPool.sort((a, b) {
      final ta = _recentBannerShownAt[a.id] ?? 0;
      final tb = _recentBannerShownAt[b.id] ?? 0;
      final byAge = ta.compareTo(tb);
      if (byAge != 0) return byAge;
      return baseScore(b).compareTo(baseScore(a));
    });

    final selected = <MediaItem>[];
    final genreCounts = <String, int>{};
    final formatCounts = <MediaFormat, int>{};
    final creatorCounts = <String, int>{};

    void fillFrom(List<MediaItem> tier, {required bool penalizeRecency}) {
      final remaining = List<MediaItem>.from(tier);
      while (selected.length < limit && remaining.isNotEmpty) {
        var bestIdx = 0;
        var bestScore = double.negativeInfinity;
        for (var i = 0; i < remaining.length; i++) {
          final item = remaining[i];
          var score = baseScore(item);
          if (item.genres.isNotEmpty) {
            final g = item.genres.first.trim().toLowerCase();
            score -= math.min(0.42, 0.14 * (genreCounts[g] ?? 0));
          }
          score -= math.min(0.24, 0.06 * (formatCounts[item.format] ?? 0));
          var creatorPenalty = 0.0;
          for (final s in item.staff) {
            final c = creatorCounts[s.name.trim().toLowerCase()] ?? 0;
            if (c > 0) creatorPenalty = math.max(creatorPenalty, 0.28 * c);
          }
          score -= creatorPenalty;
          if (penalizeRecency) {
            final shownAt = _recentBannerShownAt[item.id] ?? 0;
            final ageHours =
                math.max(0.0, (nowMs - shownAt) / 3600000.0);
            score -= math.max(0.0, 0.35 - (ageHours / 336.0) * 0.35);
          }
          if (score > bestScore) {
            bestScore = score;
            bestIdx = i;
          }
        }
        final chosen = remaining.removeAt(bestIdx);
        selected.add(chosen);
        if (chosen.genres.isNotEmpty) {
          final g = chosen.genres.first.trim().toLowerCase();
          genreCounts[g] = (genreCounts[g] ?? 0) + 1;
        }
        formatCounts[chosen.format] = (formatCounts[chosen.format] ?? 0) + 1;
        for (final s in chosen.staff) {
          final key = s.name.trim().toLowerCase();
          creatorCounts[key] = (creatorCounts[key] ?? 0) + 1;
        }
      }
    }

    // Fill from unseen picks first (preferring current season inside the tier).
    if (seasonalIds.isNotEmpty) {
      final freshSeasonal =
          freshPool.where((e) => seasonalIds.contains(e.id)).toList();
      final freshOther =
          freshPool.where((e) => !seasonalIds.contains(e.id)).toList();
      fillFrom(freshSeasonal, penalizeRecency: false);
      if (selected.length < limit) {
        fillFrom(freshOther, penalizeRecency: false);
      }
      if (selected.length < limit) {
        final seenSeasonal =
            seenPool.where((e) => seasonalIds.contains(e.id)).toList();
        final seenOther =
            seenPool.where((e) => !seasonalIds.contains(e.id)).toList();
        fillFrom(seenSeasonal, penalizeRecency: true);
        if (selected.length < limit) {
          fillFrom(seenOther, penalizeRecency: true);
        }
      }
    } else {
      fillFrom(freshPool, penalizeRecency: false);
      if (selected.length < limit) {
        fillFrom(seenPool, penalizeRecency: true);
      }
    }

    return selected;
  }

  /// Re-ranks search results using personal taste (including genre-pair synergy
  /// and creator affinity) while keeping exact title matches pinned first and
  /// respecting any explicit manual sort option.
  List<MediaItem> rankSearchResults({
    required List<MediaItem> results,
    required String query,
    required LibraryRepository library,
    HistoryService? history,
    bool enabled = true,
    bool hasActiveSort = false,
  }) {
    if (!enabled || hasActiveSort || results.length <= 1) {
      return results;
    }
    final profile = buildProfile(library: library, history: history);
    if (profile.isEmpty) return results;

    final corpusFreq = _buildCorpusGenreFrequencies(results);
    final q = query.trim().toLowerCase();
    final tokens =
        q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList(growable: false);

    final scored = <({MediaItem item, double score, int idx})>[];
    for (var i = 0; i < results.length; i++) {
      final item = results[i];
      final aff = affinityScore(item, profile, corpusGenreFreq: corpusFreq);
      final negativePenalty =
          (profile.droppedIds.contains(item.id) ? -0.65 : 0.0) +
              (profile.dismissedIds.contains(item.id) ? -0.55 : 0.0);
      double total;
      if (q.isEmpty) {
        total = aff +
            (0.16 * _qualityPrior(item)) +
            _scoreBandAffinity(item, profile) +
            negativePenalty;
      } else {
        final rel = _textRelevance(item, q, tokens);
        final providerPrior = 1.0 - (i / math.max(1, results.length));
        if (rel >= 0.90) {
          // Exact title / subtitle / synonym matches always stay pinned first.
          total = (rel * 10.0) + (0.25 * aff);
        } else {
          total = (rel * 1.45) +
              (0.20 * providerPrior) +
              (0.95 * aff) +
              negativePenalty;
        }
      }
      scored.add((item: item, score: total, idx: i));
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
    });
    return scored.map((e) => e.item).toList(growable: false);
  }

  double _textRelevance(MediaItem item, String q, List<String> tokens) {
    final title = item.title.trim().toLowerCase();
    final subtitle = (item.subtitle ?? '').trim().toLowerCase();
    final synonyms = item.synonyms.map((s) => s.trim().toLowerCase()).toList();
    if (title == q) return 1.0;
    if (subtitle == q || synonyms.any((s) => s == q)) return 0.95;
    if (title.startsWith(q)) return 0.85;
    final haystackTitle = '$title $subtitle ${synonyms.join(' ')}';
    if (tokens.isNotEmpty && tokens.every((t) => haystackTitle.contains(t))) {
      return 0.72;
    }
    if (title.contains(q)) return 0.62;
    if (subtitle.contains(q) || synonyms.any((s) => s.contains(q))) return 0.50;
    if (item.genres.any((g) => g.toLowerCase().contains(q)) ||
        item.tags.any((t) => t.toLowerCase().contains(q))) {
      return 0.38;
    }
    if ((item.synopsis ?? '').toLowerCase().contains(q)) return 0.25;
    return 0.30;
  }
}
