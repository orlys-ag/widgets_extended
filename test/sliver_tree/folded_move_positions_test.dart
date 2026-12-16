/// Where a tree paints its rows while a move hides a row under a folded
/// parent, reveals one from under it, or drops a folded parent: in the
/// frame that applies the move every row stands where it stood, whatever
/// height a row never measured turns out to have, and a dropped parent
/// shrinks inside the space it stood in while the rows it hid slide out
/// from behind it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';
import 'visible_paint_helpers.dart';

/// Pumps [from], then samples [keys] while the tree syncs to [to].
Future<List<FoldedSample>> _sync(
  WidgetTester tester, {
  required List<Node> from,
  required List<Node> to,
  required List<String> keys,
  Set<String> folded = const <String>{"b"},
  double rowHeight = 40,
  Map<String, double> rowHeights = const <String, double>{},
  TreeAnimationStyle? style,
  int leadingSpacers = 0,
  double indentWidth = 0,
  Map<int, Future<void> Function()> actionsAfterEighth =
      const <int, Future<void> Function()>{},
  void Function()? onSample,
}) async {
  await tester.pumpWidget(
    foldedTree(
      roots: from,
      folded: folded,
      rowHeight: rowHeight,
      rowHeights: rowHeights,
      style: style,
      leadingSpacers: leadingSpacers,
      indentWidth: indentWidth,
    ),
  );
  return applyAndSample(
    tester,
    keys,
    actionsAfterEighth: actionsAfterEighth,
    onSample: onSample,
    next: foldedTree(
      roots: to,
      folded: folded,
      rowHeight: rowHeight,
      rowHeights: rowHeights,
      style: style,
      leadingSpacers: leadingSpacers,
      indentWidth: indentWidth,
    ),
  );
}

/// Asserts that [rect] lies within `[top, bottom]` on the main axis.
void _expectWithin(Rect? rect, double top, double bottom, String reason) {
  if (rect == null) {
    return;
  }
  expect(rect.top, greaterThanOrEqualTo(top - 0.01), reason: reason);
  expect(rect.bottom, lessThanOrEqualTo(bottom + 0.01), reason: reason);
}

/// The main-axis overlap of two painted parts, 0 when either is null.
double _overlap(Rect? a, Rect? b) {
  if (a == null || b == null) {
    return 0;
  }
  final top = a.top > b.top ? a.top : b.top;
  final bottom = a.bottom < b.bottom ? a.bottom : b.bottom;
  return bottom > top ? bottom - top : 0;
}

/// Asserts that [key]'s painted part never grows from one sample to the
/// next.
void _expectNeverGrows(List<FoldedSample> samples, String key) {
  var previous = double.infinity;
  for (final sample in samples) {
    final height = sample.rows[key]!.painted?.height ?? 0.0;
    expect(
      height,
      lessThanOrEqualTo(previous + 0.01),
      reason: "$key's painted part does not grow at ${sample.label}",
    );
    previous = height;
  }
}

/// The bottom of [key]'s 40 px box in [sample]. A row whose extent
/// animates is painted with its box shifted up by its full height less
/// its extent, so the box's bottom is its slot's top plus its extent.
double _boxBottom(FoldedSample sample, String key) {
  final top = sample.rows[key]!.top;
  expect(top, isNotNull, reason: "$key is painted at ${sample.label}");
  return top! + 40;
}

/// Asserts that the painted parts of [moving] never overlap [dropped]'s.
void _expectNoOverlap(
  List<FoldedSample> samples,
  String dropped,
  List<String> moving,
) {
  for (final sample in samples) {
    for (final key in moving) {
      expect(
        _overlap(sample.rows[key]!.painted, sample.rows[dropped]!.painted),
        lessThanOrEqualTo(0.01),
        reason: "$key's painted part overlaps $dropped's at ${sample.label}",
      );
    }
  }
}

/// Asserts FP5's extent: 120 at `apply` and `pump`, `120 + 40 * eased(k)`
/// within 0.5 at `ek`, never above 160, and 160 at `end`.
void _expectCaseExtent(List<FoldedSample> samples) {
  for (final label in ["apply", "pump"]) {
    expect(
      sampleAt(samples, label).extent,
      closeTo(120, 0.01),
      reason: "the extent at $label",
    );
  }
  for (var k = 1; k <= 8; k++) {
    expect(
      sampleAt(samples, "e$k").extent,
      closeTo(120 + 40 * eased(k), 0.5),
      reason: "the extent at e$k",
    );
  }
  for (final sample in samples) {
    expect(
      sample.extent,
      lessThanOrEqualTo(160.01),
      reason: "the extent at ${sample.label}",
    );
  }
  expect(sampleAt(samples, "end").extent, closeTo(160, 0.01));
}

