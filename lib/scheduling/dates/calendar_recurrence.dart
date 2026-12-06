/// Recurrence rules: the patterns of civil dates a series repeats on
/// ([CalendarRecurrenceRule] and its five kinds), on day numbers with no
/// clock, and the ending a series holds beside its rule
/// ([CalendarRecurrenceEnd]).
library;

import 'package:flutter/foundation.dart';

import 'calendar_dates.dart';

const int _msPerDay = Duration.millisecondsPerDay;

/// The last year whose every day `DateTime` holds; a candidate date of a
/// later year is past every date a series can be read on.
const int _lastYear = 275759;

/// The months of one Gregorian cycle, after which the calendar's dates and
/// weekdays repeat: 400 years of 146097 days, 20871 whole weeks.
const int _cycleMonths = 4800;

/// The years of one Gregorian cycle.
const int _cycleYears = 400;

/// The weekdays' names in a weekly rule's [Object.toString], which is for
/// developers and so is not localized.
const List<String> _weekdayNames = <String>[
  "Mo",
  "Tu",
  "We",
  "Th",
  "Fr",
  "Sa",
  "Su",
];

/// The UTC midnight of the day numbered [day], read by its year, month and
/// day.
DateTime _dateOf(int day) {
  return DateTime.fromMillisecondsSinceEpoch(day * _msPerDay, isUtc: true);
}

/// The day number of [year], [month] and [day], a real date.
int _dayOf(int year, int month, int day) {
  return DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ _msPerDay;
}

/// The days of [month] of [year], counted on UTC dates.
int _daysIn(int year, int month) {
  // Day 0 of the next month is the last day of this one.
  return DateTime.utc(year, month + 1, 0).day;
}

/// The index of [year]'s [month] on a count of months, January of year 0
/// being 0.
int _monthIndexOf(int year, int month) {
  return year * 12 + month - 1;
}

/// The first period of [interval] periods, counted from period 0, that is
/// not before the period [index]: 0 for an [index] before period 0.
int _firstPeriodFrom(int index, int interval) {
  if (index <= 0) {
    return 0;
  }
  return (index + interval - 1) ~/ interval;
}

/// The first day number from the day numbered `from` on, `from` being the
/// later of `first` and `day`, that a monthly kind makes in the month of
/// [monthIndex]: [dateIn] answers the kind's day of that month, null where
/// the month has none. It tries one cycle of [interval]'s candidate months
/// past the first, after which their dates repeat, and answers null where
/// none holds the date or the candidates pass the dates `DateTime` holds.
int? _firstMonthlyDay(
  int first,
  int day,
  int interval,
  int? Function(int year, int month) dateIn,
) {
  final from = day > first ? day : first;
  final firstDate = _dateOf(first);
  final fromDate = _dateOf(from);
  final firstMonth = _monthIndexOf(firstDate.year, firstDate.month);
  final fromMonth = _monthIndexOf(fromDate.year, fromDate.month);
  final cycle = _cycleMonths ~/ interval.gcd(_cycleMonths);
  final start = _firstPeriodFrom(fromMonth - firstMonth, interval);
  for (var period = start; period <= start + cycle; period++) {
    final month = firstMonth + period * interval;
    // Floored, so a month before year 0 keeps its year.
    final year = (month - month % 12) ~/ 12;
    if (year > _lastYear) {
      return null;
    }
    final candidate = dateIn(year, month % 12 + 1);
    if (candidate != null && candidate >= from) {
      return candidate;
    }
  }
  return null;
}

/// A pattern of civil dates a series repeats on: the dates it makes for a
/// series whose first occurrence is on a given date. A rule is a pattern
/// alone; the series holds its ending ([CalendarRecurrenceEnd]).
///
/// A host extends it with a kind of its own, implementing [firstDayFrom],
/// and where its kind can move each date by a number of days exactly,
/// [shiftedBy]. A rule works on day numbers (`CalendarDates.dayNumber`),
/// which name civil dates with no clock, so it yields the same dates on
/// every clock.
abstract base class CalendarRecurrenceRule {
  /// Const, so a host's rule may be const.
  const CalendarRecurrenceRule();

  /// The first day number on or after [day] that the pattern makes for a
  /// series whose first occurrence is on the day numbered [first], null
  /// where it makes none. The pattern makes no date before [first], so a
  /// [day] before it is read as [first].
  ///
  /// An answer is a day on or after [day]: a series expanding a rule that
  /// answers an earlier day throws a [StateError] naming the rule.
  int? firstDayFrom(int first, int day);

  /// The rule that, for a series first on the day `first + days`, makes
  /// exactly each date this rule makes for a series first on `first`,
  /// moved by [days], for every `first`; null where no rule of this kind
  /// does. Null here, so a host kind that does not override it moves no
  /// series.
  CalendarRecurrenceRule? shiftedBy(int days) {
    return null;
  }
}

