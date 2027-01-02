import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/core/services/notification_service.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/chapter_release.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/chapter_download_service.dart';
import 'package:mangrin/data/services/mahomi_service.dart';
import 'package:mangrin/data/services/trailer_service.dart';
import 'package:mangrin/data/services/update_events_service.dart';
import 'package:mangrin/features/content/widgets/content_action_pill.dart';
import 'package:mangrin/features/content/widgets/content_menu_launcher.dart';
import 'package:mangrin/features/home/widgets/story_viewer_screen.dart';
import 'package:mangrin/features/stack/widgets/downloads_queue_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

MahomiBundle _twoSourceBundle() {
  return MahomiBundle.fromJson({
    'schema_version': '1.0',
    'bundle_version': '20261226T000000Z-t1',
    'bundle_seq': 1,
    'min_app_version': '0.1.3-alpha',
    'updated_at': '2026-12-26T00:00:00Z',
    'cycle_id': '20261226T000000Z',
    'cache_epoch': 1,
    'kill_switches': {
      'mahomi_enabled': true,
      'live_fetch_enabled': true,
      'banners_enabled': true,
      'disabled_sources': <String>[],
      'disabled_capabilities': <String, dynamic>{},
      'disabled_banners': <String>[],
      'reason': null,
    },
    'domain_overrides': <String, dynamic>{},
    'fallback_mirrors': <String>[],
    'configs': {
      'app_rules': {'schema_version': '1.0'},
      'sources': {
        'schema_version': '1.0',
        'sources': [
          {
            'id': 'alpha',
            'display_name': 'Alpha',
            'origin': 'https://alpha.example',
            'capabilities': ['search', 'metadata', 'chapters', 'pages'],
          },
          {
            'id': 'beta',
            'display_name': 'Beta',
            'origin': 'https://beta.example',
            'capabilities': ['search', 'metadata', 'chapters', 'pages'],
          },
        ],
      },
      'scoring': {'schema_version': '1.0'},
      'pipeline': {'schema_version': '1.0'},
    },
    'keys': <String, dynamic>{},
    'status': {
      'sources': {
        'alpha': {'enabled': true, 'status': 'ok'},
        'beta': {'enabled': true, 'status': 'ok'},
      },
      'waf_blocks': <String, dynamic>{},
      'keys': <String, dynamic>{},
      'webview_fallbacks': <dynamic>[],
    },
    'scores': {
      'by_source': {
        'alpha': {
          'overall': 99.0,
          'search': 99.0,
          'chapters': 99.0,
          'pages': 99.0,
        },
        'beta': {
          'overall': 40.0,
          'search': 40.0,
          'chapters': 40.0,
          'pages': 40.0,
        },
      },
      'by_data_type': {
        'search': [
          {'rank': 1, 'raw_rank': 1, 'source': 'alpha', 'score': 99.0},
          {'rank': 2, 'raw_rank': 2, 'source': 'beta', 'score': 40.0},
        ],
        'metadata': [],
        'chapters': [
          {'rank': 1, 'raw_rank': 1, 'source': 'alpha', 'score': 99.0},
          {'rank': 2, 'raw_rank': 2, 'source': 'beta', 'score': 40.0},
        ],
        'pages': [
          {'rank': 1, 'raw_rank': 1, 'source': 'alpha', 'score': 99.0},
          {'rank': 2, 'raw_rank': 2, 'source': 'beta', 'score': 40.0},
        ],
      },
    },
    'banners': <dynamic>[],
    'signature': null,
  });
}

class _StaticBundleLoader extends MahomiBundleLoader {
  _StaticBundleLoader(this._bundle)
    : super(driveFileIdOrUrl: null, appVersion: 'test');
  final MahomiBundle _bundle;

  @override
  Future<MahomiBundle?> loadCached() async => _bundle;

