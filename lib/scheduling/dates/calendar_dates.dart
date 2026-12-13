/// Civil dates on the local wall clock or on the clock of the zone a
/// `TZDateTime` carries: the day steps, day numbers and wall minutes of
/// [CalendarDates], weekday sets, month grids, the hours of a day, and the
/// clock a time of day is named on.
///
/// Every date here is a local midnight, or for a `TZDateTime` the first
/// instant its zone's clock reads that day, built from its year, month and
/// day fields, so two dates for the same day compare equal and can key a
/// map.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart'
    show Location, TZDateTime, TzInstant, timeZoneDatabase;

export 'package:timezone/timezone.dart' show Location, TZDateTime;

/// The scheduling module's civil-date helpers and constants, on the local
/// wall clock or, for a `TZDateTime`, on the clock of its zone, which the
/// calendar counts days and minutes with: the day steps, day numbers and
/// minutes that [CalendarDayHours], [CalendarWeekdaySet], a
/// `CalendarDataSource`'s reads by days and a `CalendarEntry`'s times are
/// counted in.
///
/// Its members are static, under this class's name, so they share no name
/// with a host's own helpers.
abstract final class CalendarDates {
  /// The slot length, in minutes, of a calendar given none: the step the
  /// timed grid's rows and gestures snap to.
  static const int defaultSlotMinutes = 15;

  /// The slot lengths, in minutes, a calendar takes, each a whole number of
  /// them to an hour and so to a day.
  static const List<int> slotMinuteChoices = <int>[5, 10, 15, 20, 30, 60];

  /// The minutes of a day on the wall clock, which [CalendarDayHours] and the
  /// wall minutes ([wallMinuteOf]) count in whatever the day's length.
  static const int minutesPerDay = 1440;

  /// The start of [date]'s day, built from its year, month and day: on
  /// the clock of a `TZDateTime` [date]'s zone, the first instant that
  /// clock reads the day, a `TZDateTime` of the zone.
  static DateTime dateOnly(DateTime date) {
    if (date is TZDateTime) {
      return _zoneDayStart(dayNumber(date), date.location);
    }
    return DateTime(date.year, date.month, date.day);
  }

  /// [date] moved by [days] calendar days. Built from the fields rather than
  /// by adding a `Duration`, so a daylight-saving change cannot move the
  /// result off midnight; for a `TZDateTime` [date] the result is its zone's
  /// day start, a `TZDateTime` of the zone.
  static DateTime addDays(DateTime date, int days) {
    if (date is TZDateTime) {
      return _zoneDayStart(dayNumber(date) + days, date.location);
    }
    return DateTime(date.year, date.month, date.day + days);
  }

  /// [date] moved by [months] whole months, keeping its day of the month
  /// where the target month has it and taking the target's last day where
  /// it does not; for a `TZDateTime` [date] the result is its zone's day
  /// start, a `TZDateTime` of the zone.
  static DateTime addMonths(DateTime date, int months) {
    if (date is TZDateTime) {
      final first = DateTime.utc(date.year, date.month + months);
      final day = math.min(date.day, daysInMonth(first.year, first.month));
      return _zoneDayStart(
        dayNumber(DateTime.utc(first.year, first.month, day)),
        date.location,
      );
    }
    final first = DateTime(date.year, date.month + months);
    final day = math.min(date.day, daysInMonth(first.year, first.month));
    return DateTime(first.year, first.month, day);
  }

  /// Whole days from [from] to [to], negative when [to] is earlier.
  static int daysBetween(DateTime from, DateTime to) {
    // Counted in UTC, which has no 23 or 25 hour days.
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(to.year, to.month, to.day);
    return end.difference(start).inDays;
  }

  /// The column [date] falls in, in a week that starts on Monday.
  static int weekdayColumn(DateTime date) {
    return date.weekday - 1;
  }

  /// Whole days from 1970-01-01 to [date]'s day, counted in UTC from its
  /// year, month and day fields, so the time of day and daylight saving
  /// play no part.
  static int dayNumber(DateTime date) {
    final utc = DateTime.utc(date.year, date.month, date.day);
    return utc.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  }

  /// The [weekdayColumn] of the [dayNumber] [day]. Day 0, 1970-01-01, was a
  /// Thursday, and `%` never answers negative here.
  static int weekdayColumnOfDay(int day) {
    return (day + 3) % 7;
  }

  /// [day] when [weekdays] holds its weekday; otherwise the first later day
  /// of [day]'s month it holds, or, when the month has none, the last
  /// earlier one. A weekday set holds a weekday and every month holds each
  /// weekday, so one of them is found.
  static DateTime shownDayNear(DateTime day, CalendarWeekdaySet weekdays) {
    if (weekdays.containsDate(day)) {
      return day;
    }
    for (
      var later = addDays(day, 1);
      later.month == day.month;
      later = addDays(later, 1)
    ) {
      if (weekdays.containsDate(later)) {
        return later;
      }
    }
    var earlier = addDays(day, -1);
    while (!weekdays.containsDate(earlier)) {
      earlier = addDays(earlier, -1);
    }
    return earlier;
  }

  /// The first day after [day], or before it for a negative [direction],
  /// whose weekday [weekdays] holds.
  ///
  /// Throws an [ArgumentError], in every build, naming `direction` for a
  /// [direction] of 0.
  static DateTime nextShownDay(
    DateTime day,
    int direction,
    CalendarWeekdaySet weekdays,
  ) {
    if (direction == 0) {
      throw ArgumentError.value(
        direction,
        "direction",
        "A direction is positive or negative",
      );
    }
    var next = addDays(day, direction.sign);
    while (!weekdays.containsDate(next)) {
      next = addDays(next, direction.sign);
    }
    return next;
  }

  /// The days of [day]'s week, which starts on [weekdays]' first weekday,
  /// whose weekday [weekdays] holds, in order.
  static List<DateTime> shownDaysOfWeek(
    DateTime day,
    CalendarWeekdaySet weekdays,
  ) {
    final start = weekdays.weekStartOf(day);
    return <DateTime>[
      for (final column in weekdays.columns)
        addDays(start, weekdays.offsetOf(column)),
    ];
  }

  /// The local midnight of [day], the inverse of [dayNumber]; with [zone],
  /// the first instant that zone's clock reads the day, a `TZDateTime` of
  /// the zone, or, for a day the clock skips altogether, the instant it
  /// skips past it, a time of a later day.
  static DateTime dateOfDayNumber(int day, {Location? zone}) {
    if (zone != null) {
      return _zoneDayStart(day, zone);
    }
    final utc = DateTime.fromMillisecondsSinceEpoch(
      day * Duration.millisecondsPerDay,
      isUtc: true,
    );
    return DateTime(utc.year, utc.month, utc.day);
  }

  /// [time]'s instant on [zone]'s clock: a `TZDateTime` of [zone], typed
  /// `DateTime`, which is [time] itself where [time] is a `TZDateTime`
  /// whose location is `==` to [zone]. With no [zone], the instant on the
  /// device's clock, a plain local `DateTime`.
  static DateTime inZone(DateTime time, {Location? zone}) {
    if (zone == null) {
      if (time is TZDateTime) {
        return DateTime.fromMicrosecondsSinceEpoch(time.microsecondsSinceEpoch);
      }
      return time.toLocal();
    }
    if (time is TZDateTime && time.location == zone) {
      return time;
    }
    return TZDateTime.from(time, zone);
  }

  /// Every zone of the loaded zone database, sorted by name: an
  /// unmodifiable list, a new one at each call, which is empty until a host
  /// loads the zone data.
  static List<Location> loadedZones() {
    final zones = timeZoneDatabase.locations.values.toList();
    zones.sort((a, b) {
      return a.name.compareTo(b.name);
    });
    return List<Location>.unmodifiable(zones);
  }

  /// Whether [time] is the start of its day: the instant
  /// `DateTime(year, month, day)` gives, or the first instant its zone's
  /// clock reads the day for a `TZDateTime`, so a day of 23 or 25 hours, and
  /// one whose midnight the clock skips, has one. Throws an [ArgumentError]
  /// for a plain UTC `DateTime`, which names no clock.
  static bool isDayStart(DateTime time) {
    if (time is TZDateTime) {
      return time.microsecondsSinceEpoch ==
          _ZoneClock.around(time).dayStartMs(dayNumber(time)) *
              Duration.microsecondsPerMillisecond;
    }
    refusePlainUtc(time);
    return time == DateTime(time.year, time.month, time.day);
  }

  /// The minutes after midnight [time]'s wall clock reads.
  static int minuteOfDay(DateTime time) {
    return time.hour * 60 + time.minute;
  }

  /// The minute of its last day an end at [end] lies at: [minutesPerDay] for
  /// a day start, which ends the day before, and [minuteOfDay] otherwise.
  static int endMinuteOfDay(DateTime end) {
    return isDayStart(end) ? minutesPerDay : minuteOfDay(end);
  }

