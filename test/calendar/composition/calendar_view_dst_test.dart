/// CalendarView's creates on the local zone's DST days: under a history
/// lock at the second 01:30 of the 25-hour day, Agenda's add, Month's long
/// press and a tap on Day's 01:30 row create from that occurrence; on that
/// day no create is offered over time an entry holds, though the entry is
/// drawn on other rows, a create drag runs to the entries around it in the
/// occurrence its times take, and Month's long press under an earlier lock
/// keeps to the hours; and on the 23-hour day Agenda's add after an entry
/// ending next to the skipped hour creates at the first slot the clock
/// reads, and Month's long press refuses a day where the clock skips the
/// start or the end of each slot of its hours.
library;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/history_lock_policy.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';
import 'package:widgets_extended/calendar/views/day_list.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart';

import '../../scheduling/dst_days.dart';

/// [day] at [hour] and [minute] by the wall clock.
DateTime at(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

CalendarEntry<String> entryOf(
  String id,
  DateTime start,
  DateTime end, {
  bool isAllDay = false,
}) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id,
    color: const Color(0xFF336699),
    payload: id,
    isAllDay: isAllDay,
  );
}

/// Pumps an editable calendar on [view] over [day] with [entries] in
/// [hours] and slots of [slotMinutes], its clock at [now], under the
/// history lock of earlier today where [lock] holds and the unrestricted
/// policy otherwise, combined with a [NoOverlapsPolicy] where
/// [allowsOverlaps] is false, and returns the ranges it reports for a
/// create. Each day a create is
/// refused on goes to [refusals]. Agenda's add buttons read "add" and
/// their minute.
Future<List<CalendarCreateRange>> pumpCalendar(
  WidgetTester tester, {
  required CalendarViewKind view,
  required DateTime day,
  required DateTime now,
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  bool lock = true,
  bool allowsOverlaps = true,
  CalendarDayHours hours = CalendarDayHours.allDay,
  int slotMinutes = CalendarDates.defaultSlotMinutes,
  List<DateTime>? refusals,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800.0, 1200.0);
  addTearDown(tester.view.reset);
  final store = MemoryCalendarStore<String>(entries: entries, hours: hours);
  addTearDown(store.dispose);
  final controller = CalendarController(view: view, selectedDay: day);
  addTearDown(controller.dispose);
  final creates = <CalendarCreateRange>[];
  await tester.pumpWidget(
    MaterialApp(
      home: CalendarView<String>(
        store: store,
        controller: controller,
        clock: () {
          return now;
        },
        editable: true,
        showsAgendaGapRows: true,
        editPolicy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          if (lock)
            const HistoryLockPolicy<String>(lockEarlierToday: true)
          else
            const UnrestrictedEditPolicy<String>(),
          if (!allowsOverlaps) const NoOverlapsPolicy<String>(),
        ]),
        slotMinutes: slotMinutes,
        onCreateRange: (details) async {
          creates.add(details.range);
        },
        onCreateRefused: refusals == null
            ? null
            : (refusal) {
                refusals.add(refusal.day);
              },
        addButtonBuilder: (context, details) {
          return GestureDetector(
            onTap: details.onPressed,
            child: Text("add ${details.startMinute}"),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return creates;
}

/// The add button of Agenda's gap on [day] from [start], the later of two
/// times that read it where [later].
Finder addIn(DateTime day, int start, {bool later = false}) {
  return find.descendant(
    of: find.byKey(dayListGapKey(day, start, later: later)),
    matching: find.textContaining("add "),
  );
}

/// The global rect of the Day grid's slot starting at [minute].
Rect slotRect(WidgetTester tester, int minute) {
  final grid = tester.widget<TimedGrid<String>>(find.byType(TimedGrid<String>));
  final board = tester.widget<Board<GridKey, GridShape<String>>>(
    find.byType(Board<GridKey, GridShape<String>>),
  );
  final firstSlotRow =
      board.controller.rows.axis.trackCount -
      grid.hours.slotCountOf(grid.slotMinutes) -
      1;
  final viewport = tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
  final rect = viewport.rectOfCell(
    firstSlotRow + (minute - grid.hours.start) ~/ grid.slotMinutes,
    1,
  )!;
  return viewport.localToGlobal(rect.topLeft) & rect.size;
}

/// Drags a create on the Day grid from its slot starting at [from] to its
/// slot starting at [to], by way of the point halfway, and releases it.
Future<void> dragSlots(WidgetTester tester, int from, int to) async {
  final start = slotRect(tester, from).center;
  final end = slotRect(tester, to).center;
  final gesture = await tester.startGesture(
    start,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveTo(Offset.lerp(start, end, 0.5)!);
  await tester.pump();
  await gesture.moveTo(end);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  group("on the 25-hour day", skip: longDaySkip, () {
    CalendarCreateRange secondSlot() {
      return CalendarCreateRange(
        start: secondHalfPastOne,
        end: secondHalfPastOne.add(const Duration(minutes: 15)),
      );
    }

    testWidgets("CV30 under the lock at the second 01:30, Agenda's add "
        "creates from the second 01:30", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.agenda,
        day: day,
        now: secondHalfPastOne,
      );
      await tester.tap(addIn(day, 0));
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[secondSlot()]);
    });

    testWidgets("CV31 under the lock at the second 01:30, Month's long press "
        "creates from the second 01:30", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.month,
        day: day,
        now: secondHalfPastOne,
      );
      await tester.longPress(find.byKey(monthStripKey(day)));
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[secondSlot()]);
    });

    testWidgets("CV49 under the lock at the second 01:10, in hours from 01:30 "
        "an entry holds to their end from the second 01:30, Month's long "
        "press creates at the second 01:30, inside the hours", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.month,
        day: day,
        now: secondHalfPastOne.subtract(const Duration(minutes: 20)),
        hours: CalendarDayHours(90, 10 * 60),
        entries: <CalendarEntry<String>>[
          entryOf("busy", secondHalfPastOne, at(day, 10)),
        ],
      );
      await tester.longPress(find.byKey(monthStripKey(day)));
      await tester.pumpAndSettle();
      // No slot of the hours from the lock is free, so the create takes the
      // first of them, over the entry.
      expect(creates, <CalendarCreateRange>[secondSlot()]);
    });

    testWidgets("CV32 under the lock at the second 01:30, a hold on Day's "
        "01:30 row creates from the second 01:30", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: secondHalfPastOne,
      );
      await tester.longPressAt(slotRect(tester, 90).center);
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[secondSlot()]);
    });

    /// An entry from the first 01:45 to 02:00, 75 minutes, drawn on the
    /// 01:45 row alone, which holds the whole of the second 01:00 to 02:00.
    CalendarEntry<String> across() {
      final day = longDayStart;
      return entryOf(
        "across",
        day.add(const Duration(minutes: 105)),
        day.add(const Duration(minutes: 180)),
      );
    }

    testWidgets("CV34 under the lock at the second 01:30, a hold on Day's "
        "01:30 row creates nothing where an entry from the first 01:45 to "
        "02:00 holds that time", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: secondHalfPastOne,
        entries: <CalendarEntry<String>>[across()],
        allowsOverlaps: false,
      );
      await tester.longPressAt(slotRect(tester, 90).center);
      await tester.pumpAndSettle();
      expect(creates, isEmpty);
    });

    testWidgets("CV35 under the lock at the second 01:30, Agenda offers no "
        "add before an entry from the first 01:45 to 02:00, and its add "
        "after it creates at 02:00", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.agenda,
        day: day,
        now: secondHalfPastOne,
        entries: <CalendarEntry<String>>[across()],
      );
      expect(addIn(day, 0), findsNothing);
      await tester.tap(addIn(day, 120));
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: day.add(const Duration(minutes: 180)),
          end: day.add(const Duration(minutes: 195)),
        ),
      ]);
    });

    /// An entry from 00:00 to the second 01:15, 135 minutes, drawn on the
    /// rows to 01:15, which holds the whole of the first 01:15 to 02:00.
    CalendarEntry<String> folds() {
      final day = longDayStart;
      return entryOf("folds", day, day.add(const Duration(minutes: 135)));
    }

    testWidgets("CV36 a hold on Day's 01:30 row creates nothing where an "
        "entry from 00:00 to the second 01:15 holds that time", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: at(day, 0, 30),
        entries: <CalendarEntry<String>>[folds()],
        lock: false,
        allowsOverlaps: false,
      );
      await tester.longPressAt(slotRect(tester, 90).center);
      await tester.pumpAndSettle();
      expect(creates, isEmpty);
    });

    testWidgets("CV37 Agenda's add after an entry from 00:00 to the second "
        "01:15 creates at the second 01:15, where that entry ends", (
      tester,
    ) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.agenda,
        day: day,
        now: at(day, 0, 30),
        entries: <CalendarEntry<String>>[folds()],
        lock: false,
      );
      final add = addIn(day, 75, later: true);
      expect(add, findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: day.add(const Duration(minutes: 135)),
          end: day.add(const Duration(minutes: 150)),
        ),
      ]);
    });

    testWidgets("CV38 a create dragged from Day's 02:00 row up to its 01:15 "
        "row, past an entry from 00:00 to the second 01:15, holds at 02:00", (
      tester,
    ) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: at(day, 0, 30),
        entries: <CalendarEntry<String>>[folds()],
        lock: false,
        allowsOverlaps: false,
      );
      await dragSlots(tester, 120, 75);
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: day.add(const Duration(minutes: 180)),
          end: day.add(const Duration(minutes: 195)),
        ),
      ]);
    });

    testWidgets("CV39 a create dragged from Day's 00:45 row down to its 01:45 "
        "row, before an entry from the second 01:00 to 01:30, reaches the "
        "first 01:45", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: at(day, 0, 30),
        entries: <CalendarEntry<String>>[
          entryOf(
            "later",
            day.add(const Duration(minutes: 120)),
            day.add(const Duration(minutes: 150)),
          ),
        ],
        lock: false,
        allowsOverlaps: false,
      );
      await dragSlots(tester, 45, 105);
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: day.add(const Duration(minutes: 45)),
          end: day.add(const Duration(minutes: 105)),
        ),
      ]);
    });

    testWidgets("CV40 under the lock at the second 01:00, a create dragged "
        "from Day's 01:30 row up to its 01:00 row, after an entry from 00:30 "
        "to the first 01:15, starts at the second 01:00", (tester) async {
      final day = longDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.day,
        day: day,
        now: day.add(const Duration(minutes: 120)),
        entries: <CalendarEntry<String>>[
          entryOf(
            "earlier",
            day.add(const Duration(minutes: 30)),
            day.add(const Duration(minutes: 75)),
          ),
        ],
      );
      await dragSlots(tester, 90, 60);
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: day.add(const Duration(minutes: 120)),
          end: day.add(const Duration(minutes: 165)),
        ),
      ]);
    });

    testWidgets("CV42 in Week under the lock of earlier today at the second "
        "01:30, an all-day entry on the next day dragged from the strip lands "
        "at the second 01:30 when released on the 01:30 row, and at the "
        "second 01:45 on the 01:45 row", (tester) async {
      final day = longDayStart;
      final next = CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(day) + 1,
      );
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800.0, 1200.0);
      addTearDown(tester.view.reset);
      for (final (locked, minute) in const <(bool, int)>[
        (false, 90),
        (false, 105),
        (true, 90),
        (true, 105),
      ]) {
        final bar = entryOf(
          "bar",
          next,
          CalendarDates.dateOfDayNumber(CalendarDates.dayNumber(next) + 1),
          isAllDay: true,
        );
        final store = MemoryCalendarStore<String>(
          entries: <CalendarEntry<String>>[bar],
        );
        addTearDown(store.dispose);
        final controller = CalendarController(
          view: CalendarViewKind.week,
          selectedDay: day,
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: CalendarView<String>(
              key: ValueKey<(bool, int)>((locked, minute)),
              store: store,
              controller: controller,
              // The 25-hour day is the week's first column, which
              // [slotRect] reads, and the next day its second.
              weekdays: CalendarWeekdaySet.all.startingOn(
                CalendarDates.weekdayColumn(day),
              ),
              clock: () {
                return secondHalfPastOne;
              },
              editable: true,
              editPolicy: locked
                  ? const HistoryLockPolicy<String>(lockEarlierToday: true)
                  : null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final from = tester.getCenter(find.byKey(allDayBarKey("bar")));
        final to = slotRect(tester, minute).center;
        final gesture = await tester.startGesture(from);
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
        await tester.pump();
        await gesture.moveTo(to);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        // Setup sanity, with no lock: the release lands on the row's first
        // occurrence, so the gesture reaches the row.
        final start = locked
            ? secondHalfPastOne.add(Duration(minutes: minute - 90))
            : day.add(Duration(minutes: minute));
        expect(
          store.storedEntry("bar"),
          bar.copyWith(
            start: start,
            end: start.add(const Duration(hours: 1)),
            isAllDay: false,
          ),
          reason: "locked: $locked, row $minute",
        );
      }
    });
  });

  group("on the 23-hour day", skip: shortDaySkip, () {
    testWidgets("CV33 after an entry ending at 01:45, Agenda's add creates "
        "at 03:00, the first slot whose start and end the clock reads", (
      tester,
    ) async {
      final day = shortDayStart;
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.agenda,
        day: day,
        now: at(day, 0, 10),
        entries: <CalendarEntry<String>>[
          entryOf("early", at(day, 0, 30), at(day, 1, 45)),
        ],
        lock: false,
      );
      expect(find.text("add 180"), findsOneWidget);
      await tester.tap(addIn(day, 105));
      await tester.pumpAndSettle();
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(start: at(day, 3), end: at(day, 3, 15)),
      ]);
    });

    testWidgets("CV48 in hours wholly inside the skipped hour, Month's long "
        "press creates nothing and reports the day refused", (tester) async {
      final day = shortDayStart;
      final refusals = <DateTime>[];
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.month,
        day: day,
        now: at(day, 0, 10),
        lock: false,
        hours: CalendarDayHours(
          easternSkippedHour * 60,
          (easternSkippedHour + 1) * 60,
        ),
        slotMinutes: 60,
        refusals: refusals,
      );
      await tester.longPress(find.byKey(monthStripKey(day)));
      await tester.pumpAndSettle();
      expect(creates, isEmpty);
      expect(refusals, <DateTime>[day]);
    });

    testWidgets("CV51 in 60-minute slots from 01:00 to 03:00, Month's long "
        "press creates at 01:00 the day before but refuses the 23-hour day, "
        "whose clock skips an end of each slot", (tester) async {
      final day = shortDayStart;
      final dayBefore = CalendarDates.addDays(day, -1);
      final refusals = <DateTime>[];
      final creates = await pumpCalendar(
        tester,
        view: CalendarViewKind.month,
        day: day,
        now: at(dayBefore, 0, 10),
        lock: false,
        hours: CalendarDayHours(
          (easternSkippedHour - 1) * 60,
          (easternSkippedHour + 1) * 60,
        ),
        slotMinutes: 60,
        refusals: refusals,
      );
      await tester.longPress(find.byKey(monthStripKey(dayBefore)));
      await tester.pumpAndSettle();
      // Setup sanity: the long press creates in these hours on a 24-hour day.
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(start: at(dayBefore, 1), end: at(dayBefore, 2)),
      ]);
      creates.clear();
      await tester.longPress(find.byKey(monthStripKey(day)));
      await tester.pumpAndSettle();
      expect(creates, isEmpty);
      expect(refusals, <DateTime>[day]);
    });
  });
}
