/// How a row's slide keeps its course when a move is made between frames,
/// outside any build, so that the slides tick once more before the layout
/// that applies the move: a row the move leaves where it is slides on as
/// if no move were made, and a row the move takes elsewhere starts from
/// where its slide has brought it in that frame; a row below a parent that
/// expands keeps to the expand's course, and a row a make-room gap moves to
/// the gap's, unless the gap is snapped away. A move that changes both
/// directions of a sliding row restarts them on one clock, so the row
/// slides in a straight line, an instant move included.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';
import 'visible_paint_helpers.dart';

final Duration _eighth = const Duration(milliseconds: 250) ~/ 8;

/// The roots named by [keys], leaves.
List<Node> _leaves(List<String> keys) {
  return [for (final key in keys) Node(key)];
}

/// Where [key]'s row paints in a frame: the top and left of its box in the
/// sliver's paint space, or null when nothing paints it.
typedef _Spot = ({double top, double left});

_Spot? _spotOf(WidgetTester tester, String key) {
  final render = foldedRender(tester);
  final box = render.getChildForNode(key);
  if (box == null) {
    return null;
  }
  for (final paint in allRowPaints(render)) {
    if (identical(paint.child, box)) {
      return (top: paint.box.top, left: paint.box.left);
    }
  }
  return null;
}

/// Syncs a fresh tree from [from] to [to], pumps [eighths] eighths of the
/// slide that follows, calls [betweenFrames], when given, outside any
/// frame, and pumps twelve more eighths. Returns where [key] paints after
/// eighth [eighths], `atMove`, and after each later one, `later`, the first
/// of which is the frame that applies a move [betweenFrames] makes.
Future<
  ({_Spot? atMove, List<_Spot?> later, TreeController<String, Node> controller})
>
_slideWithMoveBetweenFrames(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  required String key,
  double indentWidth = 0,
  int eighths = 3,
  void Function(TreeController<String, Node> controller)? betweenFrames,
}) async {
  late TreeController<String, Node> controller;
  Widget tree(List<Node> roots) {
    return foldedTree(
      roots: roots,
      indentWidth: indentWidth,
      onControllerCreated: (created) {
        controller = created;
      },
    );
  }

  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(tree(from));
  await tester.pumpWidget(tree(to));
  await tester.pump();
  for (var k = 0; k < eighths; k++) {
    await tester.pump(_eighth);
  }
  final atMove = _spotOf(tester, key);
  betweenFrames?.call(controller);
  final later = <_Spot?>[];
  for (var k = 0; k < 12; k++) {
    await tester.pump(_eighth);
    later.add(_spotOf(tester, key));
  }
  return (atMove: atMove, later: later, controller: controller);
}

/// The roots of a tree whose folded parent `p` holds two rows, with four
/// rows after it.
const List<Node> _pFolded = [
  Node("p", [Node("p1"), Node("p2")]),
  Node("b"),
  Node("c"),
  Node("d"),
  Node("e"),
];

/// How [_expandWithMoveBetweenFrames] animates the extent of a row above
/// `b`: by expanding or collapsing `p`, by expanding every parent, or by
/// inserting or removing the root `n` after `p`, so that `p1` or `n` grows
/// or shrinks on an operation group, the bulk group or a standalone
/// animation.
enum _Growth { expand, collapse, expandAll, insert, remove }

/// Pumps a fresh tree of [_pFolded], `p` expanded for a collapse and `n`
/// after `p` for a removal, starts [growth] and pumps [eighths] eighths of
/// it, calls [betweenFrames], when given, outside any frame, and pumps a
/// frame [applyEighths] eighths long, then seven more eighths. Returns
/// `b`'s painted top after eighth [eighths], `atMove`, and after each later
/// frame, `later`, the first of which applies a move [betweenFrames] makes,
/// with the extent of the row whose extent animates, `p1` or `n`, at each
/// of those two first samples, 0 once it is gone, and whether it still
/// animates in the second.
Future<
  ({
    double? atMove,
    List<double?> later,
    double p1AtMove,
    double p1Applied,
    bool p1AnimatesApplied,
    TreeController<String, Node> controller,
  })
>
_expandWithMoveBetweenFrames(
  WidgetTester tester, {
  required int eighths,
  int applyEighths = 1,
  _Growth growth = _Growth.expand,
  void Function(TreeController<String, Node> controller)? betweenFrames,
}) async {
  late TreeController<String, Node> controller;
  Widget tree(List<Node> roots) {
    return foldedTree(
      roots: roots,
      folded: growth == _Growth.collapse ? const <String>{} : const {"p"},
      onControllerCreated: (created) {
        controller = created;
      },
    );
  }

  final withN = [_pFolded.first, const Node("n"), ..._pFolded.skip(1)];
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(tree(growth == _Growth.remove ? withN : _pFolded));
  switch (growth) {
    case _Growth.expand:
      controller.expand(key: "p", animate: true);
    case _Growth.collapse:
      controller.collapse(key: "p", animate: true);
    case _Growth.expandAll:
      controller.expandAll(animate: true);
    case _Growth.insert:
      await tester.pumpWidget(tree(withN));
    case _Growth.remove:
      await tester.pumpWidget(tree(_pFolded));
  }
  final grower = growth == _Growth.insert || growth == _Growth.remove
      ? "n"
      : "p1";
  double extentOf(String key) {
    return controller.getNodeData(key) == null
        ? 0.0
        : controller.getCurrentExtent(key);
  }

  await tester.pump();
  for (var k = 0; k < eighths; k++) {
    await tester.pump(_eighth);
  }
  final atMove = _spotOf(tester, "b")?.top;
  final p1AtMove = extentOf(grower);
  betweenFrames?.call(controller);
  final later = <double?>[];
  late double p1Applied;
  late bool p1AnimatesApplied;
  for (var k = 0; k < 8; k++) {
    await tester.pump(k == 0 ? _eighth * applyEighths : _eighth);
    later.add(_spotOf(tester, "b")?.top);
    if (k == 0) {
      p1Applied = extentOf(grower);
      p1AnimatesApplied =
          controller.getNodeData(grower) != null &&
          controller.isAnimating(grower);
    }
  }
  return (
    atMove: atMove,
    later: later,
    p1AtMove: p1AtMove,
    p1Applied: p1Applied,
    p1AnimatesApplied: p1AnimatesApplied,
    controller: controller,
  );
}

