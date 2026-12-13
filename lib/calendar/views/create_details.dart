/// What a create gesture reports: the range it picked, where its mark is
/// on screen, and whether the user chose the range's length; or, where the
/// edit rules refuse it, the refusal.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';

/// A create an editable calendar's gesture picked: the [range] of time,
/// the [globalRect] the create's mark covers on screen when it is
/// reported, whether the user chose the range's length
/// ([userChoseLength]), the [resources] it books and the [warnings] the
/// policy's booking rules answered for it.
@immutable
final class CalendarCreateDetails {
  /// A create of [range], marked at [globalRect], whose length the user
  /// chose where [userChoseLength] is true, booking [resources], with the
  /// booking rules' [warnings]; both held as given.
  const CalendarCreateDetails({
    required this.range,
    required this.globalRect,
    required this.userChoseLength,
    this.resources = const <CalendarResource>{},
    this.warnings = const <CalendarScheduleWarning>[],
  });

  /// The time the gesture picked.
  final CalendarCreateRange range;

  /// Where the create's mark is on screen when the create is reported, in
  /// global logical pixels, as a pointer event's `globalPosition` is: in
  /// Week and Day, the rect of the steps the range marks in the column
  /// where the gesture ended, from the store's hours' start at the
  /// earliest to their end at the latest, or of the strip cell it marks
  /// there; in Agenda, the gap row whose add button was pressed; and in
  /// Month, the long-pressed day. Where Week's or Day's board gives no rect
  /// for those cells, as when a build of the grid threw before the gesture
  /// was let go, it is the empty rect at the pointer where the gesture was
  /// let go.
  ///
  /// A snapshot: it does not follow a later scroll or layout, and a part of
  /// the marked steps scrolled out of view lies past the view.
  final Rect globalRect;

  /// Whether the user chose the range's length: true where a gesture in
  /// Week or Day let go of a range from one step or strip cell to another,
  /// and false where the calendar chose the one step or day: a hold or a
  /// drag let go on the step or strip cell it began on, a drag that
  /// the entries around it held on that step, Agenda's add button and
  /// Month's long press.
  final bool userChoseLength;

  /// The resources the create books, the calendar's `createResources`,
  /// which tested its slots; none by default.
  final Set<CalendarResource> resources;

  /// The warnings the policy's booking rules
  /// ([CalendarEditPolicy.bookingRules]) answered for a timed [range] when
  /// the create was reported, in the rules' order; none for an all-day
  /// range, which no rule is asked of, and by default.
  final List<CalendarScheduleWarning> warnings;

  @override
  bool operator ==(Object other) {
    return other is CalendarCreateDetails &&
        other.range == range &&
        other.globalRect == globalRect &&
        other.userChoseLength == userChoseLength &&
        setEquals(other.resources, resources) &&
        listEquals(other.warnings, warnings);
  }

  @override
  int get hashCode {
    if (resources.isEmpty && warnings.isEmpty) {
      return Object.hash(range, globalRect, userChoseLength);
    }
    return Object.hash(
      range,
      globalRect,
      userChoseLength,
      Object.hashAllUnordered(resources),
      Object.hashAll(warnings),
    );
  }

  @override
  String toString() {
    return "CalendarCreateDetails($range, at $globalRect"
        "${userChoseLength ? ", length chosen" : ""}"
        "${resources.isEmpty ? "" : ", booking $resources"}"
        "${warnings.isEmpty ? "" : ", warning $warnings"})";
  }
}

