/// The booking rules that limit bookings by time: the availability rule,
/// [CalendarAvailabilityRule], which holds each resource's availability
/// and the calendar's, and the notice-and-horizon rule,
/// [CalendarBookingWindowRule], of each resource's [CalendarBookingWindow];
/// with their refusals.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_availability.dart';
import '../dates/calendar_dates.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'edit_policy.dart';
import 'schedule_problem.dart';

/// Whether [candidate] changes a stored timed entry and keeps its start and
/// end, as instants: such a change books anew only the resources it adds.
bool _keepsTimes<T>(CalendarOverlapCandidate<T> candidate) {
  final entry = candidate.entry;
  return entry != null &&
      !entry.isAllDay &&
      candidate.start.isAtSameMomentAs(entry.start) &&
      candidate.end.isAtSameMomentAs(entry.end);
}

/// Whether [candidate] books [resource] anew: a create books each of its
/// resources anew, and a change of a stored entry those the entry does not
/// book.
bool _addsResource<T>(
  CalendarOverlapCandidate<T> candidate,
  CalendarResource resource,
) {
  final entry = candidate.entry;
  return entry == null || !entry.resources.contains(resource);
}

/// The range both rules read: the candidate's own times over no resource,
/// so the edit rules read no entry for it and test the candidate's days
/// with `CalendarBookingReader.isRead`.
CalendarBookingRange _ownTimesOf<T>(CalendarOverlapCandidate<T> candidate) {
  return CalendarBookingRange(
    start: candidate.start,
    end: candidate.end,
    resources: const <CalendarResource>{},
  );
}

/// The instant ranges of [day], to the next day's start, in which every
/// [CalendarAvailabilityRule] of [rules] admits the start of a create
/// booking [resources]: each such rule's calendar availability and the one
/// it gives each of [resources], intersected, in order and disjoint; null
/// where no such rule limits the create. A start outside them is one an
/// asked availability does not hold, so such a rule refuses every create
/// from it, whatever its end.
///
/// For a rule whose [CalendarAvailabilityRule.fromReader] is true, the
/// ranges are also intersected, within each stretch [reader] visits over
/// the day (`CalendarBookingReader.visitAvailability`), with the calendar
/// availability that stretch holds and the one it holds for each of
/// [resources], and keep no instant of a stretch whose availability
/// [reader] does not know, from which the rule refuses every create; the
/// instants no stretch covers are left as they were. Ranges that meet at a
/// stretch's bound are joined, so each range is maximal, as
/// [CalendarAvailability.rangesOn]'s are. With no [reader], or for a rule
/// whose `fromReader` is false, no reader is read.
List<({DateTime start, DateTime end})>? availabilityWindowsOf<T>(
  Iterable<CalendarBookingRule<T>> rules,
  Set<CalendarResource> resources,
  DateTime day, {
  CalendarBookingReader<T>? reader,
}) {
  List<({DateTime start, DateTime end})>? windows;
  final dayEnd = CalendarDates.addDays(day, 1);
  for (final rule in rules) {
    if (rule is! CalendarAvailabilityRule<T>) {
      continue;
    }
    windows = _availabilityWindowsOf(
      rule,
      windows,
      resources,
      day,
      dayEnd,
      reader,
    );
  }
  return windows;
}

/// [windows], the ranges of [day] to [dayEnd] so far, or null where nothing
/// limits them yet, limited by [rule]: by its calendar availability and the
/// one it gives each of [resources], and where its
/// [CalendarAvailabilityRule.fromReader] is true and [reader] is given, by
/// the availability [reader] holds over the day ([_readerWindows]); null,
/// as given, where nothing limits them.
List<({DateTime start, DateTime end})>? _availabilityWindowsOf<T>(
  CalendarAvailabilityRule<T> rule,
  List<({DateTime start, DateTime end})>? windows,
  Set<CalendarResource> resources,
  DateTime day,
  DateTime dayEnd,
  CalendarBookingReader<T>? reader,
) {
  var limited = windows;
  List<({DateTime start, DateTime end})> limitedBy(
    CalendarAvailability availability,
  ) {
    return _intersected(
      limited ?? <({DateTime start, DateTime end})>[(start: day, end: dayEnd)],
      availability.rangesOn(day),
    );
  }

  final calendar = rule.calendar;
  if (calendar != null) {
    limited = limitedBy(calendar);
  }
  for (final resource in resources) {
    final own = rule.resources[resource];
    if (own != null) {
      limited = limitedBy(own);
    }
  }
  if (rule.fromReader && reader != null) {
    limited = _readerWindows(limited, reader, resources, day, dayEnd);
  }
  return limited;
}

