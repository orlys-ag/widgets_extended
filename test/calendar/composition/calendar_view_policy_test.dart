/// The calendar's edit policy: what each answer limits in Week, Day, Month
/// and Agenda, a policy change and a new minute during a gesture, a create
/// range's earliest start as the minute moves, an answer that throws, a
/// day limit under 1, Month's long press under store hours off the slot
/// grid, and the per-pair answer on overlaps in Month, Agenda, Week and
/// Day.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/history_lock_policy.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';
import 'package:widgets_extended/calendar/presentation/calendar_activity_indicator.dart';
import 'package:widgets_extended/calendar/presentation/calendar_builders.dart';
import 'package:widgets_extended/calendar/views/create_details.dart'
    show CalendarCreateRefusal;
import 'package:widgets_extended/calendar/views/day_list.dart'
    show DayList, dayListGapKey;
import 'package:widgets_extended/calendar/views/entry_split.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/move_request.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart';
import 'package:widgets_extended/calendar/views/view_details.dart';

import '../../scheduling/dst_days.dart';
import '../edit_policies.dart';
import '../recording_errors.dart';

final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);
final DateTime wednesday = DateTime(2026, 4, 22);
final DateTime thursday = DateTime(2026, 4, 23);
final DateTime friday = DateTime(2026, 4, 24);

/// A host's own reason a change is refused.
final class _NotAtFourteen extends CalendarScheduleProblem {
  const _NotAtFourteen();

  @override
  bool get atEnd {
    return false;
  }
}

/// Refuses, with [_NotAtFourteen], a change starting at 14:00, overriding
/// no other member, and records the start of each change it is asked
/// about in [starts]. Compared by identity.
final class _RefusesFourteen extends CalendarEditPolicy<String> {
  _RefusesFourteen();

  final List<DateTime> starts = <DateTime>[];

  @override
  List<CalendarScheduleProblem> refusalsOf(
    CalendarChange<String> change,
    CalendarNow now,
  ) {
    starts.add(change.start);
    return change.start.hour == 14 && change.start.minute == 0
        ? const <CalendarScheduleProblem>[_NotAtFourteen()]
        : const <CalendarScheduleProblem>[];
  }
}

