import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../services/personalization_service.dart';
import '../sources/anilist_source.dart';
import '../sources/mal_metadata_source.dart';
import '../sources/mangrin_custom_source.dart';
import '../sources/metadata_source.dart';

/// Unified metadata repository with automatic **AniList → MyAnimeList**
/// fallback, in-memory + disk caching, and in-flight request deduplication.
class MetadataRepository {
  MetadataRepository({
    MetadataSource? primarySource,
    MetadataSource? fallbackSource,
    MangrinCustomSource? customSource,
    this._prefs,
  }) : _anilist = primarySource ?? AniListSource(),
       _mal = fallbackSource ?? MalMetadataSource(),
       _customSource = customSource ?? const MangrinCustomSource();

  final MetadataSource _anilist;
  final MetadataSource _mal;
  final MangrinCustomSource _customSource;
  SharedPreferences? _prefs;

  final Map<String, List<MediaItem>> _cache = {};
  final Map<String, Future<List<MediaItem>>> _inFlight = {};
  Future<void>? _diskLoadFuture;
  String? _lastUsedSourceId;

  MetadataSource get _activeSource =>
      _customSource.isConfigured ? _customSource : _anilist;

  String? get lastUsedSourceId => _lastUsedSourceId;

  String get activeSourceLabel {
    if (_customSource.isConfigured) return 'Mangrin Service';
    if (_lastUsedSourceId == 'mal') return 'MyAnimeList';
    return 'AniList';
  }

  Future<List<MediaItem>> _fetchWithFallback({
    required Future<List<MediaItem>> Function(MetadataSource source) call,
    bool Function(MetadataSource source)? canUse,
  }) async {
    // Try primary (Mangrin service when configured, otherwise AniList), then
    // AniList (if it was bypassed), then optional MyAnimeList fallback.
    final sources = <MetadataSource>[];
    void addSource(MetadataSource source) {
      if (!sources.any((existing) => identical(existing, source))) {
        sources.add(source);
      }
    }

    addSource(_activeSource);
    addSource(_anilist);
    addSource(_mal);

    Object? firstError;
    StackTrace? firstStack;
    var hadSuccess = false;
    for (final source in sources) {
      if (canUse != null && !canUse(source)) continue;
      try {
        final items = await call(source);
        hadSuccess = true;
        if (items.isNotEmpty) {
          _lastUsedSourceId = source.sourceId;
          return items;
        }
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStack ??= stackTrace;
      }
    }

    // At least one source answered successfully (even with zero matches):
    // treat that as a valid empty result instead of surfacing fallback errors.
    if (hadSuccess) return const <MediaItem>[];
    if (firstError != null && firstStack != null) {
      Error.throwWithStackTrace(firstError, firstStack);
    }
    return const <MediaItem>[];
  }

  Future<void> loadDiskCache() => _diskLoadFuture ??= _loadDiskCacheInternal();