/// A create the edit rules refuse, which a view reports in place of
/// opening it: the [day] the gesture asked on, a day's start on the
/// store's clock; the [range] it asked for, or where it asked for a day,
/// as Month's long press does, the first slot of the hours a create there
/// could take ([CalendarEditRules.createStartOn]), which the rules refuse
/// as they refuse each later one, null where the hours leave none; and the
/// [problems] the rules answer for [range]
/// ([CalendarScheduleCheck.problems]), the problems an entry form
/// checking it shows, empty where [range] is null or they answer none.
@immutable
final class CalendarCreateRefusal {
  /// The refusal of a create on [day] of [range] for [problems], held as
  /// an unmodifiable copy.
  CalendarCreateRefusal({
    required this.day,
    this.range,
    Iterable<CalendarScheduleProblem> problems =
        const <CalendarScheduleProblem>[],
  }) : problems = List<CalendarScheduleProblem>.unmodifiable(problems);

  /// The day the gesture asked on, a day's start on the store's clock.
  final DateTime day;

  /// The range the gesture asked for, or the first slot of the day it
  /// asked for; null where the hours leave the day none.
  final CalendarCreateRange? range;

  /// The problems the edit rules answer for [range], in the check's order.
  final List<CalendarScheduleProblem> problems;

  @override
  bool operator ==(Object other) {
    return other is CalendarCreateRefusal &&
        other.day == day &&
        other.range == range &&
        listEquals(other.problems, problems);
  }

  @override
  int get hashCode {
    return Object.hash(day, range, Object.hashAll(problems));
  }

  @override
  String toString() {
    return "CalendarCreateRefusal(${CalendarDates.isoDate(day)}"
        "${range == null ? "" : ", $range"}"
        "${problems.isEmpty ? "" : ", $problems"})";
  }
}

/// The refusal of a create on [day] of [range] under [rules] at [now],
/// booking [resources]: with the problems a check of [range] answers
/// ([CalendarScheduleCheck]), testing [others] and reading [booked] as the
/// check states, and none where [range] is null. A throw of the rules goes
/// through.
CalendarCreateRefusal createRefusalOf<T>(
  CalendarEditRules<T> rules,
  DateTime day,
  CalendarCreateRange? range,
  CalendarNow now, {
  Set<CalendarResource> resources = const <CalendarResource>{},
  CalendarBookingReader<T>? booked,
  Iterable<CalendarEntry<T>> others = const <Never>[],
}) {
  if (range == null) {
    return CalendarCreateRefusal(day: day);
  }
  final check = CalendarScheduleCheck<T>(
    schedule: CalendarSchedule.of(
      range.start,
      range.end,
      isAllDay: range.isAllDay,
    ),
    rules: rules,
    now: now,
    others: others,
    resources: resources,
    booked: booked,
  );
  return CalendarCreateRefusal(
    day: day,
    range: range,
    problems: check.problems,
  );
}

/// The answer [dayCreateOf] gives: the create a day takes
/// ([DayCreateAdmitted]) or its refusal ([DayCreateRefused]).
sealed class DayCreate {
  const DayCreate();
}

/// A create on a day that the rules admit, reported as [details].
final class DayCreateAdmitted extends DayCreate {
  /// The admitted create of [details].
  const DayCreateAdmitted(this.details);

  /// The create to report.
  final CalendarCreateDetails details;
}

/// A create on a day that the rules refuse, reported as [refusal].
final class DayCreateRefused extends DayCreate {
  /// The refused create of [refusal].
  const DayCreateRefused(this.refusal);

  /// The refusal to report.
  final CalendarCreateRefusal refusal;
}

