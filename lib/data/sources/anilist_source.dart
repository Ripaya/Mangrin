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
  AniListSource({
    http.Client? client,
    RequestEngine? engine,
  })  : _client = client ?? http.Client(),
        _engine = engine ?? RequestEngine.shared;

  final http.Client _client;
  final RequestEngine _engine;

  @override
  String get sourceId => 'anilist';

  @override
  bool get isConfigured => true;

  static const String _mediaFields = '''
    id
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

  static const String _query = '''
    query DiscoverManga(
      \$page: Int,
      \$perPage: Int,
      \$search: String,
      \$country: CountryCode,
      \$formatIn: [MediaFormat],
      \$sort: [MediaSort]
    ) {
      Page(page: \$page, perPage: \$perPage) {
        media(
          type: MANGA,
          search: \$search,
          countryOfOrigin: \$country,
          format_in: \$formatIn,
          sort: \$sort,
          isAdult: false
        ) {
          $_mediaFields
        }
      }
    }
  ''';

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
    return _executeQuery(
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
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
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
        sort: const ['SEARCH_MATCH', 'POPULARITY_DESC'],
      ),
    );
  }

  Map<String, dynamic> _buildVariables({
    required int page,
    required int perPage,
    required List<String> sort,
    String? search,
    MediaFormat? formatFilter,
  }) {
    final vars = <String, dynamic>{
      'page': page,
      'perPage': perPage,
      'sort': sort,
    };

    if (search != null && search.isNotEmpty) {
      vars['search'] = search;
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
  }) async {
    final encodedBody = jsonEncode({'query': _query, 'variables': variables});
    final response = await _engine.executeHttp(
      dedupeKey: 'anilist:$encodedBody',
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

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AniListException(
        'AniList returned HTTP ${response.statusCode}. Please try again.',
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final errors = decoded['errors'] as List<dynamic>?;
    if (errors != null && errors.isNotEmpty) {
      final message = (errors.first as Map<String, dynamic>)['message'];
      throw AniListException(message?.toString() ?? 'AniList GraphQL error.');
    }

    final pageData = decoded['data']?['Page'] as Map<String, dynamic>?;
    final rawMedia = pageData?['media'] as List<dynamic>? ?? const [];

    return rawMedia.map((raw) {
      final item = MediaItem.fromAniListJson(raw as Map<String, dynamic>);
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
