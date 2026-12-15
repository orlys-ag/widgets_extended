/// The debug check that an unbuilt row is off-screen holds rows to what
/// layout admission guarantees. Admission's paint floor leaves rows whose
/// extent is animating to the budget views, which charge each its full
/// extent, so a large expand mounts no more rows than the budget allows and
/// the entering rows past them stay unbuilt while they are packed on screen
/// at small extents. The check must not report those rows as holes, also
/// while an unrelated slide runs and arms it.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

const int _kChildren = 200;

TreeNode<String, String> _node(String key) {
  return TreeNode(key: key, data: key);
}

/// Entering rows with a positive extent whose span meets the viewport and
/// that have no render box.
List<String> _unbuiltEnteringRowsOnScreen(
  WidgetTester tester,
  TreeController<String, String> controller,
) {
  final render = tester.renderObject<RenderSliverTree<String, String>>(
    find.byType(SliverTree<String, String>),
  );
  final top = render.constraints.scrollOffset;
  final bottom = top + render.constraints.remainingPaintExtent;
  var structural = 0.0;
  final unbuilt = <String>[];
  for (final key in controller.visibleNodes) {
    final extent = controller.getCurrentExtent(key);
    final painted = structural + controller.getSlideDelta(key);
    if (controller.isAnimating(key) &&
        extent > 0 &&
        painted + extent > top &&
        painted < bottom &&
        render.getChildForNode(key) == null) {
      unbuilt.add(key);
    }
    structural += extent;
  }
  return unbuilt;
}

void main() {
  testWidgets(
    "a large expand while a slide runs reports no hole for its entering rows",
    (tester) async {
      final controller = TreeController<String, String>(
        vsync: tester,
        animationStyle: TreeAnimationStyle.uniform(
          duration: const Duration(milliseconds: 240),
          curve: Curves.linear,
        ),
      );
      addTearDown(controller.dispose);
      controller.setRoots([_node("a"), _node("big")]);
      controller.setChildren("a", [_node("x"), _node("y")]);
      controller.setChildren("big", [
        for (var i = 0; i < _kChildren; i++) _node("k$i"),
      ]);
      controller.expand(key: "a", animate: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverTree<String, String>(
                  controller: controller,
                  nodeBuilder: (context, key, depth) {
                    return const SizedBox(height: 40);
                  },
                ),
              ],
            ),
          ),
        ),
      );

      controller.reorderChildren("a", ["y", "x"]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        controller.hasActiveSlides,
        isTrue,
        reason: "setup sanity: a slide runs, which arms the check",
      );
      controller.expand(key: "big");

      var framesWithUnbuiltRows = 0;
      final errors = <Object>[];
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (_unbuiltEnteringRowsOnScreen(tester, controller).isNotEmpty) {
          framesWithUnbuiltRows++;
        }
        final error = tester.takeException();
        if (error != null) {
          errors.add(error);
        }
      }
      expect(
        framesWithUnbuiltRows,
        greaterThan(0),
        reason:
            "setup sanity: entering rows past the admitted ones are on "
            "screen and unbuilt in some frame",
      );
      expect(
        errors,
        isEmpty,
        reason: "no frame reports an entering row as a hole: $errors",
      );
      await tester.pumpAndSettle();
    },
  );
}
