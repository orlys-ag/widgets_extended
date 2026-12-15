/// A row that is not animating is built wherever the viewport shows it,
/// even below rows whose extents animate: admission leaves those rows to
/// its budget, but it carries the paint floor past them rather than
/// stopping at the first one. Here a scroll during an expand brings the
/// rows after the expanding subtree on screen for the first time.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'visible_paint_helpers.dart';

void main() {
  testWidgets(
    "still rows a scroll brings on screen below an expanding subtree are "
    "painted",
    (tester) async {
      final controller = TreeController<String, String>(
        vsync: tester,
        animationStyle: TreeAnimationStyle.uniform(
          duration: const Duration(milliseconds: 1000),
          curve: Curves.linear,
        ),
      );
      addTearDown(controller.dispose);
      controller.setRoots([
        for (var i = 0; i < 100; i++) TreeNode(key: "r$i", data: "r$i"),
      ]);
      controller.setChildren("r3", [
        for (var i = 0; i < 200; i++) TreeNode(key: "c$i", data: "c$i"),
      ]);
      final scroll = ScrollController(initialScrollOffset: 2400);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 600,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  SliverTree<String, String>(
                    controller: controller,
                    nodeBuilder: (context, key, depth) {
                      return const SizedBox(height: 48);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderSliverTree<String, String>>(
        find.byType(SliverTree<String, String>),
      );
      expect(
        [for (var i = 4; i < 13; i++) render.getChildForNode("r$i")].nonNulls,
        isEmpty,
        reason: "setup sanity: r4 to r12 have never been built",
      );

      controller.expand(key: "r3");
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        controller.getCurrentExtent("c199"),
        lessThan(48.0),
        reason: "setup sanity: the subtree is still growing",
      );
      // r4's current top: four roots, then the children at their animated
      // extents.
      var subtreeEnd = 4 * 48.0;
      for (var i = 0; i < 200; i++) {
        subtreeEnd += controller.getCurrentExtent("c$i");
      }

      scroll.jumpTo(subtreeEnd - 150);
      await tester.pump();

      final unpainted = [
        for (var i = 4; i < 13; i++)
          if (render.getChildForNode("r$i") case final box?
              when visiblePaintedRect(render, box) != null)
            null
          else
            "r$i",
      ].nonNulls.toList();
      expect(
        unpainted,
        isEmpty,
        reason:
            "every still row the viewport shows below the subtree is "
            "painted",
      );
      await tester.pumpAndSettle();
    },
  );
}
