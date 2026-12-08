/// A calendar over an in-memory store holding a series: Week, Month and
/// Agenda show each occurrence on its day, a tap reports its entry with
/// its key, and a drag in Week moves that occurrence alone.
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart';
import 'package:widgets_extended/calendar/views/view_details.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../../scheduling/class_source.dart';
import '../../scheduling/zones.dart';

const Color blue = Color(0xFF2050A0);

/// The block of [id]'s piece on [day].
Finder blockFinder(String id, DateTime day) {
  return find.byKey(blockKey(id, day));
}

/// The grid row of the slot holding [minute] in the one timed grid shown.
int rowOf(int minute) {
  final grid =
      find.byType(TimedGrid<String>).evaluate().single.widget
          as TimedGrid<String>;
  final board =
      find.byType(Board<GridKey, GridShape<String>>).evaluate().single.widget
          as Board<GridKey, GridShape<String>>;
  final hours = grid.hours;
  final firstSlotRow =
      board.controller.rows.axis.trackCount -
      hours.slotCountOf(grid.slotMinutes) -
      1;
  return firstSlotRow + (minute - hours.start) ~/ grid.slotMinutes;
}

/// The global rect of the timed grid's slot holding [minute] in the
/// column [column], 1 for the week's first day.
Rect slotRect(WidgetTester tester, int column, int minute) {
  final viewport = tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
  final cell = viewport.rectOfCell(rowOf(minute), column)!;
  return Rect.fromPoints(
    viewport.localToGlobal(cell.topLeft),
    viewport.localToGlobal(cell.bottomRight),
  );
}

