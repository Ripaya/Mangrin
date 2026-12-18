import 'media_item.dart';
import 'publishing_status.dart';

/// Meaningful AniList metadata change detected for a tracked title.
/// Never records obvious local app actions (e.g. chapter increments or stack adds).
class MediaUpdateEvent {
  const MediaUpdateEvent({
    required this.mediaId,
    required this.message,
    required this.detectedAt,
  });

  final String mediaId;
  final String message;
  final DateTime detectedAt;

  factory MediaUpdateEvent.fromJson(Map<String, dynamic> json) {
    return MediaUpdateEvent(
      mediaId: json['mediaId'] as String? ?? '',
      message: json['message'] as String? ?? '',
      detectedAt: DateTime.tryParse(json['detectedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'message': message,
        'detectedAt': detectedAt.toIso8601String(),
      };

  /// Computes meaningful AniList metadata changes between [previous] and [latest].
  static List<MediaUpdateEvent> diff(
    MediaItem previous,
    MediaItem latest, {
    DateTime? now,
  }) {
    if (previous.id != latest.id) return const [];
    final timestamp = now ?? DateTime.now();
    final events = <MediaUpdateEvent>[];

    // 1. Publishing status transitions (e.g. Hiatus -> Releasing, Releasing -> Finished).
    if (previous.publishingStatus != latest.publishingStatus &&
        latest.publishingStatus != PublishingStatus.unknown) {
      final msg = switch (latest.publishingStatus) {
        PublishingStatus.finished => 'Series Completed on AniList',
        PublishingStatus.hiatus => 'Series placed on Hiatus',
        PublishingStatus.releasing =>
          previous.publishingStatus == PublishingStatus.hiatus
              ? 'Series Resumed Releasing'
              : 'Serialization Started: Now Releasing',
        PublishingStatus.upcoming => 'Status updated: Upcoming',
        PublishingStatus.unknown => '',
      };
      if (msg.isNotEmpty) {
        events.add(
          MediaUpdateEvent(
            mediaId: latest.id,
            message: msg,
            detectedAt: timestamp,
          ),
        );
      }
    }

    // 2. Total chapter count increased or newly confirmed.
    final prevChapters = previous.totalChapters;
    final nextChapters = latest.totalChapters;
    if (nextChapters != null && nextChapters > 0) {
      if (prevChapters == null) {
        events.add(
          MediaUpdateEvent(
            mediaId: latest.id,
            message: 'Total chapters confirmed: $nextChapters Chapters',
            detectedAt: timestamp,
          ),
        );
      } else if (nextChapters > prevChapters) {
        final delta = nextChapters - prevChapters;
        events.add(
          MediaUpdateEvent(
            mediaId: latest.id,
            message:
                'New chapter update: $prevChapters → $nextChapters (+$delta)',
            detectedAt: timestamp,
          ),
        );
      }
    }

    // 3. Format update.
    if (previous.format != latest.format) {
      events.add(
        MediaUpdateEvent(
          mediaId: latest.id,
          message:
              'Format updated: ${previous.format.label} → ${latest.format.label}',
          detectedAt: timestamp,
        ),
      );
    }

    // 4. Official English/primary title update.
    if (previous.title != latest.title && latest.title.trim().isNotEmpty) {
      events.add(
        MediaUpdateEvent(
          mediaId: latest.id,
          message: 'Title updated: ${latest.title}',
          detectedAt: timestamp,
        ),
      );
    }

    return events;
  }
}
