/// What a screen reader hears of the module's default block, chip and card
/// inside a semantics container, as the board wraps an item: an
/// occurrence's title marked as repeating on that container's own node,
/// and an entry that is no occurrence's title alone.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/calendar.dart';

const Color colour = Color(0xFF8A2B4C);

const Key containerKey = ValueKey<String>("container");

/// "Standup" from 09:00 to 10:00 on April 21 2026, an occurrence of the
/// series `standup` where [occurrence].
CalendarShownEntry<String> standup({required bool occurrence}) {
  return CalendarShownEntry<String>(
    CalendarEntry<String>(
      id: occurrence ? "standup@2026-04-21" : "standup",
      start: DateTime(2026, 4, 21, 9),
      end: DateTime(2026, 4, 21, 10),
      title: "Standup",
      color: colour,
      payload: "note",
      occurrenceKey: occurrence
          ? CalendarOccurrenceKey(
              seriesId: "standup",
              date: DateTime(2026, 4, 21),
            )
          : null,
    ),
    pending: false,
  );
}

/// [build] in a box [width] wide and 60 tall inside a semantics container
/// keyed [containerKey], under the built-in theme.
Widget host(WidgetBuilder build, {double width = 160.0}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 60.0,
        child: Semantics(
          key: containerKey,
          container: true,
          child: Builder(builder: build),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets("BD14 each default block, chip and card of an occurrence is "
      "heard on its container's node as its title marked as repeating, and "
      "of an entry that is no occurrence as its title", (tester) async {
    final semantics = tester.ensureSemantics();
    final builds =
        <String, Widget Function(BuildContext, CalendarShownEntry<String>)>{
          "compact block": (context, entry) {
            return defaultCalendarBlockBuilder(
              context,
              entry,
              const CalendarBlockDetails(
                detailed: false,
                tall: false,
                cutAtStart: false,
                cutAtEnd: false,
              ),
            );
          },
          "detailed block": (context, entry) {
            return defaultCalendarBlockBuilder(
              context,
              entry,
              const CalendarBlockDetails(
                detailed: true,
                tall: true,
                cutAtStart: false,
                cutAtEnd: false,
              ),
            );
          },
          "chip": (context, entry) {
            return defaultCalendarChipBuilder(
              context,
              entry,
              const CalendarChipDetails(
                card: false,
                continuesBefore: false,
                continuesAfter: false,
              ),
            );
          },
          "card": (context, entry) {
            return defaultCalendarCardBuilder(
              context,
              entry,
              const CalendarCardDetails(),
            );
          },
        };
    for (final MapEntry(key: name, value: build) in builds.entries) {
      // A box narrower than the mark clips it, as it clips any title.
      await tester.pumpWidget(
        host((context) {
          return build(context, standup(occurrence: true));
        }, width: 20.0),
      );
      expect(tester.takeException(), isNull, reason: name);
      await tester.pumpWidget(
        host((context) {
          return build(context, standup(occurrence: true));
        }),
      );
      expect(
        find.bySemanticsLabel(RegExp(r"^Standup, repeats")),
        findsOneWidget,
        reason: name,
      );
      expect(
        tester.getSemantics(find.byKey(containerKey)).label,
        startsWith("Standup, repeats"),
        reason: name,
      );

      await tester.pumpWidget(
        host((context) {
          return build(context, standup(occurrence: false));
        }),
      );
      final label = tester.getSemantics(find.byKey(containerKey)).label;
      expect(label, startsWith("Standup"), reason: name);
      expect(find.bySemanticsLabel(RegExp("repeats")), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets("BD15 the default card of an occurrence lays its title out on "
      "the strut of the card of an entry that is no occurrence", (
    tester,
  ) async {
    StrutStyle? titleStrutOf({required bool occurrence}) {
      final paragraphs = tester.widgetList<RichText>(find.byType(RichText));
      return paragraphs.singleWhere((paragraph) {
        return paragraph.text.toPlainText().contains("Standup");
      }).strutStyle;
    }

    Widget card(BuildContext context, {required bool occurrence}) {
      return defaultCalendarCardBuilder(
        context,
        standup(occurrence: occurrence),
        const CalendarCardDetails(),
      );
    }

    await tester.pumpWidget(
      host((context) {
        return card(context, occurrence: false);
      }),
    );
    final plain = titleStrutOf(occurrence: false);
    expect(plain?.forceStrutHeight, isTrue);

    await tester.pumpWidget(
      host((context) {
        return card(context, occurrence: true);
      }),
    );
    expect(titleStrutOf(occurrence: true), plain);
  });
}
