/// An app's calendar screen that repeats an item, as an app builds it from
/// the package barrel: a create made weekly through the form, then an
/// occurrence moved on its own and every occurrence moved after it.
library;

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

const Color noteColor = Color(0xFF3F6FB5);

/// A note's fields: none, the payload the entry's.
final class _NoteFields extends CalendarEntryFormFields<String> {
  _NoteFields(super.session);

  @override
  String get payload {
    return session.entry.payload;
  }

  @override
  Map<Object, String> validate() {
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return const <Widget>[];
  }
}

final class _NoteDelegate extends CalendarEntryFormDelegate<String> {
  const _NoteDelegate();

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return _NoteFields(session);
  }
}

CalendarKitEntryStyle _styleOf(CalendarEntry<String> entry) {
  return const CalendarKitEntryStyle(edge: noteColor);
}

const CalendarKitEntryBuilders<String> _builders =
    CalendarKitEntryBuilders<String>(styleOf: _styleOf);

/// The block of the entry titled [title] on [date].
Finder blockOf(String title, DateTime date) {
  return find.byWidgetPredicate((widget) {
    if (widget is! CalendarKitEntryBlock<String>) {
      return false;
    }
    final entry = widget.entry.entry;
    return entry.title == title &&
        CalendarDates.dayNumber(entry.start) == CalendarDates.dayNumber(date);
  });
}

/// Holds a pointer at [at] past the long-press timeout, then lifts it.
Future<void> hold(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Drags the block [block] down by [by] with a long press, and lets the
/// choice it opens come in.
Future<void> dragDown(WidgetTester tester, Finder block, double by) async {
  final from = tester.getRect(block).center;
  final gesture = await tester.startGesture(from);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  for (var step = 1; step <= 4; step++) {
    await gesture.moveTo(from + Offset(0.0, by * step / 4));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("AP1 an app repeats an item weekly through the create form, "
      "moves one occurrence on its own, then moves every occurrence, which "
      "keeps the one moved on its own", (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 2000.0);
    addTearDown(tester.view.reset);
    // An entry on Monday from 08:00 to 09:00 marks the grid's first hour.
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "anchor",
          start: DateTime(2026, 12, 7, 8),
          end: DateTime(2026, 12, 7, 9),
          title: "Anchor",
          color: noteColor,
          payload: "Anchor",
        ),
      ],
    );
    addTearDown(store.dispose);
    final controller = CalendarWorkspaceController<String>(
      store: store,
      settings: CalendarSettings(
        hours: CalendarDayHours(8 * 60, 18 * 60),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        slotMinutes: 60,
        snapMinutes: 60,
      ),
      view: CalendarViewKind.week,
      selectedDay: DateTime(2026, 12, 7),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalendarWorkspace<String>(
            controller: controller,
            delegate: const _NoteDelegate(),
            draftPayloadOf: (range) {
              return "Note";
            },
            draftColor: noteColor,
            blockBuilder: _builders.block,
            chipBuilder: _builders.chip,
            cardBuilder: _builders.card,
            cardExtentOf: _builders.cardExtent,
            clock: () {
              return DateTime(2026, 12, 2, 12);
            },
            today: DateTime(2026, 12, 2),
            offersRepeat: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. A hold in the 09:00 step of Monday 2026-12-07 opens the create
    // form there.
    final anchor = tester.getRect(blockOf("Anchor", DateTime(2026, 12, 7)));
    final row = anchor.height;
    await hold(tester, Offset(anchor.center.dx, anchor.bottom + row / 2));
    expect(find.byType(CalendarEntryForm<String>), findsOneWidget);

    // 2. A weekly repeat on Monday, a title, and Save.
    await tapAndSettle(tester, find.text("Does not repeat"));
    await tapAndSettle(tester, find.text("Weekly on Monday"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(CalendarEntryForm<String>),
        matching: find.byType(TextField),
      ),
      "Standup",
    );
    await tapAndSettle(tester, find.widgetWithText(FilledButton, "Save"));
    expect(find.byType(CalendarEntryForm<String>), findsNothing);
    final series = store.series.single;
    expect(series.rule, isA<CalendarWeeklyRecurrence>());
    expect((series.rule as CalendarWeeklyRecurrence).weekdays.columns, <int>[
      0,
    ]);
    final id = series.id!;
    expect(
      store.storedEntry("$id@2026-12-07")!.start,
      DateTime(2026, 12, 7, 9),
    );
    expect(blockOf("Standup", DateTime(2026, 12, 7)), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip("Next week"));
    expect(blockOf("Standup", DateTime(2026, 12, 14)), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip("Next week"));
    expect(blockOf("Standup", DateTime(2026, 12, 21)), findsOneWidget);

    // 3. The occurrence of 2026-12-14 moved to 10:00, This item.
    await tapAndSettle(tester, find.byTooltip("Previous week"));
    await dragDown(tester, blockOf("Standup", DateTime(2026, 12, 14)), row);
    await tapAndSettle(tester, find.text("This item"));
    expect(
      store.storedEntry("$id@2026-12-14")!.start,
      DateTime(2026, 12, 14, 10),
    );
    expect(
      store.storedEntry("$id@2026-12-21")!.start,
      DateTime(2026, 12, 21, 9),
    );

    // 4. The occurrence of 2026-12-21 moved to 11:00, All items.
    await tapAndSettle(tester, find.byTooltip("Next week"));
    await dragDown(tester, blockOf("Standup", DateTime(2026, 12, 21)), row * 2);
    await tapAndSettle(tester, find.text("All items"));
    expect(
      store.storedEntry("$id@2026-12-07")!.start,
      DateTime(2026, 12, 7, 11),
    );
    expect(
      store.storedEntry("$id@2026-12-28")!.start,
      DateTime(2026, 12, 28, 11),
    );
    expect(
      store.storedEntry("$id@2026-12-14")!.start,
      DateTime(2026, 12, 14, 10),
    );
  });
}
