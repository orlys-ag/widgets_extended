/// The booking rules the module ships: a buffer between two bookings of a
/// resource, [CalendarBufferRule], and a cap on a resource's concurrent
/// bookings, [CalendarCapacityRule], with their refusals.
library;

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'edit_policy.dart';
import 'schedule_problem.dart';

/// The resources of kind [R] of [resources], a change's, or null where they
/// hold no other kind, so a range over them reads all of the change's; an
/// empty set where they hold none of [R].
Set<CalendarResource>? _resourcesOfKind<R extends CalendarResource>(
  Set<CalendarResource> resources,
) {
  var all = true;
  var any = false;
  for (final resource in resources) {
    if (resource is R) {
      any = true;
    } else {
      all = false;
    }
  }
  if (!any) {
    return const <CalendarResource>{};
  }
  if (all) {
    return null;
  }
  return <CalendarResource>{
    for (final resource in resources)
      if (resource is R) resource,
  };
}

/// The timed entries [ask] shows booked on its resources of kind [R] over
/// its day, from the day's start to the next day's, through one
/// [CalendarStartAsk.bookedOver]; null where the ask names no day or books
/// no resource of [R].
List<CalendarEntry<T>>? _timedOnDayOf<T, R extends CalendarResource>(
  CalendarStartAsk<T> ask,
) {
  final day = ask.day;
  if (day == null) {
    return null;
  }
  final resources = _resourcesOfKind<R>(ask.resources);
  if (resources != null && resources.isEmpty) {
    return null;
  }
  final timed = <CalendarEntry<T>>[];
  ask
      .bookedOver(
        CalendarBookingRange(
          start: day,
          end: CalendarDates.addDays(day, 1),
          resources: resources,
        ),
      )
      .visit((entry) {
        if (!entry.isAllDay) {
          timed.add(entry);
        }
        return false;
      });
  return timed;
}

/// A rule that keeps a [buffer] between two bookings of each resource of
/// the kind [R]: a timed change booked on such a resource is refused where
/// another timed entry booked on it meets the change's times widened by
/// [buffer] on both sides, an elapsed span. One answer holds whichever
/// booking of a pair moves.
///
/// Two compare equal where their runtime types and [buffer]s are the same.
final class CalendarBufferRule<T, R extends CalendarResource>
    extends CalendarBookingRule<T> {
  /// Keeps [buffer] between two bookings of a resource of [R].
  ///
  /// Throws an [ArgumentError], in every build, naming `buffer` for a
  /// negative [buffer].
  CalendarBufferRule({required this.buffer}) {
    if (buffer.isNegative) {
      throw ArgumentError.value(buffer, "buffer", "A buffer is not negative");
    }
  }

  /// The time kept clear on each side of a booking.
  final Duration buffer;

  /// Null where the candidate books no resource of [R]; otherwise its times
  /// widened by [buffer] on both sides, over its resources of [R].
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    final resources = _resourcesOfKind<R>(candidate.resources);
    if (resources != null && resources.isEmpty) {
      return null;
    }
    return CalendarBookingRange(
      start: candidate.start.subtract(buffer),
      end: candidate.end.add(buffer),
      resources: resources,
    );
  }

  /// One [CalendarScheduleBufferRefused] per timed entry [booked] visits,
  /// whose times meet the widened range, naming it and the first of the
  /// candidate's resources of [R] it is booked on, in
  /// [compareCalendarEntries]' order of those entries, whatever order
  /// [booked] visits them in.
  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    final candidate = ask.candidate;
    List<CalendarScheduleProblem>? refusals;
    booked.visit((other) {
      if (other.isAllDay) {
        return false;
      }
      for (final resource in candidate.resources) {
        if (resource is R && other.resources.contains(resource)) {
          (refusals ??= <CalendarScheduleProblem>[]).add(
            CalendarScheduleBufferRefused<T>(other, resource),
          );
          break;
        }
      }
      return false;
    });
    final found = refusals;
    if (found == null) {
      return CalendarBookingAnswer.admitted;
    }
    if (found.length > 1) {
      found.sort(_compareBufferRefusals);
    }
    return CalendarBookingAnswer(
      refusals: List<CalendarScheduleProblem>.unmodifiable(found),
    );
  }

  /// Asked after a refusal ([CalendarStartAsk.refused]) of a slot of
  /// [CalendarStartAsk.day]: each timed entry the ask's reader shows
  /// booked on one of its resources of [R] with a part in that day, widened
  /// by [buffer] on both sides and clipped to the day, as [answerOf]
  /// refuses a change whose widened times meet such an entry. It reads the
  /// day's bookings alone, so an entry of another day whose buffer reaches
  /// into it closes nothing. Null before a refusal, for an ask of no day,
  /// and where the ask books no resource of [R].
  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<T> ask) {
    final day = ask.day;
    if (day == null || ask.refused == null) {
      return null;
    }
    final timed = _timedOnDayOf<T, R>(ask);
    if (timed == null) {
      return null;
    }
    final dayEnd = CalendarDates.addDays(day, 1);
    final closed = <({DateTime start, DateTime end})>[];
    for (final entry in timed) {
      if (!ask.resources.any((resource) {
        return resource is R && entry.resources.contains(resource);
      })) {
        continue;
      }
      final widenedStart = entry.start.subtract(buffer);
      final widenedEnd = entry.end.add(buffer);
      final start = widenedStart.isBefore(day) ? day : widenedStart;
      final end = widenedEnd.isAfter(dayEnd) ? dayEnd : widenedEnd;
      if (end.isAfter(start)) {
        closed.add((start: start, end: end));
      }
    }
    return CalendarStartLimits(closed: closed);
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarBufferRule<T, R> &&
        other.buffer == buffer;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, buffer);
  }

  @override
  String toString() {
    return "CalendarBufferRule<$R>($buffer)";
  }
}

