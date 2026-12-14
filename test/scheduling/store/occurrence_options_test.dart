/// The options a store answers of an occurrence's edit or delete before it
/// writes (`CalendarStore.occurrenceEditOptions`,
/// `CalendarStore.occurrenceDeleteOptions`): the scopes, the rule change,
/// the move and the repeat each store's write takes, at no more cost than
/// the write's own computation, and a repeat stated from the occurrence on
/// (`CalendarOccurrenceEdit.repeatFromOccurrence`), written as the field
/// that states it shows.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart'
    show debugRecurrencePeriodCount;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart'
    show heldOccurrenceOf;
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart'
    show debugSeriesBlockFileCount;
import 'package:widgets_extended/scheduling/store/series_edits.dart'
    show editOfOccurrences, lockBoundaryOf, lockStartDayOf;

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart' as doubles;

/// A booking rule that admits every change and reads no entry, counting
/// each `startLimitsOf` ask in [limitAsks]: the check of every series write
/// that writes or removes an occurrence asks it, and nothing before the
/// check does. Compared by identity.
final class LimitsRecorder extends CalendarBookingRule<String> {
  LimitsRecorder();

  final AskCount limitAsks = AskCount();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return null;
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return CalendarBookingAnswer.admitted;
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    limitAsks.value++;
    return null;
  }
}

/// The rules of [policy], joined with [recorder] where given, in all-day
/// hours on a slot of 15 minutes, at [time], today its date.
CalendarSeriesRules<String> rulesAt(
  CalendarEditPolicy<String> policy,
  DateTime time, {
  LimitsRecorder? recorder,
}) {
  return CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: recorder == null
          ? policy
          : CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              policy,
              recorder,
            ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: CalendarNow(
      time: time,
      today: DateTime(time.year, time.month, time.day),
    ),
  );
}

/// Every Monday and Wednesday.
CalendarWeeklyRecurrence get mondaysAndWednesdays {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
  );
}

/// Every second Monday.
CalendarWeeklyRecurrence get everySecondMonday {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(const <int>[0]),
    interval: 2,
  );
}

/// The weekly rule on the weekday of the day numbered [day].
CalendarWeeklyRecurrence weeklyOnDay(int day) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(<int>[
      CalendarDates.weekdayColumnOfDay(day),
    ]),
  );
}

/// The day number of [year]-[month]-[day].
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime(year, month, day));
}

/// The day number of the original date the occurrence id [id] names.
int keyDayOf(String id) {
  return CalendarDates.dayNumber(DateTime.parse(id.split("@").last));
}

/// A store under test, opened fresh: [calls] counts what it sent its
/// source, 0 for a store of no source.
typedef OpenedStore = ({CalendarStore<String> store, int Function() calls});

/// A kind of store the grid runs over, opened fresh holding the series and
/// the plain entries given.
typedef StoreKind = ({
  String name,
  Future<OpenedStore> Function(
    List<CalendarSeries<String>> series, {
    List<CalendarEntry<String>> entries,
  })
  open,
});

/// The in-memory store on New York.
final StoreKind memoryKind = (
  name: "the in-memory store",
  open: (series, {entries = const <CalendarEntry<String>>[]}) async {
    final store = MemoryCalendarStore<String>(
      series: series,
      entries: entries,
      zone: doubles.newYork,
    );
    addTearDown(store.dispose);
    return (
      store: store,
      calls: () {
        return 0;
      },
    );
  },
);

/// The caching store on New York over the series source double, which
/// holds the series and entries given and stores each series write, after
/// a show of 2026-11-23 to 2027-01-31 has read them.
final StoreKind cachingKind = (
  name: "the caching store",
  open: (series, {entries = const <CalendarEntry<String>>[]}) async {
    final held = <String, CalendarSeries<String>>{
      for (final one in series) one.id!: one,
    };
    final source = doubles.HeldZonedSeriesSource()..answersNow = true;
    source
      ..seriesOf = (read) {
        return held.values.toList();
      }
      ..entriesOf = (read) {
        return <CalendarEntry<String>>[
          for (final entry in entries)
            if (entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
              entry,
        ];
      }
      ..answerOf = (write) {
        final stored = source.storedWrite(write);
        for (final one in stored.series) {
          held[one.id!] = one;
        }
        for (final one in stored.removed) {
          held.remove(one.id);
        }
        return stored;
      };
    final store = doubles.seriesStoreOf(source);
    store.show(doubles.date(2026, 11, 23), doubles.date(2027, 1, 31));
    await doubles.settle();
    return (
      store: store,
      calls: () {
        return source.calls;
      },
    );
  },
);

/// One edit of the grid: [entryOf] takes the occurrence [id] as the store
/// shows it to the edited entry, which gives [rule] and [ending] stated
/// from the occurrence on where [rule] is given, under [policy] at [time];
/// [movedDays] is the days the write moves the series' dates by.
typedef EditCase = ({
  String name,
  List<CalendarSeries<String>> series,
  String id,
  CalendarEntry<String> Function(CalendarEntry<String> shown) entryOf,
  CalendarRecurrenceRule? rule,
  CalendarRecurrenceEnd? ending,
  CalendarEditPolicy<String> policy,
  DateTime time,
  int movedDays,
});

/// [shown] with its title changed and, where given, its times.
CalendarEntry<String> retitled(
  CalendarEntry<String> shown, {
  DateTime? start,
  DateTime? end,
}) {
  return shown.copyWith(title: "Edited", start: start, end: end);
}

/// The weekly series `standup` on Mondays from 2026-11-23 ending after
/// two, whose 2026-11-30 occurrence moves on its own to 10:00 to 11:00 on
/// 2026-12-15 New York: under the history lock at 2026-12-02 12:00 its
/// dates are all past, closing it whole.
CalendarSeries<String> get wholeLocked {
  return doubles.weekly(
    first: doubles.date(2026, 11, 23),
    ending: CalendarRecurrenceEnd.afterCount(2),
    changes: <DateTime, CalendarOccurrenceChange<String>>{
      doubles.date(2026, 11, 30): CalendarOccurrenceChange<String>(
        times: (
          start: doubles.ny(2026, 12, 15, 10),
          end: doubles.ny(2026, 12, 15, 11),
          isAllDay: false,
        ),
      ),
    },
  );
}

/// `standup`'s 2026-12-14 occurrence with own times at 11:00 to 12:00 on
/// the date [day] of December 2026, New York.
CalendarSeries<String> ownTimesOn(int day) {
  return doubles.weekly(
    changes: <DateTime, CalendarOccurrenceChange<String>>{
      doubles.date(2026, 12, 14): CalendarOccurrenceChange<String>(
        times: (
          start: doubles.ny(2026, 12, day, 11),
          end: doubles.ny(2026, 12, day, 12),
          isAllDay: false,
        ),
      ),
    },
  );
}

/// A weekly series `remote` on Mondays 09:00 to 10:00 on [zone]'s clock
/// from 2026-12-07.
CalendarSeries<String> remoteOn(tz.Location zone) {
  return doubles.weekly(id: "remote", zone: zone);
}

/// The monthly series `monthly` on the second Monday from 2026-12-14,
/// 09:00 to 10:00 New York, ending as given.
CalendarSeries<String> secondMondays({
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
}) {
  return doubles.weekly(
    id: "monthly",
    first: doubles.date(2026, 12, 14),
    rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 2),
    ending: ending,
  );
}

