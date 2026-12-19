/// Where a tree draws a row that slides out to a viewport edge when a move
/// or a scroll reaches it mid-slide: the row starts where it is drawn and
/// slides on from there, whether a move reveals it, brings it back on
/// screen or leaves it sliding out, and a row revealed from a folded parent
/// below the viewport enters from below its edge. A scroll that brings the
/// row's place on screen aims it at that place as the tree measures it,
/// through rows it had only estimated. Of two trees on one controller, the
/// one that draws such a row on screen slides it into a new indent the same
/// whichever tree lays out last. A row sliding in from below the viewport's
/// edge, or out past its top edge after a scroll, whose top a sync or a move
/// leaves where it is slides on as if neither were made, and slides into a
/// new indent the sync or the move gives it on the way.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';
import 'visible_paint_helpers.dart';

final Duration _eighth = const Duration(milliseconds: 250) ~/ 8;

/// The roots `c[from]` to `c[to - 1]`, leaves.
List<Node> _rows(int from, int to) {
  return [for (var i = from; i < to; i++) Node("c$i")];
}

/// A [foldedTree] on [scroll], holding the controller it creates.
class _Tree {
  _Tree(
    this.scroll, {
    this.folded = const <String>{},
    this.indentWidth = 0,
    this.leadingSpacers = 0,
  });

  final ScrollController scroll;
  final Set<String> folded;
  final double indentWidth;
  final int leadingSpacers;
  late TreeController<String, Node> controller;

  Widget build(List<Node> roots) {
    return foldedTree(
      roots: roots,
      folded: folded,
      indentWidth: indentWidth,
      leadingSpacers: leadingSpacers,
      scrollController: scroll,
      onControllerCreated: (controller) {
        this.controller = controller;
      },
    );
  }
}

/// Pumps a fresh tree of [from], syncs it to [to] and pumps [eighths]
/// eighths of the slide that follows.
Future<_Tree> _midSlide(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  Set<String> folded = const <String>{},
  double indentWidth = 0,
  int eighths = 3,
}) async {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final tree = _Tree(scroll, folded: folded, indentWidth: indentWidth);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(tree.build(from));
  await tester.pumpWidget(tree.build(to));
  await tester.pump();
  for (var k = 0; k < eighths; k++) {
    await tester.pump(_eighth);
  }
  return tree;
}

/// Where [key] is drawn after each of ten more eighths, the top and left
/// of its painted part or null when nothing paints it, and whether its
/// slide still moves it then.
Future<List<({double? top, double? left, bool sliding})>> _trail(
  WidgetTester tester,
  _Tree tree,
  String key,
) async {
  final trail = <({double? top, double? left, bool sliding})>[];
  for (var k = 1; k <= 10; k++) {
    await tester.pump(_eighth);
    final painted = sampleFolded(tester, [key], "e$k").rows[key]!.painted;
    trail.add((
      top: painted?.top,
      left: painted?.left,
      sliding:
          tree.controller.getSlideDelta(key) != 0.0 ||
          tree.controller.getSlideDeltaX(key) != 0.0,
    ));
  }
  return trail;
}

/// The samples of [actual] whose top differs by more than 0.01 from the same
/// sample of [expected], or is drawn in one and not the other.
List<String> _topDifferences(
  List<({double? top, double? left, bool sliding})> actual,
  List<({double? top, double? left, bool sliding})> expected,
) {
  final differences = <String>[];
  for (var k = 0; k < expected.length; k++) {
    final top = actual[k].top;
    final want = expected[k].top;
    final same = top == null || want == null
        ? top == want
        : (top - want).abs() <= 0.01;
    if (!same) {
      differences.add("e${k + 1}: $top, expected $want");
    }
  }
  return differences;
}

/// The roots of a tree whose row `b`, second, moves to the end of 40 more.
final List<Node> _bSecond = [const Node("a"), const Node("b"), ..._rows(0, 40)];

