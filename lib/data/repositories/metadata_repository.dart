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

  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return fetchTrending(
        formatFilter: formatFilter,
        forceRefresh: forceRefresh,
      );
    }

    final key = 'search:${formatFilter?.name ?? 'all'}:$normalized';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    return _dedupe(key, () async {
      final items = await _activeSource.search(
        query,
        formatFilter: formatFilter,
      );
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
