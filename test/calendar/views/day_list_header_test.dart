/// Agenda's day headers a host draws: the day, today and the count a
/// header builder takes, the extents a reveal predicts headers by, and the
/// room the list keeps between a header and its day's first row.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/presentation/calendar_builders.dart';
import 'package:widgets_extended/calendar/views/day_list.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../view_doubles.dart';

final DateTime tuesday = DateTime(2026, 4, 21);
final DateTime wednesday = DateTime(2026, 4, 22);
final DateTime thursday = DateTime(2026, 4, 23);

/// A one-hour entry from 10:00 on Tuesday.
CalendarEntry<String> tuesdayNote() {
  return CalendarEntry<String>(
    id: "note-1",
    start: DateTime(2026, 4, 21, 10),
    end: DateTime(2026, 4, 21, 11),
    title: "Note",
    color: const Color(0xFF336699),
    payload: "note",
  );
}

/// A store holding [entries], disposed when the test ends.
MemoryCalendarStore<String> storeOf(
  WidgetTester tester,
  List<CalendarEntry<String>> entries,
) {
  final store = MemoryCalendarStore<String>(entries: entries);
  addTearDown(store.dispose);
  return store;
}

/// A clock at 09:00 on Tuesday, disposed when the test ends.
ValueNotifier<CalendarNow> nowOf(WidgetTester tester) {
  final now = ValueNotifier<CalendarNow>(
    CalendarNow(time: DateTime(2026, 4, 21, 9), today: tuesday),
  );
  addTearDown(now.dispose);
  return now;
}

/// A day list of [store] on [selectedDay], 600 tall, with the header
/// parameters given.
Widget listOf(
  CalendarEntryReader<String> store,
  ValueNotifier<CalendarNow> now, {
  DateTime? selectedDay,
  CalendarAgendaHeaderBuilder? headerBuilder,
  double Function(CalendarAgendaHeaderDetails details)? headerExtentOf,
  double headerGap = 0.0,
}) {
  return MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400.0,
        height: 600.0,
        child: DayList<String>(
          store: store,
          weekdays: CalendarWeekdaySet.all,
          hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
          hours: CalendarDayHours.allDay,
          editable: false,
          selectedDay: selectedDay ?? tuesday,
          now: now,
          onTopDay: (day) {},
          onCreateRange: (range) async {},
          onEditRequest: (details) {},
          onDeleteRequest: (details) {},
          headerBuilder: headerBuilder,
          headerExtentOf: headerExtentOf,
          headerGap: headerGap,
        ),
      ),
    ),
  );
}

/// The rect of [day]'s header.
Rect headerRect(WidgetTester tester, DateTime day) {
  return tester.getRect(find.byKey(dayListHeaderKey(day)));
}

void main() {
  testWidgets("AH1 a header builder draws each day's header, keyed by its "
      "day, from the day, today and the count of the day's items", (
    tester,
  ) async {
    final store = storeOf(tester, <CalendarEntry<String>>[tuesdayNote()]);
    final now = nowOf(tester);
    final last = <DateTime, CalendarAgendaHeaderDetails>{};
    await tester.pumpWidget(
      listOf(
        store,
        now,
        headerBuilder: (context, details) {
          last[details.day] = details;
          return SizedBox(
            height: 30.0,
            child: Text("H ${CalendarDates.isoDate(details.day)}"),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(last[tuesday]?.count, 1);
    expect(last[tuesday]?.today, tuesday);
    expect(last[wednesday]?.count, 0);
    expect(
      find.descendant(
        of: find.byKey(dayListHeaderKey(tuesday)),
        matching: find.text("H 2026-04-21"),
      ),
      findsOneWidget,
    );
    expect(headerRect(tester, tuesday).top, 0.0);
    expect(headerRect(tester, tuesday).height, 30.0);
    expect(headerRect(tester, tuesday).width, 400.0);
  });

  testWidgets("AH2 a header builder takes no count while its day is unread, "
      "and the count once the read answers", (tester) async {
    final source = HeldReads();
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    final now = nowOf(tester);
    final last = <DateTime, CalendarAgendaHeaderDetails>{};
    await tester.pumpWidget(
      listOf(
        store,
        now,
        headerBuilder: (context, details) {
          last[details.day] = details;
          return const SizedBox(height: 30.0);
        },
      ),
    );
    await tester.pump();

    expect(last.containsKey(tuesday), isTrue);
    expect(last[tuesday]?.count, isNull);
    expect(source.held, isNotEmpty, reason: "setup sanity: a read is held");

    for (final read in List.of(source.held)) {
      read.answer.complete(<CalendarEntry<String>>[]);
    }
    // Reads of further days stay held, so their loading rows keep
    // animating and the list never settles.
    await tester.pump();
    await tester.pump();
    expect(last[tuesday]?.count, 0);
  });

  testWidgets("AH3 the header gap lies between a header and its day's first "
      "row, and a day with no rows keeps none", (tester) async {
    final store = storeOf(tester, <CalendarEntry<String>>[tuesdayNote()]);
    final now = nowOf(tester);
    await tester.pumpWidget(listOf(store, now));
    await tester.pumpAndSettle();
    final card = find.byKey(entryCardKey("note-1"));
    final flush = tester.getRect(card).top - headerRect(tester, tuesday).bottom;
    expect(
      flush,
      lessThan(1.0),
      reason: "setup sanity: no gap by default, the card at its row's top",
    );

    await tester.pumpWidget(listOf(store, now, headerGap: 10.0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(card).top - headerRect(tester, tuesday).bottom,
      moreOrLessEquals(flush + 10.0),
    );
    expect(
      headerRect(tester, thursday).top,
      headerRect(tester, wednesday).bottom,
      reason: "Wednesday holds no rows, so no gap under its header",
    );
  });

  testWidgets("AH4 a reveal predicts the headers it scrolls past by the "
      "header extent given, and lands its day's header at the top", (
    tester,
  ) async {
    final store = storeOf(tester, <CalendarEntry<String>>[tuesdayNote()]);
    final now = nowOf(tester);
    final asked = <DateTime>[];
    Widget build(DateTime selectedDay) {
      return listOf(
        store,
        now,
        selectedDay: selectedDay,
        headerBuilder: (context, details) {
          return const SizedBox(height: 30.0);
        },
        headerExtentOf: (details) {
          asked.add(details.day);
          return 30.0;
        },
      );
    }

    await tester.pumpWidget(build(tuesday));
    await tester.pumpAndSettle();
    asked.clear();

    // Far enough that the reveal scrolls past headers the tree has not
    // laid out, near enough that the list scrolls rather than rebuilds.
    final target = CalendarDates.addDays(tuesday, 100);
    await tester.pumpWidget(build(target));
    await tester.pumpAndSettle();

    expect(asked, contains(CalendarDates.addDays(tuesday, 80)));
    expect(headerRect(tester, target).top, 0.0);
  });
}
