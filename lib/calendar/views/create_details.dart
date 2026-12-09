/// What a create gesture reports: the range it picked, where its mark is
/// on screen, and whether the user chose the range's length.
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
