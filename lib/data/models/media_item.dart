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
    this.totalChaptersFromSource = false,
    this.coverUrl,
    this.bannerUrl,
    this.coverColorHex,
    this.genres = const [],
    this.tags = const [],
    this.staff = const [],
    this.externalLinks = const [],
    this.averageScore,
    this.popularity,
    this.endYear,
    this.endMonth,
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

  /// True when [totalChapters] was extracted from a reading source because
  /// AniList/metadata had not published an authoritative total yet.
  final bool totalChaptersFromSource;
  final String? coverUrl;
  final String? bannerUrl;
  final String? coverColorHex;
  final List<String> genres;
  final List<String> tags;
  final List<MediaStaffMember> staff;
  final List<MediaExternalLink> externalLinks;
  final double? averageScore;
  final int? popularity;
  final int? endYear;
  final int? endMonth;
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

    final tagMaps = (json['tags'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) =>
            e['isAdult'] != true &&
            e['isMediaSpoiler'] != true &&
            e['isGeneralSpoiler'] != true)
        .toList();
    tagMaps.sort((a, b) {
      final ra = (a['rank'] as num?)?.toInt() ?? 0;
      final rb = (b['rank'] as num?)?.toInt() ?? 0;
      return rb.compareTo(ra);
    });
    final rawTags = tagMaps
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

    final cover = json['coverImage'] is Map
        ? Map<String, dynamic>.from(json['coverImage'] as Map)
        : null;
    final rawScore = json['averageScore'] is num
        ? (json['averageScore'] as num).toDouble()
        : double.tryParse(json['averageScore']?.toString() ?? '');
    final rawChapters = (json['chapters'] as num?)?.toInt();

    final endDate = json['endDate'] is Map
        ? Map<String, dynamic>.from(json['endDate'] as Map)
        : null;
    final rawPopularity = json['popularity'] is num
        ? (json['popularity'] as num).toInt()
        : int.tryParse(json['popularity']?.toString() ?? '');
    final rawEndYear = endDate?['year'] is num
        ? (endDate!['year'] as num).toInt()
        : null;
    final rawEndMonth = endDate?['month'] is num
        ? (endDate!['month'] as num).toInt()
        : null;

    return MediaItem(
      id: 'anilist:${json['id']}',
      source: 'anilist',
      title: primary,
      subtitle: secondary,
      idMal: (json['idMal'] as num?)?.toInt(),
      synonyms: (json['synonyms'] as List<dynamic>? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      format: MediaFormat.fromAniList(
        format: json['format']?.toString(),
        countryOfOrigin: json['countryOfOrigin']?.toString(),
        tags: rawTags,
      ),
      publishingStatus: PublishingStatus.fromKey(json['status']?.toString()),
      totalChapters: (rawChapters != null && rawChapters > 0) ? rawChapters : null,
      coverUrl:
          (cover?['extraLarge'] ?? cover?['large'] ?? cover?['medium'])?.toString(),
      bannerUrl: json['bannerImage']?.toString(),
      coverColorHex: cover?['color']?.toString(),
      genres: genres,
      tags: rawTags.take(12).toList(),
      staff: staff,
      externalLinks: links,
      averageScore: (rawScore != null && rawScore > 0) ? rawScore / 10.0 : null,
      popularity: (rawPopularity != null && rawPopularity > 0)
          ? rawPopularity
          : null,
      endYear: (rawEndYear != null && rawEndYear > 0) ? rawEndYear : null,
      endMonth: (rawEndMonth != null && rawEndMonth > 0) ? rawEndMonth : null,
      synopsis: json['description']?.toString().trim(),
      siteUrl: json['siteUrl']?.toString(),
    );
  }

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      id: json['id']?.toString() ?? '',
      source: json['source']?.toString() ?? 'manual',
      title: json['title']?.toString() ?? 'Untitled',
      subtitle: json['subtitle']?.toString(),
      idMal: (json['idMal'] as num?)?.toInt(),
      synonyms: (json['synonyms'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      format: MediaFormat.fromKey(json['format']?.toString()),
      publishingStatus:
          PublishingStatus.fromKey(json['publishingStatus']?.toString()),
      totalChapters: (json['totalChapters'] as num?)?.toInt(),
      totalChaptersFromSource: json['totalChaptersFromSource'] == true,
      coverUrl: json['coverUrl']?.toString(),
      bannerUrl: json['bannerUrl']?.toString(),
      coverColorHex: json['coverColorHex']?.toString(),
      genres: (json['genres'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      staff: (json['staff'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => MediaStaffMember.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.name.isNotEmpty)
          .toList(),
      externalLinks: (json['externalLinks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => MediaExternalLink.fromJson(Map<String, dynamic>.from(m)))
          .where((l) => l.url.isNotEmpty)
          .toList(),
      averageScore: (json['averageScore'] as num?)?.toDouble(),
      popularity: (json['popularity'] as num?)?.toInt(),
      endYear: (json['endYear'] as num?)?.toInt(),
      endMonth: (json['endMonth'] as num?)?.toInt(),
      synopsis: json['synopsis']?.toString(),
      siteUrl: json['siteUrl']?.toString(),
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
      if (totalChaptersFromSource) 'totalChaptersFromSource': true,
      'coverUrl': coverUrl,
      'bannerUrl': bannerUrl,
      'coverColorHex': coverColorHex,
      'genres': genres,
      'tags': tags,
      'staff': staff.map((s) => s.toJson()).toList(),
      'externalLinks': externalLinks.map((l) => l.toJson()).toList(),
      'averageScore': averageScore,
      if (popularity != null) 'popularity': popularity,
      if (endYear != null) 'endYear': endYear,
      if (endMonth != null) 'endMonth': endMonth,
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
    bool? totalChaptersFromSource,
    String? coverUrl,
    String? bannerUrl,
    String? coverColorHex,
    List<String>? genres,
    List<String>? tags,
    List<MediaStaffMember>? staff,
    List<MediaExternalLink>? externalLinks,
    double? averageScore,
    int? popularity,
    int? endYear,
    int? endMonth,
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
      totalChaptersFromSource: clearTotalChapters
          ? false
          : (totalChaptersFromSource ?? this.totalChaptersFromSource),
      coverUrl: coverUrl ?? this.coverUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      coverColorHex: coverColorHex ?? this.coverColorHex,
      genres: genres ?? this.genres,
      tags: tags ?? this.tags,
      staff: staff ?? this.staff,
      externalLinks: externalLinks ?? this.externalLinks,
      averageScore: averageScore ?? this.averageScore,
      popularity: popularity ?? this.popularity,
      endYear: endYear ?? this.endYear,
      endMonth: endMonth ?? this.endMonth,
      synopsis: synopsis ?? this.synopsis,
      siteUrl: siteUrl ?? this.siteUrl,
    );
  }
}
