/// What the kit's series tests share: the weekly series `standup`, the
/// stylists it is booked on, the store that records the writes called on
/// it, the clock at noon on Wednesday 2026-12-02, and the host that pumps
/// a workspace over a store holding series, with the drag of a Week block
/// to a step of another day, and the host that opens an entry form.
library;

import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart'
    show GridKey, TimedGrid, blockKey, dayHeaderKey;
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart'
    show GridShape;
import 'package:widgets_extended/widgets_extended.dart';

import 'workspace_harness.dart';

/// A stylist an entry is booked on.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// The stylist `standup` is booked on.
const Stylist stylistA = Stylist("a");

/// The other stylist.
const Stylist stylistB = Stylist("b");

/// The colour of `standup`.
const Color standupColor = Color(0xFF3F6FB5);

/// Mondays alone, the week starting on Monday.
final CalendarWeekdaySet mondays = CalendarWeekdaySet.of(const <int>[0]);

/// The weekly series `standup`: Mondays from 2026-12-07, 09:00 to 10:00 on
/// the device clock, titled "Standup", its payload "Note", booked on
/// [stylistA].
final CalendarSeries<String> standup = CalendarSeries<String>(
  id: "standup",
  start: DateTime(2026, 12, 7, 9),
  end: DateTime(2026, 12, 7, 10),
  rule: CalendarWeeklyRecurrence(weekdays: mondays),
  title: "Standup",
  color: standupColor,
  payload: "Note",
  resources: <CalendarResource>{stylistA},
);

/// An in-memory store that adds to [calls] the name of each write member
/// called on it, as the call is made and before the store's own body runs,
/// so a call the store refuses is recorded too, and to [asks] each call of
/// its options query.
base class RecordingSeriesStore extends MemoryCalendarStore<String> {
  RecordingSeriesStore({super.entries, super.series, super.hours, super.zone});

  /// The write members called, in order.
  final List<String> calls = <String>[];

  /// Each `occurrenceEditOptions` or `occurrenceDeleteOptions` call, in
  /// order: the horizon of the rules it was asked with, and the length of
  /// [calls] when it was asked.
  final List<({int horizonDays, int callsBefore})> asks =
      <({int horizonDays, int callsBefore})>[];

  @override
  CalendarOccurrenceEditOptions? occurrenceEditOptions(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) {
    asks.add((horizonDays: rules.horizonDays, callsBefore: calls.length));
    return super.occurrenceEditOptions(edit, rules);
  }

  @override
  CalendarOccurrenceDeleteOptions? occurrenceDeleteOptions(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<String> rules,
  ) {
    asks.add((horizonDays: rules.horizonDays, callsBefore: calls.length));
    return super.occurrenceDeleteOptions(delete, rules);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    calls.add("create");
    return super.create(draft);
  }

  @override
  Future<CalendarEntry<String>> update(CalendarEntry<String> entry) {
    calls.add("update");
    return super.update(entry);
  }

  @override
  Future<CalendarEntry<String>> requestMove(CalendarEntry<String> requested) {
    calls.add("requestMove");
    return super.requestMove(requested);
  }

  @override
  Future<void> requestDelete(String id) {
    calls.add("requestDelete");
    return super.requestDelete(id);
  }

  @override
  Future<CalendarSeriesWrite<String>> createSeries(
    CalendarSeries<String> series,
    CalendarSeriesRules<String> rules,
  ) {
    calls.add("createSeries");
    return super.createSeries(series, rules);
  }

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) {
    calls.add("updateOccurrences");
    return super.updateOccurrences(edit, rules);
  }

  @override
  Future<CalendarSeriesWrite<String>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<String> rules,
  ) {
    calls.add("deleteOccurrences");
    return super.deleteOccurrences(delete, rules);
  }
}

/// A [RecordingSeriesStore] holding [standup] and [entries].
RecordingSeriesStore suchAStore({
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
}) {
  return RecordingSeriesStore(
    entries: entries,
    series: <CalendarSeries<String>>[standup],
  );
}

/// 12:00 on Wednesday 2026-12-02.
DateTime wednesdayNoonTime() {
  return DateTime(2026, 12, 2, 12);
}

/// The time at 12:00 on Wednesday 2026-12-02, its today that day.
CalendarNow wednesdayNoon() {
  return CalendarNow(time: wednesdayNoonTime(), today: DateTime(2026, 12, 2));
}

/// Pumps a workspace over [store] in a `MaterialApp`'s `Scaffold`, as
/// `pumpWorkspace` does, on a tall surface, showing [view] on Monday
/// 2026-12-14 in [workspaceSettings] or [settings], its clock [clock] and
/// its today [today], by default pinned at [wednesdayNoonTime] on
/// 2026-12-02, under the controller [controllerOf] gives with
/// [editPolicyOf], which it answers, offering a repeat where
/// [offersRepeat], its series writes checked over [seriesHorizonDays],
/// under [calendarTheme] and [kitTheme] where given.
Future<CalendarWorkspaceController<String>> pumpSeriesWorkspace(
  WidgetTester tester,
  CalendarStore<String> store, {
  DateTime Function() clock = wednesdayNoonTime,
  DateTime? today,
  CalendarViewKind view = CalendarViewKind.week,
  CalendarSettings? settings,
  CalendarEditPolicy<String> Function(CalendarSettings settings)? editPolicyOf,
  ValueChanged<CalendarMoveRequest<String>>? onMoveWarnings,
  bool offersRepeat = false,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  CalendarThemeData? calendarTheme,
  CalendarKitThemeData? kitTheme,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800.0, 2000.0);
  addTearDown(tester.view.reset);
  final controller = controllerOf(
    store,
    settings: settings,
    view: view,
    selectedDay: DateTime(2026, 12, 14),
    editPolicyOf: editPolicyOf,
  );
  await pumpWorkspace(
    tester,
    controller,
    clock: clock,
    today: today ?? DateTime(2026, 12, 2),
    onMoveWarnings: onMoveWarnings,
    offersRepeat: offersRepeat,
    seriesHorizonDays: seriesHorizonDays,
    calendarTheme: calendarTheme,
    kitTheme: kitTheme,
  );
  return controller;
}