  /// [time] on the wall-clock coordinate as its clock reads it: its
  /// [dayNumber] times [minutesPerDay], plus its [minuteOfDay], so the start
  /// of a day whose clock skips its midnight lies at the minute its clock
  /// starts at. A range's end reads with [endWallMinuteOf].
  static int wallMinuteOf(DateTime time) {
    return dayNumber(time) * minutesPerDay + minuteOfDay(time);
  }

  /// The wall minute a range ending at [end] ends at: its day's minute 0,
  /// the 24:00 of the day before, for a day's start ([isDayStart]), the
  /// start of a day whose clock skips its midnight included, and
  /// [wallMinuteOf]'s otherwise. A day's 24:00 is the next day's minute 0.
  static int endWallMinuteOf(DateTime end) {
    return dayNumber(end) * minutesPerDay +
        (isDayStart(end) ? 0 : minuteOfDay(end));
  }

  /// The instant the wall minute [wall] names as a start or a time of day,
  /// on the clock of [zone], of a [from] that is a `TZDateTime` where
  /// [zone] is null, and otherwise of the device, a `TZDateTime` of the
  /// zone where a zone's clock is read: the time its day's clock reads at
  /// that hour and minute, minute 0 included, which is the day's start
  /// where its clock reads 00:00; null for a time the clock skips, minute 0
  /// of a day whose clock skips its midnight included. A range's end
  /// converts with [endAtWallMinute].
  ///
  /// On a day whose clock repeats a stretch, a time in it has two instants:
  /// the earlier, or the later where [from] lies on the same day and is
  /// itself a later occurrence ([isLaterOccurrence]), so a gesture that
  /// began in the repeated stretch stays in the occurrence it began in.
  /// [from] may be of any form, a `TZDateTime` of another zone or a plain
  /// `DateTime` included: it is read as an instant on the clock read.
  static DateTime? timeAtWallMinute(
    int wall, {
    DateTime? from,
    Location? zone,
  }) {
    return _instantAtWallMinute(wall, from, end: false, zone: zone);
  }

  /// The instant a range ending at the wall minute [wall] ends at:
  /// [timeAtWallMinute]'s, on the clock it reads and [from] read as it
  /// reads it, except that minute 0 of a day whose clock skips its
  /// midnight, the 24:00 of the day before, is the day's start. A day's
  /// 24:00 is the next day's minute 0, and a [from] on that day before
  /// picks its occurrence too: where a clock going back across midnight
  /// reads it in each pass of the day before's stretch, the later reading
  /// where [from] is a later occurrence on that day, which ends the second
  /// pass, and the earlier otherwise. The minute a stretch its day's clock
  /// repeats ends at is otherwise the instant after the stretch's second
  /// pass, whichever occurrence [from] picks.
  ///
  /// [rangeEndAtWallMinute] ends a range from the stretch's first pass there
  /// with that pass.
  static DateTime? endAtWallMinute(int wall, {DateTime? from, Location? zone}) {
    return _instantAtWallMinute(wall, from, end: true, zone: zone);
  }

  /// The instant a range from [start] ending at the wall minute [wall] ends
  /// at: [endAtWallMinute]'s, [from] read as it reads it, except where
  /// [start] lies in the first pass of a stretch its day's clock repeats and
  /// [wall] is where that stretch ends. There it is the instant the first
  /// pass ends, as the clock goes back, so the range keeps to the pass it
  /// starts in and lasts its wall minutes, and [wallSpanOf] draws it to
  /// [wall]. Throws an [ArgumentError] for a plain UTC [start], which names
  /// no clock.
  static DateTime? rangeEndAtWallMinute(
    DateTime start,
    int wall, {
    DateTime? from,
  }) {
    if (start is TZDateTime) {
      final location = start.location;
      final instant = _ZoneClock(
        location,
        wall * Duration.millisecondsPerMinute,
      ).rangeEndAt(start, wall, _inZone(from, location));
      return instant == null ? null : _zoneTime(location, instant);
    }
    refusePlainUtc(start, "start");
    // Inside one pass, instants and wall minutes run together, up to the
    // instant the clock goes back: the only one whose offset is below the
    // minute's before it, and which reads a time not after the start's when
    // the start lies in the first pass.
    final moved = start.add(Duration(minutes: wall - wallMinuteOf(start)));
    if (moved.isAfter(start) &&
        wallMinuteOf(moved) <= wallMinuteOf(start) &&
        moved.timeZoneOffset <
            moved.subtract(const Duration(minutes: 1)).timeZoneOffset) {
      return moved;
    }
    return endAtWallMinute(wall, from: from);
  }

  /// [timeAtWallMinute]'s instant where not [end], and [endAtWallMinute]'s
  /// where [end]: one reading of the clock, the two told apart only at
  /// minute 0 of a day whose clock skips its midnight.
  static DateTime? _instantAtWallMinute(
    int wall,
    DateTime? from, {
    required bool end,
    Location? zone,
  }) {
    final location = zone ?? (from is TZDateTime ? from.location : null);
    if (location != null) {
      final instant = _ZoneClock(
        location,
        wall * Duration.millisecondsPerMinute,
      ).instantAtWall(wall, _inZone(from, location), end: end);
      return instant == null ? null : _zoneTime(location, instant);
    }
    // Floored, so a wall minute before the epoch's day keeps its minute.
    final minute = wall % minutesPerDay;
    final day = (wall - minute) ~/ minutesPerDay;
    final date = dateOfDayNumber(day);
    final hour = minute ~/ 60;
    final ofHour = minute % 60;
    bool reads(DateTime time) {
      return time.year == date.year &&
          time.month == date.month &&
          time.day == date.day &&
          time.hour == hour &&
          time.minute == ofHour;
    }

    // The constructor's instant for hour 0 and minute 0 is the day's start.
    final time = minute == 0
        ? date
        : DateTime(date.year, date.month, date.day, hour, ofHour);
    // A time the clock skips rolls over to another hour.
    if (!reads(time)) {
      return end && minute == 0 ? date : null;
    }
    final fall = _deviceFallAround(day);
    if (fall == 0) {
      return time;
    }
    // The offset falls by [fall] near this day, so the time may have a
    // second instant [fall] away, whichever one the constructor picked.
    final change = Duration(milliseconds: fall);
    DateTime? earliest;
    DateTime? latest;
    for (final candidate in <DateTime>[
      time.subtract(change),
      time,
      time.add(change),
    ]) {
      if (reads(candidate)) {
        earliest ??= candidate;
        latest = candidate;
      }
    }
    // A plain UTC [from] names its instant, which the device's clock reads.
    final fromHere = from?.toLocal();
    if (fromHere != null) {
      // An end at minute 0 is the 24:00 of the day before, too.
      final fromDay = dayNumber(fromHere);
      if ((fromDay == day || end && minute == 0 && fromDay == day - 1) &&
          isLaterOccurrence(fromHere)) {
        return latest;
      }
    }
    return earliest;
  }

  /// How long the stretch of [day]'s wall time is that its clock reads
  /// twice, as a clock turned back does: the part on [day] of the wall time
  /// the clock reads again once it goes back, which is how far its offset
  /// falls where it goes back to a time of the same day. Where it goes back
  /// across midnight, each of the two days has its part: going back from
  /// 00:01 to 23:01 of the day before, that day reads 23:01 to 24:00 twice,
  /// 59 minutes, and the day it goes back from reads 00:00 to 00:01 twice.
  /// Zero where [day]'s clock reads each time of the day once. [day] is any
  /// time of the day, read as [clockGoesBackOn] reads it.
  static Duration repeatedStretchOf(DateTime day) {
    final part = _repeatedPartOf(day);
    return part == null ? Duration.zero : Duration(milliseconds: part.stretch);
  }

  /// The instant the second pass starts of the stretch [day]'s clock reads
  /// twice ([repeatedStretchOf]): the instant the clock goes back, or where
  /// it goes back from a time of [day] to one of the day before, the
  /// instant it reads [day]'s 00:00 again. Null where [day]'s clock reads
  /// each time of the day once. [day] is any time of the day, read as
  /// [dateOnly] reads it: on the clock of a `TZDateTime` [day]'s zone, the
  /// answer then a `TZDateTime` of the zone, and on the device's clock
  /// otherwise. Throws an [ArgumentError] for a plain UTC `DateTime`, which
  /// names no clock.
  static DateTime? clockGoesBackOn(DateTime day) {
    refusePlainUtc(day, "day");
    final part = _repeatedPartOf(day);
    if (part == null) {
      return null;
    }
    return day is TZDateTime
        ? _zoneTime(day.location, part.secondPass)
        : DateTime.fromMillisecondsSinceEpoch(part.secondPass);
  }

