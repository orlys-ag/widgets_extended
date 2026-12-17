/// The extent a tree reports while a move gives a row it keeps visible a
/// new height: it moves from its old value to its new one on the motion's
/// curve, as the rows below slide from where they stood. So it does when a
/// sync moves the row into a parent that stays, one the same sync adds, or
/// one the same sync adds while it drops the old one; for a row a shrink
/// above brings on screen and for a pinned header measured above the
/// cache region; and on each of two trees on one controller. A moved row
/// that grows where it stands is covered by the extent at once.
library;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

/// A node of the tree: its key, the height its row is built at, and its
/// children. Two items are equal when their key and height are, so a sync
/// that gives a node a new height hands the tree a new item.
class Item {
  const Item(this.key, this.height, [this.children = const []]);

  final String key;
  final double height;
  final List<Item> children;

  @override
  bool operator ==(Object other) {
    return other is Item && other.key == key && other.height == height;
  }

  @override
  int get hashCode {
    return Object.hash(key, height);
  }
}

const _duration = Duration(milliseconds: 250);
const _curve = Curves.easeInOut;

Widget _app(
  List<Item> roots, {
  ScrollController? controller,
  int maxStickyDepth = 0,
}) {
  return MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        controller: controller,
        slivers: [
          SyncedSliverTree<String, Item>.hierarchy(
            roots: roots,
            keyOf: (item) {
              return item.key;
            },
            childrenOf: (item) {
              return item.children;
            },
            maxStickyDepth: maxStickyDepth,
            animationStyle: TreeAnimationStyle.uniform(
              duration: _duration,
              curve: _curve,
            ),
            itemBuilder: (context, view) {
              return SizedBox(
                key: ValueKey("row:${view.item.key}"),
                height: view.item.height,
                child: Text(view.item.key),
              );
            },
          ),
        ],
      ),
    ),
  );
}

double _extent(WidgetTester tester) {
  final sliver = tester.renderObject<RenderSliver>(
    find.byType(SyncedSliverTree<String, Item>),
  );
  return sliver.geometry!.scrollExtent;
}

/// The rows' total of [roots], every node expanded.
double _total(List<Item> roots) {
  var total = 0.0;
  for (final item in roots) {
    total += item.height + _total(item.children);
  }
  return total;
}

Map<String, double> _tops(WidgetTester tester) {
  return {
    for (final key in const ["E", "x", "y", "C", "z"])
      if (find.byKey(ValueKey("row:$key")).evaluate().length == 1)
        key: tester.getTopLeft(find.byKey(ValueKey("row:$key"))).dy,
  };
}

/// Syncs [before] to [after], which moves the row x from [from] to [to]
/// tall, and expects the moved row's own change of height to move the
/// sliver's extent with the motion ([_expectFollowsCurve]), to the rows'
/// total of [after]; and every row painted before the sync standing where
/// it stood in the applying frame.
Future<void> _expectEased(
  WidgetTester tester,
  List<Item> before,
  List<Item> after, {
  required double from,
  required double to,
}) async {
  await tester.pumpWidget(_app(before));
  final start = _extent(tester);
  final was = _tops(tester);

  await tester.pumpWidget(_app(after));
  if (from != to) {
    expect(
      tester.getSize(find.byKey(const ValueKey("row:x"))).height,
      to,
      reason:
          "setup sanity: the applying frame lays the moved row out at "
          "its new height",
    );
  }
  final now = _tops(tester);
  for (final MapEntry(:key, :value) in was.entries) {
    expect(
      now[key],
      moreOrLessEquals(value),
      reason: "in the applying frame the row $key stands where it stood",
    );
  }
  await _expectFollowsCurve(tester, start: start, end: _total(after));
}

/// Expects the extent of each of [slivers], by default the one
/// [SyncedSliverTree]'s, read in the frame that applies a change, to be
/// [start], to be [end] once the motion has run, and at each eighth of the
/// motion to be the start plus the curve's share of the change.
Future<void> _expectFollowsCurve(
  WidgetTester tester, {
  required double start,
  required double end,
  List<RenderSliver>? slivers,
}) async {
  final trees =
      slivers ??
      [
        tester.renderObject<RenderSliver>(
          find.byType(SyncedSliverTree<String, Item>),
        ),
      ];
  List<double> read() {
    return [for (final tree in trees) tree.geometry!.scrollExtent];
  }

  final applied = read();
  await tester.pump();
  final samples = <List<double>>[read()];
  for (var eighth = 1; eighth <= 8; eighth++) {
    await tester.pump(_duration ~/ 8);
    samples.add(read());
  }
  await tester.pump(_duration);
  final ended = read();

  final expected = [
    for (var eighth = 0; eighth <= 8; eighth++)
      start + (end - start) * _curve.transform(eighth / 8),
  ];
  for (var tree = 0; tree < trees.length; tree++) {
    final seen =
        "tree $tree: applied ${applied[tree]}, eighths "
        "${[for (final sample in samples) sample[tree]]}, end ${ended[tree]}";
    expect(
      applied[tree],
      moreOrLessEquals(start),
      reason: "the applying frame keeps the extent $start: $seen",
    );
    expect(
      ended[tree],
      moreOrLessEquals(end),
      reason: "the motion ends at the extent $end: $seen",
    );
    for (var eighth = 0; eighth <= 8; eighth++) {
      expect(
        samples[eighth][tree],
        closeTo(expected[eighth], 0.5),
        reason:
            "at eighth $eighth the extent follows the curve from $start to "
            "$end, ${expected[eighth].toStringAsFixed(1)}: $seen",
      );
    }
  }
  expect(tester.takeException(), isNull);
}

