/// What the kit offers for an occurrence of a series: where its repeat
/// field takes input and which scopes its Save, its Delete and a Week drag
/// offer, each as the store writes it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/views/timed_grid.dart' show blockKey;
import 'package:widgets_extended/calendar_kit/foundation/calendar_kit_series_writes.dart'
    show calendarKitSeriesRulesOf;
import 'package:widgets_extended/calendar_kit/material/calendar_repeat_field.dart'
    show repeatMenuKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'series_harness.dart';
import 'workspace_harness.dart';

/// An opener of the edit form of [id] over [store], offering a repeat,
/// under [policy], its clock [now], its series writes checked over
/// [seriesHorizonDays].
Future<CalendarEntry<String>?> Function(BuildContext context) repeatEditOf(
  CalendarStore<String> store,
  String id, {
  CalendarEditPolicy<String>? policy,
  ValueGetter<CalendarNow> now = wednesdayNoon,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
}) {
  return (context) {
    return showCalendarEntryEditForm<String>(
      context,
      store: store,
      id: id,
      delegate: const NoteDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      offersRepeat: true,
      policy: policy,
      now: now,
      seriesHorizonDays: seriesHorizonDays,
    );
  };
}

/// The rules a kit write on [store] is checked under: [policy] at
/// [wednesdayNoon].
CalendarSeriesRules<String> rulesOf(
  CalendarStore<String> store, {
  CalendarEditPolicy<String>? policy,
}) {
  return calendarKitSeriesRulesOf(
    store,
    editRules: CalendarEditRules<String>(
      policy: policy ?? UnrestrictedEditPolicy<String>(),
      hours: store.hours,
      slotMinutes: CalendarDates.defaultSlotMinutes,
    ),
    now: wednesdayNoon(),
    horizonDays: CalendarSeriesRules.defaultHorizonDays,
  );
}

/// The repeat field's weekday segment worded [abbreviation].
Finder weekdaySegment(String abbreviation) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is SegmentedButton<int>;
    }),
    matching: find.text(abbreviation),
  );
}

/// The repeat field's menu item worded [label].
Finder menuItem(String label) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is PopupMenuItem;
    }),
    matching: find.text(label),
  );
}

/// The weekly rule on the weekday [columns].
CalendarWeeklyRecurrence weeklyOn(List<int> columns) {
  return CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(columns));
}

/// Expects [rule] weekly on the weekday [columns].
void expectWeekly(CalendarRecurrenceRule rule, List<int> columns) {
  expect(rule, isA<CalendarWeeklyRecurrence>());
  final weekly = rule as CalendarWeeklyRecurrence;
  expect(weekly.weekdays.columns.toSet(), columns.toSet());
}

/// The series [store] holds other than `standup`.
CalendarSeries<String> newSeriesIn(MemoryCalendarStore<String> store) {
  return store.series.singleWhere((series) {
    return series.id != "standup";
  });
}

/// What [write] fails with, or null where it completes.
Future<Object?> failureOf(Future<Object?> write) async {
  try {
    await write;
  } on Object catch (error) {
    return error;
  }
  return null;
}

/// Expects [failure] a [CalendarSeriesRefusedException] holding
/// [CalendarScheduleLocked].
void expectLockedWhole(Object? failure) {
  expect(failure, isA<CalendarSeriesRefusedException>());
  final refused = (failure! as CalendarSeriesRefusedException).refused;
  expect(refused.single.problems.single, isA<CalendarScheduleLocked>());
}

/// R6's store: `standup` on Mondays from 2026-11-23 ending after two dates,
/// its 2026-11-30 occurrence moved on its own to 10:00 to 11:00 on
/// 2026-12-15.
Future<RecordingSeriesStore> lockedWholeStore() async {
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
  final shown = store.storedEntry("standup@2026-11-30")!;
  await store.updateOccurrences(
    CalendarOccurrenceEdit<String>(
      entry: shown.copyWith(
        start: DateTime(2026, 12, 15, 10),
        end: DateTime(2026, 12, 15, 11),
      ),
      scope: CalendarEditScope.thisOccurrence,
    ),
    rulesOf(store),
  );
  store.calls.clear();
  return store;
}