  /// Whether [time] is the later instant of a wall time its day's clock
  /// reads twice, told as of its whole minute, so the seconds past it play
  /// no part. Throws an [ArgumentError] for a plain UTC `DateTime`, which
  /// names no clock.
  static bool isLaterOccurrence(DateTime time) {
    if (time is TZDateTime) {
      return _ZoneClock.around(time).isLater(time);
    }
    refusePlainUtc(time);
    // The minute's own instant in time's occurrence: [timeAtWallMinute]
    // answers whole minutes.
    final minute = time.subtract(
      Duration(
        seconds: time.second,
        milliseconds: time.millisecond,
        microseconds: time.microsecond,
      ),
    );
    return minute != timeAtWallMinute(wallMinuteOf(time));
  }

  /// The first wall minute the clock reads whose instant in [from]'s
  /// occurrence ([timeAtWallMinute]) is not before [time], so a range from it
  /// starts at [time] or later: [time]'s own ([wallMinuteOf]) or, for a time
  /// with seconds past its minute, the next, except where its day's clock
  /// reads [time] twice and [from] picks the other instant, where it is the
  /// repeated stretch's start or the first minute after it.
  ///
  /// Those instants rise with the wall minute, whichever occurrence [from]
  /// picks, so each walk from [time]'s own minute ends at the first minute
  /// that fails its test, at most a minute past a stretch the clock repeats
  /// or skips.
  ///
  /// Throws an [ArgumentError] for a plain UTC [time], which names no clock.
  static int firstWallMinuteNotBefore(DateTime time, {DateTime? from}) {
    if (time is TZDateTime) {
      final fromIn = _inZone(from, time.location);
      final clock = _ZoneClock.around(time);
      final micros = time.microsecondsSinceEpoch;
      bool isBefore(int? instant) {
        return instant == null ||
            instant * Duration.microsecondsPerMillisecond < micros;
      }

      var wall = wallMinuteOf(time);
      while (!isBefore(clock.instantAtWall(wall - 1, fromIn, end: false))) {
        wall--;
      }
      while (isBefore(clock.instantAtWall(wall, fromIn, end: false))) {
        wall++;
      }
      return wall;
    }
    refusePlainUtc(time);
    var wall = wallMinuteOf(time);
    while (!(timeAtWallMinute(wall - 1, from: from)?.isBefore(time) ?? true)) {
      wall--;
    }
    while (timeAtWallMinute(wall, from: from)?.isBefore(time) ?? true) {
      wall++;
    }
    return wall;
  }

  /// The last wall minute whose instant as a range's end in [from]'s
  /// occurrence ([endAtWallMinute]), or where [start] is given as the end of
  /// a range from it ([rangeEndAtWallMinute]), is not after [time], so a
  /// range to it ends at [time] or earlier: [time]'s own as an end
  /// ([endWallMinuteOf]), except where its day's clock reads [time] twice
  /// and [from] picks the other instant, where it is the last minute of the
  /// repeated stretch or the last before it, as [firstWallMinuteNotBefore]
  /// walks, or the stretch's end, where a range from [start] ends with the
  /// first pass there.
  ///
  /// A range from [start] ends as [endAtWallMinute] ends it except at the
  /// stretch's end, whose instant lies between those of the minutes beside
  /// it, so the instants still rise with the wall minute.
  ///
  /// Throws an [ArgumentError] for a plain UTC [time], which names no clock.
  static int lastWallMinuteNotAfter(
    DateTime time, {
    DateTime? from,
    DateTime? start,
  }) {
    if (time is TZDateTime) {
      final location = time.location;
      final fromIn = _inZone(from, location);
      final startIn = _inZone(start, location);
      final clock = _ZoneClock.around(time);
      final micros = time.microsecondsSinceEpoch;
      int? endAt(int wall) {
        return startIn == null
            ? clock.instantAtWall(wall, fromIn, end: true)
            : clock.rangeEndAt(startIn, wall, fromIn);
      }

      bool isAfter(int? instant) {
        return instant == null ||
            instant * Duration.microsecondsPerMillisecond > micros;
      }

      final day = dayNumber(time);
      var wall =
          day * minutesPerDay +
          (micros == clock.dayStartMs(day) * Duration.microsecondsPerMillisecond
              ? 0
              : minuteOfDay(time));
      while (!isAfter(endAt(wall + 1))) {
        wall++;
      }
      while (isAfter(endAt(wall))) {
        wall--;
      }
      return wall;
    }
    refusePlainUtc(time);
    DateTime? endAt(int wall) {
      return start == null
          ? endAtWallMinute(wall, from: from)
          : rangeEndAtWallMinute(start, wall, from: from);
    }

    var wall = endWallMinuteOf(time);
    while (!(endAt(wall + 1)?.isAfter(time) ?? true)) {
      wall++;
    }
    while (endAt(wall)?.isAfter(time) ?? true) {
      wall--;
    }
    return wall;
  }

  /// The [dayNumber] of the last day a range from [start] to [end], end
  /// exclusive, has a part in: the day before an end at a day start, and the
  /// end's own day otherwise.
  static int lastDayNumberOf(DateTime start, DateTime end) {
    return isDayStart(end) ? dayNumber(end) - 1 : dayNumber(end);
  }

  /// The range from [start] to [end] in wall minutes: from its start's wall
  /// minute ([wallMinuteOf]) to its end's ([endWallMinuteOf]), except at two
  /// ends a stretch the clock repeats gives. An end at the later 00:00 of a
  /// day whose clock repeats its midnight ([isLaterOccurrence]), which reads
  /// as the 24:00 before it, ends at its day's minute the length of the
  /// repeated stretch ([repeatedStretchOf]), 01:00 for an hour, where a
  /// clock going back to 00:00 ends the first pass, so the range has a piece
  /// on the day it ends on; a range from after that first pass, which
  /// starts in the second pass of the day before's stretch where the clock
  /// goes back across midnight, ends at that 24:00. And an end whose wall
  /// minute is not after the start's is the start plus the range's length
  /// in minutes, held at the 24:00 of the end's day, the last day the range
  /// has a piece on ([lastDayNumberOf]).
  static ({int start, int end}) wallSpanOf(DateTime start, DateTime end) {
    final from = wallMinuteOf(start);
    var to = endWallMinuteOf(end);
    if (isLaterMidnight(end)) {
      // A range from before the clock goes back reads its day's stretch in
      // the first pass, up to the stretch's end.
      final part = _repeatedPartOf(end);
      if (part != null && start.millisecondsSinceEpoch < part.back) {
        to += part.stretch ~/ Duration.millisecondsPerMinute;
      }
    }
    if (to <= from) {
      to = math.min(
        from + end.difference(start).inMinutes,
        (dayNumber(end) + 1) * minutesPerDay,
      );
    }
    return (start: from, end: to);
  }

  /// The part of [span], in wall minutes, on the [dayNumber] [day], as
  /// minutes of that day with `0 <= start < end <= minutesPerDay`; null
  /// where it has none, as on a day an end at its start leaves.
  static ({int start, int end})? pieceOn(({int start, int end}) span, int day) {
    final base = day * minutesPerDay;
    final start = math.max(span.start, base) - base;
    final end = math.min(span.end, base + minutesPerDay) - base;
    if (end <= start) {
      return null;
    }
    return (start: start, end: end);
  }

  /// [date]'s year, month and day as "2026-04-21", ISO 8601's extended
  /// calendar form, for a [date] whose year is from 0 to 9999.
  static String isoDate(DateTime date) {
    final year = date.year.toString().padLeft(4, "0");
    final month = date.month.toString().padLeft(2, "0");
    final day = date.day.toString().padLeft(2, "0");
    return "$year-$month-$day";
  }

  /// "09:30" for [minute] minutes after midnight, and "24:00" for 1440: the
  /// time of day in ISO 8601's hours and minutes, for a [minute] from 0 to
  /// 1440.
  static String isoTime(int minute) {
    final hours = (minute ~/ 60).toString().padLeft(2, "0");
    final minutes = (minute % 60).toString().padLeft(2, "0");
    return "$hours:$minutes";
  }
}

/// The instant the wall minute [wall] names as a start or a time of day in
/// a pass of a stretch its day's clock reads twice, on [zone]'s clock, the
/// device's where it is null: the earliest instant reading [wall], or the
/// latest where [later], the same one where the clock reads it once; null
/// where the clock skips it. A `TZDateTime` of [zone] where it is given.
DateTime? timeAtWallMinuteInPass(
  int wall, {
  required bool later,
  Location? zone,
}) {
  if (zone != null) {
    final instant = _ZoneClock(
      zone,
      wall * Duration.millisecondsPerMinute,
    ).instantInPass(wall, later: later, end: false);
    return instant == null ? null : _zoneTime(zone, instant);
  }
  final earliest = CalendarDates.timeAtWallMinute(wall);
  if (earliest == null || !later) {
    return earliest;
  }
  return _latestOnDevice(earliest, wall);
}

