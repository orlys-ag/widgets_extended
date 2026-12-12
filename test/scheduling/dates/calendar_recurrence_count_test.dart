/// Recurrence rules' counts in the dates layer: each kind's `countBefore`
/// against a walk of its `firstDayFrom`, the default walk of a host's kind
/// and its refusal, and the periods a count examines.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart'
    show debugRecurrencePeriodCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

/// The day number of [year], [month] and [day], a date `DateTime.utc`
/// normalizes.
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day));
}

/// The day numbered [day] as "2026-03-02".
String isoOf(int day) {
  return CalendarDates.isoDate(CalendarDates.dateOfDayNumber(day));
}

/// The host kind: the Mondays of every other week, the weeks counted from
/// the one holding the series' first date, overriding `firstDayFrom` alone.
final class EveryOtherMonday extends CalendarRecurrenceRule {
  const EveryOtherMonday();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    final firstMonday = first - CalendarDates.weekdayColumnOfDay(first);
    final fortnights = (from - firstMonday + 13) ~/ 14;
    return firstMonday + fortnights * 14;
  }
}

/// [EveryOtherMonday] counting its `firstDayFrom` calls.
final class CountedEveryOtherMonday extends CalendarRecurrenceRule {
  CountedEveryOtherMonday();

  int asks = 0;

  @override
  int? firstDayFrom(int first, int day) {
    asks++;
    return const EveryOtherMonday().firstDayFrom(first, day);
  }
}

/// A host kind answering its first date to every ask.
final class AnswersFirst extends CalendarRecurrenceRule {
  const AnswersFirst();

  @override
  int? firstDayFrom(int first, int day) {
    return first;
  }
}

/// The mismatches of [rule]'s `countBefore`, for a series first on [first],
/// with a walk of its `firstDayFrom` at each of [days], ascending: the walk
/// steps once through the dates the rule makes from [first], keeping a
/// running count of those before each day checked. At most ten are listed.
List<String> mismatchesOf(
  CalendarRecurrenceRule rule,
  int first,
  Iterable<int> days,
) {
  final mismatches = <String>[];
  var next = rule.firstDayFrom(first, first);
  var made = 0;
  var previous = first - 1000000;
  for (final day in days) {
    expect(day, greaterThan(previous), reason: "days ascend");
    previous = day;
    while (next != null && next < day) {
      made++;
      next = rule.firstDayFrom(first, next + 1);
    }
    final count = rule.countBefore(first, day);
    if (count != made && mismatches.length < 10) {
      mismatches.add(
        "$rule from ${isoOf(first)} before ${isoOf(day)}: $count, "
        "the walk $made",
      );
    }
  }
  return mismatches;
}

/// The days from 30 before [first] to 1500 after it.
Iterable<int> spanOf(int first) sync* {
  for (var day = first - 30; day <= first + 1500; day++) {
    yield day;
  }
}

/// The firsts CN1 counts from, made or not by each rule.
final List<int> firsts = <int>[
  dayOf(1960, 2, 29),
  dayOf(2026, 1, 31),
  dayOf(2026, 12, 7),
];

/// The rules CN1 counts, each at intervals 1, 2 and 3.
List<CalendarRecurrenceRule> countedRules() {
  return <CalendarRecurrenceRule>[
    for (final interval in const <int>[1, 2, 3]) ...<CalendarRecurrenceRule>[
      CalendarDailyRecurrence(interval: interval),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0]),
        interval: interval,
      ),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
        interval: interval,
      ),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[1, 6]),
        interval: interval,
      ),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[1, 6], firstColumn: 6),
        interval: interval,
      ),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[4, 5, 6], firstColumn: 2),
        interval: interval,
      ),
      for (final day in const <int>[1, 28, 29, 30, 31])
        CalendarMonthlyRecurrence(day: day, interval: interval),
      for (final (weekday, ordinal) in const <(int, int)>[
        (0, 1),
        (3, 4),
        (4, 5),
        (2, -1),
        (6, -5),
      ])
        CalendarMonthlyWeekdayRecurrence(
          weekday: weekday,
          ordinal: ordinal,
          interval: interval,
        ),
      for (final (month, day) in const <(int, int)>[
        (1, 31),
        (2, 28),
        (2, 29),
        (12, 31),
      ])
        CalendarYearlyRecurrence(month: month, day: day, interval: interval),
    ],
  ];
}

/// The first date of 2000 that [rule] makes for a series first on it.
int firstDateIn2000(CalendarRecurrenceRule rule) {
  for (var day = dayOf(2000, 1, 1); day <= dayOf(2000, 12, 31); day++) {
    if (rule.firstDayFrom(day, day) == day) {
      return day;
    }
  }
  fail("$rule makes no date of 2000 as a series' first");
}

