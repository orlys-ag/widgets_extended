/// The demo's screen: the kit's workspace in the demo's own Scaffold, with
/// the app bar and the add button around it; the settings it opens on where
/// it is given none; and the create flow its add button opens.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show allowsOverlapsKey;
import 'package:widgets_extended/widgets_extended.dart';
import 'package:workspace_calendar/src/calendar_item.dart';
import 'package:workspace_calendar/src/calendar_schema.dart';
import 'package:workspace_calendar/src/mock_calendar_api.dart';
import 'package:workspace_calendar/workspace_calendar.dart';

import 'calendar_harness.dart';

/// 09:00 on [today]: the time WD3's create reads, so the add button's create
/// finds a slot left on today whatever time of day the test runs at.
DateTime nineOnToday() {
  return DateTime(today.year, today.month, today.day, 9);
}

void main() {
  testWidgets("WD1 the screen is one kit workspace below the demo's one "
      "Scaffold, its app bar and add button outside the workspace and the "
      "calendar inside it", (tester) async {
    await pumpCalendar(tester);
    final workspace = find.byType(CalendarWorkspace<ItemPayload>);
    expect(workspace, findsOneWidget);
    final scaffold = find.byType(Scaffold);
    expect(scaffold, findsOneWidget);
    expect(find.descendant(of: scaffold, matching: workspace), findsOneWidget);
    for (final outside in <Finder>[
      find.byType(AppBar),
      find.byType(FloatingActionButton),
    ]) {
      expect(find.descendant(of: workspace, matching: outside), findsNothing);
      expect(outside, findsOneWidget);
    }
    expect(
      find.descendant(
        of: workspace,
        matching: find.byType(CalendarView<ItemPayload>),
      ),
      findsOneWidget,
    );
  });

  testWidgets("WD2 a screen given no settings lets items overlap: its "
      "calendar's edit policy allows overlaps, the mock API stores them, "
      "and the settings sheet's overlap switch is on", (tester) async {
    final api = MockCalendarApi.seeded(today, latency: harnessLatency);
    // Setup sanity: the mock refuses overlaps until the screen says so.
    expect(api.allowsOverlaps, isFalse);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: WorkspaceCalendarExample(today: today, api: api),
      ),
    );
    await tester.pump(api.latency);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CalendarView<ItemPayload>>(
            find.byType(CalendarView<ItemPayload>),
          )
          .editPolicy!
          .allowsOverlaps,
      isTrue,
    );
    expect(api.allowsOverlaps, isTrue);
    await openSettings(tester);
    final overlaps = find.byKey(allowsOverlapsKey);
    await tester.ensureVisible(overlaps);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(overlaps).value, isTrue);
  });

  testWidgets("WD3 the add button opens the type picker, whose tap on a "
      "type grows the sheet into the form for a new item of that type", (
    tester,
  ) async {
    await pumpCalendar(tester, clock: nineOnToday);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(typePickerFinder(), findsOneWidget);
    expect(saveFinder(), findsNothing);
    for (final type in CalendarItemType.values) {
      expect(
        find.descendant(
          of: typePickerFinder(),
          matching: find.text(type.label),
        ),
        findsOneWidget,
        reason: type.label,
      );
    }
    await pickType(tester, "Request");
    expect(typePickerFinder(), findsNothing);
    expect(find.text("New Request"), findsOneWidget);
    expect(dropdownFinder("Kind"), findsOneWidget);
    expect(saveFinder(), findsOneWidget);
  });
}
