/// A scroll correction the tree cannot make in the layout that measured
/// it, because the frame has spent its correction budget or a FLIP slide
/// runs, is made by a later layout instead of being lost. The rows whose
/// measurement it owes stay unrecorded until then, so the row at the top
/// keeps its place in every frame and a jump to [TreeController.
/// scrollOffsetOf] between the two layouts lands where it should.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'visible_paint_helpers.dart';

Widget _harness(
  TreeController<String, String> controller,
  ScrollController scroll,
  double rowHeight,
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
                return SizedBox(height: rowHeight);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

TreeController<String, String> _controller(
  WidgetTester tester, {
  required int rows,
  TreeAnimationStyle animationStyle = TreeAnimationStyle.disabled,
}) {
  final controller = TreeController<String, String>(
    vsync: tester,
    animationStyle: animationStyle,
  );
  controller.setRoots([
    for (var i = 0; i < rows; i++) TreeNode(key: "r$i", data: "r$i"),
  ]);
  return controller;
}

RenderSliverTree<String, String> _render(WidgetTester tester) {
  return tester.renderObject<RenderSliverTree<String, String>>(
    find.byType(SliverTree<String, String>),
  );
}

/// [key]'s visible band in the viewport as `(top, bottom)`, or null when
/// none of it is painted.
(double, double)? _band(WidgetTester tester, String key) {
  final render = _render(tester);
  final box = render.getChildForNode(key);
  if (box == null) {
    return null;
  }
  final visible = visiblePaintedRect(render, box);
  if (visible == null) {
    return null;
  }
  return (visible.top, visible.bottom);
}

/// Pumps frames until no layout runs, recording [key]'s band after each.
Future<List<(double, double)?>> _bandsUntilQuiet(
  WidgetTester tester,
  String key,
) async {
  final bands = <(double, double)?>[];
  for (var i = 0; i < 10; i++) {
    final layouts = _render(tester).debugPerformLayoutCount;
    await tester.pump();
    bands.add(_band(tester, key));
    if (_render(tester).debugPerformLayoutCount == layouts) {
      break;
    }
  }
  return bands;
}

void main() {
  testWidgets(
    "a correction the frame's budget refuses is made by the next frame's "
    "layout, and the row at the top keeps its place throughout",
    (tester) async {
      final controller = _controller(tester, rows: 2000);
      addTearDown(controller.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_harness(controller, scroll, 12));
      await tester.pumpAndSettle();

      final layouts = _render(tester).debugPerformLayoutCount;
      scroll.jumpTo(controller.scrollOffsetOf("r1000")!);
      await tester.pump();
      expect(
        _render(tester).debugPerformLayoutCount - layouts,
        3,
        reason:
            "setup sanity: the jump's frame spends its correction budget, "
            "two corrections and a third layout",
      );
      final jumpFrame = _band(tester, "r1000");
      final later = await _bandsUntilQuiet(tester, "r1000");

      expect(
        [jumpFrame, ...later],
        everyElement((0.0, 12.0)),
        reason: "r1000 stays at the top in every frame: $jumpFrame, $later",
      );
      expect(
        scroll.position.pixels,
        controller.scrollOffsetOf("r1000"),
        reason:
            "the scroll position is r1000's offset by the heights the "
            "tree has recorded, so nothing is owed any more",
      );
    },
  );

  testWidgets(
    "a jump to scrollOffsetOf between the refused frame and the next lands "
    "its row at the top",
    (tester) async {
      final controller = _controller(tester, rows: 2000);
      addTearDown(controller.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_harness(controller, scroll, 12));
      await tester.pumpAndSettle();

      final layouts = _render(tester).debugPerformLayoutCount;
      scroll.jumpTo(controller.scrollOffsetOf("r1000")!);
      await tester.pump();
      expect(
        _render(tester).debugPerformLayoutCount - layouts,
        3,
        reason: "setup sanity: the jump's frame spends its budget",
      );

      scroll.jumpTo(controller.scrollOffsetOf("r1020")!);
      await tester.pump();
      await _bandsUntilQuiet(tester, "r1020");

      expect(_band(tester, "r1020"), (0.0, 12.0));
    },
  );

  testWidgets("a correction refused while a slide runs is made after it", (
    tester,
  ) async {
    final controller = _controller(
      tester,
      rows: 2000,
      animationStyle: TreeAnimationStyle.uniform(
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
      ),
    );
    addTearDown(controller.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_harness(controller, scroll, 12));
    await tester.pumpAndSettle();
    controller.reorderRoots(["r1", "r0", for (var i = 2; i < 2000; i++) "r$i"]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(
      controller.hasActiveSlides,
      isTrue,
      reason: "setup sanity: the jump happens while a slide runs",
    );

    scroll.jumpTo(controller.scrollOffsetOf("r1000")!);
    await tester.pump();
    final jumpFrame = _band(tester, "r1000");
    await tester.pumpAndSettle();

    expect(
      (jumpFrame, _band(tester, "r1000")),
      ((0.0, 12.0), (0.0, 12.0)),
      reason: "r1000 is at the top in the jump's frame and once it settles",
    );
  });

  testWidgets(
    "rows taller than the estimate whose measurement waits for the slide to "
    "end paint nothing over the viewport",
    (tester) async {
      final controller = _controller(
        tester,
        rows: 400,
        animationStyle: TreeAnimationStyle.uniform(
          duration: const Duration(milliseconds: 300),
          curve: Curves.linear,
        ),
      );
      addTearDown(controller.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_harness(controller, scroll, 100));
      await tester.pumpAndSettle();
      controller.reorderRoots([
        "r1",
        "r0",
        for (var i = 2; i < 400; i++) "r$i",
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));

      scroll.jumpTo(controller.scrollOffsetOf("r200")!);
      await tester.pump();
      final above = [
        for (var i = 190; i < 200; i++)
          if (_render(tester).getChildForNode("r$i") != null) "r$i",
      ];
      expect(
        above,
        isNotEmpty,
        reason:
            "setup sanity: rows above the top are built, so their "
            "measurement was taken while the slide ran",
      );

      expect(_band(tester, "r200"), (
        0.0,
        100.0,
      ), reason: "r200 is at the top in the jump's frame");
      expect(
        {for (final key in above) key: _band(tester, key)}
          ..removeWhere((key, band) {
            return band == null;
          }),
        isEmpty,
        reason: "no row above r200 paints into the viewport",
      );
      await tester.pumpAndSettle();
      expect(_band(tester, "r200"), (
        0.0,
        100.0,
      ), reason: "r200 is at the top once the slide has ended");
    },
  );
}
