import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/utils/chapter_utils.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/tracking_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

Map<String, dynamic> remoteAniListEntry({
  String status = 'CURRENT',
  int progress = 5,
  num score = 7,
  int repeat = 0,
  String notes = 'remote note',
  bool hidden = false,
  Map<String, dynamic>? startedAt,
  Map<String, dynamic>? completedAt,
}) {
  return {
    'status': status,
    'score': score,
    'progress': progress,
    'repeat': repeat,
    'notes': notes,
    'hiddenFromStatusLists': hidden,
    'startedAt': startedAt ?? {'year': 2024, 'month': 1, 'day': 2},
    'completedAt': completedAt ?? {'year': null, 'month': null, 'day': null},
  };
}

TrackerServiceState aniState({
  ReadingStatus status = ReadingStatus.reading,
  double chaptersRead = 0,
  double? rating,
  int rereads = 0,
  DateTime? startDate,
  DateTime? endDate,
  String notes = '',
  bool isHidden = false,
}) {
  return TrackerServiceState(
    service: 'AniList',
    status: status,
    chaptersRead: chaptersRead,
    rating: rating,
    rereads: rereads,
    startDate: startDate,
    endDate: endDate,
    notes: notes,
    isHidden: isHidden,
  );
}

Future<({LibraryRepository library, AppPreferencesRepository prefs})>
    createRepositories() async {
  final library = LibraryRepository();
  await library.load();
  final prefs = AppPreferencesRepository();
  await prefs.load();
  return (library: library, prefs: prefs);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Global Tracking', () {
    test('auto-highest merges progress, preserves local fields, and pushes',
        () async {
      final server = MockAniListServer(
        remoteEntry: remoteAniListEntry(
          status: 'CURRENT',
          progress: 5,
          score: 7,
          notes: 'remote note',
          startedAt: {'year': 2024, 'month': 1, 'day': 2},
        ),
      );
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 10);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        rating: 8,
        notes: 'local note',
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.listPayloads, hasLength(1));
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'CURRENT');
      expect(variables['progress'], 5);
      expect(variables['scoreRaw'], 80);
      expect(variables['notes'], 'local note');
      expect(
        variables['startedAt'],
        {'year': 2024, 'month': 1, 'day': 2},
      );
      expect(variables['completedAt'], isNull);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 5);
      expect(saved.status, ReadingStatus.reading);
      expect(saved.rating, 8);
      expect(saved.notes, 'local note');
      expect(saved.startDate, DateTime(2024, 1, 2));
      expect(saved.endDate, isNull);
      expect(saved.trackerStates['AniList']?.chaptersRead, 5);
      expect(saved.trackerStates['AniList']?.status, ReadingStatus.reading);
    });

    test('auto-highest remote progress repairs contiguous watermark', () async {
      final server = MockAniListServer(
        remoteEntry: remoteAniListEntry(progress: 5),
      );
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        chapterReadWatermark: 2,
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 5);
      expect(saved.chapterReadWatermark, 5);
      expect(
        isChapterMarkedRead(
          DEpisode(episodeNumber: '3', url: 's/3', name: 'Ch 3'),
          chaptersRead: saved.chaptersRead,
          chapterReadWatermark: saved.chapterReadWatermark,
          readKeys: saved.readChapterKeys,
          unreadKeys: saved.unreadChapterKeys,
        ),
        isTrue,
      );
    });

    test('concurrent reader progress is not regressed by a stale save',
        () async {
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        chapterReadWatermark: 2,
        readChapterKeys: const {'ch:1', 'ch:2'},
      );
      await repos.library.upsertEntry(initial);
      final stale = repos.library.entryFor(media.id)!;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await repos.library.upsertEntry(
        stale.copyWith(
          chaptersRead: 6,
          chapterReadWatermark: 6,
          readChapterKeys: const {'ch:1', 'ch:2', 'ch:6'},
        ),
      );

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: stale.copyWith(notes: 'stale edit'),
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: null,
      );

      expect(result.hasError, isFalse);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 6);
      expect(saved.chapterReadWatermark, 6);
      expect(saved.readChapterKeys, containsAll({'ch:1', 'ch:2', 'ch:6'}));
      expect(saved.notes, 'stale edit');
    });

    test('auto-completes finished titles at total chapters before pushing',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(
        totalChapters: 10,
        publishingStatus: PublishingStatus.finished,
      );
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 10,
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'COMPLETED');
      expect(variables['progress'], 10);
      expect(variables['completedAt'], isNotNull);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.completed);
      expect(saved.endDate, isNotNull);
    });

    test('priority Local overrides remote state on AniList', () async {
      final server = MockAniListServer(
        remoteEntry: remoteAniListEntry(
          status: 'COMPLETED',
          progress: 9,
          score: 9,
          notes: 'remote note',
          completedAt: {'year': 2025, 'month': 5, 'day': 6},
        ),
      );
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setGlobalStrategy(GlobalUpdateStrategy.priority);
      await repos.prefs.setPriorityTrackingSource('Local');
      final media = testMedia(totalChapters: 10);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        rating: 8,
        notes: 'local note',
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.listPayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'CURRENT');
      expect(variables['progress'], 2);
      expect(variables['scoreRaw'], 80);
      expect(variables['notes'], 'local note');
      expect(variables['completedAt'], isNull);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.reading);
      expect(saved.chaptersRead, 2);
      expect(saved.rating, 8);
      expect(saved.notes, 'local note');
    });

    test('priority AniList replaces local fields with remote state', () async {
      final server = MockAniListServer(
        remoteEntry: remoteAniListEntry(
          status: 'COMPLETED',
          progress: 8,
          score: 7.5,
          notes: 'remote note',
          hidden: true,
          startedAt: {'year': 2023, 'month': 3, 'day': 4},
          completedAt: {'year': 2023, 'month': 9, 'day': 10},
        ),
      );
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setGlobalStrategy(GlobalUpdateStrategy.priority);
      await repos.prefs.setPriorityTrackingSource('AniList');
      final media = testMedia(totalChapters: 10);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        rating: 8,
        notes: 'local note',
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'COMPLETED');
      expect(variables['progress'], 8);
      expect(variables['scoreRaw'], 75);
      expect(variables['notes'], 'remote note');
      expect(variables['hiddenFromStatusLists'], isTrue);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.completed);
      expect(saved.chaptersRead, 8);
      expect(saved.rating, 7.5);
      expect(saved.notes, 'remote note');
      expect(saved.isHidden, isTrue);
      expect(saved.startDate, DateTime(2023, 3, 4));
      expect(saved.endDate, DateTime(2023, 9, 10));
    });
  });

  group('Specific Tracking', () {
    test(
        'isolated Local save leaves AniList untouched and makes no network calls',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      final media = testMedia();
      final existingAni = aniState(
        status: ReadingStatus.completed,
        chaptersRead: 7,
        rating: 9,
        notes: 'ani note',
      );
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        trackerStates: {'AniList': existingAni},
      );
      await repos.library.upsertEntry(initial);
      final edited = initial.copyWith(
        status: ReadingStatus.reading,
        chaptersRead: 3,
        notes: 'local edit',
      );

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: edited,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        targetService: 'Local',
      );

      expect(result.hasError, isFalse);
      expect(server.listPayloads, isEmpty);
      expect(server.savePayloads, isEmpty);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 3);
      expect(saved.notes, 'local edit');
      final ani = saved.trackerStates['AniList']!;
      expect(ani.status, ReadingStatus.completed);
      expect(ani.chaptersRead, 7);
      expect(ani.rating, 9);
      expect(ani.notes, 'ani note');
    });

    test('Local edit mirrors to AniList when AniList is an exception service',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      await repos.prefs.toggleSpecificException(
        'AniList',
        availableServices: const ['Local', 'AniList'],
      );
      expect(repos.prefs.specificExceptions, contains('AniList'));
      final media = testMedia();
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 4,
        rating: 8.2,
        notes: 'mirrored',
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        targetService: 'Local',
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['progress'], 4);
      expect(variables['status'], 'CURRENT');
      expect(variables['scoreRaw'], 82);
      expect(variables['notes'], 'mirrored');

      final saved = repos.library.entryFor(media.id)!;
      final ani = saved.trackerStates['AniList']!;
      expect(ani.chaptersRead, 4);
      expect(ani.rating, 8.2);
      expect(ani.notes, 'mirrored');
    });

    test('isolated AniList save pushes tracker state without changing Local',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      final media = testMedia();
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 1,
        notes: 'local note',
        trackerStates: {
          'AniList': aniState(
            status: ReadingStatus.reading,
            chaptersRead: 6,
            rating: 8.5,
            notes: 'ani note',
          ),
        },
      );
      await repos.library.upsertEntry(initial);
      final editedAni = aniState(
        status: ReadingStatus.reading,
        chaptersRead: 7,
        rating: 8.5,
        notes: 'edited ani note',
      );
      final edited = initial.copyWith(
        trackerStates: {'AniList': editedAni},
      );

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: edited,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        targetService: 'AniList',
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['progress'], 7);
      expect(variables['status'], 'CURRENT');
      expect(variables['scoreRaw'], 85);
      expect(variables['notes'], 'edited ani note');

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.planToRead);
      expect(saved.chaptersRead, 1);
      expect(saved.notes, 'local note');
      final ani = saved.trackerStates['AniList']!;
      expect(ani.chaptersRead, 7);
      expect(ani.status, ReadingStatus.reading);
      expect(ani.rating, 8.5);
      expect(ani.notes, 'edited ani note');
    });

    test('AniList edit mirrors to Local when Local is an exception service',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      await repos.prefs.toggleSpecificException(
        'Local',
        availableServices: const ['Local', 'AniList'],
      );
      expect(repos.prefs.specificExceptions, contains('Local'));
      final media = testMedia();
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 1,
        trackerStates: {
          'AniList': aniState(
            status: ReadingStatus.reading,
            chaptersRead: 8,
          ),
        },
      );
      await repos.library.upsertEntry(initial);
      final edited = initial.copyWith(
        trackerStates: {
          'AniList': aniState(
            status: ReadingStatus.reading,
            chaptersRead: 9,
            rating: 8.0,
            notes: 'mirrored ani',
            startDate: DateTime(2025, 1, 1),
          ),
        },
      );

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: edited,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        targetService: 'AniList',
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['progress'], 9);
      expect(variables['scoreRaw'], 80);
      expect(variables['startedAt'], {'year': 2025, 'month': 1, 'day': 1});

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 9);
      expect(saved.status, ReadingStatus.reading);
      expect(saved.rating, 8.0);
      expect(saved.notes, 'mirrored ani');
      expect(saved.startDate, DateTime(2025, 1, 1));
      expect(saved.trackerStates['AniList']?.chaptersRead, 9);
    });

    test('Editing AniList while signed out reports an error locally', () async {
      final server = MockAniListServer();
      final auth = server.createService();
      expect(auth.isLoggedIn, isFalse);
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      final media = testMedia();
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
        trackerStates: {
          'AniList': aniState(
            status: ReadingStatus.reading,
            chaptersRead: 2,
          ),
        },
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: initial,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        targetService: 'AniList',
      );

      expect(result.hasError, isTrue);
      expect(result.error, 'Not signed in to AniList.');
      expect(server.savePayloads, isEmpty);
    });
  });

  group('syncReadingProgress', () {
    test(
        'updates decimal progress, promotes status, marks keys, and floors AniList progress',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 1.5,
        readChapterKeys: const {'ch1'},
        unreadChapterKeys: const {'ch2', 'extra'},
        bookmarkedChapterKeys: const {'ch2'},
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 2.5,
        chapterKey: 'ch2',
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'CURRENT');
      expect(variables['progress'], 2);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 2.5);
      expect(saved.status, ReadingStatus.reading);
      expect(saved.readChapterKeys, containsAll({'ch1', 'ch2'}));
      expect(saved.unreadChapterKeys, {'extra'});
      expect(saved.bookmarkedChapterKeys, {'ch2'});
    });

    test('repairs watermark once gap is closed by later reads', () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 10,
        chapterReadWatermark: 5,
        readChapterKeys: const {'ch:10'},
      );
      await repos.library.upsertEntry(initial);

      for (final n in [6, 7, 8, 9]) {
        await TrackingSyncService.syncReadingProgress(
          mediaId: media.id,
          chaptersRead: n.toDouble(),
          chapterKey: 'ch:$n',
          library: repos.library,
          prefs: repos.prefs,
          anilistAuth: auth,
        );
      }

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 10);
      expect(saved.chapterReadWatermark, 10);
      expect(
        saved.readChapterKeys,
        containsAll({'ch:6', 'ch:7', 'ch:8', 'ch:9', 'ch:10'}),
      );
    });

    test('marking a new read key at unchanged progress stays local', () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2.5,
        readChapterKeys: const {'ch2'},
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 2.5,
        chapterKey: 'ch2.5',
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, isEmpty);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 2.5);
      expect(saved.readChapterKeys, containsAll({'ch2', 'ch2.5'}));
    });

    test('promotes Plan to Read even when numeric progress does not increase',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 2,
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 2,
        chapterKey: 'ch2',
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.reading);
      expect(saved.chaptersRead, 2);
    });

    test('ignores untracked media without touching library or network',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();

      final result = await TrackingSyncService.syncReadingProgress(
        mediaId: 'anilist:999',
        chaptersRead: 3,
        chapterKey: 'ch3',
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(repos.library.entries, isEmpty);
      expect(server.savePayloads, isEmpty);
    });

    test('auto-sets startDate when reading begins with no prior startDate',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 1,
        chapterKey: 'ch:1',
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.reading);
      expect(saved.startDate, isNotNull);
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['startedAt'], isNotNull);
    });

    test('Specific mode auto-completes finished titles and sets endDate',
        () async {
      final repos = await createRepositories();
      await repos.prefs.setTrackingMode(TrackingMode.specific);
      final media = testMedia(
        totalChapters: 12,
        publishingStatus: PublishingStatus.finished,
      );
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 12,
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: initial,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: null,
        targetService: 'Local',
      );

      expect(result.hasError, isFalse);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.completed);
      expect(saved.endDate, isNotNull);
    });
  });
}
