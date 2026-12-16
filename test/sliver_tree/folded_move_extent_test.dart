/// The extent a tree reports while a move hides a row under a folded
/// parent, reveals one from under it, or drops a folded parent: it moves
/// from its old value to its new one on the slide's curve and duration,
/// and nothing the tree paints reaches past it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';

const _fx1From = <Node>[
  Node("a", [Node("x"), Node("y")]),
  Node("b", [Node("z")]),
];

const _fx1To = <Node>[
  Node("a", [Node("y")]),
  Node("b", [Node("z"), Node("x")]),
];

const _fx2From = <Node>[
  Node("a", [Node("y")]),
  Node("b", [Node("z"), Node("x")]),
];

const _fx2To = <Node>[
  Node("a", [Node("x"), Node("y")]),
  Node("b", [Node("z")]),
];

const _fx3From = <Node>[
  Node("a", [Node("z")]),
  Node("i"),
  Node("b", [Node("x"), Node("w")]),
];

const _fx3To = <Node>[
  Node("a", [Node("x"), Node("z")]),
  Node("i"),
  Node("b", [Node("w")]),
];

const _fx4From = <Node>[
  Node("a", [Node("y"), Node("x")]),
];

const _fx4To = <Node>[
  Node("a", [Node("y")]),
  Node("b", [Node("x")]),
];

/// Pumps [from], then samples [keys] while the tree syncs to [to].
Future<List<FoldedSample>> _sync(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  required List<String> keys,
  Set<String> folded = const <String>{"b"},
  double rowHeight = 40,
  TreeAnimationStyle? style,
  Duration duration = const Duration(milliseconds: 250),
}) async {
  await tester.pumpWidget(
    foldedTree(
      roots: from,
      folded: folded,
      rowHeight: rowHeight,
      style: style,
    ),
  );
  return applyAndSample(
    tester,
    keys,
    duration: duration,
    next: foldedTree(
      roots: to,
      folded: folded,
      rowHeight: rowHeight,
      style: style,
    ),
  );
}

/// Asserts that [samples] report [held] at `apply` and `pump`,
/// `held + change * eased(k)` within 0.5 at `ek`, and `held + change` at
/// `end`.
void _expectEased(
  List<FoldedSample> samples, {
  required double held,
  required double change,
}) {
  for (final label in ["apply", "pump"]) {
    expect(
      sampleAt(samples, label).extent,
      closeTo(held, 0.01),
      reason: "the extent at $label",
    );
  }
  for (var k = 1; k <= 8; k++) {
    expect(
      sampleAt(samples, "e$k").extent,
      closeTo(held + change * eased(k), 0.5),
      reason: "the extent at e$k",
    );
  }
  expect(
    sampleAt(samples, "end").extent,
    closeTo(held + change, 0.01),
    reason: "the extent at end",
  );
}

/// The layouts from the frame before `apply` to `end`.
int _layoutsAcross(List<FoldedSample> samples, int before) {
  return sampleAt(samples, "end").layouts - before;
}

