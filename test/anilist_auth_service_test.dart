import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('logs in with token and persists viewer profile/settings', () async {
    final server = MockAniListServer(scoreFormat: 'POINT_100');
    final auth = await server.createLoggedInService();

    expect(auth.isLoggedIn, isTrue);
    expect(auth.viewerId, 77);
    expect(auth.viewerName, 'Tester');
    expect(auth.scoreFormat, 'POINT_100');
    expect(server.viewerRequests, 1);

    await auth.logOut();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.viewerId, isNull);
    expect(auth.scoreFormat, 'POINT_100');
  });

  test('saveMediaListEntry floors decimal progress and maps scores/status',
      () async {
    final server = MockAniListServer();
    final auth = await server.createLoggedInService();

    final ok = await auth.saveMediaListEntry(
      anilistMediaId: 123,
      status: ReadingStatus.reading,
      progress: 7.9,
      score: 8.5,
      repeat: 1,
      startedAt: DateTime(2025, 2, 3),
      notes: 'keep going',
      hiddenFromStatusLists: true,
    );

    expect(ok, isTrue);
    expect(auth.lastError, isNull);
    expect(server.savePayloads, hasLength(1));
    final variables =
        server.savePayloads.single['variables'] as Map<String, dynamic>;
    expect(variables['mediaId'], 123);
    expect(variables['status'], 'REPEATING');
    expect(variables['progress'], 7);
    expect(variables['scoreRaw'], 85);
    expect(variables['repeat'], 1);
    expect(variables['notes'], 'keep going');
    expect(variables['hiddenFromStatusLists'], isTrue);
    expect(
      variables['startedAt'],
      {'year': 2025, 'month': 2, 'day': 3},
    );
    expect(variables['completedAt'], isNull);
  });

  test('saveMediaListEntry maps POINT_100, POINT_5, and POINT_3 score scales',
      () async {
    final server = MockAniListServer();
    final auth = await server.createLoggedInService();

    await auth.setScoreFormat('POINT_100');
    expect(auth.ratingToDisplay(8.4), 84);
    expect(auth.ratingFromDisplay(84), 8.4);
    expect(auth.formatRating(8.4), '84/100');
    await auth.saveMediaListEntry(
      anilistMediaId: 1,
      status: ReadingStatus.completed,
      progress: 10,
      score: 8.4,
    );
    expect(
      (server.savePayloads.last['variables'] as Map<String, dynamic>)['scoreRaw'],
      84,
    );
    expect(
      (server.savePayloads.last['variables'] as Map<String, dynamic>)['status'],
      'COMPLETED',
    );

    await auth.setScoreFormat('POINT_5');
    expect(auth.ratingToDisplay(8.0), 4.0);
    expect(auth.ratingFromDisplay(4.0), 8.0);
    expect(auth.formatRating(8.0), '4/5');
    await auth.saveMediaListEntry(
      anilistMediaId: 1,
      status: ReadingStatus.reading,
      progress: 2,
      score: 8.0,
    );
    expect(
      (server.savePayloads.last['variables'] as Map<String, dynamic>)['scoreRaw'],
      80,
    );

    await auth.setScoreFormat('POINT_3');
    expect(auth.ratingToDisplay(3.5), 1);
    expect(auth.ratingToDisplay(6.0), 2);
    expect(auth.ratingToDisplay(8.5), 3);
    expect(auth.ratingFromDisplay(2), 6.0);
    expect(auth.formatRating(6.0), 'Neutral (2/3)');
    await auth.saveMediaListEntry(
      anilistMediaId: 1,
      status: ReadingStatus.onHold,
      progress: 3,
      score: 6.0,
    );
    final holdVars =
        server.savePayloads.last['variables'] as Map<String, dynamic>;
    expect(holdVars['scoreRaw'], 60);
    expect(holdVars['status'], 'PAUSED');
  });

  test('saveMediaListEntry reports GraphQL and HTTP errors', () async {
    final server = MockAniListServer()..saveError = 'Invalid token';
    final auth = await server.createLoggedInService();

    final graphqlOk = await auth.saveMediaListEntry(
      anilistMediaId: 123,
      status: ReadingStatus.reading,
      progress: 1,
    );
    expect(graphqlOk, isFalse);
    expect(auth.lastError, 'Invalid token');

    server
      ..saveError = null
      ..saveStatus = 503;
    final httpOk = await auth.saveMediaListEntry(
      anilistMediaId: 123,
      status: ReadingStatus.reading,
      progress: 1,
    );
    expect(httpOk, isFalse);
    expect(auth.lastError, 'AniList sync failed (503)');
  });

  test('fetchMediaListEntry parses remote state and rejects GraphQL errors',
      () async {
    final server = MockAniListServer(
      remoteEntry: {
        'status': 'REPEATING',
        'score': 8.7,
        'progress': 12,
        'repeat': 0,
        'notes': 'remote note',
        'hiddenFromStatusLists': true,
        'startedAt': {'year': 2023, 'month': 4, 'day': 5},
        'completedAt': {'year': null, 'month': null, 'day': null},
      },
    );
    final auth = await server.createLoggedInService();

    final remote = await auth.fetchMediaListEntry(123);
    expect(remote, isNotNull);
    expect(remote!.service, 'AniList');
    expect(remote.status, ReadingStatus.reading);
    expect(remote.chaptersRead, 12);
    expect(remote.rating, 8.7);
    expect(remote.rereads, 1);
    expect(remote.notes, 'remote note');
    expect(remote.isHidden, isTrue);
    expect(remote.startDate, DateTime(2023, 4, 5));
    expect(remote.endDate, isNull);

    final listVariables =
        server.listPayloads.single['variables'] as Map<String, dynamic>;
    expect(listVariables['userId'], 77);
    expect(listVariables['mediaId'], 123);

    server.mediaListError = 'Private list';
    await expectLater(
      auth.fetchMediaListEntry(123),
      throwsA(
        predicate((e) => e.toString().contains('Private list')),
      ),
    );

    server
      ..mediaListError = null
      ..remoteEntry = null;
    expect(await auth.fetchMediaListEntry(123), isNull);
  });

  test('importListsToStack imports AniList state without clobbering local data',
      () async {
    final server = MockAniListServer();
    final auth = await server.createLoggedInService();
    final library = LibraryRepository();
    await library.load();

    final existing = await library.trackMedia(
      testMedia(id: 'anilist:500', title: 'Existing'),
      status: ReadingStatus.reading,
      chaptersRead: 3.5,
    );
    await library.upsertEntry(
      existing.copyWith(notes: 'local note', rating: 7.0),
    );

    server.mediaListCollection = {
      'lists': [
        {
          'entries': [
            {
              'status': 'CURRENT',
              'score': 9.2,
              'progress': 8,
              'repeat': 0,
              'notes': 'cloud note',
              'hiddenFromStatusLists': false,
              'startedAt': {'year': 2024, 'month': 1, 'day': 2},
              'completedAt': {'year': null, 'month': null, 'day': null},
              'media': {
                'id': 500,
                'title': {'romaji': 'Existing', 'english': 'Existing'},
                'format': 'MANGA',
                'countryOfOrigin': 'JP',
                'status': 'RELEASING',
                'chapters': null,
              },
            },
            {
              'status': 'COMPLETED',
              'score': 0,
              'progress': 24,
              'repeat': 2,
              'notes': '',
              'hiddenFromStatusLists': false,
              'startedAt': {'year': null, 'month': null, 'day': null},
              'completedAt': {'year': 2020, 'month': 6, 'day': 7},
              'media': {
                'id': 501,
                'title': {
                  'romaji': 'New Import',
                  'english': 'New Import',
                  'native': 'ニュー',
                },
                'format': 'MANGA',
                'countryOfOrigin': 'JP',
                'status': 'FINISHED',
                'chapters': 24,
              },
            },
          ],
        },
      ],
    };

    final imported = await auth.importListsToStack(library);
    expect(imported, 2);

    final existingAfter = library.entryFor('anilist:500')!;
    expect(existingAfter.chaptersRead, 3.5);
    expect(existingAfter.rating, 7.0);
    expect(existingAfter.notes, 'local note');
    expect(existingAfter.status, ReadingStatus.reading);
    expect(existingAfter.trackerStates['AniList']?.chaptersRead, 8);
    expect(existingAfter.trackerStates['AniList']?.rating, 9.2);
    expect(existingAfter.trackerStates['AniList']?.status, ReadingStatus.reading);
    // Missing local reading dates are backfilled from AniList without clobbering progress.
    expect(existingAfter.startDate, DateTime(2024, 1, 2));

    final importedEntry = library.entryFor('anilist:501')!;
    expect(importedEntry.status, ReadingStatus.completed);
    expect(importedEntry.chaptersRead, 24);
    expect(importedEntry.rating, isNull);
    expect(importedEntry.rereads, 2);
    expect(importedEntry.endDate, DateTime(2020, 6, 7));
    expect(importedEntry.media.title, 'New Import');
  });
}
