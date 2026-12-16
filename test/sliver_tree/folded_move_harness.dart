/// Builds a [SyncedSliverTree] over nested [Node]s, some of them folded,
/// and samples what it paints and the extent it reports frame by frame
/// while a move under a folded parent plays out.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'visible_paint_helpers.dart';

/// A row of the tree and the rows nested under it.
class Node {
  const Node(this.key, [this.children = const <Node>[]]);

  final String key;
  final List<Node> children;
}

/// The style a test gets when it names none: every family 250 ms
/// `Curves.easeInOut`.
final TreeAnimationStyle foldedTreeStyle = TreeAnimationStyle.uniform(
  duration: const Duration(milliseconds: 250),
  curve: Curves.easeInOut,
);

/// `MaterialApp > Scaffold > pageWrapper(CustomScrollView >
/// SyncedSliverTree.hierarchy)` over leading spacer roots `p0`, `p1`, ...,
/// then [roots], then trailing spacer roots `s0`, `s1`, ...
///
/// A key in [folded] starts collapsed; every other parent starts expanded.
/// A row is [rowBuilder]'s widget, or else a [SizedBox] of
/// `rowHeights[key] ?? rowHeight` holding `Text(key)`.
Widget foldedTree({
  required List<Node> roots,
  Set<String> folded = const <String>{},
  double rowHeight = 40,
  Map<String, double> rowHeights = const <String, double>{},
  TreeAnimationStyle? style,
  int leadingSpacers = 0,
  int trailingSpacers = 0,
  int maxStickyDepth = 0,
  double indentWidth = 0,
  ScrollController? scrollController,
  TreeReorderConfig<String>? reorder,
  Widget Function(BuildContext context, Node node)? rowBuilder,
  Widget Function(Widget scrollView)? pageWrapper,
  void Function(TreeController<String, Node> controller)? onControllerCreated,
}) {
  final allRoots = <Node>[
    for (var i = 0; i < leadingSpacers; i++) Node("p$i"),
    ...roots,
    for (var i = 0; i < trailingSpacers; i++) Node("s$i"),
  ];
  final Widget scrollView = CustomScrollView(
    controller: scrollController,
    slivers: [
      SyncedSliverTree<String, Node>.hierarchy(
        roots: allRoots,
        keyOf: (node) {
          return node.key;
        },
        childrenOf: (node) {
          return node.children;
        },
        animationStyle: style ?? foldedTreeStyle,
        indentWidth: indentWidth,
        maxStickyDepth: maxStickyDepth,
        initialNodeExpansion: (key, node) {
          return folded.contains(key) ? false : null;
        },
        onControllerCreated: onControllerCreated,
        reorder: reorder,
        itemBuilder: (context, view) {
          final builder = rowBuilder;
          if (builder != null) {
            return builder(context, view.item);
          }
          return SizedBox(
            height: rowHeights[view.key] ?? rowHeight,
            child: Text(view.key),
          );
        },
      ),
    ],
  );
  return MaterialApp(
    home: Scaffold(body: pageWrapper?.call(scrollView) ?? scrollView),
  );
}

/// What one frame shows: the sliver's `geometry.scrollExtent`, its
/// lifetime `debugPerformLayoutCount`, how far the lowest painted part
/// passes the extent (0 when none does), and per sampled key its box top
/// and painted part in sliver paint space (both null when not painted),
/// how many times it was painted, and how many `Text` widgets carry it.
typedef FoldedSample = ({
  String label,
  double extent,
  int layouts,
  double overreach,
  Map<String, ({double? top, Rect? painted, int paints, int found})> rows,
});

/// The tree's render object, found also while the tree is empty, when its
/// viewport counts the sliver offstage.
RenderSliverTree<String, Node> foldedRender(WidgetTester tester) {
  return tester.renderObject<RenderSliverTree<String, Node>>(
    find.byWidgetPredicate((widget) {
      return widget is SliverTree;
    }, skipOffstage: false),
  );
}