/// [windows], the ranges of [day] to [dayEnd] so far, or null where nothing
/// limits them yet, limited within each stretch [reader] visits over the
/// day: intersected with the calendar availability the stretch holds and
/// the one it holds for each of [resources], and emptied over a stretch
/// whose availability [reader] does not know; joined where two meet. Null,
/// as given, where no stretch limits them.
List<({DateTime start, DateTime end})>? _readerWindows<T>(
  List<({DateTime start, DateTime end})>? windows,
  CalendarBookingReader<T> reader,
  Set<CalendarResource> resources,
  DateTime day,
  DateTime dayEnd,
) {
  final given =
      windows ?? <({DateTime start, DateTime end})>[(start: day, end: dayEnd)];
  final kept = <({DateTime start, DateTime end})>[];
  var cursor = day;
  var limits = false;
  reader.visitAvailability(day, dayEnd, (availability, from, to) {
    kept.addAll(_clipped(given, cursor, from));
    cursor = to;
    if (availability == null) {
      limits = true;
      return false;
    }
    var part = _clipped(given, from, to);
    final calendar = availability.calendar;
    if (calendar != null) {
      limits = true;
      part = _intersected(part, calendar.rangesOn(day));
    }
    for (final resource in resources) {
      final own = availability.resources[resource];
      if (own != null) {
        limits = true;
        part = _intersected(part, own.rangesOn(day));
      }
    }
    kept.addAll(part);
    return false;
  });
  if (!limits) {
    return windows;
  }
  kept.addAll(_clipped(given, cursor, dayEnd));
  final joined = <({DateTime start, DateTime end})>[];
  for (final range in kept) {
    if (joined.isNotEmpty && joined.last.end.isAtSameMomentAs(range.start)) {
      joined.last = (start: joined.last.start, end: range.end);
    } else {
      joined.add(range);
    }
  }
  return joined;
}

/// The parts of [ranges], in order and disjoint, that lie from [from] to
/// [to], an exclusive end.
List<({DateTime start, DateTime end})> _clipped(
  List<({DateTime start, DateTime end})> ranges,
  DateTime from,
  DateTime to,
) {
  final clipped = <({DateTime start, DateTime end})>[];
  for (final range in ranges) {
    final start = range.start.isAfter(from) ? range.start : from;
    final end = range.end.isBefore(to) ? range.end : to;
    if (start.isBefore(end)) {
      clipped.add((start: start, end: end));
    }
  }
  return clipped;
}

/// The instants both [a] and [b] hold, each a list of ranges in order and
/// disjoint, as such a list.
List<({DateTime start, DateTime end})> _intersected(
  List<({DateTime start, DateTime end})> a,
  List<({DateTime start, DateTime end})> b,
) {
  final both = <({DateTime start, DateTime end})>[];
  var inA = 0;
  var inB = 0;
  while (inA < a.length && inB < b.length) {
    final one = a[inA];
    final other = b[inB];
    final start = one.start.isAfter(other.start) ? one.start : other.start;
    final end = one.end.isBefore(other.end) ? one.end : other.end;
    if (start.isBefore(end)) {
      both.add((start: start, end: end));
    }
    if (one.end.isBefore(other.end)) {
      inA++;
    } else {
      inB++;
    }
  }
  return both;
}

/// The bounds the [CalendarBookingWindowRule]s of [rules] put on the start
/// of a create booking [resources] at [now]: the latest floor a window's
/// notice gives one of [resources], and the last start the earliest of
/// their horizons admits, the last instant of its last day, on the clock
/// of the zone a window names or else on [now]'s, read on [now]'s clock;
/// each null where no window gives one. Such a rule refuses every create
/// starting before that floor or after that last start.
({DateTime? noticeFloor, DateTime? lastStart}) bookingWindowBoundsOf<T>(
  Iterable<CalendarBookingRule<T>> rules,
  Set<CalendarResource> resources,
  CalendarNow now,
) {
  DateTime? noticeFloor;
  DateTime? lastStart;
  for (final rule in rules) {
    if (rule is! CalendarBookingWindowRule<T>) {
      continue;
    }
    final limits = _windowLimitsOf(rule, resources, now, null);
    final floor = limits.notBefore;
    if (floor != null && (noticeFloor == null || floor.isAfter(noticeFloor))) {
      noticeFloor = floor;
    }
    final bound = limits.notAfter;
    if (bound != null) {
      final last = CalendarDates.inZone(bound, zone: zoneOf(now.time));
      if (lastStart == null || last.isBefore(lastStart)) {
        lastStart = last;
      }
    }
  }
  return (noticeFloor: noticeFloor, lastStart: lastStart);
}

