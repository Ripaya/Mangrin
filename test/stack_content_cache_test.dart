import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/services/stack_content_cache.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mangrin-stack-cache-');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  CachedStackChapters buildEntry({String title = 'Chapter 1'}) {
    return CachedStackChapters(
      chapters: [DEpisode(episodeNumber: '1', name: title, url: 'https://x/1')],
      language: 'en',
      availableLanguages: const ['en', 'ja'],
      scanlators: const ['GroupA'],
      cachedAt: DateTime.utc(2026, 12, 24, 12),
      matchedId: 'm1',
      matchedTitle: 'Title',
      matchedUrl: 'https://x/title/m1',
      matchedSlug: 'title',
      sourceId: 'mahomi:mangadex',
      sourceName: 'MangaDex',
      sourceBaseUrl: 'https://mangadex.org',
      primaryScanlator: 'GroupA',
      primaryScanlatorMaxChapter: 1,
      continuationScanlators: const ['GroupB'],
      scanlatorChapterCounts: const {'GroupA': 1},
      confirmedChapterCount: 1,
      chapterCountFromSource: true,
    );
  }

  test('round-trips chapter metadata through disk and dedupes concurrent reads',
      () async {
    final cache = StackContentCache(rootDirectoryOverride: tempDir);
    final entry = buildEntry();
    await cache.put('anilist:1', entry);

    final fresh = StackContentCache(rootDirectoryOverride: tempDir);
    final results = await Future.wait([
      fresh.get('anilist:1'),
      fresh.get('anilist:1'),
    ]);
    expect(results[0], isNotNull);
    expect(results[1], same(results[0]));
    final restored = results[0]!;
    expect(restored.language, 'en');
    expect(restored.chapters.single.name, 'Chapter 1');
    expect(restored.sourceId, 'mahomi:mangadex');
    expect(restored.primaryScanlator, 'GroupA');
    expect(restored.continuationScanlators, ['GroupB']);
    expect(restored.confirmedChapterCount, 1);
    expect(restored.chapterCountFromSource, isTrue);
    expect(restored.cachedAt, DateTime.utc(2026, 12, 24, 12));
    expect(
      restored.isOlderThan(
        const Duration(minutes: 5),
        now: DateTime.utc(2026, 12, 24, 12, 10),
      ),
      isTrue,
    );

    await fresh.remove('anilist:1');
    expect(fresh.peek('anilist:1'), isNull);
    expect(await fresh.get('anilist:1'), isNull);
  });

  test('ignores corrupt cache files and clears persisted entries', () async {
    final cache = StackContentCache(rootDirectoryOverride: tempDir);
    await cache.put('anilist:2', buildEntry(title: 'Broken'));
    for (final file in tempDir.listSync().whereType<File>()) {
      await file.writeAsString('{not-json');
    }
    final fresh = StackContentCache(rootDirectoryOverride: tempDir);
    expect(await fresh.get('anilist:2'), isNull);

    await fresh.put('anilist:3', buildEntry());
    await fresh.clearAll();
    expect(fresh.peek('anilist:3'), isNull);
    expect(await tempDir.exists(), isFalse);
  });

  test('remove and clearAll prevent in-flight disk reads from repopulating memory',
      () async {
    final cache = StackContentCache(rootDirectoryOverride: tempDir);
    await cache.put('anilist:4', buildEntry(title: 'Stale'));

    final fresh = StackContentCache(rootDirectoryOverride: tempDir);
    final readFuture = fresh.get('anilist:4');
    await fresh.remove('anilist:4');
    await readFuture;
    expect(fresh.peek('anilist:4'), isNull);

    await cache.put('anilist:5', buildEntry(title: 'Stale2'));
    final fresh2 = StackContentCache(rootDirectoryOverride: tempDir);
    final readFuture2 = fresh2.get('anilist:5');
    await fresh2.clearAll();
    await readFuture2;
    expect(fresh2.peek('anilist:5'), isNull);
  });
}
