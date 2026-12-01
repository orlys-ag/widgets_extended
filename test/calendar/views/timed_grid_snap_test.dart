/// The timed grid's steps within its slots: a row per step and a line per
/// slot, the least slot height spread over a slot's steps, the gestures
/// snapping to the step, a hold's create of the one step under it, a
/// block's tall flag counted in slots, and a new slot or step length.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/presentation/calendar_builders.dart';
import 'package:widgets_extended/calendar/views/create_details.dart';
import 'package:widgets_extended/calendar/views/pinch_zoom.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../view_doubles.dart';

final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);

/// [day] at [hour] and [minute] by the wall clock.
DateTime at(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

CalendarEntry<String> entryOf(String id, DateTime start, DateTime end) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id,
    color: const Color(0xFF336699),
    payload: id,
  );
}

/// A canvas that records the rects and the lines drawn on it. Every other
/// call is ignored.
class RecordingCanvas implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];
  final List<({Offset from, Offset to})> lines = <({Offset from, Offset to})>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add((rect: rect, paint: paint));
  }

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((from: p1, to: p2));
  }

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return null;
  }
}

/// What a test pumps: an editable grid, Week from [monday] under a day
/// header where [week] is true and Day over [tuesday] otherwise, over a
/// whole day, in a view 800 wide and 2000 tall, under an unrestricted
/// policy. Its slots are [slotMinutes] long and its steps [snapMinutes],
/// and its least slot height is [minSlotHeight], each of which [rebuild]
/// builds the grid again with. [creates] records each create it reports,
/// whose future is [createFlow]'s where that is set, and [details] the
/// details its blocks' builder was last given, by entry id.
class Harness {
  Harness(
    this.store, {
    this.week = true,
    this.slotMinutes = 30,
    this.snapMinutes = 15,
    this.minSlotHeight = defaultMinSlotHeight,
  });

  final MemoryCalendarStore<String> store;
  final bool week;
  int slotMinutes;
  int? snapMinutes;
  double minSlotHeight;

  final List<CalendarCreateDetails> creates = <CalendarCreateDetails>[];
  Completer<void>? createFlow;
  final Map<String, CalendarBlockDetails> details =
      <String, CalendarBlockDetails>{};
  final ValueNotifier<CalendarNow> now = ValueNotifier<CalendarNow>(
    CalendarNow(time: DateTime(2026, 1, 5, 9), today: DateTime(2026, 1, 5)),
  );

  DateTime get first {
    return week ? monday : tuesday;
  }

  String get name {
    return week ? "Week" : "Day";
  }

  TimedGrid<String> grid() {
    return TimedGrid<String>(
      key: ObjectKey(this),
      store: store,
      firstDay: first,
      dayCount: week ? 7 : 1,
      selectedDay: first,
      now: now,
      onSelectDay: (day) {},
      onEntryTap: (details) {},
      onCreateRange: (details) {
        creates.add(details);
        return createFlow?.future ?? Future<void>.value();
      },
      onMoveRequest: writeMoveTo(store),
      editable: true,
      editPolicy: const UnrestrictedEditPolicy<String>(),
      slotMinutes: slotMinutes,
      snapMinutes: snapMinutes,
      minSlotHeight: minSlotHeight,
      showsDayHeader: week,
      blockBuilder: _recordDetails,
    );
  }

  /// The grid's block builder, which records each block's details: a
  /// tear-off of one harness, equal across builds, as a new builder draws
  /// every block again.
  Widget _recordDetails(
    BuildContext context,
    CalendarShownEntry<String> entry,
    CalendarBlockDetails details,
  ) {
    this.details[entry.entry.id!] = details;
    return const SizedBox.expand();
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 2000.0);
    addTearDown(tester.view.reset);
    addTearDown(now.dispose);
    await tester.pumpWidget(MaterialApp(home: grid()));
    await tester.pumpAndSettle();
  }

  /// Builds the grid again with the fields as they are now, and lets it
  /// settle.
  Future<void> rebuild(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: grid()));
    await tester.pumpAndSettle();
  }

  /// The length of one step, one row.
  int get stepMinutes {
    return snapMinutes ?? slotMinutes;
  }

  /// The board's rows: its row count.
  int rowCount(WidgetTester tester) {
    return viewportOf(tester).controller.rows.axis.trackCount;
  }

  /// The row of the first step: the board's rows less the steps of the
  /// day and the room below them.
  int firstSlotRow(WidgetTester tester) {
    return rowCount(tester) - CalendarDates.minutesPerDay ~/ stepMinutes - 1;
  }

  /// The row of the step starting at [minute].
  int rowOf(WidgetTester tester, int minute) {
    return firstSlotRow(tester) + minute ~/ stepMinutes;
  }

  /// The column of [day], which the grid shows.
  int colOf(DateTime day) {
    return week ? 1 + CalendarDates.daysBetween(monday, day) : 1;
  }

  /// The global rect of the step starting at [minute] in [day]'s column.
  Rect stepRect(WidgetTester tester, DateTime day, int minute) {
    return cellRect(tester, rowOf(tester, minute), colOf(day));
  }
}

