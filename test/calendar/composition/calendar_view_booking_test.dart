/// The calendar's views under resources and booking rules: Week's moves,
/// resizes, crossings, create drags and slot presses, Agenda's add buttons,
/// Month's long press and `CalendarController.createOn`, each testing a
/// change by the resources it books, asking the policy's booking rules and
/// reporting their warnings, the availability rule among them reading the
/// availability a caching store reads from its data source.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/calendar/presentation/calendar_builders.dart';
import 'package:widgets_extended/calendar/presentation/calendar_localizations.dart';
import 'package:widgets_extended/calendar/views/create_details.dart';
import 'package:widgets_extended/calendar/views/day_list.dart'
    show dayListGapKey;
import 'package:widgets_extended/calendar/views/entry_split.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/move_request.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart';
import 'package:widgets_extended/scheduling/dates/calendar_availability.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/availability_rules.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/policy/slot_walk.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';

import '../../scheduling/policy/booking_doubles.dart';
import '../../scheduling/store/availability_source_doubles.dart'
    show HeldAvailabilitySource, salonAvailability, salonPolicy;
import '../edit_policies.dart';
import '../recording_errors.dart';
import '../view_doubles.dart';

final DateTime saturdayBefore = DateTime(2026, 4, 18);
final DateTime sunday = DateTime(2026, 4, 19);
final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);
final DateTime wednesday = DateTime(2026, 4, 22);
final DateTime thursday = DateTime(2026, 4, 23);
final DateTime friday = DateTime(2026, 4, 24);
final DateTime saturday = DateTime(2026, 4, 25);

/// [hour]:[minute] on [day].
DateTime at(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

/// A timed entry [id] from [start] to [end] booked on [resources], or an
/// all-day one where [isAllDay].
CalendarEntry<String> booked(
  String id,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources, {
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
    resources: resources,
  );
}

/// The resources of the tests' A and B.
final Set<CalendarResource> onA = <CalendarResource>{stylistA};
final Set<CalendarResource> onB = <CalendarResource>{stylistB};

/// The per-resource policy over stylists.
const NoResourceOverlapsPolicy<String, Stylist> perStylist =
    NoResourceOverlapsPolicy<String, Stylist>();

/// The buffer rule of 15 minutes between two bookings of a stylist.
CalendarBufferRule<String, Stylist> bufferRule() {
  return CalendarBufferRule<String, Stylist>(
    buffer: const Duration(minutes: 15),
  );
}

/// A store holding [entries] over [hours], disposed at the test's end.
MoveRecordingStore storeOf(
  List<CalendarEntry<String>> entries, {
  CalendarDayHours hours = CalendarDayHours.allDay,
}) {
  final store = MoveRecordingStore(entries: entries, hours: hours);
  addTearDown(store.dispose);
  return store;
}

/// An editable calendar on [view] over [day] and [store], in a view 800
/// wide and 2000 tall, whose clock reads [time] and marks Monday as today;
/// its policy is [policy]'s and its create resources [resources]', each of
/// which builds it again when set. It records each create it reports in
/// [creates] and each move or resize in [requests], which it writes to
/// [store] where [writes] and [answer] is null; where [answer] is given,
/// each request waits on it instead, so the grid holds the request until
/// it completes.
class BookingHost {
  BookingHost(
    this.store, {
    this.view = CalendarViewKind.week,
    DateTime? day,
    CalendarEditPolicy<String>? policy,
    Set<CalendarResource> createResources = const <CalendarResource>{},
    this.weekdays = CalendarWeekdaySet.all,
    this.slotMinutes = CalendarDates.defaultSlotMinutes,
    DateTime? time,
    this.writes = true,
    this.answer,
  }) : day = day ?? tuesday,
       time = time ?? at(monday, 6),
       policy = ValueNotifier<CalendarEditPolicy<String>?>(policy),
       resources = ValueNotifier<Set<CalendarResource>>(createResources);

  final CalendarStore<String> store;
  final CalendarViewKind view;
  final DateTime day;
  final CalendarWeekdaySet weekdays;
  final int slotMinutes;
  final bool writes;
  final Future<void>? answer;

  /// What the calendar's clock reads.
  DateTime time;

  final ValueNotifier<CalendarEditPolicy<String>?> policy;
  final ValueNotifier<Set<CalendarResource>> resources;

  final List<CalendarCreateDetails> creates = <CalendarCreateDetails>[];
  final List<CalendarCreateRefusal> refusals = <CalendarCreateRefusal>[];
  final List<CalendarMoveRequest<String>> requests =
      <CalendarMoveRequest<String>>[];
  final List<CalendarAddButtonDetails> adds = <CalendarAddButtonDetails>[];

  late final CalendarController controller = CalendarController(
    view: view,
    selectedDay: day,
  );

  /// The ranges of [creates].
  List<CalendarCreateRange> get ranges {
    return <CalendarCreateRange>[for (final details in creates) details.range];
  }

  Future<void> pump(WidgetTester tester, {bool settle = true}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 2000.0);
    addTearDown(tester.view.reset);
    addTearDown(controller.dispose);
    addTearDown(policy.dispose);
    addTearDown(resources.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[policy, resources]),
          builder: (context, child) {
            return CalendarView<String>(
              key: ObjectKey(this),
              store: store,
              controller: controller,
              clock: () {
                return time;
              },
              today: monday,
              editable: true,
              showsAgendaGapRows: true,
              editPolicy: policy.value,
              createResources: resources.value,
              weekdays: weekdays,
              slotMinutes: slotMinutes,
              cardBuilder: (context, entry, details) {
                return Text("card ${entry.entry.id}");
              },
              cardExtentOf: (entry) {
                return 56.0;
              },
              addButtonBuilder: (context, details) {
                adds.add(details);
                return GestureDetector(
                  onTap: details.onPressed,
                  child: Text("add ${details.startMinute}"),
                );
              },
              onCreateRange: (details) async {
                creates.add(details);
              },
              onCreateRefused: refusals.add,
              onMoveRequest: (request) {
                requests.add(request);
                final held = answer;
                if (held != null) {
                  return held;
                }
                if (!writes) {
                  return Future<void>.value();
                }
                return store.requestMove(request.requested);
              },
            );
          },
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }
}

/// The block of [id]'s piece on [day].
Finder blockFinder(String id, DateTime day) {
  return find.byKey(blockKey(id, day));
}

/// The all-day strip's bar of [id].
Finder barFinder(String id) {
  return find.byKey(allDayBarKey(id));
}

/// The one timed grid's viewport.
RenderBoardViewport<GridKey> gridViewport(WidgetTester tester) {
  return tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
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

/// The grid column of [day] in a week shown from [first], Monday by
/// default.
int colOf(DateTime day, [DateTime? first]) {
  return 1 +
      CalendarDates.dayNumber(day) -
      CalendarDates.dayNumber(first ?? monday);
}

/// The global rect of the grid's slot holding [minute] in [day]'s column,
/// in a week shown from [first].
Rect slotRect(
  WidgetTester tester,
  DateTime day,
  int minute, [
  DateTime? first,
]) {
  final viewport = gridViewport(tester);
  final cell = viewport.rectOfCell(rowOf(minute), colOf(day, first))!;
  return Rect.fromPoints(
    viewport.localToGlobal(cell.topLeft),
    viewport.localToGlobal(cell.bottomRight),
  );
}

/// Long-presses [at], lifting the block or bar there, and returns the
/// gesture.
Future<TestGesture> lift(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  return gesture;
}

/// Lifts what lies at [from] and moves the pointer to [to] in two steps,
/// a frame after each; returns the gesture still held.
Future<TestGesture> liftTo(WidgetTester tester, Offset from, Offset to) async {
  final gesture = await lift(tester, from);
  await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  return gesture;
}

/// Lifts the block [finder] finds and moves the pointer, in two steps a
/// frame apart, by as much as puts the block's top 2 px inside [slot];
/// returns the gesture still held.
Future<TestGesture> liftOnto(WidgetTester tester, Finder finder, Rect slot) {
  final from = tester.getRect(finder);
  return liftTo(
    tester,
    from.center,
    from.center + (slot.topLeft - from.topLeft) + const Offset(0.0, 2.0),
  );
}

/// [liftOnto], let go and settled.
Future<void> moveOnto(WidgetTester tester, Finder finder, Rect slot) async {
  final gesture = await liftOnto(tester, finder, slot);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Selects the block [finder] finds with a long press let go in place.
Future<void> select(WidgetTester tester, Finder finder) async {
  final gesture = await lift(tester, tester.getCenter(finder));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Selects the block [finder] finds and drags its end handle to [to] in
/// two steps a frame apart; returns the gesture still held.
Future<TestGesture> holdEndAt(
  WidgetTester tester,
  Finder finder,
  Offset to,
) async {
  await select(tester, finder);
  final block = tester.getRect(finder);
  final from = Offset(block.center.dx, block.bottom - 2.0);
  final gesture = await tester.startGesture(from);
  await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  return gesture;
}

/// A mouse press at the first of [points] moved through the others, a
/// frame after each; returns the gesture still held.
Future<TestGesture> rangeThrough(
  WidgetTester tester,
  List<Offset> points,
) async {
  final gesture = await tester.startGesture(
    points.first,
    kind: PointerDeviceKind.mouse,
  );
  for (final point in points.skip(1)) {
    await gesture.moveTo(point);
    await tester.pump();
  }
  return gesture;
}

/// [rangeThrough], let go and settled.
Future<void> createThrough(WidgetTester tester, List<Offset> points) async {
  final gesture = await rangeThrough(tester, points);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// The free top 2 px of the slot holding [minute] on [day], where a press
/// lies over no block that starts later in the slot.
Offset slotTop(
  WidgetTester tester,
  DateTime day,
  int minute, [
  DateTime? first,
]) {
  final slot = slotRect(tester, day, minute, first);
  return Offset(slot.center.dx, slot.top + 2.0);
}

/// Long-presses [at] and settles.
Future<void> pressSlot(WidgetTester tester, Offset at) async {
  await tester.longPressAt(at);
  await tester.pumpAndSettle();
}

/// Whether [a] and [b] lie within 1 px of each other on every edge.
bool near(Rect a, Rect b) {
  return (a.left - b.left).abs() <= 1.0 &&
      (a.top - b.top).abs() <= 1.0 &&
      (a.right - b.right).abs() <= 1.0 &&
      (a.bottom - b.bottom).abs() <= 1.0;
}

/// A [WeeklyHoursCap] that records each entry it visits with the id of
/// the entry whose change it was asked about, null for a create, in
/// [visits]. Compared by identity.
final class AttributingCap extends CalendarBookingRule<String> {
  AttributingCap();

  final WeeklyHoursCap cap = WeeklyHoursCap();

  final List<({String? changed, CalendarEntry<String> visited})> visits =
      <({String? changed, CalendarEntry<String> visited})>[];

  /// The entries visited in asks about the change of [id].
  List<CalendarEntry<String>> visitedFor(String id) {
    return <CalendarEntry<String>>[
      for (final visit in visits)
        if (visit.changed == id) visit.visited,
    ];
  }

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return cap.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    final from = cap.visited.length;
    final answer = cap.answerOf(ask, booked);
    for (final entry in cap.visited.skip(from)) {
      visits.add((changed: ask.candidate.entry?.id, visited: entry));
    }
    return answer;
  }
}

/// Whether the gap row of [day] from [minute] shows an add button.
bool offersAdd(DateTime day, int minute) {
  return find
      .descendant(
        of: find.byKey(dayListGapKey(day, minute)),
        matching: find.textContaining("add "),
      )
      .evaluate()
      .isNotEmpty;
}

/// The add button of the gap row of [day] from [gap] that creates at
/// [minute].
Finder addIn(DateTime day, int gap, int minute) {
  return find.descendant(
    of: find.byKey(dayListGapKey(day, gap)),
    matching: find.text("add $minute"),
  );
}

/// The last add button [host] built on [day] at [minute].
CalendarAddButtonDetails addOf(BookingHost host, DateTime day, int minute) {
  return host.adds.lastWhere((details) {
    return CalendarDates.dayNumber(details.day) ==
            CalendarDates.dayNumber(day) &&
        details.startMinute == minute;
  });
}

/// Answers each read [source] holds that [answered] has not, with the
/// entries of [entries] that have a part in its days, and pumps a frame.
Future<void> answerReads(
  WidgetTester tester,
  HeldReads source,
  List<CalendarEntry<String>> entries,
  Set<int> answered,
) async {
  for (final (index, read) in source.held.indexed) {
    if (!answered.add(index)) {
      continue;
    }
    final first = CalendarDates.dayNumber(read.first);
    final last = CalendarDates.dayNumber(read.last);
    read.answer.complete(<CalendarEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= last &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= first)
          entry,
    ]);
  }
  await tester.pump();
}

/// Whether a read [source] holds covers [day].
bool readsDay(HeldReads source, DateTime day) {
  final number = CalendarDates.dayNumber(day);
  return source.held.any((read) {
    return CalendarDates.dayNumber(read.first) <= number &&
        CalendarDates.dayNumber(read.last) >= number;
  });
}

/// The scale data: entry (r, k), for r from 0 to 199 and k from 0 to 49,
/// booked on the stylist of id r, one hour on day (7r + k) mod 60 from
/// 2026-04-20, from (8 + r mod 10):00.
List<CalendarEntry<String>> scaleEntries() {
  return <CalendarEntry<String>>[
    for (var r = 0; r < 200; r++)
      for (var k = 0; k < 50; k++)
        booked(
          "$r-$k",
          DateTime(2026, 4, 20 + (7 * r + k) % 60, 8 + r % 10),
          DateTime(2026, 4, 20 + (7 * r + k) % 60, 9 + r % 10),
          <CalendarResource>{Stylist("$r")},
        ),
  ];
}

/// The scale data's policy: stylists exclusive, with a buffer of 15
/// minutes between two bookings of one.
CalendarEditPolicy<String> scalePolicy() {
  return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
    perStylist,
    bufferRule(),
  ]);
}

