/// An item that one sync moves into a section the same sync adds slides
/// from its old place to its new one at full height, as it does into a
/// section that already exists. The new section starts collapsed and the
/// widget expands it after the sync; that expand continues the moved item
/// rather than growing it in from zero height.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/sectioned_sliver_list/sectioned_sliver_list.dart';
import 'package:widgets_extended/sliver_tree/sliver_tree.dart';

import '../sliver_tree/visible_paint_helpers.dart';

const double _kRow = 40.0;

class _Section {
  const _Section(this.key, this.items);

  final String key;
  final List<String> items;
}

Widget _list(List<_Section> sections) {
  return MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          SectionedSliverList<String, _Section, String>(
            sections: sections,
            itemsOf: (section) {
              return section.items;
            },
            sectionKeyOf: (section) {
              return section.key;
            },
            itemKeyOf: (item) {
              return item;
            },
            animationStyle: TreeAnimationStyle.uniform(
              duration: const Duration(milliseconds: 240),
              curve: Curves.linear,
            ),
            headerBuilder: (context, view) {
              return const SizedBox(height: _kRow);
            },
            itemBuilder: (context, view) {
              return SizedBox(key: ValueKey("item-${view.key}"), height: _kRow);
            },
          ),
        ],
      ),
    ),
  );
}

/// The visible part of [item]'s row as `(top, bottom)`, rounded to 0.1,
/// or null when none of it is painted.
(double, double)? _visibleBand(WidgetTester tester, String item) {
  final sliver = tester.renderObject(
    find.byWidgetPredicate((widget) {
      return widget is SliverTree;
    }),
  );
  final finder = find.byKey(ValueKey("item-$item"));
  if (finder.evaluate().isEmpty) {
    return null;
  }
  RenderObject? row = tester.renderObject(finder);
  while (row != null && !identical(row.parent, sliver)) {
    row = row.parent;
  }
  if (row is! RenderBox) {
    return null;
  }
  final visible = visiblePaintedRect(sliver as RenderSliver, row);
  if (visible == null) {
    return null;
  }
  double round(double value) {
    return (value * 10).roundToDouble() / 10;
  }

  return (round(visible.top), round(visible.bottom));
}

void main() {
  testWidgets(
    "an item moved into a section the same sync adds slides at full height",
    (tester) async {
      await tester.pumpWidget(
        _list([
          const _Section("waiting", ["r1", "r2"]),
        ]),
      );
      expect(_visibleBand(tester, "r1"), (
        40.0,
        80.0,
      ), reason: "setup sanity: r1 is painted under the waiting header");

      await tester.pumpWidget(
        _list([
          const _Section("waiting", ["r2"]),
          const _Section("decided", ["r1"]),
        ]),
      );
      final bands = <(double, double)?>[_visibleBand(tester, "r1")];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        bands.add(_visibleBand(tester, "r1"));
      }

      expect(
        (bands.first, bands.last),
        ((40.0, 80.0), (120.0, 160.0)),
        reason:
            "r1 starts where it was painted and ends under the decided "
            "header: $bands",
      );
      expect(
        bands.where((band) {
          return band == null || band.$2 - band.$1 != _kRow;
        }),
        isEmpty,
        reason: "r1 is painted at full height in every frame: $bands",
      );
    },
  );
}
