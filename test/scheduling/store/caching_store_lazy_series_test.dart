/// The cost of the caching store's series reads over a series source: a
/// read answering a series otherwise than `==` to the store's copy costs
/// the expansion of its own days, whatever the days the store holds.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show
        debugSeriesBlockExamineCount,
        debugSeriesDerivationCount,
        debugUnansweredRecordExamineCount;

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

/// A source answering within the call, on each read, of the series `w0`
/// to `w4`, each on one weekday from Monday to Friday from its first in
/// 2020, and `gone`, daily from 2020-01-01, those making an occurrence on
/// the read's days but the ids [left] out.
final class WeekdaySeries {
  WeekdaySeries() {
    source
      ..answersNow = true
      ..seriesOf = (read) {
        final days = daysOf(read);
        return <CalendarSeries<String>>[
          for (final series in all)
            if (!left.contains(series.id) &&
                series.occurrencesBetween(days.first, days.last).isNotEmpty)
              series,
        ];
      };
  }

  final HeldZonedSeriesSource source = HeldZonedSeriesSource();

  /// The series the source holds.
  final List<CalendarSeries<String>> all = <CalendarSeries<String>>[
    for (var i = 0; i < 5; i++)
      weekly(
        id: "w$i",
        first: date(2020, 1, 1 + (i - 2) % 7),
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(<int>[i]),
        ),
      ),
    weekly(
      id: "gone",
      first: date(2020, 1, 1),
      rule: CalendarDailyRecurrence(),
    ),
  ];

  /// The series the source leaves out of its answers.
  final Set<String> left = <String>{};
}

/// The days from [first] to [last].
Iterable<DateTime> daysFrom(DateTime first, DateTime last) sync* {
  for (
    var day = CalendarDates.dayNumber(first);
    day <= CalendarDates.dayNumber(last);
    day++
  ) {
    yield dayOf(day);
  }
}