/// [_bSecond] after `b` moved to the end: `b` slides out to the bottom
/// edge as an edge ghost.
final List<Node> _bLast = [const Node("a"), ..._rows(0, 40), const Node("b")];

/// Asserts that [key] is drawn within 0.01 of the same top in [actual] as
/// in [expected] at each of [expected]'s samples, or undrawn in both.
void _expectSameTops(
  List<FoldedSample> actual,
  List<FoldedSample> expected,
  String key,
) {
  final mismatches = <String>[];
  for (final sample in expected) {
    final want = sample.rows[key]!.top;
    final got = sampleAt(actual, sample.label).rows[key]!.top;
    final same = want == null || got == null
        ? want == got
        : (want - got).abs() <= 0.01;
    if (!same) {
      mismatches.add("${sample.label}: $got, not $want");
    }
  }
  expect(mismatches, isEmpty, reason: "$key's tops");
}

/// What the tree of two on one controller that draws `b` on screen shows
/// when a move puts `b` a level deeper while it slides there and, in the
/// other tree, out to the viewport's bottom edge: the left of `b`'s row in
/// the frame the move applies and after each of nine more eighths, null
/// when nothing paints it, with whether the other tree then holds an edge
/// ghost. [edgeTreeLast] puts the tree that draws `b` at its edge second in
/// the column, so that it lays out last.
Future<({List<double?> lefts, bool edgeGhost})> _besideAnEdgeTree(
  WidgetTester tester, {
  required bool edgeTreeLast,
}) async {
  final controller = TreeController<String, String>(
    vsync: const TestVSync(),
    indentWidth: 24,
    animationStyle: TreeAnimationStyle.uniform(
      duration: const Duration(milliseconds: 250),
      curve: Curves.linear,
    ),
  );
  addTearDown(controller.dispose);
  final edgeScroll = ScrollController();
  addTearDown(edgeScroll.dispose);
  final onScreenScroll = ScrollController(initialScrollOffset: 1600);
  addTearDown(onScreenScroll.dispose);
  final step = ValueNotifier<int>(0);
  addTearDown(step.dispose);
  TreeNode<String, String> node(String key) {
    return TreeNode(key: key, data: key);
  }

  controller.setRoots([
    node("a"),
    node("b"),
    for (var i = 0; i < 40; i++) node("c$i"),
    node("d"),
    for (var i = 0; i < 40; i++) node("f$i"),
  ]);
  controller.setChildren("d", [node("e")]);
  controller.expand(key: "d", animate: false);
  Widget scrollView(ScrollController scroll) {
    return Expanded(
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverTree<String, String>(
            controller: controller,
            nodeBuilder: (context, key, depth) {
              return SizedBox(height: 40, child: Text(key));
            },
          ),
        ],
      ),
    );
  }

  var moves = 0;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: step,
          builder: (context, value, child) {
            if (value == 1 && moves == 0) {
              moves = 1;
              controller.moveNode("b", null, index: 42);
            }
            if (value == 2 && moves == 1) {
              moves = 2;
              controller.moveNode("b", "d", index: 1);
            }
            return Column(
              children: edgeTreeLast
                  ? [scrollView(onScreenScroll), scrollView(edgeScroll)]
                  : [scrollView(edgeScroll), scrollView(onScreenScroll)],
            );
          },
        ),
      ),
    ),
  );
  final renders = tester
      .renderObjectList<RenderSliverTree<String, String>>(
        find.byType(SliverTree<String, String>),
      )
      .toList();
  final onScreen = renders[edgeTreeLast ? 0 : 1];
  final edge = renders[edgeTreeLast ? 1 : 0];
  double? leftOfB() {
    final box = onScreen.getChildForNode("b");
    if (box == null) {
      return null;
    }
    for (final paint in allRowPaints(onScreen)) {
      if (identical(paint.child, box) && paint.painted != null) {
        return paint.box.left;
      }
    }
    return null;
  }

  step.value = 1;
  await tester.pump();
  for (var k = 0; k < 3; k++) {
    await tester.pump(_eighth);
  }
  step.value = 2;
  await tester.pump();
  final edgeGhost = edge.debugComposerGhostCount > 0;
  final lefts = <double?>[leftOfB()];
  for (var k = 0; k < 9; k++) {
    await tester.pump(_eighth);
    lefts.add(leftOfB());
  }
  return (lefts: lefts, edgeGhost: edgeGhost);
}

