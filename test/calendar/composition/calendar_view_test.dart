/// The calendar: the views its parameters list and the one it opens on,
/// the header built in, hidden or built by the host, what its gestures
/// report and the routes it opens, the cost of a pinch, a fold and the
/// month picker, the store's hours and range, the theme's motion and
/// strip row, a move of the calendar under a new parent, a clock reading
/// UTC or a `TZDateTime`, and the source rules a release build depends on.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:widgets_extended/board/board.dart';
import 'package:widgets_extended/calendar/composition/calendar_card.dart';
import 'package:widgets_extended/calendar/composition/calendar_day_picker.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_theme_extension.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/history_lock_policy.dart';
import 'package:widgets_extended/calendar/presentation/calendar_builders.dart';
import 'package:widgets_extended/calendar/presentation/calendar_localizations.dart';
import 'package:widgets_extended/calendar/presentation/calendar_theme.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';
import 'package:widgets_extended/calendar/views/answer_builder.dart';
import 'package:widgets_extended/calendar/views/create_details.dart';
import 'package:widgets_extended/calendar/views/day_cell.dart';
import 'package:widgets_extended/calendar/views/day_list.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/month_picker.dart';
import 'package:widgets_extended/calendar/views/month_strip.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/timed_grid_layout.dart';
import 'package:widgets_extended/calendar/views/view_details.dart';
import 'package:widgets_extended/calendar/views/week_strip.dart';

import '../../scheduling/dst_days.dart';
import '../../scheduling/zones.dart';
import 'counting_app_delegate.dart';
import 'recording_store.dart';

final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);
final DateTime wednesday = DateTime(2026, 4, 22);
final DateTime thursday = DateTime(2026, 4, 23);
final DateTime saturday = DateTime(2026, 4, 25);
final DateTime sunday = DateTime(2026, 4, 26);

/// 11:07 on Tuesday April 21 2026.
DateTime fixedClock() {
  return DateTime(2026, 4, 21, 11, 7);
}

/// A theme with no ink splash, whose shader a widget test cannot load.
ThemeData plainTheme({List<ThemeExtension<dynamic>>? extensions}) {
  return ThemeData(
    splashFactory: NoSplash.splashFactory,
    extensions: extensions,
  );
}

/// [home] under a MaterialApp, with no Scaffold.
Widget app(
  Widget home, {
  ThemeData? theme,
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
}) {
  return MaterialApp(
    theme: theme ?? plainTheme(),
    navigatorObservers: observers,
    home: home,
  );
}

/// Lays the test out in a view 800 wide and 2000 tall, in which Week's and
/// Day's grids show every slot of the day.
void useTallView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800.0, 2000.0);
  addTearDown(tester.view.reset);
}

/// An entry from [start] to [end] minutes after [day]'s midnight.
CalendarEntry<String> entryOf(String id, DateTime day, int start, int end) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(day.year, day.month, day.day, 0, start),
    end: DateTime(day.year, day.month, day.day, 0, end),
    title: id,
    color: const Color(0xFF336699),
    payload: id,
  );
}

/// [hour]:[minute] on [day].
DateTime at(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

/// The month grid's days of [day]'s month under [weekdays].
DayRange gridRange(
  DateTime day, {
  CalendarWeekdaySet weekdays = CalendarWeekdaySet.all,
}) {
  final grid = CalendarMonthGrid.of(day, weekdays: weekdays);
  return (first: grid.firstDay, last: grid.lastDay);
}

/// A data source that answers each read within the call, through a
/// [SynchronousFuture], with the entries covering its days, or, while
/// [holds] is set, holds the answer until the test runs [pending]; and
/// that records the days of each read in [reads].
class HeldSource implements CalendarDataSource<String> {
  HeldSource(this.entries);

  final List<CalendarEntry<String>> entries;

  bool holds = false;

  /// A day whose reads wait in [pending] whatever [holds] says; null for
  /// none.
  DateTime? withheld;

  final List<VoidCallback> pending = <VoidCallback>[];

  /// The days of each read, in the order asked.
  final List<({DateTime first, DateTime last})> reads =
      <({DateTime first, DateTime last})>[];

  /// What each read throws within the call while it is set, once it has
  /// recorded its days in [reads].
  Object? failure;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    reads.add((first: first, last: last));
    final thrown = failure;
    if (thrown != null) {
      throw thrown;
    }
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    final day = withheld;
    final withholds =
        day != null &&
        CalendarDates.dayNumber(day) >= from &&
        CalendarDates.dayNumber(day) <= to;
    final answer = <CalendarEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= to &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
          entry,
    ];
    if (!holds && !withholds) {
      return SynchronousFuture<List<CalendarEntry<String>>>(answer);
    }
    final completer = Completer<List<CalendarEntry<String>>>();
    pending.add(() {
      completer.complete(answer);
    });
    return completer.future;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return SynchronousFuture<CalendarEntry<String>>(entry);
  }

  @override
  Future<void> delete(String id) {
    return SynchronousFuture<void>(null);
  }
}

/// Records the routes pushed while [recording] is set.
class PushRecorder extends NavigatorObserver {
  bool recording = false;

  final List<Route<dynamic>> pushes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (recording) {
      pushes.add(route);
    }
  }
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

/// The block of [id]'s piece on [day], or with no [day] the one block of
/// [id].
Finder blockFinder(String id, [DateTime? day]) {
  if (day != null) {
    return find.byKey(blockKey(id, day));
  }
  return find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> && key.value.startsWith("block-$id@");
  });
}

/// The one timed grid's viewport.
RenderBoardViewport<GridKey> gridViewport(WidgetTester tester) {
  return tester.allRenderObjects
      .whereType<RenderBoardViewport<GridKey>>()
      .single;
}

/// The grid row of the slot holding [minute], a minute after midnight, in
/// the one timed grid shown now: its first slot row, under the day header
/// in Week, the all-day strip's rows and the room above the slots, which is
/// its board's row count less its slot rows and the room below them, plus
/// the slots from its hours' start.
int gridRowOf(int minute) {
  final grid =
      find
              .byWidgetPredicate((widget) {
                return widget is TimedGrid;
              })
              .evaluate()
              .single
              .widget
          as TimedGrid;
  final board =
      find
              .byWidgetPredicate((widget) {
                return widget is Board<GridKey, Object?>;
              })
              .evaluate()
              .single
              .widget
          as Board<GridKey, Object?>;
  final hours = grid.hours;
  final firstSlotRow =
      board.controller.rows.axis.trackCount -
      hours.slotCountOf(grid.slotMinutes) -
      1;
  return firstSlotRow + (minute - hours.start) ~/ grid.slotMinutes;
}

/// Week's grid row of [minute] ([gridRowOf]).
int weekRowOf(int minute) {
  return gridRowOf(minute);
}

/// Day's grid row of [minute] ([gridRowOf]).
int dayRowOf(int minute) {
  return gridRowOf(minute);
}

/// Week's grid row of its all-day strip's first row, under the day header
/// and the rule above the strip.
const int weekStripRow = 2;

/// Day's grid row of its all-day strip's first row, under the rule above
/// the strip.
const int dayStripRow = 1;

/// Week's grid column of [day], Monday's being 1.
int weekColOf(DateTime day) {
  return 1 + CalendarDates.weekdayColumnOfDay(CalendarDates.dayNumber(day));
}

/// The global centre of the timed grid's cell at [row] and [col].
Offset cellCenter(WidgetTester tester, int row, int col) {
  final viewport = gridViewport(tester);
  return viewport.localToGlobal(viewport.rectOfCell(row, col)!.center);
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

/// A mouse press on the cell centred at [at] that moves 5 logical pixels
/// within it, past the 4 a mouse press moves before it starts a create
/// range, and lets go: a create of the slot.
Future<void> dragInCell(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  await gesture.moveBy(const Offset(5.0, 0.0));
  await tester.pump();
  await gesture.up();
}

/// A mouse press at [from] that moves to the point halfway to [to], then
/// to [to], pumping a frame after each move, and lets go.
Future<void> mouseDrag(WidgetTester tester, Offset from, Offset to) async {
  final gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
  await tester.pump();
  await gesture.moveTo(to);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// A press of [kind] at [at] held past the long-press timeout, then let go
/// where it began.
Future<void> holdInPlace(
  WidgetTester tester,
  Offset at, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(at, kind: kind);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// The global rect from the top of the timed grid's cell at row [first] to
/// the bottom of its cell at row [last], both in column [col]: the two
/// cells' rects in the viewport's paint space, joined and mapped through
/// the viewport's localToGlobal.
Rect gridRowsRect(WidgetTester tester, int first, int last, int col) {
  final viewport = gridViewport(tester);
  final joined = viewport
      .rectOfCell(first, col)!
      .expandToInclude(viewport.rectOfCell(last, col)!);
  return Rect.fromPoints(
    viewport.localToGlobal(joined.topLeft),
    viewport.localToGlobal(joined.bottomRight),
  );
}

/// Records each create a calendar reports through
/// [CalendarView.onCreateRange], with what [expected] gives at the report.
class CreateRecorder {
  /// Read inside the callback, at each report.
  Rect Function() expected = () {
    return Rect.zero;
  };

  final List<({CalendarCreateDetails details, Rect expected})> reports =
      <({CalendarCreateDetails details, Rect expected})>[];

  Future<void> call(CalendarCreateDetails details) async {
    reports.add((details: details, expected: expected()));
  }
}

/// What [ArmedTimes.formatTime] throws while armed.
class LabelFailure implements Exception {
  const LabelFailure();
}

/// English, but for the times of day, whose writing throws a
/// [LabelFailure] while [armed].
final class ArmedTimes extends DefaultCalendarLocalizations {
  ArmedTimes();

  bool armed = false;

  @override
  String formatTime(int minute, CalendarHourLabelFormat format) {
    if (armed) {
      throw const LabelFailure();
    }
    return super.formatTime(minute, format);
  }
}

/// Gives [strings] for every locale.
class ArmedTimesDelegate extends LocalizationsDelegate<CalendarLocalizations> {
  const ArmedTimesDelegate(this.strings);

  final CalendarLocalizations strings;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarLocalizations>(strings);
  }

  @override
  bool shouldReload(ArmedTimesDelegate old) {
    return !identical(old.strings, strings);
  }
}

/// The decoration of Agenda's and Month's create mark under the theme above
/// [view]: the theme's primary tint, edged in its primary colour.
BoxDecoration createMarkIn(WidgetTester tester, Finder view) {
  final theme = CalendarTheme.of(tester.element(view));
  return BoxDecoration(
    color: theme.primaryTint,
    border: Border.all(color: theme.primary, width: 2.0),
  );
}

/// The create marks, boxes drawing [mark], under [of].
Finder createMarksUnder(Finder of, BoxDecoration mark) {
  return find.descendant(
    of: of,
    matching: find.byWidgetPredicate((widget) {
      return widget is DecoratedBox && widget.decoration == mark;
    }),
  );
}

/// The nearest Material above [element].
Material? nearestMaterial(Element element) {
  Material? found;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Material) {
      found = widget;
      return false;
    }
    return true;
  });
  return found;
}

/// The Materials between the timed grid and the calendar above it.
int materialsAboveGrid(WidgetTester tester) {
  final grid = tester.element(find.byType(TimedGrid<String>));
  final calendar = tester.element(find.byType(CalendarView<String>));
  var count = 0;
  grid.visitAncestorElements((ancestor) {
    if (identical(ancestor, calendar)) {
      return false;
    }
    if (ancestor.widget is Material) {
      count++;
    }
    return true;
  });
  return count;
}

/// Each argument list of an `assert(` in [source], to its matching
/// parenthesis.
List<String> assertArguments(String source) {
  final found = <String>[];
  for (final match in RegExp(r"\bassert\(").allMatches(source)) {
    var depth = 1;
    var at = match.end;
    while (depth > 0) {
      final char = source[at];
      if (char == "(") {
        depth++;
      } else if (char == ")") {
        depth--;
      }
      at++;
    }
    found.add(source.substring(match.end, at - 1));
  }
  return found;
}

/// The body of the method whose declaration [signature] starts, to its
/// matching brace.
String methodBody(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNot(-1), reason: signature);
  final open = source.indexOf("{", start + signature.length);
  var depth = 1;
  var at = open + 1;
  while (depth > 0) {
    final char = source[at];
    if (char == "{") {
      depth++;
    } else if (char == "}") {
      depth--;
    }
    at++;
  }
  return source.substring(open + 1, at - 1);
}

const List<String> builtInHeaderTooltips = <String>[
  "Calendar view",
  "Previous month",
  "Pick a month",
];