/// Pumps a fresh tree of the roots `a` to `h`, runs [before], when given,
/// opens a make-room gap for a drag of `a` before visible index [gapIndex]
/// over [gapDuration], the make-room family's when null ([_openGap]): at
/// 5, `b` to `e` move up, and at 2, only `b`. Then pumps a frame and three
/// eighths, calls [betweenFrames], when given, outside any frame, and pumps
/// seven more eighths. Returns `c`'s painted top after the third eighth,
/// `atMove`, with its composed slide delta then, `deltaAtMove`, and `b`'s,
/// `bDeltaAtMove`, and `c`'s painted top after each later eighth, `later`,
/// the first of which is the frame that applies what [betweenFrames]
/// does.
Future<
  ({
    double? atMove,
    double deltaAtMove,
    double bDeltaAtMove,
    List<double?> later,
    TreeController<String, Node> controller,
  })
>
_gapWithMoveBetweenFrames(
  WidgetTester tester, {
  Duration? gapDuration,
  int gapIndex = 5,
  Future<void> Function(TreeController<String, Node> controller)? before,
  void Function(TreeController<String, Node> controller)? betweenFrames,
}) async {
  late TreeController<String, Node> controller;
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    foldedTree(
      roots: _leaves(const ["a", "b", "c", "d", "e", "f", "g", "h"]),
      onControllerCreated: (created) {
        controller = created;
      },
    ),
  );
  await before?.call(controller);
  _openGap(controller, gapIndex: gapIndex, duration: gapDuration);
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  final atMove = _spotOf(tester, "c")?.top;
  final deltaAtMove = controller.getSlideDelta("c");
  final bDeltaAtMove = controller.getSlideDelta("b");
  betweenFrames?.call(controller);
  final later = <double?>[];
  for (var k = 0; k < 7; k++) {
    await tester.pump(_eighth);
    later.add(_spotOf(tester, "c")?.top);
  }
  controller.clearReorderPreview(animate: false);
  await tester.pump(const Duration(seconds: 1));
  return (
    atMove: atMove,
    deltaAtMove: deltaAtMove,
    bDeltaAtMove: bDeltaAtMove,
    later: later,
    controller: controller,
  );
}

/// Opens a make-room gap for a drag of `a` before visible index
/// [gapIndex], over [duration], the make-room family's when null.
void _openGap(
  TreeController<String, Node> controller, {
  int gapIndex = 5,
  Duration? duration,
}) {
  controller.setReorderPreviewAtIndex(
    draggedKey: "a",
    gapVisibleIndex: gapIndex,
    duration: duration,
  );
}

/// Pumps a fresh tree whose folded parent `p` holds rows of uneven,
/// fractional heights, moves `b` below `c` so that `c` slides, expands `p`
/// and pumps three eighths of the expand, calls [betweenFrames], when
/// given, outside any frame, and pumps six more eighths. Returns the slide
/// deltas of `c` and `p1` when [betweenFrames] runs, `cDeltaAtMove` and
/// `p1Animates`, the slide deltas of the rows with no slide then, `p1` to
/// `p3` and `d` to `f`, in the next frame, `stillDeltas`, and `c`'s painted
/// top after each later eighth, `later`.
Future<
  ({
    double cDeltaAtMove,
    bool p1Animates,
    Map<String, double> stillDeltas,
    List<double?> later,
    TreeController<String, Node> controller,
  })
>
_unevenExpandWithMoveBetweenFrames(
  WidgetTester tester, {
  void Function(TreeController<String, Node> controller)? betweenFrames,
}) async {
  late TreeController<String, Node> controller;
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    foldedTree(
      roots: const [
        Node("p", [Node("p1"), Node("p2"), Node("p3")]),
        Node("b"),
        Node("c"),
        Node("d"),
        Node("e"),
        Node("f"),
        Node("g"),
        Node("h"),
      ],
      folded: const {"p"},
      rowHeights: const {"p1": 17.1, "p2": 23.3, "p3": 61.7, "b": 37.9},
      onControllerCreated: (created) {
        controller = created;
      },
    ),
  );
  controller.moveNode("b", null, index: 2);
  await tester.pump();
  controller.expand(key: "p", animate: true);
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  final cDeltaAtMove = controller.getSlideDelta("c");
  final p1Animates = controller.isAnimating("p1");
  betweenFrames?.call(controller);
  final later = <double?>[];
  final stillDeltas = <String, double>{};
  for (var k = 0; k < 6; k++) {
    await tester.pump(_eighth);
    later.add(_spotOf(tester, "c")?.top);
    if (k == 0) {
      for (final key in const ["p1", "p2", "p3", "d", "e", "f"]) {
        stillDeltas[key] = controller.getSlideDelta(key);
      }
    }
  }
  await tester.pump(const Duration(seconds: 1));
  return (
    cDeltaAtMove: cDeltaAtMove,
    p1Animates: p1Animates,
    stillDeltas: stillDeltas,
    later: later,
    controller: controller,
  );
}

/// Pumps a fresh tree of the roots `a`, `y`, `b` to `h`, inserts the root
/// `x` first, so that it enters on a standalone animation, and pumps three
/// eighths of it, calls [betweenFrames] outside any frame, and pumps six
/// more eighths. Returns `b`'s painted top after the third eighth,
/// `atMove`, and after each later eighth, `later`, the first of which
/// applies what [betweenFrames] does, with `x`'s extent at each of those
/// two first samples, and the rows of `x`, `y` and `c` that animate in the
/// second, `animatingApplied`.
Future<
  ({
    double? atMove,
    List<double?> later,
    double xAtMove,
    double xApplied,
    Set<String> animatingApplied,
    TreeController<String, Node> controller,
  })
