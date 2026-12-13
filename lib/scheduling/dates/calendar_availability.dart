/// Availability: the stretches of each civil date a resource, or a whole
/// calendar, may be booked in, as weekly hours ([CalendarWeeklyHours]),
/// repeating hours on a recurrence rule joined with them on the dates the
/// rule makes ([CalendarRepeatingHours]), and the dated exceptions folded
/// over that union ([CalendarDatedHours]), read on the clock of the zone an
/// availability names, or where it names none on the clock of the times it
/// is read with ([CalendarAvailability]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'calendar_dates.dart';
import 'calendar_recurrence.dart';

const int _microsPerMinute = Duration.microsecondsPerMinute;
const int _microsPerDay = Duration.microsecondsPerDay;

/// The day number of 275760-09-13, the last date a `DateTime` holds.
const int _lastDateDay = 100000000;

/// The weekdays' names in [CalendarWeeklyHours.toString], which is for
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

/// [a] divided by [b], a positive divisor, rounded down, so a time before
/// the epoch falls on its own day.
int _floorDiv(int a, int b) {
  return (a - a % b) ~/ b;
}

/// [hours] sorted by their starts, two stretches that overlap or touch
/// joined into one, as an unmodifiable list.
List<CalendarDayHours> _normalized(Iterable<CalendarDayHours> hours) {
  final sorted = List<CalendarDayHours>.of(hours);
  sorted.sort((a, b) {
    return a.start.compareTo(b.start);
  });
  final joined = <CalendarDayHours>[];
  for (final stretch in sorted) {
    if (joined.isNotEmpty && stretch.start <= joined.last.end) {
      if (stretch.end > joined.last.end) {
        joined.last = CalendarDayHours(joined.last.start, stretch.end);
      }
      continue;
    }
    joined.add(stretch);
  }
  return List<CalendarDayHours>.unmodifiable(joined);
}

/// [hours] as "09:00-12:00, 13:00-17:00", for a `toString`.
String _stretchesText(List<CalendarDayHours> hours) {
  return <String>[
    for (final stretch in hours)
      "${CalendarDates.isoTime(stretch.start)}-"
          "${CalendarDates.isoTime(stretch.end)}",
  ].join(", ");
}

/// The stretches of [hours] that [cut] leaves, in order.
List<CalendarDayHours> _without(
  List<CalendarDayHours> hours,
  CalendarDayHours cut,
) {
  return <CalendarDayHours>[
    for (final stretch in hours) ...<CalendarDayHours>[
      if (cut.end <= stretch.start || stretch.end <= cut.start)
        stretch
      else ...<CalendarDayHours>[
        if (stretch.start < cut.start)
          CalendarDayHours(stretch.start, cut.start),
        if (cut.end < stretch.end) CalendarDayHours(cut.end, stretch.end),
      ],
    ],
  ];
}

/// The hours of each weekday an availability holds: per weekday, its
/// stretches ([CalendarDayHours]) sorted by their starts, two stretches
/// that overlap or touch joined into one.
@immutable
final class CalendarWeeklyHours {
  /// The stretches of each weekday, each given in any order; a weekday
  /// given none holds no hours.
  CalendarWeeklyHours({
    Iterable<CalendarDayHours> monday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> tuesday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> wednesday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> thursday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> friday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> saturday = const <CalendarDayHours>[],
    Iterable<CalendarDayHours> sunday = const <CalendarDayHours>[],
  }) : _days =
           List<List<CalendarDayHours>>.unmodifiable(<List<CalendarDayHours>>[
             _normalized(monday),
             _normalized(tuesday),
             _normalized(wednesday),
             _normalized(thursday),
             _normalized(friday),
             _normalized(saturday),
             _normalized(sunday),
           ]);

  /// [hours] on each weekday [weekdays] holds, and none on the others.
  factory CalendarWeeklyHours.on(
    CalendarWeekdaySet weekdays,
    Iterable<CalendarDayHours> hours,
  ) {
    final given = List<CalendarDayHours>.of(hours);
    List<CalendarDayHours> on(int column) {
      return weekdays.containsColumn(column) ? given : <CalendarDayHours>[];
    }

    return CalendarWeeklyHours(
      monday: on(0),
      tuesday: on(1),
      wednesday: on(2),
      thursday: on(3),
      friday: on(4),
      saturday: on(5),
      sunday: on(6),
    );
  }

