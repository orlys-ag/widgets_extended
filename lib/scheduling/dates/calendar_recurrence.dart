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

/// The day number of the first day of the year after [_lastYear], before
/// which every date a monthly or yearly kind makes lies.
final int _pastLastYear = _dayOf(_lastYear + 1, 1, 1);

/// The months of one Gregorian cycle, after which the calendar's dates and
/// weekdays repeat: 400 years of 146097 days, 20871 whole weeks.
const int _cycleMonths = 4800;

/// The years of one Gregorian cycle.
const int _cycleYears = 400;

/// The days of one Gregorian cycle.
const int _cycleDays = 146097;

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

/// The periods the five kinds' `firstDayFrom` and `countBefore` have
/// examined, in a debug build: a [CalendarDailyRecurrence] one per call
/// that answers or counts, a [CalendarWeeklyRecurrence] each week whose
/// days it scans, and the monthly and yearly kinds each candidate month or
/// year whose date they compute. Tests read differences.
int debugRecurrencePeriodCount = 0;

/// Adds one to [debugRecurrencePeriodCount] in a debug build.
void noteRecurrencePeriod() {
  assert(() {
    debugRecurrencePeriodCount++;
    return true;
  }());
}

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

/// The year of the month [monthIndex], floored, so a month before year 0
/// keeps its year.
int _yearOfMonthIndex(int monthIndex) {
  return (monthIndex - monthIndex % 12) ~/ 12;
}

/// The first day number from the day numbered `from` on, `from` being the
/// later of [first] and [day], that a monthly kind makes for a series
/// first on [first]: [dateIn] answers the day number of the kind's date in
/// a month, null where the month has none. It tries one cycle of
/// [interval]'s candidate months past the first, after which their days of
/// the month repeat, and answers null where none holds the date or the
/// candidates pass the dates `DateTime` holds.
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
    final year = _yearOfMonthIndex(month);
    if (year > _lastYear) {
      return null;
    }
    noteRecurrencePeriod();
    final candidate = dateIn(year, month % 12 + 1);
    if (candidate != null && candidate >= from) {
      return candidate;
    }
  }
  return null;
}

/// The dates a monthly kind makes for a series first on [first] before the
/// day numbered [day], [dateIn] answering its date in a month as for
/// [_firstMonthlyDay].
///
/// The candidate months are period `k`, the month `k * interval` after
/// [first]'s, from period 0 to the period of the month before [day]. Their
/// dates repeat every `cycle` periods, `interval ~/ gcd(interval, 4800)`
/// Gregorian cycles of [_cycleDays] days later, since `cycle * interval`
/// months are whole Gregorian cycles, in which month lengths and the
/// weekdays of month starts repeat; so it examines at most one cycle of
/// them, counts the whole cycles and the rest from it, and then drops
/// period 0's date where it lies before [first], and the last period's,
/// the date of the period that repeats it moved on by its whole cycles,
/// where it lies on or after [day].
int _monthlyCountBefore(
  int first,
  int day,
  int interval,
  int? Function(int year, int month) dateIn,
) {
  final before = day < _pastLastYear ? day : _pastLastYear;
  if (before <= first) {
    return 0;
  }
  final firstDate = _dateOf(first);
  final lastDate = _dateOf(before - 1);
  final firstMonth = _monthIndexOf(firstDate.year, firstDate.month);
  final lastMonth = _monthIndexOf(lastDate.year, lastDate.month);
  final periods = (lastMonth - firstMonth) ~/ interval + 1;
  final cycle = _cycleMonths ~/ interval.gcd(_cycleMonths);
  final examined = periods < cycle ? periods : cycle;
  final rest = periods % cycle;
  final lastPeriod = (periods - 1) % cycle;
  var made = 0;
  var madeInRest = 0;
  int? firstPeriodDate;
  int? lastPeriodDate;
  for (var period = 0; period < examined; period++) {
    final month = firstMonth + period * interval;
    noteRecurrencePeriod();
    final date = dateIn(_yearOfMonthIndex(month), month % 12 + 1);
    if (period == 0) {
      firstPeriodDate = date;
    }
    if (period == lastPeriod) {
      lastPeriodDate = date;
    }
    if (date != null) {
      made++;
      if (period < rest) {
        madeInRest++;
      }
    }
  }
  var count = periods ~/ cycle * made + madeInRest;
  if (firstPeriodDate != null && firstPeriodDate < first) {
    count--;
  }
  if (lastPeriodDate != null) {
    final cycleDays = interval ~/ interval.gcd(_cycleMonths) * _cycleDays;
    if (lastPeriodDate + (periods - 1) ~/ cycle * cycleDays >= before) {
      count--;
    }
  }
  return count;
}

