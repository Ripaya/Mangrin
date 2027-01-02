import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/features/shell/widgets/mangrin_floating_nav_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'MangrinFloatingNavBar responds to tap, horizontal drag scrub, and long press',
      (tester) async {
    MangrinTab selected = MangrinTab.home;
    MangrinTab? longPressed;

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: MangrinFloatingNavBar(
                  currentTab: selected,
                  onTabSelected: (tab) => setState(() => selected = tab),
                  onTabLongPressed: (tab) => longPressed = tab,
                ),
              ),
            );
          },
        ),
      ),
    );

    // Tap Stack icon (middle slot).
    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pumpAndSettle();
    expect(selected, MangrinTab.stack);

    // Drag horizontally right from center across the slot boundary to You.
    final navCenter = tester.getCenter(find.byType(MangrinFloatingNavBar));
    final gesture = await tester.startGesture(navCenter);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected, MangrinTab.you);

    // Long-press Home slot (left side).
    final homeIcon = find.byIcon(Icons.home_rounded);
    await tester.longPress(homeIcon);
    await tester.pumpAndSettle();
    expect(longPressed, MangrinTab.home);
  });
}