/// [compareCalendarEntries] of the entries [a] and [b] name, each a
/// [CalendarScheduleBufferRefused].
int _compareBufferRefusals(
  CalendarScheduleProblem a,
  CalendarScheduleProblem b,
) {
  return compareCalendarEntries(
    (a as CalendarScheduleBufferRefused<Object?>).other,
    (b as CalendarScheduleBufferRefused<Object?>).other,
  );
}

/// A rule that lets at most [capacity] timed bookings of each resource of
/// the kind [R] share any instant: a timed change booked on such a resource
/// is refused where the most timed entries booked on it that share one
/// instant of the change's times, plus the change, exceed [capacity].
///
/// Two compare equal where their runtime types and capacities are the
/// same.
final class CalendarCapacityRule<T, R extends CalendarResource>
    extends CalendarBookingRule<T> {
  /// Lets [capacity] bookings of a resource of [R] share an instant.
  ///
  /// Throws an [ArgumentError], in every build, naming `capacity` for a
  /// [capacity] under 1.
  CalendarCapacityRule({required this.capacity}) {
    if (capacity < 1) {
      throw ArgumentError.value(
        capacity,
        "capacity",
        "A capacity is at least 1",
      );
    }
  }

  /// The most bookings of one resource that may share an instant.
  final int capacity;

  /// Null where the candidate books no resource of [R]; otherwise its own
  /// times, over its resources of [R].
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    final resources = _resourcesOfKind<R>(candidate.resources);
    if (resources != null && resources.isEmpty) {
      return null;
    }
    return CalendarBookingRange(
      start: candidate.start,
      end: candidate.end,
      resources: resources,
    );
  }

  /// For each of the candidate's resources of [R], the most timed entries
  /// [booked] visits on it that share one instant of the candidate's
  /// times, by a sweep of their starts and ends inside the range over one
  /// list of the visited entries; a [CalendarScheduleCapacityRefused] for
  /// each resource where that most plus one exceeds [capacity].
  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    final visited = <CalendarEntry<T>>[];
    booked.visit((other) {
      if (!other.isAllDay) {
        visited.add(other);
      }
      return false;
    });
    if (visited.length < capacity) {
      return CalendarBookingAnswer.admitted;
    }
    final from = booked.range.start.microsecondsSinceEpoch;
    final to = booked.range.end.microsecondsSinceEpoch;
    List<CalendarScheduleProblem>? refusals;
    // Each instant a visited entry starts or ends at inside the range, an
    // end ordered before a start at the same instant, as ends are
    // exclusive.
    final edges = <({int at, int step})>[];
    for (final resource in ask.candidate.resources) {
      if (resource is! R) {
        continue;
      }
      edges.clear();
      for (final other in visited) {
        if (!other.resources.contains(resource)) {
          continue;
        }
        final start = other.start.microsecondsSinceEpoch;
        final end = other.end.microsecondsSinceEpoch;
        edges.add((at: start < from ? from : start, step: 1));
        edges.add((at: end > to ? to : end, step: -1));
      }
      if (edges.length < 2 * capacity) {
        continue;
      }
      edges.sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime != 0 ? byTime : a.step.compareTo(b.step);
      });
      var shared = 0;
      var most = 0;
      for (final edge in edges) {
        shared += edge.step;
        if (shared > most) {
          most = shared;
        }
      }
      if (most + 1 > capacity) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleCapacityRefused(resource, capacity),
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

  /// Asked after a refusal ([CalendarStartAsk.refused]) of a slot of
  /// [CalendarStartAsk.day]: for each of the ask's resources of [R], the
  /// stretches of that day in which the timed entries the ask's reader
  /// shows booked on it already share an instant [capacity] at a time, from
  /// one sweep of their starts and ends clipped to the day, as [answerOf]
  /// refuses a change meeting such an instant. It reads the day's bookings
  /// alone. Null before a refusal, for an ask of no day, and where the ask
  /// books no resource of [R].
  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<T> ask) {
    final day = ask.day;
    if (day == null || ask.refused == null) {
      return null;
    }
    final timed = _timedOnDayOf<T, R>(ask);
    if (timed == null) {
      return null;
    }
    final dayEnd = CalendarDates.addDays(day, 1);
    final from = day.microsecondsSinceEpoch;
    final to = dayEnd.microsecondsSinceEpoch;
    final closed = <({DateTime start, DateTime end})>[];
    // Each instant an entry starts or ends at within the day, an end
    // ordered before a start at the same instant, as ends are exclusive.
    final edges = <({int at, int step, DateTime time})>[];
    for (final resource in ask.resources) {
      if (resource is! R) {
        continue;
      }
      edges.clear();
      for (final entry in timed) {
        if (!entry.resources.contains(resource)) {
          continue;
        }
        final start = entry.start.microsecondsSinceEpoch;
        final end = entry.end.microsecondsSinceEpoch;
        edges.add(
          start < from
              ? (at: from, step: 1, time: day)
              : (at: start, step: 1, time: entry.start),
        );
        edges.add(
          end > to
              ? (at: to, step: -1, time: dayEnd)
              : (at: end, step: -1, time: entry.end),
        );
      }
      if (edges.length < 2 * capacity) {
        continue;
      }
      edges.sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime != 0 ? byTime : a.step.compareTo(b.step);
      });
      var shared = 0;
      ({int at, int step, DateTime time})? opened;
      for (var index = 0; index < edges.length; index++) {
        final edge = edges[index];
        shared += edge.step;
        // The count from [edge] to the next edge's instant, once every edge
        // at [edge]'s instant is taken.
        if (index + 1 < edges.length && edges[index + 1].at == edge.at) {
          continue;
        }
        if (shared >= capacity) {
          opened ??= edge;
        } else if (opened != null) {
          if (edge.at > opened.at) {
            closed.add((start: opened.time, end: edge.time));
          }
          opened = null;
        }
      }
    }
    return CalendarStartLimits(closed: closed);
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarCapacityRule<T, R> &&
        other.capacity == capacity;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, capacity);
  }

  @override
  String toString() {
    return "CalendarCapacityRule<$R>($capacity)";
  }
}