  /// The normalized stretches of each weekday column, Monday's first.
  final List<List<CalendarDayHours>> _days;

  /// The stretches of the weekday [column], 0 for Monday to 6 for Sunday as
  /// `CalendarDates.weekdayColumn` counts: sorted by their starts, disjoint
  /// and apart, and unmodifiable.
  ///
  /// Throws an [ArgumentError], in every build, naming `column` for a
  /// [column] outside 0 to 6.
  List<CalendarDayHours> hoursOn(int column) {
    if (column < 0 || column >= DateTime.daysPerWeek) {
      throw ArgumentError.value(column, "column", "A weekday column is 0 to 6");
    }
    return _days[column];
  }

  @override
  bool operator ==(Object other) {
    if (other is! CalendarWeeklyHours) {
      return false;
    }
    for (var column = 0; column < DateTime.daysPerWeek; column++) {
      if (!listEquals(other._days[column], _days[column])) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode {
    return Object.hashAll(<int>[for (final day in _days) Object.hashAll(day)]);
  }

  @override
  String toString() {
    final days = <String>[
      for (var column = 0; column < DateTime.daysPerWeek; column++)
        if (_days[column].isNotEmpty)
          "${_weekdayNames[column]} ${_stretchesText(_days[column])}",
    ];
    return "CalendarWeeklyHours(${days.join("; ")})";
  }
}

/// Hours that repeat on a recurrence rule: the stretches [hours] on each
/// date [rule] makes for a series first on [firstDate], within [ending].
///
/// An availability given them through [CalendarAvailability.repeating]
/// joins their stretches with its weekday's weekly hours on each of those
/// dates, read on its clock, and folds its dated exceptions over that
/// union. They only add hours, so time off on a pattern is written by
/// shaping the hours themselves.
///
/// Two are equal where their rules are `==`, their first dates' day numbers
/// equal, their endings `==` and their stretches equal. A
/// [CalendarRecurrenceRule] declares no `==`, so a host's own rule kind
/// compares by identity unless it overrides `==`: give it value equality,
/// so two availabilities built apart from the same hours compare equal and
/// a caching store holds a source's unchanged answer as no change.
@immutable
final class CalendarRepeatingHours {
  /// The stretches [hours], given in any order, on each date [rule] makes
  /// for a series first on [firstDate]'s year, month and day, within
  /// [ending]: never ending, through an inclusive date, or after a count of
  /// the dates the rule makes from the first.
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// its values break, in this order: `rule`, where it does not make the
  /// first date; and `ending`, an ending on a date before the first. A
  /// throw of the rule's `firstDayFrom` goes through.
  ///
  /// For an ending after a count it finds the count's last date here, once,
  /// by one search over the rule's [CalendarRecurrenceRule.countBefore],
  /// whose throw goes through, so no read of a date asks a count. Where the
  /// rule makes fewer dates than the count before the last date a
  /// `DateTime` holds, its own last date ends the hours.
  factory CalendarRepeatingHours({
    required CalendarRecurrenceRule rule,
    required DateTime firstDate,
    CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
    required Iterable<CalendarDayHours> hours,
  }) {
    final firstDay = CalendarDates.dayNumber(firstDate);
    if (rule.firstDayFrom(firstDay, firstDay) != firstDay) {
      throw ArgumentError.value(
        rule,
        "rule",
        "The rule does not make the first date, "
            "${CalendarDates.isoDate(CalendarDates.dateOfDayNumber(firstDay))}",
      );
    }
    final endDate = ending.date;
    if (endDate != null && CalendarDates.dayNumber(endDate) < firstDay) {
      throw ArgumentError.value(
        ending,
        "ending",
        "Repeating hours end on their first date or later",
      );
    }
    final count = ending.count;
    return CalendarRepeatingHours._(
      rule: rule,
      firstDay: firstDay,
      ending: ending,
      lastDay: endDate != null
          ? CalendarDates.dayNumber(endDate)
          : count != null
          ? _countLastDayOf(rule, firstDay, count)
          : null,
      hours: _normalized(hours),
    );
  }

  const CalendarRepeatingHours._({
    required this.rule,
    required int firstDay,
    required this.ending,
    required int? lastDay,
    required this.hours,
  }) : _firstDay = firstDay,
       _lastDay = lastDay;

  /// The pattern of civil dates the hours repeat on.
  final CalendarRecurrenceRule rule;

  /// How the hours end.
  final CalendarRecurrenceEnd ending;

  /// The stretches of each date the rule makes, sorted by their starts, two
  /// that overlap or touch joined into one, and unmodifiable; empty where
  /// none were given, which adds no hours.
  final List<CalendarDayHours> hours;

  final int _firstDay;

  /// The day number of the last date the hours repeat on: the ending's
  /// date, or the date its count reaches; null where they never end, or
  /// where the rule makes fewer dates than the count before
  /// [_lastDateDay].
  final int? _lastDay;

  /// The first date, a plain local date.
  DateTime get firstDate {
    return CalendarDates.dateOfDayNumber(_firstDay);
  }

  /// Whether the hours hold on the day numbered [day]: a day from the first
  /// date to the last that the rule makes. It asks the rule's
  /// `firstDayFrom` once for a day in that range, and nothing for one
  /// outside it.
  bool _makesDay(int day) {
    if (day < _firstDay) {
      return false;
    }
    final last = _lastDay;
    if (last != null && day > last) {
      return false;
    }
    return rule.firstDayFrom(_firstDay, day) == day;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarRepeatingHours &&
        other.rule == rule &&
        other._firstDay == _firstDay &&
        other.ending == ending &&
        listEquals(other.hours, hours);
  }

  @override
  int get hashCode {
    return Object.hash(rule, _firstDay, ending, Object.hashAll(hours));
  }

  @override
  String toString() {
    final first = CalendarDates.isoDate(firstDate);
    return "CalendarRepeatingHours($rule, from $first, $ending, "
        "${_stretchesText(hours)})";
  }
}

/// The day number of the [count]th date [rule] makes for a series first on
/// [first], a date the rule makes, found by one search over the rule's
/// [CalendarRecurrenceRule.countBefore]; null where the rule makes fewer
/// than [count] dates before [_lastDateDay].
///
/// A rule makes at most one date a day, so no day before `first + count`
/// has [count] dates before it. The search asks the count at `first` plus
/// steps of [count], twice that and on, asking at [_lastDateDay] in place
/// of a step past it, so no sum it forms passes that day whatever [count]
/// is, and stops at the first probe the count reaches. It then halves
/// between the last probe under the count, or `first + count - 1`, and
/// that probe, to the least day before which [count] dates lie: the day
/// after the [count]th.
int? _countLastDayOf(CalendarRecurrenceRule rule, int first, int count) {
  if (count == 1) {
    return first;
  }
  final span = _lastDateDay - first;
  int? below;
  int reached;
  var step = count;
  while (true) {
    final probe = step > span ? _lastDateDay : first + step;
    if (rule.countBefore(first, probe) >= count) {
      reached = probe;
      break;
    }
    if (probe == _lastDateDay) {
      return null;
    }
    below = probe;
    // The step is at most the span here, so doubling it cannot overflow.
    step *= 2;
  }
  var low = below ?? first + count - 1;
  var high = reached;
  while (high - low > 1) {
    final middle = low + (high - low) ~/ 2;
    if (rule.countBefore(first, middle) >= count) {
      high = middle;
    } else {
      low = middle;
    }
  }
  return high - 1;
}

/// A dated exception to an availability's weekly and repeating hours: a
/// change of the stretches of one civil date, [date], that [applyTo] makes.
///
/// The module ships [CalendarTimeOff], [CalendarHoliday] and
/// [CalendarExtraHours]. A host declares an exception kind of its own by
/// extending this class in a `final` or `base` class; the availability
/// folds the exceptions of one date in the order its list gives them.
@immutable
abstract base class CalendarDatedHours {
  /// An exception on [date].
  const CalendarDatedHours(this.date);

  /// The date this exception changes, read by its year, month and day on
  /// the availability's clock; its time of day plays no part.
  final DateTime date;

  /// The stretches of [date] after this exception, given [hours], its
  /// stretches before it, sorted by their starts, disjoint and
  /// unmodifiable. The availability sorts and joins the answer as it does
  /// weekly hours, so it may come in any order.
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours);

  /// Equal where the runtime types and the dates' day numbers
  /// (`CalendarDates.dayNumber`) are; a kind with fields of its own
  /// compares them too.
  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarDatedHours &&
        CalendarDates.dayNumber(other.date) == CalendarDates.dayNumber(date);
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, CalendarDates.dayNumber(date));
  }

  @override
  String toString() {
    return "$runtimeType(${CalendarDates.isoDate(date)})";
  }
}

