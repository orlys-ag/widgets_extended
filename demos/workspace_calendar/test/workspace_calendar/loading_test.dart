/// What the calendar shows while the range it shows is read: the list's
/// progress indicator and error, the days the store shows items on
/// meanwhile, and the week grid's overlay.
library;

import 'package:workspace_calendar/src/calendar_api.dart';
import 'package:workspace_calendar/src/calendar_item.dart';
import 'package:workspace_calendar/src/mock_calendar_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/views/day_cell.dart';
import 'package:widgets_extended/calendar/views/day_list.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/calendar/views/week_strip.dart';
import 'package:widgets_extended/widgets_extended.dart'
    show CalendarActivityIndicator;

import 'calendar_harness.dart';

const Duration latency = Duration(seconds: 1);
const Duration oneFrame = Duration(milliseconds: 16);

/// The loading row of May 21, the day a step to May from April 21
/// selects.
final Finder loading = find.byKey(dayListLoadingKey(DateTime(2026, 5, 21)));

Finder dayFinder(DateTime day) {
  return find.byKey(dayCellKey(day));
}

Finder gridFinder() {
  return find.byKey(const ValueKey<String>("calendar-grid"));
}

double rowHeight(WidgetTester tester) {
  return tester.getSize(find.byType(DayCell).first).height;
}

bool hasItems(WidgetTester tester, DateTime day) {
  return dayHasItems(tester, day);
}

/// The week grid's overlay: what covers the grid while its week is not
/// ready.
Finder overlayShowing(Finder content) {
  return find.descendant(
    of: find.byType(TimedGrid<ItemPayload>),
    matching: content,
  );
}

