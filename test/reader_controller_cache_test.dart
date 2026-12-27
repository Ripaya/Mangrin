import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/core/utils/chapter_utils.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/features/reader/reader_controller.dart';
import 'package:mangrin/features/reader/services/reader_chapter_cache.dart';

void main() {
  test(
    'prefetches next chapter URLs/bytes, reuses cache, and keeps prior pages '
    'visible while loading',
    () async {
      final imageCalls = <String>[];
      final client = MockClient((req) async {
        imageCalls.add(req.url.toString());
        return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
      });
      final cache = ReaderChapterCache(client: client);
      final loaderCalls = <String>[];
      final ch2Completer = Completer<List<PageUrl>>();
      final ch1 = DEpisode(
        episodeNumber: '1',
        name: 'Chapter 1',
        url: 'https://example.com/title/1/chapter/1',
      );
      final ch2 = DEpisode(
        episodeNumber: '2',
        name: 'Chapter 2',
        url: 'https://example.com/title/1/chapter/2',
      );

      Future<List<PageUrl>> loader(DEpisode ep) async {
        loaderCalls.add(ep.episodeNumber);
        if (ep.episodeNumber == '1') {
          return [
            const PageUrl('https://cdn.example.com/1/1.jpg'),
            const PageUrl('https://cdn.example.com/1/2.jpg'),
          ];
        }
        return ch2Completer.future;
      }

      final ctrl = ReaderController(
        source: const Source(id: 'test', name: 'Test', baseUrl: 'https://example.com'),
        chapters: [ch1, ch2],
        initialChapterIndex: 0,
        pageLoader: loader,
        cache: cache,
      );

      await ctrl.loadCurrentChapter();
      expect(ctrl.currentChapterIndex, 0);
      expect(ctrl.pages, hasLength(2));
      expect(loaderCalls, contains('1'));

      // Allow the unawaited next-chapter prefetch to start.
      await Future<void>.delayed(Duration.zero);
      expect(loaderCalls.where((e) => e == '2').length, 1);

      final nextFuture = ctrl.nextChapter();
      await Future<void>.delayed(Duration.zero);
      // While chapter 2 resolves, chapter 1 remains on screen and loading.
      expect(ctrl.loading, isTrue);
      expect(ctrl.currentChapterIndex, 0);
      expect(ctrl.pages, hasLength(2));
      expect(ctrl.pages.first.url, 'https://cdn.example.com/1/1.jpg');

      ch2Completer.complete([const PageUrl('https://cdn.example.com/2/1.jpg')]);
      await nextFuture;
      expect(ctrl.loading, isFalse);
      expect(ctrl.currentChapterIndex, 1);
      expect(ctrl.pages.single.url, 'https://cdn.example.com/2/1.jpg');
      // The in-flight prefetch was reused rather than starting a new request.
      expect(loaderCalls.where((e) => e == '2').length, 1);

      // Allow byte prefetch for the next chapter to complete.
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(
        cache.peekInChapter(chapterKey(ch2), 'https://cdn.example.com/2/1.jpg'),
        isNotNull,
      );

      // Returning to chapter 1 uses the cached page URLs and retained bytes.
      final loaderCount = loaderCalls.length;
      await ctrl.previousChapter();
      expect(ctrl.currentChapterIndex, 0);
      expect(loaderCalls.length, loaderCount);
      expect(loaderCalls.where((e) => e == '1').length, 1);
      expect(
        await ctrl.loadPageBytes(0),
        equals(Uint8List.fromList([1, 2, 3])),
      );
      expect(imageCalls.length, lessThanOrEqualTo(3));
    },
  );

  test('keeps prior chapter visible when loading the next chapter fails',
      () async {
    final ch1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/title/2/chapter/1',
    );
    final ch2 = DEpisode(
      episodeNumber: '2',
      name: 'Chapter 2',
      url: 'https://example.com/title/2/chapter/2',
    );
    final ctrl = ReaderController(
      source: const Source(id: 'test', name: 'Test', baseUrl: 'https://example.com'),
      chapters: [ch1, ch2],
      initialChapterIndex: 0,
      pageLoader: (ep) async {
        if (ep.episodeNumber == '1') {
          return const [PageUrl('https://cdn.example.com/1/1.jpg')];
        }
        return const [];
      },
    );

    await ctrl.loadCurrentChapter();
    expect(ctrl.currentChapterIndex, 0);
    expect(ctrl.pages, hasLength(1));

    await ctrl.nextChapter();
    expect(ctrl.error, isNotNull);
    expect(ctrl.failedChapterIndex, 1);
    expect(ctrl.currentChapterIndex, 0);
    expect(ctrl.pages, hasLength(1));
    expect(ctrl.pages.first.url, 'https://cdn.example.com/1/1.jpg');

    ctrl.clearError();
    expect(ctrl.error, isNull);
    expect(ctrl.failedChapterIndex, isNull);
  });

  test('ignores duplicate nextChapter and setPage while loading and retries failed target',
      () async {
    final ch1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/title/3/chapter/1',
    );
    final ch2 = DEpisode(
      episodeNumber: '2',
      name: 'Chapter 2',
      url: 'https://example.com/title/3/chapter/2',
    );
    var ch2Attempts = 0;
    final ch2Gate = Completer<List<PageUrl>>();
    final ctrl = ReaderController(
      source: const Source(id: 'test', name: 'Test', baseUrl: 'https://example.com'),
      chapters: [ch1, ch2],
      initialChapterIndex: 0,
      pageLoader: (ep) async {
        if (ep.episodeNumber == '1') {
          return const [
            PageUrl('https://cdn.example.com/1/1.jpg'),
            PageUrl('https://cdn.example.com/1/2.jpg'),
          ];
        }
        ch2Attempts++;
        if (ch2Attempts == 1) return ch2Gate.future;
        return const [PageUrl('https://cdn.example.com/2/1.jpg')];
      },
    );

    await ctrl.loadCurrentChapter();
    expect(ctrl.currentPageIndex, 0);

    final firstNext = ctrl.nextChapter();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.loading, isTrue);

    // Calling setPage or nextChapter while loading must be ignored.
    ctrl.setPage(1);
    expect(ctrl.currentPageIndex, 0);
    await ctrl.nextChapter();
    expect(ch2Attempts, 1);

    ch2Gate.completeError(Exception('temporary failure'));
    await firstNext;
    expect(ctrl.error, isNotNull);
    expect(ctrl.failedChapterIndex, 1);
    expect(ctrl.currentChapterIndex, 0);

    // retryLastLoad retries chapter 2 (not chapter 1).
    await ctrl.retryLastLoad();
    expect(ctrl.error, isNull);
    expect(ctrl.failedChapterIndex, isNull);
    expect(ctrl.currentChapterIndex, 1);
    expect(ctrl.pages.single.url, 'https://cdn.example.com/2/1.jpg');
  });

  test('marks chapter finished only on last page or advancing past single-page chapter',
      () async {
    final finished = <String>[];
    final ch1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/fin/1',
    );
    final ch2 = DEpisode(
      episodeNumber: '2',
      name: 'Chapter 2',
      url: 'https://example.com/fin/2',
    );
    final ctrl = ReaderController(
      source: const Source(id: 'test', name: 'Test', baseUrl: 'https://example.com'),
      chapters: [ch1, ch2],
      initialChapterIndex: 0,
      onChapterChanged: (ep) => finished.add(ep.episodeNumber),
      pageLoader: (ep) async {
        if (ep.episodeNumber == '1') {
          return const [
            PageUrl('https://cdn.example.com/f/1/1.jpg'),
            PageUrl('https://cdn.example.com/f/1/2.jpg'),
            PageUrl('https://cdn.example.com/f/1/3.jpg'),
            PageUrl('https://cdn.example.com/f/1/4.jpg'),
          ];
        }
        return const [PageUrl('https://cdn.example.com/f/2/1.jpg')];
      },
    );

    await ctrl.loadCurrentChapter();
    expect(finished, isEmpty);

    // Reaching 50% (page 2/4) and 75% (page 3/4) must NOT mark finished.
    ctrl.setPage(1);
    ctrl.setPage(2);
    expect(finished, isEmpty);

    // Scrubbing preview to last page with allowComplete: false must NOT mark finished.
    ctrl.setPage(3, allowComplete: false);
    expect(finished, isEmpty);

    // Actively reaching bottom at the already-displayed final page DOES mark finished.
    ctrl.setPage(3, allowComplete: true);
    expect(finished, ['1']);

    // Loading a 1-page chapter must NOT mark finished on open.
    await ctrl.nextChapter();
    expect(ctrl.currentChapterIndex, 1);
    expect(finished, ['1']);

    // Explicitly invoking nextChapter at the end of a 1-page chapter marks it finished.
    await ctrl.nextChapter();
    expect(finished, ['1', '2']);
  });

  test('resuming directly on the last page does not immediately mark chapter finished',
      () async {
    final finished = <String>[];
    final ch1 = DEpisode(
      episodeNumber: '1',
      name: 'Chapter 1',
      url: 'https://example.com/resume/1',
    );
    final ctrl = ReaderController(
      source: const Source(id: 'test', name: 'Test', baseUrl: 'https://example.com'),
      chapters: [ch1],
      initialChapterIndex: 0,
      initialPageIndex: 2,
      onChapterChanged: (ep) => finished.add(ep.episodeNumber),
      pageLoader: (_) async => const [
        PageUrl('https://cdn.example.com/r/1.jpg'),
        PageUrl('https://cdn.example.com/r/2.jpg'),
        PageUrl('https://cdn.example.com/r/3.jpg'),
      ],
    );

    await ctrl.loadCurrentChapter();
    expect(ctrl.currentPageIndex, 2);
    expect(finished, isEmpty);
  });
}
