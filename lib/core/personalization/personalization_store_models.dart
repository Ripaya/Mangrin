import 'dart:convert';

import '../../data/models/media_format.dart';
import '../../data/models/media_item.dart';
import '../../data/models/publishing_status.dart';
import 'personalization_rulebook.dart';

/// Canonical signal types and their fixed tag deltas for dual-decay taste
/// vector updates. Target `y` values come from [PersonalizationRulebook].
class PersonalizationSignals {
  const PersonalizationSignals._();

  static const String scrollSkip = 'scroll_skip';
  static const String earlyDrop = 'early_drop';
  static const String nostrDownvote = 'nostr_downvote';
  static const String notInterestedDismiss = 'not_interested_dismiss';
  static const String detailTap = 'detail_tap';
  static const String chapterRead = 'chapter_read';
  static const String bingeSession = 'binge_session';
  static const String favoriteOrComplete = 'favorite_or_complete';
  static const String nostrUpvote = 'nostr_upvote';

  static const Map<String, double> tagDeltas = {
    scrollSkip: -0.15,
    earlyDrop: -0.40,
    nostrDownvote: -1.00,
    notInterestedDismiss: -0.80,
    detailTap: 0.20,
    chapterRead: 0.40,
    bingeSession: 0.80,
    favoriteOrComplete: 1.00,
    nostrUpvote: 1.00,
  };

  static double tagDeltaFor(String eventType) => tagDeltas[eventType] ?? 0.0;
}

/// Normalizes a tag or genre string for consistent IDF/cosine indexing.
String normalizePersonalizationTag(String raw) => raw.trim().toLowerCase();

/// Normalizes a creator/author name for exact case-insensitive matching.
String normalizeCreatorName(String raw) => raw.trim().toLowerCase();

/// Normalizes publishing status strings to `'ONGOING'`, `'COMPLETED'`, or `''`.
String normalizePublishingStatusKey(String? raw) {
  final upper = (raw ?? '').trim().toUpperCase();
  return switch (upper) {
    'RELEASING' || 'ONGOING' || 'PUBLISHING' => 'ONGOING',
    'FINISHED' || 'COMPLETED' || 'COMPLETE' => 'COMPLETED',
    _ => '',
  };
}

/// Dataset 1: `interaction_events`
class InteractionEvent {
  const InteractionEvent({
    required this.id,
    required this.titleId,
    required this.eventType,
    required this.value,
    required this.timestampMs,
    this.metadataJson = '{}',
  });

  final String id;
  final String titleId;
  final String eventType;
  final double value;
  final int timestampMs;
  final String metadataJson;

  Map<String, dynamic> get metadata {
    try {
      final decoded = jsonDecode(metadataJson);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const {};
  }

  List<String> get tags {
    final raw = metadata['tags'];
    if (raw is! List) return const [];
    final out = <String>{};
    for (final t in raw) {
      final norm = normalizePersonalizationTag(t.toString());
      if (norm.isNotEmpty) out.add(norm);
    }
    return out.toList(growable: false);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title_id': titleId,
        'event_type': eventType,
        'value': value,
        'timestamp_ms': timestampMs,
        'metadata_json': metadataJson,
      };

  static InteractionEvent? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final titleId = raw['title_id']?.toString().trim() ?? '';
    final eventType = raw['event_type']?.toString().trim() ?? '';
    if (id.isEmpty || titleId.isEmpty || eventType.isEmpty) return null;
    final val = (raw['value'] as num?)?.toDouble() ?? 0.0;
    final ts = (raw['timestamp_ms'] as num?)?.toInt() ?? 0;
    final meta = raw['metadata_json'] is String
        ? raw['metadata_json'] as String
        : '{}';
    return InteractionEvent(
      id: id,
      titleId: titleId,
      eventType: eventType,
      value: val.isFinite ? val : 0.0,
      timestampMs: ts,
      metadataJson: meta,
    );
  }
}

