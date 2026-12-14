/// The workspace over a store holding a series: a move, a resize or an
/// Agenda delete of an occurrence asks which occurrences it reaches and
/// writes that scope through the store's series writes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart' show blockKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'series_harness.dart';
import 'workspace_harness.dart';

/// A warning of the test's own.
final class _Late extends CalendarScheduleWarning {
  const _Late();
}

/// The kit block of [id] on [day].
CalendarKitEntryBlock<String> blockOn(
  WidgetTester tester,
  String id,
  DateTime day,
) {
  return tester.widget<CalendarKitEntryBlock<String>>(
    find.descendant(
      of: find.byKey(blockKey(id, day)),
      matching: find.byType(CalendarKitEntryBlock<String>),
    ),
  );
}

/// Drags `standup`'s occurrence of 2026-12-14 to Tuesday 2026-12-15 at
/// 10:00, which opens the choice. It does not settle: the held block's
/// activity indicator runs while the choice is open.
Future<void> dragStandup(WidgetTester tester) {
  return dragBlock(
    tester,
    "standup@2026-12-14",
    DateTime(2026, 12, 14),
    DateTime(2026, 12, 15),
    10 * 60,
    settle: false,
  );
}

/// OF16's series: `standup` from 2026-12-14 on the second Monday of each
/// month.
final CalendarSeries<String> monthly = CalendarSeries<String>(
  id: "standup",
  start: DateTime(2026, 12, 14, 9),
  end: DateTime(2026, 12, 14, 10),
  rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 2),
  title: "Standup",
  color: standupColor,
  payload: "Note",
  resources: <CalendarResource>{stylistA},
);