/// The stylist of id 0.
const Stylist resourceZero = Stylist("0");

/// Resource 0's entries of [entries] with a part in a civil day from
/// [start]'s to the last of [start] to [end].
int zeroEntriesOn(
  List<CalendarEntry<String>> entries,
  DateTime start,
  DateTime end,
) {
  final first = CalendarDates.dayNumber(start);
  final last = CalendarDates.lastDayNumberOf(start, end);
  return entries.where((entry) {
    return entry.resources.contains(resourceZero) &&
        CalendarDates.dayNumber(entry.start) <= last &&
        CalendarDates.lastDayNumberOf(entry.start, entry.end) >= first;
  }).length;
}

/// The debug counts the booking tests read, as differences.
typedef Counts = ({
  int gates,
  int visits,
  int queries,
  int candidates,
  int changes,
});

/// The debug counts now.
Counts countsNow() {
  return (
    gates: debugDropGateCount,
    visits: debugBookedEntryVisitCount,
    queries: debugOverlapQueryCount,
    candidates: debugOverlapCandidateCount,
    changes: debugCalendarChangeCount,
  );
}

/// How far each count moved from [before] to now.
Counts countsSince(Counts before) {
  final now = countsNow();
  return (
    gates: now.gates - before.gates,
    visits: now.visits - before.visits,
    queries: now.queries - before.queries,
    candidates: now.candidates - before.candidates,
    changes: now.changes - before.changes,
  );
}

/// Moves [gesture] to [to] and pumps a frame, returning how far the debug
/// counts moved.
Future<Counts> countedMove(
  WidgetTester tester,
  TestGesture gesture,
  Offset to,
) async {
  final before = countsNow();
  await gesture.moveTo(to);
  await tester.pump();
  return countsSince(before);
}

/// The pointer offset that puts the top 2 px of the block [finder] finds
/// inside [slot] when it is lifted at its centre.
Offset ontoOffset(WidgetTester tester, Finder finder, Rect slot) {
  final from = tester.getRect(finder);
  return from.center + (slot.topLeft - from.topLeft) + const Offset(0.0, 2.0);
}

/// A rule that refuses every change asked about before 07:00 of the day
/// its time [CalendarNow.time] lies on, its range the candidate's own
/// times.
final class ClosedBeforeSeven extends CalendarBookingRule<String> {
  const ClosedBeforeSeven();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    if (ask.now.time.hour < 7) {
      return const CalendarBookingAnswer(
        refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }
}

/// A store that records each visitor its booked read is handed, in
/// [visitors], before it reads.
final class VisitorRecordingStore extends MoveRecordingStore {
  VisitorRecordingStore({super.entries});

  final List<bool Function(CalendarEntry<String> entry)> visitors =
      <bool Function(CalendarEntry<String> entry)>[];

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    visitors.add(visit);
    return super.visitBooked(resources, start, end, visit);
  }
}

/// Moves [host]'s clock to [time] and lets the calendar's minute timer
/// run, and the frame it schedules.
Future<void> tickTo(
  WidgetTester tester,
  BookingHost host,
  DateTime time,
) async {
  host.time = time;
  await tester.pump(const Duration(minutes: 1));
  await tester.pump();
}

/// Whether the timed grid's background marks a range of slots, which it
/// edges with a stroke.
bool marksRange(WidgetTester tester) {
  final viewport = gridViewport(tester);
  final canvas = RecordingCanvas();
  viewport.background!.paint(canvas, viewport);
  return canvas.rects.any((record) {
    return record.paint.style == PaintingStyle.stroke;
  });
}

/// A canvas that records the rects drawn on it with their paints. Every
/// other call is ignored.
class RecordingCanvas implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add((rect: rect, paint: paint));
  }

  @override
  void save() {}

  @override
  void restore() {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return null;
  }
}

/// The custom semantics action ids of the nearest node at or above the
/// node of [finder] that holds any, or none where no node does.
List<int> nearestActions(WidgetTester tester, Finder finder) {
  SemanticsNode? node = tester.getSemantics(finder);
  while (node != null) {
    final ids = node.getSemanticsData().customSemanticsActionIds;
    if (ids != null && ids.isNotEmpty) {
      return ids;
    }
    node = node.parent;
  }
  return const <int>[];
}

/// The id of the board's move action of [label].
int moveActionId(String label) {
  return CustomSemanticsAction.getIdentifier(
    CustomSemanticsAction(label: label),
  );
}

/// The weekdays of a week starting on Sunday.
final CalendarWeekdaySet fromSunday = CalendarWeekdaySet.of(const <int>[
  0,
  1,
  2,
  3,
  4,
  5,
  6,
], firstColumn: 6);

/// A caching store over [source] with [readAhead], disposed at the test's
/// end.
CachingCalendarStore<String> cachingOver(HeldReads source, int readAhead) {
  final store = CachingCalendarStore<String>(
    dataSource: source,
    readAhead: readAhead,
  );
  addTearDown(store.dispose);
  return store;
}

/// Pumps [host] over a caching store on [source], answers the reads its
/// first frames send with [entries], and settles.
Future<void> pumpAnswered(
  WidgetTester tester,
  BookingHost host,
  HeldReads source,
  List<CalendarEntry<String>> entries,
  Set<int> answered,
) async {
  await host.pump(tester, settle: false);
  await tester.pump();
  await answerReads(tester, source, entries, answered);
  await tester.pumpAndSettle();
}

/// The entries of [entries] booked on A with a part in a day from
/// [first] to [last].
int zeroOf(List<CalendarEntry<String>> entries, DateTime first, DateTime last) {
  final from = CalendarDates.dayNumber(first);
  final to = CalendarDates.dayNumber(last);
  return entries.where((entry) {
    return entry.resources.contains(stylistA) &&
        CalendarDates.dayNumber(entry.start) <= to &&
        CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from;
  }).length;
}

/// What the grid's landing label says during a drag, or null where none
/// shows.
String? landingText(WidgetTester tester) {
  final label = find.descendant(
    of: find.byKey(landingLabelKey),
    matching: find.byType(Text),
  );
  if (label.evaluate().isEmpty) {
    return null;
  }
  return tester.widget<Text>(label).data;
}

/// The landing label's text for a crossing whose landing is refused.
final String noLanding = const DefaultCalendarLocalizations().noLanding;

/// The range from [start] to [end].
CalendarCreateRange rangeOf(DateTime start, DateTime end) {
  return CalendarCreateRange(start: start, end: end);
}

/// The per-resource policy with the availability rule of A, available
/// Monday to Friday from 09:00 to 17:00.
CalendarEditPolicy<String> availableA() {
  return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
    perStylist,
    CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
          ),
        ),
      },
    ),
  ]);
}

/// The per-resource policy with the window rule of A's notice of 24 hours
/// and B's of 2, each with [horizonDays].
CalendarEditPolicy<String> windowed(int? horizonDays) {
  return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
    perStylist,
    CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{
        stylistA: CalendarBookingWindow(
          notice: const Duration(hours: 24),
          horizonDays: horizonDays,
        ),
        stylistB: CalendarBookingWindow(
          notice: const Duration(hours: 2),
          horizonDays: horizonDays,
        ),
      },
    ),
  ]);
}