/// The grid's viewport.
RenderBoardViewport<GridKey> viewportOf(WidgetTester tester) {
  return tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
}

/// The global rect of the grid's cell at [row] and [col].
Rect cellRect(WidgetTester tester, int row, int col) {
  final viewport = viewportOf(tester);
  final rect = viewport.rectOfCell(row, col)!;
  return viewport.localToGlobal(rect.topLeft) & rect.size;
}

/// What the grid's background draws, in the viewport's paint space.
RecordingCanvas backgroundOf(WidgetTester tester) {
  final viewport = viewportOf(tester);
  final canvas = RecordingCanvas();
  viewport.background!.paint(canvas, viewport);
  return canvas;
}

/// The heights of the lines the grid's background draws across the days,
/// in the viewport's paint space.
List<double> lineHeightsOf(WidgetTester tester) {
  return <double>[
    for (final line in backgroundOf(tester).lines)
      if (line.from.dy == line.to.dy) line.from.dy,
  ];
}

/// The rects the grid's background strokes, a range's or a landing's
/// edge, in the viewport's paint space.
List<Rect> strokedRects(WidgetTester tester) {
  return <Rect>[
    for (final record in backgroundOf(tester).rects)
      if (record.paint.style == PaintingStyle.stroke) record.rect,
  ];
}

/// The top of the row [row] in the viewport's paint space.
double rowTop(WidgetTester tester, int row) {
  return viewportOf(tester).rectOfCell(row, 1)!.top;
}

