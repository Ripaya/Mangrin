import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/features/stack/stack_tab_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Stack renders every stored entry', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    for (var i = 0; i < 40; i++) {
      await library.trackMedia(
        MediaItem(
          id: 'anilist:stack-$i',
          source: 'anilist',
          title: 'Stack Title $i',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
        ),
        status: ReadingStatus.values[i % ReadingStatus.values.length],
      );
    }

    // Reload from persisted JSON to verify nothing is dropped on startup.
    final reloaded = LibraryRepository();
    await reloaded.load();
    expect(reloaded.entries, hasLength(40));

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: StackTabView(library: reloaded, prefs: prefs),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Stack Title 39'), findsOneWidget);
    final scrollable = find.byType(CustomScrollView);
    await tester.dragUntilVisible(
      find.text('Stack Title 0'),
      scrollable,
      const Offset(0, -400),
    );
    expect(find.text('Stack Title 0'), findsOneWidget);
  });
}