const _fp1From = <Node>[
  Node("a", [Node("y")]),
  Node("b", [Node("z"), Node("x")]),
];

const _fp1To = <Node>[
  Node("a", [Node("x"), Node("y")]),
  Node("b", [Node("z")]),
];

const _fp3From = <Node>[
  Node("a", [Node("z")]),
  Node("i"),
  Node("b", [Node("x"), Node("w")]),
];

const _fp3To = <Node>[
  Node("a", [Node("x"), Node("z")]),
  Node("i"),
  Node("b", [Node("w")]),
];

const _caseAFrom = <Node>[
  Node("a", [Node("x"), Node("y")]),
  Node("b", [Node("z")]),
];

const _caseBFrom = <Node>[
  Node("b", [Node("z")]),
  Node("a", [Node("x"), Node("y")]),
];

const _casesTo = <Node>[
  Node("b", [Node("z"), Node("x"), Node("y")]),
];

/// FP2 and FP3: x revealed past i, every row [h] tall.
Future<void> _expectRevealPastI(WidgetTester tester, double h) async {
  final samples = await _sync(
    tester,
    from: _fp3From,
    to: _fp3To,
    keys: ["a", "x", "z", "i", "b"],
    rowHeight: h,
  );
  for (final label in ["apply", "pump"]) {
    final sample = sampleAt(samples, label);
    expectStandsAt(sample, "a", 0, height: h);
    expectStandsAt(sample, "z", h, height: h);
    expectStandsAt(sample, "i", 2 * h, height: h);
    expectStandsAt(sample, "b", 3 * h, height: h);
    expect(
      sample.rows["x"]!.painted,
      isNull,
      reason: "x is hidden at $label",
    );
  }
  final end = sampleAt(samples, "end");
  expectStandsAt(end, "a", 0, height: h);
  expectStandsAt(end, "x", h, height: h);
  expectStandsAt(end, "z", 2 * h, height: h);
  expectStandsAt(end, "i", 3 * h, height: h);
  expectStandsAt(end, "b", 4 * h, height: h);
}