/// The edits of the grid: each scope's write of a title change, a day move
/// the rule shifts by and one it cannot, a rule change from today's
/// occurrence, a later one and an earlier one with the lock's boundary
/// before and after today's start, own times on the occurrence's date and
/// on another, series on other zones whose dates agree and disagree, rules
/// on another clock, and a series the lock closes whole.
List<EditCase> editCases() {
  final unlocked = DateTime(2026, 12, 6, 12);
  final cases = <EditCase>[
    (
      name: "a title change",
      series: <CalendarSeries<String>>[doubles.standup],
      id: "standup@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "a weekly day move",
      series: <CalendarSeries<String>>[doubles.standup],
      id: "standup@2026-12-14",
      entryOf: (shown) {
        return retitled(
          shown,
          start: doubles.ny(2026, 12, 15, 9),
          end: doubles.ny(2026, 12, 15, 10),
        );
      },
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 1,
    ),
    (
      name: "a later occurrence of a series ending after ten",
      series: <CalendarSeries<String>>[
        doubles.weekly(ending: CalendarRecurrenceEnd.afterCount(10)),
      ],
      id: "standup@2026-12-21",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "a weekly day move of a series ending on a date",
      series: <CalendarSeries<String>>[
        doubles.weekly(
          ending: CalendarRecurrenceEnd.onDate(doubles.date(2027, 1, 25)),
        ),
      ],
      id: "standup@2026-12-21",
      entryOf: (shown) {
        return retitled(
          shown,
          start: doubles.ny(2026, 12, 22, 9),
          end: doubles.ny(2026, 12, 22, 10),
        );
      },
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 1,
    ),
    (
      name: "a monthly weekday day move",
      series: <CalendarSeries<String>>[secondMondays()],
      id: "monthly@2027-01-11",
      entryOf: (shown) {
        return retitled(
          shown,
          start: doubles.ny(2027, 1, 12, 9),
          end: doubles.ny(2027, 1, 12, 10),
        );
      },
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 1,
    ),
    (
      name: "own times on the occurrence's date",
      series: <CalendarSeries<String>>[ownTimesOn(14)],
      id: "standup@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "own times on another date",
      series: <CalendarSeries<String>>[ownTimesOn(16)],
      id: "standup@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "a series on London, its dates agreeing",
      series: <CalendarSeries<String>>[
        remoteOn(tz.getLocation("Europe/London")),
      ],
      id: "remote@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "a series on Auckland, its dates disagreeing",
      series: <CalendarSeries<String>>[
        remoteOn(tz.getLocation("Pacific/Auckland")),
      ],
      id: "remote@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: doubles.ny(2026, 12, 6, 12),
      movedDays: 0,
    ),
    (
      name: "rules on the device's clock",
      series: <CalendarSeries<String>>[doubles.standup],
      id: "standup@2026-12-14",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const UnrestrictedEditPolicy<String>(),
      time: unlocked,
      movedDays: 0,
    ),
    (
      name: "a series the lock closes whole",
      series: <CalendarSeries<String>>[wholeLocked],
      id: "standup@2026-11-30",
      entryOf: retitled,
      rule: null,
      ending: null,
      policy: const HistoryLockPolicy<String>(),
      time: doubles.ny(2026, 12, 2, 12),
      movedDays: 0,
    ),
  ];
  for (final (name: clock, :policy, :time)
      in <({String name, CalendarEditPolicy<String> policy, DateTime time})>[
        (
          name: "no lock",
          policy: const UnrestrictedEditPolicy<String>(),
          time: doubles.ny(2026, 12, 14, 8, 58),
        ),
        (
          name: "the lock at 08:58",
          policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          time: doubles.ny(2026, 12, 14, 8, 58),
        ),
        (
          name: "the lock at 09:01",
          policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          time: doubles.ny(2026, 12, 14, 9, 1),
        ),
      ]) {
    for (final date in const <int>[7, 14, 21]) {
      for (final (name: ruleName, :rule)
          in <({String name, CalendarRecurrenceRule rule})>[
            (name: "Mondays and Wednesdays", rule: mondaysAndWednesdays),
            (name: "every second Monday", rule: everySecondMonday),
          ]) {
        cases.add((
          name: "$ruleName from 2026-12-$date under $clock",
          series: <CalendarSeries<String>>[doubles.standup],
          id: "standup@2026-12-${date.toString().padLeft(2, "0")}",
          entryOf: retitled,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(3),
          policy: policy,
          time: time,
          movedDays: 0,
        ));
      }
    }
  }
  return cases;
}