void main() {
  testWidgets(
    "a row revealed while it slides out to the viewport's edge starts where "
    "it is drawn when the list scrolls in the same frame",
    (tester) async {
      // x slides from under a to the bottom edge, b resting off screen.
      // Two eighths in, x moves back under a as the list scrolls by 30.
      final tree = await _midSlide(
        tester,
        from: [
          const Node("a", [Node("x")]),
          ..._rows(0, 40),
          const Node("b", [Node("z")]),
        ],
        to: [
          const Node("a"),
          ..._rows(0, 40),
          const Node("b", [Node("z"), Node("x")]),
        ],
        folded: const {"b"},
        eighths: 2,
      );
      expect(
        foldedRender(tester).debugPhantomExitGhostCount,
        greaterThan(0),
        reason: "setup: x slides out as an exit record",
      );
      final before = sampleFolded(tester, ["x"], "before");
      final scrollOffsets = <double>[];
      final samples = await applyAndSample(
        tester,
        ["x"],
        apply: () {
          tree.controller.moveNode("x", "a", index: 0, animate: true);
          tree.scroll.jumpTo(30);
        },
        onSample: () {
          scrollOffsets.add(foldedRender(tester).constraints.scrollOffset);
        },
      );
      expect(
        scrollOffsets.first,
        30,
        reason: "setup: the scroll lands in the applying frame",
      );
      for (final label in ["apply", "pump"]) {
        expectStandsAt(sampleAt(samples, label), "x", before.rows["x"]!.top!);
      }
      expectStandsAt(sampleAt(samples, "end"), "x", 10);
    },
  );

  testWidgets(
    "a row sliding out to the viewport's edge whose place a scroll brings "
    "on screen starts where it is drawn when a move lands in the same frame",
    (tester) async {
      final tree = await _midSlide(tester, from: _bSecond, to: _bLast);
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup: b slides out as an edge ghost",
      );
      final before = sampleFolded(tester, ["b"], "before");
      final samples = await applyAndSample(
        tester,
        ["b"],
        apply: () {
          tree.controller.moveNode("c3", null, index: 5, animate: true);
          tree.scroll.jumpTo(tree.scroll.position.maxScrollExtent);
        },
      );
      for (final label in ["apply", "pump"]) {
        expectStandsAt(sampleAt(samples, label), "b", before.rows["b"]!.top!);
      }
      expect(
        sampleAt(samples, "end").rows["b"]!.painted?.height,
        closeTo(40, 0.01),
        reason: "setup: b's place is on screen after the scroll",
      );
    },
  );

  testWidgets(
    "a row sliding out to one viewport edge whose place a scroll carries "
    "past the other is drawn as it is without a move in the same frame",
    (tester) async {
      // b's place, 840, is below the viewport, then above it once the list
      // scrolls to 1000, so b turns to slide out through the top edge.
      Future<List<FoldedSample>> run({required bool move}) async {
        final tree = await _midSlide(
          tester,
          from: _bSecond,
          to: [
            const Node("a"),
            ..._rows(0, 20),
            const Node("b"),
            ..._rows(20, 40),
          ],
        );
        return applyAndSample(
          tester,
          ["b"],
          apply: () {
            if (move) {
              tree.controller.moveNode("c33", null, index: 36, animate: true);
            }
            tree.scroll.jumpTo(1000);
          },
        );
      }

      final alone = await run(move: false);
      final top = sampleAt(alone, "apply").rows["b"]!.top;
      expect(top, isNotNull, reason: "setup: b is drawn as the list scrolls");
      expect(
        sampleAt(alone, "e4").rows["b"]!.top,
        lessThan(top!),
        reason: "setup: b turns to slide out through the top edge",
      );
      expect(
        sampleAt(alone, "end").rows["b"]!.top,
        isNull,
        reason: "setup: b ends above the viewport",
      );
      _expectSameTops(await run(move: true), alone, "b");
    },
  );

  testWidgets(
    "a row sliding out to the viewport's edge whose place stays off screen "
    "is drawn as it is without a move in the same frame as a scroll",
    (tester) async {
      Future<List<FoldedSample>> run({required bool move}) async {
        final tree = await _midSlide(tester, from: _bSecond, to: _bLast);
        return applyAndSample(
          tester,
          ["b"],
          apply: () {
            if (move) {
              tree.controller.moveNode("c3", null, index: 5, animate: true);
            }
            tree.scroll.jumpTo(30);
          },
        );
      }

      final alone = await run(move: false);
      expect(
        sampleAt(alone, "apply").rows["b"]!.top,
        isNotNull,
        reason: "setup: b is drawn as the list scrolls",
      );
      expect(
        sampleAt(alone, "end").rows["b"]!.top,
        isNull,
        reason: "setup: b ends below the viewport",
      );
      _expectSameTops(await run(move: true), alone, "b");
    },
  );

  testWidgets(
    "a row revealed from a folded parent below the viewport enters from "
    "below its edge when the list scrolls in the same frame",
    (tester) async {
      // a stands at 200 behind five spacers; x, hidden in b at the end of
      // the list, moves under a as the list scrolls by 100, more than the
      // edge's 60 px overhang.
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final tree = _Tree(scroll, folded: const {"b"}, leadingSpacers: 5);
      await tester.pumpWidget(
        tree.build([
          const Node("a", [Node("w")]),
          ..._rows(0, 40),
          const Node("b", [Node("z"), Node("x")]),
        ]),
      );
      final scrollOffsets = <double>[];
      final samples = await applyAndSample(
        tester,
        ["x"],
        apply: () {
          tree.controller.moveNode("x", "a", index: 0, animate: true);
          scroll.jumpTo(100);
        },
        onSample: () {
          scrollOffsets.add(foldedRender(tester).constraints.scrollOffset);
        },
      );
      expect(
        scrollOffsets.first,
        100,
        reason: "setup: the scroll lands in the applying frame",
      );
      for (final label in ["apply", "pump"]) {
        expect(
          sampleAt(samples, label).rows["x"]!.painted,
          isNull,
          reason: "x is undrawn at $label",
        );
      }
      expectStandsAt(sampleAt(samples, "end"), "x", 140);
    },
  );

  testWidgets(
    "a row sliding out to the viewport's edge that a move brings back on "
    "screen a level deeper slides from where it is drawn to its new place",
    (tester) async {
      final tree = await _midSlide(
        tester,
        from: [
          const Node("a", [Node("w")]),
          const Node("b"),
          ..._rows(0, 40),
        ],
        to: [
          const Node("a", [Node("w")]),
          ..._rows(0, 40),
          const Node("b"),
        ],
        indentWidth: 24,
      );
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup: b slides out as an edge ghost",
      );
      final before = sampleFolded(tester, ["b"], "before");
      final samples = await applyAndSample(
        tester,
        ["b"],
        apply: () {
          tree.controller.moveNode("b", "a", index: 1, animate: true);
        },
      );
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        expectStandsAt(sample, "b", before.rows["b"]!.top!);
        expect(
          sample.rows["b"]!.painted?.left,
          before.rows["b"]!.painted!.left,
          reason: "b's left at $label",
        );
      }
      var previous = before.rows["b"]!.top!;
      for (final sample in samples) {
        final top = sample.rows["b"]!.top;
        expect(top, isNotNull, reason: "b is drawn at ${sample.label}");
        expect(
          top,
          lessThanOrEqualTo(previous + 0.01),
          reason: "b moves only up at ${sample.label}",
        );
        previous = top!;
      }
      expect(
        sampleAt(samples, "e1").rows["b"]!.painted!.left,
        allOf(greaterThan(0), lessThan(24)),
        reason: "b slides to its indent",
      );
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "b", 80);
      expect(end.rows["b"]!.painted!.left, 24, reason: "b's left at end");
    },
  );

  testWidgets(
    "a row sliding out to the viewport's edge whose place a scroll alone "
    "brings on screen starts where it is drawn",
    (tester) async {
      // The rows between the top and b were never measured, so b's place
      // is first read from estimated heights.
      final tree = await _midSlide(tester, from: _bSecond, to: _bLast);
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup: b slides out as an edge ghost",
      );
      final before = sampleFolded(tester, ["b"], "before");
      final samples = await applyAndSample(
        tester,
        ["b"],
        apply: () {
          tree.scroll.jumpTo(tree.scroll.position.maxScrollExtent);
        },
      );
      for (final label in ["apply", "pump"]) {
        expectStandsAt(sampleAt(samples, label), "b", before.rows["b"]!.top!);
      }
      expect(
        sampleAt(samples, "end").rows["b"]!.painted?.height,
        closeTo(40, 0.01),
        reason: "setup: b's place is on screen after the scroll",
      );
    },
  );

  for (final move in [false, true]) {
    testWidgets(
      "a row sliding out to the viewport's edge whose measured place a "
      "scroll brings on screen slides there without leaving the screen"
      "${move ? ", with a move in the same frame" : ""}",
      (tester) async {
        // Scrolled to 1070, b's measured place, 1640, stands at 570 on
        // screen, while the place estimated from rows never measured lies
        // below the viewport.
        final tree = await _midSlide(tester, from: _bSecond, to: _bLast);
        final before = sampleFolded(tester, ["b"], "before");
        final samples = await applyAndSample(
          tester,
          ["b"],
          apply: () {
            if (move) {
              tree.controller.moveNode("c3", null, index: 5, animate: true);
            }
            tree.scroll.jumpTo(1070);
          },
        );
        final end = sampleAt(samples, "end");
        expectStandsAt(end, "b", 570);
        expectStandsAt(sampleAt(samples, "apply"), "b", before.rows["b"]!.top!);
        for (final sample in samples) {
          final top = sample.rows["b"]!.top;
          expect(top, isNotNull, reason: "b is drawn at ${sample.label}");
          expect(
            top,
            lessThanOrEqualTo(570.01),
            reason: "b stays above its place at ${sample.label}",
          );
        }
      },
    );
  }

  testWidgets(
    "a row sliding out to the viewport's edge that a move puts a level "
    "deeper, its place still off screen, slides into its new indent on its "
    "way out",
    (tester) async {
      final from = [
        const Node("a"),
        const Node("b"),
        ..._rows(0, 39),
        const Node("d", [Node("e")]),
      ];
      final to = [
        const Node("a"),
        ..._rows(0, 39),
        const Node("d", [Node("e")]),
        const Node("b"),
      ];
      final undisturbedTree = await _midSlide(
        tester,
        from: from,
        to: to,
        indentWidth: 24,
      );
      final undisturbed = await _trail(tester, undisturbedTree, "b");

      final tree = await _midSlide(tester, from: from, to: to, indentWidth: 24);
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup: b slides out as an edge ghost",
      );
      final before = sampleFolded(tester, ["b"], "before").rows["b"]!.painted;
      expect(
        before,
        isNotNull,
        reason: "setup: b is drawn when the move lands",
      );
      expect(
        before!.top,
        allOf(greaterThan(40.5), lessThan(599.5)),
        reason: "setup: b is mid-slide when the move lands",
      );
      await tester.pumpWidget(
        tree.build([
          const Node("a"),
          ..._rows(0, 39),
          const Node("d", [Node("e"), Node("b")]),
        ]),
      );
      expect(
        tree.controller.getDepth("b"),
        1,
        reason: "setup: the move puts b a level deeper",
      );
      final applied = sampleFolded(tester, ["b"], "apply").rows["b"]!.painted;
      expect(
        applied?.top,
        closeTo(before.top, 0.01),
        reason: "b stands where it was drawn in the frame the move applies",
      );
      expect(
        applied?.left,
        closeTo(0, 0.01),
        reason: "b's left holds in the frame the move applies",
      );
      final moved = await _trail(tester, tree, "b");
      final tops = <String>[];
      for (var k = 0; k < moved.length; k++) {
        final top = moved[k].top;
        final expected = undisturbed[k].top;
        final same =
            (top == null && expected == null) ||
            (top != null && expected != null && (top - expected).abs() <= 0.01);
        if (!same) {
          tops.add("e${k + 1}: $top, expected $expected");
        }
      }
      expect(tops, isEmpty, reason: "b slides out as if no move were made");
      expect(
        moved.first.left,
        allOf(greaterThan(0.5), lessThan(23.5)),
        reason: "b slides into its new indent",
      );
      expect(
        moved.indexWhere((at) => !at.sliding),
        undisturbed.indexWhere((at) => !at.sliding),
        reason: "b's slide ends where an undisturbed one does",
      );
    },
  );

  testWidgets(
    "of two trees on one controller, the one that draws a row on screen "
    "slides it into a new indent the same whichever tree lays out last, "
    "while the other draws it sliding out to its edge",
    (tester) async {
      final edgeTreeFirst = await _besideAnEdgeTree(
        tester,
        edgeTreeLast: false,
      );
      await tester.pumpWidget(const SizedBox());
      final edgeTreeLast = await _besideAnEdgeTree(tester, edgeTreeLast: true);
      for (final run in [edgeTreeFirst, edgeTreeLast]) {
        expect(
          run.edgeGhost,
          isTrue,
          reason: "setup: the other tree draws b sliding out to its edge",
        );
        expect(
          run.lefts.every((left) => left != null),
          isTrue,
          reason: "setup: the tree draws b on screen throughout, ${run.lefts}",
        );
      }
      expect(
        edgeTreeFirst.lefts.last,
        closeTo(24, 0.01),
        reason: "setup: b reaches its new indent",
      );
      final differences = <String>[];
      for (var k = 0; k < edgeTreeLast.lefts.length; k++) {
        final left = edgeTreeLast.lefts[k]!;
        final expected = edgeTreeFirst.lefts[k]!;
        if ((left - expected).abs() > 0.01) {
          differences.add("e$k: $left, expected $expected");
        }
      }
      expect(
        differences,
        isEmpty,
        reason:
            "b's sideways slide does not depend on which tree lays out last",
      );
      final lefts = [for (final left in edgeTreeLast.lefts) left!];
      final firstStep = lefts[1] - lefts[0];
      final jumps = <String>[];
      for (var k = 1; k < lefts.length; k++) {
        final step = lefts[k] - lefts[k - 1];
        if (step < -0.01 || step > firstStep + 0.01) {
          jumps.add("e$k: ${lefts[k - 1]} to ${lefts[k]}");
        }
      }
      expect(
        jumps,
        isEmpty,
        reason:
            "b eases into its indent with no jump, at most $firstStep "
            "an eighth",
      );
    },
  );

  testWidgets(
    "a row sliding out to the viewport's edge and into a new indent, whose "
    "measured place a scroll brings on screen, slides into its indent on "
    "the clock it had",
    (tester) async {
      // Scrolled to 1150, b's measured place, 1720, stands at 570 on
      // screen, while the place estimated from rows never measured lies
      // below the viewport.
      final from = [
        const Node("a"),
        const Node("b"),
        ..._rows(0, 40),
        const Node("d", [Node("e")]),
      ];
      final to = [
        const Node("a"),
        ..._rows(0, 40),
        const Node("d", [Node("e"), Node("b")]),
      ];
      final undisturbedTree = await _midSlide(
        tester,
        from: from,
        to: to,
        indentWidth: 24,
      );
      final undisturbed = <double>[];
      for (var k = 0; k < 6; k++) {
        await tester.pump(_eighth);
        undisturbed.add(undisturbedTree.controller.getSlideDeltaX("b"));
      }

      final tree = await _midSlide(tester, from: from, to: to, indentWidth: 24);
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup: b slides out as an edge ghost",
      );
      expect(
        tree.controller.getSlideDeltaX("b"),
        lessThan(-0.5),
        reason: "setup: b slides sideways when the scroll lands",
      );
      final before = sampleFolded(tester, ["b"], "before").rows["b"]!.painted;
      final deltaY = tree.controller.getSlideDelta("b");
      tree.scroll.jumpTo(1150);
      await tester.pump();
      expect(
        (tree.controller.getSlideDelta("b") - deltaY).abs(),
        greaterThan(0.5),
        reason: "setup: the scroll re-aims b's vertical slide",
      );
      final applied = sampleFolded(tester, ["b"], "apply").rows["b"]!.painted;
      expect(
        applied?.left,
        closeTo(before!.left, 0.01),
        reason: "b's left holds in the frame the scroll applies",
      );
      final differences = <String>[];
      for (var k = 0; k < undisturbed.length; k++) {
        await tester.pump(_eighth);
        final deltaX = tree.controller.getSlideDeltaX("b");
        if ((deltaX - undisturbed[k]).abs() > 0.01) {
          differences.add("e${k + 1}: $deltaX, expected ${undisturbed[k]}");
        }
      }
      expect(
        differences,
        isEmpty,
        reason: "b's sideways slide runs on as if no scroll were made",
      );
    },
  );

  for (final betweenFrames in [false, true]) {
    testWidgets("a row sliding in from below the viewport's edge that a "
        "${betweenFrames ? "move made between frames" : "sync"} of two rows "
        "below it leaves where it is slides on as if no "
        "${betweenFrames ? "move" : "sync"} were made", (tester) async {
      // b moving to the end takes every row after it up by 40: c13
      // slides in from below the bottom edge to 560.
      final undisturbedTree = await _midSlide(
        tester,
        from: _bSecond,
        to: _bLast,
      );
      final undisturbed = await _trail(tester, undisturbedTree, "c13");

      final tree = await _midSlide(tester, from: _bSecond, to: _bLast);
      expect(
        sampleFolded(tester, ["c13"], "before").rows["c13"]!.painted,
        isNull,
        reason: "setup: c13 is drawn below the viewport when the move lands",
      );
      expect(
        tree.controller.getSlideDelta("c13"),
        greaterThan(40.5),
        reason: "setup: c13 slides in from below the bottom edge",
      );
      if (betweenFrames) {
        tree.controller.moveNode("c38", null, index: 40);
      } else {
        await tester.pumpWidget(
          tree.build([
            const Node("a"),
            ..._rows(0, 38),
            const Node("c39"),
            const Node("c38"),
            const Node("b"),
          ]),
        );
      }
      final moved = await _trail(tester, tree, "c13");
      expect(
        tree.controller.getIndexInParent("c38"),
        40,
        reason: "setup: c38 moved",
      );
      expect(
        _topDifferences(moved, undisturbed),
        isEmpty,
        reason: "c13 slides in as if nothing moved",
      );
    });

    testWidgets("a row sliding in from below the viewport's edge that a "
        "${betweenFrames ? "move made between frames" : "sync"} puts a level "
        "deeper where it is slides in on its course and into its indent", (
      tester,
    ) async {
      final undisturbedTree = await _midSlide(
        tester,
        from: _bSecond,
        to: _bLast,
        indentWidth: 24,
      );
      final undisturbed = await _trail(tester, undisturbedTree, "c13");

      final tree = await _midSlide(
        tester,
        from: _bSecond,
        to: _bLast,
        indentWidth: 24,
      );
      expect(
        sampleFolded(tester, ["c13"], "before").rows["c13"]!.painted,
        isNull,
        reason: "setup: c13 is drawn below the viewport when the move lands",
      );
      expect(
        tree.controller.getSlideDelta("c13"),
        greaterThan(40.5),
        reason: "setup: c13 slides in from below the bottom edge",
      );
      // c12 is the row above c13, so c13 as its first child keeps its top.
      if (betweenFrames) {
        tree.controller.moveNode("c13", "c12", index: 0);
        tree.controller.expand(key: "c12", animate: false);
      } else {
        await tester.pumpWidget(
          tree.build([
            const Node("a"),
            ..._rows(0, 12),
            const Node("c12", [Node("c13")]),
            ..._rows(14, 40),
            const Node("b"),
          ]),
        );
      }
      final moved = await _trail(tester, tree, "c13");
      expect(
        tree.controller.getDepth("c13"),
        1,
        reason: "setup: c13 is a level deeper",
      );
      expect(
        _topDifferences(moved, undisturbed),
        isEmpty,
        reason: "c13 slides in on its course",
      );
      final lefts = [for (final sample in moved) sample.left];
      expect(lefts.last, 24.0, reason: "c13 ends at its new indent, $lefts");
      expect(
        lefts.any((left) => left != null && left > 0.5 && left < 23.5),
        isTrue,
        reason: "c13 slides into its new indent, $lefts",
      );
    });

    testWidgets(
      "a row a scroll leaves sliding out past the viewport's top edge that a "
      "${betweenFrames ? "move made between frames" : "sync"} of two rows "
      "below it leaves where it is slides on as if no "
      "${betweenFrames ? "move" : "sync"} were made",
      (tester) async {
        // b moves from 480 up to 40; the scroll to 200 puts its place above
        // the viewport while it is still drawn on screen.
        final from = [
          const Node("a"),
          ..._rows(0, 11),
          const Node("b"),
          ..._rows(11, 40),
        ];
        final to = [const Node("a"), const Node("b"), ..._rows(0, 40)];
        Future<_Tree> scrolledMidSlide() async {
          final tree = await _midSlide(tester, from: from, to: to, eighths: 2);
          tree.scroll.jumpTo(200);
          await tester.pump(_eighth);
          return tree;
        }

        final undisturbed = await _trail(tester, await scrolledMidSlide(), "b");

        final tree = await scrolledMidSlide();
        final drawn = sampleFolded(tester, ["b"], "before").rows["b"]!.painted;
        expect(
          drawn != null && drawn.top > 0.0,
          isTrue,
          reason: "setup: b is drawn on screen when the move lands, $drawn",
        );
        expect(
          drawn!.top - tree.controller.getSlideDelta("b"),
          lessThan(-40.0),
          reason: "setup: b's place is above the viewport",
        );
        if (betweenFrames) {
          tree.controller.moveNode("c39", null, index: 40);
        } else {
          await tester.pumpWidget(
            tree.build([
              const Node("a"),
              const Node("b"),
              ..._rows(0, 38),
              const Node("c39"),
              const Node("c38"),
            ]),
          );
        }
        final moved = await _trail(tester, tree, "b");
        expect(
          tree.controller.getIndexInParent("c39"),
          40,
          reason: "setup: c39 moved",
        );
        expect(
          _topDifferences(moved, undisturbed),
          isEmpty,
          reason: "b slides out as if nothing moved",
        );
      },
    );
  }
}
