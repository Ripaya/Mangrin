import 'dart:async';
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

/// Parses MyAnimeList RSS / Atom feeds (`news.xml` and `featured.xml`) with
/// retry, partial-feed fallback, and rich image extraction.
class MalRssSource implements NewsSource {
  MalRssSource({
    http.Client? client,
    RequestEngine? engine,
  })  : _client = client ?? http.Client(),
        _engine = engine ?? RequestEngine.shared;

  final http.Client _client;
  final RequestEngine _engine;

  static final RegExp _imgSrcRe = RegExp(
    r'''<img[^>]+src\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );

  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async {
    Object? newsError;
    Object? featuredError;

    final newsFuture = _fetchSingleRss(
      url: AppConstants.malNewsRssUrl,
      defaultCategory: 'News',
      sourceName: 'MAL News',
    ).catchError((Object e) {
      newsError = e;
      return <NewsItem>[];
    });

    if (!includeFeatured) {
      final items = await newsFuture;
      if (items.isEmpty && newsError != null) throw newsError!;
      return items;
    }

    final featuredFuture = _fetchSingleRss(
      url: AppConstants.malFeaturedRssUrl,
      defaultCategory: 'Featured',
      sourceName: 'MAL Featured',
    ).catchError((Object e) {
      featuredError = e;
      return <NewsItem>[];
    });

    final results = await Future.wait([newsFuture, featuredFuture]);
    final seen = <String>{};
    final combined = <NewsItem>[];
    for (final item in [...results[0], ...results[1]]) {
      final key = item.url.isNotEmpty ? item.url : item.id;
      if (seen.add(key)) combined.add(item);
    }

    // Only throw if EVERY feed failed and produced nothing.
    if (combined.isEmpty && (newsError != null || featuredError != null)) {
      throw newsError ?? featuredError!;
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
    Object? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _engine.executeHttp(
          dedupeKey: attempt == 0 ? 'rss:$url' : 'rss:$url:retry$attempt',
          () => _client
              .get(
                Uri.parse(url),
                headers: const {
                  'User-Agent': AppConstants.userAgent,
                  'Accept':
                      'application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.8',
                },
              )
              .timeout(const Duration(seconds: 15)),
        );

        if (response.statusCode >= 500 && attempt == 0) {
          lastErr = MalRssException(
            'Server error (${response.statusCode}) from $sourceName.',
          );
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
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
      } catch (e) {
        lastErr = e;
        if (e is MalRssException && !e.message.contains('Server error')) {
          rethrow;
        }
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
      }
    }
    throw lastErr ?? MalRssException('Failed to fetch RSS from $sourceName.');
  }

  /// Pure RSS 2.0 + Atom parser exposed for unit testing.
  static List<NewsItem> parseRssXml(
    String xmlString, {
    String defaultCategory = 'News',
    String sourceName = 'MAL News',
  }) {
    final document = XmlDocument.parse(xmlString);
    final items = document.findAllElements('item');
    final parsed = <NewsItem>[];

    if (items.isNotEmpty) {
      for (final item in items) {
        final title = TextUtils.cleanHtmlText(_textOf(item, 'title'));
        final link = _textOf(item, 'link').trim();
        final guid = _textOf(item, 'guid').trim();
        final rawDesc = _textOf(item, 'description');
        final rawEncoded = _textByLocalName(item, 'encoded');
        final summary = TextUtils.cleanHtmlText(
          rawDesc.isNotEmpty ? rawDesc : rawEncoded,
        );
        final pubDate = TextUtils.parseRssDate(_textOf(item, 'pubDate'));

        final imageUrl = _extractImageUrl(item, '$rawDesc $rawEncoded');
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
    } else {
      // Fallback Atom `<entry>` support.
      for (final entry in document.findAllElements('entry')) {
        final title = TextUtils.cleanHtmlText(_textOf(entry, 'title'));
        String link = '';
        for (final node in entry.childElements) {
          if (node.name.local == 'link') {
            final href = node.getAttribute('href')?.trim() ?? '';
            if (href.isNotEmpty) {
              link = href;
              break;
            }
            if (node.innerText.trim().isNotEmpty) {
              link = node.innerText.trim();
              break;
            }
          }
        }
        final id = _textOf(entry, 'id').trim();
        final rawSummary = _textOf(entry, 'summary');
        final rawContent = _textOf(entry, 'content');
        final summary = TextUtils.cleanHtmlText(
          rawSummary.isNotEmpty ? rawSummary : rawContent,
        );
        final updatedStr = _textOf(entry, 'published').isNotEmpty
            ? _textOf(entry, 'published')
            : _textOf(entry, 'updated');
        final pubDate =
            DateTime.tryParse(updatedStr.trim()) ?? TextUtils.parseRssDate(updatedStr);
        final imageUrl = _extractImageUrl(entry, '$rawSummary $rawContent');
        if (title.isEmpty || link.isEmpty) continue;

        parsed.add(
          NewsItem(
            id: id.isNotEmpty ? id : link,
            title: title,
            summary: summary,
            url: link,
            imageUrl: imageUrl,
            publishedAt: pubDate,
            category: _classifyItem(
              title: title,
              summary: summary,
              fallback: defaultCategory,
            ),
            sourceName: sourceName,
          ),
        );
      }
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

  static String? _extractImageUrl(XmlElement item, String htmlFallback) {
    for (final node in item.childElements) {
      final local = node.name.local;
      if (local == 'thumbnail' || local == 'enclosure' || local == 'content') {
        final type = (node.getAttribute('type') ?? '').toLowerCase();
        if (local == 'content' && type.isNotEmpty && !type.startsWith('image/')) {
          continue;
        }
        final urlAttr = node.getAttribute('url');
        final candidate = (urlAttr ?? node.innerText).trim();
        if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
          return candidate;
        }
      }
    }
    final match = _imgSrcRe.firstMatch(htmlFallback);
    final src = match?.group(1)?.trim();
    if (src != null &&
        (src.startsWith('http://') || src.startsWith('https://'))) {
      return src;
    }
    return null;
  }

  static String _textOf(XmlElement parent, String tag) {
    final match = parent.getElement(tag);
    return match?.innerText ?? '';
  }

  static String _textByLocalName(XmlElement parent, String localName) {
    for (final node in parent.childElements) {
      if (node.name.local == localName) return node.innerText;
    }
    return '';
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