/// The limits [rule] puts on the starts of a create booking [resources] at
/// [now], of [day] or, where it is null, of no day: the latest floor the
/// notice of one of [resources]' windows gives, and the earliest of the
/// bounds their horizons give ([_horizonBoundOf]), the first in
/// [resources]' order where two give one instant, held on the clock of the
/// window giving it; each null where no window gives one.
({DateTime? notBefore, DateTime? notAfter}) _windowLimitsOf<T>(
  CalendarBookingWindowRule<T> rule,
  Set<CalendarResource> resources,
  CalendarNow now,
  DateTime? day,
) {
  DateTime? notBefore;
  DateTime? notAfter;
  for (final resource in resources) {
    final window = rule.resources[resource];
    if (window == null) {
      continue;
    }
    final floor = now.time.add(window.notice);
    if (notBefore == null || floor.isAfter(notBefore)) {
      notBefore = floor;
    }
    final horizon = window.horizonDays;
    if (horizon != null) {
      final bound = _horizonBoundOf(window.zone, horizon, now, day);
      if (notAfter == null || bound.isBefore(notAfter)) {
        notAfter = bound;
      }
    }
  }
  return (notBefore: notBefore, notAfter: notAfter);
}

/// The last start a window of [horizon] days, counted on [zone]'s clock or
/// with no [zone] on `CalendarNow.time`'s, admits of a create of [day], or
/// where it is null of any day, at [now], held on that clock. With H that
/// clock's last day the horizon holds and L the instant before that clock
/// first reads the day after H: L for no [day], and for a [day] of that
/// clock past H, every start of which lies on a day past H; and for any
/// other [day] the last instant that clock reads a day up to H, which is L
/// but where the clock goes back across midnight at H's end, so that the
/// second pass of H's repeated stretch
/// ([CalendarDates.repeatedStretchOf]) starts at or after the day after
/// H's start, where it is the end of that pass less a microsecond: a start
/// of another clock's day, or of H, may lie in that pass, which reads H.
DateTime _horizonBoundOf(
  Location? zone,
  int horizon,
  CalendarNow now,
  DateTime? day,
) {
  final int last;
  final DateTime lastDay;
  final DateTime after;
  if (zone == null) {
    last = CalendarDates.dayNumber(now.today) + horizon;
    lastDay = CalendarDates.addDays(now.today, horizon);
    after = CalendarDates.addDays(now.today, horizon + 1);
  } else {
    last = _todayOnZone(now, zone) + horizon;
    lastDay = CalendarDates.dateOfDayNumber(last, zone: zone);
    after = CalendarDates.dateOfDayNumber(last + 1, zone: zone);
  }
  final bound = after.subtract(const Duration(microseconds: 1));
  if (day == null ||
      (zoneOf(day, "day") == (zone ?? zoneOf(now.time)) &&
          CalendarDates.dayNumber(day) > last)) {
    return bound;
  }
  final back = CalendarDates.clockGoesBackOn(lastDay);
  if (back == null || back.isBefore(after)) {
    return bound;
  }
  return back
      .add(CalendarDates.repeatedStretchOf(lastDay))
      .subtract(const Duration(microseconds: 1));
}

