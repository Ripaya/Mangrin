import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/tracking_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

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

  group('saveAndSyncEntry', () {
    test('saves strictly locally when AniList tracking is disabled', () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 10);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 3,
        rating: 8,
        notes: 'local only',
        anilistTrackingEnabled: false,
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, isEmpty);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 3);
      expect(saved.notes, 'local only');
      expect(saved.anilistTrackingEnabled, isFalse);
    });

    test('pushes exact local fields and customLists when AniList tracking is enabled',
        () async {
      final server = MockAniListServer(
        mangaCustomLists: const ['Favorites', 'Peak'],
      );
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 10);
      final local = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 4.5,
        rating: 8.5,
        notes: 'sync me',
        startDate: DateTime(2025, 3, 1),
        anilistTrackingEnabled: true,
      );
      await repos.library.upsertEntry(local);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: local,
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
        customListsOverride: const ['Favorites', 'Peak'],
      );

      expect(result.hasError, isFalse);
      expect(server.savePayloads, hasLength(1));
      final variables =
          server.savePayloads.single['variables'] as Map<String, dynamic>;
      expect(variables['status'], 'CURRENT');
      expect(variables['progress'], 4);
      expect(variables['scoreRaw'], 85);
      expect(variables['notes'], 'sync me');
      expect(variables['startedAt'], {'year': 2025, 'month': 3, 'day': 1});
      expect(variables['customLists'], ['Favorites', 'Peak']);

      final saved = repos.library.entryFor(media.id)!;
      final ani = saved.trackerStates['AniList']!;
      expect(ani.chaptersRead, 4.5);
      expect(ani.status, ReadingStatus.reading);
      expect(ani.customLists, ['Favorites', 'Peak']);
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
        anilistTrackingEnabled: true,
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
      expect(variables.containsKey('customLists'), isFalse);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.status, ReadingStatus.completed);
      expect(saved.endDate, isNotNull);
    });

    test('reports error while saving locally when signed out of AniList',
        () async {
      final server = MockAniListServer();
      final auth = server.createService();
      final repos = await createRepositories();
      final media = testMedia();
      final initial = testEntry(
        media: media,
        status: ReadingStatus.reading,
        chaptersRead: 2,
        anilistTrackingEnabled: true,
      );
      await repos.library.upsertEntry(initial);

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: initial.copyWith(chaptersRead: 5),
        library: repos.library,
        prefs: repos.prefs,
        anilistAuth: auth,
      );

      expect(result.hasError, isTrue);
      expect(result.error, 'Not signed in to AniList.');
      expect(server.savePayloads, isEmpty);
      expect(repos.library.entryFor(media.id)!.chaptersRead, 5);
    });
  });

  group('syncReadingProgress', () {
    test(
        'updates progress, promotes status, leaves customLists untouched, and floors AniList progress',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 1.5,
        anilistTrackingEnabled: true,
        readChapterKeys: const {'ch1'},
        unreadChapterKeys: const {'ch2', 'extra'},
        bookmarkedChapterKeys: const {'ch2'},
        trackerStates: {
          'AniList': const TrackerServiceState(
            service: 'AniList',
            status: ReadingStatus.planToRead,
            chaptersRead: 1,
            customLists: ['Favorites'],
          ),
        },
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
      expect(variables.containsKey('customLists'), isFalse);

      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 2.5);
      expect(saved.status, ReadingStatus.reading);
      expect(saved.readChapterKeys, containsAll({'ch1', 'ch2'}));
      expect(saved.unreadChapterKeys, {'extra'});
      expect(saved.bookmarkedChapterKeys, {'ch2'});
      expect(saved.trackerStates['AniList']?.customLists, ['Favorites']);
    });

    test('does not push to AniList when anilistTrackingEnabled is false',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
        anilistTrackingEnabled: false,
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
      expect(server.savePayloads, isEmpty);
      final saved = repos.library.entryFor(media.id)!;
      expect(saved.chaptersRead, 1);
      expect(saved.status, ReadingStatus.reading);
      expect(saved.startDate, isNotNull);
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
        anilistTrackingEnabled: true,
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

    test('auto-sets startDate when reading begins with AniList tracking ON',
        () async {
      final server = MockAniListServer();
      final auth = await server.createLoggedInService();
      final repos = await createRepositories();
      final media = testMedia(totalChapters: 20);
      final initial = testEntry(
        media: media,
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
        anilistTrackingEnabled: true,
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
  });
}
