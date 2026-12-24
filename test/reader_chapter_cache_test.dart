import 'dart:typed_data';

import 'package:mangrin/data/models/source_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/features/reader/services/reader_chapter_cache.dart';

void main() {
  test(
    'retains active chapter pages in memory and avoids refetching',
    () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response.bytes(Uint8List.fromList([1, 2, 3, 4]), 200);
      });

      final cache = ReaderChapterCache(client: client);
      cache.activateChapter('ch1');

      final page = PageUrl('https://example.com/1.jpg');
      final first = await cache.getOrFetch(page);
      final second = await cache.getOrFetch(page);

      expect(first, equals(second));
      expect(calls, 1);
      expect(cache.cachedPageCount, 1);

      // Moving to the next chapter retains the previous chapter until the
      // multi-chapter LRU limit or byte cap requires eviction.
      cache.activateChapter('ch2');
      expect(cache.cachedPageCount, 1);
      expect(cache.peek(page.url), isNotNull);
      expect(cache.retainedChapterCount, 2);

      final page2 = PageUrl('https://example.com/2.jpg');
      await cache.getOrFetch(page2);
      expect(calls, 2);

      // Returning to ch1 uses retained bytes without refetching.
      cache.activateChapter('ch1');
      await cache.getOrFetch(page);
      expect(calls, 2);
    },
  );

  test('evicts least-recently-used chapters when exceeding maxChapters', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response.bytes(Uint8List.fromList([1]), 200);
    });
    final cache = ReaderChapterCache(client: client, maxChapters: 2);
    final p1 = PageUrl('https://example.com/ch1.jpg');
    final p2 = PageUrl('https://example.com/ch2.jpg');
    final p3 = PageUrl('https://example.com/ch3.jpg');

    cache.activateChapter('ch1');
    await cache.getOrFetch(p1);
    cache.activateChapter('ch2');
    await cache.getOrFetch(p2);
    expect(cache.peekInChapter('ch1', p1.url), isNotNull);
    expect(cache.peekInChapter('ch2', p2.url), isNotNull);

    cache.activateChapter('ch3');
    await cache.getOrFetch(p3);
    expect(cache.retainedChapterCount, 2);
    expect(cache.peekInChapter('ch1', p1.url), isNull);
    expect(cache.peekInChapter('ch2', p2.url), isNotNull);
    expect(cache.peekInChapter('ch3', p3.url), isNotNull);
    expect(calls, 3);
  });

  test('prefetchChapter fills a non-active chapter without refetching', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return http.Response.bytes(Uint8List.fromList([7, 7]), 200);
    });
    final cache = ReaderChapterCache(client: client);
    cache.activateChapter('ch1');
    final p2 = PageUrl('https://example.com/next.jpg');
    cache.prefetchChapter('ch2', [p2], maxPages: 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cache.retainedChapterCount, 2);
    expect(cache.peekInChapter('ch2', p2.url), equals(Uint8List.fromList([7, 7])));

    cache.activateChapter('ch2');
    await cache.getOrFetch(p2);
    expect(calls, 1);
  });

  test('deduplicates concurrent in-flight fetches for the same URL', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return http.Response.bytes(Uint8List.fromList([9, 8, 7]), 200);
    });

    final cache = ReaderChapterCache(client: client);
    cache.activateChapter('ch1');
    final page = PageUrl('https://example.com/page.jpg');

    final results = await Future.wait([
      cache.getOrFetch(page),
      cache.getOrFetch(page),
    ]);

    expect(calls, 1);
    expect(results[0], results[1]);
  });

  test('retries transient network failure and sanitizes final error', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      if (calls == 1) {
        throw http.ClientException('Failed host lookup', req.url);
      }
      return http.Response.bytes(Uint8List.fromList([5, 6]), 200);
    });
    final cache = ReaderChapterCache(client: client);
    cache.activateChapter('ch1');
    final page = PageUrl('https://m3z.mfcdn3.xyz/1.jpg');

    final bytes = await cache.getOrFetch(page);
    expect(calls, 2);
    expect(bytes, equals(Uint8List.fromList([5, 6])));
    expect(cache.cachedPageCount, 1);

    final failing = MockClient(
      (_) async =>
          throw http.ClientException("Failed host lookup: 'm3z.mfcdn3.xyz'"),
    );
    final brokenCache = ReaderChapterCache(client: failing);
    brokenCache.activateChapter('ch2');
    Object? caught;
    try {
      await brokenCache.getOrFetch(PageUrl('https://m3z.mfcdn3.xyz/2.jpg'));
    } catch (e) {
      caught = e;
    }
    expect(caught, isNotNull);
    final msg = caught.toString();
    expect(msg, isNot(contains('m3z.mfcdn3.xyz')));
    expect(msg, isNot(contains('ClientException')));
  });

  test('evicts oldest pages when exceeding maxBytes cap', () {
    final cache = ReaderChapterCache(maxBytes: 10);
    cache.activateChapter('ch1');
    cache.putBytes('a', Uint8List(6));
    cache.putBytes('b', Uint8List(6));
    expect(cache.peek('a'), isNull);
    expect(cache.peek('b'), isNotNull);
    expect(cache.storedBytes, 6);
  });
}