/// A rule that limits bookings to availability: each resource [resources]
/// gives an availability ([CalendarAvailability]) is booked only within it,
/// and every booking within [calendar], the calendar's availability, where
/// that is given. A resource the map gives none is not limited, and with no
/// [calendar] a change booked on no resource is not either.
///
/// It limits a change only in what it books anew: a change of a stored
/// timed entry that keeps its start and end, as instants, is asked only of
/// the resources it adds, and not of [calendar]; any other change and
/// every create are asked of [calendar] and of each of their resources.
/// [rangeOf] is null where nothing is left to ask, and otherwise the
/// change's own times over no resource, so a change on a day the reader
/// has not read is refused as `CalendarScheduleUnreadDays` and [answerOf]
/// visits no entry. Each answer walks the asked availabilities over the
/// change's times, one map lookup per resource of the change.
///
/// Where [fromReader] is true, it also reads the availability its reader
/// holds over the change's times (`CalendarBookedEntries.visitAvailability`),
/// such as a `CachingCalendarStore` reads from a
/// `CalendarAvailabilitySource`: within each stretch the reader visits, the
/// calendar availability the stretch holds limits the change beside
/// [calendar], and the one it holds for a resource beside the resource's
/// in [resources], so every availability asked limits it, and a resource
/// neither gives one is not limited. A stretch whose availability the
/// reader does not know, as such a store does not on the days it marks
/// `readFailed`, refuses the change as `CalendarScheduleUnreadDays`, alone.
/// Its range is then the change's own times wherever the reader may limit
/// the change: for any change that does not keep its times, and for one
/// that keeps them and adds a resource. Where [fromReader] is false the
/// rule reads no reader.
///
/// `CalendarEditRules.firstSlot` passes over, unasked, each slot of a create
/// its start limits ([startLimitsOf]) name, one meeting an instant of the
/// day its availabilities leave out. On a day they leave a create no slot,
/// such as a resource's day off, `CalendarEditRules.createSlotOn` gives its
/// fallback, the hours' first slot from the earliest start, which asks no
/// rule, as it does
/// wherever the booking rules admit no slot: a create there takes a time
/// this rule refuses, which `CalendarScheduleCheck` reports.
///
/// Two compare equal where their runtime types, maps, [calendar]s and
/// [fromReader]s are equal.
final class CalendarAvailabilityRule<T> extends CalendarBookingRule<T> {
  /// The rule of each resource's availability in [resources], held as an
  /// unmodifiable copy, and of [calendar], the calendar's, where given;
  /// where [fromReader], also of the availability the reader holds.
  CalendarAvailabilityRule({
    Map<CalendarResource, CalendarAvailability> resources =
        const <CalendarResource, CalendarAvailability>{},
    this.calendar,
    this.fromReader = false,
  }) : resources = Map<CalendarResource, CalendarAvailability>.unmodifiable(
         resources,
       );

  /// Each limited resource's availability; unmodifiable.
  final Map<CalendarResource, CalendarAvailability> resources;

  /// The calendar's availability, which limits every booking, or null for
  /// none.
  final CalendarAvailability? calendar;

  /// Whether the rule also reads the availability its reader holds
  /// (`CalendarBookingReader.visitAvailability`), each availability it asks
  /// there limiting the change beside [calendar] and [resources]. False by
  /// default, which reads no reader.
  final bool fromReader;