/// The instant a range ending at the wall minute [wall] ends at in a pass
/// of a stretch its day's clock reads twice, on [zone]'s clock, the
/// device's where it is null. Where [later], the latest instant reading
/// [wall], the day's start for minute 0 of a day whose clock skips its
/// midnight, and null where the clock skips [wall]. Otherwise the instant
/// the clock goes back at where a first pass ends as [wall] ends, so a
/// range ending at a repeated stretch's end in its first pass ends with
/// it, and [CalendarDates.endAtWallMinute]'s instant elsewhere. A
/// `TZDateTime` of [zone] where it is given.
DateTime? endAtWallMinuteInPass(
  int wall, {
  required bool later,
  Location? zone,
}) {
  if (zone != null) {
    final clock = _ZoneClock(zone, wall * Duration.millisecondsPerMinute);
    final instant = later
        ? clock.instantInPass(wall, later: true, end: true)
        : clock.firstPassEndAt(wall) ??
              clock.instantAtWall(wall, null, end: true);
    return instant == null ? null : _zoneTime(zone, instant);
  }
  final end = CalendarDates.endAtWallMinute(wall);
  if (end == null) {
    return null;
  }
  if (later) {
    return _latestOnDevice(end, wall);
  }
  // The first pass ends where the offset falls one minute after the first
  // reading of the minute before.
  final before = CalendarDates.timeAtWallMinute(wall - 1);
  if (before != null) {
    final after = before.add(const Duration(minutes: 1));
    if (after.timeZoneOffset < before.timeZoneOffset) {
      return after;
    }
  }
  return end;
}

/// The instant a series' occurrence starting at the wall minute [wall] is
/// placed at, on [zone]'s clock, the device's where it is null: the
/// earliest instant reading [wall], so a time the clock repeats starts in
/// its first pass; and where the clock skips [wall], the instant reading
/// [wall] moved later by the skip's length, [wall] less the offset in force
/// before the skip. A `TZDateTime` of [zone] where it is given.
DateTime placedStartAtWallMinute(int wall, Location? zone) {
  final wallMs = wall * Duration.millisecondsPerMinute;
  if (zone != null) {
    final clock = _ZoneClock(zone, wallMs);
    return _zoneTime(
      zone,
      clock._firstReading(wallMs) ?? clock.instantAfterSkip(wallMs),
    );
  }
  return CalendarDates.timeAtWallMinute(wall) ?? _deviceAfterSkip(wallMs);
}

/// The instant a series' occurrence ending at the wall minute [wall], its
/// placed start's wall minute plus the series' wall length, is placed at,
/// on [zone]'s clock, the device's where it is null: where [wall] ends the
/// first pass of a stretch the clock repeats, the instant the clock goes
/// back, so an occurrence starting in that pass ends with it; otherwise as
/// [placedStartAtWallMinute] places a start, the earliest instant reading
/// [wall], or where the clock skips it that instant moved later by the
/// skip's length. A `TZDateTime` of [zone] where it is given.
DateTime placedEndAtWallMinute(int wall, Location? zone) {
  final wallMs = wall * Duration.millisecondsPerMinute;
  if (zone != null) {
    final clock = _ZoneClock(zone, wallMs);
    return _zoneTime(
      zone,
      clock.firstPassEndAt(wall) ??
          clock._firstReading(wallMs) ??
          clock.instantAfterSkip(wallMs),
    );
  }
  // The first pass ends where the offset falls one minute after the first
  // reading of the minute before, as [endAtWallMinuteInPass] reads it.
  final before = CalendarDates.timeAtWallMinute(wall - 1);
  if (before != null) {
    final after = before.add(const Duration(minutes: 1));
    if (after.timeZoneOffset < before.timeZoneOffset) {
      return after;
    }
  }
  return CalendarDates.timeAtWallMinute(wall) ?? _deviceAfterSkip(wallMs);
}

/// The instant reading [wallMs], a wall time the device's clock skips,
/// moved later by the skip's length: [wallMs] less the offset a day before,
/// which is the offset in force before the skip, since no zone changes its
/// offset twice within three days ([_deviceOffsetChange]).
DateTime _deviceAfterSkip(int wallMs) {
  return DateTime.fromMillisecondsSinceEpoch(
    wallMs - _deviceOffsetAt(wallMs - Duration.millisecondsPerDay),
  );
}

/// The latest instant reading the wall minute [wall] on the device's clock,
/// [earliest] being the earliest: [earliest] plus how far the offset falls
/// near its day ([_deviceFallAround]) where that instant reads [wall] too,
/// and [earliest] otherwise.
DateTime _latestOnDevice(DateTime earliest, int wall) {
  final minute = wall % CalendarDates.minutesPerDay;
  final fall = _deviceFallAround(
    (wall - minute) ~/ CalendarDates.minutesPerDay,
  );
  if (fall == 0) {
    return earliest;
  }
  final later = earliest.add(Duration(milliseconds: fall));
  return CalendarDates.wallMinuteOf(later) == wall ? later : earliest;
}

/// A change of a clock's offset, in milliseconds: the instant it changes
/// at, and the offsets before and after it.
typedef _OffsetChange = ({int at, int before, int after});

/// Where the clock of [day], a `TZDateTime` [day]'s zone's or the
/// device's, reads a stretch of [day]'s wall time twice, all in
/// milliseconds: the instant the clock goes back, `back`; the instant the
/// second pass of the stretch starts, `secondPass`; and the stretch's
/// length, `stretch`; of the first fall of the offset whose wall times read
/// again meet [day]'s. Null where none does.
///
/// A fall at the instant `at` from the offset `before` to `after` reads the
/// wall times from `at + after` up to `at + before` a second time, from
/// `at`. Every instant reading a time of [day] lies within a day of the
/// time, offsets lying within 14 hours of UTC, so the falls searched for
/// are those from a day before [day]'s wall times to a day after them.
({int back, int secondPass, int stretch})? _repeatedPartOf(DateTime day) {
  const msPerDay = Duration.millisecondsPerDay;
  final wall = CalendarDates.dayNumber(day) * msPerDay;
  final zone = zoneOf(day);
  final until = wall + 2 * msPerDay;
  var from = wall - msPerDay;
  while (true) {
    final change = zone == null
        ? _deviceOffsetChange(from, until)
        : _zoneOffsetChange(zone, from, until);
    if (change == null) {
      return null;
    }
    final readAgain = change.at + change.after;
    final first = math.max(readAgain, wall);
    final last = math.min(change.at + change.before, wall + msPerDay);
    if (first < last) {
      return (
        back: change.at,
        secondPass: change.at + first - readAgain,
        stretch: last - first,
      );
    }
    from = change.at;
  }
}

/// The first change of [zone]'s offset after the instant [from] and before
/// [until], in milliseconds; null where the offset holds.
_OffsetChange? _zoneOffsetChange(Location zone, int from, int until) {
  final span = zone.lookupTimeZone(from);
  if (span.end >= until) {
    return null;
  }
  return (
    at: span.end,
    before: span.timeZone.offset.inMilliseconds,
    after: zone.lookupTimeZone(span.end).timeZone.offset.inMilliseconds,
  );
}

/// The change of the device's offset after the instant [from] and by
/// [until], in milliseconds, at the first whole minute of the new offset,
/// found by bisecting the whole minutes between them; null where the offset
/// at [until] is the one at [from].
///
/// It takes the offset to change at most once between them: the zone data
/// of 1970 to 2037 changes no zone's offset twice within three days, the
/// longest span [_repeatedPartOf] asks about.
_OffsetChange? _deviceOffsetChange(int from, int until) {
  final before = _deviceOffsetAt(from);
  if (_deviceOffsetAt(until) == before) {
    return null;
  }
  const msPerMinute = Duration.millisecondsPerMinute;
  var kept = from ~/ msPerMinute;
  var changed = until ~/ msPerMinute;
  while (changed - kept > 1) {
    final middle = (kept + changed) ~/ 2;
    if (_deviceOffsetAt(middle * msPerMinute) == before) {
      kept = middle;
    } else {
      changed = middle;
    }
  }
  final at = changed * msPerMinute;
  return (at: at, before: before, after: _deviceOffsetAt(at));
}

/// The device's offset at the instant [instant], in milliseconds.
int _deviceOffsetAt(int instant) {
  return DateTime.fromMillisecondsSinceEpoch(
    instant,
  ).timeZoneOffset.inMilliseconds;
}

/// The offset, in milliseconds, of [zone]'s clock, the device's where it is
/// null, at the instant [instant] in milliseconds since the epoch: one
/// `Location.lookupTimeZone` for a zone.
int offsetMillisAt(int instant, Location? zone) {
  if (zone == null) {
    return _deviceOffsetAt(instant);
  }
  return zone.lookupTimeZone(instant).timeZone.offset.inMilliseconds;
}

/// The first instant after [from] and before [until], in milliseconds since
/// the epoch, at which the offset of [zone]'s clock, the device's where it
/// is null, changes; null where it holds. Over [_zoneOffsetChange], one
/// `Location.lookupTimeZone` where the offset holds and two where it
/// changes, and [_deviceOffsetChange], which takes the offset to change at
/// most once between them, so a caller asks spans of at most one day.
int? offsetChangeMillis(int from, int until, Location? zone) {
  final change = zone == null
      ? _deviceOffsetChange(from, until)
      : _zoneOffsetChange(zone, from, until);
  if (change == null || change.at >= until) {
    return null;
  }
  return change.at;
}