/// Dataset 2: `candidate_pool`
class CandidateItem {
  const CandidateItem({
    required this.titleId,
    required this.source,
    required this.title,
    this.coverUrl,
    this.tagsJson = '[]',
    this.author,
    this.status,
    this.chapterCount,
    this.coReadVotes = 0,
    this.seedTitle,
    this.nostrUpvotes = 0,
    this.nostrDownvotes = 0,
    required this.fetchedAtMs,
    this.impressionCount = 0,
    this.lastShownAtMs,
    this.dismissed = false,
    this.idMal,
    this.bannerUrl,
    this.averageScore,
    this.formatName,
    this.synopsis,
    this.siteUrl,
  });

  final String titleId;
  final String source;
  final String title;
  final String? coverUrl;
  final String tagsJson;
  final String? author;
  final String? status;
  final int? chapterCount;
  final int coReadVotes;
  final String? seedTitle;
  final int nostrUpvotes;
  final int nostrDownvotes;
  final int fetchedAtMs;
  final int impressionCount;
  final int? lastShownAtMs;
  final bool dismissed;

  // Optional metadata preserved so tapping a shelf item opens ContentDetailScreen cleanly.
  final int? idMal;
  final String? bannerUrl;
  final double? averageScore;
  final String? formatName;
  final String? synopsis;
  final String? siteUrl;

  List<String> get tags => decodeTagsJson(tagsJson);

  List<String> get normalizedTags {
    final seen = <String>{};
    for (final t in tags) {
      final norm = normalizePersonalizationTag(t);
      if (norm.isNotEmpty) seen.add(norm);
    }
    return seen.toList(growable: false);
  }

  static String encodeTags(Iterable<String> rawTags) {
    final seen = <String>{};
    final out = <String>[];
    for (final t in rawTags) {
      final trimmed = t.trim();
      final key = trimmed.toLowerCase();
      if (trimmed.isNotEmpty && seen.add(key)) {
        out.add(trimmed);
      }
    }
    return jsonEncode(out);
  }

  static List<String> decodeTagsJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  factory CandidateItem.fromMediaItem(
    MediaItem media, {
    required String source,
    required int fetchedAtMs,
    int coReadVotes = 0,
    String? seedTitle,
    int nostrUpvotes = 0,
    int nostrDownvotes = 0,
    int impressionCount = 0,
    int? lastShownAtMs,
    bool dismissed = false,
  }) {
    final mergedTags = [...media.genres, ...media.tags];
    final author = media.staff.isNotEmpty ? media.staff.first.name : null;
    final status = switch (media.publishingStatus) {
      PublishingStatus.releasing => 'ONGOING',
      PublishingStatus.finished => 'COMPLETED',
      PublishingStatus.hiatus => 'HIATUS',
      PublishingStatus.upcoming => 'UPCOMING',
      PublishingStatus.unknown => null,
    };
    return CandidateItem(
      titleId: media.id,
      source: source,
      title: media.title,
      coverUrl: media.coverUrl,
      tagsJson: encodeTags(mergedTags),
      author: author,
      status: status,
      chapterCount: media.totalChapters,
      coReadVotes: coReadVotes,
      seedTitle: seedTitle,
      nostrUpvotes: nostrUpvotes,
      nostrDownvotes: nostrDownvotes,
      fetchedAtMs: fetchedAtMs,
      impressionCount: impressionCount,
      lastShownAtMs: lastShownAtMs,
      dismissed: dismissed,
      idMal: media.idMal,
      bannerUrl: media.bannerUrl,
      averageScore: media.averageScore,
      formatName: media.format.name,
      synopsis: media.synopsis,
      siteUrl: media.siteUrl,
    );
  }

  MediaItem toMediaItem() {
    final pubStatus = switch (normalizePublishingStatusKey(status)) {
      'ONGOING' => PublishingStatus.releasing,
      'COMPLETED' => PublishingStatus.finished,
      _ => PublishingStatus.fromKey(status),
    };
    final decodedTags = tags;
    final baseSource = titleId.contains(':')
        ? titleId.split(':').first
        : source;
    return MediaItem(
      id: titleId,
      source: baseSource,
      title: title,
      idMal: idMal,
      format: MediaFormat.fromKey(formatName),
      publishingStatus: pubStatus,
      totalChapters: chapterCount,
      coverUrl: coverUrl,
      bannerUrl: bannerUrl,
      tags: decodedTags,
      staff: author != null && author!.trim().isNotEmpty
          ? [MediaStaffMember(name: author!.trim(), role: 'Author')]
          : const [],
      averageScore: averageScore,
      synopsis: synopsis,
      siteUrl: siteUrl,
    );
  }

