import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/media_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../constants/app_constants.dart';
import 'on_device_personalization_engine.dart';
import 'personalization_math.dart';
import 'personalization_store_models.dart';

/// Resolves the dynamic heading for the Home recommendation section:
/// 1. Connected tracking service username (e.g. AniList `viewerName`).
/// 2. Custom display name chosen in the `You` tab (when changed from default `'Reader'`).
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

/// Persisted snapshot backing the two-layer horizontal recommendation section.
///
/// Once saved, each suggestion stays locked in its exact slot until the user
/// explicitly taps the section's refresh button (or resets their taste profile).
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
  int _upperSortCursor = 0;
  int _lowerGenreCursor = 0;
  int _refreshSeed = 0;
  int _savedAtMs = 0;
  int _lastObservedResetEpoch = 0;
  List<String> _lastMutedTags = const [];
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

  static const List<List<String>> _upperFallbackSorts = [
    ['SCORE_DESC', 'POPULARITY_DESC'],
    ['TRENDING_DESC', 'SCORE_DESC'],
    ['POPULARITY_DESC', 'SCORE_DESC'],
    ['FAVOURITES_DESC', 'SCORE_DESC'],
  ];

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
          _upperSortCursor = (map['upperSortCursor'] as num?)?.toInt() ?? 0;
          _lowerGenreCursor = (map['lowerGenreCursor'] as num?)?.toInt() ?? 0;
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
        'upperSortCursor': _upperSortCursor,
        'lowerGenreCursor': _lowerGenreCursor,
        'refreshSeed': _refreshSeed,
        'savedAtMs': _savedAtMs,
      });
      await prefs.setString(AppConstants.forYouFeedCacheKey, payload);
    } catch (_) {}
  }

  /// Syncs lightweight engine invariants (taste-profile reset and muted tags)
  /// without ever shuffling or disturbing already-saved slots.
  void syncEngineState(
    OnDevicePersonalizationEngine engine, {
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    bool enabled = true,
  }) {
    if (!_loaded) return;
    if (engine.tasteResetEpoch != _lastObservedResetEpoch) {
      _lastObservedResetEpoch = engine.tasteResetEpoch;
      if (enabled && localSeedPool.isNotEmpty) {
        unawaited(
          refresh(
            engine: engine,
            library: library,
            localSeedPool: localSeedPool,
          ),
        );
      } else {
        _upperItems = const [];
        _lowerItems = const [];
        _upperPage = 1;
        _lowerPage = 1;
        _savedAtMs = 0;
        unawaited(_persist());
        notifyListeners();
      }
      return;
    }

    final muted = engine.mutedTags;
    if (!listEquals(muted, _lastMutedTags)) {
      _lastMutedTags = List<String>.from(muted);
      if (muted.isEmpty) return;
      final mutedSet = muted.map(normalizePersonalizationTag).toSet();
      bool isMuted(MediaItem item) => [...item.genres, ...item.tags]
          .map(normalizePersonalizationTag)
          .any(mutedSet.contains);
      final nextUpper = _upperItems.where((m) => !isMuted(m)).toList();
      final nextLower = _lowerItems.where((m) => !isMuted(m)).toList();
      if (nextUpper.length != _upperItems.length ||
          nextLower.length != _lowerItems.length) {
        _upperItems = nextUpper;
        _lowerItems = nextLower;
        unawaited(_persist());
        notifyListeners();
      }
    }
  }

  List<CandidateItem> _buildCandidateList({
    required OnDevicePersonalizationEngine engine,
    required List<MediaItem> localSeedPool,
    List<MediaItem> extraItems = const [],
  }) {
    final nowMs = _clock().millisecondsSinceEpoch;
    final byId = <String, CandidateItem>{...engine.candidates};
    for (final list in [localSeedPool, extraItems]) {
      for (final media in list) {
        if (media.id.isEmpty || media.title.trim().isEmpty) continue;
        final incoming = CandidateItem.fromMediaItem(
          media,
          source: 'anilist_edges',
          fetchedAtMs: nowMs,
        );
        final existing = byId[incoming.titleId];
        byId[incoming.titleId] =
            existing == null ? incoming : existing.mergeRemote(incoming);
      }
    }
    return byId.values.toList(growable: false);
  }

  Future<TwoLayerRecommendationOutput> _compute(
    TwoLayerRecommendationInput input, {
    required bool useIsolate,
  }) {
    if (useIsolate && input.candidates.length >= 40) {
      return Isolate.run(() => computeTwoLayerRecommendations(input));
    }
    return Future<TwoLayerRecommendationOutput>.value(
      computeTwoLayerRecommendations(input),
    );
  }

  /// Populates the two layers ONLY if no saved snapshot exists yet so
  /// existing suggestions always remain pinned in their exact slots.
  Future<void> seedIfEmpty({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    bool useIsolate = true,
  }) async {
    if (!_loaded) await load();
    _lastObservedResetEpoch = engine.tasteResetEpoch;
    _lastMutedTags = List<String>.from(engine.mutedTags);
    if (hasItems || _refreshing) return;
    if (localSeedPool.isEmpty && engine.candidates.isEmpty) return;

    final candidates = _buildCandidateList(
      engine: engine,
      localSeedPool: localSeedPool,
    );
    if (candidates.isEmpty) return;

    final output = await _compute(
      TwoLayerRecommendationInput(
        rulebook: engine.rulebook,
        candidates: candidates,
        libraryRecords: OnDevicePersonalizationEngine.summarizeLibrary(library),
        modelState: engine.modelState,
        nowMs: _clock().millisecondsSinceEpoch,
        upperLimit: initialPerLayer,
        lowerLimit: initialPerLayer,
        refreshSeed: _refreshSeed,
      ),
      useIsolate: useIsolate,
    );

    if (output.upper.isEmpty && output.lower.isEmpty) return;
    _upperItems = [for (final r in output.upper) r.toMediaItem()];
    _lowerItems = [for (final r in output.lower) r.toMediaItem()];
    _savedAtMs = _clock().millisecondsSinceEpoch;
    await _persist();
    notifyListeners();
  }

  /// Explicitly refreshes and replaces both saved horizontal recommendation
  /// snapshots (invoked by the top-right refresh button or Home pull-to-refresh).
  Future<void> refresh({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
    bool fetchRemote = false,
    bool useIsolate = true,
  }) async {
    if (!_loaded) await load();
    if (_refreshing) return;
    _refreshing = true;
    _lastObservedResetEpoch = engine.tasteResetEpoch;
    _lastMutedTags = List<String>.from(engine.mutedTags);
    notifyListeners();

    try {
      _refreshSeed = _refreshSeed + 1;
      _upperPage = 1;
      _lowerPage = 1;
      _upperSortCursor = (_upperSortCursor + 1) % _upperFallbackSorts.length;
      _lowerGenreCursor++;

      final extraRemote = <MediaItem>[];
      if (fetchRemote && metadata != null) {
        final topGenres = _preferredGenres(engine: engine, library: library);
        final neutralGenre = _pickNextNeutralGenre(
          engine: engine,
          library: library,
          metadata: metadata,
          dislikedTags: _dislikedTagSet(engine: engine, library: library),
          offset: _lowerGenreCursor,
        );
        final upperFuture = topGenres.isNotEmpty
            ? metadata
                .fetchByGenres(
                  genres: topGenres.take(2).toList(growable: false),
                  sort: _upperFallbackSorts[_upperSortCursor],
                  page: 1,
                  perPage: 24,
                  forceRefresh: true,
                )
                .catchError((_) => const <MediaItem>[])
            : metadata
                .fetchSorted(
                  sort: _upperFallbackSorts[_upperSortCursor],
                  page: 1,
                  perPage: 24,
                  forceRefresh: true,
                )
                .catchError((_) => const <MediaItem>[]);
        final lowerFuture = neutralGenre != null
            ? metadata
                .fetchByGenres(
                  genres: [neutralGenre],
                  sort: const ['POPULARITY_DESC', 'SCORE_DESC'],
                  page: 1,
                  perPage: 24,
                  forceRefresh: true,
                )
                .catchError((_) => const <MediaItem>[])
            : Future<List<MediaItem>>.value(const []);
        final fetched = await Future.wait([upperFuture, lowerFuture]);
        extraRemote
          ..addAll(fetched[0])
          ..addAll(fetched[1]);
      }

      final candidates = _buildCandidateList(
        engine: engine,
        localSeedPool: localSeedPool,
        extraItems: extraRemote,
      );
      if (candidates.isEmpty) return;

      final output = await _compute(
        TwoLayerRecommendationInput(
          rulebook: engine.rulebook,
          candidates: candidates,
          libraryRecords:
              OnDevicePersonalizationEngine.summarizeLibrary(library),
          modelState: engine.modelState,
          nowMs: _clock().millisecondsSinceEpoch,
          upperLimit: initialPerLayer,
          lowerLimit: initialPerLayer,
          refreshSeed: _refreshSeed,
        ),
        useIsolate: useIsolate,
      );

      if (output.upper.isNotEmpty || output.lower.isNotEmpty) {
        _upperItems = [for (final r in output.upper) r.toMediaItem()];
        _lowerItems = [for (final r in output.lower) r.toMediaItem()];
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  /// Appends favorable unseen recommendations to the tail of the upper layer
  /// without ever disturbing already-saved slots.
  Future<void> loadMoreUpper({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
    bool useIsolate = true,
  }) async {
    if (!_loaded) await load();
    if (_loadingMoreUpper || _refreshing) return;
    _loadingMoreUpper = true;
    notifyListeners();

    try {
      final existingIds = <String>{
        for (final m in _upperItems) m.id,
        for (final m in _lowerItems) m.id,
      };
      final existingTitles = <String>{
        for (final m in _upperItems) normalizeRecommendationTitleKey(m.title),
        for (final m in _lowerItems) normalizeRecommendationTitleKey(m.title),
      };

      // 1. Drain local unseen candidates first.
      var candidates = _buildCandidateList(
        engine: engine,
        localSeedPool: localSeedPool,
      );
      var computed = await _compute(
        TwoLayerRecommendationInput(
          rulebook: engine.rulebook,
          candidates: candidates,
          libraryRecords:
              OnDevicePersonalizationEngine.summarizeLibrary(library),
          modelState: engine.modelState,
          nowMs: _clock().millisecondsSinceEpoch,
          excludedIds: existingIds,
          excludedTitleKeys: existingTitles,
          upperLimit: pageBatchSize,
          lowerLimit: 0,
          refreshSeed: _refreshSeed + _upperPage,
        ),
        useIsolate: useIsolate,
      );

      // 2. When local reserve runs thin, fetch the next remote page through MetadataRepository.
      if (computed.upper.length < 6 && metadata != null) {
        final remotePage = await _fetchNextUpperRemotePage(
          engine: engine,
          library: library,
          metadata: metadata,
        );
        if (remotePage.isNotEmpty) {
          unawaited(
            engine.upsertCandidatesFromMedia(
              remotePage,
              library: library,
              recompute: false,
            ),
          );
          candidates = _buildCandidateList(
            engine: engine,
            localSeedPool: localSeedPool,
            extraItems: remotePage,
          );
          computed = await _compute(
            TwoLayerRecommendationInput(
              rulebook: engine.rulebook,
              candidates: candidates,
              libraryRecords:
                  OnDevicePersonalizationEngine.summarizeLibrary(library),
              modelState: engine.modelState,
              nowMs: _clock().millisecondsSinceEpoch,
              excludedIds: existingIds,
              excludedTitleKeys: existingTitles,
              upperLimit: pageBatchSize,
              lowerLimit: 0,
              refreshSeed: _refreshSeed + _upperPage,
            ),
            useIsolate: useIsolate,
          );
        }
      }

      if (computed.upper.isNotEmpty) {
        _upperItems = [
          ..._upperItems,
          for (final r in computed.upper) r.toMediaItem(),
        ];
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _loadingMoreUpper = false;
      notifyListeners();
    }
  }

  /// Appends neutral, untried unseen recommendations (excluding disliked tags)
  /// to the tail of the lower layer without ever disturbing already-saved slots.
  Future<void> loadMoreLower({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required List<MediaItem> localSeedPool,
    MetadataRepository? metadata,
    bool useIsolate = true,
  }) async {
    if (!_loaded) await load();
    if (_loadingMoreLower || _refreshing) return;
    _loadingMoreLower = true;
    notifyListeners();

    try {
      final existingIds = <String>{
        for (final m in _upperItems) m.id,
        for (final m in _lowerItems) m.id,
      };
      final existingTitles = <String>{
        for (final m in _upperItems) normalizeRecommendationTitleKey(m.title),
        for (final m in _lowerItems) normalizeRecommendationTitleKey(m.title),
      };

      var candidates = _buildCandidateList(
        engine: engine,
        localSeedPool: localSeedPool,
      );
      var computed = await _compute(
        TwoLayerRecommendationInput(
          rulebook: engine.rulebook,
          candidates: candidates,
          libraryRecords:
              OnDevicePersonalizationEngine.summarizeLibrary(library),
          modelState: engine.modelState,
          nowMs: _clock().millisecondsSinceEpoch,
          excludedIds: existingIds,
          excludedTitleKeys: existingTitles,
          upperLimit: 0,
          lowerLimit: pageBatchSize,
          refreshSeed: _refreshSeed + _lowerPage,
        ),
        useIsolate: useIsolate,
      );

      if (computed.lower.length < 6 && metadata != null) {
        final remotePage = await _fetchNextLowerRemotePage(
          engine: engine,
          library: library,
          metadata: metadata,
          dislikedTags: computed.dislikedTags,
        );
        if (remotePage.isNotEmpty) {
          unawaited(
            engine.upsertCandidatesFromMedia(
              remotePage,
              library: library,
              recompute: false,
            ),
          );
          candidates = _buildCandidateList(
            engine: engine,
            localSeedPool: localSeedPool,
            extraItems: remotePage,
          );
          computed = await _compute(
            TwoLayerRecommendationInput(
              rulebook: engine.rulebook,
              candidates: candidates,
              libraryRecords:
                  OnDevicePersonalizationEngine.summarizeLibrary(library),
              modelState: engine.modelState,
              nowMs: _clock().millisecondsSinceEpoch,
              excludedIds: existingIds,
              excludedTitleKeys: existingTitles,
              upperLimit: 0,
              lowerLimit: pageBatchSize,
              refreshSeed: _refreshSeed + _lowerPage,
            ),
            useIsolate: useIsolate,
          );
        }
      }

      if (computed.lower.isNotEmpty) {
        _lowerItems = [
          ..._lowerItems,
          for (final r in computed.lower) r.toMediaItem(),
        ];
        _savedAtMs = _clock().millisecondsSinceEpoch;
        await _persist();
      }
    } finally {
      _loadingMoreLower = false;
      notifyListeners();
    }
  }

  Future<List<MediaItem>> _fetchNextUpperRemotePage({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required MetadataRepository metadata,
  }) async {
    _upperPage++;
    final topGenres = _preferredGenres(engine: engine, library: library);
    final sort = _upperFallbackSorts[_upperSortCursor];
    try {
      List<MediaItem> fetched;
      if (topGenres.isNotEmpty) {
        final g = topGenres[(_upperPage - 2) % topGenres.length];
        fetched = await metadata.fetchByGenres(
          genres: [g],
          sort: sort,
          page: _upperPage,
          perPage: 24,
        );
        if (fetched.isEmpty) {
          _upperSortCursor = (_upperSortCursor + 1) % _upperFallbackSorts.length;
          fetched = await metadata.fetchSorted(
            sort: _upperFallbackSorts[_upperSortCursor],
            page: _upperPage,
            perPage: 24,
          );
        }
      } else {
        fetched = await metadata.fetchSorted(
          sort: sort,
          page: _upperPage,
          perPage: 24,
        );
      }
      return fetched;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MediaItem>> _fetchNextLowerRemotePage({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required MetadataRepository metadata,
    required Set<String> dislikedTags,
  }) async {
    _lowerPage++;
    _lowerGenreCursor++;
    try {
      final genre = _pickNextNeutralGenre(
        engine: engine,
        library: library,
        metadata: metadata,
        dislikedTags: dislikedTags,
        offset: _lowerGenreCursor,
      );
      if (genre != null) {
        final fetched = await metadata.fetchByGenres(
          genres: [genre],
          sort: const ['POPULARITY_DESC', 'SCORE_DESC'],
          page: ((_lowerPage - 1) % 5) + 1,
          perPage: 24,
        );
        if (fetched.isNotEmpty) return fetched;
      }
      return await metadata.fetchSorted(
        sort: const ['POPULARITY_DESC', 'SCORE_DESC'],
        page: _lowerPage,
        perPage: 24,
      );
    } catch (_) {
      return const [];
    }
  }

  List<String> _preferredGenres({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
  }) {
    final counts = <String, double>{};
    for (final entry in library.entries) {
      if (entry.rating != null && entry.rating! < 5.0) continue;
      if (entry.status.name == 'dropped') continue;
      final w = entry.rating != null && entry.rating! >= 8.0 ? 2.0 : 1.0;
      for (final g in entry.media.genres) {
        final trimmed = g.trim();
        if (trimmed.isNotEmpty) {
          counts[trimmed] = (counts[trimmed] ?? 0.0) + w;
        }
      }
    }
    final mutedSet = engine.mutedTags.map(normalizePersonalizationTag).toSet();
    final sorted = counts.entries
        .where((e) => !mutedSet.contains(normalizePersonalizationTag(e.key)))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.map((e) => e.key).toList(growable: false);
  }

  Set<String> _dislikedTagSet({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
  }) {
    final set = <String>{
      ...engine.mutedTags.map(normalizePersonalizationTag),
      for (final e in engine.modelState.shortTermTags.entries)
        if (e.value < -0.20) e.key,
      for (final e in engine.modelState.longTermTags.entries)
        if (e.value < -0.20) e.key,
    };
    for (final entry in library.entries) {
      if (entry.status.name == 'dropped' ||
          (entry.rating != null && entry.rating! < 5.0)) {
        for (final g in entry.media.genres) {
          set.add(normalizePersonalizationTag(g));
        }
      }
    }
    return set;
  }

  String? _pickNextNeutralGenre({
    required OnDevicePersonalizationEngine engine,
    required LibraryRepository library,
    required MetadataRepository metadata,
    required Set<String> dislikedTags,
    required int offset,
  }) {
    final preferredSet = _preferredGenres(engine: engine, library: library)
        .take(3)
        .map(normalizePersonalizationTag)
        .toSet();
    final neutral = metadata.genres.where((g) {
      final norm = normalizePersonalizationTag(g);
      return norm.isNotEmpty &&
          !preferredSet.contains(norm) &&
          !dislikedTags.contains(norm);
    }).toList(growable: false);
    if (neutral.isEmpty) return null;
    return neutral[offset.abs() % neutral.length];
  }
}