/// Time off on [date]: the stretches [hours] removed from that date's
/// hours, or the whole day where [hours] is null.
final class CalendarTimeOff extends CalendarDatedHours {
  /// Time off on [date], of [hours], held as an unmodifiable copy, or of
  /// the whole day where they are null.
  CalendarTimeOff(super.date, {Iterable<CalendarDayHours>? hours})
    : hours = hours == null ? null : List<CalendarDayHours>.unmodifiable(hours);

  /// The stretches removed, or null for the whole day; unmodifiable.
  final List<CalendarDayHours>? hours;

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    final removed = this.hours;
    if (removed == null) {
      return const <CalendarDayHours>[];
    }
    var left = hours;
    for (final cut in removed) {
      left = _without(left, cut);
    }
    return left;
  }

  @override
  bool operator ==(Object other) {
    return super == other &&
        other is CalendarTimeOff &&
        listEquals(other.hours, hours);
  }

  @override
  int get hashCode {
    final removed = hours;
    return Object.hash(
      super.hashCode,
      removed == null ? null : Object.hashAll(removed),
    );
  }

  @override
  String toString() {
    final removed = hours;
    return removed == null
        ? super.toString()
        : "CalendarTimeOff(${CalendarDates.isoDate(date)}, "
              "${_stretchesText(removed)})";
  }
}