/// Pumps 400 ms of frames, in which the list scrolls to a newly
/// selected day.
Future<void> revealFrames(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

int listCalls(MockCalendarApi api) {
  return api.requests.where((request) {
    return request.method == CalendarMethod.list;
  }).length;
}

void main() {
  testWidgets("F1 reads cover the visible range", (tester) async {
    final api = await pumpCalendar(
      tester,
      api: MockCalendarApi.seeded(today, latency: latency),
      readAhead: 0,
    );

    await selectNextMonth(tester);
    await revealFrames(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(loading, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(loading, findsNothing);
    expect(
      find.descendant(
        of: find.byKey(entryCardKey(releasePlanningId)),
        matching: find.text("Release planning"),
      ),
      findsOneWidget,
    );

    // A failed read shows its error and Retry in each day it left
    // unread, and the month still folds and unfolds.
    api.failurePolicy = (request) {
      return request.method == CalendarMethod.list ? "Reading failed." : null;
    };
    await selectNextMonth(tester);
    await tester.pump();
    await tester.pump(latency);
    await tester.pumpAndSettle();
    final failed = find.byKey(dayListFailedKey(DateTime(2026, 6, 21)));
    final retry = find.descendant(
      of: failed,
      matching: find.widgetWithText(TextButton, "Retry"),
    );
    expect(
      find.descendant(of: failed, matching: find.text("Reading failed.")),
      findsOneWidget,
    );
    expect(retry, findsOneWidget);
    final row = rowHeight(tester);
    await tester.drag(
      find.byType(DayList<ItemPayload>),
      const Offset(0.0, -120.0),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(gridFinder()).height, row);
    await tester.drag(
      find.byType(WeekStrip<ItemPayload>),
      const Offset(0.0, 120.0),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(gridFinder()).height, 5 * row);
    expect(
      tester.getRect(dayFinder(DateTime(2026, 6, 1))).topLeft,
      tester.getRect(gridFinder()).topLeft,
    );
    await tester.tap(dayFinder(DateTime(2026, 6, 21)));
    await tester.pumpAndSettle();

    api.failurePolicy = null;
    final reads = listCalls(api);
    await tester.tap(retry);
    await tester.pump();
    expect(listCalls(api), reads + 1);
    await tester.pump(latency);
    await tester.pumpAndSettle();
    expect(find.text("Sunday, June 21"), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(dayListHeaderKey(DateTime(2026, 6, 21))),
        matching: find.text("No items"),
      ),
      findsOneWidget,
    );
    await tester.tap(dayFinder(DateTime(2026, 6, 4)));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(entryCardKey(designSystemSyncId)),
        matching: find.text("Design system sync"),
      ),
      findsOneWidget,
    );

    // Months and weeks already read send nothing.
    final requests = api.requests.length;
    await tester.tap(find.byTooltip("Previous month"));
    await tester.pumpAndSettle();
    expect(find.text("May 2026"), findsOneWidget);
    await tester.tap(find.byTooltip("Previous month"));
    await tester.pumpAndSettle();
    expect(find.text("Apr 2026"), findsOneWidget);
    await tester.tap(dayFinder(today));
    await tester.pumpAndSettle();
    await pickMode(tester, "Week");
    expect(find.byKey(dayHeaderKey(monday)), findsOneWidget);
    expect(api.requests, hasLength(requests));
  });

  testWidgets("F2 the days the store shows items on while the shown range "
      "loads", (tester) async {
    final api = MockCalendarApi.seeded(today, latency: latency);
    await createBeforePump(
      tester,
      api,
      taskJson("Planning", DateTime(2026, 5, 2), 600, 660),
    );
    await pumpCalendar(tester, api: api);

    await selectNextMonth(tester);
    await revealFrames(tester);
    expect(loading, findsOneWidget);
    // Read with April's grid, which ends on May 3, before May showed.
    expect(hasItems(tester, DateTime(2026, 5, 2)), isTrue);
    // Read with May, which the shown range waits on.
    expect(hasItems(tester, DateTime(2026, 5, 21)), isFalse);
    await tester.pump(latency);
    await tester.pumpAndSettle();
    expect(hasItems(tester, DateTime(2026, 5, 2)), isTrue);
    expect(hasItems(tester, DateTime(2026, 5, 21)), isTrue);
    // The list's read of the unread weeks of the days it mounts is still
    // in flight here.
    await tester.pump(latency);
  });

  testWidgets("F3 an unread week shows the overlay", (tester) async {
    await pumpCalendar(
      tester,
      api: MockCalendarApi.seeded(today, latency: latency),
    );
    await pickMode(tester, "Week");
    await tester.tap(find.byTooltip("Next week"));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip("Next week"));
    await tester.pump();
    await tester.pump(oneFrame);
    expect(
      overlayShowing(find.byType(CalendarActivityIndicator)),
      findsOneWidget,
    );
    await tester.tapAt(cellRect(tester, rowOf(14 * 60), colOf(2)).center);
    await tester.pump();
    await tester.pump(oneFrame);
    expect(find.text("New item"), findsNothing);

    // One frame after the read's answer the overlay is gone and the week's
    // blocks show at full width.
    await tester.pump(latency);
    await tester.pump(oneFrame);
    expect(
      overlayShowing(find.byType(CalendarActivityIndicator)),
      findsNothing,
    );
    expect(blockFinder(teamOffsiteId), findsOneWidget);
    final widths = <String, double>{};
    for (final element in find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith("block-");
    }).evaluate()) {
      final key = element.widget.key! as ValueKey<String>;
      widths[key.value] = tester.getSize(find.byKey(key)).width;
    }
    expect(
      widths.keys.where((key) {
        return key.startsWith("block-$teamOffsiteId@");
      }),
      hasLength(1),
    );
    await tester.pump(
      gridAnimationStyle(tester).effectiveItemEnterExit.duration,
    );
    for (final entry in widths.entries) {
      expect(
        tester.getSize(find.byKey(ValueKey<String>(entry.key))).width,
        entry.value,
        reason: entry.key,
      );
    }
    await tester.pumpAndSettle();
  });

  testWidgets("F3 a failed read of an unread week shows its error and Retry "
      "in the overlay", (tester) async {
    final api = await pumpCalendar(
      tester,
      api: MockCalendarApi.seeded(today, latency: latency),
    );
    await pickMode(tester, "Week");
    api.failurePolicy = (request) {
      return request.method == CalendarMethod.list ? "Reading failed." : null;
    };
    await tester.tap(find.byTooltip("Next week"));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip("Next week"));
    await tester.pump();
    await tester.pump(latency);
    await tester.pumpAndSettle();
    expect(overlayShowing(find.text("Reading failed.")), findsOneWidget);
    final retry = overlayShowing(find.widgetWithText(TextButton, "Retry"));
    expect(retry, findsOneWidget);

    api.failurePolicy = null;
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(latency);
    await tester.pumpAndSettle();
    expect(overlayShowing(find.text("Reading failed.")), findsNothing);
    expect(blockFinder(teamOffsiteId), findsOneWidget);
  });

  testWidgets("F4 a day past the shown month whose read failed says its "
      "read's error, while the shown month is ready", (tester) async {
    final api = await pumpCalendar(
      tester,
      api: MockCalendarApi.seeded(today, latency: latency),
      readAhead: 0,
    );
    api.failurePolicy = (request) {
      return request.method == CalendarMethod.list ? "Reading failed." : null;
    };
    // May 4 is the first day past April's month grid.
    final may4 = DateTime(2026, 5, 4);
    List<CalendarRequest> lists() {
      return <CalendarRequest>[
        for (final request in api.requests)
          if (request.method == CalendarMethod.list) request,
      ];
    }

    bool listedMay4() {
      return lists().any((request) {
        return request.first == may4;
      });
    }

    for (var drag = 0; drag < 100 && !listedMay4(); drag++) {
      await tester.drag(
        find.byType(DayList<ItemPayload>),
        const Offset(0.0, -80.0),
      );
      await tester.pump();
    }
    expect(listedMay4(), isTrue);
    await tester.pump(latency);
    await tester.pump();
    final failed = find.byKey(dayListFailedKey(may4));
    for (var drag = 0; drag < 100 && failed.evaluate().isEmpty; drag++) {
      await tester.drag(
        find.byType(DayList<ItemPayload>),
        const Offset(0.0, -40.0),
      );
      await tester.pump();
    }
    expect(failed, findsOneWidget);

    // Each read covered April's grid or May 4's week, so the list's top
    // day stayed in April and the shown range ready.
    for (final request in lists()) {
      expect(
        (request.first, request.last),
        anyOf(
          (DateTime(2026, 3, 30), DateTime(2026, 5, 3)),
          (may4, DateTime(2026, 5, 10)),
        ),
      );
    }
    expect(
      find.descendant(of: failed, matching: find.text("Reading failed.")),
      findsOneWidget,
    );
    expect(find.text("This day could not be read."), findsNothing);
    await tester.pump(latency);
    await tester.pumpAndSettle();
  });

  testWidgets("F5 a loading day row shows the calendar's progress "
      "indicator, 16 square with a 2 px stroke", (tester) async {
    await pumpCalendar(
      tester,
      api: MockCalendarApi.seeded(today, latency: latency),
      readAhead: 0,
    );
    await selectNextMonth(tester);
    await revealFrames(tester);
    // Setup sanity: May 21's row is loading.
    expect(loading, findsOneWidget);
    final spinner = find.descendant(
      of: loading,
      matching: find.byType(CalendarActivityIndicator),
    );
    expect(spinner, findsOneWidget);
    final indicator = tester.widget<CalendarActivityIndicator>(spinner);
    expect(indicator.size, 16.0);
    expect(indicator.strokeWidth, 2.0);
    // May's read, and then the read of June 1 to 7, the rest of May's
    // grid, which starts once May's lands.
    for (var read = 0; read < 2; read++) {
      await tester.pump(latency);
      await tester.pumpAndSettle();
    }
  });
}
