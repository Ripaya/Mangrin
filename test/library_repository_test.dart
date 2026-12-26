import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/mahomi_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LibraryRepository tracks, increments, persists, and removes entries',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    expect(repo.entries, isEmpty);

    const manhwa = MediaItem(
      id: 'anilist:105398',
      source: 'anilist',
      title: 'Solo Leveling',
      format: MediaFormat.manhwa,
      publishingStatus: PublishingStatus.finished,
      totalChapters: 2,
    );

    await repo.trackMedia(manhwa, status: ReadingStatus.planToRead);
    expect(repo.entries, hasLength(1));

    // +1 moves planToRead -> reading
    final afterFirst = await repo.incrementChapter(manhwa.id);
    expect(afterFirst?.chaptersRead, 1);
    expect(afterFirst?.status, ReadingStatus.reading);

    // +1 reaching totalChapters on finished series -> completed
    final afterSecond = await repo.incrementChapter(manhwa.id);
    expect(afterSecond?.chaptersRead, 2);
    expect(afterSecond?.status, ReadingStatus.completed);

    // Reload from persisted SharedPreferences
    final reloaded = LibraryRepository();
    await reloaded.load();
    expect(reloaded.entries, hasLength(1));
    expect(reloaded.entryFor(manhwa.id)?.chaptersRead, 2);
    expect(reloaded.entryFor(manhwa.id)?.status, ReadingStatus.completed);

    await reloaded.removeEntry(manhwa.id);
    expect(reloaded.entries, isEmpty);
  });

  test('persists decimal progress, tracker states, chapter keys, and source',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:42', title: 'Decimal Story');
    final entry = testEntry(
      media: media,
      status: ReadingStatus.reading,
      chaptersRead: 12.5,
      rating: 8.4,
      notes: 'notes',
      rereads: 2,
      startDate: DateTime(2025, 1, 2),
      endDate: DateTime(2025, 3, 4),
      isHidden: true,
      sourceExtensionId: 'aniyomi:en.source',
      trackerStates: {
        'AniList': TrackerServiceState(
          service: 'AniList',
          status: ReadingStatus.onHold,
          chaptersRead: 9.5,
          rating: 9.0,
          startDate: DateTime(2024, 5, 6),
          notes: 'ani note',
        ),
      },
      readChapterKeys: const {'ch1', 'ch2'},
      unreadChapterKeys: const {'ch3'},
      bookmarkedChapterKeys: const {'ch4'},
      downloadedChapterKeys: const {'ch5'},
    );
    await repo.upsertEntry(entry);

    final reloaded = LibraryRepository();
    await reloaded.load();
    final saved = reloaded.entryFor(media.id)!;
    expect(saved.chaptersRead, 12.5);
    expect(saved.rating, 8.4);
    expect(saved.notes, 'notes');
    expect(saved.rereads, 2);
    expect(saved.startDate, DateTime(2025, 1, 2));
    expect(saved.endDate, DateTime(2025, 3, 4));
    expect(saved.isHidden, isTrue);
    expect(saved.sourceExtensionId, 'aniyomi:en.source');
    expect(saved.readChapterKeys, {'ch1', 'ch2'});
    expect(saved.unreadChapterKeys, {'ch3'});
    expect(saved.bookmarkedChapterKeys, {'ch4'});
    expect(saved.downloadedChapterKeys, {'ch5'});
    final ani = saved.trackerStates['AniList']!;
    expect(ani.status, ReadingStatus.onHold);
    expect(ani.chaptersRead, 9.5);
    expect(ani.rating, 9.0);
    expect(ani.startDate, DateTime(2024, 5, 6));
    expect(ani.notes, 'ani note');
  });

  test('trackMedia accepts decimal chapter progress', () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia();
    final tracked = await repo.trackMedia(
      media,
      status: ReadingStatus.reading,
      chaptersRead: 3.5,
    );
    expect(tracked.chaptersRead, 3.5);
    final incremented = await repo.incrementChapter(media.id, delta: 0.5);
    expect(incremented?.chaptersRead, 4.0);
  });

  test('backs up fully corrupt library payload before it can be overwritten',
      () async {
    SharedPreferences.setMockInitialValues({
      AppConstants.libraryStorageKey: '{not valid json',
    });
    final repo = LibraryRepository();
    await repo.load();
    expect(repo.entries, isEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(AppConstants.libraryRecoveryKey),
      '{not valid json',
    );

    await repo.trackMedia(testMedia());
    expect(
      prefs.getString(AppConstants.libraryRecoveryKey),
      '{not valid json',
    );
  });

  test('keeps valid entries and backs up raw data when some entries are corrupt',
      () async {
    final validJson = testEntry(
      media: testMedia(id: 'anilist:1', title: 'Good One'),
      chaptersRead: 4.5,
    ).toJson();
    final raw = jsonEncode([validJson, {'bad': 'entry'}]);
    SharedPreferences.setMockInitialValues({
      AppConstants.libraryStorageKey: raw,
      AppConstants.customCategoriesKey: ['Favorites'],
    });

    final repo = LibraryRepository();
    await repo.load();
    expect(repo.entries, hasLength(1));
    expect(repo.entryFor('anilist:1')?.chaptersRead, 4.5);
    expect(repo.customCategories, ['Favorites']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppConstants.libraryRecoveryKey), raw);
  });

  test('backs up non-list library payloads', () async {
    SharedPreferences.setMockInitialValues({
      AppConstants.libraryStorageKey: '{"hello":"world"}',
    });
    final repo = LibraryRepository();
    await repo.load();
    expect(repo.entries, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(AppConstants.libraryRecoveryKey),
      '{"hello":"world"}',
    );
  });

  test('saveChapterBinding persists source/match/scanlator for non-stack state',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:77', totalChapters: null);

    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:mangadex',
      preferredLanguage: 'en',
      preferredScanlator: 'GroupA',
      stickToScanlator: true,
      matchedSourceId: 'md-1',
      matchedTitle: 'Match Title',
      matchedUrl: 'https://mangadex.org/title/md-1',
      matchedSlug: 'match-title',
      confirmedChapterCount: 42,
      latestChapterNumber: 41,
    );

    final saved = repo.stateFor(media.id)!;
    expect(saved.inStack, isFalse);
    expect(saved.sourceExtensionId, 'mahomi:mangadex');
    expect(saved.preferredLanguage, 'en');
    expect(saved.preferredScanlator, 'GroupA');
    expect(saved.stickToScanlator, isTrue);
    expect(saved.matchedSourceId, 'md-1');
    expect(saved.matchedTitle, 'Match Title');
    expect(saved.matchedUrl, 'https://mangadex.org/title/md-1');
    expect(saved.matchedSlug, 'match-title');
    expect(saved.media.totalChapters, 42);
    expect(saved.latestChapterNumber, 41);

    // Switching sources drops stale match URLs/titles when new values are absent.
    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:mangafire',
      preferredLanguage: null,
      preferredScanlator: null,
      matchedSourceId: 'mf-2',
      matchedTitle: null,
      matchedUrl: null,
      matchedSlug: null,
    );

    final rebound = repo.stateFor(media.id)!;
    expect(rebound.sourceExtensionId, 'mahomi:mangafire');
    expect(rebound.preferredLanguage, isNull);
    expect(rebound.preferredScanlator, isNull);
    expect(rebound.matchedSourceId, 'mf-2');
    expect(rebound.matchedTitle, isNull);
    expect(rebound.matchedUrl, isNull);
    expect(rebound.matchedSlug, isNull);
    expect(rebound.media.totalChapters, 42);

    expect(MahomiService.sourceIdFromExtension('mahomi:mangadex'), 'mangadex');
    expect(MahomiService.sourceIdFromExtension('mahomi:'), isNull);
    expect(MahomiService.sourceIdFromExtension('other:abc'), isNull);
  });

  test('updateMediaMetadata updates metadata without bumping updatedAt',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:99', title: 'Old Title', totalChapters: 10);
    await repo.trackMedia(media, status: ReadingStatus.reading, chaptersRead: 5);
    final originalUpdatedAt = repo.entryFor(media.id)!.updatedAt;

    await repo.updateMediaMetadata(
      media.copyWith(title: 'New Title', totalChapters: 12),
    );

    final updated = repo.entryFor(media.id)!;
    expect(updated.media.title, 'New Title');
    expect(updated.media.totalChapters, 12);
    expect(updated.updatedAt, originalUpdatedAt);
  });

  test('incrementChapter keeps chapterReadWatermark aligned with chaptersRead',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:120', totalChapters: 10);
    await repo.trackMedia(media, status: ReadingStatus.reading, chaptersRead: 0);
    final updated = await repo.incrementChapter(media.id, delta: 3);
    expect(updated?.chaptersRead, 3);
    expect(updated?.chapterReadWatermark, 3);
  });

  test('saveChapterBinding does not overwrite authoritative totalChapters',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:121', totalChapters: 200);
    await repo.trackMedia(media, status: ReadingStatus.reading);
    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:mangafire',
      matchedSourceId: 'mf-1',
      confirmedChapterCount: 198,
    );
    expect(repo.entryFor(media.id)?.media.totalChapters, 200);
  });

  test('removeFromStack keeps control state when only numeric progress exists',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:122', totalChapters: 20);
    await repo.trackMedia(media, status: ReadingStatus.reading, chaptersRead: 7);
    await repo.removeFromStack(media.id, keepControlState: true);
    expect(repo.entryFor(media.id), isNull);
    final state = repo.stateFor(media.id);
    expect(state, isNotNull);
    expect(state?.inStack, isFalse);
    expect(state?.chaptersRead, 7);
  });

  test('removeEntry and bulkRemove invoke download cleanup callback', () async {
    final deletedIds = <String>[];
    final repo = LibraryRepository(
      onRemoveDownloads: (id) async => deletedIds.add(id),
    );
    await repo.load();
    final m1 = testMedia(id: 'anilist:201', totalChapters: 10);
    final m2 = testMedia(id: 'anilist:202', totalChapters: 10);
    final m3 = testMedia(id: 'anilist:203', totalChapters: 10);
    await repo.trackMedia(m1);
    await repo.trackMedia(m2);
    await repo.trackMedia(m3);

    await repo.removeEntry(m1.id);
    await repo.bulkRemove({m2.id, m3.id});
    expect(deletedIds, containsAll([m1.id, m2.id, m3.id]));
  });

  test('trackMedia and incrementChapter auto-set startDate and endDate',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    const media = MediaItem(
      id: 'anilist:303',
      source: 'anilist',
      title: 'Date Story',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.finished,
      totalChapters: 2,
    );

    final added = await repo.trackMedia(
      media,
      status: ReadingStatus.planToRead,
    );
    expect(added.startDate, isNull);
    expect(added.endDate, isNull);

    final ch1 = await repo.incrementChapter(media.id);
    expect(ch1?.status, ReadingStatus.reading);
    expect(ch1?.startDate, isNotNull);
    expect(ch1?.endDate, isNull);

    final ch2 = await repo.incrementChapter(media.id);
    expect(ch2?.status, ReadingStatus.completed);
    expect(ch2?.startDate, isNotNull);
    expect(ch2?.endDate, isNotNull);
  });

  test('saveChapterBinding persists sourcePinned across reloads', () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:304');
    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:fanfox',
      sourcePinned: true,
      matchedSourceId: 'ff-1',
    );
    final reloaded = LibraryRepository();
    await reloaded.load();
    final saved = reloaded.stateFor(media.id)!;
    expect(saved.sourceExtensionId, 'mahomi:fanfox');
    expect(saved.sourcePinned, isTrue);
  });

  test(
    'source-derived totalChapters updates on newer fetches and yields to AniList',
    () async {
      final repo = LibraryRepository();
      await repo.load();
      final media = testMedia(id: 'anilist:405', totalChapters: null);

      // 1. Source populates initial total when AniList has none.
      await repo.saveChapterBinding(
        media: media,
        sourceExtensionId: 'mahomi:mangadex',
        matchedSourceId: 'md-1',
        confirmedChapterCount: 100,
        chapterCountFromSource: true,
        anilistConfirmedNoCount: true,
      );
      expect(repo.stateFor(media.id)?.media.totalChapters, 100);
      expect(repo.stateFor(media.id)?.media.totalChaptersFromSource, isTrue);

      // 2. Newer fetch from source grows the count from 100 -> 105.
      await repo.saveChapterBinding(
        media: media,
        sourceExtensionId: 'mahomi:mangadex',
        matchedSourceId: 'md-1',
        confirmedChapterCount: 105,
        chapterCountFromSource: true,
      );
      expect(repo.stateFor(media.id)?.media.totalChapters, 105);
      expect(repo.stateFor(media.id)?.media.totalChaptersFromSource, isTrue);

      // 3. Adding to Stack from a Home/Search MediaItem with null chapters keeps 105.
      await repo.trackMedia(media, status: ReadingStatus.reading);
      expect(repo.entryFor(media.id)?.media.totalChapters, 105);
      expect(repo.entryFor(media.id)?.media.totalChaptersFromSource, isTrue);

      // 4. Reload persists totalChaptersFromSource flag accurately.
      final reloaded = LibraryRepository();
      await reloaded.load();
      expect(reloaded.entryFor(media.id)?.media.totalChapters, 105);
      expect(reloaded.entryFor(media.id)?.media.totalChaptersFromSource, isTrue);

      // 5. AniList official count always overrides source-derived total and clears flag.
      await reloaded.saveChapterBinding(
        media: media,
        sourceExtensionId: 'mahomi:mangadex',
        matchedSourceId: 'md-1',
        confirmedChapterCount: 112,
        confirmedByAniList: true,
      );
      expect(reloaded.entryFor(media.id)?.media.totalChapters, 112);
      expect(reloaded.entryFor(media.id)?.media.totalChaptersFromSource, isFalse);

      // 6. Switching to a source with fewer chapters cannot overwrite AniList count
      // unless AniList explicitly confirms it has no count.
      await reloaded.saveChapterBinding(
        media: media,
        sourceExtensionId: 'mahomi:fanfox',
        matchedSourceId: 'ff-1',
        confirmedChapterCount: 98,
        chapterCountFromSource: true,
      );
      expect(reloaded.entryFor(media.id)?.media.totalChapters, 112);
      expect(reloaded.entryFor(media.id)?.media.totalChaptersFromSource, isFalse);

      // 7. Legacy entry with stale source-written total updates once AniList confirms null.
      await reloaded.saveChapterBinding(
        media: media,
        sourceExtensionId: 'mahomi:fanfox',
        matchedSourceId: 'ff-1',
        confirmedChapterCount: 115,
        chapterCountFromSource: true,
        anilistConfirmedNoCount: true,
      );
      expect(reloaded.entryFor(media.id)?.media.totalChapters, 115);
      expect(reloaded.entryFor(media.id)?.media.totalChaptersFromSource, isTrue);

      // 8. AniList metadata refresh supersedes source-derived count.
      await reloaded.updateMediaMetadata(
        media.copyWith(totalChapters: 120, totalChaptersFromSource: false),
      );
      expect(reloaded.entryFor(media.id)?.media.totalChapters, 120);
      expect(reloaded.entryFor(media.id)?.media.totalChaptersFromSource, isFalse);
    },
  );

  test('page-level tracker resumes exact page and resets on source/lang/scanlator change',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    final media = testMedia(id: 'anilist:510', totalChapters: 50);
    await repo.trackMedia(media, status: ReadingStatus.reading, chaptersRead: 10);
    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:mangadex',
      preferredLanguage: 'en',
      preferredScanlator: 'GroupA',
      matchedSourceId: 'md-510',
    );
    await repo.saveReadingPageProgress(
      mediaId: media.id,
      chapterKey: 'ep-10',
      chapterNumber: 10,
      pageIndex: 13,
      totalPages: 24,
      sourceId: 'mangadex',
      language: 'en',
      scanlator: 'GroupA',
    );

    final saved = repo.entryFor(media.id)!;
    expect(
      saved.savedPageForChapter(
        chapterKey: 'ep-10',
        chapterNumber: 10,
        sourceId: 'mangadex',
        language: 'en',
        scanlator: 'GroupA',
      ),
      13,
    );
    // Changing language or scanlator refuses to return a mismatched page offset.
    expect(
      saved.savedPageForChapter(
        chapterKey: 'ep-10',
        chapterNumber: 10,
        sourceId: 'mangadex',
        language: 'fr',
        scanlator: 'GroupA',
      ),
      isNull,
    );
    expect(
      saved.savedPageForChapter(
        chapterKey: 'ep-10',
        chapterNumber: 10,
        sourceId: 'fanfox',
        language: 'en',
        scanlator: 'GroupA',
      ),
      isNull,
    );

    // Changing source binding clears saved page while preserving chapter progress.
    await repo.saveChapterBinding(
      media: media,
      sourceExtensionId: 'mahomi:fanfox',
      preferredLanguage: 'en',
      preferredScanlator: 'GroupB',
      matchedSourceId: 'ff-510',
    );
    final afterSwitch = repo.entryFor(media.id)!;
    expect(afterSwitch.chaptersRead, 10);
    expect(afterSwitch.lastPageIndex, isNull);
    expect(afterSwitch.lastPageChapterKey, isNull);
  });
}