/// A holiday on [date]: the whole day removed, a kind of its own so a host
/// tells it apart from time off.
final class CalendarHoliday extends CalendarDatedHours {
  /// A holiday on [date].
  const CalendarHoliday(super.date);

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    return const <CalendarDayHours>[];
  }
}

/// Extra hours on [date]: the stretches [hours] added to that date's hours.
final class CalendarExtraHours extends CalendarDatedHours {
  /// Extra [hours] on [date], held as an unmodifiable copy.
  CalendarExtraHours(super.date, Iterable<CalendarDayHours> hours)
    : hours = List<CalendarDayHours>.unmodifiable(hours);

  /// The stretches added; unmodifiable.
  final List<CalendarDayHours> hours;

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    return <CalendarDayHours>[...hours, ...this.hours];
  }

  @override
  bool operator ==(Object other) {
    return super == other &&
        other is CalendarExtraHours &&
        listEquals(other.hours, hours);
  }

  @override
  int get hashCode {
    return Object.hash(super.hashCode, Object.hashAll(hours));
  }

  @override
  String toString() {
    return "CalendarExtraHours(${CalendarDates.isoDate(date)}, "
        "${_stretchesText(hours)})";
  }
}

/// When a resource, or a whole calendar, may be booked: its [weekly] hours,
/// joined on each date with the [repeating] hours whose rules make it, and
/// the exceptions [dated] folded over the hours of their dates, on the
/// clock of [zone], or where that is null on the clock of the times it is
/// read with.
///
/// An instant is available where its wall time on that clock lies in a
/// stretch of the date the clock reads there, so a day of 23 or 25 hours
/// keeps its stretches' wall times: a stretch's bound the clock skips has
/// no instant, and a wall time the clock reads twice is available in both
/// passes where its stretch holds it. A stretch ending at 24:00 meets the
/// next date's stretch from 00:00.
///
/// Each read of a date's hours that no exception names asks each
/// repeating entry that holds stretches whether its rule makes the date,
/// one `firstDayFrom` of the rule for a date from the entry's first to its
/// last, and nothing for a date outside them; it asks no count, and lets
/// a throw of the rule through. A date at most one entry makes answers a
/// list the availability holds from its build.
@immutable
final class CalendarAvailability {
  /// The availability of [weekly] hours, with the [repeating] hours joined
  /// with them on each date their rules make, and the exceptions [dated],
  /// each date's folded over that union in the order given, on [zone]'s
  /// clock, or the clock of the times it is read with where [zone] is null.
  ///
  /// The fold reads the hours of each date [dated] names before its first
  /// exception there, as [hoursOn] does, so it asks each repeating entry's
  /// rule `firstDayFrom` of that date and lets a throw through.
  CalendarAvailability({
    required CalendarWeeklyHours weekly,
    Iterable<CalendarRepeatingHours> repeating =
        const <CalendarRepeatingHours>[],
    Iterable<CalendarDatedHours> dated = const <CalendarDatedHours>[],
    Location? zone,
  }) : this._(
         weekly,
         _repeatingSetOf(repeating),
         List<CalendarDatedHours>.unmodifiable(dated),
         zone,
       );

