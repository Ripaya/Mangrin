import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/home/widgets/story_viewer_screen.dart';
import '../models/media_item.dart';
import '../models/news_item.dart';
import '../sources/anilist_source.dart';

/// Double-checks MAL RSS news matches against canonical **AniList IDs** so
/// spin-offs, remakes, or similarly named series never leak into the wrong
/// tracked title's story or notification feed.
class NewsIdentityVerifier {
  NewsIdentityVerifier({
    Future<int?> Function(int malId)? resolveAniListIdForMalId,
    this._prefs,
  }) : _resolver = resolveAniListIdForMalId;

  static final NewsIdentityVerifier shared = NewsIdentityVerifier();

  static const String _cacheKey = 'mangrin_mal_to_anilist_v1';

  final Future<int?> Function(int malId)? _resolver;
  SharedPreferences? _prefs;
  late final AniListSource _anilist = AniListSource();

  /// Maps `malId` -> `anilistId` (`0` sentinel means confirmed not found).
  final Map<int, int> _malToAniListCache = {};
  final Map<int, Future<int?>> _inFlight = {};
  bool _cacheLoaded = false;

  static final RegExp _malMangaIdRe = RegExp(
    r'(?:myanimelist\.net/manga/|/manga/|(?:\?|&)id=)(\d+)',
    caseSensitive: false,
  );
  static final RegExp _aniListMangaIdRe = RegExp(
    r'anilist\.co/manga/(\d+)',
    caseSensitive: false,
  );

