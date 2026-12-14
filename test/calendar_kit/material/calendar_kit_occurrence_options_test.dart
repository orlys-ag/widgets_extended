/// What the kit offers for an occurrence of a series: where its repeat
/// field takes input, the repeat it shows and which scopes its Save, its
/// Delete and a Week drag offer, each as the store's options query
/// answers; when the entry form asks that query, and the horizon of each
/// ask.
library;

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/views/timed_grid.dart' show blockKey;
import 'package:widgets_extended/calendar_kit/foundation/calendar_kit_series_writes.dart'
    show calendarKitSeriesRulesOf;
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show formRepeatKey;
import 'package:widgets_extended/calendar_kit/material/calendar_repeat_field.dart'
    show repeatMenuKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/store/series_source_doubles.dart' as doubles;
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

/// The rules a kit write on [store] is checked under: [policy] in the
/// store's hours on the form's default slot, at [now], by default
/// [wednesdayNoon].
CalendarSeriesRules<String> rulesOf(
  CalendarStore<String> store, {
  CalendarEditPolicy<String>? policy,
  ValueGetter<CalendarNow> now = wednesdayNoon,
}) {
  return calendarKitSeriesRulesOf(
    store,
    editRules: CalendarEditRules<String>(
      policy: policy ?? UnrestrictedEditPolicy<String>(),
      hours: store.hours,
      slotMinutes: CalendarDates.defaultSlotMinutes,
    ),
    now: now(),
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

/// The weekly rule on the weekday [columns], every [interval] weeks.
CalendarWeeklyRecurrence weeklyOn(List<int> columns, {int interval = 1}) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(columns),
    interval: interval,
  );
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
  return occurrenceDatesFrom(store, DateTime(2026, 12, 14));
}

/// The plain local dates of the occurrences [store] shows from [first] to
/// 2027-01-31, in order.
List<DateTime> occurrenceDatesFrom(
  CalendarStore<String> store,
  DateTime first,
) {
  return <DateTime>[
    for (final shown in store.entriesBetween(first, DateTime(2027, 1, 31)))
      if (shown.entry.occurrenceKey != null)
        DateTime(
          shown.entry.start.year,
          shown.entry.start.month,
          shown.entry.start.day,
        ),
  ];
}

/// A [RecordingSeriesStore] that also keeps what each of its series
/// writes failed with.
final class FailureRecordingStore extends RecordingSeriesStore {
  FailureRecordingStore({super.entries, super.series, super.zone});

  /// What the series writes failed with, in order.
  final List<Object> failures = <Object>[];

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) async {
    try {
      return await super.updateOccurrences(edit, rules);
    } on Object catch (error) {
      failures.add(error);
      rethrow;
    }
  }

  @override
  Future<CalendarSeriesWrite<String>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<String> rules,
  ) async {
    try {
      return await super.deleteOccurrences(delete, rules);
    } on Object catch (error) {
      failures.add(error);
      rethrow;
    }
  }
}

/// The label of [scope] in the scope choice.
String scopeLabel(CalendarEditScope scope) {
  switch (scope) {
    case CalendarEditScope.thisOccurrence:
      return "This item";
    case CalendarEditScope.thisAndFollowing:
      return "This and following items";
    case CalendarEditScope.all:
      return "All items";
  }
}

/// Expects the open scope choice to offer exactly [scopes].
void expectChoiceOffers(Set<CalendarEditScope> scopes, {String? reason}) {
  for (final scope in CalendarEditScope.values) {
    expect(
      dialogButton(scopeLabel(scope)),
      scopes.contains(scope) ? findsOneWidget : findsNothing,
      reason: "$reason: ${scope.name}",
    );
  }
}

/// The repeat the open form's repeat field shows.
CalendarRepeat? fieldRepeat(WidgetTester tester) {
  return tester.widget<CalendarRepeatField>(find.byKey(formRepeatKey)).value;
}

/// The entry the open form's Save sends over [shown]: its schedule's times
/// on [store]'s clock and its kind, titled [title].
CalendarEntry<String> formDraftOf(
  WidgetTester tester,
  CalendarStore<String> store,
  CalendarEntry<String> shown, {
  String? title,
}) {
  final schedule = tester
      .widget<CalendarScheduleEditor<String>>(
        find.byType(CalendarScheduleEditor<String>),
      )
      .check
      .schedule;
  final times = schedule.timesOn(store.zone)!;
  return shown.copyWith(
    start: times.start,
    end: times.end,
    isAllDay: schedule.isAllDay,
    title: title,
  );
}

/// The edit of [entry] giving [repeat] stated from the occurrence on where
/// it is given, and no rule otherwise.
CalendarOccurrenceEdit<String> askedEditOf(
  CalendarEntry<String> entry, [
  CalendarRepeat? repeat,
]) {
  return CalendarOccurrenceEdit<String>(
    entry: entry,
    scope: CalendarEditScope.all,
    rule: repeat?.rule,
    ending: repeat?.ending,
    repeatFromOccurrence: repeat != null,
  );
}