  CalendarAvailability._(this.weekly, this.repeating, this.dated, this.zone)
    : _held = _heldOf(weekly, repeating) {
    for (final exception in dated) {
      final day = CalendarDates.dayNumber(exception.date);
      _datedHours[day] = _normalized(exception.applyTo(_hoursOnDay(day)));
    }
  }

  /// The hours of each weekday, before the repeating hours and the
  /// exceptions.
  final CalendarWeeklyHours weekly;

  /// The repeating hours, each joined with [weekly]'s hours on the dates
  /// its rule makes; an unmodifiable set, so their order plays no part.
  final Set<CalendarRepeatingHours> repeating;

  /// The dated exceptions, an unmodifiable copy in the order given.
  final List<CalendarDatedHours> dated;

  /// The zone whose clock reads the hours, or null for the clock of the
  /// times the availability is read with: a `TZDateTime`'s zone, or the
  /// device's.
  final Location? zone;

  /// The folded stretches of each date [dated] names, by day number.
  final Map<int, List<CalendarDayHours>> _datedHours =
      <int, List<CalendarDayHours>>{};

  /// The entries of [repeating] that hold stretches, read by index, each
  /// with its stretches joined with each weekday's [weekly] hours.
  final List<_HeldRepeating> _held;

  List<CalendarDayHours> _hoursOnDay(int day) {
    final folded = _datedHours[day];
    if (folded != null) {
      return folded;
    }
    final column = CalendarDates.weekdayColumnOfDay(day);
    final held = _held;
    if (held.isEmpty) {
      return weekly._days[column];
    }
    // The first entry making the day answers its held union; a second
    // joins their stretches anew.
    var making = -1;
    List<CalendarDayHours>? joined;
    for (var index = 0; index < held.length; index++) {
      final entry = held[index].entry;
      if (!entry._makesDay(day)) {
        continue;
      }
      if (making < 0) {
        making = index;
        continue;
      }
      joined ??= <CalendarDayHours>[
        ...weekly._days[column],
        ...held[making].entry.hours,
      ];
      joined.addAll(entry.hours);
    }
    if (joined != null) {
      return _normalized(joined);
    }
    return making < 0 ? weekly._days[column] : held[making].unions[column];
  }

  /// The stretches of [date], read by its year, month and day: its
  /// weekday's [weekly] hours joined with those of each [repeating] entry
  /// whose rule makes the date, with the date's exceptions folded over
  /// them, sorted by their starts, disjoint and apart, and unmodifiable.
  ///
  /// It asks each repeating entry's rule `firstDayFrom` at most once, and
  /// no count, letting a throw of the rule through.
  List<CalendarDayHours> hoursOn(DateTime date) {
    return _hoursOnDay(CalendarDates.dayNumber(date));
  }