/// A pattern of civil dates a series repeats on: the dates it makes for a
/// series whose first occurrence is on a given date. A rule is a pattern
/// alone: the series holding it, or the repeating hours of an
/// availability (`CalendarRepeatingHours`), holds its ending
/// ([CalendarRecurrenceEnd]) beside it.
///
/// A host extends it with a kind of its own, implementing [firstDayFrom];
/// where its kind can move each date by a number of days exactly,
/// [shiftedBy]; and where it can count its dates faster than a walk of
/// [firstDayFrom], [countBefore]. A rule works on day numbers
/// (`CalendarDates.dayNumber`), which name civil dates with no clock, so it
/// yields the same dates on every clock.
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

  /// How many dates the pattern makes for a series first on the day
  /// numbered [first], from [first] up to the day numbered [day], [day]
  /// excluded: 0 for a [day] on or before [first].
  ///
  /// By default it walks [firstDayFrom] from [first], asking it nothing
  /// where [day] is on or before [first], and otherwise asking it at
  /// [first] and then the day after each date it counts, until an answer
  /// is null or not before [day]. An answer before the day asked throws a
  /// [StateError] naming the rule, which ends the walk. Each of the five
  /// kinds overrides it with the same answers, counting without a walk; a
  /// host's kind that can count faster overrides it with the same answers
  /// as the walk.
  int countBefore(int first, int day) {
    if (day <= first) {
      return 0;
    }
    var count = 0;
    var asked = first;
    while (true) {
      final answer = firstDayFrom(first, asked);
      if (answer == null) {
        return count;
      }
      if (answer < asked) {
        throw StateError(
          "$this answered the day numbered $answer to the day numbered "
          "$asked, a day before the one asked",
        );
      }
      if (answer >= day) {
        return count;
      }
      count++;
      asked = answer + 1;
    }
  }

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
    noteRecurrencePeriod();
    final from = day > first ? day : first;
    return first + _firstPeriodFrom(from - first, interval) * interval;
  }

  /// The days from [first] before [day] that lie a whole number of
  /// [interval]s from [first].
  @override
  int countBefore(int first, int day) {
    if (day <= first) {
      return 0;
    }
    noteRecurrencePeriod();
    return (day - first + interval - 1) ~/ interval;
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
      noteRecurrencePeriod();
      for (var at = from; at < week + DateTime.daysPerWeek; at++) {
        if (weekdays.containsDay(at)) {
          return at;
        }
      }
    }
    final next = (index ~/ interval + 1) * interval;
    noteRecurrencePeriod();
    // The set holds a weekday, so its first in the week is found.
    for (var at = firstWeek + next * DateTime.daysPerWeek; ; at++) {
      if (weekdays.containsDay(at)) {
        return at;
      }
    }
  }

  /// The days of [weekdays] in the week of [first] from [first] on, in
  /// each [interval]th week between, and in the week of the day before
  /// [day] up to that day where that week is an [interval]th: it scans at
  /// most those two weeks.
  @override
  int countBefore(int first, int day) {
    if (day <= first) {
      return 0;
    }
    final last = day - 1;
    final firstWeek = weekdays.weekStartOfDay(first);
    final lastWeek = weekdays.weekStartOfDay(last);
    final weeks = (lastWeek - firstWeek) ~/ DateTime.daysPerWeek;
    noteRecurrencePeriod();
    if (weeks == 0) {
      return _madeBetween(first, last);
    }
    var perWeek = 0;
    for (var column = 0; column < DateTime.daysPerWeek; column++) {
      if (weekdays.containsColumn(column)) {
        perWeek++;
      }
    }
    var count =
        _madeBetween(first, firstWeek + DateTime.daysPerWeek - 1) +
        (weeks - 1) ~/ interval * perWeek;
    if (weeks % interval == 0) {
      noteRecurrencePeriod();
      count += _madeBetween(lastWeek, last);
    }
    return count;
  }

  /// The days from the day numbered [from] to the one numbered [to], both
  /// included, whose weekdays [weekdays] holds.
  int _madeBetween(int from, int to) {
    var made = 0;
    for (var at = from; at <= to; at++) {
      if (weekdays.containsDay(at)) {
        made++;
      }
    }
    return made;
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
    return _firstMonthlyDay(first, day, interval, _dateInMonth);
  }

  /// Counts over the candidate months, at most one Gregorian cycle of
  /// them, whose dates `firstDayFrom` reads too.
  @override
  int countBefore(int first, int day) {
    return _monthlyCountBefore(first, day, interval, _dateInMonth);
  }

  /// The day number of [day] of [month] of [year], null where the month
  /// does not have it.
  int? _dateInMonth(int year, int month) {
    return day <= _daysIn(year, month) ? _dayOf(year, month, day) : null;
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
    return _firstMonthlyDay(first, day, interval, _dateInMonth);
  }

  /// Counts over the candidate months, at most one Gregorian cycle of
  /// them, whose dates `firstDayFrom` reads too.
  @override
  int countBefore(int first, int day) {
    return _monthlyCountBefore(first, day, interval, _dateInMonth);
  }

  /// The day number of the [ordinal]th [weekday] of [month] of [year],
  /// null where the month has no such weekday.
  int? _dateInMonth(int year, int month) {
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
      noteRecurrencePeriod();
      if (_isIn(year)) {
        final candidate = _dayOf(year, month, this.day);
        if (candidate >= from) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// Counts over the candidate years, period `k` being the year
  /// `k * interval` after [first]'s, examining at most one Gregorian cycle
  /// of them, `cycle` periods, since their leap years repeat every
  /// `cycle`: it counts the whole cycles and the rest from it, and then
  /// drops the first period's date where it lies before [first] and the
  /// last period's where it lies in the year of the day before [day] after
  /// that day.
  @override
  int countBefore(int first, int day) {
    final before = day < _pastLastYear ? day : _pastLastYear;
    if (before <= first) {
      return 0;
    }
    final firstDate = _dateOf(first);
    final lastDate = _dateOf(before - 1);
    final periods = (lastDate.year - firstDate.year) ~/ interval + 1;
    final cycle = _cycleYears ~/ interval.gcd(_cycleYears);
    final examined = periods < cycle ? periods : cycle;
    final rest = periods % cycle;
    final lastPeriod = (periods - 1) % cycle;
    var made = 0;
    var madeInRest = 0;
    var firstPeriodMade = false;
    var lastPeriodMade = false;
    for (var period = 0; period < examined; period++) {
      noteRecurrencePeriod();
      final isIn = _isIn(firstDate.year + period * interval);
      if (period == 0) {
        firstPeriodMade = isIn;
      }
      if (period == lastPeriod) {
        lastPeriodMade = isIn;
      }
      if (isIn) {
        made++;
        if (period < rest) {
          madeInRest++;
        }
      }
    }
    var count = periods ~/ cycle * made + madeInRest;
    final beforeFirst =
        month < firstDate.month ||
        (month == firstDate.month && this.day < firstDate.day);
    if (firstPeriodMade && beforeFirst) {
      count--;
    }
    final endsInLastYear =
        firstDate.year + (periods - 1) * interval == lastDate.year;
    final afterLast =
        month > lastDate.month ||
        (month == lastDate.month && this.day > lastDate.day);
    if (endsInLastYear && lastPeriodMade && afterLast) {
      count--;
    }
    return count;
  }

  /// Whether [year] has [month]'s [day].
  bool _isIn(int year) {
    return day <= _daysIn(year, month);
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