/// Expects the store to refuse an edit and a delete of
/// "standup@2026-11-30" under [CalendarEditScope.all] as locked whole
/// under [policy].
Future<void> expectStoreLocksWhole(
  RecordingSeriesStore store,
  CalendarEditPolicy<String> policy,
) async {
  final shown = store.storedEntry("standup@2026-11-30")!;
  expect(shown.start, DateTime(2026, 12, 15, 10));
  expectLockedWhole(
    await failureOf(
      store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown.copyWith(title: "Sync"),
          scope: CalendarEditScope.all,
        ),
        rulesOf(store, policy: policy),
      ),
    ),
  );
  expectLockedWhole(
    await failureOf(
      store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-11-30",
          scope: CalendarEditScope.all,
        ),
        rulesOf(store, policy: policy),
      ),
    ),
  );
  store.calls.clear();
}

/// An opener that pushes a page holding the form of "standup@2026-12-14",
/// as [stores] first holds it, over the store [stores] holds, built again
/// each time [stores] changes, with [delegate], at [wednesdayNoon].
Future<CalendarEntry<String>?> Function(BuildContext context)
storeSwappingFormOf(
  ValueNotifier<CalendarStore<String>> stores, {
  CalendarEntryFormDelegate<String> delegate = const NoteDelegate(),
}) {
  final entry = stores.value.storedEntry("standup@2026-12-14")!;
  return (context) {
    return Navigator.of(context).push<CalendarEntry<String>>(
      MaterialPageRoute<CalendarEntry<String>>(
        builder: (context) {
          return Scaffold(
            body: ValueListenableBuilder<CalendarStore<String>>(
              valueListenable: stores,
              builder: (context, store, child) {
                return CalendarEntryForm<String>(
                  store: store,
                  entry: entry,
                  delegate: delegate,
                  hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                  now: wednesdayNoon,
                );
              },
            ),
          );
        },
      ),
    );
  };
}

/// The plain local dates of the occurrences [store] shows from 2026-12-14
/// to 2027-01-31, in order.
List<DateTime> occurrenceDatesFromDecember14(CalendarStore<String> store) {
  return <DateTime>[
    for (final shown in store.entriesBetween(
      DateTime(2026, 12, 14),
      DateTime(2027, 1, 31),
    ))
      if (shown.entry.occurrenceKey != null)
        DateTime(
          shown.entry.start.year,
          shown.entry.start.month,
          shown.entry.start.day,
        ),
  ];
}

