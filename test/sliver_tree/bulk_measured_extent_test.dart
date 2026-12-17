/// The bulk-only fast path places every row from prefix sums of full
/// extents built when a bulk animation starts, while the rows an expandAll
/// shows are measured later; these tests pin that the rows below them, and
/// the sliver's extent, follow the measured heights on every frame, in the
/// tree that measures them and in another tree on the same controller.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// Every row's height, which differs from [TreeController.defaultExtent],
/// the extent the layout assumes for a row it has not measured.
const double _rowHeight = 40;

/// The frame length the tests sample at: a tenth of the expandAll.
const Duration _tenth = Duration(milliseconds: 30);

/// A controller whose expandAll runs 300 ms on a linear curve, with roots
/// `p`, its children `p1` and `p2`, `p` collapsed, then [roots] roots
/// `r0`, `r1` and on.
TreeController<String, String> _controller(
  WidgetTester tester, {
  required int roots,
}) {
  final controller = TreeController<String, String>(
    vsync: tester,
    animationStyle: const TreeAnimationStyle(
      expandCollapse: TreeAnimationSpec(
        duration: Duration(milliseconds: 300),
        curve: Curves.linear,
      ),
    ),
  );
  addTearDown(controller.dispose);
  controller.setRoots([
    const TreeNode(key: "p", data: "p"),
    for (var i = 0; i < roots; i++) TreeNode(key: "r$i", data: "r$i"),
  ]);
  controller.setChildren("p", const [
    TreeNode(key: "p1", data: "p1"),
    TreeNode(key: "p2", data: "p2"),
  ]);
  return controller;
}

Widget _scrollView(
  TreeController<String, String> controller, {
  Key? key,
  double initialScrollOffset = 0,
}) {
  final scrollController = ScrollController(
    initialScrollOffset: initialScrollOffset,
  );
  return CustomScrollView(
    key: key,
    controller: scrollController,
    slivers: [
      SliverTree<String, String>(
        controller: controller,
        nodeBuilder: (context, key, depth) {
          return SizedBox(height: _rowHeight, child: Text(key));
        },
      ),
    ],
  );
}

/// The sum of every visible row's current extent, as the controller
/// reports it: a row's measured height, or [TreeController.defaultExtent]
/// for a row no tree has measured, times its animation's progress.
double _rowsTotal(TreeController<String, String> controller) {
  var total = 0.0;
  for (final key in controller.visibleNodes) {
    total += controller.getCurrentExtent(key);
  }
  return total;
}

RenderSliverTree<String, String> _render(WidgetTester tester, Finder within) {
  return tester.renderObject<RenderSliverTree<String, String>>(
    find.descendant(
      of: within,
      matching: find.byType(SliverTree<String, String>),
    ),
  );
}

void main() {
  testWidgets(
    "the rows below the rows an expandAll shows stand below them as they "
    "grow, and the extent counts them at their measured height",
    (tester) async {
      // Every row fits in the viewport, so each is measured before the
      // expandAll and none is measured for the first time during it but
      // p1 and p2.
      final controller = _controller(tester, roots: 4);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: _scrollView(controller))),
      );
      expect(
        TreeController.defaultExtent,
        isNot(_rowHeight),
        reason: "setup: the rows are not the height the layout assumes",
      );

      controller.expandAll(animate: true);
      await tester.pump();
      final differences = <String>[];
      var sawBulkFrame = false;
      var sawMidFrame = false;
      for (var k = 1; k <= 11; k++) {
        await tester.pump(_tenth);
        final render = _render(tester, find.byType(CustomScrollView));
        sawBulkFrame |= render.debugLastLayoutUsedBulkAdmission;
        final grown =
            controller.getCurrentExtent("p1") +
            controller.getCurrentExtent("p2");
        sawMidFrame |= grown > 1 && grown < 2 * _rowHeight - 1;
        final top = tester.getTopLeft(find.text("r0")).dy;
        if ((top - (_rowHeight + grown)).abs() > 0.01) {
          differences.add(
            "tenth $k: r0 at $top, expected ${_rowHeight + grown}",
          );
        }
        final extent = render.geometry!.scrollExtent;
        final expected = _rowsTotal(controller);
        if ((extent - expected).abs() > 0.01) {
          differences.add("tenth $k: extent $extent, expected $expected");
        }
      }
      expect(
        sawBulkFrame,
        isTrue,
        reason: "setup: the expandAll runs on the bulk-only fast path",
      );
      expect(
        sawMidFrame,
        isTrue,
        reason: "setup: p1 and p2 are sampled while they grow",
      );
      expect(
        differences,
        isEmpty,
        reason: "r0 stands below p, p1 and p2, and the extent is their sum",
      );
    },
  );

  testWidgets(
    "a tree that never measures the rows an expandAll shows counts them at "
    "the height another tree on its controller measured",
    (tester) async {
      // The scrolled tree lays out first and holds p1 and p2 above its
      // cache region, so only the other tree measures them, while the two
      // trees measure every other row before the expandAll.
      final controller = _controller(tester, roots: 20);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: _scrollView(
                    controller,
                    key: const ValueKey("scrolled"),
                    initialScrollOffset: 400,
                  ),
                ),
                Expanded(
                  child: _scrollView(controller, key: const ValueKey("top")),
                ),
              ],
            ),
          ),
        ),
      );
      final scrolled = find.byKey(const ValueKey("scrolled"));
      final top = find.byKey(const ValueKey("top"));

      controller.expandAll(animate: true);
      await tester.pump();
      expect(
        find.descendant(of: scrolled, matching: find.text("p1")),
        findsNothing,
        reason: "setup: the scrolled tree does not build p1",
      );
      expect(
        find.descendant(of: top, matching: find.text("p1")),
        findsOneWidget,
        reason: "setup: the other tree builds and measures p1",
      );
      final differences = <String>[];
      var sawBulkFrame = false;
      var sawMidFrame = false;
      for (var k = 1; k <= 11; k++) {
        await tester.pump(_tenth);
        final render = _render(tester, scrolled);
        sawBulkFrame |= render.debugLastLayoutUsedBulkAdmission;
        final grown =
            controller.getCurrentExtent("p1") +
            controller.getCurrentExtent("p2");
        sawMidFrame |= grown > 1 && grown < 2 * _rowHeight - 1;
        final extent = render.geometry!.scrollExtent;
        final expected = _rowsTotal(controller);
        if ((extent - expected).abs() > 0.01) {
          differences.add("tenth $k: extent $extent, expected $expected");
        }
      }
      expect(
        sawBulkFrame,
        isTrue,
        reason: "setup: the scrolled tree runs the bulk-only fast path",
      );
      expect(
        sawMidFrame,
        isTrue,
        reason: "setup: p1 and p2 are sampled while they grow",
      );
      expect(
        differences,
        isEmpty,
        reason: "the scrolled tree's extent counts p1 and p2 as measured",
      );
    },
  );
}
