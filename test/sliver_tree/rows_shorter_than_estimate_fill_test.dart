/// Rows shorter than the height layout assumes for a row it has not
/// measured ([TreeController.defaultExtent]) leave no part of the viewport
/// unpainted. Layout picks the rows to build from that guess; once it has
/// measured them, it builds the rows their real heights bring on screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'visible_paint_helpers.dart';

const double _kRow = 12.0;

Widget _harness(
  TreeController<String, String> controller,
  ScrollController scroll,
) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        height: 600,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverTree<String, String>(
              controller: controller,
              nodeBuilder: (context, key, depth) {
                return const SizedBox(height: _kRow);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

TreeController<String, String> _controller(WidgetTester tester) {
  final controller = TreeController<String, String>(
    vsync: tester,
    animationStyle: TreeAnimationStyle.disabled,
  );
  controller.setRoots([
    for (var i = 0; i < 2000; i++) TreeNode(key: "r$i", data: "r$i"),
  ]);
  return controller;
}

RenderSliverTree<String, String> _render(WidgetTester tester) {
  return tester.renderObject<RenderSliverTree<String, String>>(
    find.byType(SliverTree<String, String>),
  );
}

void main() {
  testWidgets(
    "the first layout of rows shorter than the estimate paints the whole "
    "viewport",
    (tester) async {
      final controller = _controller(tester);
      addTearDown(controller.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_harness(controller, scroll));

      expect(
        controller.extentOf("r1999"),
        allOf(TreeController.defaultExtent, greaterThan(_kRow)),
        reason:
            "setup sanity: a row layout has not measured is guessed taller "
            "than the rows are",
      );
      expect(
        unpaintedBands(_render(tester)),
        isEmpty,
        reason: "every row the viewport shows is built and painted",
      );
    },
  );

  testWidgets("a jump into rows not measured yet paints the whole viewport", (
    tester,
  ) async {
    final controller = _controller(tester);
    addTearDown(controller.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_harness(controller, scroll));
    await tester.pumpAndSettle();

    scroll.jumpTo(controller.scrollOffsetOf("r1000")!);
    await tester.pump();

    expect(
      controller.extentOf("r1100"),
      TreeController.defaultExtent,
      reason:
          "setup sanity: the rows past the jump's viewport are still "
          "unmeasured",
    );
    expect(
      unpaintedBands(_render(tester)),
      isEmpty,
      reason: "every row the viewport shows is built and painted",
    );
  });
}
