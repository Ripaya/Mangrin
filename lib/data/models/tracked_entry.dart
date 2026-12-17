import 'media_item.dart';
import 'reading_status.dart';

/// User's personal reading progress, status, score, and tags for a [MediaItem].
class TrackedEntry {
  const TrackedEntry({
    required this.media,
    required this.status,
    required this.chaptersRead,
    required this.updatedAt,
    this.rating,
    this.notes = '',
    this.customTags = const [],
  });

  final MediaItem media;
  final ReadingStatus status;
  final int chaptersRead;
  final DateTime updatedAt;
  final double? rating;
  final String notes;
  final List<String> customTags;

  String get id => media.id;

  double? get progressFraction {
    final total = media.totalChapters;
    if (total == null || total <= 0) return null;
    return (chaptersRead / total).clamp(0.0, 1.0);
  }

  factory TrackedEntry.fromJson(Map<String, dynamic> json) {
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
  }) {
    return TrackedEntry(
      media: media ?? this.media,
      status: status ?? this.status,
      chaptersRead: chaptersRead ?? this.chaptersRead,
      updatedAt: updatedAt ?? this.updatedAt,
      rating: clearRating ? null : (rating ?? this.rating),
      notes: notes ?? this.notes,
      customTags: customTags ?? this.customTags,
    );
  }
}
