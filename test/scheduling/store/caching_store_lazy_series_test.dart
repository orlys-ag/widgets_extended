/// The cost of the caching store's series reads over a series source: a
/// read answering a series otherwise than `==` to the store's copy costs
/// the expansion of its own days, whatever the days the store holds.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugUnansweredRecordExamineCount;

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

/// A daily rule declaring no `==`, so each of its series compares by its
/// other fields and the rule's identity.
final class OpaqueDaily extends CalendarRecurrenceRule {
  const OpaqueDaily();

  @override
  int? firstDayFrom(int first, int day) {
    return day < first ? first : day;
  }
}

/// The day number of 2027-01-14, the first day of the block of 32 days
/// numbered 651.
const int block651 = 20832;

/// The date of the day numbered [day].
DateTime dayOf(int day) {
  return CalendarDates.dateOfDayNumber(day);
}

/// A source answering within the call, on each read, ten daily series `s0`
/// to `s9` built anew, each of the payload counting the series reads
/// answered, the last read's in [answered].
final class TenSeries {
  TenSeries() {
    source
      ..answersNow = true
      ..seriesOf = (read) {
        reads++;
        return answered = <CalendarSeries<String>>[
          for (var i = 0; i < 10; i++)
            weekly(
              id: "s$i",
              first: date(2020, 1, 1),
              rule: const OpaqueDaily(),
            ).copyWith(payload: "$reads"),
        ];
      };
  }

  final HeldZonedSeriesSource source = HeldZonedSeriesSource();

  /// The series reads answered.
  int reads = 0;

  /// The series the last read answered.
  List<CalendarSeries<String>> answered = <CalendarSeries<String>>[];
}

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

/// A source answering within the call, on each read, the series
/// [series] holds.
HeldZonedSeriesSource scripted(List<CalendarSeries<String>> Function() series) {
  return HeldZonedSeriesSource()
    ..answersNow = true
    ..seriesOf = (read) {
      return series();
    };
}

/// A store over a source answering within the call from [script], with
/// the announcements of [changes], counting its notifications and keeping
/// its stale reports and the days of each read it sent.
final class Watched {
  Watched(List<CalendarSeries<String>> Function() script)
    : source = scripted(script) {
    store = seriesStoreOf(source, changes: changes.stream);
    store
      ..addListener(() {
        notifications++;
      })
      ..addStaleDaysListener((days) {
        stale.add("$days");
      });
    addTearDown(changes.close);
  }

  final HeldZonedSeriesSource source;
  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>.broadcast(sync: true);
  late final CachingCalendarStore<String> store;
  int notifications = 0;
  final List<String> stale = <String>[];

  /// The days of each read the store sent, in order.
  List<String> get reads {
    return <String>[for (final read in source.readsNow) "$read"];
  }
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

    final ten = TenSeries();
    final store = seriesStoreOf(ten.source);
    store.prefetch(dayOf(block651 - 60), dayOf(block651 - 2));
    final before = debugOccurrenceBuildCount;
    store.prefetch(dayOf(block651 - 1), dayOf(block651 - 1));
    expect(debugOccurrenceBuildCount - before, 10);
  }, skip: true);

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
}
