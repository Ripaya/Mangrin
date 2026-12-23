import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../models/publishing_status.dart';
import '../services/request_engine.dart';
import 'metadata_source.dart';

/// MyAnimeList public metadata provider backed directly by `myanimelist.net`
/// endpoints (prefix JSON API for search + `topmanga.php` for rankings/discovery).
/// Requires no API key and serves as a fast fallback/peer alongside AniList.
class MalMetadataSource implements MetadataSource {
  MalMetadataSource({http.Client? client, RequestEngine? engine})
    : _client = client ?? http.Client(),
      _engine = engine ?? RequestEngine.shared;

  final http.Client _client;
  final RequestEngine _engine;

  static const String _mobileUa =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  @override
  String get sourceId => 'mal';

  @override
  bool get isConfigured => true;

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) {
    return fetchSorted(
      sort: const ['TRENDING_DESC', 'POPULARITY_DESC'],
      formatFilter: formatFilter,
      page: page,
      perPage: perPage,
    );
  }

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    // MyAnimeList has no western-comics category or newest-first ranking.
    // Rejecting these lets callers keep their last good cache/local results
    // instead of mislabeling favorites or manga as comics/new releases.
    if (formatFilter == MediaFormat.comic) {
      throw const MalMetadataException(
        'MyAnimeList does not support comic filtering.',
      );
    }
    if (sort.any((s) => s.toUpperCase().contains('START_DATE'))) {
      throw const MalMetadataException(
        'MyAnimeList does not support newest-first sorting.',
      );
    }
    final type = _resolveTopMangaType(sort, formatFilter);
    final limit = ((page - 1) * 50).clamp(0, 500);
    final uri = Uri.parse(AppConstants.malTopMangaUrl).replace(
      queryParameters: {'type': ?type, if (limit > 0) 'limit': '$limit'},
    );

    final response = await _engine.executeHttp(
      dedupeKey: 'mal:top:${uri.toString()}',
      () => _client
          .get(
            uri,
            headers: const {
              'User-Agent': _mobileUa,
              'Accept': 'text/html,application/xhtml+xml',
              'Accept-Language': 'en-US,en;q=0.9',
            },
          )
          .timeout(const Duration(seconds: 15)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MalMetadataException(
        'MyAnimeList returned HTTP ${response.statusCode}.',
      );
    }

    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    var items = parseTopMangaHtml(html);
    if (formatFilter != null) {
      items = items
          .where((m) => m.format == formatFilter)
          .toList(growable: false);
    }
    if (perPage > 0 && items.length > perPage) {
      return items.take(perPage).toList(growable: false);
    }
    return items;
  }

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return fetchTrending(
        formatFilter: formatFilter,
        page: page,
        perPage: perPage,
      );
    }
    if (formatFilter == MediaFormat.comic) {
      throw const MalMetadataException(
        'MyAnimeList does not support comic filtering.',
      );
    }

    final uri = Uri.parse(
      AppConstants.malSearchPrefixUrl,
    ).replace(queryParameters: {'type': 'manga', 'keyword': trimmed, 'v': '1'});

    final response = await _engine.executeHttp(
      dedupeKey: 'mal:search:${uri.toString()}',
      () => _client
          .get(
            uri,
            headers: const {
              'User-Agent': _mobileUa,
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MalMetadataException(
        'MyAnimeList search returned HTTP ${response.statusCode}.',
      );
    }

    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    var items = parsePrefixSearchJson(body);
    if (formatFilter != null) {
      items = items
          .where((m) => m.format == formatFilter)
          .toList(growable: false);
    }
    return items.take(perPage).toList(growable: false);
  }

  String? _resolveTopMangaType(List<String> sort, MediaFormat? formatFilter) {
    switch (formatFilter) {
      case MediaFormat.manga:
        return 'manga';
      case MediaFormat.manhwa:
        return 'manhwa';
      case MediaFormat.webtoon:
        return 'manhua';
      case MediaFormat.novel:
        return 'novels';
      case MediaFormat.comic:
      case null:
        break;
    }
    final primary = sort.isEmpty ? '' : sort.first.toUpperCase();
    if (primary.contains('POPULAR') || primary.contains('TREND')) {
      return 'bypopularity';
    }
    if (primary.contains('SCORE')) return null;
    return null;
  }

  /// Parses MyAnimeList `/search/prefix.json?type=manga&keyword=...` JSON.
  static List<MediaItem> parsePrefixSearchJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return const [];
    final categories = decoded['categories'];
    if (categories is! List) return const [];

    final out = <MediaItem>[];
    for (final cat in categories) {
      if (cat is! Map || cat['type'] != 'manga') continue;
      final items = cat['items'];
      if (items is! List) continue;
      for (final raw in items) {
        if (raw is! Map) continue;
        final id =
            (raw['id'] as num?)?.toInt() ??
            int.tryParse(raw['id']?.toString() ?? '');
        if (id == null || id <= 0) continue;
        final title = TextUtils.cleanHtmlText(raw['name']?.toString() ?? '');
        if (title.isEmpty) continue;
        final payload = raw['payload'] is Map
            ? Map<String, dynamic>.from(raw['payload'] as Map)
            : const <String, dynamic>{};
        final url =
            _normalizeHttpsUrl(raw['url']?.toString()) ??
            'https://myanimelist.net/manga/$id';
        final cover = _normalizeCoverUrl(raw['image_url']?.toString());
        final score = double.tryParse(payload['score']?.toString() ?? '');
        out.add(
          MediaItem(
            id: 'mal:$id',
            source: 'mal',
            idMal: id,
            title: title,
            format: _mapFormat(payload['media_type']?.toString()),
            publishingStatus: _mapStatus(payload['status']?.toString()),
            coverUrl: cover,
            averageScore: (score != null && score > 0) ? score : null,
            siteUrl: url,
          ),
        );
      }
    }
    return out;
  }

  /// Parses MyAnimeList `topmanga.php` (both mobile `tile-unit` cards and
  /// desktop `ranking-list` table rows).
  static List<MediaItem> parseTopMangaHtml(String html) {
    final mobile = _parseMobileTiles(html);
    if (mobile.isNotEmpty) return mobile;
    return _parseDesktopRows(html);
  }

  static List<MediaItem> _parseMobileTiles(String html) {
    final out = <MediaItem>[];
    final seen = <int>{};
    final parts = html.split('<div class="tile-unit');
    for (var i = 1; i < parts.length; i++) {
      final chunk = parts[i];
      final idMatch = RegExp(
        r'href="(https://myanimelist\.net/manga/(\d+)/[^"]*)"',
      ).firstMatch(chunk);
      if (idMatch == null) continue;
      final id = int.tryParse(idMatch.group(2) ?? '');
      if (id == null || id <= 0 || !seen.add(id)) continue;

      final titleMatch = RegExp(
        r'<h2 class="title"[^>]*>([\s\S]*?)</h2>',
        caseSensitive: false,
      ).firstMatch(chunk);
      final title = TextUtils.cleanHtmlText(titleMatch?.group(1) ?? '');
      if (title.isEmpty) continue;

      final bgMatch = RegExp(r'data-bg="([^"]+)"').firstMatch(chunk);
      final cover = _normalizeCoverUrl(bgMatch?.group(1));

      final typeMatch = RegExp(
        r'<span class="type[^"]*"[^>]*>([\s\S]*?)</span>',
        caseSensitive: false,
      ).firstMatch(chunk);
      final typeText = TextUtils.cleanHtmlText(typeMatch?.group(1) ?? '');

      final scoreMatch = RegExp(
        r'<span class="score[^"]*"[^>]*>([\s\S]*?)</span>',
        caseSensitive: false,
      ).firstMatch(chunk);
      final scoreText = TextUtils.cleanHtmlText(scoreMatch?.group(1) ?? '');
      final score = double.tryParse(
        RegExp(r'(\d+(?:\.\d+)?)').firstMatch(scoreText)?.group(1) ?? '',
      );

      final statusMatch =
          RegExp(r'series_status&quot;:&quot;(\d+)&quot;').firstMatch(chunk) ??
          RegExp(r'"series_status"\s*:\s*"?(\d+)"?').firstMatch(chunk);

      out.add(
        MediaItem(
          id: 'mal:$id',
          source: 'mal',
          idMal: id,
          title: title,
          format: _mapFormat(typeText),
          publishingStatus: _mapNumericStatus(statusMatch?.group(1)),
          coverUrl: cover,
          averageScore: (score != null && score > 0) ? score : null,
          siteUrl: idMatch.group(1),
        ),
      );
    }
    return out;
  }

  static List<MediaItem> _parseDesktopRows(String html) {
    final out = <MediaItem>[];
    final seen = <int>{};
    final parts = html.split('class="ranking-list"');
    for (var i = 1; i < parts.length; i++) {
      final chunk = parts[i];
      final linkMatch = RegExp(
        r'href="(https://myanimelist\.net/manga/(\d+)/[^"]*)"',
      ).firstMatch(chunk);
      if (linkMatch == null) continue;
      final id = int.tryParse(linkMatch.group(2) ?? '');
      if (id == null || id <= 0 || !seen.add(id)) continue;

      final titleMatch = RegExp(
        r'class="manga_h3"[^>]*>\s*<a[^>]*>([\s\S]*?)</a>',
        caseSensitive: false,
      ).firstMatch(chunk);
      final title = TextUtils.cleanHtmlText(titleMatch?.group(1) ?? '');
      if (title.isEmpty) continue;

      final imgMatch =
          RegExp(r'data-src="([^"]+)"').firstMatch(chunk) ??
          RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(chunk);
      final cover = _normalizeCoverUrl(imgMatch?.group(1));

      final scoreMatch = RegExp(
        r'score-label[^>]*>(\d+(?:\.\d+)?)',
        caseSensitive: false,
      ).firstMatch(chunk);
      final score = double.tryParse(scoreMatch?.group(1) ?? '');

      final infoMatch = RegExp(
        r'class="information[^"]*"[^>]*>([\s\S]*?)</div>',
        caseSensitive: false,
      ).firstMatch(chunk);
      final infoText = TextUtils.cleanHtmlText(infoMatch?.group(1) ?? '');

      out.add(
        MediaItem(
          id: 'mal:$id',
          source: 'mal',
          idMal: id,
          title: title,
          format: _mapFormat(infoText),
          publishingStatus: PublishingStatus.unknown,
          coverUrl: cover,
          averageScore: (score != null && score > 0) ? score : null,
          siteUrl: linkMatch.group(1),
        ),
      );
    }
    return out;
  }

  static MediaFormat _mapFormat(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('manhwa')) return MediaFormat.manhwa;
    if (lower.contains('manhua') || lower.contains('webtoon')) {
      return MediaFormat.webtoon;
    }
    if (lower.contains('novel')) return MediaFormat.novel;
    return MediaFormat.manga;
  }

  static PublishingStatus _mapStatus(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('publishing') || lower.contains('releasing')) {
      return PublishingStatus.releasing;
    }
    if (lower.contains('finished') || lower.contains('completed')) {
      return PublishingStatus.finished;
    }
    if (lower.contains('not yet')) return PublishingStatus.upcoming;
    if (lower.contains('hiatus')) return PublishingStatus.hiatus;
    if (lower.contains('discontinued') || lower.contains('cancel')) {
      return PublishingStatus.finished;
    }
    return PublishingStatus.unknown;
  }

  static PublishingStatus _mapNumericStatus(String? code) {
    return switch (code) {
      '1' => PublishingStatus.releasing,
      '2' => PublishingStatus.finished,
      '3' => PublishingStatus.upcoming,
      '4' => PublishingStatus.hiatus,
      '6' => PublishingStatus.finished,
      _ => PublishingStatus.unknown,
    };
  }

  static String? _normalizeHttpsUrl(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('https://')) return trimmed;
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return null;
  }

  static String? _normalizeCoverUrl(String? raw) {
    final trimmed = _normalizeHttpsUrl(raw);
    if (trimmed == null) return null;
    // Strip MAL resize prefix (`/r/116x180/`) when it points to the public CDN
    // image path without a required signature query parameter.
    final strippedQuery = trimmed.split('?').first;
    if (strippedQuery.contains('cdn.myanimelist.net/r/')) {
      return strippedQuery.replaceFirst(RegExp(r'/r/\d+x\d+/'), '/');
    }
    return trimmed;
  }
}

class MalMetadataException implements Exception {
  const MalMetadataException(this.message);
  final String message;

  @override
  String toString() => message;
}
