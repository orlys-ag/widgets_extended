/// A series' count of its dates before a date, `CalendarSeries.countBefore`:
/// its answers against a walk of the series' dates within its ending, and
/// the periods it has its rule examine.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart'
    show debugRecurrencePeriodCount;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show seriesDaysBefore;
import 'package:widgets_extended/scheduling/scheduling.dart';

const Color blue = Color(0xFF2050A0);

/// The day number of [year], [month] and [day].
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day));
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

/// The base walk's last day of [series]: its ending's date, the date its
/// count reaches walking its rule from its first date, or the last its rule
/// makes where it makes fewer; null where it never ends.
int? baseLastDayOf(CalendarSeries<Object?> series) {
  final date = series.ending.date;
  if (date != null) {
    return CalendarDates.dayNumber(date);
  }
  final count = series.ending.count;
  if (count == null) {
    return null;
  }
  final first = CalendarDates.dayNumber(series.firstDate);
  var last = first;
  for (var made = 1; made < count; made++) {
    final next = series.rule.firstDayFrom(first, last + 1);
    if (next == null) {
      break;
    }
    last = next;
  }
  return last;
}

/// The mismatches of [series]' `countBefore` with the base walk at each of
/// [days], ascending: the walk steps once through the dates the series'
/// rule makes from its first date up to its base last day, keeping a
/// running count of those before each day checked. Where [withHelper],
/// `seriesDaysBefore` is checked against the walk too.
List<String> mismatchesOf(
  CalendarSeries<Object?> series,
  Iterable<int> days, {
  required bool withHelper,
}) {
  final first = CalendarDates.dayNumber(series.firstDate);
  final last = baseLastDayOf(series);
  int? dayFrom(int day) {
    final answer = series.rule.firstDayFrom(first, day < first ? first : day);
    if (answer == null || last != null && answer > last) {
      return null;
    }
    return answer;
  }

  final mismatches = <String>[];
  var next = dayFrom(first);
  var made = 0;
  for (final day in days) {
    while (next != null && next < day) {
      made++;
      next = dayFrom(next + 1);
    }
    final date = CalendarDates.dateOfDayNumber(day);
    final count = series.countBefore(date);
    if (count != made && mismatches.length < 10) {
      mismatches.add(
        "$series before ${CalendarDates.isoDate(date)}: $count, "
        "the walk $made",
      );
    }
    if (withHelper) {
      final helper = seriesDaysBefore(series, day);
      if (helper != made && mismatches.length < 10) {
        mismatches.add(
          "seriesDaysBefore of $series before ${CalendarDates.isoDate(date)}: "
          "$helper, the walk $made",
        );
      }
    }
  }
  return mismatches;
}

/// A series of [rule] from 2026-12-07 at 09:00 for 60 minutes, ending as
/// [ending], with [cancelled] cancelled and [moved] moved to 10:00.
CalendarSeries<String> seriesOf(
  CalendarRecurrenceRule rule,
  CalendarRecurrenceEnd ending,
  DateTime cancelled,
  DateTime moved,
) {
  return CalendarSeries<String>.wall(
    id: "standup",
    firstDate: DateTime(2026, 12, 7),
    startMinute: 9 * 60,
    wallLengthMinutes: 60,
    rule: rule,
    ending: ending,
    title: "Standup",
    color: blue,
    payload: "standup",
    cancelled: <DateTime>[cancelled],
    changes: <DateTime, CalendarOccurrenceChange<String>>{
      moved: CalendarOccurrenceChange<String>(
        times: (
          start: DateTime(moved.year, moved.month, moved.day, 10),
          end: DateTime(moved.year, moved.month, moved.day, 11),
          isAllDay: false,
        ),
      ),
    },
  );
}

/// The difference of `debugRecurrencePeriodCount` around [series]'
/// `countBefore` of [date].
int periodsOf(CalendarSeries<Object?> series, DateTime date) {
  final before = debugRecurrencePeriodCount;
  series.countBefore(date);
  return debugRecurrencePeriodCount - before;
}

void main() {
  test("SQ1 a series of each kind and of a host's kind, never ending, ending "
      "on a date and after a count, counts the dates the walk of its dates "
      "counts, its cancelled and moved dates among them", () {
    final kinds =
        <
          ({
            CalendarRecurrenceRule rule,
            DateTime cancelled,
            DateTime moved,
            DateTime endDate,
            int count,
          })
        >[
          (
            rule: CalendarDailyRecurrence(interval: 2),
            cancelled: DateTime(2026, 12, 9),
            moved: DateTime(2026, 12, 11),
            endDate: DateTime(2027, 1, 15),
            count: 10,
          ),
          (
            rule: CalendarWeeklyRecurrence(
              weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
              interval: 2,
            ),
            cancelled: DateTime(2026, 12, 9),
            moved: DateTime(2026, 12, 21),
            endDate: DateTime(2027, 3, 1),
            count: 7,
          ),
          (
            rule: CalendarMonthlyRecurrence(day: 7),
            cancelled: DateTime(2027, 1, 7),
            moved: DateTime(2027, 2, 7),
            endDate: DateTime(2027, 8, 1),
            count: 6,
          ),
          (
            rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 1),
            cancelled: DateTime(2027, 1, 4),
            moved: DateTime(2027, 2, 1),
            endDate: DateTime(2027, 7, 1),
            count: 5,
          ),
          (
            rule: CalendarYearlyRecurrence(month: 12, day: 7),
            cancelled: DateTime(2027, 12, 7),
            moved: DateTime(2028, 12, 7),
            endDate: DateTime(2030, 1, 1),
            count: 4,
          ),
          (
            rule: const EveryOtherMonday(),
            cancelled: DateTime(2026, 12, 21),
            moved: DateTime(2027, 1, 4),
            endDate: DateTime(2027, 4, 1),
            count: 8,
          ),
        ];
    final first = dayOf(2026, 12, 7);
    final mismatches = <String>[];
    for (final (:rule, :cancelled, :moved, :endDate, :count) in kinds) {
      for (final ending in <CalendarRecurrenceEnd>[
        const CalendarRecurrenceEnd.never(),
        CalendarRecurrenceEnd.onDate(endDate),
        CalendarRecurrenceEnd.afterCount(count),
      ]) {
        final series = seriesOf(rule, ending, cancelled, moved);
        final last = baseLastDayOf(series);
        final through = last == null ? first + 800 : last + 30;
        mismatches.addAll(
          mismatchesOf(series, <int>[
            for (var day = first - 10; day <= through; day++) day,
          ], withHelper: true),
        );
      }
    }
    expect(mismatches, isEmpty);
  });

  test("SQ2 a weekly series' count examines the first week and the week "
      "before the date, whatever the occurrence and the ending", () {
    for (final ending in <CalendarRecurrenceEnd>[
      const CalendarRecurrenceEnd.never(),
      CalendarRecurrenceEnd.afterCount(10000),
    ]) {
      final series = CalendarSeries<String>.wall(
        id: "standup",
        firstDate: DateTime(2026, 12, 7),
        startMinute: 9 * 60,
        wallLengthMinutes: 60,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0]),
        ),
        ending: ending,
        title: "Standup",
        color: blue,
        payload: "standup",
      );
      expect(
        <int>[
          for (final occurrence in const <int>[3, 50, 500, 5000])
            periodsOf(series, DateTime(2026, 12, 7 + 7 * (occurrence - 1))),
        ],
        <int>[2, 2, 2, 2],
        reason: "$ending",
      );
    }
  });
}