/// Every [interval] days from a series' first date.
final class CalendarDailyRecurrence extends CalendarRecurrenceRule {
  /// Every [interval] days.
  ///
  /// Throws an [ArgumentError], in every build, naming `interval` for an
  /// [interval] under 1.
  CalendarDailyRecurrence({this.interval = 1}) {
    if (interval < 1) {
      throw ArgumentError.value(
        interval,
        "interval",
        "An interval is at least 1",
      );
    }
  }

  /// The days from one date to the next, at least 1.
  final int interval;

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    return first + _firstPeriodFrom(from - first, interval) * interval;
  }

  /// This rule: each date moved by [days] lies [interval] days from the
  /// next as before, from the moved first date.
  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    return this;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarDailyRecurrence && other.interval == interval;
  }

  @override
  int get hashCode {
    return Object.hash(CalendarDailyRecurrence, interval);
  }

  @override
  String toString() {
    return "CalendarDailyRecurrence(interval: $interval)";
  }
}

/// The chosen weekdays of every [interval]th week, the weeks counted from
/// the one holding a series' first date: each week starting on
/// [weekdays]' first weekday (`CalendarWeekdaySet.firstColumn`), as
/// RFC 5545's WKST names it.
final class CalendarWeeklyRecurrence extends CalendarRecurrenceRule {
  /// The days of [weekdays] in every [interval]th week.
  ///
  /// Throws an [ArgumentError], in every build, naming `interval` for an
  /// [interval] under 1.
  CalendarWeeklyRecurrence({required this.weekdays, this.interval = 1}) {
    if (interval < 1) {
      throw ArgumentError.value(
        interval,
        "interval",
        "An interval is at least 1",
      );
    }
  }

  /// The weekdays the rule makes, and the weekday its weeks start on; a set
  /// always holds a weekday.
  final CalendarWeekdaySet weekdays;

  /// The weeks from one week of dates to the next, at least 1.
  final int interval;

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    final firstWeek = weekdays.weekStartOfDay(first);
    final week = weekdays.weekStartOfDay(from);
    final index = (week - firstWeek) ~/ DateTime.daysPerWeek;
    if (index % interval == 0) {
      for (var at = from; at < week + DateTime.daysPerWeek; at++) {
        if (weekdays.containsDay(at)) {
          return at;
        }
      }
    }
    final next = (index ~/ interval + 1) * interval;
    // The set holds a weekday, so its first in the week is found.
    for (var at = firstWeek + next * DateTime.daysPerWeek; ; at++) {
      if (weekdays.containsDay(at)) {
        return at;
      }
    }
  }

  /// The rule of each weekday and the week start moved by [days], built
  /// through `CalendarWeekdaySet.of`, so each date keeps its week's place
  /// among the weeks.
  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    if (days == 0) {
      return this;
    }
    return CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(<int>[
        for (final column in weekdays.columns)
          (column + days) % DateTime.daysPerWeek,
      ], firstColumn: (weekdays.firstColumn + days) % DateTime.daysPerWeek),
      interval: interval,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarWeeklyRecurrence &&
        other.weekdays == weekdays &&
        other.interval == interval;
  }

  @override
  int get hashCode {
    return Object.hash(CalendarWeeklyRecurrence, weekdays, interval);
  }

  @override
  String toString() {
    final names = <String>[
      for (final column in weekdays.columns) _weekdayNames[column],
    ];
    return "CalendarWeeklyRecurrence(${names.join(", ")}; "
        "from ${_weekdayNames[weekdays.firstColumn]}; interval: $interval)";
  }
}

/// The [day] of every [interval]th month, the months counted from the one
/// holding a series' first date; a month without that day makes no date.
final class CalendarMonthlyRecurrence extends CalendarRecurrenceRule {
  /// The [day] of every [interval]th month.
  ///
  /// Throws an [ArgumentError], in every build, naming `day` for a [day]
  /// outside 1 to 31, and `interval` for an [interval] under 1.
  CalendarMonthlyRecurrence({required this.day, this.interval = 1}) {
    if (day < 1 || day > 31) {
      throw ArgumentError.value(day, "day", "A day of the month is 1 to 31");
    }
    if (interval < 1) {
      throw ArgumentError.value(
        interval,
        "interval",
        "An interval is at least 1",
      );
    }
  }

  /// The day of the month, 1 to 31.
  final int day;

  /// The months from one candidate month to the next, at least 1.
  final int interval;