  /// The instants available on the civil day [day]'s date names on [day]'s
  /// clock (a `TZDateTime`'s zone, or the device's), from its day start to
  /// the next one: in order, disjoint, each joined with its neighbours
  /// where they meet, and each time on [day]'s clock, a `TZDateTime` of its
  /// zone where [day] is one.
  ///
  /// It reads the hours of each date the availability's clock reads in
  /// each span of one offset of that clock, as [hoursOn] does, so a day
  /// whose offset changes reads its date once per span, and each read asks
  /// each repeating entry's rule `firstDayFrom` at most once, letting a
  /// throw of the rule through.
  ///
  /// Throws an [ArgumentError], in every build, naming `day` for a plain
  /// UTC [day], which names no clock.
  List<({DateTime start, DateTime end})> rangesOn(DateTime day) {
    final dayZone = zoneOf(day, "day");
    final clock = zone ?? dayZone;
    final number = CalendarDates.dayNumber(day);
    final last =
        dayStartMillis(number + 1, dayZone) *
        Duration.microsecondsPerMillisecond;
    var at =
        dayStartMillis(number, dayZone) * Duration.microsecondsPerMillisecond;
    final ranges = <({int start, int end})>[];
    while (at < last) {
      final span = _offsetSpanAt(at, last, clock);
      final wallFrom = at + span.offset;
      final wallTo = span.end + span.offset;
      for (
        var date = _floorDiv(wallFrom, _microsPerDay);
        date * _microsPerDay < wallTo;
        date++
      ) {
        final base = date * _microsPerDay - span.offset;
        for (final stretch in _hoursOnDay(date)) {
          final start = math.max(base + stretch.start * _microsPerMinute, at);
          final end = math.min(base + stretch.end * _microsPerMinute, span.end);
          if (start >= end) {
            continue;
          }
          if (ranges.isNotEmpty && ranges.last.end == start) {
            ranges.last = (start: ranges.last.start, end: end);
          } else {
            ranges.add((start: start, end: end));
          }
        }
      }
      at = span.end;
    }
    DateTime onClock(int instant) {
      return CalendarDates.inZone(
        DateTime.fromMicrosecondsSinceEpoch(instant, isUtc: true),
        zone: dayZone,
      );
    }

    return List<({DateTime start, DateTime end})>.unmodifiable(
      <({DateTime start, DateTime end})>[
        for (final range in ranges)
          (start: onClock(range.start), end: onClock(range.end)),
      ],
    );
  }

  /// Whether every instant from [start] to [end], end exclusive, is
  /// available, read on [zone]'s clock or, where it is null, on [start]'s.
  ///
  /// It reads the hours of the date each span of one offset of that clock
  /// starts on, and of each next date a stretch ending at 24:00 meets, as
  /// [hoursOn] does, so each read asks each repeating entry's rule
  /// `firstDayFrom` at most once, letting a throw of the rule through.
  ///
  /// Throws an [ArgumentError], in every build, naming `end` for an [end]
  /// not after [start], and naming `start` for a plain UTC [start] where
  /// [zone] is null, which names no clock; where [zone] is given, [start]
  /// and [end] are read as instants, whatever clock they carry.
  bool holds(DateTime start, DateTime end) {
    if (!end.isAfter(start)) {
      throw ArgumentError.value(
        end,
        "end",
        "An end lies after its start, $start",
      );
    }
    return availabilityHeldUntil(this, start, end) >=
        end.microsecondsSinceEpoch;
  }

  /// The wall time, in microseconds of the wall-clock coordinate (a day
  /// number's day times its length, plus the time of day), up to which the
  /// stretches hold every wall time from [wall], a stretch ending at 24:00
  /// meeting the next date's from 00:00, bounded by [limit]; [wall] itself
  /// where no stretch holds it.
  int _wallHeldUntil(int wall, int limit) {
    var day = _floorDiv(wall, _microsPerDay);
    final ofDay = wall - day * _microsPerDay;
    CalendarDayHours? holding;
    for (final stretch in _hoursOnDay(day)) {
      if (stretch.start * _microsPerMinute <= ofDay &&
          ofDay < stretch.end * _microsPerMinute) {
        holding = stretch;
        break;
      }
    }
    if (holding == null) {
      return wall;
    }
    var end = holding.end;
    var reach = day * _microsPerDay + end * _microsPerMinute;
    while (reach < limit && end == CalendarDates.minutesPerDay) {
      day++;
      final next = _hoursOnDay(day);
      if (next.isEmpty || next.first.start != 0) {
        break;
      }
      end = next.first.end;
      reach = day * _microsPerDay + end * _microsPerMinute;
    }
    return math.min(reach, limit);
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarAvailability &&
        other.weekly == weekly &&
        setEquals(other.repeating, repeating) &&
        listEquals(other.dated, dated) &&
        other.zone == zone;
  }

