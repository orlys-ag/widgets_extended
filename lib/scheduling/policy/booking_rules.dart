/// The booking rules the module ships: a buffer between two bookings of a
/// resource, [CalendarBufferRule], and a cap on a resource's concurrent
/// bookings, [CalendarCapacityRule], with their refusals.
library;

import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'edit_policy.dart';
import 'schedule_problem.dart';

/// The resources of kind [R] that [candidate] books, or null where it books
/// no other kind, so a range over them reads all of the candidate's; an
/// empty set where it books none of [R].
Set<CalendarResource>? _resourcesOfKind<T, R extends CalendarResource>(
  CalendarOverlapCandidate<T> candidate,
) {
  final resources = candidate.resources;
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
    final resources = _resourcesOfKind<T, R>(candidate);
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
  /// candidate's resources of [R] it is booked on.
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
    return CalendarBookingAnswer(
      refusals: List<CalendarScheduleProblem>.unmodifiable(found),
    );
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
    final resources = _resourcesOfKind<T, R>(candidate);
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
