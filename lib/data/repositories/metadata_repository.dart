import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../sources/anilist_source.dart';
import '../sources/mangrin_custom_source.dart';
import '../sources/metadata_source.dart';

/// Unified metadata repository with in-memory + disk caching and in-flight
/// request deduplication so data flows effortlessly across tabs and offline launches.
class MetadataRepository {
  MetadataRepository({
    MetadataSource? primarySource,
    MangrinCustomSource? customSource,
    this._prefs,
  })  : _anilist = primarySource ?? AniListSource(),
        _customSource = customSource ?? const MangrinCustomSource();

  final MetadataSource _anilist;
  final MangrinCustomSource _customSource;
  SharedPreferences? _prefs;

  final Map<String, List<MediaItem>> _cache = {};
  final Map<String, Future<List<MediaItem>>> _inFlight = {};
  bool _diskLoaded = false;

  MetadataSource get _activeSource =>
      _customSource.isConfigured ? _customSource : _anilist;

  String get activeSourceLabel =>
      _customSource.isConfigured ? 'Mangrin Service' : 'AniList';

  Future<void> loadDiskCache() async {
    if (_diskLoaded) return;
    _diskLoaded = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.homeCacheStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        final list = (entry.value as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(MediaItem.fromJson)
            .toList();
        if (list.isNotEmpty) {
          _cache[entry.key] = list;
        }
      }
    } catch (_) {}
  }

  List<MediaItem>? getCachedSorted({
    required List<String> sort,
    int perPage = 24,
    MediaFormat? formatFilter,
  }) {
    final key = 'sorted:${sort.join(',')}:${formatFilter?.name ?? 'all'}:$perPage';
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
      final items = await _activeSource.fetchTrending(formatFilter: formatFilter);
      _cache[key] = items;
      await _saveDiskCache();
      return items;
    });
  }

  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    int perPage = 24,
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    await loadDiskCache();
    final key = 'sorted:${sort.join(',')}:${formatFilter?.name ?? 'all'}:$perPage';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final items = await _activeSource.fetchSorted(
        sort: sort,
        formatFilter: formatFilter,
        perPage: perPage,
      );
      _cache[key] = items;
      await _saveDiskCache();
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
        pool = await _activeSource.fetchSorted(
          sort: sort,
          perPage: fetchCount,
        );
        if (pool.isNotEmpty) {
          _cache[cacheKey] = pool;
          _pruneOldDailyKeys(now);
          await _saveDiskCache();
        }
      } catch (_) {
        pool = _cache[cacheKey] ?? _findLatestDailyFallback(sort) ?? const [];
      }
    }

    if (pool.isEmpty) return const [];
    final daySeed = now.year * 372 + now.month * 31 + now.day;
    final shift = (daySeed + rotationOffset * 3) % pool.length;
    final rotated = <MediaItem>[
      ...pool.skip(shift),
      ...pool.take(shift),
    ];
    return rotated.take(perPage).toList(growable: false);
  }

  List<MediaItem>? _findLatestDailyFallback(List<String> sort) {
    final prefix = 'daily:${sort.join(',')}:';
    final matches = _cache.keys.where((k) => k.startsWith(prefix)).toList()
      ..sort();
    if (matches.isEmpty) return null;
    return _cache[matches.last];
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
      }
      if (_anilist is AniListSource) {
        final fetched = await _anilist.fetchGenresAndTags();
        if (fetched.genres.isNotEmpty) _genres = fetched.genres;
        if (fetched.tags.isNotEmpty) _tags = fetched.tags;
        await _prefs!.setString(
          AppConstants.genresCacheStorageKey,
          jsonEncode({'genres': _genres, 'tags': _tags}),
        );
      }
    } catch (_) {}
  }

  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    List<String> genres = const [],
    List<String> tags = const [],
    bool forceRefresh = false,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty && genres.isEmpty && tags.isEmpty) {
      return fetchTrending(
        formatFilter: formatFilter,
        forceRefresh: forceRefresh,
      );
    }

    final key =
        'search:${formatFilter?.name ?? 'all'}:${genres.join(',')}:${tags.join(',')}:$normalized';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final source = _activeSource;
      final List<MediaItem> items;
      if (source is AniListSource && (genres.isNotEmpty || tags.isNotEmpty)) {
        items = await source.searchFiltered(
          query,
          formatFilter: formatFilter,
          genres: genres,
          tags: tags,
        );
      } else {
        items = await source.search(
          query,
          formatFilter: formatFilter,
        );
      }
      _cache[key] = items;
      return items;
    });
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
          homeEntries[entry.key] =
              entry.value.map((m) => m.toJson()).toList();
        }
      }
      await _prefs!.setString(
        AppConstants.homeCacheStorageKey,
        jsonEncode(homeEntries),
      );
    } catch (_) {}
  }
}
