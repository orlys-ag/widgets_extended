/// The cost of the caching store's series reads over a series source: a
/// read answering a series otherwise than `==` to the store's copy costs
/// the expansion of its own days, whatever the days the store holds.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugUnansweredRecordExamineCount;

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
}