void main() {
  testWidgets(
    "FP1 adjacent parents: a, y and b stand still while x is revealed from "
    "folded b",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _fp1From,
        to: _fp1To,
        keys: ["a", "x", "y", "b"],
      );
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        expectStandsAt(sample, "a", 0);
        expectStandsAt(sample, "y", 40);
        expectStandsAt(sample, "b", 80);
        expect(
          sample.rows["x"]!.painted,
          isNull,
          reason: "x is hidden at $label",
        );
      }
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "a", 0);
      expectStandsAt(end, "x", 40);
      expectStandsAt(end, "y", 80);
      expectStandsAt(end, "b", 120);
    },
  );

  testWidgets(
    "FP2 rows 40 tall: a, z, i and b stand still while x is revealed past i",
    (tester) async {
      await _expectRevealPastI(tester, 40);
    },
  );

  testWidgets(
    "FP3 rows 56 tall: a, z, i and b stand still while x is revealed past i",
    (tester) async {
      await _expectRevealPastI(tester, 56);
    },
  );

  testWidgets(
    "FP4 dropping folded b: b shrinks inside its space and the extent stays "
    "160",
    (tester) async {
      final samples = await _sync(
        tester,
        from: const [
          Node("a", [Node("z")]),
          Node("i"),
          Node("b", [Node("x")]),
        ],
        to: const [
          Node("a", [Node("x"), Node("z")]),
          Node("i"),
        ],
        keys: ["a", "x", "z", "i", "b"],
      );
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        expectStandsAt(sample, "a", 0);
        expectStandsAt(sample, "z", 40);
        expectStandsAt(sample, "i", 80);
        expectStandsAt(sample, "b", 120);
        expect(
          sample.rows["x"]!.painted,
          isNull,
          reason: "x is hidden at $label",
        );
      }
      for (final sample in samples) {
        _expectWithin(
          sample.rows["b"]!.painted,
          120,
          160,
          "b's painted part at ${sample.label}",
        );
        expect(
          sample.extent,
          closeTo(160, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }
      _expectNeverGrows(samples, "b");
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "a", 0);
      expectStandsAt(end, "x", 40);
      expectStandsAt(end, "z", 80);
      expectStandsAt(end, "i", 120);
    },
  );

  testWidgets(
    "FP5 a folded parent dropped before its destination shrinks in place as "
    "x and y slide out from behind it",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _caseAFrom,
        to: _casesTo,
        folded: const <String>{"a"},
        keys: ["a", "b", "z", "x", "y"],
      );
      for (final sample in samples) {
        _expectWithin(
          sample.rows["a"]!.painted,
          0,
          40,
          "a's painted part at ${sample.label}",
        );
      }
      _expectNeverGrows(samples, "a");
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        for (final key in ["x", "y"]) {
          final row = sample.rows[key]!;
          expect(row.top, isNotNull, reason: "$key's box at $label");
          _expectWithin(
            Rect.fromLTWH(0, row.top!, 1, 40),
            0,
            40,
            "$key's box at $label",
          );
          expect(row.painted, isNull, reason: "$key is hidden at $label");
        }
      }
      _expectNoOverlap(samples, "a", ["x", "y"]);
      _expectCaseExtent(samples);
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "b", 0);
      expectStandsAt(end, "z", 40);
      expectStandsAt(end, "x", 80);
      expectStandsAt(end, "y", 120);
      for (var k = 1; k <= 7; k++) {
        final a = sampleAt(samples, "e$k").rows["a"]!;
        expect(
          a.top,
          closeTo(-40 * eased(k), 0.05),
          reason: "a's top at e$k",
        );
        expect(
          a.painted!.height,
          closeTo(40 * (1 - eased(k)), 0.05),
          reason: "a's painted height at e$k",
        );
      }
    },
  );

  testWidgets(
    "FP16 a folded parent dropped after its destination at the viewport's "
    "bottom edge shrinks inside its space and hides the rows it reveals",
    (tester) async {
      // Twelve 40 px spacers put b, z and a at 480, 520 and 560, so a's
      // row ends at the 600 px viewport's bottom edge and y's place after
      // the sync, 600, lies past it.
      final transformGaps = <String>[];
      final samples = await _sync(
        tester,
        from: _caseBFrom,
        to: _casesTo,
        folded: const <String>{"a"},
        keys: ["a", "b", "z", "x", "y"],
        leadingSpacers: 12,
        onSample: () {
          // localToGlobal reports a where paint draws it.
          final a = sampleFolded(tester, ["a"], "transform").rows["a"]!;
          final finder = find.text("a", skipOffstage: false);
          if (a.top != null && finder.evaluate().isNotEmpty) {
            final gap = (tester.getTopLeft(finder).dy - a.top!).abs();
            if (gap > 0.01) {
              transformGaps.add("${a.top} reported ${gap.toStringAsFixed(1)} off");
            }
          }
        },
      );
      expect(transformGaps, isEmpty, reason: "a's transform agrees with paint");
      expectStandsAt(sampleAt(samples, "apply"), "a", 560);
      for (final sample in samples) {
        _expectWithin(
          sample.rows["a"]!.painted,
          560,
          600,
          "a's painted part at ${sample.label}",
        );
      }
      _expectNeverGrows(samples, "a");
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        for (final key in ["x", "y"]) {
          final row = sample.rows[key]!;
          expect(row.top, isNotNull, reason: "$key's box at $label");
          _expectWithin(
            Rect.fromLTWH(0, row.top!, 1, 40),
            560,
            600,
            "$key's box at $label",
          );
          expect(row.painted, isNull, reason: "$key is hidden at $label");
        }
      }
      _expectNoOverlap(samples, "a", ["x", "y"]);
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "b", 480);
      expectStandsAt(end, "z", 520);
      expectStandsAt(end, "x", 560);
    },
  );

  testWidgets(
    "FP17 a row revealed toward a place below the viewport stays behind the "
    "folded parent it leaves until it slides out",
    (tester) async {
      // x leaves folded b at the top for d's children, 920 px down, so it
      // slides out to the viewport's bottom edge.
      final samples = await _sync(
        tester,
        from: [
          const Node("b", [Node("x")]),
          for (var i = 0; i < 20; i++) Node("c$i"),
          const Node("d", [Node("w")]),
        ],
        to: [
          const Node("b"),
          for (var i = 0; i < 20; i++) Node("c$i"),
          const Node("d", [Node("w"), Node("x")]),
        ],
        keys: ["b", "x"],
      );
      for (final label in ["apply", "pump"]) {
        final x = sampleAt(samples, label).rows["x"]!;
        expect(x.top, closeTo(0, 0.01), reason: "x's box at $label");
        expect(x.painted, isNull, reason: "x is hidden at $label");
      }
      var paintedSamples = 0;
      for (final sample in samples) {
        expect(
          sample.rows["b"]!.painted,
          const Rect.fromLTRB(0, 0, 800, 40),
          reason: "b paints whole at ${sample.label}",
        );
        expect(
          _overlap(sample.rows["x"]!.painted, sample.rows["b"]!.painted),
          lessThanOrEqualTo(0.01),
          reason: "x paints clear of b at ${sample.label}",
        );
        if (sample.rows["x"]!.painted != null) {
          paintedSamples++;
        }
      }
      expect(
        paintedSamples,
        greaterThan(1),
        reason: "setup sanity: x is painted as it slides out",
      );
    },
  );

  for (final fixture in <({String name, int fill})>[
    (name: "far below the viewport", fill: 40),
    (name: "just below the viewport, where it is built", fill: 14),
  ]) {
    testWidgets(
      "FP18 a row hidden into a folded parent ${fixture.name} is painted "
      "once and slides from its own place to the viewport's edge",
      (tester) async {
        final samples = await _sync(
          tester,
          from: [
            const Node("a", [Node("x")]),
            for (var i = 0; i < fixture.fill; i++) Node("c$i"),
            const Node("b", [Node("z")]),
          ],
          to: [
            const Node("a"),
            for (var i = 0; i < fixture.fill; i++) Node("c$i"),
            const Node("b", [Node("z"), Node("x")]),
          ],
          keys: ["x"],
        );
        for (final label in ["apply", "pump"]) {
          expectStandsAt(sampleAt(samples, label), "x", 40);
        }
        var previous = double.negativeInfinity;
        var paintedSamples = 0;
        for (final sample in samples) {
          final x = sample.rows["x"]!;
          if (x.painted == null) {
            continue;
          }
          paintedSamples++;
          expect(
            x.top!,
            greaterThanOrEqualTo(previous - 0.01),
            reason: "x slides down at ${sample.label}",
          );
          previous = x.top!;
        }
        expect(
          paintedSamples,
          greaterThan(2),
          reason: "setup sanity: x is painted as it slides out",
        );
      },
    );
  }

  for (final fixture in <({String name, int fill})>[
    (name: "far below the viewport", fill: 40),
    (name: "just below the viewport, where it is built", fill: 14),
  ]) {
    testWidgets(
      "FP20 a row hidden into a folded parent ${fixture.name} starts at its "
      "own indent",
      (tester) async {
        // x sits at depth 1 under a, so its own indent is 24.
        final samples = await _sync(
          tester,
          from: [
            const Node("a", [Node("x")]),
            for (var i = 0; i < fixture.fill; i++) Node("c$i"),
            const Node("b", [Node("z")]),
          ],
          to: [
            const Node("a"),
            for (var i = 0; i < fixture.fill; i++) Node("c$i"),
            const Node("b", [Node("z"), Node("x")]),
          ],
          keys: ["x"],
          indentWidth: 24,
        );
        for (final label in ["apply", "pump"]) {
          expect(
            sampleAt(samples, label).rows["x"]!.painted?.left,
            closeTo(24, 0.01),
            reason: "x's left at $label",
          );
        }
      },
    );
  }

  for (final fixture in <({String name, double last})>[
    (name: "just past", last: 40),
    (name: "half a pixel inside", last: 39.5),
  ]) {
    testWidgets(
      "FP19 a row hidden into a folded parent that slides to ${fixture.name} "
      "the viewport's bottom edge converges into it from above and is "
      "covered by it",
      (tester) async {
        // a(x) and b stand at 0 and 80; b moves past 14 rows, the last
        // `fixture.last` tall, to land at 560 + `fixture.last`.
        final paintOrder = <({int? x, int? b})>[];
        final samples = await _sync(
          tester,
          from: [
            const Node("a", [Node("x")]),
            const Node("b", [Node("z")]),
            for (var i = 0; i < 14; i++) Node("c$i"),
          ],
          to: [
            const Node("a"),
            for (var i = 0; i < 14; i++) Node("c$i"),
            const Node("b", [Node("z"), Node("x")]),
          ],
          rowHeights: {"c13": fixture.last},
          keys: ["b", "x"],
          onSample: () {
            final render = foldedRender(tester);
            final paints = allRowPaints(render);
            int? indexOf(String key) {
              final box = render.getChildForNode(key);
              for (var i = 0; i < paints.length; i++) {
                if (box != null &&
                    identical(paints[i].child, box) &&
                    paints[i].painted != null) {
                  return i;
                }
              }
              return null;
            }

            paintOrder.add((x: indexOf("x"), b: indexOf("b")));
          },
        );
        expectStandsAt(sampleAt(samples, "apply"), "b", 80);
        expectStandsAt(sampleAt(samples, "apply"), "x", 40);
        var bothPainted = 0;
        for (var i = 0; i < samples.length; i++) {
          final sample = samples[i];
          final x = sample.rows["x"]!;
          final b = sample.rows["b"]!;
          if (x.top != null && b.top != null) {
            expect(
              x.top!,
              lessThanOrEqualTo(b.top! + 0.01),
              reason: "x stays above b's top at ${sample.label}",
            );
          }
          final order = paintOrder[i];
          if (order.x != null && order.b != null) {
            bothPainted++;
            expect(
              order.b!,
              greaterThan(order.x!),
              reason: "b paints over x at ${sample.label}",
            );
          }
        }
        expect(
          bothPainted,
          greaterThan(2),
          reason: "setup sanity: x and b slide together on screen",
        );
      },
    );
  }

  testWidgets(
    "FP22 a row hidden into a folded parent that moves a level deeper, far "
    "below the viewport, starts at its own indent",
    (tester) async {
      // b moves from the roots into d, so its indent goes from 0 to 24 as
      // x, at 24 under a, moves into b.
      final samples = await _sync(
        tester,
        from: [
          const Node("a", [Node("x")]),
          const Node("b", [Node("z")]),
          for (var i = 0; i < 40; i++) Node("c$i"),
          const Node("d", [Node("w")]),
        ],
        to: [
          const Node("a"),
          for (var i = 0; i < 40; i++) Node("c$i"),
          const Node("d", [
            Node("w"),
            Node("b", [Node("z"), Node("x")]),
          ]),
        ],
        keys: ["x"],
        indentWidth: 24,
      );
      for (final label in ["apply", "pump"]) {
        expect(
          sampleAt(samples, label).rows["x"]!.painted?.left,
          closeTo(24, 0.01),
          reason: "x's left at $label",
        );
      }
    },
  );

  testWidgets(
    "FP21 a row hidden into a folded parent that is already sliding out of "
    "the viewport slides from its own place to the viewport's edge",
    (tester) async {
      // b slides from 80 to the end of the list, 1640 px down; three
      // eighths into that slide x moves into b. b rests off screen, so x
      // slides to the bottom edge base, 600 + 60 overhang, on its own
      // slide.
      await tester.pumpWidget(
        foldedTree(
          roots: [
            const Node("a", [Node("x")]),
            const Node("b", [Node("z")]),
            for (var i = 0; i < 40; i++) Node("c$i"),
          ],
          folded: const {"b"},
        ),
      );
      await tester.pumpWidget(
        foldedTree(
          roots: [
            const Node("a", [Node("x")]),
            for (var i = 0; i < 40; i++) Node("c$i"),
            const Node("b", [Node("z")]),
          ],
          folded: const {"b"},
        ),
      );
      await tester.pump();
      for (var k = 0; k < 3; k++) {
        await tester.pump(const Duration(milliseconds: 250) ~/ 8);
      }
      expect(
        foldedRender(tester).debugComposerGhostCount,
        greaterThan(0),
        reason: "setup sanity: b slides out as an edge ghost",
      );
      final samples = await applyAndSample(
        tester,
        ["x", "b"],
        next: foldedTree(
          roots: [
            const Node("a"),
            for (var i = 0; i < 40; i++) Node("c$i"),
            const Node("b", [Node("z"), Node("x")]),
          ],
          folded: const {"b"},
        ),
      );
      expect(
        sampleAt(samples, "apply").rows["b"]!.painted,
        isNotNull,
        reason: "setup sanity: b is on screen as x moves into it",
      );
      for (var k = 0; k <= 6; k++) {
        for (final label in k == 0 ? ["apply", "pump"] : ["e$k"]) {
          expect(
            sampleAt(samples, label).rows["x"]!.top,
            isA<double>().having((value) {
              return value;
            }, "top", closeTo(660 - 620 * (1 - eased(k)), 0.5)),
            reason: "x's top at $label",
          );
        }
      }
    },
  );

  testWidgets(
    "FP6 a folded parent dropped after its destination shrinks inside its "
    "space as x and y slide out from behind it",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _caseBFrom,
        to: _casesTo,
        folded: const <String>{"a"},
        keys: ["a", "b", "z", "x", "y"],
      );
      expectStandsAt(sampleAt(samples, "apply"), "a", 80);
      for (final sample in samples) {
        _expectWithin(
          sample.rows["a"]!.painted,
          80,
          120,
          "a's painted part at ${sample.label}",
        );
      }
      _expectNeverGrows(samples, "a");
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        for (final key in ["x", "y"]) {
          final row = sample.rows[key]!;
          expect(row.top, isNotNull, reason: "$key's box at $label");
          _expectWithin(
            Rect.fromLTWH(0, row.top!, 1, 40),
            80,
            120,
            "$key's box at $label",
          );
          expect(row.painted, isNull, reason: "$key is hidden at $label");
        }
      }
      var previous = 0.0;
      for (final sample in samples) {
        final height = sample.rows["x"]!.painted?.height ?? 0.0;
        expect(
          height,
          greaterThanOrEqualTo(previous - 0.01),
          reason: "x's painted part does not shrink at ${sample.label}",
        );
        previous = height;
      }
      _expectNoOverlap(samples, "a", ["x", "y"]);
      _expectCaseExtent(samples);
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "b", 0);
      expectStandsAt(end, "z", 40);
      expectStandsAt(end, "x", 80);
      expectStandsAt(end, "y", 120);
    },
  );

  testWidgets(
    "FP9 a sync re-adding the dropped parent mid-slide keeps its painted top",
    (tester) async {
      final samples = await _sync(
        tester,
        from: _caseBFrom,
        to: _casesTo,
        folded: const <String>{"a"},
        keys: ["a", "b", "z", "x", "y"],
        actionsAfterEighth: {
          3: () async {
            await tester.pumpWidget(
              foldedTree(
                roots: const [..._casesTo, Node("a")],
                folded: const <String>{"a"},
              ),
            );
          },
        },
      );
      final e3 = sampleAt(samples, "e3");
      final a3 = sampleAt(samples, "a3");
      expect(
        e3.rows["a"]!.painted?.height ?? 0.0,
        lessThan(39.99),
        reason: "setup sanity: a is shrinking at e3",
      );
      expect(
        e3.rows["y"]!.painted?.height ?? 0.0,
        greaterThan(0.01),
        reason: "setup sanity: y has begun to slide out from behind a at e3",
      );
      expectStandsAt(
        sampleAt(samples, "end"),
        "a",
        160,
      );
      expect(
        a3.rows["a"]!.top,
        isA<double>().having((value) {
          return value;
        }, "top", closeTo(e3.rows["a"]!.top!, 0.01)),
        reason: "a's top at a3",
      );
      for (final key in ["x", "y"]) {
        expect(
          a3.rows[key]!.painted?.height ?? 0.0,
          greaterThanOrEqualTo((e3.rows[key]!.painted?.height ?? 0.0) - 0.01),
          reason: "$key's painted height at a3",
        );
      }
    },
  );

  // The dropped parent hides the rows it reveals only behind the part it
  // still paints, which shrinks on the enterExit family while the rows
  // slide on the sync's: under a faster enterExit the rows show as the
  // parent shrinks away, and under a zero one the parent is gone in the
  // applying frame, so the rows paint from that frame. Under either, the
  // parent stays inside its space and nothing paints past the extent.
  for (final (:name, :enterExit) in const [
    (name: "a faster", enterExit: Duration(milliseconds: 100)),
    (name: "a zero", enterExit: Duration.zero),
  ]) {
    testWidgets(
      "FP15 a folded parent dropped after its destination, under $name "
      "enterExit: a stays inside its space and "
      "nothing paints past the extent",
      (tester) async {
        const spec = TreeAnimationSpec(
          duration: Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        );
        final samples = await _sync(
          tester,
          from: _caseBFrom,
          to: _casesTo,
          folded: const <String>{"a"},
          keys: ["a", "b", "z", "x", "y"],
          style: TreeAnimationStyle(
            expandCollapse: spec,
            reorderSlide: spec,
            enterExit: TreeAnimationSpec(
              duration: enterExit,
              curve: Curves.easeInOut,
            ),
          ),
        );
        final e4 = sampleAt(samples, "e4");
        expect(
          e4.rows["a"]!.painted,
          isNull,
          reason: "setup sanity: a's exit has ended by e4",
        );
        expect(
          e4.rows["y"]!.top,
          lessThan(119.99),
          reason: "setup sanity: y still slides at e4",
        );
        for (final sample in samples) {
          _expectWithin(
            sample.rows["a"]!.painted,
            80,
            120,
            "a's painted part at ${sample.label}",
          );
        }
        _expectNoOverlap(samples, "a", ["x", "y"]);
        final end = sampleAt(samples, "end");
        expectStandsAt(end, "b", 0);
        expectStandsAt(end, "z", 40);
        expectStandsAt(end, "x", 80);
        expectStandsAt(end, "y", 120);
        expectContained(samples);
      },
    );
  }

  testWidgets(
    "FP11 a tall row hidden under a folded parent the sync adds above it "
    "stands where it stood",
    (tester) async {
      final samples = await _sync(
        tester,
        from: const [Node("a"), Node("x")],
        to: const [
          Node("n", [Node("x")]),
          Node("a"),
        ],
        folded: const <String>{"n"},
        rowHeights: const {"x": 72},
        keys: ["n", "a", "x"],
      );
      for (final label in ["apply", "pump"]) {
        expect(
          sampleAt(samples, label).rows["x"]!.top,
          closeTo(40, 0.01),
          reason: "x's top at $label",
        );
      }
    },
  );

  testWidgets(
    "FP13 a row inserted after the stage starts below the row it follows",
    (tester) async {
      final samples = await _sync(
        tester,
        from: const [
          Node("p", [Node("x")]),
        ],
        to: const [Node("p"), Node("x"), Node("n")],
        folded: const <String>{"p"},
        keys: ["p", "x", "n"],
      );
      for (final label in ["apply", "pump"]) {
        final sample = sampleAt(samples, label);
        expect(
          sample.rows["x"]!.painted,
          isNull,
          reason: "x is hidden at $label",
        );
        expect(
          _boxBottom(sample, "n"),
          closeTo(40, 0.01),
          reason: "n's slot top at $label, where it has no extent yet",
        );
      }
      for (var k = 1; k <= 8; k++) {
        expect(
          _boxBottom(sampleAt(samples, "e$k"), "n"),
          closeTo(40 + 80 * eased(k), 0.5),
          reason: "n's slot top 40 + 40c plus its extent 40c at e$k",
        );
      }
      final end = sampleAt(samples, "end");
      expectStandsAt(end, "p", 0);
      expectStandsAt(end, "x", 40);
      expectStandsAt(end, "n", 80);
    },
  );

  testWidgets(
    "FP14 a row inserted after the stage below a row that does not move "
    "installs no slide",
    (tester) async {
      TreeController<String, Node>? controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("x"), Node("y")]),
            Node("b", [Node("z")]),
          ],
          folded: const <String>{"b"},
          leadingSpacers: 20,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      controller!.moveNode("x", "b", animate: true);
      controller!.insertRoot(
        const TreeNode(key: "n", data: Node("n")),
        index: 1,
      );
      expect(
        controller!.isVisible("x"),
        isFalse,
        reason: "setup sanity: the move hid x",
      );
      await tester.pump();
      final render = foldedRender(tester);
      expect(
        render.getChildForNode("n"),
        isNotNull,
        reason: "setup sanity: n is built below p0",
      );
      expect(
        controller!.hasActiveFlipSlides,
        isFalse,
        reason: "no slide at apply",
      );
      await tester.pump();
      expect(
        controller!.hasActiveFlipSlides,
        isFalse,
        reason: "no slide at pump",
      );
    },
  );

  testWidgets("FP7 a removed folded row keeps its shrink numbers", (
    tester,
  ) async {
    final samples = await _sync(
      tester,
      from: _caseAFrom,
      to: const [
        Node("b", [Node("z")]),
      ],
      folded: const <String>{"a"},
      keys: ["a", "b", "z"],
    );
    for (var k = 1; k <= 7; k++) {
      final a = sampleAt(samples, "e$k").rows["a"]!;
      expect(a.top, closeTo(-40 * eased(k), 0.05), reason: "a's top at e$k");
      expect(
        a.painted!.height,
        closeTo(40 * (1 - eased(k)), 0.05),
        reason: "a's painted height at e$k",
      );
    }
  });

  testWidgets(
    "FP8 a row hidden under a parent the sync adds paints 40 with that parent",
    (tester) async {
      final samples = await _sync(
        tester,
        from: const [
          Node("a", [Node("y"), Node("x")]),
        ],
        to: const [
          Node("a", [Node("y")]),
          Node("b", [Node("x")]),
        ],
        keys: ["a", "y", "b", "x"],
      );
      var paintedSamples = 0;
      for (final sample in samples) {
        final x = sample.rows["x"]!;
        expect(
          (x.painted?.height ?? 0.0) +
              (sample.rows["b"]!.painted?.height ?? 0.0),
          closeTo(40, 0.01),
          reason: "x and b paint 40 together at ${sample.label}",
        );
        if (x.painted == null) {
          continue;
        }
        paintedSamples++;
        expect(x.top, closeTo(80, 0.01), reason: "x's top at ${sample.label}");
      }
      expect(
        paintedSamples,
        greaterThan(1),
        reason: "setup sanity: x is painted while it hides",
      );
    },
  );

  testWidgets(
    "FP10 a reveal at the top of a long tree slides only the rows painted on "
    "screen",
    (tester) async {
      TreeController<String, Node>? controller;
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("z")]),
            Node("b", [Node("x")]),
          ],
          folded: const <String>{"b"},
          rowHeights: const {"x": 56},
          trailingSpacers: 200,
          onControllerCreated: (created) {
            controller = created;
          },
        ),
      );
      await tester.pumpWidget(
        foldedTree(
          roots: const [
            Node("a", [Node("x"), Node("z")]),
            Node("b"),
          ],
          folded: const <String>{"b"},
          rowHeights: const {"x": 56},
          trailingSpacers: 200,
        ),
      );
      final keys = [
        "a",
        "x",
        "z",
        "b",
        for (var i = 0; i < 200; i++) "s$i",
      ];
      expect(
        [
          for (final key in keys)
            if (controller!.getSlideDelta(key) != 0.0) key,
        ],
        ["x", "z", "b", for (var i = 0; i < 12; i++) "s$i"],
      );
    },
  );

  testWidgets(
    "FP12 a consume that slides nothing keeps the rows on screen in place "
    "across a correction",
    (tester) async {
      TreeController<String, Node>? controller;
      final scroll = ScrollController(initialScrollOffset: 300);
      addTearDown(scroll.dispose);
      Widget tree(List<Node> roots) {
        return foldedTree(
          roots: roots,
          folded: const <String>{"b"},
          rowHeights: const {"x": 48},
          trailingSpacers: 30,
          scrollController: scroll,
          onControllerCreated: (created) {
            controller = created;
          },
        );
      }

      await tester.pumpWidget(
        tree(const [
          Node("a", [Node("x")]),
          Node("b", [Node("y")]),
        ]),
      );
      final spacers = [for (var i = 0; i < 30; i++) "s$i"];
      final before = sampleFolded(tester, spacers, "before");
      final painted = [
        for (final key in spacers)
          if (before.rows[key]!.painted != null) key,
      ];
      expect(
        painted,
        isNotEmpty,
        reason: "setup sanity: spacers are painted before the sync",
      );
      final pixelsBefore = scroll.position.pixels;
      await tester.pumpWidget(
        tree(const [
          Node("a", [Node("y")]),
          Node("b", [Node("x")]),
        ]),
      );
      expect(
        pixelsBefore - scroll.position.pixels,
        closeTo(8, 0.01),
        reason: "setup sanity: the applying layout corrected the scroll",
      );
      final samples = <({FoldedSample sample, Map<String, double> deltas})>[];
      for (final label in ["apply", "pump"]) {
        if (label == "pump") {
          await tester.pump();
        }
        samples.add((
          sample: sampleFolded(tester, spacers, label),
          deltas: {
            for (final key in painted) key: controller!.getSlideDelta(key),
          },
        ));
      }
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      final settled = sampleFolded(tester, spacers, "end").extent;
      for (final (:sample, :deltas) in samples) {
        for (final key in painted) {
          expect(
            sample.rows[key]!.top,
            closeTo(before.rows[key]!.top!, 0.01),
            reason: "$key's top at ${sample.label}",
          );
          expect(
            deltas[key],
            0.0,
            reason: "$key slides at ${sample.label}",
          );
        }
        expect(
          sample.extent,
          closeTo(settled, 0.01),
          reason: "the extent at ${sample.label}",
        );
      }
    },
  );
}
