import 'dart:typed_data';

import 'package:mangrin/data/models/source_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/features/reader/services/reader_chapter_cache.dart';

void main() {
  test('retains active chapter pages in memory and avoids refetching', () async {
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