  Future<void> _loadDiskCacheInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.homeCacheStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        final list = (entry.value as List<dynamic>)
            .whereType<Map>()
            .map((m) => MediaItem.fromJson(Map<String, dynamic>.from(m)))
            .where((m) => m.id.isNotEmpty)
            .toList();
        if (list.isNotEmpty) {
          _cache[entry.key] = list;
        }
      }
    } catch (_) {
      _diskLoadFuture = null;
    }
  }

  List<MediaItem>? getCachedSorted({
    required List<String> sort,
    int perPage = 24,
    MediaFormat? formatFilter,
  }) {
    final key =
        'sorted:${sort.join(',')}:${formatFilter?.name ?? 'all'}:$perPage';
    return _cache[key];
  }

  List<MediaItem>? getCachedTrending({MediaFormat? formatFilter}) {
    final key = 'trending:${formatFilter?.name ?? 'all'}';
    return _cache[key];
  }

  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final key = 'trending:${formatFilter?.name ?? 'all'}';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final items = await _fetchWithFallback(
        call: (source) => source.fetchTrending(formatFilter: formatFilter),
      );
      if (items.isNotEmpty) {
        _cache[key] = items;
        await _saveDiskCache();
      }
      return items;
    });
  }

  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    int page = 1,
    int perPage = 24,
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final safePage = page < 1 ? 1 : page;
    final pageSuffix = safePage == 1 ? '' : ':p$safePage';
    final key =
        'sorted:${sort.join(',')}:${formatFilter?.name ?? 'all'}:$perPage$pageSuffix';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final items = await _fetchWithFallback(
        call: (source) => source.fetchSorted(
          sort: sort,
          formatFilter: formatFilter,
          page: safePage,
          perPage: perPage,
        ),
      );
      if (items.isNotEmpty) {
        _cache[key] = items;
        if (safePage == 1) {
          await _saveDiskCache();
        }
      }
      return items;
    });
  }

  /// Fetches a paginated genre-scoped discovery slice routed through the
  /// metadata repository abstraction (AniList filtered when available, falling
  /// back to sorted paging otherwise).
  Future<List<MediaItem>> fetchByGenres({
    required List<String> genres,
    List<String> sort = const ['POPULARITY_DESC', 'SCORE_DESC'],
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final safePage = page < 1 ? 1 : page;
    final cleanGenres = genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList(growable: false);
    if (cleanGenres.isEmpty) {
      return fetchSorted(
        sort: sort,
        page: safePage,
        perPage: perPage,
        formatFilter: formatFilter,
        forceRefresh: forceRefresh,
      );
    }
    final key =
        'genrePage:${formatFilter?.name ?? 'all'}:${sort.join(',')}:${cleanGenres.join(',')}:p$safePage:$perPage';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final items = await _fetchWithFallback(
        canUse: (source) => source is AniListSource,
        call: (source) => (source as AniListSource).searchFiltered(
          '',
          formatFilter: formatFilter,
          genres: cleanGenres,
          sort: sort,
          page: safePage,
          perPage: perPage,
        ),
      );
      if (items.isNotEmpty) {
        _cache[key] = items;
      }
      return items;
    });
  }

  /// Returns a day-rotated slice of [sort] backed by a rolling 5-day local
  /// cache so `Famous`, `Best`, and `New` stay fresh daily and vary on refresh.
  Future<List<MediaItem>> fetchDailyRotated({
    required List<String> sort,
    int perPage = 12,
    int rotationOffset = 0,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final now = DateTime.now();
    final dayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final cacheKey = 'daily:${sort.join(',')}:$dayKey:$perPage';

    List<MediaItem> pool;
    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      pool = _cache[cacheKey]!;
    } else {
      final fetchCount = (perPage * 2).clamp(24, 50);
      try {
        pool = await _fetchWithFallback(
          call: (source) => source.fetchSorted(sort: sort, perPage: fetchCount),
        );
        if (pool.isNotEmpty) {
          _cache[cacheKey] = pool;
          _pruneOldDailyKeys(now);
          await _saveDiskCache();
        } else {
          // A successful-but-empty fetch (e.g. unsupported fallback sort) must
          // not wipe the last good daily rotation.
          pool = _cache[cacheKey] ?? _findLatestDailyFallback(sort) ?? const [];
        }
      } catch (_) {
        pool = _cache[cacheKey] ?? _findLatestDailyFallback(sort) ?? const [];
      }
    }

    if (pool.isEmpty) return const [];
    final daySeed = now.year * 372 + now.month * 31 + now.day;
    final shift = (daySeed + rotationOffset * 3) % pool.length;
    final rotated = <MediaItem>[...pool.skip(shift), ...pool.take(shift)];
    return rotated.take(perPage).toList(growable: false);
  }

  List<MediaItem>? getCachedDaily({
    required List<String> sort,
    int perPage = 20,
    int rotationOffset = 0,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final dateKey =
        '${ref.year}-${ref.month.toString().padLeft(2, '0')}-${ref.day.toString().padLeft(2, '0')}';
    final cacheKey = 'daily:${sort.join(',')}:$dateKey:$perPage';
    final pool = _cache[cacheKey] ?? _findLatestDailyFallback(sort);
    if (pool == null || pool.isEmpty) return null;
    final daySeed = ref.year * 372 + ref.month * 31 + ref.day;
    final shift = (daySeed + rotationOffset * 3) % pool.length;
    final rotated = <MediaItem>[...pool.skip(shift), ...pool.take(shift)];
    return rotated.take(perPage).toList(growable: false);
  }

  List<MediaItem>? _findLatestDailyFallback(List<String> sort) {
    final prefix = 'daily:${sort.join(',')}:';
    final matches = _cache.keys.where((k) => k.startsWith(prefix)).toList()
      ..sort();
    if (matches.isEmpty) return null;
    return _cache[matches.last];
  }

  /// Returns cached targeted personalized candidates for [profileSignature]
  /// (falling back to the most recent cached personalized pool when offline).
  List<MediaItem>? getCachedPersonalizedPool(
    String profileSignature, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final dayKey =
        '${ref.year}-${ref.month.toString().padLeft(2, '0')}-${ref.day.toString().padLeft(2, '0')}';
    final exactPrefix = 'forYou:$profileSignature:$dayKey:';
    for (final entry in _cache.entries) {
      if (entry.key.startsWith(exactPrefix) && entry.value.isNotEmpty) {
        return entry.value;
      }
    }
    final sigPrefix = 'forYou:$profileSignature:';
    final sigMatches = _cache.keys.where((k) => k.startsWith(sigPrefix)).toList()
      ..sort();
    if (sigMatches.isNotEmpty) {
      return _cache[sigMatches.last];
    }
    final anyMatches = _cache.keys.where((k) => k.startsWith('forYou:')).toList()
      ..sort();
    if (anyMatches.isNotEmpty) {
      return _cache[anyMatches.last];
    }
    return null;
  }

  /// Fetches targeted discovery candidates tailored to [query] and caches
  /// them locally under [profileSignature] + current day.
  Future<List<MediaItem>> fetchPersonalizedPool({
    required PersonalizedQuery query,
    required String profileSignature,
    bool forceRefresh = false,
  }) async {
    if (query.isEmpty) return const [];
    await loadDiskCache();
    final now = DateTime.now();
    final dayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final cacheKey = 'forYou:$profileSignature:$dayKey:${query.cacheKeyPart}';
    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }
    final hasTaxonomyFilters =
        query.genres.isNotEmpty || query.tags.isNotEmpty;
    return _dedupe(cacheKey, () async {
      try {
        final items = await _fetchWithFallback(
          canUse: hasTaxonomyFilters ? (s) => s is AniListSource : null,
          call: (source) {
            if (hasTaxonomyFilters && source is AniListSource) {
              return source.searchFiltered(
                '',
                formatFilter: query.formatFilter,
                genres: query.genres,
                tags: query.tags,
                sort: query.sort,
                perPage: query.perPage,
              );
            }
            return source.fetchSorted(
              sort: query.sort,
              formatFilter: query.formatFilter,
              perPage: query.perPage,
            );
          },
        );
        if (items.isNotEmpty) {
          _cache[cacheKey] = items;
          _pruneOldForYouKeys(now);
          await _saveDiskCache();
          return items;
        }
      } catch (_) {
        // Fall through to cached personalized pool when offline or rate-limited.
      }
      return getCachedPersonalizedPool(profileSignature, now: now) ?? const [];
    });
  }

  void _pruneOldForYouKeys(DateTime now) {
    final cutoff = now.subtract(const Duration(days: 5));
    final keys = _cache.keys.where((k) => k.startsWith('forYou:')).toList();
    for (final k in keys) {
      final parts = k.split(':');
      if (parts.length < 4) continue;
      // profileSignature itself uses `::`, so find the YYYY-MM-DD segment.
      final datePart = parts.firstWhere(
        (p) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(p),
        orElse: () => '',
      );
      final date = DateTime.tryParse(datePart);
      if (date != null && date.isBefore(cutoff)) {
        _cache.remove(k);
      }
    }
    final remaining = _cache.keys.where((k) => k.startsWith('forYou:')).toList();
    if (remaining.length > 6) {
      remaining.sort();
      for (final oldKey in remaining.take(remaining.length - 6)) {
        _cache.remove(oldKey);
      }
    }
  }

  void _pruneOldDailyKeys(DateTime now) {
    final cutoff = now.subtract(const Duration(days: 5));
    _cache.removeWhere((k, _) {
      if (!k.startsWith('daily:')) return false;
      final parts = k.split(':');
      if (parts.length < 3) return false;
      final date = DateTime.tryParse(parts[2]);
      return date != null && date.isBefore(cutoff);
    });
  }

  List<String> _genres = const [
    'Action',
    'Adventure',
    'Comedy',
    'Drama',
    'Fantasy',
    'Horror',
    'Mystery',
    'Psychological',
    'Romance',
    'Sci-Fi',
    'Slice of Life',
    'Sports',
    'Supernatural',
    'Thriller',
  ];
  List<String> _tags = const [
    'Isekai',
    'Reincarnation',
    'Martial Arts',
    'School',
    'Magic',
    'Revenge',
    'Time Travel',
    'Full Color',
  ];

  List<String> get genres => _genres;
  List<String> get tags => _tags;

  Future<void> loadGenresAndTags() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.genresCacheStorageKey);
      var cacheIsFresh = false;
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final cachedG = (decoded['genres'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        final cachedT = (decoded['tags'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        if (cachedG.isNotEmpty) _genres = cachedG;
        if (cachedT.isNotEmpty) _tags = cachedT;
        final updatedAtMs = decoded['updatedAt'] as int?;
        if (updatedAtMs != null && cachedG.isNotEmpty && cachedT.isNotEmpty) {
          final age = DateTime.now().difference(
            DateTime.fromMillisecondsSinceEpoch(updatedAtMs),
          );
          cacheIsFresh = age < const Duration(days: 7);
        }
      }
      // Genres & tags rarely change; skip the AniList call when cache is fresh.
      if (cacheIsFresh) return;
      if (_anilist is AniListSource) {
        final fetched = await _anilist.fetchGenresAndTags();
        if (fetched.genres.isNotEmpty) _genres = fetched.genres;
        if (fetched.tags.isNotEmpty) _tags = fetched.tags;
        if (fetched.genres.isEmpty && fetched.tags.isEmpty) return;
        await _prefs!.setString(
          AppConstants.genresCacheStorageKey,
          jsonEncode({
            'genres': _genres,
            'tags': _tags,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          }),
        );
      }
    } catch (_) {}
  }

  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    List<String> genres = const [],
    List<String> tags = const [],
    List<String>? sort,
    bool forceRefresh = false,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty && genres.isEmpty && tags.isEmpty) {
      if (sort != null && sort.isNotEmpty) {
        return fetchSorted(
          sort: sort,
          formatFilter: formatFilter,
          forceRefresh: forceRefresh,
        );
      }
      return fetchTrending(
        formatFilter: formatFilter,
        forceRefresh: forceRefresh,
      );
    }

    final key =
        'search:${formatFilter?.name ?? 'all'}:${sort?.join(',') ?? 'default'}:${genres.join(',')}:${tags.join(',')}:$normalized';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    final hasTaxonomyFilters = genres.isNotEmpty || tags.isNotEmpty;
    return _dedupe(key, () async {
      final items = await _fetchWithFallback(
        // Only AniList can honor AniList genre/tag filters. Skip MAL and
        // unfiltered providers rather than returning titles that contradict
        // the active filters.
        canUse: hasTaxonomyFilters ? (source) => source is AniListSource : null,
        call: (source) {
          if (source is AniListSource) {
            if (hasTaxonomyFilters) {
              return source.searchFiltered(
                query,
                formatFilter: formatFilter,
                genres: genres,
                tags: tags,
                sort: sort,
              );
            }
            return source.search(query, formatFilter: formatFilter, sort: sort);
          }
          return source.search(query, formatFilter: formatFilter);
        },
      );
      if (items.isNotEmpty) {
        _cache[key] = items;
      }
      return items;
    });
  }

  /// Refreshes metadata for a single title without touching chapters.
  Future<MediaItem?> refreshMedia(MediaItem media) async {
    if (media.id.startsWith('anilist:')) {
      final anilistId = int.tryParse(media.id.substring('anilist:'.length));
      if (anilistId != null && _anilist is AniListSource) {
        final refreshed = await _anilist.fetchById(anilistId);
        if (refreshed != null) {
          _lastUsedSourceId = _anilist.sourceId;
          return refreshed;
        }
      }
    }

    final query = media.title.trim();
    if (query.isEmpty) return null;
    final candidates = await search(
      query,
      formatFilter: media.format,
      forceRefresh: true,
    );
    for (final candidate in candidates) {
      if (candidate.id == media.id) return candidate;
      if (media.idMal != null && candidate.idMal == media.idMal) {
        return candidate;
      }
    }
    final normalized = query.toLowerCase();
    for (final candidate in candidates) {
      if (candidate.title.trim().toLowerCase() == normalized) {
        return candidate;
      }
    }
    return null;
  }

  Future<List<MediaItem>> _dedupe(
    String key,
    Future<List<MediaItem>> Function() loader,
  ) async {
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = loader();
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<void> _saveDiskCache() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final homeEntries = <String, dynamic>{};
      for (final entry in _cache.entries) {
        if (!entry.key.startsWith('search:')) {
          homeEntries[entry.key] = entry.value.map((m) => m.toJson()).toList();
        }
      }
      await _prefs!.setString(
        AppConstants.homeCacheStorageKey,
        jsonEncode(homeEntries),
      );
    } catch (_) {}
  }
}
