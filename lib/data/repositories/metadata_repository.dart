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

  /// Returns cached best-of-season picks for the current season (falling back
  /// to the newest cached seasonal list when offline).
  List<MediaItem>? getCachedSeasonalBest({DateTime? now}) {
    final ref = now ?? DateTime.now();
    final window = AniListSource.currentSeasonWindow(ref);
    final dayKey =
        '${ref.year}-${ref.month.toString().padLeft(2, '0')}-${ref.day.toString().padLeft(2, '0')}';
    final exactKey = 'season:${window.key}:$dayKey';
    if (_cache.containsKey(exactKey) && _cache[exactKey]!.isNotEmpty) {
      return _cache[exactKey];
    }
    final seasonPrefix = 'season:${window.key}:';
    final seasonMatches = _cache.keys
        .where((k) => k.startsWith(seasonPrefix))
        .toList()
      ..sort();
    if (seasonMatches.isNotEmpty) {
      return _cache[seasonMatches.last];
    }
    final anyMatches = _cache.keys.where((k) => k.startsWith('season:')).toList()
      ..sort();
    if (anyMatches.isNotEmpty) {
      return _cache[anyMatches.last];
    }
    return null;
  }

  /// Fetches the highest-rated and trending titles from the current release
  /// season, cached per season + day so Home stays fast offline.
  Future<List<MediaItem>> fetchSeasonalBest({
    DateTime? now,
    int perPage = 30,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final ref = now ?? DateTime.now();
    final window = AniListSource.currentSeasonWindow(ref);
    final dayKey =
        '${ref.year}-${ref.month.toString().padLeft(2, '0')}-${ref.day.toString().padLeft(2, '0')}';
    final cacheKey = 'season:${window.key}:$dayKey';
    if (!forceRefresh &&
        _cache.containsKey(cacheKey) &&
        _cache[cacheKey]!.isNotEmpty) {
      return _cache[cacheKey]!;
    }
    return _dedupe(cacheKey, () async {
      try {
        final items = await _fetchWithFallback(
          call: (source) {
            if (source is AniListSource) {
              return source.fetchSeasonalBest(now: ref, perPage: perPage);
            }
            return source.fetchSorted(
              sort: const ['TRENDING_DESC', 'SCORE_DESC'],
              perPage: perPage,
            );
          },
        );
        if (items.isNotEmpty) {
          _cache[cacheKey] = items;
          _pruneOldSeasonKeys(ref);
          await _saveDiskCache();
          return items;
        }
      } catch (_) {}
      return getCachedSeasonalBest(now: ref) ?? const [];
    });
  }

  void _pruneOldSeasonKeys(DateTime now) {
    final cutoff = now.subtract(const Duration(days: 7));
    _cache.removeWhere((k, _) {
      if (!k.startsWith('season:')) return false;
      final parts = k.split(':');
      if (parts.length < 3) return false;
      final date = DateTime.tryParse(parts[2]);
      return date != null && date.isBefore(cutoff);
    });
    final remaining = _cache.keys.where((k) => k.startsWith('season:')).toList();
    if (remaining.length > 4) {
      remaining.sort();
      for (final oldKey in remaining.take(remaining.length - 4)) {
        _cache.remove(oldKey);
      }
    }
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
  /// Preserves existing richer fields (staff, external links, banner art,
  /// synonyms, synopsis) when a fallback response omits them.
  Future<MediaItem?> refreshMedia(MediaItem media) async {
    if (_anilist is AniListSource) {
      if (media.id.startsWith('anilist:')) {
        final anilistId = int.tryParse(media.id.substring('anilist:'.length));
        if (anilistId != null) {
          final refreshed = await _anilist.fetchById(anilistId);
          if (refreshed != null) {
            _lastUsedSourceId = _anilist.sourceId;
            return _mergeMetadata(media, refreshed);
          }
        }
      } else if (media.idMal != null && media.idMal! > 0) {
        final refreshed = await _anilist.fetchByMalId(media.idMal!);
        if (refreshed != null) {
          _lastUsedSourceId = _anilist.sourceId;
          return _mergeMetadata(media, refreshed);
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
      if (candidate.id == media.id) return _mergeMetadata(media, candidate);
      if (media.idMal != null && candidate.idMal == media.idMal) {
        return _mergeMetadata(media, candidate);
      }
    }
    final targetNames = <String>{
      _normalizeTitleForMatch(query),
      if (media.subtitle != null && media.subtitle!.trim().isNotEmpty)
        _normalizeTitleForMatch(media.subtitle!),
      for (final syn in media.synonyms) _normalizeTitleForMatch(syn),
    }..remove('');
    for (final candidate in candidates) {
      final candidateNames = <String>{
        _normalizeTitleForMatch(candidate.title),
        if (candidate.subtitle != null && candidate.subtitle!.trim().isNotEmpty)
          _normalizeTitleForMatch(candidate.subtitle!),
        for (final syn in candidate.synonyms) _normalizeTitleForMatch(syn),
      }..remove('');
      if (targetNames.any(candidateNames.contains)) {
        return _mergeMetadata(media, candidate);
      }
    }
    return null;
  }

  static String _normalizeTitleForMatch(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r"['’`.,!?/\\:;~*+\-–—_\(\)\[\]\{\}]"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static MediaItem _mergeMetadata(MediaItem existing, MediaItem fresh) {
    final freshHasSynopsis =
        fresh.synopsis != null && fresh.synopsis!.trim().isNotEmpty;
    final freshHasBanner =
        fresh.bannerUrl != null && fresh.bannerUrl!.trim().isNotEmpty;
    final freshHasCover =
        fresh.coverUrl != null && fresh.coverUrl!.trim().isNotEmpty;
    final freshHasColor =
        fresh.coverColorHex != null && fresh.coverColorHex!.trim().isNotEmpty;
    final freshHasSite =
        fresh.siteUrl != null && fresh.siteUrl!.trim().isNotEmpty;
    final freshHasSubtitle =
        fresh.subtitle != null && fresh.subtitle!.trim().isNotEmpty;

    // Always preserve the existing local identity (`id`/`source`) so
    // LibraryRepository updates the tracked record in place even when fresh
    // metadata was resolved via MAL-ID bridge or fallback search.
    return MediaItem(
      id: existing.id,
      source: existing.source,
      title: fresh.title.trim().isNotEmpty ? fresh.title : existing.title,
      subtitle: freshHasSubtitle ? fresh.subtitle : existing.subtitle,
      idMal: fresh.idMal ?? existing.idMal,
      synonyms: fresh.synonyms.isNotEmpty ? fresh.synonyms : existing.synonyms,
      format: fresh.format,
      publishingStatus: fresh.publishingStatus != existing.publishingStatus &&
              fresh.publishingStatus.name == 'unknown'
          ? existing.publishingStatus
          : fresh.publishingStatus,
      totalChapters: fresh.totalChapters ?? existing.totalChapters,
      totalChaptersFromSource:
          fresh.totalChapters != null ? false : existing.totalChaptersFromSource,
      coverUrl: freshHasCover ? fresh.coverUrl : existing.coverUrl,
      bannerUrl: freshHasBanner ? fresh.bannerUrl : existing.bannerUrl,
      coverColorHex:
          freshHasColor ? fresh.coverColorHex : existing.coverColorHex,
      genres: fresh.genres.isNotEmpty ? fresh.genres : existing.genres,
      tags: fresh.tags.isNotEmpty ? fresh.tags : existing.tags,
      staff: fresh.staff.isNotEmpty ? fresh.staff : existing.staff,
      externalLinks: fresh.externalLinks.isNotEmpty
          ? fresh.externalLinks
          : existing.externalLinks,
      averageScore: fresh.averageScore ?? existing.averageScore,
      synopsis: freshHasSynopsis ? fresh.synopsis : existing.synopsis,
      siteUrl: freshHasSite ? fresh.siteUrl : existing.siteUrl,
    );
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