/// Samples the frame already pumped under [label] for [keys], asserting
/// that no exception was thrown and that each key is painted and found at
/// most once.
FoldedSample sampleFolded(
  WidgetTester tester,
  List<String> keys,
  String label,
) {
  expect(tester.takeException(), isNull, reason: "at $label");
  final render = foldedRender(tester);
  final extent = render.geometry!.scrollExtent;
  final scrollOffset = render.constraints.scrollOffset;
  final paints = allRowPaints(render);
  var overreach = 0.0;
  for (final paint in paints) {
    final painted = paint.painted;
    if (painted == null) {
      continue;
    }
    final past = painted.bottom + scrollOffset - extent;
    if (past > overreach) {
      overreach = past;
    }
  }
  final rows = <String, ({double? top, Rect? painted, int paints, int found})>{};
  for (final key in keys) {
    final box = render.getChildForNode(key);
    final ofRow = box == null
        ? const <({RenderObject child, Rect box, Rect? painted})>[]
        : [
            for (final paint in paints)
              if (identical(paint.child, box)) paint,
          ];
    final found = find.text(key, skipOffstage: false).evaluate().length;
    expect(
      ofRow.length,
      lessThanOrEqualTo(1),
      reason: "$key is painted at most once at $label",
    );
    expect(
      found,
      lessThanOrEqualTo(1),
      reason: "$key is found at most once at $label",
    );
    rows[key] = (
      top: ofRow.isEmpty ? null : ofRow.single.box.top,
      painted: ofRow.isEmpty ? null : ofRow.single.painted,
      paints: ofRow.length,
      found: found,
    );
  }
  return (
    label: label,
    extent: extent,
    layouts: render.debugPerformLayoutCount,
    overreach: overreach,
    rows: rows,
  );
}

/// Applies a change and samples [keys] after it: the applying frame
/// (`apply`), a zero pump (`pump`), eight pumps of `duration ~/ 8` (`e1`
/// to `e8`), each followed by the action [actionsAfterEighth] holds for
/// its eighth, if any, sampled as `a1` to `a8`, and a final pump of
/// [duration] (`end`).
///
/// The change is [next], pumped with `pumpWidget`, or [apply], a
/// controller call followed by a `pump`. An action pumps its own frame.
/// [onSample] runs after every sample.
Future<List<FoldedSample>> applyAndSample(
  WidgetTester tester,
  List<String> keys, {
  Widget? next,
  void Function()? apply,
  Duration duration = const Duration(milliseconds: 250),
  Map<int, Future<void> Function()> actionsAfterEighth =
      const <int, Future<void> Function()>{},
  void Function()? onSample,
}) async {
  assert(
    (next == null) != (apply == null),
    "exactly one of next and apply is given",
  );
  final samples = <FoldedSample>[];
  void sample(String label) {
    samples.add(sampleFolded(tester, keys, label));
    onSample?.call();
  }

  if (next != null) {
    await tester.pumpWidget(next);
  } else {
    apply!();
    await tester.pump();
  }
  sample("apply");
  await tester.pump();
  sample("pump");
  for (var k = 1; k <= 8; k++) {
    await tester.pump(duration ~/ 8);
    sample("e$k");
    final action = actionsAfterEighth[k];
    if (action != null) {
      await action();
      sample("a$k");
    }
  }
  await tester.pump(duration);
  sample("end");
  return samples;
}

/// The sample labelled [label].
FoldedSample sampleAt(List<FoldedSample> samples, String label) {
  return samples.firstWhere((sample) {
    return sample.label == label;
  });
}

/// Asserts that nothing the tree painted passed the extent it reported,
/// naming the first sample where something did.
void expectContained(List<FoldedSample> samples) {
  for (final sample in samples) {
    expect(
      sample.overreach,
      lessThanOrEqualTo(0.01),
      reason: "a painted part passes the extent at ${sample.label}",
    );
  }
}

/// `Curves.easeInOut` at eighth [k].
double eased(int k) {
  return Curves.easeInOut.transform(k / 8);
}

/// Asserts that [key] stands at [top] in [sample]: its box top within
/// 0.01 of [top], and its painted height within 0.01 of [height].
void expectStandsAt(
  FoldedSample sample,
  String key,
  double top, {
  double height = 40,
}) {
  final row = sample.rows[key]!;
  expect(
    row.top,
    isA<double>().having((value) {
      return value;
    }, "top", closeTo(top, 0.01)),
    reason: "$key's top at ${sample.label}",
  );
  expect(
    row.painted?.height ?? 0.0,
    closeTo(height, 0.01),
    reason: "$key's painted height at ${sample.label}",
  );
}
