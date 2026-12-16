/// A drag preview floats in the root overlay, outside the page that holds
/// the tree, and is still drawn with the page's themes: the default
/// preview, a `dragProxyBuilder`'s, and the descendant clones of a dragged
/// parent all read the `Theme` and `InputDecorationTheme` the page puts
/// between the tree and the overlay.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import 'folded_move_harness.dart';

const Color _pagePrimary = Color(0xFF123456);

const Color _pageFill = Color(0xFF654321);

/// One theme read: the row's key, its primary color and its fill color.
typedef _Read = ({String key, Color primary, Color? fill});

_Read _readThemes(BuildContext context, String key) {
  return (
    key: key,
    primary: Theme.of(context).colorScheme.primary,
    fill: InputDecorationTheme.of(context).fillColor,
  );
}

/// Pumps [roots] under the page themes, every row recording its reads into
/// [reads], then long-presses [dragged], whose row's top is [draggedTop],
/// and returns the reads recorded since the lift.
Future<List<_Read>> _liftUnderPageThemes(
  WidgetTester tester, {
  required List<Node> roots,
  required String dragged,
  required double draggedTop,
  required List<_Read> reads,
  Widget Function(BuildContext context, String key, Widget? rowChild)?
  dragProxyBuilder,
}) async {
  await tester.pumpWidget(
    foldedTree(
      roots: roots,
      style: TreeAnimationStyle.disabled,
      reorder: TreeReorderConfig<String>(
        onReorder: (key, newParent, index) {},
        dragProxyBuilder: dragProxyBuilder,
      ),
      pageWrapper: (scrollView) {
        return Theme(
          data: ThemeData(
            colorScheme: const ColorScheme.light(primary: _pagePrimary),
          ),
          child: InputDecorationTheme(
            data: const InputDecorationThemeData(fillColor: _pageFill),
            child: scrollView,
          ),
        );
      },
      rowBuilder: (context, node) {
        return Builder(
          builder: (context) {
            reads.add(_readThemes(context, node.key));
            return SizedBox(height: 40, child: Text(node.key));
          },
        );
      },
    ),
  );
  expect(
    reads.where((read) {
      return read.key == dragged;
    }),
    isNotEmpty,
    reason: "setup sanity: the rows record their reads",
  );
  final mark = reads.length;
  final gesture = await tester.startGesture(Offset(400, draggedTop + 20));
  addTearDown(() async {
    await gesture.up();
  });
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  await tester.pump();
  return reads.sublist(mark);
}

/// Asserts that every read in [sinceLift] carries the page's values, and
/// that each of [keys] was read at least once.
void _expectPageReads(List<_Read> sinceLift, List<String> keys) {
  for (final key in keys) {
    expect(
      sinceLift.where((read) {
        return read.key == key;
      }),
      isNotEmpty,
      reason: "the preview read the themes for $key since the lift",
    );
  }
  for (final read in sinceLift) {
    expect(
      read.primary,
      _pagePrimary,
      reason: "${read.key} reads the page's primary color",
    );
    expect(
      read.fill,
      _pageFill,
      reason: "${read.key} reads the page's fill color",
    );
  }
}

void main() {
  testWidgets(
    "DT1 the default drag preview reads the page's Theme and "
    "InputDecorationTheme",
    (tester) async {
      final reads = <_Read>[];
      final sinceLift = await _liftUnderPageThemes(
        tester,
        roots: const [Node("a"), Node("b")],
        dragged: "a",
        draggedTop: 0,
        reads: reads,
      );
      _expectPageReads(sinceLift, ["a"]);
    },
    skip: true,
  );

  testWidgets(
    "DT2 a dragProxyBuilder preview reads the page's Theme and "
    "InputDecorationTheme",
    (tester) async {
      final reads = <_Read>[];
      final sinceLift = await _liftUnderPageThemes(
        tester,
        roots: const [Node("a"), Node("b")],
        dragged: "a",
        draggedTop: 0,
        reads: reads,
        dragProxyBuilder: (context, key, rowChild) {
          return Builder(
            builder: (context) {
              reads.add(_readThemes(context, key));
              return rowChild ?? const SizedBox(height: 40);
            },
          );
        },
      );
      _expectPageReads(sinceLift, ["a"]);
    },
    skip: true,
  );

  testWidgets(
    "DT3 a dragged parent's descendant clones read the page's Theme and "
    "InputDecorationTheme",
    (tester) async {
      final reads = <_Read>[];
      final sinceLift = await _liftUnderPageThemes(
        tester,
        roots: const [
          Node("p", [Node("c1"), Node("c2")]),
          Node("q"),
        ],
        dragged: "p",
        draggedTop: 0,
        reads: reads,
      );
      _expectPageReads(sinceLift, ["p", "c1", "c2"]);
    },
    skip: true,
  );
}