/// [hour]:[minute]:[second] on [day].
DateTime at(DateTime day, int hour, [int minute = 0, int second = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute, second);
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
/// wide and 2000 tall, where Week's and Day's grids show every slot of the
/// day, marking [today] as today, or with none the clock's day. Its clock,
/// a function made anew in each build, reads [time]; its policy is
/// [policy]'s and edit mode [editable]'s, each of which builds it again
/// when set, as a change of [rebuilds] does. It records each
/// create it reports in [creates], each tap in [taps], the last details
/// each card is built with in [cards], the id of each card it builds in
/// [cardsBuilt], and each add button's details in [adds]; it hands each
/// move and resize to [onMoveRequest].
class Host {
  Host(
    this.store, {
    required this.view,
    required this.day,
    required this.time,
    CalendarEditPolicy<String>? policy,
    this.today,
    this.onMoveRequest,
  }) : policy = ValueNotifier<CalendarEditPolicy<String>?>(policy);

  final MoveRecordingStore store;
  final CalendarViewKind view;
  final DateTime day;
  final DateTime? today;
  final Future<void> Function(CalendarMoveRequest<String> request)?
  onMoveRequest;

  /// What the calendar's clock reads.
  DateTime time;

  final ValueNotifier<CalendarEditPolicy<String>?> policy;
  final ValueNotifier<bool> editable = ValueNotifier<bool>(true);

  /// Builds the calendar again with nothing else changed, as a host's own
  /// rebuild does, whenever its value changes.
  final ValueNotifier<int> rebuilds = ValueNotifier<int>(0);

  final List<CalendarCreateRange> creates = <CalendarCreateRange>[];
  final List<CalendarCreateRefusal> refusals = <CalendarCreateRefusal>[];
  final List<CalendarEntryTapDetails<String>> taps =
      <CalendarEntryTapDetails<String>>[];
  final Map<String, CalendarCardDetails> cards =
      <String, CalendarCardDetails>{};
  final List<String> cardsBuilt = <String>[];
  final List<CalendarAddButtonDetails> adds = <CalendarAddButtonDetails>[];

  late final CalendarController controller = CalendarController(
    view: view,
    selectedDay: day,
  );

  Future<void> pump(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 2000.0);
    addTearDown(tester.view.reset);
    addTearDown(controller.dispose);
    addTearDown(policy.dispose);
    addTearDown(editable.dispose);
    addTearDown(rebuilds.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            policy,
            editable,
            rebuilds,
          ]),
          builder: (context, child) {
            return CalendarView<String>(
              key: ObjectKey(this),
              store: store,
              controller: controller,
              clock: () {
                return time;
              },
              editable: editable.value,
              showsAgendaGapRows: true,
              editPolicy: policy.value,
              today: today,
              cardBuilder: (context, entry, details) {
                cards[entry.entry.id!] = details;
                cardsBuilt.add(entry.entry.id!);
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
              onEntryTap: taps.add,
              onCreateRange: (details) async {
                creates.add(details.range);
              },
              onCreateRefused: refusals.add,
              onMoveRequest: onMoveRequest,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// The block of [id]'s piece on [day], or with no [day] its one block.
Finder blockFinder(String id, [DateTime? day]) {
  if (day != null) {
    return find.byKey(blockKey(id, day));
  }
  return find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value.startsWith("block-$id@");
  });
}

/// The all-day strip's bar of [id].
Finder barFinder(String id) {
  return find.byKey(allDayBarKey(id));
}

/// The drag handle of what [finder] finds.
BoardDelayedDragHandle handleOf(WidgetTester tester, Finder finder) {
  return tester.widget<BoardDelayedDragHandle>(
    find.descendant(of: finder, matching: find.byType(BoardDelayedDragHandle)),
  );
}

/// The one timed grid's viewport.
RenderBoardViewport<GridKey> gridViewport(WidgetTester tester) {
  return tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
}

/// The grid row of the slot holding [minute] in the one timed grid shown
/// now: its board's row count less its slot rows and the room below them,
/// plus the slots from its hours' start.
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

/// Week's grid column of [day], Monday's being 1; Day's one column is 1.
int colOf(DateTime day, {bool week = true}) {
  return week
      ? 1 + CalendarDates.weekdayColumnOfDay(CalendarDates.dayNumber(day))
      : 1;
}

/// The global centre of the grid's slot holding [minute] in [day]'s
/// column.
Offset slotCenter(
  WidgetTester tester,
  DateTime day,
  int minute, {
  bool week = true,
}) {
  final viewport = gridViewport(tester);
  return viewport.localToGlobal(
    viewport.rectOfCell(rowOf(minute), colOf(day, week: week))!.center,
  );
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

/// Selects the block found by [finder] with a long press let go in place.
Future<void> select(WidgetTester tester, Finder finder) async {
  final gesture = await lift(tester, tester.getCenter(finder));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// A mouse press at [from] dragged to [to] in two steps, a frame after
/// each; returns the gesture still held.
Future<TestGesture> holdRange(
  WidgetTester tester,
  Offset from,
  Offset to,
) async {
  final gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  return gesture;
}

/// Presses [at] with a touch, holds it past a long press and lets go.
Future<void> hold(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await gesture.up();
  await tester.pumpAndSettle();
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

/// The ids of the board's four move actions, by their default labels.
final Set<int> moveActionIds = <int>{
  for (final label in const <String>[
    "Move up",
    "Move down",
    "Move left",
    "Move right",
  ])
    CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: label)),
};

/// Whether [a] and [b] lie within 1 px of each other on every edge.
bool near(Rect a, Rect b) {
  return (a.left - b.left).abs() <= 1.0 &&
      (a.top - b.top).abs() <= 1.0 &&
      (a.right - b.right).abs() <= 1.0 &&
      (a.bottom - b.bottom).abs() <= 1.0;
}

/// The global rect of the grid's slot holding [minute] in [day]'s column.
Rect slotRect(
  WidgetTester tester,
  DateTime day,
  int minute, {
  bool week = true,
}) {
  final viewport = gridViewport(tester);
  final cell = viewport.rectOfCell(rowOf(minute), colOf(day, week: week))!;
  return Rect.fromPoints(
    viewport.localToGlobal(cell.topLeft),
    viewport.localToGlobal(cell.bottomRight),
  );
}

/// Whether [rect] lies within [column]'s horizontal extent, to half a
/// pixel.
bool inColumn(Rect rect, Rect column) {
  return rect.left >= column.left - 0.5 && rect.right <= column.right + 0.5;
}

/// Whether the horizontal extents of [a] and [b] share no more than half a
/// pixel.
bool apart(Rect a, Rect b) {
  return a.right <= b.left + 0.5 || b.right <= a.left + 0.5;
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

/// PV2's entries: P on Monday from 10:00 to 11:00, to move onto Q's time
/// on Tuesday from 10:00 to 12:00; R on Wednesday from 08:00 to 09:00, to
/// resize across S from 09:30 to 10:30; T on Thursday from 10:00 to 11:00,
/// for a create range to cross; and U on Friday from 09:10 to 10:00.
List<CalendarEntry<String>> pv2Entries() {
  return <CalendarEntry<String>>[
    entryOf("P", at(monday, 10), at(monday, 11)),
    entryOf("Q", at(tuesday, 10), at(tuesday, 12)),
    entryOf("R", at(wednesday, 8), at(wednesday, 9)),
    entryOf("S", at(wednesday, 9, 30), at(wednesday, 10, 30)),
    entryOf("T", at(thursday, 10), at(thursday, 11)),
    entryOf("U", at(friday, 9, 10), at(friday, 10)),
  ];
}

/// An editable Week of Tuesday over [pv2Entries], given no policy.
Future<Host> pumpPv2Week(WidgetTester tester) async {
  final host = Host(
    storeOf(pv2Entries()),
    view: CalendarViewKind.week,
    day: tuesday,
    time: at(monday, 8),
  );
  await host.pump(tester);
  return host;
}

/// PV1's policy: no move of A and the all-day A2, the end's edge alone of
/// B, no edit of C, no delete of D, and on Thursday an earliest start of
/// 10:00.
ScriptedEditPolicy<String> pv1Policy() {
  return ScriptedEditPolicy<String>(
    unmovable: const <String>{"A", "A2"},
    edges: const <String, CalendarResizeEdges>{"B": CalendarResizeEdges.end},
    uneditable: const <String>{"C"},
    undeletable: const <String>{"D"},
    earliestStarts: <DateTime, DateTime?>{thursday: at(thursday, 10)},
  );
}

/// The key of each block or bar that builds again during [body], once per
/// build: [debugOnRebuildDirtyWidget] reports each build of the
/// [BoardDelayedDragHandle] that every block and bar holds, and the key is
/// that of the nearest widget above it keyed by a string, the block's or
/// the bar's own.
Future<List<String>> rebuiltBlocks(Future<void> Function() body) async {
  final rebuilt = <String>[];
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    if (element.widget is! BoardDelayedDragHandle) {
      return;
    }
    element.visitAncestorElements((ancestor) {
      final key = ancestor.widget.key;
      if (key is ValueKey<String>) {
        rebuilt.add(key.value);
        return false;
      }
      return true;
    });
  };
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return rebuilt;
}

/// Moves [host]'s clock to [time] and lets the calendar's minute timer
/// run, and the frame it schedules.
Future<void> tickTo(WidgetTester tester, Host host, DateTime time) async {
  host.time = time;
  await tester.pump(const Duration(minutes: 1));
  await tester.pump();
}

/// Whether a rect lies within 1 px of [expected] on every edge.
Matcher nearRect(Rect expected) {
  return _NearRect(expected);
}

class _NearRect extends Matcher {
  const _NearRect(this.expected);

  final Rect expected;

  @override
  bool matches(Object? item, Map<dynamic, dynamic> matchState) {
    if (item is! Rect) {
      return false;
    }
    return (item.left - expected.left).abs() <= 1.0 &&
        (item.top - expected.top).abs() <= 1.0 &&
        (item.right - expected.right).abs() <= 1.0 &&
        (item.bottom - expected.bottom).abs() <= 1.0;
  }

  @override
  Description describe(Description description) {
    return description.add("within 1 px of $expected");
  }
}

/// A data source that answers each read at once with the entries having
/// any part in its days, and holds each replace in [replaces] until the
/// test completes it.
class HeldReplaces implements CalendarDataSource<String> {
  HeldReplaces(this.entries);

  final List<CalendarEntry<String>> entries;

  final List<Completer<CalendarEntry<String>>> replaces =
      <Completer<CalendarEntry<String>>>[];

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    return SynchronousFuture<List<CalendarEntry<String>>>(
      <CalendarEntry<String>>[
        for (final entry in entries)
          if (CalendarDates.dayNumber(entry.start) <= to &&
              CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
            entry,
      ],
    );
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    final completer = Completer<CalendarEntry<String>>();
    replaces.add(completer);
    return completer.future;
  }

  @override
  Future<void> delete(String id) {
    return SynchronousFuture<void>(null);
  }
}

/// A [MoveRecordingStore] whose [requestMove] records the move and throws
/// [thrown] within the call.
final class ThrowingMoveStore extends MoveRecordingStore {
  ThrowingMoveStore(List<CalendarEntry<String>> entries, this.thrown)
    : super(entries: entries);

  final Object thrown;

  @override
  Future<CalendarEntry<String>> requestMove(CalendarEntry<String> requested) {
    moves.add(requested);
    throw thrown;
  }
}

/// What [MemoryCalendarStore.onChanged] throws in MR6.
class HostFailure implements Exception {
  const HostFailure();
}

/// An editable Week of Tuesday over [store] with no
/// [CalendarView.onMoveRequest], pumped as [Host] pumps: in a view 800 wide
/// and 2000 tall, its clock at 08:00 on Monday.
Future<void> pumpWriteWeek(
  WidgetTester tester,
  CalendarStore<String> store,
) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800.0, 2000.0);
  addTearDown(tester.view.reset);
  final controller = CalendarController(
    view: CalendarViewKind.week,
    selectedDay: tuesday,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: CalendarView<String>(
        store: store,
        controller: controller,
        clock: () {
          return at(monday, 8);
        },
        editable: true,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Lifts what lies at [from] with [lift], moves the pointer to [to] and
/// lets go, then pumps a frame and one second; the pending indicator runs
/// while its entry is pending, so the frames do not settle.
///
/// An error left uncaught in the test's own zone ends the test as failed
/// ([TestWidgetsFlutterBinding] runs the test body in a zone whose handler
/// reports it), before [WidgetTester.takeException] can take it. So the
/// move and the release run in a zone of their own, which adds to
/// [uncaught] each error the futures they start leave uncaught.
Future<void> dropInZone(
  WidgetTester tester,
  Offset from,
  Offset to,
  List<Object> uncaught,
) async {
  final gesture = await lift(tester, from);
  await runZonedGuarded(
    () async {
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
    },
    (error, stackTrace) {
      uncaught.add(error);
    },
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets("PV1 each answer limits its gestures in Week, Month and "
      "Agenda, and out of edit mode nothing moves", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      entryOf("A", at(wednesday, 14), at(wednesday, 15)),
      entryOf("A2", wednesday, thursday, isAllDay: true),
      entryOf("B", at(tuesday, 10), at(tuesday, 11)),
      entryOf("C", at(tuesday, 13), at(tuesday, 14)),
      entryOf("D", at(tuesday, 16), at(tuesday, 17)),
    ]);
    final host = Host(
      store,
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(monday, 8),
      policy: pv1Policy(),
    );
    await host.pump(tester);

    // Week: A and A2 do not move.
    expect(handleOf(tester, blockFinder("A")).enabled, isFalse);
    expect(handleOf(tester, barFinder("A2")).enabled, isFalse);
    expect(handleOf(tester, blockFinder("B")).enabled, isTrue);
    var gesture = await liftTo(
      tester,
      tester.getCenter(blockFinder("A")),
      slotCenter(tester, wednesday, 18 * 60),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    gesture = await liftTo(
      tester,
      tester.getCenter(barFinder("A2")),
      tester.getCenter(find.byKey(allDayCellKey(friday))),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.moves, isEmpty);

    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      nearestActions(
        tester,
        blockFinder("A"),
      ).toSet().intersection(moveActionIds),
      isEmpty,
    );
    expect(
      nearestActions(
        tester,
        blockFinder("B"),
      ).toSet().intersection(moveActionIds),
      isNotEmpty,
    );
    semantics.dispose();
    await tester.pump();

    // B resizes by its end alone.
    await select(tester, blockFinder("B"));
    expect(find.byKey(blockGripKey("B", AxisDirection.down)), findsOneWidget);
    expect(find.byKey(blockGripKey("B", AxisDirection.up)), findsNothing);
    expect(store.moves, isEmpty);

    // A tap on C reports it read-only, and on B editable.
    await tester.tap(blockFinder("C"));
    await tester.pumpAndSettle();
    expect(host.taps.last.entry.id, "C");
    expect(host.taps.last.editable, isFalse);
    await tester.tap(blockFinder("B"));
    await tester.pumpAndSettle();
    expect(host.taps.last.entry.id, "B");
    expect(host.taps.last.editable, isTrue);

    // Thursday's creates start at 10:00 or later.
    await hold(tester, slotCenter(tester, thursday, 9 * 60));
    expect(host.creates, isEmpty);
    await hold(tester, slotCenter(tester, thursday, 10 * 60));
    // Setup sanity: a hold on a slot the policy admits creates.
    expect(host.creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(thursday, 10), end: at(thursday, 10, 15)),
    ]);

    // Month.
    host.controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(monthStripKey(thursday)));
    await tester.pumpAndSettle();
    expect(host.creates, hasLength(2));
    expect(
      CalendarDates.dayNumber(host.creates.last.start),
      CalendarDates.dayNumber(thursday),
    );
    expect(host.creates.last.start.isBefore(at(thursday, 10)), isFalse);

    // Agenda.
    final addsBefore = host.adds.length;
    host.controller.selectedDay = tuesday;
    host.controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    expect(host.cards["C"]!.onEdit, isNull);
    expect(host.cards["B"]!.onEdit, isNotNull);
    expect(host.cards["D"]!.onDelete, isNull);
    expect(host.cards["B"]!.onDelete, isNotNull);
    host.controller.selectedDay = thursday;
    await tester.pumpAndSettle();
    final thursdayAdds = <int>[
      for (final add in host.adds.sublist(addsBefore))
        if (CalendarDates.dayNumber(add.day) ==
            CalendarDates.dayNumber(thursday))
          add.startMinute,
    ];
    // Setup sanity: Thursday's gap rows built their buttons.
    expect(thursdayAdds, isNotEmpty);
    expect(thursdayAdds, everyElement(greaterThanOrEqualTo(600)));

    // Setup sanity: in edit mode B moves.
    host.controller.selectedDay = tuesday;
    host.controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    gesture = await liftTo(
      tester,
      tester.getCenter(blockFinder("B")),
      slotCenter(tester, friday, 10 * 60 + 30),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.moves, hasLength(1));

    // Out of edit mode nothing moves.
    host.editable.value = false;
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Board<GridKey, GridShape<String>>>(
            find.byType(Board<GridKey, GridShape<String>>),
          )
          .drag!
          .enabled,
      isFalse,
    );
    gesture = await liftTo(
      tester,
      tester.getCenter(blockFinder("B")),
      slotCenter(tester, friday, 14 * 60),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.moves, hasLength(1));
  });

  group("PV2 with no policy entries share time", () {
    testWidgets("a move onto another entry's time is stored there, the two "
        "blocks side by side in its day's column", (tester) async {
      final host = await pumpPv2Week(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder("P"),
        slotRect(tester, tuesday, 10 * 60 + 30),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        host.store.storedEntry("P"),
        entryOf("P", at(tuesday, 10, 30), at(tuesday, 11, 30)),
      );
      final column = slotRect(tester, tuesday, 10 * 60);
      final moved = tester.getRect(blockFinder("P"));
      final occupant = tester.getRect(blockFinder("Q"));
      expect(inColumn(moved, column), isTrue);
      expect(inColumn(occupant, column), isTrue);
      expect(apart(moved, occupant), isTrue);
    });

    testWidgets("an end handle dragged across a neighbour stores the end it "
        "is let go at", (tester) async {
      final host = await pumpPv2Week(tester);
      await select(tester, blockFinder("R"));
      final block = tester.getRect(blockFinder("R"));
      final from = Offset(block.center.dx, block.bottom - 2.0);
      final to = Offset(
        from.dx,
        slotRect(tester, wednesday, 10 * 60 + 45).bottom - 2.0,
      );
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        host.store.storedEntry("R"),
        entryOf("R", at(wednesday, 8), at(wednesday, 11)),
      );
    });

    testWidgets("a create range dragged across an entry reports the range "
        "it is dragged over", (tester) async {
      final host = await pumpPv2Week(tester);
      final gesture = await holdRange(
        tester,
        slotCenter(tester, thursday, 9 * 60),
        slotCenter(tester, thursday, 11 * 60 + 45),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, <CalendarCreateRange>[
        CalendarCreateRange(start: at(thursday, 9), end: at(thursday, 12)),
      ]);
    });

    testWidgets("a press on the free part of a slot an entry shares creates "
        "that slot", (tester) async {
      final host = await pumpPv2Week(tester);
      final nine = slotRect(tester, friday, 9 * 60);
      final free = Offset(nine.center.dx, nine.top + 2.0);
      // Setup sanity: the press lies above U's block, over no item.
      expect(free.dy, lessThan(tester.getRect(blockFinder("U")).top));
      await tester.longPressAt(free);
      await tester.pumpAndSettle();
      expect(host.creates, <CalendarCreateRange>[
        CalendarCreateRange(start: at(friday, 9), end: at(friday, 9, 15)),
      ]);
    });
  });

  testWidgets("PV6 with no policy a block held over another entry's time "
      "narrows it to the lane the release leaves it in, and the release "
      "lands the block beside it", (tester) async {
    await pumpPv2Week(tester);
    final before = tester.getRect(blockFinder("Q"));
    final gesture = await liftOnto(
      tester,
      blockFinder("P"),
      slotRect(tester, tuesday, 10 * 60 + 30),
    );
    await tester.pumpAndSettle();
    final held = tester.getRect(blockFinder("Q"));
    // Setup sanity: the make-room preview moved the occupant.
    expect(near(held, before), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    final occupant = tester.getRect(blockFinder("Q"));
    expect(near(occupant, held), isTrue);
    final moved = tester.getRect(blockFinder("P"));
    expect(inColumn(moved, slotRect(tester, tuesday, 10 * 60)), isTrue);
    expect(apart(moved, occupant), isTrue);
  });

  group("PV3", () {
    const changed = NoOverlapsPolicy<String>();

    /// Entries after Monday, the clock's day: M and R to move and resize,
    /// and N across Tuesday's midnight.
    List<CalendarEntry<String>> entries() {
      return <CalendarEntry<String>>[
        entryOf("M", at(tuesday, 10), at(tuesday, 11)),
        entryOf("R", at(wednesday, 10), at(wednesday, 11)),
        entryOf("N", at(tuesday, 22), at(wednesday, 2)),
      ];
    }

    Future<Host> pumpWeek(
      WidgetTester tester, {
      CalendarEditPolicy<String>? policy,
    }) async {
      final host = Host(
        storeOf(entries()),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policy,
      );
      await host.pump(tester);
      return host;
    }

    testWidgets("a new policy cancels a move, a resize, a create range and "
        "a move of a two-day entry's piece in flight, each leaving the "
        "blocks at their stored rects", (tester) async {
      // A move.
      var host = await pumpWeek(tester);
      final moved = tester.getRect(blockFinder("M"));
      var gesture = await liftTo(
        tester,
        moved.center,
        slotCenter(tester, tuesday, 14 * 60),
      );
      host.policy.value = changed;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.store.moves, isEmpty);
      expect(near(tester.getRect(blockFinder("M")), moved), isTrue);

      // A resize.
      host = await pumpWeek(tester);
      await select(tester, blockFinder("R"));
      final resized = tester.getRect(blockFinder("R"));
      final from = Offset(resized.center.dx, resized.bottom - 2.0);
      gesture = await tester.startGesture(from);
      final to = slotCenter(tester, wednesday, 12 * 60);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      // Setup sanity: the resize runs.
      expect(
        tester.getRect(blockFinder("R")).bottom,
        greaterThan(resized.bottom),
      );
      host.policy.value = changed;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.store.moves, isEmpty);
      expect(near(tester.getRect(blockFinder("R")), resized), isTrue);

      // A create range.
      host = await pumpWeek(tester);
      gesture = await holdRange(
        tester,
        slotCenter(tester, thursday, 9 * 60),
        slotCenter(tester, thursday, 11 * 60),
      );
      // Setup sanity: the range runs.
      expect(marksRange(tester), isTrue);
      host.policy.value = changed;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, isEmpty);

      // The Tuesday piece of Tuesday 22:00 to Wednesday 02:00.
      host = await pumpWeek(tester);
      final first = tester.getRect(blockFinder("N", tuesday));
      final second = tester.getRect(blockFinder("N", wednesday));
      gesture = await liftTo(
        tester,
        first.center,
        slotCenter(tester, tuesday, 18 * 60),
      );
      // Setup sanity: the lift takes the Wednesday piece away.
      expect(blockFinder("N", wednesday), findsNothing);
      host.policy.value = changed;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.store.moves, isEmpty);
      expect(near(tester.getRect(blockFinder("N", tuesday)), first), isTrue);
      expect(near(tester.getRect(blockFinder("N", wednesday)), second), isTrue);
    });

    testWidgets("a new policy cancels a move whose make-room preview holds "
        "an occupant, both blocks settling at their rects before the "
        "lift", (tester) async {
      final host = await pumpPv2Week(tester);
      final moved = tester.getRect(blockFinder("P"));
      final occupant = tester.getRect(blockFinder("Q"));
      final gesture = await liftOnto(
        tester,
        blockFinder("P"),
        slotRect(tester, tuesday, 10 * 60 + 30),
      );
      await tester.pumpAndSettle();
      // Setup sanity: the make-room preview moved the occupant.
      expect(near(tester.getRect(blockFinder("Q")), occupant), isFalse);
      host.policy.value = changed;
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.store.moves, isEmpty);
      expect(near(tester.getRect(blockFinder("P")), moved), isTrue);
      expect(near(tester.getRect(blockFinder("Q")), occupant), isTrue);
    });

    testWidgets("an equal policy, a second history lock equal to the first, "
        "and a new minute cancel no move and no create range", (tester) async {
      for (final (from, to) in <(CalendarEditPolicy<String>?, Object?)>[
        (null, const UnrestrictedEditPolicy<String>()),
        // ignore: prefer_const_constructors
        (HistoryLockPolicy<String>(), HistoryLockPolicy<String>()),
        (const HistoryLockPolicy<String>(lockEarlierToday: true), "minute"),
      ]) {
        final reason = "from $from to $to";
        Future<void> midGesture(Host host) async {
          if (to is CalendarEditPolicy<String>) {
            host.policy.value = to;
            await tester.pump();
          } else {
            host.time = host.time.add(const Duration(minutes: 1));
            await tester.pump(const Duration(minutes: 1));
          }
        }

        var host = await pumpWeek(tester, policy: from);
        final gesture = await liftTo(
          tester,
          tester.getCenter(blockFinder("M")),
          slotCenter(tester, tuesday, 14 * 60),
        );
        await midGesture(host);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(host.store.moves, hasLength(1), reason: reason);

        host = await pumpWeek(tester, policy: from);
        final range = await holdRange(
          tester,
          slotCenter(tester, thursday, 9 * 60),
          slotCenter(tester, thursday, 11 * 60),
        );
        await midGesture(host);
        await range.up();
        await tester.pumpAndSettle();
        expect(host.creates, <CalendarCreateRange>[
          CalendarCreateRange(
            start: at(thursday, 9),
            end: at(thursday, 11, 15),
          ),
        ], reason: reason);
      }
    });
  });

  testWidgets("PV4 under the lock of earlier today, a minute that passes an "
      "entry's start takes its top grip in Week and its Delete in Agenda", (
    tester,
  ) async {
    const policy = HistoryLockPolicy<String>(lockEarlierToday: true);
    final entry = entryOf("L", at(tuesday, 14), at(tuesday, 15));
    var host = Host(
      storeOf(<CalendarEntry<String>>[entry]),
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(tuesday, 13, 59),
      policy: policy,
    );
    await host.pump(tester);
    await select(tester, blockFinder("L"));
    expect(find.byKey(blockGripKey("L", AxisDirection.up)), findsOneWidget);
    host.time = at(tuesday, 14, 0, 30);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.byKey(blockGripKey("L", AxisDirection.up)), findsNothing);
    // Setup sanity: the entry is still selected.
    expect(find.byKey(blockGripKey("L", AxisDirection.down)), findsOneWidget);

    host = Host(
      storeOf(<CalendarEntry<String>>[entry]),
      view: CalendarViewKind.agenda,
      day: tuesday,
      time: at(tuesday, 13, 59),
      policy: policy,
    );
    await host.pump(tester);
    expect(host.cards["L"]!.onDelete, isNotNull);
    host.time = at(tuesday, 14, 0, 30);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(host.cards["L"]!.onDelete, isNull);
  });

  group("PV5", () {
    const lock = HistoryLockPolicy<String>(lockEarlierToday: true);

    Future<Host> pumpDay(
      WidgetTester tester, {
      required DateTime time,
      CalendarEditPolicy<String> policy = lock,
      CalendarDayHours hours = CalendarDayHours.allDay,
      List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
    }) async {
      final host = Host(
        storeOf(entries, hours: hours),
        view: CalendarViewKind.day,
        day: tuesday,
        time: time,
        policy: policy,
      );
      await host.pump(tester);
      return host;
    }

    Offset slot(WidgetTester tester, int minute) {
      return slotCenter(tester, tuesday, minute, week: false);
    }

    testWidgets("a range held at the lock's boundary takes its new start "
        "at a minute that moves it, and one whose anchor the boundary "
        "passes moves its anchor", (tester) async {
      for (final minutePasses in const <bool>[false, true]) {
        // Pressed on 15:00 and dragged up to 13:00.
        var host = await pumpDay(tester, time: at(tuesday, 13, 59, 30));
        var gesture = await holdRange(
          tester,
          slot(tester, 15 * 60),
          slot(tester, 13 * 60),
        );
        if (minutePasses) {
          host.time = at(tuesday, 14, 0, 30);
          await tester.pump(const Duration(minutes: 1));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(host.creates, <CalendarCreateRange>[
          CalendarCreateRange(
            start: minutePasses ? at(tuesday, 14, 15) : at(tuesday, 14),
            end: at(tuesday, 15, 15),
          ),
        ], reason: "upward, minute passes: $minutePasses");

        // Pressed on 14:00 and dragged down to 15:00.
        host = await pumpDay(tester, time: at(tuesday, 13, 59, 30));
        gesture = await holdRange(
          tester,
          slot(tester, 14 * 60),
          slot(tester, 15 * 60),
        );
        if (minutePasses) {
          host.time = at(tuesday, 14, 0, 30);
          await tester.pump(const Duration(minutes: 1));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(host.creates, <CalendarCreateRange>[
          CalendarCreateRange(
            start: minutePasses ? at(tuesday, 14, 15) : at(tuesday, 14),
            end: at(tuesday, 15, 15),
          ),
        ], reason: "downward, minute passes: $minutePasses");
      }
    });

    testWidgets("with hours to 15:00 a range held at the 14:45 slot is "
        "refused once the boundary passes the hours' last slot, marking no "
        "range and creating nothing", (tester) async {
      final hours = CalendarDayHours(8 * 60, 15 * 60);
      for (final minutePasses in const <bool>[false, true]) {
        final host = await pumpDay(
          tester,
          time: at(tuesday, 14, 44, 30),
          hours: hours,
        );
        final gesture = await holdRange(
          tester,
          slot(tester, 14 * 60 + 45),
          slot(tester, 14 * 60 + 30),
        );
        if (minutePasses) {
          host.time = at(tuesday, 14, 45, 30);
          await tester.pump(const Duration(minutes: 1));
          await tester.pump();
          expect(marksRange(tester), isFalse);
        } else {
          // Setup sanity: the range is marked while it is held.
          expect(marksRange(tester), isTrue);
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          host.creates,
          minutePasses
              ? isEmpty
              : <CalendarCreateRange>[
                  CalendarCreateRange(
                    start: at(tuesday, 14, 45),
                    end: at(tuesday, 15),
                  ),
                ],
          reason: "minute passes: $minutePasses",
        );
      }
    });

    testWidgets("with overlaps refused, an anchor the boundary passes moves "
        "past an entry's slot and reads the next entry as its limit", (
      tester,
    ) async {
      for (final minutePasses in const <bool>[false, true]) {
        final host = await pumpDay(
          tester,
          time: at(tuesday, 13, 59, 30),
          policy:
              CalendarEditPolicy<String>.all(const <CalendarEditPolicy<String>>[
                HistoryLockPolicy<String>(lockEarlierToday: true),
                NoOverlapsPolicy<String>(),
              ]),
          entries: <CalendarEntry<String>>[
            entryOf("E", at(tuesday, 14, 15), at(tuesday, 14, 30)),
            entryOf("F", at(tuesday, 15, 30), at(tuesday, 16)),
          ],
        );
        final gesture = await holdRange(
          tester,
          slot(tester, 14 * 60),
          slot(tester, 16 * 60),
        );
        if (minutePasses) {
          host.time = at(tuesday, 14, 0, 30);
          await tester.pump(const Duration(minutes: 1));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(host.creates, <CalendarCreateRange>[
          minutePasses
              ? CalendarCreateRange(
                  start: at(tuesday, 14, 30),
                  end: at(tuesday, 15, 30),
                )
              : CalendarCreateRange(
                  start: at(tuesday, 14),
                  end: at(tuesday, 14, 15),
                ),
        ], reason: "minute passes: $minutePasses");
      }
    });

    testWidgets("a refill that refuses the range shows at once, though the "
        "minute moves no now mark: with today pinned to Tuesday and the "
        "clock on Monday, Day's range at 14:45 stops being marked", (
      tester,
    ) async {
      final hours = CalendarDayHours(8 * 60, 15 * 60);
      final host = Host(
        storeOf(const <CalendarEntry<String>>[], hours: hours),
        view: CalendarViewKind.day,
        day: tuesday,
        time: at(monday, 14, 44, 30),
        policy: lock,
        today: tuesday,
      );
      await host.pump(tester);
      final gesture = await holdRange(
        tester,
        slot(tester, 14 * 60 + 45),
        slot(tester, 14 * 60 + 30),
      );
      // Setup sanity: the range is admitted and marked, and the grid shows
      // no line of the current time, whose day it does not show.
      expect(marksRange(tester), isTrue);
      host.time = at(monday, 14, 45, 30);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(marksRange(tester), isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, isEmpty);
    });

    testWidgets("a refill that refuses a range across the strip clears its "
        "marked days: with today pinned to Tuesday and the clock at Monday "
        "00:00, Tuesday's day start is locked a minute later", (tester) async {
      final host = Host(
        storeOf(const <CalendarEntry<String>>[]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: monday,
        policy: lock,
        today: tuesday,
      );
      await host.pump(tester);
      Color? fillOf(DateTime day) {
        final box = tester.widget<DecoratedBox>(find.byKey(allDayCellKey(day)));
        return (box.decoration as BoxDecoration).color;
      }

      final unmarked = fillOf(wednesday);
      final gesture = await holdRange(
        tester,
        tester.getCenter(find.byKey(allDayCellKey(tuesday))),
        tester.getCenter(find.byKey(allDayCellKey(thursday))),
      );
      // Setup sanity: the range marks the days it covers.
      expect(fillOf(wednesday), isNot(unmarked));
      host.time = at(monday, 0, 1);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(fillOf(wednesday), unmarked);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, isEmpty);
    });

    testWidgets("a range a refill refused for the entries its column holds "
        "is admitted again once a store write frees a slot", (tester) async {
      final hours = CalendarDayHours(8 * 60, 15 * 60);
      for (final frees in const <bool>[false, true]) {
        final host = await pumpDay(
          tester,
          time: at(tuesday, 13, 59, 30),
          policy:
              CalendarEditPolicy<String>.all(const <CalendarEditPolicy<String>>[
                HistoryLockPolicy<String>(lockEarlierToday: true),
                NoOverlapsPolicy<String>(),
              ]),
          hours: hours,
          entries: <CalendarEntry<String>>[
            entryOf("X", at(tuesday, 14, 15), at(tuesday, 15)),
          ],
        );
        final from = slot(tester, 14 * 60);
        final gesture = await holdRange(
          tester,
          from,
          from + const Offset(5.0, 0.0),
        );
        host.time = at(tuesday, 14, 0, 30);
        await tester.pump(const Duration(minutes: 1));
        await tester.pump();
        // Setup sanity: no slot from 14:01 is free, so the range is
        // refused.
        expect(marksRange(tester), isFalse);
        if (frees) {
          host.store.requestDelete("X");
          await tester.pump();
          expect(marksRange(tester), isTrue);
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          host.creates,
          frees
              ? <CalendarCreateRange>[
                  CalendarCreateRange(
                    start: at(tuesday, 14, 15),
                    end: at(tuesday, 14, 30),
                  ),
                ]
              : isEmpty,
          reason: "frees: $frees",
        );
      }
    });
  });

  group("PV7", () {
    testWidgets("a change predicate that throws in a bar's landing on the "
        "slots is reported and refuses the landing", (tester) async {
      final bar = entryOf("G", tuesday, wednesday, isAllDay: true);
      final throwing = ScriptedEditPolicy<String>(
        admits: (entry, start, end, isAllDay) {
          if (entry.id == "G" && !isAllDay) {
            throw const ScriptedThrow("admitsChange");
          }
          return true;
        },
      );
      for (final policy in <CalendarEditPolicy<String>?>[null, throwing]) {
        final host = Host(
          storeOf(<CalendarEntry<String>>[bar]),
          view: CalendarViewKind.week,
          day: tuesday,
          time: at(monday, 8),
          policy: policy,
        );
        await host.pump(tester);
        final rect = tester.getRect(barFinder("G"));
        await recordingErrors((errors) async {
          final gesture = await liftTo(
            tester,
            rect.center,
            slotCenter(tester, tuesday, 10 * 60),
          );
          await gesture.up();
          await tester.pumpAndSettle();
          if (policy == null) {
            // Setup sanity: the unrestricted policy lets the bar land.
            expect(host.store.moves, <CalendarEntry<String>>[
              bar.copyWith(
                start: at(tuesday, 10),
                end: at(tuesday, 11),
                isAllDay: false,
              ),
            ]);
            expect(errors, isEmpty);
            return;
          }
          expect(host.store.moves, isEmpty);
          expect(near(tester.getRect(barFinder("G")), rect), isTrue);
          expect(errors, isNotEmpty);
          for (final error in errors) {
            expect(error.exception, const ScriptedThrow("admitsChange"));
          }
        });
      }
    });

    testWidgets("an earliest start that throws for a day before the "
        "anchor's, at the range's begin, is reported and the release "
        "creates nothing", (tester) async {
      for (final throwsOn in <DateTime?>[null, monday]) {
        final host = Host(
          storeOf(const <CalendarEntry<String>>[]),
          view: CalendarViewKind.week,
          day: tuesday,
          time: at(monday, 8),
          policy: ScriptedEditPolicy<String>(throwsOn: throwsOn),
        );
        await host.pump(tester);
        await recordingErrors((errors) async {
          final gesture = await holdRange(
            tester,
            slotCenter(tester, tuesday, 10 * 60),
            slotCenter(tester, tuesday, 11 * 60),
          );
          await gesture.up();
          await tester.pumpAndSettle();
          if (throwsOn == null) {
            // Setup sanity: with no throw the range creates.
            expect(host.creates, <CalendarCreateRange>[
              CalendarCreateRange(
                start: at(tuesday, 10),
                end: at(tuesday, 11, 15),
              ),
            ]);
            expect(errors, isEmpty);
            return;
          }
          expect(host.creates, isEmpty);
          expect(errors, isNotEmpty);
          for (final error in errors) {
            expect(error.exception, const ScriptedThrow("earliestStartOn"));
          }
        });
      }
    });

    testWidgets("an earliest start that throws from a new minute on, at the "
        "range's refill, is reported and the release creates nothing", (
      tester,
    ) async {
      for (final minutePasses in const <bool>[false, true]) {
        final host = Host(
          storeOf(const <CalendarEntry<String>>[]),
          view: CalendarViewKind.day,
          day: tuesday,
          time: at(tuesday, 13, 59, 30),
          policy: ScriptedEditPolicy<String>(throwsFrom: at(tuesday, 14)),
        );
        await host.pump(tester);
        await recordingErrors((errors) async {
          final from = slotCenter(tester, tuesday, 15 * 60, week: false);
          final gesture = await holdRange(
            tester,
            from,
            from + const Offset(5.0, 0.0),
          );
          if (minutePasses) {
            host.time = at(tuesday, 14, 0, 30);
            await tester.pump(const Duration(minutes: 1));
          }
          await gesture.up();
          await tester.pumpAndSettle();
          if (!minutePasses) {
            // Setup sanity: released before the minute the range creates.
            expect(host.creates, <CalendarCreateRange>[
              CalendarCreateRange(
                start: at(tuesday, 15),
                end: at(tuesday, 15, 15),
              ),
            ]);
            expect(errors, isEmpty);
            return;
          }
          expect(host.creates, isEmpty);
          expect(errors, isNotEmpty);
          for (final error in errors) {
            expect(error.exception, const ScriptedThrow("earliestStartOn"));
          }
        });
      }
    });
  });

  testWidgets("PV8 a create range reaching back across Thursday, whose "
      "earliest start is 10:00, starts on Wednesday where Wednesday's day "
      "allows it, and at Thursday 10:00 when it reaches back to Thursday", (
    tester,
  ) async {
    for (final (back, start) in <(DateTime, DateTime)>[
      (wednesday, at(wednesday, 9)),
      (thursday, at(thursday, 10)),
    ]) {
      final host = Host(
        storeOf(const <CalendarEntry<String>>[]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: pv1Policy(),
      );
      await host.pump(tester);
      final gesture = await holdRange(
        tester,
        slotCenter(tester, friday, 11 * 60),
        slotCenter(tester, back, 9 * 60),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, <CalendarCreateRange>[
        CalendarCreateRange(start: start, end: at(friday, 11, 15)),
      ], reason: "back to $back");
    }
  });

  group("PV9 a new minute builds again only what its answers change", () {
    testWidgets("in Week, under answers the time does not change, no block "
        "or bar, selected or not", (tester) async {
      final policy = CountingEditPolicy<String>(
        const UnrestrictedEditPolicy<String>(),
      );
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("A", at(tuesday, 9), at(tuesday, 10)),
          entryOf("B", at(wednesday, 11), at(wednesday, 12)),
          entryOf("C", monday, tuesday, isAllDay: true),
        ]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(tuesday, 13, 59),
        policy: policy,
      );
      await host.pump(tester);
      // Setup sanity: the record sees a block build again, as a block does
      // when it is selected.
      final selected = await rebuiltBlocks(() {
        return select(tester, blockFinder("A"));
      });
      expect(selected, contains(blockKey("A", tuesday).value));
      // Setup sanity: the bar is shown.
      expect(barFinder("C"), findsOneWidget);
      policy.asked.clear();
      final rebuilt = await rebuiltBlocks(() {
        return tickTo(tester, host, at(tuesday, 14, 0, 30));
      });
      // Setup sanity: the minute reached the blocks, which asked again.
      expect(
        policy.asked.where((ask) {
          return ask.name == "mayMove";
        }),
        isNotEmpty,
      );
      expect(rebuilt, isEmpty);
    });

    testWidgets("in Week under the lock of earlier today, the one block "
        "whose start the minute passes, which then takes no drag", (
      tester,
    ) async {
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("L", at(tuesday, 14), at(tuesday, 15)),
          entryOf("M", at(tuesday, 16), at(tuesday, 17)),
          entryOf("N", at(wednesday, 10), at(wednesday, 11)),
        ]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(tuesday, 13, 59),
        policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
      );
      await host.pump(tester);
      // Setup sanity: L moves before the minute.
      expect(handleOf(tester, blockFinder("L")).enabled, isTrue);
      final rebuilt = await rebuiltBlocks(() {
        return tickTo(tester, host, at(tuesday, 14, 0, 30));
      });
      expect(handleOf(tester, blockFinder("L")).enabled, isFalse);
      expect(rebuilt, <String>[blockKey("L", tuesday).value]);
    });

    testWidgets("in Agenda, under answers the time does not change, no card "
        "and no add button", (tester) async {
      final policy = CountingEditPolicy<String>(
        const UnrestrictedEditPolicy<String>(),
      );
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("A", at(tuesday, 9), at(tuesday, 10)),
          entryOf("B", at(wednesday, 11), at(wednesday, 12)),
        ]),
        view: CalendarViewKind.agenda,
        day: tuesday,
        time: at(tuesday, 13, 59),
        policy: policy,
      );
      await host.pump(tester);
      // Setup sanity: the cards and the add buttons are built.
      expect(host.cardsBuilt, containsAll(<String>["A", "B"]));
      expect(host.adds, isNotEmpty);
      final cards = host.cardsBuilt.length;
      final adds = host.adds.length;
      policy.asked.clear();
      await tickTo(tester, host, at(tuesday, 14, 0, 30));
      // Setup sanity: the minute reached the rows, which asked again.
      expect(
        policy.asked.map((ask) {
          return ask.name;
        }),
        containsAll(<String>["mayEdit", "mayDelete", "earliestStartOn"]),
      );
      expect(host.cardsBuilt.length, cards);
      expect(host.adds.length, adds);
    });

    testWidgets("in Agenda under the lock of earlier today, the one card "
        "whose end the minute passes, which loses its Edit, and the one add "
        "button the boundary moves", (tester) async {
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("L", at(tuesday, 14), at(tuesday, 15)),
          entryOf("M", at(tuesday, 17), at(tuesday, 18)),
          entryOf("N", at(wednesday, 10), at(wednesday, 11)),
        ]),
        view: CalendarViewKind.agenda,
        day: tuesday,
        time: at(tuesday, 14, 59),
        policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
      );
      await host.pump(tester);
      // Setup sanity: L is edited before the minute, and the free time
      // after it offers its add at 15:00.
      expect(host.cards["L"]!.onEdit, isNotNull);
      expect(
        host.adds.where((add) {
          return add.day == tuesday && add.startMinute == 15 * 60;
        }),
        isNotEmpty,
      );
      final cards = host.cardsBuilt.length;
      final adds = host.adds.length;
      await tickTo(tester, host, at(tuesday, 15, 0, 30));
      expect(host.cards["L"]!.onEdit, isNull);
      expect(host.cardsBuilt.sublist(cards), <String>["L"]);
      expect(
        host.adds.sublist(adds).map((add) {
          return (add.day, add.startMinute);
        }),
        <(DateTime, int)>[(tuesday, 15 * 60 + 15)],
      );
    });

    testWidgets("in Agenda, an earliest start that throws at a new minute is "
        "reported, and the free time keeps the add it showed", (tester) async {
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("A", at(tuesday, 9), at(tuesday, 10)),
        ]),
        view: CalendarViewKind.agenda,
        day: tuesday,
        time: at(tuesday, 13, 59),
        policy: ScriptedEditPolicy<String>(throwsFrom: at(tuesday, 14)),
      );
      await host.pump(tester);
      final add = find.descendant(
        of: find.byKey(dayListGapKey(tuesday, 10 * 60)),
        matching: find.text("add 600"),
      );
      // Setup sanity: the free time after A offers its add at 10:00.
      expect(add, findsOneWidget);
      await recordingErrors((errors) async {
        await tickTo(tester, host, at(tuesday, 14, 0, 30));
        // Setup sanity: the minute asked again, and the answer threw.
        expect(errors, isNotEmpty);
        for (final error in errors) {
          expect(error.exception, const ScriptedThrow("earliestStartOn"));
        }
      });
      expect(find.byType(ErrorWidget), findsNothing);
      expect(add, findsOneWidget);
    });

    testWidgets("in Week, a move answer that throws at a new minute is "
        "reported, and the block keeps the drag it showed", (tester) async {
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("L", at(tuesday, 16), at(tuesday, 17)),
        ]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(tuesday, 13, 59),
        policy: ScriptedEditPolicy<String>(movesThrowFrom: at(tuesday, 14)),
      );
      await host.pump(tester);
      // Setup sanity: L moves before the minute.
      expect(handleOf(tester, blockFinder("L")).enabled, isTrue);
      await recordingErrors((errors) async {
        await tickTo(tester, host, at(tuesday, 14, 0, 30));
        // Setup sanity: the minute asked again, and the answer threw.
        expect(errors, isNotEmpty);
        for (final error in errors) {
          expect(error.exception, const ScriptedThrow("mayMove"));
        }
      });
      expect(find.byType(ErrorWidget), findsNothing);
      expect(handleOf(tester, blockFinder("L")).enabled, isTrue);
    });

    testWidgets("in Agenda, the build that brings a new day asks each card "
        "once and builds it once", (tester) async {
      final policy = CountingEditPolicy<String>(
        const HistoryLockPolicy<String>(),
      );
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("T", at(tuesday, 9), at(tuesday, 10)),
          entryOf("W", at(wednesday, 9), at(wednesday, 10)),
        ]),
        view: CalendarViewKind.agenda,
        day: tuesday,
        time: at(tuesday, 23, 59),
        policy: policy,
      );
      await host.pump(tester);
      // Setup sanity: T is editable on its own day.
      expect(host.cards["T"]!.onEdit, isNotNull);
      final cards = host.cardsBuilt.length;
      policy.asked.clear();
      await tickTo(tester, host, at(wednesday, 0, 0, 30));
      // Setup sanity: the new day reached the cards, and T is now past.
      expect(host.cards["T"]!.onEdit, isNull);
      final built = host.cardsBuilt.sublist(cards);
      expect(
        policy.asked.where((ask) {
          return ask.name == "mayEdit";
        }).length,
        built.length,
      );
      expect(built.toSet().length, built.length);
    });
  });

  testWidgets("PV11 a block's move in Week and in Day reaches the host's "
      "onMoveRequest, and the calendar writes nothing itself", (tester) async {
    for (final view in <CalendarViewKind>[
      CalendarViewKind.week,
      CalendarViewKind.day,
    ]) {
      final week = view == CalendarViewKind.week;
      final meet = entryOf("M", at(tuesday, 10), at(tuesday, 11));
      final requests = <CalendarMoveRequest<String>>[];
      final host = Host(
        storeOf(<CalendarEntry<String>>[meet]),
        view: view,
        day: tuesday,
        time: at(monday, 8),
        onMoveRequest: (request) async {
          requests.add(request);
        },
      );
      await host.pump(tester);
      final from = tester.getCenter(blockFinder("M"));
      // Four hours of rows down, so the block's top lands on 14:00.
      final to =
          from +
          (slotCenter(tester, tuesday, 14 * 60, week: week) -
              slotCenter(tester, tuesday, 10 * 60, week: week));
      final gesture = await liftTo(tester, from, to);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(requests, <CalendarMoveRequest<String>>[
        CalendarMoveRequest<String>(
          entry: meet,
          requested: meet.copyWith(
            start: at(tuesday, 14),
            end: at(tuesday, 15),
          ),
          kind: CalendarMoveKind.move,
        ),
      ], reason: view.name);
      expect(host.store.moves, isEmpty, reason: view.name);
    }
  });

  testWidgets("PV26 a policy that limits changes through refusalsOf alone "
      "keeps Week's move off the times it refuses, and lets one land on "
      "times it admits", (tester) async {
    final meet = entryOf("M", at(tuesday, 10), at(tuesday, 11));
    final requests = <CalendarMoveRequest<String>>[];
    final policy = _RefusesFourteen();
    final host = Host(
      storeOf(<CalendarEntry<String>>[meet]),
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(monday, 8),
      policy: policy,
      onMoveRequest: (request) async {
        requests.add(request);
      },
    );
    await host.pump(tester);
    final from = tester.getCenter(blockFinder("M"));
    // The offset of [hours] hours of rows down.
    Offset rowsDown(int hours) {
      return slotCenter(tester, tuesday, (10 + hours) * 60) -
          slotCenter(tester, tuesday, 10 * 60);
    }

    // Four hours down, so the block's top lands on 14:00, which the policy
    // refuses: the move goes back.
    var gesture = await liftTo(tester, from, from + rowsDown(4));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(policy.starts, contains(at(tuesday, 14)));

    // Three hours down, to 13:00, which it admits.
    gesture = await liftTo(
      tester,
      tester.getCenter(blockFinder("M")),
      from + rowsDown(3),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(requests, <CalendarMoveRequest<String>>[
      CalendarMoveRequest<String>(
        entry: meet,
        requested: meet.copyWith(start: at(tuesday, 13), end: at(tuesday, 14)),
        kind: CalendarMoveKind.move,
      ),
    ]);
  });

  testWidgets("PV10 within a minute Week's blocks, Agenda's rows and cards "
      "and Month's long press ask the policy at one CalendarNow, and the "
      "next minute at one other", (tester) async {
    final policy = _NowRecordingPolicy();
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("B", at(tuesday, 10), at(tuesday, 11)),
      ]),
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(tuesday, 9, 0, 30),
      policy: policy,
    );
    await host.pump(tester);
    Future<void> visitEachView() async {
      host.controller.view = CalendarViewKind.agenda;
      await tester.pumpAndSettle();
      host.controller.view = CalendarViewKind.month;
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(monthStripKey(thursday)));
      await tester.pumpAndSettle();
      host.controller.view = CalendarViewKind.week;
      await tester.pumpAndSettle();
    }

    await visitEachView();
    // Setup sanity: each view asked, Month's long press among them.
    expect(policy.askers, containsAll(<String>["mayMove", "mayEdit"]));
    expect(host.creates, hasLength(1));
    final first = Set<CalendarNow>.identity()..addAll(policy.nows);
    expect(first, hasLength(1));

    policy.nows.clear();
    await tickTo(tester, host, at(tuesday, 9, 1, 30));
    await visitEachView();
    final second = Set<CalendarNow>.identity()..addAll(policy.nows);
    expect(second, hasLength(1));
    expect(second.single.time, at(tuesday, 9, 1, 30));
  });

  testWidgets("PV12 a build that hands the calendar a new clock function "
      "reading the minute it holds asks the policy nothing, and the views "
      "go on asking at the time it holds; one reading another minute is "
      "taken at once", (tester) async {
    final policy = _NowRecordingPolicy();
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("B", at(tuesday, 10), at(tuesday, 11)),
      ]),
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(tuesday, 9, 0, 5),
      policy: policy,
    );
    await host.pump(tester);
    policy.nows.clear();

    host.time = at(tuesday, 9, 0, 10);
    host.rebuilds.value++;
    await tester.pump();
    expect(policy.nows, isEmpty);

    host.controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    expect(timesOf(policy.nows), <DateTime>{at(tuesday, 9, 0, 5)});

    policy.nows.clear();
    host.time = at(tuesday, 9, 5, 10);
    host.rebuilds.value++;
    await tester.pump();
    expect(timesOf(policy.nows), <DateTime>{at(tuesday, 9, 5, 10)});
  });

  testWidgets("PV13 a new clock function reading the minute the calendar "
      "holds at another second times the next minute from its reading", (
    tester,
  ) async {
    final policy = _NowRecordingPolicy();
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("B", at(tuesday, 10), at(tuesday, 11)),
      ]),
      view: CalendarViewKind.week,
      day: tuesday,
      time: at(tuesday, 9, 0, 10),
      policy: policy,
    );
    await host.pump(tester);
    host.time = at(tuesday, 9, 0, 40);
    host.rebuilds.value++;
    await tester.pump();

    policy.nows.clear();
    host.time = at(tuesday, 9, 1);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
    expect(timesOf(policy.nows), <DateTime>{at(tuesday, 9, 1)});
  });

  group("RC5 a policy whose day limit is under 1 throws an ArgumentError "
      "from the build, and a valid one builds the view", () {
    final viewTypes = <CalendarViewKind, Type>{
      CalendarViewKind.agenda: DayList<String>,
      CalendarViewKind.day: TimedGrid<String>,
      CalendarViewKind.week: TimedGrid<String>,
      CalendarViewKind.month: MonthBoard<String>,
    };
    for (final view in CalendarViewKind.values) {
      for (final editable in <bool>[true, false]) {
        testWidgets("in ${view.name} ${editable ? "in" : "out of"} edit "
            "mode", (tester) async {
          final host = Host(
            storeOf(const <CalendarEntry<String>>[]),
            view: view,
            day: tuesday,
            time: at(tuesday, 11, 7),
            policy: const _ZeroDayLimit(),
          );
          host.editable.value = editable;
          await host.pump(tester);
          expect(
            tester.takeException(),
            isArgumentError.having((error) => error.name, "name", "policy"),
          );

          host.policy.value = null;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(viewTypes[view]!), findsOneWidget);
        });
      }
    }
  });

  group("PV14 after a hot reload the build takes the policy's answers "
      "again, so a day limit the reload makes 0 throws an ArgumentError", () {
    for (final view in <CalendarViewKind>[
      CalendarViewKind.agenda,
      CalendarViewKind.month,
    ]) {
      testWidgets("in ${view.name} out of edit mode", (tester) async {
        _reloadedDayLimit = 1;
        addTearDown(() {
          _reloadedDayLimit = 1;
        });
        final host = Host(
          storeOf(const <CalendarEntry<String>>[]),
          view: view,
          day: tuesday,
          time: at(tuesday, 11, 7),
          policy: const _ReloadedDayLimit(),
        );
        host.editable.value = false;
        await host.pump(tester);
        expect(tester.takeException(), isNull);

        _reloadedDayLimit = 0;
        final reassembled = tester.binding.reassembleApplication();
        await tester.pump();
        await reassembled;
        expect(
          tester.takeException(),
          isArgumentError.having((error) => error.name, "name", "policy"),
        );
      });
    }
  });

  testWidgets("PV15 Month's long press under a per-pair policy creates at "
      "the day's first slot no entry shares, past an earlier one whose "
      "sharing entries the policy lets it share, asking only about the "
      "entries sharing each slot's time until it holds such a slot; asks "
      "nothing where overlaps are allowed; and where the policy leaves no "
      "slot free creates nothing and reports the refusal of the hours' "
      "first slot", (tester) async {
    final policy = PairRecordingPolicy<String>(allows: tentativePair);
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("tentative", tuesday, at(tuesday, 1)),
        entryOf("busy", wednesday, at(wednesday, 1)),
        entryOf("busy-w", thursday, friday),
      ]),
      view: CalendarViewKind.month,
      day: tuesday,
      time: at(monday, 8),
      policy: policy,
    );
    await host.pump(tester);

    /// The pairs [policy] was asked about since the last clear, each as its
    /// candidate's times and entry and the other entry's id, after
    /// checking that each pair shares time.
    List<(DateTime, DateTime, CalendarEntry<String>?, String)> pairs() {
      for (final ask in policy.asked) {
        expect(
          NoOverlapsPolicy.rangeSharesTime(
            ask.candidate.start,
            ask.candidate.end,
            ask.other,
          ),
          isTrue,
          reason: "${ask.candidate}, ${ask.other.id}",
        );
      }
      return <(DateTime, DateTime, CalendarEntry<String>?, String)>[
        for (final ask in policy.asked)
          (
            ask.candidate.start,
            ask.candidate.end,
            ask.candidate.entry,
            ask.other.id!,
          ),
      ];
    }

    await tester.longPress(find.byKey(monthStripKey(tuesday)));
    await tester.pumpAndSettle();
    expect(host.creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(tuesday, 1), end: at(tuesday, 1, 15)),
    ]);
    expect(pairs(), <(DateTime, DateTime, CalendarEntry<String>?, String)>[
      (tuesday, at(tuesday, 0, 15), null, "tentative"),
    ]);

    policy.asked.clear();
    await tester.longPress(find.byKey(monthStripKey(wednesday)));
    await tester.pumpAndSettle();
    expect(host.creates, hasLength(2));
    expect(
      host.creates.last,
      CalendarCreateRange(start: at(wednesday, 1), end: at(wednesday, 1, 15)),
    );
    expect(pairs(), <(DateTime, DateTime, CalendarEntry<String>?, String)>[
      (wednesday, at(wednesday, 0, 15), null, "busy"),
      (at(wednesday, 0, 15), at(wednesday, 0, 30), null, "busy"),
      (at(wednesday, 0, 30), at(wednesday, 0, 45), null, "busy"),
      (at(wednesday, 0, 45), at(wednesday, 1), null, "busy"),
    ]);

    // Every slot of Thursday shares "busy-w"'s time, and the policy refuses
    // each.
    policy.asked.clear();
    await tester.longPress(find.byKey(monthStripKey(thursday)));
    await tester.pumpAndSettle();
    expect(host.creates, hasLength(2));
    // The search asks about each slot, and the refusal's check about the
    // first slot once more.
    expect(pairs(), <(DateTime, DateTime, CalendarEntry<String>?, String)>[
      for (var minute = 0; minute < CalendarDates.minutesPerDay; minute += 15)
        (at(thursday, 0, minute), at(thursday, 0, minute + 15), null, "busy-w"),
      (thursday, at(thursday, 0, 15), null, "busy-w"),
    ]);
    final refusal = host.refusals.single;
    expect(refusal.day, thursday);
    expect(
      refusal.range,
      CalendarCreateRange(start: thursday, end: at(thursday, 0, 15)),
    );
    expect(refusal.problems, <Matcher>[
      isA<CalendarScheduleOverlapRefused>().having(
        (problem) {
          return problem.other.id;
        },
        "other",
        "busy-w",
      ),
    ]);

    final allowing = PairRecordingPolicy<String>(
      allows: tentativePair,
      overlaps: true,
    );
    host.policy.value = allowing;
    await tester.pumpAndSettle();
    final before = debugOverlapCandidateCount;
    await tester.longPress(find.byKey(monthStripKey(tuesday)));
    await tester.pumpAndSettle();
    // Setup sanity: the long press searched the slots, "tentative"
    // blocking its own.
    expect(host.creates, hasLength(3));
    expect(
      host.creates.last,
      CalendarCreateRange(start: at(tuesday, 1), end: at(tuesday, 1, 15)),
    );
    expect(allowing.asked, isEmpty);
    expect(debugOverlapCandidateCount, before);
  });

  testWidgets("PV16 Agenda's add under a per-pair policy creates at the "
      "gap's first slot without asking about either neighbour, neither "
      "sharing its time, and asks nothing and builds no candidate where "
      "overlaps are allowed", (tester) async {
    final policy = PairRecordingPolicy<String>(allows: tentativePair);
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("busy-a", at(tuesday, 9), at(tuesday, 10)),
        entryOf("busy-b", at(tuesday, 11), at(tuesday, 12)),
      ]),
      view: CalendarViewKind.agenda,
      day: tuesday,
      time: at(monday, 8),
      policy: policy,
    );
    await host.pump(tester);
    final add = find.descendant(
      of: find.byKey(dayListGapKey(tuesday, 10 * 60)),
      matching: find.text("add 600"),
    );
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(host.creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 10, 15)),
    ]);
    expect(policy.asked, isEmpty);

    final before = debugOverlapCandidateCount;
    final allowing = PairRecordingPolicy<String>(
      allows: tentativePair,
      overlaps: true,
    );
    host.policy.value = allowing;
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(host.creates, hasLength(2));
    expect(
      host.creates.last,
      CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 10, 15)),
    );
    expect(allowing.asked, isEmpty);
    expect(debugOverlapCandidateCount, before);
  });

  testWidgets("PV17 in Week under a per-pair policy a move onto another "
      "entry's time reaches onMoveRequest at those times where the policy "
      "lets the two share them, and not where it does not", (tester) async {
    final busy = entryOf("busy", at(tuesday, 10), at(tuesday, 11));
    for (final id in const <String>["tentative-a", "busy-a"]) {
      final policy = PairRecordingPolicy<String>(allows: tentativePair);
      final moved = entryOf(id, at(tuesday, 14), at(tuesday, 15));
      final requests = <CalendarMoveRequest<String>>[];
      final host = Host(
        storeOf(<CalendarEntry<String>>[busy, moved]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policy,
        onMoveRequest: (request) async {
          requests.add(request);
        },
      );
      await host.pump(tester);
      final gesture = await liftOnto(
        tester,
        blockFinder(id),
        slotRect(tester, tuesday, 10 * 60),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      // Setup sanity: the drop asked the policy about "busy".
      expect(
        policy.asked.where((ask) {
          return ask.other.id == "busy" && ask.candidate.entry?.id == id;
        }),
        isNotEmpty,
        reason: id,
      );
      expect(
        <CalendarEntry<String>>[
          for (final request in requests)
            if (NoOverlapsPolicy.entriesShareTime(request.requested, busy))
              request.requested,
        ],
        <CalendarEntry<String>>[
          if (id == "tentative-a")
            moved.copyWith(start: at(tuesday, 10), end: at(tuesday, 11)),
        ],
        reason: id,
      );
    }
  });

  testWidgets("PV18 in Week under a per-pair policy an end resize over "
      "another entry's time reaches onMoveRequest at those times where the "
      "policy lets the two share them, and not where it does not", (
    tester,
  ) async {
    final busy = entryOf("busy", at(tuesday, 10), at(tuesday, 11));
    for (final id in const <String>["tentative-a", "busy-a"]) {
      final policy = PairRecordingPolicy<String>(allows: tentativePair);
      final resized = entryOf(id, at(tuesday, 8), at(tuesday, 9));
      final requests = <CalendarMoveRequest<String>>[];
      final host = Host(
        storeOf(<CalendarEntry<String>>[busy, resized]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policy,
        onMoveRequest: (request) async {
          requests.add(request);
        },
      );
      await host.pump(tester);
      await select(tester, blockFinder(id));
      final block = tester.getRect(blockFinder(id));
      final from = Offset(block.center.dx, block.bottom - 2.0);
      final to = Offset(
        from.dx,
        slotRect(tester, tuesday, 10 * 60 + 45).bottom - 2.0,
      );
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      // Setup sanity: the resize asked the policy about "busy".
      expect(
        policy.asked.where((ask) {
          return ask.other.id == "busy" && ask.candidate.entry?.id == id;
        }),
        isNotEmpty,
        reason: id,
      );
      expect(
        <CalendarEntry<String>>[
          for (final request in requests)
            if (NoOverlapsPolicy.entriesShareTime(request.requested, busy))
              request.requested,
        ],
        <CalendarEntry<String>>[
          if (id == "tentative-a") resized.copyWith(end: at(tuesday, 11)),
        ],
        reason: id,
      );
    }
  });

  testWidgets("PV19 in Week under a per-pair policy a create range dragged "
      "across an entry reports the range dragged over where the policy lets "
      "that range share the entry's time, and is held at the entry's start "
      "where it does not, asking about the ranges it reaches", (tester) async {
    for (final id in const <String>["tentative", "busy"]) {
      final policy = PairRecordingPolicy<String>(allows: tentativePair);
      final host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf(id, at(tuesday, 10), at(tuesday, 11)),
        ]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policy,
      );
      await host.pump(tester);
      final gesture = await holdRange(
        tester,
        slotCenter(tester, tuesday, 8 * 60),
        slotCenter(tester, tuesday, 12 * 60),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(policy.asked, isNotEmpty, reason: id);
      for (final ask in policy.asked) {
        expect(
          (ask.other.id, ask.candidate.entry, ask.candidate.start),
          (id, null, at(tuesday, 8)),
          reason: id,
        );
        expect(
          <DateTime>[at(tuesday, 10, 15), at(tuesday, 12, 15)],
          contains(ask.candidate.end),
          reason: id,
        );
      }
      if (id == "tentative") {
        expect(
          policy.asked.any((ask) {
            return ask.candidate.end == at(tuesday, 12, 15);
          }),
          isTrue,
          reason: id,
        );
      }
      expect(host.creates, <CalendarCreateRange>[
        CalendarCreateRange(
          start: at(tuesday, 8),
          end: id == "tentative" ? at(tuesday, 12, 15) : at(tuesday, 10),
        ),
      ], reason: id);
    }
  });

  testWidgets("PV21 in Week a create range is held by an answer that reads "
      "the times of the range a release would report: an entry the policy "
      "lets share only a range of more than a day holds the range, as does "
      "one it refuses whatever the range", (tester) async {
    final policy = PairRecordingPolicy<String>(
      allows: (candidate, other) {
        if (other.payload.startsWith("hard")) {
          return false;
        }
        return candidate.end.difference(candidate.start) >
            const Duration(days: 1);
      },
    );
    final cases =
        <
          String,
          ({
            List<CalendarEntry<String>> entries,
            List<(DateTime, int)> path,
            CalendarCreateRange created,
          })
        >{
          "within a day": (
            entries: <CalendarEntry<String>>[
              entryOf("plain", at(tuesday, 10), at(tuesday, 10, 30)),
            ],
            path: <(DateTime, int)>[(tuesday, 8 * 60), (tuesday, 12 * 60)],
            created: CalendarCreateRange(
              start: at(tuesday, 8),
              end: at(tuesday, 10),
            ),
          ),
          "across days": (
            entries: <CalendarEntry<String>>[
              entryOf("plain", at(monday, 10), at(monday, 10, 30)),
              entryOf("hard", at(monday, 20), at(monday, 21)),
            ],
            path: <(DateTime, int)>[
              (monday, 9 * 60),
              (monday, 15 * 60),
              (tuesday, 12 * 60),
            ],
            created: CalendarCreateRange(
              start: at(monday, 9),
              end: at(monday, 10),
            ),
          ),
        };
    for (final MapEntry(key: name, value: run) in cases.entries) {
      final host = Host(
        storeOf(run.entries),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policy,
      );
      await host.pump(tester);
      final (firstDay, firstMinute) = run.path.first;
      final gesture = await tester.startGesture(
        slotCenter(tester, firstDay, firstMinute),
        kind: PointerDeviceKind.mouse,
      );
      if (run.path.length == 2) {
        final (lastDay, lastMinute) = run.path.last;
        await gesture.moveTo(
          Offset.lerp(
            slotCenter(tester, firstDay, firstMinute),
            slotCenter(tester, lastDay, lastMinute),
            0.5,
          )!,
        );
        await tester.pump();
      }
      for (final (day, minute) in run.path.skip(1)) {
        await gesture.moveTo(slotCenter(tester, day, minute));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(host.creates, <CalendarCreateRange>[run.created], reason: name);
    }
  });

  testWidgets("PV20 in Day under the lock of earlier today and a per-pair "
      "policy, an anchor the boundary passes moves onto the slot of an "
      "entry the policy lets a create share, and reads the next entry as "
      "its limit", (tester) async {
    final policy = PairRecordingPolicy<String>(allows: tentativePair);
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("tentative-e", at(tuesday, 14, 15), at(tuesday, 14, 30)),
        entryOf("F", at(tuesday, 15, 30), at(tuesday, 16)),
      ]),
      view: CalendarViewKind.day,
      day: tuesday,
      time: at(tuesday, 13, 59, 30),
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const HistoryLockPolicy<String>(lockEarlierToday: true),
        policy,
      ]),
    );
    await host.pump(tester);
    final gesture = await holdRange(
      tester,
      slotCenter(tester, tuesday, 14 * 60, week: false),
      slotCenter(tester, tuesday, 16 * 60, week: false),
    );
    final asked = policy.asked.length;
    host.time = at(tuesday, 14, 0, 30);
    await tester.pump(const Duration(minutes: 1));
    // Setup sanity: the minute's anchor placement asked about E.
    expect(
      policy.asked.sublist(asked).where((ask) {
        return ask.other.id == "tentative-e";
      }),
      isNotEmpty,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(host.creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(tuesday, 14, 15), end: at(tuesday, 15, 30)),
    ]);
  });

  testWidgets("PV24 under NoOverlapsPolicy, alone or in "
      "CalendarEditPolicy.all, a refused move in Week lands on the free day "
      "beside it and a refused resize in Day stops at the first entry in its "
      "way, asking the drop gate as often as a fit that passes by every "
      "placement meeting an entry", (tester) async {
    final policies = <String, CalendarEditPolicy<String> Function()>{
      "NoOverlapsPolicy": () {
        return const NoOverlapsPolicy<String>();
      },
      "all": () {
        return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          const NoOverlapsPolicy<String>(),
          const HistoryLockPolicy<String>(),
        ]);
      },
    };
    for (final MapEntry(key: name, value: policyOf) in policies.entries) {
      // (a) "m" moved from Thursday onto Tuesday's 12:00, every hour of
      // which an entry holds.
      var requests = <CalendarMoveRequest<String>>[];
      var host = Host(
        storeOf(<CalendarEntry<String>>[
          for (var hour = 0; hour < 24; hour++)
            entryOf("t$hour", at(tuesday, hour), at(tuesday, hour + 1)),
          entryOf("m", at(thursday, 12), at(thursday, 13)),
        ]),
        view: CalendarViewKind.week,
        day: tuesday,
        time: at(monday, 8),
        policy: policyOf(),
        onMoveRequest: (request) async {
          requests.add(request);
        },
      );
      await host.pump(tester);
      // Setup sanity: a placement four slot rows from the refused one on
      // Tuesday lies nearer than one on Monday or Wednesday.
      final slot = tester.getRect(blockFinder("t12", tuesday));
      final rowHeight = slotRect(tester, tuesday, 12 * 60).height;
      expect(slot.width, greaterThan(4 * rowHeight), reason: name);
      final from = tester.getCenter(blockFinder("m"));
      final to =
          from +
          (slotCenter(tester, tuesday, 12 * 60) -
              slotCenter(tester, thursday, 12 * 60));
      var gates = debugDropGateCount;
      var gesture = await liftTo(tester, from, to);
      for (var i = 0; i < 4; i++) {
        await gesture.moveTo(to + Offset(0.0, i.isEven ? -3.0 : 0.0));
        await tester.pump();
      }
      await gesture.up();
      final moveGates = debugDropGateCount - gates;
      await tester.pumpAndSettle();
      // Setup sanity: the move landed beside Tuesday, so the fit ran.
      expect(
        <DateTime>[monday, wednesday],
        contains(CalendarDates.dateOnly(requests.single.requested.start)),
        reason: name,
      );
      expect(
        (
          requests.single.requested.start,
          requests.single.requested.end,
          moveGates,
        ),
        (at(monday, 12), at(monday, 13), 9),
        reason: "$name, move",
      );

      // (b) "a"'s end dragged past "b" and "c" to 11:30.
      requests = <CalendarMoveRequest<String>>[];
      host = Host(
        storeOf(<CalendarEntry<String>>[
          entryOf("a", at(tuesday, 8), at(tuesday, 9)),
          entryOf("b", at(tuesday, 10), at(tuesday, 11)),
          entryOf("c", at(tuesday, 11), at(tuesday, 12)),
        ]),
        view: CalendarViewKind.day,
        day: tuesday,
        time: at(monday, 8),
        policy: policyOf(),
        onMoveRequest: (request) async {
          requests.add(request);
        },
      );
      await host.pump(tester);
      await select(tester, blockFinder("a"));
      final block = tester.getRect(blockFinder("a"));
      final edge = Offset(block.center.dx, block.bottom - 2.0);
      final end = Offset(
        edge.dx,
        slotRect(tester, tuesday, 11 * 60 + 15, week: false).bottom - 2.0,
      );
      gates = debugDropGateCount;
      gesture = await tester.startGesture(edge);
      await gesture.moveTo(Offset.lerp(edge, end, 0.5)!);
      await tester.pump();
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      final resizeGates = debugDropGateCount - gates;
      await tester.pumpAndSettle();
      expect(
        (
          requests.single.requested.start,
          requests.single.requested.end,
          resizeGates,
        ),
        (at(tuesday, 8), at(tuesday, 10), 6),
        reason: "$name, resize",
      );
    }
  });

  group(
    "on the day whose clock repeats its midnight",
    skip: repeatedMidnightSkip,
    () {
      testWidgets("PV25 Agenda's gap after an entry ending at the second "
          "00:30 runs from there, and its add under a per-pair policy creates "
          "there, asking the policy about no entry, as none shares that "
          "slot", (tester) async {
        final day = longDayStart;
        expectRepeatedMidnight(day);
        final dayBefore = DateTime(day.year, day.month, day.day - 1);
        final policy = PairRecordingPolicy<String>(allows: tentativePair);
        final host = Host(
          storeOf(<CalendarEntry<String>>[
            entryOf(
              "tentative-late",
              at(dayBefore, 23),
              laterMidnight.add(const Duration(minutes: 30)),
            ),
          ]),
          view: CalendarViewKind.agenda,
          day: day,
          time: at(dayBefore, 8),
          policy: policy,
        );
        await host.pump(tester);
        // The entry ends at the second 00:30, which starts the gap.
        final gap = find.byKey(dayListGapKey(day, 30, later: true));
        expect(gap, findsOneWidget);
        await tester.tap(
          find.descendant(of: gap, matching: find.text("add 30")),
        );
        await tester.pumpAndSettle();
        expect(host.creates, <CalendarCreateRange>[
          CalendarCreateRange(
            start: laterMidnight.add(const Duration(minutes: 30)),
            end: laterMidnight.add(const Duration(minutes: 45)),
          ),
        ]);
        expect(policy.asked, isEmpty);
      });
    },
  );

  testWidgets("PV22 in Day under a per-pair policy a refused resize stops "
      "its end at the first entry in its way that the policy refuses, past "
      "one it allows, and a refused move lands at the nearest time whose "
      "sharing entries it allows", (tester) async {
    final requested = await landingRequests(tester, () {
      return PairRecordingPolicy<String>(allows: tentativePair);
    });
    expect(requested, <(DateTime, DateTime)>[
      (at(tuesday, 8), at(tuesday, 10, 30)),
      (at(tuesday, 11), at(tuesday, 12)),
    ]);
  });

  testWidgets("PV23 in Day under NoOverlapsPolicy PV22's refused resize "
      "stops its end at the first entry in its way and its refused move "
      "lands at the nearest time no entry shares", (tester) async {
    final requested = await landingRequests(tester, () {
      return const NoOverlapsPolicy<String>();
    });
    expect(requested, <(DateTime, DateTime)>[
      (at(tuesday, 8), at(tuesday, 9, 30)),
      (at(tuesday, 9, 30), at(tuesday, 10, 30)),
    ]);
  });

  testWidgets("PV27 Month in edit mode asks its policy, from the pump through "
      "the first settle and at a long press on a day, what it asked", (
    tester,
  ) async {
    final policy = CountingEditPolicy<String>(
      const UnrestrictedEditPolicy<String>(),
    );
    final host = Host(
      storeOf(<CalendarEntry<String>>[
        entryOf("meet", at(tuesday, 9), at(tuesday, 10)),
      ]),
      view: CalendarViewKind.month,
      day: tuesday,
      time: at(tuesday, 11, 7),
      policy: policy,
    );
    List<String> names() {
      return <String>[for (final ask in policy.asked) ask.name];
    }

    await host.pump(tester);
    // Month's asks of its policy from the pump through the first settle.
    expect(names(), <String>["dayLimit", "allowsOverlaps"]);
    policy.asked.clear();
    await tester.longPress(find.byKey(monthStripKey(tuesday)));
    await tester.pumpAndSettle();
    // Setup sanity: the long press created on the 21st.
    expect(host.creates, hasLength(1));
    expect(
      CalendarDates.dayNumber(host.creates.single.start),
      CalendarDates.dayNumber(tuesday),
    );
    // The press asks neither dayLimit nor allowsOverlaps.
    expect(names(), <String>["earliestStartOn"]);
  });

  testWidgets("RC17 Month's long press after a set of store hours off the "
      "grid and before the next build creates nothing and reports the "
      "rules' ArgumentError, and the build throws the store hours'", (
    tester,
  ) async {
    final store = storeOf(
      const <CalendarEntry<String>>[],
      hours: CalendarDayHours(8 * 60, 18 * 60),
    );
    final host = Host(
      store,
      view: CalendarViewKind.month,
      day: tuesday,
      time: at(tuesday, 11, 7),
    );
    await host.pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(monthStripKey(thursday))),
    );
    store.hours = CalendarDayHours(8 * 60 + 10, 17 * 60 + 50);
    await recordingErrors((errors) async {
      await tester.pump(kLongPressTimeout + kPressTimeout);
      expect(host.creates, isEmpty);
      expect(errors, isNotEmpty);
      expect(
        errors.first.exception,
        isArgumentError.having((error) => error.name, "name", "hours"),
      );
      expect(
        errors.last.exception,
        isArgumentError.having((error) => error.name, "name", "store.hours"),
      );
    });
    await gesture.up();
  });

  testWidgets("MR4 with no onMoveRequest, a move whose write the caching "
      "store fails leaves no error uncaught, and its block shows the stored "
      "entry again, at its stored times and not pending", (tester) async {
    final source = HeldReplaces(<CalendarEntry<String>>[
      entryOf("meet", at(tuesday, 10), at(tuesday, 11)),
    ]);
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    await pumpWriteWeek(tester, store);
    final from = slotCenter(tester, tuesday, 10 * 60);
    final to = slotCenter(tester, tuesday, 14 * 60);
    final stored = tester.getRect(blockFinder("meet", tuesday));
    final requested = stored.shift(to - from);
    final uncaught = <Object>[];
    await dropInZone(tester, from, to, uncaught);
    // Setup sanity: the drop's move shows at the requested times, and the
    // calendar wrote it through the store.
    expect(tester.getRect(blockFinder("meet", tuesday)), nearRect(requested));
    expect(source.replaces, hasLength(1));
    source.replaces.single.completeError(StateError("Offline."));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(uncaught, isEmpty);
    expect(tester.getRect(blockFinder("meet", tuesday)), nearRect(stored));
    expect(
      find.descendant(
        of: blockFinder("meet", tuesday),
        matching: find.byType(CalendarActivityIndicator),
      ),
      findsNothing,
    );
  });

  testWidgets("MR5 with no onMoveRequest, a move whose write the store "
      "throws within the call leaves no error uncaught, and its block shows "
      "at its stored times again", (tester) async {
    final meet = entryOf("meet", at(tuesday, 10), at(tuesday, 11));
    final store = ThrowingMoveStore(<CalendarEntry<String>>[
      meet,
    ], StateError("Refused."));
    addTearDown(store.dispose);
    await pumpWriteWeek(tester, store);
    final stored = tester.getRect(blockFinder("meet", tuesday));
    final uncaught = <Object>[];
    await dropInZone(
      tester,
      slotCenter(tester, tuesday, 10 * 60),
      slotCenter(tester, tuesday, 14 * 60),
      uncaught,
    );
    // Setup sanity: the calendar wrote the drop's move through the store.
    expect(store.moves, <CalendarEntry<String>>[
      meet.copyWith(start: at(tuesday, 14), end: at(tuesday, 15)),
    ]);
    expect(uncaught, isEmpty);
    expect(tester.getRect(blockFinder("meet", tuesday)), nearRect(stored));
  });

  testWidgets("MR6 with no onMoveRequest, a move the in-memory store "
      "stores, whose onChanged then throws, leaves no error uncaught and "
      "reports the throw", (tester) async {
    final meet = entryOf("meet", at(tuesday, 10), at(tuesday, 11));
    const thrown = HostFailure();
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[meet],
      onChanged: (old, entry) {
        throw thrown;
      },
    );
    addTearDown(store.dispose);
    await pumpWriteWeek(tester, store);
    final uncaught = <Object>[];
    await dropInZone(
      tester,
      slotCenter(tester, tuesday, 10 * 60),
      slotCenter(tester, tuesday, 14 * 60),
      uncaught,
    );
    // Setup sanity: the store stored the drop's move.
    expect(
      store.storedEntry("meet"),
      meet.copyWith(start: at(tuesday, 14), end: at(tuesday, 15)),
    );
    expect(uncaught, isEmpty);
    expect(tester.takeException(), same(thrown));
  });
}