/// A time on [day] of December 2026 at [hour]:[minute] on the device's
/// clock, today that day.
CalendarNow decemberAt(int day, int hour, [int minute = 0]) {
  return CalendarNow(
    time: DateTime(2026, 12, day, hour, minute),
    today: DateTime(2026, 12, day),
  );
}

/// A time on [day] of [month] 2026 at [hour]:[minute] New York, today that
/// date.
CalendarNow newYorkAt(int month, int day, int hour, [int minute = 0]) {
  return CalendarNow(
    time: doubles.ny(2026, month, day, hour, minute),
    today: DateTime(2026, month, day),
  );
}

/// `standup` on New York with own times at 11:00 to 12:00 New York on the
/// date [day] of December 2026 for its 2026-12-14 occurrence.
CalendarSeries<String> ownTimesOn(int day) {
  return doubles.weekly(
    changes: <DateTime, CalendarOccurrenceChange<String>>{
      DateTime(2026, 12, 14): CalendarOccurrenceChange<String>(
        times: (
          start: doubles.ny(2026, 12, day, 11),
          end: doubles.ny(2026, 12, day, 12),
          isAllDay: false,
        ),
      ),
    },
  );
}

/// The weekly series `remote` on Mondays at [hour]:00 on [zone]'s clock
/// from 2026-12-07, or on [weekday]s from [first] where given.
CalendarSeries<String> remoteOn(
  tz.Location zone, {
  int hour = 9,
  int weekday = 0,
  DateTime? first,
}) {
  return doubles.weekly(
    id: "remote",
    zone: zone,
    hour: hour,
    first: first,
    rule: CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(<int>[weekday]),
    ),
  );
}

/// `standup` on New York from 2026-11-23 ending after two, its 2026-11-30
/// occurrence moved on its own to 10:00 to 11:00 on 2026-12-15, which the
/// history lock at 2026-12-02 closes whole.
CalendarSeries<String> wholeLockedNewYork() {
  return doubles.weekly(
    first: DateTime(2026, 11, 23),
    ending: CalendarRecurrenceEnd.afterCount(2),
    changes: <DateTime, CalendarOccurrenceChange<String>>{
      DateTime(2026, 11, 30): CalendarOccurrenceChange<String>(
        times: (
          start: doubles.ny(2026, 12, 15, 10),
          end: doubles.ny(2026, 12, 15, 11),
          isAllDay: false,
        ),
      ),
    },
  );
}

/// One case of the form's grid over a store on New York holding [series]:
/// the form of [id] under [policy] at [now], its schedule moved by [move]
/// where given, and its repeat changed by [pick] where the field takes
/// input.
typedef FormCase = ({
  String name,
  List<CalendarSeries<String>> series,
  String id,
  Future<void> Function(WidgetTester tester)? move,
  Future<void> Function(WidgetTester tester)? pick,
  CalendarEditPolicy<String> policy,
  CalendarNow now,
});

