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

  factory NewsItem.fromJson(Map<String, dynamic> json) {
    return NewsItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      url: json['url'] as String? ?? '',
      category: json['category'] as String? ?? 'News',
      sourceName: json['sourceName'] as String? ?? 'MAL News',
      imageUrl: json['imageUrl'] as String?,
      publishedAt: DateTime.tryParse(json['publishedAt'] as String? ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'summary': summary,
      'url': url,
      'category': category,
      'sourceName': sourceName,
      'imageUrl': imageUrl,
      'publishedAt': publishedAt?.toIso8601String(),
    };
  }
}
