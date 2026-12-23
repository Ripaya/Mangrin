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

      // Moving to next chapter clears previous chapter bytes.
      cache.activateChapter('ch2');
      expect(cache.cachedPageCount, 0);
      expect(cache.peek(page.url), isNull);

      await cache.getOrFetch(page);
      expect(calls, 2);
    },
  );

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
