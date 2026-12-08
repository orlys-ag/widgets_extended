/// How a series repeats, [CalendarRepeat]: its rule and its ending, moved
/// with a series' first date by [CalendarRepeat.startingOn], and worded by
/// [calendarRecurrenceSummaryOf].
library;

import 'package:flutter/foundation.dart';

import '../../calendar/calendar.dart';
import 'calendar_kit_localizations.dart';

/// How a series repeats: the [rule] its dates follow and its [ending],
/// compared by value. The repeat field (`CalendarRepeatField`) edits one,
/// and [calendarRecurrenceSummaryOf] words it.
@immutable
final class CalendarRepeat {
  /// The repeat of [rule] ending as [ending], by default never.
  const CalendarRepeat({
    required this.rule,
    this.ending = const CalendarRecurrenceEnd.never(),
  });

  /// The pattern of civil dates the series repeats on.
  final CalendarRecurrenceRule rule;

  /// How the series ends.
  final CalendarRecurrenceEnd ending;

  /// This repeat with each field given replaced; a null argument keeps the
  /// field.
  CalendarRepeat copyWith({
    CalendarRecurrenceRule? rule,
    CalendarRecurrenceEnd? ending,
  }) {
    return CalendarRepeat(
      rule: rule ?? this.rule,
      ending: ending ?? this.ending,
    );
  }

  /// This repeat for a series first on [start]'s date, where it was made
  /// for one first on [from]'s date, the move `days` being the civil days
  /// from [from] to [start] (`CalendarDates.daysBetween`).
  ///
  /// It is this object where `days` is 0. Otherwise its rule is the rule's
  /// [CalendarRecurrenceRule.shiftedBy] of `days`, and where that answers
  /// null, a rule rebuilt for [start] keeping its interval: a
  /// [CalendarMonthlyRecurrence] takes [start]'s day; a
  /// [CalendarMonthlyWeekdayRecurrence] takes [start]'s weekday column
  /// (`CalendarDates.weekdayColumn`) and, for a negative ordinal where the
  /// day a week after [start] lies in another month, the ordinal -1, and
  /// otherwise the ordinal of [start]'s week of its month, 1 to 5; a
  /// [CalendarYearlyRecurrence] takes [start]'s month and day; and a rule
  /// of a host's kind is kept as it is. An ending on a date moves by
  /// `days` (`CalendarDates.addDays`), and any other ending is kept.
  CalendarRepeat startingOn(DateTime start, {required DateTime from}) {
    final days = CalendarDates.daysBetween(from, start);
    if (days == 0) {
      return this;
    }
    final endDate = ending.date;
    return CalendarRepeat(
      rule: rule.shiftedBy(days) ?? _ruleFor(start),
      ending: endDate == null
          ? ending
          : CalendarRecurrenceEnd.onDate(CalendarDates.addDays(endDate, days)),
    );
  }

  /// [rule] rebuilt to make [start], keeping its interval, as [startingOn]
  /// states; a rule of a host's kind as it is.
  CalendarRecurrenceRule _ruleFor(DateTime start) {
    final rule = this.rule;
    switch (rule) {
      case CalendarMonthlyRecurrence(:final interval):
        return CalendarMonthlyRecurrence(day: start.day, interval: interval);
      case CalendarMonthlyWeekdayRecurrence(:final ordinal, :final interval):
        final last =
            ordinal < 0 &&
            CalendarDates.addDays(start, DateTime.daysPerWeek).month !=
                start.month;
        return CalendarMonthlyWeekdayRecurrence(
          weekday: CalendarDates.weekdayColumn(start),
          ordinal: last ? -1 : (start.day - 1) ~/ DateTime.daysPerWeek + 1,
          interval: interval,
        );
      case CalendarYearlyRecurrence(:final interval):
        return CalendarYearlyRecurrence(
          month: start.month,
          day: start.day,
          interval: interval,
        );
      default:
        return rule;
    }
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarRepeat &&
        other.rule == rule &&
        other.ending == ending;
  }

  @override
  int get hashCode {
    return Object.hash(rule, ending);
  }

  @override
  String toString() {
    return "CalendarRepeat($rule, $ending)";
  }
}

/// The plain-words summary of [repeat] in [strings], such as "Weekly on
/// Monday, 10 times": its rule worded by the member of its kind, a daily
/// rule's [CalendarKitLocalizations.dailyRecurrenceSummary], a weekly
/// one's [CalendarKitLocalizations.weeklyRecurrenceSummary] of its
/// weekdays' names in week order, a monthly one's
/// [CalendarKitLocalizations.monthlyRecurrenceSummary], a monthly
/// weekday one's [CalendarKitLocalizations.monthlyWeekdayRecurrenceSummary]
/// and a yearly one's [CalendarKitLocalizations.yearlyRecurrenceSummary],
/// and a rule of a host's kind
/// [CalendarKitLocalizations.otherRecurrenceSummary]; then joined with an
/// ending after a count by [CalendarKitLocalizations.recurrenceCountSummary]
/// and with one on a date by
/// [CalendarKitLocalizations.recurrenceUntilSummary], and alone for a
/// series that never ends.
///
/// A weekday is named by [CalendarKitLocalizations.weekdayName] and a
/// month by [calendarStrings]' `CalendarLocalizations.monthName`. It reads
/// [repeat] alone: no series and no store.
String calendarRecurrenceSummaryOf(
  CalendarRepeat repeat, {
  CalendarKitLocalizations strings = const DefaultCalendarKitLocalizations(),
  CalendarLocalizations calendarStrings = const DefaultCalendarLocalizations(),
}) {
  final rule = repeat.rule;
  final String text;
  switch (rule) {
    case CalendarDailyRecurrence(:final interval):
      text = strings.dailyRecurrenceSummary(interval);
    case CalendarWeeklyRecurrence(:final weekdays, :final interval):
      text = strings.weeklyRecurrenceSummary(interval, <String>[
        for (final column in weekdays.columns) strings.weekdayName(column + 1),
      ]);
    case CalendarMonthlyRecurrence(:final day, :final interval):
      text = strings.monthlyRecurrenceSummary(interval, day);
    case CalendarMonthlyWeekdayRecurrence(
      :final weekday,
      :final ordinal,
      :final interval,
    ):
      text = strings.monthlyWeekdayRecurrenceSummary(
        interval,
        ordinal,
        strings.weekdayName(weekday + 1),
      );
    case CalendarYearlyRecurrence(:final month, :final day, :final interval):
      text = strings.yearlyRecurrenceSummary(
        interval,
        calendarStrings.monthName(month),
        day,
      );
    default:
      text = strings.otherRecurrenceSummary(rule);
  }
  final ending = repeat.ending;
  final count = ending.count;
  if (count != null) {
    return strings.recurrenceCountSummary(text, count);
  }
  final date = ending.date;
  if (date != null) {
    return strings.recurrenceUntilSummary(
      text,
      calendarStrings.monthName(date.month),
      date.day,
      date.year,
    );
  }
  return text;
}