  /// Null where the change asks neither [calendar] nor a resource
  /// [resources] holds; otherwise the change's own times over no resource.
  /// Where [fromReader], the change's own times wherever the reader may
  /// limit the change: a change that does not keep its times, and one that
  /// keeps them and adds a resource; null for a kept change that adds none.
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    final kept = _keepsTimes(candidate);
    if (fromReader) {
      if (!kept) {
        return _ownTimesOf(candidate);
      }
      for (final resource in candidate.resources) {
        if (_addsResource(candidate, resource)) {
          return _ownTimesOf(candidate);
        }
      }
      return null;
    }
    if (!kept && calendar != null) {
      return _ownTimesOf(candidate);
    }
    for (final resource in candidate.resources) {
      if ((!kept || _addsResource(candidate, resource)) &&
          resources.containsKey(resource)) {
        return _ownTimesOf(candidate);
      }
    }
    return null;
  }

  /// A [CalendarScheduleClosed] where [calendar] is asked and does not hold
  /// the change's times, then a [CalendarScheduleUnavailable] for each
  /// asked resource, in the candidate's resource order, whose availability
  /// does not; each with `atEnd` where its availability holds the start
  /// and not the whole range. [CalendarBookingAnswer.admitted] otherwise.
  ///
  /// Where [fromReader], it walks once the stretches [booked]'s reader
  /// visits over the change's times, and in each asks the calendar
  /// availability the stretch holds, where the change does not keep its
  /// times, and each asked resource's, one map lookup each: the calendar
  /// or a resource is refused where the earliest instant one of its
  /// availabilities, its value's and the stretches', does not hold lies
  /// before the end, with `atEnd` where that instant lies after the start.
  /// A stretch whose availability the reader does not know refuses the
  /// change with one [CalendarScheduleUnreadDays], of the first to the last
  /// day on the reader's clock such stretches cover within the change's
  /// times, and no other refusal.
  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    final candidate = ask.candidate;
    final start = candidate.start;
    final end = candidate.end;
    final from = start.microsecondsSinceEpoch;
    final until = end.microsecondsSinceEpoch;
    final kept = _keepsTimes(candidate);
    // The earliest instant the reader's stretches leave unheld, for the
    // calendar and for each of the candidate's resources by its place in
    // their order, made at the first; and the days of the stretches whose
    // availability the reader does not know.
    var calendarHeld = until;
    List<int>? resourceHeld;
    int? firstUnknown;
    int? lastUnknown;
    if (fromReader) {
      booked.visitAvailability((availability, stretchFrom, stretchTo) {
        if (availability == null) {
          final first = CalendarDates.dayNumber(stretchFrom);
          final last = CalendarDates.lastDayNumberOf(stretchFrom, stretchTo);
          firstUnknown ??= first;
          lastUnknown = last;
          return false;
        }
        final stretchUntil = stretchTo.microsecondsSinceEpoch;
        final calendar = availability.calendar;
        if (!kept && calendar != null && calendarHeld == until) {
          final held = availabilityHeldUntil(calendar, stretchFrom, stretchTo);
          if (held < stretchUntil) {
            calendarHeld = held;
          }
        }
        var index = 0;
        for (final resource in candidate.resources) {
          final at = index++;
          if (kept && !_addsResource(candidate, resource)) {
            continue;
          }
          final own = availability.resources[resource];
          if (own == null ||
              (resourceHeld != null && resourceHeld![at] != until)) {
            continue;
          }
          final held = availabilityHeldUntil(own, stretchFrom, stretchTo);
          if (held < stretchUntil) {
            (resourceHeld ??= List<int>.filled(
              candidate.resources.length,
              until,
            ))[at] = held;
          }
        }
        return false;
      });
    }
    final unknownFirst = firstUnknown;
    final unknownLast = lastUnknown;
    if (unknownFirst != null && unknownLast != null) {
      final zone = zoneOf(start);
      return CalendarBookingAnswer(
        refusals: List<CalendarScheduleProblem>.unmodifiable(
          <CalendarScheduleProblem>[
            CalendarScheduleUnreadDays(
              CalendarDates.dateOfDayNumber(unknownFirst, zone: zone),
              CalendarDates.dateOfDayNumber(unknownLast, zone: zone),
            ),
          ],
        ),
      );
    }
    List<CalendarScheduleProblem>? refusals;
    final calendar = this.calendar;
    if (!kept) {
      var held = calendarHeld;
      if (calendar != null) {
        held = math.min(held, availabilityHeldUntil(calendar, start, end));
      }
      if (held < until) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleClosed(atEnd: held > from),
        );
      }
    }
    var index = 0;
    for (final resource in candidate.resources) {
      final at = index++;
      if (kept && !_addsResource(candidate, resource)) {
        continue;
      }
      var held = resourceHeld?[at] ?? until;
      final availability = resources[resource];
      if (availability != null) {
        held = math.min(held, availabilityHeldUntil(availability, start, end));
      }
      if (held < until) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleUnavailable(resource, atEnd: held > from),
        );
      }
    }
    final found = refusals;
    if (found == null) {
      return CalendarBookingAnswer.admitted;
    }
    return CalendarBookingAnswer(
      refusals: List<CalendarScheduleProblem>.unmodifiable(found),
    );
  }

  /// For a create of [CalendarStartAsk.day] asked with no
  /// [CalendarStartAsk.refused], as [CalendarStartLimits.closed] with no
  /// bound, the stretches of that day's own instants, from its start to the
  /// next day's, outside every instant the asked availabilities leave a
  /// create of [CalendarStartAsk.resources]: [calendar]'s, each asked
  /// resource's, and where [fromReader] is true those the ask's reader
  /// holds over the day, a stretch whose availability the reader does not
  /// know left to none, as [answerOf] refuses a change meeting an instant
  /// they do not hold. Null where none of them limits the create, for a
  /// change, for an ask after a refusal, and for an ask of no day, which
  /// reads no availability.
  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<T> ask) {
    final day = ask.day;
    if (day == null || ask.entry != null || ask.refused != null) {
      return null;
    }
    final dayEnd = CalendarDates.addDays(day, 1);
    final windows = _availabilityWindowsOf(
      this,
      null,
      ask.resources,
      day,
      dayEnd,
      ask.reader,
    );
    if (windows == null) {
      return null;
    }
    final closed = <({DateTime start, DateTime end})>[];
    var from = day;
    for (final window in windows) {
      if (from.isBefore(window.start)) {
        closed.add((start: from, end: window.start));
      }
      from = window.end;
    }
    if (from.isBefore(dayEnd)) {
      closed.add((start: from, end: dayEnd));
    }
    return CalendarStartLimits(closed: closed);
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarAvailabilityRule<T> &&
        mapEquals(other.resources, resources) &&
        other.calendar == calendar &&
        other.fromReader == fromReader;
  }

  @override
  int get hashCode {
    return Object.hash(
      runtimeType,
      Object.hashAllUnordered(<int>[
        for (final MapEntry(:key, :value) in resources.entries)
          Object.hash(key, value),
      ]),
      calendar,
      fromReader,
    );
  }

  @override
  String toString() {
    return "CalendarAvailabilityRule($resources, calendar: $calendar"
        "${fromReader ? ", fromReader: true" : ""})";
  }
}