/// The create a long press on [day], a day's start on the store's clock,
/// asks [rules] for at [now], as Month's long press and
/// `CalendarController.createOn` ask, marked at [globalRect] and booking
/// [resources]: where [allDay], the day's all-day create
/// ([allDayCreateOn]); and otherwise the create of the slot
/// [CalendarEditRules.createSlotOn] takes over the entries [store] shows
/// on [day], not before the current time where [notBeforeNow], reading
/// [store] as `booked`, with the warnings the booking rules answer for it
/// ([CalendarEditRules.bookingAnswerOf]). Where the rules admit none, the
/// refusal in its place, with the problems a check of its range answers
/// ([createRefusalOf]): of the day's all-day range where [allDay], and
/// otherwise of the first slot of the hours from where the create could
/// start ([CalendarEditRules.createStartOn]), asking no rule, or of no
/// range where the hours leave none. A throw of the rules goes through.
DayCreate dayCreateOf<T>(
  CalendarEditRules<T> rules,
  DateTime day,
  CalendarNow now, {
  required CalendarEntryReader<T> store,
  required Rect globalRect,
  bool allDay = false,
  bool notBeforeNow = false,
  Set<CalendarResource> resources = const <CalendarResource>{},
}) {
  final entries = store.entriesOn(day).map((shown) {
    return shown.entry;
  });
  if (allDay) {
    final details = allDayCreateOn(
      rules,
      day,
      now,
      globalRect: globalRect,
      resources: resources,
    );
    if (details != null) {
      return DayCreateAdmitted(details);
    }
    final refusal = createRefusalOf(
      rules,
      day,
      CalendarCreateRange(
        start: day,
        end: CalendarDates.addDays(day, 1),
        isAllDay: true,
      ),
      now,
      resources: resources,
      booked: store,
      others: entries,
    );
    return DayCreateRefused(refusal);
  }
  final slot = rules.createSlotOn(
    day,
    now,
    entries: entries,
    notBeforeNow: notBeforeNow,
    resources: resources,
    booked: store,
  );
  if (slot == null) {
    final first = rules.firstSlot(
      rules.createStartOn(day, now, notBeforeNow: notBeforeNow),
      throughSecondPass: true,
    );
    final refusal = createRefusalOf(
      rules,
      day,
      first == null
          ? null
          : CalendarCreateRange(start: first.start, end: first.end),
      now,
      resources: resources,
      booked: store,
      others: entries,
    );
    return DayCreateRefused(refusal);
  }
  final warnings = rules.otherBookingRules.isEmpty
      ? const <CalendarScheduleWarning>[]
      : rules
            .bookingAnswerOf(
              CalendarOverlapCandidate<T>(
                start: slot.start,
                end: slot.end,
                resources: resources,
              ),
              store,
              now,
              withOverlapRule: false,
            )
            .warnings;
  final details = CalendarCreateDetails(
    range: CalendarCreateRange(start: slot.start, end: slot.end),
    globalRect: globalRect,
    userChoseLength: false,
    resources: resources,
    warnings: warnings,
  );
  return DayCreateAdmitted(details);
}

/// The all-day create over [day], a day's start, at [now], as a create
/// across Week's strip picks one: from [day]'s start to the next day's
/// start on [day]'s clock, at [globalRect], booking [resources], with no
/// length chosen and no warnings. Null where the policy of [rules] lets no
/// new entry start at [day]'s start ([CalendarEarliestStart.admitsDayStart]).
/// It asks the policy once, and asks neither the entries on [day], the
/// overlap rules nor the booking rules, as a create across the strip asks
/// none of them.
CalendarCreateDetails? allDayCreateOn<T>(
  CalendarEditRules<T> rules,
  DateTime day,
  CalendarNow now, {
  required Rect globalRect,
  Set<CalendarResource> resources = const <CalendarResource>{},
}) {
  final earliest = rules.earliestStartOn(day, now);
  if (!earliest.admitsDayStart) {
    return null;
  }
  final start = earliest.day;
  return CalendarCreateDetails(
    range: CalendarCreateRange(
      start: start,
      end: CalendarDates.addDays(start, 1),
      isAllDay: true,
    ),
    globalRect: globalRect,
    userChoseLength: false,
    resources: resources,
  );
}

/// [local], a rect in [box]'s coordinates, in global logical pixels: the
/// rect between its top-left and bottom-right corners, each mapped through
/// [RenderBox.localToGlobal].
Rect globalRectOf(RenderBox box, Rect local) {
  return Rect.fromPoints(
    box.localToGlobal(local.topLeft),
    box.localToGlobal(local.bottomRight),
  );
}