  @override
  Future<BundleRefreshResult> refresh({
    bool force = false,
    bool respectInterval = false,
  }) async => BundleRefreshResult(
    ok: true,
    updated: false,
    skippedUnchanged: true,
    usedFallbackCache: false,
    checkedAt: DateTime.now(),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UpdateEventsService.shared.clearForTest();
  });

  test('strict forcedSourceId never switches to higher-ranked source in Auto mode',
      () async {
    final service = MahomiService(
      bundleLoader: _StaticBundleLoader(_twoSourceBundle()),
    );
    await service.ensureBundleLoaded();
    final prefs = AppPreferencesRepository();
    await prefs.load();
    expect(prefs.mahomiSourceMode, MahomiSourceMode.auto);

    service.debugMarkSourceState('beta', blocked: true, keysRotated: true);
    expect(
      service.debugCandidateSourceIds(
        'chapters',
        forcedSourceId: 'beta',
        strictSource: true,
        prefs: prefs,
      ),
      ['beta'],
    );
    expect(
      service.debugCandidateSourceIds(
        'search',
        forcedSourceId: 'beta',
        strictSource: true,
        prefs: prefs,
      ),
      ['beta'],
    );
    expect(
      service.debugCandidateSourceIds(
        'chapters',
        forcedSourceId: 'nonexistent',
        strictSource: true,
        prefs: prefs,
      ),
      isEmpty,
    );
    expect(
      service.debugCandidateSourceIds(
        'chapters',
        forcedSourceId: 'beta',
        strictSource: false,
        prefs: prefs,
      ),
      ['alpha'],
    );
    service.debugMarkSourceState('beta', blocked: false, keysRotated: false);
    expect(
      service.debugCandidateSourceIds('chapters', prefs: prefs),
      ['alpha', 'beta'],
    );
  });

  test('NotificationRoute round-trips single and multi payloads cleanly', () {
    const route = NotificationRoute(
      type: 'chapters',
      mediaId: 'anilist:101',
      title: 'One Piece',
    );
    final parsed = NotificationRoute.tryParse(route.toPayload());
    expect(parsed, isNotNull);
    expect(parsed!.type, 'chapters');
    expect(parsed.mediaId, 'anilist:101');
    expect(parsed.title, 'One Piece');

    const newsRoute = NotificationRoute(
      type: 'news',
      mediaId: 'anilist:105778',
      title: 'Announcement',
      url: 'https://myanimelist.net/news/1',
      summary: 'Summary text',
    );
    final parsedNews = NotificationRoute.tryParse(newsRoute.toPayload());
    expect(parsedNews?.url, 'https://myanimelist.net/news/1');
    expect(parsedNews?.summary, 'Summary text');
    expect(NotificationRoute.tryParse('{bad'), isNull);
  });

  test('chapter release alerts populate UpdateEventsService and StoryBundle strip',
      () async {
    final media = testMedia(id: 'anilist:77', title: 'Test Manga');
    final entry = testEntry(media: media, status: ReadingStatus.reading);
    await UpdateEventsService.shared.recordChapterReleases([
      const ChapterReleaseAlert(
        entryId: 'anilist:77',
        title: 'Test Manga',
        newChapterCount: 2,
        latestChapterNumber: 15,
      ),
    ]);

    final bundles = StoryBundle.buildFrom(
      stackEntries: [entry],
      newsFeed: const [],
      updateEvents: UpdateEventsService.shared.events,
    );
    expect(bundles, hasLength(1));
    expect(bundles.first.entry.media.id, 'anilist:77');
    expect(bundles.first.panels.first.updateText, contains('15'));
  });

  testWidgets('ContentActionPill renders identical synced labels and menu tooltip',
      (tester) async {
    final entry = testEntry(
      status: ReadingStatus.reading,
      chaptersRead: 12.5,
    );
    var menuTaps = 0;
    var readTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: ContentActionPill(
            tracked: entry,
            activeDownloadCount: 2,
            onMenuTap: () => menuTaps++,
            onReadTap: () => readTaps++,
          ),
        ),
      ),
    );

    expect(find.text('Continue · Ch 12.5'), findsOneWidget);
    expect(find.byTooltip('Menu'), findsOneWidget);
    await tester.tap(find.byTooltip('Menu'));
    await tester.tap(find.text('Continue · Ch 12.5'));
    expect(menuTaps, 1);
    expect(readTaps, 1);
  });

  testWidgets('ContentActionPill expands capsule buttons and opens Source popup',
      (tester) async {
    final library = LibraryRepository();
    await library.load();
    final media = testMedia(id: 'anilist:88', title: 'Menu Test');
    final entry = await library.trackMedia(media, status: ReadingStatus.reading);
    final menuCtx = ContentMenuContext(media: media, library: library);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ContentActionPill(
                tracked: entry,
                menu: menuCtx,
                onReadTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Close menu'), findsOneWidget);
    expect(find.text('Source'), findsOneWidget);
    expect(find.text('Tracking'), findsNothing);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Extras'), findsOneWidget);

    await tester.tap(find.text('Source'));
    await tester.pumpAndSettle();

    expect(find.text('Source Provider'), findsOneWidget);
    expect(find.text('Manual Search'), findsOneWidget);
  });

  testWidgets('DownloadsQueueSheet shows Retry on failed task and flat bar',
      (tester) async {
    late Directory tempDir;
    late LibraryRepository library;
    late AppPreferencesRepository prefs;
    late ChapterDownloadService dl;
    var attempts = 0;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('mangrin_q_ui_');
      library = LibraryRepository();
      await library.load();
      prefs = AppPreferencesRepository();
      await prefs.load();
      dl = ChapterDownloadService(rootDirectoryOverride: tempDir);
      final entry = await library.trackMedia(testMedia(id: 'anilist:55'));
      final ep = DEpisode(
        episodeNumber: '1',
        name: 'Chapter 1',
        url: 'https://source.example/ch1',
      );
      await dl.enqueueChapter(
        entry: entry,
        episode: ep,
        library: library,
        prefs: prefs,
        pageLoader: (_) async {
          attempts++;
          throw StateError('Network down');
        },
      );
      for (var i = 0; i < 40 && dl.activeCount > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    expect(attempts, 1);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: DownloadsQueueSheet(
            downloads: dl,
            library: library,
            prefs: prefs,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Retry failed'), findsOneWidget);
    expect(find.byTooltip('Retry'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.0);
  });

  test('TrailerService rejects stop-word/noise matches and picks official trailer',
      () {
    String videoNode({
      required String id,
      required String title,
      required String channel,
    }) =>
        '{"videoRenderer":{"videoId":"$id","title":{"runs":[{"text":"$title"}]},"ownerText":{"runs":[{"text":"$channel"}]}}}';

    final html =
        '<html><script>var ytInitialData = {"contents":[${[
          videoNode(
            id: 'aaaa1111111',
            title: 'The Greatest Estate Developer Official Trailer',
            channel: 'WEBTOON',
          ),
          videoNode(
            id: 'bbbb2222222',
            title: 'The Beginning After the End Official Trailer Reaction',
            channel: 'Random Reacts',
          ),
          videoNode(
            id: 'cccc3333333',
            title: 'The Beginning After the End Official Trailer',
            channel: 'Tapas',
          ),
          videoNode(
            id: 'dddd4444444',
            title: 'The Beginning After the End AMV Edit Teaser',
            channel: 'Fan Edits',
          ),
        ].join(',')}]};</script></html>';

    final matched = TrailerService.parseYoutubeSearchHtml(
      html,
      'The Beginning After the End',
      formatHint: 'manhwa',
    );
    expect(matched, isNotNull);
    expect(matched!.videoId, 'cccc3333333');
    expect(matched.channel, 'Tapas');
    expect(TrailerService.isOfficialChannel('Tapas Official'), isTrue);
    expect(TrailerService.isOfficialChannel('Random Reacts'), isFalse);

    final stopWordOnly =
        '<html><script>var ytInitialData = {"contents":[${videoNode(id: 'eeee5555555', title: 'The Secret Life Official Trailer', channel: 'WEBTOON')}]};</script></html>';
    expect(
      TrailerService.parseYoutubeSearchHtml(
        stopWordOnly,
        'The Beginning After the End',
      ),
      isNull,
    );
  });
}