void main() {
  group("a moved row whose own height changes with the move moves the "
      "sliver's extent along the motion's curve", () {
    for (final (from, to) in [(55.0, 45.0), (45.0, 55.0), (40.0, 40.0)]) {
      testWidgets("into a parent that stays, x $from to $to", (tester) async {
        await _expectEased(
          tester,
          [
            Item("E", 40, [Item("x", from), const Item("y", 40)]),
            const Item("C", 40, [Item("z", 40)]),
          ],
          [
            const Item("E", 40, [Item("y", 40)]),
            Item("C", 40, [Item("x", to), const Item("z", 40)]),
          ],
          from: from,
          to: to,
        );
      });
    }

    for (final (from, to) in [(80.0, 40.0), (40.0, 80.0), (40.0, 40.0)]) {
      testWidgets("into a parent the same sync adds, x $from to $to", (
        tester,
      ) async {
        await _expectEased(
          tester,
          [
            Item("E", 40, [Item("x", from), const Item("y", 40)]),
          ],
          [
            const Item("E", 40, [Item("y", 40)]),
            Item("C", 40, [Item("x", to)]),
          ],
          from: from,
          to: to,
        );
      });
    }

    for (final (from, to) in [(55.0, 45.0), (40.0, 40.0)]) {
      testWidgets(
        "into a parent the same sync adds while it drops the old parent, "
        "x $from to $to",
        (tester) async {
          await _expectEased(
            tester,
            [
              Item("E", 40, [Item("x", from)]),
            ],
            [
              Item("C", 40, [Item("x", to)]),
            ],
            from: from,
            to: to,
          );
        },
      );
    }
  });

  testWidgets(
    "a moved row that grows where it stands is covered by the extent from "
    "the applying frame on",
    (tester) async {
      await tester.pumpWidget(
        _app(const [
          Item("E", 40, [Item("x", 45)]),
        ]),
      );
      await tester.pumpWidget(
        _app(const [
          Item("C", 40, [Item("x", 55)]),
        ]),
      );
      final sliverTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      final row = find.byKey(const ValueKey("row:x"));
      expect(
        (tester.getTopLeft(row).dy - sliverTop, tester.getSize(row).height),
        (40.0, 55.0),
        reason:
            "setup sanity: the applying frame paints x where it stood, "
            "at its new height",
      );
      final seen = <String>[];
      Future<void> expectCovered(String label) async {
        final bottom = tester.getBottomLeft(row).dy - sliverTop;
        final extent = _extent(tester);
        seen.add("$label $extent over $bottom");
        expect(
          extent,
          greaterThanOrEqualTo(bottom - 0.01),
          reason:
              "at $label the extent covers x, painted down to $bottom: "
              "$seen",
        );
      }

      await expectCovered("the applying frame");
      await tester.pump();
      for (var eighth = 1; eighth <= 8; eighth++) {
        await tester.pump(_duration ~/ 8);
        await expectCovered("eighth $eighth");
      }
      await tester.pump(_duration);
      await expectCovered("the end");
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    "a measured row that a shrink above brings on screen, given a new height "
    "by the same sync, moves the extent along the motion's curve",
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      // a and w, then twenty rows of 40. The sync shrinks w, swaps r0 and
      // r1 so that a reorder slides, and gives r12 a new height; r12 lies
      // below the cache region until w's measurement shrinks it.
      List<Item> roots({
        required double w,
        required double r12,
        required bool swapped,
      }) {
        return [
          const Item("a", 40),
          Item("w", w),
          for (final key in [
            if (swapped) ...["r1", "r0"] else ...["r0", "r1"],
            for (var i = 2; i < 20; i++) "r$i",
          ])
            Item(key, key == "r12" ? r12 : 40),
        ];
      }

      await tester.pumpWidget(
        _app(roots(w: 400, r12: 40, swapped: false), controller: scroll),
      );
      scroll.jumpTo(500);
      await tester.pump();
      scroll.jumpTo(0);
      await tester.pump();
      final controller = tester
          .widget<SliverTree<String, Item>>(
            find.byType(SliverTree<String, Item>),
          )
          .controller;
      final r12 = find.byKey(const ValueKey("row:r12"));
      expect(
        (controller.getMeasuredExtent("r12"), r12.evaluate().length),
        (40.0, 0),
        reason:
            "setup sanity: r12 was measured, and is not built, before "
            "the sync",
      );
      final start = _extent(tester);

      final after = roots(w: 40, r12: 60, swapped: true);
      await tester.pumpWidget(_app(after, controller: scroll));
      expect(
        (
          r12.evaluate().isEmpty ? null : tester.getSize(r12).height,
          tester.getSize(find.byKey(const ValueKey("row:w"))).height,
        ),
        (60.0, 40.0),
        reason:
            "setup sanity: the applying frame builds r12 and lays it and "
            "w out at their new heights",
      );
      await _expectFollowsCurve(tester, start: start, end: _total(after));
    },
  );

  testWidgets(
    "two trees on one controller each move their extent along the motion's "
    "curve when a move gives the moved row a new height",
    (tester) async {
      final controller = TreeController<String, double>(
        vsync: const TestVSync(),
        animationStyle: TreeAnimationStyle.uniform(
          duration: _duration,
          curve: _curve,
        ),
      );
      addTearDown(controller.dispose);
      TreeNode<String, double> node(String key, double height) {
        return TreeNode(key: key, data: height);
      }

      controller.setRoots([node("E", 40), node("C", 40)]);
      controller.setChildren("E", [node("x", 55), node("y", 40)]);
      controller.setChildren("C", [node("z", 40)]);
      controller.expand(key: "E", animate: false);
      controller.expand(key: "C", animate: false);
      Widget scrollView() {
        return Expanded(
          child: CustomScrollView(
            slivers: [
              SliverTree<String, double>(
                controller: controller,
                nodeBuilder: (context, key, depth) {
                  return SizedBox(
                    key: ValueKey("row:$key"),
                    height: controller.getNodeData(key)!.data,
                    child: Text(key),
                  );
                },
              ),
            ],
          ),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Column(children: [scrollView(), scrollView()])),
        ),
      );
      final trees = tester
          .renderObjectList<RenderSliver>(
            find.byType(SliverTree<String, double>),
          )
          .toList();
      expect(trees, hasLength(2), reason: "setup sanity: two trees");

      controller.updateNode(node("x", 45));
      controller.moveNode("x", "C", animate: true);
      await tester.pump();
      expect(
        [
          for (final element in find.byKey(const ValueKey("row:x")).evaluate())
            element.size!.height,
        ],
        [45.0, 45.0],
        reason:
            "setup sanity: the applying frame lays x out at its new height "
            "in both trees",
      );
      await _expectFollowsCurve(tester, start: 215, end: 205, slivers: trees);
    },
  );

  testWidgets(
    "a pinned header still entering above the cache region, given a new "
    "height by a sync that reorders, keeps the extent in the applying frame",
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      // Forty rows of 40 move under a new header P while the list is
      // scrolled far below it. While P still enters, a sync gives it a new
      // height and swaps c20 and c21 so that a reorder slides.
      List<Item> rows({required bool swapped}) {
        return [
          for (var i = 0; i < 40; i++)
            Item(swapped && (i == 20 || i == 21) ? "c${41 - i}" : "c$i", 40),
        ];
      }

      await tester.pumpWidget(
        _app(rows(swapped: false), controller: scroll, maxStickyDepth: 1),
      );
      scroll.jumpTo(800);
      await tester.pump();
      await tester.pumpWidget(
        _app(
          [Item("P", 40, rows(swapped: false))],
          controller: scroll,
          maxStickyDepth: 1,
        ),
      );
      await tester.pump();
      await tester.pump(_duration ~/ 4);
      final header = find.byKey(const ValueKey("row:P"));
      final start = _extent(tester);
      expect(
        (
          start > 1600 && start < 1640,
          scroll.position.pixels > 300,
          header.evaluate().length,
        ),
        (true, true, 1),
        reason:
            "setup sanity: P still enters, is built, and lies above the "
            "cache region: extent $start at ${scroll.position.pixels}",
      );

      final after = [Item("P", 60, rows(swapped: true))];
      await tester.pumpWidget(
        _app(after, controller: scroll, maxStickyDepth: 1),
      );
      expect(
        tester.getSize(header).height,
        60,
        reason: "setup sanity: the applying frame lays P out at its new height",
      );
      final applied = _extent(tester);
      expect(
        applied,
        moreOrLessEquals(start),
        reason: "the applying frame keeps the extent $start, at $applied",
      );
      await tester.pump();
      for (var eighth = 1; eighth <= 8; eighth++) {
        await tester.pump(_duration ~/ 8);
      }
      await tester.pump(_duration);
      expect(
        _extent(tester),
        moreOrLessEquals(_total(after)),
        reason: "the motions end at the rows' total ${_total(after)}",
      );
      expect(tester.takeException(), isNull);
    },
  );
}
