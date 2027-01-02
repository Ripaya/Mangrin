import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/core/utils/chapter_utils.dart';
import 'package:mangrin/core/utils/media_match_utils.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/tracking_sync_service.dart';
import 'package:mangrin/features/reader/models/reader_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('dedupeChaptersByNumber collapses scanlator duplicates per language', () {
    final raw = <Map<String, dynamic>>[
      {
        'id': 'a',
        'number': 12,
        'name': 'Chapter 12',
        'language': 'en',
        'scanlator': 'GroupA',
        'updated_at': '2026-01-01T00:00:00Z',
      },
      {
        'id': 'b',
        'number': 12,
        'name': 'The Beginning',
        'language': 'en',
        'scanlator': 'GroupB',
        'updated_at': '2026-01-02T00:00:00Z',
      },
      {
        'id': 'c',
        'number': 12,
        'name': 'Capitulo 12',
        'language': 'es',
        'scanlator': 'GrupoES',
        'updated_at': '2026-01-02T00:00:00Z',
      },
    ];

    expect(availableChapterLanguages(raw), equals(['en', 'es']));
    final en = dedupeChaptersByNumber(raw, language: 'en');
    expect(en.length, 1);
    expect(en.first['id'], 'b');
    expect(en.first['alt_scanlators'], equals(['GroupA']));

    final prefA = dedupeChaptersByNumber(
      raw,
      language: 'en',
      preferredScanlator: 'GroupA',
    );
    expect(prefA.first['id'], 'a');
  });

  test('buildSearchQueryVariants strips brackets, subtitles, and punctuation', () {
    final variants = buildSearchQueryVariants([
      'Solo Leveling: Ragnarok (Official) [Color]',
    ]);
    expect(variants, contains('Solo Leveling: Ragnarok'));
    expect(variants, contains('Solo Leveling'));
    expect(scoreTitleMatch('Solo Leveling', ['Solo Leveling: Ragnarok']),
        greaterThan(50));
  });

  test('dedupeChaptersByNumber picks dominant scanlator with most chapters', () {
    final raw = <Map<String, dynamic>>[
      // GroupA has chapters 1, 2, 3 (most chapters).
      {'id': 'a1', 'number': 1, 'name': 'Ch 1', 'language': 'en', 'scanlator': 'GroupA'},
      {'id': 'a2', 'number': 2, 'name': 'Ch 2', 'language': 'en', 'scanlator': 'GroupA'},
      {'id': 'a3', 'number': 3, 'name': 'Ch 3', 'language': 'en', 'scanlator': 'GroupA'},
      // GroupB has only chapter 1 (fancier name, newer timestamp) and chapter 4.
      {
        'id': 'b1',
        'number': 1,
        'name': 'Fancy Title One',
        'language': 'en',
        'scanlator': 'GroupB',
        'updated_at': '2026-06-01T00:00:00Z',
      },
      {'id': 'b4', 'number': 4, 'name': 'Ch 4', 'language': 'en', 'scanlator': 'GroupB'},
    ];

    final deduped = dedupeChaptersByNumber(raw, language: 'en');
    final ch1 = deduped.firstWhere((c) => c['number'] == 1);
    expect(ch1['scanlator'], 'GroupA');

    final continuity = analyzeScanlatorContinuity(raw);
    expect(continuity.primaryScanlator, 'GroupA');
    expect(continuity.primaryMaxChapter, 3);
    expect(continuity.hasContinuation, isTrue);
    expect(continuity.continuationScanlators, equals(['GroupB']));
  });

  test('precise chapter tracking prevents out-of-order jumps from marking earlier chapters read', () {
    final ch1 = DEpisode(episodeNumber: '1', url: 's1/1', name: 'Ch 1');
    final ch5 = DEpisode(episodeNumber: '5', url: 's1/5', name: 'Ch 5');
    final ch10 = DEpisode(episodeNumber: '10', url: 's1/10', name: 'Ch 10');
    final ch10Alt = DEpisode(episodeNumber: '10', url: 's2/10', name: 'Ch 10');

    // User jumped to Ch 10 -> chaptersRead=10, watermark=0, readKeys contains s1/10 + ch:10.
    expect(
      isChapterMarkedRead(
        ch1,
        chaptersRead: 10,
        chapterReadWatermark: 0,
        readKeys: const {'s1/10', 'ch:10'},
      ),
      isFalse,
    );
    expect(
      isChapterMarkedRead(
        ch5,
        chaptersRead: 10,
        chapterReadWatermark: 0,
        readKeys: const {'s1/10', 'ch:10'},
      ),
      isFalse,
    );
    expect(
      isChapterMarkedRead(
        ch10,
        chaptersRead: 10,
        chapterReadWatermark: 0,
        readKeys: const {'s1/10', 'ch:10'},
      ),
      isTrue,
    );
    // Canonical number key stays synced across scanlator switches.
    expect(
      isChapterMarkedRead(
        ch10Alt,
        chaptersRead: 10,
        chapterReadWatermark: 0,
        readKeys: const {'s1/10', 'ch:10'},
      ),
      isTrue,
    );
    // Explicit unread key beats watermark AND read key.
    expect(
      isChapterMarkedRead(
        ch5,
        chaptersRead: 10,
        chapterReadWatermark: 10,
        readKeys: const {'s1/5', 'ch:5'},
        unreadKeys: const {'ch:5'},
      ),
      isFalse,
    );
  });

  test('formatChapterUploadDate formats ISO strings, epoch timestamps, and relative dates', () {
    final now = DateTime(2026, 12, 22, 12, 0);
    expect(
      formatChapterUploadDate('2026-12-22T10:00:00Z', now: now),
      isNotNull,
    );
    expect(
      formatChapterUploadDate(
        now.subtract(const Duration(days: 1)).toIso8601String(),
        now: now,
      ),
      'Yesterday',
    );
    expect(
      formatChapterUploadDate(
        now.subtract(const Duration(days: 3)).toIso8601String(),
        now: now,
      ),
      '3d ago',
    );
    expect(
      formatChapterUploadDate('2025-03-14T00:00:00Z', now: now),
      'Mar 14, 2025',
    );
    expect(formatChapterUploadDate(null, now: now), isNull);
    expect(formatChapterUploadDate('', now: now), isNull);
  });

  test('non-Stack control state persists without polluting Stack entries', () async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    await library.load();
    const media = MediaItem(
      id: 'anilist:777',
      source: 'anilist',
      title: 'Unstacked Title',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
    );

    final state = await library.ensureState(media);
    await library.upsertControlState(
      state.copyWith(preferredLanguage: 'ja', preferredScanlator: 'GroupA'),
    );

    expect(library.entries, isEmpty);
    expect(library.entryFor(media.id), isNull);
    expect(library.stateFor(media.id)?.preferredLanguage, 'ja');
    expect(library.stateFor(media.id)?.preferredScanlator, 'GroupA');

    // Promoting to Stack keeps all saved control state intact.
    await library.trackMedia(media, status: ReadingStatus.reading);
    expect(library.entries, hasLength(1));
    expect(library.entryFor(media.id)?.preferredLanguage, 'ja');
    expect(library.entryFor(media.id)?.preferredScanlator, 'GroupA');

    // Removing from Stack with keepControlState preserves local settings.
    await library.removeFromStack(media.id, keepControlState: true);
    expect(library.entries, isEmpty);
    expect(library.stateFor(media.id)?.preferredLanguage, 'ja');
  });

  test('ReaderSettings JSON round-trip preserves all fields', () {
    const s = ReaderSettings(
      mode: ReaderMode.pagedRightToLeft,
      fitMode: ReaderFitMode.smartFit,
      webtoonSidePadding: 0.12,
      colorFilterPreset: ReaderColorFilterPreset.sepia,
      volumeKeysEnabled: true,
      invertVolumeKeys: true,
      tapZonePreset: ReaderTapZonePreset.lShaped,
      preloadPages: 6,
      autoScrollSpeed: 80,
      einkFlashEnabled: true,
      einkFlashInterval: 3,
    );
    final decoded = ReaderSettings.fromJson(s.toJson());
    expect(decoded.mode, ReaderMode.pagedRightToLeft);
    expect(decoded.fitMode, ReaderFitMode.smartFit);
    expect(decoded.webtoonSidePadding, closeTo(0.12, 1e-6));
    expect(decoded.colorFilterPreset, ReaderColorFilterPreset.sepia);
    expect(decoded.volumeKeysEnabled, isTrue);
    expect(decoded.invertVolumeKeys, isTrue);
    expect(decoded.tapZonePreset, ReaderTapZonePreset.lShaped);
    expect(decoded.preloadPages, 6);
    expect(decoded.autoScrollSpeed, 80);
    expect(decoded.einkFlashEnabled, isTrue);
    expect(decoded.einkFlashInterval, 3);
  });

  test('TrackingSyncService suppresses progress updates in Incognito mode',
      () async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await library.load();
    await prefs.load();

    await library.trackMedia(
      const MediaItem(
        id: 'anilist:555',
        source: 'anilist',
        title: 'Test Title',
        format: MediaFormat.manga,
        publishingStatus: PublishingStatus.releasing,
      ),
      status: ReadingStatus.reading,
      chaptersRead: 5,
    );
    await prefs.setIncognitoMode(true);

    await TrackingSyncService.syncReadingProgress(
      mediaId: 'anilist:555',
      chaptersRead: 9,
      chapterKey: 'ch9',
      library: library,
      prefs: prefs,
      anilistAuth: null,
    );

    expect(library.entryFor('anilist:555')!.chaptersRead, 5);
    expect(library.entryFor('anilist:555')!.readChapterKeys, isEmpty);
  });
}
