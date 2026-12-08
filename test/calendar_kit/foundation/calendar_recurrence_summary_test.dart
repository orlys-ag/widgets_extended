/// The summary of how a series repeats, `calendarRecurrenceSummaryOf`:
/// each kind's words with its interval and options, its ending joined, a
/// host kind's fallback, and the strings' overrides and names it reads.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// A rule kind of the test's own: every seventh day from the first.
final class EverySeventhDay extends CalendarRecurrenceRule {
  const EverySeventhDay();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    return first + ((from - first + 6) ~/ 7) * 7;
  }
}

/// The English kit strings with weekly summaries of their own, and each
/// weekday's name bracketed.
final class _Bracketed extends DefaultCalendarKitLocalizations {
  const _Bracketed();

  @override
  String weekdayName(int weekday) {
    return "[${super.weekdayName(weekday)}]";
  }

  @override
  String weeklyRecurrenceSummary(int interval, List<String> weekdays) {
    return "W$interval ${weekdays.join("/")}";
  }
}

/// The English calendar strings with each month's name bracketed.
final class _BracketedMonths extends DefaultCalendarLocalizations {
  const _BracketedMonths();

  @override
  String monthName(int month) {
    return "[${super.monthName(month)}]";
  }
}

/// The weekly rule of [columns] from Monday.
CalendarWeeklyRecurrence weekly(List<int> columns, {int interval = 1}) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(columns),
    interval: interval,
  );
}

String summaryOf(
  CalendarRecurrenceRule rule, [
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
]) {
  return calendarRecurrenceSummaryOf(
    CalendarRepeat(rule: rule, ending: ending),
  );
}

void main() {
  test("RW1 the summary words each kind of rule of a series first on "
      "Monday 2026-12-07 by its interval and its options", () {
    expect(summaryOf(CalendarDailyRecurrence()), "Daily");
    expect(summaryOf(CalendarDailyRecurrence(interval: 3)), "Every 3 days");
    expect(summaryOf(weekly(const <int>[0])), "Weekly on Monday");
    expect(
      summaryOf(weekly(const <int>[0, 2], interval: 2)),
      "Every 2 weeks on Monday and Wednesday",
    );
    expect(
      summaryOf(weekly(const <int>[0, 2, 4])),
      "Weekly on Monday, Wednesday and Friday",
    );
    expect(
      summaryOf(
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0, 6], firstColumn: 6),
        ),
      ),
      "Weekly on Sunday and Monday",
    );
    expect(summaryOf(CalendarMonthlyRecurrence(day: 7)), "Monthly on day 7");
    expect(
      summaryOf(CalendarMonthlyRecurrence(day: 7, interval: 2)),
      "Every 2 months on day 7",
    );
    expect(
      summaryOf(CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 1)),
      "Monthly on the first Monday",
    );
    expect(
      summaryOf(CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: -1)),
      "Monthly on the last Friday",
    );
    expect(
      summaryOf(
        CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 5, interval: 3),
      ),
      "Every 3 months on the fifth Tuesday",
    );
    expect(
      summaryOf(CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: -2)),
      "Monthly on the second to last Monday",
    );
    expect(
      summaryOf(CalendarYearlyRecurrence(month: 12, day: 7)),
      "Annually on December 7",
    );
    expect(
      summaryOf(CalendarYearlyRecurrence(month: 12, day: 7, interval: 2)),
      "Every 2 years on December 7",
    );
  });

  test("RW2 the summary joins an ending after a count and one on a date, "
      "and words a series that never ends alone", () {
    final mondays = weekly(const <int>[0]);
    expect(
      summaryOf(mondays, CalendarRecurrenceEnd.afterCount(10)),
      "Weekly on Monday, 10 times",
    );
    expect(
      summaryOf(mondays, CalendarRecurrenceEnd.afterCount(1)),
      "Weekly on Monday, once",
    );
    expect(
      summaryOf(mondays, CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 31))),
      "Weekly on Monday, until December 31, 2026",
    );
    expect(summaryOf(mondays), "Weekly on Monday");
  });

  test("RW3 a host's rule kind gives the fallback, and the strings' "
      "overrides, weekday names and month names make the summary", () {
    expect(summaryOf(const EverySeventhDay()), "Repeats");
    expect(
      summaryOf(const EverySeventhDay(), CalendarRecurrenceEnd.afterCount(3)),
      "Repeats, 3 times",
    );
    expect(
      calendarRecurrenceSummaryOf(
        CalendarRepeat(rule: weekly(const <int>[0, 2], interval: 2)),
        strings: const _Bracketed(),
      ),
      "W2 [Monday]/[Wednesday]",
    );
    expect(
      calendarRecurrenceSummaryOf(
        CalendarRepeat(
          rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 1),
        ),
        strings: const _Bracketed(),
      ),
      "Monthly on the first [Monday]",
    );
    expect(
      calendarRecurrenceSummaryOf(
        CalendarRepeat(
          rule: CalendarYearlyRecurrence(month: 12, day: 7),
          ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 31)),
        ),
        calendarStrings: const _BracketedMonths(),
      ),
      "Annually on [December] 7, until [January] 31, 2027",
    );
  });
}