/// How far the device's offset falls, in milliseconds, from a day before
/// the wall times of the day numbered [day] to a day after them, where
/// every instant reading one of its times lies, or zero where it does not
/// fall; so a time of the day its clock reads twice has its two instants
/// that far apart. Asks two offsets, taking the offset to change at most
/// once there, as [_deviceOffsetChange] does.
int _deviceFallAround(int day) {
  const msPerDay = Duration.millisecondsPerDay;
  final wall = day * msPerDay;
  final fall =
      _deviceOffsetAt(wall - msPerDay) - _deviceOffsetAt(wall + 2 * msPerDay);
  return fall > 0 ? fall : 0;
}

/// Whether [time]'s clock reads its whole minute twice, as in a stretch a
/// clock turned back repeats. Throws an [ArgumentError] for a plain UTC
/// `DateTime`, which names no clock.
bool isRepeatedTime(DateTime time) {
  if (time is TZDateTime) {
    return _ZoneClock.around(time).isRepeated(time);
  }
  refusePlainUtc(time);
  final wall = CalendarDates.wallMinuteOf(time);
  final earliest = CalendarDates.timeAtWallMinute(wall);
  return earliest != null &&
      !_latestOnDevice(earliest, wall).isAtSameMomentAs(earliest);
}

/// Whether [time]'s clock goes back at its whole minute: the offset there
/// is below the offset a minute before, so the minute is the instant a
/// repeated stretch's first pass ends. Throws an [ArgumentError] for a
/// plain UTC `DateTime`, which names no clock.
bool isClockGoingBackAt(DateTime time) {
  if (time is TZDateTime) {
    return _ZoneClock.around(time).goesBackAt(time);
  }
  refusePlainUtc(time);
  final minute = time.subtract(
    Duration(
      seconds: time.second,
      milliseconds: time.millisecond,
      microseconds: time.microsecond,
    ),
  );
  return minute.timeZoneOffset <
      minute.subtract(const Duration(minutes: 1)).timeZoneOffset;
}

int daysInMonth(int year, int month) {
  // Day 0 of the next month is the last day of this one.
  return DateTime(year, month + 1, 0).day;
}

/// The Monday of [date]'s week, at its day start.
DateTime weekStartOf(DateTime date) {
  return CalendarDates.addDays(
    CalendarDates.dateOnly(date),
    -CalendarDates.weekdayColumn(date),
  );
}

/// A set of weekdays, each named by its weekday column
/// (`CalendarDates.weekdayColumn`), Monday 0 and Sunday 6, and the
/// weekday a week starts on, [firstColumn]: the shown weekdays and their
/// order, in every view of the calendar.
@immutable
final class CalendarWeekdaySet {
  const CalendarWeekdaySet._(this._bits, [this.firstColumn = 0]);

  /// The columns' names in [toString], which is for developers and so is
  /// not localized.
  static const List<String> _columnNames = <String>[
    "Mo",
    "Tu",
    "We",
    "Th",
    "Fr",
    "Sa",
    "Su",
  ];

  /// The weekdays [columns] names, each 0 to 6, in weeks that start on
  /// the weekday [firstColumn] names.
  ///
  /// Throws an [ArgumentError], in every build, naming `firstColumn` for a
  /// [firstColumn] outside 0 to 6, and then `columns` for a column outside
  /// 0 to 6 and for [columns] that name no weekday, so every set holds a
  /// weekday.
  factory CalendarWeekdaySet.of(Iterable<int> columns, {int firstColumn = 0}) {
    if (firstColumn < 0 || firstColumn >= DateTime.daysPerWeek) {
      throw ArgumentError.value(
        firstColumn,
        "firstColumn",
        "A weekday column is 0 to 6",
      );
    }
    var bits = 0;
    for (final column in columns) {
      if (column < 0 || column >= DateTime.daysPerWeek) {
        throw ArgumentError.value(
          columns,
          "columns",
          "A weekday column is 0 to 6, not $column",
        );
      }
      bits |= 1 << column;
    }
    if (bits == 0) {
      throw ArgumentError.value(
        columns,
        "columns",
        "A weekday set holds a weekday",
      );
    }
    return CalendarWeekdaySet._(bits, firstColumn);
  }

  /// Every day of the week, from Monday.
  static const CalendarWeekdaySet all = CalendarWeekdaySet._(0x7F);

  /// Monday to Friday, from Monday.
  static const CalendarWeekdaySet workweek = CalendarWeekdaySet._(0x1F);

  /// Bit `n` is set when the set holds the column `n`.
  final int _bits;

  /// The weekday column (`CalendarDates.weekdayColumn`) of the weekday a
  /// week starts on.
  final int firstColumn;

  /// These weekdays in weeks that start on the weekday [column] names.
  ///
  /// Throws an [ArgumentError], in every build, naming `column` for a
  /// [column] outside 0 to 6.
  CalendarWeekdaySet startingOn(int column) {
    if (column < 0 || column >= DateTime.daysPerWeek) {
      throw ArgumentError.value(column, "column", "A weekday column is 0 to 6");
    }
    return CalendarWeekdaySet._(_bits, column);
  }

  /// The weekday columns the set holds, in week order: from [firstColumn]
  /// on, wrapping past Sunday.
  List<int> get columns {
    return <int>[
      for (var offset = 0; offset < DateTime.daysPerWeek; offset++)
        if (containsColumn(columnAt(offset))) columnAt(offset),
    ];
  }

  /// The weekday column [offset] days after the week's first day.
  int columnAt(int offset) {
    return (firstColumn + offset) % DateTime.daysPerWeek;
  }

  /// The days from the week's first day to the weekday [column]: 0 to 6.
  int offsetOf(int column) {
    return (column - firstColumn) % DateTime.daysPerWeek;
  }

  /// The first day of the week holding [date], at its day start.
  DateTime weekStartOf(DateTime date) {
    return CalendarDates.addDays(
      CalendarDates.dateOnly(date),
      -offsetOf(CalendarDates.weekdayColumn(date)),
    );
  }

  /// The day number (`CalendarDates.dayNumber`) of the first day of the
  /// week holding the day numbered [day].
  int weekStartOfDay(int day) {
    return day - offsetOf(CalendarDates.weekdayColumnOfDay(day));
  }

  /// Whether the set holds the weekday column [column].
  bool containsColumn(int column) {
    return _bits & (1 << column) != 0;
  }

  /// Whether the set holds the weekday of the day numbered [day]
  /// (`CalendarDates.dayNumber`).
  bool containsDay(int day) {
    return containsColumn(CalendarDates.weekdayColumnOfDay(day));
  }

  /// Whether the set holds the weekday of [date].
  bool containsDate(DateTime date) {
    return containsColumn(CalendarDates.weekdayColumn(date));
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarWeekdaySet &&
        other._bits == _bits &&
        other.firstColumn == firstColumn;
  }

  @override
  int get hashCode {
    return Object.hash(_bits, firstColumn);
  }

  @override
  String toString() {
    final names = <String>[for (final column in columns) _columnNames[column]];
    return "CalendarWeekdaySet(${names.join(", ")}; "
        "from ${_columnNames[firstColumn]})";
  }
}

/// Whether [time] is the later 00:00 of a day whose clock repeats its
/// midnight, or a time inside its minute: a time reading 00:00 on its
/// clock that [CalendarDates.isLaterOccurrence] names. Where the clock goes
/// back to 00:00, it is the instant the stretch's first pass ends. Throws an
/// [ArgumentError] for a plain UTC `DateTime`, which names no clock.
bool isLaterMidnight(DateTime time) {
  refusePlainUtc(time);
  // A day's start is the earlier 00:00, and the cheaper test.
  return time.hour == 0 &&
      time.minute == 0 &&
      !CalendarDates.isDayStart(time) &&
      CalendarDates.isLaterOccurrence(time);
}

