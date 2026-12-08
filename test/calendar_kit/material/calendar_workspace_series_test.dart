/// The workspace over a store holding a series: a move, a resize or an
/// Agenda delete of an occurrence asks which occurrences it reaches and
/// writes that scope through the store's series writes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart'
    show blockKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'series_harness.dart';

void main() {
  testWidgets("WS1 a drag in Week of an occurrence to another day opens the "
      "choice offering the three scopes, the grid showing the occurrence "
      "pending at the requested times meanwhile", (tester) async {
    final store = suchAStore();
    await pumpSeriesWorkspace(tester, store);
    // Setup sanity: the occurrence of 2026-12-14 shows on its day.
    expect(
      find.byKey(blockKey("standup@2026-12-14", DateTime(2026, 12, 14))),
      findsOneWidget,
    );

    await dragBlock(
      tester,
      "standup@2026-12-14",
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 15),
      10 * 60,
    );

    expect(find.text("This item"), findsOneWidget);
    expect(find.text("This and following items"), findsOneWidget);
    expect(find.text("All items"), findsOneWidget);
    final held = find.byKey(
      blockKey("standup@2026-12-14", DateTime(2026, 12, 15)),
    );
    expect(held, findsOneWidget);
    final block = tester.widget<CalendarKitEntryBlock<String>>(
      find.descendant(
        of: held,
        matching: find.byType(CalendarKitEntryBlock<String>),
      ),
    );
    expect(block.entry.pending, isTrue);
    expect(block.entry.entry.start, DateTime(2026, 12, 15, 10));
    expect(
      store.storedEntry("standup@2026-12-14")!.start,
      DateTime(2026, 12, 14, 9),
    );
    expect(store.calls, isEmpty);
  }, skip: true);
}
