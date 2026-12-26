import 'dart:io';
import 'dart:typed_data';

import 'package:mangrin/data/models/source_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/chapter_download_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late LibraryRepository library;
  late AppPreferencesRepository prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('mangrin_dl_test_');
    library = LibraryRepository();
    prefs = AppPreferencesRepository();
    await library.load();
    await prefs.load();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  MediaItem sampleMedia() => const MediaItem(
        id: 'anilist:101',
        source: 'anilist',
        title: 'Sample Series',
        format: MediaFormat.manga,
        publishingStatus: PublishingStatus.releasing,
      );

  test('downloads real CBZ archive, loads offline, and reconciles stale keys',
      () async {
    final fakeBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
    final client = MockClient((req) async {
      return http.Response.bytes(fakeBytes, 200);
    });
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final entry = await library.trackMedia(
      sampleMedia(),
      status: ReadingStatus.reading,
    );
    // Inject a stale/fake downloaded key like 0.1.3-alpha used to create.
    await library.upsertEntry(
      entry.copyWith(downloadedChapterKeys: {'https://stale.example/ch99'}),
    );
    await dl.reconcileEntryDownloads(library.entryFor('anilist:101')!, library);
    expect(library.entryFor('anilist:101')!.downloadedChapterKeys, isEmpty);

    final ep = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/ch1',
    );
    await dl.enqueueChapter(
      entry: library.entryFor('anilist:101')!,
      episode: ep,
      library: library,
      prefs: prefs,
      pageLoader: (_) async => [
        PageUrl('https://cdn.example/1.jpg'),
        PageUrl('https://cdn.example/2.jpg'),
      ],
    );

    // Wait briefly for async queue to finish.
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    expect(
      await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!),
      isTrue,
    );
    final loaded = await dl.loadLocalChapterPages('anilist:101', ep.url!);
    expect(loaded, isNotNull);
    expect(loaded!.length, 2);
    expect(loaded.first, equals(fakeBytes));
    expect(
      library.entryFor('anilist:101')!.downloadedChapterKeys,
      contains(ep.url),
    );
  });

  test('auto-delete protects bookmarked chapters', () async {
    final client = MockClient((_) async =>
        http.Response.bytes(Uint8List.fromList(List.filled(64, 7)), 200));
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final ep = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/ch1',
    );
    final entry = await library.trackMedia(sampleMedia());
    await prefs.setAutoDeleteReadMode(AutoDeleteReadMode.onRead);
    await prefs.setAutoDeleteProtectBookmarked(true);

    await dl.enqueueChapter(
      entry: entry,
      episode: ep,
      library: library,
      prefs: prefs,
      pageLoader: (_) async => [PageUrl('https://cdn.example/1.jpg')],
    );
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    // Bookmark chapter 1 -> auto-delete must preserve it.
    final current = library.entryFor('anilist:101')!;
    await library.upsertEntry(
      current.copyWith(bookmarkedChapterKeys: {ep.url!}),
    );
    await dl.applyAutoDeleteAfterRead(
      mediaId: 'anilist:101',
      readKey: ep.url!,
      orderedChapters: [ep],
      library: library,
      prefs: prefs,
    );
    expect(
      await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!),
      isTrue,
    );
  });

  test('deleteDownloadsForMedia cancels active tasks and deletes folder',
      () async {
    final fakeBytes = Uint8List.fromList(List.filled(64, 5));
    final client = MockClient((_) async => http.Response.bytes(fakeBytes, 200));
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final entry = await library.trackMedia(sampleMedia());
    final ep = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/ch1',
    );
    await dl.enqueueChapter(
      entry: entry,
      episode: ep,
      library: library,
      prefs: prefs,
      pageLoader: (_) async => [PageUrl('https://cdn.example/1.jpg')],
    );
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!), isTrue);

    await dl.deleteDownloadsForMedia('anilist:101');
    expect(await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!), isFalse);
  });

  test('cancelAll prevents in-flight download from completing on disk',
      () async {
    final client = MockClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return http.Response.bytes(Uint8List.fromList(List.filled(64, 9)), 200);
    });
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final entry = await library.trackMedia(sampleMedia());
    final ep = DEpisode(
      episodeNumber: '2',
      name: 'Chapter 2',
      url: 'https://example.com/ch2',
    );
    await dl.enqueueChapter(
      entry: entry,
      episode: ep,
      library: library,
      prefs: prefs,
      pageLoader: (_) async => [
        PageUrl('https://cdn.example/1.jpg'),
        PageUrl('https://cdn.example/2.jpg'),
      ],
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    dl.cancelAll();
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!), isFalse);
    expect(
      library.entryFor('anilist:101')!.downloadedChapterKeys,
      isNot(contains(ep.url)),
    );
  });

  test(
    'downloads persist across source switches, are not replaced, and list offline',
    () async {
      final sourceABytes = Uint8List.fromList(List.filled(64, 11));
      var fetchCount = 0;
      final client = MockClient((_) async {
        fetchCount++;
        return http.Response.bytes(sourceABytes, 200);
      });
      final dl = ChapterDownloadService(
        httpClient: client,
        rootDirectoryOverride: tempDir,
      );

      final entry = await library.trackMedia(sampleMedia());
      final epSourceA = DEpisode(
        episodeNumber: '5',
        name: 'Chapter 5',
        url: 'https://source-a.example/ch-5',
      );
      await dl.enqueueChapter(
        entry: entry,
        episode: epSourceA,
        library: library,
        prefs: prefs,
        pageLoader: (_) async => [PageUrl('https://cdn-a.example/1.jpg')],
      );
      for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(fetchCount, 1);

      // Simulate switching to Source B for the exact same chapter 5.
      final epSourceB = DEpisode(
        episodeNumber: '5',
        name: 'Ch. 5',
        url: 'https://source-b.example/read/5',
      );
      expect(
        await dl.isChapterDownloadedOnDisk(
          'anilist:101',
          epSourceB.url!,
          canonicalKey: 'ch:5',
        ),
        isTrue,
      );
      final pages = await dl.loadLocalChapterPages(
        'anilist:101',
        epSourceB.url!,
        canonicalKey: 'ch:5',
      );
      expect(pages, isNotNull);
      expect(pages!.first, equals(sourceABytes));

      // Re-enqueueing from Source B must keep Source A's download and NOT fetch again.
      await dl.enqueueChapter(
        entry: library.entryFor('anilist:101')!,
        episode: epSourceB,
        library: library,
        prefs: prefs,
        pageLoader: (_) async => [PageUrl('https://cdn-b.example/1.jpg')],
      );
      expect(fetchCount, 1);

      // listDownloadedEpisodes returns verified offline chapters for no-internet browsing.
      final offline = await dl.listDownloadedEpisodes(
        'anilist:101',
        title: 'Sample Series',
      );
      expect(offline, hasLength(1));
      expect(offline.first.episodeNumber, '5');

      // reconcileEntryDownloads preserves the canonical ch:5 alias.
      await dl.reconcileEntryDownloads(library.entryFor('anilist:101')!, library);
      expect(
        library.entryFor('anilist:101')!.downloadedChapterKeys,
        contains('ch:5'),
      );
      // countDownloadedChapters returns exact distinct count (no double counting).
      expect(await dl.countDownloadedChapters('anilist:101'), 1);
    },
  );

  test('enqueueMultiple returns accurate added count and isolates pageLoaders',
      () async {
    final bytesA = Uint8List.fromList(List.filled(64, 1));
    final bytesB = Uint8List.fromList(List.filled(64, 2));
    final client = MockClient((req) async {
      final isB = req.url.host.contains('cdn-b');
      return http.Response.bytes(isB ? bytesB : bytesA, 200);
    });
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final mediaA = await library.trackMedia(sampleMedia());
    const mediaBItem = MediaItem(
      id: 'anilist:202',
      source: 'anilist',
      title: 'Other Series',
      format: MediaFormat.manhwa,
      publishingStatus: PublishingStatus.releasing,
    );
    final mediaB = await library.trackMedia(mediaBItem);

    final epA1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://source-a.example/ch1',
    );
    final epB1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://source-b.example/ch1',
    );

    final addedA = await dl.enqueueMultiple(
      entry: mediaA,
      episodes: [epA1, epA1],
      library: library,
      prefs: prefs,
      sourceId: 'mangadex',
      pageLoader: (_) async => [PageUrl('https://cdn-a.example/1.jpg')],
    );
    expect(addedA, 1);

    final addedB = await dl.enqueueMultiple(
      entry: mediaB,
      episodes: [epB1],
      library: library,
      prefs: prefs,
      sourceId: 'mangaball',
      pageLoader: (_) async => [PageUrl('https://cdn-b.example/1.jpg')],
    );
    expect(addedB, 1);

    for (var i = 0; i < 60 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    final loadedA = await dl.loadLocalChapterPages('anilist:101', epA1.url!);
    final loadedB = await dl.loadLocalChapterPages('anilist:202', epB1.url!);
    expect(loadedA!.first, equals(bytesA));
    expect(loadedB!.first, equals(bytesB));

    // Re-enqueueing already-downloaded chapter returns 0.
    final reAdded = await dl.enqueueMultiple(
      entry: library.entryFor('anilist:101')!,
      episodes: [epA1],
      library: library,
      prefs: prefs,
    );
    expect(reAdded, 0);
  });

  test('retryTask recovers failed downloads and deleteDownloadsForMedia clears keys',
      () async {
    var shouldFail = true;
    final bytes = Uint8List.fromList(List.filled(64, 42));
    final client = MockClient((_) async => http.Response.bytes(bytes, 200));
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final entry = await library.trackMedia(sampleMedia());
    final ep = DEpisode(
      episodeNumber: '3',
      name: 'Chapter 3',
      url: 'https://source-a.example/ch3',
    );
    await dl.enqueueChapter(
      entry: entry,
      episode: ep,
      library: library,
      prefs: prefs,
      pageLoader: (_) async {
        if (shouldFail) throw StateError('Temporary failure');
        return [PageUrl('https://cdn-a.example/1.jpg')];
      },
    );
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(dl.taskFor('anilist:101', ep.url!)?.status, DownloadTaskStatus.failed);
    expect(dl.hasFailed, isTrue);

    shouldFail = false;
    dl.retryTask('anilist:101', ep.url!, library: library, prefs: prefs);
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(
      dl.taskFor('anilist:101', ep.url!)?.status,
      DownloadTaskStatus.completed,
    );
    expect(await dl.isChapterDownloadedOnDisk('anilist:101', ep.url!), isTrue);

    await dl.deleteDownloadsForMedia('anilist:101', library: library);
    expect(library.entryFor('anilist:101')!.downloadedChapterKeys, isEmpty);
    expect(await dl.countDownloadedChapters('anilist:101'), 0);
  });

  test('auto-delete removes cross-source downloads via canonical key', () async {
    final bytes = Uint8List.fromList(List.filled(64, 9));
    final client = MockClient((_) async => http.Response.bytes(bytes, 200));
    final dl = ChapterDownloadService(
      httpClient: client,
      rootDirectoryOverride: tempDir,
    );

    final entry = await library.trackMedia(sampleMedia());
    await prefs.setAutoDeleteReadMode(AutoDeleteReadMode.onRead);
    await prefs.setAutoDeleteProtectBookmarked(false);

    final epA = DEpisode(
      episodeNumber: '7',
      name: 'Chapter 7',
      url: 'https://source-a.example/ch7',
    );
    final epB = DEpisode(
      episodeNumber: '7',
      name: 'Ch. 7',
      url: 'https://source-b.example/read/7',
    );
    await dl.enqueueChapter(
      entry: entry,
      episode: epA,
      library: library,
      prefs: prefs,
      pageLoader: (_) async => [PageUrl('https://cdn.example/1.jpg')],
    );
    for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(
      await dl.isChapterDownloadedOnDisk(
        'anilist:101',
        epB.url!,
        canonicalKey: 'ch:7',
      ),
      isTrue,
    );

    await dl.applyAutoDeleteAfterRead(
      mediaId: 'anilist:101',
      readKey: epB.url!,
      orderedChapters: [epB],
      library: library,
      prefs: prefs,
    );
    expect(
      await dl.isChapterDownloadedOnDisk(
        'anilist:101',
        epA.url!,
        canonicalKey: 'ch:7',
      ),
      isFalse,
    );
    expect(library.entryFor('anilist:101')!.downloadedChapterKeys, isEmpty);
  });

  test('queue persists pending tasks across service restart as paused',
      () async {
    final dl1 = ChapterDownloadService(rootDirectoryOverride: tempDir);
    final entry = await library.trackMedia(sampleMedia());
    final ep = DEpisode(
      episodeNumber: '9',
      name: 'Chapter 9',
      url: 'https://source-a.example/ch9',
    );
    dl1.pauseAll();
    await dl1.enqueueChapter(
      entry: entry,
      episode: ep,
      library: library,
      prefs: prefs,
      sourceId: 'mangadex',
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));

    final dl2 = ChapterDownloadService(rootDirectoryOverride: tempDir);
    await dl2.restoreQueue();
    final restored = dl2.taskFor('anilist:101', ep.url!);
    expect(restored, isNotNull);
    expect(restored!.status, DownloadTaskStatus.paused);
    expect(restored.sourceId, 'mangadex');
    expect(restored.canonicalKey, 'ch:9');
  });

  test('legacy unindexed folder download is backfilled and not replaced across sources',
      () async {
    final entry = await library.trackMedia(sampleMedia());
    final legacyDir = Directory('${tempDir.path}/anilist_101/legacy_ch12');
    await legacyDir.create(recursive: true);
    final legacyBytes = Uint8List.fromList(List.filled(64, 77));
    await File('${legacyDir.path}/0001.jpg').writeAsBytes(legacyBytes, flush: true);
    await File('${legacyDir.path}/meta.json').writeAsString(
      '{"key":"https://old-source.example/ch-12","name":"Chapter 12","number":"12"}',
      flush: true,
    );

    final dl = ChapterDownloadService(rootDirectoryOverride: tempDir);
    final offline = await dl.listDownloadedEpisodes(
      'anilist:101',
      title: 'Sample Series',
    );
    expect(offline, hasLength(1));
    expect(offline.first.episodeNumber, '12');

    // Enqueueing the same chapter from a different source must NOT replace it.
    var fetchCount = 0;
    final epNewSource = DEpisode(
      episodeNumber: '12',
      name: 'Ch. 12',
      url: 'https://new-source.example/read/12',
    );
    final added = await dl.enqueueChapter(
      entry: entry,
      episode: epNewSource,
      library: library,
      prefs: prefs,
      pageLoader: (_) async {
        fetchCount++;
        return [PageUrl('https://new-cdn.example/1.jpg')];
      },
    );
    expect(added, isFalse);
    expect(fetchCount, 0);
    expect(await dl.countDownloadedChapters('anilist:101'), 1);
    final loaded = await dl.loadLocalChapterPages(
      'anilist:101',
      epNewSource.url!,
      canonicalKey: 'ch:12',
    );
    expect(loaded, isNotNull);
    expect(loaded!.first, equals(legacyBytes));
  });
}
