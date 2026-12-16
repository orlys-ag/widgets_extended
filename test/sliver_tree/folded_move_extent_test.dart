/// The extent a tree reports while a move hides a row under a folded
/// parent, reveals one from under it, or drops a folded parent: it moves
/// from its old value to its new one on the slide's curve and duration,
/// and nothing the tree paints reaches past it.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/render_sliver_tree.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';
import 'package:widgets_extended/sliver_tree/tree_controller.dart';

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

/// Pumps [build] over [from], then samples [keys] while it syncs to [to],
/// running [actions] after their eighths and [onSample] after every
/// sample.
Future<List<FoldedSample>> _syncBuilt(
  WidgetTester tester, {
  required Widget Function(List<Node> roots) build,
  required List<Node> from,
  required List<Node> to,
  required List<String> keys,
  Duration duration = const Duration(milliseconds: 250),
  Map<int, Future<void> Function()> actions =
      const <int, Future<void> Function()>{},
  void Function()? onSample,
}) async {
  await tester.pumpWidget(build(from));
  return applyAndSample(
    tester,
    keys,
    next: build(to),
    duration: duration,
    actionsAfterEighth: actions,
    onSample: onSample,
  );
}

/// Asserts that the extent at `ek` is `expected(k)` within [within], for
/// each eighth k from [from] to [to].
void _expectEighths(
  List<FoldedSample> samples,
  double Function(int k) expected, {
  int from = 1,
  int to = 8,
  double within = 0.5,
}) {
  for (var k = from; k <= to; k++) {
    expect(
      sampleAt(samples, "e$k").extent,
      closeTo(expected(k), within),
      reason: "the extent at e$k",
    );
  }
}

/// Asserts that the action after eighth [k] left the extent `ek` showed,
/// within [within].
void _expectActionHolds(
  List<FoldedSample> samples,
  int k, {
  required double within,
}) {
  expect(
    sampleAt(samples, "a$k").extent,
    closeTo(sampleAt(samples, "e$k").extent, within),
    reason: "the extent across the action after eighth $k",
  );
}

/// Asserts each labelled sample's extent, each with its tolerance.
void _expectExtents(
  List<FoldedSample> samples,
  Map<String, (double, double)> expected,
) {
  for (final entry in expected.entries) {
    expect(
      sampleAt(samples, entry.key).extent,
      closeTo(entry.value.$1, entry.value.$2),
      reason: "the extent at ${entry.key}",
    );
  }
}

/// Runs [call], which must stage a slide baseline, then pumps its frame.
Future<void> _expectStages(WidgetTester tester, void Function() call) async {
  final before = foldedRender(tester).debugSnapshotVisibleOffsetsCount;
  call();
  expect(
    foldedRender(tester).debugSnapshotVisibleOffsetsCount,
    greaterThan(before),
    reason: "setup sanity: the call staged a baseline",
  );
  await tester.pump(Duration.zero);
}

/// Asserts the scroll position settled on [max], the final
/// `maxScrollExtent`.
void _expectLandedOnMax(ScrollController scrollController, double max) {
  final position = scrollController.position;
  expect(
    position.maxScrollExtent,
    closeTo(max, 0.01),
    reason: "setup sanity: the settled max",
  );
  expect(position.pixels, closeTo(max, 0.5));
}

/// FX2's sync with 20 trailing spacers, and after eighth 2 an
/// `animateScrollToKey` of [duration] to the last spacer at the bottom of
/// the viewport; asserts it lands on the settled max.
Future<void> _scrollMidReveal(WidgetTester tester, Duration duration) async {
  final scrollController = ScrollController();
  addTearDown(scrollController.dispose);
  late TreeController<String, Node> controller;
  await _syncBuilt(
    tester,
    build: (roots) {
      return foldedTree(
        roots: roots,
        folded: const <String>{"b"},
        trailingSpacers: 20,
        scrollController: scrollController,
        onControllerCreated: (created) {
          controller = created;
        },
      );
    },
    from: _fx2From,
    to: _fx2To,
    keys: ["a", "x", "y", "b"],
    actions: {
      2: () async {
        unawaited(
          controller.animateScrollToKey(
            "s19",
            scrollController: scrollController,
            duration: duration,
            alignment: 1.0,
          ),
        );
        await tester.pump(Duration.zero);
      },
    },
  );
  await tester.pumpAndSettle();
  _expectLandedOnMax(scrollController, 360);
}

/// `reorderSlide` 400 ms linear, every other family 250 ms `easeInOut`.
const TreeAnimationStyle _slowLinearSlide = TreeAnimationStyle(
  expandCollapse: _quarterEaseInOut,
  enterExit: _quarterEaseInOut,
  reorderSlide: TreeAnimationSpec(
    duration: Duration(milliseconds: 400),
    curve: Curves.linear,
  ),
  makeRoom: _quarterEaseInOut,
  dropSettle: _quarterEaseInOut,
);

