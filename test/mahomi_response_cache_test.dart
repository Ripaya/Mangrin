import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi_response_cache.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mangrin-cache-');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('serves from memory and expires entries after ttl', () async {
    var now = DateTime.utc(2026, 12, 24, 12, 0, 0);
    final cache = MahomiResponseCache(
      directoryProvider: () async => tempDir,
      clock: () => now,
    );
    await cache.put('chapters', 'k1', {'items': [1, 2]}, ttl: const Duration(minutes: 5));
    expect(await cache.get('chapters', 'k1'), equals({'items': [1, 2]}));

    now = now.add(const Duration(minutes: 4));
    expect(await cache.get('chapters', 'k1'), isNotNull);

    now = now.add(const Duration(minutes: 2));
    expect(await cache.get('chapters', 'k1'), isNull);
  });

  test('persists across cache instances on disk', () async {
    final now = DateTime.utc(2026, 12, 24, 12, 0, 0);
    final first = MahomiResponseCache(
      directoryProvider: () async => tempDir,
      clock: () => now,
    );
    await first.put(
      'search',
      'query-a',
      [
        {'id': '1', 'title': 'Example'},
      ],
      ttl: const Duration(minutes: 10),
    );

    final second = MahomiResponseCache(
      directoryProvider: () async => tempDir,
      clock: () => now.add(const Duration(minutes: 1)),
    );
    final data = await second.get('search', 'query-a');
    expect(data, isA<List>());
    expect((data as List).single, equals({'id': '1', 'title': 'Example'}));
  });

  test('ignores corrupt disk entries and clears namespace data', () async {
    final now = DateTime.utc(2026, 12, 24, 12, 0, 0);
    final cache = MahomiResponseCache(
      directoryProvider: () async => tempDir,
      clock: () => now,
    );
    await cache.put('pages', 'ch1', ['https://a/1.jpg'], ttl: const Duration(minutes: 5));

    final cacheDir = Directory('${tempDir.path}/mahomi_response_cache');
    for (final file in cacheDir.listSync().whereType<File>()) {
      await file.writeAsString('{corrupt');
    }
    final fresh = MahomiResponseCache(
      directoryProvider: () async => tempDir,
      clock: () => now,
    );
    expect(await fresh.get('pages', 'ch1'), isNull);

    await fresh.put('pages', 'ch2', ['https://a/2.jpg'], ttl: const Duration(minutes: 5));
    await fresh.clear();
    expect(await fresh.get('pages', 'ch2'), isNull);
    expect(await cacheDir.exists(), isFalse);
  });
}
