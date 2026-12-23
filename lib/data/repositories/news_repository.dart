import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/news_item.dart';
import '../sources/mal_rss_source.dart';

/// Repository for fetching and caching editorial news & release updates.
class NewsRepository {
  NewsRepository({NewsSource? source, this._prefs, DateTime Function()? clock})
    : _source = source ?? MalRssSource(),
      _now = clock ?? DateTime.now;

  static const Duration cacheTtl = Duration(minutes: 30);

  final NewsSource _source;
  final DateTime Function() _now;
  SharedPreferences? _prefs;
  List<NewsItem>? _cachedItems;
  DateTime? _cachedAt;
  Future<List<NewsItem>>? _inFlight;
  Future<void>? _diskLoadFuture;

  Future<void> loadDiskCache() => _diskLoadFuture ??= _loadDiskCacheInternal();

  Future<void> _loadDiskCacheInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.newsCacheStorageKey);
      final updatedAtMs = _prefs!.getInt(AppConstants.newsCacheUpdatedAtKey);
      if (updatedAtMs != null) {
        _cachedAt = DateTime.fromMillisecondsSinceEpoch(updatedAtMs);
      }
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .map((m) => NewsItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (list.isNotEmpty) {
        _cachedItems = list;
      }
    } catch (_) {}
  }

  List<NewsItem>? get cachedItems => _cachedItems;

  bool _isCacheFresh() {
    final updatedAt = _cachedAt;
    if (updatedAt == null) return false;
    return _now().difference(updatedAt) < cacheTtl;
  }

  Future<List<NewsItem>> fetchNews({bool forceRefresh = false}) async {
    await loadDiskCache();
    final cached = _cachedItems;
    if (!forceRefresh &&
        cached != null &&
        cached.isNotEmpty &&
        _isCacheFresh()) {
      return cached;
    }
    if (_inFlight != null) return _inFlight!;

    final future = () async {
      try {
        final items = await _source.fetchFeed(includeFeatured: true);
        if (items.isNotEmpty) {
          final fetchedAt = _now();
          _cachedItems = items;
          _cachedAt = fetchedAt;
          await _saveDiskCache(items, fetchedAt);
          return items;
        }
        if (cached != null && cached.isNotEmpty) return cached;
        return items;
      } catch (_) {
        // Offline-first: a failed refresh must never discard last good news.
        if (cached != null && cached.isNotEmpty) return cached;
        rethrow;
      }
    }();
    _inFlight = future.whenComplete(() => _inFlight = null);
    return _inFlight!;
  }

  Future<void> _saveDiskCache(List<NewsItem> items, DateTime updatedAt) async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(
        AppConstants.newsCacheStorageKey,
        jsonEncode(items.map((n) => n.toJson()).toList()),
      );
      await _prefs!.setInt(
        AppConstants.newsCacheUpdatedAtKey,
        updatedAt.millisecondsSinceEpoch,
      );
    } catch (_) {}
  }
}
