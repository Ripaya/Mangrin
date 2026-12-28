import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/services/voting/nostr_vote_service.dart';
import 'package:mangrin/data/services/voting/vote_models.dart';
import 'package:mangrin/features/content/content_detail_screen.dart';
import 'package:mangrin/features/stack/stack_tab_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMetadataRepository extends MetadataRepository {
  _FakeMetadataRepository(this.onRefresh);

  final Future<MediaItem?> Function(MediaItem media) onRefresh;
  int refreshCalls = 0;

  @override
  Future<MediaItem?> refreshMedia(MediaItem media) async {
    refreshCalls++;
    return onRefresh(media);
  }
}

class _FakeVoteService extends NostrVoteService {
  int fetchCalls = 0;
  bool? lastForceRefresh;

  @override
  Future<VoteTally> fetchVotes(
    MediaItem media, {
    bool forceRefresh = false,
    bool allowNetworkEnrichment = true,
  }) async {
    fetchCalls++;
    lastForceRefresh = forceRefresh;
    return VoteTally(
      upvotes: 1,
      downvotes: 0,
      myVote: TitleVote.none,
      fetchedAt: DateTime.now(),
    );
  }
}

void main() {
  test('LibraryRepository preserves custom shelf order, rename, and delete',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: prefs);
    await library.load();

    expect(library.allCustomTags, ['Pile']);

    await library.addCustomCategory('Zeta');
    await library.addCustomCategory('Alpha');
    expect(library.allCustomTags, ['Pile', 'Zeta', 'Alpha']);

    await library.reorderCustomCategories(['Alpha', 'Pile', 'Zeta']);
    expect(library.allCustomTags, ['Alpha', 'Pile', 'Zeta']);

    await library.renameCustomCategory('Pile', 'Queue');
    expect(library.allCustomTags, ['Alpha', 'Queue', 'Zeta']);

    await library.deleteCustomCategory('Queue');
    expect(library.allCustomTags, ['Alpha', 'Zeta']);

    // Reload from SharedPreferences to verify persistence without alphabetical re-sort or Pile resurrection.
    final reloaded = LibraryRepository(prefs: prefs);
    await reloaded.load();
    expect(reloaded.allCustomTags, ['Alpha', 'Zeta']);
  });

  testWidgets(
      'ContentDetailScreen collapses Sources by default, refreshes metadata only, and pins banner on pull-down',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: prefs);
    await library.load();

    const initialMedia = MediaItem(
      id: 'anilist:42',
      source: 'anilist',
      title: 'Test Series',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      synopsis: 'Old synopsis',
      averageScore: 7.5,
      externalLinks: [
        MediaExternalLink(site: 'MangaDex', url: 'https://mangadex.org/title/42'),
      ],
      siteUrl: 'https://anilist.co/manga/42',
    );
    await library.trackMedia(initialMedia);

    final fakeMetadata = _FakeMetadataRepository(
      (media) async => media.copyWith(
        synopsis: 'Fresh synopsis from refresh',
        averageScore: 9.1,
      ),
    );
    final fakeVotes = _FakeVoteService();

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: ContentDetailScreen(
          media: initialMedia,
          library: library,
          metadata: fakeMetadata,
          voteService: fakeVotes,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Sources section exists (below fold) and starts collapsed.
    final sourcesToggle = find.byKey(const ValueKey('content_sources_toggle'));
    await tester.scrollUntilVisible(
      sourcesToggle,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(sourcesToggle, findsOneWidget);
    final crossFadeBefore = tester.widget<AnimatedCrossFade>(
      find.byWidgetPredicate(
        (w) =>
            w is AnimatedCrossFade &&
            w.secondChild is Padding &&
            find
                .descendant(
                  of: find.byWidget(w),
                  matching: find.text('MangaDex'),
                )
                .evaluate()
                .isNotEmpty,
      ),
    );
    expect(crossFadeBefore.crossFadeState, CrossFadeState.showFirst);

    // Tap Sources toggle to expand.
    await tester.tap(sourcesToggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('MangaDex'), findsOneWidget);

    // Scroll back to top and verify banner stays pinned during pull-down overscroll.
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollable.position.jumpTo(0);
    await tester.pump();

    final gesture = await tester.startGesture(const Offset(300, 300));
    await gesture.moveBy(const Offset(0, 140));
    await tester.pump();

    final pinnedWhilePulling = tester.widget<Transform>(
      find.byKey(const ValueKey('content_pinned_banner_transform')),
    );
    expect(pinnedWhilePulling.transform.getTranslation().y, 0.0);

    // Release to trigger RefreshIndicator.
    await gesture.moveBy(const Offset(0, 140));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(fakeMetadata.refreshCalls, 1);
    expect(fakeVotes.lastForceRefresh, isTrue);
    expect(library.entryFor('anilist:42')?.media.synopsis,
        'Fresh synopsis from refresh');
    expect(library.entryFor('anilist:42')?.media.averageScore, 9.1);

    // Scrolling downward moves the pinned banner upward in lockstep.
    scrollable.position.jumpTo(120);
    await tester.pump();
    final pinnedWhenScrolled = tester.widget<Transform>(
      find.byKey(const ValueKey('content_pinned_banner_transform')),
    );
    expect(pinnedWhenScrolled.transform.getTranslation().y, -120.0);

    // Fresh synopsis renders once scrolled into view.
    await tester.scrollUntilVisible(
      find.text('Fresh synopsis from refresh').first,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Fresh synopsis from refresh'), findsWidgets);
  });

  testWidgets(
      'StackTabView supports inline shelf creation, long-press rename/delete with undo, and drag reorder',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: prefs);
    final appPrefs = AppPreferencesRepository(prefs: prefs);
    await library.load();
    await appPrefs.load();
    await library.addCustomCategory('Action');
    await library.addCustomCategory('Drama');

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: StackTabView(library: library, prefs: appPrefs),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Shelf strip starts immediately beside the + button (not centered).
    final addRect = tester.getRect(find.byKey(const ValueKey('stack_add_shelf_btn')));
    final allShelvesRect = tester.getRect(find.text('All Shelves'));
    expect(allShelvesRect.left - addRect.right, inInclusiveRange(0.0, 22.0));

    // Create new shelf via polished frosted modal sheet (with duplicate validation).
    await tester.tap(find.byKey(const ValueKey('stack_add_shelf_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('New shelf'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('stack_new_shelf_input')),
      'Action',
    );
    await tester.pump();
    expect(find.text('A shelf named "#Action" already exists.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('stack_new_shelf_input')),
      'SciFi',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('stack_new_shelf_submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(library.allCustomTags, ['Pile', 'Action', 'Drama', 'SciFi']);
    expect(find.byKey(const ValueKey('mangrin_active_top_toast')), findsOneWidget);
    expect(find.text('Created shelf #SciFi'), findsOneWidget);
    // Toast is anchored near the top (never behind the bottom nav bar).
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('mangrin_active_top_toast'))).dy,
      lessThan(120.0),
    );
    // Tap to dismiss toast so long-press targets underneath stay clear.
    await tester.tap(find.byKey(const ValueKey('mangrin_active_top_toast')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Long-press and release #Action -> inline Organize, Rename, Delete appear.
    await tester.longPress(find.byKey(const ValueKey('shelf_chip_Action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('shelf_drag_handle_Action')), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf_rename_btn_Action')), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf_delete_btn_Action')), findsOneWidget);

    // Rename #Action -> #Favorites.
    await tester.tap(find.byKey(const ValueKey('shelf_rename_btn_Action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('shelf_rename_input_Action')),
      'Favorites',
    );
    await tester.tap(find.byKey(const ValueKey('shelf_rename_save_Action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(library.allCustomTags, ['Pile', 'Favorites', 'Drama', 'SciFi']);

    // Direct long-press drag reorder: drag #Favorites right past #Drama.
    final favCenter = tester.getCenter(
      find.byKey(const ValueKey('shelf_chip_Favorites')),
    );
    final dramaCenter = tester.getCenter(
      find.byKey(const ValueKey('shelf_chip_Drama')),
    );
    final drag = await tester.startGesture(favCenter);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await drag.moveTo(Offset(dramaCenter.dx + 20, favCenter.dy));
    await tester.pump();
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(library.allCustomTags, ['Pile', 'Drama', 'Favorites', 'SciFi']);

    // Delete #Favorites via long-press menu and undo from snackbar.
    await tester.longPress(find.byKey(const ValueKey('shelf_chip_Favorites')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('shelf_delete_btn_Favorites')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(library.allCustomTags, ['Pile', 'Drama', 'SciFi']);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(library.allCustomTags, ['Pile', 'Drama', 'Favorites', 'SciFi']);
  });
}