/// How far ahead a resource is booked: no sooner than [notice] after the
/// current time, elapsed time compared as instants, and, where
/// [horizonDays] is given, on a civil day no more than [horizonDays] days
/// after today, counted on the clock of [zone] where the window names one
/// and otherwise on the current time's clock, so every start on the
/// horizon's last day is admitted whatever clock change lies between.
///
/// Compared by its three fields.
@immutable
final class CalendarBookingWindow {
  /// A window of [notice] and, where given, [horizonDays], its days counted
  /// on [zone]'s clock where it is given.
  ///
  /// Throws an [ArgumentError], in every build, naming `notice` for a
  /// negative [notice] and for one that is not a whole number of minutes,
  /// and `horizonDays` for a negative [horizonDays].
  CalendarBookingWindow({
    this.notice = Duration.zero,
    this.horizonDays,
    this.zone,
  }) {
    if (notice.isNegative) {
      throw ArgumentError.value(notice, "notice", "A notice is not negative");
    }
    if (notice.inMicroseconds % Duration.microsecondsPerMinute != 0) {
      throw ArgumentError.value(
        notice,
        "notice",
        "A notice is a whole number of minutes",
      );
    }
    final horizon = horizonDays;
    if (horizon != null && horizon < 0) {
      throw ArgumentError.value(
        horizon,
        "horizonDays",
        "A horizon is not negative",
      );
    }
  }

  /// The least elapsed time from now to a booking's start.
  final Duration notice;

  /// The most civil days after today a booking's start may lie on, 0 for
  /// today alone; null for no horizon.
  final int? horizonDays;

  /// The zone whose clock the horizon's days are counted on: a booking's
  /// start date there, and today as the date the current time reads there,
  /// moved by as many days as `CalendarNow.today` lies from the current
  /// time's own date. Null to count them on the current time's clock.
  final Location? zone;

  @override
  bool operator ==(Object other) {
    return other is CalendarBookingWindow &&
        other.notice == notice &&
        other.horizonDays == horizonDays &&
        other.zone == zone;
  }

  @override
  int get hashCode {
    return Object.hash(notice, horizonDays, zone);
  }

  @override
  String toString() {
    final named = zone;
    return "CalendarBookingWindow(notice: $notice, "
        "horizonDays: ${horizonDays ?? "none"}"
        "${named == null ? "" : ", zone: ${named.name}"})";
  }
}

/// The day number of today on [zone]'s clock, as a window naming [zone]
/// counts its horizon from: the date `CalendarNow.time` reads there, moved
/// by as many days as [now]'s today lies from that time's own date.
int _todayOnZone(CalendarNow now, Location zone) {
  return CalendarDates.dayNumber(CalendarDates.inZone(now.time, zone: zone)) +
      CalendarDates.dayNumber(now.today) -
      CalendarDates.dayNumber(now.time);
}

