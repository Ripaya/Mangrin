import '../models/news_item.dart';
import '../sources/mal_rss_source.dart';

/// Repository for fetching and caching editorial news & release updates.
class NewsRepository {
  NewsRepository({NewsSource? source}) : _source = source ?? MalRssSource();

  final NewsSource _source;
  List<NewsItem>? _cachedItems;

  Future<List<NewsItem>> fetchNews({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedItems != null) {
      return _cachedItems!;
    }
    final items = await _source.fetchFeed(includeFeatured: true);
    _cachedItems = items;
    return items;
  }
}
