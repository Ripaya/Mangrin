import 'media_item.dart';
import 'reading_status.dart';

/// Isolated per-service tracking state used in Specific Tracking mode.
class TrackerServiceState {
  const TrackerServiceState({
    required this.service,
    required this.status,
    required this.chaptersRead,
    this.rating,
    this.rereads = 0,
    this.startDate,
    this.endDate,
    this.notes = '',
    this.isHidden = false,
    this.customLists = const [],
  });

  final String service;
  final ReadingStatus status;
  final double chaptersRead;
  final double? rating;
  final int rereads;
  final DateTime? startDate;
  final DateTime? endDate;
  final String notes;
  final bool isHidden;
  final List<String> customLists;

  factory TrackerServiceState.fromJson(Map<String, dynamic> json) {
    final rawLists = json['customLists'];
    return TrackerServiceState(
      service: json['service'] as String? ?? 'Local',
      status: ReadingStatus.fromKey(json['status'] as String?),
      chaptersRead: (json['chaptersRead'] as num?)?.toDouble() ?? 0,
      rating: (json['rating'] as num?)?.toDouble(),
      rereads: json['rereads'] as int? ?? 0,
      startDate: DateTime.tryParse(json['startDate'] as String? ?? ''),
      endDate: DateTime.tryParse(json['endDate'] as String? ?? ''),
      notes: json['notes'] as String? ?? '',
      isHidden: json['isHidden'] as bool? ?? false,
      customLists: rawLists is List
          ? rawLists
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'service': service,
      'status': status.name,
      'chaptersRead': chaptersRead,
      'rating': rating,
      'rereads': rereads,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'notes': notes,
      'isHidden': isHidden,
      if (customLists.isNotEmpty) 'customLists': customLists,
    };
  }

  TrackerServiceState copyWith({
    ReadingStatus? status,
    double? chaptersRead,
    double? rating,
    bool clearRating = false,
    int? rereads,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    String? notes,
    bool? isHidden,
    List<String>? customLists,
  }) {
    return TrackerServiceState(
      service: service,
      status: status ?? this.status,
      chaptersRead: chaptersRead ?? this.chaptersRead,
      rating: clearRating ? null : (rating ?? this.rating),
      rereads: rereads ?? this.rereads,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      notes: notes ?? this.notes,
      isHidden: isHidden ?? this.isHidden,
      customLists: customLists ?? this.customLists,
    );
  }
}

/// User's personal reading progress, status, score, dates, re-reads,
/// extension source binding, and tracker states for a [MediaItem].
class TrackedEntry {
  const TrackedEntry({
    required this.media,
    required this.status,
    required this.chaptersRead,
    required this.updatedAt,
    this.inStack = true,
    this.rating,
    this.notes = '',
    this.customTags = const [],
    this.rereads = 0,
    this.startDate,
    this.endDate,
    this.isHidden = false,
    this.sourceExtensionId,
    this.sourcePinned = false,
    this.anilistTrackingEnabled = false,
    this.trackerStates = const {},
    this.readChapterKeys = const {},
    this.unreadChapterKeys = const {},
    this.bookmarkedChapterKeys = const {},
    this.downloadedChapterKeys = const {},
    this.chapterReadWatermark,
    this.addedAt,
    this.lastReadAt,
    this.latestChapterNumber,
    this.unreadCount,
    this.customCoverPath,
    this.preferredLanguage,
    this.preferredScanlator,
    this.stickToScanlator = false,
    this.matchedSourceId,
    this.matchedTitle,
    this.matchedUrl,
    this.matchedSlug,
    this.perSeriesReaderSettings,
    this.lastPageChapterKey,
    this.lastPageChapterNumber,
    this.lastPageIndex,
    this.lastPageTotal,
    this.lastPageSourceId,
    this.lastPageLanguage,
    this.lastPageScanlator,
  });

