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
}