/// PV22's and PV23's gestures in Day on Tuesday, each under a policy
/// [policyOf] makes, and the times each requests, resize first: busy-a,
/// from 08:00 to 09:00, has its end dragged toward 10:45, past
/// tentative-t, from 09:30 to 10:00, onto busy-b, from 10:30 to 11:00;
/// then busy-a is moved onto 10:30, where busy-b, and tentative-t from
/// 11:00 to 12:30, share its times. Each gesture asks the policy about
/// busy-b, which its setup sanity checks for a [PairRecordingPolicy].
Future<List<(DateTime, DateTime)>> landingRequests(
  WidgetTester tester,
  CalendarEditPolicy<String> Function() policyOf,
) async {
  final requested = <(DateTime, DateTime)>[];
  Future<void> request(CalendarMoveRequest<String> request) async {
    requested.add((request.requested.start, request.requested.end));
  }

  void expectAskedAboutBusyB(CalendarEditPolicy<String> policy, String reason) {
    if (policy is PairRecordingPolicy<String>) {
      expect(
        policy.asked.where((ask) {
          return ask.other.id == "busy-b" &&
              ask.candidate.entry?.id == "busy-a";
        }),
        isNotEmpty,
        reason: reason,
      );
    }
  }

  var policy = policyOf();
  var host = Host(
    storeOf(<CalendarEntry<String>>[
      entryOf("busy-a", at(tuesday, 8), at(tuesday, 9)),
      entryOf("tentative-t", at(tuesday, 9, 30), at(tuesday, 10)),
      entryOf("busy-b", at(tuesday, 10, 30), at(tuesday, 11)),
    ]),
    view: CalendarViewKind.day,
    day: tuesday,
    time: at(monday, 8),
    policy: policy,
    onMoveRequest: request,
  );
  await host.pump(tester);
  await select(tester, blockFinder("busy-a"));
  final block = tester.getRect(blockFinder("busy-a"));
  final edge = Offset(block.center.dx, block.bottom - 2.0);
  final end = Offset(
    edge.dx,
    slotRect(tester, tuesday, 10 * 60 + 30, week: false).bottom - 2.0,
  );
  final gesture = await tester.startGesture(edge);
  await gesture.moveTo(Offset.lerp(edge, end, 0.5)!);
  await tester.pump();
  await gesture.moveTo(end);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
  expectAskedAboutBusyB(policy, "resize");

  policy = policyOf();
  host = Host(
    storeOf(<CalendarEntry<String>>[
      entryOf("busy-a", at(tuesday, 8), at(tuesday, 9)),
      entryOf("busy-b", at(tuesday, 10, 30), at(tuesday, 11)),
      entryOf("tentative-t", at(tuesday, 11), at(tuesday, 12, 30)),
    ]),
    view: CalendarViewKind.day,
    day: tuesday,
    time: at(monday, 8),
    policy: policy,
    onMoveRequest: request,
  );
  await host.pump(tester);
  final moving = await liftOnto(
    tester,
    blockFinder("busy-a"),
    slotRect(tester, tuesday, 10 * 60 + 30, week: false),
  );
  await moving.up();
  await tester.pumpAndSettle();
  expectAskedAboutBusyB(policy, "move");
  return requested;
}

