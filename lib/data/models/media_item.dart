import 'media_format.dart';
import 'publishing_status.dart';

/// Normalized title metadata regardless of origin (AniList, custom backend, manual).
class MediaItem {
  const MediaItem({
    required this.id,
    required this.source,
    required this.title,
    required this.format,
    required this.publishingStatus,
    this.subtitle,
    this.totalChapters,
    this.coverUrl,
    this.bannerUrl,
    this.genres = const [],
    this.averageScore,
    this.synopsis,
    this.siteUrl,
  });

  final String id;
  final String source;
  final String title;
  final String? subtitle;
  final MediaFormat format;
  final PublishingStatus publishingStatus;
  final int? totalChapters;
  final String? coverUrl;
  final String? bannerUrl;
  final List<String> genres;
  final double? averageScore;
  final String? synopsis;
  final String? siteUrl;

  factory MediaItem.fromAniListJson(Map<String, dynamic> json) {
    final titleMap = json['title'] as Map<String, dynamic>? ?? const {};
    final english = (titleMap['english'] as String?)?.trim();
    final romaji = (titleMap['romaji'] as String?)?.trim();
    final native = (titleMap['native'] as String?)?.trim();

    final primary = (english != null && english.isNotEmpty)
        ? english
        : (romaji != null && romaji.isNotEmpty)
            ? romaji
            : (native ?? 'Untitled');

    String? secondary;
    if (romaji != null && romaji.isNotEmpty && romaji != primary) {
      secondary = romaji;
    } else if (native != null && native.isNotEmpty && native != primary) {
      secondary = native;
    }

    final rawTags = (json['tags'] as List<dynamic>? ?? const [])
        .map((e) => (e as Map<String, dynamic>)['name'] as String? ?? '')
        .where((e) => e.isNotEmpty)
        .toList();

    final genres = (json['genres'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    final cover = json['coverImage'] as Map<String, dynamic>?;
    final rawScore = json['averageScore'] as num?;

    return MediaItem(
      id: 'anilist:${json['id']}',
      source: 'anilist',
      title: primary,
      subtitle: secondary,
      format: MediaFormat.fromAniList(
        format: json['format'] as String?,
        countryOfOrigin: json['countryOfOrigin'] as String?,
        tags: rawTags,
      ),
      publishingStatus: PublishingStatus.fromKey(json['status'] as String?),
      totalChapters: json['chapters'] as int?,
      coverUrl: (cover?['large'] ?? cover?['medium']) as String?,
      bannerUrl: json['bannerImage'] as String?,
      genres: genres,
      averageScore: rawScore != null ? rawScore / 10.0 : null,
      synopsis: (json['description'] as String?)?.trim(),
      siteUrl: json['siteUrl'] as String?,
    );
  }

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      id: json['id'] as String,
      source: json['source'] as String? ?? 'manual',
      title: json['title'] as String? ?? 'Untitled',
      subtitle: json['subtitle'] as String?,
      format: MediaFormat.fromKey(json['format'] as String?),
      publishingStatus:
          PublishingStatus.fromKey(json['publishingStatus'] as String?),
      totalChapters: json['totalChapters'] as int?,
      coverUrl: json['coverUrl'] as String?,
      bannerUrl: json['bannerUrl'] as String?,
      genres: (json['genres'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      averageScore: (json['averageScore'] as num?)?.toDouble(),
      synopsis: json['synopsis'] as String?,
      siteUrl: json['siteUrl'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source': source,
      'title': title,
      'subtitle': subtitle,
      'format': format.name,
      'publishingStatus': publishingStatus.name,
      'totalChapters': totalChapters,
      'coverUrl': coverUrl,
      'bannerUrl': bannerUrl,
      'genres': genres,
      'averageScore': averageScore,
      'synopsis': synopsis,
      'siteUrl': siteUrl,
    };
  }

  MediaItem copyWith({
    String? title,
    String? subtitle,
    MediaFormat? format,
    PublishingStatus? publishingStatus,
    int? totalChapters,
    bool clearTotalChapters = false,
    String? coverUrl,
    String? bannerUrl,
    List<String>? genres,
    double? averageScore,
    String? synopsis,
    String? siteUrl,
  }) {
    return MediaItem(
      id: id,
      source: source,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      format: format ?? this.format,
      publishingStatus: publishingStatus ?? this.publishingStatus,
      totalChapters:
          clearTotalChapters ? null : (totalChapters ?? this.totalChapters),
      coverUrl: coverUrl ?? this.coverUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      genres: genres ?? this.genres,
      averageScore: averageScore ?? this.averageScore,
      synopsis: synopsis ?? this.synopsis,
      siteUrl: siteUrl ?? this.siteUrl,
    );
  }
}