  @override
  int? firstDayFrom(int first, int day) {
    return _firstMonthlyDay(first, day, interval, (year, month) {
      return this.day <= _daysIn(year, month)
          ? _dayOf(year, month, this.day)
          : null;
    });
  }

  /// The rule of the day [days] later, where this day and that one both
  /// lie in 1 to 28, which every month holds.
  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    if (days == 0) {
      return this;
    }
    final moved = day + days;
    if (day > 28 || moved < 1 || moved > 28) {
      return null;
    }
    return CalendarMonthlyRecurrence(day: moved, interval: interval);
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarMonthlyRecurrence &&
        other.day == day &&
        other.interval == interval;
  }

  @override
  int get hashCode {
    return Object.hash(CalendarMonthlyRecurrence, day, interval);
  }

  @override
  String toString() {
    return "CalendarMonthlyRecurrence(day: $day, interval: $interval)";
  }
}

/// The [ordinal]th [weekday] of every [interval]th month, the months
/// counted from the one holding a series' first date: from the month's
/// start for an ordinal of 1 to 5, from its end for -1 to -5, -1 being the
/// last; a month without that weekday makes no date.
final class CalendarMonthlyWeekdayRecurrence extends CalendarRecurrenceRule {
  /// The [ordinal]th [weekday], a weekday column (`CalendarDates.weekdayColumn`),
  /// of every [interval]th month.
  ///
  /// Throws an [ArgumentError], in every build, naming `weekday` for a
  /// [weekday] outside 0 to 6, `ordinal` for an [ordinal] outside 1 to 5
  /// and -1 to -5, and `interval` for an [interval] under 1.
  CalendarMonthlyWeekdayRecurrence({
    required this.weekday,
    required this.ordinal,
    this.interval = 1,
  }) {
    if (weekday < 0 || weekday >= DateTime.daysPerWeek) {
      throw ArgumentError.value(
        weekday,
        "weekday",
        "A weekday column is 0 to 6",
      );
    }
    if (ordinal == 0 || ordinal.abs() > 5) {
      throw ArgumentError.value(
        ordinal,
        "ordinal",
        "An ordinal is 1 to 5, or -1 to -5 from the month's end",
      );
    }
    if (interval < 1) {
      throw ArgumentError.value(
        interval,
        "interval",
        "An interval is at least 1",
      );
    }
  }

  /// The weekday column, Monday 0 to Sunday 6.
  final int weekday;

  /// Which of the month's [weekday]s: 1 to 5 from its start, -1 to -5 from
  /// its end.
  final int ordinal;

  /// The months from one candidate month to the next, at least 1.
  final int interval;

  @override
  int? firstDayFrom(int first, int day) {
    return _firstMonthlyDay(first, day, interval, (year, month) {
      final start = _dayOf(year, month, 1);
      final length = _daysIn(year, month);
      if (ordinal > 0) {
        final firstOfWeekday =
            start +
            (weekday - CalendarDates.weekdayColumnOfDay(start)) %
                DateTime.daysPerWeek;
        final at = firstOfWeekday + (ordinal - 1) * DateTime.daysPerWeek;
        return at < start + length ? at : null;
      }
      final last = start + length - 1;
      final lastOfWeekday =
          last -
          (CalendarDates.weekdayColumnOfDay(last) - weekday) %
              DateTime.daysPerWeek;
      final at = lastOfWeekday - (-ordinal - 1) * DateTime.daysPerWeek;
      return at >= start ? at : null;
    });
  }

  /// The rule of the ordinal `ordinal + days / 7`, where [days] is a whole
  /// number of weeks and both ordinals lie in 1 to 4, or both in -4 to -1,
  /// which every month holds.
  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    if (days == 0) {
      return this;
    }
    if (days % DateTime.daysPerWeek != 0) {
      return null;
    }
    final moved = ordinal + days ~/ DateTime.daysPerWeek;
    final fromStart = ordinal >= 1 && ordinal <= 4 && moved >= 1 && moved <= 4;
    final fromEnd =
        ordinal >= -4 && ordinal <= -1 && moved >= -4 && moved <= -1;
    if (!fromStart && !fromEnd) {
      return null;
    }
    return CalendarMonthlyWeekdayRecurrence(
      weekday: weekday,
      ordinal: moved,
      interval: interval,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarMonthlyWeekdayRecurrence &&
        other.weekday == weekday &&
        other.ordinal == ordinal &&
        other.interval == interval;
  }

  @override
  int get hashCode {
    return Object.hash(
      CalendarMonthlyWeekdayRecurrence,
      weekday,
      ordinal,
      interval,
    );
  }

