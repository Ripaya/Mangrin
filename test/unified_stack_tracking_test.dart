import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/history_service.dart';
import 'package:mangrin/data/services/tracking_sync_service.dart';
import 'package:mangrin/features/content/widgets/content_action_pill.dart';
import 'package:mangrin/features/content/widgets/content_menu_launcher.dart';
import 'package:mangrin/features/reader/services/reading_session_launcher.dart';
import 'package:mangrin/features/stack/stack_tab_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _media({
  String id = 'anilist:500',
  String title = 'Unified Series',
  PublishingStatus publishingStatus = PublishingStatus.finished,
  int? totalChapters = 10,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: MediaFormat.manga,
    publishingStatus: publishingStatus,
    totalChapters: totalChapters,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await HistoryService.shared.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Rule 1: Single Source of Truth & Instant Auto-Save', () {
    test('StackEntry defaults to Plan to Read when fresh and Reading when already started', () async {
      final library = LibraryRepository();
      await library.load();

      final fresh = _media(id: 'anilist:1', title: 'Fresh');
      final StackEntry savedFresh = await library.trackMedia(fresh);
      expect(savedFresh.inStack, isTrue);
      expect(savedFresh.status, ReadingStatus.planToRead);
      expect(savedFresh.customTags, isEmpty);

      final started = _media(id: 'anilist:2', title: 'Started');
      await library.ensureState(started, chaptersRead: 3);
      final savedStarted = await library.trackMedia(started);
      expect(savedStarted.inStack, isTrue);
      expect(savedStarted.status, ReadingStatus.reading);
      expect(savedStarted.chaptersRead, 3);
      expect(savedStarted.startDate, isNotNull);
    });

    testWidgets('1-tap Save on ContentActionPill saves immediately; tapping again opens Stack sheet', (tester) async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load()]);
      final media = _media(id: 'anilist:55');

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: library,
              builder: (context, _) => ContentActionPill(
                tracked: library.stateFor(media.id),
                menu: ContentMenuContext(
                  media: media,
                  library: library,
                  prefs: prefs,
                ),
                onReadTap: () {},
              ),
            ),
          ),
        ),
      );

      expect(library.isTracked(media.id), isFalse);
      await tester.tap(find.byKey(const ValueKey('action_pill_save')));
      await tester.pumpAndSettle();

      // Saved immediately as Plan to Read with no popup confirmation required.
      expect(library.isTracked(media.id), isTrue);
      expect(library.entryFor(media.id)?.status, ReadingStatus.planToRead);
      expect(find.text('In Stack'), findsNothing);

      // Tapping again opens the unified Stack sheet.
      await tester.tap(find.byKey(const ValueKey('action_pill_save')));
      await tester.pumpAndSettle();
      expect(find.text('In Stack'), findsOneWidget);
      expect(find.text('Save Locally'), findsNothing);
    });
  });

  group('Rule 2: Automatic Tracking Transitions', () {
    test('starting reading promotes saved Plan to Read to Reading; finishing auto-completes respecting setting', () async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load()]);
      final media = _media(
        id: 'anilist:77',
        publishingStatus: PublishingStatus.finished,
        totalChapters: 10,
      );
      await library.trackMedia(media);
      expect(library.entryFor(media.id)?.status, ReadingStatus.planToRead);

      // Start reading moves Plan to Read -> Reading and sets startDate.
      await TrackingSyncService.markReadingStarted(
        mediaId: media.id,
        library: library,
        prefs: prefs,
        anilistAuth: null,
      );
      final reading = library.entryFor(media.id)!;
      expect(reading.status, ReadingStatus.reading);
      expect(reading.startDate, isNotNull);

      // With autoCompleteOnFinish = false, reaching final chapter stays Reading.
      await prefs.setAutoCompleteOnFinish(false);
      await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 10,
        chapterKey: 'ch:10',
        library: library,
        prefs: prefs,
        anilistAuth: null,
      );
      expect(library.entryFor(media.id)?.status, ReadingStatus.reading);
      expect(library.entryFor(media.id)?.chaptersRead, 10);

      // With autoCompleteOnFinish = true, finishing local-only title moves to Completed.
      await prefs.setAutoCompleteOnFinish(true);
      await TrackingSyncService.syncReadingProgress(
        mediaId: media.id,
        chaptersRead: 10,
        chapterKey: 'ch:10',
        library: library,
        prefs: prefs,
        anilistAuth: null,
      );
      expect(library.entryFor(media.id)?.status, ReadingStatus.completed);
      expect(library.entryFor(media.id)?.endDate, isNotNull);
    });

    test('unsaved titles stay unsaved while quietly recording read progress in History', () async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load(), HistoryService.shared.load()]);
      await HistoryService.shared.clearAll();

      final unsaved = _media(id: 'anilist:99', title: 'Quiet Title');
      const source = Source(
        id: 'mahomi:test',
        name: 'Test',
        baseUrl: '',
        itemType: ItemType.manga,
      );
      final ctrl = ReadingSessionLauncher.buildController(
        media: unsaved,
        source: source,
        orderedChapters: [
          DEpisode(name: 'Chapter 1', url: 'https://example.com/1'),
        ],
        initialChapterIndex: 0,
        library: library,
        prefs: prefs,
      );
      await Future<void>.delayed(Duration.zero);
      ctrl.dispose();

      expect(library.isTracked(unsaved.id), isFalse);
      expect(
        HistoryService.shared.entries.any(
          (e) => e.media.id == unsaved.id && e.type == HistoryEventType.read,
        ),
        isTrue,
      );
    });
  });

  group('Rules 3, 4 & 5: Status vs Shelves, Extras cleanup & hidden unlinked AniList', () {
    testWidgets('signed-out ContentTrackingSheet hides AniList completely and collapses Details', (tester) async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load()]);
      final media = _media(id: 'anilist:303');

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => ContentTrackingSheet.show(
                  context,
                  ContentMenuContext(
                    media: media,
                    library: library,
                    prefs: prefs,
                    anilistAuth: null,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // AniList is completely hidden when signed out.
      expect(find.textContaining('AniList'), findsNothing);
      expect(find.textContaining('Sign in'), findsNothing);
      expect(find.text('Save Locally'), findsNothing);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Shelves'), findsOneWidget);
      expect(find.text('Details & Progress'), findsOneWidget);

      // Tapping Status saves immediately and closes nothing.
      await tester.tap(find.text('Reading'));
      await tester.pumpAndSettle();
      expect(library.entryFor(media.id)?.status, ReadingStatus.reading);

      // Tapping a Shelf assigns it without overwriting Status.
      await tester.tap(find.text('#Pile'));
      await tester.pumpAndSettle();
      expect(library.entryFor(media.id)?.customTags, ['Pile']);
      expect(library.entryFor(media.id)?.status, ReadingStatus.reading);
    });

    testWidgets('ContentExtrasSheet has no shelf/category assignment controls', (tester) async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load()]);
      final media = _media(id: 'anilist:404');

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => ContentExtrasSheet.show(
                  context,
                  ContentMenuContext(
                    media: media,
                    library: library,
                    prefs: prefs,
                  ),
                ),
                child: const Text('Extras'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Extras'));
      await tester.pumpAndSettle();

      expect(find.text('Categories'), findsNothing);
      expect(find.text('Shelves'), findsNothing);
      expect(find.text('New category'), findsNothing);
      expect(find.text('Notes & Extras'), findsOneWidget);
      expect(find.text('Save Notes'), findsOneWidget);
    });

    testWidgets('empty StackTabView guides user and offers Browse Home action', (tester) async {
      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      await Future.wait([library.load(), prefs.load()]);
      var browsedHome = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: StackTabView(
              library: library,
              prefs: prefs,
              onBrowseHome: () => browsedHome = true,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Your Stack is empty'), findsOneWidget);
      expect(find.text('Browse Home'), findsOneWidget);
      await tester.tap(find.text('Browse Home'));
      expect(browsedHome, isTrue);
    });
  });
}