  /// Extracts canonical numeric AniList manga ID from [media], or `null`.
  static int? extractAniListId(MediaItem media) {
    if (media.id.startsWith('anilist:')) {
      final parsed = int.tryParse(media.id.substring('anilist:'.length).trim());
      if (parsed != null && parsed > 0) return parsed;
    }
    final site = media.siteUrl;
    if (site != null && site.isNotEmpty) {
      final match = _aniListMangaIdRe.firstMatch(site);
      final parsed = int.tryParse(match?.group(1) ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  /// Extracts all numeric MAL manga IDs referenced in [news]'s URL or summary.
  static Set<int> extractMalIdsFromNews(NewsItem news) {
    final ids = <int>{};
    for (final text in [news.url, news.summary]) {
      for (final m in _malMangaIdRe.allMatches(text)) {
        final id = int.tryParse(m.group(1) ?? '');
        if (id != null && id > 0) ids.add(id);
      }
    }
    return ids;
  }

  /// Extracts all numeric AniList manga IDs referenced in [news].
  static Set<int> extractAniListIdsFromNews(NewsItem news) {
    final ids = <int>{};
    for (final text in [news.url, news.summary]) {
      for (final m in _aniListMangaIdRe.allMatches(text)) {
        final id = int.tryParse(m.group(1) ?? '');
        if (id != null && id > 0) ids.add(id);
      }
    }
    return ids;
  }

  /// Stable key used inside `StoryBundle.buildFrom(verifiedMatches: ...)`.
  static String matchKey(String mediaId, NewsItem news) =>
      '$mediaId::${news.url.isNotEmpty ? news.url : news.id}';

  Future<void> _ensureCacheLoaded() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          final malId = int.tryParse(k.toString());
          final aniId = v is num ? v.toInt() : int.tryParse(v.toString());
          if (malId != null && malId > 0 && aniId != null && aniId >= 0) {
            _malToAniListCache[malId] = aniId;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _saveCache() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final jsonMap = {
        for (final e in _malToAniListCache.entries) e.key.toString(): e.value,
      };
      await _prefs!.setString(_cacheKey, jsonEncode(jsonMap));
    } catch (_) {}
  }

  /// Resolves a MAL manga ID to its canonical AniList ID with persistent caching.
  Future<int?> resolveAniListIdForMalId(int malId) async {
    if (malId <= 0) return null;
    await _ensureCacheLoaded();
    if (_malToAniListCache.containsKey(malId)) {
      final cached = _malToAniListCache[malId]!;
      return cached > 0 ? cached : null;
    }
    final existing = _inFlight[malId];
    if (existing != null) return existing;

    final future = () async {
      try {
        int? resolved;
        if (_resolver != null) {
          resolved = await _resolver(malId);
        } else {
          final item = await _anilist.fetchByMalId(malId);
          resolved = item != null ? extractAniListId(item) : null;
        }
        _malToAniListCache[malId] = resolved ?? 0;
        await _saveCache();
        return resolved;
      } catch (_) {
        // Network/rate-limit error: do NOT cache negative result so future
        // refreshes can double-check properly.
        return null;
      } finally {
        _inFlight.remove(malId);
      }
    }();
    _inFlight[malId] = future;
    return future;
  }

  /// Double-checks whether [news] truly belongs to [media] by comparing
  /// canonical **AniList IDs** whenever the article references a MAL or
  /// AniList manga ID.
  ///
  /// Returns `true` if confirmed, `false` if proven to belong to a different
  /// AniList ID, or `null` when offline / no IDs exist (allowing caller to
  /// fall back to strict local checks).
  Future<bool?> verifyMatch(MediaItem media, NewsItem news) async {
    final mediaAniId = extractAniListId(media);
    final newsAniIds = extractAniListIdsFromNews(news);
    if (newsAniIds.isNotEmpty && mediaAniId != null) {
      return newsAniIds.contains(mediaAniId);
    }

    final newsMalIds = extractMalIdsFromNews(news);
    if (newsMalIds.isEmpty) {
      return null;
    }

    // Fast path: if media already has a MAL ID and matches, confirm instantly;
    // if media has a MAL ID and none of the news MAL IDs match, still double-
    // check via AniList ID only if media has an AniList ID (handles stale MAL IDs).
    if (media.idMal != null && newsMalIds.contains(media.idMal)) {
      return true;
    }

    if (mediaAniId == null) {
      return media.idMal != null ? false : null;
    }

    var resolvedAny = false;
    for (final malId in newsMalIds.take(3)) {
      final resolvedAniId = await resolveAniListIdForMalId(malId);
      if (resolvedAniId != null && resolvedAniId > 0) {
        resolvedAny = true;
        if (resolvedAniId == mediaAniId) {
          return true;
        }
      }
    }
    if (resolvedAny) {
      // Every referenced MAL manga ID mapped to a DIFFERENT AniList ID.
      return false;
    }
    return null;
  }

  /// Verifies all candidate `(media, news)` matches for [mediaItems] against
  /// [newsFeed] and returns a lookup map suitable for
  /// `StoryBundle.buildFrom(verifiedMatches: ...)`.
  Future<Map<String, bool>> verifyFeedForMedia({
    required List<MediaItem> mediaItems,
    required List<NewsItem> newsFeed,
  }) async {
    final results = <String, bool>{};
    if (mediaItems.isEmpty || newsFeed.isEmpty) return results;

    for (final media in mediaItems) {
      for (final news in newsFeed) {
        final hasMalId = extractMalIdsFromNews(news).isNotEmpty;
        final hasAniId = extractAniListIdsFromNews(news).isNotEmpty;
        // Only spend lookups on items that either matched locally or carry
        // explicit manga IDs that could confirm/refute a match.
        if (!hasMalId && !hasAniId) continue;
        final localMatch = StoryBundle.matchesNewsItem(media, news);
        final mediaHasExactMalMatch =
            media.idMal != null && extractMalIdsFromNews(news).contains(media.idMal);
        if (!localMatch && !mediaHasExactMalMatch && !hasAniId) continue;

        final verdict = await verifyMatch(media, news);
        if (verdict != null) {
          results[matchKey(media.id, news)] = verdict;
        }
      }
    }
    return results;
  }
}
