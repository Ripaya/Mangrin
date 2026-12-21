import 'package:flutter_test/flutter_test.dart';
import 'package:mahomi_plugin/mahomi_plugin.dart';
import 'package:mangrin/core/utils/media_match_utils.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/promo_banner.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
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

  test('PromoBanner validates safe allowlisted actions and rejects unknown', () {
    final ok = PromoBanner.fromJson({
      'id': 'b1',
      'title': 'Try Mahomi',
      'image_url': 'https://example.com/banner.jpg',
      'action': {'type': 'open_screen', 'target': 'mahomi'},
    });
    expect(ok.isValid, isTrue);
    expect(ok.action!.isAllowed, isTrue);

    final bad = BannerAction.fromJson({
      'type': 'eval_js',
      'target': 'alert(1)',
    });
    expect(bad.isAllowed, isFalse);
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