void main() {
  setUpAll(ensureZones);

  late tz.Location newYork;
  setUp(() {
    newYork = tz.getLocation("America/New_York");
  });

  /// [hour]:[minute] on [year]-[month]-[day] in New York.
  DateTime ny(int year, int month, int day, [int hour = 0, int minute = 0]) {
    return tz.TZDateTime(newYork, year, month, day, hour, minute);
  }

  /// Such a store: New York, holding `standup`, Mondays 09:00 to 10:00
  /// from 2026-12-07.
  MemoryCalendarStore<String> suchAStore() {
    return MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[
        CalendarSeries<String>(
          id: "standup",
          start: ny(2026, 12, 7, 9),
          end: ny(2026, 12, 7, 10),
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0]),
          ),
          zone: newYork,
          title: "Standup",
          color: blue,
          payload: "standup",
        ),
      ],
    );
  }

  /// Pumps a calendar of [view] over [store], selecting 2026-12-14, with
  /// each tap reported to [taps] and each move written through the store.
  Future<CalendarController> pumpCalendar(
    WidgetTester tester,
    MemoryCalendarStore<String> store,
    CalendarViewKind view,
    List<CalendarEntryTapDetails<String>> taps,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 2000.0);
    addTearDown(tester.view.reset);
    final controller = CalendarController(
      view: view,
      selectedDay: DateTime(2026, 12, 14),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: CalendarView<String>(
          store: store,
          controller: controller,
          clock: () {
            return ny(2026, 12, 6, 12);
          },
          today: DateTime(2026, 12, 6),
          editable: true,
          cardBuilder: (context, entry, details) {
            return Text("card ${entry.entry.id}");
          },
          cardExtentOf: (entry) {
            return 56.0;
          },
          onEntryTap: taps.add,
          onMoveRequest: (request) {
            return store.requestMove(request.requested);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets("SW1 Week, Month and Agenda show each occurrence on its day, "
      "a tap reports its entry with its key, and a drag in Week moves that "
      "occurrence alone", (tester) async {
    final store = suchAStore();
    final taps = <CalendarEntryTapDetails<String>>[];

    await pumpCalendar(tester, store, CalendarViewKind.week, taps);
    final monday = blockFinder("standup@2026-12-14", DateTime(2026, 12, 14));
    expect(monday, findsOneWidget);
    expect(
      blockFinder("standup@2026-12-15", DateTime(2026, 12, 15)),
      findsNothing,
    );
    await tester.tap(monday);
    await tester.pumpAndSettle();
    expect(taps, hasLength(1));
    expect(
      taps.single.entry.occurrenceKey,
      CalendarOccurrenceKey(seriesId: "standup", date: DateTime(2026, 12, 14)),
    );

    final from = tester.getRect(monday);
    final slot = slotRect(tester, 1, 11 * 60);
    final gesture = await tester.startGesture(from.center);
    await tester.pump(kLongPressTimeout + kPressTimeout);
    final to = from.center + (slot.topLeft - from.topLeft) + const Offset(0, 2);
    await gesture.moveTo(Offset.lerp(from.center, to, 0.5)!);
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    final moved = store.storedEntry("standup@2026-12-14")!;
    expect(moved.start.isAtSameMomentAs(ny(2026, 12, 14, 11)), isTrue);
    expect(moved.occurrenceKey?.date, DateTime(2026, 12, 14));
    expect(
      store
          .storedEntry("standup@2026-12-21")!
          .start
          .isAtSameMomentAs(ny(2026, 12, 21, 9)),
      isTrue,
    );
    expect(store.storedSeries("standup")!.changes.keys, <DateTime>[
      DateTime(2026, 12, 14),
    ]);

    await tester.pumpWidget(const SizedBox());
    await pumpCalendar(tester, store, CalendarViewKind.month, taps);
    for (final week in <DateTime>[
      DateTime(2026, 12, 7),
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 21),
    ]) {
      final id = "standup@${CalendarDates.isoDate(week)}";
      expect(
        find.byKey(monthChipKey(monthSegmentKey(id, week))),
        findsOneWidget,
        reason: id,
      );
    }

    await tester.pumpWidget(const SizedBox());
    await pumpCalendar(tester, store, CalendarViewKind.agenda, taps);
    expect(find.text("card standup@2026-12-14"), findsOneWidget);
  });

  test("SW2 the move request's and onMoveRequest's docs state that an "
      "occurrence's request carries its key and that the calendar's own "
      "write moves that occurrence alone, and the presentation rule states "
      "the default builders' repeat mark", () {
    final request = docOf(
      File("lib/calendar/views/move_request.dart").readAsStringSync(),
      "final class CalendarMoveRequest<T> {",
    );
    expect(request, contains("occurrenceKey"));
    expect(request, contains("moves that occurrence alone"));
    final onMoveRequest = docOf(
      File("lib/calendar/composition/calendar_view.dart").readAsStringSync(),
      "final Future<void> Function(CalendarMoveRequest<T> request)? "
      "onMoveRequest;",
    );
    expect(onMoveRequest, contains("occurrenceKey"));
    expect(onMoveRequest, contains("moves that occurrence alone"));
    final rule = File(
      ".claude/rules/calendar-presentation.md",
    ).readAsStringSync().replaceAll(RegExp(r"\s+"), " ");
    expect(rule, contains("`repeatIcon`"));
    expect(rule, contains("`CalendarLocalizations.repeatingEntryLabel`"));
  });

  testWidgets("SW3 in Week, the node a screen reader hears an occurrence's "
      "name on as repeating carries its block's move actions", (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCalendar(
      tester,
      suchAStore(),
      CalendarViewKind.week,
      <CalendarEntryTapDetails<String>>[],
    );
    // Setup sanity: the occurrence of 2026-12-14 shows as a block.
    expect(
      blockFinder("standup@2026-12-14", DateTime(2026, 12, 14)),
      findsOneWidget,
    );
    final heard = find.bySemanticsLabel(RegExp(r"^Standup, repeats"));
    expect(heard, findsOneWidget);
    expect(
      tester.getSemantics(heard).getSemanticsData().customSemanticsActionIds,
      isNotEmpty,
    );
    semantics.dispose();
  });
}