void main() {
  late RecordingStore store;

  setUp(() {
    store = RecordingStore();
  });

  tearDown(() {
    store.dispose();
  });

  testWidgets("CV1 a calendar under a MaterialApp with no Scaffold builds "
      "the header's ink and draws its views on the theme's body text, and "
      "under a Scaffold takes the Scaffold's Material", (tester) async {
    await tester.pumpWidget(
      app(CalendarView<String>(store: store, clock: fixedClock)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final calendar = find.byType(CalendarView<String>);
    expect(
      find.descendant(of: calendar, matching: find.byType(Scaffold)),
      findsNothing,
    );
    expect(
      find.descendant(of: calendar, matching: find.byType(AppBar)),
      findsNothing,
    );
    expect(find.byType(DayList<String>), findsOneWidget);
    expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
    final list = tester.element(find.byType(DayList<String>));
    final style = DefaultTextStyle.of(list).style;
    expect(style.decoration, anyOf(isNull, TextDecoration.none));
    final body = Theme.of(list).textTheme.bodyMedium!;
    expect(body.fontFamily, isNotNull);
    expect(style.fontFamily, body.fontFamily);

    await tester.pumpWidget(
      app(
        Scaffold(
          body: CalendarView<String>(store: store, clock: fixedClock),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scaffolds = nearestMaterial(
      tester.element(find.byType(CalendarView<String>)),
    );
    expect(scaffolds, isNotNull);
    expect(
      nearestMaterial(tester.element(find.byType(DayList<String>))),
      same(scaffolds),
    );
  });

  testWidgets("CV2 the view menu lists the views given, exactly and in "
      "their order", (tester) async {
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          clock: fixedClock,
          views: const <CalendarViewKind>[
            CalendarViewKind.month,
            CalendarViewKind.agenda,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip("Calendar view"));
    await tester.pumpAndSettle();
    final items = tester.widgetList<PopupMenuItem<CalendarViewKind>>(
      find.byType(PopupMenuItem<CalendarViewKind>),
    );
    expect(
      <CalendarViewKind?>[for (final item in items) item.value],
      <CalendarViewKind>[CalendarViewKind.month, CalendarViewKind.agenda],
    );
    expect(
      <String?>[
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: find.byType(PopupMenuItem<CalendarViewKind>),
            matching: find.byType(Text),
          ),
        ))
          text.data,
      ],
      <String>["Month", "Agenda"],
    );
  });

  testWidgets("CV3 the calendar opens on the controller's view where the "
      "views list it, and with no controller on the first view listed", (
    tester,
  ) async {
    const views = <CalendarViewKind>[
      CalendarViewKind.month,
      CalendarViewKind.agenda,
    ];
    final controller = CalendarController(view: CalendarViewKind.agenda);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          views: views,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DayList<String>), findsOneWidget);
    expect(find.byType(MonthBoard<String>), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      app(CalendarView<String>(store: store, clock: fixedClock, views: views)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MonthBoard<String>), findsOneWidget);
    expect(find.byType(DayList<String>), findsNothing);
  });

  testWidgets("CV4 with one view listed the header has no view button", (
    tester,
  ) async {
    Widget calendar(List<CalendarViewKind> views) {
      return app(
        CalendarView<String>(store: store, clock: fixedClock, views: views),
      );
    }

    await tester.pumpWidget(
      calendar(const <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.day,
      ]),
    );
    await tester.pumpAndSettle();
    // Setup sanity: with two views the header has the button.
    expect(find.byKey(calendarViewButtonKey), findsOneWidget);

    await tester.pumpWidget(
      calendar(const <CalendarViewKind>[CalendarViewKind.week]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TimedGrid<String>), findsOneWidget);
    expect(find.byKey(calendarViewButtonKey), findsNothing);
    expect(find.byTooltip("Calendar view"), findsNothing);
    expect(find.byIcon(Icons.calendar_view_week_outlined), findsNothing);
  });

  testWidgets("CV5 an empty views list throws an ArgumentError from the "
      "build, an error widget standing in the calendar's place alone, and a "
      "valid list brings the calendar back", (tester) async {
    Widget host(List<CalendarViewKind> views) {
      return app(
        Column(
          children: <Widget>[
            const Text("host"),
            Expanded(
              child: CalendarView<String>(
                store: store,
                clock: fixedClock,
                views: views,
              ),
            ),
          ],
        ),
      );
    }

    await tester.pumpWidget(host(const <CalendarViewKind>[]));
    final error = tester.takeException();
    expect(error, isA<ArgumentError>());
    expect((error as ArgumentError).message, "lists no view");
    expect(
      find.descendant(
        of: find.byType(CalendarView<String>),
        matching: find.byType(ErrorWidget),
      ),
      findsOneWidget,
    );
    expect(find.byType(DayList<String>), findsNothing);
    expect(find.text("host"), findsOneWidget);

    await tester.pumpWidget(
      host(const <CalendarViewKind>[CalendarViewKind.agenda]),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.byType(DayList<String>), findsOneWidget);
    expect(
      calendarViewsError(const <CalendarViewKind>[]),
      isA<ArgumentError>(),
    );
  });

  testWidgets("CV6 a views list naming a view twice throws an ArgumentError "
      "at the first build and at a rebuild", (tester) async {
    Widget calendar(List<CalendarViewKind> views) {
      return app(
        CalendarView<String>(store: store, clock: fixedClock, views: views),
      );
    }

    final twice = isA<ArgumentError>().having(
      (error) {
        return error.message;
      },
      "message",
      "lists week twice",
    );
    await tester.pumpWidget(
      calendar(const <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.week,
      ]),
    );
    expect(tester.takeException(), twice);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      calendar(const <CalendarViewKind>[
        CalendarViewKind.agenda,
        CalendarViewKind.week,
      ]),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DayList<String>), findsOneWidget);
    await tester.pumpWidget(
      calendar(const <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.day,
        CalendarViewKind.week,
      ]),
    );
    expect(tester.takeException(), twice);
    expect(
      calendarViewsError(const <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.day,
        CalendarViewKind.week,
      ]),
      twice,
    );
    expect(
      calendarViewsError(const <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.day,
      ]),
      isNull,
    );
  });

  group("CV7 a controller view the views do not list", () {
    const listed = <CalendarViewKind>[
      CalendarViewKind.agenda,
      CalendarViewKind.week,
    ];

    testWidgets("at the bind fails an assertion and shows the first view "
        "listed", (tester) async {
      final controller = CalendarController(view: CalendarViewKind.day);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            views: listed,
          ),
        ),
      );
      expect(tester.takeException(), isA<AssertionError>());
      expect(controller.view, CalendarViewKind.agenda);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
      expect(find.byType(DayList<String>), findsOneWidget);
    });

    testWidgets("swapped in fails an assertion and shows the first view "
        "listed", (tester) async {
      final first = CalendarController(view: CalendarViewKind.week);
      addTearDown(first.dispose);
      final second = CalendarController(view: CalendarViewKind.day);
      addTearDown(second.dispose);
      Widget calendar(CalendarController controller) {
        return app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            views: listed,
          ),
        );
      }

      await tester.pumpWidget(calendar(first));
      await tester.pumpAndSettle();
      expect(find.byType(TimedGrid<String>), findsOneWidget);
      await tester.pumpWidget(calendar(second));
      expect(tester.takeException(), isA<AssertionError>());
      expect(second.view, CalendarViewKind.agenda);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
      expect(find.byType(DayList<String>), findsOneWidget);
    });

    testWidgets("a host's set fails an assertion and leaves the view "
        "shown", (tester) async {
      final controller = CalendarController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            views: listed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(() {
        controller.view = CalendarViewKind.month;
      }, throwsAssertionError);
      await tester.pumpAndSettle();
      expect(controller.view, CalendarViewKind.agenda);
      expect(find.byType(DayList<String>), findsOneWidget);
      expect(find.byType(MonthBoard<String>), findsNothing);
    });

    testWidgets("views that drop a host controller's view fail an "
        "assertion and show the first view listed", (tester) async {
      final controller = CalendarController(view: CalendarViewKind.week);
      addTearDown(controller.dispose);
      Widget calendar(List<CalendarViewKind> views) {
        return app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            views: views,
          ),
        );
      }

      await tester.pumpWidget(calendar(listed));
      await tester.pumpAndSettle();
      expect(find.byType(TimedGrid<String>), findsOneWidget);
      await tester.pumpWidget(
        calendar(const <CalendarViewKind>[CalendarViewKind.agenda]),
      );
      expect(tester.takeException(), isA<AssertionError>());
      await tester.pumpAndSettle();
      expect(controller.view, CalendarViewKind.agenda);
      expect(find.byType(DayList<String>), findsOneWidget);
    });

    testWidgets("views that drop the view an own controller holds show the "
        "first view listed and fail nothing", (tester) async {
      Widget calendar(List<CalendarViewKind> views) {
        return app(
          CalendarView<String>(store: store, clock: fixedClock, views: views),
        );
      }

      await tester.pumpWidget(calendar(listed));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip("Calendar view"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Week").last);
      await tester.pumpAndSettle();
      expect(find.byType(TimedGrid<String>), findsOneWidget);
      await tester.pumpWidget(
        calendar(const <CalendarViewKind>[CalendarViewKind.agenda]),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DayList<String>), findsOneWidget);
    });

    testWidgets("a header's onSelectView fails an assertion and leaves the "
        "view shown", (tester) async {
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            clock: fixedClock,
            views: listed,
            headerBuilder: (context, details) {
              return TextButton(
                onPressed: () {
                  details.onSelectView(CalendarViewKind.month);
                },
                child: const Text("month"),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("month"));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<AssertionError>());
      expect(find.byType(DayList<String>), findsOneWidget);
      expect(find.byType(MonthBoard<String>), findsNothing);
    });

    test("calendarOpeningView is the view asked where the views list it, "
        "and otherwise the first view listed", () {
      const views = <CalendarViewKind>[
        CalendarViewKind.week,
        CalendarViewKind.day,
      ];
      expect(
        calendarOpeningView(views, CalendarViewKind.month),
        CalendarViewKind.week,
      );
      expect(
        calendarOpeningView(views, CalendarViewKind.day),
        CalendarViewKind.day,
      );
      expect(calendarOpeningView(views, null), CalendarViewKind.week);
    });
  });

  testWidgets("CV8 the built-in header names the month, steps by the view's "
      "unit and opens and closes the month picker", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Apr 2026"), findsOneWidget);
    expect(find.byTooltip("Previous month"), findsOneWidget);
    expect(find.byTooltip("Next month"), findsOneWidget);
    await tester.tap(find.byKey(calendarPullTabKey));
    await tester.pumpAndSettle();
    expect(find.byTooltip("Previous week"), findsOneWidget);
    expect(find.byTooltip("Previous month"), findsNothing);

    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    expect(find.byTooltip("Previous week"), findsOneWidget);
    controller.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    expect(find.byTooltip("Previous day"), findsOneWidget);
    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    expect(find.byTooltip("Previous month"), findsOneWidget);

    const picker = ValueKey<String>("month-picker");
    expect(find.byKey(picker), findsNothing);
    await tester.tap(find.text("Apr 2026"));
    await tester.pumpAndSettle();
    expect(find.byKey(picker), findsOneWidget);
    expect(find.text("2026"), findsOneWidget);
    expect(find.byTooltip("Previous year"), findsOneWidget);
    expect(find.byTooltip("Close the months"), findsOneWidget);
    await tester.tap(find.text("2026"));
    await tester.pumpAndSettle();
    expect(find.byKey(picker), findsNothing);
    expect(find.text("Apr 2026"), findsOneWidget);
  });

  testWidgets("CV9 showsHeader false builds no header, and in Week no "
      "header card", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          showsHeader: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DayList<String>), findsOneWidget);
    for (final tooltip in builtInHeaderTooltips) {
      expect(find.byTooltip(tooltip), findsNothing, reason: tooltip);
    }
    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    expect(find.byType(TimedGrid<String>), findsOneWidget);
    expect(find.byKey(calendarDaysAreaKey), findsNothing);
    for (final tooltip in builtInHeaderTooltips) {
      expect(find.byTooltip(tooltip), findsNothing, reason: tooltip);
    }
  });

  testWidgets("CV10 a header builder builds in the built-in header's place "
      "from what it shows and the actions it calls", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    final seen = <CalendarHeaderDetails>[];
    Widget header(BuildContext context, CalendarHeaderDetails details) {
      seen.add(details);
      return Row(
        children: <Widget>[
          TextButton(onPressed: details.onNext, child: const Text("next")),
          TextButton(
            onPressed: () {
              details.onSelectView(CalendarViewKind.week);
            },
            child: const Text("week"),
          ),
          TextButton(
            onPressed: details.onOpenPicker,
            child: const Text("open"),
          ),
          TextButton(
            onPressed: details.onClosePicker,
            child: const Text("close"),
          ),
        ],
      );
    }

    void expectNoBuiltInHeader() {
      for (final tooltip in builtInHeaderTooltips) {
        expect(find.byTooltip(tooltip), findsNothing, reason: tooltip);
      }
    }

    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          headerBuilder: header,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNoBuiltInHeader();
    final first = seen.last;
    expect(first.view, CalendarViewKind.agenda);
    expect(first.views, CalendarViewKind.values);
    expect(first.day, tuesday);
    expect(first.pickerYear, isNull);
    expect(first.stepUnit, CalendarStepUnit.month);

    await tester.tap(find.text("next"));
    await tester.pumpAndSettle();
    expect(seen.last.day.month, 5);
    expect(seen.last.day.year, 2026);
    expectNoBuiltInHeader();

    await tester.tap(find.text("week"));
    await tester.pumpAndSettle();
    expect(controller.view, CalendarViewKind.week);
    expect(find.byType(TimedGrid<String>), findsOneWidget);
    expectNoBuiltInHeader();

    const picker = ValueKey<String>("month-picker");
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
    expect(find.byKey(picker), findsOneWidget);
    expect(seen.last.pickerYear, 2026);
    expect(seen.last.stepUnit, CalendarStepUnit.year);
    expectNoBuiltInHeader();

    await tester.tap(find.text("close"));
    await tester.pumpAndSettle();
    expect(find.byKey(picker), findsNothing);
    expect(seen.last.pickerYear, isNull);
    expectNoBuiltInHeader();
  });

  /// [home] in a [WidgetsApp] with a navigator and [delegates], and no
  /// [Theme] or [Material] above it.
  Widget widgetsApp(
    Widget home, {
    List<LocalizationsDelegate<dynamic>> delegates =
        const <LocalizationsDelegate<dynamic>>[],
  }) {
    return WidgetsApp(
      color: const Color(0xFF000000),
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        ...delegates,
        DefaultWidgetsLocalizations.delegate,
      ],
      pageRouteBuilder: <T>(settings, builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) {
            return builder(context);
          },
        );
      },
      home: home,
    );
  }

  testWidgets("CV52 in an app with no Material, the built-in header puts a "
      "transparent Material of the ambient text style above itself and "
      "none above the views, and with one view needs no "
      "MaterialLocalizations", (tester) async {
    const ambient = TextStyle(fontFamily: "Ambient", fontSize: 13.0);
    await tester.pumpWidget(
      widgetsApp(
        DefaultTextStyle(
          style: ambient,
          child: CalendarView<String>(
            store: store,
            clock: fixedClock,
            views: const <CalendarViewKind>[CalendarViewKind.week],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final aboveTitle = find.ancestor(
      of: find.text("Apr 2026"),
      matching: find.byType(Material),
    );
    expect(tester.widget<Material>(aboveTitle).textStyle, ambient);
    expect(
      find.ancestor(
        of: find.byType(TimedGrid<String>),
        matching: find.byType(Material),
      ),
      findsNothing,
    );
  });

  testWidgets("CV53 in an app with no Material and the default Material "
      "localizations, the built-in header's menu switches the view", (
    tester,
  ) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      widgetsApp(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          views: const <CalendarViewKind>[
            CalendarViewKind.week,
            CalendarViewKind.month,
          ],
        ),
        delegates: const <LocalizationsDelegate<dynamic>>[
          DefaultMaterialLocalizations.delegate,
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip("Calendar view"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Month").last);
    await tester.pumpAndSettle();
    expect(controller.view, CalendarViewKind.month);
  });

  testWidgets("CV66 in an app with no Material localizations, in English or "
      "in a locale Material's defaults do not support, the built-in "
      "header's menu opens and switches the view", (tester) async {
    for (final locale in const <Locale>[Locale("en", "US"), Locale("es")]) {
      final controller = CalendarController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        WidgetsApp(
          key: ValueKey<Locale>(locale),
          color: const Color(0xFF000000),
          locale: locale,
          supportedLocales: <Locale>[locale],
          pageRouteBuilder: <T>(settings, builder) {
            return PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, animation, secondaryAnimation) {
                return builder(context);
              },
            );
          },
          home: CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            views: const <CalendarViewKind>[
              CalendarViewKind.week,
              CalendarViewKind.month,
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: "$locale");
      await tester.tap(find.byTooltip("Calendar view"));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: "$locale");
      await tester.tap(find.text("Month").last);
      await tester.pumpAndSettle();
      expect(controller.view, CalendarViewKind.month, reason: "$locale");
    }
  });

  testWidgets("CV67 the Material localizations the calendar puts in keep "
      "the text direction the app gives it", (tester) async {
    await tester.pumpWidget(
      widgetsApp(
        Directionality(
          textDirection: TextDirection.rtl,
          child: CalendarView<String>(
            store: store,
            clock: fixedClock,
            views: const <CalendarViewKind>[
              CalendarViewKind.week,
              CalendarViewKind.month,
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      Directionality.of(tester.element(find.byKey(calendarViewButtonKey))),
      TextDirection.rtl,
    );
  });

  testWidgets("CV77 in an app with no Material localizations whose own "
      "delegate loads later, the calendar shows its title in the frame the "
      "app's load completes and loads that delegate no more", (tester) async {
    final strings = CountingAppDelegate(
      delay: const Duration(milliseconds: 50),
    );
    await tester.pumpWidget(
      widgetsApp(
        CalendarView<String>(
          store: store,
          clock: fixedClock,
          views: const <CalendarViewKind>[
            CalendarViewKind.week,
            CalendarViewKind.month,
          ],
        ),
        delegates: <LocalizationsDelegate<dynamic>>[strings],
      ),
    );
    // Setup sanity: the app's own load holds the calendar back.
    expect(find.text("Apr 2026"), findsNothing);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text("Apr 2026"), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(strings.loads, 1);
  });

  testWidgets("CV78 in an app with no Material localizations, selections "
      "reload none of the app's delegates, though one asks a reload at "
      "every rebuild of a Localizations", (tester) async {
    final strings = CountingAppDelegate(reloads: true);
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      widgetsApp(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          views: const <CalendarViewKind>[
            CalendarViewKind.week,
            CalendarViewKind.month,
          ],
        ),
        delegates: <LocalizationsDelegate<dynamic>>[strings],
      ),
    );
    await tester.pumpAndSettle();
    final loaded = strings.loads;
    for (final day in <int>[21, 28, 35, 42, 49]) {
      controller.selectedDay = DateTime(2026, 4, day);
      await tester.pumpAndSettle();
    }
    // Setup sanity: the selections moved the header's title.
    expect(find.text("May 2026"), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(strings.loads, loaded);
  });

  testWidgets("CV11 taps, creates, edits and deletes reach the host's "
      "callbacks and open no route, and with no callbacks raise nothing and "
      "leave no slot marked", (tester) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("past", monday, 10 * 60, 11 * 60),
        entryOf("later", wednesday, 10 * 60, 11 * 60),
      ],
    );
    addTearDown(memory.dispose);
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    final observer = PushRecorder();
    final taps = <CalendarEntryTapDetails<String>>[];
    final creates = <CalendarCreateRange>[];
    final pending = <Completer<void>>[];
    final edits = <CalendarEntry<String>>[];
    final deletes = <CalendarEntry<String>>[];

    Widget card(
      BuildContext context,
      CalendarShownEntry<String> entry,
      CalendarCardDetails details,
    ) {
      return Row(
        children: <Widget>[
          TextButton(
            onPressed: details.onEdit,
            child: Text("edit ${entry.entry.id}"),
          ),
          TextButton(
            onPressed: details.onDelete,
            child: Text("delete ${entry.entry.id}"),
          ),
        ],
      );
    }

    double cardExtent(CalendarShownEntry<String> entry) {
      return 56.0;
    }

    Widget calendar({required bool reports}) {
      return app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          showsAgendaGapRows: true,
          editPolicy: const HistoryLockPolicy<String>(),
          cardBuilder: card,
          cardExtentOf: cardExtent,
          onEntryTap: reports ? taps.add : null,
          onCreateRange: reports
              ? (details) {
                  creates.add(details.range);
                  final completer = Completer<void>();
                  pending.add(completer);
                  return completer.future;
                }
              : null,
          onEditRequest: reports ? edits.add : null,
          onDeleteRequest: reports ? deletes.add : null,
        ),
        observers: <NavigatorObserver>[observer],
      );
    }

    void expectTap(String id, {required bool editable}) {
      expect(taps.last.entry, memory.storedEntry(id));
      expect(taps.last.editable, editable);
    }

    Finder addButton(DateTime day, int start) {
      return find.descendant(
        of: find.byKey(dayListGapKey(day, start)),
        matching: find.byIcon(CalendarThemeData().addEntryIcon),
      );
    }

    await tester.pumpWidget(calendar(reports: true));
    await tester.pumpAndSettle();
    observer.recording = true;

    // Week.
    await tester.tap(blockFinder("past"));
    await tester.pumpAndSettle();
    expectTap("past", editable: false);
    await tester.tap(blockFinder("later"));
    await tester.pumpAndSettle();
    expectTap("later", editable: true);
    expect(marksRange(tester), isFalse);
    await dragInCell(
      tester,
      cellCenter(tester, weekRowOf(14 * 60), weekColOf(thursday)),
    );
    await tester.pump();
    expect(
      creates.last,
      CalendarCreateRange(start: at(thursday, 14), end: at(thursday, 14, 15)),
    );
    // The slot stays marked while the host's future runs.
    expect(marksRange(tester), isTrue);
    pending.last.complete();
    await tester.pumpAndSettle();
    expect(marksRange(tester), isFalse);

    // Day.
    controller.selectedDay = wednesday;
    controller.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    await tester.tap(blockFinder("later"));
    await tester.pumpAndSettle();
    expectTap("later", editable: true);
    await dragInCell(tester, cellCenter(tester, dayRowOf(14 * 60), 1));
    await tester.pump();
    expect(
      creates.last,
      CalendarCreateRange(start: at(wednesday, 14), end: at(wednesday, 14, 15)),
    );
    pending.last.complete();
    await tester.pumpAndSettle();
    controller.selectedDay = monday;
    await tester.pumpAndSettle();
    await tester.tap(blockFinder("past"));
    await tester.pumpAndSettle();
    expectTap("past", editable: false);

    // Month.
    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(monthChipKey(monthSegmentKey("later", monday))),
    );
    await tester.pumpAndSettle();
    expectTap("later", editable: true);
    await tester.tap(find.byKey(monthChipKey(monthSegmentKey("past", monday))));
    await tester.pumpAndSettle();
    expectTap("past", editable: false);
    await tester.longPress(find.byKey(monthStripKey(thursday)));
    await tester.pumpAndSettle();
    expect(
      creates.last,
      CalendarCreateRange(start: at(thursday, 0), end: at(thursday, 0, 15)),
    );
    pending.last.complete();

    // Agenda.
    controller.selectedDay = wednesday;
    controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    await tester.tap(addButton(wednesday, 0));
    await tester.pumpAndSettle();
    expect(
      creates.last,
      CalendarCreateRange(start: at(wednesday, 0), end: at(wednesday, 0, 15)),
    );
    pending.last.complete();
    await tester.tap(find.text("edit later"));
    await tester.pumpAndSettle();
    expect(edits, <CalendarEntry<String>>[memory.storedEntry("later")!]);
    await tester.tap(find.text("delete later"));
    await tester.pumpAndSettle();
    expect(deletes, <CalendarEntry<String>>[memory.storedEntry("later")!]);
    expect(creates, hasLength(4));
    expect(observer.pushes, isEmpty);

    // With no callbacks.
    await tester.pumpWidget(calendar(reports: false));
    await tester.pumpAndSettle();
    await tester.tap(addButton(wednesday, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text("edit later"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("delete later"));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    await dragInCell(
      tester,
      cellCenter(tester, weekRowOf(14 * 60), weekColOf(thursday)),
    );
    await tester.pump();
    await tester.pump();
    expect(marksRange(tester), isFalse);
    expect(tester.takeException(), isNull);
    expect(observer.pushes, isEmpty);
    expect(creates, hasLength(4));
    expect(edits, hasLength(1));
    expect(deletes, hasLength(1));
    expect(taps, hasLength(6));
  });

  testWidgets("CV12 Month's long press reports a create at the first slot "
      "the history lock and the entries leave free, and on a day the lock "
      "holds whole reports a refusal", (tester) async {
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", tuesday, 11 * 60 + 15, 11 * 60 + 45),
      ],
    );
    addTearDown(memory.dispose);
    final controller = CalendarController(view: CalendarViewKind.month);
    addTearDown(controller.dispose);
    final creates = <CalendarCreateRange>[];
    final refused = <DateTime>[];
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          editPolicy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          onCreateRange: (details) async {
            creates.add(details.range);
          },
          onCreateRefused: (refusal) {
            refused.add(refusal.day);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(monthStripKey(tuesday)));
    await tester.pumpAndSettle();
    expect(creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(tuesday, 11, 45), end: at(tuesday, 12)),
    ]);
    expect(refused, isEmpty);
    await tester.longPress(find.byKey(monthStripKey(monday)));
    await tester.pumpAndSettle();
    expect(refused, <DateTime>[monday]);
    expect(creates, hasLength(1));
  });

  group("CV13 a pinch update notifies once and builds the calendar zero "
      "times", () {
    late int notifies;
    late int rebuilds;

    void count(CalendarController controller) {
      notifies = 0;
      rebuilds = 0;
      controller.addListener(() {
        notifies++;
      });
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is CalendarView<String>) {
          rebuilds++;
        }
      };
    }

    /// Pinches up and down at [focal] until the zoom moves, then moves one
    /// finger once more under [check].
    Future<void> pinchOnce(
      WidgetTester tester,
      Offset focal,
      double Function() zoom,
      void Function() check,
    ) async {
      final first = await tester.startGesture(focal - const Offset(0.0, 30.0));
      final second = await tester.startGesture(focal + const Offset(0.0, 30.0));
      await tester.pump();
      final start = zoom();
      for (var i = 0; i < 3; i++) {
        await first.moveBy(const Offset(0.0, -6.0));
        await second.moveBy(const Offset(0.0, 6.0));
        await tester.pump();
      }
      expect(zoom(), isNot(start));
      final before = zoom();
      notifies = 0;
      rebuilds = 0;
      await second.moveBy(const Offset(0.0, 8.0));
      await tester.pump();
      expect(notifies, 1);
      expect(rebuilds, 0);
      expect(zoom(), isNot(before));
      check();
      await first.up();
      await second.up();
    }

    testWidgets("in Week, the grid taking the controller's sizes", (
      tester,
    ) async {
      final controller = CalendarController(view: CalendarViewKind.week);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
          ),
        ),
      );
      await tester.pumpAndSettle();
      count(controller);
      try {
        await pinchOnce(
          tester,
          tester.getCenter(find.byType(TimedGrid<String>)),
          () {
            return controller.minSlotHeight;
          },
          () {
            final grid = tester.widget<TimedGrid<String>>(
              find.byType(TimedGrid<String>),
            );
            expect(grid.minSlotHeight, controller.minSlotHeight);
            expect(grid.minDayWidth, controller.minDayWidth);
          },
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      await tester.pumpAndSettle();
    });

    testWidgets("in Month, the board taking the controller's sizes", (
      tester,
    ) async {
      final controller = CalendarController(view: CalendarViewKind.month);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
          ),
        ),
      );
      await tester.pumpAndSettle();
      count(controller);
      try {
        await pinchOnce(
          tester,
          tester.getCenter(find.byType(MonthBoard<String>)),
          () {
            return controller.monthWeekScale;
          },
          () {
            final board = tester.widget<MonthBoard<String>>(
              find.byType(MonthBoard<String>),
            );
            expect(board.weekScale, controller.monthWeekScale);
            expect(board.minDayWidth, controller.minDayWidth);
          },
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      await tester.pumpAndSettle();
    });
  });

  testWidgets("CV14 a drag on the pull tab folds the card with no notify "
      "and no build of the calendar", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    var notifies = 0;
    controller.addListener(() {
      notifies++;
    });
    var rebuilds = 0;
    final grid = find.byKey(const ValueKey<String>("calendar-grid"));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(calendarPullTabKey)),
    );
    await gesture.moveBy(const Offset(0.0, -30.0));
    await tester.pump();
    final before = tester.getSize(grid).height;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is CalendarView<String>) {
        rebuilds++;
      }
    };
    try {
      await gesture.moveBy(const Offset(0.0, -20.0));
      await tester.pump();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(notifies, 0);
    expect(rebuilds, 0);
    expect(tester.getSize(grid).height, isNot(before));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets("CV15 a frame of the month picker's motion notifies nothing "
      "and builds the calendar zero times", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    var rebuilds = 0;
    final area = find.byKey(calendarDaysAreaKey);
    await tester.tap(find.byTooltip("Pick a month"));
    await tester.pump();
    // Counted from after the tap, which notifies once for the picker it
    // opens ([CalendarController.showsSelectedDay]).
    var notifies = 0;
    controller.addListener(() {
      notifies++;
    });
    final before = tester.getSize(area).height;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is CalendarView<String>) {
        rebuilds++;
      }
    };
    try {
      await tester.pump(const Duration(milliseconds: 16));
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(notifies, 0);
    expect(rebuilds, 0);
    expect(tester.getSize(area).height, isNot(before));
    await tester.pumpAndSettle();
  });

  testWidgets("CV17 new weekdays that hide the selected day move it at once "
      "and notify once after the frame, the range already asked", (
    tester,
  ) async {
    final controller = CalendarController(selectedDay: saturday);
    addTearDown(controller.dispose);
    final readInBuild = <DateTime>[];
    Widget calendar(CalendarWeekdaySet weekdays) {
      return app(
        Column(
          children: <Widget>[
            Expanded(
              child: CalendarView<String>(
                store: store,
                controller: controller,
                clock: fixedClock,
                weekdays: weekdays,
              ),
            ),
            Builder(
              builder: (context) {
                readInBuild.add(controller.selectedDay);
                return const SizedBox(height: 1.0);
              },
            ),
          ],
        ),
      );
    }

    await tester.pumpWidget(calendar(CalendarWeekdaySet.all));
    await tester.pumpAndSettle();
    expect(controller.selectedDay, saturday);
    final calls = <({SchedulerPhase phase, DayRange? range, DayRange shown})>[];
    controller.addListener(() {
      calls.add((
        phase: SchedulerBinding.instance.schedulerPhase,
        range: controller.visibleRange,
        shown: store.shows.last,
      ));
    });
    final moved = CalendarDates.shownDayNear(
      saturday,
      CalendarWeekdaySet.workweek,
    );
    expect(moved, isNot(saturday));
    final range = gridRange(moved, weekdays: CalendarWeekdaySet.workweek);
    expect(range, isNot(gridRange(saturday)));

    await tester.pumpWidget(calendar(CalendarWeekdaySet.workweek));
    expect(tester.takeException(), isNull);
    expect(readInBuild.last, moved);
    expect(calls, hasLength(1));
    expect(calls.single.phase, SchedulerPhase.postFrameCallbacks);
    expect(calls.single.range, range);
    expect(calls.single.shown, range);
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(controller.selectedDay, moved);
  });

  group("CV18 the fold and the month picker move over the theme's motion", () {
    testWidgets("its duration and curve", (tester) async {
      final slow = CalendarThemeData(
        motionDuration: Duration(seconds: 1),
        motionCurve: Curves.easeIn,
      );
      final eased = Curves.easeIn.transform(0.5);
      expect((eased - 0.5).abs(), greaterThan(0.1));
      await tester.pumpWidget(
        app(
          CalendarTheme(
            data: slow,
            child: CalendarView<String>(store: store, clock: fixedClock),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final grid = find.byKey(const ValueKey<String>("calendar-grid"));
      final open = tester.getSize(grid).height;
      await tester.tap(find.byKey(calendarPullTabKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final midFold = tester.getSize(grid).height;
      await tester.pump(const Duration(milliseconds: 600));
      final folded = tester.getSize(grid).height;
      expect(folded, lessThan(open));
      expect(
        midFold,
        moreOrLessEquals(open + (folded - open) * eased, epsilon: 1.0),
      );

      final area = find.byKey(calendarDaysAreaKey);
      final shut = tester.getSize(area).height;
      await tester.tap(find.byTooltip("Pick a month"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final midPicker = tester.getSize(area).height;
      await tester.pump(const Duration(milliseconds: 600));
      final shown = tester.getSize(area).height;
      expect(shown, isNot(shut));
      expect(
        midPicker,
        moreOrLessEquals(shut + (shown - shut) * eased, epsilon: 1.0),
      );
      await tester.pumpAndSettle();
    });

    testWidgets("a zero duration moving each in one frame", (tester) async {
      final instant = CalendarThemeData(motionDuration: Duration.zero);
      await tester.pumpWidget(
        app(
          CalendarTheme(
            data: instant,
            child: CalendarView<String>(store: store, clock: fixedClock),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final grid = find.byKey(const ValueKey<String>("calendar-grid"));
      final open = tester.getSize(grid).height;
      await tester.tap(find.byKey(calendarPullTabKey));
      await tester.pump();
      final folded = tester.getSize(grid).height;
      expect(folded, lessThan(open));
      await tester.pumpAndSettle();
      expect(tester.getSize(grid).height, folded);

      final area = find.byKey(calendarDaysAreaKey);
      final shut = tester.getSize(area).height;
      await tester.tap(find.byTooltip("Pick a month"));
      await tester.pump();
      final shown = tester.getSize(area).height;
      expect(shown, isNot(shut));
      await tester.pumpAndSettle();
      expect(tester.getSize(area).height, shown);
    });
  });

  testWidgets("CV19 the folded card's strip row is as tall as a strip cell "
      "under the theme the calendar resolves", (tester) async {
    final controller = CalendarController(view: CalendarViewKind.day);
    addTearDown(controller.dispose);
    final large = CalendarThemeExtension(
      data: CalendarThemeData().copyWith(
        stripWeekdayStyle: const TextStyle(fontSize: 30.0),
      ),
    );
    Widget calendar(ThemeData theme) {
      return app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
        ),
        theme: theme,
      );
    }

    final grid = find.byKey(const ValueKey<String>("calendar-grid"));
    await tester.pumpWidget(
      calendar(plainTheme(extensions: <ThemeExtension<dynamic>>[large])),
    );
    await tester.pumpAndSettle();
    // Day's card opens on its month, which the pull tab folds.
    await tester.tap(find.byKey(calendarPullTabKey));
    await tester.pumpAndSettle();
    final row = tester.getSize(grid).height;
    expect(
      row,
      stripCellHeight(tester.element(find.byType(CalendarCard<String>))),
    );

    await tester.pumpWidget(calendar(plainTheme()));
    await tester.pumpAndSettle();
    final builtIn = tester.getSize(grid).height;
    expect(
      builtIn,
      stripCellHeight(tester.element(find.byType(CalendarCard<String>))),
    );
    expect(row, isNot(builtIn));
  });

  testWidgets("CV20 the store hears each range a lifecycle change asks "
      "after the frame, outside a build", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    final heard = <SchedulerPhase>[];
    store.addListener(() {
      heard.add(SchedulerBinding.instance.schedulerPhase);
    });
    Widget calendar(CalendarWeekdaySet weekdays) {
      return app(
        Column(
          children: <Widget>[
            ListenableBuilder(
              listenable: store,
              builder: (context, child) {
                return Text("${store.shows.length} ranges");
              },
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  return CalendarView<String>(
                    store: store,
                    controller: controller,
                    clock: fixedClock,
                    weekdays: weekdays,
                  );
                },
              ),
            ),
          ],
        ),
      );
    }

    await tester.pumpWidget(calendar(CalendarWeekdaySet.all));
    expect(tester.takeException(), isNull);
    expect(store.shows, <DayRange>[gridRange(tuesday)]);
    await tester.pumpAndSettle();
    await tester.pumpWidget(calendar(CalendarWeekdaySet.workweek));
    expect(tester.takeException(), isNull);
    expect(store.shows, <DayRange>[
      gridRange(tuesday),
      gridRange(tuesday, weekdays: CalendarWeekdaySet.workweek),
    ]);
    expect(store.phases, <SchedulerPhase>[
      SchedulerPhase.postFrameCallbacks,
      SchedulerPhase.postFrameCallbacks,
    ]);
    expect(heard, store.phases);
    expect(controller.visibleRange, store.shows.last);
    await tester.pumpAndSettle();
    expect(find.text("2 ranges"), findsOneWidget);
  });

  testWidgets("CV21 a move of the calendar under a new parent keeps its "
      "views' state, a Material coming or going above them", (tester) async {
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    final key = GlobalKey();
    var place = 0;
    late StateSetter setHost;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            setHost = setState;
            final calendar = CalendarView<String>(
              key: key,
              store: store,
              controller: controller,
              clock: fixedClock,
            );
            switch (place) {
              case 0:
                return Scaffold(body: calendar);
              case 1:
                return Column(children: <Widget>[Expanded(child: calendar)]);
              default:
                return Column(
                  children: <Widget>[
                    Expanded(
                      child: CalendarTheme(
                        data: CalendarThemeData.builtIn,
                        child: calendar,
                      ),
                    ),
                  ],
                );
            }
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final grid = tester.state(find.byType(TimedGrid<String>));
    expect(materialsAboveGrid(tester), 0);

    setHost(() {
      place = 1;
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.state(find.byType(TimedGrid<String>)), same(grid));
    expect(materialsAboveGrid(tester), 1);

    setHost(() {
      place = 2;
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.state(find.byType(TimedGrid<String>)), same(grid));
    expect(
      CalendarTheme.of(tester.element(find.byType(TimedGrid<String>))),
      same(CalendarThemeData.builtIn),
    );
  });

  test("CV22 no assertion holds the views' throw, the slot length's throw, "
      "the step length's throw, the store hours' throw, the rules the build "
      "makes or the fallback to a listed view, which run in a release "
      "build", () {
    const files = <String>[
      "lib/calendar/composition/calendar_view.dart",
      "lib/calendar/composition/calendar_controller.dart",
    ];
    final named = RegExp(
      r"\b(_viewsError|_slotMinutesError|_snapMinutesError|_storeHoursError|"
      r"_takeRules|calendarViewsError|calendarOpeningView)\b",
    );
    var asserts = 0;
    for (final path in files) {
      for (final arguments in assertArguments(File(path).readAsStringSync())) {
        asserts++;
        expect(named.hasMatch(arguments), isFalse, reason: "$path: $arguments");
      }
    }
    // The scan reads the assertions the files hold.
    expect(asserts, greaterThan(2));

    final view = File(files.first).readAsStringSync();
    final select = methodBody(view, "void _selectView(CalendarViewKind view)");
    var outside = select;
    for (final arguments in assertArguments(select)) {
      outside = outside.replaceFirst(arguments, "");
    }
    expect(assertArguments(select), isNotEmpty);
    expect(
      RegExp(r"\bcalendarOpeningView\(").hasMatch(outside),
      isTrue,
      reason: select,
    );
    final build = methodBody(view, "Widget build(BuildContext context)");
    expect(RegExp(r"\b_viewsError\b").hasMatch(build), isTrue);
    expect(RegExp(r"\b_slotMinutesError\b").hasMatch(build), isTrue);
    expect(RegExp(r"\b_snapMinutesError\b").hasMatch(build), isTrue);
    expect(RegExp(r"\b_storeHoursError\b").hasMatch(build), isTrue);
    expect(RegExp(r"\b_takeRules\(").hasMatch(build), isTrue);
  });

  testWidgets("CV23 Week's and Day's grid takes as its load range the "
      "range the store is shown", (tester) async {
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    Widget calendar(CalendarWeekdaySet weekdays) {
      return app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          weekdays: weekdays,
        ),
      );
    }

    void expectRange(DayRange range) {
      final grid = tester.widget<TimedGrid<String>>(
        find.byType(TimedGrid<String>),
      );
      expect(grid.loadRange, range);
      expect(store.shows.last, range);
      expect(controller.visibleRange, range);
    }

    await tester.pumpWidget(calendar(CalendarWeekdaySet.all));
    await tester.pumpAndSettle();
    expectRange((first: monday, last: sunday));
    await tester.tap(find.byTooltip("Next week"));
    await tester.pumpAndSettle();
    expectRange((first: DateTime(2026, 4, 27), last: DateTime(2026, 5, 3)));
    controller.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    expectRange((first: DateTime(2026, 4, 27), last: DateTime(2026, 5, 3)));
    await tester.pumpWidget(calendar(CalendarWeekdaySet.workweek));
    await tester.pumpAndSettle();
    expectRange((first: DateTime(2026, 4, 27), last: DateTime(2026, 5, 1)));
  });

  testWidgets("CV24 the frame of new weekdays draws what the store has read "
      "of the range the calendar asks next", (tester) async {
    useTallView(tester);
    final source = HeldSource(<CalendarEntry<String>>[
      entryOf("talk", tuesday, 10 * 60, 11 * 60),
    ]);
    final caching = CachingCalendarStore<String>(dataSource: source);
    addTearDown(caching.dispose);
    final controller = CalendarController(view: CalendarViewKind.day);
    addTearDown(controller.dispose);
    final shownInBuild = <bool>[];
    late DayRange asked;
    Widget calendar(CalendarWeekdaySet weekdays) {
      return app(
        Column(
          children: <Widget>[
            Expanded(
              child: CalendarView<String>(
                store: caching,
                controller: controller,
                clock: fixedClock,
                weekdays: weekdays,
                loadingBuilder: (context, state) {
                  return const Text("loading");
                },
              ),
            ),
            Builder(
              builder: (context) {
                shownInBuild.add(caching.isShown(asked.first, asked.last));
                return const SizedBox(height: 1.0);
              },
            ),
          ],
        ),
      );
    }

    // Day under the workweek: the weekend is not read. Day's card reads
    // its month's grid, weekends included, so that read waits.
    source.withheld = saturday;
    asked = (first: monday, last: DateTime(2026, 4, 24));
    await tester.pumpWidget(calendar(CalendarWeekdaySet.workweek));
    await tester.pumpAndSettle();
    expect(blockFinder("talk"), findsOneWidget);
    expect(caching.isRead(saturday), isFalse);
    source.holds = true;
    asked = (first: monday, last: sunday);
    await tester.pumpWidget(calendar(CalendarWeekdaySet.all));
    expect(shownInBuild.last, isFalse);
    expect(find.text("loading"), findsOneWidget);
    expect(blockFinder("talk"), findsNothing);
    for (final answer in source.pending) {
      answer();
    }
    source.pending.clear();
    await tester.pumpAndSettle();
    expect(find.text("loading"), findsNothing);
    expect(blockFinder("talk"), findsOneWidget);

    // Month: hiding the weekends leaves every day of the new grid read.
    source.holds = false;
    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    final chip = find.byKey(monthChipKey(monthSegmentKey("talk", monday)));
    expect(chip, findsOneWidget);
    source.holds = true;
    asked = gridRange(tuesday, weekdays: CalendarWeekdaySet.workweek);
    expect(asked, isNot(gridRange(tuesday)));
    await tester.pumpWidget(calendar(CalendarWeekdaySet.workweek));
    expect(shownInBuild.last, isFalse);
    expect(chip, findsOneWidget);
    expect(find.text("loading"), findsNothing);
    await tester.pumpAndSettle();
    expect(chip, findsOneWidget);
    expect(find.text("loading"), findsNothing);
  });

  testWidgets("CV25 a host's day set during a create drag ends the drag, "
      "which reports no create on the new days", (tester) async {
    useTallView(tester);
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    final creates = <CalendarCreateRange>[];
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          editable: true,
          onCreateRange: (details) async {
            creates.add(details.range);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      cellCenter(tester, weekRowOf(14 * 60), weekColOf(thursday)),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(
      cellCenter(tester, weekRowOf(15 * 60), weekColOf(DateTime(2026, 4, 24))),
    );
    await tester.pump();
    expect(marksRange(tester), isTrue);
    controller.goTo(DateTime(2026, 4, 28));
    await tester.pump();
    expect(
      tester.widget<TimedGrid<String>>(find.byType(TimedGrid<String>)).firstDay,
      DateTime(2026, 4, 27),
    );
    expect(marksRange(tester), isFalse);
    await gesture.moveBy(const Offset(4.0, 0.0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(creates, isEmpty);
    expect(marksRange(tester), isFalse);
  });
  testWidgets("CV26 a slotMinutes of 0, -15, 7, 45 or 120 throws an "
      "ArgumentError from the build that lists the choices", (tester) async {
    for (final slotMinutes in const <int>[0, -15, 7, 45, 120]) {
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            clock: fixedClock,
            slotMinutes: slotMinutes,
          ),
        ),
      );
      final error = tester.takeException();
      expect(error, isA<ArgumentError>(), reason: "$slotMinutes");
      expect((error as ArgumentError).name, "slotMinutes");
      expect(error.invalidValue, slotMinutes);
      expect(error.message, "is not one of [5, 10, 15, 20, 30, 60]");
      expect(find.byType(DayList<String>), findsNothing);
    }
  });

  testWidgets("CV27 the slot length is 15 minutes by default, and each of "
      "slotMinuteChoices builds Week's grid with its slots", (tester) async {
    useTallView(tester);
    expect(CalendarDates.defaultSlotMinutes, 15);
    expect(
      CalendarView<String>(store: store).slotMinutes,
      CalendarDates.defaultSlotMinutes,
    );
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    for (final slotMinutes in CalendarDates.slotMinuteChoices) {
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: fixedClock,
            slotMinutes: slotMinutes,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: "$slotMinutes");
      final grid = tester.widget<TimedGrid<String>>(
        find.byType(TimedGrid<String>),
      );
      expect(grid.slotMinutes, slotMinutes);
      // The day header, the room above the slots, the slots and the room
      // below them.
      expect(
        tester
            .widget<Board<GridKey, GridShape<String>>>(
              find.byType(Board<GridKey, GridShape<String>>),
            )
            .controller
            .rows
            .axis
            .trackCount,
        2 + CalendarDates.minutesPerDay ~/ slotMinutes + 1,
        reason: "$slotMinutes",
      );
    }
  });

  testWidgets("CV27b a snapMinutes that is no choice, or that does not "
      "divide slotMinutes, throws an ArgumentError naming it from the "
      "build, after a slotMinutes that is no choice and before store hours "
      "off the slots' grid", (tester) async {
    final office = MemoryCalendarStore<String>(
      hours: CalendarDayHours(8 * 60 + 10, 17 * 60 + 50),
    );
    addTearDown(office.dispose);
    for (final (slot, snap, message) in const <(int, int, String)>[
      (15, 7, "is not one of [5, 10, 15, 20, 30, 60]"),
      (30, 20, "does not divide slotMinutes, 30"),
      (15, 30, "does not divide slotMinutes, 15"),
    ]) {
      for (final shown in <MemoryCalendarStore<String>>[store, office]) {
        await tester.pumpWidget(
          app(
            CalendarView<String>(
              store: shown,
              clock: fixedClock,
              slotMinutes: slot,
              snapMinutes: snap,
            ),
          ),
        );
        final error = tester.takeException();
        final reason = "$slot, $snap, ${shown.hours}";
        expect(error, isA<ArgumentError>(), reason: reason);
        expect((error as ArgumentError).name, "snapMinutes", reason: reason);
        expect(error.invalidValue, snap, reason: reason);
        expect(error.message, message, reason: reason);
        expect(find.byType(DayList<String>), findsNothing, reason: reason);
      }
    }
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          clock: fixedClock,
          slotMinutes: 7,
          snapMinutes: 7,
        ),
      ),
    );
    expect(
      tester.takeException(),
      isArgumentError.having((error) => error.name, "name", "slotMinutes"),
    );
  });

  testWidgets("CV27c snapMinutes is null by default; given, Week's grid "
      "takes it as its steps beside its slots, and Agenda's list as its "
      "slot", (tester) async {
    useTallView(tester);
    expect(CalendarView<String>(store: store).snapMinutes, isNull);
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          slotMinutes: 30,
          snapMinutes: 15,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final grid = tester.widget<TimedGrid<String>>(
      find.byType(TimedGrid<String>),
    );
    expect(grid.slotMinutes, 30);
    expect(grid.snapMinutes, 15);
    // The day header, the room above the steps, the steps and the room
    // below them.
    expect(
      tester
          .widget<Board<GridKey, GridShape<String>>>(
            find.byType(Board<GridKey, GridShape<String>>),
          )
          .controller
          .rows
          .axis
          .trackCount,
      2 + CalendarDates.minutesPerDay ~/ 15 + 1,
    );
    controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    expect(
      tester.widget<DayList<String>>(find.byType(DayList<String>)).slotMinutes,
      15,
    );
  });

  testWidgets("CV28 hours off the grid of the slot length throw an "
      "ArgumentError from the build, and on it build", (tester) async {
    final hours = CalendarDayHours(8 * 60 + 10, 17 * 60 + 50);
    final office = MemoryCalendarStore<String>(hours: hours);
    addTearDown(office.dispose);
    await tester.pumpWidget(
      app(CalendarView<String>(store: office, clock: fixedClock)),
    );
    final error = tester.takeException();
    expect(
      error,
      isArgumentError.having((error) => error.name, "name", "store.hours"),
    );
    expect("$error", contains("15-minute slots"));
    await tester.pumpWidget(
      app(
        CalendarView<String>(store: office, clock: fixedClock, slotMinutes: 10),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DayList<String>), findsOneWidget);
  });

  testWidgets("RC3 a set of store hours off the grid of the slot length "
      "throws an ArgumentError from the next build, and a set of hours on "
      "it builds the views in them", (tester) async {
    final office = MemoryCalendarStore<String>(
      hours: CalendarDayHours(8 * 60, 18 * 60),
    );
    addTearDown(office.dispose);
    await tester.pumpWidget(
      app(CalendarView<String>(store: office, clock: fixedClock)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DayList<String>), findsOneWidget);

    office.hours = CalendarDayHours(8 * 60 + 10, 17 * 60 + 50);
    await tester.pump();
    expect(
      tester.takeException(),
      isArgumentError.having((error) => error.name, "name", "store.hours"),
    );

    final later = CalendarDayHours(9 * 60, 17 * 60);
    office.hours = later;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<DayList<String>>(find.byType(DayList<String>)).hours,
      later,
    );
  });

  group("in a zone off UTC", skip: offUtcSkip, () {
    testWidgets("RC10 a clock reading UTC marks as today the local day of "
        "each reading", (tester) async {
      var reading = offUtcTime!;
      final controller = CalendarController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: () {
              return reading.toUtc();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      CalendarCard<String> card() {
        return tester.widget<CalendarCard<String>>(
          find.byType(CalendarCard<String>),
        );
      }

      expect(controller.selectedDay, tuesday);
      expect(card().today, tuesday);

      reading = DateTime(2026, 4, 22, reading.hour, reading.minute);
      await tester.pump(const Duration(minutes: 1));
      expect(card().today, wednesday);
    });

    testWidgets("RC11 over a store with no zone, a clock reading a "
        "TZDateTime marks as today the local day of each reading, and the "
        "views take the reading as its local time", (tester) async {
      ensureZones();
      var reading = offUtcTime!;
      final controller = CalendarController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: store,
            controller: controller,
            clock: () {
              return tz.TZDateTime.from(reading, tz.UTC);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      CalendarCard<String> card() {
        return tester.widget<CalendarCard<String>>(
          find.byType(CalendarCard<String>),
        );
      }

      CalendarNow viewsNow() {
        return tester
            .widget<DayList<String>>(find.byType(DayList<String>))
            .now
            .value;
      }

      expect(controller.selectedDay, tuesday);
      expect(card().today, tuesday);
      // A plain local time of the reading's instant.
      expect(viewsNow().time, reading);

      reading = DateTime(2026, 4, 22, reading.hour, reading.minute);
      await tester.pump(const Duration(minutes: 1));
      expect(card().today, wednesday);
    });
  });

  testWidgets("CV45 every view shows the store's hours, and a set of them "
      "reaches the view shown", (tester) async {
    final office = CalendarDayHours(8 * 60, 18 * 60);
    final late = CalendarDayHours(10 * 60, 20 * 60);
    final memory = MemoryCalendarStore<String>(hours: office);
    addTearDown(memory.dispose);
    final controller = CalendarController(view: CalendarViewKind.week);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    CalendarDayHours gridHours() {
      return tester
          .widget<TimedGrid<String>>(find.byType(TimedGrid<String>))
          .hours;
    }

    expect(gridHours(), office);
    memory.hours = late;
    await tester.pump();
    expect(gridHours(), late);
    controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    expect(
      tester.widget<DayList<String>>(find.byType(DayList<String>)).hours,
      late,
    );
    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    expect(
      tester.widget<MonthBoard<String>>(find.byType(MonthBoard<String>)).hours,
      late,
    );
  });

  testWidgets("CV46 a store notify that keeps the hours builds the calendar "
      "nothing again, and a set of other hours builds it once", (tester) async {
    final memory = MemoryCalendarStore<String>();
    addTearDown(memory.dispose);
    var headers = 0;
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          clock: fixedClock,
          headerBuilder: (context, details) {
            headers++;
            return const SizedBox(height: 40.0);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final built = headers;
    await memory.create(entryOf("talk", tuesday, 10 * 60, 11 * 60));
    await tester.pumpAndSettle();
    // Setup sanity: the create's notify reached Agenda's list.
    expect(find.text("talk"), findsOneWidget);
    expect(headers, built);
    memory.hours = CalendarDayHours(8 * 60, 18 * 60);
    await tester.pump();
    expect(headers, built + 1);
  });

  testWidgets("CV47 a new store's hours show and its sets reach the "
      "calendar, and once the calendar leaves, a set of either store's "
      "hours reaches it no more", (tester) async {
    final office = CalendarDayHours(8 * 60, 18 * 60);
    final late = CalendarDayHours(10 * 60, 20 * 60);
    final first = MemoryCalendarStore<String>();
    addTearDown(first.dispose);
    final second = MemoryCalendarStore<String>(hours: office);
    addTearDown(second.dispose);
    Widget calendar(CalendarStore<String> store) {
      return app(CalendarView<String>(store: store, clock: fixedClock));
    }

    CalendarDayHours listHours() {
      return tester.widget<DayList<String>>(find.byType(DayList<String>)).hours;
    }

    await tester.pumpWidget(calendar(first));
    await tester.pumpAndSettle();
    expect(listHours(), CalendarDayHours.allDay);
    await tester.pumpWidget(calendar(second));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(listHours(), office);
    second.hours = late;
    await tester.pump();
    expect(listHours(), late);
    await tester.pumpWidget(app(const SizedBox()));
    // The second store's hours change first, so a listener the calendar
    // left on either store finds other hours than it last took, and would
    // build its disposed state.
    second.hours = office;
    first.hours = late;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets("CV50 after a store swap, a notify of the new store that keeps "
      "its hours builds the calendar nothing again", (tester) async {
    final first = MemoryCalendarStore<String>();
    addTearDown(first.dispose);
    final second = MemoryCalendarStore<String>(
      hours: CalendarDayHours(8 * 60, 18 * 60),
    );
    addTearDown(second.dispose);
    var headers = 0;
    Widget calendar(CalendarStore<String> store) {
      return app(
        CalendarView<String>(
          store: store,
          clock: fixedClock,
          headerBuilder: (context, details) {
            headers++;
            return const SizedBox(height: 40.0);
          },
        ),
      );
    }

    await tester.pumpWidget(calendar(first));
    await tester.pumpAndSettle();
    await tester.pumpWidget(calendar(second));
    await tester.pumpAndSettle();
    final built = headers;
    await second.create(entryOf("talk", tuesday, 10 * 60, 11 * 60));
    await tester.pumpAndSettle();
    // Setup sanity: the create's notify reached Agenda's list.
    expect(find.text("talk"), findsOneWidget);
    expect(headers, built);
  });

  testWidgets("CV29 Month's long press at slot 30 reports a 30-minute range "
      "at the first free 30-minute slot", (tester) async {
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", tuesday, 11 * 60 + 15, 11 * 60 + 45),
      ],
    );
    addTearDown(memory.dispose);
    final controller = CalendarController(view: CalendarViewKind.month);
    addTearDown(controller.dispose);
    final creates = <CalendarCreateRange>[];
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          editPolicy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          slotMinutes: 30,
          onCreateRange: (details) async {
            creates.add(details.range);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(monthStripKey(tuesday)));
    await tester.pumpAndSettle();
    // The lock's earliest 30-minute start is 11:30, which the standup's
    // 11:15 to 11:45 overlaps, so the first free slot starts at 12:00.
    expect(creates, <CalendarCreateRange>[
      CalendarCreateRange(start: at(tuesday, 12), end: at(tuesday, 12, 30)),
    ]);
    await tester.longPress(find.byKey(monthStripKey(wednesday)));
    await tester.pumpAndSettle();
    expect(
      creates.last,
      CalendarCreateRange(start: wednesday, end: at(wednesday, 0, 30)),
    );
  });

  testWidgets("CV54 in Week and Day a create reports that the user chose its "
      "length where its range runs from one slot or strip cell to another, "
      "and not for a mouse or a touch hold let go in place, a mouse drag let "
      "go in its first slot, a strip hold, or a drag held at its first "
      "slot", (tester) async {
    useTallView(tester);
    final friday = DateTime(2026, 4, 24);
    final empty = MemoryCalendarStore<String>();
    addTearDown(empty.dispose);
    final busy = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("busy", tuesday, 10 * 60, 11 * 60),
      ],
    );
    addTearDown(busy.dispose);
    final controller = CalendarController(
      view: CalendarViewKind.week,
      selectedDay: tuesday,
    );
    addTearDown(controller.dispose);
    final recorder = CreateRecorder();
    Widget calendar(
      CalendarStore<String> store, {
      CalendarEditPolicy<String>? policy,
    }) {
      return app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          editable: true,
          editPolicy: policy,
          onCreateRange: recorder.call,
        ),
      );
    }

    var seen = 0;
    void expectCreate(CalendarCreateRange range, {required bool chose}) {
      expect(recorder.reports, hasLength(seen + 1));
      seen = recorder.reports.length;
      expect(recorder.reports.last.details.range, range);
      expect(recorder.reports.last.details.userChoseLength, chose);
    }

    await tester.pumpWidget(calendar(empty));
    await tester.pumpAndSettle();

    // Week. The strip's row lies under the day header and the room above
    // the strip.
    final tuesdayCol = weekColOf(tuesday);
    final wednesdayCol = weekColOf(wednesday);
    await mouseDrag(
      tester,
      cellCenter(tester, weekRowOf(10 * 60), tuesdayCol),
      cellCenter(tester, weekRowOf(12 * 60), tuesdayCol),
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 12, 15)),
      chose: true,
    );
    await mouseDrag(
      tester,
      cellCenter(tester, weekRowOf(14 * 60), tuesdayCol),
      cellCenter(tester, weekRowOf(16 * 60), weekColOf(thursday)),
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 14), end: at(thursday, 16, 15)),
      chose: true,
    );
    await mouseDrag(
      tester,
      cellCenter(tester, weekStripRow, tuesdayCol),
      cellCenter(tester, weekStripRow, weekColOf(friday)),
    );
    expectCreate(
      CalendarCreateRange(start: tuesday, end: saturday, isAllDay: true),
      chose: true,
    );
    await holdInPlace(
      tester,
      cellCenter(tester, weekRowOf(14 * 60), wednesdayCol),
      kind: PointerDeviceKind.mouse,
    );
    expectCreate(
      CalendarCreateRange(start: at(wednesday, 14), end: at(wednesday, 14, 15)),
      chose: false,
    );
    await holdInPlace(
      tester,
      cellCenter(tester, weekRowOf(15 * 60), wednesdayCol),
    );
    expectCreate(
      CalendarCreateRange(start: at(wednesday, 15), end: at(wednesday, 15, 15)),
      chose: false,
    );
    await dragInCell(
      tester,
      cellCenter(tester, weekRowOf(16 * 60), wednesdayCol),
    );
    await tester.pumpAndSettle();
    expectCreate(
      CalendarCreateRange(start: at(wednesday, 16), end: at(wednesday, 16, 15)),
      chose: false,
    );
    await holdInPlace(tester, cellCenter(tester, weekStripRow, wednesdayCol));
    expectCreate(
      CalendarCreateRange(start: wednesday, end: thursday, isAllDay: true),
      chose: false,
    );

    // Day, whose strip lies under the room at its top.
    controller.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    await mouseDrag(
      tester,
      cellCenter(tester, dayRowOf(10 * 60), 1),
      cellCenter(tester, dayRowOf(12 * 60), 1),
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 12, 15)),
      chose: true,
    );
    await holdInPlace(
      tester,
      cellCenter(tester, dayRowOf(14 * 60), 1),
      kind: PointerDeviceKind.mouse,
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 14), end: at(tuesday, 14, 15)),
      chose: false,
    );
    await holdInPlace(tester, cellCenter(tester, dayRowOf(15 * 60), 1));
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 15), end: at(tuesday, 15, 15)),
      chose: false,
    );
    await dragInCell(tester, cellCenter(tester, dayRowOf(16 * 60), 1));
    await tester.pumpAndSettle();
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 16), end: at(tuesday, 16, 15)),
      chose: false,
    );
    await holdInPlace(tester, cellCenter(tester, dayStripRow, 1));
    expectCreate(
      CalendarCreateRange(start: tuesday, end: wednesday, isAllDay: true),
      chose: false,
    );

    // Week under NoOverlapsPolicy. Setup sanity: over an empty store the
    // drag leaves the slot it began on.
    controller.view = CalendarViewKind.week;
    await tester.pumpWidget(
      calendar(empty, policy: const NoOverlapsPolicy<String>()),
    );
    await tester.pumpAndSettle();
    await mouseDrag(
      tester,
      cellCenter(tester, weekRowOf(9 * 60 + 45), tuesdayCol),
      cellCenter(tester, weekRowOf(12 * 60), tuesdayCol),
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 9, 45), end: at(tuesday, 12, 15)),
      chose: true,
    );
    // "busy" from 10:00 holds the range at the slot it began on.
    await tester.pumpWidget(
      calendar(busy, policy: const NoOverlapsPolicy<String>()),
    );
    await tester.pumpAndSettle();
    await mouseDrag(
      tester,
      cellCenter(tester, weekRowOf(9 * 60 + 45), tuesdayCol),
      cellCenter(tester, weekRowOf(12 * 60), tuesdayCol),
    );
    expectCreate(
      CalendarCreateRange(start: at(tuesday, 9, 45), end: at(tuesday, 10)),
      chose: false,
    );
  });

  testWidgets("CV55 Agenda's add button and Month's long press report that "
      "the calendar chose the create's length", (tester) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", wednesday, 10 * 60, 11 * 60),
      ],
    );
    addTearDown(memory.dispose);
    final controller = CalendarController(
      view: CalendarViewKind.agenda,
      selectedDay: wednesday,
    );
    addTearDown(controller.dispose);
    final recorder = CreateRecorder();
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          showsAgendaGapRows: true,
          onCreateRange: recorder.call,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(dayListGapKey(wednesday, 11 * 60)),
        matching: find.byIcon(CalendarThemeData().addEntryIcon),
      ),
    );
    await tester.pumpAndSettle();
    expect(recorder.reports, hasLength(1));
    expect(
      recorder.reports.last.details.range,
      CalendarCreateRange(start: at(wednesday, 11), end: at(wednesday, 11, 15)),
    );
    expect(recorder.reports.last.details.userChoseLength, isFalse);

    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(monthStripKey(thursday)));
    await tester.pumpAndSettle();
    expect(recorder.reports, hasLength(2));
    expect(
      recorder.reports.last.details.range,
      CalendarCreateRange(start: at(thursday, 0), end: at(thursday, 0, 15)),
    );
    expect(recorder.reports.last.details.userChoseLength, isFalse);
  });

  group("CV56 Week's and Day's create reports, read inside the callback, "
      "the global rect of the cells it marks in the column where the "
      "gesture ended", () {
    /// The calendar of [store] in edit mode under [controller], reporting
    /// to [recorder].
    Widget calendar(
      CalendarStore<String> store,
      CalendarController controller,
      CreateRecorder recorder,
    ) {
      return app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
          editable: true,
          onCreateRange: recorder.call,
        ),
      );
    }

    /// Expects one report more than [before], whose rect is the one its
    /// [CreateRecorder.expected] gave.
    void expectRect(CreateRecorder recorder, int before) {
      expect(recorder.reports, hasLength(before + 1));
      final report = recorder.reports.last;
      expect(
        report.details.globalRect,
        rectMoreOrLessEquals(report.expected, epsilon: 0.01),
      );
    }

    testWidgets("in Week: a drag's slots, a cross-day drag's piece on its "
        "last day, a hold's slot and a strip drag's last cell", (tester) async {
      useTallView(tester);
      final friday = DateTime(2026, 4, 24);
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = CalendarController(
        view: CalendarViewKind.week,
        selectedDay: tuesday,
      );
      addTearDown(controller.dispose);
      final recorder = CreateRecorder();
      await tester.pumpWidget(calendar(memory, controller, recorder));
      await tester.pumpAndSettle();
      final tuesdayCol = weekColOf(tuesday);
      final thursdayCol = weekColOf(thursday);
      final fridayCol = weekColOf(friday);

      // 1. Tuesday 10:00 to 12:00.
      recorder.expected = () {
        return gridRowsRect(
          tester,
          weekRowOf(10 * 60),
          weekRowOf(12 * 60),
          tuesdayCol,
        );
      };
      await mouseDrag(
        tester,
        cellCenter(tester, weekRowOf(10 * 60), tuesdayCol),
        cellCenter(tester, weekRowOf(12 * 60), tuesdayCol),
      );
      expectRect(recorder, 0);

      // 2. Tuesday 14:00 to Thursday 16:00: Thursday's piece, from the
      // day's start.
      recorder.expected = () {
        return gridRowsRect(
          tester,
          weekRowOf(0),
          weekRowOf(16 * 60),
          thursdayCol,
        );
      };
      await mouseDrag(
        tester,
        cellCenter(tester, weekRowOf(14 * 60), tuesdayCol),
        cellCenter(tester, weekRowOf(16 * 60), thursdayCol),
      );
      expectRect(recorder, 1);

      // 3. A hold on Thursday 09:00.
      recorder.expected = () {
        return gridRowsRect(
          tester,
          weekRowOf(9 * 60),
          weekRowOf(9 * 60),
          thursdayCol,
        );
      };
      await holdInPlace(
        tester,
        cellCenter(tester, weekRowOf(9 * 60), thursdayCol),
      );
      expectRect(recorder, 2);

      // 4. A strip drag from Tuesday to Friday, in the strip's row under
      // the day header and the rule above the strip.
      recorder.expected = () {
        return gridRowsRect(tester, weekStripRow, weekStripRow, fridayCol);
      };
      await mouseDrag(
        tester,
        cellCenter(tester, weekStripRow, tuesdayCol),
        cellCenter(tester, weekStripRow, fridayCol),
      );
      expectRect(recorder, 3);
    });

    testWidgets("in Week, after the grid scrolled down by 300 pixels", (
      tester,
    ) async {
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = CalendarController(
        view: CalendarViewKind.week,
        selectedDay: tuesday,
      );
      addTearDown(controller.dispose);
      final recorder = CreateRecorder();
      await tester.pumpWidget(calendar(memory, controller, recorder));
      await tester.pumpAndSettle();
      final position = gridViewport(tester).verticalPosition!;
      final before = position.pixels;
      position.jumpTo(before + 300.0);
      await tester.pumpAndSettle();
      // Setup sanity: the grid scrolled the whole 300 pixels.
      expect(position.pixels, before + 300.0);
      final viewport = gridViewport(tester);
      final first = viewport.firstVisibleRow + 2;
      final last = first + 4;
      expect(last, lessThan(viewport.lastVisibleRow));
      final col = weekColOf(tuesday);
      recorder.expected = () {
        return gridRowsRect(tester, first, last, col);
      };
      await mouseDrag(
        tester,
        cellCenter(tester, first, col),
        cellCenter(tester, last, col),
      );
      expectRect(recorder, 0);
    });

    testWidgets("in Day: a drag's slots and a strip hold's cell", (
      tester,
    ) async {
      useTallView(tester);
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = CalendarController(
        view: CalendarViewKind.day,
        selectedDay: tuesday,
      );
      addTearDown(controller.dispose);
      final recorder = CreateRecorder();
      await tester.pumpWidget(calendar(memory, controller, recorder));
      await tester.pumpAndSettle();

      // 6. Tuesday 10:00 to 12:00.
      recorder.expected = () {
        return gridRowsRect(tester, dayRowOf(10 * 60), dayRowOf(12 * 60), 1);
      };
      await mouseDrag(
        tester,
        cellCenter(tester, dayRowOf(10 * 60), 1),
        cellCenter(tester, dayRowOf(12 * 60), 1),
      );
      expectRect(recorder, 0);

      // 7. A hold on the strip, under the room at Day's top.
      recorder.expected = () {
        return gridRowsRect(tester, dayStripRow, dayStripRow, 1);
      };
      await holdInPlace(tester, cellCenter(tester, dayStripRow, 1));
      expectRect(recorder, 1);
    });

    testWidgets("in Week, after the grid scrolled sideways", (tester) async {
      useTallView(tester);
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = CalendarController(
        view: CalendarViewKind.week,
        selectedDay: tuesday,
        minDayWidth: CalendarController.minDayWidthHigh,
      );
      addTearDown(controller.dispose);
      final recorder = CreateRecorder();
      await tester.pumpWidget(calendar(memory, controller, recorder));
      await tester.pumpAndSettle();
      final position = gridViewport(tester).horizontalPosition!;
      final before = position.pixels;
      position.jumpTo(before + 300.0);
      await tester.pumpAndSettle();
      // Setup sanity: the grid scrolled the whole 300 pixels sideways.
      expect(position.pixels, before + 300.0);
      final col = gridViewport(tester).firstVisibleCol + 1;
      recorder.expected = () {
        return gridRowsRect(
          tester,
          weekRowOf(10 * 60),
          weekRowOf(12 * 60),
          col,
        );
      };
      await mouseDrag(
        tester,
        cellCenter(tester, weekRowOf(10 * 60), col),
        cellCenter(tester, weekRowOf(12 * 60), col),
      );
      expectRect(recorder, 0);
    });

    testWidgets("in Week, with a notice row above the slots", (tester) async {
      useTallView(tester);
      final memory = MemoryCalendarStore<String>(
        entries: <CalendarEntry<String>>[
          entryOf("early", tuesday, 6 * 60, 7 * 60),
        ],
        hours: CalendarDayHours(8 * 60, 18 * 60),
      );
      addTearDown(memory.dispose);
      final controller = CalendarController(
        view: CalendarViewKind.week,
        selectedDay: tuesday,
      );
      addTearDown(controller.dispose);
      final recorder = CreateRecorder();
      await tester.pumpWidget(calendar(memory, controller, recorder));
      await tester.pumpAndSettle();
      // Setup sanity: a row above the first slot counts the entry before
      // the hours, in place of the room above the first slot.
      expect(find.byKey(hiddenAboveKey(tuesday)), findsOneWidget);
      final col = weekColOf(tuesday);
      recorder.expected = () {
        return gridRowsRect(
          tester,
          weekRowOf(10 * 60),
          weekRowOf(12 * 60),
          col,
        );
      };
      await mouseDrag(
        tester,
        cellCenter(tester, weekRowOf(10 * 60), col),
        cellCenter(tester, weekRowOf(12 * 60), col),
      );
      expectRect(recorder, 0);
    });
  });

  testWidgets("CV57 Agenda's add button reports the global rect of its gap "
      "row, read inside the callback", (tester) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", wednesday, 10 * 60, 11 * 60),
      ],
    );
    addTearDown(memory.dispose);
    final controller = CalendarController(
      view: CalendarViewKind.agenda,
      selectedDay: wednesday,
    );
    addTearDown(controller.dispose);
    final recorder = CreateRecorder();
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          showsAgendaGapRows: true,
          onCreateRange: recorder.call,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gap = find.byKey(dayListGapKey(wednesday, 11 * 60));
    recorder.expected = () {
      return tester.getRect(gap);
    };
    await tester.tap(
      find.descendant(
        of: gap,
        matching: find.byIcon(CalendarThemeData().addEntryIcon),
      ),
    );
    await tester.pumpAndSettle();
    expect(recorder.reports, hasLength(1));
    final report = recorder.reports.single;
    expect(
      report.details.globalRect,
      rectMoreOrLessEquals(report.expected, epsilon: 0.01),
    );
  });

  testWidgets("CV58 Month's long press reports the global rect of the day "
      "cell, read inside the callback", (tester) async {
    final memory = MemoryCalendarStore<String>();
    addTearDown(memory.dispose);
    final controller = CalendarController(view: CalendarViewKind.month);
    addTearDown(controller.dispose);
    final recorder = CreateRecorder();
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          controller: controller,
          clock: fixedClock,
          editable: true,
          onCreateRange: recorder.call,
        ),
      ),
    );
    await tester.pumpAndSettle();
    recorder.expected = () {
      return tester.getRect(find.byKey(monthDayKey(thursday)));
    };
    await tester.longPress(find.byKey(monthStripKey(thursday)));
    await tester.pumpAndSettle();
    expect(recorder.reports, hasLength(1));
    final report = recorder.reports.single;
    expect(
      report.details.globalRect,
      rectMoreOrLessEquals(report.expected, epsilon: 0.01),
    );
  });

  testWidgets("CV61 a create drag let go after a build of Week's grid threw "
      "reports the empty rect at the pointer where it was let go", (
    tester,
  ) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>();
    addTearDown(memory.dispose);
    final controller = CalendarController(
      view: CalendarViewKind.week,
      selectedDay: tuesday,
    );
    addTearDown(controller.dispose);
    final strings = ArmedTimes();
    final recorder = CreateRecorder();
    Widget calendar(CalendarHourLabelFormat format) {
      return app(
        Builder(
          builder: (context) {
            return Localizations.override(
              context: context,
              delegates: <LocalizationsDelegate<Object?>>[
                ArmedTimesDelegate(strings),
              ],
              child: CalendarView<String>(
                store: memory,
                controller: controller,
                clock: fixedClock,
                editable: true,
                hourLabelFormat: format,
                onCreateRange: recorder.call,
              ),
            );
          },
        ),
      );
    }

    await tester.pumpWidget(calendar(CalendarHourLabelFormat.twentyFourHour));
    await tester.pumpAndSettle();
    final col = weekColOf(tuesday);
    final from = cellCenter(tester, weekRowOf(10 * 60), col);
    final to = cellCenter(tester, weekRowOf(12 * 60), col);
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();

    strings.armed = true;
    await tester.pumpWidget(calendar(CalendarHourLabelFormat.twelveHour));
    strings.armed = false;
    // Setup sanity: the grid's build threw, and its element shows an
    // ErrorWidget in place of its subtree, the board's included.
    expect(tester.takeException(), isA<LabelFailure>());
    final grid = find.byWidgetPredicate((widget) {
      return widget is TimedGrid;
    });
    expect(
      find.descendant(of: grid, matching: find.byType(ErrorWidget)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: grid,
        matching: find.byWidgetPredicate((widget) {
          return widget is Board;
        }),
      ),
      findsNothing,
    );

    await gesture.up();
    expect(recorder.reports, hasLength(1));
    final details = recorder.reports.single.details;
    expect(
      details.range,
      CalendarCreateRange(start: at(tuesday, 10), end: at(tuesday, 12, 15)),
    );
    expect(details.userChoseLength, isTrue);
    expect(
      details.globalRect,
      rectMoreOrLessEquals(
        Rect.fromLTWH(to.dx, to.dy, 0.0, 0.0),
        epsilon: 0.01,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets("CV63 in Agenda's folded card Next week selects the day a "
      "week on, and a month picked in the month picker the day a month step "
      "reaches, each with one notify", (tester) async {
    final controller = CalendarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          clock: fixedClock,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(calendarPullTabKey));
    await tester.pumpAndSettle();
    // Setup sanity: Agenda's card, folded on the selected day's week.
    expect(controller.view, CalendarViewKind.agenda);
    expect(controller.selectedDay, tuesday);
    expect(find.byType(WeekStrip<String>), findsOneWidget);
    var notifies = 0;
    controller.addListener(() {
      notifies++;
    });

    await tester.tap(find.byTooltip("Next week"));
    await tester.pumpAndSettle();
    expect(controller.selectedDay, DateTime(2026, 4, 28));
    expect(notifies, 1);

    await tester.tap(find.byTooltip("Pick a month"));
    await tester.pumpAndSettle();
    notifies = 0;
    await tester.tap(find.byKey(monthPickerMonthKey(DateTime(2026, 6))));
    await tester.pumpAndSettle();
    expect(controller.selectedDay, DateTime(2026, 6, 28));
    expect(notifies, 1);
  });

  testWidgets("CV62 the frames of an unfold rebuild the same elements under "
      "the calendar card of a CalendarDayPicker with a first day, a last day "
      "and a predicate as under Agenda's", (tester) async {
    /// The elements rebuilt under the calendar card, by widget type, in the
    /// frames of the unfold a tap on the pull tab runs, after the tap's
    /// own.
    Future<Map<Type, int>> unfoldRebuilds() async {
      final counts = <Type, int>{};
      await tester.tap(find.byKey(calendarPullTabKey));
      await tester.pump();
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        var under = false;
        element.visitAncestorElements((ancestor) {
          under = ancestor.widget is CalendarCard;
          return !under;
        });
        if (under) {
          counts.update(
            element.widget.runtimeType,
            (count) {
              return count + 1;
            },
            ifAbsent: () {
              return 1;
            },
          );
        }
      };
      try {
        await tester.pumpAndSettle(const Duration(milliseconds: 16));
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      return counts;
    }

    // The card lies 16 logical pixels in from each side of Agenda.
    await tester.pumpWidget(
      app(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 400.0,
            height: 600.0,
            child: CalendarView<String>(store: store, clock: fixedClock),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(calendarPullTabKey));
    await tester.pumpAndSettle();
    // Setup sanity: Agenda's card folded on April's week of the 21st.
    expect(find.byType(WeekStrip<String>), findsOneWidget);
    final agenda = await unfoldRebuilds();
    // Setup sanity: the unfold rebuilt the month's cells.
    expect(agenda[DayCell], greaterThan(0));

    await tester.pumpWidget(
      app(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 368.0,
            child: CalendarDayPicker<String>(
              value: tuesday,
              today: tuesday,
              onChanged: (day) {},
              firstDay: DateTime(2026, 4, 15),
              lastDay: DateTime(2026, 5, 10),
              isEnabled: (day) {
                return day.day != 23;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(WeekStrip<String>), findsOneWidget);
    expect(await unfoldRebuilds(), agenda);
  });

  testWidgets("CV64 a CalendarDayPicker's Next week tapped while the month "
      "folds browses a week that the folding month, the strip it folds "
      "into, a drag of the pull tab and the next unfold all show", (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 400.0,
            child: CalendarDayPicker<String>(
              value: tuesday,
              today: tuesday,
              onChanged: (day) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tab = find.byKey(calendarPullTabKey);
    final twentySeventh = DateTime(2026, 4, 27);
    final months = find.byType(MonthStrip<String>);

    /// Expects the 27th's cell, in April's last row, to lie no lower than
    /// the month, where the month shows; answers whether it shows.
    bool expectFoldsOnTheWeek(String reason) {
      if (months.evaluate().isEmpty) {
        return false;
      }
      expect(
        tester.getRect(find.byKey(dayCellKey(twentySeventh))).bottom,
        lessThanOrEqualTo(tester.getRect(months).bottom + 0.5),
        reason: reason,
      );
      return true;
    }

    /// Expects the week row to start on the 27th.
    void expectWeekFromThe27th(String reason) {
      final strip = find.byType(WeekStrip<String>);
      expect(strip, findsOneWidget, reason: reason);
      expect(
        tester.getRect(find.byKey(weekStripDayKey(twentySeventh))).left,
        moreOrLessEquals(tester.getRect(strip).left, epsilon: 0.5),
        reason: reason,
      );
    }

    await tester.tap(tab);
    await tester.pumpAndSettle();
    // Setup sanity: unfolded, the 27th in April's fifth and last row.
    expect(months, findsOneWidget);
    final grid = CalendarMonthGrid(2026, 4, weekdays: CalendarWeekdaySet.all);
    expect(grid.weekCount, 5);
    expect(grid.cellOf(twentySeventh).row, 4);

    await tester.tap(tab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Setup sanity: the month still folds.
    expect(months, findsOneWidget);
    await tester.tap(find.byTooltip("Next week"));
    var frames = 0;
    do {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    } while (expectFoldsOnTheWeek("fold, frame $frames") && frames < 100);
    await tester.pumpAndSettle();
    expectWeekFromThe27th("after the fold");

    final gesture = await tester.startGesture(tester.getCenter(tab));
    // The drag starts past the touch slop, and folds from the next move.
    await gesture.moveBy(const Offset(0.0, 20.0));
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 0; step < 5; step++) {
      await gesture.moveBy(const Offset(0.0, 8.0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(expectFoldsOnTheWeek("drag, step $step"), isTrue);
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(expectFoldsOnTheWeek("held"), isTrue);
    await gesture.up();
    frames = 0;
    do {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    } while (expectFoldsOnTheWeek("release, frame $frames") && frames < 100);
    await tester.pumpAndSettle();
    expectWeekFromThe27th("after the drag");

    await tester.tap(tab);
    await tester.pump();
    for (frames = 0; tester.binding.hasScheduledFrame && frames < 100;) {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
      expect(expectFoldsOnTheWeek("unfold, frame $frames"), isTrue);
    }
    // Setup sanity: the unfold ran over frames.
    expect(frames, greaterThan(2));
  });

  testWidgets("CV65 a fling of Agenda's week strip still running as a drag "
      "of the pull tab starts gives the folding month no fold day of its "
      "own", (tester) async {
    await tester.pumpWidget(
      app(CalendarView<String>(store: store, clock: fixedClock)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(calendarPullTabKey));
    await tester.pumpAndSettle();
    final strip = find.byType(WeekStrip<String>);
    // Setup sanity: folded.
    expect(strip, findsOneWidget);
    await tester.fling(strip, const Offset(-300.0, 0.0), 6000.0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Setup sanity: the strip still moves.
    expect(tester.binding.hasScheduledFrame, isTrue);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(calendarPullTabKey)),
    );
    // The drag starts past the touch slop, and folds from the next move.
    await gesture.moveBy(const Offset(0.0, 30.0));
    await gesture.moveBy(const Offset(0.0, 10.0));
    final months = find.byType(MonthStrip<String>);
    var shown = 0;
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (months.evaluate().isNotEmpty) {
        shown++;
        expect(
          tester.widget<MonthStrip<String>>(months).foldDay,
          isNull,
          reason: "frame $frame",
        );
      }
    }
    // Setup sanity: the month showed.
    expect(shown, greaterThan(0));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  group("CV59 Agenda marks the gap whose add button reported a create until "
      "the create's future completes, fails or throws, and a later create "
      "moves the mark", () {
    /// Wednesday's standup, from 10:00 to 11:00, leaves gaps at 00:00 and
    /// 11:00.
    MemoryCalendarStore<String> storeOfWednesday() {
      final memory = MemoryCalendarStore<String>(
        entries: <CalendarEntry<String>>[
          entryOf("standup", wednesday, 10 * 60, 11 * 60),
        ],
      );
      addTearDown(memory.dispose);
      return memory;
    }

    CalendarController agendaOfWednesday() {
      final controller = CalendarController(
        view: CalendarViewKind.agenda,
        selectedDay: wednesday,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    final gapA = find.byKey(dayListGapKey(wednesday, 0));
    final gapB = find.byKey(dayListGapKey(wednesday, 11 * 60));
    Finder addOf(Finder gap) {
      return find.descendant(
        of: gap,
        matching: find.byIcon(CalendarThemeData().addEntryIcon),
      );
    }

    testWidgets("1 to 3: the mark stays until its future completes, a "
        "later create's mark stays at an earlier one's completion, and a "
        "failed future or a throw within the call clears it", (tester) async {
      useTallView(tester);
      final memory = storeOfWednesday();
      final controller = agendaOfWednesday();
      late Future<void> Function() answer;
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            showsAgendaGapRows: true,
            onCreateRange: (details) {
              return answer();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(DayList<String>));

      // 1. A's mark lasts until a completes.
      final a = Completer<void>();
      answer = () {
        return a.future;
      };
      await tester.tap(addOf(gapA));
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapA, mark), findsOneWidget);
      expect(createMarksUnder(gapB, mark), findsNothing);
      a.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapA, mark), findsNothing);

      // 2. B's create moves the mark, and a's completion leaves it.
      final a2 = Completer<void>();
      answer = () {
        return a2.future;
      };
      await tester.tap(addOf(gapA));
      await tester.pumpAndSettle();
      final b = Completer<void>();
      answer = () {
        return b.future;
      };
      await tester.tap(addOf(gapB));
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapA, mark), findsNothing);
      expect(createMarksUnder(gapB, mark), findsOneWidget);
      a2.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapB, mark), findsOneWidget);
      b.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapB, mark), findsNothing);

      // 3. A failed future, then a throw within the call, each left
      // uncaught in the zone the press ran in.
      final failure = StateError("the create flow failed");
      final uncaught = <Object>[];
      // Made in the press's zone, where the view listens to it: a
      // future's error reaches no listener in another error zone
      // ([Zone.inSameErrorZone]).
      late Completer<void> c;
      answer = () {
        c = Completer<void>();
        return c.future;
      };
      await runZonedGuarded(
        () async {
          await tester.tap(addOf(gapA));
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      // Setup sanity: the create marks its gap.
      expect(createMarksUnder(gapA, mark), findsOneWidget);
      c.completeError(failure);
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapA, mark), findsNothing);
      expect(uncaught, <Matcher>[same(failure)]);
      answer = () {
        throw failure;
      };
      await runZonedGuarded(
        () async {
          await tester.tap(addOf(gapB));
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      expect(createMarksUnder(gapB, mark), findsNothing);
      expect(uncaught, <Matcher>[same(failure), same(failure)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets("4: a mark and its clear build no card and no add button "
        "again, and only the marked gap's answer, once at each", (
      tester,
    ) async {
      useTallView(tester);
      final memory = storeOfWednesday();
      final controller = agendaOfWednesday();
      var cards = 0;
      var addButtons = 0;
      final a = Completer<void>();
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            showsAgendaGapRows: true,
            cardBuilder: (context, entry, details) {
              cards++;
              return Text(entry.entry.title);
            },
            cardExtentOf: (entry) {
              return 56.0;
            },
            addButtonBuilder: (context, details) {
              addButtons++;
              return GestureDetector(
                onTap: details.onPressed,
                child: Text("add ${details.startMinute}"),
              );
            },
            onCreateRange: (details) {
              return a.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(DayList<String>));
      // Setup sanity: the builders record their builds.
      expect(cards, greaterThan(0));
      expect(addButtons, greaterThan(0));
      cards = 0;
      addButtons = 0;
      final answerOfA = tester.element(
        find.descendant(of: gapA, matching: find.byType(AnswerBuilder<bool>)),
      );
      final built = <Element>[];
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is AnswerBuilder<bool>) {
          built.add(element);
        }
      };
      try {
        await tester.tap(
          find.descendant(of: gapA, matching: find.text("add 0")),
        );
        await tester.pumpAndSettle();
        // Setup sanity: the create marks its gap.
        expect(createMarksUnder(gapA, mark), findsOneWidget);
        expect(built, <Element>[answerOfA]);
        a.complete();
        await tester.pumpAndSettle();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(createMarksUnder(gapA, mark), findsNothing);
      expect(built, <Element>[answerOfA, answerOfA]);
      expect(cards, 0);
      expect(addButtons, 0);
    });

    testWidgets("5: a create whose future completes after Agenda left the "
        "tree writes nothing", (tester) async {
      useTallView(tester);
      final memory = storeOfWednesday();
      final controller = agendaOfWednesday();
      final a = Completer<void>();
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            showsAgendaGapRows: true,
            onCreateRange: (details) {
              return a.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(DayList<String>));
      final uncaught = <Object>[];
      await runZonedGuarded(
        () async {
          await tester.tap(addOf(gapA));
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      // Setup sanity: the create marks its gap, and then the list is gone.
      expect(createMarksUnder(gapA, mark), findsOneWidget);
      await tester.pumpWidget(app(const SizedBox()));
      expect(find.byType(DayList<String>), findsNothing);
      a.complete();
      await tester.pumpAndSettle();
      expect(uncaught, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group("CV60 Month marks the day whose long press reported a create until "
      "the create's future completes, fails or throws, and a later create "
      "moves the mark", () {
    final friday = DateTime(2026, 4, 24);
    final dayA = find.byKey(monthDayKey(thursday));
    final dayB = find.byKey(monthDayKey(friday));

    CalendarController monthOfThursday() {
      final controller = CalendarController(
        view: CalendarViewKind.month,
        selectedDay: thursday,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    Future<void> longPressOn(WidgetTester tester, DateTime day) {
      return tester.longPress(find.byKey(monthStripKey(day)));
    }

    testWidgets("1 to 3: the mark stays until its future completes, a "
        "later create's mark stays at an earlier one's completion, and a "
        "failed future or a throw within the call clears it", (tester) async {
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = monthOfThursday();
      late Future<void> Function() answer;
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            onCreateRange: (details) {
              return answer();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(MonthBoard<String>));

      // 1. A's mark lasts until a completes.
      final a = Completer<void>();
      answer = () {
        return a.future;
      };
      await longPressOn(tester, thursday);
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayA, mark), findsOneWidget);
      expect(createMarksUnder(dayB, mark), findsNothing);
      a.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayA, mark), findsNothing);

      // 2. B's create moves the mark, and a's completion leaves it.
      final a2 = Completer<void>();
      answer = () {
        return a2.future;
      };
      await longPressOn(tester, thursday);
      await tester.pumpAndSettle();
      final b = Completer<void>();
      answer = () {
        return b.future;
      };
      await longPressOn(tester, friday);
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayA, mark), findsNothing);
      expect(createMarksUnder(dayB, mark), findsOneWidget);
      a2.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayB, mark), findsOneWidget);
      b.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayB, mark), findsNothing);

      // 3. A failed future, then a throw within the call, each left
      // uncaught in the zone the press ran in.
      final failure = StateError("the create flow failed");
      final uncaught = <Object>[];
      // Made in the press's zone, where the view listens to it: a
      // future's error reaches no listener in another error zone
      // ([Zone.inSameErrorZone]).
      late Completer<void> c;
      answer = () {
        c = Completer<void>();
        return c.future;
      };
      await runZonedGuarded(
        () async {
          await longPressOn(tester, thursday);
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      // Setup sanity: the create marks its day.
      expect(createMarksUnder(dayA, mark), findsOneWidget);
      c.completeError(failure);
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayA, mark), findsNothing);
      expect(uncaught, <Matcher>[same(failure)]);
      answer = () {
        throw failure;
      };
      await runZonedGuarded(
        () async {
          await longPressOn(tester, friday);
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayB, mark), findsNothing);
      expect(uncaught, <Matcher>[same(failure), same(failure)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets("4: a refused long press while a create runs leaves that "
        "create's completion to clear its mark", (tester) async {
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = monthOfThursday();
      final refused = <DateTime>[];
      final a = Completer<void>();
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            editPolicy: const HistoryLockPolicy<String>(lockEarlierToday: true),
            onCreateRange: (details) {
              return a.future;
            },
            onCreateRefused: (refusal) {
              refused.add(refusal.day);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(MonthBoard<String>));
      await longPressOn(tester, thursday);
      await tester.pumpAndSettle();
      // Setup sanity: the create marks its day, and the lock refuses
      // Monday, which it holds whole.
      expect(createMarksUnder(dayA, mark), findsOneWidget);
      await longPressOn(tester, monday);
      await tester.pumpAndSettle();
      expect(refused, <DateTime>[monday]);
      expect(createMarksUnder(dayA, mark), findsOneWidget);
      a.complete();
      await tester.pumpAndSettle();
      expect(createMarksUnder(dayA, mark), findsNothing);
    });

    testWidgets("5: a mark and its clear build no chip again, and only the "
        "marked day's answer, once at each", (tester) async {
      final memory = MemoryCalendarStore<String>(
        entries: <CalendarEntry<String>>[
          entryOf("standup", wednesday, 10 * 60, 11 * 60),
          entryOf("review", thursday, 14 * 60, 15 * 60),
        ],
      );
      addTearDown(memory.dispose);
      final controller = monthOfThursday();
      var chips = 0;
      var answer = Completer<void>()..complete();
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            chipBuilder: (context, entry, details) {
              chips++;
              return Text(entry.entry.title);
            },
            onCreateRange: (details) {
              return answer.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(MonthBoard<String>));
      // A first create, done at once, gives the board the keyboard, so the
      // one recorded below changes nothing else.
      await longPressOn(tester, thursday);
      await tester.pumpAndSettle();
      // Setup sanity: the chip builder records its builds.
      expect(chips, greaterThan(0));
      chips = 0;
      final answerOfA = tester.element(
        find.descendant(of: dayA, matching: find.byType(AnswerBuilder<bool>)),
      );
      final a = Completer<void>();
      answer = a;
      final built = <Element>[];
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is AnswerBuilder<bool>) {
          built.add(element);
        }
      };
      try {
        await longPressOn(tester, thursday);
        await tester.pumpAndSettle();
        // Setup sanity: the create marks its day.
        expect(createMarksUnder(dayA, mark), findsOneWidget);
        expect(built, <Element>[answerOfA]);
        a.complete();
        await tester.pumpAndSettle();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(createMarksUnder(dayA, mark), findsNothing);
      expect(built, <Element>[answerOfA, answerOfA]);
      expect(chips, 0);
    });

    testWidgets("6: a create whose future completes after Month left the "
        "tree writes nothing", (tester) async {
      final memory = MemoryCalendarStore<String>();
      addTearDown(memory.dispose);
      final controller = monthOfThursday();
      final a = Completer<void>();
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            onCreateRange: (details) {
              return a.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = createMarkIn(tester, find.byType(MonthBoard<String>));
      final uncaught = <Object>[];
      await runZonedGuarded(
        () async {
          await longPressOn(tester, thursday);
        },
        (error, stackTrace) {
          uncaught.add(error);
        },
      );
      await tester.pumpAndSettle();
      // Setup sanity: the create marks its day, and then the board is gone.
      expect(createMarksUnder(dayA, mark), findsOneWidget);
      await tester.pumpWidget(app(const SizedBox()));
      expect(find.byType(MonthBoard<String>), findsNothing);
      a.complete();
      await tester.pumpAndSettle();
      expect(uncaught, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets("CV68 in Month at a week scale of 3, the header's Today "
      "selects today and scrolls the board to show it", (tester) async {
    tester.view.physicalSize = const Size(390.0, 844.0);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = CalendarController(
      view: CalendarViewKind.month,
      selectedDay: DateTime(2026, 4, 28),
    );
    addTearDown(controller.dispose);
    controller.setZoom(monthWeekScale: 3.0);
    final first = DateTime(2026, 4, 1);
    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: store,
          controller: controller,
          monthLayout: CalendarMonthLayout.showAll,
          clock: () {
            return DateTime(2026, 4, 1, 9);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool shows(DateTime day) {
      final cell = find.byKey(monthDayKey(day));
      if (cell.evaluate().isEmpty) {
        return false;
      }
      final rect = tester.getRect(cell);
      final area = tester.getRect(find.byType(MonthBoard<String>));
      return rect.top >= area.top + weekdayHeaderHeight - 0.5 &&
          rect.bottom <= area.bottom + 0.5;
    }

    // Setup sanity: Month shows April 28 selected, and April 1 out of view.
    expect(controller.selectedDay, DateTime(2026, 4, 28));
    expect(shows(DateTime(2026, 4, 28)), isTrue);
    expect(shows(first), isFalse);
    await tester.tap(find.byKey(calendarTodayButtonKey));
    await tester.pumpAndSettle();
    expect(controller.selectedDay, first);
    expect(shows(first), isTrue);
  });

  testWidgets("CV73 a change at the source sends within the call the reads "
      "it sent, and after the frame one read of each run of the changed "
      "days the views show outside the shown range, and none of a shown "
      "day", (tester) async {
    useTallView(tester);
    String spanOf(DayRange read) {
      return "${CalendarDates.isoDate(read.first)}.."
          "${CalendarDates.isoDate(read.last)}";
    }

    List<String> spansOf(Iterable<DayRange> reads) {
      return <String>[for (final read in reads) spanOf(read)];
    }

    DayRange days(DateTime first, DateTime last) {
      return (first: first, last: last);
    }

    // The reads each change sends within its call, the stream's add
    // included, by view, read-ahead and change.
    const within = <String, List<String>>{
      "day, read-ahead 0, invalidate shown": <String>["2026-04-21..2026-04-21"],
      "day, read-ahead 0, invalidate outside": <String>[],
      "day, read-ahead 0, days changed": <String>[],
      "day, read-ahead 0, refresh": <String>["2026-04-20..2026-04-26"],
      "day, read-ahead 0, failed refresh": <String>["2026-04-20..2026-04-26"],
      "day, read-ahead 2, invalidate shown": <String>["2026-04-21..2026-04-21"],
      "day, read-ahead 2, invalidate outside": <String>[],
      "day, read-ahead 2, days changed": <String>[],
      "day, read-ahead 2, refresh": <String>["2026-04-20..2026-04-26"],
      "day, read-ahead 2, failed refresh": <String>["2026-04-20..2026-04-26"],
      "agenda, read-ahead 0, invalidate shown": <String>[
        "2026-04-30..2026-04-30",
      ],
      "agenda, read-ahead 0, invalidate outside": <String>[],
      "agenda, read-ahead 0, days changed": <String>[],
      "agenda, read-ahead 0, refresh": <String>["2026-03-30..2026-05-03"],
      "agenda, read-ahead 0, failed refresh": <String>[
        "2026-03-30..2026-05-03",
      ],
      "agenda, read-ahead 2, invalidate shown": <String>[
        "2026-04-30..2026-04-30",
      ],
      "agenda, read-ahead 2, invalidate outside": <String>[],
      "agenda, read-ahead 2, days changed": <String>[],
      "agenda, read-ahead 2, refresh": <String>["2026-03-30..2026-05-03"],
      "agenda, read-ahead 2, failed refresh": <String>[
        "2026-03-30..2026-05-03",
      ],
      "week, read-ahead 0, invalidate shown": <String>[
        "2026-04-21..2026-04-21",
      ],
      "week, read-ahead 0, invalidate outside": <String>[],
      "week, read-ahead 0, days changed": <String>[],
      "week, read-ahead 0, refresh": <String>["2026-04-20..2026-04-26"],
      "week, read-ahead 0, failed refresh": <String>["2026-04-20..2026-04-26"],
      "week, read-ahead 2, invalidate shown": <String>[
        "2026-04-21..2026-04-21",
      ],
      "week, read-ahead 2, invalidate outside": <String>[],
      "week, read-ahead 2, days changed": <String>[],
      "week, read-ahead 2, refresh": <String>["2026-04-20..2026-04-26"],
      "week, read-ahead 2, failed refresh": <String>["2026-04-20..2026-04-26"],
      "month, read-ahead 0, invalidate shown": <String>[
        "2026-04-21..2026-04-21",
      ],
      "month, read-ahead 0, invalidate outside": <String>[],
      "month, read-ahead 0, days changed": <String>[],
      "month, read-ahead 0, refresh": <String>["2026-03-30..2026-05-03"],
      "month, read-ahead 0, failed refresh": <String>["2026-03-30..2026-05-03"],
      "month, read-ahead 2, invalidate shown": <String>[
        "2026-04-21..2026-04-21",
      ],
      "month, read-ahead 2, invalidate outside": <String>[],
      "month, read-ahead 2, days changed": <String>[],
      "month, read-ahead 2, refresh": <String>["2026-03-30..2026-05-03"],
      "month, read-ahead 2, failed refresh": <String>["2026-03-30..2026-05-03"],
    };
    const changes = <String>[
      "invalidate shown",
      "invalidate outside",
      "days changed",
      "refresh",
      "failed refresh",
    ];
    for (final view in <CalendarViewKind>[
      CalendarViewKind.day,
      CalendarViewKind.agenda,
      CalendarViewKind.week,
      CalendarViewKind.month,
    ]) {
      for (final readAhead in <int>[0, 2]) {
        final selected = view == CalendarViewKind.agenda
            ? DateTime(2026, 4, 30)
            : tuesday;
        final grid = CalendarMonthGrid.of(selected);
        final source = HeldSource(<CalendarEntry<String>>[
          entryOf("talk", tuesday, 10 * 60, 11 * 60),
        ]);
        final stream = StreamController<CalendarSourceChange<String>>(
          sync: true,
        );
        final caching = CachingCalendarStore<String>(
          dataSource: source,
          changes: stream.stream,
          readAhead: readAhead,
        );
        final controller = CalendarController(
          view: view,
          selectedDay: selected,
        );
        await tester.pumpWidget(
          app(
            CalendarView<String>(
              key: UniqueKey(),
              store: caching,
              controller: controller,
              clock: fixedClock,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(source.pending, isEmpty);
        final shown = switch (view) {
          CalendarViewKind.agenda ||
          CalendarViewKind.month => days(grid.firstDay, grid.lastDay),
          _ => days(monday, sunday),
        };
        final outside = switch (view) {
          CalendarViewKind.agenda ||
          CalendarViewKind.month => CalendarDates.addDays(grid.lastDay, 1),
          _ => DateTime(2026, 4, 8),
        };

        // The list's mounted weeks: the weeks of the days whose headers it
        // builds.
        DayRange mountedWeeks() {
          final keys = <Key>{
            for (final element in find.byWidgetPredicate((widget) {
              return widget.key != null;
            }, skipOffstage: false).evaluate())
              element.widget.key!,
          };
          DateTime? first;
          DateTime? last;
          for (
            var day = DateTime(2026, 3, 1);
            !day.isAfter(DateTime(2026, 6, 30));
            day = CalendarDates.addDays(day, 1)
          ) {
            if (keys.contains(dayListHeaderKey(day))) {
              first ??= day;
              last = day;
            }
          }
          return days(
            CalendarWeekdaySet.all.weekStartOf(first!),
            CalendarDates.addDays(
              CalendarWeekdaySet.all.weekStartOf(last!),
              DateTime.daysPerWeek - 1,
            ),
          );
        }

        if (view == CalendarViewKind.agenda) {
          // Setup sanity: the list's mounted weeks pass the grid's end.
          expect(
            find.byKey(dayListHeaderKey(outside), skipOffstage: false),
            findsOneWidget,
          );
        }

        // The runs of the read days the views show outside the shown
        // range, each of which a change of every day leaves stale: the
        // card's month grid in Day, and the list's mounted weeks in Agenda.
        List<String> outsideRuns() {
          final showing = switch (view) {
            CalendarViewKind.day => days(grid.firstDay, grid.lastDay),
            CalendarViewKind.agenda => mountedWeeks(),
            _ => null,
          };
          if (showing == null) {
            return const <String>[];
          }
          return <String>[
            if (showing.first.isBefore(shown.first))
              spanOf(
                days(showing.first, CalendarDates.addDays(shown.first, -1)),
              ),
            if (showing.last.isAfter(shown.last))
              spanOf(days(CalendarDates.addDays(shown.last, 1), showing.last)),
          ];
        }

        final showsOutside =
            view == CalendarViewKind.day || view == CalendarViewKind.agenda;
        for (final change in changes) {
          final label = "${view.name}, read-ahead $readAhead, $change";
          final afterFrame = switch (change) {
            "invalidate outside" || "days changed" =>
              showsOutside
                  ? <String>[spanOf(days(outside, outside))]
                  : const <String>[],
            "refresh" || "failed refresh" => outsideRuns(),
            _ => const <String>[],
          };
          source.holds = true;
          final before = source.reads.length;
          var refreshed = false;
          Object? refreshError;
          final failure = StateError("The source failed.");
          switch (change) {
            case "invalidate shown":
              caching.invalidate(selected, selected);
            case "invalidate outside":
              caching.invalidate(outside, outside);
            case "days changed":
              stream.add(CalendarDaysChanged<String>(outside, outside));
            case "refresh":
              caching.refresh().then<void>((_) {
                refreshed = true;
              });
            case "failed refresh":
              source.failure = failure;
              caching.refresh().then<void>(
                (_) {
                  refreshed = true;
                },
                onError: (Object error) {
                  refreshError = error;
                },
              );
              source.failure = null;
          }
          expect(
            spansOf(source.reads.skip(before)),
            within[label],
            reason: "$label: within the call",
          );
          final sentWithin = source.reads.length;
          await tester.pump();
          final sentAfterFrame = source.reads.length;
          expect(
            spansOf(source.reads.skip(sentWithin)),
            afterFrame,
            reason: "$label: after the frame",
          );
          for (final read in source.reads.skip(sentWithin)) {
            expect(
              read.last.isBefore(shown.first) || read.first.isAfter(shown.last),
              isTrue,
              reason: "$label: ${spanOf(read)} holds a shown day",
            );
          }
          if (change == "failed refresh") {
            expect(refreshed, isFalse, reason: label);
            expect(refreshError, same(failure), reason: label);
          }
          var firstAnswer = true;
          while (source.pending.isNotEmpty) {
            source.pending.removeAt(0)();
            await tester.pump();
            if (change == "refresh" && firstAnswer) {
              // The shown range's read answered, the views' reads held.
              expect(refreshed, isTrue, reason: label);
              expect(
                source.pending,
                hasLength(sentAfterFrame - sentWithin),
                reason: label,
              );
            }
            firstAnswer = false;
          }
          await tester.pumpAndSettle();
          expect(
            spansOf(source.reads.skip(sentAfterFrame)),
            change == "failed refresh" && showsOutside
                ? <String>[spanOf(shown)]
                : const <String>[],
            reason: "$label: while the held reads are answered",
          );
          source.holds = false;
        }
        await tester.pumpWidget(const SizedBox());
        caching.dispose();
        controller.dispose();
        unawaited(stream.close());
      }
    }
  });

  testWidgets("CV74 after a refresh whose read failed, a step off the shown "
      "range reads the days it leaves once where the card still shows them, "
      "in Day, and none of them in Week and Month", (tester) async {
    useTallView(tester);
    String spanOf(DayRange read) {
      return "${CalendarDates.isoDate(read.first)}.."
          "${CalendarDates.isoDate(read.last)}";
    }

    List<String> spansOf(Iterable<DayRange> reads) {
      return <String>[for (final read in reads) spanOf(read)];
    }

    final april = CalendarMonthGrid.of(tuesday);
    final may = CalendarMonthGrid.of(DateTime(2026, 5, 1));
    for (final view in <CalendarViewKind>[
      CalendarViewKind.day,
      CalendarViewKind.week,
      CalendarViewKind.month,
    ]) {
      final label = view.name;
      final source = HeldSource(<CalendarEntry<String>>[
        entryOf("talk", tuesday, 10 * 60, 11 * 60),
      ]);
      final caching = CachingCalendarStore<String>(dataSource: source);
      final controller = CalendarController(view: view, selectedDay: tuesday);
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            key: UniqueKey(),
            store: caching,
            controller: controller,
            clock: fixedClock,
            loadingBuilder: (context, state) {
              return const Text("loading");
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(source.pending, isEmpty, reason: label);

      source.holds = true;
      final failure = StateError("The source failed.");
      Object? refreshError;
      source.failure = failure;
      caching.refresh().then<void>(
        (_) {},
        onError: (Object error) {
          refreshError = error;
        },
      );
      source.failure = null;
      final sentWithin = source.reads.length;
      await tester.pump();
      expect(refreshError, same(failure), reason: label);
      // In Day the card asks for the runs of its month grid outside the
      // shown week; Week and Month show no day outside the shown range.
      expect(
        spansOf(source.reads.skip(sentWithin)),
        view == CalendarViewKind.day
            ? <String>[
                spanOf((
                  first: april.firstDay,
                  last: CalendarDates.addDays(monday, -1),
                )),
                spanOf((
                  first: CalendarDates.addDays(sunday, 1),
                  last: april.lastDay,
                )),
              ]
            : const <String>[],
        reason: "$label: after the frame",
      );

      // The days the step leaves that the new shown range does not hold.
      final DayRange left = view == CalendarViewKind.month
          ? (
              first: april.firstDay,
              last: CalendarDates.addDays(may.firstDay, -1),
            )
          : (first: monday, last: sunday);
      final beforeStep = source.reads.length;
      if (view == CalendarViewKind.day) {
        controller.goTo(DateTime(2026, 4, 28));
      } else {
        await tester.tap(find.byTooltip(RegExp("^Next ")));
      }
      await tester.pumpAndSettle();
      final sinceStep = source.reads.skip(beforeStep).toList();
      // Setup sanity: the shown range moved off the days left.
      expect(
        caching.isWithinShown(left.first, left.first),
        isFalse,
        reason: label,
      );
      final holdingLeft = <DayRange>[
        for (final read in sinceStep)
          if (!read.last.isBefore(left.first) && !read.first.isAfter(left.last))
            read,
      ];
      if (view == CalendarViewKind.day) {
        expect(spansOf(holdingLeft), <String>[
          spanOf(left),
        ], reason: "$label: since the step");
      } else {
        expect(
          spansOf(holdingLeft),
          isEmpty,
          reason: "$label: since the step, ${spansOf(sinceStep)}",
        );
      }
      while (source.pending.isNotEmpty) {
        source.pending.removeAt(0)();
        await tester.pump();
      }
      source.holds = false;
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      caching.dispose();
      controller.dispose();
    }
  });

  testWidgets("CV69 opening each view, stepping in it, switching views, a "
      "new controller, a zone, a new store and a goTo send the reads they "
      "sent", (tester) async {
    useTallView(tester);
    // The reads each case sends, by view, read-ahead and whether the
    // source holds its answers.
    const expected = <String, List<String>>{
      "agenda, read-ahead 0, answering": <String>[
        "2026-03-30..2026-05-03",
        "2026-05-04..2026-05-17",
        "2026-05-18..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-27..2026-09-06",
        "2026-07-06..2026-07-26",
        "2026-09-07..2026-09-13",
        "2026-09-14..2026-09-20",
        "2026-09-21..2026-10-04",
        "2026-09-13..2026-09-20",
        "2026-03-29..2026-09-13",
        "2026-09-20..2026-10-05",
        "2026-09-14..2026-09-20",
        "2026-08-31..2026-10-04",
        "2026-06-15..2026-06-21",
        "2026-06-29..2026-08-02",
        "2026-06-01..2026-06-28",
      ],
      "agenda, read-ahead 0, holding": <String>[
        "2026-03-30..2026-05-03",
        "2026-04-13..2026-05-17",
        "2026-05-18..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-27..2026-09-06",
        "2026-07-06..2026-08-02",
        "2026-07-20..2026-08-23",
        "2026-09-07..2026-09-13",
        "2026-09-14..2026-09-20",
        "2026-09-21..2026-10-04",
        "2026-09-13..2026-09-20",
        "2026-03-29..2026-09-13",
        "2026-09-20..2026-10-05",
        "2026-09-14..2026-09-20",
        "2026-08-31..2026-10-04",
        "2026-06-15..2026-06-21",
        "2026-06-29..2026-08-02",
        "2026-06-01..2026-07-05",
      ],
      "agenda, read-ahead 2, answering": <String>[
        "2026-03-28..2026-05-05",
        "2026-05-06..2026-05-17",
        "2026-05-18..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-25..2026-09-08",
        "2026-07-06..2026-07-24",
        "2026-09-09..2026-09-13",
        "2026-09-14..2026-09-22",
        "2026-09-23..2026-10-04",
        "2026-09-13..2026-09-20",
        "2026-03-27..2026-09-13",
        "2026-09-20..2026-10-05",
        "2026-09-12..2026-09-22",
        "2026-08-31..2026-10-04",
        "2026-06-13..2026-06-23",
        "2026-06-29..2026-08-02",
        "2026-06-01..2026-06-28",
      ],
      "agenda, read-ahead 2, holding": <String>[
        "2026-03-28..2026-05-05",
        "2026-04-13..2026-05-17",
        "2026-05-18..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-25..2026-09-08",
        "2026-07-06..2026-08-02",
        "2026-07-20..2026-08-23",
        "2026-09-09..2026-09-13",
        "2026-09-14..2026-09-20",
        "2026-09-21..2026-09-22",
        "2026-09-21..2026-10-04",
        "2026-09-13..2026-09-20",
        "2026-03-27..2026-09-13",
        "2026-09-20..2026-10-05",
        "2026-09-12..2026-09-22",
        "2026-08-31..2026-10-04",
        "2026-06-13..2026-06-23",
        "2026-06-29..2026-08-02",
        "2026-06-01..2026-07-05",
      ],
      "day, read-ahead 0, answering": <String>[
        "2026-04-20..2026-04-26",
        "2026-03-30..2026-05-03",
        "2026-05-04..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-08-10..2026-08-16",
        "2026-06-29..2026-08-02",
        "2026-08-03..2026-09-06",
        "2026-09-14..2026-09-20",
        "2026-09-13..2026-09-20",
        "2026-03-29..2026-06-01",
        "2026-06-28..2026-09-07",
        "2026-09-20..2026-09-21",
        "2026-09-14..2026-09-20",
        "2026-06-15..2026-06-21",
      ],
      "day, read-ahead 0, holding": <String>[
        "2026-04-20..2026-04-26",
        "2026-03-30..2026-05-03",
        "2026-05-04..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-08-10..2026-08-16",
        "2026-06-29..2026-08-02",
        "2026-07-27..2026-09-06",
        "2026-09-14..2026-09-20",
        "2026-09-13..2026-09-20",
        "2026-03-29..2026-06-01",
        "2026-06-28..2026-09-07",
        "2026-09-20..2026-09-21",
        "2026-09-14..2026-09-20",
        "2026-06-15..2026-06-21",
      ],
      "day, read-ahead 2, answering": <String>[
        "2026-04-18..2026-04-28",
        "2026-03-30..2026-05-03",
        "2026-03-28..2026-05-05",
        "2026-05-06..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-08-08..2026-08-18",
        "2026-06-29..2026-08-02",
        "2026-08-03..2026-09-06",
        "2026-09-12..2026-09-22",
        "2026-09-13..2026-09-20",
        "2026-03-27..2026-06-01",
        "2026-06-28..2026-09-07",
        "2026-09-11..2026-09-13",
        "2026-09-20..2026-09-23",
        "2026-09-12..2026-09-22",
        "2026-06-13..2026-06-23",
      ],
      "day, read-ahead 2, holding": <String>[
        "2026-04-18..2026-04-28",
        "2026-03-30..2026-05-03",
        "2026-03-28..2026-05-05",
        "2026-05-04..2026-05-24",
        "2026-05-25..2026-05-31",
        "2026-08-08..2026-08-18",
        "2026-06-29..2026-08-02",
        "2026-07-27..2026-09-06",
        "2026-09-12..2026-09-22",
        "2026-09-13..2026-09-20",
        "2026-03-27..2026-06-01",
        "2026-06-28..2026-09-07",
        "2026-09-11..2026-09-13",
        "2026-09-20..2026-09-23",
        "2026-09-12..2026-09-22",
        "2026-06-13..2026-06-23",
      ],
      "week, read-ahead 0, answering": <String>[
        "2026-04-20..2026-04-26",
        "2026-04-27..2026-05-03",
        "2026-05-04..2026-05-10",
        "2026-03-30..2026-04-19",
        "2026-05-11..2026-05-31",
        "2026-06-01..2026-06-07",
        "2026-08-10..2026-08-16",
        "2026-08-31..2026-10-04",
        "2026-08-30..2026-10-04",
        "2026-03-29..2026-06-08",
        "2026-08-09..2026-08-17",
        "2026-10-04..2026-10-05",
        "2026-08-31..2026-10-04",
        "2026-06-01..2026-07-05",
      ],
      "week, read-ahead 0, holding": <String>[
        "2026-04-20..2026-04-26",
        "2026-04-27..2026-05-03",
        "2026-05-04..2026-05-10",
        "2026-03-30..2026-04-19",
        "2026-05-11..2026-05-31",
        "2026-06-01..2026-06-07",
        "2026-08-10..2026-08-16",
        "2026-08-31..2026-10-04",
        "2026-08-30..2026-10-04",
        "2026-03-29..2026-06-08",
        "2026-08-09..2026-08-17",
        "2026-10-04..2026-10-05",
        "2026-08-31..2026-10-04",
        "2026-06-01..2026-07-05",
      ],
      "week, read-ahead 2, answering": <String>[
        "2026-04-18..2026-04-28",
        "2026-04-29..2026-05-05",
        "2026-05-06..2026-05-12",
        "2026-03-28..2026-04-17",
        "2026-05-13..2026-05-31",
        "2026-06-01..2026-06-07",
        "2026-08-08..2026-08-18",
        "2026-08-29..2026-10-06",
        "2026-08-30..2026-10-04",
        "2026-03-27..2026-06-08",
        "2026-08-07..2026-08-19",
        "2026-08-28..2026-08-30",
        "2026-10-04..2026-10-07",
        "2026-08-29..2026-10-06",
        "2026-05-30..2026-07-07",
      ],
      "week, read-ahead 2, holding": <String>[
        "2026-04-18..2026-04-28",
        "2026-04-29..2026-05-05",
        "2026-05-06..2026-05-12",
        "2026-03-28..2026-04-17",
        "2026-05-13..2026-05-31",
        "2026-06-01..2026-06-07",
        "2026-08-08..2026-08-18",
        "2026-08-29..2026-10-06",
        "2026-08-30..2026-10-04",
        "2026-03-27..2026-06-08",
        "2026-08-07..2026-08-19",
        "2026-08-28..2026-08-30",
        "2026-10-04..2026-10-07",
        "2026-08-29..2026-10-06",
        "2026-05-30..2026-07-07",
      ],
      "month, read-ahead 0, answering": <String>[
        "2026-03-30..2026-05-03",
        "2026-05-04..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-27..2026-09-06",
        "2026-09-07..2026-10-04",
        "2026-10-05..2026-10-11",
        "2026-10-12..2026-10-18",
        "2026-10-19..2026-10-25",
        "2026-08-30..2026-10-04",
        "2026-03-29..2026-07-06",
        "2026-07-26..2026-08-30",
        "2026-10-04..2026-10-26",
        "2026-08-31..2026-10-04",
        "2026-10-05..2026-10-25",
        "2026-06-01..2026-07-05",
        "2026-07-06..2026-08-02",
        "2026-08-03..2026-08-30",
      ],
      "month, read-ahead 0, holding": <String>[
        "2026-03-30..2026-05-03",
        "2026-05-04..2026-05-31",
        "2026-06-01..2026-07-05",
        "2026-07-27..2026-09-06",
        "2026-09-07..2026-10-04",
        "2026-09-07..2026-10-11",
        "2026-10-12..2026-10-18",
        "2026-10-19..2026-10-25",
        "2026-08-30..2026-10-04",
        "2026-03-29..2026-07-06",
        "2026-07-26..2026-08-30",
        "2026-10-04..2026-10-26",
        "2026-09-06..2026-10-25",
        "2026-08-31..2026-10-04",
        "2026-09-07..2026-10-25",
        "2026-06-01..2026-07-05",
        "2026-06-29..2026-08-02",
        "2026-07-27..2026-08-30",
        "2026-06-15..2026-07-19",
        "2026-06-08..2026-07-12",
      ],
      "month, read-ahead 2, answering": <String>[
        "2026-03-28..2026-05-05",
        "2026-05-06..2026-06-02",
        "2026-06-03..2026-07-07",
        "2026-07-25..2026-09-08",
        "2026-09-09..2026-10-06",
        "2026-10-07..2026-10-11",
        "2026-10-12..2026-10-18",
        "2026-10-19..2026-10-25",
        "2026-08-30..2026-10-04",
        "2026-03-27..2026-07-08",
        "2026-07-24..2026-08-30",
        "2026-10-04..2026-10-26",
        "2026-08-29..2026-10-06",
        "2026-10-07..2026-10-25",
        "2026-05-30..2026-07-07",
        "2026-07-08..2026-08-02",
        "2026-08-03..2026-08-28",
      ],
      "month, read-ahead 2, holding": <String>[
        "2026-03-28..2026-05-05",
        "2026-05-06..2026-06-02",
        "2026-06-03..2026-07-07",
        "2026-07-25..2026-09-08",
        "2026-09-09..2026-10-06",
        "2026-09-09..2026-10-11",
        "2026-10-12..2026-10-18",
        "2026-10-19..2026-10-25",
        "2026-08-30..2026-10-04",
        "2026-03-27..2026-07-08",
        "2026-07-24..2026-08-30",
        "2026-10-04..2026-10-26",
        "2026-09-06..2026-10-25",
        "2026-08-29..2026-10-06",
        "2026-09-07..2026-10-25",
        "2026-05-30..2026-07-07",
        "2026-06-29..2026-08-02",
        "2026-07-27..2026-08-28",
        "2026-06-15..2026-07-19",
        "2026-06-08..2026-07-12",
      ],
    };
    const views = CalendarViewKind.values;
    for (final view in views) {
      for (final readAhead in <int>[0, 2]) {
        for (final holds in <bool>[false, true]) {
          final label =
              "${view.name}, read-ahead $readAhead, "
              "${holds ? "holding" : "answering"}";
          final source = HeldSource(<CalendarEntry<String>>[
            entryOf("talk", tuesday, 10 * 60, 11 * 60),
          ])..holds = holds;
          final stores = <CachingCalendarStore<String>>[
            CachingCalendarStore<String>(
              dataSource: source,
              readAhead: readAhead,
            ),
          ];
          final controllers = <CalendarController>[
            CalendarController(view: view, selectedDay: tuesday),
          ];
          final key = UniqueKey();
          Future<void> pumpCalendar() async {
            await tester.pumpWidget(
              app(
                CalendarView<String>(
                  key: key,
                  store: stores.last,
                  controller: controllers.last,
                  clock: fixedClock,
                  loadingBuilder: (context, state) {
                    return const Text("loading");
                  },
                  failureBuilder: (context, state) {
                    return const Text("failed");
                  },
                ),
              ),
            );
          }

          // Settles, then answers the reads held and settles again, until
          // none is held.
          Future<void> settle() async {
            await tester.pumpAndSettle();
            while (source.pending.isNotEmpty) {
              final answers = List.of(source.pending);
              source.pending.clear();
              for (final answer in answers) {
                answer();
              }
              await tester.pumpAndSettle();
            }
          }

          await pumpCalendar();
          await settle();
          for (final tooltip in <String>["^Next ", "^Next ", "^Previous "]) {
            await tester.tap(find.byTooltip(RegExp(tooltip)));
            await settle();
          }
          for (final other in views) {
            if (other != view) {
              controllers.last.view = other;
              await settle();
            }
          }
          controllers.last.view = view;
          await settle();
          controllers.add(
            CalendarController(view: view, selectedDay: DateTime(2026, 8, 12)),
          );
          await pumpCalendar();
          await settle();
          controllers.add(
            CalendarController(
              view: views[(views.indexOf(view) + 1) % views.length],
              selectedDay: DateTime(2026, 9, 16),
            ),
          );
          await pumpCalendar();
          await settle();
          stores.last.zone = zoneApartFromDevice(DateTime(2026, 4, 21), 6);
          await settle();
          stores.add(
            CachingCalendarStore<String>(
              dataSource: source,
              readAhead: readAhead,
            ),
          );
          await pumpCalendar();
          await settle();
          controllers.last.goTo(DateTime(2026, 6, 17));
          await settle();
          expect(
            <String>[
              for (final read in source.reads)
                "${CalendarDates.isoDate(read.first)}.."
                    "${CalendarDates.isoDate(read.last)}",
            ],
            expected[label],
            reason: label,
          );
          await tester.pumpWidget(const SizedBox());
          for (final store in stores) {
            store.dispose();
          }
          for (final controller in controllers) {
            controller.dispose();
          }
        }
      }
    }
  });

  testWidgets("CV70 the retry of a failed view's cover sends the reads it "
      "sent", (tester) async {
    useTallView(tester);
    // The reads each retry sends, by view and read-ahead.
    const expected = <String, List<String>>{
      "day, read-ahead 0": <String>["2026-04-20..2026-04-26"],
      "day, read-ahead 2": <String>["2026-04-18..2026-04-28"],
      "week, read-ahead 0": <String>["2026-04-20..2026-04-26"],
      "week, read-ahead 2": <String>["2026-04-18..2026-04-28"],
      "month, read-ahead 0": <String>["2026-03-30..2026-05-03"],
      "month, read-ahead 2": <String>["2026-03-28..2026-05-05"],
    };
    for (final view in <CalendarViewKind>[
      CalendarViewKind.day,
      CalendarViewKind.week,
      CalendarViewKind.month,
    ]) {
      for (final readAhead in <int>[0, 2]) {
        final label = "${view.name}, read-ahead $readAhead";
        final source = HeldSource(<CalendarEntry<String>>[
          entryOf("talk", tuesday, 10 * 60, 11 * 60),
        ])..failure = StateError("The source failed.");
        final caching = CachingCalendarStore<String>(
          dataSource: source,
          readAhead: readAhead,
        );
        final controller = CalendarController(view: view, selectedDay: tuesday);
        CalendarFailureState? failure;
        await tester.pumpWidget(
          app(
            CalendarView<String>(
              key: UniqueKey(),
              store: caching,
              controller: controller,
              clock: fixedClock,
              failureBuilder: (context, state) {
                if (state.site == CalendarStateSite.cover) {
                  failure = state;
                }
                return const Text("failed");
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Setup sanity: the view's cover failed.
        expect(failure, isNotNull, reason: label);
        expect(find.text("failed"), findsOneWidget, reason: label);
        source.failure = null;
        final before = source.reads.length;
        failure!.retry();
        await tester.pumpAndSettle();
        expect(find.text("failed"), findsNothing, reason: label);
        expect(
          <String>[
            for (final read in source.reads.skip(before))
              "${CalendarDates.isoDate(read.first)}.."
                  "${CalendarDates.isoDate(read.last)}",
          ],
          expected[label],
          reason: label,
        );
        await tester.pumpWidget(const SizedBox());
        caching.dispose();
        controller.dispose();
      }
    }
  });

  testWidgets("CV71 Month's long press reports the slot the edit rules give "
      "a create on its day", (tester) async {
    final office = CalendarDayHours(8 * 60, 18 * 60);
    final rules = CalendarEditRules<String>(
      policy: const UnrestrictedEditPolicy<String>(),
      hours: office,
      slotMinutes: CalendarDates.defaultSlotMinutes,
    );
    final now = CalendarNow(time: fixedClock(), today: tuesday);
    for (final end in <int>[9 * 60, 18 * 60]) {
      final entries = <CalendarEntry<String>>[
        entryOf("busy", tuesday, 8 * 60, end),
      ];
      final memory = MemoryCalendarStore<String>(
        entries: entries,
        hours: office,
      );
      final controller = CalendarController(view: CalendarViewKind.month);
      final creates = <CalendarCreateRange>[];
      await tester.pumpWidget(
        app(
          CalendarView<String>(
            key: UniqueKey(),
            store: memory,
            controller: controller,
            clock: fixedClock,
            editable: true,
            onCreateRange: (details) async {
              creates.add(details.range);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(monthStripKey(tuesday)));
      await tester.pumpAndSettle();
      final slot = rules.createSlotOn(tuesday, now, entries: entries)!;
      expect(creates, <CalendarCreateRange>[
        CalendarCreateRange(start: slot.start, end: slot.end),
      ], reason: "an entry to $end");
      await tester.pumpWidget(const SizedBox());
      memory.dispose();
      controller.dispose();
    }
  });

  testWidgets("CV75 an editable Agenda hands each card its Edit and Delete, "
      "and marks no gap in the hours with a row", (tester) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", tuesday, 13 * 60, 14 * 60),
      ],
    );
    addTearDown(memory.dispose);
    final handed = <({bool edit, bool delete})>[];
    Widget card(
      BuildContext context,
      CalendarShownEntry<String> entry,
      CalendarCardDetails details,
    ) {
      handed.add((
        edit: details.onEdit != null,
        delete: details.onDelete != null,
      ));
      return const SizedBox(height: 56.0);
    }

    double cardExtent(CalendarShownEntry<String> entry) {
      return 56.0;
    }

    await tester.pumpWidget(
      app(
        CalendarView<String>(
          store: memory,
          clock: fixedClock,
          editable: true,
          cardBuilder: card,
          cardExtentOf: cardExtent,
          onCreateRange: (details) async {},
          onEditRequest: (entry) {},
          onDeleteRequest: (entry) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Setup sanity: Agenda shows Tuesday, the clock's day, and its card.
    expect(find.byKey(dayListHeaderKey(tuesday)), findsOneWidget);
    expect(handed, isNotEmpty);
    expect(handed.last, (edit: true, delete: true));
    expect(find.byKey(dayListGapKey(tuesday, 0)), findsNothing);
    expect(find.byKey(dayListGapKey(tuesday, 14 * 60)), findsNothing);
  });

  testWidgets("CV76 a new showsAgendaGapRows adds an editable Agenda's gap "
      "rows, and takes them away again", (tester) async {
    useTallView(tester);
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        entryOf("standup", tuesday, 13 * 60, 14 * 60),
      ],
    );
    addTearDown(memory.dispose);
    Widget calendar({required bool gaps}) {
      return app(
        CalendarView<String>(
          store: memory,
          clock: fixedClock,
          editable: true,
          showsAgendaGapRows: gaps,
          onCreateRange: (details) async {},
        ),
      );
    }

    final gap = find.byKey(dayListGapKey(tuesday, 0));
    await tester.pumpWidget(calendar(gaps: false));
    await tester.pumpAndSettle();
    // Setup sanity: Agenda shows Tuesday, the clock's day.
    expect(find.byKey(dayListHeaderKey(tuesday)), findsOneWidget);
    expect(gap, findsNothing);

    await tester.pumpWidget(calendar(gaps: true));
    await tester.pumpAndSettle();
    expect(gap, findsOneWidget);

    await tester.pumpWidget(calendar(gaps: false));
    await tester.pumpAndSettle();
    expect(gap, findsNothing);
  });
}
