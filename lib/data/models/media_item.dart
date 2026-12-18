import 'media_format.dart';
import 'publishing_status.dart';

/// Staff credit (author, illustrator, etc.) for a title.
class MediaStaffMember {
  const MediaStaffMember({
    required this.name,
    required this.role,
  });

  final String name;
  final String role;

  factory MediaStaffMember.fromJson(Map<String, dynamic> json) {
    return MediaStaffMember(
      name: (json['name'] as String? ?? '').trim(),
      role: (json['role'] as String? ?? 'Staff').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'role': role,
      };
}

/// Official external link / source attached to a title.
class MediaExternalLink {
  const MediaExternalLink({
    required this.site,
    required this.url,
  });

  final String site;
  final String url;

  factory MediaExternalLink.fromJson(Map<String, dynamic> json) {
    return MediaExternalLink(
      site: (json['site'] as String? ?? 'Link').trim(),
      url: (json['url'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'site': site,
        'url': url,
      };
}

/// Normalized title metadata regardless of origin (AniList, custom backend, manual).
class MediaItem {
  const MediaItem({
    required this.id,
    required this.source,
    required this.title,
    required this.format,
    required this.publishingStatus,
    this.subtitle,
    this.idMal,
    this.synonyms = const [],
    this.totalChapters,
    this.coverUrl,
    this.bannerUrl,
    this.coverColorHex,
    this.genres = const [],
    this.tags = const [],
    this.staff = const [],
    this.externalLinks = const [],
    this.averageScore,
    this.synopsis,
    this.siteUrl,
  });

  final String id;
  final String source;
  final String title;
  final String? subtitle;
  final int? idMal;
  final List<String> synonyms;
  final MediaFormat format;
  final PublishingStatus publishingStatus;
  final int? totalChapters;
  final String? coverUrl;
  final String? bannerUrl;
  final String? coverColorHex;
  final List<String> genres;
  final List<String> tags;
  final List<MediaStaffMember> staff;
  final List<MediaExternalLink> externalLinks;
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
        .whereType<Map<String, dynamic>>()
        .map((e) => (e['name'] as String? ?? '').trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final genres = (json['genres'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    final staffEdges =
        ((json['staff'] as Map<String, dynamic>?)?['edges'] as List<dynamic>?) ??
            const [];
    final staff = staffEdges
        .whereType<Map<String, dynamic>>()
        .map((edge) {
          final role = (edge['role'] as String? ?? 'Author').trim();
          final node = edge['node'] as Map<String, dynamic>?;
          final nameMap = node?['name'] as Map<String, dynamic>?;
          final full = (nameMap?['full'] as String? ?? '').trim();
          return MediaStaffMember(name: full, role: role);
        })
        .where((s) => s.name.isNotEmpty)
        .toList();

    final links = (json['externalLinks'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MediaExternalLink.fromJson)
        .where((l) => l.url.isNotEmpty)
        .toList();

    final cover = json['coverImage'] as Map<String, dynamic>?;
    final rawScore = json['averageScore'] as num?;

    return MediaItem(
      id: 'anilist:${json['id']}',
      source: 'anilist',
      title: primary,
      subtitle: secondary,
      idMal: json['idMal'] as int?,
      synonyms: (json['synonyms'] as List<dynamic>? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      format: MediaFormat.fromAniList(
        format: json['format'] as String?,
        countryOfOrigin: json['countryOfOrigin'] as String?,
        tags: rawTags,
      ),
      publishingStatus: PublishingStatus.fromKey(json['status'] as String?),
      totalChapters: json['chapters'] as int?,
      coverUrl:
          (cover?['extraLarge'] ?? cover?['large'] ?? cover?['medium']) as String?,
      bannerUrl: json['bannerImage'] as String?,
      coverColorHex: cover?['color'] as String?,
      genres: genres,
      tags: rawTags.take(12).toList(),
      staff: staff,
      externalLinks: links,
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
      idMal: json['idMal'] as int?,
      synonyms: (json['synonyms'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      format: MediaFormat.fromKey(json['format'] as String?),
      publishingStatus:
          PublishingStatus.fromKey(json['publishingStatus'] as String?),
      totalChapters: json['totalChapters'] as int?,
      coverUrl: json['coverUrl'] as String?,
      bannerUrl: json['bannerUrl'] as String?,
      coverColorHex: json['coverColorHex'] as String?,
      genres: (json['genres'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      staff: (json['staff'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MediaStaffMember.fromJson)
          .where((s) => s.name.isNotEmpty)
          .toList(),
      externalLinks: (json['externalLinks'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MediaExternalLink.fromJson)
          .where((l) => l.url.isNotEmpty)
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
      'idMal': idMal,
      'synonyms': synonyms,
      'format': format.name,
      'publishingStatus': publishingStatus.name,
      'totalChapters': totalChapters,
      'coverUrl': coverUrl,
      'bannerUrl': bannerUrl,
      'coverColorHex': coverColorHex,
      'genres': genres,
      'tags': tags,
      'staff': staff.map((s) => s.toJson()).toList(),
      'externalLinks': externalLinks.map((l) => l.toJson()).toList(),
      'averageScore': averageScore,
      'synopsis': synopsis,
      'siteUrl': siteUrl,
    };
  }

  MediaItem copyWith({
    String? title,
    String? subtitle,
    int? idMal,
    List<String>? synonyms,
    MediaFormat? format,
    PublishingStatus? publishingStatus,
    int? totalChapters,
    bool clearTotalChapters = false,
    String? coverUrl,
    String? bannerUrl,
    String? coverColorHex,
    List<String>? genres,
    List<String>? tags,
    List<MediaStaffMember>? staff,
    List<MediaExternalLink>? externalLinks,
    double? averageScore,
    String? synopsis,
    String? siteUrl,
  }) {
    return MediaItem(
      id: id,
      source: source,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      idMal: idMal ?? this.idMal,
      synonyms: synonyms ?? this.synonyms,
      format: format ?? this.format,
      publishingStatus: publishingStatus ?? this.publishingStatus,
      totalChapters:
          clearTotalChapters ? null : (totalChapters ?? this.totalChapters),
      coverUrl: coverUrl ?? this.coverUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      coverColorHex: coverColorHex ?? this.coverColorHex,
      genres: genres ?? this.genres,
      tags: tags ?? this.tags,
      staff: staff ?? this.staff,
      externalLinks: externalLinks ?? this.externalLinks,
      averageScore: averageScore ?? this.averageScore,
      synopsis: synopsis ?? this.synopsis,
      siteUrl: siteUrl ?? this.siteUrl,
    );
  }
}
