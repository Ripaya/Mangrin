/// Normalized editorial news or release update item (from MAL RSS or custom backend).
class NewsItem {
  const NewsItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.url,
    required this.category,
    required this.sourceName,
    this.imageUrl,
    this.publishedAt,
  });

  final String id;
  final String title;
  final String summary;
  final String url;
  final String category;
  final String sourceName;
  final String? imageUrl;
  final DateTime? publishedAt;
}
