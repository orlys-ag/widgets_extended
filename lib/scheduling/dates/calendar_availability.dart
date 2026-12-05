/// Availability: the stretches of each civil date a resource, or a whole
/// calendar, may be booked in, as weekly hours ([CalendarWeeklyHours]) and
/// the dated exceptions folded over them ([CalendarDatedHours]), read on
/// the clock of the zone an availability names, or where it names none on
/// the clock of the times it is read with ([CalendarAvailability]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'calendar_dates.dart';

const int _microsPerMinute = Duration.microsecondsPerMinute;
const int _microsPerDay = Duration.microsecondsPerDay;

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

/// A dated exception to an availability's weekly hours: a change of the
/// stretches of one civil date, [date], that [applyTo] makes.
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
/// with the exceptions [dated] folded over the hours of their dates, on the
/// clock of [zone], or where that is null on the clock of the times it is
/// read with.
///
/// An instant is available where its wall time on that clock lies in a
/// stretch of the date the clock reads there, so a day of 23 or 25 hours
/// keeps its stretches' wall times: a stretch's bound the clock skips has
/// no instant, and a wall time the clock reads twice is available in both
/// passes where its stretch holds it. A stretch ending at 24:00 meets the
/// next date's stretch from 00:00.
@immutable
final class CalendarAvailability {
  /// The availability of [weekly] hours with the exceptions [dated], each
  /// date's folded in the order given, on [zone]'s clock, or the clock of
  /// the times it is read with where [zone] is null.
  CalendarAvailability({
    required this.weekly,
    Iterable<CalendarDatedHours> dated = const <CalendarDatedHours>[],
    this.zone,
  }) : dated = List<CalendarDatedHours>.unmodifiable(dated) {
    for (final exception in this.dated) {
      final day = CalendarDates.dayNumber(exception.date);
      _datedHours[day] = _normalized(exception.applyTo(_hoursOnDay(day)));
    }
  }

  /// The hours of each weekday, before the exceptions.
  final CalendarWeeklyHours weekly;

  /// The dated exceptions, an unmodifiable copy in the order given.
  final List<CalendarDatedHours> dated;

  /// The zone whose clock reads the hours, or null for the clock of the
  /// times the availability is read with: a `TZDateTime`'s zone, or the
  /// device's.
  final Location? zone;

  /// The folded stretches of each date [dated] names, by day number.
  final Map<int, List<CalendarDayHours>> _datedHours =
      <int, List<CalendarDayHours>>{};

  List<CalendarDayHours> _hoursOnDay(int day) {
    return _datedHours[day] ??
        weekly._days[CalendarDates.weekdayColumnOfDay(day)];
  }

  /// The stretches of [date], read by its year, month and day: its
  /// weekday's [weekly] hours with the date's exceptions folded over them,
  /// sorted by their starts, disjoint and apart, and unmodifiable.
  List<CalendarDayHours> hoursOn(DateTime date) {
    return _hoursOnDay(CalendarDates.dayNumber(date));
  }

  /// The instants available on the civil day [day]'s date names on [day]'s
  /// clock (a `TZDateTime`'s zone, or the device's), from its day start to
  /// the next one: in order, disjoint, each joined with its neighbours
  /// where they meet, and each time on [day]'s clock, a `TZDateTime` of its
  /// zone where [day] is one.
  List<({DateTime start, DateTime end})> rangesOn(DateTime day) {
    final dayZone = zoneOf(day);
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
  /// Throws an [ArgumentError], in every build, naming `end` for an [end]
  /// not after [start].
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
        listEquals(other.dated, dated) &&
        other.zone == zone;
  }

  @override
  int get hashCode {
    return Object.hash(weekly, Object.hashAll(dated), zone);
  }

  @override
  String toString() {
    return "CalendarAvailability($weekly, dated: $dated, "
        "zone: ${zone?.name ?? "the times' clock"})";
  }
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
  final zone = availability.zone ?? zoneOf(start);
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
