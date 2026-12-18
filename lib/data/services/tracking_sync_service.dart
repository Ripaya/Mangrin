import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'anilist_auth_service.dart';

/// Coordinates Global vs Specific tracking synchronization between Local Stack
/// and connected external services (e.g. AniList).
class TrackingSyncService {
  const TrackingSyncService._();

  static int? parseAniListMediaId(String mediaId) {
    if (mediaId.startsWith('anilist:')) {
      return int.tryParse(mediaId.substring('anilist:'.length));
    }
    return int.tryParse(mediaId);
  }

  /// Saves an edited [TrackedEntry] according to [prefs.trackingMode] and
  /// pushes updates to AniList when applicable.
  static Future<void> saveAndSyncEntry({
    required TrackedEntry entry,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
    String targetService = 'Local',
  }) async {
    final mode = prefs?.trackingMode ?? TrackingMode.global;
    final exceptions = prefs?.specificExceptions ?? const <String>{};
    final anilistId = parseAniListMediaId(entry.id);
    final aniConnected = anilistAuth != null && anilistAuth.isLoggedIn;

    if (mode == TrackingMode.global) {
      // Global mode: reconcile highest or priority, update Local + all connected services.
      var resolved = entry;
      if (aniConnected && anilistId != null) {
        final remote = await anilistAuth.fetchMediaListEntry(anilistId);
        if (remote != null &&
            prefs?.globalStrategy == GlobalUpdateStrategy.autoHighest) {
          final highestChapters = remote.chaptersRead > entry.chaptersRead
              ? remote.chaptersRead
              : entry.chaptersRead;
          final highestRereads =
              remote.rereads > entry.rereads ? remote.rereads : entry.rereads;
          resolved = entry.copyWith(
            chaptersRead: highestChapters,
            rereads: highestRereads,
            startDate: entry.startDate ?? remote.startDate,
            endDate: entry.endDate ?? remote.endDate,
            rating: entry.rating ?? remote.rating,
          );
        } else if (remote != null &&
            prefs?.globalStrategy == GlobalUpdateStrategy.priority &&
            prefs?.priorityTrackingSource == 'AniList') {
          resolved = entry.copyWith(
            status: remote.status,
            chaptersRead: remote.chaptersRead,
            rereads: remote.rereads,
            startDate: remote.startDate,
            endDate: remote.endDate,
            rating: remote.rating,
            notes: remote.notes.isNotEmpty ? remote.notes : entry.notes,
          );
        }

        await anilistAuth.saveMediaListEntry(
          anilistMediaId: anilistId,
          status: resolved.status,
          progress: resolved.chaptersRead,
          score: resolved.rating,
          repeat: resolved.rereads,
          startedAt: resolved.startDate,
          completedAt: resolved.endDate,
          notes: resolved.notes,
          hiddenFromStatusLists: resolved.isHidden,
        );
      }
      await library.upsertEntry(resolved);
      return;
    }

    // Specific Tracking mode: isolated update to targetService, plus auto-sync exceptions.
    await library.upsertEntry(entry);
    if (aniConnected && anilistId != null) {
      final aniState = entry.trackerStates['AniList'];
      if (targetService == 'AniList' && aniState != null) {
        await anilistAuth.saveMediaListEntry(
          anilistMediaId: anilistId,
          status: aniState.status,
          progress: aniState.chaptersRead,
          score: aniState.rating,
          repeat: aniState.rereads,
          startedAt: aniState.startDate,
          completedAt: aniState.endDate,
          notes: aniState.notes,
          hiddenFromStatusLists: aniState.isHidden,
        );
      } else if (exceptions.contains('AniList')) {
        await anilistAuth.saveMediaListEntry(
          anilistMediaId: anilistId,
          status: entry.status,
          progress: entry.chaptersRead,
          score: entry.rating,
          repeat: entry.rereads,
          startedAt: entry.startDate,
          completedAt: entry.endDate,
          notes: entry.notes,
          hiddenFromStatusLists: entry.isHidden,
        );
      }
    }
  }
}
