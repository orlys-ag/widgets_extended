/// How a kit part draws one entry: the entry style's fields and its
/// equality.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

void main() {
  test("ST1 a style equals another of the same edge, icon, tint and "
      "summaries, element by element, and no style that differs in one of "
      "them; a style of an edge alone has no tint and no lines", () {
    const edgeColour = Color(0xFF112233);
    const tintColour = Color(0xFF445566);
    const mark = IconData(0xE001);
    CalendarKitEntryStyle styleOf({
      Color edge = edgeColour,
      IconData? icon = mark,
      Color? tint = tintColour,
      List<String> summaries = const <String>["Planned", "Ann, Bo"],
    }) {
      return CalendarKitEntryStyle(
        edge: edge,
        icon: icon,
        tint: tint,
        summaries: summaries,
      );
    }

    final style = styleOf();
    // A list of equal lines that is another object compares equal.
    final same = styleOf(summaries: <String>["Planned", "Ann, Bo"]);
    expect(same, style);
    expect(same.hashCode, style.hashCode);

    final differing = <String, CalendarKitEntryStyle>{
      "edge": styleOf(edge: const Color(0xFF778899)),
      "icon": styleOf(icon: const IconData(0xE002)),
      "no icon": styleOf(icon: null),
      "tint": styleOf(tint: const Color(0xFF000001)),
      "no tint": styleOf(tint: null),
      "a line": styleOf(summaries: <String>["Planned", "Kim"]),
      "the lines' order": styleOf(summaries: <String>["Ann, Bo", "Planned"]),
      "a line fewer": styleOf(summaries: <String>["Planned"]),
      "no lines": styleOf(summaries: const <String>[]),
    };
    for (final MapEntry(key: field, value: other) in differing.entries) {
      expect(other, isNot(style), reason: field);
      expect(other.hashCode, isNot(style.hashCode), reason: field);
    }

    const plain = CalendarKitEntryStyle(edge: edgeColour);
    expect(plain.tint, isNull);
    expect(plain.icon, isNull);
    expect(plain.summaries, isEmpty);
  });
}