/// A move of [shown] to 11:00 on its day, as the grid would request it.
CalendarMoveRequest<String> movedToEleven(
  CalendarEntry<String> shown, {
  List<CalendarScheduleWarning> warnings = const <CalendarScheduleWarning>[],
}) {
  final day = shown.start;
  return CalendarMoveRequest<String>(
    entry: shown,
    requested: shown.copyWith(
      start: DateTime(day.year, day.month, day.day, 11),
      end: DateTime(day.year, day.month, day.day, 12),
    ),
    kind: CalendarMoveKind.move,
    warnings: warnings,
  );
}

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

    await dragStandup(tester);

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
  });

  testWidgets("WS2 Cancel writes nothing and shows the occurrence at its "
      "stored time, and This item moves it alone", (tester) async {
    final store = suchAStore();
    final before = store.storedSeries("standup");
    await pumpSeriesWorkspace(tester, store);
    await dragStandup(tester);
    await tapAndSettle(tester, dialogButton("Cancel"));
    expect(store.calls, isEmpty);
    expect(store.storedSeries("standup"), before);
    final back = blockOn(tester, "standup@2026-12-14", DateTime(2026, 12, 14));
    expect(back.entry.entry.start, DateTime(2026, 12, 14, 9));
    expect(back.entry.pending, isFalse);

    await dragStandup(tester);
    await tapAndSettle(tester, dialogButton("This item"));
    expect(
      store.storedEntry("standup@2026-12-14")!.start,
      DateTime(2026, 12, 15, 10),
    );
    expect(
      store.storedEntry("standup@2026-12-21")!.start,
      DateTime(2026, 12, 21, 9),
    );
  });

  testWidgets("WS3 This and following items ends the series and starts a new "
      "one from the drop, whose block replaces the dropped one with none "
      "left pending, with the calendar's motion on and off", (tester) async {
    for (final still in <bool>[false, true]) {
      final store = suchAStore();
      await pumpSeriesWorkspace(
        tester,
        store,
        calendarTheme: still
            ? CalendarThemeData.builtIn.copyWith(motionDuration: Duration.zero)
            : null,
      );
      await dragStandup(tester);
      await tester.tap(dialogButton("This and following items"));
      if (still) {
        await tester.pump();
        await tester.pump();
      } else {
        await tester.pumpAndSettle();
      }
      expect(
        store.storedSeries("standup")!.ending,
        CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
      );
      final next = store.series.singleWhere((series) {
        return series.id != "standup";
      });
      expect(next.firstDate, DateTime(2026, 12, 15));
      expect(next.startMinute, 10 * 60);
      final rule = next.rule as CalendarWeeklyRecurrence;
      expect(rule.weekdays.columns, <int>[1]);
      final day = DateTime(2026, 12, 15);
      expect(
        find.byKey(blockKey("standup@2026-12-14", day)),
        findsNothing,
        reason: "$still",
      );
      final moved = blockOn(tester, "${next.id}@2026-12-15", day);
      expect(moved.entry.pending, isFalse, reason: "$still");
      expect(moved.entry.entry.start, DateTime(2026, 12, 15, 10));
      expect(
        tester
            .widgetList<CalendarKitEntryBlock<String>>(
              find.byType(CalendarKitEntryBlock<String>),
            )
            .where((block) {
              return block.entry.pending;
            }),
        isEmpty,
        reason: "$still",
      );
    }
  });

  testWidgets("WS4 All items moves every occurrence to the drop's weekday "
      "and time, and a resize under All items gives every occurrence the "
      "new end", (tester) async {
    final store = suchAStore();
    await pumpSeriesWorkspace(tester, store);
    await dragStandup(tester);
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.storedSeries("standup")!.rule, standup.rule.shiftedBy(1));
    for (final date in <DateTime>[
      DateTime(2026, 12, 8),
      DateTime(2026, 12, 15),
      DateTime(2026, 12, 22),
    ]) {
      final entry = store.storedEntry("standup@${CalendarDates.isoDate(date)}");
      expect(entry, isNotNull, reason: "$date");
      expect(entry!.start, DateTime(date.year, date.month, date.day, 10));
    }

    final resized = suchAStore();
    await pumpSeriesWorkspace(tester, resized);
    final shown = resized.storedEntry("standup@2026-12-14")!;
    calendarOf(tester).onMoveRequest!(
      CalendarMoveRequest<String>(
        entry: shown,
        requested: shown.copyWith(end: DateTime(2026, 12, 14, 10, 30)),
        kind: CalendarMoveKind.resize,
      ),
    );
    await tester.pumpAndSettle();
    await tapAndSettle(tester, dialogButton("All items"));
    for (final date in <String>["2026-12-07", "2026-12-14", "2026-12-21"]) {
      final entry = resized.storedEntry("standup@$date")!;
      expect(entry.end.hour, 10, reason: date);
      expect(entry.end.minute, 30, reason: date);
    }
  });

  testWidgets("WS5 a plain entry's drag asks nothing and is written by "
      "requestMove, and a monthly weekday series' drag to the next day "
      "offers This item alone", (tester) async {
    final store = suchAStore(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 16, 9),
          end: DateTime(2026, 12, 16, 10),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
        ),
      ],
    );
    await pumpSeriesWorkspace(tester, store);
    await dragBlock(
      tester,
      "cut",
      DateTime(2026, 12, 16),
      DateTime(2026, 12, 17),
      10 * 60,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.calls, <String>["requestMove"]);
    expect(store.storedEntry("cut")!.start, DateTime(2026, 12, 17, 10));

    final monthlyStore = RecordingSeriesStore(
      series: <CalendarSeries<String>>[monthly],
    );
    await pumpSeriesWorkspace(tester, monthlyStore);
    await dragStandup(tester);
    expect(dialogButton("This item"), findsOneWidget);
    expect(dialogButton("This and following items"), findsNothing);
    expect(dialogButton("All items"), findsNothing);
  });

  testWidgets("WS6 onMoveWarnings receives the move's own request after a "
      "scoped write", (tester) async {
    final store = suchAStore();
    final warned = <CalendarMoveRequest<String>>[];
    await pumpSeriesWorkspace(tester, store, onMoveWarnings: warned.add);
    final request = movedToEleven(
      store.storedEntry("standup@2026-12-14")!,
      warnings: const <CalendarScheduleWarning>[_Late()],
    );
    calendarOf(tester).onMoveRequest!(request);
    await tester.pumpAndSettle();
    expect(warned, isEmpty);
    await tapAndSettle(tester, dialogButton("This item"));
    expect(store.calls, <String>["updateOccurrences"]);
    expect(warned, hasLength(1));
    expect(warned.single, same(request));
  });

  testWidgets("WS7 an Agenda card's Delete of an occurrence asks which "
      "occurrences it reaches, deletes those, and deletes nothing where the "
      "series is gone once one is picked", (tester) async {
    Future<void> openDelete(String id) async {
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

    Future<RecordingSeriesStore> deleteWith(String label) async {
      final store = suchAStore();
      await pumpSeriesWorkspace(tester, store, view: CalendarViewKind.agenda);
      await openDelete("standup@2026-12-14");
      expect(find.text("Delete repeating item"), findsOneWidget);
      expect(find.text("Delete item?"), findsNothing);
      await tapAndSettle(tester, dialogButton(label));
      return store;
    }

    var store = await deleteWith("This item");
    expect(
      store.storedSeries("standup")!.cancelled,
      contains(DateTime(2026, 12, 14)),
    );
    store = await deleteWith("This and following items");
    expect(store.storedEntry("standup@2026-12-07"), isNotNull);
    expect(store.storedEntry("standup@2026-12-21"), isNull);
    store = await deleteWith("All items");
    expect(store.storedSeries("standup"), isNull);
    store = await deleteWith("Cancel");
    expect(store.calls, isEmpty);

    store = suchAStore();
    await pumpSeriesWorkspace(tester, store, view: CalendarViewKind.agenda);
    await openDelete("standup@2026-12-14");
    store.series = const <CalendarSeries<String>>[];
    await tester.pump();
    await tapAndSettle(tester, dialogButton("This item"));
    expect(store.calls, isNot(contains("deleteOccurrences")));
    expect(snackBarText("The item couldn't be deleted."), findsOneWidget);

    final plain = suchAStore(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 14, 11),
          end: DateTime(2026, 12, 14, 12),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
        ),
      ],
    );
    await pumpSeriesWorkspace(tester, plain, view: CalendarViewKind.agenda);
    await openDelete("cut");
    expect(find.text("Delete item?"), findsOneWidget);
    expect(find.text("Delete repeating item"), findsNothing);
  });

  testWidgets("WS8 a scoped move the store refuses at another occurrence "
      "says so in the refusal's words and leaves every occurrence at its "
      "stored time", (tester) async {
    final store = suchAStore(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 21, 11),
          end: DateTime(2026, 12, 21, 12),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
          resources: <CalendarResource>{stylistA},
        ),
      ],
    );
    await pumpSeriesWorkspace(
      tester,
      store,
      editPolicyOf: (settings) {
        return const NoResourceOverlapsPolicy<String, Stylist>();
      },
    );
    await dragBlock(
      tester,
      "standup@2026-12-14",
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 14),
      11 * 60,
      settle: false,
    );
    await tapAndSettle(tester, dialogButton("All items"));
    expect(
      snackBarText("On Monday, December 21, 2026: Overlaps Cut."),
      findsOneWidget,
    );
    for (final date in <String>["2026-12-07", "2026-12-14", "2026-12-21"]) {
      expect(store.storedEntry("standup@$date")!.start.hour, 9, reason: date);
    }
    expect(
      blockOn(
        tester,
        "standup@2026-12-14",
        DateTime(2026, 12, 14),
      ).entry.entry.start,
      DateTime(2026, 12, 14, 9),
    );
  });

  testWidgets("WS9 a scope tapped once the workspace shows another "
      "controller or has left the tree writes nothing", (tester) async {
    for (final leaves in <bool>[false, true]) {
      final store = suchAStore();
      await pumpSeriesWorkspace(tester, store);
      await dragStandup(tester);
      // Not pumpWorkspace, which settles: an indicator of the held block
      // may run while the choice is open.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: leaves
                ? const SizedBox.shrink()
                : CalendarWorkspace<String>(
                    controller: controllerOf(store),
                    delegate: const NoteDelegate(),
                    draftPayloadOf: draftPayloadOf,
                    draftColor: draftColor,
                    clock: wednesdayNoonTime,
                  ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(dialogButton("All items"), findsOneWidget);
      await tapAndSettle(tester, dialogButton("All items"));
      expect(store.calls, isEmpty, reason: "$leaves");
    }
  });

  testWidgets("WS10 a scope the store no longer writes as asked once it is "
      "picked writes nothing and says the item was not saved", (tester) async {
    final store = suchAStore();
    await pumpSeriesWorkspace(tester, store);
    await dragStandup(tester);
    store.series = <CalendarSeries<String>>[monthly];
    await tester.pump();
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.calls, isNot(contains("updateOccurrences")));
    expect(snackBarText("The item couldn't be saved."), findsOneWidget);
    expect(
      blockOn(
        tester,
        "standup@2026-12-14",
        DateTime(2026, 12, 14),
      ).entry.entry.start,
      DateTime(2026, 12, 14, 9),
    );
  });

  testWidgets("WS11 a scoped move keeps what the store took of the "
      "occurrence's other fields while its choice was open", (tester) async {
    final store = suchAStore();
    await pumpSeriesWorkspace(tester, store);
    await dragStandup(tester);
    store.series = <CalendarSeries<String>>[
      standup.copyWith(title: "Daily standup"),
    ];
    await tester.pump();
    await tapAndSettle(tester, dialogButton("All items"));
    for (final date in <String>["2026-12-08", "2026-12-15", "2026-12-22"]) {
      final entry = store.storedEntry("standup@$date")!;
      expect(entry.start.hour, 10, reason: date);
      expect(entry.title, "Daily standup", reason: date);
    }
  });

  testWidgets("the workspace's scope choices run the kit theme's dialog "
      "motion, at once where the platform asks for no animations", (
    tester,
  ) async {
    const dialog = AnimationStyle(
      duration: Duration(milliseconds: 900),
      curve: Curves.linear,
    );
    final theme = CalendarKitThemeData.builtIn.copyWith(dialogMotion: dialog);
    for (final still in <bool>[false, true]) {
      if (still) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      for (final deletes in <bool>[false, true]) {
        final store = suchAStore();
        await pumpSeriesWorkspace(
          tester,
          store,
          view: deletes ? CalendarViewKind.agenda : CalendarViewKind.week,
          kitTheme: theme,
        );
        if (deletes) {
          await tester.tap(cardMenuOf("standup@2026-12-14"));
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byWidgetPredicate((widget) {
                return widget is PopupMenuItem;
              }),
              matching: find.text("Delete"),
            ),
          );
        } else {
          calendarOf(tester).onMoveRequest!(
            movedToEleven(store.storedEntry("standup@2026-12-14")!),
          );
        }
        await tester.pump();
        final route = ModalRoute.of(tester.element(find.byType(AlertDialog)))!;
        expect(
          route.transitionDuration,
          still ? Duration.zero : dialog.duration,
          reason: "$still $deletes",
        );
        await tester.pump(const Duration(milliseconds: 450));
        if (still) {
          expect(route.animation!.value, 1.0);
        } else {
          expect(route.animation!.value, greaterThan(0.0));
          expect(route.animation!.value, lessThan(1.0));
        }
        await tester.pumpAndSettle();
        await tapAndSettle(tester, dialogButton("Cancel"));
      }
    }
  });

  testWidgets("WS12 an Agenda Delete of an occurrence of a series the "
      "history lock closes whole offers This item alone", (tester) async {
    // Mondays from 2026-11-23 ending after two dates, both before the
    // workspace's today, its 2026-11-30 occurrence moved on its own to
    // 2026-12-15, where the Agenda shows it.
    final store = RecordingSeriesStore(
      series: <CalendarSeries<String>>[
        CalendarSeries<String>(
          id: "standup",
          start: DateTime(2026, 11, 23, 9),
          end: DateTime(2026, 11, 23, 10),
          rule: CalendarWeeklyRecurrence(weekdays: mondays),
          ending: CalendarRecurrenceEnd.afterCount(2),
          title: "Standup",
          color: standupColor,
          payload: "Note",
          resources: <CalendarResource>{stylistA},
        ),
      ],
    );
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: store
            .storedEntry("standup@2026-11-30")!
            .copyWith(
              start: DateTime(2026, 12, 15, 10),
              end: DateTime(2026, 12, 15, 11),
            ),
        scope: CalendarEditScope.thisOccurrence,
      ),
      CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: const UnrestrictedEditPolicy<String>(),
          hours: store.hours,
          slotMinutes: 15,
        ),
        now: wednesdayNoon(),
      ),
    );
    await pumpSeriesWorkspace(
      tester,
      store,
      view: CalendarViewKind.agenda,
      editPolicyOf: (settings) {
        return const HistoryLockPolicy<String>();
      },
    );
    await openAgendaDelete(tester, "standup@2026-11-30");
    expect(dialogButton("This item"), findsOneWidget);
    expect(dialogButton("This and following items"), findsNothing);
    expect(dialogButton("All items"), findsNothing);
  });

  testWidgets("WS13 a scope the history lock closes while the move's choice "
      "is open writes nothing and says the item was not saved", (tester) async {
    // Mondays from 2026-12-07 ending after two dates: once the clock passes
    // 09:00 on 2026-12-14, the lock to the current minute has started the
    // last of them and leaves no date of the series open.
    var time = DateTime(2026, 12, 14, 8, 58);
    final store = RecordingSeriesStore(
      series: <CalendarSeries<String>>[
        standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(2)),
      ],
    );
    await pumpSeriesWorkspace(
      tester,
      store,
      clock: () {
        return time;
      },
      today: DateTime(2026, 12, 14),
      editPolicyOf: (settings) {
        return const HistoryLockPolicy<String>(lockEarlierToday: true);
      },
    );
    await dragStandup(tester);
    await tester.pump(const Duration(seconds: 1));
    // Setup sanity: before the clock moves, the choice offers All items.
    expect(dialogButton("All items"), findsOneWidget);
    time = DateTime(2026, 12, 14, 9, 1);
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.calls, isNot(contains("updateOccurrences")));
    expect(snackBarText("The item couldn't be saved."), findsOneWidget);
  });
}