/// Lifts the block [block] at its centre, moves it by [by], drops it, and
/// lets the drop settle.
Future<void> moveBlock(WidgetTester tester, Finder block, Offset by) async {
  final gesture = await tester.startGesture(tester.getCenter(block));
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await gesture.moveBy(by);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// The block of [id]'s piece on [day].
Finder blockFinder(String id, DateTime day) {
  return find.byKey(blockKey(id, day));
}

MemoryCalendarStore<String> storeOf(List<CalendarEntry<String>> entries) {
  final store = MemoryCalendarStore<String>(entries: entries);
  addTearDown(store.dispose);
  return store;
}

void main() {
  testWidgets("SN1 at 30-minute slots and 15-minute steps, in Week and in "
      "Day, a row holds each step, and a line runs along the top of each "
      "slot and the hours' end and of no other step", (tester) async {
    for (final week in <bool>[true, false]) {
      final harness = Harness(
        storeOf(const <CalendarEntry<String>>[]),
        week: week,
      );
      await harness.pump(tester);
      // The day header in Week, the rule above the strip, its empty row
      // and the room above the hours, then the steps and the room below.
      expect(
        harness.rowCount(tester),
        (week ? 1 : 0) + 3 + 96 + 1,
        reason: harness.name,
      );
      final lines = lineHeightsOf(tester);
      final first = harness.firstSlotRow(tester);
      final slotTops = <double>[
        for (var step = 0; step <= 96; step += 2) rowTop(tester, first + step),
      ];
      expect(lines, hasLength(slotTops.length), reason: harness.name);
      for (final top in slotTops) {
        expect(
          lines.where((y) => (y - top).abs() <= 1.0),
          hasLength(1),
          reason: "${harness.name}: the line at $top",
        );
      }
    }
  });

  testWidgets("SN2 the least slot height holds a slot of two steps, each "
      "row half of it", (tester) async {
    final harness = Harness(
      storeOf(const <CalendarEntry<String>>[]),
      week: false,
      minSlotHeight: 48.0,
    );
    await harness.pump(tester);
    // The 48 slots at 48 px each pass the view's height, so they do not
    // stretch, where a stretched slot would be under 42 px.
    expect(harness.stepRect(tester, tuesday, 10 * 60).height, 24.0);
    expect(harness.stepRect(tester, tuesday, 10 * 60 + 15).height, 24.0);
  });

  testWidgets("SN3 a hold on the upper or the lower half of a slot reports "
      "that half's step alone, with no length chosen, in Week and in Day", (
    tester,
  ) async {
    for (final week in <bool>[true, false]) {
      final harness = Harness(
        storeOf(const <CalendarEntry<String>>[]),
        week: week,
      );
      await harness.pump(tester);
      for (final minute in const <int>[10 * 60, 10 * 60 + 15]) {
        await tester.longPressAt(
          harness.stepRect(tester, tuesday, minute).center,
        );
        await tester.pumpAndSettle();
      }
      expect(
        harness.creates.map((details) => details.range),
        <CalendarCreateRange>[
          CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 10, 15)),
          CalendarCreateRange(
            start: at(tuesday, 10, 15),
            end: at(tuesday, 10, 30),
          ),
        ],
        reason: harness.name,
      );
      expect(harness.creates.map((details) => details.userChoseLength), <bool>[
        false,
        false,
      ], reason: harness.name);
    }
  });

  testWidgets("SN4 a create drag from a slot's lower half to the next "
      "slot's upper half reports the steps between, and marks them while "
      "the create flow is open", (tester) async {
    final harness = Harness(storeOf(const <CalendarEntry<String>>[]))
      ..createFlow = Completer<void>();
    await harness.pump(tester);
    final from = harness.stepRect(tester, tuesday, 10 * 60 + 15);
    final to = harness.stepRect(tester, tuesday, 10 * 60 + 30);
    final gesture = await tester.startGesture(from.center);
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await gesture.moveTo(to.center);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      harness.creates.single.range,
      CalendarCreateRange(start: at(tuesday, 10, 15), end: at(tuesday, 10, 45)),
    );
    expect(harness.creates.single.userChoseLength, isTrue);
    final first = harness.firstSlotRow(tester);
    final marked = strokedRects(tester).single;
    // The mark's edge lies 1 px inside the range's rect.
    expect(
      marked.top,
      moreOrLessEquals(rowTop(tester, first + 41) + 1.0, epsilon: 0.01),
    );
    expect(
      marked.bottom,
      moreOrLessEquals(rowTop(tester, first + 43) - 1.0, epsilon: 0.01),
    );
    harness.createFlow!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets("SN5 a block moved one step lower lands a quarter hour "
      "later, and an end dragged one step lower ends a quarter hour "
      "later", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      entryOf("task", at(tuesday, 9), at(tuesday, 10)),
    ]);
    final harness = Harness(store);
    await harness.pump(tester);
    final step = harness.stepRect(tester, tuesday, 9 * 60).height;
    await moveBlock(
      tester,
      blockFinder("task", tuesday),
      Offset(0.0, step + 2.0),
    );
    expect(store.storedEntry("task")!.start, at(tuesday, 9, 15));
    expect(store.storedEntry("task")!.end, at(tuesday, 10, 15));

    final block = blockFinder("task", tuesday);
    final lift = await tester.startGesture(tester.getCenter(block));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await lift.up();
    await tester.pumpAndSettle();
    final rect = tester.getRect(block);
    final resize = await tester.startGesture(
      Offset(rect.center.dx, rect.bottom - 3.0),
    );
    await resize.moveBy(Offset(0.0, step + 2.0));
    await tester.pump();
    await resize.up();
    await tester.pumpAndSettle();
    expect(store.storedEntry("task")!.start, at(tuesday, 9, 15));
    expect(store.storedEntry("task")!.end, at(tuesday, 10, 30));
  });

  testWidgets("SN6 a block is tall from three slots, six steps, and not "
      "from three steps", (tester) async {
    final harness = Harness(
      storeOf(<CalendarEntry<String>>[
        entryOf("short", at(tuesday, 9), at(tuesday, 9, 45)),
        entryOf("long", at(tuesday, 11), at(tuesday, 12, 30)),
      ]),
    );
    await harness.pump(tester);
    expect(harness.details["short"]!.tall, isFalse);
    expect(harness.details["long"]!.tall, isTrue);
  });

  testWidgets("SN7 a new slot length at the same steps redraws the lines "
      "and builds the blocks again with whether they cover three slots", (
    tester,
  ) async {
    final harness = Harness(
      storeOf(<CalendarEntry<String>>[
        entryOf("task", at(tuesday, 11), at(tuesday, 11, 45)),
      ]),
      slotMinutes: 15,
    );
    await harness.pump(tester);
    // Setup sanity: at 15-minute slots the block covers three of them, and
    // a line runs along the top of each step.
    expect(harness.details["task"]!.tall, isTrue);
    expect(lineHeightsOf(tester), hasLength(97));
    final rows = harness.rowCount(tester);
    final height = harness.stepRect(tester, tuesday, 11 * 60).height;
    harness.slotMinutes = 30;
    await harness.rebuild(tester);
    // The rows and their heights are as they were.
    expect(harness.rowCount(tester), rows);
    expect(harness.stepRect(tester, tuesday, 11 * 60).height, height);
    expect(harness.details["task"]!.tall, isFalse);
    expect(lineHeightsOf(tester), hasLength(49));
  });

  testWidgets("SN8 a new step length clears the range an open create flow "
      "marks", (tester) async {
    final harness = Harness(storeOf(const <CalendarEntry<String>>[]))
      ..createFlow = Completer<void>();
    await harness.pump(tester);
    await tester.longPressAt(
      harness.stepRect(tester, tuesday, 10 * 60 + 15).center,
    );
    await tester.pumpAndSettle();
    // Setup sanity: the flow is open on its range, which the grid marks.
    expect(harness.creates, hasLength(1));
    expect(strokedRects(tester), hasLength(1));
    harness.snapMinutes = 5;
    await harness.rebuild(tester);
    // The grid took the new steps.
    expect(harness.rowCount(tester), 1 + 3 + 288 + 1);
    expect(strokedRects(tester), isEmpty);
    harness.createFlow!.complete();
    await tester.pumpAndSettle();
  });
}
