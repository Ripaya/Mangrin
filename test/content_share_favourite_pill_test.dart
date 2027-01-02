import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/features/content/widgets/content_action_buttons_pill.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('ContentShareFavouritePill triggers share and favourite toggle', (
    tester,
  ) async {
    var shares = 0;
    var fav = false;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          theme: MangrinTheme.dark(),
          home: Scaffold(
            body: Center(
              child: ContentShareFavouritePill(
                isFavourite: fav,
                onShare: () => shares++,
                onToggleFavourite: () => setState(() => fav = !fav),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.share_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('content_share_button')));
    await tester.pump();
    expect(shares, 1);

    await tester.tap(find.byKey(const ValueKey('content_favourite_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(fav, isTrue);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
  });
}