void main() {
  ensureZones();

  test("CSL1 a one-day read answering ten series as new values costs its "
      "own days whatever the days held", () {
    final rises = <int>[];
    final held =
        <({TenSeries ten, CachingCalendarStore<String> store, int n})>[];
    for (final n in <int>[60, 600, 1800]) {
      final ten = TenSeries();
      final store = seriesStoreOf(ten.source);
      store.prefetch(dayOf(block651 - n), dayOf(block651 - 1));
      expect(ten.source.seriesReadsNow, hasLength(1));
      final before = debugOccurrenceBuildCount;
      store.prefetch(dayOf(block651), dayOf(block651));
      rises.add(debugOccurrenceBuildCount - before);
      expect(ten.source.seriesReadsNow, hasLength(2));
      held.add((ten: ten, store: store, n: n));
    }
    expect(rises, <int>[10, 10, 10]);
    for (final (:ten, :store, :n) in held) {
      for (var day = block651 - n; day <= block651; day++) {
        final shown = store.entriesBetween(dayOf(day), dayOf(day));
        expect(shown, hasLength(10), reason: "day $day of $n held");
        for (final one in shown) {
          expect(one.entry.payload, "2", reason: "day $day of $n held");
        }
      }
      for (var i = 0; i < 10; i++) {
        expect(store.storedSeries("s$i"), same(ten.answered[i]));
      }
    }

    final freshRises = <int>[];
    for (final n in <int>[60, 600, 1800]) {
      final ten = TenSeries(freshRules: true);
      final store = seriesStoreOf(ten.source);
      store.prefetch(dayOf(block651 - n), dayOf(block651 - 1));
      final first = ten.answered;
      final before = debugOccurrenceBuildCount;
      store.prefetch(dayOf(block651), dayOf(block651));
      freshRises.add(debugOccurrenceBuildCount - before);
      expect(ten.answered.first == first.first, isFalse);
      expect(
        ten.answered.first.copyWith(rule: first.first.rule),
        first.first,
      );
      for (var day = block651 - n; day <= block651; day++) {
        expect(
          store.entriesBetween(dayOf(day), dayOf(day)),
          hasLength(10),
          reason: "day $day of $n held",
        );
      }
      for (var i = 0; i < 10; i++) {
        expect(store.storedSeries("s$i"), same(ten.answered[i]));
      }
    }
    expect(freshRises, <int>[10, 10, 10]);

    final ten = TenSeries();
    final store = seriesStoreOf(ten.source);
    store.prefetch(dayOf(block651 - 60), dayOf(block651 - 2));
    final before = debugOccurrenceBuildCount;
    store.prefetch(dayOf(block651 - 1), dayOf(block651 - 1));
    expect(debugOccurrenceBuildCount - before, 10);
  });

  test("CSL2 a read leaving records unanswered examines the entries on its "
      "filled days alone", () {
    final friday = CalendarDates.dayNumber(date(2027, 1, 15));
    final saturday = friday + 1;
    final tuesday = CalendarDates.dayNumber(date(2027, 1, 12));
    final rises = <int>[];
    final held =
        <({WeekdaySeries series, CachingCalendarStore<String> store, int n})>[];
    for (final n in <int>[60, 1800]) {
      final series = WeekdaySeries();
      final store = seriesStoreOf(series.source);
      store.prefetch(dayOf(friday - n + 1), dayOf(friday));
      expect(store.storedSeries("gone"), isNotNull);
      series.left.add("gone");
      final before = debugUnansweredRecordExamineCount;
      store.prefetch(dayOf(saturday), dayOf(saturday));
      rises.add(debugUnansweredRecordExamineCount - before);
      held.add((series: series, store: store, n: n));
    }
    expect(rises, <int>[0, 0]);
    for (final (:series, :store, :n) in held) {
      expect(store.storedSeries("gone"), isNull, reason: "$n held");
      expect(
        <String>[
          for (final shown in store.entriesBetween(
            dayOf(friday - n + 1),
            dayOf(saturday),
          ))
            if (shown.entry.occurrenceKey?.seriesId == "gone") shown.entry.id!,
        ],
        isEmpty,
        reason: "$n held",
      );
      for (var i = 0; i < 5; i++) {
        expect(store.storedSeries("w$i"), same(series.all[i]));
      }
    }

    final tuesdayRises = <int>[];
    for (final (:series, :store, n: _) in held) {
      series.left.add("w1");
      final before = debugUnansweredRecordExamineCount;
      store
        ..invalidate(dayOf(tuesday), dayOf(tuesday))
        ..prefetch(dayOf(tuesday), dayOf(tuesday));
      tuesdayRises.add(debugUnansweredRecordExamineCount - before);
    }
    expect(tuesdayRises, <int>[1, 1]);
    for (final (:series, :store, :n) in held) {
      expect(store.storedSeries("w1"), isNull, reason: "$n held");
      for (final i in <int>[0, 2, 3, 4]) {
        expect(store.storedSeries("w$i"), same(series.all[i]));
      }
    }
  });

  test("CSL10 a read failing its answer's check tests no record it leaves "
      "unanswered", () async {
    final errors = recordReportedErrors();
    final throwing = weekly(
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 13))),
    );
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[throwing]);
    await settle();
    expect(store.storedSeries("standup"), same(throwing));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer(
      entries: <CalendarEntry<String>>[
        timedEntry(
          "other@2026-12-15",
          ny(2026, 12, 15, 9),
          ny(2026, 12, 15, 10),
        ),
      ],
      series: <CalendarSeries<String>>[
        weekly(
          id: "other",
          first: date(2026, 12, 15),
          rule: CalendarDailyRecurrence(),
        ),
      ],
    );
    await settle();
    expect(errors, isEmpty);
    expect(store.storedSeries("standup"), same(throwing));
    expect(store.readFailed(date(2026, 12, 14)), isTrue);
  });

  test("CSL3 a derived block answers an occurrence crossing a block's edge "
      "as the record makes it", () {
    CalendarSeries<String> night({
      String title = "A",
      Map<DateTime, CalendarOccurrenceChange<String>> changes =
          const <DateTime, Never>{},
    }) {
      return weekly(
        id: "night",
        first: date(2026, 12, 16),
        hour: 20,
        lengthMinutes: 600,
        title: title,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(<int>[2]),
        ),
        changes: changes,
      );
    }

    final moved = night(
      title: "B",
      changes: <DateTime, CalendarOccurrenceChange<String>>{
        date(2027, 1, 13): CalendarOccurrenceChange<String>(
          times: (
            start: ny(2027, 1, 8, 10),
            end: ny(2027, 1, 8, 11),
            isAllDay: false,
          ),
        ),
      },
    );
    CachingCalendarStore<String> held(CalendarSeries<String> later) {
      var series = night();
      final store = seriesStoreOf(
        scripted(() {
          return <CalendarSeries<String>>[series];
        }),
      );
      store.prefetch(date(2027, 1, 6), date(2027, 1, 20));
      series = later;
      store.prefetch(date(2027, 1, 21), date(2027, 1, 27));
      return store;
    }

    final retitled = held(night(title: "B"));
    expect(
      <String>[
        for (final shown in retitled.entriesOn(date(2027, 1, 14)))
          "${shown.id} ${shown.entry.title}",
      ],
      <String>["night@2027-01-13 B"],
    );

    final movedOff = held(moved);
    expect(movedOff.entriesOn(date(2027, 1, 14)), isEmpty);
    expect(movedOff.storedEntry("night@2027-01-13")?.start, ny(2027, 1, 8, 10));

    final byId = held(moved);
    expect(byId.storedEntry("night@2027-01-13")?.start, ny(2027, 1, 8, 10));
  });

  group("CSL4 a store that derives late ends each operation as one that "
      "derived every block first", () {
    final daily = weekly(
      id: "daily",
      minute: 30,
      rule: CalendarDailyRecurrence(),
    );
    final dailyB = weekly(
      id: "daily",
      minute: 30,
      title: "D2",
      rule: CalendarDailyRecurrence(),
    );
    final tuesdays = weekly(
      first: date(2026, 12, 8),
      rule: CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[1])),
    );
    final edit = timedEntry(
      "standup@2026-12-08",
      ny(2026, 12, 8, 9),
      ny(2026, 12, 8, 10),
    );
    final monday = timedEntry(
      "standup@2026-12-07",
      ny(2026, 12, 7, 9),
      ny(2026, 12, 7, 10),
    );

    /// The two stores over one script: each holds 2026-12-07 to 2026-12-27,
    /// then reads 2026-12-28 to 2027-01-03 answering `standup` on Tuesdays
    /// and `daily` retitled; the eager one then reads every day held.
    ({
      Watched late,
      Watched eager,
      void Function(List<CalendarSeries<String>>) answer,
    })
    pair() {
      var series = <CalendarSeries<String>>[standup, daily];
      List<CalendarSeries<String>> script() {
        return series;
      }

      final late = Watched(script);
      final eager = Watched(script);
      for (final one in <Watched>[late, eager]) {
        one.store.prefetch(date(2026, 12, 7), date(2026, 12, 27));
      }
      series = <CalendarSeries<String>>[tuesdays, dailyB];
      for (final one in <Watched>[late, eager]) {
        one.store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
      }
      eager.store.entriesBetween(date(2026, 12, 7), date(2027, 1, 3));
      return (
        late: late,
        eager: eager,
        answer: (value) {
          series = value;
        },
      );
    }

    /// What [store] shows, holds and visits over every day it may hold.
    Map<String, Object?> stateOf(CachingCalendarStore<String> store) {
      final first = date(2026, 11, 29);
      final last = date(2027, 1, 5);
      final booked = <CalendarEntry<String>>{};
      store.visitBooked(<CalendarResource>{stylistA}, first, last, (entry) {
        booked.add(entry);
        return false;
      });
      final visited = <CalendarEntry<String>>[];
      store.visitEntries(first, last, (entry) {
        visited.add(entry);
        return false;
      });
      return <String, Object?>{
        for (final day in daysFrom(first, last))
          "$day": <Object>[store.entriesOn(day), store.isStale(day)],
        "standup": store.storedSeries("standup"),
        "daily": store.storedSeries("daily"),
        "booked": booked,
        "visited": visited,
      };
    }

    final operations =
        <
          String,
          Future<Object?> Function(
            Watched one,
            void Function(List<CalendarSeries<String>>) answer,
          )
        >{
          "a series put": (one, answer) async {
            one.changes.add(CalendarSeriesPut<String>(weekly(title: "P")));
            return null;
          },
          "a series removed": (one, answer) async {
            one.changes.add(const CalendarSeriesRemoved<String>("standup"));
            return null;
          },
          "a read of week 1 leaving standup out": (one, answer) async {
            answer(<CalendarSeries<String>>[dailyB]);
            one.store
              ..invalidate(date(2026, 12, 7), date(2026, 12, 13))
              ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
            return null;
          },
          "an update of standup@2026-12-08": (one, answer) async {
            final write = await one.store.updateOccurrences(
              CalendarOccurrenceEdit<String>(
                entry: edit.copyWith(title: "Edited"),
                scope: CalendarEditScope.thisOccurrence,
              ),
              unrestricted,
            );
            return "${write.series}";
          },
          "a plain entry put under standup@2026-12-08": (one, answer) async {
            one.changes.add(
              CalendarEntryPut<String>(
                timedEntry(
                  "standup@2026-12-08",
                  ny(2026, 12, 8, 11),
                  ny(2026, 12, 8, 12),
                ),
              ),
            );
            return null;
          },
          "a zone set to Los Angeles": (one, answer) async {
            one.store.zone = losAngeles;
            return null;
          },
          "the edit options of standup@2026-12-07": (one, answer) async {
            return one.store.occurrenceEditOptions(
              CalendarOccurrenceEdit<String>(
                entry: monday,
                scope: CalendarEditScope.thisOccurrence,
              ),
              unrestricted,
            );
          },
          "the delete options of standup@2026-12-07": (one, answer) async {
            return one.store.occurrenceDeleteOptions(
              CalendarOccurrenceDelete(
                id: "standup@2026-12-07",
                scope: CalendarEditScope.thisOccurrence,
              ),
              unrestricted,
            );
          },
          "the conflicts under no overlaps": (one, answer) async {
            one.store.conflictPolicy = const NoOverlapsPolicy<String>();
            return <String>[
              for (final check in one.store.occurrenceConflictsBetween(
                date(2026, 12, 7),
                date(2027, 1, 3),
              ))
                "${check.key.entryId} ${check.start} ${check.end} "
                    "${check.problems.length}",
            ];
          },
        };

    for (final MapEntry(key: name, value: operation) in operations.entries) {
      test(name, () async {
        final (:late, :eager, :answer) = pair();
        final counts = <Watched, ({int notifications, int stale, int reads})>{
          for (final one in <Watched>[late, eager])
            one: (
              notifications: one.notifications,
              stale: one.stale.length,
              reads: one.reads.length,
            ),
        };
        final answers = <Object?>[];
        for (final one in <Watched>[late, eager]) {
          answers.add(await operation(one, answer));
          await settle();
        }
        expect(answers.first, answers.last);
        if (name == "the conflicts under no overlaps") {
          final named = answers.first! as List<String>;
          expect(named, isNotEmpty);
          for (final check in named.where((one) {
            return one.startsWith("standup@");
          })) {
            final day = DateTime.parse(check.substring(8, 18));
            expect(day.weekday, DateTime.tuesday, reason: check);
          }
        }
        expect(
          late.notifications - counts[late]!.notifications,
          eager.notifications - counts[eager]!.notifications,
        );
        expect(
          late.stale.sublist(counts[late]!.stale),
          eager.stale.sublist(counts[eager]!.stale),
        );
        expect(
          late.reads.sublist(counts[late]!.reads),
          eager.reads.sublist(counts[eager]!.reads),
        );
        expect(stateOf(late.store), stateOf(eager.store));
      });
    }
  });

  group("CSL8 a read leaving a series owed answers the days a zone change "
      "left open and unread as base", () {
    /// A store in New York showing 2026-12-01 to 2026-12-13, its read
    /// answered with [series], moved to Los Angeles.
    Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
    moved(CalendarSeries<String> series) async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      store.show(date(2026, 12, 1), date(2026, 12, 13));
      lastRead(source).answer(series: <CalendarSeries<String>>[series]);
      await settle();
      final reads = heldReadsOf(source).length;
      store.zone = losAngeles;
      final sent = heldReadsOf(source).sublist(reads);
      expect(
        <Object>[for (final read in sent) daysOf(read.read)],
        <Object>[
          (first: date(2026, 12, 1), last: date(2026, 12, 13)),
          (first: date(2026, 11, 30), last: date(2026, 11, 30)),
        ],
      );
      expect(store.isRead(date(2026, 11, 30)), isFalse);
      expect(store.isRead(date(2026, 12, 13)), isFalse);
      expect(store.isRead(date(2026, 12, 12)), isTrue);
      return (source: source, store: store);
    }

    test(
      "an occurrence on an open, unread day outside every read day",
      () async {
        CalendarSeries<String> late(String title) {
          return weekly(
            id: "late",
            first: date(2026, 11, 1),
            hour: 0,
            lengthMinutes: 30,
            title: title,
            rule: CalendarDailyRecurrence(),
          );
        }

        final (:source, :store) = await moved(late("A"));
        expect(
          <String>[
            for (final shown in store.entriesOn(date(2026, 11, 30))) shown.id,
          ],
          <String>["late@2026-12-01"],
        );
        final reads = heldReadsOf(source);
        reads[reads.length - 2].answer(
          series: <CalendarSeries<String>>[late("B")],
        );
        await settle();
        expect(store.entriesOn(date(2026, 11, 30)), isEmpty);
      },
    );

    test("an occurrence crossing from a read day of one block into an open, "
        "unread day of the next", () async {
      CalendarSeries<String> night(String title, {bool cancels = false}) {
        return weekly(
          id: "night",
          first: date(2026, 11, 1),
          hour: 22,
          lengthMinutes: 240,
          zone: losAngeles,
          title: title,
          rule: CalendarDailyRecurrence(),
          cancelled: <DateTime>[if (cancels) date(2026, 12, 12)],
        );
      }

      final (:source, :store) = await moved(night("A", cancels: true));
      expect(store.storedEntry("night@2026-12-12"), isNull);
      lastRead(source).answer(series: <CalendarSeries<String>>[night("B")]);
      await settle();
      expect(<String>[
        for (final shown in store.entriesOn(date(2026, 12, 13)))
          "${shown.id} ${shown.entry.title}",
      ], contains("night@2026-12-12 B"));
    });
  });

  group("CSL12 a value a read does not apply reports no throw over the read "
      "days outside the read that no later read filled", () {
    final throwing = weekly(
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
    );

    /// A store showing week 1 and holding 2026-12-21 to 2026-12-27, both
    /// read with no series, and the errors it reports.
    Future<
      ({
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
        List<Object> errors,
      })
    >
    held() async {
      final errors = recordReportedErrors();
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer();
      await settle();
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      return (source: source, store: store, errors: errors);
    }

    test("withheld", () async {
      final (:source, :store, :errors) = await held();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final withheld = lastRead(source);
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      lastRead(source).answer();
      await settle();
      withheld.answer(series: <CalendarSeries<String>>[throwing]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      expect(store.entriesOn(date(2026, 12, 14)), isEmpty);
      expect(errors, isEmpty);
    });

    test("failed check", () async {
      final (:source, :store, :errors) = await held();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      lastRead(source).answer(
        entries: <CalendarEntry<String>>[
          timedEntry(
            "standup@2026-12-14",
            ny(2026, 12, 14, 9),
            ny(2026, 12, 14, 10),
          ),
        ],
        series: <CalendarSeries<String>>[throwing],
      );
      await settle();
      expect(store.readFailed(date(2026, 12, 14)), isTrue);
      expect(store.storedSeries("standup"), isNull);
      expect(errors, isEmpty);
    });
  });

  group("CSL5 a derived block costs its derivation once, of the series it "
      "names", () {
    test("a range read, the reads after it and lookups by id", () {
      final store = TenSeries().held()
        ..show(date(2026, 12, 13), date(2026, 12, 19));
      final first = date(2026, 12, 13);
      final last = date(2026, 12, 19);
      final end = date(2026, 12, 20);
      var builds = debugOccurrenceBuildCount;
      var derivations = debugSeriesDerivationCount;
      var examines = debugSeriesBlockExamineCount;
      ({int builds, int derivations, int examines}) rise() {
        final risen = (
          builds: debugOccurrenceBuildCount - builds,
          derivations: debugSeriesDerivationCount - derivations,
          examines: debugSeriesBlockExamineCount - examines,
        );
        builds = debugOccurrenceBuildCount;
        derivations = debugSeriesDerivationCount;
        examines = debugSeriesBlockExamineCount;
        return risen;
      }

      store.entriesBetween(first, last);
      expect(rise(), (builds: 320, derivations: 10, examines: 11));
      final reads = <String, void Function()>{
        "entriesBetween": () {
          store.entriesBetween(first, last);
        },
        "entriesOn": () {
          store.entriesOn(first);
        },
        "dayHasShownEntries": () {
          expect(store.dayHasShownEntries(first), isTrue);
        },
        "visitBooked": () {
          store.visitBooked(<CalendarResource>{stylistA}, first, end, (_) {
            return false;
          });
        },
        "visitEntries": () {
          store.visitEntries(first, end, (_) {
            return false;
          });
        },
      };
      for (final MapEntry(key: name, value: read) in reads.entries) {
        read();
        expect(rise(), (builds: 0, derivations: 0, examines: 1), reason: name);
      }
      expect(store.storedEntry("s0@2026-12-14"), isNotNull);
      expect(rise(), (builds: 0, derivations: 0, examines: 0));
      expect(store.storedEntry("s0@2026-11-20"), isNotNull);
      expect(rise(), (builds: 28, derivations: 1, examines: 0));
      expect(store.storedEntry("s1@2027-02-01"), isNull);
      expect(rise(), (builds: 1, derivations: 0, examines: 0));
      expect(store.storedEntry("s1@2027-02-01"), isNull);
      expect(rise(), (builds: 0, derivations: 0, examines: 0));
    });

    test("a read answering the record's own values", () {
      final ten = TenSeries(keptFrom: 3);
      final store = ten.held();
      final before = debugOccurrenceBuildCount;
      store.prefetch(dayOf(block651 + 1), dayOf(block651 + 1));
      expect(ten.reads, 3);
      expect(debugOccurrenceBuildCount - before, 10);
    });

    test("a visit whose visitor reads another block", () {
      final store = TenSeries(
        night: weekly(
          id: "night",
          first: date(2020, 1, 1),
          hour: 22,
          lengthMinutes: 240,
          rule: const OpaqueDaily(),
        ),
      ).held();
      final visited = <String>[];
      store.visitBooked(
        <CalendarResource>{stylistA},
        date(2026, 12, 13),
        date(2026, 12, 20),
        (entry) {
          visited.add(entry.id!);
          if (entry.id == "night@2026-12-12") {
            store.entriesOn(date(2026, 11, 20));
          }
          return false;
        },
      );
      expect(visited, hasLength(78));
      expect(visited.toSet(), hasLength(78));
    });

    test("a read over a span of a hundred years", () {
      final store = TenSeries().held();
      final examines = debugSeriesBlockExamineCount;
      final shown = store.entriesBetween(date(2000, 1, 1), date(2100, 12, 31));
      expect(shown, hasLength(610));
      expect(debugSeriesBlockExamineCount - examines, lessThanOrEqualTo(33));
    });
  });

  test("CSL6 a read deriving a throwing block notifies nothing within its "
      "call", () async {
    final errors = recordReportedErrors();
    final throwing = weekly(
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 13))),
    );
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[throwing]);
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer();
    await settle();
    lastRead(source).answer(series: <CalendarSeries<String>>[throwing]);
    await settle();
    expect(errors, hasLength(1));
    var notifications = 0;
    final stale = <String>[];
    store
      ..addListener(() {
        notifications++;
      })
      ..addStaleDaysListener((days) {
        stale.add(
          "${CalendarDates.dayNumber(days.first!)}.."
          "${CalendarDates.dayNumber(days.last!)}",
        );
      });
    final reads = heldReadsOf(source).length;
    store.entriesOn(date(2026, 12, 14));
    expect(errors, hasLength(2));
    expect(notifications, 0);
    expect(stale, isEmpty);
    expect(store.isStale(date(2026, 12, 14)), isFalse);
    await settle();
    expect(stale, <String>[
      "${CalendarDates.dayNumber(date(2026, 12, 13))}.."
          "${CalendarDates.dayNumber(date(2026, 12, 20))}",
    ]);
    expect(store.isStale(date(2026, 12, 14)), isTrue);
    final sent = heldReadsOf(source);
    expect(sent, hasLength(reads + 1));
    expect(daysOf(sent.last.read), (
      first: date(2026, 12, 13),
      last: date(2026, 12, 13),
    ));
    store.entriesOn(date(2026, 12, 14));
    expect(errors, hasLength(2));
  });

  test("CSL7 a read leaving a series owed notifies though its other days "
      "hold the same occurrences", () {
    final source = scripted(() {
      return <CalendarSeries<String>>[
        // A rule instance of its own, so each read answers a new value.
        // ignore: prefer_const_constructors
        weekly(rule: OpaqueDaily()),
      ];
    });
    final store = seriesStoreOf(source)
      ..prefetch(date(2026, 12, 7), date(2026, 12, 13))
      ..prefetch(date(2026, 12, 14), date(2026, 12, 20))
      ..invalidate(date(2026, 12, 14), date(2026, 12, 20));
    List<CalendarShownEntry<String>> shown() {
      return store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20));
    }

    final before = shown();
    expect(before, hasLength(14));
    var notifications = 0;
    store.addListener(() {
      notifications++;
    });
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(notifications, 1);
    expect(shown(), before);
  });

  group("CSL9 a read owing a series already owed keeps the earlier value "
      "while a read or a write sent before it is in flight", () {
    CalendarSeries<String> d({
      String title = "d",
      Iterable<DateTime> cancelled = const <DateTime>[],
    }) {
      return weekly(
        id: "d",
        title: title,
        rule: CalendarDailyRecurrence(),
        cancelled: cancelled,
      );
    }

    final plain = timedEntry(
      "d@2026-12-08",
      ny(2026, 12, 22, 10),
      ny(2026, 12, 22, 11),
    );

    /// A store holding week 1 with [held], then with the reads E, R and L
    /// of the three weeks after it sent in [order], held.
    Future<({CachingCalendarStore<String> store, Map<String, HeldRead> reads})>
    sent(CalendarSeries<String> held, List<String> order) async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      store.prefetch(date(2026, 12, 7), date(2026, 12, 13));
      lastRead(source).answer(series: <CalendarSeries<String>>[held]);
      await settle();
      final weeks = <String, DateTime>{
        "E": date(2026, 12, 14),
        "R": date(2026, 12, 21),
        "L": date(2026, 12, 28),
      };
      final reads = <String, HeldRead>{};
      for (final name in order) {
        final first = weeks[name]!;
        store.prefetch(first, first.add(const Duration(days: 6)));
        reads[name] = lastRead(source);
      }
      return (store: store, reads: reads);
    }

    test("a read sent between the two owing reads", () async {
      final (:store, :reads) = await sent(d(), <String>["E", "R", "L"]);
      final cancels = d(cancelled: <DateTime>[date(2026, 12, 8)]);
      reads["E"]!.answer(series: <CalendarSeries<String>>[cancels]);
      await settle();
      reads["L"]!.answer(
        series: <CalendarSeries<String>>[cancels.copyWith(title: "B")],
      );
      await settle();
      reads["R"]!.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expect(store.storedEntry("d@2026-12-08"), plain);
      expect(
        <String>[
          for (final shown in store.entriesOn(date(2026, 12, 22)))
            if (shown.entry == plain) shown.id,
        ],
        <String>["d@2026-12-08"],
      );
    });

    test("a read sent before both owing reads", () async {
      final (:store, :reads) = await sent(
        d(cancelled: <DateTime>[date(2026, 12, 8)]),
        <String>["R", "E", "L"],
      );
      reads["E"]!.answer(series: <CalendarSeries<String>>[d()]);
      await settle();
      reads["L"]!.answer(
        series: <CalendarSeries<String>>[
          d(title: "B", cancelled: <DateTime>[date(2026, 12, 8)]),
        ],
      );
      await settle();
      reads["R"]!.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expect(store.storedEntry("d@2026-12-08"), isNull);
      expect(
        <String>[
          for (final shown in store.entriesOn(date(2026, 12, 22))) shown.id,
        ],
        <String>["d@2026-12-22"],
      );
    });

    /// A store whose source answers within the call, week 1 read with `d`
    /// and the plain entry `p`.
    ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
    answering(List<CalendarSeries<String>> Function() series) {
      final p = timedEntry("p", ny(2026, 12, 8, 9), ny(2026, 12, 8, 10));
      final source = scripted(series)
        ..entriesOf = (read) {
          return <CalendarEntry<String>>[
            if (daysOf(read).first == date(2026, 12, 7)) p,
          ];
        };
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
      return (source: source, store: store);
    }

    test("nothing in flight", () {
      var series = d();
      final (source: _, :store) = answering(() {
        return <CalendarSeries<String>>[series];
      });
      for (final (title, first) in <(String, DateTime)>[
        ("A1", date(2026, 12, 14)),
        ("A2", date(2026, 12, 21)),
      ]) {
        series = d(title: title);
        store.prefetch(first, first.add(const Duration(days: 6)));
      }
      final builds = debugOccurrenceBuildCount;
      final derivations = debugSeriesDerivationCount;
      store.entriesOn(date(2026, 12, 7));
      expect(debugOccurrenceBuildCount - builds, 6);
      expect(debugSeriesDerivationCount - derivations, 1);
    });

    test("a write in flight", () async {
      final rises = <int>[];
      final openingBuilds = <int>[];
      for (final answers in <bool>[false, true]) {
        var series = d();
        final (:source, :store) = answering(() {
          return <CalendarSeries<String>>[series];
        });
        // A day of block 653, which no call below derives, so the series
        // stays owed there through the reads after the owing ones.
        store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
        source.holdsWrites = true;
        unawaited(
          store
              .update(store.storedEntry("p")!.copyWith(title: "P2"))
              .then((_) {}, onError: (Object error) {}),
        );
        for (final (title, first) in <(String, DateTime)>[
          ("B1", date(2026, 12, 14)),
          ("B2", date(2026, 12, 21)),
          ("B3", date(2026, 12, 28)),
        ]) {
          series = d(title: title);
          store.prefetch(first, first.add(const Duration(days: 6)));
        }
        if (answers) {
          source.heldWrites.single.complete(source.replaced.single);
          await settle();
        }
        final derivations = debugSeriesDerivationCount;
        store.entriesOn(date(2026, 12, 7));
        rises.add(debugSeriesDerivationCount - derivations);
        store.entriesOn(date(2026, 12, 21));
        // A read opening 2027-01-04, in block 650, now derived: its own
        // day's expansion alone, the values later reads replaced being
        // expanded nowhere, whatever is in flight.
        final builds = debugOccurrenceBuildCount;
        store.prefetch(date(2027, 1, 4), date(2027, 1, 4));
        openingBuilds.add(debugOccurrenceBuildCount - builds);
      }
      expect(rises, <int>[1, 1]);
      expect(openingBuilds, <int>[1, 1]);
    });
  });

  test("CSL11 a pending occurrence a read leaves owed shows the derived "
      "entry on a day no read opened", () async {
    CalendarSeries<String> night(String title) {
      return weekly(
        id: "night",
        first: date(2026, 12, 16),
        hour: 20,
        lengthMinutes: 600,
        title: title,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(<int>[2]),
        ),
      );
    }

    var series = night("A");
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    })..holdsSeriesWrites = true;
    final store = seriesStoreOf(source)
      ..prefetch(date(2027, 1, 6), date(2027, 1, 13));
    unawaited(
      store
          .requestDelete("night@2027-01-13")
          .then((_) {}, onError: (Object error) {}),
    );
    await settle();
    expect(store.isPending("night@2027-01-13"), isTrue);
    series = night("B");
    store.prefetch(date(2027, 1, 21), date(2027, 1, 27));
    expect(
      <String>[
        for (final shown in store.entriesBetween(
          date(2027, 1, 14),
          date(2027, 1, 14),
        ))
          "${shown.id} ${shown.entry.title} ${shown.pending}",
      ],
      <String>["night@2027-01-13 B true"],
    );
  });

  test("CSL13 a value a later read replaces before any read reaches a "
      "block reports no throw there and leaves its days unmarked", () async {
    final errors = recordReportedErrors();
    var series = standup;
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source)
      ..show(date(2027, 1, 18), date(2027, 1, 24))
      ..prefetch(date(2027, 1, 25), date(2027, 1, 31))
      ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
    await settle();
    series = weekly(
      title: "V1",
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2027, 1, 1))),
    );
    var reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 16), date(2026, 11, 22));
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
    series = weekly(title: "V2");
    reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
    expect(
      <String>[
        for (final shown in store.entriesOn(date(2027, 1, 18)))
          "${shown.id} ${shown.entry.title}",
      ],
      <String>["standup@2027-01-18 V2"],
    );
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
  });

  test("CSL14 a read opening the day after a pending block reads nothing "
      "again for an earlier value's occurrence crossing into it", () {
    final night = weekly(
      id: "night",
      first: date(2026, 12, 1),
      hour: 22,
      lengthMinutes: 240,
      rule: CalendarDailyRecurrence(),
    );
    final cancels = night.copyWith(cancelled: <DateTime>[date(2026, 12, 12)]);
    var series = night;
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final stale = <String>[];
    final store = seriesStoreOf(source)
      ..addStaleDaysListener((days) {
        stale.add("$days");
      })
      ..prefetch(date(2026, 12, 6), date(2026, 12, 12));
    expect(store.storedEntry("night@2026-12-12"), isNotNull);
    series = cancels;
    store
      ..prefetch(date(2027, 1, 18), date(2027, 1, 24))
      ..prefetch(date(2026, 12, 13), date(2026, 12, 19));
    expect(stale, isEmpty);
    expect(store.isStale(date(2026, 12, 12)), isFalse);
    expect(source.readsNow, hasLength(3));
    for (final day in <DateTime>[date(2026, 12, 12), date(2026, 12, 13)]) {
      expect(<String>[
        for (final shown in store.entriesOn(day)) shown.id,
      ], isNot(contains("night@2026-12-12")));
    }
  });

  group("CSL15 an occurrence crossing into a block whose derivation throws "
      "is held as the block it starts in makes it, whichever block derives "
      "first", () {
    CalendarSeries<String> edge(String title, DateTime last) {
      return weekly(
        id: "edge",
        first: date(2026, 11, 7),
        hour: 22,
        lengthMinutes: 240,
        title: title,
        rule: ThrowsPastRule(CalendarDates.dayNumber(last)),
      );
    }

    for (final order in <List<DateTime>>[
      <DateTime>[date(2026, 12, 12), date(2026, 12, 13)],
      <DateTime>[date(2026, 12, 13), date(2026, 12, 12)],
    ]) {
      test("reading ${order.first} first", () async {
        final errors = recordReportedErrors();
        var series = edge("A", date(2030, 1, 1));
        final source = scripted(() {
          return <CalendarSeries<String>>[series];
        });
        final store = seriesStoreOf(source)
          ..prefetch(date(2026, 11, 2), date(2026, 12, 19));
        series = edge("B", date(2026, 12, 13));
        store
          ..invalidate(date(2026, 11, 2), date(2026, 11, 8))
          ..prefetch(date(2026, 11, 2), date(2026, 11, 8));
        for (final day in order) {
          store.entriesOn(day);
        }
        expect(errors.whereType<StateError>(), hasLength(1));
        for (final day in order) {
          expect(
            <String>[
              for (final shown in store.entriesOn(day))
                "${shown.id} ${shown.entry.title}",
            ],
            contains("edge@2026-12-12 B"),
            reason: "$day",
          );
        }
        expect(<String>[
          for (final shown in store.entriesOn(date(2026, 12, 19))) shown.id,
        ], isEmpty);
        await settle();
        expect(store.isStale(date(2026, 12, 13)), isTrue);
        expect(store.isStale(date(2026, 12, 12)), isFalse);
      });
    }
  });

  group("CSL16 an owed record's throw over the days a read opens is "
      "reported once, where the record test reaches it", () {
    final throwing = weekly(
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
    );

    /// A store holding week 1 read with `standup`, then 2026-12-14 to
    /// 2026-12-20 read with `throwing`, and the errors it reports.
    ({CachingCalendarStore<String> store, List<Object> errors}) owing() {
      final errors = recordReportedErrors();
      var series = <CalendarSeries<String>>[standup];
      final source = scripted(() {
        return series;
      });
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
      series = <CalendarSeries<String>>[throwing];
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      series = <CalendarSeries<String>>[];
      return (store: store, errors: errors);
    }

    test("a read opening its days whole", () {
      final (:store, :errors) = owing();
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      expect(store.storedSeries("standup"), isNull);
      expect(errors.whereType<StateError>(), hasLength(1));
    });

    test("a read filling the days of a held occurrence first", () {
      final (:store, :errors) = owing();
      store
        ..invalidate(date(2026, 12, 14), date(2026, 12, 14))
        ..prefetch(date(2026, 12, 14), date(2026, 12, 27));
      expect(store.storedSeries("standup"), isNull);
      expect(errors, isEmpty);
    });
  });

  group("CSL17 a read re-entering the store from a derivation's report has "
      "its value derived before the call reads the block", () {
    test("one block, read by entriesOn", () {
      final source = HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[standup];
        };
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      source.seriesOf = (read) {
        return <CalendarSeries<String>>[
          weekly(
            title: "B",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
          ),
        ];
      };
      store.prefetch(date(2026, 12, 7), date(2026, 12, 13));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          source.seriesOf = (read) {
            return <CalendarSeries<String>>[weekly(title: "C")];
          };
          store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
        }
      };
      final reads = source.readsNow.length;
      final shown = <String>[
        for (final one in store.entriesOn(date(2026, 12, 21)))
          "${one.id} ${one.entry.title}",
      ];
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(source.readsNow, hasLength(reads + 1));
      expect(shown, <String>["standup@2026-12-21 C"]);
      final examines = debugSeriesBlockExamineCount;
      final derivations = debugSeriesDerivationCount;
      expect(
        <String>[
          for (final one in store.entriesOn(date(2026, 12, 21)))
            "${one.id} ${one.entry.title}",
        ],
        <String>["standup@2026-12-21 C"],
      );
      // The block's lookup alone: the re-run left its mark at the last
      // generation, so no owed series is tested there again.
      expect(
        (
          examines: debugSeriesBlockExamineCount - examines,
          derivations: debugSeriesDerivationCount - derivations,
        ),
        (examines: 1, derivations: 0),
      );
      expect(store.storedSeries("standup")?.title, "C");
    });

    test("two blocks, read by one entriesBetween", () {
      final source = HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[standup];
        };
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      source.seriesOf = (read) {
        return <CalendarSeries<String>>[
          weekly(
            title: "B",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
          ),
        ];
      };
      store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          source.seriesOf = (read) {
            return <CalendarSeries<String>>[weekly(title: "C")];
          };
          store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = source.readsNow.length;
      final shown = <String>[
        for (final one in store.entriesBetween(
          date(2026, 12, 7),
          date(2026, 12, 27),
        ))
          "${one.id} ${one.entry.title}",
      ];
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(source.readsNow, hasLength(reads + 1));
      expect(shown, <String>["standup@2026-12-07 C", "standup@2026-12-21 C"]);
      expect(store.storedSeries("standup")?.title, "C");
    });

    test("a zone change with nothing in flight, carrying the owed value to "
        "the first call reading its block", () async {
      final x1 = weekly(id: "x", title: "X1");
      final throwing = weekly(
        title: "B",
        rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
      );
      final source = HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[standup, x1];
        };
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      source.seriesOf = (read) {
        return <CalendarSeries<String>>[throwing, x1];
      };
      store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          source.seriesOf = (read) {
            return <CalendarSeries<String>>[
              throwing,
              weekly(id: "x", title: "X2"),
            ];
          };
          source.answersNow = true;
          store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
          source.answersNow = false;
        }
      };
      final stale = <String>[];
      store.addStaleDaysListener((days) {
        stale.add("${days.first}..${days.last}");
      });
      final reads = source.readsNow.length;
      source.answersNow = false;
      store.zone = losAngeles;
      expect(errors, isEmpty);
      expect(source.readsNow, hasLength(reads));
      expect(
        <String>[
          for (final shown in store.entriesOn(date(2026, 12, 21)))
            if (shown.id.startsWith("x@")) "${shown.id} ${shown.entry.title}",
        ],
        <String>["x@2026-12-21 X2"],
      );
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(source.readsNow, hasLength(reads + 1));
      expect(store.storedSeries("x")?.title, "X2");
      expect(
        <String>[
          for (final shown in store.entriesOn(date(2026, 12, 7)))
            if (shown.id.startsWith("x@")) "${shown.id} ${shown.entry.title}",
        ],
        <String>["x@2026-12-07 X2"],
      );
      for (final read in heldReadsOf(source)) {
        read.answer(series: source.seriesOf(read.read));
      }
      await settle();
      expect(stale, isEmpty);
      expect(<bool>[
        for (var day = 21; day <= 27; day++)
          store.isStale(date(2026, 12, day)),
      ], everyElement(isFalse));
    });

    test("an announced put of the series, worked out before it applies while a read is in flight", () {
      var answer = <CalendarSeries<String>>[standup];
      final one = Watched(() {
        return answer;
      });
      one.store
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      answer = <CalendarSeries<String>>[
        weekly(
          title: "B",
          rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
        ),
      ];
      one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      one.source.answersNow = false;
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      one.source.answersNow = true;
      expect(one.source.reads, hasLength(1));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          answer = <CalendarSeries<String>>[weekly(title: "C")];
          one.store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = one.source.readsNow.length;
      one.changes.add(CalendarSeriesPut<String>(weekly(title: "P")));
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(one.source.readsNow, hasLength(reads + 1));
      expect(one.store.storedSeries("standup")?.title, "P");
      expect(
        <String>[
          for (final shown in one.store.entriesBetween(
            date(2026, 11, 23),
            date(2026, 12, 27),
          ))
            "${shown.id} ${shown.entry.title}",
        ],
        <String>["standup@2026-12-07 P", "standup@2026-12-21 P"],
      );
    });

    test("a series write's answer, worked out before it applies while a read is in flight", () async {
      var answer = <CalendarSeries<String>>[standup];
      final one = Watched(() {
        return answer;
      });
      one.store
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      answer = <CalendarSeries<String>>[
        weekly(
          title: "B",
          rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
        ),
      ];
      one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      one.source.answersNow = false;
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      one.source.answersNow = true;
      expect(one.source.reads, hasLength(1));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          answer = <CalendarSeries<String>>[weekly(title: "C")];
          one.store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = one.source.readsNow.length;
      await one.store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: timedEntry(
            "standup@2026-12-07",
            ny(2026, 12, 7, 9),
            ny(2026, 12, 7, 10),
          ).copyWith(title: "W"),
          scope: CalendarEditScope.all,
          rule: mondays,
        ),
        rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
      );
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(one.source.readsNow, hasLength(reads + 1));
      final record = one.store.storedSeries("standup")?.title;
      expect(
        <String>[
          for (final shown in one.store.entriesBetween(
            date(2026, 11, 23),
            date(2026, 12, 27),
          ))
            "${shown.id} ${shown.entry.title}",
        ],
        <String>["standup@2026-12-07 $record", "standup@2026-12-21 $record"],
      );
    });

    test("a zone change, worked out whole before it refiles while a read is in flight", () {
      final x1 = weekly(id: "x", title: "X1");
      final throwing = weekly(
        title: "B",
        rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
      );
      final source = HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[standup, x1];
        };
      final store = seriesStoreOf(source)
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      source.seriesOf = (read) {
        return <CalendarSeries<String>>[throwing, x1];
      };
      store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      source.answersNow = false;
      store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      source.answersNow = true;
      expect(source.reads, hasLength(1));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          source.seriesOf = (read) {
            return <CalendarSeries<String>>[
              throwing,
              weekly(id: "x", title: "X2"),
            ];
          };
          store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
          source.answersNow = false;
        }
      };
      final reads = source.readsNow.length;
      store.zone = losAngeles;
      expect(errors.whereType<StateError>(), hasLength(1));
      expect(source.readsNow, hasLength(reads + 1));
      expect(store.storedSeries("x")?.title, "X2");
      expect(
        <String>[
          for (final shown in store.entriesOn(date(2026, 12, 7)))
            if (shown.id.startsWith("x@")) "${shown.id} ${shown.entry.title}",
        ],
        <String>["x@2026-12-07 X2"],
      );
    });
  });

  group("CSL18 a change ending an owed value with nothing else in flight "
      "reports no throw of it", () {
    test("an announced put of the series with nothing in flight, ending the "
        "owed value unworked", () {
      var answer = <CalendarSeries<String>>[standup];
      final one = Watched(() {
        return answer;
      });
      one.store
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      answer = <CalendarSeries<String>>[
        weekly(
          title: "B",
          rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
        ),
      ];
      one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          answer = <CalendarSeries<String>>[weekly(title: "C")];
          one.store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = one.source.readsNow.length;
      one.changes.add(CalendarSeriesPut<String>(weekly(title: "P")));
      expect(errors.whereType<StateError>(), isEmpty);
      expect(one.source.readsNow, hasLength(reads));
      expect(one.store.storedSeries("standup")?.title, "P");
      expect(
        <String>[
          for (final shown in one.store.entriesBetween(
            date(2026, 11, 23),
            date(2026, 12, 27),
          ))
            "${shown.id} ${shown.entry.title}",
        ],
        <String>["standup@2026-12-07 P", "standup@2026-12-21 P"],
      );
    });

    test("a series write's answer with nothing else in flight, ending the "
        "owed value unworked", () async {
      var answer = <CalendarSeries<String>>[standup];
      final one = Watched(() {
        return answer;
      });
      one.store
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      answer = <CalendarSeries<String>>[
        weekly(
          title: "B",
          rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
        ),
      ];
      one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          answer = <CalendarSeries<String>>[weekly(title: "C")];
          one.store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = one.source.readsNow.length;
      await one.store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: timedEntry(
            "standup@2026-12-07",
            ny(2026, 12, 7, 9),
            ny(2026, 12, 7, 10),
          ).copyWith(title: "W"),
          scope: CalendarEditScope.all,
          rule: mondays,
        ),
        rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
      );
      expect(errors.whereType<StateError>(), isEmpty);
      expect(one.source.readsNow, hasLength(reads));
      final record = one.store.storedSeries("standup")?.title;
      expect(record, "W");
      expect(
        <String>[
          for (final shown in one.store.entriesBetween(
            date(2026, 11, 23),
            date(2026, 12, 27),
          ))
            "${shown.id} ${shown.entry.title}",
        ],
        <String>["standup@2026-12-07 $record", "standup@2026-12-21 $record"],
      );
    });
  });
}