  final MediaItem media;
  final ReadingStatus status;
  final double chaptersRead;
  final DateTime updatedAt;
  /// False when this record exists solely to persist source, language,
  /// scanlator, manual match, read history, downloads, or notes for a title
  /// that the user has NOT added to their Stack.
  final bool inStack;
  final double? rating;
  final String notes;
  final List<String> customTags;
  final int rereads;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isHidden;
  final String? sourceExtensionId;
  /// True when the user explicitly selected [sourceExtensionId] (or picked a
  /// manual search match from it), so Auto mode must never override or fail
  /// over to another source.
  final bool sourcePinned;
  /// Whether this title explicitly syncs reading updates to AniList.
  /// Local tracking is always active on-device regardless of this flag.
  final bool anilistTrackingEnabled;
  final Map<String, TrackerServiceState> trackerStates;
  final Set<String> readChapterKeys;
  final Set<String> unreadChapterKeys;
  final Set<String> bookmarkedChapterKeys;
  final Set<String> downloadedChapterKeys;
  /// Contiguous / imported baseline chapter number considered read when no
  /// explicit key entry exists. Null falls back to [chaptersRead] for legacy
  /// entries. Keeping this distinct from [chaptersRead] stops out-of-order
  /// reads (e.g. jumping to Ch 10) from marking Ch 1–9 read.
  final double? chapterReadWatermark;
  final DateTime? addedAt;
  final DateTime? lastReadAt;
  final double? latestChapterNumber;
  final int? unreadCount;
  final String? customCoverPath;
  final String? preferredLanguage;
  final String? preferredScanlator;
  final bool stickToScanlator;
  final String? matchedSourceId;
  final String? matchedTitle;
  final String? matchedUrl;
  final String? matchedSlug;
  final Map<String, dynamic>? perSeriesReaderSettings;

  /// Exact last-read chapter/page snapshot for seamless page-level resume.
  /// Automatically ignored/cleared whenever source, language, or scanlator
  /// changes so differing page counts never jump to a wrong page.
  final String? lastPageChapterKey;
  final double? lastPageChapterNumber;
  final int? lastPageIndex;
  final int? lastPageTotal;
  final String? lastPageSourceId;
  final String? lastPageLanguage;
  final String? lastPageScanlator;

  /// Returns the saved 0-based page index for [chapterKey] only if the active
  /// source, language, and scanlator match the saved snapshot.
  int? savedPageForChapter({
    required String chapterKey,
    double? chapterNumber,
    String? sourceId,
    String? language,
    String? scanlator,
  }) {
    final idx = lastPageIndex;
    if (idx == null || idx < 0) return null;
    bool eqOpt(String? a, String? b) {
      final na = (a ?? '').trim().toLowerCase();
      final nb = (b ?? '').trim().toLowerCase();
      if (na.isEmpty || nb.isEmpty) return na == nb;
      return na == nb;
    }
    if (lastPageSourceId != null &&
        lastPageSourceId!.isNotEmpty &&
        !eqOpt(lastPageSourceId, sourceId)) {
      return null;
    }
    if (lastPageLanguage != null &&
        lastPageLanguage!.isNotEmpty &&
        language != null &&
        language.trim().isNotEmpty &&
        !eqOpt(lastPageLanguage, language)) {
      return null;
    }
    if (lastPageScanlator != null &&
        lastPageScanlator!.isNotEmpty &&
        scanlator != null &&
        scanlator.trim().isNotEmpty &&
        !eqOpt(lastPageScanlator, scanlator)) {
      return null;
    }
    if (lastPageChapterKey != null && lastPageChapterKey == chapterKey) {
      return idx;
    }
    if (chapterNumber != null &&
        lastPageChapterNumber != null &&
        (chapterNumber - lastPageChapterNumber!).abs() < 1e-6) {
      return idx;
    }
    return null;
  }

  String get id => media.id;

  double? get progressFraction {
    final total = media.totalChapters;
    if (total == null || total <= 0) return null;
    return (chaptersRead / total).clamp(0.0, 1.0);
  }

