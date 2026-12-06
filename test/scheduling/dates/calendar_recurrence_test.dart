/// Recurrence rules in the dates layer: each kind's first date on or after
/// a day, the checks of their values, their equality, and the rule each
/// moves to by a number of days.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

/// The day number of [year], [month] and [day].
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day));
}

/// The day numbered [day] as "2026-03-02".
String isoOf(int? day) {
  if (day == null) {
    return "none";
  }
  return CalendarDates.isoDate(CalendarDates.dateOfDayNumber(day));
}

/// Each of [asked], a day as "2026-03-02", with [rule]'s first date from it
/// for a series first on [first].
Map<String, String> answersOf(
  CalendarRecurrenceRule rule,
  int first,
  List<String> asked,
) {
  return <String, String>{
    for (final day in asked)
      day: isoOf(rule.firstDayFrom(first, dayOfIso(day))),
  };
}

/// The day number of [text], a date as "2026-03-02".
int dayOfIso(String text) {
  final date = DateTime.parse(text);
  return dayOf(date.year, date.month, date.day);
}

/// The dates [rule] makes for a series first on [first], through [last].
List<int> datesOf(CalendarRecurrenceRule rule, int first, int last) {
  final dates = <int>[];
  var day = rule.firstDayFrom(first, first);
  while (day != null && day <= last) {
    dates.add(day);
    day = rule.firstDayFrom(first, day + 1);
  }
  return dates;
}

/// A host's kind that does not override [CalendarRecurrenceRule.shiftedBy].
final class EveryDay extends CalendarRecurrenceRule {
  const EveryDay();

  @override
  int? firstDayFrom(int first, int day) {
    return day > first ? day : first;
  }
}

