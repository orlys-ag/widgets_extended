/// The demo's screen: the kit's workspace in the demo's own Scaffold, with
/// the app bar and the add button around it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';
import 'package:workspace_calendar/src/calendar_item.dart';

import 'calendar_harness.dart';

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
}
