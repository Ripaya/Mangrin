import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';
import '../services/request_engine.dart';
import 'metadata_source.dart';

/// AniList GraphQL metadata source for Manga, Manhwa, Webtoons, and Light Novels.
class AniListSource implements MetadataSource {
  AniListSource({http.Client? client, RequestEngine? engine})
    : _client = client ?? http.Client(),
      _engine = engine ?? RequestEngine.shared;

  final http.Client _client;
  final RequestEngine _engine;

  @override
  String get sourceId => 'anilist';

  @override
  bool get isConfigured => true;

  /// Shared cooldown window so a 429 on one request stops all other AniList
  /// requests until the rate-limit window resets.
  static DateTime? _rateLimitedUntil;

  static bool get isRateLimited {
    final until = _rateLimitedUntil;
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _rateLimitedUntil = null;
      return false;
    }
    return true;
  }

  static void _recordRateLimit(http.Response response) {
    int? waitSeconds = int.tryParse(response.headers['retry-after'] ?? '');
    if (waitSeconds == null) {
      final resetEpoch = int.tryParse(
        response.headers['x-ratelimit-reset'] ?? '',
      );
      if (resetEpoch != null) {
        final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        waitSeconds = resetEpoch - nowSeconds;
      }
    }
    final clamped = (waitSeconds ?? 25).clamp(5, 90);
    _rateLimitedUntil = DateTime.now().add(Duration(seconds: clamped));
  }

  void _throwIfRateLimited() {
    if (isRateLimited) {
      final secs = _rateLimitedUntil!
          .difference(DateTime.now())
          .inSeconds
          .clamp(1, 90);
      throw AniListRateLimitException(
        'AniList rate limit reached. Retrying in ${secs}s.',
      );
    }
  }

  static const String _mediaFields = '''
    id
    idMal
    synonyms
    title {
      romaji
      english
      native
    }
    format
    countryOfOrigin
    status
    chapters
    averageScore
    genres
    description(asHtml: false)
    siteUrl
    bannerImage
    coverImage {
      extraLarge
      large
      medium
      color
    }
    tags {
      name
    }
    staff(sort: RELEVANCE, perPage: 8) {
      edges {
        role
        node {
          name {
            full
          }
        }
      }
    }
    externalLinks {
      site
      url
    }
  ''';

  static const String _query =
      '''
    query DiscoverManga(
      \$page: Int,
      \$perPage: Int,
      \$search: String,
      \$country: CountryCode,
      \$formatIn: [MediaFormat],
      \$genreIn: [String],
      \$tagIn: [String],
      \$sort: [MediaSort]
    ) {
      Page(page: \$page, perPage: \$perPage) {
        media(
          type: MANGA,
          search: \$search,
          countryOfOrigin: \$country,
          format_in: \$formatIn,
          genre_in: \$genreIn,
          tag_in: \$tagIn,
          sort: \$sort,
          isAdult: false
        ) {
          $_mediaFields
        }
      }
    }
  ''';

  static const String _liteMediaFields = '''
    id
    idMal
    synonyms
    title {
      romaji
      english
      native
    }
    format
    countryOfOrigin
    status
    chapters
    averageScore
    genres
    tags {
      name
    }
    description(asHtml: false)
    siteUrl
    bannerImage
    coverImage {
      extraLarge
      large
      medium
      color
    }
  ''';

  static const String _liteQuery =
      '''
    query DiscoverMangaLite(
      \$page: Int,
      \$perPage: Int,
      \$search: String,
      \$country: CountryCode,
      \$formatIn: [MediaFormat],
      \$genreIn: [String],
      \$tagIn: [String],
      \$sort: [MediaSort]
    ) {
      Page(page: \$page, perPage: \$perPage) {
        media(
          type: MANGA,
          search: \$search,
          countryOfOrigin: \$country,
          format_in: \$formatIn,
          genre_in: \$genreIn,
          tag_in: \$tagIn,
          sort: \$sort,
          isAdult: false
        ) {
          $_liteMediaFields
        }
      }
    }
  ''';

  /// Fetches official non-adult Genres and Tags from AniList.
  Future<({List<String> genres, List<String> tags})>
  fetchGenresAndTags() async {
    _throwIfRateLimited();
    const gq = '''
      query {
        GenreCollection
        MediaTagCollection {
          name
          isAdult
        }
      }
    ''';
    final encodedBody = jsonEncode({'query': gq});
    final response = await _engine.executeHttp(
      dedupeKey: 'anilist:genres_tags',
      retryOnRateLimit: false,
      () => _client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
            body: encodedBody,
          )
          .timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode == 429) {
      _recordRateLimit(response);
      throw const AniListRateLimitException('AniList rate limit reached.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AniListException('AniList HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map) {
      throw const AniListException('Unexpected AniList response format.');
    }
    final errors = decoded['errors'];
    if (errors is List && errors.isNotEmpty) {
      final first = errors.first;
      final message = first is Map ? first['message'] : first;
      throw AniListException(message?.toString() ?? 'AniList GraphQL error.');
    }
    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : const <String, dynamic>{};
    final genres = (data['GenreCollection'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty && e.toLowerCase() != 'hentai')
        .toList();
    final tags = (data['MediaTagCollection'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((t) => t['isAdult'] != true)
        .map((t) => (t['name'] as String? ?? '').trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (genres.isEmpty && tags.isEmpty) {
      throw const AniListException('AniList returned no genres or tags.');
    }
    return (genres: genres, tags: tags);
  }

  /// Confirms the latest known chapter count for a single AniList manga ID.
  /// Returns `null` when AniList has no chapter count or the lookup fails.
  /// Fetches `Media.chapters` for [anilistId] and reports whether AniList was
  /// reachable so callers can distinguish an authoritative `null` (ongoing /
  /// unknown chapter total) from a transient network or rate-limit error.
  Future<({bool reachable, int? count})> fetchChapterCountStatus(
    int anilistId,
  ) async {
    const q = '''
      query ConfirmChapterCount(\$id: Int) {
        Media(id: \$id, type: MANGA) {
          chapters
        }
      }
    ''';
    try {
      _throwIfRateLimited();
      final encodedBody = jsonEncode({
        'query': q,
        'variables': {'id': anilistId},
      });
      final response = await _engine.executeHttp(
        dedupeKey: 'anilist:chapters:$anilistId',
        retryOnRateLimit: false,
        () => _client
            .post(
              Uri.parse(AppConstants.anilistGraphqlUrl),
              headers: const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'User-Agent': AppConstants.userAgent,
              },
              body: encodedBody,
            )
            .timeout(const Duration(seconds: 10)),
      );
      if (response.statusCode == 429) {
        _recordRateLimit(response);
        return (reachable: false, count: null);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return (reachable: false, count: null);
      }
      final decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (decoded is! Map) return (reachable: false, count: null);
      final errors = decoded['errors'];
      if (errors is List && errors.isNotEmpty) {
        return (reachable: false, count: null);
      }
      final raw = decoded['data']?['Media']?['chapters'];
      if (raw is int && raw > 0) return (reachable: true, count: raw);
      if (raw is num && raw > 0) return (reachable: true, count: raw.toInt());
      return (reachable: true, count: null);
    } catch (_) {
      return (reachable: false, count: null);
    }
  }

  Future<int?> fetchChapterCount(int anilistId) async =>
      (await fetchChapterCountStatus(anilistId)).count;

  /// Fetches full metadata for a single AniList manga ID.
  Future<MediaItem?> fetchById(int anilistId) async {
    const q =
        '''
      query RefreshManga(\$id: Int) {
        Media(id: \$id, type: MANGA) {
          $_mediaFields
        }
      }
    ''';
    const liteQ =
        '''
      query RefreshMangaLite(\$id: Int) {
        Media(id: \$id, type: MANGA) {
          $_liteMediaFields
        }
      }
    ''';

    Future<MediaItem?> run(String query) async {
      _throwIfRateLimited();
      final encodedBody = jsonEncode({
        'query': query,
        'variables': {'id': anilistId},
      });
      final response = await _engine.executeHttp(
        dedupeKey: 'anilist:media:$anilistId:${query == liteQ ? 'lite' : 'full'}',
        retryOnRateLimit: false,
        () => _client
            .post(
              Uri.parse(AppConstants.anilistGraphqlUrl),
              headers: const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'User-Agent': AppConstants.userAgent,
              },
              body: encodedBody,
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode == 429) {
        _recordRateLimit(response);
        throw const AniListRateLimitException(
          'AniList rate limit reached. Showing cached details.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AniListException(
          'AniList returned HTTP ${response.statusCode}. Please try again.',
        );
      }
      final decodedRaw = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (decodedRaw is! Map) {
        throw const AniListException('Unexpected AniList response format.');
      }
      final decoded = Map<String, dynamic>.from(decodedRaw);
      final errors = decoded['errors'] as List<dynamic>?;
      if (errors != null && errors.isNotEmpty) {
        final first = errors.first;
        final message = first is Map ? first['message'] : first;
        throw AniListException(message?.toString() ?? 'AniList GraphQL error.');
      }
      final rawMedia = decoded['data']?['Media'];
      if (rawMedia is! Map) return null;
      final item = MediaItem.fromAniListJson(
        Map<String, dynamic>.from(rawMedia),
      );
      final cleanedSynopsis = item.synopsis == null
          ? null
          : TextUtils.cleanHtmlText(item.synopsis!);
      return item.copyWith(synopsis: cleanedSynopsis);
    }

    try {
      return await run(q);
    } on AniListRateLimitException {
      rethrow;
    } on AniListException {
      return run(liteQ);
    }
  }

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
  }) {
    // Use the lightweight query for bulk discovery feeds so we stay well
    // under AniList's query-complexity rate limits.
    return _executeQuery(
      lite: true,
      variables: _buildVariables(
        page: page,
        perPage: perPage,
        formatFilter: formatFilter,
        sort: sort,
      ),
    );
  }

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
    List<String>? sort,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      if (sort != null && sort.isNotEmpty) {
        return fetchSorted(
          sort: sort,
          formatFilter: formatFilter,
          page: page,
          perPage: perPage,
        );
      }
      return fetchTrending(
        formatFilter: formatFilter,
        page: page,
        perPage: perPage,
      );
    }

    return _executeQuery(
      variables: _buildVariables(
        page: page,
        perPage: perPage,
        search: trimmed,
        formatFilter: formatFilter,
        sort: sort ?? const ['SEARCH_MATCH', 'POPULARITY_DESC'],
      ),
    );
  }

  Future<List<MediaItem>> searchFiltered(
    String query, {
    MediaFormat? formatFilter,
    List<String> genres = const [],
    List<String> tags = const [],
    List<String>? sort,
    int page = 1,
    int perPage = 24,
  }) {
    final trimmed = query.trim();
    return _executeQuery(
      variables: _buildVariables(
        page: page,
        perPage: perPage,
        search: trimmed.isEmpty ? null : trimmed,
        formatFilter: formatFilter,
        genres: genres,
        tags: tags,
        sort:
            sort ??
            (trimmed.isEmpty
                ? const ['TRENDING_DESC', 'POPULARITY_DESC']
                : const ['SEARCH_MATCH', 'POPULARITY_DESC']),
      ),
    );
  }

  Map<String, dynamic> _buildVariables({
    required int page,
    required int perPage,
    required List<String> sort,
    String? search,
    MediaFormat? formatFilter,
    List<String> genres = const [],
    List<String> tags = const [],
  }) {
    final vars = <String, dynamic>{
      'page': page,
      'perPage': perPage,
      'sort': sort,
    };

    if (search != null && search.isNotEmpty) {
      vars['search'] = search;
    }
    if (genres.isNotEmpty) {
      vars['genreIn'] = genres;
    }
    if (tags.isNotEmpty) {
      vars['tagIn'] = tags;
    }

    switch (formatFilter) {
      case MediaFormat.manga:
        vars['country'] = 'JP';
        vars['formatIn'] = ['MANGA', 'ONE_SHOT'];
        break;
      case MediaFormat.manhwa:
        vars['country'] = 'KR';
        vars['formatIn'] = ['MANGA', 'ONE_SHOT'];
        break;
      case MediaFormat.webtoon:
        vars['country'] = 'CN';
        vars['formatIn'] = ['MANGA', 'ONE_SHOT'];
        break;
      case MediaFormat.novel:
        vars['formatIn'] = ['NOVEL'];
        break;
      case MediaFormat.comic:
      case null:
        vars['formatIn'] = ['MANGA', 'ONE_SHOT', 'NOVEL'];
        break;
    }

    return vars;
  }

  Future<List<MediaItem>> _executeQuery({
    required Map<String, dynamic> variables,
    bool lite = false,
  }) async {
    _throwIfRateLimited();
    if (lite) {
      return _runGraphQl(query: _liteQuery, variables: variables);
    }
    try {
      return await _runGraphQl(query: _query, variables: variables);
    } on AniListRateLimitException {
      // Never retry on HTTP 429 — let the cooldown and fallback handle it.
      rethrow;
    } on AniListException {
      // Retry once with the lightweight query (omits heavy staff/tags/links)
      // when AniList rejects a complex query for non-rate-limit reasons.
      return _runGraphQl(query: _liteQuery, variables: variables);
    }
  }

  Future<List<MediaItem>> _runGraphQl({
    required String query,
    required Map<String, dynamic> variables,
  }) async {
    _throwIfRateLimited();
    final encodedBody = jsonEncode({'query': query, 'variables': variables});
    final response = await _engine.executeHttp(
      dedupeKey: 'anilist:$encodedBody',
      retryOnRateLimit: false,
      () => _client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
            body: encodedBody,
          )
          .timeout(const Duration(seconds: 20)),
    );

    if (response.statusCode == 429) {
      _recordRateLimit(response);
      throw const AniListRateLimitException(
        'AniList rate limit reached. Showing cached results.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AniListException(
        'AniList returned HTTP ${response.statusCode}. Please try again.',
      );
    }

    final decodedRaw = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (decodedRaw is! Map) {
      throw const AniListException('Unexpected AniList response format.');
    }
    final decoded = Map<String, dynamic>.from(decodedRaw);
    final errors = decoded['errors'] as List<dynamic>?;
    if (errors != null && errors.isNotEmpty) {
      final first = errors.first;
      final message = first is Map ? first['message'] : first;
      throw AniListException(message?.toString() ?? 'AniList GraphQL error.');
    }

    final pageData = decoded['data']?['Page'] as Map<String, dynamic>?;
    final rawMedia = pageData?['media'] as List<dynamic>? ?? const [];

    return rawMedia.whereType<Map>().map((raw) {
      final item = MediaItem.fromAniListJson(Map<String, dynamic>.from(raw));
      final cleanedSynopsis = item.synopsis == null
          ? null
          : TextUtils.cleanHtmlText(item.synopsis!);
      return item.copyWith(synopsis: cleanedSynopsis);
    }).toList();
  }
}

class AniListException implements Exception {
  const AniListException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AniListRateLimitException extends AniListException {
  const AniListRateLimitException(super.message);
}