void main() {
  test("RU1 each kind's firstDayFrom, for a series first ten years before, "
      "answers the first date on or after each day asked", () {
    expect(
      answersOf(CalendarDailyRecurrence(interval: 2), dayOf(2016, 3, 7), [
        "2016-03-01",
        "2026-03-02",
        "2026-03-03",
        "2026-03-04",
      ]),
      <String, String>{
        "2016-03-01": "2016-03-07",
        "2026-03-02": "2026-03-03",
        "2026-03-03": "2026-03-03",
        "2026-03-04": "2026-03-05",
      },
    );
    // Monday and Wednesday share a week whether weeks start on Monday or on
    // Sunday.
    const mondayWednesday = <String, String>{
      "2026-03-02": "2026-03-09",
      "2026-03-03": "2026-03-09",
      "2026-03-05": "2026-03-09",
      "2026-03-09": "2026-03-09",
      "2026-03-12": "2026-03-23",
    };
    for (final firstColumn in const <int>[0, 6]) {
      expect(
        answersOf(
          CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[
              0,
              2,
            ], firstColumn: firstColumn),
            interval: 2,
          ),
          dayOf(2016, 3, 7),
          mondayWednesday.keys.toList(),
        ),
        mondayWednesday,
        reason: "weeks from column $firstColumn",
      );
    }
    // Tuesday and Sunday, as RFC 5545's WKST example: the week start decides
    // which Sunday shares the active week.
    const tuesdaySundayDays = <String>[
      "2026-03-02",
      "2026-03-04",
      "2026-03-09",
      "2026-03-16",
    ];
    expect(
      answersOf(
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1, 6]),
          interval: 2,
        ),
        dayOf(2016, 3, 8),
        tuesdaySundayDays,
      ),
      <String, String>{
        "2026-03-02": "2026-03-10",
        "2026-03-04": "2026-03-10",
        "2026-03-09": "2026-03-10",
        "2026-03-16": "2026-03-24",
      },
    );
    expect(
      answersOf(
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1, 6], firstColumn: 6),
          interval: 2,
        ),
        dayOf(2016, 3, 8),
        tuesdaySundayDays,
      ),
      <String, String>{
        "2026-03-02": "2026-03-08",
        "2026-03-04": "2026-03-08",
        "2026-03-09": "2026-03-10",
        "2026-03-16": "2026-03-22",
      },
    );
    expect(
      answersOf(CalendarMonthlyRecurrence(day: 31), dayOf(2016, 1, 31), [
        "2026-01-31",
        "2026-02-01",
        "2026-04-01",
        "2026-06-15",
      ]),
      <String, String>{
        "2026-01-31": "2026-01-31",
        "2026-02-01": "2026-03-31",
        "2026-04-01": "2026-05-31",
        "2026-06-15": "2026-07-31",
      },
    );
    expect(
      answersOf(
        CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: -1),
        dayOf(2016, 1, 29),
        ["2026-01-31", "2026-02-28", "2026-05-30"],
      ),
      <String, String>{
        "2026-01-31": "2026-02-27",
        "2026-02-28": "2026-03-27",
        "2026-05-30": "2026-06-26",
      },
    );
    expect(
      answersOf(
        CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2, interval: 3),
        dayOf(2016, 1, 12),
        ["2026-01-01", "2026-01-14", "2026-04-15", "2026-08-01"],
      ),
      <String, String>{
        "2026-01-01": "2026-01-13",
        "2026-01-14": "2026-04-14",
        "2026-04-15": "2026-07-14",
        "2026-08-01": "2026-10-13",
      },
    );
    expect(
      answersOf(
        CalendarYearlyRecurrence(month: 2, day: 29),
        dayOf(2016, 2, 29),
        ["2016-03-01", "2026-01-01", "2028-03-01"],
      ),
      <String, String>{
        "2016-03-01": "2020-02-29",
        "2026-01-01": "2028-02-29",
        "2028-03-01": "2032-02-29",
      },
    );
    // Every 300 years from 2000 the candidates 2300, 2600 and 2900 are no
    // leap years; 3200 is, beyond one 400-year cycle.
    expect(
      answersOf(
        CalendarYearlyRecurrence(month: 2, day: 29, interval: 300),
        dayOf(2000, 2, 29),
        ["2000-03-01"],
      ),
      <String, String>{"2000-03-01": "3200-02-29"},
    );
  });

  test("RU2 each constructor throws an ArgumentError naming its field", () {
    Matcher naming(String name) {
      return throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          name,
        ),
      );
    }

    expect(() {
      CalendarDailyRecurrence(interval: 0);
    }, naming("interval"));
    expect(() {
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.workweek,
        interval: 0,
      );
    }, naming("interval"));
    expect(() {
      CalendarMonthlyRecurrence(day: 32);
    }, naming("day"));
    expect(() {
      CalendarMonthlyRecurrence(day: 0);
    }, naming("day"));
    expect(() {
      CalendarMonthlyRecurrence(day: 1, interval: 0);
    }, naming("interval"));
    expect(() {
      CalendarMonthlyWeekdayRecurrence(weekday: 7, ordinal: 1);
    }, naming("weekday"));
    expect(() {
      CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 0);
    }, naming("ordinal"));
    expect(() {
      CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 6);
    }, naming("ordinal"));
    expect(() {
      CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: -6);
    }, naming("ordinal"));
    expect(() {
      CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 1, interval: 0);
    }, naming("interval"));
    expect(() {
      CalendarYearlyRecurrence(month: 13, day: 1);
    }, naming("month"));
    expect(() {
      CalendarYearlyRecurrence(month: 2, day: 30);
    }, naming("day"));
    expect(() {
      CalendarYearlyRecurrence(month: 2, day: 29, interval: 0);
    }, naming("interval"));
    expect(() {
      CalendarRecurrenceEnd.afterCount(0);
    }, naming("count"));
    // A leap year's February 29 is a date of the kind.
    expect(CalendarYearlyRecurrence(month: 2, day: 29).day, 29);
  });

  test("RU3 kinds and endings compare by kind and fields", () {
    expect(
      CalendarDailyRecurrence(interval: 2),
      CalendarDailyRecurrence(interval: 2),
    );
    expect(
      CalendarDailyRecurrence(interval: 2).hashCode,
      CalendarDailyRecurrence(interval: 2).hashCode,
    );
    expect(
      CalendarDailyRecurrence(interval: 2),
      isNot(CalendarDailyRecurrence(interval: 3)),
    );
    expect(
      CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.workweek),
      CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.workweek),
    );
    expect(
      CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.workweek),
      isNot(
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.workweek.startingOn(6),
        ),
      ),
    );
    expect(
      CalendarMonthlyRecurrence(day: 7),
      isNot(CalendarMonthlyRecurrence(day: 8)),
    );
    expect(
      CalendarMonthlyRecurrence(day: 7),
      CalendarMonthlyRecurrence(day: 7),
    );
    // A monthly day and a daily interval of the same number differ by kind.
    expect(
      CalendarMonthlyRecurrence(day: 2),
      isNot(CalendarDailyRecurrence(interval: 2)),
    );
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2),
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2),
    );
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2),
      isNot(CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: -2)),
    );
    expect(
      CalendarYearlyRecurrence(month: 3, day: 15),
      CalendarYearlyRecurrence(month: 3, day: 15),
    );
    expect(
      CalendarYearlyRecurrence(month: 3, day: 15),
      isNot(CalendarYearlyRecurrence(month: 3, day: 15, interval: 2)),
    );
    expect(
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28, 15)),
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)),
    );
    expect(
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)).hashCode,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28, 15)).hashCode,
    );
    expect(
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)),
      isNot(CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 29))),
    );
    expect(
      CalendarRecurrenceEnd.afterCount(5),
      CalendarRecurrenceEnd.afterCount(5),
    );
    expect(
      CalendarRecurrenceEnd.afterCount(5),
      isNot(CalendarRecurrenceEnd.afterCount(4)),
    );
    expect(
      const CalendarRecurrenceEnd.never(),
      isNot(CalendarRecurrenceEnd.afterCount(1)),
    );
    expect(const CalendarRecurrenceEnd.never().isNever, isTrue);
    expect(CalendarRecurrenceEnd.afterCount(1).isNever, isFalse);
    expect(CalendarRecurrenceEnd.onDate(DateTime(2026)).isNever, isFalse);
    expect(
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)).date,
      DateTime(2026, 12, 28),
    );
  });

  test("RU4 shiftedBy answers the rule making each date moved by the days, "
      "where the kind has one, and null otherwise", () {
    final daily = CalendarDailyRecurrence(interval: 3);
    expect(daily.shiftedBy(5), same(daily));

    final mondayWednesday = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
      interval: 2,
    );
    final moved = mondayWednesday.shiftedBy(6);
    expect(
      moved,
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[6, 1], firstColumn: 6),
        interval: 2,
      ),
    );
    final first = dayOf(2016, 3, 7);
    final last = first + 3652;
    final dates = datesOf(mondayWednesday, first, last);
    // Setup sanity: ten years of the pattern, every other week twice.
    expect(dates, hasLength(greaterThan(500)));
    expect(datesOf(moved!, first + 6, last + 6), <int>[
      for (final day in dates) day + 6,
    ]);

    expect(
      CalendarMonthlyRecurrence(day: 15, interval: 2).shiftedBy(2),
      CalendarMonthlyRecurrence(day: 17, interval: 2),
    );
    expect(CalendarMonthlyRecurrence(day: 27).shiftedBy(2), isNull);
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2).shiftedBy(7),
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 3),
    );
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2).shiftedBy(1),
      isNull,
    );
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 4).shiftedBy(7),
      isNull,
    );
    expect(
      CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: -1).shiftedBy(-7),
      CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: -2),
    );
    expect(
      CalendarYearlyRecurrence(month: 3, day: 15).shiftedBy(16),
      CalendarYearlyRecurrence(month: 3, day: 31),
    );
    expect(CalendarYearlyRecurrence(month: 2, day: 28).shiftedBy(1), isNull);
    expect(const EveryDay().shiftedBy(1), isNull);
  });
}