  factory TrackedEntry.fromJson(Map<String, dynamic> json) {
    final rawTrackers =
        json['trackerStates'] as Map<String, dynamic>? ?? const {};
    final trackers = <String, TrackerServiceState>{};
    for (final entry in rawTrackers.entries) {
      if (entry.value is Map) {
        trackers[entry.key] = TrackerServiceState.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }

    Set<String> stringSet(dynamic raw) => {
          if (raw is List)
            for (final item in raw)
              if (item != null && item.toString().isNotEmpty) item.toString(),
        };

    final rawReaderSettings = json['perSeriesReaderSettings'];
    return TrackedEntry(
      media: MediaItem.fromJson(
        Map<String, dynamic>.from(json['media'] as Map),
      ),
      status: ReadingStatus.fromKey(json['status'] as String?),
      chaptersRead: (json['chaptersRead'] as num?)?.toDouble() ?? 0,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      inStack: json['inStack'] as bool? ?? true,
      rating: (json['rating'] as num?)?.toDouble(),
      notes: json['notes'] as String? ?? '',
      customTags: (json['customTags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      rereads: json['rereads'] as int? ?? 0,
      startDate: DateTime.tryParse(json['startDate'] as String? ?? ''),
      endDate: DateTime.tryParse(json['endDate'] as String? ?? ''),
      isHidden: json['isHidden'] as bool? ?? false,
      sourceExtensionId: json['sourceExtensionId'] as String?,
      sourcePinned: json['sourcePinned'] as bool? ?? false,
      anilistTrackingEnabled: json.containsKey('anilistTrackingEnabled')
          ? (json['anilistTrackingEnabled'] as bool? ?? false)
          : trackers.containsKey('AniList'),
      trackerStates: trackers,
      readChapterKeys: stringSet(json['readChapterKeys']),
      unreadChapterKeys: stringSet(json['unreadChapterKeys']),
      bookmarkedChapterKeys: stringSet(json['bookmarkedChapterKeys']),
      downloadedChapterKeys: stringSet(json['downloadedChapterKeys']),
      chapterReadWatermark:
          (json['chapterReadWatermark'] as num?)?.toDouble(),
      addedAt: DateTime.tryParse(json['addedAt'] as String? ?? ''),
      lastReadAt: DateTime.tryParse(json['lastReadAt'] as String? ?? ''),
      latestChapterNumber: (json['latestChapterNumber'] as num?)?.toDouble(),
      unreadCount: (json['unreadCount'] as num?)?.toInt(),
      customCoverPath: json['customCoverPath'] as String?,
      preferredLanguage: json['preferredLanguage'] as String?,
      preferredScanlator: json['preferredScanlator'] as String?,
      stickToScanlator: json['stickToScanlator'] as bool? ?? false,
      matchedSourceId: json['matchedSourceId'] as String?,
      matchedTitle: json['matchedTitle'] as String?,
      matchedUrl: json['matchedUrl'] as String?,
      matchedSlug: json['matchedSlug'] as String?,
      perSeriesReaderSettings: rawReaderSettings is Map
          ? Map<String, dynamic>.from(rawReaderSettings)
          : null,
      lastPageChapterKey: json['lastPageChapterKey'] as String?,
      lastPageChapterNumber: (json['lastPageChapterNumber'] as num?)?.toDouble(),
      lastPageIndex: (json['lastPageIndex'] as num?)?.toInt(),
      lastPageTotal: (json['lastPageTotal'] as num?)?.toInt(),
      lastPageSourceId: json['lastPageSourceId'] as String?,
      lastPageLanguage: json['lastPageLanguage'] as String?,
      lastPageScanlator: json['lastPageScanlator'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'media': media.toJson(),
      'status': status.name,
      'chaptersRead': chaptersRead,
      'updatedAt': updatedAt.toIso8601String(),
      if (!inStack) 'inStack': false,
      'rating': rating,
      'notes': notes,
      'customTags': customTags,
      'rereads': rereads,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'isHidden': isHidden,
      'sourceExtensionId': sourceExtensionId,
      if (sourcePinned) 'sourcePinned': true,
      'anilistTrackingEnabled': anilistTrackingEnabled,
      'trackerStates': {
        for (final entry in trackerStates.entries)
          entry.key: entry.value.toJson(),
      },
      'readChapterKeys': readChapterKeys.toList(),
      'unreadChapterKeys': unreadChapterKeys.toList(),
      'bookmarkedChapterKeys': bookmarkedChapterKeys.toList(),
      'downloadedChapterKeys': downloadedChapterKeys.toList(),
      if (chapterReadWatermark != null)
        'chapterReadWatermark': chapterReadWatermark,
      if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
      if (lastReadAt != null) 'lastReadAt': lastReadAt!.toIso8601String(),
      if (latestChapterNumber != null)
        'latestChapterNumber': latestChapterNumber,
      if (unreadCount != null) 'unreadCount': unreadCount,
      if (customCoverPath != null) 'customCoverPath': customCoverPath,
      if (preferredLanguage != null) 'preferredLanguage': preferredLanguage,
      if (preferredScanlator != null) 'preferredScanlator': preferredScanlator,
      if (stickToScanlator) 'stickToScanlator': true,
      if (matchedSourceId != null) 'matchedSourceId': matchedSourceId,
      if (matchedTitle != null) 'matchedTitle': matchedTitle,
      if (matchedUrl != null) 'matchedUrl': matchedUrl,
      if (matchedSlug != null) 'matchedSlug': matchedSlug,
      if (perSeriesReaderSettings != null)
        'perSeriesReaderSettings': perSeriesReaderSettings,
      if (lastPageChapterKey != null) 'lastPageChapterKey': lastPageChapterKey,
      if (lastPageChapterNumber != null)
        'lastPageChapterNumber': lastPageChapterNumber,
      if (lastPageIndex != null) 'lastPageIndex': lastPageIndex,
      if (lastPageTotal != null) 'lastPageTotal': lastPageTotal,
      if (lastPageSourceId != null) 'lastPageSourceId': lastPageSourceId,
      if (lastPageLanguage != null) 'lastPageLanguage': lastPageLanguage,
      if (lastPageScanlator != null) 'lastPageScanlator': lastPageScanlator,
    };
  }

  TrackedEntry copyWith({
    MediaItem? media,
    ReadingStatus? status,
    double? chaptersRead,
    DateTime? updatedAt,
    bool? inStack,
    double? rating,
    bool clearRating = false,
    String? notes,
    List<String>? customTags,
    int? rereads,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    bool? isHidden,
    String? sourceExtensionId,
    bool clearSourceExtensionId = false,
    bool? sourcePinned,
    bool? anilistTrackingEnabled,
    Map<String, TrackerServiceState>? trackerStates,
    Set<String>? readChapterKeys,
    Set<String>? unreadChapterKeys,
    Set<String>? bookmarkedChapterKeys,
    Set<String>? downloadedChapterKeys,
    double? chapterReadWatermark,
    bool clearChapterReadWatermark = false,
    DateTime? addedAt,
    DateTime? lastReadAt,
    bool clearLastReadAt = false,
    double? latestChapterNumber,
    int? unreadCount,
    String? customCoverPath,
    bool clearCustomCoverPath = false,
    String? preferredLanguage,
    bool clearPreferredLanguage = false,
    String? preferredScanlator,
    bool clearPreferredScanlator = false,
    bool? stickToScanlator,
    String? matchedSourceId,
    String? matchedTitle,
    String? matchedUrl,
    String? matchedSlug,
    bool clearMatchedSource = false,
    bool clearMatchedTitle = false,
    bool clearMatchedUrl = false,
    bool clearMatchedSlug = false,
    Map<String, dynamic>? perSeriesReaderSettings,
    bool clearPerSeriesReaderSettings = false,
    String? lastPageChapterKey,
    double? lastPageChapterNumber,
    int? lastPageIndex,
    int? lastPageTotal,
    String? lastPageSourceId,
    String? lastPageLanguage,
    String? lastPageScanlator,
    bool clearLastPageProgress = false,
  }) {
    return TrackedEntry(
      media: media ?? this.media,
      status: status ?? this.status,
      chaptersRead: chaptersRead ?? this.chaptersRead,
      updatedAt: updatedAt ?? this.updatedAt,
      inStack: inStack ?? this.inStack,
      rating: clearRating ? null : (rating ?? this.rating),
      notes: notes ?? this.notes,
      customTags: customTags ?? this.customTags,
      rereads: rereads ?? this.rereads,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      isHidden: isHidden ?? this.isHidden,
      sourceExtensionId: clearSourceExtensionId
          ? null
          : (sourceExtensionId ?? this.sourceExtensionId),
      sourcePinned: sourcePinned ?? this.sourcePinned,
      anilistTrackingEnabled:
          anilistTrackingEnabled ?? this.anilistTrackingEnabled,
      trackerStates: trackerStates ?? this.trackerStates,
      readChapterKeys: readChapterKeys ?? this.readChapterKeys,
      unreadChapterKeys: unreadChapterKeys ?? this.unreadChapterKeys,
      bookmarkedChapterKeys:
          bookmarkedChapterKeys ?? this.bookmarkedChapterKeys,
      downloadedChapterKeys:
          downloadedChapterKeys ?? this.downloadedChapterKeys,
      chapterReadWatermark: clearChapterReadWatermark
          ? null
          : (chapterReadWatermark ?? this.chapterReadWatermark),
      addedAt: addedAt ?? this.addedAt,
      lastReadAt: clearLastReadAt ? null : (lastReadAt ?? this.lastReadAt),
      latestChapterNumber: latestChapterNumber ?? this.latestChapterNumber,
      unreadCount: unreadCount ?? this.unreadCount,
      customCoverPath: clearCustomCoverPath
          ? null
          : (customCoverPath ?? this.customCoverPath),
      preferredLanguage: clearPreferredLanguage
          ? null
          : (preferredLanguage ?? this.preferredLanguage),
      preferredScanlator: clearPreferredScanlator
          ? null
          : (preferredScanlator ?? this.preferredScanlator),
      stickToScanlator: stickToScanlator ?? this.stickToScanlator,
      matchedSourceId: clearMatchedSource
          ? null
          : (matchedSourceId ?? this.matchedSourceId),
      matchedTitle: clearMatchedSource || clearMatchedTitle
          ? null
          : (matchedTitle ?? this.matchedTitle),
      matchedUrl: clearMatchedSource || clearMatchedUrl
          ? null
          : (matchedUrl ?? this.matchedUrl),
      matchedSlug: clearMatchedSource || clearMatchedSlug
          ? null
          : (matchedSlug ?? this.matchedSlug),
      perSeriesReaderSettings: clearPerSeriesReaderSettings
          ? null
          : (perSeriesReaderSettings ?? this.perSeriesReaderSettings),
      lastPageChapterKey: clearLastPageProgress
          ? null
          : (lastPageChapterKey ?? this.lastPageChapterKey),
      lastPageChapterNumber: clearLastPageProgress
          ? null
          : (lastPageChapterNumber ?? this.lastPageChapterNumber),
      lastPageIndex: clearLastPageProgress
          ? null
          : (lastPageIndex ?? this.lastPageIndex),
      lastPageTotal: clearLastPageProgress
          ? null
          : (lastPageTotal ?? this.lastPageTotal),
      lastPageSourceId: clearLastPageProgress
          ? null
          : (lastPageSourceId ?? this.lastPageSourceId),
      lastPageLanguage: clearLastPageProgress
          ? null
          : (lastPageLanguage ?? this.lastPageLanguage),
      lastPageScanlator: clearLastPageProgress
          ? null
          : (lastPageScanlator ?? this.lastPageScanlator),
    );
  }
}

/// Unified alias representing a saved title in the user's Stack.
/// Saving a title IS tracking it — one single source of truth on device.
typedef StackEntry = TrackedEntry;