/// The form's grid: the cases of the store's options grid that the form
/// reaches, every one but the rules on another clock than the store's,
/// which the form never builds.
List<FormCase> formCases() {
  Future<void> Function(WidgetTester tester) movedTo(DateTime day) {
    return (tester) {
      return moveStartDay(tester, day);
    };
  }

  Future<void> addWednesday(WidgetTester tester) {
    return tapAndSettle(tester, weekdaySegment("Wed"));
  }

  Future<void> everySecondWeek(WidgetTester tester) {
    return tapAndSettle(tester, find.byTooltip("Increase interval"));
  }

  final early = newYorkAt(12, 6, 12);
  final cases = <FormCase>[
    (
      name: "a title change",
      series: <CalendarSeries<String>>[doubles.standup],
      id: "standup@2026-12-14",
      move: null,
      pick: null,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a weekly day move",
      series: <CalendarSeries<String>>[doubles.standup],
      id: "standup@2026-12-14",
      move: movedTo(DateTime(2026, 12, 15)),
      pick: null,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a later occurrence of a series ending after ten",
      series: <CalendarSeries<String>>[
        doubles.weekly(ending: CalendarRecurrenceEnd.afterCount(10)),
      ],
      id: "standup@2026-12-21",
      move: null,
      pick: null,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a weekly day move of a series ending on a date",
      series: <CalendarSeries<String>>[
        doubles.weekly(
          ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 25)),
        ),
      ],
      id: "standup@2026-12-21",
      move: movedTo(DateTime(2026, 12, 22)),
      pick: null,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a monthly weekday day move",
      series: <CalendarSeries<String>>[
        doubles.weekly(
          id: "monthly",
          first: DateTime(2026, 12, 14),
          rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 2),
        ),
      ],
      id: "monthly@2027-01-11",
      move: movedTo(DateTime(2027, 1, 12)),
      pick: null,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "own times on the occurrence's date",
      series: <CalendarSeries<String>>[ownTimesOn(14)],
      id: "standup@2026-12-14",
      move: null,
      pick: addWednesday,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "own times on another date",
      series: <CalendarSeries<String>>[ownTimesOn(16)],
      id: "standup@2026-12-14",
      move: null,
      pick: addWednesday,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a series on London, its dates agreeing",
      series: <CalendarSeries<String>>[
        remoteOn(tz.getLocation("Europe/London")),
      ],
      id: "remote@2026-12-14",
      move: null,
      pick: addWednesday,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a series on Auckland, its dates disagreeing",
      series: <CalendarSeries<String>>[
        remoteOn(tz.getLocation("Pacific/Auckland")),
      ],
      id: "remote@2026-12-14",
      move: null,
      pick: addWednesday,
      policy: const UnrestrictedEditPolicy<String>(),
      now: early,
    ),
    (
      name: "a series the lock closes whole",
      series: <CalendarSeries<String>>[wholeLockedNewYork()],
      id: "standup@2026-11-30",
      move: null,
      pick: null,
      policy: const HistoryLockPolicy<String>(),
      now: newYorkAt(12, 2, 12),
    ),
  ];
  for (final (name: clock, :policy, :now)
      in <({String name, CalendarEditPolicy<String> policy, CalendarNow now})>[
        (
          name: "no lock",
          policy: const UnrestrictedEditPolicy<String>(),
          now: newYorkAt(12, 14, 8, 58),
        ),
        (
          name: "the lock at 08:58",
          policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          now: newYorkAt(12, 14, 8, 58),
        ),
        (
          name: "the lock at 09:01",
          policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          now: newYorkAt(12, 14, 9, 1),
        ),
      ]) {
    for (final date in const <int>[7, 14, 21]) {
      for (final (name: ruleName, :pick)
          in <({String name, Future<void> Function(WidgetTester) pick})>[
            (name: "Mondays and Wednesdays", pick: addWednesday),
            (name: "every second Monday", pick: everySecondWeek),
          ]) {
        cases.add((
          name: "$ruleName from 2026-12-$date under $clock",
          series: <CalendarSeries<String>>[doubles.standup],
          id: "standup@2026-12-${date.toString().padLeft(2, "0")}",
          move: null,
          pick: pick,
          policy: policy,
          now: now,
        ));
      }
    }
  }
  return cases;
}

/// Opens the form of [formCase] on a fresh store, moves and retitles its
/// schedule, checks its repeat field against the store's options of the
/// entry Save would send, picks its repeat where the field takes input,
/// and taps Save; answers the store and the options of the edit Save then
/// sends, which the choice offers.
Future<({FailureRecordingStore store, CalendarOccurrenceEditOptions offered})>
saveFormCase(WidgetTester tester, FormCase formCase) async {
  final store = FailureRecordingStore(
    series: formCase.series,
    zone: doubles.newYork,
  );
  addTearDown(store.dispose);
  CalendarNow now() {
    return formCase.now;
  }

  await pumpFormOpener(
    tester,
    repeatEditOf(store, formCase.id, policy: formCase.policy, now: now),
  );
  final move = formCase.move;
  if (move != null) {
    await move(tester);
  }
  final shown = store.storedEntry(formCase.id)!;
  final rules = rulesOf(store, policy: formCase.policy, now: now);
  final draft = formDraftOf(tester, store, shown, title: "Edited");
  final options = store.occurrenceEditOptions(askedEditOf(draft), rules)!;
  expect(
    find.byKey(repeatMenuKey),
    options.mayChangeRule ? findsOneWidget : findsNothing,
    reason: formCase.name,
  );
  expect(
    fieldRepeat(tester),
    CalendarRepeat(rule: options.rule, ending: options.ending),
    reason: formCase.name,
  );
  await enterTitle(tester, "Edited");
  var offered = options;
  final pick = formCase.pick;
  if (pick != null && options.mayChangeRule) {
    await pick(tester);
    offered = store.occurrenceEditOptions(
      askedEditOf(draft, fieldRepeat(tester)),
      rules,
    )!;
  }
  await tapAndSettle(tester, saveButton());
  return (store: store, offered: offered);
}

/// One case of the workspace's grid: a store holding [series], on [zone]
/// where given, whose Week drag moves the block of [id] on [day] to
/// [toDay] at [toMinute], under [policy] at [clock] on [today].
typedef DragCase = ({
  String name,
  List<CalendarSeries<String>> series,
  tz.Location? zone,
  String id,
  DateTime day,
  DateTime toDay,
  int toMinute,
  CalendarEditPolicy<String> policy,
  DateTime Function() clock,
  DateTime today,
});

