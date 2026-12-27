import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/features/home/widgets/expandable_media_section.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  List<MediaItem> buildItems(int count) => List.generate(
        count,
        (i) => MediaItem(
          id: 'anilist:${i + 1}',
          source: 'anilist',
          title: 'Manga Item ${i + 1}',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
        ),
      );

  testWidgets(
    'ExpandableMediaSection expands and collapses smoothly without blank void or overscroll',
    (tester) async {
      final library = LibraryRepository();
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              controller: scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverList(
                  delegate: SliverChildListDelegate([
                    const SizedBox(height: 160),
                    ExpandableMediaSection(
                      key: const ValueKey('home_famous'),
                      title: 'Famous',
                      items: buildItems(20),
                      library: library,
                      layout: ContentViewLayout.list,
                    ),
                    const SizedBox(height: 96),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('Manga Item 20'), findsNothing);

      // Expand
      await tester.ensureVisible(find.text('Show more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show more'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Show less'), findsOneWidget);
      expect(find.text('Manga Item 20', skipOffstage: false), findsOneWidget);
      await tester.pumpAndSettle();

      // Scroll down to Show less at the bottom of the expanded section
      final maxExpanded = scrollController.position.maxScrollExtent;
      scrollController.jumpTo(maxExpanded);
      await tester.pumpAndSettle();

      // Collapse from bottom
      await tester.tap(find.text('Show less'));
      await tester.pump();
      // Mid-collapse: extra items remain mounted so there is no blank void
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Manga Item 20', skipOffstage: false), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('Manga Item 20'), findsNothing);
      expect(
        scrollController.offset,
        lessThanOrEqualTo(scrollController.position.maxScrollExtent + 0.5),
      );
      expect(scrollController.offset, greaterThanOrEqualTo(0.0));

      // Rapid toggle reversal settles cleanly in expanded state
      await tester.tap(find.text('Show more'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Show less'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(find.text('Manga Item 20', skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ExpandableMediaSection stays alive and collapses cleanly in grid layout',
    (tester) async {
      final library = LibraryRepository();
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              controller: scrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverList(
                  delegate: SliverChildListDelegate([
                    const SizedBox(height: 180),
                    ExpandableMediaSection(
                      key: const ValueKey('home_grid'),
                      title: 'Best',
                      items: buildItems(20),
                      library: library,
                      layout: ContentViewLayout.grid,
                      gridColumns: 3,
                    ),
                    const SizedBox(height: 96),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Show more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();

      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);

      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('Manga Item 20'), findsNothing);
      expect(
        scrollController.offset,
        lessThanOrEqualTo(scrollController.position.maxScrollExtent + 0.5),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