/// The global rect of the Week grid's step starting at [minute] in [day]'s
/// column.
Rect weekStepRect(WidgetTester tester, DateTime day, int minute) {
  final grid = tester.widget<TimedGrid<String>>(find.byType(TimedGrid<String>));
  final board = tester.widget<Board<GridKey, GridShape<String>>>(
    find.byType(Board<GridKey, GridShape<String>>),
  );
  final viewport = tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
  final hours = grid.hours;
  final step = grid.snapMinutes ?? grid.slotMinutes;
  final firstStepRow =
      board.controller.rows.axis.trackCount -
      (hours.end - hours.start) ~/ step -
      1;
  final row = firstStepRow + (minute - hours.start) ~/ step;
  final header = tester.getCenter(find.byKey(dayHeaderKey(day)));
  for (var column = 1; column <= 7; column++) {
    final cell = viewport.rectOfCell(row, column);
    if (cell == null) {
      continue;
    }
    final rect = Rect.fromPoints(
      viewport.localToGlobal(cell.topLeft),
      viewport.localToGlobal(cell.bottomRight),
    );
    if (rect.left <= header.dx && header.dx < rect.right) {
      return rect;
    }
  }
  throw StateError("No column of the grid lies under $day's header");
}

/// Long-presses the Week block of [id]'s piece on [day] and drops it with
/// its top at the step of [toDay] starting at [toMinute], then pumps a
/// frame, or settles where [settle].
Future<void> dragBlock(
  WidgetTester tester,
  String id,
  DateTime day,
  DateTime toDay,
  int toMinute, {
  bool settle = true,
}) async {
  final from = tester.getRect(find.byKey(blockKey(id, day)));
  final step = weekStepRect(tester, toDay, toMinute);
  final gesture = await tester.startGesture(from.center);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  final to = from.center + (step.topLeft - from.topLeft) + const Offset(0, 2);
  await gesture.moveTo(Offset.lerp(from.center, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  await gesture.up();
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// What the opener the last [pumpFormOpener] opened completes with.
late Future<CalendarEntry<String>?> formOpened;

/// Pumps a new app on a tall surface whose button opens [open] at its
/// context, keeping what it completes with as [formOpened], and taps it.
/// [delegates] go to the app.
Future<void> pumpFormOpener(
  WidgetTester tester,
  Future<CalendarEntry<String>?> Function(BuildContext context) open, {
  List<LocalizationsDelegate<Object?>> delegates =
      const <LocalizationsDelegate<Object?>>[],
}) async {
  tester.view.physicalSize = const Size(800.0, 2400.0);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      localizationsDelegates: delegates,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                formOpened = open(context);
              },
              child: const Text("open"),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text("open"));
  await tester.pumpAndSettle();
}

/// An opener of the edit form of [id] over [store], with [delegate],
/// under [policy], its clock [now].
Future<CalendarEntry<String>?> Function(BuildContext context) editFormOf(
  CalendarStore<String> store,
  String id, {
  CalendarEditPolicy<String>? policy,
  ValueGetter<CalendarNow> now = wednesdayNoon,
  CalendarKitThemeData? theme,
  CalendarEntryFormDelegate<String> delegate = const NoteDelegate(),
}) {
  return (context) {
    return showCalendarEntryEditForm<String>(
      context,
      store: store,
      id: id,
      delegate: delegate,
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      policy: policy,
      now: now,
      theme: theme,
    );
  };
}

/// Moves the open form's start day to [day], keeping its times, as the
/// schedule editor reports a pick of its start date.
Future<void> moveStartDay(WidgetTester tester, DateTime day) async {
  final editor = tester.widget<CalendarScheduleEditor<String>>(
    find.byType(CalendarScheduleEditor<String>),
  );
  editor.onChanged(editor.check.schedule.withStartDay(day));
  await tester.pumpAndSettle();
}

/// Gives the open form's title [title].
Future<void> enterTitle(WidgetTester tester, String title) async {
  await tester.enterText(
    find.descendant(of: formFinder(), matching: find.byType(TextField)),
    title,
  );
  await tester.pump();
}

/// The open form's Save.
Finder saveButton() {
  return find.descendant(
    of: formFinder(),
    matching: find.widgetWithText(FilledButton, "Save"),
  );
}

/// Taps [finder] and settles.
Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the Agenda card menu of [id] and taps its Delete.
Future<void> openAgendaDelete(WidgetTester tester, String id) async {
  await tester.tap(cardMenuOf(id));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byWidgetPredicate((widget) {
        return widget is PopupMenuItem;
      }),
      matching: find.text("Delete"),
    ),
  );
  await tester.pumpAndSettle();
}

/// Taps [finder] inside a zone that collects what the tap leaves uncaught,
/// lets the app settle, and answers the collected errors.
Future<List<Object>> tapCollecting(WidgetTester tester, Finder finder) async {
  final uncaught = <Object>[];
  await runZonedGuarded(
    () async {
      await tester.tap(finder);
    },
    (error, stackTrace) {
      uncaught.add(error);
    },
  );
  await tester.pumpAndSettle();
  return uncaught;
}