const TreeAnimationSpec _quarterEaseInOut = TreeAnimationSpec(
  duration: Duration(milliseconds: 250),
  curve: Curves.easeInOut,
);

/// A controller under the harness's style over FX1's roots, a expanded
/// and b collapsed.
TreeController<String, Node> _plainController() {
  final controller = TreeController<String, Node>(
    vsync: const TestVSync(),
    animationStyle: foldedTreeStyle,
  );
  TreeNode<String, Node> leaf(String key) {
    return TreeNode(key: key, data: Node(key));
  }

  controller.setRoots([leaf("a"), leaf("b")]);
  controller.setChildren("a", [leaf("x"), leaf("y")]);
  controller.setChildren("b", [leaf("z")]);
  controller.expand(key: "a", animate: false);
  return controller;
}

/// The root s over fifteen 40 px rows followed by [rest]: enough rows
/// that s pins once the tree is scrolled to its end.
List<Node> _stickyRoot(List<Node> rest) {
  return [
    Node("s", [for (var i = 0; i < 15; i++) Node("p$i"), ...rest]),
  ];
}

/// A 40 px row holding its key.
Widget _plainRow(BuildContext context, String key, int depth) {
  return SizedBox(height: 40, child: Text(key));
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
  );

  testWidgets(
    "FX5 a row moved into an expanded parent the same sync adds keeps its "
    "height and slides from its own place",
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
    "FX20 a zero expandCollapse under a running reorderSlide puts a reveal "
    "past a root at its end in the applying frame",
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

  testWidgets(
    "FX8 a second sync mid-slide continues the extent from the value shown",
    (tester) async {
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(roots: roots, folded: const <String>{"b"});
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          3: () async {
            await tester.pumpWidget(
              foldedTree(
                roots: const [
                  Node("a", [Node("y"), Node("x")]),
                  Node("b", [Node("z")]),
                ],
                folded: const <String>{"b"},
              ),
            );
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.01);
      expect(sampleAt(samples, "end").extent, closeTo(160, 0.01));
    },
  );

  testWidgets(
    "FX9 a scroll mid-slide keeps the extent on its curve",
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            trailingSpacers: 20,
            scrollController: scrollController,
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          4: () async {
            scrollController.jumpTo(10);
            await tester.pump(Duration.zero);
          },
        },
      );
      expect(
        foldedRender(tester).constraints.scrollOffset,
        closeTo(10, 0.01),
        reason: "setup sanity: the scroll ran",
      );
      _expectEighths(samples, (k) {
        return 960 - 40 * eased(k);
      });
      _expectActionHolds(samples, 4, within: 0.5);
    },
  );

  testWidgets(
    "FX10 a held reorder preview mid-slide leaves the extent on its curve",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            trailingSpacers: 2,
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b", "s0", "s1"],
        actions: {
          2: () async {
            controller.setReorderPreview(
              draggedKey: "s0",
              targetKey: "s1",
              gapBelowTarget: true,
            );
            await tester.pump(Duration.zero);
          },
        },
      );
      expect(
        controller.getSlideDelta("s1"),
        isNot(0.0),
        reason: "setup sanity: the preview moves s1",
      );
      _expectEighths(samples, (k) {
        return 240 - 40 * eased(k);
      });
      _expectActionHolds(samples, 2, within: 0.5);
    },
  );

  testWidgets(
    "FX11 a collapseAll mid-slide moves the extent without a jump",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx2From,
        to: _fx2To,
        keys: ["a", "x", "y", "b"],
        actions: {
          4: () async {
            controller.collapseAll();
            await tester.pump(Duration.zero);
          },
        },
      );
      _expectActionHolds(samples, 4, within: 0.01);
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
    },
  );

  testWidgets(
    "FX12 a direct moveNode's extent follows the configured reorderSlide spec",
    (tester) async {
      late TreeController<String, Node> controller;
      await tester.pumpWidget(
        foldedTree(
          roots: _fx1From,
          folded: const <String>{"b"},
          style: _slowLinearSlide,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      final samples = await applyAndSample(
        tester,
        ["a", "x", "y", "b"],
        duration: const Duration(milliseconds: 400),
        apply: () {
          controller.moveNode("x", "b", animate: true);
        },
      );
      for (final label in ["apply", "pump"]) {
        expect(sampleAt(samples, label).extent, closeTo(160, 0.01));
      }
      _expectEighths(samples, (k) {
        return 160 - 40 * k / 8;
      });
      expect(sampleAt(samples, "end").extent, closeTo(120, 0.01));
    },
  );

  testWidgets(
    "FX15 an animated scroll issued mid-slide lands on the settled target",
    (tester) async {
      await _scrollMidReveal(tester, const Duration(milliseconds: 100));
    },
  );

  testWidgets(
    "FX16 a staged collapse mid-slide continues the extent from the value "
    "shown",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          3: () async {
            await _expectStages(tester, () {
              controller.collapse(key: "a");
            });
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.5);
      expect(
        sampleAt(samples, "e8").extent,
        closeTo(80 + 40 * (1 - eased(5)), 0.5),
      );
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
    },
  );

  testWidgets(
    "FX17 a staged instant collapse mid-slide eases the extent over "
    "expandCollapse's duration",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          3: () async {
            await _expectStages(tester, () {
              controller.collapse(key: "a", animate: false);
            });
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.5);
      final after = samples.sublist(
        samples.indexWhere((sample) {
          return sample.label == "a3";
        }),
      );
      for (var i = 1; i < after.length; i++) {
        expect(
          after[i].extent,
          lessThanOrEqualTo(after[i - 1].extent + 0.01),
          reason:
              "the extent rises from ${after[i - 1].label} to "
              "${after[i].label}",
        );
      }
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
    },
  );

  testWidgets(
    "FX18 an expandAll mid-slide continues the extent from the value shown",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          3: () async {
            await _expectStages(tester, () {
              controller.expandAll();
            });
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.5);
      expect(sampleAt(samples, "end").extent, closeTo(200, 0.01));
    },
  );

  testWidgets(
    "FX19 a drop commit mid-slide continues the extent from the value shown",
    (tester) async {
      late TreeController<String, Node> controller;
      late TreeReorderController<String> reorder;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("x"), Node("y")]),
            Node("b", [Node("z")]),
          ],
          folded: const <String>{"b"},
          trailingSpacers: 2,
          onControllerCreated: (created) {
            controller = created;
          },
          reorder: TreeReorderConfig<String>(
            onReorder: (key, newParent, index) {},
            onControllerCreated: (created) {
              reorder = created;
            },
          ),
        ),
      );
      // b's upper band: the drop puts s0 before b and leaves s1, the last
      // row, in its slot, so no row the commit slides passes the hide's
      // curve.
      Offset inBUpperBand() {
        return tester.getTopLeft(find.text("b")) + const Offset(200, 4);
      }

      final samples = await applyAndSample(
        tester,
        ["a", "x", "y", "b", "s0", "s1"],
        apply: () {
          controller.moveNode("x", "b", animate: true);
        },
        actionsAfterEighth: {
          1: () async {
            final started = reorder.startDrag(
              key: "s0",
              renderPort: foldedRender(tester),
              scrollable: tester.state<ScrollableState>(
                find.byType(Scrollable),
              ),
              pointerGlobal:
                  tester.getTopLeft(find.text("s0")) + const Offset(200, 20),
            );
            expect(started, isTrue, reason: "setup sanity: the drag started");
            reorder.updateDrag(inBUpperBand());
            await tester.pump(Duration.zero);
          },
          3: () async {
            reorder.updateDrag(inBUpperBand());
            final target = reorder.currentTarget;
            expect(
              (target?.targetKey, target?.zone),
              ("b", TreeDropZone.above),
              reason: "setup sanity: the pointer is in b's upper band",
            );
            await _expectStages(tester, reorder.endDrag);
            expect(
              controller.liveRootKeys,
              ["a", "s0", "b", "s1"],
              reason: "setup sanity: the drop reordered the roots",
            );
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.5);
      _expectEighths(samples, (k) {
        return 240 - 40 * eased(k);
      });
      expect(sampleAt(samples, "end").extent, closeTo(200, 0.01));
    },
  );

  testWidgets(
    "FX21 a hide below the viewport eases the extent with no slide running",
    (tester) async {
      late TreeController<String, Node> controller;
      final keys = ["a", "x", "y", "b", "z"];
      final slid = <String>[];
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            leadingSpacers: 16,
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: keys,
        actions: {
          2: () async {
            controller.reorderRoots([
              for (var i = 0; i < 16; i++) "p$i",
              "b",
              "a",
            ]);
            await tester.pump(Duration.zero);
            expect(
              controller.liveRootKeys.last,
              "a",
              reason: "setup sanity: the reorder ran",
            );
          },
        },
        onSample: () {
          for (final key in keys) {
            if (controller.getSlideDelta(key) != 0.0) {
              slid.add(key);
            }
          }
        },
      );
      expect(slid, isEmpty, reason: "no key slides at any sample");
      for (final label in ["apply", "pump"]) {
        expect(sampleAt(samples, label).extent, closeTo(800, 0.01));
      }
      _expectEighths(samples, (k) {
        return 800 - 40 * eased(k);
      });
      _expectActionHolds(samples, 2, within: 0.5);
      expect(sampleAt(samples, "end").extent, closeTo(760, 0.01));
      for (var i = 1; i < samples.length; i++) {
        final previous = samples[i - 1];
        final sample = samples[i];
        if (sample.label == "a2") {
          continue;
        }
        expect(
          sample.layouts - previous.layouts,
          sample.label == "end" ? 0 : 1,
          reason: "layouts from ${previous.label} to ${sample.label}",
        );
      }
    },
  );

  testWidgets(
    "FX22 restyling reorderSlide to zero mid-debt reports the rows' total",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            leadingSpacers: 16,
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "x", "y", "b"],
        actions: {
          4: () async {
            controller.animationStyle = foldedTreeStyle.copyWith(
              reorderSlide: const TreeAnimationSpec(
                duration: Duration.zero,
                curve: Curves.easeInOut,
              ),
            );
            await tester.pump(Duration.zero);
          },
        },
      );
      expect(
        sampleAt(samples, "e4").extent,
        greaterThan(760.5),
        reason: "setup sanity: the debt runs at e4",
      );
      expect(sampleAt(samples, "a4").extent, closeTo(760, 0.01));
    },
  );

  testWidgets(
    "FX23 under a mixed style the extent follows the rows and nothing paints "
    "past it",
    (tester) async {
      const spec = TreeAnimationSpec(
        duration: Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
      const slowEnterExit = TreeAnimationStyle(
        expandCollapse: spec,
        reorderSlide: spec,
        enterExit: TreeAnimationSpec(
          duration: Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        ),
      );
      final caseA = await _sync(
        tester,
        from: const [
          Node("a", [Node("x"), Node("y")]),
          Node("b", [Node("z")]),
        ],
        to: const [
          Node("b", [Node("z"), Node("x"), Node("y")]),
        ],
        folded: const {"a"},
        keys: ["a", "b", "z", "x", "y"],
        style: slowEnterExit,
        duration: const Duration(milliseconds: 500),
      );
      _expectExtents(caseA, {
        "apply": (120, 0.01),
        "e4": (180, 0.5),
        "e8": (160, 0.01),
        "end": (160, 0.01),
      });
      expectContained(caseA);

      await tester.pumpWidget(const SizedBox());
      final notAFault = await _sync(
        tester,
        from: _fx4From,
        to: _fx4To,
        keys: ["a", "y", "b", "x"],
        style: slowEnterExit,
        duration: const Duration(milliseconds: 500),
      );
      _expectExtents(notAFault, {
        "apply": (120, 0.01),
        "e4": (100, 0.5),
        "e8": (120, 0.01),
        "end": (120, 0.01),
      });
      expectContained(notAFault);

      await tester.pumpWidget(const SizedBox());
      final third = await _sync(
        tester,
        from: const [
          Node("b", [Node("z")]),
          Node("a", [Node("x")]),
          Node("c"),
        ],
        to: const [
          Node("b", [Node("z"), Node("c"), Node("x")]),
        ],
        folded: const {"a"},
        keys: ["b", "z", "a", "x", "c"],
        style: const TreeAnimationStyle(
          expandCollapse: spec,
          reorderSlide: spec,
          enterExit: TreeAnimationSpec(
            duration: Duration(milliseconds: 125),
            curve: Curves.easeInOut,
          ),
        ),
      );
      const expected = <double>[
        160,
        158.76,
        154.85,
        148.32,
        140,
        148.32,
        154.85,
        158.76,
        160,
      ];
      final labels = ["apply", for (var k = 1; k <= 8; k++) "e$k"];
      for (var i = 0; i < labels.length; i++) {
        expect(
          sampleAt(third, labels[i]).extent,
          closeTo(expected[i], 0.5),
          reason: "the extent at ${labels[i]}",
        );
      }
      for (var k = 1; k <= 3; k++) {
        final sample = sampleAt(third, "e$k");
        expect(
          sample.extent,
          closeTo(sample.rows["c"]!.painted!.bottom, 0.01),
          reason: "c's painted bottom decides the extent at e$k",
        );
      }
      expectContained(third);
    },
  );

  testWidgets(
    "FX24 an immediate animateScrollToKey mid-reveal lands on the settled "
    "target",
    (tester) async {
      await _scrollMidReveal(tester, Duration.zero);
    },
  );

  testWidgets(
    "FX26 an unrelated staged reorder mid-hide leaves the extent on its curve",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            leadingSpacers: 2,
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["p0", "p1", "a", "x", "y", "b"],
        actions: {
          4: () async {
            await _expectStages(tester, () {
              controller.reorderRoots(["p1", "p0", "a", "b"]);
            });
          },
        },
      );
      _expectEighths(samples, (k) {
        return 240 - 40 * eased(k);
      });
      _expectActionHolds(samples, 4, within: 0.5);
      expect(sampleAt(samples, "e8").extent, closeTo(200, 0.01));
      expectContained(samples);
    },
  );

  testWidgets(
    "FX27 an animated scroll issued with a revealing move lands on the "
    "settled target",
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      late TreeController<String, Node> controller;
      await tester.pumpWidget(
        foldedTree(
          roots: _fx2From,
          folded: const <String>{"b"},
          trailingSpacers: 20,
          scrollController: scrollController,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      await applyAndSample(
        tester,
        ["a", "x", "y", "b"],
        apply: () {
          controller.moveNode("x", "a", index: 0, animate: true);
          unawaited(
            controller.animateScrollToKey(
              "s19",
              scrollController: scrollController,
              duration: const Duration(milliseconds: 100),
              alignment: 1.0,
            ),
          );
        },
      );
      await tester.pumpAndSettle();
      _expectLandedOnMax(scrollController, 360);
    },
  );

  testWidgets(
    "FX28 a row inserted after the stage slides with the row it follows",
    (tester) async {
      final samples = await _sync(
        tester,
        from: const [
          Node("p", [Node("x")]),
        ],
        to: const [Node("p"), Node("x"), Node("n")],
        folded: const {"p"},
        keys: ["p", "x", "n"],
      );
      _expectEased(samples, held: 40, change: 80);
      expectContained(samples);
    },
  );

  testWidgets(
    "FX29 a tree emptied mid-debt hands no term to the rows that repopulate "
    "it",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: _fx1From,
        to: _fx1To,
        keys: ["a", "y", "b", "q"],
        actions: {
          3: () async {
            controller.remove(key: "a", animate: false);
            controller.remove(key: "b", animate: false);
            await tester.pump(Duration.zero);
            expect(
              controller.visibleNodeCount,
              0,
              reason: "setup sanity: the tree is empty",
            );
          },
          4: () async {
            controller.insertRoot(
              const TreeNode(key: "q", data: Node("q")),
              animate: false,
            );
            await tester.pump(Duration.zero);
          },
        },
      );
      final from = samples.indexWhere((sample) {
        return sample.label == "a4";
      });
      for (final sample in samples.sublist(from)) {
        expect(
          sample.extent,
          closeTo(40, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }
    },
  );

  testWidgets(
    "FX30 nothing the tree paints passes the extent in any folded-move case",
    (tester) async {
      for (final fixture in _reproCases) {
        await tester.pumpWidget(const SizedBox());
        final samples = await _sync(
          tester,
          from: fixture.from,
          to: fixture.to,
          folded: fixture.folded,
          rowHeight: fixture.h,
          keys: [...fixture.tops.keys, ...fixture.hidden],
        );
        expectContained(samples);
      }
      final hides = [
        (
          from: const [
            Node("on", [Node("ana"), Node("bo")]),
            Node("off", [Node("cy")]),
          ],
          to: const [
            Node("on", [Node("ana")]),
            Node("off", [Node("bo"), Node("cy")]),
          ],
          folded: const {"off"},
          keys: ["on", "ana", "bo", "off"],
        ),
        (
          from: _fx1From,
          to: _fx1To,
          folded: const {"b"},
          keys: ["a", "x", "y", "b"],
        ),
      ];
      for (final fixture in hides) {
        await tester.pumpWidget(const SizedBox());
        final samples = await _sync(
          tester,
          from: fixture.from,
          to: fixture.to,
          folded: fixture.folded,
          keys: fixture.keys,
          style: TreeAnimationStyle.disabled,
        );
        expectContained(samples);
      }
    },
  );

  testWidgets(
    "FX31 a second hide mid-hide eases each hide on its own clock",
    (tester) async {
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(roots: roots, folded: const <String>{"b"});
        },
        from: const [
          Node("b", [Node("z")]),
          Node("a", [Node("w"), Node("x")]),
        ],
        to: const [
          Node("b", [Node("z"), Node("x")]),
          Node("a", [Node("w")]),
        ],
        keys: ["b", "a", "w", "x"],
        actions: {
          4: () async {
            await tester.pumpWidget(
              foldedTree(
                roots: const [
                  Node("b", [Node("z"), Node("x"), Node("w")]),
                  Node("a"),
                ],
                folded: const <String>{"b"},
              ),
            );
          },
        },
      );
      for (final label in ["apply", "pump"]) {
        expect(sampleAt(samples, label).extent, closeTo(160, 0.01));
      }
      _expectEighths(samples, (k) {
        return 160 - 40 * eased(k);
      }, to: 4);
      _expectActionHolds(samples, 4, within: 0.01);
      _expectEighths(samples, (k) {
        return 80 + 40 * (1 - eased(k)) + 40 * (1 - eased(k - 4));
      }, from: 5);
      expect(sampleAt(samples, "e8").extent, closeTo(100, 0.5));
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
    },
  );

  testWidgets(
    "FX32 the painted-bottom pass reads no row with nothing sliding and only "
    "the sliding rows during a slide",
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      Widget build(List<Node> roots) {
        return foldedTree(
          roots: roots,
          folded: const <String>{"b"},
          trailingSpacers: 200,
          scrollController: scrollController,
        );
      }

      await tester.pumpWidget(build(_fx1From));
      scrollController.jumpTo(10);
      await tester.pump();
      expect(foldedRender(tester).debugLastPaintedBottomVisitCount, 0);
      await tester.pumpWidget(build(_fx1To));
      // x's own entry, read and passed over, its exit record, the
      // entries of y, b and s0 to s12, and the walk from s12 back to a.
      expect(foldedRender(tester).debugLastPaintedBottomVisitCount, 33);
      await tester.pump();
      for (var k = 1; k <= 8; k++) {
        await tester.pump(const Duration(milliseconds: 250) ~/ 8);
      }
      await tester.pump(const Duration(milliseconds: 250));
      scrollController.jumpTo(20);
      await tester.pump();
      expect(
        foldedRender(tester).constraints.scrollOffset,
        closeTo(20, 0.01),
        reason: "setup sanity: the scroll laid out",
      );
      expect(foldedRender(tester).debugLastPaintedBottomVisitCount, 0);
    },
  );

  testWidgets(
    "FX33 an instant collapseAll mid-slide leaves the row it hides out of the "
    "extent",
    (tester) async {
      late TreeController<String, Node> controller;
      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            onControllerCreated: (created) {
              controller = created;
            },
          );
        },
        from: const [
          Node("b", [Node("z")]),
          Node("a", [Node("x"), Node("y")]),
        ],
        to: const [
          Node("b", [Node("z"), Node("x")]),
          Node("a", [Node("y")]),
        ],
        keys: ["b", "a", "x", "y"],
        actions: {
          3: () async {
            controller.collapseAll(animate: false);
            expect(
              controller.getSlideDelta("y"),
              isNot(0.0),
              reason: "setup sanity: y's entry stays in the engine",
            );
            await tester.pump(Duration.zero);
          },
        },
      );
      expect(
        sampleAt(samples, "a3").extent,
        closeTo(80 + 40 * (1 - eased(3)), 0.5),
      );
      _expectEighths(samples, (k) {
        return 80 + 40 * (1 - eased(k));
      }, from: 4);
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
      final from = samples.indexWhere((sample) {
        return sample.label == "a3";
      });
      for (final sample in samples.sublist(from)) {
        expect(
          sample.rows["y"]!.painted,
          isNull,
          reason: "y is not painted at ${sample.label}",
        );
      }
    },
  );

  testWidgets(
    "FX34 two trees on one controller each ease their own extent",
    (tester) async {
      final controller = _plainController();
      addTearDown(controller.dispose);
      Widget scrollView() {
        return Expanded(
          child: CustomScrollView(
            slivers: [
              SliverTree<String, Node>(
                controller: controller,
                nodeBuilder: _plainRow,
              ),
            ],
          ),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(children: [scrollView(), scrollView()]),
          ),
        ),
      );
      final renders = tester
          .renderObjectList<RenderSliverTree<String, Node>>(
            find.byType(SliverTree<String, Node>),
          )
          .toList();
      expect(renders, hasLength(2), reason: "setup sanity: two hosts");
      void expectExtents(double expected, double within, String label) {
        for (final render in renders) {
          expect(
            render.geometry!.scrollExtent,
            closeTo(expected, within),
            reason: "the extent at $label",
          );
        }
      }

      controller.moveNode("x", "b", animate: true);
      await tester.pump();
      expectExtents(160, 0.01, "apply");
      await tester.pump();
      expectExtents(160, 0.01, "pump");
      for (var k = 1; k <= 8; k++) {
        await tester.pump(const Duration(milliseconds: 250) ~/ 8);
        expectExtents(160 - 40 * eased(k), 0.5, "e$k");
      }
      await tester.pump(const Duration(milliseconds: 250));
      expectExtents(120, 0.01, "end");
    },
  );

  testWidgets(
    "FX40 a tree with no extent-debt term of its own stays paint-only while "
    "another tree's term runs",
    (tester) async {
      final controller = _plainController();
      addTearDown(controller.dispose);
      final showSecond = ValueNotifier<bool>(false);
      addTearDown(showSecond.dispose);
      Widget scrollView() {
        return Expanded(
          child: CustomScrollView(
            slivers: [
              SliverTree<String, Node>(
                controller: controller,
                nodeBuilder: _plainRow,
              ),
            ],
          ),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showSecond,
              builder: (context, second, _) {
                return Column(
                  children: [scrollView(), if (second) scrollView()],
                );
              },
            ),
          ),
        ),
      );
      controller.moveNode("x", "b", animate: true);
      await tester.pump();
      await tester.pump();
      // The second tree mounts after the move's layout, so it consumed no
      // baseline and holds no term.
      showSecond.value = true;
      await tester.pump();
      final renders = tester
          .renderObjectList<RenderSliverTree<String, Node>>(
            find.byType(SliverTree<String, Node>),
          )
          .toList();
      expect(renders, hasLength(2), reason: "setup sanity: two hosts");
      expect(
        controller.hasActiveExtentDebt,
        isTrue,
        reason: "setup sanity: the first tree's term runs",
      );
      final second = renders.last;
      final before = second.debugPerformLayoutCount;
      for (var k = 1; k <= 7; k++) {
        await tester.pump(const Duration(milliseconds: 250) ~/ 8);
      }
      expect(
        controller.hasActiveExtentDebt,
        isTrue,
        reason: "setup sanity: the first tree's term still runs at e7",
      );
      expect(
        second.debugPerformLayoutCount - before,
        0,
        reason: "the second tree's layouts from e1 to e7",
      );
    },
  );

  for (final fixture in <({
    String name,
    List<Node> from,
    List<Node> to,
    Set<String> folded,
    double held,
    double change,
  })>[
    (
      name: "a hide into a folded parent",
      from: _stickyRoot(const [
        Node("a", [Node("x"), Node("y")]),
        Node("b", [Node("z")]),
      ]),
      to: _stickyRoot(const [
        Node("a", [Node("y")]),
        Node("b", [Node("z"), Node("x")]),
      ]),
      folded: const {"b"},
      held: 800,
      change: -40,
    ),
    (
      name: "a reveal from a folded parent",
      from: _stickyRoot(const [
        Node("a", [Node("y")]),
        Node("b", [Node("z"), Node("x")]),
      ]),
      to: _stickyRoot(const [
        Node("a", [Node("x"), Node("y")]),
        Node("b", [Node("z")]),
      ]),
      folded: const {"b"},
      held: 760,
      change: 40,
    ),
    (
      name: "a folded parent dropped after its destination",
      from: _stickyRoot(const [
        Node("b", [Node("z")]),
        Node("a", [Node("x"), Node("y")]),
      ]),
      to: _stickyRoot(const [
        Node("b", [Node("z"), Node("x"), Node("y")]),
      ]),
      folded: const {"a"},
      held: 760,
      change: 40,
    ),
  ]) {
    testWidgets(
      "FX41 under a pinned sticky root, ${fixture.name} eases the extent "
      "and paints nothing past it",
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        Widget tree(List<Node> roots) {
          return foldedTree(
            roots: roots,
            folded: fixture.folded,
            maxStickyDepth: 1,
            scrollController: scrollController,
          );
        }

        await tester.pumpWidget(tree(fixture.from));
        // Scrolled to the end, so the root s is pinned over its children.
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pump();
        final samples = await applyAndSample(
          tester,
          ["s"],
          next: tree(fixture.to),
        );
        for (final sample in samples) {
          expect(
            sample.rows["s"]!.painted?.top,
            closeTo(0, 0.01),
            reason: "s is pinned at ${sample.label}",
          );
        }
        _expectEased(samples, held: fixture.held, change: fixture.change);
        expectContained(samples);
      },
    );
  }

  testWidgets(
    "FX35 an animated-ancestor scroll issued with a revealing move lands on "
    "the settled target",
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      late TreeController<String, Node> controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("y")]),
            Node("b", [Node("z"), Node("x")]),
            Node("t", [Node("u")]),
          ],
          folded: const <String>{"b", "t"},
          style: _slowLinearSlide,
          leadingSpacers: 20,
          scrollController: scrollController,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      await applyAndSample(
        tester,
        ["a", "x", "y", "b", "t", "u"],
        duration: const Duration(milliseconds: 400),
        apply: () {
          controller.moveNode("x", "a", index: 0, animate: true);
          unawaited(
            controller.animateScrollToKey(
              "u",
              scrollController: scrollController,
              duration: const Duration(milliseconds: 100),
              alignment: 1.0,
              ancestorExpansion: AncestorExpansionMode.animated,
            ),
          );
        },
      );
      await tester.pumpAndSettle();
      _expectLandedOnMax(scrollController, 440);
    },
  );

  testWidgets(
    "FX36 a row synced into a folded parent mid-collapse leaves at the extent "
    "it showed",
    (tester) async {
      late TreeController<String, Node> controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("y")]),
            Node("b", [Node("z")]),
          ],
          folded: const <String>{"b"},
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      controller.collapse(key: "a");
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(microseconds: 31250));
      }
      final e0 = foldedRender(tester).geometry!.scrollExtent;
      expect(e0, closeTo(100, 0.5), reason: "setup sanity: y is 20 tall");
      final samples = await applyAndSample(
        tester,
        ["a", "y", "b"],
        next: foldedTree(
          roots: const [
            Node("a"),
            Node("b", [Node("z"), Node("y")]),
          ],
          folded: const <String>{"b"},
        ),
      );
      for (final label in ["apply", "pump"]) {
        expect(sampleAt(samples, label).extent, closeTo(e0, 0.5));
      }
      _expectEighths(samples, (k) {
        return 80 + (e0 - 80) * (1 - eased(k));
      });
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
      expectContained(samples);
    },
  );

  testWidgets(
    "FX39 a row synced mid-collapse into a folded parent above it raises the "
    "extent to the bottom of its full-height exit ghost",
    (tester) async {
      late TreeController<String, Node> controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("b", [Node("z")]),
            Node("a", [Node("y")]),
          ],
          folded: const <String>{"b"},
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      controller.collapse(key: "a");
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(microseconds: 31250));
      }
      final e0 = foldedRender(tester).geometry!.scrollExtent;
      expect(e0, closeTo(100, 0.5), reason: "setup sanity: y is 20 tall");
      final samples = await applyAndSample(
        tester,
        ["b", "a", "y"],
        next: foldedTree(
          roots: const [
            Node("b", [Node("z"), Node("y")]),
            Node("a"),
          ],
          folded: const <String>{"b"},
        ),
      );
      final apply = sampleAt(samples, "apply");
      expect(
        apply.rows["y"]!.painted!.height,
        closeTo(40, 0.01),
        reason: "y's exit ghost paints at its full height",
      );
      expect(
        apply.extent,
        closeTo(apply.rows["y"]!.painted!.bottom, 0.01),
        reason: "y's painted bottom decides the extent",
      );
      expect(apply.extent, closeTo(e0 + 20, 0.5));
      expect(sampleAt(samples, "end").extent, closeTo(80, 0.01));
      expectContained(samples);
    },
  );

  testWidgets(
    "FX37 a GlobalKey move of the scroll view mid-debt keeps the extent on "
    "its curve",
    (tester) async {
      final scrollViewKey = GlobalKey();
      Widget padded(Widget scrollView) {
        return Padding(
          padding: EdgeInsets.zero,
          child: KeyedSubtree(key: scrollViewKey, child: scrollView),
        );
      }

      final samples = await _syncBuilt(
        tester,
        build: (roots) {
          return foldedTree(
            roots: roots,
            folded: const <String>{"b"},
            pageWrapper: padded,
          );
        },
        from: _fx2From,
        to: _fx2To,
        keys: ["a", "x", "y", "b"],
        actions: {
          3: () async {
            final before = foldedRender(tester);
            await tester.pumpWidget(
              foldedTree(
                roots: _fx2To,
                folded: const <String>{"b"},
                pageWrapper: (scrollView) {
                  return SizedBox.expand(
                    child: KeyedSubtree(key: scrollViewKey, child: scrollView),
                  );
                },
              ),
            );
            expect(
              identical(foldedRender(tester), before),
              isTrue,
              reason: "setup sanity: the same render object moved",
            );
          },
        },
      );
      _expectActionHolds(samples, 3, within: 0.01);
      _expectEighths(samples, (k) {
        return 120 + 40 * eased(k);
      }, from: 4);
    },
  );

  testWidgets(
    "FX38 a host's terms end with its controller swap and its unmount",
    (tester) async {
      Widget tree(TreeController<String, Node> controller) {
        return MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverTree<String, Node>(
                  controller: controller,
                  nodeBuilder: _plainRow,
                ),
              ],
            ),
          ),
        );
      }

      Future<void> startDebt(TreeController<String, Node> controller) async {
        controller.moveNode("x", "b", animate: true);
        await tester.pump();
        await tester.pump(const Duration(microseconds: 31250));
        expect(
          controller.hasActiveExtentDebt,
          isTrue,
          reason: "setup sanity: the move runs a term",
        );
      }

      final first = _plainController();
      final second = _plainController();
      final third = _plainController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(third.dispose);

      await tester.pumpWidget(tree(first));
      await startDebt(first);
      await tester.pumpWidget(tree(second));
      expect(first.hasActiveExtentDebt, isFalse, reason: "after the swap");

      await tester.pumpWidget(tree(third));
      await startDebt(third);
      await tester.pumpWidget(const SizedBox());
      expect(third.hasActiveExtentDebt, isFalse, reason: "after the unmount");
    },
  );
}

/// A folded-move case: its sync, every visible row's end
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
    name: "hide into a folded parent",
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
      name: "reveal past a root, h = $h",
      from: _fx3From,
      to: _fx3To,
      folded: const {"b"},
      h: h,
      tops: {"a": 0, "x": h, "z": 2 * h, "i": 3 * h, "b": 4 * h},
      hidden: const ["w"],
      extent: 5 * h,
    ),
  (
    name: "reveal past a root, folded parent dropped",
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
    name: "folded parent dropped before its destination",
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
    name: "folded parent dropped after its destination",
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
    name: "last child moved into a folded parent added after it",
    from: _fx4From,
    to: _fx4To,
    folded: const {"b"},
    h: 40,
    tops: const {"a": 0, "y": 40, "b": 80},
    hidden: const ["x"],
    extent: 120,
  ),
];