/// The first range of [length] wall minutes, [slotMinutes] where it is
/// null, on [day] whose start its clock reads
/// ([CalendarDates.timeAtWallMinute]) and whose end converts
/// ([CalendarDates.rangeEndAtWallMinute]), that [isFree] takes where it is
/// given, and that ends by its minute [until]: the one from its minute
/// [from], or where that one is not, the first from a later minute on the
/// grid of [slotMinutes] from midnight; null where none is. Each time is in
/// [occurrence]'s occurrence where [day]'s clock repeats it, as
/// [CalendarDates.timeAtWallMinute]'s `from` picks; the clock is the zone's
/// of a [day] that is a `TZDateTime`, and the device's otherwise.
///
/// Where [elapsed], a range lasts [length] minutes of elapsed time instead,
/// its end its start plus them, and ends by [until] where its wall span
/// ([CalendarDates.wallSpanOf]) does, as the hours read a range's end
/// ([hoursEndMinuteOf]); the search takes each start from [from] before
/// [until], since across the instant a clock goes back a later start's
/// range can end at an earlier wall minute.
///
/// Where [secondPass] is given, its `at` the instant the second pass starts of
/// the stretch [day]'s clock reads twice ([CalendarDates.clockGoesBackOn]),
/// for a search that reads the first pass of that stretch and whose first
/// start the caller has found to lie before the stretch's end in time, the
/// search reads the second pass once the walk reaches the stretch's end, or
/// at once where [from] lies there or after it, as rounding a first-pass time
/// up to the grid can give, before the minutes after the stretch, so the
/// ranges come in the order of their starts' instants: from the stretch's
/// start, or from its `from` where that is later, on the grid of
/// [slotMinutes], each in the second pass, ending by [until] as any range
/// does. [isFree] is asked of the ranges in that order.
///
/// Where [lastStart] is given, the walk ends at the first range whose start
/// is after [lastStart], asking [isFree] of none from there: as it reads
/// the starts in the order of their instants, every later start is after
/// it too.
({DateTime start, DateTime end})? firstReadableSlot(
  DateTime day,
  int from,
  int until,
  int slotMinutes, {
  int? length,
  bool elapsed = false,
  DateTime? occurrence,
  bool Function(DateTime start, DateTime end)? isFree,
  ({DateTime at, int from})? secondPass,
  DateTime? lastStart,
}) {
  final zone = zoneOf(day);
  final base = CalendarDates.dayNumber(day) * CalendarDates.minutesPerDay;
  final span = length ?? slotMinutes;
  final duration = Duration(minutes: span);

  bool fits(int minute) {
    return elapsed ? minute < until : minute + span <= until;
  }

  // Set once a start lies after [lastStart], which ends the walk.
  var past = false;

  ({DateTime start, DateTime end})? rangeAt(int minute, DateTime? reading) {
    final start = CalendarDates.timeAtWallMinute(
      base + minute,
      from: reading,
      zone: zone,
    );
    if (start == null) {
      return null;
    }
    if (lastStart != null && start.isAfter(lastStart)) {
      past = true;
      return null;
    }
    if (elapsed) {
      final end = start.add(duration);
      if (CalendarDates.wallSpanOf(start, end).end - base <= until &&
          (isFree?.call(start, end) ?? true)) {
        return (start: start, end: end);
      }
      return null;
    }
    final end = CalendarDates.rangeEndAtWallMinute(
      start,
      base + minute + span,
      from: reading,
    );
    if (end != null && (isFree?.call(start, end) ?? true)) {
      return (start: start, end: end);
    }
    return null;
  }

  // The second pass's minutes, from [passFrom] before [passEnd], read once
  // the walk reaches [passEnd]; null once read, or where none is.
  int? passFrom;
  var passEnd = 0;
  if (secondPass != null) {
    final stretchStart = CalendarDates.minuteOfDay(secondPass.at);
    passEnd = stretchStart + CalendarDates.repeatedStretchOf(day).inMinutes;
    final first = math.max(secondPass.from, stretchStart);
    passFrom = (first + slotMinutes - 1) ~/ slotMinutes * slotMinutes;
  }

  ({DateTime start, DateTime end})? secondPassRange(int first) {
    for (
      var minute = first;
      minute < passEnd && fits(minute);
      minute += slotMinutes
    ) {
      final range = rangeAt(minute, secondPass!.at);
      if (range != null || past) {
        return range;
      }
    }
    return null;
  }

  var minute = from;
  while (fits(minute)) {
    final pass = passFrom;
    if (pass != null && minute >= passEnd) {
      passFrom = null;
      final range = secondPassRange(pass);
      if (range != null || past) {
        return range;
      }
    }
    final range = rangeAt(minute, occurrence);
    if (range != null || past) {
      return range;
    }
    minute = (minute ~/ slotMinutes + 1) * slotMinutes;
  }
  final pass = passFrom;
  return pass == null ? null : secondPassRange(pass);
}

/// The minute of its last day at which the hours read a range from
/// [start] to [end] to end ([CalendarDayHours.holdsTimes]): the minute of
/// the end's day at which the range's wall span
/// ([CalendarDates.wallSpanOf]) ends, as Week and Day draw it, which is
/// [CalendarDates.endMinuteOfDay]'s except for an end at the later 00:00
/// ([isLaterMidnight]) and one in a repeated stretch's second pass whose
/// time is not after the start's; and [CalendarDates.endMinuteOfDay]'s for
/// an end at a day start, or one not after [start].
int hoursEndMinuteOf(DateTime start, DateTime end) {
  if (CalendarDates.isDayStart(end) || !end.isAfter(start)) {
    return CalendarDates.endMinuteOfDay(end);
  }
  return CalendarDates.wallSpanOf(start, end).end -
      CalendarDates.dayNumber(end) * CalendarDates.minutesPerDay;
}

final RegExp _isoDatePattern = RegExp(r"^(\d{4})-(\d{2})-(\d{2})$");

