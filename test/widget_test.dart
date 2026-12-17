import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'Header renders mangrin wordmark with brand colors, search button, and collapses on scroll',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MangrinApp());
    await tester.pump();

    // Header has the animated mangrin wordmark and bold search button.
    final wordmarkFinder = find.byKey(const ValueKey('mangrin_wordmark'));
    expect(wordmarkFinder, findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);

    // Verify "mang" is primary (#E00001) and "rin" contrasts light background (#000000).
    final richText = tester.widget<RichText>(
      find.descendant(of: wordmarkFinder, matching: find.byType(RichText)),
    );
    final rootSpan = richText.text as TextSpan;
    final mangSpan = rootSpan.children![0] as TextSpan;
    final rinSpan = rootSpan.children![1] as TextSpan;
    expect(mangSpan.text, 'mang');
    expect(mangSpan.style?.color, MangrinColors.brandPrimary);
    expect(rinSpan.text, 'rin');
    expect(rinSpan.style?.color, MangrinColors.brandDarkBackground);

    // Scrolling up (dragging list upward) collapses the header completely.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(wordmarkFinder, findsNothing);
    expect(find.byIcon(Icons.search_rounded), findsNothing);
  });

  testWidgets(
      'Floating capsule nav bar shows only active tab label and switches smoothly',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MangrinApp());
    await tester.pump();

    // Initial state: Home label is visible; Stack and You show icons only.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Stack'), findsNothing);
    expect(find.text('You'), findsNothing);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    expect(find.byIcon(Icons.layers_rounded), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);

    // Switch to Stack.
    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Home'), findsNothing);
    expect(find.text('Stack'), findsOneWidget);
    expect(find.text('You'), findsNothing);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.layers_rounded), findsNothing);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);

    // Switch to You.
    await tester.tap(find.byIcon(Icons.person_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('You'), findsOneWidget);
    expect(find.text('Stack'), findsNothing);
    expect(find.byIcon(Icons.layers_rounded), findsOneWidget);
  });

  testWidgets('Search button opens global search sheet',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MangrinApp());
    await tester.pump();

    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(TextField), findsOneWidget);
  });
}
