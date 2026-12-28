import 'dart:async';

import '../../core/utils/chapter_utils.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/publishing_status.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'anilist_auth_service.dart';

/// Outcome of a local save + optional external service synchronization.
class TrackingSyncResult {
  const TrackingSyncResult({this.synced = true, this.error});

  final bool synced;
  final String? error;

  bool get hasError => error != null && error!.isNotEmpty;
}

/// Coordinates Local tracking persistence and per-title opt-in sync to
/// connected services (currently AniList).
///
/// Local state is always saved first on-device. AniList is updated **only**
/// when the entry has `anilistTrackingEnabled == true` (or the caller passes
/// `syncAniList: true`), the user is signed in to AniList, and the media has
/// a valid AniList ID.
class TrackingSyncService {
  const TrackingSyncService._();

  static final Map<String, Future<void>> _perMediaQueue = {};

  /// Serializes async read/sync mutations per [mediaId] so rapid chapter turns
  /// and manual saves cannot race each other across network requests.
  static Future<T> _runSerialized<T>(
    String mediaId,
    Future<T> Function() action,
  ) {
    final prev = _perMediaQueue[mediaId] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    _perMediaQueue[mediaId] = next;
    next.whenComplete(() {
      if (identical(_perMediaQueue[mediaId], next)) {
        _perMediaQueue.remove(mediaId);
      }
    });
    return completer.future;
  }

  static ({Set<String> read, Set<String> unread}) _mergeKeySets({
    required Set<String> baseRead,
    required Set<String> baseUnread,
    required Set<String> editedRead,
    required Set<String> editedUnread,
    required Set<String> latestRead,
    required Set<String> latestUnread,
  }) {
    final addedRead = editedRead.difference(baseRead);
    final removedRead = baseRead.difference(editedRead);
    final addedUnread = editedUnread.difference(baseUnread);
    final removedUnread = baseUnread.difference(editedUnread);

    final mergedRead = {...latestRead}
      ..removeAll(removedRead)
      ..addAll(addedRead);
    final mergedUnread = {...latestUnread}
      ..removeAll(removedUnread)
      ..addAll(addedUnread);

    // Explicit latest edits win over conflicting keys from the older snapshot.
    mergedRead.removeAll(addedUnread);
    mergedUnread.removeAll(addedRead);
    return (read: mergedRead, unread: mergedUnread);
  }

  static int? parseAniListMediaId(String mediaId) {
    if (mediaId.startsWith('anilist:')) {
      return int.tryParse(mediaId.substring('anilist:'.length));
    }
    return int.tryParse(mediaId);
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

  static TrackerServiceState _stateFromLocal(
    TrackedEntry entry, {
    List<String>? customLists,
  }) {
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
      customLists:
          customLists ?? entry.trackerStates['AniList']?.customLists ?? const [],
    );
  }

  static DateTime _todayDate() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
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
      endDate: entry.endDate ?? _todayDate(),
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
    List<String>? customLists,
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
        customLists: customLists,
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

  /// Saves [entry] locally and pushes the exact local state (plus optional
  /// [customListsOverride]) to AniList when tracking is enabled for this title.
  static Future<TrackingSyncResult> saveAndSyncEntry({
    required TrackedEntry entry,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
    bool? syncAniList,
    List<String>? customListsOverride,
  }) {
    return _runSerialized(
      entry.id,
      () => _saveAndSyncEntryLocked(
        entry: entry,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        syncAniList: syncAniList,
        customListsOverride: customListsOverride,
      ),
    );
  }

  static Future<TrackingSyncResult> _saveAndSyncEntryLocked({
    required TrackedEntry entry,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
    bool? syncAniList,
    List<String>? customListsOverride,
  }) async {
    var resolved = _applyAutoComplete(entry, prefs);
    final shouldSync = syncAniList ?? resolved.anilistTrackingEnabled;
    final anilistId = parseAniListMediaId(resolved.id);
    final aniConnected = anilistAuth != null && anilistAuth.isLoggedIn;
    TrackingSyncResult result = const TrackingSyncResult(synced: true);

    if (shouldSync) {
      if (!aniConnected) {
        result = const TrackingSyncResult(
          synced: false,
          error: 'Not signed in to AniList.',
        );
      } else if (anilistId != null) {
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
          customLists: customListsOverride,
        );
        if (!pushResult.synced) {
          result = pushResult;
        } else {
          final syncedState = _stateFromLocal(
            resolved,
            customLists: customListsOverride,
          );
          resolved = resolved.copyWith(
            trackerStates: {...resolved.trackerStates, 'AniList': syncedState},
          );
        }
      }
    }

