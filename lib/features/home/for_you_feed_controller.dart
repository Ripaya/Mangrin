import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../data/models/media_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/services/anilist_auth_service.dart';

/// Resolves the dynamic heading for the Home discovery section:
/// 1. Connected tracking service username (e.g. AniList `viewerName`).
/// 2. Custom display name chosen in the `You` tab (when changed from `'Reader'`).
/// 3. Falls back to `'For You'`.
String resolveForYouSectionTitle({
  AppPreferencesRepository? prefs,
  AniListAuthService? anilistAuth,
}) {
  if (anilistAuth != null && anilistAuth.isLoggedIn) {
    final serviceName = anilistAuth.viewerName?.trim();
    if (serviceName != null && serviceName.isNotEmpty) {
      return 'For $serviceName';
    }
  }
  final customName = prefs?.displayName.trim();
  if (customName != null &&
      customName.isNotEmpty &&
      customName.toLowerCase() != 'reader') {
    return 'For $customName';
  }
  return 'For You';
}

/// Simple, personalization-free controller for the two-layer `For You` rows.
///
/// Picks default random content from available candidates while gently boosting
/// titles that share tags or genres with items in the user's Stack. Slots stay
/// pinned in SharedPreferences until the user explicitly taps refresh.
class ForYouFeedController extends ChangeNotifier {
  ForYouFeedController({
    this._prefs,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  SharedPreferences? _prefs;
  final DateTime Function() _clock;

  static const int initialPerLayer = 14;
  static const int pageBatchSize = 12;

  List<MediaItem> _upperItems = const [];
  List<MediaItem> _lowerItems = const [];
  int _upperPage = 1;
  int _lowerPage = 1;
  int _refreshSeed = 0;
  int _savedAtMs = 0;
  bool _loaded = false;
  bool _refreshing = false;
  bool _loadingMoreUpper = false;
  bool _loadingMoreLower = false;
  Future<void>? _loadFuture;

  List<MediaItem> get upperItems => List.unmodifiable(_upperItems);
  List<MediaItem> get lowerItems => List.unmodifiable(_lowerItems);
  bool get hasItems => _upperItems.isNotEmpty || _lowerItems.isNotEmpty;
  bool get isLoaded => _loaded;
  bool get isRefreshing => _refreshing;
  bool get isLoadingMoreUpper => _loadingMoreUpper;
  bool get isLoadingMoreLower => _loadingMoreLower;
  int get refreshSeed => _refreshSeed;
  int get savedAtMs => _savedAtMs;

  static String _normKey(String raw) => raw.trim().toLowerCase();

  static String _titleKey(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  static Set<String> extractStackTags(LibraryRepository library) {
    final tags = <String>{};
    for (final entry in library.entries) {
      for (final g in entry.media.genres) {
        final norm = _normKey(g);
        if (norm.isNotEmpty) tags.add(norm);
      }
      for (final t in entry.media.tags) {
        final norm = _normKey(t);
        if (norm.isNotEmpty) tags.add(norm);
      }
    }
    return tags;
  }

  /// Counts overlapping tags/genres between [item] and [stackTags].
  static int overlapCount(MediaItem item, Set<String> stackTags) {
    if (stackTags.isEmpty) return 0;
    final seen = <String>{};
    for (final g in item.genres) {
      final norm = _normKey(g);
      if (norm.isNotEmpty && stackTags.contains(norm)) seen.add(norm);
    }
    for (final t in item.tags) {
      final norm = _normKey(t);
      if (norm.isNotEmpty && stackTags.contains(norm)) seen.add(norm);
    }
    return seen.length;
  }

  /// Weighted random sample without replacement (Efraimidis–Spirakis).
  /// Every title starts with base weight `1.0` (so random content always appears)
  /// plus a gentle boost for shared tags with the user's stack.
  static List<MediaItem> pickWeightedRandom({
    required List<MediaItem> candidates,
    required Set<String> stackTags,
    required Set<String> excludedIds,
    required Set<String> excludedTitles,
    required int limit,
    required int seed,
  }) {
    if (candidates.isEmpty || limit <= 0) return const [];
    final rng = math.Random(seed);
    final seenIds = <String>{...excludedIds};
    final seenTitles = <String>{...excludedTitles};
    final scored = <({MediaItem item, double key})>[];

    for (final item in candidates) {
      if (item.id.isEmpty || !seenIds.add(item.id)) continue;
      final tKey = _titleKey(item.title);
      if (tKey.isEmpty || !seenTitles.add(tKey)) continue;

      final matches = overlapCount(item, stackTags);
      // Base weight 1.0 keeps random variety; gentle tag bonus (+0.65 each,
      // capped at +2.6) surfaces a bit more content sharing stack tags.
      final weight = 1.0 + math.min(matches * 0.65, 2.6);
      final u = rng.nextDouble().clamp(1e-6, 1.0);
      final key = math.pow(u, 1.0 / weight).toDouble();
      scored.add((item: item, key: key));
    }

    scored.sort((a, b) => b.key.compareTo(a.key));
    return scored.take(limit).map((e) => e.item).toList(growable: false);
  }

  Future<SharedPreferences> _ensurePrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      final prefs = await _ensurePrefs();
      final raw = prefs.getString(AppConstants.forYouFeedCacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          _upperItems = _parseMediaList(map['upper']);
          _lowerItems = _parseMediaList(map['lower']);
          _upperPage = (map['upperPage'] as num?)?.toInt().clamp(1, 500) ?? 1;
          _lowerPage = (map['lowerPage'] as num?)?.toInt().clamp(1, 500) ?? 1;
          _refreshSeed = (map['refreshSeed'] as num?)?.toInt() ?? 0;
          _savedAtMs = (map['savedAtMs'] as num?)?.toInt() ?? 0;
        }
      }
    } catch (_) {
      // Corrupt snapshot never blocks Home startup.
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  static List<MediaItem> _parseMediaList(dynamic raw) {
    if (raw is! List) return const [];
    final out = <MediaItem>[];
    for (final entry in raw) {
      if (entry is Map) {
        try {
          final item = MediaItem.fromJson(Map<String, dynamic>.from(entry));
          if (item.id.isNotEmpty && item.title.trim().isNotEmpty) {
            out.add(item);
          }
        } catch (_) {}
      }
    }
    return out;
  }

  Future<void> _persist() async {
    try {
      final prefs = await _ensurePrefs();
      final payload = jsonEncode({
        'upper': [for (final m in _upperItems) m.toJson()],
        'lower': [for (final m in _lowerItems) m.toJson()],
        'upperPage': _upperPage,
        'lowerPage': _lowerPage,
        'refreshSeed': _refreshSeed,
        'savedAtMs': _savedAtMs,
      });
      await prefs.setString(AppConstants.forYouFeedCacheKey, payload);
    } catch (_) {}
  }

  Set<String> _libraryIds(LibraryRepository library) =>
      {for (final e in library.entries) e.media.id};

  Future<void> seedIfEmpty({
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
  }) async {
    if (!_loaded) await load();
    if (hasItems || _refreshing || localSeedPool.isEmpty) return;

    final stackTags = extractStackTags(library);
    final trackedIds = _libraryIds(library);
    final seed = _refreshSeed ^ _clock().millisecondsSinceEpoch;
    final upper = pickWeightedRandom(
      candidates: localSeedPool,
      stackTags: stackTags,
      excludedIds: trackedIds,
      excludedTitles: const {},
      limit: initialPerLayer,
      seed: seed,
    );
    final lower = pickWeightedRandom(
      candidates: localSeedPool,
      stackTags: stackTags,
      excludedIds: {...trackedIds, for (final m in upper) m.id},
      excludedTitles: {for (final m in upper) _titleKey(m.title)},
      limit: initialPerLayer,
      seed: seed + 7919,
    );
    if (upper.isEmpty && lower.isEmpty) return;
    _upperItems = upper;
    _lowerItems = lower;
    _savedAtMs = _clock().millisecondsSinceEpoch;
    await _persist();
    notifyListeners();
  }

  Future<void> refresh({
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
    bool fetchRemote = false,
  }) async {
    if (!_loaded) await load();
    if (_refreshing) return;
    _refreshing = true;
    notifyListeners();

    try {
      _refreshSeed = _refreshSeed + 1;
      _upperPage = 1;
      _lowerPage = 1;
      final extra = <MediaItem>[];

      if (fetchRemote && metadata != null) {
        final randomPage = (_refreshSeed % 5) + 1;
        final fetched = await Future.wait([
          metadata
              .fetchSorted(
                sort: const ['POPULARITY_DESC'],
                page: randomPage,
                perPage: 24,
                forceRefresh: true,
              )
              .catchError((_) => const <MediaItem>[]),
          metadata
              .fetchSorted(
                sort: const ['SCORE_DESC'],
                page: ((_refreshSeed + 2) % 5) + 1,
                perPage: 24,
                forceRefresh: true,
              )
              .catchError((_) => const <MediaItem>[]),
        ]);
        extra
          ..addAll(fetched[0])
          ..addAll(fetched[1]);
      }

      final pool = [...localSeedPool, ...extra];
      if (pool.isEmpty) return;
      final stackTags = extractStackTags(library);
      final trackedIds = _libraryIds(library);
      final seed = _refreshSeed * 100003 + _clock().millisecondsSinceEpoch;

      final upper = pickWeightedRandom(
        candidates: pool,
        stackTags: stackTags,
        excludedIds: trackedIds,
        excludedTitles: const {},
        limit: initialPerLayer,
        seed: seed,
      );
      final lower = pickWeightedRandom(
        candidates: pool,
        stackTags: stackTags,
        excludedIds: {...trackedIds, for (final m in upper) m.id},
        excludedTitles: {for (final m in upper) _titleKey(m.title)},
        limit: initialPerLayer,
        seed: seed + 7919,
      );

      if (upper.isNotEmpty || lower.isNotEmpty) {
        _upperItems = upper;
        _lowerItems = lower;
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreUpper({
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
  }) async {
    if (!_loaded) await load();
    if (_loadingMoreUpper || _refreshing) return;
    _loadingMoreUpper = true;
    notifyListeners();

    try {
      final excludedIds = {
        ..._libraryIds(library),
        for (final m in _upperItems) m.id,
        for (final m in _lowerItems) m.id,
      };
      final excludedTitles = {
        for (final m in _upperItems) _titleKey(m.title),
        for (final m in _lowerItems) _titleKey(m.title),
      };
      final stackTags = extractStackTags(library);
      var pool = List<MediaItem>.from(localSeedPool);

      var added = pickWeightedRandom(
        candidates: pool,
        stackTags: stackTags,
        excludedIds: excludedIds,
        excludedTitles: excludedTitles,
        limit: pageBatchSize,
        seed: _refreshSeed * 31 + _upperPage * 17,
      );

      if (added.length < 6 && metadata != null) {
        _upperPage++;
        final remote = await metadata
            .fetchSorted(
              sort: const ['POPULARITY_DESC'],
              page: _upperPage,
              perPage: 24,
            )
            .catchError((_) => const <MediaItem>[]);
        pool = [...pool, ...remote];
        added = pickWeightedRandom(
          candidates: pool,
          stackTags: stackTags,
          excludedIds: excludedIds,
          excludedTitles: excludedTitles,
          limit: pageBatchSize,
          seed: _refreshSeed * 31 + _upperPage * 17,
        );
      }

      if (added.isNotEmpty) {
        _upperItems = [..._upperItems, ...added];
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _loadingMoreUpper = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreLower({
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
  }) async {
    if (!_loaded) await load();
    if (_loadingMoreLower || _refreshing) return;
    _loadingMoreLower = true;
    notifyListeners();

    try {
      final excludedIds = {
        ..._libraryIds(library),
        for (final m in _upperItems) m.id,
        for (final m in _lowerItems) m.id,
      };
      final excludedTitles = {
        for (final m in _upperItems) _titleKey(m.title),
        for (final m in _lowerItems) _titleKey(m.title),
      };
      final stackTags = extractStackTags(library);
      var pool = List<MediaItem>.from(localSeedPool);

      var added = pickWeightedRandom(
        candidates: pool,
        stackTags: stackTags,
        excludedIds: excludedIds,
        excludedTitles: excludedTitles,
        limit: pageBatchSize,
        seed: _refreshSeed * 43 + _lowerPage * 29 + 7919,
      );

      if (added.length < 6 && metadata != null) {
        _lowerPage++;
        final remote = await metadata
            .fetchSorted(
              sort: const ['SCORE_DESC'],
              page: _lowerPage,
              perPage: 24,
            )
            .catchError((_) => const <MediaItem>[]);
        pool = [...pool, ...remote];
        added = pickWeightedRandom(
          candidates: pool,
          stackTags: stackTags,
          excludedIds: excludedIds,
          excludedTitles: excludedTitles,
          limit: pageBatchSize,
          seed: _refreshSeed * 43 + _lowerPage * 29 + 7919,
        );
      }

      if (added.isNotEmpty) {
        _lowerItems = [..._lowerItems, ...added];
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _loadingMoreLower = false;
      notifyListeners();
    }
  }
}
