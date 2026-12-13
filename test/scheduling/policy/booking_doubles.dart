/// The resource kinds the booking tests book entries on, [Stylist]s, the
/// tests' A and B, and [Room]s; and the rules and the warning they ask:
/// [WeeklyHoursCap], [WarnsAtNine] with its [Overtime], [CountingRule],
/// [EveryEntryRule] and [ThrowingRule].
library;

import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';

/// A stylist, a kind of resource whose bookings a per-resource policy of
/// its kind keeps apart.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A room, a second kind of resource, which may share an id with a
/// stylist.
final class Room extends CalendarResource {
  const Room(super.id);
}

/// The tests' stylist A.
const Stylist stylistA = Stylist("a");

/// The tests' stylist B.
const Stylist stylistB = Stylist("b");

/// The elapsed minutes of the part of [start] to [end] from [from] to
/// [to], none where they do not meet.
int minutesWithin(DateTime start, DateTime end, DateTime from, DateTime to) {
  final clippedStart = start.isBefore(from) ? from : start;
  final clippedEnd = end.isAfter(to) ? to : end;
  if (!clippedEnd.isAfter(clippedStart)) {
    return 0;
  }
  return clippedEnd.difference(clippedStart).inMinutes;
}

/// [WeeklyHoursCap]'s refusal: the change brings a resource's week past
/// its cap.
final class WeeklyCapRefused extends CalendarScheduleProblem {
  const WeeklyCapRefused();

  @override
  bool get atEnd {
    return false;
  }
}

/// A rule capping the timed minutes of the candidate's resources' week,
/// from the Monday of the candidate's start's week to the next Monday,
/// at [capMinutes], 40 hours by default: it refuses with
/// [WeeklyCapRefused] where the visited timed minutes in the week plus the
/// candidate's exceed the cap, and records in [visited] each entry it
/// visits. Compared by identity.
final class WeeklyHoursCap extends CalendarBookingRule<String> {
  WeeklyHoursCap({this.capMinutes = 40 * 60});

  final int capMinutes;

  /// Each entry the rule visited, in the order visited, across asks.
  final List<CalendarEntry<String>> visited = <CalendarEntry<String>>[];

  /// The Monday that starts [time]'s week, on its clock.
  static DateTime weekStartOf(DateTime time) {
    return CalendarDates.addDays(
      CalendarDates.dateOnly(time),
      -(CalendarDates.dateOnly(time).weekday - DateTime.monday),
    );
  }

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    final start = weekStartOf(ask.candidate.start);
    return CalendarBookingRange(
      start: start,
      end: CalendarDates.addDays(start, 7),
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    final from = booked.range.start;
    final to = booked.range.end;
    final candidate = ask.candidate;
    var minutes = minutesWithin(candidate.start, candidate.end, from, to);
    booked.visit((entry) {
      visited.add(entry);
      if (!entry.isAllDay) {
        minutes += minutesWithin(entry.start, entry.end, from, to);
      }
      return false;
    });
    if (minutes > capMinutes) {
      return const CalendarBookingAnswer(
        refusals: <CalendarScheduleProblem>[WeeklyCapRefused()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }
}

/// The warning [WarnsAtNine] answers.
final class Overtime extends CalendarScheduleWarning {
  const Overtime();
}

/// A count a rule keeps across asks, held in a final field.
final class AskCount {
  int value = 0;
}

/// A rule warning [Overtime] for a candidate starting at 09:00 on its
/// clock, and admitting every other; its range is the candidate's own
/// times. It counts each [mayOverlap] ask in [overlapAsks] and allows each.
/// Compared by identity.
final class WarnsAtNine extends CalendarBookingRule<String> {
  WarnsAtNine();

  final AskCount overlapAsks = AskCount();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    final start = ask.candidate.start;
    if (start.hour == 9 && start.minute == 0) {
      return const CalendarBookingAnswer(
        warnings: <CalendarScheduleWarning>[Overtime()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    overlapAsks.value++;
    return true;
  }
}

/// The rule a [CountingRule] forwards to, which a test may replace.
final class RuleSlot {
  RuleSlot(this.rule);

  CalendarBookingRule<String> rule;
}

/// A rule forwarding to [inner], which a test may replace, counting each
/// [rangeOf] ask in [rangeAsks]. Compared by identity.
final class CountingRule extends CalendarBookingRule<String> {
  CountingRule(CalendarBookingRule<String> inner) : _slot = RuleSlot(inner);

  final RuleSlot _slot;

  final AskCount rangeAsks = AskCount();

  /// The rule asked in this one's place.
  CalendarBookingRule<String> get inner {
    return _slot.rule;
  }

  set inner(CalendarBookingRule<String> rule) {
    _slot.rule = rule;
  }

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    rangeAsks.value++;
    return inner.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return inner.answerOf(ask, booked);
  }
}

/// A rule refusing every change it is asked about, its range the
/// candidate's own times.
final class RefusesAll extends CalendarBookingRule<String> {
  const RefusesAll();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return const CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
    );
  }
}

/// A rule whose range is every entry over the candidate's own times
/// ([CalendarBookingRange.everyEntry]), refusing with
/// [CalendarScheduleRefused] where it visits a timed entry, whatever its
/// resources, and recording the id of each entry it visits in [visited].
/// Compared by identity.
final class EveryEntryRule extends CalendarBookingRule<String> {
  EveryEntryRule();

  /// The id of each entry the rule visited, in the order visited, across
  /// asks.
  final List<String?> visited = <String?>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange.everyEntry(
      start: ask.candidate.start,
      end: ask.candidate.end,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    var refused = false;
    booked.visit((entry) {
      visited.add(entry.id);
      if (!entry.isAllDay) {
        refused = true;
      }
      return false;
    });
    if (!refused) {
      return CalendarBookingAnswer.admitted;
    }
    return const CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
    );
  }
}

/// The error a [ThrowingRule] throws.
final class RuleFailure implements Exception {
  const RuleFailure();

  @override
  String toString() {
    return "RuleFailure";
  }
}

/// A rule whose [rangeOf] throws a [RuleFailure].
final class ThrowingRule extends CalendarBookingRule<String> {
  const ThrowingRule();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    throw const RuleFailure();
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return CalendarBookingAnswer.admitted;
  }
}
