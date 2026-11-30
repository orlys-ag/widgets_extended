/// The days of the week strip and the month strip mark no entries: a day
/// with entries draws as a day without, and a screen reader hears its date
/// alone, today's as today.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/calendar.dart';
import 'package:widgets_extended/calendar/views/day_cell.dart';
import 'package:widgets_extended/calendar/views/month_strip.dart';
import 'package:widgets_extended/calendar/views/week_strip.dart';

DateTime april(int day) {
  return DateTime(2026, 4, day);
}

/// An hour from 9 on [day].
CalendarEntry<String> entryOn(String id, DateTime day) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(day.year, day.month, day.day, 9),
    end: DateTime(day.year, day.month, day.day, 10),
    title: id,
    color: const Color(0xFF336699),
    payload: id,
  );
}

/// A store holding an entry on each of April 21, 22 and 23 2026, and none
/// on the 25th.
MemoryCalendarStore<String> storeOfTheWeek() {
  final store = MemoryCalendarStore<String>(
    entries: <CalendarEntry<String>>[
      entryOn("tuesday", april(21)),
      entryOn("wednesday", april(22)),
      entryOn("thursday", april(23)),
    ],
  );
  addTearDown(store.dispose);
  return store;
}

Widget under(Widget strip) {
  return MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 350.0, child: strip),
    ),
  );
}

WeekStrip<String> weekStrip(
  CalendarEntryReader<String> store, {
  required DateTime selectedDay,
  required DateTime today,
}) {
  return WeekStrip<String>(
    store: store,
    selectedDay: selectedDay,
    today: today,
    weekdays: CalendarWeekdaySet.all,
    onSelectDay: (day) {},
    onBrowse: (day) {},
  );
}

MonthStrip<String> monthStrip(
  CalendarEntryReader<String> store, {
  required DateTime selectedDay,
  required DateTime today,
}) {
  return MonthStrip<String>(
    store: store,
    month: DateTime(2026, 4),
    selectedDay: selectedDay,
    today: today,
    weekdays: CalendarWeekdaySet.all,
    rowHeight: 48.0,
    collapse: kAlwaysDismissedAnimation,
    onSelectDay: (day) {},
    onBrowse: (day) {},
  );
}

/// The types of the widgets under [cell], in the order the tree holds
/// them.
List<Type> typesUnder(WidgetTester tester, Finder cell) {
  return <Type>[
    for (final widget in tester.widgetList(
      find.descendant(
        of: cell,
        matching: find.byWidgetPredicate((widget) {
          return true;
        }),
      ),
    ))
      widget.runtimeType,
  ];
}

void main() {
  testWidgets("DE1 the week strip draws a day with entries as it draws a "
      "day without", (tester) async {
    final store = storeOfTheWeek();
    await tester.pumpWidget(
      under(weekStrip(store, selectedDay: april(20), today: april(20))),
    );
    await tester.pump();
    final withEntries = find.byKey(weekStripDayKey(april(22)));
    final without = find.byKey(weekStripDayKey(april(25)));
    // Setup sanity: the store holds an entry on the 22nd and none on the
    // 25th, and the strip shows both.
    expect(store.dayHasShownEntries(april(22)), isTrue);
    expect(store.dayHasShownEntries(april(25)), isFalse);
    expect(withEntries, findsOneWidget);
    expect(without, findsOneWidget);
    expect(typesUnder(tester, withEntries), typesUnder(tester, without));
  });

  testWidgets("DE2 the month strip draws a day with entries as it draws a "
      "day without", (tester) async {
    final store = storeOfTheWeek();
    await tester.pumpWidget(
      under(monthStrip(store, selectedDay: april(20), today: april(20))),
    );
    await tester.pump();
    final withEntries = find.byKey(dayCellKey(april(22)));
    final without = find.byKey(dayCellKey(april(25)));
    expect(store.dayHasShownEntries(april(22)), isTrue);
    expect(store.dayHasShownEntries(april(25)), isFalse);
    expect(withEntries, findsOneWidget);
    expect(without, findsOneWidget);
    expect(typesUnder(tester, withEntries), typesUnder(tester, without));
  });

  testWidgets("DE3 a screen reader hears a day of the week strip and of the "
      "month strip as its date alone, whatever entries it has, and today's "
      "as today", (tester) async {
    final semantics = tester.ensureSemantics();
    final store = storeOfTheWeek();
    String labelOf(Finder cell) {
      return tester.getSemantics(cell).label;
    }

    final labels = <String>[];
    await tester.pumpWidget(
      under(weekStrip(store, selectedDay: april(21), today: april(23))),
    );
    await tester.pump();
    labels.add(labelOf(find.byKey(weekStripDayKey(april(21)))));
    labels.add(labelOf(find.byKey(weekStripDayKey(april(23)))));

    await tester.pumpWidget(
      under(monthStrip(store, selectedDay: april(21), today: april(23))),
    );
    await tester.pump();
    labels.add(labelOf(find.byKey(dayCellKey(april(21)))));
    labels.add(labelOf(find.byKey(dayCellKey(april(23)))));
    expect(labels, <String>[
      "Tuesday, April 21",
      "Thursday, April 23, today",
      "Tuesday, April 21",
      "Thursday, April 23, today",
    ]);
    semantics.dispose();
  });
}