>
_enterWithCallsBetweenFrames(
  WidgetTester tester, {
  required void Function(TreeController<String, Node> controller) betweenFrames,
}) async {
  late TreeController<String, Node> controller;
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    foldedTree(
      roots: [
        for (final key in ["a", "y", "b", "c", "d", "e", "f", "g", "h"])
          Node(key),
      ],
      onControllerCreated: (created) {
        controller = created;
      },
    ),
  );
  controller.insertRoot(const TreeNode(key: "x", data: Node("x")), index: 0);
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  final atMove = _spotOf(tester, "b")?.top;
  final xAtMove = controller.getCurrentExtent("x");
  betweenFrames(controller);
  final later = <double?>[];
  late double xApplied;
  late Set<String> animatingApplied;
  for (var k = 0; k < 6; k++) {
    await tester.pump(_eighth);
    later.add(_spotOf(tester, "b")?.top);
    if (k == 0) {
      xApplied = controller.getCurrentExtent("x");
      animatingApplied = {
        for (final key in const ["x", "y", "c"])
          if (controller.getNodeData(key) != null &&
              controller.isAnimating(key))
            key,
      };
    }
  }
  await tester.pump(const Duration(seconds: 1));
  return (
    atMove: atMove,
    later: later,
    xAtMove: xAtMove,
    xApplied: xApplied,
    animatingApplied: animatingApplied,
    controller: controller,
  );
}

/// The samples at which [actual] and [expected] differ by more than 0.01,
/// or in whether the row paints at all, each named by its eighth after the
/// move.
List<String> _topDifferences(List<double?> actual, List<double?> expected) {
  final differences = <String>[];
  for (var i = 0; i < expected.length; i++) {
    final a = actual[i];
    final e = expected[i];
    final same =
        (a == null && e == null) ||
        (a != null && e != null && (a - e).abs() <= 0.01);
    if (!same) {
      differences.add("e${i + 1}: $a, expected $e");
    }
  }
  return differences;
}

/// Syncs a fresh tree from [from] to [to], pumps three eighths of the slide
/// that follows, syncs it to [next] in a frame of its own, and pumps twelve
/// more eighths. Returns where [key] paints after the third eighth,
/// `atMove`, and after each later one, `later`.
Future<({_Spot? atMove, List<_Spot?> later})> _slideWithSyncMidSlide(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  required List<Node> next,
  required String key,
  double indentWidth = 0,
}) async {
  Widget tree(List<Node> roots) {
    return foldedTree(roots: roots, indentWidth: indentWidth);
  }

  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(tree(from));
  await tester.pumpWidget(tree(to));
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  final atMove = _spotOf(tester, key);
  await tester.pumpWidget(tree(next));
  final later = <_Spot?>[];
  for (var k = 0; k < 12; k++) {
    await tester.pump(_eighth);
    later.add(_spotOf(tester, key));
  }
  return (atMove: atMove, later: later);
}

/// The samples at which [actual] and [expected] differ by more than 0.01
/// in top or left, or in whether the row paints at all, each named by its
/// eighth, the first being eighth [first].
List<String> _differences(
  List<_Spot?> actual,
  List<_Spot?> expected, {
  int first = 4,
}) {
  final differences = <String>[];
  for (var i = 0; i < expected.length; i++) {
    final a = actual[i];
    final e = expected[i];
    final same =
        (a == null && e == null) ||
        (a != null &&
            e != null &&
            (a.top - e.top).abs() <= 0.01 &&
            (a.left - e.left).abs() <= 0.01);
    if (!same) {
      differences.add("eighth ${i + first}: $a, expected $e");
    }
  }
  return differences;
}

/// The roots of a tree whose row `b`, second, moves to the end, below
/// `e` and its child.
final List<Node> _bSecondOfFive = [
  ..._leaves(["a", "b", "c", "d"]),
  const Node("e", [Node("e1")]),
];

/// [_bSecondOfFive] after `b` moved to the end.
final List<Node> _bAfterE = [
  ..._leaves(["a", "c", "d"]),
  const Node("e", [Node("e1")]),
  const Node("b"),
];

/// Pumps a tree of [_bSecondOfFive], syncs it to [_bAfterE] and pumps
/// three eighths of `b`'s slide, then runs [move] and returns `b`'s
/// vertical and sideways slide deltas in the frame after it and after each
/// of ten more eighths.
Future<List<({double y, double x})>> _deltasAfter(
  WidgetTester tester, {
  required Future<void> Function(
    TreeController<String, Node> controller,
    Widget Function(List<Node> roots) tree,
  )
  move,
}) async {
  late TreeController<String, Node> controller;
  Widget tree(List<Node> roots) {
    return foldedTree(
      roots: roots,
      indentWidth: 24,
      onControllerCreated: (created) {
        controller = created;
      },
    );
  }

  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(tree(_bSecondOfFive));
  await tester.pumpWidget(tree(_bAfterE));
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  await move(controller, tree);
  final deltas = <({double y, double x})>[];
  ({double y, double x}) deltaOfB() {
    return (
      y: controller.getSlideDelta("b"),
      x: controller.getSlideDeltaX("b"),
    );
  }

  deltas.add(deltaOfB());
  for (var k = 0; k < 10; k++) {
    await tester.pump(_eighth);
    deltas.add(deltaOfB());
  }
  return deltas;
}