/// The clock readings of [nows], each once.
Set<DateTime> timesOf(Iterable<CalendarNow> nows) {
  return <DateTime>{for (final now in nows) now.time};
}

/// What a [_ReloadedDayLimit] answers as its day limit, which a test sets
/// as a hot reload changes what a getter answers.
int _reloadedDayLimit = 1;

/// Allows everything, and answers [_reloadedDayLimit] as its day limit.
/// Compared by identity, so one instance stays `==` to itself across a
/// reload.
final class _ReloadedDayLimit extends CalendarEditPolicy<String> {
  const _ReloadedDayLimit();

  @override
  int? get dayLimit {
    return _reloadedDayLimit;
  }
}

/// Allows everything, and answers a day limit of 0, under the least a
/// policy may give.
final class _ZeroDayLimit extends CalendarEditPolicy<String> {
  const _ZeroDayLimit();

  @override
  int? get dayLimit {
    return 0;
  }
}

/// Allows everything, recording the [CalendarNow] each answer is asked
/// at in [nows] and the name of each answer asked in [askers].
final class _NowRecordingPolicy extends CalendarEditPolicy<String> {
  final List<CalendarNow> nows = <CalendarNow>[];
  final Set<String> askers = <String>{};

  void _note(String name, CalendarNow now) {
    askers.add(name);
    nows.add(now);
  }

  @override
  bool mayMove(CalendarEntry<String> entry, CalendarNow now) {
    _note("mayMove", now);
    return true;
  }

  @override
  CalendarResizeEdges resizableEdges(
    CalendarEntry<String> entry,
    CalendarNow now,
  ) {
    _note("resizableEdges", now);
    return CalendarResizeEdges.both;
  }

  @override
  bool mayEdit(CalendarEntry<String> entry, CalendarNow now) {
    _note("mayEdit", now);
    return true;
  }

  @override
  bool mayDelete(CalendarEntry<String> entry, CalendarNow now) {
    _note("mayDelete", now);
    return true;
  }

  @override
  DateTime? earliestStartOn(DateTime day, CalendarNow now) {
    _note("earliestStartOn", now);
    return day;
  }
}