/// The edit of [entry] under [scope] carrying [edit]'s rule and ending,
/// stated from the occurrence on where it gives a rule.
CalendarOccurrenceEdit<String> editOf(
  EditCase edit,
  CalendarEntry<String> entry,
  CalendarEditScope scope,
) {
  return CalendarOccurrenceEdit<String>(
    entry: entry,
    scope: scope,
    rule: edit.rule,
    ending: edit.ending,
    repeatFromOccurrence: edit.rule != null,
  );
}

/// What a write ends with: the write, or null where it failed.
Future<CalendarSeriesWrite<String>?> writeOrNull(
  Future<CalendarSeriesWrite<String>> write,
) async {
  try {
    return await write;
  } on Object {
    return null;
  }
}

void main() {
  setUpAll(ensureZones);

  group("OO1 each store's options answer the scopes, the rule change, the "
      "move and the repeat its writes take", () {
    for (final kind in <StoreKind>[memoryKind, cachingKind]) {
      test("over ${kind.name}", () async {
        var compared = 0;
        final scopeSets = <Set<CalendarEditScope>>{};
        var changesRule = 0;
        var keepsRule = 0;
        for (final edit in editCases()) {
          final reason = "${kind.name}, ${edit.name}";

          /// The options asked of a fresh store, which then writes
          /// [write]'s edit of the occurrence; and whether that write
          /// reached its check.
          Future<
            ({
              CalendarOccurrenceEditOptions options,
              bool checked,
              CalendarSeriesWrite<String>? written,
            })
          >
          askThenWrite(
            CalendarOccurrenceEdit<String> Function(
              CalendarEntry<String> entry,
            )?
            write,
          ) async {
            final opened = await kind.open(edit.series);
            final store = opened.store;
            final entry = edit.entryOf(store.storedEntry(edit.id)!);
            final recorder = LimitsRecorder();
            final rules = rulesAt(edit.policy, edit.time, recorder: recorder);
            var notified = 0;
            void listener() {
              notified++;
            }

            store.addListener(listener);
            final calls = opened.calls();
            final filed = debugSeriesBlockFileCount;
            final options = store.occurrenceEditOptions(
              editOf(edit, entry, CalendarEditScope.all),
              rules,
            );
            expect(notified, 0, reason: reason);
            expect(opened.calls(), calls, reason: reason);
            expect(debugSeriesBlockFileCount, filed, reason: reason);
            expect(recorder.limitAsks.value, 0, reason: reason);
            store.removeListener(listener);
            expect(options, isNotNull, reason: reason);
            if (write == null) {
              return (options: options!, checked: false, written: null);
            }
            final written = await writeOrNull(
              store.updateOccurrences(write(entry), rules),
            );
            return (
              options: options!,
              checked: recorder.limitAsks.value > 0,
              written: written,
            );
          }

          CalendarOccurrenceEditOptions? asked;
          for (final scope in CalendarEditScope.values) {
            final offersScope =
                scope != CalendarEditScope.thisOccurrence || edit.rule == null;
            final run = await askThenWrite(
              offersScope
                  ? (entry) {
                      return editOf(edit, entry, scope);
                    }
                  : null,
            );
            asked ??= run.options;
            expect(run.options, asked, reason: "$reason, ${scope.name}");
            expect(
              run.options.scopes.contains(scope),
              offersScope && run.checked,
              reason: "$reason, ${scope.name}",
            );
          }
          final options = asked!;
          scopeSets.add(options.scopes);
          expect(options.movedDays, edit.movedDays, reason: reason);

          final probe = await askThenWrite((entry) {
            final day = CalendarDates.dayNumber(entry.start);
            return CalendarOccurrenceEdit<String>(
              entry: entry,
              scope: CalendarEditScope.thisAndFollowing,
              rule: weeklyOnDay(day),
              ending: CalendarRecurrenceEnd.afterCount(1),
              repeatFromOccurrence: true,
            );
          });
          expect(options.mayChangeRule, probe.checked, reason: reason);
          if (options.mayChangeRule) {
            changesRule++;
          } else {
            keepsRule++;
          }

          final kept = await askThenWrite((entry) {
            return CalendarOccurrenceEdit<String>(
              entry: entry,
              scope: CalendarEditScope.thisAndFollowing,
            );
          });
          final last = kept.written?.series.last;
          if (kept.checked &&
              last != null &&
              CalendarDates.dayNumber(last.firstDate) ==
                  keyDayOf(edit.id) + options.movedDays) {
            compared++;
            expect(options.rule, last.rule, reason: reason);
            expect(options.ending, last.ending, reason: reason);
          }
        }
        // Setup sanity: the grid reaches every kind of answer.
        expect(
          scopeSets,
          containsAll(<Set<CalendarEditScope>>[
            CalendarEditScope.values.toSet(),
            <CalendarEditScope>{CalendarEditScope.thisOccurrence},
            <CalendarEditScope>{},
            <CalendarEditScope>{CalendarEditScope.thisAndFollowing},
            <CalendarEditScope>{
              CalendarEditScope.thisAndFollowing,
              CalendarEditScope.all,
            },
          ]),
        );
        expect(changesRule, greaterThan(0));
        expect(keepsRule, greaterThan(0));
        expect(compared, greaterThanOrEqualTo(8));
      });
    }

    for (final kind in <StoreKind>[memoryKind, cachingKind]) {
      test("over ${kind.name}, for deletes", () async {
        final scopeSets = <Set<CalendarEditScope>>{};
        for (final (:name, :series, :id, :policy, :time)
            in <
              ({
                String name,
                List<CalendarSeries<String>> series,
                String id,
                CalendarEditPolicy<String> policy,
                DateTime time,
              })
            >[
              (
                name: "no lock",
                series: <CalendarSeries<String>>[doubles.standup],
                id: "standup@2026-12-14",
                policy: const UnrestrictedEditPolicy<String>(),
                time: doubles.ny(2026, 12, 6, 12),
              ),
              (
                name: "the lock at 09:01",
                series: <CalendarSeries<String>>[doubles.standup],
                id: "standup@2026-12-14",
                policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
                time: doubles.ny(2026, 12, 14, 9, 1),
              ),
              (
                name: "a series the lock closes whole",
                series: <CalendarSeries<String>>[wholeLocked],
                id: "standup@2026-11-30",
                policy: const HistoryLockPolicy<String>(),
                time: doubles.ny(2026, 12, 2, 12),
              ),
              (
                name: "rules on the device's clock",
                series: <CalendarSeries<String>>[doubles.standup],
                id: "standup@2026-12-14",
                policy: const UnrestrictedEditPolicy<String>(),
                time: DateTime(2026, 12, 6, 12),
              ),
            ]) {
          CalendarOccurrenceDeleteOptions? asked;
          for (final scope in CalendarEditScope.values) {
            final reason = "${kind.name}, $name, ${scope.name}";
            final opened = await kind.open(series);
            final store = opened.store;
            final recorder = LimitsRecorder();
            final rules = rulesAt(policy, time, recorder: recorder);
            var notified = 0;
            store.addListener(() {
              notified++;
            });
            final calls = opened.calls();
            final filed = debugSeriesBlockFileCount;
            final options = store.occurrenceDeleteOptions(
              CalendarOccurrenceDelete(id: id, scope: CalendarEditScope.all),
              rules,
            );
            expect(notified, 0, reason: reason);
            expect(opened.calls(), calls, reason: reason);
            expect(debugSeriesBlockFileCount, filed, reason: reason);
            expect(recorder.limitAsks.value, 0, reason: reason);
            asked ??= options;
            expect(options, asked, reason: reason);
            await writeOrNull(
              store.deleteOccurrences(
                CalendarOccurrenceDelete(id: id, scope: scope),
                rules,
              ),
            );
            expect(
              options!.scopes.contains(scope),
              recorder.limitAsks.value > 0,
              reason: reason,
            );
          }
          scopeSets.add(asked!.scopes);
        }
        // Setup sanity: the deletes reach every kind of answer.
        expect(
          scopeSets,
          containsAll(<Set<CalendarEditScope>>[
            CalendarEditScope.values.toSet(),
            <CalendarEditScope>{CalendarEditScope.thisOccurrence},
            <CalendarEditScope>{},
          ]),
        );
      });
    }
  });

  test("OO2 an ask costs at most the dates and periods the write's own "
      "computation of the same entry from the same occurrence does", () async {
    final cases = <EditCase>[
      ...editCases(),
      (
        name: "a monthly weekday series ending after twelve, from its fourth",
        series: <CalendarSeries<String>>[
          secondMondays(ending: CalendarRecurrenceEnd.afterCount(12)),
        ],
        id: "monthly@2027-03-08",
        entryOf: retitled,
        rule: null,
        ending: null,
        policy: const UnrestrictedEditPolicy<String>(),
        time: doubles.ny(2026, 12, 6, 12),
        movedDays: 0,
      ),
      (
        name: "a yearly series ending after twenty, from its tenth",
        series: <CalendarSeries<String>>[
          doubles.weekly(
            id: "yearly",
            first: doubles.date(2026, 12, 14),
            rule: CalendarYearlyRecurrence(month: 12, day: 14),
            ending: CalendarRecurrenceEnd.afterCount(20),
          ),
        ],
        id: "yearly@2035-12-14",
        entryOf: retitled,
        rule: null,
        ending: null,
        policy: const UnrestrictedEditPolicy<String>(),
        time: doubles.ny(2026, 12, 6, 12),
        movedDays: 0,
      ),
    ];
    var measured = 0;
    var counted = 0;
    for (final edit in cases) {
      final reason = edit.name;
      final store = (await memoryKind.open(edit.series)).store;
      final recorder = LimitsRecorder();
      final rules = rulesAt(edit.policy, edit.time, recorder: recorder);
      final entry = edit.entryOf(store.storedEntry(edit.id)!);
      final occurrence = heldOccurrenceOf<String>(store, edit.id)!;
      final keptEdit = CalendarOccurrenceEdit<String>(
        entry: entry,
        scope: CalendarEditScope.thisAndFollowing,
      );
      SeriesEditOutcome computed;
      final builds = debugOccurrenceBuildCount;
      final periods = debugRecurrencePeriodCount;
      try {
        final boundary = lockBoundaryOf<String>(rules.editRules, rules.now);
        if (boundary != null &&
            lockStartDayOf(occurrence.series, boundary) == null) {
          continue;
        }
        editOfOccurrences<String>(
          series: occurrence.series,
          shown: occurrence.shown,
          edit: keptEdit,
          boundary: boundary,
          nextSeriesId: () {
            return "added";
          },
          nextEntryId: () {
            return "detached";
          },
          zone: store.zone,
        );
        computed = (
          builds: debugOccurrenceBuildCount - builds,
          periods: debugRecurrencePeriodCount - periods,
        );
      } on Object {
        continue;
      }
      measured++;
      if (occurrence.series.ending.count != null &&
          keyDayOf(edit.id) > dayOf(2026, 12, 31)) {
        counted++;
      }
      for (final asked in <CalendarOccurrenceEdit<String>>[
        CalendarOccurrenceEdit<String>(
          entry: entry,
          scope: CalendarEditScope.all,
        ),
        editOf(edit, entry, CalendarEditScope.all),
      ]) {
        final askBuilds = debugOccurrenceBuildCount;
        final askPeriods = debugRecurrencePeriodCount;
        store.occurrenceEditOptions(asked, rules);
        expect(
          debugOccurrenceBuildCount - askBuilds,
          lessThanOrEqualTo(computed.builds),
          reason: "$reason, $asked",
        );
        expect(
          debugRecurrencePeriodCount - askPeriods,
          lessThanOrEqualTo(computed.periods),
          reason: "$reason, $asked",
        );
      }
      expect(recorder.limitAsks.value, 0, reason: reason);
    }
    // Setup sanity: the write's computation completes for most cases, the
    // count-ending series among them.
    expect(measured, greaterThanOrEqualTo(20));
    expect(counted, 2);
  });

  group("OO3 the options' values and their null answers", () {
    test("compare by value, and hold unmodifiable scopes in the scope "
        "enum's order", () {
      final rule = doubles.mondays;
      final edit = CalendarOccurrenceEditOptions(
        scopes: <CalendarEditScope>{
          CalendarEditScope.all,
          CalendarEditScope.thisOccurrence,
        },
        mayChangeRule: true,
        movedDays: 1,
        rule: rule,
        ending: CalendarRecurrenceEnd.afterCount(3),
      );
      final same = CalendarOccurrenceEditOptions(
        scopes: <CalendarEditScope>{
          CalendarEditScope.thisOccurrence,
          CalendarEditScope.all,
        },
        mayChangeRule: true,
        movedDays: 1,
        rule: doubles.mondays,
        ending: CalendarRecurrenceEnd.afterCount(3),
      );
      expect(edit, same);
      expect(edit.hashCode, same.hashCode);
      expect(edit.scopes.toList(), <CalendarEditScope>[
        CalendarEditScope.thisOccurrence,
        CalendarEditScope.all,
      ]);
      expect(() {
        edit.scopes.add(CalendarEditScope.thisAndFollowing);
      }, throwsUnsupportedError);
      for (final other in <CalendarOccurrenceEditOptions>[
        CalendarOccurrenceEditOptions(
          scopes: <CalendarEditScope>{CalendarEditScope.thisOccurrence},
          mayChangeRule: true,
          movedDays: 1,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
        CalendarOccurrenceEditOptions(
          scopes: edit.scopes,
          mayChangeRule: false,
          movedDays: 1,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
        CalendarOccurrenceEditOptions(
          scopes: edit.scopes,
          mayChangeRule: true,
          movedDays: 0,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
        CalendarOccurrenceEditOptions(
          scopes: edit.scopes,
          mayChangeRule: true,
          movedDays: 1,
          rule: mondaysAndWednesdays,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
        CalendarOccurrenceEditOptions(
          scopes: edit.scopes,
          mayChangeRule: true,
          movedDays: 1,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(4),
        ),
      ]) {
        expect(other, isNot(edit));
      }

      final delete = CalendarOccurrenceDeleteOptions(
        scopes: <CalendarEditScope>{
          CalendarEditScope.all,
          CalendarEditScope.thisAndFollowing,
        },
      );
      final sameDelete = CalendarOccurrenceDeleteOptions(
        scopes: <CalendarEditScope>{
          CalendarEditScope.thisAndFollowing,
          CalendarEditScope.all,
        },
      );
      expect(delete, sameDelete);
      expect(delete.hashCode, sameDelete.hashCode);
      expect(delete.scopes.toList(), <CalendarEditScope>[
        CalendarEditScope.thisAndFollowing,
        CalendarEditScope.all,
      ]);
      expect(() {
        delete.scopes.remove(CalendarEditScope.all);
      }, throwsUnsupportedError);
      expect(
        CalendarOccurrenceDeleteOptions(
          scopes: <CalendarEditScope>{CalendarEditScope.all},
        ),
        isNot(delete),
      );
    });

    for (final kind in <StoreKind>[memoryKind, cachingKind]) {
      test("are null over ${kind.name} for a plain entry, a series it does "
          "not hold, a cancelled occurrence and a date past a count's "
          "last", () async {
        final plain = doubles.timedEntry(
          "cut",
          doubles.ny(2026, 12, 15, 14),
          doubles.ny(2026, 12, 15, 15),
        );
        final opened = await kind.open(
          <CalendarSeries<String>>[
            doubles.weekly(
              ending: CalendarRecurrenceEnd.afterCount(3),
              cancelled: <DateTime>[doubles.date(2026, 12, 14)],
            ),
          ],
          entries: <CalendarEntry<String>>[plain],
        );
        final store = opened.store;
        final rules = rulesAt(
          const UnrestrictedEditPolicy<String>(),
          doubles.ny(2026, 12, 6, 12),
        );
        final shown = store.storedEntry("standup@2026-12-07")!;
        // Setup sanity: the store answers its live occurrence and the entry.
        expect(
          store.occurrenceEditOptions(
            CalendarOccurrenceEdit<String>(
              entry: shown,
              scope: CalendarEditScope.all,
            ),
            rules,
          ),
          isNotNull,
        );
        expect(store.storedEntry("cut"), isNotNull);
        for (final id in <String>[
          "cut",
          "retro@2026-12-07",
          "standup@2026-12-14",
          "standup@2026-12-28",
          "standup@2026-12-21x",
        ]) {
          expect(
            store.occurrenceEditOptions(
              CalendarOccurrenceEdit<String>(
                entry: shown.copyWith(id: id),
                scope: CalendarEditScope.all,
              ),
              rules,
            ),
            isNull,
            reason: id,
          );
          expect(
            store.occurrenceDeleteOptions(
              CalendarOccurrenceDelete(id: id, scope: CalendarEditScope.all),
              rules,
            ),
            isNull,
            reason: id,
          );
        }
      });
    }

    test("are null from a store that allows no series, and from a caching "
        "store once disposed", () async {
      final plainStore = MemoryCalendarStore<String>();
      addTearDown(plainStore.dispose);
      final entry = doubles.timedEntry(
        "standup@2026-12-14",
        doubles.ny(2026, 12, 14, 9),
        doubles.ny(2026, 12, 14, 10),
      );
      final rules = rulesAt(
        const UnrestrictedEditPolicy<String>(),
        DateTime(2026, 12, 6, 12),
      );
      // Setup sanity: the in-memory store allows series though it holds
      // none, and answers null for the occurrence it does not hold.
      expect(plainStore.allowsSeries, isTrue);
      final noSeries = _NoSeriesStore();
      addTearDown(noSeries.dispose);
      expect(noSeries.allowsSeries, isFalse);
      expect(noSeries.storedSeries("standup"), isNotNull);
      expect(noSeries.storedEntry("standup@2026-12-14"), isNotNull);
      expect(
        noSeries.occurrenceEditOptions(
          CalendarOccurrenceEdit<String>(
            entry: entry,
            scope: CalendarEditScope.all,
          ),
          rules,
        ),
        isNull,
      );
      expect(
        noSeries.occurrenceDeleteOptions(
          CalendarOccurrenceDelete(
            id: "standup@2026-12-14",
            scope: CalendarEditScope.all,
          ),
          rules,
        ),
        isNull,
      );

      final opened = await cachingKind.open(<CalendarSeries<String>>[
        doubles.standup,
      ]);
      final caching = opened.store as CachingCalendarStore<String>;
      final shown = caching.storedEntry("standup@2026-12-14")!;
      final nyRules = rulesAt(
        const UnrestrictedEditPolicy<String>(),
        doubles.ny(2026, 12, 6, 12),
      );
      // Setup sanity: the store answers the occurrence before its dispose.
      expect(
        caching.occurrenceEditOptions(
          CalendarOccurrenceEdit<String>(
            entry: shown,
            scope: CalendarEditScope.all,
          ),
          nyRules,
        ),
        isNotNull,
      );
      doubles.disposeStore(caching);
      expect(
        caching.occurrenceEditOptions(
          CalendarOccurrenceEdit<String>(
            entry: shown,
            scope: CalendarEditScope.all,
          ),
          nyRules,
        ),
        isNull,
      );
      expect(
        caching.occurrenceDeleteOptions(
          CalendarOccurrenceDelete(
            id: "standup@2026-12-14",
            scope: CalendarEditScope.all,
          ),
          nyRules,
        ),
        isNull,
      );
    });
  });

  group("OO4 a repeat stated from the occurrence on is written from it, and "
      "refused where the series written would not make its date", () {
    /// Mondays from 2026-12-07 ending after four.
    CalendarSeries<String> fourMondays() {
      return doubles.weekly(ending: CalendarRecurrenceEnd.afterCount(4));
    }

    /// The dates of the occurrences [store] shows from 2026-12-14 to
    /// 2027-01-31, as day numbers.
    List<int> datesFrom(CalendarStore<String> store, [int from = 14]) {
      return <int>[
        for (final shown in store.entriesBetween(
          doubles.date(2026, 12, from),
          doubles.date(2027, 1, 31),
        ))
          if (shown.entry.occurrenceKey != null)
            CalendarDates.dayNumber(shown.entry.start),
      ];
    }

    for (final kind in <StoreKind>[memoryKind, cachingKind]) {
      test("over ${kind.name}", () async {
        final rules = rulesAt(
          const UnrestrictedEditPolicy<String>(),
          doubles.ny(2026, 12, 6, 12),
        );
        Future<CalendarSeriesWrite<String>> write(
          CalendarStore<String> store,
          String id,
          CalendarEditScope scope,
          CalendarRecurrenceRule rule,
          CalendarRecurrenceEnd ending, {
          bool repeatFromOccurrence = true,
          DateTime? start,
          CalendarSeriesRules<String>? under,
        }) {
          final shown = store.storedEntry(id)!;
          return store.updateOccurrences(
            CalendarOccurrenceEdit<String>(
              entry: retitled(
                shown,
                start: start,
                end: start?.add(const Duration(hours: 1)),
              ),
              scope: scope,
              rule: rule,
              ending: ending,
              repeatFromOccurrence: repeatFromOccurrence,
            ),
            under ?? rules,
          );
        }

        final mondaysToThursdays = <int>[
          dayOf(2026, 12, 14),
          dayOf(2026, 12, 16),
          dayOf(2026, 12, 21),
        ];

        // Mondays and Wednesdays ending after three, from 2026-12-14.
        var store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        var written = await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.thisAndFollowing,
          mondaysAndWednesdays,
          CalendarRecurrenceEnd.afterCount(3),
        );
        expect(written.series.last.ending, CalendarRecurrenceEnd.afterCount(3));
        expect(datesFrom(store), mondaysToThursdays);
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        written = await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.all,
          mondaysAndWednesdays,
          CalendarRecurrenceEnd.afterCount(3),
        );
        expect(written.series.single.id, "standup");
        expect(
          written.series.single.ending,
          CalendarRecurrenceEnd.afterCount(5),
        );
        expect(datesFrom(store), mondaysToThursdays);

        // The occurrence moved to Tuesday 2026-12-15 with Tuesdays and
        // Thursdays ending after three.
        final tuesdaysAndThursdays = CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1, 3]),
        );
        for (final scope in <CalendarEditScope>[
          CalendarEditScope.thisAndFollowing,
          CalendarEditScope.all,
        ]) {
          store = (await kind.open(<CalendarSeries<String>>[
            fourMondays(),
          ])).store;
          await write(
            store,
            "standup@2026-12-14",
            scope,
            tuesdaysAndThursdays,
            CalendarRecurrenceEnd.afterCount(3),
            start: doubles.ny(2026, 12, 15, 9),
          );
          expect(datesFrom(store, 15), <int>[
            dayOf(2026, 12, 15),
            dayOf(2026, 12, 17),
            dayOf(2026, 12, 22),
          ], reason: scope.name);
        }

        // Every second Monday ending after three, from 2026-12-14.
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.thisAndFollowing,
          everySecondMonday,
          CalendarRecurrenceEnd.afterCount(3),
        );
        expect(datesFrom(store), <int>[
          dayOf(2026, 12, 14),
          dayOf(2026, 12, 28),
          dayOf(2027, 1, 11),
        ]);
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        final held = store.storedSeries("standup");
        await expectLater(
          write(
            store,
            "standup@2026-12-14",
            CalendarEditScope.all,
            everySecondMonday,
            CalendarRecurrenceEnd.afterCount(3),
          ),
          throwsA(
            isA<ArgumentError>().having(
              (error) {
                return error.name;
              },
              "name",
              "edit",
            ),
          ),
        );
        expect(store.storedSeries("standup"), held);
        expect(
          store
              .occurrenceEditOptions(
                CalendarOccurrenceEdit<String>(
                  entry: store.storedEntry("standup@2026-12-14")!,
                  scope: CalendarEditScope.all,
                  rule: everySecondMonday,
                  ending: CalendarRecurrenceEnd.afterCount(3),
                  repeatFromOccurrence: true,
                ),
                rules,
              )!
              .scopes,
          <CalendarEditScope>{CalendarEditScope.thisAndFollowing},
        );

        // The same from 2026-12-21, in phase with the series' first date.
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        await write(
          store,
          "standup@2026-12-21",
          CalendarEditScope.all,
          everySecondMonday,
          CalendarRecurrenceEnd.afterCount(3),
        );
        expect(datesFrom(store, 7), <int>[
          dayOf(2026, 12, 7),
          dayOf(2026, 12, 21),
          dayOf(2027, 1, 4),
          dayOf(2027, 1, 18),
        ]);

        // From the occurrence the lock closes, today's at 09:01.
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        await expectLater(
          write(
            store,
            "standup@2026-12-14",
            CalendarEditScope.thisAndFollowing,
            mondaysAndWednesdays,
            CalendarRecurrenceEnd.afterCount(3),
            under: rulesAt(
              const HistoryLockPolicy<String>(lockEarlierToday: true),
              doubles.ny(2026, 12, 14, 9, 1),
            ),
          ),
          throwsA(
            isA<ArgumentError>().having(
              (error) {
                return error.name;
              },
              "name",
              "edit",
            ),
          ),
        );

        // An ending on a date is stored as given, and one before the
        // occurrence's date is refused.
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        written = await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.all,
          mondaysAndWednesdays,
          CalendarRecurrenceEnd.onDate(doubles.date(2026, 12, 23)),
        );
        expect(
          written.series.single.ending,
          CalendarRecurrenceEnd.onDate(doubles.date(2026, 12, 23)),
        );
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        await expectLater(
          write(
            store,
            "standup@2026-12-14",
            CalendarEditScope.all,
            mondaysAndWednesdays,
            CalendarRecurrenceEnd.onDate(doubles.date(2026, 12, 9)),
          ),
          throwsA(
            isA<ArgumentError>().having(
              (error) {
                return error.name;
              },
              "name",
              "edit",
            ),
          ),
        );

        // Without the field, as at base: the count from the series' first
        // date, and every second Monday in phase with it.
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        written = await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.all,
          mondaysAndWednesdays,
          CalendarRecurrenceEnd.afterCount(3),
          repeatFromOccurrence: false,
        );
        expect(
          written.series.single.ending,
          CalendarRecurrenceEnd.afterCount(3),
        );
        store = (await kind.open(<CalendarSeries<String>>[
          fourMondays(),
        ])).store;
        await write(
          store,
          "standup@2026-12-14",
          CalendarEditScope.all,
          everySecondMonday,
          CalendarRecurrenceEnd.afterCount(3),
          repeatFromOccurrence: false,
        );
        expect(datesFrom(store, 7), <int>[
          dayOf(2026, 12, 7),
          dayOf(2026, 12, 21),
          dayOf(2027, 1, 4),
        ]);
      });
    }

    test("the edit refuses the field with no rule and with no ending", () {
      final entry = doubles.timedEntry(
        "standup@2026-12-14",
        doubles.ny(2026, 12, 14, 9),
        doubles.ny(2026, 12, 14, 10),
      );
      final refused = throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "repeatFromOccurrence",
        ),
      );
      expect(() {
        CalendarOccurrenceEdit<String>(
          entry: entry,
          scope: CalendarEditScope.all,
          ending: CalendarRecurrenceEnd.afterCount(3),
          repeatFromOccurrence: true,
        );
      }, refused);
      expect(() {
        CalendarOccurrenceEdit<String>(
          entry: entry,
          scope: CalendarEditScope.all,
          rule: mondaysAndWednesdays,
          repeatFromOccurrence: true,
        );
      }, refused);
      // Setup sanity: the edit takes the field with both given.
      expect(
        CalendarOccurrenceEdit<String>(
          entry: entry,
          scope: CalendarEditScope.all,
          rule: mondaysAndWednesdays,
          ending: CalendarRecurrenceEnd.afterCount(3),
          repeatFromOccurrence: true,
        ).repeatFromOccurrence,
        isTrue,
      );
    });
  });

  test("OO5 the edit options' ending is the series' ending from the "
      "occurrence on, counted as the write counts it, at the same cost "
      "early and late", () async {
    final rules = rulesAt(
      const UnrestrictedEditPolicy<String>(),
      doubles.ny(2026, 12, 6, 12),
    );

    /// The options of a title change of [id] over a store holding
    /// [series].
    Future<CalendarOccurrenceEditOptions> optionsOf(
      CalendarSeries<String> series,
      String id,
    ) async {
      final store = (await memoryKind.open(<CalendarSeries<String>>[
        series,
      ])).store;
      return store.occurrenceEditOptions(
        CalendarOccurrenceEdit<String>(
          entry: retitled(store.storedEntry(id)!),
          scope: CalendarEditScope.all,
        ),
        rules,
      )!;
    }

    final ten = doubles.weekly(ending: CalendarRecurrenceEnd.afterCount(10));
    final options = await optionsOf(ten, "standup@2026-12-21");
    expect(options.ending, CalendarRecurrenceEnd.afterCount(8));
    expect(options.rule, ten.rule);
    final store = (await memoryKind.open(<CalendarSeries<String>>[ten])).store;
    final written = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: retitled(store.storedEntry("standup@2026-12-21")!),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      rules,
    );
    expect(written.series.last.ending, options.ending);

    final never = doubles.weekly();
    expect(
      (await optionsOf(never, "standup@2026-12-21")).ending,
      const CalendarRecurrenceEnd.never(),
    );
    final until = doubles.weekly(
      ending: CalendarRecurrenceEnd.onDate(doubles.date(2027, 1, 31)),
    );
    expect((await optionsOf(until, "standup@2026-12-21")).ending, until.ending);

    final thousand = doubles.weekly(
      ending: CalendarRecurrenceEnd.afterCount(1000),
    );
    final thousandStore = (await memoryKind.open(<CalendarSeries<String>>[
      thousand,
    ])).store;
    final endings = <CalendarRecurrenceEnd>[];
    final periods = <int>[];
    for (final occurrence in const <int>[3, 500]) {
      final date = doubles.date(2026, 12, 7 + 7 * (occurrence - 1));
      final id = CalendarOccurrenceKey(seriesId: "standup", date: date).entryId;
      final edit = CalendarOccurrenceEdit<String>(
        entry: retitled(thousandStore.storedEntry(id)!),
        scope: CalendarEditScope.all,
      );
      final before = debugRecurrencePeriodCount;
      endings.add(thousandStore.occurrenceEditOptions(edit, rules)!.ending);
      periods.add(debugRecurrencePeriodCount - before);
    }
    expect(endings, <CalendarRecurrenceEnd>[
      CalendarRecurrenceEnd.afterCount(998),
      CalendarRecurrenceEnd.afterCount(501),
    ]);
    expect(periods.last, periods.first);
  });
}

/// The cost of a computation: the occurrence dates it examined and the
/// recurrence periods.
typedef SeriesEditOutcome = ({int builds, int periods});

/// A host's store of no series writes over an in-memory store holding
/// `standup`: it answers the series and its occurrences, but its
/// [allowsSeries] is false.
final class _NoSeriesStore extends MemoryCalendarStore<String> {
  _NoSeriesStore()
    : super(
        series: <CalendarSeries<String>>[doubles.standup],
        zone: doubles.newYork,
      );

  @override
  bool get allowsSeries {
    return false;
  }
}