/// The workspace's grid: the cases of the store's options grid a Week drag
/// reaches. A drag's write gives no rule, so it reaches no rule change.
List<DragCase> dragCases() {
  DateTime wednesday() {
    return DateTime(2026, 12, 2, 12);
  }

  DateTime early() {
    return DateTime(2026, 12, 14, 8, 58);
  }

  return <DragCase>[
    (
      name: "a weekly day move",
      series: <CalendarSeries<String>>[standup],
      zone: null,
      id: "standup@2026-12-14",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 10 * 60,
      policy: const UnrestrictedEditPolicy<String>(),
      clock: wednesday,
      today: DateTime(2026, 12, 2),
    ),
    (
      name: "a monthly weekday day move",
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
      zone: null,
      id: "standup@2026-12-14",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 10 * 60,
      policy: const UnrestrictedEditPolicy<String>(),
      clock: wednesday,
      today: DateTime(2026, 12, 2),
    ),
    (
      name: "a series on London, its dates agreeing",
      series: <CalendarSeries<String>>[
        remoteOn(tz.getLocation("Europe/London"), hour: 15),
      ],
      zone: doubles.newYork,
      id: "remote@2026-12-14",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 10 * 60,
      policy: const UnrestrictedEditPolicy<String>(),
      clock: wednesday,
      today: DateTime(2026, 12, 2),
    ),
    (
      name: "a series on Auckland, its dates disagreeing",
      series: <CalendarSeries<String>>[
        remoteOn(
          tz.getLocation("Pacific/Auckland"),
          weekday: 1,
          first: DateTime(2026, 12, 8),
        ),
      ],
      zone: doubles.newYork,
      id: "remote@2026-12-15",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 15 * 60,
      policy: const UnrestrictedEditPolicy<String>(),
      clock: wednesday,
      today: DateTime(2026, 12, 2),
    ),
    (
      name: "own times",
      series: <CalendarSeries<String>>[
        standup.copyWith(
          changes: <DateTime, CalendarOccurrenceChange<String>>{
            DateTime(2026, 12, 14): CalendarOccurrenceChange<String>(
              times: (
                start: DateTime(2026, 12, 14, 11),
                end: DateTime(2026, 12, 14, 12),
                isAllDay: false,
              ),
            ),
          },
        ),
      ],
      zone: null,
      id: "standup@2026-12-14",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 11 * 60,
      policy: const UnrestrictedEditPolicy<String>(),
      clock: wednesday,
      today: DateTime(2026, 12, 2),
    ),
    (
      name: "the lock at 08:58",
      series: <CalendarSeries<String>>[standup],
      zone: null,
      id: "standup@2026-12-14",
      day: DateTime(2026, 12, 14),
      toDay: DateTime(2026, 12, 15),
      toMinute: 10 * 60,
      policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
      clock: early,
      today: DateTime(2026, 12, 14),
    ),
  ];
}

/// Pumps a workspace over a fresh store of [dragCase] and drags its block
/// as the case says, which opens the choice; answers the store and the
/// options of the requested entry.
Future<({FailureRecordingStore store, CalendarOccurrenceEditOptions offered})>
dragCase(WidgetTester tester, DragCase dragCase) async {
  final store = FailureRecordingStore(
    series: dragCase.series,
    zone: dragCase.zone,
  );
  addTearDown(store.dispose);
  final controller = await pumpSeriesWorkspace(
    tester,
    store,
    clock: dragCase.clock,
    today: dragCase.today,
    editPolicyOf: (settings) {
      return dragCase.policy;
    },
  );
  final shown = store.storedEntry(dragCase.id)!;
  final zone = store.zone;
  final toDay = dragCase.toDay;
  final start = zone == null
      ? DateTime(
          toDay.year,
          toDay.month,
          toDay.day,
        ).add(Duration(minutes: dragCase.toMinute))
      : tz.TZDateTime(
          zone,
          toDay.year,
          toDay.month,
          toDay.day,
        ).add(Duration(minutes: dragCase.toMinute));
  final requested = shown.copyWith(
    start: start,
    end: start.add(shown.end.difference(shown.start)),
  );
  final offered = store.occurrenceEditOptions(
    askedEditOf(requested),
    calendarKitSeriesRulesOf(
      store,
      editRules: CalendarEditRules<String>(
        policy: dragCase.policy,
        hours: store.hours,
        slotMinutes: controller.settings.snapMinutes,
      ),
      now: CalendarNow(
        time: CalendarDates.inZone(dragCase.clock(), zone: zone),
        today: dragCase.today,
      ),
      horizonDays: CalendarSeriesRules.defaultHorizonDays,
    ),
  )!;
  await dragBlock(
    tester,
    dragCase.id,
    dragCase.day,
    dragCase.toDay,
    dragCase.toMinute,
    settle: false,
  );
  await tester.pump(const Duration(seconds: 1));
  return (store: store, offered: offered);
}