/// Asserts that [deltas] start with both directions sliding and keep the
/// ratio of their sideways to their vertical delta, so the row slides in a
/// straight line, both reaching 0 in the same sample.
void _expectStraightLine(List<({double y, double x})> deltas) {
  final first = deltas.first;
  expect(
    first.y.abs() > 0.5 && first.x.abs() > 0.5,
    isTrue,
    reason: "setup: b slides in both directions after the move, $first",
  );
  final ratio = first.x / first.y;
  final bends = <String>[];
  for (var k = 1; k < deltas.length; k++) {
    final delta = deltas[k];
    if (delta.y == 0.0 && delta.x == 0.0) {
      continue;
    }
    if (delta.y == 0.0 || delta.x == 0.0) {
      bends.add("sample $k: one direction ended first, $delta");
      continue;
    }
    if ((delta.x / delta.y - ratio).abs() > 1e-6 * ratio.abs()) {
      bends.add("sample $k: ratio ${delta.x / delta.y}, expected $ratio");
    }
  }
  expect(bends, isEmpty, reason: "b slides in a straight line");
  expect(deltas.last, (
    y: 0.0,
    x: 0.0,
  ), reason: "setup: b's slide ends within ten eighths");
}

void main() {
  group("a move made between frames", () {
    testWidgets("leaves a sliding row it does not move on its course", (
      tester,
    ) async {
      final from = _leaves(["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]);
      final to = _leaves(["a", "c", "d", "e", "f", "g", "b", "h", "i", "j"]);
      final undisturbed = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
      );
      final moved = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
        betweenFrames: (controller) {
          controller.moveNode("j", null, index: 8, animate: true);
        },
      );

      expect(moved.controller.liveRootKeys, [
        "a",
        "c",
        "d",
        "e",
        "f",
        "g",
        "b",
        "h",
        "j",
        "i",
      ], reason: "setup: the move between frames swaps the last two rows");
      expect(
        moved.atMove!.top,
        allOf(greaterThan(40.5), lessThan(239.5)),
        reason: "setup: b is mid-slide when the move is made",
      );
      expect(
        _differences(moved.later, undisturbed.later),
        isEmpty,
        reason: "b slides on as if no move were made",
      );
    });

    testWidgets(
      "leaves a row sliding sideways that it does not move on its course",
      (tester) async {
        final from = [
          const Node("a", [Node("a1")]),
          ..._leaves(["b", "c", "d", "e", "f", "g", "h"]),
        ];
        final to = [
          const Node("a", [Node("a1"), Node("b")]),
          ..._leaves(["c", "d", "e", "f", "g", "h"]),
        ];
        final undisturbed = await _slideWithMoveBetweenFrames(
          tester,
          from: from,
          to: to,
          key: "b",
          indentWidth: 24,
        );
        final moved = await _slideWithMoveBetweenFrames(
          tester,
          from: from,
          to: to,
          key: "b",
          indentWidth: 24,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 5, animate: true);
          },
        );

        expect(moved.controller.liveRootKeys, [
          "a",
          "c",
          "d",
          "e",
          "f",
          "h",
          "g",
        ], reason: "setup: the move between frames swaps the last two rows");
        expect(
          moved.atMove!.left,
          allOf(greaterThan(0.5), lessThan(23.5)),
          reason:
              "setup: b is mid-way into its new indent when the move is "
              "made",
        );
        expect(
          moved.atMove!.top,
          closeTo(80, 0.01),
          reason: "setup: b slides only sideways",
        );
        expect(
          _differences(moved.later, undisturbed.later),
          isEmpty,
          reason: "b slides on as if no move were made",
        );
      },
    );

    testWidgets(
      "starts a sliding row it moves from where the slide has brought it",
      (tester) async {
        final from = _leaves([
          "a",
          "b",
          "c",
          "d",
          "e",
          "f",
          "g",
          "h",
          "i",
          "j",
        ]);
        final to = _leaves(["a", "c", "d", "e", "f", "g", "b", "h", "i", "j"]);
        final undisturbed = await _slideWithMoveBetweenFrames(
          tester,
          from: from,
          to: to,
          key: "b",
        );
        final moved = await _slideWithMoveBetweenFrames(
          tester,
          from: from,
          to: to,
          key: "b",
          betweenFrames: (controller) {
            controller.moveNode("b", null, index: 1, animate: true);
          },
        );

        expect(moved.controller.liveRootKeys, [
          "a",
          "b",
          "c",
          "d",
          "e",
          "f",
          "g",
          "h",
          "i",
          "j",
        ], reason: "setup: the move between frames takes b back to second");
        expect(
          moved.atMove!.top,
          allOf(greaterThan(40.5), lessThan(239.5)),
          reason: "setup: b is mid-slide when the move is made",
        );
        expect(
          moved.later.first!.top,
          closeTo(undisturbed.later.first!.top, 0.01),
          reason:
              "in the frame that applies the move, b stands where its "
              "slide has brought it",
        );
        expect(
          moved.later.last!.top,
          closeTo(40, 0.01),
          reason: "b ends at its new place",
        );
      },
    );

    testWidgets("lets a slide that ends in the frame that applies it end", (
      tester,
    ) async {
      final from = _leaves(["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]);
      final to = _leaves(["a", "c", "d", "e", "f", "g", "b", "h", "i", "j"]);
      final undisturbed = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
        eighths: 7,
      );
      final moved = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
        eighths: 7,
        betweenFrames: (controller) {
          controller.moveNode("j", null, index: 8, animate: true);
        },
      );

      expect(moved.controller.liveRootKeys, [
        "a",
        "c",
        "d",
        "e",
        "f",
        "g",
        "b",
        "h",
        "j",
        "i",
      ], reason: "setup: the move between frames swaps the last two rows");
      expect(
        moved.atMove!.top,
        allOf(greaterThan(40.5), lessThan(239.5)),
        reason: "setup: b is mid-slide when the move is made",
      );
      expect(
        undisturbed.later.first!.top,
        closeTo(240, 0.01),
        reason: "setup: the frame that applies the move ends b's slide",
      );
      expect(
        _differences(moved.later, undisturbed.later, first: 8),
        isEmpty,
        reason: "b stands at its place from the frame its slide ends in",
      );
    });

    testWidgets(
      "starts a row whose slide the move cancels from where it was drawn",
      (tester) async {
        final from = _leaves([
          "a",
          "b",
          "c",
          "d",
          "e",
          "f",
          "g",
          "h",
          "i",
          "j",
        ]);
        final to = _leaves(["a", "c", "d", "e", "f", "g", "b", "h", "i", "j"]);
        final moved = await _slideWithMoveBetweenFrames(
          tester,
          from: from,
          to: to,
          key: "b",
          betweenFrames: (controller) {
            controller.moveNode("j", null, index: 8, animate: true);
            controller.moveNode("b", null, index: 1, animate: false);
          },
        );

        expect(
          moved.controller.liveRootKeys,
          ["a", "b", "c", "d", "e", "f", "g", "h", "j", "i"],
          reason:
              "setup: the moves between frames swap the last two rows "
              "and take b back to second",
        );
        expect(
          moved.atMove!.top,
          allOf(greaterThan(40.5), lessThan(239.5)),
          reason: "setup: b is mid-slide when the moves are made",
        );
        expect(
          moved.later.first!.top,
          closeTo(moved.atMove!.top, 0.01),
          reason:
              "in the frame that applies the moves, b stands where it was "
              "last drawn",
        );
        expect(
          moved.later.last!.top,
          closeTo(40, 0.01),
          reason: "b ends at its new place",
        );
      },
    );

    for (final growth in _Growth.values) {
      testWidgets(
        "leaves the rows below a row whose extent animates on its course, by "
        "${growth.name}",
        (tester) async {
          final undisturbed = await _expandWithMoveBetweenFrames(
            tester,
            eighths: 3,
            growth: growth,
          );
          final moved = await _expandWithMoveBetweenFrames(
            tester,
            eighths: 3,
            growth: growth,
            betweenFrames: (controller) {
              controller.moveNode(
                "e",
                null,
                index: growth == _Growth.insert ? 4 : 3,
              );
            },
          );
          expect(
            moved.p1AtMove,
            allOf(greaterThan(0.5), lessThan(39.5)),
            reason: "setup: the row animates when the move is made",
          );
          expect(
            moved.controller.getIndexInParent("e"),
            growth == _Growth.insert ? 4 : 3,
            reason: "setup: the move moves e",
          );
          expect(
            _topDifferences(moved.later, undisturbed.later),
            isEmpty,
            reason: "b keeps to the course of the row that animates",
          );
        },
      );
    }

    for (final growth in _Growth.values) {
      testWidgets(
        "leaves the rows below a row whose extent animation ends before the "
        "frame that applies it on its course, by ${growth.name}",
        (tester) async {
          final undisturbed = await _expandWithMoveBetweenFrames(
            tester,
            eighths: 7,
            applyEighths: 2,
            growth: growth,
          );
          final moved = await _expandWithMoveBetweenFrames(
            tester,
            eighths: 7,
            applyEighths: 2,
            growth: growth,
            betweenFrames: (controller) {
              controller.moveNode(
                "e",
                null,
                index: growth == _Growth.insert ? 4 : 3,
              );
            },
          );
          expect(
            moved.p1AtMove,
            allOf(greaterThan(0.5), lessThan(39.5)),
            reason: "setup: the row animates when the move is made",
          );
          expect(
            moved.p1AnimatesApplied,
            isFalse,
            reason:
                "setup: the row's animation ends before the frame that "
                "applies the move",
          );
          expect(
            _topDifferences(moved.later, undisturbed.later),
            isEmpty,
            reason: "b keeps to the course of the row that animates",
          );
        },
      );
    }

    testWidgets(
      "starts the rows below a row whose expand it cancels from where they "
      "were drawn, moved only by the expand it leaves running",
      (tester) async {
        // p2's expand ends where the move takes p2 out from under p, so the
        // frame that applies the move counts p2 at the extent the move
        // found, and b stands where it was drawn plus what p1 grew since.
        final moved = await _expandWithMoveBetweenFrames(
          tester,
          eighths: 3,
          betweenFrames: (controller) {
            controller.moveNode("p2", null, index: 5);
          },
        );
        expect(
          moved.controller.isAnimating("p2"),
          isFalse,
          reason: "setup: the move cancels p2's expand",
        );
        expect(
          moved.p1Applied - moved.p1AtMove,
          greaterThan(0.5),
          reason: "setup: p1 grows in the frame that applies the move",
        );
        expect(
          moved.later.first,
          closeTo(moved.atMove! + moved.p1Applied - moved.p1AtMove, 0.01),
          reason:
              "in the frame that applies the move, b stands where it was "
              "drawn plus what p1 grew",
        );
      },
    );

    testWidgets(
      "starts a row whose position the caller gave from that position, "
      "whatever a parent above it grew",
      (tester) async {
        final moved = await _expandWithMoveBetweenFrames(
          tester,
          eighths: 3,
          betweenFrames: (controller) {
            foldedRender(tester).beginSlideBaseline(
              duration: const Duration(milliseconds: 250),
              curve: Curves.linear,
              baselineOverrides: const {"b": (y: 300.0, x: null)},
            );
            controller.moveNode("e", null, index: 3);
          },
        );
        expect(
          moved.p1Applied - moved.p1AtMove,
          greaterThan(0.5),
          reason: "setup: p1 grows in the frame that applies the move",
        );
        expect(
          moved.later.first,
          closeTo(300, 0.01),
          reason:
              "in the frame that applies the move, b stands where the "
              "caller gave",
        );
      },
    );

    testWidgets("leaves a row sliding into a folded parent below a parent that "
        "expands on its course", (tester) async {
      Future<List<_Spot?>> run({required bool move}) async {
        late TreeController<String, Node> controller;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          foldedTree(
            roots: const [
              Node("p", [Node("p1"), Node("p2")]),
              Node("b"),
              Node("c"),
              Node("f", [Node("f1")]),
              Node("d"),
              Node("g"),
            ],
            folded: const {"p", "f"},
            onControllerCreated: (created) {
              controller = created;
            },
          ),
        );
        controller.expand(key: "p", animate: true);
        await tester.pump();
        await tester.pump(_eighth);
        controller.moveNode("b", "f", index: 1);
        for (var k = 0; k < 2; k++) {
          await tester.pump(_eighth);
        }
        expect(
          controller.isVisible("b"),
          isFalse,
          reason: "setup: b slides into folded f",
        );
        expect(
          _spotOf(tester, "b"),
          isNotNull,
          reason: "setup: b is drawn as it slides into f",
        );
        if (move) {
          controller.moveNode("g", null, index: 3);
        }
        final spots = <_Spot?>[];
        for (var k = 0; k < 6; k++) {
          await tester.pump(_eighth);
          spots.add(_spotOf(tester, "b"));
        }
        if (move) {
          expect(
            controller.getIndexInParent("g"),
            3,
            reason: "setup: the move moves g",
          );
        }
        return spots;
      }

      final undisturbed = await run(move: false);
      final moved = await run(move: true);
      expect(
        _differences(moved, undisturbed, first: 4),
        isEmpty,
        reason: "b slides into f as if no move were made",
      );
    });

    testWidgets("leaves a row a make-room gap moves on the gap's course", (
      tester,
    ) async {
      final undisturbed = await _gapWithMoveBetweenFrames(tester);
      final moved = await _gapWithMoveBetweenFrames(
        tester,
        betweenFrames: (controller) {
          controller.moveNode("h", null, index: 6);
        },
      );
      expect(
        moved.deltaAtMove,
        allOf(greaterThan(-39.5), lessThan(-0.5)),
        reason: "setup: the gap moves c up when the move is made",
      );
      expect(
        moved.controller.getIndexInParent("h"),
        6,
        reason: "setup: the move moves h",
      );
      expect(
        _topDifferences(moved.later, undisturbed.later),
        isEmpty,
        reason: "c keeps to the gap's course",
      );
    });

    for (final gapFirst in [true, false]) {
      testWidgets(
        "leaves a row a make-room gap moves on the gap's course when the gap "
        "reaches the row between the same frames, "
        "${gapFirst ? "before" : "after"} the move",
        (tester) async {
          final undisturbed = await _gapWithMoveBetweenFrames(
            tester,
            gapIndex: 2,
            betweenFrames: _openGap,
          );
          final moved = await _gapWithMoveBetweenFrames(
            tester,
            gapIndex: 2,
            betweenFrames: (controller) {
              if (gapFirst) {
                _openGap(controller);
              }
              controller.moveNode("h", null, index: 6);
              if (!gapFirst) {
                _openGap(controller);
              }
            },
          );
          expect(
            moved.deltaAtMove,
            0.0,
            reason:
                "setup: no gap moves c before the frames the move is "
                "made between",
          );
          expect(
            moved.bDeltaAtMove,
            allOf(greaterThan(-39.5), lessThan(-0.5)),
            reason:
                "setup: the first gap still moves b up, so its ticker "
                "runs when the gap reaches c",
          );
          expect(
            undisturbed.later.last!,
            lessThan(undisturbed.atMove! - 5),
            reason: "setup: the gap moves c up",
          );
          expect(
            moved.controller.getIndexInParent("h"),
            6,
            reason: "setup: the move moves h",
          );
          expect(
            _topDifferences(moved.later, undisturbed.later),
            isEmpty,
            reason: "c keeps to the gap's course",
          );
        },
      );
    }

    testWidgets(
      "leaves a row a make-room gap moves on the gap's course when the gap is "
      "re-targeted between the same frames",
      (tester) async {
        void retarget(TreeController<String, Node> controller) {
          controller.setReorderPreviewAtIndex(
            draggedKey: "a",
            gapVisibleIndex: 2,
          );
        }

        final undisturbed = await _gapWithMoveBetweenFrames(
          tester,
          betweenFrames: retarget,
        );
        final moved = await _gapWithMoveBetweenFrames(
          tester,
          betweenFrames: (controller) {
            retarget(controller);
            controller.moveNode("h", null, index: 6);
          },
        );
        expect(
          moved.deltaAtMove,
          allOf(greaterThan(-39.5), lessThan(-0.5)),
          reason: "setup: the gap moves c up when the move is made",
        );
        expect(
          undisturbed.later.last! - undisturbed.atMove!,
          greaterThan(5),
          reason:
              "setup: the re-targeted gap releases c, which heads back down",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          6,
          reason: "setup: the move moves h",
        );
        expect(
          _topDifferences(moved.later, undisturbed.later),
          isEmpty,
          reason: "c keeps to the re-targeted gap's course",
        );
      },
    );

    testWidgets(
      "starts a row whose gap a snap takes away between the same frames, "
      "after the move, where it was drawn",
      (tester) async {
        double? afterSnap;
        final moved = await _gapWithMoveBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 6);
            _openGap(controller, gapIndex: 2, duration: Duration.zero);
            afterSnap = controller.getSlideDelta("c");
          },
        );
        expect(
          moved.deltaAtMove,
          allOf(greaterThan(-39.5), lessThan(-0.5)),
          reason: "setup: the gap moves c up when the move is made",
        );
        expect(
          afterSnap,
          0.0,
          reason: "setup: the snap takes c's gap away at once",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          6,
          reason: "setup: the move moves h",
        );
        expect(
          moved.later.first,
          closeTo(moved.atMove!, 0.01),
          reason:
              "in the frame that applies the move, c stands where it was "
              "drawn, and the move's slides carry it down",
        );
      },
    );

    testWidgets(
      "starts a sliding row whose held gap a drop snaps away where its slide "
      "has brought it, the gap's offset included",
      (tester) async {
        Future<void> slideEveryRow(
          TreeController<String, Node> controller,
        ) async {
          controller.moveNode("h", null, index: 0);
          await tester.pump();
        }

        final undisturbed = await _gapWithMoveBetweenFrames(
          tester,
          gapDuration: Duration.zero,
          before: slideEveryRow,
        );
        final moved = await _gapWithMoveBetweenFrames(
          tester,
          gapDuration: Duration.zero,
          before: slideEveryRow,
          betweenFrames: (controller) {
            // A drop's script: stage, snap the gap away, then move.
            foldedRender(tester).beginSlideBaseline(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
            );
            controller.clearReorderPreview(animate: false);
            controller.moveNode("g", null, index: 6);
          },
        );
        expect(
          moved.deltaAtMove,
          allOf(greaterThan(-79.5), lessThan(-40.5)),
          reason:
              "setup: c slides down from h's move and is held 40 up by the "
              "gap when the drop is made",
        );
        expect(
          moved.controller.getIndexInParent("g"),
          6,
          reason: "setup: the drop moves g",
        );
        expect(
          moved.later.first,
          closeTo(undisturbed.later.first!, 0.01),
          reason:
              "in the frame that applies the drop, c stands where its slide "
              "has brought it, 40 up as the gap held it",
        );
      },
    );

    testWidgets(
      "leaves a sliding row on its course while rows of uneven heights grow "
      "above it",
      (tester) async {
        final undisturbed = await _unevenExpandWithMoveBetweenFrames(tester);
        final moved = await _unevenExpandWithMoveBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 6);
          },
        );
        expect(
          moved.cDeltaAtMove.abs(),
          greaterThan(0.5),
          reason: "setup: c slides when the move is made",
        );
        expect(
          moved.p1Animates,
          isTrue,
          reason: "setup: p expands when the move is made",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          6,
          reason: "setup: the move moves h",
        );
        expect(
          _topDifferences(moved.later, undisturbed.later),
          isEmpty,
          reason: "c keeps to its slide's course",
        );
      },
    );

    testWidgets(
      "gives no slide to a row it leaves where it is while rows of uneven "
      "heights grow above it",
      (tester) async {
        final moved = await _unevenExpandWithMoveBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 6);
          },
        );
        expect(
          moved.p1Animates,
          isTrue,
          reason: "setup: p expands when the move is made",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          6,
          reason: "setup: the move moves h",
        );
        expect(
          {
            for (final MapEntry(:key, :value) in moved.stillDeltas.entries)
              if (value != 0.0) key: value,
          },
          isEmpty,
          reason: "a row the move leaves where it is gets no slide",
        );
      },
    );

    testWidgets(
      "leaves the rows below a row a later call starts removing on their "
      "course, as the remove made alone does",
      (tester) async {
        final alone = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.remove(key: "y");
          },
        );
        final moved = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 8);
            controller.remove(key: "y");
          },
        );
        expect(
          moved.xApplied - moved.xAtMove,
          greaterThan(0.5),
          reason: "setup: x enters on a running standalone animation",
        );
        expect(
          moved.animatingApplied,
          contains("y"),
          reason: "setup: y exits in the frame that applies the calls",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          lessThan(moved.controller.getIndexInParent("g")),
          reason: "setup: the move puts h before g",
        );
        expect(
          _topDifferences(moved.later, alone.later),
          isEmpty,
          reason: "b keeps to the course of y's exit",
        );
      },
    );

    testWidgets(
      "leaves the rows below a row whose enter a later call reverses on "
      "their course, as the remove made alone does",
      (tester) async {
        final alone = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.remove(key: "x");
          },
        );
        final moved = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 8);
            controller.remove(key: "x");
          },
        );
        expect(
          moved.xAtMove,
          greaterThan(0.5),
          reason: "setup: x is entering when the calls are made",
        );
        expect(
          moved.xApplied,
          lessThan(moved.xAtMove - 0.5),
          reason: "setup: x's enter turns into an exit",
        );
        expect(
          moved.controller.getIndexInParent("h"),
          lessThan(moved.controller.getIndexInParent("g")),
          reason: "setup: the move puts h before g",
        );
        expect(
          _topDifferences(moved.later, alone.later),
          isEmpty,
          reason: "b keeps to the course of x's exit",
        );
      },
    );

    testWidgets(
      "starts a row a moved row passes, which a later call starts removing, "
      "from where it was drawn, moved only by the animation it leaves "
      "running",
      (tester) async {
        // c moves up past y and b to the place of y, whose staged extent is
        // the one c's exit starts from.
        int? cMovedTo;
        final moved = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("c", null, index: 2);
            cMovedTo = controller.getIndexInParent("c");
            controller.remove(key: "c");
          },
        );
        expect(
          moved.xApplied - moved.xAtMove,
          greaterThan(0.5),
          reason: "setup: x grows in the frame that applies the calls",
        );
        expect(
          moved.animatingApplied,
          contains("c"),
          reason: "setup: c exits in the frame that applies the calls",
        );
        expect(cMovedTo, 2, reason: "setup: the move takes c above y and b");
        expect(
          moved.later.first,
          closeTo(moved.atMove! + moved.xApplied - moved.xAtMove, 0.01),
          reason:
              "in the frame that applies the calls, b stands where it was "
              "drawn plus what x grew",
        );
      },
    );

    testWidgets(
      "starts the rows below a row removed and inserted again at its place "
      "from where they were drawn, moved only by the animation it leaves "
      "running",
      (tester) async {
        final moved = await _enterWithCallsBetweenFrames(
          tester,
          betweenFrames: (controller) {
            controller.moveNode("h", null, index: 8);
            controller.remove(key: "y", animate: false);
            controller.insertRoot(
              const TreeNode(key: "y", data: Node("y")),
              index: 2,
            );
          },
        );
        expect(
          moved.xApplied - moved.xAtMove,
          greaterThan(0.5),
          reason: "setup: x grows in the frame that applies the calls",
        );
        expect(
          moved.animatingApplied,
          contains("y"),
          reason: "setup: y enters again in the frame that applies the calls",
        );
        expect(
          moved.controller.getIndexInParent("y"),
          2,
          reason: "setup: y is back at its place",
        );
        expect(
          moved.later.first,
          closeTo(moved.atMove! + moved.xApplied - moved.xAtMove, 0.01),
          reason:
              "in the frame that applies the calls, b stands where it was "
              "drawn plus what x grew",
        );
      },
    );
  });

  group("a move that changes one direction of a sliding row", () {
    testWidgets("leaves the row's sideways slide on its clock", (tester) async {
      final from = [
        const Node("a", [Node("a1")]),
        ..._leaves(["b", "c", "d", "e", "f", "g", "h"]),
      ];
      final to = [
        const Node("a", [Node("a1"), Node("b")]),
        ..._leaves(["c", "d", "e", "f", "g", "h"]),
      ];
      final undisturbed = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
        indentWidth: 24,
      );
      final moved = await _slideWithSyncMidSlide(
        tester,
        from: from,
        to: to,
        next: [
          const Node("a", [Node("b"), Node("a1")]),
          ..._leaves(["c", "d", "e", "f", "g", "h"]),
        ],
        key: "b",
        indentWidth: 24,
      );

      expect(
        moved.atMove!.left,
        allOf(greaterThan(0.5), lessThan(23.5)),
        reason: "setup: b is mid-way into its new indent when the sync lands",
      );
      expect(
        moved.later.first!.top,
        allOf(greaterThan(40.5), lessThan(79.5)),
        reason: "setup: the sync sends b up, and b slides there",
      );
      expect(
        moved.later.last!.top,
        closeTo(40, 0.01),
        reason: "setup: b ends at the place the sync gives it",
      );
      final lefts = <String>[];
      for (var i = 0; i < undisturbed.later.length; i++) {
        final left = moved.later[i]!.left;
        final expected = undisturbed.later[i]!.left;
        if ((left - expected).abs() > 0.01) {
          lefts.add("eighth ${i + 4}: left $left, expected $expected");
        }
      }
      expect(
        lefts,
        isEmpty,
        reason: "b's sideways slide goes on as if the sync had not landed",
      );
    });

    testWidgets("leaves the row's vertical slide on its clock", (tester) async {
      final from = [
        ..._leaves(["a", "b", "c", "d"]),
        const Node("e", [Node("e1")]),
      ];
      final to = [
        ..._leaves(["a", "c", "d"]),
        const Node("e", [Node("e1")]),
        const Node("b"),
      ];
      final undisturbed = await _slideWithMoveBetweenFrames(
        tester,
        from: from,
        to: to,
        key: "b",
        indentWidth: 24,
      );
      final moved = await _slideWithSyncMidSlide(
        tester,
        from: from,
        to: to,
        next: [
          ..._leaves(["a", "c", "d"]),
          const Node("e", [Node("e1"), Node("b")]),
        ],
        key: "b",
        indentWidth: 24,
      );

      expect(
        moved.atMove!.top,
        allOf(greaterThan(40.5), lessThan(199.5)),
        reason: "setup: b is mid-slide when the sync lands",
      );
      expect(
        moved.later.last!.left,
        closeTo(24, 0.01),
        reason: "setup: the sync puts b a level deeper",
      );
      expect(
        moved.later.first!.left,
        lessThan(23.5),
        reason: "b slides into its new indent",
      );
      final tops = <String>[];
      for (var i = 0; i < undisturbed.later.length; i++) {
        final top = moved.later[i]!.top;
        final expected = undisturbed.later[i]!.top;
        if ((top - expected).abs() > 0.01) {
          tops.add("eighth ${i + 4}: top $top, expected $expected");
        }
      }
      expect(
        tops,
        isEmpty,
        reason: "b's vertical slide goes on as if the sync had not landed",
      );
    });
  });

  group("a move that changes both directions of a sliding row", () {
    testWidgets(
      "restarts them on one clock, so the row slides in a straight line",
      (tester) async {
        // b's vertical delta when the sync lands is large enough to keep
        // the full duration, while its 24 px sideways delta alone would
        // settle in less.
        final deltas = await _deltasAfter(
          tester,
          move: (controller, tree) async {
            await tester.pumpWidget(
              tree([
                ..._leaves(["a", "c", "d"]),
                const Node("e", [Node("b"), Node("e1")]),
              ]),
            );
          },
        );
        _expectStraightLine(deltas);
      },
    );

    testWidgets(
      "restarts them on one clock adapted to their deltas, so the row "
      "slides in a straight line",
      (tester) async {
        // The sync puts b a level deeper, under c, close to where its
        // slide has brought it, so neither delta is large enough to keep
        // the full duration.
        final deltas = await _deltasAfter(
          tester,
          move: (controller, tree) async {
            await tester.pumpWidget(
              tree([
                const Node("a"),
                const Node("c", [Node("b")]),
                const Node("d"),
                const Node("e", [Node("e1")]),
              ]),
            );
          },
        );
        expect(
          deltas[7].y,
          0.0,
          reason:
              "setup: b's vertical slide ends within seven eighths, short of "
              "the full duration, so the move adapted its clock",
        );
        _expectStraightLine(deltas);
      },
    );

    testWidgets(
      "with a zero duration re-bases them on one clock, so the row slides "
      "in a straight line",
      (tester) async {
        final deltas = await _deltasAfter(
          tester,
          move: (controller, tree) async {
            // A sync that puts b a level deeper restarts only its
            // sideways clock, on a duration of its own, while the
            // vertical clock runs on.
            await tester.pumpWidget(
              tree([
                ..._leaves(["a", "c", "d"]),
                const Node("e", [Node("e1"), Node("b")]),
              ]),
            );
            await tester.pump(_eighth);
            expect(
              controller.getSlideDeltaX("b"),
              lessThan(-0.5),
              reason: "setup: b slides sideways before the instant move",
            );
            controller.moveNode(
              "b",
              null,
              index: 1,
              slideDuration: Duration.zero,
            );
            await tester.pump();
          },
        );
        _expectStraightLine(deltas);
      },
    );
  });
}
