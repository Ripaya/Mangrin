import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/news_item.dart';
import '../sources/mal_rss_source.dart';

/// Repository for fetching and caching editorial news & release updates.
class NewsRepository {
  NewsRepository({NewsSource? source, this._prefs})
      : _source = source ?? MalRssSource();

  final NewsSource _source;
  SharedPreferences? _prefs;
  List<NewsItem>? _cachedItems;
  Future<List<NewsItem>>? _inFlight;
  bool _diskLoaded = false;

  Future<void> loadDiskCache() async {
    if (_diskLoaded) return;
    _diskLoaded = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.newsCacheStorageKey);
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(NewsItem.fromJson)
          .toList();
      if (list.isNotEmpty) {
        _cachedItems = list;
      }
    } catch (_) {}
  }

  List<NewsItem>? get cachedItems => _cachedItems;

  Future<List<NewsItem>> fetchNews({bool forceRefresh = false}) async {
    await loadDiskCache();
    if (!forceRefresh && _cachedItems != null) {
      return _cachedItems!;
    }
    if (_inFlight != null) return _inFlight!;

    final future = () async {
      final items = await _source.fetchFeed(includeFeatured: true);
      _cachedItems = items;
      await _saveDiskCache(items);
      return items;
    }();
    _inFlight = future.whenComplete(() => _inFlight = null);
    return _inFlight!;
  }

  Future<void> _saveDiskCache(List<NewsItem> items) async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(
        AppConstants.newsCacheStorageKey,
        jsonEncode(items.map((n) => n.toJson()).toList()),
      );
    } catch (_) {}
  }
}