  CandidateItem copyWith({
    String? source,
    String? title,
    String? coverUrl,
    String? tagsJson,
    String? author,
    String? status,
    int? chapterCount,
    int? coReadVotes,
    String? seedTitle,
    int? nostrUpvotes,
    int? nostrDownvotes,
    int? fetchedAtMs,
    int? impressionCount,
    int? lastShownAtMs,
    bool? dismissed,
    int? idMal,
    String? bannerUrl,
    double? averageScore,
    String? formatName,
    String? synopsis,
    String? siteUrl,
  }) {
    return CandidateItem(
      titleId: titleId,
      source: source ?? this.source,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      tagsJson: tagsJson ?? this.tagsJson,
      author: author ?? this.author,
      status: status ?? this.status,
      chapterCount: chapterCount ?? this.chapterCount,
      coReadVotes: coReadVotes ?? this.coReadVotes,
      seedTitle: seedTitle ?? this.seedTitle,
      nostrUpvotes: nostrUpvotes ?? this.nostrUpvotes,
      nostrDownvotes: nostrDownvotes ?? this.nostrDownvotes,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      impressionCount: impressionCount ?? this.impressionCount,
      lastShownAtMs: lastShownAtMs ?? this.lastShownAtMs,
      dismissed: dismissed ?? this.dismissed,
      idMal: idMal ?? this.idMal,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      averageScore: averageScore ?? this.averageScore,
      formatName: formatName ?? this.formatName,
      synopsis: synopsis ?? this.synopsis,
      siteUrl: siteUrl ?? this.siteUrl,
    );
  }

  /// Merges fresh remote candidate fields while preserving local impression
  /// counts, dismissal state, and richer existing metadata.
  CandidateItem mergeRemote(CandidateItem incoming) {
    final mergedTags = {...tags, ...incoming.tags};
    final hasNewerVotes =
        incoming.nostrUpvotes > 0 || incoming.nostrDownvotes > 0;
    return copyWith(
      source: source == 'anilist_trending' ? incoming.source : source,
      title: incoming.title.isNotEmpty ? incoming.title : title,
      coverUrl: (incoming.coverUrl != null && incoming.coverUrl!.isNotEmpty)
          ? incoming.coverUrl
          : coverUrl,
      tagsJson: mergedTags.isNotEmpty ? encodeTags(mergedTags) : tagsJson,
      author: (incoming.author != null && incoming.author!.isNotEmpty)
          ? incoming.author
          : author,
      status: (incoming.status != null && incoming.status!.isNotEmpty)
          ? incoming.status
          : status,
      chapterCount: incoming.chapterCount ?? chapterCount,
      coReadVotes: incoming.coReadVotes > coReadVotes
          ? incoming.coReadVotes
          : coReadVotes,
      seedTitle: (incoming.seedTitle != null && incoming.seedTitle!.isNotEmpty)
          ? incoming.seedTitle
          : seedTitle,
      nostrUpvotes: hasNewerVotes ? incoming.nostrUpvotes : nostrUpvotes,
      nostrDownvotes: hasNewerVotes ? incoming.nostrDownvotes : nostrDownvotes,
      fetchedAtMs: incoming.fetchedAtMs > fetchedAtMs
          ? incoming.fetchedAtMs
          : fetchedAtMs,
      idMal: incoming.idMal ?? idMal,
      bannerUrl: incoming.bannerUrl ?? bannerUrl,
      averageScore: incoming.averageScore ?? averageScore,
      formatName: incoming.formatName ?? formatName,
      synopsis: incoming.synopsis ?? synopsis,
      siteUrl: incoming.siteUrl ?? siteUrl,
      dismissed: dismissed || incoming.dismissed,
    );
  }