void main() {
  testWidgets(
    "FX1 a sync hiding x under folded b eases the extent from 160 to 120",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
      );
      _expectEased(samples, held: 160, change: -40);
    },
    skip: true,
  );

  testWidgets(
    "FX2 adjacent parents: the extent eases from 120 to 160 as x is revealed",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _fx2From,
        to: _fx2To,
        keys: ["a", "x", "y", "b"],
      );
      _expectEased(samples, held: 120, change: 40);
    },
    skip: true,
  );

  testWidgets(
    "FX3 the extent eases from 4h to 5h as x is revealed past i, h = 40 and 56",
    (tester) async {
      for (final h in [40.0, 56.0]) {
        await tester.pumpWidget(const SizedBox());
        final samples = await _sync(
          tester,
          from: _fx3From,
          to: _fx3To,
          keys: ["a", "x", "z", "i", "b"],
          rowHeight: h,
        );
        _expectEased(samples, held: 4 * h, change: h);
      }
    },
    skip: true,
  );

  testWidgets(
    "FX4 a sync hiding x under a folded parent it adds keeps the extent at 120",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _fx4From,
        to: _fx4To,
        keys: ["a", "y", "b", "x"],
      );
      for (final sample in samples) {
        expect(
          sample.extent,
          closeTo(120, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }
    },
    skip: true,
  );

  testWidgets(
    "FX5 a sync moving x into a parent it adds expanded keeps 0.0.36's numbers",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _fx4From,
        to: _fx4To,
        keys: ["a", "y", "b", "x"],
        folded: const <String>{},
      );
      for (final sample in samples) {
        expect(
          sample.rows["x"]!.painted?.height,
          closeTo(40, 0.01),
          reason: "x is painted 40 tall at ${sample.label}",
        );
      }
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        expect(sample.rows["x"]!.top, closeTo(80, 0.01), reason: label);
        expect(sample.rows["b"]!.painted, isNull, reason: label);
        expect(sample.extent, closeTo(120, 0.01), reason: label);
      }
      for (var k = 1; k <= 8; k++) {
        final sample = sampleAt(samples, "e$k");
        expect(
          sample.rows["x"]!.top,
          closeTo(80 + 40 * eased(k), 0.5),
          reason: "x's top at e$k",
        );
        expect(
          sample.rows["b"]!.top,
          closeTo(80, 0.01),
          reason: "b grows at 80, at e$k",
        );
        expect(
          sample.rows["b"]!.painted!.height,
          closeTo(40 * eased(k), 0.5),
          reason: "b's painted height at e$k",
        );
        expect(
          sample.extent,
          closeTo(120 + 40 * eased(k), 0.5),
          reason: "the extent at e$k",
        );
      }
      final end = sampleAt(samples, "end");
      expect(end.rows["x"]!.top, closeTo(120, 0.01));
      expect(end.extent, closeTo(160, 0.01));
    },
  );

  testWidgets(
    "FX6 a sibling reorder through SyncedSliverTree lays out as often as at base",
    (tester) async {
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("x"), Node("y")]),
          ],
        ),
      );
      final before = foldedRender(tester).debugPerformLayoutCount;
      final samples = await applyAndSample(
        tester,
        ["a", "x", "y"],
        next: foldedTree(
          roots: const [
            Node("a", [Node("y"), Node("x")]),
          ],
        ),
      );
      expect(
        sampleAt(samples, "e1").rows["x"]!.top,
        isNot(closeTo(80, 0.01)),
        reason: "setup sanity: x slides",
      );
      expect(_layoutsAcross(samples, before), 2);
    },
  );

  testWidgets(
    "FX7 a move between two expanded parents lays out as often as at base",
    (tester) async {
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("x"), Node("y")]),
            Node("b", [Node("z")]),
          ],
          folded: const <String>{},
        ),
      );
      final before = foldedRender(tester).debugPerformLayoutCount;
      final samples = await applyAndSample(
        tester,
        ["a", "x", "y", "b", "z"],
        next: foldedTree(
          roots: const [
            Node("a", [Node("y")]),
            Node("b", [Node("z"), Node("x")]),
          ],
          folded: const <String>{},
        ),
      );
      expect(
        sampleAt(samples, "e1").rows["x"]!.top,
        isNot(closeTo(160, 0.01)),
        reason: "setup sanity: x slides",
      );
      expect(_layoutsAcross(samples, before), 2);
    },
  );

  testWidgets(
    "FX13 a zero reorderSlide family changes the extent at once",
    (tester) async {
      final style = TreeAnimationStyle(
        expandCollapse: const TreeAnimationSpec(
          duration: Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        ),
        reorderSlide: const TreeAnimationSpec(
          duration: Duration.zero,
          curve: Curves.easeInOut,
        ),
      );
      final hide = await _sync(
        tester,
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        style: style,
      );
      for (final sample in hide) {
        expect(
          sample.extent,
          closeTo(120, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }

      await tester.pumpWidget(const SizedBox());
      TreeController<String, Node>? controller;
      await tester.pumpWidget(
        foldedTree(
          roots: _fx3From,
          folded: const <String>{"b"},
          rowHeight: 56,
          style: style,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      await tester.pumpWidget(
        foldedTree(
          roots: _fx3To,
          folded: const <String>{"b"},
          rowHeight: 56,
          style: style,
        ),
      );
      final keys = ["a", "x", "z", "i", "b"];
      final apply = sampleFolded(tester, keys, "apply");
      final tops = {"a": 0.0, "x": 56.0, "z": 112.0, "i": 168.0, "b": 224.0};
      for (final entry in tops.entries) {
        expectStandsAt(apply, entry.key, entry.value, height: 56);
      }
      for (final key in keys) {
        expect(
          controller!.getSlideDelta(key),
          0.0,
          reason: "$key has no slide at apply",
        );
      }
    },
  );

  testWidgets(
    "FX14 under TreeAnimationStyle.disabled every case is at its end in the "
    "applying frame",
    (tester) async {
      for (final fixture in _reproCases) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          foldedTree(
            roots: fixture.from,
            folded: fixture.folded,
            rowHeight: fixture.h,
            style: TreeAnimationStyle.disabled,
          ),
        );
        await tester.pumpWidget(
          foldedTree(
            roots: fixture.to,
            folded: fixture.folded,
            rowHeight: fixture.h,
            style: TreeAnimationStyle.disabled,
          ),
        );
        final keys = [...fixture.tops.keys, ...fixture.hidden];
        final apply = sampleFolded(tester, keys, "${fixture.name} apply");
        for (final entry in fixture.tops.entries) {
          expectStandsAt(apply, entry.key, entry.value, height: fixture.h);
        }
        for (final key in fixture.hidden) {
          expect(
            apply.rows[key]!.painted,
            isNull,
            reason: "$key is not painted in ${fixture.name}",
          );
        }
        expect(
          apply.extent,
          closeTo(fixture.extent, 0.01),
          reason: "the extent of ${fixture.name}",
        );
      }
    },
  );

  testWidgets(
    "FX20 a zero expandCollapse under a running reorderSlide puts finding 3's "
    "sync at its end in the applying frame",
    (tester) async {
      const style = TreeAnimationStyle(
        expandCollapse: TreeAnimationSpec(
          duration: Duration.zero,
          curve: Curves.easeInOut,
        ),
        reorderSlide: TreeAnimationSpec(
          duration: Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        ),
      );
      await tester.pumpWidget(
        foldedTree(
          roots: _fx3From,
          folded: const <String>{"b"},
          rowHeight: 56,
          style: style,
        ),
      );
      await tester.pumpWidget(
        foldedTree(
          roots: _fx3To,
          folded: const <String>{"b"},
          rowHeight: 56,
          style: style,
        ),
      );
      final apply = sampleFolded(tester, ["a", "x", "z", "i", "b"], "apply");
      final tops = {"a": 0.0, "x": 56.0, "z": 112.0, "i": 168.0, "b": 224.0};
      for (final entry in tops.entries) {
        expectStandsAt(apply, entry.key, entry.value, height: 56);
      }
      expect(apply.extent, closeTo(280, 0.01));
    },
  );

  testWidgets(
    "FX25 a reorder that first measures rows lays out as often as at base",
    (tester) async {
      TreeController<String, Node>? controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const <Node>[],
          trailingSpacers: 30,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      final render = foldedRender(tester);
      expect(
        [
          for (var i = 22; i < 30; i++)
            if (render.getChildForNode("s$i") != null) "s$i",
        ],
        isEmpty,
        reason: "setup sanity: s22 to s29 were never built",
      );
      final before = render.debugPerformLayoutCount;
      final samples = await applyAndSample(
        tester,
        ["s25", "s29", "s0"],
        apply: () {
          controller!.reorderRoots([
            for (var i = 25; i < 30; i++) "s$i",
            for (var i = 0; i < 25; i++) "s$i",
          ]);
        },
      );
      expect(
        sampleAt(samples, "apply").rows["s25"]!.found,
        1,
        reason: "setup sanity: the consume layout built s25",
      );
      final applied = sampleAt(samples, "apply").extent;
      for (final sample in samples) {
        expect(
          sample.extent,
          closeTo(applied, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }
      expect(_layoutsAcross(samples, before), 2);
    },
  );
}

/// A repro case of the requirements: its sync, every visible row's end
/// top, the rows it hides, and its end extent.
typedef _ReproCase = ({
  String name,
  List<Node> from,
  List<Node> to,
  Set<String> folded,
  double h,
  Map<String, double> tops,
  List<String> hidden,
  double extent,
});

final List<_ReproCase> _reproCases = [
  (
    name: "finding 1",
    from: _fx1From,
    to: _fx1To,
    folded: const {"b"},
    h: 40,
    tops: const {"a": 0, "y": 40, "b": 80},
    hidden: const ["x", "z"],
    extent: 120,
  ),
  (
    name: "adjacent parents",
    from: _fx2From,
    to: _fx2To,
    folded: const {"b"},
    h: 40,
    tops: const {"a": 0, "x": 40, "y": 80, "b": 120},
    hidden: const ["z"],
    extent: 160,
  ),
  for (final h in [40.0, 56.0])
    (
      name: "finding 3, h = $h",
      from: _fx3From,
      to: _fx3To,
      folded: const {"b"},
      h: h,
      tops: {"a": 0, "x": h, "z": 2 * h, "i": 3 * h, "b": 4 * h},
      hidden: const ["w"],
      extent: 5 * h,
    ),
  (
    name: "finding 3, b dropped",
    from: const [
      Node("a", [Node("z")]),
      Node("i"),
      Node("b", [Node("x")]),
    ],
    to: const [
      Node("a", [Node("x"), Node("z")]),
      Node("i"),
    ],
    folded: const {"b"},
    h: 40,
    tops: const {"a": 0, "x": 40, "z": 80, "i": 120},
    hidden: const ["b"],
    extent: 160,
  ),
  (
    name: "case A",
    from: const [
      Node("a", [Node("x"), Node("y")]),
      Node("b", [Node("z")]),
    ],
    to: const [
      Node("b", [Node("z"), Node("x"), Node("y")]),
    ],
    folded: const {"a"},
    h: 40,
    tops: const {"b": 0, "z": 40, "x": 80, "y": 120},
    hidden: const ["a"],
    extent: 160,
  ),
  (
    name: "case B",
    from: const [
      Node("b", [Node("z")]),
      Node("a", [Node("x"), Node("y")]),
    ],
    to: const [
      Node("b", [Node("z"), Node("x"), Node("y")]),
    ],
    folded: const {"a"},
    h: 40,
    tops: const {"b": 0, "z": 40, "x": 80, "y": 120},
    hidden: const ["a"],
    extent: 160,
  ),
  (
    name: "not a fault",
    from: _fx4From,
    to: _fx4To,
    folded: const {"b"},
    h: 40,
    tops: const {"a": 0, "y": 40, "b": 80},
    hidden: const ["x"],
    extent: 120,
  ),
];