/// Opens the Agenda card menu of [id] and taps its Delete.
Future<void> openAgendaDelete(WidgetTester tester, String id) async {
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
  );

  testWidgets("KO6 a Week drag of that occurrence offers This item alone", (
    tester,
  ) async {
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
  });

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
  );

  testWidgets(
    "KO7 over each case of the store's grid the form reaches, the repeat "
    "field takes input exactly where the store lets the rule change and "
    "shows the repeat it answers, the Save's choice offers exactly the "
    "scopes it answers, and a Save under each fails with no ArgumentError",
    (tester) async {
      for (final formCase in formCases()) {
        final (store: _, :offered) = await saveFormCase(tester, formCase);
        expect(offered.scopes, isNotEmpty, reason: formCase.name);
        expectChoiceOffers(offered.scopes, reason: formCase.name);
        for (final scope in offered.scopes) {
          final reason = "${formCase.name}, ${scope.name}";
          final (:store, offered: _) = await saveFormCase(tester, formCase);
          await tapAndSettle(tester, dialogButton(scopeLabel(scope)));
          expect(store.calls, contains("updateOccurrences"), reason: reason);
          expect(store.failures.whereType<ArgumentError>(), isEmpty);
          expect(find.text("The item couldn't be saved."), findsNothing);
        }
      }
    },
  );

  testWidgets("KO8 over each case of the store's grid a Week drag reaches, the "
      "workspace's choice offers exactly the scopes the store answers for the "
      "requested entry, a move under each fails with no ArgumentError, an "
      "Agenda Delete offers the store's delete scopes, and a choice the lock "
      "closes while it is open sends nothing", (tester) async {
    for (final drag in dragCases()) {
      final (store: _, :offered) = await dragCase(tester, drag);
      expect(offered.scopes, isNotEmpty, reason: drag.name);
      expectChoiceOffers(offered.scopes, reason: drag.name);
      await tapAndSettle(tester, dialogButton("Cancel"));
      for (final scope in offered.scopes) {
        final reason = "${drag.name}, ${scope.name}";
        final (:store, offered: _) = await dragCase(tester, drag);
        await tapAndSettle(tester, dialogButton(scopeLabel(scope)));
        expect(store.calls, contains("updateOccurrences"), reason: reason);
        expect(store.failures.whereType<ArgumentError>(), isEmpty);
        expect(snackBarText("The item couldn't be saved."), findsNothing);
      }
    }

    // At 09:01 the lock has started the 2026-12-14 occurrence, which the
    // grid then takes no drag of, so its end's resize, which the lock
    // allows, reaches the move as the grid requests it.
    const lock = HistoryLockPolicy<String>(lockEarlierToday: true);
    final late = suchAStore();
    final controller = await pumpSeriesWorkspace(
      tester,
      late,
      clock: () {
        return DateTime(2026, 12, 14, 9, 1);
      },
      today: DateTime(2026, 12, 14),
      editPolicyOf: (settings) {
        return lock;
      },
    );
    final started = late.storedEntry("standup@2026-12-14")!;
    // Setup sanity: the lock lets only the started occurrence's end move.
    final at = decemberAt(14, 9, 1);
    expect(lock.mayMove(started, at), isFalse);
    expect(lock.resizableEdges(started, at), CalendarResizeEdges.end);
    final resized = started.copyWith(end: DateTime(2026, 12, 14, 10, 30));
    final resizeOptions = late.occurrenceEditOptions(
      askedEditOf(resized),
      calendarKitSeriesRulesOf(
        late,
        editRules: CalendarEditRules<String>(
          policy: lock,
          hours: late.hours,
          slotMinutes: controller.settings.snapMinutes,
        ),
        now: at,
        horizonDays: CalendarSeriesRules.defaultHorizonDays,
      ),
    )!;
    calendarOf(tester).onMoveRequest!(
      CalendarMoveRequest<String>(
        entry: started,
        requested: resized,
        kind: CalendarMoveKind.resize,
      ),
    );
    await tester.pumpAndSettle();
    expect(resizeOptions.scopes, isNotEmpty);
    expectChoiceOffers(resizeOptions.scopes, reason: "the lock at 09:01");
    await tapAndSettle(tester, dialogButton("Cancel"));

    // The Agenda's Delete offers the store's delete scopes: every one of
    // `standup`, and This item alone of a series the lock closes whole.
    final deleting = suchAStore();
    await pumpSeriesWorkspace(tester, deleting, view: CalendarViewKind.agenda);
    await openAgendaDelete(tester, "standup@2026-12-14");
    expectChoiceOffers(
      deleting
          .occurrenceDeleteOptions(
            CalendarOccurrenceDelete(
              id: "standup@2026-12-14",
              scope: CalendarEditScope.all,
            ),
            rulesOf(deleting),
          )!
          .scopes,
      reason: "standup's Agenda Delete",
    );
    expect(dialogButton("All items"), findsOneWidget);
    await tapAndSettle(tester, dialogButton("Cancel"));
    const history = HistoryLockPolicy<String>();
    final whole = await lockedWholeStore();
    await pumpSeriesWorkspace(
      tester,
      whole,
      view: CalendarViewKind.agenda,
      editPolicyOf: (settings) {
        return history;
      },
    );
    await openAgendaDelete(tester, "standup@2026-11-30");
    expectChoiceOffers(
      whole
          .occurrenceDeleteOptions(
            CalendarOccurrenceDelete(
              id: "standup@2026-11-30",
              scope: CalendarEditScope.all,
            ),
            rulesOf(whole, policy: history),
          )!
          .scopes,
      reason: "a wholly locked series' Agenda Delete",
    );
    expect(dialogButton("This item"), findsOneWidget);
    expect(dialogButton("All items"), findsNothing);
    await tapAndSettle(tester, dialogButton("Cancel"));

    // With the choice open on a drag of the last occurrence of Mondays
    // ending after two, the clock moving past the occurrence's start makes
    // the lock close the series whole, so All items sends nothing.
    var time = DateTime(2026, 12, 14, 8, 58);
    final two = FailureRecordingStore(
      series: <CalendarSeries<String>>[
        standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(2)),
      ],
    );
    addTearDown(two.dispose);
    await pumpSeriesWorkspace(
      tester,
      two,
      clock: () {
        return time;
      },
      today: DateTime(2026, 12, 14),
      editPolicyOf: (settings) {
        return lock;
      },
    );
    await dragBlock(
      tester,
      "standup@2026-12-14",
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 15),
      10 * 60,
      settle: false,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(dialogButton("All items"), findsOneWidget);
    time = DateTime(2026, 12, 14, 9, 1);
    final moved = two
        .storedEntry("standup@2026-12-14")!
        .copyWith(
          start: DateTime(2026, 12, 15, 10),
          end: DateTime(2026, 12, 15, 11),
        );
    // Setup sanity: at 09:01 the store takes no wider scope of the move.
    expect(
      two
          .occurrenceEditOptions(
            askedEditOf(moved),
            rulesOf(
              two,
              policy: lock,
              now: () {
                return decemberAt(14, 9, 1);
              },
            ),
          )!
          .scopes,
      <CalendarEditScope>{CalendarEditScope.thisOccurrence},
    );
    await tapAndSettle(tester, dialogButton("All items"));
    expect(two.calls, isNot(contains("updateOccurrences")));
    expect(snackBarText("The item couldn't be saved."), findsOneWidget);
  });

  testWidgets(
    "KO9 an occurrence's form asks the store's options at its first build "
    "and again only after a schedule change, a store notification, the "
    "minute's turn or a clock reading another minute, and a Week drag asks "
    "nothing until its drop",
    (tester) async {
      final store = suchAStore();
      addTearDown(store.dispose);
      var minute = 0;
      late StateSetter rebuildHost;
      await pumpFormOpener(tester, (context) {
        return Navigator.of(context).push<CalendarEntry<String>>(
          MaterialPageRoute<CalendarEntry<String>>(
            builder: (context) {
              return Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuildHost = setState;
                    final at = minute;
                    // A new closure at each build of the host, reading the
                    // same time until [minute] changes.
                    return CalendarEntryForm<String>(
                      store: store,
                      entry: store.storedEntry("standup@2026-12-14")!,
                      delegate: const NoteDelegate(),
                      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                      offersRepeat: true,
                      now: () {
                        return CalendarNow(
                          time: DateTime(2026, 12, 2, 12, at),
                          today: DateTime(2026, 12, 2),
                        );
                      },
                    );
                  },
                ),
              );
            },
          ),
        );
      });
      expect(find.byKey(repeatMenuKey), findsOneWidget);
      expect(store.asks, hasLength(1));
      await tapAndSettle(tester, weekdaySegment("Wed"));
      expect(fieldRepeat(tester)!.rule, weeklyOn(<int>[0, 2]));
      expect(store.asks, hasLength(1));
      await enterTitle(tester, "Retro");
      await tester.pumpAndSettle();
      expect(store.asks, hasLength(1));
      rebuildHost(() {});
      await tester.pump();
      expect(store.asks, hasLength(1));
      await moveStartDay(tester, DateTime(2026, 12, 15));
      expect(store.asks, hasLength(2));
      await store.create(
        CalendarEntry<String>(
          start: DateTime(2026, 12, 15, 14),
          end: DateTime(2026, 12, 15, 15),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
        ),
      );
      await tester.pump();
      expect(store.asks, hasLength(3));
      await tester.pump(const Duration(minutes: 1));
      expect(store.asks, hasLength(4));
      rebuildHost(() {
        minute = 2;
      });
      await tester.pump();
      expect(store.asks, hasLength(5));

      final dragged = suchAStore();
      await pumpSeriesWorkspace(tester, dragged);
      final from = tester.getRect(
        find.byKey(blockKey("standup@2026-12-14", DateTime(2026, 12, 14))),
      );
      final step = weekStepRect(tester, DateTime(2026, 12, 15), 10 * 60);
      final gesture = await tester.startGesture(from.center);
      await tester.pump(kLongPressTimeout + kPressTimeout);
      final to =
          from.center + (step.topLeft - from.topLeft) + const Offset(0, 2);
      for (var move = 1; move <= 4; move++) {
        await gesture.moveTo(Offset.lerp(from.center, to, move / 4)!);
        await tester.pump();
      }
      expect(dragged.asks, isEmpty);
      await gesture.up();
      await tester.pump();
      expect(dragged.asks, hasLength(1));
      expect(dialogButton("This item"), findsOneWidget);
    },
  );

  testWidgets("KO11 an interval raised from a later occurrence offers This and "
      "following items and All items, and All items writes the series on "
      "the dates the field showed from that occurrence on", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-21"));
    await tapAndSettle(
      tester,
      find.byTooltip(
        const DefaultCalendarKitLocalizations().repeatIntervalIncreaseTooltip,
      ),
    );
    expect(fieldRepeat(tester)!.rule, weeklyOn(<int>[0], interval: 2));
    await tapAndSettle(tester, saveButton());
    expectChoiceOffers(<CalendarEditScope>{
      CalendarEditScope.thisAndFollowing,
      CalendarEditScope.all,
    });
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.series.single.id, "standup");
    expect(occurrenceDatesFrom(store, DateTime(2026, 12, 7)), <DateTime>[
      DateTime(2026, 12, 7),
      DateTime(2026, 12, 21),
      DateTime(2027, 1, 4),
      DateTime(2027, 1, 18),
    ]);
  });

  testWidgets(
    "KO13 a schedule whose times make no entry asks with a stand-in that "
    "moves the dates as the schedule does, nothing in the build throwing "
    "and every build ask on the default horizon",
    (tester) async {
      final lateSeries = CalendarSeries<String>(
        id: "late",
        start: DateTime(2026, 12, 7, 22),
        end: DateTime(2026, 12, 8, 2),
        rule: CalendarWeeklyRecurrence(weekdays: mondays),
        title: "Late",
        color: standupColor,
        payload: "Late",
      );
      final holidaySeries = CalendarSeries<String>(
        id: "holiday",
        start: DateTime(2026, 12, 7),
        end: DateTime(2026, 12, 8),
        isAllDay: true,
        rule: CalendarWeeklyRecurrence(weekdays: mondays),
        title: "Holiday",
        color: standupColor,
        payload: "Holiday",
      );

      Future<void> report(
        WidgetTester tester,
        CalendarSchedule Function(CalendarSchedule schedule) change,
      ) async {
        final editor = tester.widget<CalendarScheduleEditor<String>>(
          find.byType(CalendarScheduleEditor<String>),
        );
        editor.onChanged(change(editor.check.schedule));
        await tester.pumpAndSettle();
      }

      for (final (:name, :series, :id, :changes, :shown, :menu)
          in <
            ({
              String name,
              CalendarSeries<String> series,
              String id,
              List<CalendarSchedule Function(CalendarSchedule)> changes,
              String shown,
              bool menu,
            })
          >[
            (
              name: "the timed branch",
              series: lateSeries,
              id: "late@2026-12-14",
              changes: <CalendarSchedule Function(CalendarSchedule)>[
                (schedule) {
                  return schedule.withAllDay(true);
                },
                (schedule) {
                  return schedule.withEndDay(DateTime(2026, 12, 14));
                },
                (schedule) {
                  return schedule.withAllDay(false);
                },
              ],
              shown: "Weekly on Monday",
              menu: true,
            ),
            (
              name: "the all-day branch",
              series: lateSeries,
              id: "late@2026-12-14",
              changes: <CalendarSchedule Function(CalendarSchedule)>[
                (schedule) {
                  return schedule.withAllDay(true);
                },
                (schedule) {
                  return schedule.withEndDay(DateTime(2026, 12, 13));
                },
              ],
              shown: "Weekly on Monday",
              menu: true,
            ),
            (
              name: "the push branch",
              series: holidaySeries.copyWith(
                changes: <DateTime, CalendarOccurrenceChange<String>>{
                  DateTime(2026, 12, 14): CalendarOccurrenceChange<String>(
                    times: (
                      start: DateTime(2026, 12, 15),
                      end: DateTime(2026, 12, 16),
                      isAllDay: true,
                    ),
                  ),
                },
              ),
              id: "holiday@2026-12-14",
              changes: <CalendarSchedule Function(CalendarSchedule)>[
                (schedule) {
                  return schedule.withEndDay(DateTime(2026, 12, 14));
                },
              ],
              shown: "Weekly on Tuesday",
              menu: true,
            ),
          ]) {
        final store = RecordingSeriesStore(
          series: <CalendarSeries<String>>[series],
        );
        addTearDown(store.dispose);
        await pumpFormOpener(
          tester,
          repeatEditOf(store, id, seriesHorizonDays: 1),
        );
        for (final change in changes) {
          await report(tester, change);
        }

        void expectWorking(String step) {
          final reason = "$name, $step";
          expect(tester.takeException(), isNull, reason: reason);
          expect(store.asks, isNotEmpty, reason: reason);
          for (final ask in store.asks) {
            expect(
              ask.horizonDays,
              CalendarSeriesRules.defaultHorizonDays,
              reason: reason,
            );
          }
          expect(find.text(shown), findsOneWidget, reason: reason);
          expect(
            find.byKey(repeatMenuKey),
            menu ? findsOneWidget : findsNothing,
            reason: reason,
          );
        }

        expectWorking("after the last change");
        final schedule = tester
            .widget<CalendarScheduleEditor<String>>(
              find.byType(CalendarScheduleEditor<String>),
            )
            .check
            .schedule;
        // Setup sanity: the schedule's times make no entry.
        final times = schedule.timesOn(store.zone)!;
        expect(times.end.isAfter(times.start), isFalse, reason: name);
        final day = schedule.startDay;
        final asked = store.asks.length;
        await store.create(
          CalendarEntry<String>(
            start: DateTime(day.year, day.month, day.day, 13),
            end: DateTime(day.year, day.month, day.day, 14),
            title: "Cut",
            color: standupColor,
            payload: "Cut",
          ),
        );
        await tester.pump();
        expect(store.asks.length, asked + 1, reason: name);
        expectWorking("after a store notification");
        await tester.pump(const Duration(minutes: 1));
        expect(store.asks.length, asked + 2, reason: name);
        expectWorking("after the minute's turn");
      }
    },
  );

  testWidgets(
    "KO14 every ask the kit makes outside its write is on the default "
    "horizon, and the write's own ask on the horizon it was given",
    (tester) async {
      const strings = DefaultCalendarKitLocalizations();

      /// Expects each of [store]'s asks on the default horizon but the
      /// last one before the `updateOccurrences` call, where there is one.
      void expectHorizons(RecordingSeriesStore store, String flow) {
        expect(store.asks, isNotEmpty, reason: flow);
        final write = store.calls.indexOf("updateOccurrences");
        final writeAsk = write < 0
            ? -1
            : store.asks.lastIndexWhere((ask) {
                return ask.callsBefore == write;
              });
        for (var index = 0; index < store.asks.length; index++) {
          expect(
            store.asks[index].horizonDays,
            index == writeAsk ? 1 : CalendarSeriesRules.defaultHorizonDays,
            reason: "$flow, ask $index",
          );
        }
      }

      var store = suchAStore();
      await pumpFormOpener(
        tester,
        repeatEditOf(store, "standup@2026-12-14", seriesHorizonDays: 1),
      );
      await enterTitle(tester, "Retro");
      await tapAndSettle(tester, saveButton());
      await tapAndSettle(tester, dialogButton("This item"));
      expect(store.calls, <String>["updateOccurrences"]);
      expectHorizons(store, "a Save under This item");

      store = suchAStore();
      await pumpFormOpener(
        tester,
        repeatEditOf(store, "standup@2026-12-14", seriesHorizonDays: 1),
      );
      await tapAndSettle(tester, weekdaySegment("Wed"));
      await tapAndSettle(tester, saveButton());
      await tapAndSettle(tester, dialogButton("This and following items"));
      expect(store.calls, <String>["updateOccurrences"]);
      expectHorizons(store, "a repeat's Save under This and following items");

      store = suchAStore();
      await pumpFormOpener(
        tester,
        repeatEditOf(store, "standup@2026-12-14", seriesHorizonDays: 1),
      );
      await tapAndSettle(tester, formButton("Delete"));
      await tapAndSettle(tester, dialogButton("This item"));
      expect(store.calls, <String>["deleteOccurrences"]);
      expect(snackBarText(strings.deleteFailedMessage), findsNothing);
      expectHorizons(store, "the form's Delete under This item");

      store = suchAStore();
      await pumpSeriesWorkspace(tester, store, seriesHorizonDays: 1);
      await dragBlock(
        tester,
        "standup@2026-12-14",
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 15),
        10 * 60,
        settle: false,
      );
      await tester.pump(const Duration(seconds: 1));
      await tapAndSettle(tester, dialogButton("This item"));
      expect(store.calls, <String>["updateOccurrences"]);
      expect(snackBarText(strings.saveFailedMessage), findsNothing);
      expectHorizons(store, "a Week drag under This item");

      store = suchAStore();
      await pumpSeriesWorkspace(
        tester,
        store,
        view: CalendarViewKind.agenda,
        seriesHorizonDays: 1,
      );
      await openAgendaDelete(tester, "standup@2026-12-14");
      await tapAndSettle(tester, dialogButton("This item"));
      expect(store.calls, <String>["deleteOccurrences"]);
      expect(snackBarText(strings.deleteFailedMessage), findsNothing);
      expectHorizons(store, "the workspace's Delete under This item");
    },
  );
}