  Map<String, dynamic> toJson() => {
        'title_id': titleId,
        'source': source,
        'title': title,
        'cover_url': coverUrl,
        'tags_json': tagsJson,
        'author': author,
        'status': status,
        'chapter_count': chapterCount,
        'co_read_votes': coReadVotes,
        'seed_title': seedTitle,
        'nostr_upvotes': nostrUpvotes,
        'nostr_downvotes': nostrDownvotes,
        'fetched_at_ms': fetchedAtMs,
        'impression_count': impressionCount,
        'last_shown_at_ms': lastShownAtMs,
        'dismissed': dismissed,
        if (idMal != null) 'id_mal': idMal,
        if (bannerUrl != null) 'banner_url': bannerUrl,
        if (averageScore != null) 'average_score': averageScore,
        if (formatName != null) 'format_name': formatName,
        if (synopsis != null) 'synopsis': synopsis,
        if (siteUrl != null) 'site_url': siteUrl,
      };

  static CandidateItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final titleId = raw['title_id']?.toString().trim() ?? '';
    final title = raw['title']?.toString().trim() ?? '';
    if (titleId.isEmpty || title.isEmpty) return null;
    return CandidateItem(
      titleId: titleId,
      source: raw['source']?.toString().trim() ?? 'anilist_edges',
      title: title,
      coverUrl: raw['cover_url']?.toString(),
      tagsJson: raw['tags_json'] is String ? raw['tags_json'] as String : '[]',
      author: raw['author']?.toString(),
      status: raw['status']?.toString(),
      chapterCount: (raw['chapter_count'] as num?)?.toInt(),
      coReadVotes: ((raw['co_read_votes'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      seedTitle: raw['seed_title']?.toString(),
      nostrUpvotes: ((raw['nostr_upvotes'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      nostrDownvotes:
          ((raw['nostr_downvotes'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      fetchedAtMs: (raw['fetched_at_ms'] as num?)?.toInt() ?? 0,
      impressionCount:
          ((raw['impression_count'] as num?)?.toInt() ?? 0).clamp(0, 1 << 20),
      lastShownAtMs: (raw['last_shown_at_ms'] as num?)?.toInt(),
      dismissed: raw['dismissed'] == true,
      idMal: (raw['id_mal'] as num?)?.toInt(),
      bannerUrl: raw['banner_url']?.toString(),
      averageScore: (raw['average_score'] as num?)?.toDouble(),
      formatName: raw['format_name']?.toString(),
      synopsis: raw['synopsis']?.toString(),
      siteUrl: raw['site_url']?.toString(),
    );
  }
}

/// Dataset 3: `user_model_state`
class UserModelState {
  const UserModelState({
    required this.weightsJson,
    this.shortTermTagsJson = '{}',
    this.longTermTagsJson = '{}',
    this.idfCacheJson = '{}',
    this.tagExposureCountsJson = '{}',
    this.mutedTagsJson = '[]',
    this.totalEvents = 0,
    this.explorationScale = 1.0,
    this.updatedAtMs = 0,
  });

  final String weightsJson;
  final String shortTermTagsJson;
  final String longTermTagsJson;
  final String idfCacheJson;
  final String tagExposureCountsJson;
  final String mutedTagsJson;
  final int totalEvents;
  final double explorationScale;
  final int updatedAtMs;

  factory UserModelState.initial({
    PersonalizationRulebook rulebook = PersonalizationRulebook.defaults,
    double explorationScale = 1.0,
    List<String> mutedTags = const [],
    int updatedAtMs = 0,
  }) {
    return UserModelState(
      weightsJson: jsonEncode(rulebook.coldStartDefaults.priorVector),
      shortTermTagsJson: '{}',
      longTermTagsJson: '{}',
      idfCacheJson: '{}',
      tagExposureCountsJson: '{}',
      mutedTagsJson: jsonEncode(
        mutedTags
            .map(normalizePersonalizationTag)
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList(),
      ),
      totalEvents: 0,
      explorationScale: explorationScale.clamp(0.2, 2.0),
      updatedAtMs: updatedAtMs,
    );
  }

  List<double> get weights {
    final fallback = PersonalizationRulebook.defaults.coldStartDefaults.priorVector;
    try {
      final decoded = jsonDecode(weightsJson);
      if (decoded is List && decoded.length == 9) {
        return [
          for (var i = 0; i < 9; i++)
            ((decoded[i] as num?)?.toDouble() ?? fallback[i]).clamp(-2.0, 3.0),
        ];
      }
      if (decoded is Map) {
        return [
          for (var i = 0; i < PersonalizationRulebook.featureKeys.length; i++)
            ((decoded[PersonalizationRulebook.featureKeys[i]] as num?)
                        ?.toDouble() ??
                    fallback[i])
                .clamp(-2.0, 3.0),
        ];
      }
    } catch (_) {}
    return fallback;
  }

  Map<String, double> get shortTermTags => _decodeDoubleMap(shortTermTagsJson);
  Map<String, double> get longTermTags => _decodeDoubleMap(longTermTagsJson);
  Map<String, double> get idfCache => _decodeDoubleMap(idfCacheJson);
  Map<String, int> get tagExposureCounts => _decodeIntMap(tagExposureCountsJson);

  List<String> get mutedTags {
    try {
      final decoded = jsonDecode(mutedTagsJson);
      if (decoded is List) {
        return decoded
            .map((e) => normalizePersonalizationTag(e.toString()))
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  UserModelState copyWith({
    String? weightsJson,
    String? shortTermTagsJson,
    String? longTermTagsJson,
    String? idfCacheJson,
    String? tagExposureCountsJson,
    String? mutedTagsJson,
    int? totalEvents,
    double? explorationScale,
    int? updatedAtMs,
  }) {
    return UserModelState(
      weightsJson: weightsJson ?? this.weightsJson,
      shortTermTagsJson: shortTermTagsJson ?? this.shortTermTagsJson,
      longTermTagsJson: longTermTagsJson ?? this.longTermTagsJson,
      idfCacheJson: idfCacheJson ?? this.idfCacheJson,
      tagExposureCountsJson:
          tagExposureCountsJson ?? this.tagExposureCountsJson,
      mutedTagsJson: mutedTagsJson ?? this.mutedTagsJson,
      totalEvents: totalEvents ?? this.totalEvents,
      explorationScale:
          (explorationScale ?? this.explorationScale).clamp(0.2, 2.0),
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'weights_json': weightsJson,
        'short_term_tags_json': shortTermTagsJson,
        'long_term_tags_json': longTermTagsJson,
        'idf_cache_json': idfCacheJson,
        'tag_exposure_counts_json': tagExposureCountsJson,
        'muted_tags_json': mutedTagsJson,
        'total_events': totalEvents,
        'exploration_scale': explorationScale,
        'updated_at_ms': updatedAtMs,
      };

  static UserModelState fromJson(
    dynamic raw, {
    PersonalizationRulebook rulebook = PersonalizationRulebook.defaults,
  }) {
    if (raw is! Map) return UserModelState.initial(rulebook: rulebook);
    final defaults = jsonEncode(rulebook.coldStartDefaults.priorVector);
    final rawExp = (raw['exploration_scale'] as num?)?.toDouble() ?? 1.0;
    return UserModelState(
      weightsJson: raw['weights_json'] is String
          ? raw['weights_json'] as String
          : defaults,
      shortTermTagsJson: raw['short_term_tags_json'] is String
          ? raw['short_term_tags_json'] as String
          : '{}',
      longTermTagsJson: raw['long_term_tags_json'] is String
          ? raw['long_term_tags_json'] as String
          : '{}',
      idfCacheJson: raw['idf_cache_json'] is String
          ? raw['idf_cache_json'] as String
          : '{}',
      tagExposureCountsJson: raw['tag_exposure_counts_json'] is String
          ? raw['tag_exposure_counts_json'] as String
          : '{}',
      mutedTagsJson: raw['muted_tags_json'] is String
          ? raw['muted_tags_json'] as String
          : '[]',
      totalEvents: ((raw['total_events'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      explorationScale: rawExp.isFinite ? rawExp.clamp(0.2, 2.0) : 1.0,
      updatedAtMs: (raw['updated_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Ranked entry serialized inside [RankedFeedShelf.itemsJson].
class RankedFeedItem {
  const RankedFeedItem({
    required this.titleId,
    required this.source,
    required this.title,
    required this.score,
    required this.reason,
    required this.dominantFeature,
    this.coverUrl,
    this.tags = const [],
    this.author,
    this.status,
    this.chapterCount,
    this.seedTitle,
    this.nostrUpvotes = 0,
    this.nostrDownvotes = 0,
    this.idMal,
    this.bannerUrl,
    this.averageScore,
    this.formatName,
    this.synopsis,
    this.siteUrl,
  });

  final String titleId;
  final String source;
  final String title;
  final double score;
  final String reason;
  final String dominantFeature;
  final String? coverUrl;
  final List<String> tags;
  final String? author;
  final String? status;
  final int? chapterCount;
  final String? seedTitle;
  final int nostrUpvotes;
  final int nostrDownvotes;
  final int? idMal;
  final String? bannerUrl;
  final double? averageScore;
  final String? formatName;
  final String? synopsis;
  final String? siteUrl;

  CandidateItem toCandidate({int fetchedAtMs = 0}) => CandidateItem(
        titleId: titleId,
        source: source,
        title: title,
        coverUrl: coverUrl,
        tagsJson: CandidateItem.encodeTags(tags),
        author: author,
        status: status,
        chapterCount: chapterCount,
        seedTitle: seedTitle,
        nostrUpvotes: nostrUpvotes,
        nostrDownvotes: nostrDownvotes,
        fetchedAtMs: fetchedAtMs,
        idMal: idMal,
        bannerUrl: bannerUrl,
        averageScore: averageScore,
        formatName: formatName,
        synopsis: synopsis,
        siteUrl: siteUrl,
      );

  MediaItem toMediaItem() => toCandidate().toMediaItem();

  Map<String, dynamic> toJson() => {
        'title_id': titleId,
        'source': source,
        'title': title,
        'score': double.parse(score.toStringAsFixed(6)),
        'reason': reason,
        'dominant_feature': dominantFeature,
        'cover_url': coverUrl,
        'tags': tags,
        'author': author,
        'status': status,
        'chapter_count': chapterCount,
        'seed_title': seedTitle,
        'nostr_upvotes': nostrUpvotes,
        'nostr_downvotes': nostrDownvotes,
        if (idMal != null) 'id_mal': idMal,
        if (bannerUrl != null) 'banner_url': bannerUrl,
        if (averageScore != null) 'average_score': averageScore,
        if (formatName != null) 'format_name': formatName,
        if (synopsis != null) 'synopsis': synopsis,
        if (siteUrl != null) 'site_url': siteUrl,
      };

  static RankedFeedItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final titleId = raw['title_id']?.toString().trim() ?? '';
    final title = raw['title']?.toString().trim() ?? '';
    if (titleId.isEmpty || title.isEmpty) return null;
    return RankedFeedItem(
      titleId: titleId,
      source: raw['source']?.toString().trim() ?? '',
      title: title,
      score: (raw['score'] as num?)?.toDouble() ?? 0.0,
      reason: raw['reason']?.toString() ?? 'Fresh pick outside your usual',
      dominantFeature: raw['dominant_feature']?.toString() ?? 'exploration_bonus',
      coverUrl: raw['cover_url']?.toString(),
      tags: (raw['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      author: raw['author']?.toString(),
      status: raw['status']?.toString(),
      chapterCount: (raw['chapter_count'] as num?)?.toInt(),
      seedTitle: raw['seed_title']?.toString(),
      nostrUpvotes: (raw['nostr_upvotes'] as num?)?.toInt() ?? 0,
      nostrDownvotes: (raw['nostr_downvotes'] as num?)?.toInt() ?? 0,
      idMal: (raw['id_mal'] as num?)?.toInt(),
      bannerUrl: raw['banner_url']?.toString(),
      averageScore: (raw['average_score'] as num?)?.toDouble(),
      formatName: raw['format_name']?.toString(),
      synopsis: raw['synopsis']?.toString(),
      siteUrl: raw['site_url']?.toString(),
    );
  }
}

/// Dataset 4: `ranked_feed_cache`
class RankedFeedShelf {
  const RankedFeedShelf({
    required this.shelfId,
    required this.shelfTitle,
    required this.itemsJson,
    required this.computedAtMs,
  });

  final String shelfId;
  final String shelfTitle;
  final String itemsJson;
  final int computedAtMs;

  List<RankedFeedItem> get items {
    try {
      final decoded = jsonDecode(itemsJson);
      if (decoded is List) {
        return decoded
            .map(RankedFeedItem.fromJson)
            .whereType<RankedFeedItem>()
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  Map<String, dynamic> toJson() => {
        'shelf_id': shelfId,
        'shelf_title': shelfTitle,
        'items_json': itemsJson,
        'computed_at_ms': computedAtMs,
      };

  static RankedFeedShelf? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final shelfId = raw['shelf_id']?.toString().trim() ?? '';
    final shelfTitle = raw['shelf_title']?.toString().trim() ?? '';
    if (shelfId.isEmpty || shelfTitle.isEmpty) return null;
    return RankedFeedShelf(
      shelfId: shelfId,
      shelfTitle: shelfTitle,
      itemsJson: raw['items_json'] is String
          ? raw['items_json'] as String
          : '[]',
      computedAtMs: (raw['computed_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Lightweight isolate-sendable summary of a user's library entry.
class LibraryProfileRecord {
  const LibraryProfileRecord({
    required this.titleId,
    required this.title,
    required this.tags,
    required this.authors,
    required this.statusKey,
    this.chapterCount,
    this.positive = false,
    this.inStack = true,
    this.idMal,
    this.rating,
    this.updatedAtMs = 0,
  });

  final String titleId;
  final String title;
  final List<String> tags;
  final List<String> authors;
  final String statusKey;
  final int? chapterCount;
  final bool positive;
  final bool inStack;
  final int? idMal;
  final double? rating;
  final int updatedAtMs;
}

/// Active Nostr vote snapshot stored alongside personalization metadata so
/// toggling off or flipping reverses the exact prior tag delta without drift.
class ActiveNostrVoteDelta {
  const ActiveNostrVoteDelta({
    required this.eventId,
    required this.direction,
    required this.shortDeltas,
    required this.longDeltas,
    required this.tags,
    required this.timestampMs,
  });

  final String eventId;

  /// `+1` for upvote, `-1` for downvote.
  final int direction;
  final Map<String, double> shortDeltas;
  final Map<String, double> longDeltas;
  final List<String> tags;
  final int timestampMs;

  Map<String, dynamic> toJson() => {
        'event_id': eventId,
        'direction': direction,
        'short_deltas': shortDeltas,
        'long_deltas': longDeltas,
        'tags': tags,
        'timestamp_ms': timestampMs,
      };

  static ActiveNostrVoteDelta? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final eventId = raw['event_id']?.toString().trim() ?? '';
    final dir = (raw['direction'] as num?)?.toInt();
    if (eventId.isEmpty || (dir != 1 && dir != -1)) return null;
    final shortRaw = raw['short_deltas'];
    final longRaw = raw['long_deltas'];
    final shortDeltas = <String, double>{
      if (shortRaw is Map)
        for (final e in shortRaw.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
    };
    final longDeltas = <String, double>{
      if (longRaw is Map)
        for (final e in longRaw.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
    };
    return ActiveNostrVoteDelta(
      eventId: eventId,
      direction: dir!,
      shortDeltas: shortDeltas,
      longDeltas: longDeltas,
      tags: (raw['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      timestampMs: (raw['timestamp_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

Map<String, double> _decodeDoubleMap(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final out = <String, double>{};
      for (final e in decoded.entries) {
        final v = (e.value as num?)?.toDouble();
        if (v != null && v.isFinite) {
          out[normalizePersonalizationTag(e.key.toString())] = v;
        }
      }
      return out;
    }
  } catch (_) {}
  return {};
}

Map<String, int> _decodeIntMap(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final out = <String, int>{};
      for (final e in decoded.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null && v >= 0) {
          out[normalizePersonalizationTag(e.key.toString())] = v;
        }
      }
      return out;
    }
  } catch (_) {}
  return {};
}
