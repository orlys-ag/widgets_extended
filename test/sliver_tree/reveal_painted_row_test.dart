/// A row that is painted while it is outside the visible order, because an
/// animated `moveNode` put it under a collapsed parent this frame or because
/// it is still sliding into that parent as an exit ghost, keeps its full
/// height when an expand reveals it again, and slides from where it was
/// painted to its new place. It is not entered from zero height as a row the
/// expand shows for the first time is.
///
/// The oracle is [visiblePaintedRect], which measures what is visible of the
/// row rather than its box: an entering row is clipped to its animated
/// extent.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'visible_paint_helpers.dart';

const double _kRow = 40.0;

const Duration _kStep = Duration(milliseconds: 30);

final TreeAnimationStyle _kStyle = TreeAnimationStyle.uniform(
  duration: const Duration(milliseconds: 240),
  curve: Curves.linear,
);

/// The visible part of a row, in sliver paint space, rounded to 0.1.
typedef _Band = ({double top, double bottom});

double _round(double value) {
  return (value * 10).roundToDouble() / 10;
}

/// The part of [key]'s row painted inside the viewport, or null when none
/// of it is.
_Band? _visibleBand(WidgetTester tester, String key) {
  final render =
      tester.renderObject(
            find.byWidgetPredicate((widget) {
              return widget is SliverTree;
            }),
          )
          as RenderSliverTree<String, Object?>;
  final box = render.getChildForNode(key);
  if (box == null) {
    return null;
  }
  final visible = visiblePaintedRect(render, box);
  if (visible == null) {
    return null;
  }
  return (top: _round(visible.top), bottom: _round(visible.bottom));
}

/// [key]'s visible band in the frame already pumped, then after each
/// [_kStep] until nothing animates.
Future<List<_Band?>> _bandsUntilSettled(
  WidgetTester tester,
  TreeController<String, Object?> controller,
  String key,
) async {
  final bands = <_Band?>[_visibleBand(tester, key)];
  for (var i = 0; i < 20; i++) {
    if (!controller.hasActiveAnimations && !controller.hasActiveSlides) {
      break;
    }
    await tester.pump(_kStep);
    bands.add(_visibleBand(tester, key));
  }
  return bands;
}

/// Asserts that the row slides at full height from [from] to [to].
void _expectFullHeightSlide(
  List<_Band?> bands, {
  required double from,
  required double to,
}) {
  expect(
    (bands.first, bands.last),
    ((top: from, bottom: from + _kRow), (top: to, bottom: to + _kRow)),
    reason:
        "the row starts where it was painted and ends at its new place: "
        "$bands",
  );
  expect(
    bands.where((band) {
      return band == null || band.bottom - band.top != _kRow;
    }),
    isEmpty,
    reason: "the row is painted at full height in every frame: $bands",
  );
}

Widget _row(String key) {
  return SizedBox(height: _kRow, child: Text(key));
}

/// Pumps a [SliverTree] over a controller with roots `a` and `b`, `a`
/// expanded over `x` and `y`, `b` collapsed over `c`, so the rows are
/// `a` 0, `x` 40, `y` 80, `b` 120. With [xAboveB], `a` holds `y` before
/// `x`, which puts `x` at 80, directly above `b`.
Future<TreeController<String, String>> _pumpPlainTree(
  WidgetTester tester, {
  bool xAboveB = false,
}) async {
  final controller = TreeController<String, String>(
    vsync: tester,
    animationStyle: _kStyle,
  );
  addTearDown(controller.dispose);
  controller.setRoots([
    const TreeNode(key: "a", data: "a"),
    const TreeNode(key: "b", data: "b"),
  ]);
  const x = TreeNode(key: "x", data: "x");
  const y = TreeNode(key: "y", data: "y");
  controller.setChildren("a", xAboveB ? [y, x] : [x, y]);
  controller.setChildren("b", [const TreeNode(key: "c", data: "c")]);
  controller.expand(key: "a", animate: false);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            SliverTree<String, String>(
              controller: controller,
              nodeBuilder: (context, key, depth) {
                return _row(key);
              },
            ),
          ],
        ),
      ),
    ),
  );
  final xTop = xAboveB ? 80.0 : 40.0;
  expect(_visibleBand(tester, "x"), (
    top: xTop,
    bottom: xTop + _kRow,
  ), reason: "setup sanity: x is painted under a");
  return controller;
}

/// Moves `x` into the collapsed `b`, checking that the move hid it.
void _moveXIntoCollapsedB(TreeController<String, String> controller) {
  controller.moveNode("x", "b", index: 0);
  expect(
    controller.isVisible("x"),
    isFalse,
    reason: "setup sanity: the move put x under a collapsed parent",
  );
}

class _Item {
  const _Item(this.key, [this.children = const []]);

  final String key;
  final List<_Item> children;
}