    final latest = library.stateFor(entry.id);
    if (latest != null && latest.updatedAt != entry.updatedAt) {
      final latestAhead = latest.chaptersRead > resolved.chaptersRead;
      final mergedChaptersRead = latestAhead
          ? latest.chaptersRead
          : resolved.chaptersRead;
      final keys = _mergeKeySets(
        baseRead: entry.readChapterKeys,
        baseUnread: entry.unreadChapterKeys,
        editedRead: resolved.readChapterKeys,
        editedUnread: resolved.unreadChapterKeys,
        latestRead: latest.readChapterKeys,
        latestUnread: latest.unreadChapterKeys,
      );
      var mergedWatermark = resolved.chapterReadWatermark ?? 0;
      final latestWatermark = latest.chapterReadWatermark ?? 0;
      if (latestWatermark > mergedWatermark) {
        mergedWatermark = latestWatermark;
      }
      mergedWatermark = advanceChapterReadWatermark(
        currentWatermark: mergedWatermark,
        chaptersRead: mergedChaptersRead,
        readKeys: keys.read,
        unreadKeys: keys.unread,
      );
      final latestReadAt = latest.lastReadAt;
      final resolvedReadAt = resolved.lastReadAt;
      final mergedReadAt = latestReadAt != null &&
              (resolvedReadAt == null || latestReadAt.isAfter(resolvedReadAt))
          ? latestReadAt
          : resolvedReadAt;
      resolved = resolved.copyWith(
        status: latestAhead
            ? _highestStatus(resolved.status, latest.status)
            : resolved.status,
        chaptersRead: mergedChaptersRead,
        chapterReadWatermark:
            mergedWatermark > 0 ? mergedWatermark : resolved.chapterReadWatermark,
        readChapterKeys: keys.read,
        unreadChapterKeys: keys.unread,
        lastReadAt: mergedReadAt,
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

    if (resolved.inStack) {
      await library.upsertEntry(resolved);
    } else {
      await library.upsertControlState(resolved);
    }
    return result;
  }

  /// Promotes a saved title from `Plan to Read` to `Reading` as soon as the
  /// user starts reading a chapter (setting `startDate` when unset).
  ///
  /// Unsaved titles (`inStack == false`) are never added to Stack here; they
  /// continue to record progress quietly in `HistoryService`.
  static Future<TrackingSyncResult> markReadingStarted({
    required String mediaId,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
  }) {
    if (prefs?.incognitoMode == true) {
      return Future.value(const TrackingSyncResult());
    }
    return _runSerialized(mediaId, () async {
      final existing = library.entryFor(mediaId);
      if (existing == null || existing.status != ReadingStatus.planToRead) {
        return const TrackingSyncResult();
      }
      final updated = existing.copyWith(
        status: ReadingStatus.reading,
        startDate: existing.startDate ?? _todayDate(),
        lastReadAt: DateTime.now(),
      );
      await library.upsertEntry(updated);
      if (!updated.anilistTrackingEnabled || anilistAuth?.isLoggedIn != true) {
        return const TrackingSyncResult();
      }
      return _saveAndSyncEntryLocked(
        entry: updated,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        syncAniList: true,
        customListsOverride: null,
      );
    });
  }

  /// Records finished-chapter reading progress locally and syncs to AniList
  /// only when the entry has `anilistTrackingEnabled == true`.
  ///
  /// [chapterKey] identifies the chapter just finished so read/unread
  /// bookkeeping stays in sync with numeric progress. Decimal progress is
  /// preserved locally while AniList receives its floored integer count.
  /// Existing AniList custom lists are left untouched during chapter progress
  /// sync (`customLists: null`).
  static Future<TrackingSyncResult> syncReadingProgress({
    required String mediaId,
    required double chaptersRead,
    String? chapterKey,
    bool syncDuplicateNumbers = true,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
  }) {
    if (!chaptersRead.isFinite || chaptersRead < 0) {
      return Future.value(const TrackingSyncResult());
    }
    // Incognito Mode pauses progress, lastReadAt, and external AniList sync.
    if (prefs?.incognitoMode == true) {
      return Future.value(const TrackingSyncResult());
    }
    return _runSerialized(mediaId, () async {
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

      final effectiveProgress =
          progressed ? chaptersRead : existing.chaptersRead;
      final prevWatermark = existing.chapterReadWatermark ?? 0.0;
      final nextWatermark = advanceChapterReadWatermark(
        currentWatermark: prevWatermark,
        chaptersRead: effectiveProgress,
        readKeys: readKeys,
        unreadKeys: unreadKeys,
      );
      final watermarkChanged =
          nextWatermark > (existing.chapterReadWatermark ?? 0) + 1e-9 ||
          (existing.chapterReadWatermark == null && nextWatermark > 0);
      final setsStartDate =
          existing.startDate == null &&
          chaptersRead > 0 &&
          (progressed ||
              promotesStatus ||
              existing.status == ReadingStatus.reading);
      final canAutoComplete =
          existing.inStack &&
          (prefs?.autoCompleteOnFinish ?? true) &&
          existing.status != ReadingStatus.completed &&
          existing.media.totalChapters != null &&
          existing.media.totalChapters! > 0 &&
          effectiveProgress + 1e-9 >= existing.media.totalChapters! &&
          existing.media.publishingStatus == PublishingStatus.finished;

      if (!progressed &&
          !marksNewReadKey &&
          !promotesStatus &&
          !watermarkChanged &&
          !setsStartDate &&
          !canAutoComplete) {
        return const TrackingSyncResult();
      }

      var updated = existing.copyWith(
        chaptersRead: effectiveProgress,
        chapterReadWatermark: nextWatermark,
        status: promotesStatus ? ReadingStatus.reading : existing.status,
        startDate: setsStartDate ? _todayDate() : existing.startDate,
        readChapterKeys: readKeys,
        unreadChapterKeys: unreadKeys,
        lastReadAt: DateTime.now(),
      );
      // Apply auto-complete to saved local-only titles too (not just AniList).
      if (updated.inStack) {
        updated = _applyAutoComplete(updated, prefs);
      }
      final statusChanged = updated.status != existing.status;

      // Keep local-only entries and non-progress key changes completely offline.
      if (!updated.anilistTrackingEnabled || (!progressed && !statusChanged)) {
        if (updated.inStack) {
          await library.upsertEntry(updated);
        } else {
          await library.upsertControlState(updated);
        }
        return const TrackingSyncResult();
      }

      return _saveAndSyncEntryLocked(
        entry: updated,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        syncAniList: true,
        customListsOverride: null,
      );
    });
  }

  /// Deletes [mediaId] from the signed-in user's AniList manga list and, when
  /// [clearLocalTrackingFlag] is `true` and deletion succeeds, clears the local
  /// `anilistTrackingEnabled` flag and `'AniList'` tracker snapshot while
  /// keeping the local Stack entry untouched.
  static Future<TrackingSyncResult> deleteFromAniList({
    required String mediaId,
    required LibraryRepository library,
    required AniListAuthService? anilistAuth,
    bool clearLocalTrackingFlag = true,
  }) {
    return _runSerialized(mediaId, () async {
      final anilistId = parseAniListMediaId(mediaId);
      if (anilistAuth == null || !anilistAuth.isLoggedIn) {
        return const TrackingSyncResult(
          synced: false,
          error: 'Not signed in to AniList.',
        );
      }
      if (anilistId == null) {
        return const TrackingSyncResult(
          synced: false,
          error: 'Title has no AniList ID.',
        );
      }
      try {
        final ok = await anilistAuth.deleteMediaListEntry(anilistId);
        if (!ok) {
          return TrackingSyncResult(
            synced: false,
            error: anilistAuth.lastError ?? 'Could not remove from AniList.',
          );
        }
        if (clearLocalTrackingFlag) {
          final existing = library.stateFor(mediaId);
          if (existing != null) {
            final nextTrackers = Map<String, TrackerServiceState>.from(
              existing.trackerStates,
            )..remove('AniList');
            await library.upsertControlState(
              existing.copyWith(
                anilistTrackingEnabled: false,
                trackerStates: nextTrackers,
              ),
            );
          }
        }
        return const TrackingSyncResult(synced: true);
      } catch (e) {
        return TrackingSyncResult(
          synced: false,
          error: friendlyErrorMessage(
            e,
            fallback:
                'Could not remove from AniList. Check your connection and try again.',
          ),
        );
      }
    });
  }

  /// Removes an entry locally and keeps local state consistent.
  static Future<void> removeEntry({
    required TrackedEntry entry,
    required LibraryRepository library,
  }) async {
    await library.removeEntry(entry.id);
  }
}
