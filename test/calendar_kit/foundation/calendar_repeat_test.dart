/// How a series repeats, `CalendarRepeat`: its value, and its move to a
/// series first on another date, which shifts its rule or rebuilds it for
/// that date and moves an ending on a date with it, on civil days.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// A rule kind of the test's own that makes every seventh day from the
/// first and does not override `shiftedBy`.
final class EverySeventhDay extends CalendarRecurrenceRule {
  const EverySeventhDay();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    return first + ((from - first + 6) ~/ 7) * 7;
  }
}

/// The weekly rule of [columns], its weeks starting on [firstColumn].
CalendarWeeklyRecurrence weekly(
  List<int> columns, {
  int firstColumn = 0,
  int interval = 1,
}) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(columns, firstColumn: firstColumn),
    interval: interval,
  );
}

void main() {
  test("RP1 a repeat compares and hashes by its rule and its ending, ends "
      "never by default, copies each field, and names both", () {
    final daily = CalendarDailyRecurrence();
    final rule = weekly(const <int>[0]);
    final ten = CalendarRecurrenceEnd.afterCount(10);
    final repeat = CalendarRepeat(rule: rule, ending: ten);

    expect(
      CalendarRepeat(rule: rule).ending,
      const CalendarRecurrenceEnd.never(),
    );
    expect(repeat, CalendarRepeat(rule: weekly(const <int>[0]), ending: ten));
    expect(
      repeat.hashCode,
      CalendarRepeat(rule: weekly(const <int>[0]), ending: ten).hashCode,
    );
    expect(repeat, isNot(CalendarRepeat(rule: daily, ending: ten)));
    expect(repeat, isNot(CalendarRepeat(rule: rule)));
    expect(
      repeat.copyWith(rule: daily),
      CalendarRepeat(rule: daily, ending: ten),
    );
    expect(
      repeat.copyWith(ending: const CalendarRecurrenceEnd.never()),
      CalendarRepeat(rule: rule),
    );
    expect(repeat.copyWith(), repeat);
    expect(repeat.toString(), "CalendarRepeat($rule, $ten)");
  });

  test("RP2 a repeat made for Tuesday 2026-12-08 moved to Wednesday "
      "2026-12-09 shifts each of the five kinds' rules, and a move of no "
      "day is the repeat itself", () {
    final tuesday = DateTime(2026, 12, 8);
    final wednesday = DateTime(2026, 12, 9);
    final n = CalendarDates.dayNumber(wednesday);
    CalendarRecurrenceRule moved(CalendarRecurrenceRule rule) {
      final repeat = CalendarRepeat(
        rule: rule,
      ).startingOn(wednesday, from: tuesday);
      expect(repeat.rule.firstDayFrom(n, n), n, reason: "$rule");
      return repeat.rule;
    }

    expect(
      moved(CalendarDailyRecurrence(interval: 2)),
      CalendarDailyRecurrence(interval: 2),
    );
    final wednesdays =
        moved(weekly(const <int>[1])) as CalendarWeeklyRecurrence;
    expect(wednesdays.weekdays.columns, <int>[2]);
    expect(wednesdays.interval, 1);
    final pair =
        moved(weekly(const <int>[1, 3], interval: 2))
            as CalendarWeeklyRecurrence;
    expect(pair.weekdays.columns, <int>[2, 4]);
    expect(pair.interval, 2);
    expect(
      moved(CalendarMonthlyRecurrence(day: 8, interval: 3)),
      CalendarMonthlyRecurrence(day: 9, interval: 3),
    );
    expect(
      moved(CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2)),
      CalendarMonthlyWeekdayRecurrence(weekday: 2, ordinal: 2),
    );
    expect(
      moved(CalendarYearlyRecurrence(month: 12, day: 8)),
      CalendarYearlyRecurrence(month: 12, day: 9),
    );

    final repeat = CalendarRepeat(rule: weekly(const <int>[1]));
    expect(
      identical(
        repeat.startingOn(DateTime(2026, 12, 8, 15), from: tuesday),
        repeat,
      ),
      isTrue,
    );
  });

  test("RP3 where its rule cannot shift, a moved repeat rebuilds the rule "
      "for the new date, keeps a host's kind, moves an ending on a date and "
      "keeps a count", () {
    CalendarRepeat moved(
      CalendarRecurrenceRule rule,
      DateTime from,
      DateTime start, {
      CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
    }) {
      return CalendarRepeat(
        rule: rule,
        ending: ending,
      ).startingOn(start, from: from);
    }

    expect(
      moved(
        CalendarMonthlyRecurrence(day: 31, interval: 2),
        DateTime(2026, 12, 31),
        DateTime(2027, 1, 1),
      ).rule,
      CalendarMonthlyRecurrence(day: 1, interval: 2),
    );
    expect(
      moved(
        CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: -1),
        DateTime(2026, 12, 29),
        DateTime(2026, 12, 30),
      ).rule,
      CalendarMonthlyWeekdayRecurrence(weekday: 2, ordinal: -1),
    );
    expect(
      moved(
        CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 5),
        DateTime(2026, 12, 29),
        DateTime(2026, 12, 30),
      ).rule,
      CalendarMonthlyWeekdayRecurrence(weekday: 2, ordinal: 5),
    );
    expect(
      moved(
        CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: -2),
        DateTime(2026, 12, 22),
        DateTime(2026, 12, 23),
      ).rule,
      CalendarMonthlyWeekdayRecurrence(weekday: 2, ordinal: 4),
    );
    expect(
      moved(
        CalendarYearlyRecurrence(month: 2, day: 28),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 1),
      ).rule,
      CalendarYearlyRecurrence(month: 3, day: 1),
    );
    expect(
      moved(
        const EverySeventhDay(),
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 9),
      ).rule,
      const EverySeventhDay(),
    );

    expect(
      moved(
        weekly(const <int>[1]),
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 9),
        ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 31)),
      ).ending,
      CalendarRecurrenceEnd.onDate(DateTime(2027, 2, 1)),
    );
    expect(
      moved(
        weekly(const <int>[1]),
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 9),
        ending: CalendarRecurrenceEnd.afterCount(4),
      ).ending,
      CalendarRecurrenceEnd.afterCount(4),
    );
  });

  test("RP4 a repeat moved across the days whose clocks skip or repeat "
      "their midnight hour in America/Havana and America/Santiago moves by "
      "civil days", () {
    // Havana's clock skips 00:00 to 01:00 on 2026-03-08: a day of 23 hours.
    final saturdays = CalendarRepeat(
      rule: weekly(const <int>[5]),
      ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 3, 7)),
    );
    final sundays = saturdays.startingOn(
      DateTime(2026, 3, 8),
      from: DateTime(2026, 3, 7),
    );
    expect((sundays.rule as CalendarWeeklyRecurrence).weekdays.columns, <int>[
      6,
    ]);
    expect(sundays.ending, CalendarRecurrenceEnd.onDate(DateTime(2026, 3, 8)));
    final n = CalendarDates.dayNumber(DateTime(2026, 3, 8));
    expect(sundays.rule.firstDayFrom(n, n), n);

    // Havana's clock repeats 00:00 to 01:00 on 2026-11-01, and Santiago's
    // goes back from 24:00 to 23:00 on 2026-04-04: days of 25 hours.
    expect(
      CalendarRepeat(
        rule: CalendarMonthlyRecurrence(day: 31),
      ).startingOn(DateTime(2026, 11, 1), from: DateTime(2026, 10, 31)).rule,
      CalendarMonthlyRecurrence(day: 1),
    );
    expect(
      CalendarRepeat(
        rule: CalendarYearlyRecurrence(month: 4, day: 4),
        ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 4, 4)),
      ).startingOn(DateTime(2026, 4, 6), from: DateTime(2026, 4, 4)),
      CalendarRepeat(
        rule: CalendarYearlyRecurrence(month: 4, day: 6),
        ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 4, 6)),
      ),
    );
  });
}