/// A rule that holds each resource's bookings to its window
/// ([CalendarBookingWindow]) of [resources]: a booking on such a resource
/// starts no sooner than its notice after `CalendarNow.time`, and on a
/// civil day no more than its horizon's days after today, counted on the
/// clock its window names or else on `CalendarNow.time`'s, from
/// `CalendarNow.today` ([CalendarBookingWindow.zone]). A
/// resource the map gives no window is not limited. The policies'
/// `CalendarEditPolicy.earliestStartOn` applies beside it, so the later
/// floor wins.
///
/// It asks a resource where the change is a create, moves the start, or
/// adds the resource; [rangeOf] is null where no resource it asks has a
/// window, and otherwise the change's own times over no resource, so a
/// change on a day the reader has not read is refused as
/// `CalendarScheduleUnreadDays` and [answerOf] visits no entry.
///
/// `CalendarEditRules.firstSlot` passes over, unasked, each slot of a create
/// its start limits ([startLimitsOf]) name, one starting before a notice's
/// floor or past a horizon, and `CalendarEditRules.createSlotOn` gives its
/// fallback on a day within a resource's notice or past its horizon, as
/// [CalendarAvailabilityRule] states.
///
/// Two compare equal where their runtime types and maps are equal.
final class CalendarBookingWindowRule<T> extends CalendarBookingRule<T> {
  /// The rule of each resource's window in [resources], held as an
  /// unmodifiable copy.
  CalendarBookingWindowRule({
    required Map<CalendarResource, CalendarBookingWindow> resources,
  }) : resources = Map<CalendarResource, CalendarBookingWindow>.unmodifiable(
         resources,
       );

  /// Each limited resource's window; unmodifiable.
  final Map<CalendarResource, CalendarBookingWindow> resources;

  /// Whether the rule asks [candidate]'s resources it books: all of them
  /// where the change is a create or moves the start, and otherwise only
  /// those it adds.
  static bool _asksEvery<T>(CalendarOverlapCandidate<T> candidate) {
    final entry = candidate.entry;
    return entry == null || !candidate.start.isAtSameMomentAs(entry.start);
  }

  /// Null where no resource the rule asks of the change has a window;
  /// otherwise the change's own times over no resource.
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    final every = _asksEvery(candidate);
    for (final resource in candidate.resources) {
      if ((every || _addsResource(candidate, resource)) &&
          resources.containsKey(resource)) {
        return _ownTimesOf(candidate);
      }
    }
    return null;
  }

  /// For each asked resource with a window, in the candidate's resource
  /// order, a [CalendarScheduleTooSoon] where the change starts less than
  /// its notice after `CalendarNow.time`, and a [CalendarScheduleTooFar]
  /// where the start's civil day lies more than its horizon's days after
  /// today: on that time's clock and after `CalendarNow.today`, or for a
  /// window naming a zone on that zone's clock, after today there
  /// ([CalendarBookingWindow.zone]); [CalendarBookingAnswer.admitted]
  /// where neither is.
  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    final candidate = ask.candidate;
    final now = ask.now;
    final start = candidate.start;
    final every = _asksEvery(candidate);
    int? startDay;
    List<CalendarScheduleProblem>? refusals;
    for (final resource in candidate.resources) {
      if (!every && !_addsResource(candidate, resource)) {
        continue;
      }
      final window = resources[resource];
      if (window == null) {
        continue;
      }
      if (start.microsecondsSinceEpoch <
          now.time.microsecondsSinceEpoch + window.notice.inMicroseconds) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleTooSoon(resource, window.notice),
        );
      }
      final horizon = window.horizonDays;
      final zone = window.zone;
      if (horizon != null && zone != null) {
        final days =
            CalendarDates.dayNumber(CalendarDates.inZone(start, zone: zone)) -
            _todayOnZone(now, zone);
        if (days > horizon) {
          (refusals ??= <CalendarScheduleProblem>[]).add(
            CalendarScheduleTooFar(resource, horizon),
          );
        }
      } else if (horizon != null) {
        startDay ??= CalendarDates.dayNumber(
          CalendarDates.inZone(start, zone: zoneOf(now.time)),
        );
        if (startDay - CalendarDates.dayNumber(now.today) > horizon) {
          (refusals ??= <CalendarScheduleProblem>[]).add(
            CalendarScheduleTooFar(resource, horizon),
          );
        }
      }
    }
    final found = refusals;
    if (found == null) {
      return CalendarBookingAnswer.admitted;
    }
    return CalendarBookingAnswer(
      refusals: List<CalendarScheduleProblem>.unmodifiable(found),
    );
  }

  /// For a create asked with no [CalendarStartAsk.refused], of a day or of
  /// none: as [CalendarStartLimits.notBefore], the latest floor the notice
  /// of one of [CalendarStartAsk.resources]' windows gives, as [answerOf]
  /// refuses a start before it; and as [CalendarStartLimits.notAfter], the
  /// earliest of the bounds their horizons give, the first in the asked
  /// resources' order where two give one instant, each computed and held
  /// on the clock its window counts its days on
  /// ([CalendarBookingWindow.zone]): with H that clock's last day the
  /// horizon holds, the last start it admits, the instant before that
  /// clock first reads the day after H, for an ask of no day and for an
  /// ask of a day of that clock past H; and for any other ask the last
  /// instant that clock reads a day up to H, which is that last start but
  /// where the clock goes back across midnight at H's end, reading H again
  /// after the next day's start. So each names only starts [answerOf]
  /// refuses, on a day past H. Null where no asked resource has a window,
  /// for a change, and for an ask after a refusal.
  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<T> ask) {
    if (ask.entry != null || ask.refused != null) {
      return null;
    }
    final limits = _windowLimitsOf(this, ask.resources, ask.now, ask.day);
    if (limits.notBefore == null && limits.notAfter == null) {
      return null;
    }
    return CalendarStartLimits(
      notBefore: limits.notBefore,
      notAfter: limits.notAfter,
    );
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarBookingWindowRule<T> &&
        mapEquals(other.resources, resources);
  }

  @override
  int get hashCode {
    return Object.hash(
      runtimeType,
      Object.hashAllUnordered(<int>[
        for (final MapEntry(:key, :value) in resources.entries)
          Object.hash(key, value),
      ]),
    );
  }

  @override
  String toString() {
    return "CalendarBookingWindowRule($resources)";
  }
}