Widget _syncedTree(
  List<_Item> roots, {
  required void Function(TreeController<String, _Item>) onController,
  bool initiallyExpanded = true,
}) {
  return MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          SyncedSliverTree<String, _Item>.hierarchy(
            roots: roots,
            keyOf: (item) {
              return item.key;
            },
            childrenOf: (item) {
              return item.children;
            },
            animationStyle: _kStyle,
            initiallyExpanded: initiallyExpanded,
            onControllerCreated: onController,
            itemBuilder: (context, view) {
              return _row(view.key);
            },
          ),
        ],
      ),
    ),
  );
}

void main() {
  group("an expand in the frame of the move", () {
    testWidgets("expand of a parent with no other row shown", (tester) async {
      final controller = await _pumpPlainTree(tester);
      _moveXIntoCollapsedB(controller);
      controller.expand(key: "b");
      await tester.pump();

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller, "x"),
        from: 40,
        to: 120,
      );
    });

    testWidgets("expand of a parent whose rows are still leaving", (
      tester,
    ) async {
      final controller = TreeController<String, String>(
        vsync: tester,
        animationStyle: _kStyle,
      );
      addTearDown(controller.dispose);
      controller.setRoots([
        const TreeNode(key: "x", data: "x"),
        const TreeNode(key: "b", data: "b"),
      ]);
      controller.setChildren("b", [const TreeNode(key: "c", data: "c")]);
      controller.expand(key: "b", animate: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverTree<String, String>(
                  controller: controller,
                  nodeBuilder: (context, key, depth) {
                    return _row(key);
                  },
                ),
              ],
            ),
          ),
        ),
      );
      controller.collapseAll();
      await tester.pump();
      await tester.pump(_kStep);
      expect(
        controller.isBulkMember("c"),
        isTrue,
        reason:
            "setup sanity: c is still leaving under collapseAll, so b's "
            "expand shows c from the order and x from outside it",
      );
      _moveXIntoCollapsedB(controller);
      controller.expand(key: "b");
      await tester.pump();

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller, "x"),
        from: 0,
        to: 40,
      );
    });

    testWidgets("expand that reverses the parent's own collapse", (
      tester,
    ) async {
      final controller = await _pumpPlainTree(tester);
      controller.expand(key: "b", animate: false);
      await tester.pump();
      controller.collapse(key: "b");
      await tester.pump();
      await tester.pump(_kStep);
      expect(
        controller.visibleNodes.contains("c") && !controller.isBulkMember("c"),
        isTrue,
        reason:
            "setup sanity: c is still leaving under b's own collapse, so "
            "b's expand reverses that collapse",
      );
      _moveXIntoCollapsedB(controller);
      controller.expand(key: "b");
      await tester.pump();

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller, "x"),
        from: 40,
        to: 120,
      );
    });

    testWidgets("expandAll", (tester) async {
      final controller = await _pumpPlainTree(tester);
      _moveXIntoCollapsedB(controller);
      controller.expandAll();
      await tester.pump();

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller, "x"),
        from: 40,
        to: 120,
      );
    });
  });

  group("a sync that moves a row into a parent it also expands", () {
    testWidgets("a parent the same sync adds", (tester) async {
      TreeController<String, _Item>? controller;
      void onController(TreeController<String, _Item> created) {
        controller = created;
      }

      await tester.pumpWidget(
        _syncedTree([
          const _Item("a", [_Item("x"), _Item("y")]),
        ], onController: onController),
      );
      expect(
        (_visibleBand(tester, "x"), controller!.getNodeData("b")),
        ((top: 40.0, bottom: 80.0), null),
        reason: "setup sanity: x is painted under a, and b does not exist",
      );
      await tester.pumpWidget(
        _syncedTree([
          const _Item("a", [_Item("y")]),
          const _Item("b", [_Item("x")]),
        ], onController: onController),
      );

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller!, "x"),
        from: 40,
        to: 120,
      );
    });

    testWidgets("a parent that gains its first child", (tester) async {
      TreeController<String, _Item>? controller;
      void onController(TreeController<String, _Item> created) {
        controller = created;
      }

      await tester.pumpWidget(
        _syncedTree([
          const _Item("a", [_Item("x"), _Item("y")]),
          const _Item("b"),
        ], onController: onController),
      );
      expect(
        (_visibleBand(tester, "x"), _visibleBand(tester, "b")),
        ((top: 40.0, bottom: 80.0), (top: 120.0, bottom: 160.0)),
        reason: "setup sanity: x is painted under a, and b already exists",
      );
      await tester.pumpWidget(
        _syncedTree([
          const _Item("a", [_Item("y")]),
          const _Item("b", [_Item("x")]),
        ], onController: onController),
      );

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller!, "x"),
        from: 40,
        to: 120,
      );
    });

    testWidgets("a parent re-added with its expansion remembered", (
      tester,
    ) async {
      TreeController<String, _Item>? controller;
      void onController(TreeController<String, _Item> created) {
        controller = created;
      }

      await tester.pumpWidget(
        _syncedTree(
          [
            const _Item("a", [_Item("x"), _Item("y")]),
            const _Item("b", [_Item("w")]),
          ],
          onController: onController,
          initiallyExpanded: false,
        ),
      );
      controller!.expand(key: "a", animate: false);
      controller!.expand(key: "b", animate: false);
      await tester.pump();
      await tester.pumpWidget(
        _syncedTree(
          [
            const _Item("a", [_Item("x"), _Item("y")]),
          ],
          onController: onController,
          initiallyExpanded: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        (_visibleBand(tester, "x"), controller!.getNodeData("b")),
        ((top: 40.0, bottom: 80.0), null),
        reason: "setup sanity: x is painted under a, and b was removed",
      );
      await tester.pumpWidget(
        _syncedTree(
          [
            const _Item("a", [_Item("y")]),
            const _Item("b", [_Item("x")]),
          ],
          onController: onController,
          initiallyExpanded: false,
        ),
      );
      expect(
        controller!.isExpanded("b"),
        isTrue,
        reason:
            "setup sanity: with initiallyExpanded false, only the "
            "remembered expansion expands the re-added b",
      );

      _expectFullHeightSlide(
        await _bandsUntilSettled(tester, controller!, "x"),
        from: 40,
        to: 120,
      );
    });
  });

  group("a reveal while the row still slides into its parent", () {
    Future<(TreeController<String, String>, _Band?)> moveAndSlide(
      WidgetTester tester,
    ) async {
      final controller = await _pumpPlainTree(tester);
      _moveXIntoCollapsedB(controller);
      await tester.pump();
      await tester.pump(_kStep * 3);
      final ghost = _visibleBand(tester, "x");
      expect(
        (
          visible: controller.isVisible("x"),
          sliding: controller.getSlideDelta("x") != 0,
          painted: ghost != null,
        ),
        (visible: false, sliding: true, painted: true),
        reason: "setup sanity: x is painted as an exit ghost, mid-slide",
      );
      return (controller, ghost);
    }

    Future<void> expectContinues(
      WidgetTester tester,
      TreeController<String, String> controller,
      _Band? ghost,
    ) async {
      expect(
        _visibleBand(tester, "x"),
        ghost,
        reason:
            "the reveal keeps x where the ghost was painted the frame "
            "before",
      );
      final extents = <double>[controller.getCurrentExtent("x")];
      for (var i = 0; i < 20; i++) {
        if (!controller.hasActiveAnimations && !controller.hasActiveSlides) {
          break;
        }
        await tester.pump(_kStep);
        extents.add(controller.getCurrentExtent("x"));
      }
      expect(
        extents.where((extent) {
          return extent != _kRow;
        }),
        isEmpty,
        reason: "x keeps its full extent in every frame: $extents",
      );
    }

    testWidgets("expand", (tester) async {
      final (controller, ghost) = await moveAndSlide(tester);
      controller.expand(key: "b");
      await tester.pump();
      await expectContinues(tester, controller, ghost);
    });

    testWidgets("expandAll", (tester) async {
      final (controller, ghost) = await moveAndSlide(tester);
      controller.expandAll();
      await tester.pump();
      await expectContinues(tester, controller, ghost);
    });

    /// Moves `x`, directly above the collapsed `b`, into `b`: its ghost
    /// has no slide of its own and stays painted while `b` slides up to
    /// absorb it.
    Future<(TreeController<String, String>, _Band?)> moveAndAbsorb(
      WidgetTester tester,
    ) async {
      final controller = await _pumpPlainTree(tester, xAboveB: true);
      _moveXIntoCollapsedB(controller);
      await tester.pump();
      await tester.pump(_kStep * 3);
      final ghost = _visibleBand(tester, "x");
      expect(
        (
          visible: controller.isVisible("x"),
          ownSlide: controller.getSlideDelta("x"),
          anchorSliding: controller.getSlideDelta("b") != 0,
          painted: ghost != null,
        ),
        (visible: false, ownSlide: 0.0, anchorSliding: true, painted: true),
        reason:
            "setup sanity: x is painted as an exit ghost with no slide of "
            "its own while b slides up to absorb it",
      );
      return (controller, ghost);
    }

    testWidgets("expand while the parent absorbs the row", (tester) async {
      final (controller, ghost) = await moveAndAbsorb(tester);
      controller.expand(key: "b");
      await tester.pump();
      await expectContinues(tester, controller, ghost);
    });

    testWidgets("expandAll while the parent absorbs the row", (tester) async {
      final (controller, ghost) = await moveAndAbsorb(tester);
      controller.expandAll();
      await tester.pump();
      await expectContinues(tester, controller, ghost);
    });
  });
}
