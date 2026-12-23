import '../../core/utils/chapter_utils.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/publishing_status.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'anilist_auth_service.dart';

/// Outcome of a local save + tracker synchronization operation.
class TrackingSyncResult {
  const TrackingSyncResult({this.synced = true, this.error});

  final bool synced;
  final String? error;

  bool get hasError => error != null && error!.isNotEmpty;
}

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

  /// Returns true when the entry belongs to the user's configured default
  /// category (e.g. `Pile`) where external tracking services are disabled.
  static bool isInDefaultUntrackedCategory(
    TrackedEntry entry,
    AppPreferencesRepository? prefs,
  ) {
    final defCat =
        (prefs?.defaultCategory ??
                AppPreferencesRepository.initialDefaultCategory)
            .trim()
            .toLowerCase();
    if (defCat.isEmpty) return false;
    return entry.customTags.any((t) => t.trim().toLowerCase() == defCat);
  }

  static int _statusRank(ReadingStatus status) {
    return switch (status) {
      ReadingStatus.planToRead => 0,
      ReadingStatus.reading => 1,
      ReadingStatus.onHold => 2,
      ReadingStatus.dropped => 2,
      ReadingStatus.completed => 3,
    };
  }

  static ReadingStatus _highestStatus(ReadingStatus a, ReadingStatus b) {
    return _statusRank(b) > _statusRank(a) ? b : a;
  }

  static TrackerServiceState _stateFromLocal(TrackedEntry entry) {
    return TrackerServiceState(
      service: 'AniList',
      status: entry.status,
      chaptersRead: entry.chaptersRead,
      rating: entry.rating,
      rereads: entry.rereads,
      startDate: entry.startDate,
      endDate: entry.endDate,
      notes: entry.notes,
      isHidden: entry.isHidden,
    );
  }

  static TrackedEntry _withLocalFromState(
    TrackedEntry entry,
    TrackerServiceState state,
  ) {
    return entry.copyWith(
      status: state.status,
      chaptersRead: state.chaptersRead,
      rating: state.rating,
      clearRating: state.rating == null,
      rereads: state.rereads,
      startDate: state.startDate,
      clearStartDate: state.startDate == null,
      endDate: state.endDate,
      clearEndDate: state.endDate == null,
      notes: state.notes,
      isHidden: state.isHidden,
    );
  }

  static TrackedEntry _applyAutoComplete(
    TrackedEntry entry,
    AppPreferencesRepository? prefs,
  ) {
    if (prefs != null && !prefs.autoCompleteOnFinish) return entry;
    final total = entry.media.totalChapters;
    if (total == null || total <= 0) return entry;
    if (entry.chaptersRead + 1e-9 < total) return entry;
    if (entry.media.publishingStatus != PublishingStatus.finished) {
      return entry;
    }
    if (entry.status == ReadingStatus.completed) return entry;
    return entry.copyWith(
      status: ReadingStatus.completed,
      endDate: entry.endDate ?? DateTime.now(),
    );
  }

  static TrackedEntry _reconcileAutoHighest(
    TrackedEntry local,
    TrackerServiceState remote,
  ) {
    final chapters = remote.chaptersRead > local.chaptersRead
        ? remote.chaptersRead
        : local.chaptersRead;
    final rereads = remote.rereads > local.rereads
        ? remote.rereads
        : local.rereads;
    final status = _highestStatus(local.status, remote.status);
    final startDate = local.startDate ?? remote.startDate;
    final endDate = local.endDate ?? remote.endDate;
    final rating = local.rating ?? remote.rating;
    final notes = local.notes.trim().isNotEmpty ? local.notes : remote.notes;
    return local.copyWith(
      status: status,
      chaptersRead: chapters,
      rereads: rereads,
      startDate: startDate,
      clearStartDate: startDate == null,
      endDate: endDate,
      clearEndDate: endDate == null,
      rating: rating,
      clearRating: rating == null,
      notes: notes,
    );
  }

  static TrackedEntry _reconcileRemote(
    TrackedEntry local,
    TrackerServiceState remote,
  ) {
    return local.copyWith(
      status: remote.status,
      chaptersRead: remote.chaptersRead,
      rereads: remote.rereads,
      startDate: remote.startDate,
      clearStartDate: remote.startDate == null,
      endDate: remote.endDate,
      clearEndDate: remote.endDate == null,
      rating: remote.rating,
      clearRating: remote.rating == null,
      notes: remote.notes,
      isHidden: remote.isHidden,
    );
  }

  static Future<TrackingSyncResult> _pushToAniList({
    required int anilistMediaId,
    required AniListAuthService auth,
    required ReadingStatus status,
    required double chaptersRead,
    double? rating,
    required int rereads,
    DateTime? startDate,
    DateTime? endDate,
    required String notes,
    required bool isHidden,
  }) async {
    try {
      final ok = await auth.saveMediaListEntry(
        anilistMediaId: anilistMediaId,
        status: status,
        progress: chaptersRead,
        score: rating,
        repeat: rereads,
        startedAt: startDate,
        completedAt: endDate,
        notes: notes,
        hiddenFromStatusLists: isHidden,
      );
      if (!ok) {
        return TrackingSyncResult(
          synced: false,
          error: auth.lastError ?? 'AniList sync failed.',
        );
      }
      return const TrackingSyncResult();
    } catch (e) {
      return TrackingSyncResult(
        synced: false,
        error: friendlyErrorMessage(
          e,
          fallback: 'AniList sync failed. Check your connection and try again.',
        ),
      );
    }
  }

  /// Saves an edited [TrackedEntry] according to [prefs.trackingMode] and
  /// pushes updates to AniList when applicable.
  ///
  /// In Specific Tracking mode only [targetService] owns the edit; other
  /// isolated services remain untouched, while services listed in
  /// [AppPreferencesRepository.specificExceptions] mirror the edited target.
  static Future<TrackingSyncResult> saveAndSyncEntry({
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

    // Entries in the configured default category (e.g. "Pile") are stored
    // strictly locally and never synced to external tracking services.
    if (targetService != 'AniList' &&
        isInDefaultUntrackedCategory(entry, prefs)) {
      await library.upsertEntry(entry);
      return const TrackingSyncResult(synced: true);
    }

    if (mode == TrackingMode.specific) {
      if (targetService == 'AniList') {
        final intendedState =
            entry.trackerStates['AniList'] ?? _stateFromLocal(entry);
        var next = entry.copyWith(
          trackerStates: {...entry.trackerStates, 'AniList': intendedState},
        );
        // Only mirror into Local when Local is marked as an exception service.
        if (exceptions.contains('Local')) {
          next = _withLocalFromState(next, intendedState);
        }
        await library.upsertEntry(next);

        if (!aniConnected || anilistId == null) {
          return const TrackingSyncResult(
            synced: false,
            error: 'Not signed in to AniList.',
          );
        }
        final result = await _pushToAniList(
          anilistMediaId: anilistId,
          auth: anilistAuth,
          status: intendedState.status,
          chaptersRead: intendedState.chaptersRead,
          rating: intendedState.rating,
          rereads: intendedState.rereads,
          startDate: intendedState.startDate,
          endDate: intendedState.endDate,
          notes: intendedState.notes,
          isHidden: intendedState.isHidden,
        );
        if (result.synced) {
          final saved = library.entryFor(entry.id) ?? next;
          await library.upsertEntry(
            saved.copyWith(
              trackerStates: {...saved.trackerStates, 'AniList': intendedState},
            ),
          );
        }
        return result;
      }

      // Local (or any non-AniList target): persist local fields only, keeping
      // trackerStates (including isolated AniList state) intact.
      await library.upsertEntry(entry);

      if (aniConnected && anilistId != null && exceptions.contains('AniList')) {
        final result = await _pushToAniList(
          anilistMediaId: anilistId,
          auth: anilistAuth,
          status: entry.status,
          chaptersRead: entry.chaptersRead,
          rating: entry.rating,
          rereads: entry.rereads,
          startDate: entry.startDate,
          endDate: entry.endDate,
          notes: entry.notes,
          isHidden: entry.isHidden,
        );
        if (result.synced) {
          final latest = library.entryFor(entry.id) ?? entry;
          final localState = TrackerServiceState(
            service: 'AniList',
            status: latest.status,
            chaptersRead: latest.chaptersRead,
            rating: latest.rating,
            rereads: latest.rereads,
            startDate: latest.startDate,
            endDate: latest.endDate,
            notes: latest.notes,
            isHidden: latest.isHidden,
          );
          await library.upsertEntry(
            latest.copyWith(
              trackerStates: {...latest.trackerStates, 'AniList': localState},
            ),
          );
        }
        return result;
      }
      return const TrackingSyncResult();
    }

    // Global Tracking mode: reconcile Local + every connected service.
    var resolved = _applyAutoComplete(entry, prefs);
    TrackingSyncResult result = const TrackingSyncResult();
    TrackerServiceState? remoteState;

    if (aniConnected && anilistId != null) {
      try {
        remoteState = await anilistAuth.fetchMediaListEntry(anilistId);
      } catch (e) {
        result = TrackingSyncResult(
          synced: false,
          error: friendlyErrorMessage(
            e,
            fallback:
                'AniList sync failed. Check your connection and try again.',
          ),
        );
      }
    }

    if (remoteState != null) {
      final strategy =
          prefs?.globalStrategy ?? GlobalUpdateStrategy.autoHighest;
      if (strategy == GlobalUpdateStrategy.priority &&
          prefs?.priorityTrackingSource == 'AniList') {
        resolved = _reconcileRemote(resolved, remoteState);
      } else if (strategy == GlobalUpdateStrategy.autoHighest) {
        resolved = _reconcileAutoHighest(resolved, remoteState);
      }
      resolved = _applyAutoComplete(resolved, prefs);
    }

    if (aniConnected && anilistId != null) {
      final pushResult = await _pushToAniList(
        anilistMediaId: anilistId,
        auth: anilistAuth,
        status: resolved.status,
        chaptersRead: resolved.chaptersRead,
        rating: resolved.rating,
        rereads: resolved.rereads,
        startDate: resolved.startDate,
        endDate: resolved.endDate,
        notes: resolved.notes,
        isHidden: resolved.isHidden,
      );
      if (!pushResult.synced) {
        result = TrackingSyncResult(
          synced: false,
          error: pushResult.error ?? result.error,
        );
      } else if (!result.hasError) {
        final syncedState = _stateFromLocal(resolved);
        resolved = resolved.copyWith(
          trackerStates: {...resolved.trackerStates, 'AniList': syncedState},
        );
      }
    }

    final latest = library.entryFor(entry.id);
    if (latest != null && latest.updatedAt != entry.updatedAt) {
      resolved = resolved.copyWith(
        readChapterKeys: latest.readChapterKeys != entry.readChapterKeys
            ? {...resolved.readChapterKeys, ...latest.readChapterKeys}
            : resolved.readChapterKeys,
        unreadChapterKeys: latest.unreadChapterKeys != entry.unreadChapterKeys
            ? latest.unreadChapterKeys
            : resolved.unreadChapterKeys,
        downloadedChapterKeys: latest.downloadedChapterKeys,
        bookmarkedChapterKeys: latest.bookmarkedChapterKeys,
        preferredLanguage: latest.preferredLanguage,
        preferredScanlator: latest.preferredScanlator,
        stickToScanlator: latest.stickToScanlator,
        matchedSourceId: latest.matchedSourceId,
        matchedUrl: latest.matchedUrl,
        matchedTitle: latest.matchedTitle,
        matchedSlug: latest.matchedSlug,
        perSeriesReaderSettings: latest.perSeriesReaderSettings,
      );
    }
    await library.upsertEntry(resolved);
    return result;
  }

  /// Records reader progress for a tracked or controlled entry and syncs it
  /// according to the active tracking mode. Non-Stack entries record exact
  /// local chapter read keys without pushing to AniList or polluting Stack.
  ///
  /// [chapterKey] identifies the chapter just opened so read/unread bookkeeping
  /// stays in sync with numeric progress. Decimal progress is preserved locally
  /// while AniList receives its floored integer chapter count.
  ///
  /// Crucially, `chapterReadWatermark` is only advanced when the read is
  /// contiguous (or the entry previously had no gap) so jumping from chapter 0
  /// straight to chapter 10 does NOT falsely mark chapters 1–9 as read!
  static Future<TrackingSyncResult> syncReadingProgress({
    required String mediaId,
    required double chaptersRead,
    String? chapterKey,
    bool syncDuplicateNumbers = true,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
  }) async {
    if (!chaptersRead.isFinite || chaptersRead < 0) {
      return const TrackingSyncResult();
    }
    // Incognito Mode pauses progress, lastReadAt, and external AniList sync.
    if (prefs?.incognitoMode == true) {
      return const TrackingSyncResult();
    }
    final existing = library.stateFor(mediaId);
    if (existing == null) return const TrackingSyncResult();

    final progressed = chaptersRead > existing.chaptersRead + 1e-9;
    final key = chapterKey?.trim();
    final hasKey = key != null && key.isNotEmpty;
    final numKey = syncDuplicateNumbers
        ? canonicalNumberKey(chaptersRead)
        : null;
    final marksNewReadKey =
        (hasKey &&
            (!existing.readChapterKeys.contains(key) ||
                existing.unreadChapterKeys.contains(key))) ||
        (numKey != null &&
            (!existing.readChapterKeys.contains(numKey) ||
                existing.unreadChapterKeys.contains(numKey)));
    final promotesStatus =
        existing.inStack &&
        existing.status == ReadingStatus.planToRead &&
        chaptersRead > 0;

    if (!progressed && !marksNewReadKey && !promotesStatus) {
      return const TrackingSyncResult();
    }

    final readKeys = {...existing.readChapterKeys};
    final unreadKeys = {...existing.unreadChapterKeys};
    if (hasKey) {
      readKeys.add(key);
      unreadKeys.remove(key);
    }
    if (numKey != null) {
      readKeys.add(numKey);
      unreadKeys.remove(numKey);
    }

    // Advance watermark strictly when contiguous (e.g. from 0->1 or 5->6)
    // or on decimal continuation within the same integer chapter (1.0->1.5).
    final prevWatermark =
        existing.chapterReadWatermark ?? existing.chaptersRead;
    final nextWatermark =
        chaptersRead > prevWatermark &&
            chaptersRead <= prevWatermark + 1.0 + 1e-9
        ? chaptersRead
        : prevWatermark;

    final updated = existing.copyWith(
      chaptersRead: progressed ? chaptersRead : existing.chaptersRead,
      chapterReadWatermark: nextWatermark,
      status: promotesStatus ? ReadingStatus.reading : existing.status,
      readChapterKeys: readKeys,
      unreadChapterKeys: unreadKeys,
      lastReadAt: DateTime.now(),
    );

    // Non-Stack entries stay strictly local and never sync to AniList.
    if (!existing.inStack) {
      await library.upsertControlState(updated);
      return const TrackingSyncResult();
    }

    if (!progressed && !promotesStatus) {
      await library.upsertEntry(updated);
      return const TrackingSyncResult();
    }
    return saveAndSyncEntry(
      entry: updated,
      library: library,
      prefs: prefs,
      anilistAuth: anilistAuth,
      targetService: 'Local',
    );
  }

  /// Removes an entry locally and keeps local state consistent.
  static Future<void> removeEntry({
    required TrackedEntry entry,
    required LibraryRepository library,
  }) async {
    await library.removeEntry(entry.id);
  }
}