/// A [CalendarAvailabilityRule] refuses the change: [resource]'s
/// availability does not hold its times, from the start on, or where
/// [atEnd], from a time after the available start.
final class CalendarScheduleUnavailable extends CalendarScheduleProblem {
  /// The refusal for [resource], at the end where [atEnd].
  const CalendarScheduleUnavailable(this.resource, {required this.atEnd});

  /// The resource whose availability does not hold the times.
  final CalendarResource resource;

  /// Whether the availability holds the start and not the whole range.
  @override
  final bool atEnd;

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleUnavailable &&
        other.resource == resource &&
        other.atEnd == atEnd;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, resource, atEnd);
  }

  @override
  String toString() {
    return "CalendarScheduleUnavailable($resource, atEnd: $atEnd)";
  }
}

/// A [CalendarAvailabilityRule] refuses the change: the calendar's
/// availability does not hold its times, from the start on, or where
/// [atEnd], from a time after the available start.
final class CalendarScheduleClosed extends CalendarScheduleProblem {
  /// The refusal, at the end where [atEnd].
  const CalendarScheduleClosed({required this.atEnd});

  /// Whether the calendar's availability holds the start and not the whole
  /// range.
  @override
  final bool atEnd;

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleClosed && other.atEnd == atEnd;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, atEnd);
  }

  @override
  String toString() {
    return "CalendarScheduleClosed(atEnd: $atEnd)";
  }
}

/// A [CalendarBookingWindowRule] refuses the change: it starts less than
/// [resource]'s [notice] after the current time.
final class CalendarScheduleTooSoon extends CalendarScheduleProblem {
  /// The refusal for [resource], whose window's notice is [notice].
  const CalendarScheduleTooSoon(this.resource, this.notice);

  /// The resource whose window refuses the start.
  final CalendarResource resource;

  /// The window's notice.
  final Duration notice;

  @override
  bool get atEnd {
    return false;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleTooSoon &&
        other.resource == resource &&
        other.notice == notice;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, resource, notice);
  }

  @override
  String toString() {
    return "CalendarScheduleTooSoon($resource, $notice)";
  }
}

/// A [CalendarBookingWindowRule] refuses the change: it starts on a civil
/// day more than [resource]'s [horizonDays] days after today.
final class CalendarScheduleTooFar extends CalendarScheduleProblem {
  /// The refusal for [resource], whose window's horizon is [horizonDays].
  const CalendarScheduleTooFar(this.resource, this.horizonDays);

  /// The resource whose window refuses the start.
  final CalendarResource resource;

  /// The window's horizon, in civil days after today.
  final int horizonDays;

  @override
  bool get atEnd {
    return false;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleTooFar &&
        other.resource == resource &&
        other.horizonDays == horizonDays;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, resource, horizonDays);
  }

  @override
  String toString() {
    return "CalendarScheduleTooFar($resource, $horizonDays)";
  }
}