  @override
  String toString() {
    return "CalendarMonthlyWeekdayRecurrence(${_weekdayNames[weekday]}, "
        "ordinal: $ordinal, interval: $interval)";
  }
}

/// The [month] and [day] of every [interval]th year, the years counted
/// from the one holding a series' first date; a year without that date, as
/// a year that is no leap year lacks February 29, makes no date.
final class CalendarYearlyRecurrence extends CalendarRecurrenceRule {
  /// The [month] and [day], a date of a leap year, of every [interval]th
  /// year.
  ///
  /// Throws an [ArgumentError], in every build, naming `month` for a
  /// [month] outside 1 to 12, `day` for a [day] the month lacks in a leap
  /// year, and `interval` for an [interval] under 1.
  CalendarYearlyRecurrence({
    required this.month,
    required this.day,
    this.interval = 1,
  }) {
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, "month", "A month is 1 to 12");
    }
    // 2000 was a leap year.
    if (day < 1 || day > _daysIn(2000, month)) {
      throw ArgumentError.value(
        day,
        "day",
        "Month $month of a leap year has no day $day",
      );
    }
    if (interval < 1) {
      throw ArgumentError.value(
        interval,
        "interval",
        "An interval is at least 1",
      );
    }
  }

  /// The month, 1 to 12.
  final int month;

  /// The day of [month], a day it has in a leap year.
  final int day;

  /// The years from one candidate year to the next, at least 1.
  final int interval;

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    final firstYear = _dateOf(first).year;
    final cycle = _cycleYears ~/ interval.gcd(_cycleYears);
    final start = _firstPeriodFrom(_dateOf(from).year - firstYear, interval);
    for (var period = start; period <= start + cycle; period++) {
      final year = firstYear + period * interval;
      if (year > _lastYear) {
        return null;
      }
      if (this.day <= _daysIn(year, month)) {
        final candidate = _dayOf(year, month, this.day);
        if (candidate >= from) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// The rule of the date [days] later, where this date and that one lie
  /// together in March 1 to December 31, or together in January 1 to
  /// February 28, whose dates every year holds at the same distance from
  /// that stretch's start.
  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    if (days == 0) {
      return this;
    }
    // 2001 was no leap year, so its February ends on the 28th.
    final moved = DateTime.utc(2001, month, day + days);
    final early = month < 3 && !(month == 2 && day == 29);
    final late = month >= 3;
    final movedEarly = moved.year == 2001 && moved.month < 3;
    final movedLate = moved.year == 2001 && moved.month >= 3;
    if (!(early && movedEarly) && !(late && movedLate)) {
      return null;
    }
    return CalendarYearlyRecurrence(
      month: moved.month,
      day: moved.day,
      interval: interval,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarYearlyRecurrence &&
        other.month == month &&
        other.day == day &&
        other.interval == interval;
  }

  @override
  int get hashCode {
    return Object.hash(CalendarYearlyRecurrence, month, day, interval);
  }

  @override
  String toString() {
    return "CalendarYearlyRecurrence(month: $month, day: $day, "
        "interval: $interval)";
  }
}

/// How a series ends: never, on an inclusive date read by its year, month
/// and day, or after a count of the dates its rule makes, cancelled ones
/// included.
@immutable
final class CalendarRecurrenceEnd {
  /// A series that never ends.
  const CalendarRecurrenceEnd.never() : date = null, count = null;

  /// A series whose last date is [date]'s year, month and day.
  CalendarRecurrenceEnd.onDate(DateTime date)
    : date = DateTime(date.year, date.month, date.day),
      count = null;

  /// A series of [count] dates of its rule.
  ///
  /// Throws an [ArgumentError], in every build, naming `count` for a
  /// [count] under 1.
  CalendarRecurrenceEnd.afterCount(int count) : date = null, count = count {
    if (count < 1) {
      throw ArgumentError.value(count, "count", "A count is at least 1");
    }
  }

  /// The last date of an ending on a date, a plain local date; null for any
  /// other ending.
  final DateTime? date;

  /// The dates of an ending after a count, at least 1; null for any other
  /// ending.
  final int? count;

  /// Whether the series never ends.
  bool get isNever {
    return date == null && count == null;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarRecurrenceEnd &&
        other.date == date &&
        other.count == count;
  }

  @override
  int get hashCode {
    return Object.hash(date, count);
  }

  @override
  String toString() {
    final last = date;
    if (last != null) {
      return "CalendarRecurrenceEnd.onDate(${CalendarDates.isoDate(last)})";
    }
    if (count != null) {
      return "CalendarRecurrenceEnd.afterCount($count)";
    }
    return "CalendarRecurrenceEnd.never()";
  }
}