/// A caching store on a [HeldAvailabilitySource] that answers each call
/// within it, with those of [entries] that have a part in the asked days
/// and with [salonAvailability], its source announcing changes on
/// [changes].
final class SalonRig {
  SalonRig(List<CalendarEntry<String>> entries) {
    source
      ..answersNow = true
      ..entriesOf = (first, last) {
        final from = CalendarDates.dayNumber(first);
        final to = CalendarDates.dayNumber(last);
        return <CalendarEntry<String>>[
          for (final entry in entries)
            if (CalendarDates.dayNumber(entry.start) <= to &&
                CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
              entry,
        ];
      };
    store = CachingCalendarStore<String>(
      dataSource: source,
      changes: changes.stream,
    );
    addTearDown(store.dispose);
    addTearDown(changes.close);
  }

  final HeldAvailabilitySource source = HeldAvailabilitySource();

  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>(sync: true);

  late final CachingCalendarStore<String> store;

  /// Gives A's hours [dated] as their exceptions at the source and
  /// announces the change of [day]'s availability.
  void announceA(DateTime day, List<CalendarDatedHours> dated) {
    source.availabilityOf = (first, last) {
      return salonAvailability(dated: dated);
    };
    changes.add(CalendarAvailabilityDaysChanged<String>(day, day));
  }
}

void main() {
  testWidgets("RV1 under the per-resource policy a block on B dragged onto "
      "an A block's time lands there, and one on A does not", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("A1", at(tuesday, 10), at(tuesday, 11), onA),
      booked("B1", at(monday, 10), at(monday, 11), onB),
      booked("A2", at(monday, 14), at(monday, 15), onA),
    ]);
    final host = BookingHost(store, policy: perStylist);
    await host.pump(tester);
    await moveOnto(
      tester,
      blockFinder("B1", monday),
      slotRect(tester, tuesday, 10 * 60),
    );
    expect(
      store.storedEntry("B1"),
      booked("B1", at(tuesday, 10), at(tuesday, 11), onB),
    );
    await moveOnto(
      tester,
      blockFinder("A2", monday),
      slotRect(tester, tuesday, 10 * 60),
    );
    final a2 = store.storedEntry("A2")!;
    // Setup sanity: the drop asked about A2 and requested a move, which
    // the drop's fit slid off A1's time.
    expect(
      store.moves.map((entry) {
        return entry.id;
      }),
      contains("A2"),
    );
    expect(
      NoOverlapsPolicy.entriesShareTime(a2, store.storedEntry("A1")!),
      isFalse,
    );
  });

  testWidgets("RV2 under the per-resource policy an A block's end dragged "
      "past a B block and over an A block passes the B block and stops at "
      "the A block", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("R", at(wednesday, 8), at(wednesday, 9), onA),
      booked("S", at(wednesday, 9, 30), at(wednesday, 10, 30), onB),
      booked("T", at(wednesday, 11), at(wednesday, 12), onA),
    ]);
    final host = BookingHost(store, policy: perStylist);
    await host.pump(tester);
    final to = slotRect(tester, wednesday, 11 * 60 + 30);
    final gesture = await holdEndAt(
      tester,
      blockFinder("R", wednesday),
      Offset(to.center.dx, to.bottom - 2.0),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      store.storedEntry("R"),
      booked("R", at(wednesday, 8), at(wednesday, 11), onA),
    );
  });

  testWidgets("RV3 a create drag and a slot press over an A block start a "
      "create where createResources is {B}, booking B, and not where it is "
      "{A}, where the press reports the policy's refusal", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("T", at(thursday, 10, 10), at(thursday, 11), onA),
    ]);
    final host = BookingHost(store, policy: perStylist, createResources: onB);
    await host.pump(tester);
    final drag = <Offset>[
      slotRect(tester, thursday, 9 * 60).center,
      slotRect(tester, thursday, 10 * 60 + 15).center,
      slotRect(tester, thursday, 11 * 60 + 30).center,
    ];
    final press = slotTop(tester, thursday, 10 * 60);
    // Setup sanity: the press lies above T's block, over no item.
    expect(press.dy, lessThan(tester.getRect(blockFinder("T", thursday)).top));
    await createThrough(tester, drag);
    await pressSlot(tester, press);
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(thursday, 9), at(thursday, 11, 45)),
      rangeOf(at(thursday, 10), at(thursday, 10, 15)),
    ]);
    for (final details in host.creates) {
      expect(details.resources, onB);
    }
    expect(host.refusals, isEmpty);
    host.creates.clear();
    host.resources.value = onA;
    await tester.pumpAndSettle();
    await createThrough(tester, drag);
    await pressSlot(tester, press);
    // The drag holds short of T, and the press starts nothing.
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(thursday, 9), at(thursday, 10)),
    ]);
    expect(host.creates.single.resources, onA);
    final refusal = host.refusals.single;
    expect(refusal.day, thursday);
    expect(refusal.range, rangeOf(at(thursday, 10), at(thursday, 10, 15)));
    expect(refusal.problems, <Matcher>[
      isA<CalendarScheduleOverlapRefused>().having(
        (problem) {
          return problem.other.id;
        },
        "other",
        "T",
      ),
    ]);
  });

  testWidgets("RV4 under WeeklyHoursCap a move bringing A's week past 40 "
      "hours does not land, B's within its cap does, and each entry the rule "
      "records is booked on the moved block's resources with a part in its "
      "week", (tester) async {
    final cap = AttributingCap();
    final store = storeOf(<CalendarEntry<String>>[
      for (final (index, day) in <DateTime>[
        monday,
        tuesday,
        wednesday,
      ].indexed) ...<CalendarEntry<String>>[
        booked("A$index", at(day, 6), at(day, 16), onA),
        booked("B$index", at(day, 6), at(day, 16), onB),
      ],
      booked("A3", at(thursday, 6), at(thursday, 15), onA),
      booked("B3", at(thursday, 6), at(thursday, 14), onB),
      booked("AM", at(friday, 8), at(friday, 10), onA),
      booked("BM", at(saturday, 8), at(saturday, 10), onB),
    ]);
    final host = BookingHost(store, policy: cap);
    await host.pump(tester);
    final weekStart = CalendarDates.dayNumber(monday);
    final weekEnd = weekStart + 6;
    bool inWeek(CalendarEntry<String> entry) {
      return CalendarDates.dayNumber(entry.start) <= weekEnd &&
          CalendarDates.lastDayNumberOf(entry.start, entry.end) >= weekStart;
    }

    final before = tester.getRect(blockFinder("AM", friday));
    await moveOnto(
      tester,
      blockFinder("AM", friday),
      slotRect(tester, friday, 12 * 60),
    );
    // 39 hours of A's other entries and AM's 2 make 41.
    expect(store.moves, isEmpty);
    expect(near(tester.getRect(blockFinder("AM", friday)), before), isTrue);
    final ofA = cap.visitedFor("AM");
    expect(ofA, isNotEmpty);
    for (final entry in ofA) {
      expect(entry.resources, contains(stylistA), reason: entry.id);
      expect(entry.id, isNot("AM"));
      expect(inWeek(entry), isTrue, reason: entry.id);
    }
    await moveOnto(
      tester,
      blockFinder("BM", saturday),
      slotRect(tester, saturday, 12 * 60),
    );
    // 38 hours of B's other entries and BM's 2 make 40.
    expect(
      store.storedEntry("BM"),
      booked("BM", at(saturday, 12), at(saturday, 14), onB),
    );
    final ofB = cap.visitedFor("BM");
    expect(ofB, isNotEmpty);
    for (final entry in ofB) {
      expect(entry.resources, contains(stylistB), reason: entry.id);
      expect(entry.id, isNot("BM"));
      expect(inWeek(entry), isTrue, reason: entry.id);
    }
  });

  testWidgets("RV5 under the buffer rule alone an A block moved to end 10 "
      "minutes before A's next block, or to start 10 minutes after A's "
      "last, requests nothing and goes back, also where a B block shares "
      "the time; 15 minutes clear it lands; a B block moved to each of "
      "those times lands", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("M", at(monday, 8), at(monday, 9), onA),
      booked("N", at(wednesday, 11, 10), at(wednesday, 12), onA),
      booked("L", at(wednesday, 13), at(wednesday, 13, 50), onA),
      booked("X", at(wednesday, 10), at(wednesday, 11), onB),
      booked("Y", at(monday, 12), at(monday, 13), onB),
      booked("N2", at(thursday, 11, 15), at(thursday, 12), onA),
    ]);
    final host = BookingHost(store, policy: bufferRule());
    await host.pump(tester);
    final before = tester.getRect(blockFinder("M", monday));
    for (final minute in const <int>[10 * 60, 14 * 60]) {
      await moveOnto(
        tester,
        blockFinder("M", monday),
        slotRect(tester, wednesday, minute),
      );
      expect(store.moves, isEmpty, reason: "$minute");
      expect(host.requests, isEmpty, reason: "$minute");
      expect(
        near(tester.getRect(blockFinder("M", monday)), before),
        isTrue,
        reason: "$minute",
      );
    }
    await moveOnto(
      tester,
      blockFinder("M", monday),
      slotRect(tester, thursday, 10 * 60),
    );
    expect(
      store.storedEntry("M"),
      booked("M", at(thursday, 10), at(thursday, 11), onA),
    );
    await moveOnto(
      tester,
      blockFinder("X", wednesday),
      slotRect(tester, wednesday, 14 * 60),
    );
    expect(
      store.storedEntry("X"),
      booked("X", at(wednesday, 14), at(wednesday, 15), onB),
    );
    await moveOnto(
      tester,
      blockFinder("Y", monday),
      slotRect(tester, wednesday, 10 * 60),
    );
    expect(
      store.storedEntry("Y"),
      booked("Y", at(wednesday, 10), at(wednesday, 11), onB),
    );
  });

  testWidgets("RV6 under CalendarCapacityRule of 2 alone a create drag "
      "booking a room over one of its bookings starts its create, over two "
      "holds short of them, and booking another room over the two starts "
      "its create", (tester) async {
    const room = Room("1");
    const other = Room("2");
    final store = storeOf(<CalendarEntry<String>>[
      booked("K1", at(thursday, 10), at(thursday, 11), {room}),
      booked("K2", at(friday, 10), at(friday, 11), {room}),
      booked("K3", at(friday, 10), at(friday, 11), {room}),
    ]);
    final host = BookingHost(
      store,
      policy: CalendarCapacityRule<String, Room>(capacity: 2),
      createResources: <CalendarResource>{room},
    );
    await host.pump(tester);
    List<Offset> dragOn(DateTime day) {
      return <Offset>[
        slotRect(tester, day, 9 * 60).center,
        slotRect(tester, day, 9 * 60 + 45).center,
        slotRect(tester, day, 11 * 60 + 30).center,
      ];
    }

    await createThrough(tester, dragOn(thursday));
    await createThrough(tester, dragOn(friday));
    host.resources.value = <CalendarResource>{other};
    await tester.pumpAndSettle();
    await createThrough(tester, dragOn(friday));
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(thursday, 9), at(thursday, 11, 45)),
      rangeOf(at(friday, 9), at(friday, 10)),
      rangeOf(at(friday, 9), at(friday, 11, 45)),
    ]);
  });

  testWidgets("RV7 under WarnsAtNine a move to 09:00 lands and its request "
      "carries Overtime, and a create drag from 09:00 reports Overtime", (
    tester,
  ) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("M", at(monday, 12), at(monday, 13), onA),
    ]);
    final host = BookingHost(store, policy: WarnsAtNine());
    await host.pump(tester);
    await moveOnto(
      tester,
      blockFinder("M", monday),
      slotRect(tester, tuesday, 9 * 60),
    );
    expect(
      store.storedEntry("M"),
      booked("M", at(tuesday, 9), at(tuesday, 10), onA),
    );
    expect(host.requests.single.warnings, const <CalendarScheduleWarning>[
      Overtime(),
    ]);
    await createThrough(tester, <Offset>[
      slotRect(tester, wednesday, 9 * 60).center,
      slotRect(tester, wednesday, 9 * 60 + 30).center,
      slotRect(tester, wednesday, 10 * 60).center,
    ]);
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(wednesday, 9), at(wednesday, 10, 15)),
    ]);
    expect(host.creates.single.warnings, const <CalendarScheduleWarning>[
      Overtime(),
    ]);
  });

  group("RV8 the one-shot creates and Agenda's adds book createResources", () {
    testWidgets("under the per-resource policy with createResources {A}, "
        "Month's long press and createOn on a day whose first slots a B "
        "entry holds, an A entry the first of them, report the first slot "
        "free of A's entries, booking A", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("B1", at(wednesday, 0), at(wednesday, 2), onB),
        booked("A1", at(wednesday, 0), at(wednesday, 0, 15), onA),
      ]);
      final host = BookingHost(
        store,
        view: CalendarViewKind.month,
        policy: perStylist,
        createResources: onA,
      );
      await host.pump(tester);
      await tester.longPress(find.byKey(monthStripKey(wednesday)));
      await tester.pumpAndSettle();
      await host.controller.createOn(wednesday, globalRect: Rect.zero);
      await tester.pumpAndSettle();
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(wednesday, 0, 15), at(wednesday, 0, 30)),
        rangeOf(at(wednesday, 0, 15), at(wednesday, 0, 30)),
      ]);
      for (final details in host.creates) {
        expect(details.resources, onA);
      }
    });

    testWidgets("Agenda's add books A, reports WarnsAtNine's warning, under "
        "the buffer rule takes the first slot 15 minutes clear of an A "
        "entry before the gap, and with createResources {B} the gap's first "
        "slot", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("E", at(wednesday, 8), at(wednesday, 9), onB),
        booked("A3", at(thursday, 8), at(thursday, 9), onA),
      ]);
      final host = BookingHost(
        store,
        view: CalendarViewKind.agenda,
        day: monday,
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          WarnsAtNine(),
        ]),
        createResources: onA,
      );
      await host.pump(tester);
      addOf(host, wednesday, 9 * 60).onPressed();
      await tester.pumpAndSettle();
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(wednesday, 9), at(wednesday, 9, 15)),
      ]);
      expect(host.creates.single.resources, onA);
      expect(host.creates.single.warnings, const <CalendarScheduleWarning>[
        Overtime(),
      ]);
      host.policy.value = CalendarEditPolicy<String>.all(
        <CalendarEditPolicy<String>>[perStylist, bufferRule()],
      );
      await tester.pumpAndSettle();
      // The gap after A3 starts at 09:00; its add lies 15 minutes clear.
      expect(addIn(thursday, 9 * 60, 9 * 60 + 15), findsOneWidget);
      host.resources.value = onB;
      await tester.pumpAndSettle();
      expect(addIn(thursday, 9 * 60, 9 * 60 + 15), findsNothing);
      expect(addIn(thursday, 9 * 60, 9 * 60), findsOneWidget);
      addOf(host, thursday, 9 * 60).onPressed();
      await tester.pumpAndSettle();
      expect(host.ranges.last, rangeOf(at(thursday, 9), at(thursday, 9, 15)));
      expect(host.creates.last.resources, onB);
    });

    testWidgets("under WeeklyHoursCap, A's week at 40 hours on its other "
        "days, Agenda offers no A add on a free day of the week and offers a "
        "B one; Month's long press and createOn there ask the cap about A's "
        "entries of the other days", (tester) async {
      final cap = WeeklyHoursCap();
      final entries = <CalendarEntry<String>>[
        for (final (index, day) in <DateTime>[
          monday,
          tuesday,
          wednesday,
          thursday,
        ].indexed)
          booked("A$index", at(day, 6), at(day, 16), onA),
      ];
      final store = storeOf(entries);
      final host = BookingHost(
        store,
        view: CalendarViewKind.agenda,
        day: monday,
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          cap,
        ]),
        createResources: onA,
      );
      await host.pump(tester);
      // Setup sanity: Friday's gap row is built.
      expect(find.byKey(dayListGapKey(friday, 0)), findsOneWidget);
      expect(offersAdd(friday, 0), isFalse);
      host.resources.value = onB;
      await tester.pumpAndSettle();
      expect(offersAdd(friday, 0), isTrue);
      host.resources.value = onA;
      host.controller.view = CalendarViewKind.month;
      await tester.pumpAndSettle();
      cap.visited.clear();
      await tester.longPress(find.byKey(monthStripKey(friday)));
      await tester.pumpAndSettle();
      expect(
        <String?>{for (final entry in cap.visited) entry.id},
        <String>{"A0", "A1", "A2", "A3"},
      );
      cap.visited.clear();
      await host.controller.createOn(friday, globalRect: Rect.zero);
      await tester.pumpAndSettle();
      expect(
        <String?>{for (final entry in cap.visited) entry.id},
        <String>{"A0", "A1", "A2", "A3"},
      );
    });

    testWidgets("under WeeklyHoursCap, A's week one slot short of 40 hours, "
        "a write booking A for one slot more on another day takes away the "
        "add of an A gap on the free day", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("A0", at(monday, 6), at(monday, 16), onA),
        booked("A1", at(tuesday, 6), at(tuesday, 16), onA),
        booked("A2", at(wednesday, 6), at(wednesday, 16), onA),
        booked("A3", at(thursday, 6), at(thursday, 15, 45), onA),
      ]);
      final host = BookingHost(
        store,
        view: CalendarViewKind.agenda,
        day: monday,
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          WeeklyHoursCap(),
        ]),
        createResources: onA,
      );
      await host.pump(tester);
      expect(offersAdd(friday, 0), isTrue);
      await store.requestMove(
        booked("A3", at(thursday, 6), at(thursday, 16), onA),
      );
      await tester.pumpAndSettle();
      expect(offersAdd(friday, 0), isFalse);
    });

    testWidgets("a press of an offered add creates nothing and reports the "
        "rule's refusal once it refuses every slot, though nothing "
        "notified", (tester) async {
      final counting = CountingRule(WarnsAtNine());
      final store = storeOf(<CalendarEntry<String>>[
        booked("E", at(wednesday, 8), at(wednesday, 9), onB),
      ]);
      final host = BookingHost(
        store,
        view: CalendarViewKind.agenda,
        day: monday,
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          counting,
        ]),
        createResources: onA,
      );
      await host.pump(tester);
      final add = addOf(host, wednesday, 9 * 60);
      counting.inner = const RefusesAll();
      final asked = counting.rangeAsks.value;
      add.onPressed();
      await tester.pumpAndSettle();
      // Setup sanity: the press asked the rule.
      expect(counting.rangeAsks.value, greaterThan(asked));
      expect(host.creates, isEmpty);
      expect(host.refusals, <CalendarCreateRefusal>[
        CalendarCreateRefusal(
          day: wednesday,
          range: rangeOf(at(wednesday, 9), at(wednesday, 9, 15)),
          problems: const <CalendarScheduleProblem>[CalendarScheduleRefused()],
        ),
      ]);
    });

    for (final readAhead in const <int>[0, 1]) {
      testWidgets("the unread-day fallback with readAhead $readAhead: under "
          "WeeklyHoursCap and the per-resource policy, in Month on a Monday "
          "of the grid's last row whose cap week ends on a Sunday past the "
          "grid", (tester) async {
        final lastMonday = DateTime(2026, 4, 27);
        final nextSunday = DateTime(2026, 5, 3);
        final entries = <CalendarEntry<String>>[
          booked("B1", at(lastMonday, 0), at(lastMonday, 2), onB),
          booked("A1", at(lastMonday, 0), at(lastMonday, 0, 15), onA),
        ];
        final source = HeldReads();
        final store = CachingCalendarStore<String>(
          dataSource: source,
          readAhead: readAhead,
        );
        addTearDown(store.dispose);
        final host = BookingHost(
          store,
          view: CalendarViewKind.month,
          policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            perStylist,
            WeeklyHoursCap(),
          ]),
          createResources: onA,
          weekdays: CalendarWeekdaySet.of(const <int>[
            0,
            1,
            2,
            3,
            4,
            5,
            6,
          ], firstColumn: 6),
        );
        await host.pump(tester, settle: false);
        final answered = <int>{};
        await tester.pump();
        await answerReads(tester, source, entries, answered);
        await tester.pumpAndSettle();
        // Setup sanity: the grid's read covers the Monday, and the Sunday
        // only with the read-ahead.
        expect(readsDay(source, lastMonday), isTrue);
        expect(readsDay(source, nextSunday), readAhead == 1);
        await tester.longPress(find.byKey(monthStripKey(lastMonday)));
        await tester.pumpAndSettle();
        unawaited(host.controller.createOn(lastMonday, globalRect: Rect.zero));
        await tester.pumpAndSettle();
        if (readAhead == 1) {
          final expected = rangeOf(
            at(lastMonday, 0, 15),
            at(lastMonday, 0, 30),
          );
          expect(host.ranges, <CalendarCreateRange>[expected, expected]);
          for (final details in host.creates) {
            expect(details.resources, onA);
          }
          expect(host.refusals, isEmpty);
          return;
        }
        // The cap's week holds the unread Sunday, so no slot is admitted:
        // each create reports the refusal of the hours' first step.
        expect(host.creates, isEmpty);
        final first = rangeOf(at(lastMonday, 0), at(lastMonday, 0, 15));
        final check = CalendarScheduleCheck<String>(
          schedule: CalendarSchedule.of(
            first.start,
            first.end,
            isAllDay: false,
          ),
          rules: CalendarEditRules<String>(
            policy: host.policy.value!,
            hours: CalendarDayHours.allDay,
            slotMinutes: CalendarDates.defaultSlotMinutes,
          ),
          now: CalendarNow(time: host.time, today: monday),
          others: entries,
          resources: onA,
          booked: store,
        );
        // Setup sanity: the check names the unread Sunday's week.
        expect(
          check.problems.whereType<CalendarScheduleUnreadDays>(),
          isNotEmpty,
        );
        final refusal = CalendarCreateRefusal(
          day: lastMonday,
          range: first,
          problems: check.problems,
        );
        expect(host.refusals, <CalendarCreateRefusal>[refusal, refusal]);
        expect(readsDay(source, nextSunday), isFalse);
      });
    }
  });

  testWidgets("RV9 over the scale store each pointer move of resource 0's "
      "block to an admitted placement examines resource 0's entries of the "
      "change's days twice per drop gate ask, and queries the board for no "
      "overlap", (tester) async {
    final entries = scaleEntries();
    final store = storeOf(entries);
    final host = BookingHost(store, day: wednesday, policy: scalePolicy());
    await host.pump(tester);
    final block = blockFinder("0-2", wednesday);
    final targets = <int, Offset>{
      for (final minute in const <int>[10 * 60, 12 * 60])
        minute: ontoOffset(tester, block, slotRect(tester, wednesday, minute)),
    };
    final gesture = await lift(tester, tester.getCenter(block));
    for (final MapEntry(key: minute, value: target) in targets.entries) {
      final counts = await countedMove(tester, gesture, target);
      final start = at(wednesday, minute ~/ 60);
      final end = start.add(const Duration(hours: 1));
      // Setup sanity: the move asked the drop gate.
      expect(counts.gates, greaterThan(0), reason: "$minute");
      expect(
        counts.visits,
        counts.gates * 2 * zeroEntriesOn(entries, start, end),
        reason: "$minute",
      );
      expect(counts.queries, 0, reason: "$minute");
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.storedEntry("0-2")!.start, at(wednesday, 12));
  });

  testWidgets("RV10 under NoOverlapsPolicy a move, a resize, a create drag "
      "and a press over entries booked on resources land and report as over "
      "the same entries booked on none, with as many candidates, changes and "
      "overlap queries, and a create with no createResources carries no "
      "resources or warnings", (tester) async {
    Future<
      ({
        List<(DateTime, DateTime)> stored,
        List<CalendarCreateDetails> creates,
        Counts counts,
      })
    >
    run(Set<CalendarResource> resources) async {
      final entries = <CalendarEntry<String>>[
        booked("P", at(monday, 10), at(monday, 11), resources),
        booked("Q", at(tuesday, 10), at(tuesday, 12), resources),
        booked("R", at(wednesday, 8), at(wednesday, 9), resources),
        booked("S", at(wednesday, 9, 30), at(wednesday, 10, 30), resources),
        booked("T", at(thursday, 10), at(thursday, 11), resources),
        booked("U", at(friday, 9, 10), at(friday, 10), resources),
      ];
      final store = storeOf(entries);
      final host = BookingHost(store, policy: const NoOverlapsPolicy<String>());
      await host.pump(tester);
      final before = countsNow();
      await moveOnto(
        tester,
        blockFinder("P", monday),
        slotRect(tester, tuesday, 10 * 60),
      );
      final to = slotRect(tester, wednesday, 10 * 60 + 45);
      final resize = await holdEndAt(
        tester,
        blockFinder("R", wednesday),
        Offset(to.center.dx, to.bottom - 2.0),
      );
      await resize.up();
      await tester.pumpAndSettle();
      await createThrough(tester, <Offset>[
        slotRect(tester, thursday, 9 * 60).center,
        slotRect(tester, thursday, 10 * 60 + 15).center,
        slotRect(tester, thursday, 11 * 60 + 30).center,
      ]);
      await pressSlot(tester, slotTop(tester, friday, 9 * 60));
      final counts = countsSince(before);
      return (
        stored: <(DateTime, DateTime)>[
          for (final entry in entries)
            (
              store.storedEntry(entry.id!)!.start,
              store.storedEntry(entry.id!)!.end,
            ),
        ],
        creates: host.creates,
        counts: counts,
      );
    }

    final onResources = await run(<CalendarResource>{stylistA, stylistB});
    final onNone = await run(const <CalendarResource>{});
    // Setup sanity: the gestures moved P and R, and asked about overlaps.
    expect(onNone.stored[0], isNot((at(monday, 10), at(monday, 11))));
    expect(onNone.stored[2], isNot((at(wednesday, 8), at(wednesday, 9))));
    expect(onNone.counts.candidates, greaterThan(0));
    expect(onNone.counts.queries, greaterThan(0));
    expect(onResources.stored, onNone.stored);
    expect(onResources.creates, onNone.creates);
    // The drag holds short of T, and the press over U's slot starts none.
    expect(onResources.creates, hasLength(1));
    expect(onResources.counts.candidates, onNone.counts.candidates);
    expect(onResources.counts.changes, onNone.counts.changes);
    expect(onResources.counts.queries, onNone.counts.queries);
    for (final details in onResources.creates) {
      expect(details.resources, isEmpty);
      expect(details.warnings, isEmpty);
    }
  });

  testWidgets("RV12 over the scale store each pointer move of a resize of "
      "resource 0's block examines resource 0's entries of the change's days "
      "twice per drop gate ask, and each of a create drag booking resource 0 "
      "as many entries as over resource 0's entries alone", (tester) async {
    final entries = scaleEntries();
    final zeroOnly = <CalendarEntry<String>>[
      for (final entry in entries)
        if (entry.resources.contains(resourceZero)) entry,
    ];
    final store = storeOf(entries);
    final host = BookingHost(
      store,
      day: wednesday,
      policy: scalePolicy(),
      createResources: <CalendarResource>{resourceZero},
    );
    await host.pump(tester);
    final block = blockFinder("0-2", wednesday);
    await select(tester, block);
    final rect = tester.getRect(block);
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.bottom - 2.0),
    );
    for (final minute in const <int>[9 * 60 + 15, 10 * 60]) {
      final slot = slotRect(tester, wednesday, minute);
      final counts = await countedMove(
        tester,
        gesture,
        Offset(rect.center.dx, slot.bottom - 2.0),
      );
      final end = at(wednesday, 8).add(Duration(minutes: minute + 15 - 8 * 60));
      expect(counts.gates, greaterThan(0), reason: "$minute");
      expect(
        counts.visits,
        counts.gates * 2 * zeroEntriesOn(entries, at(wednesday, 8), end),
        reason: "$minute",
      );
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.storedEntry("0-2")!.end, at(wednesday, 10, 15));

    Future<List<int>> createVisits(List<CalendarEntry<String>> over) async {
      final host = BookingHost(
        storeOf(over),
        day: wednesday,
        policy: scalePolicy(),
        createResources: <CalendarResource>{resourceZero},
      );
      await host.pump(tester);
      final points = <Offset>[
        for (final minute in const <int>[
          18 * 60,
          18 * 60 + 30,
          19 * 60,
          19 * 60 + 45,
        ])
          slotRect(tester, thursday, minute).center,
      ];
      final gesture = await tester.startGesture(
        points.first,
        kind: PointerDeviceKind.mouse,
      );
      final visits = <int>[];
      for (final point in points.skip(1)) {
        visits.add((await countedMove(tester, gesture, point)).visits);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(thursday, 18), at(thursday, 20)),
      ]);
      return visits;
    }

    final overScale = await createVisits(entries);
    final overZero = await createVisits(zeroOnly);
    // Setup sanity: the drag read resource 0's entries.
    expect(
      overScale.every((count) {
        return count > 0;
      }),
      isTrue,
    );
    expect(overScale, overZero);
  });

  testWidgets("RV13 over the scale store each pointer move of resource 0's "
      "block onto its 08:00 block asks the drop gate at most 3 * (S + 1) "
      "times, examining at most two entries per ask, and the block lands "
      "where the fit admits", (tester) async {
    final entries = scaleEntries();
    final store = storeOf(entries);
    final host = BookingHost(store, day: wednesday, policy: scalePolicy());
    await host.pump(tester);
    final grid =
        find.byType(TimedGrid<String>).evaluate().single.widget
            as TimedGrid<String>;
    final steps = CalendarDates.minutesPerDay ~/ grid.slotMinutes;
    final block = blockFinder("0-1", tuesday);
    final from = tester.getCenter(block);
    // Its top over 08:15, over its 08:00 block, four steps from the first
    // start the buffer admits after it.
    final target = ontoOffset(
      tester,
      block,
      slotRect(tester, wednesday, 8 * 60 + 15),
    );
    final gesture = await lift(tester, from);
    await gesture.moveTo(Offset.lerp(from, target, 0.5)!);
    await tester.pump();
    final counts = await countedMove(tester, gesture, target);
    expect(counts.gates, greaterThan(0));
    expect(counts.gates, lessThanOrEqualTo(3 * (steps + 1)));
    expect(counts.visits, lessThanOrEqualTo(2 * counts.gates));
    await gesture.up();
    await tester.pumpAndSettle();
    final moved = store.storedEntry("0-1")!;
    expect(store.moves, <CalendarEntry<String>>[moved]);
    // The landing keeps the buffer from every other entry of resource 0.
    for (final other in entries) {
      if (other.id == "0-1" || !other.resources.contains(resourceZero)) {
        continue;
      }
      expect(
        !moved.start.isBefore(other.end.add(const Duration(minutes: 15))) ||
            !moved.end.isAfter(
              other.start.subtract(const Duration(minutes: 15)),
            ),
        isTrue,
        reason: "$moved and $other",
      );
    }
  });

  group("RV33 over the scale store each of two pointer moves of resource "
      "0's block, of a resize of its end and of a create drag booking "
      "resource 0 examines as many booked entries and builds as many "
      "candidates as it does over the views' own overlap tests", () {
    final capacity = CalendarCapacityRule<String, Stylist>(capacity: 1);
    final cases =
        <
          String,
          ({
            CalendarEditPolicy<String> policy,
            List<({int visits, int candidates})> moves,
          })
        >{
          "the per-resource policy": (
            policy: perStylist,
            moves: <({int visits, int candidates})>[
              (visits: 1, candidates: 0),
              (visits: 1, candidates: 0),
              (visits: 1, candidates: 0),
              (visits: 1, candidates: 0),
              (visits: 1, candidates: 0),
              (visits: 1, candidates: 0),
            ],
          ),
          "NoOverlapsPolicy": (
            policy: const NoOverlapsPolicy<String>(),
            moves: <({int visits, int candidates})>[
              (visits: 0, candidates: 1),
              (visits: 0, candidates: 1),
              (visits: 0, candidates: 1),
              (visits: 0, candidates: 1),
              (visits: 0, candidates: 0),
              (visits: 0, candidates: 0),
            ],
          ),
          "the per-resource policy and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              perStylist,
              capacity,
            ]),
            moves: <({int visits, int candidates})>[
              (visits: 2, candidates: 1),
              (visits: 2, candidates: 1),
              (visits: 2, candidates: 1),
              (visits: 2, candidates: 1),
              (visits: 2, candidates: 1),
              (visits: 2, candidates: 1),
            ],
          ),
          "NoOverlapsPolicy and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              const NoOverlapsPolicy<String>(),
              capacity,
            ]),
            moves: <({int visits, int candidates})>[
              (visits: 1, candidates: 2),
              (visits: 1, candidates: 2),
              (visits: 0, candidates: 1),
              (visits: 0, candidates: 1),
              (visits: 1, candidates: 1),
              (visits: 1, candidates: 1),
            ],
          ),
        };
    for (final MapEntry(key: name, value: expected) in cases.entries) {
      testWidgets("under $name", (tester) async {
        final entries = scaleEntries();
        final moved = <({int visits, int candidates})>[];
        Future<void> count(TestGesture gesture, Offset to) async {
          final counts = await countedMove(tester, gesture, to);
          moved.add((visits: counts.visits, candidates: counts.candidates));
        }

        final moveHost = BookingHost(
          storeOf(entries),
          day: wednesday,
          policy: expected.policy,
        );
        await moveHost.pump(tester);
        final block = blockFinder("0-2", wednesday);
        final targets = <Offset>[
          for (final minute in const <int>[10 * 60, 12 * 60])
            ontoOffset(tester, block, slotRect(tester, wednesday, minute)),
        ];
        final move = await lift(tester, tester.getCenter(block));
        for (final target in targets) {
          await count(move, target);
        }
        await move.up();
        await tester.pumpAndSettle();

        final resizeHost = BookingHost(
          storeOf(entries),
          day: wednesday,
          policy: expected.policy,
        );
        await resizeHost.pump(tester);
        await select(tester, block);
        final rect = tester.getRect(block);
        final resize = await tester.startGesture(
          Offset(rect.center.dx, rect.bottom - 2.0),
        );
        for (final minute in const <int>[9 * 60 + 15, 10 * 60]) {
          final slot = slotRect(tester, wednesday, minute);
          await count(resize, Offset(rect.center.dx, slot.bottom - 2.0));
        }
        await resize.up();
        await tester.pumpAndSettle();

        final createHost = BookingHost(
          storeOf(entries),
          day: wednesday,
          policy: expected.policy,
          createResources: <CalendarResource>{resourceZero},
        );
        await createHost.pump(tester);
        final points = <Offset>[
          for (final minute in const <int>[18 * 60, 18 * 60 + 30, 19 * 60])
            slotRect(tester, thursday, minute).center,
        ];
        final create = await tester.startGesture(
          points.first,
          kind: PointerDeviceKind.mouse,
        );
        for (final point in points.skip(1)) {
          await count(create, point);
        }
        await create.up();
        await tester.pumpAndSettle();
        expect(moved, expected.moves);
      });
    }
  });

  testWidgets("RV34 under a rule reading every entry a Room a block dropped "
      "over a Room b block's time requests nothing and goes back, and one "
      "dropped clear of it lands", (tester) async {
    const roomA = Room("a");
    final store = storeOf(<CalendarEntry<String>>[
      booked("RA", at(monday, 8), at(monday, 9), <CalendarResource>{roomA}),
      booked("RB", at(wednesday, 10), at(wednesday, 11), <CalendarResource>{
        const Room("b"),
      }),
    ]);
    final rule = EveryEntryRule();
    final host = BookingHost(store, policy: rule);
    await host.pump(tester);
    final before = tester.getRect(blockFinder("RA", monday));
    await moveOnto(
      tester,
      blockFinder("RA", monday),
      slotRect(tester, wednesday, 10 * 60),
    );
    // Setup sanity: the rule read Room b's block.
    expect(rule.visited, contains("RB"));
    expect(store.moves, isEmpty);
    expect(host.requests, isEmpty);
    expect(near(tester.getRect(blockFinder("RA", monday)), before), isTrue);
    await moveOnto(
      tester,
      blockFinder("RA", monday),
      slotRect(tester, wednesday, 14 * 60),
    );
    expect(
      store.storedEntry("RA"),
      booked("RA", at(wednesday, 14), at(wednesday, 15), <CalendarResource>{
        roomA,
      }),
    );
  });

  testWidgets("RV11 under the per-resource policy, combined with WarnsAtNine "
      "and alone, each drop gate ask builds at most one candidate and one "
      "change, each slot press at most one candidate, and each slot change "
      "of a create drag at most one candidate more combined than alone, as "
      "many where the held range shares an entry the policy allows; under "
      "WarnsAtNine alone no overlap query and no overlap ask", (tester) async {
    const room = Room("1");
    final entries = <CalendarEntry<String>>[
      booked("AM", at(monday, 10), at(monday, 11), onA),
      booked("A1", at(tuesday, 10), at(tuesday, 11), onA),
      booked("B1", at(tuesday, 12), at(tuesday, 13), onB),
      booked("B4", at(tuesday, 15, 10), at(tuesday, 16), onB),
      booked("AR", at(wednesday, 8), at(wednesday, 9), onA),
      booked("B2", at(wednesday, 9, 30), at(wednesday, 10, 30), onB),
      booked("A2", at(wednesday, 11), at(wednesday, 12), onA),
      booked("off", thursday, friday, onA, isAllDay: true),
      booked("A3", at(thursday, 10), at(thursday, 11), onA),
      booked("B3", at(thursday, 12), at(thursday, 13), onB),
      booked("RM", at(friday, 10), at(friday, 11), <CalendarResource>{room}),
    ];

    Future<
      ({
        List<Counts> gated,
        List<Counts> presses,
        List<Counts> drags,
        List<Counts> roomDrags,
      })
    >
    run(CalendarEditPolicy<String> policy) async {
      final host = BookingHost(
        storeOf(entries),
        policy: policy,
        createResources: onA,
        writes: false,
      );
      await host.pump(tester);
      final gated = <Counts>[];
      Future<void> gatedThrough(TestGesture gesture, List<Offset> to) async {
        for (final point in to) {
          gated.add(await countedMove(tester, gesture, point));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }

      final moved = blockFinder("AM", monday);
      final moveTargets = <Offset>[
        for (final (day, minute) in <(DateTime, int)>[
          (tuesday, 10 * 60),
          (tuesday, 12 * 60),
          (tuesday, 14 * 60),
        ])
          ontoOffset(tester, moved, slotRect(tester, day, minute)),
      ];
      await gatedThrough(
        await lift(tester, tester.getCenter(moved)),
        moveTargets,
      );
      final resized = blockFinder("AR", wednesday);
      await select(tester, resized);
      final edge = tester.getRect(resized);
      await gatedThrough(
        await tester.startGesture(Offset(edge.center.dx, edge.bottom - 2.0)),
        <Offset>[
          for (final minute in const <int>[10 * 60 + 15, 11 * 60 + 30])
            Offset(
              edge.center.dx,
              slotRect(tester, wednesday, minute).bottom - 2.0,
            ),
        ],
      );
      await gatedThrough(
        await lift(tester, tester.getCenter(barFinder("off"))),
        <Offset>[
          for (final minute in const <int>[10 * 60, 12 * 60, 15 * 60])
            slotRect(tester, thursday, minute).center,
        ],
      );
      final presses = <Counts>[];
      for (final minute in const <int>[8 * 60, 15 * 60, 16 * 60 + 30]) {
        final before = countsNow();
        await pressSlot(tester, slotTop(tester, tuesday, minute));
        presses.add(countsSince(before));
      }

      Future<List<Counts>> dragThrough(DateTime day, List<int> minutes) async {
        final gesture = await tester.startGesture(
          slotRect(tester, day, minutes.first).center,
          kind: PointerDeviceKind.mouse,
        );
        final counts = <Counts>[];
        for (final minute in minutes.skip(1)) {
          counts.add(
            await countedMove(
              tester,
              gesture,
              slotRect(tester, day, minute).center,
            ),
          );
        }
        await gesture.up();
        await tester.pumpAndSettle();
        return counts;
      }

      final drags = await dragThrough(tuesday, const <int>[
        8 * 60,
        8 * 60 + 30,
        9 * 60 + 15,
        10 * 60 + 30,
        11 * 60 + 30,
      ]);
      host.resources.value = <CalendarResource>{stylistA, room};
      await tester.pumpAndSettle();
      final roomDrags = await dragThrough(friday, const <int>[
        9 * 60,
        9 * 60 + 30,
        10 * 60 + 30,
        11 * 60 + 30,
      ]);
      return (
        gated: gated,
        presses: presses,
        drags: drags,
        roomDrags: roomDrags,
      );
    }

    final alone = await run(perStylist);
    final combined = await run(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        perStylist,
        WarnsAtNine(),
      ]),
    );
    for (final (name, counts) in <(String, List<Counts>)>[
      ("alone", alone.gated),
      ("combined", combined.gated),
    ]) {
      // Setup sanity: the gestures asked the gate.
      expect(
        counts.any((count) {
          return count.gates > 0;
        }),
        isTrue,
        reason: name,
      );
      for (final count in counts) {
        expect(count.candidates, lessThanOrEqualTo(count.gates), reason: name);
        expect(count.changes, lessThanOrEqualTo(count.gates), reason: name);
      }
    }
    for (final count in <Counts>[...alone.presses, ...combined.presses]) {
      expect(count.candidates, lessThanOrEqualTo(1));
    }
    // Setup sanity: the combined presses asked the rule with a candidate.
    expect(
      combined.presses.every((count) {
        return count.candidates == 1;
      }),
      isTrue,
    );
    expect(combined.drags, hasLength(alone.drags.length));
    for (var i = 0; i < alone.drags.length; i++) {
      expect(
        combined.drags[i].candidates,
        lessThanOrEqualTo(alone.drags[i].candidates + 1),
        reason: "$i",
      );
    }
    // The first move's range, 09:00 to 09:45, shares nothing; the others
    // share the room's entry, which the policy allows.
    expect(alone.roomDrags[0].candidates, 0);
    expect(combined.roomDrags[0].candidates, 1);
    for (var i = 1; i < alone.roomDrags.length; i++) {
      expect(alone.roomDrags[i].candidates, greaterThan(0), reason: "$i");
      expect(
        combined.roomDrags[i].candidates,
        alone.roomDrags[i].candidates,
        reason: "$i",
      );
    }

    final warns = WarnsAtNine();
    final rulesOnly = await run(warns);
    final queries =
        <Counts>[
          ...rulesOnly.gated,
          ...rulesOnly.presses,
          ...rulesOnly.drags,
          ...rulesOnly.roomDrags,
        ].fold<int>(0, (sum, count) {
          return sum + count.queries;
        });
    expect(queries, 0);
    expect(warns.overlapAsks.value, 0);
  });

  testWidgets("RV11 under the per-resource policy the overlap reads hand "
      "the store one visitor at every gate ask, slot press and create "
      "drag's slot change, and one at every ask while the grid holds a "
      "move", (tester) async {
    final store = VisitorRecordingStore(
      entries: <CalendarEntry<String>>[
        booked("AM", at(monday, 10), at(monday, 11), onA),
        booked("A1", at(tuesday, 10), at(tuesday, 11), onA),
        booked("B1", at(tuesday, 12), at(tuesday, 13), onB),
        booked("B2", at(wednesday, 12), at(wednesday, 13), onB),
      ],
    );
    addTearDown(store.dispose);
    final answer = Completer<void>();
    final host = BookingHost(
      store,
      policy: perStylist,
      createResources: onA,
      answer: answer.future,
    );
    await host.pump(tester);

    // Lifts [id]'s block on [day] and moves it onto each of [minutes] on
    // Tuesday, a frame after each; returns the gesture still held.
    Future<TestGesture> liftThrough(
      String id,
      DateTime day,
      List<int> minutes,
    ) async {
      final block = blockFinder(id, day);
      final targets = <Offset>[
        for (final minute in minutes)
          ontoOffset(tester, block, slotRect(tester, tuesday, minute)),
      ];
      final gesture = await lift(tester, tester.getCenter(block));
      for (final target in targets) {
        await gesture.moveTo(target);
        await tester.pump();
      }
      return gesture;
    }

    await pressSlot(tester, slotTop(tester, tuesday, 15 * 60));
    final drag = await tester.startGesture(
      slotRect(tester, thursday, 8 * 60).center,
      kind: PointerDeviceKind.mouse,
    );
    for (final minute in const <int>[9 * 60, 10 * 60 + 30]) {
      await drag.moveTo(slotRect(tester, thursday, minute).center);
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();
    // A move onto 10:00, 14:00 and 16:00 on Tuesday.
    final moving = await liftThrough("AM", monday, const <int>[
      10 * 60,
      14 * 60,
      16 * 60,
    ]);
    final free = List<bool Function(CalendarEntry<String> entry)>.of(
      store.visitors,
    );
    // Setup sanity: the press, the drag and the move read the store.
    expect(free.length, greaterThan(2));
    expect(
      free.every((visit) {
        return identical(visit, free.first);
      }),
      isTrue,
    );

    // Let go on 16:00, which the grid holds until the answer completes.
    await moving.up();
    await tester.pump();
    store.visitors.clear();
    // Setup sanity: the grid requested the move, which nothing wrote.
    expect(host.requests.single.requested.start, at(tuesday, 16));
    expect(store.storedEntry("AM")!.start, at(monday, 10));
    // B1 moved onto its own times, 10:00 and 14:00 on Tuesday, while the
    // grid holds AM's move.
    final holding = await liftThrough("B1", tuesday, const <int>[
      12 * 60,
      10 * 60,
      14 * 60,
    ]);
    final held = List<bool Function(CalendarEntry<String> entry)>.of(
      store.visitors,
    );
    expect(held.length, greaterThan(1));
    expect(
      held.every((visit) {
        return identical(visit, held.first);
      }),
      isTrue,
    );
    await holding.up();
    answer.complete();
    await tester.pumpAndSettle();
  });

  group("RV14 the crossings under booking rules", () {
    testWidgets("under the buffer rule alone a bar released on the slots at "
        "an hour ending 10 minutes before an A block requests nothing, and "
        "15 minutes clear is requested; an end handle dragged into a later "
        "day to end 10 minutes before an A block there requests nothing", (
      tester,
    ) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("off", tuesday, wednesday, onA, isAllDay: true),
        booked("A5", at(wednesday, 11, 10), at(wednesday, 12), onA),
        booked("A6", at(thursday, 11, 15), at(thursday, 12), onA),
        booked("E", at(friday, 21), at(friday, 22), onA),
        booked("A7", at(saturday, 1, 10), at(saturday, 2), onA),
      ]);
      final host = BookingHost(store, policy: bufferRule());
      await host.pump(tester);
      // The landing label while the bar is held over the slot, then the
      // release.
      Future<String?> releaseBarOn(DateTime day) async {
        final gesture = await liftTo(
          tester,
          tester.getCenter(barFinder("off")),
          slotRect(tester, day, 10 * 60).center,
        );
        final shown = landingText(tester);
        await gesture.up();
        await tester.pumpAndSettle();
        return shown;
      }

      expect(await releaseBarOn(wednesday), noLanding);
      expect(host.requests, isEmpty);
      final clear = await releaseBarOn(thursday);
      expect(clear, isNotNull);
      expect(clear, isNot(noLanding));
      expect(store.moves, <CalendarEntry<String>>[
        booked("off", at(thursday, 10), at(thursday, 11), onA),
      ]);
      final to = slotRect(tester, saturday, 45);
      final gesture = await holdEndAt(
        tester,
        blockFinder("E", friday),
        to.center,
      );
      expect(landingText(tester), noLanding);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.requests, hasLength(1));
      expect(
        store.storedEntry("E"),
        booked("E", at(friday, 21), at(friday, 22), onA),
      );
    });

    testWidgets("under WarnsAtNine a bar released at 09:00 is requested "
        "with Overtime", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("off", tuesday, wednesday, onA, isAllDay: true),
      ]);
      final host = BookingHost(store, policy: WarnsAtNine());
      await host.pump(tester);
      final gesture = await liftTo(
        tester,
        tester.getCenter(barFinder("off")),
        slotRect(tester, friday, 9 * 60).center,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.requests.single.requested.start, at(friday, 9));
      expect(host.requests.single.warnings, const <CalendarScheduleWarning>[
        Overtime(),
      ]);
    });
  });

  group("RV15 mid-gesture changes under booking rules alone", () {
    testWidgets("under the buffer rule a move held over a placement it "
        "admits, then a store write booking A 10 minutes after it, released, "
        "requests nothing", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("M", at(monday, 8), at(monday, 9), onA),
        booked("A8", at(friday, 14), at(friday, 15), onA),
      ]);
      final host = BookingHost(store, policy: bufferRule());
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("M", monday),
        slotRect(tester, wednesday, 10 * 60),
      );
      await store.requestMove(
        booked("A8", at(wednesday, 11, 10), at(wednesday, 12), onA),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.requests, isEmpty);
      expect(
        store.storedEntry("M"),
        booked("M", at(monday, 8), at(monday, 9), onA),
      );
    });

    testWidgets("under the buffer rule a move held still over a placement "
        "it refuses lands at release once a store write takes the A entry "
        "away", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("M", at(monday, 8), at(monday, 9), onA),
        booked("A8", at(wednesday, 11, 10), at(wednesday, 12), onA),
      ]);
      final host = BookingHost(store, policy: bufferRule());
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("M", monday),
        slotRect(tester, wednesday, 10 * 60),
      );
      await store.requestMove(
        booked("A8", at(friday, 14), at(friday, 15), onA),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        store.storedEntry("M"),
        booked("M", at(wednesday, 10), at(wednesday, 11), onA),
      );
    });

    testWidgets("under a rule refusing before 07:00 a move held still over "
        "a placement lands at release once a new minute reaches 07:00", (
      tester,
    ) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("M", at(monday, 8), at(monday, 9), onA),
      ]);
      final host = BookingHost(
        store,
        policy: const ClosedBeforeSeven(),
        time: at(monday, 6, 59),
      );
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("M", monday),
        slotRect(tester, wednesday, 10 * 60),
      );
      await tickTo(tester, host, at(monday, 7));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        store.storedEntry("M"),
        booked("M", at(wednesday, 10), at(wednesday, 11), onA),
      );
    });

    testWidgets("under the buffer rule a create range held over an A block "
        "booking B, then given {A}, holds at its anchor's slot and its "
        "release reports that slot", (tester) async {
      final store = storeOf(<CalendarEntry<String>>[
        booked("A9", at(thursday, 11), at(thursday, 12), onA),
      ]);
      final host = BookingHost(
        store,
        policy: bufferRule(),
        createResources: onB,
      );
      await host.pump(tester);
      final gesture = await rangeThrough(tester, <Offset>[
        slotRect(tester, thursday, 10 * 60).center,
        slotRect(tester, thursday, 10 * 60 + 45).center,
        slotRect(tester, thursday, 11 * 60 + 30).center,
      ]);
      host.resources.value = onA;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(thursday, 10), at(thursday, 10, 15)),
      ]);
      expect(host.creates.single.resources, onA);
    });
  });

  testWidgets("RV16 under ThrowingRule each block's build reports the throw "
      "and advertises no move action, a move's gate reports it and refuses, "
      "and a slot press throws out of the press", (tester) async {
    final semantics = tester.ensureSemantics();
    final store = storeOf(<CalendarEntry<String>>[
      booked("M", at(tuesday, 10), at(tuesday, 11), onA),
    ]);
    final host = BookingHost(store, policy: const ThrowingRule());
    await recordingErrors((errors) async {
      await host.pump(tester);
      bool reportsRule(FlutterErrorDetails details) {
        return details.exception is RuleFailure;
      }

      // Setup sanity: the block is built.
      expect(blockFinder("M", tuesday), findsOneWidget);
      expect(errors.where(reportsRule), isNotEmpty);
      final moves = <int>{
        for (final label in const <String>[
          "Move up",
          "Move down",
          "Move left",
          "Move right",
        ])
          moveActionId(label),
      };
      expect(
        nearestActions(
          tester,
          blockFinder("M", tuesday),
        ).toSet().intersection(moves),
        isEmpty,
      );
      final reported = errors.where(reportsRule).length;
      await moveOnto(
        tester,
        blockFinder("M", tuesday),
        slotRect(tester, wednesday, 10 * 60),
      );
      expect(errors.where(reportsRule).length, greaterThan(reported));
      expect(host.requests, isEmpty);
      expect(
        store.storedEntry("M"),
        booked("M", at(tuesday, 10), at(tuesday, 11), onA),
      );
    });
    await tester.longPressAt(slotTop(tester, thursday, 14 * 60));
    expect(tester.takeException(), isA<RuleFailure>());
    await tester.pumpAndSettle();
    expect(host.creates, isEmpty);
    semantics.dispose();
  });

  testWidgets("RV17 a create drag booking a room under a counted capacity "
      "rule asks it at most once per change of the cell under the pointer, "
      "holds at the last range it admitted, and a store write bringing the "
      "anchor's slot to capacity hides the mark, creates nothing and "
      "reports the rule's refusal of the range let go", (tester) async {
    const room = Room("1");
    final counting = CountingRule(
      CalendarCapacityRule<String, Room>(capacity: 2),
    );
    final store = storeOf(<CalendarEntry<String>>[
      booked("K1", at(friday, 9, 5), at(friday, 9, 20), {room}),
      booked("K2", at(friday, 10), at(friday, 11), {room}),
      booked("K3", at(friday, 10), at(friday, 11), {room}),
    ]);
    final host = BookingHost(
      store,
      policy: counting,
      createResources: <CalendarResource>{room},
    );
    await host.pump(tester);
    final anchor = slotTop(tester, friday, 9 * 60);
    final gesture = await tester.startGesture(
      anchor,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    final cells = <(DateTime, int)>[
      for (var minute = 9 * 60 + 15; minute <= 11 * 60 + 30; minute += 15)
        (friday, minute),
      (saturday, 11 * 60 + 30),
      (friday, 11 * 60),
      (friday, 10 * 60 + 30),
      (friday, 10 * 60),
    ];
    for (final (day, minute) in cells) {
      final asked = counting.rangeAsks.value;
      await gesture.moveTo(slotRect(tester, day, minute).center);
      await tester.pump();
      expect(
        counting.rangeAsks.value - asked,
        lessThanOrEqualTo(1),
        reason: "$day $minute",
      );
      // Setup sanity: each change of the cell asked the rule.
      expect(counting.rangeAsks.value, greaterThan(asked));
      expect(marksRange(tester), isTrue, reason: "$day $minute");
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(friday, 9), at(friday, 10)),
    ]);

    final second = await rangeThrough(tester, <Offset>[
      anchor,
      slotRect(tester, friday, 9 * 60 + 30).center,
    ]);
    expect(marksRange(tester), isTrue);
    await store.requestMove(
      booked("K3", at(friday, 9), at(friday, 10), {room}),
    );
    await tester.pump();
    expect(marksRange(tester), isFalse);
    await second.up();
    await tester.pumpAndSettle();
    expect(host.creates, hasLength(1));
    expect(host.refusals, <CalendarCreateRefusal>[
      CalendarCreateRefusal(
        day: friday,
        range: rangeOf(at(friday, 9), at(friday, 9, 45)),
        problems: const <CalendarScheduleProblem>[
          CalendarScheduleCapacityRefused(room, 2),
        ],
      ),
    ]);
  });

  for (final readAhead in const <int>[0, 1]) {
    testWidgets("RV18 with readAhead $readAhead, under the buffer rule alone "
        "over a caching store, a slot press at 00:00 of Week's first day and "
        "a move of an A block onto it ask about the Saturday before, "
        "refusing while it is unread and reading nothing", (tester) async {
      final entries = <CalendarEntry<String>>[
        booked("M", at(tuesday, 10), at(tuesday, 11), onA),
      ];
      final source = HeldReads();
      final store = cachingOver(source, readAhead);
      final host = BookingHost(
        store,
        policy: bufferRule(),
        createResources: onA,
        weekdays: fromSunday,
        slotMinutes: 30,
        writes: false,
      );
      final answered = <int>{};
      await pumpAnswered(tester, host, source, entries, answered);
      // Setup sanity: the week's read covers the Saturday before only with
      // the read-ahead.
      expect(readsDay(source, sunday), isTrue);
      expect(readsDay(source, saturdayBefore), readAhead == 1);
      final block = blockFinder("M", tuesday);
      final stored = tester.getRect(block);
      // The press runs before the move, so no A block lies near 00:00.
      await pressSlot(tester, slotTop(tester, sunday, 0, sunday));
      await moveOnto(tester, block, slotRect(tester, sunday, 0, sunday));
      if (readAhead == 0) {
        expect(host.creates, isEmpty);
        expect(host.requests, isEmpty);
        expect(near(tester.getRect(block), stored), isTrue);
        expect(readsDay(source, saturdayBefore), isFalse);

        // A move held still over the refused placement lands once a read
        // of the Saturday answers.
        final gesture = await liftOnto(
          tester,
          block,
          slotRect(tester, sunday, 0, sunday),
        );
        store.prefetch(saturdayBefore, saturdayBefore);
        await tester.pump();
        expect(readsDay(source, saturdayBefore), isTrue);
        await answerReads(tester, source, entries, answered);
        await gesture.up();
        await tester.pumpAndSettle();
      } else {
        expect(host.ranges, <CalendarCreateRange>[
          rangeOf(at(sunday, 0), at(sunday, 0, 30)),
        ]);
        expect(host.creates.single.resources, onA);
      }
      expect(host.requests.single.requested.start, at(sunday, 0));
    });
  }

  testWidgets("RV19 under the per-resource policy and a counted weekly cap "
      "at its cap, building Agenda's one gap of G slots asks the rule G "
      "times and examines A's entries of the gap's day once and its week's "
      "days once per slot", (tester) async {
    final hours = CalendarDayHours(9 * 60, 10 * 60);
    final counting = CountingRule(WeeklyHoursCap());
    final weekA = <CalendarEntry<String>>[
      for (final (index, day) in <DateTime>[
        monday,
        tuesday,
        wednesday,
        thursday,
      ].indexed)
        booked("A$index", at(day, 10), at(day, 20), onA),
      booked("AF", at(friday, 20), at(friday, 21), onA),
    ];
    final entries = <CalendarEntry<String>>[
      ...weekA,
      for (
        var day = DateTime(2026, 3, 16);
        day.isBefore(DateTime(2026, 5, 25));
        day = CalendarDates.addDays(day, 1)
      )
        if (CalendarDates.dayNumber(day) != CalendarDates.dayNumber(friday))
          booked("B$day", at(day, 9), at(day, 10), onB),
    ];
    final store = storeOf(entries, hours: hours);
    final host = BookingHost(
      store,
      view: CalendarViewKind.agenda,
      day: monday,
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        perStylist,
        counting,
      ]),
      createResources: onA,
    );
    final asked = counting.rangeAsks.value;
    final visits = debugBookedEntryVisitCount;
    await host.pump(tester);
    // Setup sanity: Friday's one gap is built, and offers no add.
    expect(find.byKey(dayListGapKey(friday, 9 * 60)), findsOneWidget);
    expect(offersAdd(friday, 9 * 60), isFalse);
    final slots = (hours.end - hours.start) ~/ host.slotMinutes;
    final onDay = zeroOf(entries, friday, friday);
    final onWeek = zeroOf(entries, monday, CalendarDates.addDays(monday, 6));
    expect(slots, 4);
    expect(counting.rangeAsks.value - asked, slots);
    expect(debugBookedEntryVisitCount - visits, onDay + slots * onWeek);
  });

  for (final saturdayEntry in const <bool>[false, true]) {
    testWidgets("RV20 under the buffer rule alone over a caching store, an A "
        "block at 00:30 of Week's first day lacks its move up while the "
        "Saturday before is unread, and after a prefetch of it answered "
        "${saturdayEntry ? "holding an A entry ending at 23:55 still lacks "
                  "it" : "holding no A entry holds it"}", (tester) async {
      final semantics = tester.ensureSemantics();
      final entries = <CalendarEntry<String>>[
        booked("M", at(sunday, 0, 30), at(sunday, 1, 30), onA),
        if (saturdayEntry)
          booked("S", at(saturdayBefore, 23), at(saturdayBefore, 23, 55), onA),
      ];
      final source = HeldReads();
      final store = cachingOver(source, 0);
      final host = BookingHost(
        store,
        policy: bufferRule(),
        weekdays: fromSunday,
        slotMinutes: 30,
        writes: false,
      );
      final answered = <int>{};
      await pumpAnswered(tester, host, source, entries, answered);
      final up = moveActionId("Move up");
      final down = moveActionId("Move down");
      final block = blockFinder("M", sunday);
      // Setup sanity: the block advertises its other moves.
      expect(nearestActions(tester, block), contains(down));
      expect(nearestActions(tester, block), isNot(contains(up)));
      expect(readsDay(source, saturdayBefore), isFalse);
      store.prefetch(saturdayBefore, saturdayBefore);
      await tester.pump();
      await answerReads(tester, source, entries, answered);
      await tester.pump();
      expect(
        nearestActions(tester, block),
        saturdayEntry ? isNot(contains(up)) : contains(up),
      );
      semantics.dispose();
    });
  }

  testWidgets("RV21 a store write on a day the grid does not show, no drag "
      "running, asks the drop gate nothing under NoOverlapsPolicy and under "
      "the per-resource policy alone, and four semantics asks per block "
      "under the buffer rule", (tester) async {
    for (final (name, policy, expected)
        in <(String, CalendarEditPolicy<String>, int)>[
          ("no overlaps", const NoOverlapsPolicy<String>(), 0),
          ("per resource", perStylist, 0),
          ("buffer", bufferRule(), 12),
        ]) {
      final store = storeOf(<CalendarEntry<String>>[
        booked("P", at(tuesday, 10), at(tuesday, 11), onA),
        booked("Q", at(wednesday, 12), at(wednesday, 13), onA),
        booked("R", at(thursday, 14), at(thursday, 15), onB),
        booked(
          "far",
          at(DateTime(2026, 5, 20), 10),
          at(DateTime(2026, 5, 20), 11),
          onA,
        ),
      ]);
      final host = BookingHost(store, policy: policy);
      await host.pump(tester);
      final gates = debugDropGateCount;
      await store.requestMove(
        booked(
          "far",
          at(DateTime(2026, 5, 21), 10),
          at(DateTime(2026, 5, 21), 11),
          onA,
        ),
      );
      await tester.pumpAndSettle();
      expect(debugDropGateCount - gates, expected, reason: name);
    }
  });

  testWidgets("RV22 under A's availability a block on A moved past A's "
      "hours requests nothing and shows at its stored times, and one on B "
      "lands there", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("A1", at(monday, 10), at(monday, 11), onA),
      booked("B1", at(monday, 12), at(monday, 13), onB),
    ]);
    final host = BookingHost(store, policy: availableA());
    await host.pump(tester);
    final before = tester.getRect(blockFinder("A1", monday));
    await moveOnto(
      tester,
      blockFinder("A1", monday),
      slotRect(tester, tuesday, 17 * 60 + 30),
    );
    expect(host.requests, isEmpty);
    expect(
      store.storedEntry("A1"),
      booked("A1", at(monday, 10), at(monday, 11), onA),
    );
    expect(near(tester.getRect(blockFinder("A1", monday)), before), isTrue);
    await moveOnto(
      tester,
      blockFinder("B1", monday),
      slotRect(tester, tuesday, 17 * 60 + 30),
    );
    expect(
      store.storedEntry("B1"),
      booked("B1", at(tuesday, 17, 30), at(tuesday, 18, 30), onB),
    );
  });

  testWidgets("RV23 under A's notice of 24 hours and B's of 2, a block on A "
      "moved to this afternoon requests nothing and one on B lands; past a "
      "horizon of 30 days neither move lands, and with no horizon both "
      "do", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("A1", at(tuesday, 10), at(tuesday, 11), onA),
      booked("B1", at(tuesday, 12), at(tuesday, 13), onB),
    ]);
    final host = BookingHost(store, policy: windowed(30), time: at(monday, 8));
    await host.pump(tester);
    await moveOnto(
      tester,
      blockFinder("A1", tuesday),
      slotRect(tester, monday, 15 * 60),
    );
    expect(host.requests, isEmpty);
    expect(
      store.storedEntry("A1"),
      booked("A1", at(tuesday, 10), at(tuesday, 11), onA),
    );
    await moveOnto(
      tester,
      blockFinder("B1", tuesday),
      slotRect(tester, monday, 15 * 60),
    );
    expect(
      store.storedEntry("B1"),
      booked("B1", at(monday, 15), at(monday, 16), onB),
    );
  });

  testWidgets("RV23b past the horizon: in the week of 2026-05-18 blocks on A "
      "and B moved to the 31st day after today request nothing, and land "
      "under windows with no horizon", (tester) async {
    final weekStart = DateTime(2026, 5, 18);
    final stored = DateTime(2026, 5, 20);
    final moved = DateTime(2026, 5, 21);
    final store = storeOf(<CalendarEntry<String>>[
      booked("A2", at(stored, 10), at(stored, 11), onA),
      booked("B2", at(stored, 12), at(stored, 13), onB),
    ]);
    final host = BookingHost(
      store,
      day: stored,
      policy: windowed(30),
      time: at(monday, 8),
    );
    await host.pump(tester);
    for (final id in const <String>["A2", "B2"]) {
      await moveOnto(
        tester,
        blockFinder(id, stored),
        slotRect(tester, moved, 10 * 60, weekStart),
      );
    }
    expect(host.requests, isEmpty);
    host.policy.value = windowed(null);
    await tester.pumpAndSettle();
    await moveOnto(
      tester,
      blockFinder("A2", stored),
      slotRect(tester, moved, 10 * 60, weekStart),
    );
    await moveOnto(
      tester,
      blockFinder("B2", stored),
      slotRect(tester, moved, 14 * 60, weekStart),
    );
    expect(
      store.storedEntry("A2"),
      booked("A2", at(moved, 10), at(moved, 11), onA),
    );
    expect(
      store.storedEntry("B2"),
      booked("B2", at(moved, 14), at(moved, 15), onB),
    );
  });

  testWidgets("RV24 under A's availability, Month's long press and createOn "
      "on a Saturday A has no hours create nothing and report the refusal "
      "of the hours' first step, booking A, as the schedule check refuses "
      "it as unavailable", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    final policy = availableA();
    final host = BookingHost(
      store,
      view: CalendarViewKind.month,
      policy: policy,
      createResources: onA,
    );
    await host.pump(tester);
    await tester.longPress(find.byKey(monthStripKey(saturday)));
    await tester.pumpAndSettle();
    await host.controller.createOn(saturday, globalRect: Rect.zero);
    await tester.pumpAndSettle();
    final first = rangeOf(at(saturday, 0), at(saturday, 0, 15));
    expect(host.creates, isEmpty);
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(first.start, first.end, isAllDay: false),
      rules: CalendarEditRules<String>(
        policy: policy,
        hours: CalendarDayHours.allDay,
        slotMinutes: CalendarDates.defaultSlotMinutes,
      ),
      now: CalendarNow(time: host.time, today: monday),
      resources: onA,
      booked: store,
    );
    expect(check.problems, const <CalendarScheduleProblem>[
      CalendarScheduleUnavailable(stylistA, atEnd: false),
    ]);
    final refusal = CalendarCreateRefusal(
      day: saturday,
      range: first,
      problems: check.problems,
    );
    expect(host.refusals, <CalendarCreateRefusal>[refusal, refusal]);
  });

  testWidgets("RV25 under A's availability, Agenda's gap rows offer A no add "
      "on a weekend and A's first available slot on a weekday, and each new "
      "minute tests no step of a closed day's row and a weekday's 09:00 "
      "alone, and none with no rule", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    final host = BookingHost(
      store,
      view: CalendarViewKind.agenda,
      day: monday,
      policy: availableA(),
      createResources: onA,
    );
    await host.pump(tester);
    expect(find.byKey(dayListGapKey(saturday, 0)), findsOneWidget);
    expect(offersAdd(saturday, 0), isFalse);
    expect(addIn(monday, 0, 9 * 60), findsOneWidget);

    // The gap rows built, each of a day with no entry: a weekend's day
    // holds no start A's availability admits, and a weekday's first is
    // 09:00, the one step tested.
    var expected = 0;
    var weekendRows = 0;
    for (var offset = -60; offset <= 60; offset++) {
      final day = CalendarDates.addDays(monday, offset);
      if (find
          .byKey(dayListGapKey(day, 0), skipOffstage: false)
          .evaluate()
          .isEmpty) {
        continue;
      }
      if (day.weekday >= DateTime.saturday) {
        weekendRows++;
      } else {
        expected++;
      }
    }
    // Setup sanity: the week's seven rows are among them.
    expect(expected, greaterThanOrEqualTo(5));
    expect(weekendRows, greaterThanOrEqualTo(2));
    var before = debugOverlapCandidateCount;
    final timelines = debugSlotWalkTimelineCount;
    await tickTo(tester, host, at(monday, 6, 1));
    expect(debugOverlapCandidateCount - before, expected);
    // Each weekday row's walk answers at its first slot reaching the entry
    // test, and each weekend row's tests none, so none sorts its read.
    expect(debugSlotWalkTimelineCount - timelines, 0);

    host.policy.value = perStylist;
    await tester.pumpAndSettle();
    before = debugOverlapCandidateCount;
    await tickTo(tester, host, at(monday, 6, 2));
    expect(debugOverlapCandidateCount - before, 0);
  });

  testWidgets("RV26 over a store reading the source's hours, a block on A "
      "moved past A's hours there requests nothing and shows at its stored "
      "times, and one on B lands there", (tester) async {
    final rig = SalonRig(<CalendarEntry<String>>[
      booked("A1", at(monday, 10), at(monday, 11), onA),
      booked("B1", at(monday, 12), at(monday, 13), onB),
    ]);
    final host = BookingHost(rig.store, policy: salonPolicy());
    await host.pump(tester);
    // Setup sanity: the store read the source's availability.
    expect(rig.source.availabilityReadsNow, isNotEmpty);
    final before = tester.getRect(blockFinder("A1", monday));
    await moveOnto(
      tester,
      blockFinder("A1", monday),
      slotRect(tester, tuesday, 17 * 60 + 30),
    );
    expect(host.requests, isEmpty);
    expect(
      rig.store.storedEntry("A1"),
      booked("A1", at(monday, 10), at(monday, 11), onA),
    );
    expect(near(tester.getRect(blockFinder("A1", monday)), before), isTrue);
    await moveOnto(
      tester,
      blockFinder("B1", monday),
      slotRect(tester, tuesday, 17 * 60 + 30),
    );
    expect(host.requests, hasLength(1));
    expect(
      rig.store.storedEntry("B1"),
      booked("B1", at(tuesday, 17, 30), at(tuesday, 18, 30), onB),
    );
  });

  testWidgets("RV27 over a store reading the source's hours, createOn "
      "reports A's first available step, and Agenda's gap rows offer A's "
      "first available slot on a weekday and no add on a Saturday A has no "
      "hours", (tester) async {
    final rig = SalonRig(<CalendarEntry<String>>[]);
    final host = BookingHost(
      rig.store,
      policy: salonPolicy(),
      createResources: onA,
    );
    await host.pump(tester);
    await host.controller.createOn(monday, globalRect: Rect.zero);
    await tester.pumpAndSettle();
    expect(host.ranges, <CalendarCreateRange>[
      rangeOf(at(monday, 9), at(monday, 9, 15)),
    ]);
    expect(host.creates.single.resources, onA);

    final agendaRig = SalonRig(<CalendarEntry<String>>[]);
    final agenda = BookingHost(
      agendaRig.store,
      view: CalendarViewKind.agenda,
      day: monday,
      policy: salonPolicy(),
      createResources: onA,
    );
    await agenda.pump(tester);
    expect(addIn(monday, 0, 9 * 60), findsOneWidget);
    expect(find.byKey(dayListGapKey(saturday, 0)), findsOneWidget);
    expect(offersAdd(saturday, 0), isFalse);
  });

  group("RV28 an availability change announced mid-drag", () {
    testWidgets("A's time off over the placement held, released after a "
        "pump, requests nothing", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[
        booked("A1", at(monday, 10), at(monday, 11), onA),
      ]);
      final host = BookingHost(rig.store, policy: salonPolicy());
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("A1", monday),
        slotRect(tester, tuesday, 10 * 60),
      );
      final reads = rig.source.readsNow.length;
      rig.announceA(tuesday, <CalendarDatedHours>[
        CalendarTimeOff(
          tuesday,
          hours: <CalendarDayHours>[CalendarDayHours(9 * 60, 13 * 60)],
        ),
      ]);
      // Setup sanity: the announcement read Tuesday's availability again.
      expect(rig.source.readsNow, hasLength(reads + 1));
      expect(rig.source.availabilityReadsNow, hasLength(reads + 1));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.requests, isEmpty);
      expect(
        rig.store.storedEntry("A1"),
        booked("A1", at(monday, 10), at(monday, 11), onA),
      );
    });

    testWidgets("A's extra hours over the placement held, released after a "
        "pump, land the move", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[
        booked("A1", at(monday, 10), at(monday, 11), onA),
      ]);
      final host = BookingHost(rig.store, policy: salonPolicy());
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("A1", monday),
        slotRect(tester, tuesday, 17 * 60 + 30),
      );
      rig.announceA(tuesday, <CalendarDatedHours>[
        CalendarExtraHours(tuesday, <CalendarDayHours>[
          CalendarDayHours(17 * 60, 19 * 60),
        ]),
      ]);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.requests, hasLength(1));
      expect(
        rig.store.storedEntry("A1"),
        booked("A1", at(tuesday, 17, 30), at(tuesday, 18, 30), onA),
      );
    });
  });

  testWidgets("RV29 an availability change announced after Agenda's gap rows "
      "are built moves Monday's add to A's new first available slot", (
    tester,
  ) async {
    final rig = SalonRig(<CalendarEntry<String>>[]);
    final host = BookingHost(
      rig.store,
      view: CalendarViewKind.agenda,
      day: monday,
      policy: salonPolicy(),
      createResources: onA,
    );
    await host.pump(tester);
    expect(addIn(monday, 0, 9 * 60), findsOneWidget);
    rig.announceA(monday, <CalendarDatedHours>[
      CalendarTimeOff(
        monday,
        hours: <CalendarDayHours>[CalendarDayHours(9 * 60, 13 * 60)],
      ),
    ]);
    await tester.pumpAndSettle();
    expect(addIn(monday, 0, 13 * 60), findsOneWidget);
    expect(addIn(monday, 0, 9 * 60), findsNothing);
  });

  testWidgets("RV30 on a read day whose availability read failed, createOn "
      "and Month's semantics long press create nothing and report the "
      "refusal of the hours' first step, which the check refuses as "
      "unread, and nothing reads the day again", (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = SalonRig(<CalendarEntry<String>>[]);
    final host = BookingHost(
      rig.store,
      view: CalendarViewKind.month,
      policy: salonPolicy(),
      createResources: onA,
    );
    await host.pump(tester);
    final e = StateError("e");
    rig.source.availabilityThrown = e;
    rig.changes.add(
      CalendarAvailabilityDaysChanged<String>(thursday, thursday),
    );
    final reads = rig.source.readsNow.length;
    final availabilityReads = rig.source.availabilityReadsNow.length;
    // Setup sanity: the announcement's read failed and marked Thursday.
    expect(rig.store.readFailed(thursday), isTrue);
    expect(rig.store.isRead(thursday), isTrue);
    // A later read of Thursday records both of its calls.
    rig.source.availabilityThrown = null;
    await tester.pump();
    await host.controller.createOn(thursday, globalRect: Rect.zero);
    await tester.pumpAndSettle();
    final first = rangeOf(at(thursday, 0), at(thursday, 0, 15));
    expect(host.refusals, hasLength(1));
    await tester.longPress(
      find.byKey(monthStripKey(thursday)),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(host.refusals, hasLength(1));
    final cell = tester.getSemantics(find.byKey(monthDayKey(thursday)));
    cell.owner!.performAction(cell.id, SemanticsAction.longPress);
    await tester.pumpAndSettle();
    expect(host.creates, isEmpty);
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(first.start, first.end, isAllDay: false),
      rules: CalendarEditRules<String>(
        policy: salonPolicy(),
        hours: CalendarDayHours.allDay,
        slotMinutes: CalendarDates.defaultSlotMinutes,
      ),
      now: CalendarNow(time: host.time, today: monday),
      resources: onA,
      booked: rig.store,
    );
    expect(check.problems, <CalendarScheduleProblem>[
      CalendarScheduleUnreadDays(thursday, thursday),
    ]);
    final refusal = CalendarCreateRefusal(
      day: thursday,
      range: first,
      problems: check.problems,
    );
    expect(host.refusals, <CalendarCreateRefusal>[refusal, refusal]);
    expect(rig.source.readsNow, hasLength(reads));
    expect(rig.source.availabilityReadsNow, hasLength(availabilityReads));
    semantics.dispose();
  });

  testWidgets("RV32 a create range let go after its booking rule came to "
      "refuse every slot, though nothing notified, creates nothing and "
      "reports the rule's refusal of the range", (tester) async {
    final counting = CountingRule(WarnsAtNine());
    final store = storeOf(<CalendarEntry<String>>[]);
    final host = BookingHost(
      store,
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        perStylist,
        counting,
      ]),
      createResources: onA,
    );
    await host.pump(tester);
    final gesture = await rangeThrough(tester, <Offset>[
      slotRect(tester, thursday, 10 * 60).center,
      slotRect(tester, thursday, 11 * 60).center,
    ]);
    counting.inner = const RefusesAll();
    final asked = counting.rangeAsks.value;
    await gesture.up();
    await tester.pumpAndSettle();
    // Setup sanity: the release asked the rule.
    expect(counting.rangeAsks.value, greaterThan(asked));
    expect(host.creates, isEmpty);
    expect(host.refusals, <CalendarCreateRefusal>[
      CalendarCreateRefusal(
        day: thursday,
        range: rangeOf(at(thursday, 10), at(thursday, 11, 15)),
        problems: const <CalendarScheduleProblem>[CalendarScheduleRefused()],
      ),
    ]);
  });

  group("RV31 over a store reading the source's hours, every grid gesture "
      "and Month's long press keep A within A's hours", () {
    testWidgets("Week: an A block's end let go past A's hours requests "
        "nothing, one let go before their end lands, and a B block's lands "
        "past them", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[
        booked("A1", at(monday, 15), at(monday, 16), onA),
        booked("B1", at(tuesday, 15), at(tuesday, 16), onB),
      ]);
      final host = BookingHost(rig.store, policy: salonPolicy());
      await host.pump(tester);
      // Setup sanity: the store read the source's availability.
      expect(rig.source.availabilityReadsNow, isNotEmpty);
      Future<void> endAt(String id, DateTime day, int minute) async {
        final to = slotRect(tester, day, minute);
        final gesture = await holdEndAt(
          tester,
          blockFinder(id, day),
          Offset(to.center.dx, to.bottom - 2.0),
        );
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await endAt("A1", monday, 17 * 60 + 30);
      expect(host.requests, isEmpty);
      expect(
        rig.store.storedEntry("A1"),
        booked("A1", at(monday, 15), at(monday, 16), onA),
      );
      await endAt("A1", monday, 16 * 60 + 30);
      expect(
        rig.store.storedEntry("A1"),
        booked("A1", at(monday, 15), at(monday, 16, 45), onA),
      );
      await endAt("B1", tuesday, 17 * 60 + 30);
      expect(
        rig.store.storedEntry("B1"),
        booked("B1", at(tuesday, 15), at(tuesday, 17, 45), onB),
      );
    });

    testWidgets("Week: a create drag on A through A's end holds at it and a "
        "slot press past it starts nothing, where on B both start a "
        "create", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[]);
      final host = BookingHost(
        rig.store,
        policy: salonPolicy(),
        createResources: onB,
      );
      await host.pump(tester);
      final drag = <Offset>[
        slotRect(tester, monday, 16 * 60).center,
        slotRect(tester, monday, 16 * 60 + 45).center,
        slotRect(tester, monday, 17 * 60 + 30).center,
      ];
      final press = slotTop(tester, monday, 18 * 60);
      await createThrough(tester, drag);
      await pressSlot(tester, press);
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(monday, 16), at(monday, 17, 45)),
        rangeOf(at(monday, 18), at(monday, 18, 15)),
      ]);
      host.creates.clear();
      host.resources.value = onA;
      await tester.pumpAndSettle();
      await createThrough(tester, drag);
      await pressSlot(tester, press);
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(monday, 16), at(monday, 17)),
      ]);
    });

    testWidgets("Day: an A block moved past A's hours requests nothing, and "
        "a B block lands there", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[
        booked("A1", at(monday, 10), at(monday, 11), onA),
        booked("B1", at(monday, 12), at(monday, 13), onB),
      ]);
      final host = BookingHost(
        rig.store,
        view: CalendarViewKind.day,
        day: monday,
        policy: salonPolicy(),
      );
      await host.pump(tester);
      await moveOnto(
        tester,
        blockFinder("A1", monday),
        slotRect(tester, monday, 17 * 60 + 30, monday),
      );
      expect(host.requests, isEmpty);
      expect(
        rig.store.storedEntry("A1"),
        booked("A1", at(monday, 10), at(monday, 11), onA),
      );
      await moveOnto(
        tester,
        blockFinder("B1", monday),
        slotRect(tester, monday, 17 * 60 + 30, monday),
      );
      expect(host.requests, hasLength(1));
      expect(
        rig.store.storedEntry("B1"),
        booked("B1", at(monday, 17, 30), at(monday, 18, 30), onB),
      );
    });

    testWidgets("Month: a long press on a read day reports A's first "
        "available step, which A's hours there move", (tester) async {
      final rig = SalonRig(<CalendarEntry<String>>[]);
      final host = BookingHost(
        rig.store,
        view: CalendarViewKind.month,
        policy: salonPolicy(),
        createResources: onA,
      );
      await host.pump(tester);
      // Setup sanity: Thursday is read.
      expect(rig.store.isRead(thursday), isTrue);
      await tester.longPress(find.byKey(monthStripKey(thursday)));
      await tester.pumpAndSettle();
      rig.announceA(thursday, <CalendarDatedHours>[
        CalendarTimeOff(
          thursday,
          hours: <CalendarDayHours>[CalendarDayHours(9 * 60, 13 * 60)],
        ),
      ]);
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(monthStripKey(thursday)));
      await tester.pumpAndSettle();
      expect(host.ranges, <CalendarCreateRange>[
        rangeOf(at(thursday, 9), at(thursday, 9, 15)),
        rangeOf(at(thursday, 13), at(thursday, 13, 15)),
      ]);
    });
  });
}