/// A [CalendarBufferRule] refuses the change: [other], booked on
/// [resource], lies within the buffer of the change's times.
final class CalendarScheduleBufferRefused<T> extends CalendarScheduleProblem {
  /// The refusal for [other] on [resource].
  const CalendarScheduleBufferRefused(this.other, this.resource);

  /// The entry within the buffer.
  final CalendarEntry<T> other;

  /// The resource of the change's that [other] is booked on.
  final CalendarResource resource;

  @override
  bool get atEnd {
    return false;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleBufferRefused<T> &&
        other.other == this.other &&
        other.resource == resource;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, other, resource);
  }

  @override
  String toString() {
    return "CalendarScheduleBufferRefused($other, $resource)";
  }
}

/// A [CalendarCapacityRule] refuses the change: [resource] would hold more
/// than [capacity] bookings at an instant of the change's times.
final class CalendarScheduleCapacityRefused extends CalendarScheduleProblem {
  /// The refusal for [resource] at [capacity].
  const CalendarScheduleCapacityRefused(this.resource, this.capacity);

  /// The resource at its capacity.
  final CalendarResource resource;

  /// The rule's capacity.
  final int capacity;

  @override
  bool get atEnd {
    return false;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarScheduleCapacityRefused &&
        other.resource == resource &&
        other.capacity == capacity;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, resource, capacity);
  }

  @override
  String toString() {
    return "CalendarScheduleCapacityRefused($resource, $capacity)";
  }
}