/// The local midnight, on the device's clock, [text] names in the form
/// [CalendarDates.isoDate] writes, or null when it is not a real date in
/// that form.
DateTime? parseIsoDate(String text) {
  final match = _isoDatePattern.firstMatch(text);
  if (match == null) {
    return null;
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  // `DateTime` rolls an out-of-range month or day over into the next
  // field, so a date that does not exist reads back different fields.
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

/// The day number ([CalendarDates.dayNumber]) of the date [text] names in
/// the form [CalendarDates.isoDate] writes, or null when it is not a real
/// date in that form: read as a UTC date, so no clock plays a part and a
/// date the device's clock skips whole still names its day.
int? dayNumberOfIsoDate(String text) {
  final match = _isoDatePattern.firstMatch(text);
  if (match == null) {
    return null;
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

/// The date of the day number [day] ([CalendarDates.dayNumber]) in the
/// form [CalendarDates.isoDate] writes, read from its UTC date, so no clock
/// plays a part and a date the device's clock skips whole is still written.
String isoDateOfDayNumber(int day) {
  return CalendarDates.isoDate(
    DateTime.fromMillisecondsSinceEpoch(
      day * Duration.millisecondsPerDay,
      isUtc: true,
    ),
  );
}

/// The weeks one month occupies, each starting on [weekdays]' first
/// weekday, with a column for each weekday [weekdays] holds, in its
/// order. Row 0 is the first week holding a shown day
/// of the month and the last row the last such week, so a month takes
/// four to six rows; the cells before the month's first day and after its
/// last belong to the adjacent months.
@immutable
final class CalendarMonthGrid {
  /// The grid of [month] of [year], for a [month] from 1 to 12.
  factory CalendarMonthGrid(
    int year,
    int month, {
    CalendarWeekdaySet weekdays = CalendarWeekdaySet.all,
  }) {
    final leading = weekdays.offsetOf(
      CalendarDates.weekdayColumn(DateTime(year, month)),
    );
    final days = daysInMonth(year, month);
    final columns = <int>[
      for (final column in weekdays.columns) weekdays.offsetOf(column),
    ];
    bool holdsShownDay(int week) {
      for (final column in columns) {
        final day = week * DateTime.daysPerWeek + column - leading + 1;
        if (day >= 1 && day <= days) {
          return true;
        }
      }
      return false;
    }

    // Only the first and the last week can miss: a month of at least 28
    // days covers every weekday of each week between them.
    final weeks = (leading + days + 6) ~/ DateTime.daysPerWeek;
    final first = holdsShownDay(0) ? 0 : 1;
    final last = holdsShownDay(weeks - 1) ? weeks - 1 : weeks - 2;
    return CalendarMonthGrid._(
      year,
      month,
      weekdays,
      leading,
      List<int>.unmodifiable(columns),
      first,
      last - first + 1,
    );
  }

  const CalendarMonthGrid._(
    this.year,
    this.month,
    this.weekdays,
    this._leading,
    this._columns,
    this._firstWeek,
    this.weekCount,
  );

  /// The grid of [date]'s month.
  factory CalendarMonthGrid.of(
    DateTime date, {
    CalendarWeekdaySet weekdays = CalendarWeekdaySet.all,
  }) {
    return CalendarMonthGrid(date.year, date.month, weekdays: weekdays);
  }

  /// The month's year.
  final int year;

  /// The month, 1 to 12.
  final int month;

  /// The weekdays the grid's columns show, in their order, and the weekday
  /// its weeks start on.
  final CalendarWeekdaySet weekdays;

  /// Cells of the month's first week, from its first weekday, before its
  /// first day.
  final int _leading;

  /// The days from a week's first day to the weekday each grid column
  /// shows, ascending.
  final List<int> _columns;

  /// The week of the month, counted from its first, that row 0 shows.
  final int _firstWeek;

  /// The grid's rows, four to six.
  final int weekCount;

  /// The grid's columns, one per weekday [weekdays] holds.
  int get columnCount {
    return _columns.length;
  }

  /// The day in row 0's first cell, which may belong to the month before.
  DateTime get firstDay {
    return dateAt(0, 0);
  }

  /// The day in the last row's last cell, which may belong to the month
  /// after.
  DateTime get lastDay {
    return dateAt(weekCount - 1, columnCount - 1);
  }

  /// The day in the cell at [row] and [col], for a [row] from 0 to
  /// [weekCount] - 1 and a [col] from 0 to [columnCount] - 1, which may
  /// belong to the month before or after.
  DateTime dateAt(int row, int col) {
    return DateTime(
      year,
      month,
      1 - _leading + (row + _firstWeek) * DateTime.daysPerWeek + _columns[col],
    );
  }

  /// Whether [date] is a day of this month.
  bool contains(DateTime date) {
    return date.year == year && date.month == month;
  }

  /// The cell showing [date], which must be a day of this month whose
  /// weekday [weekdays] holds.
  ({int row, int col}) cellOf(DateTime date) {
    assert(contains(date), "$date is not in $year-$month");
    assert(weekdays.containsDate(date), "$date is not on a shown weekday");
    final index = _leading + date.day - 1;
    return (
      row: index ~/ DateTime.daysPerWeek - _firstWeek,
      col: _columns.indexOf(index % DateTime.daysPerWeek),
    );
  }
}

/// A stretch of one day, from [start] to [end] minutes after midnight: the
/// part of each day a calendar shows and schedules in, or a stretch of an
/// availability's hours (`CalendarWeeklyHours`, `CalendarDatedHours`).
@immutable
final class CalendarDayHours {
  /// The hours from [start] to [end] minutes after midnight, with [start]
  /// before [end], inside one day.
  ///
  /// Throws an [ArgumentError], in every build, naming `start` for a
  /// [start] under 0, and `end` for an [end] past
  /// `CalendarDates.minutesPerDay` or not after [start].
  CalendarDayHours(this.start, this.end) {
    if (start < 0) {
      throw ArgumentError.value(
        start,
        "start",
        "Day hours start at 00:00 or later",
      );
    }
    if (end > CalendarDates.minutesPerDay) {
      throw ArgumentError.value(
        end,
        "end",
        "Day hours end at 24:00 or earlier",
      );
    }
    if (end <= start) {
      throw ArgumentError.value(
        end,
        "end",
        "Day hours end after their start, $start",
      );
    }
  }

  const CalendarDayHours._(this.start, this.end);

  /// The whole day, 00:00 to 24:00.
  static const CalendarDayHours allDay = CalendarDayHours._(
    0,
    CalendarDates.minutesPerDay,
  );

  /// Minutes after midnight.
  final int start;

  /// Minutes after midnight.
  final int end;

  /// The slots of [slotMinutes] from [start] to [end], which must both lie
  /// on that slot grid ([isOnSlotsOf]).
  int slotCountOf(int slotMinutes) {
    assert(
      isOnSlotsOf(slotMinutes),
      "$this does not start and end on the grid of $slotMinutes-minute "
      "slots.",
    );
    return (end - start) ~/ slotMinutes;
  }

  /// Whether [start] and [end] both lie on the grid of [slotMinutes]-minute
  /// slots from midnight.
  bool isOnSlotsOf(int slotMinutes) {
    return start % slotMinutes == 0 && end % slotMinutes == 0;
  }

  /// These hours widened to the grid of [slotMinutes]-minute slots from
  /// midnight: [start] rounded down and [end] up to it, so the hours
  /// themselves where they lie on it. [slotMinutes] divides a day, as each
  /// of `CalendarDates.slotMinuteChoices` does, so the end stays inside
  /// the day. It constructs the hours it answers, so for a slot length
  /// that takes the end past 24:00 it throws the constructor's
  /// [ArgumentError].
  CalendarDayHours roundedOutTo(int slotMinutes) {
    if (isOnSlotsOf(slotMinutes)) {
      return this;
    }
    return CalendarDayHours(
      start - start % slotMinutes,
      (end + slotMinutes - 1) ~/ slotMinutes * slotMinutes,
    );
  }

  /// Whether the minutes [from] to [to] lie inside these hours.
  bool contains(int from, int to) {
    return from >= start && to <= end;
  }

  /// Whether a range may start at [minute] after midnight inside these
  /// hours: from [start] to before [end].
  bool holdsStart(int minute) {
    return start <= minute && minute < end;
  }

  /// Whether a range may end at [minute] after midnight inside these
  /// hours: from after [start] to [end].
  bool holdsEnd(int minute) {
    return start < minute && minute <= end;
  }

  /// Whether these hours hold the range from [from] to [to], all-day where
  /// [isAllDay] and timed otherwise, as the caller tells it: every all-day
  /// range, which no hours limit; and a timed one whose start's minute of
  /// its day (`CalendarDates.minuteOfDay`) they hold as a start and whose
  /// end's minute on its last day (`CalendarDates.endMinuteOfDay`) they
  /// hold as an end, except an end at the later 00:00 of a day whose clock
  /// repeats its midnight, a time reading 00:00 that
  /// `CalendarDates.isLaterOccurrence` names, which they hold where Week
  /// and Day draw it: at the minute the repeated stretch's first pass ends,
  /// 01:00 for an hour, whatever day the range starts on; and an end in a
  /// repeated stretch's second pass whose time is not after the start's,
  /// which they also hold where Week and Day draw it: at the start's minute
  /// plus the range's length, or the day's 24:00 where that is later. So
  /// an overnight range may cross the hours' end and start, and a timed
  /// range from a day start to a day start lies inside them only where they
  /// run from 00:00 to 24:00. Throws an [ArgumentError] naming a plain UTC
  /// time of a timed range, which names no clock.
  bool holdsTimes(DateTime from, DateTime to, {required bool isAllDay}) {
    if (isAllDay) {
      return true;
    }
    refusePlainUtc(from, "from");
    refusePlainUtc(to, "to");
    return holdsStart(CalendarDates.minuteOfDay(from)) &&
        holdsEnd(hoursEndMinuteOf(from, to));
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarDayHours &&
        other.start == start &&
        other.end == end;
  }

  @override
  int get hashCode {
    return Object.hash(start, end);
  }

  @override
  String toString() {
    return "CalendarDayHours("
        "${CalendarDates.isoTime(start)}-${CalendarDates.isoTime(end)})";
  }
}

/// How the calendar names a time of day (`CalendarLocalizations.formatTime`).
enum CalendarHourLabelFormat {
  /// The 24-hour clock: "13:00" in English.
  twentyFourHour,

  /// The 12-hour clock: "1 PM" in English.
  twelveHour,
}

/// The clock [time] chooses: a `TZDateTime`'s zone, and null, the device's,
/// for a plain local time. Throws an [ArgumentError] naming [name] for a
/// plain UTC time ([refusePlainUtc]).
Location? zoneOf(DateTime time, [String name = "time"]) {
  if (time is TZDateTime) {
    return time.location;
  }
  refusePlainUtc(time, name);
  return null;
}

/// Throws an [ArgumentError] naming [name] where [time] is a plain UTC
/// `DateTime`, a UTC time that is no `TZDateTime`: the calendar reads the
/// device's clock for a plain local time and a zone's for a `TZDateTime`,
/// so such a time names no clock where it would choose one. A helper given
/// a zone reads any time's instant on it instead.
void refusePlainUtc(DateTime time, [String name = "time"]) {
  if (time.isUtc && time is! TZDateTime) {
    throw ArgumentError.value(
      time,
      name,
      "A plain UTC time names no clock: give a local time or a TZDateTime",
    );
  }
}

/// The day start, on [zone]'s clock, of the date a plain [day] reads:
/// [day] itself where [zone] is null or [day] is a `TZDateTime`, and
/// otherwise [CalendarDates.dateOfDayNumber] of its date.
DateTime zonedDayOf(DateTime day, Location? zone) {
  if (zone == null || day is TZDateTime) {
    return day;
  }
  return CalendarDates.dateOfDayNumber(
    CalendarDates.dayNumber(day),
    zone: zone,
  );
}

/// The instant of the start of the day numbered [day] on [zone]'s clock,
/// the device's where [zone] is null, in milliseconds since the epoch.
int dayStartMillis(int day, Location? zone) {
  if (zone == null) {
    return CalendarDates.dateOfDayNumber(day).millisecondsSinceEpoch;
  }
  return _ZoneClock(zone, day * Duration.millisecondsPerDay).dayStartMs(day);
}

/// Whether [a] and [b] are the same time: by instant where either is a
/// `TZDateTime`, and by `==` otherwise, so two plain values answer as they
/// do alone, a plain UTC time and a local one at the same instant unequal,
/// and two nulls are the same.
bool sameTime(DateTime? a, DateTime? b) {
  if (a != null && b != null && (a is TZDateTime || b is TZDateTime)) {
    return a.isAtSameMomentAs(b);
  }
  return a == b;
}

/// The first day start, on [zone]'s clock, of the day numbered [day], or
/// where the clock skips the day the instant it skips past it, as a
/// `TZDateTime` of [zone].
DateTime _zoneDayStart(int day, Location zone) {
  return _zoneTime(
    zone,
    _ZoneClock(zone, day * Duration.millisecondsPerDay).dayStartMs(day),
  );
}

/// The time at [instant] on [zone]'s clock.
TZDateTime _zoneTime(Location zone, int instant) {
  return TZDateTime.fromMillisecondsSinceEpoch(zone, instant);
}

/// [time] as a `TZDateTime` of [location] where it is of another zone or
/// plain; null for a null [time].
TZDateTime? _inZone(DateTime? time, Location location) {
  if (time == null) {
    return null;
  }
  return time is TZDateTime && time.location == location
      ? time
      : TZDateTime.from(time, location);
}

/// How far a [_ZoneClock]'s window reaches either side of a wall time,
/// which holds every instant reading it, whatever the zone's offset.
const int _windowMs = 2 * Duration.millisecondsPerDay;

/// One helper call's reading of a zone's clock: the stretches of one
/// offset that meet the window of [_windowMs] either side of a wall time,
/// from `Location.lookupTimeZone`, whose answers bound each stretch.
///
/// A wall time's instants are `wall - offset` for each stretch that holds
/// that instant: none where the clock skips the wall time, one where it
/// reads it once, and two where it repeats it. Each wall time asks no
/// further lookup; the window is fetched again only when a walk leaves it.
final class _ZoneClock {
  _ZoneClock(this._location, int wallMs) {
    _cover(wallMs);
  }

  /// The clock around [time]'s own wall time.
  factory _ZoneClock.around(TZDateTime time) {
    return _ZoneClock(
      time.location,
      CalendarDates.wallMinuteOf(time) * Duration.millisecondsPerMinute,
    );
  }

  final Location _location;

  /// The stretches that meet the window, in ascending order.
  final List<TzInstant> _spans = <TzInstant>[];

  int _first = 0;
  int _last = -1;

  void _cover(int wallMs) {
    if (wallMs >= _first && wallMs <= _last) {
      return;
    }
    _first = wallMs - _windowMs;
    _last = wallMs + _windowMs;
    _spans.clear();
    var span = _location.lookupTimeZone(_first);
    _spans.add(span);
    while (span.end <= _last) {
      span = _location.lookupTimeZone(span.end);
      _spans.add(span);
    }
  }

  int _offsetOf(TzInstant span) {
    return span.timeZone.offset.inMilliseconds;
  }

  /// The offset, in milliseconds, at [instant], which lies in the window.
  int offsetAt(int instant) {
    for (final span in _spans) {
      if (instant < span.end) {
        return _offsetOf(span);
      }
    }
    return _offsetOf(_spans.last);
  }

  /// The earliest instant reading [wallMs], or null where the clock skips
  /// it.
  int? _firstReading(int wallMs) {
    _cover(wallMs);
    for (final span in _spans) {
      final instant = wallMs - _offsetOf(span);
      if (span.start <= instant && instant < span.end) {
        return instant;
      }
    }
    return null;
  }

  /// The latest instant reading [wallMs], or null where the clock skips
  /// it.
  int? _lastReading(int wallMs) {
    _cover(wallMs);
    for (var index = _spans.length - 1; index >= 0; index--) {
      final span = _spans[index];
      final instant = wallMs - _offsetOf(span);
      if (span.start <= instant && instant < span.end) {
        return instant;
      }
    }
    return null;
  }

  /// The instant the day numbered [day] starts: the earliest reading its
  /// 00:00, or where the clock skips its midnight the boundary it skips
  /// from, which reads a later minute of the day, or of a later day where
  /// the clock skips the day whole.
  int dayStartMs(int day) {
    final wallMs = day * Duration.millisecondsPerDay;
    final reading = _firstReading(wallMs);
    if (reading != null) {
      return reading;
    }
    return _spans[_skipHolding(wallMs)].end;
  }

  /// The instant reading [wallMs], a wall time the clock skips, moved later
  /// by the skip's length: [wallMs] less the offset in force before the
  /// skip, which reads [wallMs] plus the gap.
  int instantAfterSkip(int wallMs) {
    _cover(wallMs);
    return wallMs - _offsetOf(_spans[_skipHolding(wallMs)]);
  }

  /// The index of the stretch whose end is the boundary of the skip holding
  /// [wallMs], a wall time the clock skips, in the window covering it.
  int _skipHolding(int wallMs) {
    // No instant reads a wall time only inside a skip, whose boundary lies
    // between two stretches of the window.
    for (var index = 0; ; index++) {
      final boundary = _spans[index].end;
      if (boundary + _offsetOf(_spans[index]) <= wallMs &&
          wallMs < boundary + _offsetOf(_spans[index + 1])) {
        return index;
      }
    }
  }

  /// Whether [time] is the later instant of a wall time its day's clock
  /// reads twice, told as of its whole minute.
  bool isLater(TZDateTime time) {
    final minute =
        time.millisecondsSinceEpoch -
        time.second * Duration.millisecondsPerSecond -
        time.millisecond;
    return minute !=
        _firstReading(
          CalendarDates.wallMinuteOf(time) * Duration.millisecondsPerMinute,
        );
  }

  /// [wall]'s instant as [CalendarDates.timeAtWallMinute] or, where [end],
  /// [CalendarDates.endAtWallMinute] reads it on this clock, with [from]
  /// picking the later of two readings on its own day where it is a later
  /// occurrence; an end at minute 0, the 24:00 of the day before, is of
  /// that day before too.
  int? instantAtWall(int wall, TZDateTime? from, {required bool end}) {
    final minute = wall % CalendarDates.minutesPerDay;
    final day = (wall - minute) ~/ CalendarDates.minutesPerDay;
    final wallMs = wall * Duration.millisecondsPerMinute;
    final earliest = _firstReading(wallMs);
    if (earliest == null) {
      return end && minute == 0 ? dayStartMs(day) : null;
    }
    if (from != null) {
      final fromDay = CalendarDates.dayNumber(from);
      if ((fromDay == day || end && minute == 0 && fromDay == day - 1) &&
          isLater(from)) {
        return _lastReading(wallMs);
      }
    }
    return earliest;
  }

  /// The earliest instant reading [wall], or where [later] the latest;
  /// where [end], minute 0 of a day whose clock skips its midnight is the
  /// day's start, as [instantAtWall] reads an end. Null where the clock
  /// skips [wall] otherwise.
  int? instantInPass(int wall, {required bool later, required bool end}) {
    final wallMs = wall * Duration.millisecondsPerMinute;
    final reading = later ? _lastReading(wallMs) : _firstReading(wallMs);
    if (reading != null) {
      return reading;
    }
    final minute = wall % CalendarDates.minutesPerDay;
    return end && minute == 0
        ? dayStartMs((wall - minute) ~/ CalendarDates.minutesPerDay)
        : null;
  }

  /// The instant a first pass ends at as [wall] ends: one minute after the
  /// first reading of the minute before [wall], where the offset falls
  /// there, as the clock goes back; null elsewhere.
  int? firstPassEndAt(int wall) {
    final before = _firstReading((wall - 1) * Duration.millisecondsPerMinute);
    if (before == null) {
      return null;
    }
    final after = before + Duration.millisecondsPerMinute;
    return offsetAt(after) < offsetAt(before) ? after : null;
  }

  /// Whether this clock reads [time]'s whole minute twice.
  bool isRepeated(TZDateTime time) {
    final wallMs =
        CalendarDates.wallMinuteOf(time) * Duration.millisecondsPerMinute;
    return _firstReading(wallMs) != _lastReading(wallMs);
  }

  /// Whether the offset at [time]'s whole minute is below the offset a
  /// minute before it.
  bool goesBackAt(TZDateTime time) {
    final minute =
        time.millisecondsSinceEpoch -
        time.second * Duration.millisecondsPerSecond -
        time.millisecond;
    return offsetAt(minute) < offsetAt(minute - Duration.millisecondsPerMinute);
  }

  /// [CalendarDates.rangeEndAtWallMinute]'s instant on this clock: the
  /// instant the first pass ends where [start] lies in the first pass of a
  /// stretch the clock repeats and [wall] is where the stretch ends, and
  /// [instantAtWall] as an end otherwise.
  int? rangeEndAt(TZDateTime start, int wall, TZDateTime? from) {
    final startMs = start.millisecondsSinceEpoch;
    final startWall = CalendarDates.wallMinuteOf(start);
    final moved = startMs + (wall - startWall) * Duration.millisecondsPerMinute;
    final movedWall =
        (moved + offsetAt(moved)) ~/ Duration.millisecondsPerMinute;
    if (moved > startMs &&
        movedWall <= startWall &&
        offsetAt(moved) < offsetAt(moved - Duration.millisecondsPerMinute)) {
      return moved;
    }
    return instantAtWall(wall, from, end: true);
  }
}
