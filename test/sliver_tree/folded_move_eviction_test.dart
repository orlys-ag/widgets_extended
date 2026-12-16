/// A row that a move hides under a folded parent loses its element in the
/// frame that hides it when nothing slides it there, and keeps it for its
/// slide when something does.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';

const _fe1From = <Node>[
  Node("on", [Node("ana"), Node("bo")]),
  Node("off", [Node("cy")]),
];

const _fe1To = <Node>[
  Node("on", [Node("ana")]),
  Node("off", [Node("bo"), Node("cy")]),
];

/// Pumps [from] under [style], checks [key] is shown, then pumps [to].
Future<void> _syncHiding(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  required Set<String> folded,
  required String key,
  TreeAnimationStyle style = TreeAnimationStyle.disabled,
}) async {
  await tester.pumpWidget(foldedTree(roots: from, folded: folded, style: style));
  expect(
    find.text(key, skipOffstage: false),
    findsOneWidget,
    reason: "setup sanity: $key is shown before the sync",
  );
  await tester.pumpWidget(foldedTree(roots: to, folded: folded, style: style));
}

/// A [SliverTree] over a controller with roots `a(x)` expanded and `b(c)`
/// collapsed, every row 40 tall, under [TreeAnimationStyle.disabled].
Future<TreeController<String, String>> _pumpCollapsedTarget(
  WidgetTester tester, {
  TreeReorderController<String> Function(
    TreeController<String, String> controller,
  )?
  reorder,
}) async {
  final controller = TreeController<String, String>(
    vsync: tester,
    animationStyle: TreeAnimationStyle.disabled,
  );
  addTearDown(controller.dispose);
  controller.setRoots([
    const TreeNode(key: "a", data: "a"),
    const TreeNode(key: "b", data: "b"),
  ]);
  controller.setChildren("a", [const TreeNode(key: "x", data: "x")]);
  controller.setChildren("b", [const TreeNode(key: "c", data: "c")]);
  controller.expand(key: "a", animate: false);
  Widget row(BuildContext context, String key, int depth) {
    return SizedBox(height: 40, child: Text(key));
  }

  final reorderController = reorder?.call(controller);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            if (reorderController == null)
              SliverTree<String, String>(
                controller: controller,
                nodeBuilder: row,
              )
            else
              SliverReorderableTree<String, String>(
                controller: controller,
                reorderController: reorderController,
                showDragProxy: false,
                nodeBuilder: row,
              ),
          ],
        ),
      ),
    ),
  );
  expect(
    find.text("x", skipOffstage: false),
    findsOneWidget,
    reason: "setup sanity: x is shown under a",
  );
  return controller;
}

void main() {
  testWidgets(
    "FE1 under TreeAnimationStyle.disabled the sync hiding bo under folded "
    "off disposes bo in that frame",
    (tester) async {
      await _syncHiding(
        tester,
        from: _fe1From,
        to: _fe1To,
        folded: const {"off"},
        key: "bo",
      );
      expect(find.text("bo", skipOffstage: false), findsNothing);
    },
    skip: true,
  );

  testWidgets(
    "FE2 under TreeAnimationStyle.disabled the sync hiding x under folded b "
    "disposes x in that frame",
    (tester) async {
      await _syncHiding(
        tester,
        from: const [
          Node("a", [Node("x"), Node("y")]),
          Node("b", [Node("z")]),
        ],
        to: const [
          Node("a", [Node("y")]),
          Node("b", [Node("z"), Node("x")]),
        ],
        folded: const {"b"},
        key: "x",
      );
      expect(find.text("x", skipOffstage: false), findsNothing);
    },
    skip: true,
  );

  testWidgets(
    "FE3 under TreeAnimationStyle.disabled moveNode into a collapsed parent "
    "disposes the row in that frame",
    (tester) async {
      final controller = await _pumpCollapsedTarget(tester);
      controller.moveNode("x", "b", animate: true);
      await tester.pump();
      expect(
        controller.isVisible("x"),
        isFalse,
        reason: "setup sanity: the move hid x",
      );
      expect(find.text("x", skipOffstage: false), findsNothing);
    },
    skip: true,
  );

  testWidgets(
    "FE4 under TreeAnimationStyle.disabled a drag dropped into a collapsed "
    "parent disposes the row in that frame",
    (tester) async {
      late TreeReorderController<String> reorder;
      final controller = await _pumpCollapsedTarget(
        tester,
        reorder: (treeController) {
          reorder = TreeReorderController<String>(
            treeController: treeController,
            vsync: tester,
          );
          addTearDown(reorder.dispose);
          return reorder;
        },
      );
      final render = tester.renderObject<RenderSliverTree<String, String>>(
        find.byType(SliverTree<String, String>),
      );
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      final origin = tester.getTopLeft(find.byType(CustomScrollView));
      final started = reorder.startDrag(
        key: "x",
        renderPort: render,
        scrollable: scrollable,
        pointerGlobal: origin + const Offset(200, 60),
      );
      expect(started, isTrue, reason: "setup sanity: the drag started");
      reorder.updateDrag(origin + const Offset(200, 100));
      await tester.pump();
      reorder.updateDrag(origin + const Offset(200, 100));
      final target = reorder.currentTarget;
      expect(
        (target?.targetKey, target?.zone),
        ("b", TreeDropZone.into),
        reason: "setup sanity: the pointer is in b's middle band",
      );
      reorder.endDrag();
      await tester.pump();
      expect(
        controller.getParent("x"),
        "b",
        reason: "setup sanity: the drop moved x into b",
      );
      expect(
        controller.isVisible("x"),
        isFalse,
        reason: "setup sanity: the drop hid x",
      );
      expect(find.text("x", skipOffstage: false), findsNothing);
    },
    skip: true,
  );

  testWidgets("FE5 an instant collapse disposes the rows it hides in that "
      "frame", (tester) async {
    final controller = await _pumpCollapsedTarget(tester);
    controller.collapse(key: "a", animate: false);
    await tester.pump();
    expect(find.text("x", skipOffstage: false), findsNothing);
  });

  testWidgets(
    "FE6 under the uniform style the hidden row leaves with its slide",
    (tester) async {
      await tester.pumpWidget(
        foldedTree(roots: _fe1From, folded: const {"off"}),
      );
      await tester.pumpWidget(foldedTree(roots: _fe1To, folded: const {"off"}));
      await tester.pump();
      for (var k = 1; k <= 4; k++) {
        await tester.pump(const Duration(microseconds: 31250));
      }
      final e4 = sampleFolded(tester, ["bo"], "e4").rows["bo"]!;
      expect(e4.found, 1, reason: "bo is found at e4");
      expect(
        e4.painted?.height ?? 0.0,
        greaterThan(0.01),
        reason: "bo is painted at e4",
      );
      await tester.pump(const Duration(milliseconds: 275));
      expect(find.text("bo", skipOffstage: false), findsNothing);
    },
  );
}