  @override
  int get hashCode {
    return Object.hash(
      weekly,
      Object.hashAllUnordered(repeating),
      Object.hashAll(dated),
      zone,
    );
  }

  @override
  String toString() {
    final repeatingText = repeating.isEmpty ? "" : ", repeating: $repeating";
    return "CalendarAvailability($weekly$repeatingText, dated: $dated, "
        "zone: ${zone?.name ?? "the times' clock"})";
  }
}

/// A repeating entry an availability holds, with its stretches joined with
/// each weekday's weekly hours, Monday's first.
typedef _HeldRepeating = ({
  CalendarRepeatingHours entry,
  List<List<CalendarDayHours>> unions,
});

/// [repeating] as an unmodifiable set, the empty constant where it holds
/// none.
Set<CalendarRepeatingHours> _repeatingSetOf(
  Iterable<CalendarRepeatingHours> repeating,
) {
  final set = Set<CalendarRepeatingHours>.unmodifiable(repeating);
  return set.isEmpty ? const <CalendarRepeatingHours>{} : set;
}

/// The entries of [repeating] that hold stretches, each with its stretches
/// joined with each weekday's [weekly] hours, a weekday of none taking the
/// entry's own.
List<_HeldRepeating> _heldOf(
  CalendarWeeklyHours weekly,
  Set<CalendarRepeatingHours> repeating,
) {
  return List<_HeldRepeating>.unmodifiable(<_HeldRepeating>[
    for (final entry in repeating)
      if (entry.hours.isNotEmpty)
        (
          entry: entry,
          unions: List<List<CalendarDayHours>>.unmodifiable(
            <List<CalendarDayHours>>[
              for (final day in weekly._days)
                day.isEmpty
                    ? entry.hours
                    : _normalized(<CalendarDayHours>[...day, ...entry.hours]),
            ],
          ),
        ),
  ]);
}

/// The span of one offset of [zone]'s clock, the device's where it is null,
/// from the instant [at] in microseconds since the epoch: its end, at the
/// first change of the offset, a day after [at] or [until], whichever comes
/// first, and its offset, both in microseconds. One [offsetMillisAt] and
/// one [offsetChangeMillis].
({int end, int offset}) _offsetSpanAt(int at, int until, Location? zone) {
  const perMilli = Duration.microsecondsPerMillisecond;
  final atMs = _floorDiv(at, perMilli);
  final offset = offsetMillisAt(atMs, zone) * perMilli;
  final bound = math.min(
    until,
    (atMs + Duration.millisecondsPerDay) * perMilli,
  );
  final change = offsetChangeMillis(
    atMs,
    _floorDiv(bound + perMilli - 1, perMilli),
    zone,
  );
  return (
    end: change == null ? bound : math.min(bound, change * perMilli),
    offset: offset,
  );
}

/// The microseconds since the epoch up to which [availability] holds every
/// instant from [start], bounded by [end]: [end]'s own where it holds them
/// all, and [start]'s where [start] is not available. Read on the
/// availability's zone's clock or, where it names none, on [start]'s, by
/// spans of one offset of that clock, within each of which a wall time is
/// the instant plus the offset.
int availabilityHeldUntil(
  CalendarAvailability availability,
  DateTime start,
  DateTime end,
) {
  final zone = availability.zone ?? zoneOf(start, "start");
  final until = end.microsecondsSinceEpoch;
  var at = start.microsecondsSinceEpoch;
  while (at < until) {
    final span = _offsetSpanAt(at, until, zone);
    final held =
        availability._wallHeldUntil(at + span.offset, span.end + span.offset) -
        span.offset;
    if (held < span.end) {
      return held;
    }
    at = span.end;
  }
  return math.max(at, until);
}