/// The difference of `debugRecurrencePeriodCount` around [rule]'s
/// `countBefore` for a series first on [first] before [day].
int periodsOf(CalendarRecurrenceRule rule, int first, int day) {
  final before = debugRecurrencePeriodCount;
  rule.countBefore(first, day);
  return debugRecurrencePeriodCount - before;
}

void main() {
  test("CN1 each kind's count equals a walk of its firstDayFrom at each day "
      "from 30 days before the first to 1500 after it", () {
    final rules = countedRules();
    // Setup sanity: five daily, weekly, monthly, monthly weekday and yearly
    // rules at each of three intervals.
    expect(rules, hasLength(60));
    final mismatches = <String>[
      for (final rule in rules)
        for (final first in firsts) ...mismatchesOf(rule, first, spanOf(first)),
    ];
    expect(mismatches, isEmpty);
  });

  test("CN2 the monthly kinds' and the yearly kind's counts past one repeat "
      "of their candidate periods equal the walk, and none counts a "
      "candidate of 275760", () {
    final rules = <({CalendarRecurrenceRule rule, bool yearly, int cycle})>[
      (rule: CalendarMonthlyRecurrence(day: 29), yearly: false, cycle: 4800),
      (
        rule: CalendarMonthlyRecurrence(day: 31, interval: 7),
        yearly: false,
        cycle: 4800,
      ),
      (
        rule: CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: 5),
        yearly: false,
        cycle: 4800,
      ),
      (
        rule: CalendarMonthlyWeekdayRecurrence(
          weekday: 6,
          ordinal: -5,
          interval: 7,
        ),
        yearly: false,
        cycle: 4800,
      ),
      (
        rule: CalendarYearlyRecurrence(month: 2, day: 29),
        yearly: true,
        cycle: 400,
      ),
      (
        rule: CalendarYearlyRecurrence(month: 2, day: 29, interval: 3),
        yearly: true,
        cycle: 400,
      ),
      (
        rule: CalendarYearlyRecurrence(month: 2, day: 29, interval: 100),
        yearly: true,
        cycle: 4,
      ),
      (
        rule: CalendarYearlyRecurrence(month: 2, day: 29, interval: 400),
        yearly: true,
        cycle: 1,
      ),
      (
        rule: CalendarYearlyRecurrence(month: 1, day: 31, interval: 3),
        yearly: true,
        cycle: 400,
      ),
    ];
    final mismatches = <String>[];
    for (final (:rule, :yearly, :cycle) in rules) {
      final first = firstDateIn2000(rule);
      final firstDate = CalendarDates.dateOfDayNumber(first);
      final interval = switch (rule) {
        CalendarMonthlyRecurrence(:final interval) => interval,
        CalendarMonthlyWeekdayRecurrence(:final interval) => interval,
        CalendarYearlyRecurrence(:final interval) => interval,
        _ => fail("$rule"),
      };
      final days = <int>{};
      var last = first;
      for (final period in <int>[
        cycle - 1,
        cycle,
        cycle + 1,
        2 * cycle + 1,
        5 * cycle + 3,
      ]) {
        final int start;
        final int end;
        if (yearly) {
          final year = firstDate.year + period * interval;
          start = dayOf(year, 1, 1);
          end = dayOf(year, 12, 31);
        } else {
          final month = firstDate.month - 1 + period * interval;
          start = dayOf(firstDate.year, month + 1, 1);
          end = dayOf(firstDate.year, month + 2, 0);
        }
        days.addAll(<int>[start, end]);
        final made = rule.firstDayFrom(first, start);
        if (made != null && made <= end) {
          days.addAll(<int>[made, made + 1]);
        }
        if (end > last) {
          last = end;
        }
      }
      for (var day = first; day <= last; day += 9973) {
        days.add(day);
      }
      mismatches.addAll(mismatchesOf(rule, first, days.toList()..sort()));
    }

    final pastLastYear = dayOf(275760, 6, 1);
    for (final rule in <CalendarRecurrenceRule>[
      CalendarMonthlyRecurrence(day: 1, interval: 4800),
      CalendarYearlyRecurrence(month: 3, day: 1, interval: 400),
    ]) {
      mismatches.addAll(
        mismatchesOf(rule, dayOf(2160, 3, 1), <int>[pastLastYear]),
      );
    }
    expect(mismatches, isEmpty);
  });

  test("CN3 a host kind's count, the default, equals the walk, and a kind "
      "answering a day before the one asked throws a StateError naming it", () {
    final mismatches = <String>[
      for (final first in firsts)
        ...mismatchesOf(const EveryOtherMonday(), first, spanOf(first)),
    ];
    expect(mismatches, isEmpty);

    final first = dayOf(2026, 12, 7);
    expect(
      () {
        return const AnswersFirst().countBefore(first, first + 10);
      },
      throwsA(
        isA<StateError>().having(
          (error) {
            return error.message;
          },
          "message",
          contains("AnswersFirst"),
        ),
      ),
    );
  });

  test("CN4 every kind counts 0 before a day on or before the first, and the "
      "default asks a host kind nothing there", () {
    final zeros = <String>[];
    for (final rule in <CalendarRecurrenceRule>[
      ...countedRules(),
      const EveryOtherMonday(),
    ]) {
      for (final first in firsts) {
        for (final day in <int>[first, first - 5]) {
          final count = rule.countBefore(first, day);
          if (count != 0) {
            zeros.add(
              "$rule from ${isoOf(first)} before ${isoOf(day)}: $count",
            );
          }
        }
      }
    }
    expect(zeros, isEmpty);

    final counted = CountedEveryOtherMonday();
    final first = dayOf(2026, 12, 7);
    expect(counted.countBefore(first, first), 0);
    expect(counted.countBefore(first, first - 5), 0);
    expect(counted.asks, 0);
  });

  test("CN5 a count examines one period for a daily kind, at most two weeks "
      "for a weekly kind, and at most one cycle of candidate periods for "
      "the monthly kinds and the yearly kind, whatever the span", () {
    final first = dayOf(2026, 12, 7);
    final daily = CalendarDailyRecurrence(interval: 2);
    expect(
      <int>[
        for (final days in const <int>[10, 10000, 700000])
          periodsOf(daily, first, first + days),
      ],
      <int>[1, 1, 1],
    );

    final weekly = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
      interval: 2,
    );
    // 2026-12-07 is a Monday, so week k's Wednesday is 7k + 2 days on.
    expect(CalendarDates.weekdayColumnOfDay(first), 0);
    expect(
      <int>[
        for (final week in const <int>[0, 2, 500, 20000])
          periodsOf(weekly, first, first + 7 * week + 2),
      ],
      <int>[1, 2, 2, 2],
    );

    final cycles = <({CalendarRecurrenceRule rule, bool yearly, int cycle})>[
      for (final interval in const <int>[1, 3, 7]) ...[
        (
          rule: CalendarMonthlyRecurrence(day: 31, interval: interval),
          yearly: false,
          cycle: 4800 ~/ interval.gcd(4800),
        ),
        (
          rule: CalendarMonthlyWeekdayRecurrence(
            weekday: 4,
            ordinal: 5,
            interval: interval,
          ),
          yearly: false,
          cycle: 4800 ~/ interval.gcd(4800),
        ),
      ],
      for (final interval in const <int>[1, 2, 3])
        (
          rule: CalendarYearlyRecurrence(month: 2, day: 29, interval: interval),
          yearly: true,
          cycle: 400 ~/ interval.gcd(400),
        ),
    ];
    const yearsOn = <int>[1, 50, 399, 400, 401, 2000, 4000];
    final wrong = <String>[];
    for (final (:rule, :yearly, :cycle) in cycles) {
      final start = firstDateIn2000(rule);
      final startDate = CalendarDates.dateOfDayNumber(start);
      final interval = switch (rule) {
        CalendarMonthlyRecurrence(:final interval) => interval,
        CalendarMonthlyWeekdayRecurrence(:final interval) => interval,
        CalendarYearlyRecurrence(:final interval) => interval,
        _ => fail("$rule"),
      };
      final examined = <int, int>{};
      for (final years in yearsOn) {
        final day = dayOf(
          startDate.year + years,
          startDate.month,
          startDate.day,
        );
        final last = CalendarDates.dateOfDayNumber(day - 1);
        final span = yearly
            ? last.year - startDate.year
            : (last.year * 12 + last.month) -
                  (startDate.year * 12 + startDate.month);
        final periods = span ~/ interval + 1;
        final expected = periods < cycle ? periods : cycle;
        final actual = periodsOf(rule, start, day);
        examined[years] = actual;
        if (actual != expected) {
          wrong.add("$rule, $years years: $actual, not $expected");
        }
      }
      final divides = yearly ? 400 % interval == 0 : 4800 % interval == 0;
      if (divides) {
        expect(
          examined[2000],
          lessThanOrEqualTo(examined[400]!),
          reason: "$rule",
        );
      } else {
        expect(
          examined[4000],
          lessThanOrEqualTo(yearly ? 400 : 4800),
          reason: "$rule",
        );
      }
    }
    expect(wrong, isEmpty);
  });
}
