/// The booking rules that limit bookings by time: the availability rule,
/// [CalendarAvailabilityRule], which holds each resource's availability
/// and the calendar's, and the notice-and-horizon rule,
/// [CalendarBookingWindowRule], of each resource's [CalendarBookingWindow];
/// with their refusals.
library;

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
/// Two compare equal where their runtime types, maps and [calendar]s are
/// equal.
final class CalendarAvailabilityRule<T> extends CalendarBookingRule<T> {
  /// The rule of each resource's availability in [resources], held as an
  /// unmodifiable copy, and of [calendar], the calendar's, where given.
  CalendarAvailabilityRule({
    Map<CalendarResource, CalendarAvailability> resources =
        const <CalendarResource, CalendarAvailability>{},
    this.calendar,
  }) : resources = Map<CalendarResource, CalendarAvailability>.unmodifiable(
         resources,
       );

  /// Each limited resource's availability; unmodifiable.
  final Map<CalendarResource, CalendarAvailability> resources;

  /// The calendar's availability, which limits every booking, or null for
  /// none.
  final CalendarAvailability? calendar;

  /// Null where the change asks neither [calendar] nor a resource
  /// [resources] holds; otherwise the change's own times over no resource.
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    final kept = _keepsTimes(candidate);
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
    List<CalendarScheduleProblem>? refusals;
    final calendar = this.calendar;
    if (!kept && calendar != null) {
      final held = availabilityHeldUntil(calendar, start, end);
      if (held < until) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleClosed(atEnd: held > from),
        );
      }
    }
    for (final resource in candidate.resources) {
      if (kept && !_addsResource(candidate, resource)) {
        continue;
      }
      final availability = resources[resource];
      if (availability == null) {
        continue;
      }
      final held = availabilityHeldUntil(availability, start, end);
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

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarAvailabilityRule<T> &&
        mapEquals(other.resources, resources) &&
        other.calendar == calendar;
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
    );
  }

  @override
  String toString() {
    return "CalendarAvailabilityRule($resources, calendar: $calendar)";
  }
}

/// How far ahead a resource is booked: no sooner than [notice] after the
/// current time, elapsed time compared as instants, and, where
/// [horizonDays] is given, on a civil day no more than [horizonDays] days
/// after today, counted on the current time's clock, so every start on the
/// horizon's last day is admitted whatever clock change lies between.
///
/// Compared by both fields.
@immutable
final class CalendarBookingWindow {
  /// A window of [notice] and, where given, [horizonDays].
  ///
  /// Throws an [ArgumentError], in every build, naming `notice` for a
  /// negative [notice] and for one that is not a whole number of minutes,
  /// and `horizonDays` for a negative [horizonDays].
  CalendarBookingWindow({this.notice = Duration.zero, this.horizonDays}) {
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

  @override
  bool operator ==(Object other) {
    return other is CalendarBookingWindow &&
        other.notice == notice &&
        other.horizonDays == horizonDays;
  }

  @override
  int get hashCode {
    return Object.hash(notice, horizonDays);
  }

  @override
  String toString() {
    return "CalendarBookingWindow(notice: $notice, "
        "horizonDays: ${horizonDays ?? "none"})";
  }
}

/// A rule that holds each resource's bookings to its window
/// ([CalendarBookingWindow]) of [resources]: a booking on such a resource
/// starts no sooner than its notice after `CalendarNow.time`, and on a
/// civil day no more than its horizon's days after `CalendarNow.today`. A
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
  /// where the start's civil day on that time's clock lies more than its
  /// horizon's days after `CalendarNow.today`;
  /// [CalendarBookingAnswer.admitted] where neither is.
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
      if (horizon != null) {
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
