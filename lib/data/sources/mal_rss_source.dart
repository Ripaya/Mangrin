import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../models/news_item.dart';
import '../services/request_engine.dart';

/// Contract for news & update providers (MAL RSS today, custom service later).
abstract interface class NewsSource {
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true});
}

/// Parses MyAnimeList RSS feeds (`news.xml` and `featured.xml`).
class MalRssSource implements NewsSource {
  MalRssSource({
    http.Client? client,
    RequestEngine? engine,
  })  : _client = client ?? http.Client(),
        _engine = engine ?? RequestEngine.shared;

  final http.Client _client;
  final RequestEngine _engine;

  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async {
    final newsFuture = _fetchSingleRss(
      url: AppConstants.malNewsRssUrl,
      defaultCategory: 'News',
      sourceName: 'MAL News',
    );

    if (!includeFeatured) {
      return newsFuture;
    }

    final featuredFuture = _fetchSingleRss(
      url: AppConstants.malFeaturedRssUrl,
      defaultCategory: 'Featured',
      sourceName: 'MAL Featured',
    ).catchError((_) => <NewsItem>[]);

    final results = await Future.wait([newsFuture, featuredFuture]);
    final seen = <String>{};
    final combined = <NewsItem>[];
    for (final item in [...results[0], ...results[1]]) {
      final key = item.url.isNotEmpty ? item.url : item.id;
      if (seen.add(key)) combined.add(item);
    }
    combined.sort((a, b) {
      final da = a.publishedAt;
      final db = b.publishedAt;
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return combined;
  }

  Future<List<NewsItem>> _fetchSingleRss({
    required String url,
    required String defaultCategory,
    required String sourceName,
  }) async {
    final response = await _engine.executeHttp(
      dedupeKey: 'rss:$url',
      () => _client
          .get(
            Uri.parse(url),
            headers: const {'User-Agent': AppConstants.userAgent},
          )
          .timeout(const Duration(seconds: 15)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MalRssException(
        'Failed to fetch RSS (${response.statusCode}) from $sourceName.',
      );
    }

    return parseRssXml(
      utf8.decode(response.bodyBytes, allowMalformed: true),
      defaultCategory: defaultCategory,
      sourceName: sourceName,
    );
  }

  /// Pure parser exposed for unit testing.
  static List<NewsItem> parseRssXml(
    String xmlString, {
    String defaultCategory = 'News',
    String sourceName = 'MAL News',
  }) {
    final document = XmlDocument.parse(xmlString);
    final items = document.findAllElements('item');
    final parsed = <NewsItem>[];

    for (final item in items) {
      final title = TextUtils.cleanHtmlText(_textOf(item, 'title'));
      final link = _textOf(item, 'link').trim();
      final guid = _textOf(item, 'guid').trim();
      final rawDesc = _textOf(item, 'description');
      final summary = TextUtils.cleanHtmlText(rawDesc);
      final pubDate = TextUtils.parseRssDate(_textOf(item, 'pubDate'));

      String? imageUrl;
      for (final node in item.childElements) {
        if (node.name.local == 'thumbnail' || node.name.local == 'enclosure') {
          final urlAttr = node.getAttribute('url');
          final candidate = (urlAttr ?? node.innerText).trim();
          if (candidate.isNotEmpty) {
            imageUrl = candidate;
            break;
          }
        }
      }

      if (title.isEmpty || link.isEmpty) continue;

      final category = _classifyItem(
        title: title,
        summary: summary,
        fallback: defaultCategory,
      );

      parsed.add(
        NewsItem(
          id: guid.isNotEmpty ? guid : link,
          title: title,
          summary: summary,
          url: link,
          imageUrl: imageUrl,
          publishedAt: pubDate,
          category: category,
          sourceName: sourceName,
        ),
      );
    }

    parsed.sort((a, b) {
      final da = a.publishedAt;
      final db = b.publishedAt;
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return parsed;
  }

  static String _textOf(XmlElement parent, String tag) {
    final match = parent.getElement(tag);
    return match?.innerText ?? '';
  }

  static String _classifyItem({
    required String title,
    required String summary,
    required String fallback,
  }) {
    if (fallback == 'Featured') return 'Featured';
    final haystack = '$title $summary'.toLowerCase();
    const mangaSignals = [
      'manga',
      'manhwa',
      'webtoon',
      'comic',
      'light novel',
      'novel',
      'one-shot',
      'one shot',
      'serialization',
      'shonen',
      'shounen',
      'shoujo',
      'seinen',
      'josei',
      'volume',
      'chapter',
      'mangaka',
    ];
    for (final signal in mangaSignals) {
      if (haystack.contains(signal)) {
        return 'Manga & Print';
      }
    }
    return fallback;
  }
}

class MalRssException implements Exception {
  const MalRssException(this.message);
  final String message;

  @override
  String toString() => message;
}
