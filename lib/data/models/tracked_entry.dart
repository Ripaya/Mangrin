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
  });

  final String service;
  final ReadingStatus status;
  final int chaptersRead;
  final double? rating;
  final int rereads;
  final DateTime? startDate;
  final DateTime? endDate;
  final String notes;
  final bool isHidden;

  factory TrackerServiceState.fromJson(Map<String, dynamic> json) {
    return TrackerServiceState(
      service: json['service'] as String? ?? 'Local',
      status: ReadingStatus.fromKey(json['status'] as String?),
      chaptersRead: json['chaptersRead'] as int? ?? 0,
      rating: (json['rating'] as num?)?.toDouble(),
      rereads: json['rereads'] as int? ?? 0,
      startDate: DateTime.tryParse(json['startDate'] as String? ?? ''),
      endDate: DateTime.tryParse(json['endDate'] as String? ?? ''),
      notes: json['notes'] as String? ?? '',
      isHidden: json['isHidden'] as bool? ?? false,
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
    };
  }

  TrackerServiceState copyWith({
    ReadingStatus? status,
    int? chaptersRead,
    double? rating,
    bool clearRating = false,
    int? rereads,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    String? notes,
    bool? isHidden,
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
    this.rating,
    this.notes = '',
    this.customTags = const [],
    this.rereads = 0,
    this.startDate,
    this.endDate,
    this.isHidden = false,
    this.sourceExtensionId,
    this.trackerStates = const {},
  });

  final MediaItem media;
  final ReadingStatus status;
  final int chaptersRead;
  final DateTime updatedAt;
  final double? rating;
  final String notes;
  final List<String> customTags;
  final int rereads;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isHidden;
  final String? sourceExtensionId;
  final Map<String, TrackerServiceState> trackerStates;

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
      if (entry.value is Map<String, dynamic>) {
        trackers[entry.key] = TrackerServiceState.fromJson(
          entry.value as Map<String, dynamic>,
        );
      }
    }

    return TrackedEntry(
      media: MediaItem.fromJson(json['media'] as Map<String, dynamic>),
      status: ReadingStatus.fromKey(json['status'] as String?),
      chaptersRead: json['chaptersRead'] as int? ?? 0,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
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
      trackerStates: trackers,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'media': media.toJson(),
      'status': status.name,
      'chaptersRead': chaptersRead,
      'updatedAt': updatedAt.toIso8601String(),
      'rating': rating,
      'notes': notes,
      'customTags': customTags,
      'rereads': rereads,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'isHidden': isHidden,
      'sourceExtensionId': sourceExtensionId,
      'trackerStates': {
        for (final entry in trackerStates.entries)
          entry.key: entry.value.toJson(),
      },
    };
  }

  TrackedEntry copyWith({
    MediaItem? media,
    ReadingStatus? status,
    int? chaptersRead,
    DateTime? updatedAt,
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
    Map<String, TrackerServiceState>? trackerStates,
  }) {
    return TrackedEntry(
      media: media ?? this.media,
      status: status ?? this.status,
      chaptersRead: chaptersRead ?? this.chaptersRead,
      updatedAt: updatedAt ?? this.updatedAt,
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
      trackerStates: trackerStates ?? this.trackerStates,
    );
  }
}