void main() {
  setUpAll(ensureZones);

  testWidgets(
    "KO1 the repeat field of an occurrence whose own change moves its times "
    "on its own date takes input, and This and following items writes the "
    "picked repeat from it",
    (tester) async {
      final store = suchAStore();
      addTearDown(store.dispose);
      final shown = store.storedEntry("standup@2026-12-14")!;
      await store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown.copyWith(
            start: DateTime(2026, 12, 14, 11),
            end: DateTime(2026, 12, 14, 12),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        rulesOf(store),
      );
      // Setup sanity: the occurrence holds own times on its own date.
      expect(
        store.storedSeries("standup")!.changes[DateTime(2026, 12, 14)]?.times,
        isNotNull,
      );
      expect(
        store.storedEntry("standup@2026-12-14")!.start,
        DateTime(2026, 12, 14, 11),
      );
      await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
      expect(find.text("Weekly on Monday"), findsOneWidget);
      expect(find.byKey(repeatMenuKey), findsOneWidget);
      await tapAndSettle(tester, weekdaySegment("Wed"));
      await tapAndSettle(tester, saveButton());
      await tapAndSettle(tester, dialogButton("This and following items"));
      final next = newSeriesIn(store);
      expect(next.firstDate, DateTime(2026, 12, 14));
      expectWeekly(next.rule, <int>[0, 2]);
    },
    skip: true,
  );

  testWidgets(
    "KO2 the repeat field of an occurrence of a series on another zone than "
    "the store's, its dates the same on both clocks, takes input and writes "
    "from it",
    (tester) async {
      final store = RecordingSeriesStore(
        series: <CalendarSeries<String>>[standup],
        zone: tz.getLocation("America/New_York"),
      );
      addTearDown(store.dispose);
      store.zone = tz.getLocation("Europe/London");
      // Setup sanity: the series keeps New York's clock, the store reads
      // London's, and the occurrence's date agrees on both.
      expect(store.storedSeries("standup")!.zone!.name, "America/New_York");
      final shown = store.storedEntry("standup@2026-12-14")!;
      expect((shown.start as tz.TZDateTime).location.name, "Europe/London");
      expect(shown.start.day, 14);
      await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
      expect(find.text("Weekly on Monday"), findsOneWidget);
      expect(find.byKey(repeatMenuKey), findsOneWidget);
      await tapAndSettle(tester, weekdaySegment("Wed"));
      await tapAndSettle(tester, saveButton());
      await tapAndSettle(tester, dialogButton("This and following items"));
      final next = newSeriesIn(store);
      expect(next.firstDate, DateTime(2026, 12, 14));
      expectWeekly(next.rule, <int>[0, 2]);
    },
    skip: true,
  );

  testWidgets(
    "KO3 after a day move the series' rule cannot make, the repeat field "
    "takes input and a picked repeat is written from the new day",
    (tester) async {
      final store = RecordingSeriesStore(
        series: <CalendarSeries<String>>[
          CalendarSeries<String>(
            id: "standup",
            start: DateTime(2026, 12, 14, 9),
            end: DateTime(2026, 12, 14, 10),
            rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 2),
            title: "Standup",
            color: standupColor,
            payload: "Note",
            resources: <CalendarResource>{stylistA},
          ),
        ],
      );
      addTearDown(store.dispose);
      await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
      // Setup sanity: before the move the field takes input.
      expect(find.byKey(repeatMenuKey), findsOneWidget);
      await moveStartDay(tester, DateTime(2026, 12, 15));
      expect(find.byKey(repeatMenuKey), findsOneWidget);
      await tapAndSettle(tester, find.byKey(repeatMenuKey));
      await tapAndSettle(tester, menuItem("Weekly on Tuesday"));
      await tapAndSettle(tester, saveButton());
      await tapAndSettle(tester, dialogButton("This and following items"));
      final written = store.series.single;
      expect(written.firstDate, DateTime(2026, 12, 15));
      expectWeekly(written.rule, <int>[1]);
    },
    skip: true,
  );

  testWidgets(
    "KO4 a repeat changed from a later occurrence offers This and following "
    "items and All items, and All items writes it in place",
    (tester) async {
      final store = suchAStore();
      addTearDown(store.dispose);
      await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
      await tapAndSettle(tester, weekdaySegment("Wed"));
      await tapAndSettle(tester, saveButton());
      // Setup sanity: the choice is open.
      expect(dialogButton("This and following items"), findsOneWidget);
      expect(dialogButton("All items"), findsOneWidget);
      await tapAndSettle(tester, dialogButton("All items"));
      final series = store.storedSeries("standup")!;
      expect(series.firstDate, DateTime(2026, 12, 7));
      expectWeekly(series.rule, <int>[0, 2]);
    },
    skip: true,
  );

  testWidgets(
    "KO5 an occurrence moved on its own past the end of a series the history "
    "lock wholly closes offers This item alone on Save and on Delete",
    (tester) async {
      const policy = HistoryLockPolicy<String>();
      final store = await lockedWholeStore();
      addTearDown(store.dispose);
      // Setup sanity: the store refuses every write but its own as locked.
      await expectStoreLocksWhole(store, policy);
      await pumpFormOpener(
        tester,
        repeatEditOf(store, "standup@2026-11-30", policy: policy),
      );
      expect(formFinder(), findsOneWidget);
      expect(formButton("Delete"), findsOneWidget);
      await enterTitle(tester, "Sync");
      await tapAndSettle(tester, saveButton());
      expect(dialogButton("This item"), findsOneWidget);
      expect(dialogButton("All items"), findsNothing);
      expect(dialogButton("This and following items"), findsNothing);
      await tapAndSettle(tester, dialogButton("Cancel"));
      await tapAndSettle(tester, formButton("Delete"));
      expect(dialogButton("This item"), findsOneWidget);
      expect(dialogButton("All items"), findsNothing);
      expect(dialogButton("This and following items"), findsNothing);
    },
    skip: true,
  );

  testWidgets(
    "KO6 a Week drag of that occurrence offers This item alone",
    (tester) async {
      const policy = HistoryLockPolicy<String>();
      final store = await lockedWholeStore();
      // Setup sanity: the store refuses every write but its own as locked.
      await expectStoreLocksWhole(store, policy);
      await pumpSeriesWorkspace(
        tester,
        store,
        editPolicyOf: (settings) {
          return policy;
        },
      );
      expect(
        find.byKey(blockKey("standup@2026-11-30", DateTime(2026, 12, 15))),
        findsOneWidget,
      );
      await dragBlock(
        tester,
        "standup@2026-11-30",
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 16),
        10 * 60,
        settle: false,
      );
      expect(dialogButton("This item"), findsOneWidget);
      expect(dialogButton("All items"), findsNothing);
      expect(dialogButton("This and following items"), findsNothing);
    },
    skip: true,
  );

  testWidgets(
    "KO10 a rule changed from a later occurrence of a series ending after a "
    "count writes, under each offered scope, the dates the repeat field "
    "showed from that occurrence on, its ending as shown and changed",
    (tester) async {
      const strings = DefaultCalendarKitLocalizations();
      for (final increased in <bool>[false, true]) {
        for (final scope in <String>["This and following items", "All items"]) {
          final reason = "${increased ? "four" : "three"}, $scope";
          final store = RecordingSeriesStore(
            series: <CalendarSeries<String>>[
              standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(4)),
            ],
          );
          addTearDown(store.dispose);
          await pumpFormOpener(
            tester,
            repeatEditOf(store, "standup@2026-12-14"),
          );
          expect(
            find.text(
              calendarRecurrenceSummaryOf(
                CalendarRepeat(
                  rule: weeklyOn(<int>[0]),
                  ending: CalendarRecurrenceEnd.afterCount(3),
                ),
              ),
            ),
            findsOneWidget,
            reason: reason,
          );
          await tapAndSettle(tester, weekdaySegment("Wed"));
          if (increased) {
            await tapAndSettle(
              tester,
              find.byTooltip(strings.repeatCountIncreaseTooltip),
            );
          }
          final count = increased ? 4 : 3;
          expect(
            find.text(
              calendarRecurrenceSummaryOf(
                CalendarRepeat(
                  rule: weeklyOn(<int>[0, 2]),
                  ending: CalendarRecurrenceEnd.afterCount(count),
                ),
              ),
            ),
            findsOneWidget,
            reason: reason,
          );
          await tapAndSettle(tester, saveButton());
          expect(dialogButton(scope), findsOneWidget, reason: reason);
          await tapAndSettle(tester, dialogButton(scope));
          expect(formFinder(), findsNothing, reason: reason);
          expect(occurrenceDatesFromDecember14(store), <DateTime>[
            DateTime(2026, 12, 14),
            DateTime(2026, 12, 16),
            DateTime(2026, 12, 21),
            if (increased) DateTime(2026, 12, 23),
          ], reason: reason);
        }
      }
    },
    skip: true,
  );

  testWidgets(
    "KO12 an occurrence's Delete whose form takes a store on another clock "
    "while the scope choice is open deletes from the store it was opened on",
    (tester) async {
      final first = suchAStore();
      addTearDown(first.dispose);
      final london = MemoryCalendarStore<String>(
        series: <CalendarSeries<String>>[standup],
        zone: tz.getLocation("Europe/London"),
      );
      addTearDown(london.dispose);
      final stores = ValueNotifier<CalendarStore<String>>(first);
      addTearDown(stores.dispose);
      await pumpFormOpener(tester, storeSwappingFormOf(stores));
      await tapAndSettle(tester, formButton("Delete"));
      // Setup sanity: the Delete's scope choice is open over the first
      // store, and the London store holds the occurrence.
      expect(dialogButton("This item"), findsOneWidget);
      expect(london.storedEntry("standup@2026-12-14"), isNotNull);
      stores.value = london;
      await tester.pump();
      await tapAndSettle(tester, dialogButton("This item"));
      expect(first.storedEntry("standup@2026-12-14"), isNull);
      expect(
        london.storedEntry("standup@2026-12-14")!.occurrenceKey,
        CalendarOccurrenceKey(
          seriesId: "standup",
          date: DateTime(2026, 12, 14),
        ),
      );
      expect(snackBarText("The item couldn't be deleted."), findsNothing);
    },
    skip: true,
  );
}
