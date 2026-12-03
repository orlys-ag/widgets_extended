/// What a calendar's settings choose, [CalendarSettings]: how far the
/// history lock keeps the past as it is, whether entries may overlap, and
/// so the edit policy it builds, the weekdays the calendar shows and the
/// one its weeks start on, the hours it shows and schedules in, the
/// lengths of its slots and steps, how the timed grid labels its hours,
/// and how Month fits its weeks.
library;

import 'package:flutter/foundation.dart';

import '../../calendar/calendar.dart';

/// A calendar's settings: whether the history lock holds past days,
/// [lockPast], and earlier today too, [lockEarlierToday], whether entries
/// may share time, [allowsOverlaps], the [weekdays] it shows and the one
/// its weeks start on, the [hours] it shows and schedules in, the
/// [slotMinutes] of its slots and the [snapMinutes] of its steps, the
/// [hourLabelFormat] the timed grid labels them in, and Month's
/// [monthLayout]. The kit's settings sheet chooses the weekdays, the slot
/// and step lengths, the hours, their labels and the overlaps;
/// [editPolicyFor] builds the edit policy the settings give.
@immutable
final class CalendarSettings {
  /// Settings as given, whose [slotMinutes] and [snapMinutes] are lengths
  /// of [CalendarDates.slotMinuteChoices], [snapMinutes] one dividing
  /// [slotMinutes], which the constructor asserts.
  const CalendarSettings({
    this.lockPast = false,
    this.lockEarlierToday = false,
    this.allowsOverlaps = true,
    this.weekdays = CalendarWeekdaySet.all,
    this.hours = CalendarDayHours.allDay,
    this.slotMinutes = 30,
    this.snapMinutes = 15,
    this.hourLabelFormat = CalendarHourLabelFormat.twelveHour,
    this.monthLayout = CalendarMonthLayout.fitScreen,
  }) : // A const constructor's asserts are constant expressions, which
       // cannot ask a list what it holds, so each names the lengths of
       // CalendarDates.slotMinuteChoices.
       assert(
         slotMinutes == 5 ||
             slotMinutes == 10 ||
             slotMinutes == 15 ||
             slotMinutes == 20 ||
             slotMinutes == 30 ||
             slotMinutes == 60,
         "The slot length is one of CalendarDates.slotMinuteChoices.",
       ),
       assert(
         (snapMinutes == 5 ||
                 snapMinutes == 10 ||
                 snapMinutes == 15 ||
                 snapMinutes == 20 ||
                 snapMinutes == 30 ||
                 snapMinutes == 60) &&
             slotMinutes % snapMinutes == 0,
         "The step length is one of CalendarDates.slotMinuteChoices and "
         "divides the slot length.",
       );

  /// Whether the entries before today, and the time before it, are kept
  /// as they are: no entry there is moved, resized, edited or deleted, nor
  /// does one move there or start there; an entry reaching from before
  /// today into it changes only its end, to a time after the start of
  /// today.
  final bool lockPast;

  /// Whether, under [lockPast], the lock holds today up to the current
  /// minute too, and so an entry in progress changes only its end, to a
  /// time after now. Without [lockPast] it holds nothing.
  final bool lockEarlierToday;

  /// Whether entries may share time, true unless given: Week's and Day's
  /// moves, resizes and creates go over other entries' times. Off, they
  /// keep to free time.
  final bool allowsOverlaps;

  /// The weekdays the calendar shows, at least one, which the month grid
  /// and the timed grid assert, and the weekday its weeks start on, which
  /// orders them in every view.
  final CalendarWeekdaySet weekdays;

  /// The hours, which start and end on the grid of [slotMinutes] where
  /// [withSlotMinutes] set it.
  final CalendarDayHours hours;

  /// The length of the calendar's slots, in minutes, one of
  /// [CalendarDates.slotMinuteChoices]: the time between two of Week's
  /// and Day's lines.
  final int slotMinutes;

  /// The length of the calendar's steps, in minutes, one of
  /// [CalendarDates.slotMinuteChoices] that divides [slotMinutes]: Week's
  /// and Day's rows, the step of their gestures and of a schedule editor's
  /// times, and the length of a create from a hold, from Agenda or from
  /// Month.
  final int snapMinutes;

  /// How the timed grid and the time pickers label the hours.
  final CalendarHourLabelFormat hourLabelFormat;

  /// How Month fits its weeks.
  final CalendarMonthLayout monthLayout;

  /// The edit policy these settings give a calendar of [T] and the
  /// schedule checks over it: the history lock, of earlier today too
  /// under [lockEarlierToday], under [lockPast] ([HistoryLockPolicy]); a
  /// day limit of [dayLimit] ([DayLimitPolicy]) where it is given; and no
  /// overlapping entries where [allowsOverlaps] is false
  /// ([NoOverlapsPolicy]), in this order. Equal settings and limits give
  /// equal policies, so a rebuild with them cancels no gesture.
  CalendarEditPolicy<T> editPolicyFor<T>({int? dayLimit}) {
    return CalendarEditPolicy<T>.all(<CalendarEditPolicy<T>>[
      if (lockPast) HistoryLockPolicy<T>(lockEarlierToday: lockEarlierToday),
      if (dayLimit != null) DayLimitPolicy<T>(dayLimit),
      if (!allowsOverlaps) NoOverlapsPolicy<T>(),
    ]);
  }

  /// A copy with each given field replaced.
  CalendarSettings copyWith({
    bool? lockPast,
    bool? lockEarlierToday,
    bool? allowsOverlaps,
    CalendarWeekdaySet? weekdays,
    CalendarDayHours? hours,
    int? slotMinutes,
    int? snapMinutes,
    CalendarHourLabelFormat? hourLabelFormat,
    CalendarMonthLayout? monthLayout,
  }) {
    return CalendarSettings(
      lockPast: lockPast ?? this.lockPast,
      lockEarlierToday: lockEarlierToday ?? this.lockEarlierToday,
      allowsOverlaps: allowsOverlaps ?? this.allowsOverlaps,
      weekdays: weekdays ?? this.weekdays,
      hours: hours ?? this.hours,
      slotMinutes: slotMinutes ?? this.slotMinutes,
      snapMinutes: snapMinutes ?? this.snapMinutes,
      hourLabelFormat: hourLabelFormat ?? this.hourLabelFormat,
      monthLayout: monthLayout ?? this.monthLayout,
    );
  }

  /// These settings with slots of [slotMinutes], and the [hours] rounded
  /// out to their grid ([CalendarDayHours.roundedOutTo]), so the calendar
  /// never shows hours off it. The steps stay where they divide the new
  /// slots, and otherwise become the longest of [snapChoicesOf] the new
  /// slots not longer than they were, so a gesture never snaps coarser
  /// than before. [slotMinutes] is one of [CalendarDates.slotMinuteChoices],
  /// which it asserts.
  CalendarSettings withSlotMinutes(int slotMinutes) {
    assert(
      CalendarDates.slotMinuteChoices.contains(slotMinutes),
      "The slot length is one of CalendarDates.slotMinuteChoices.",
    );
    final steps = snapChoicesOf(slotMinutes);
    return copyWith(
      slotMinutes: slotMinutes,
      snapMinutes: steps.lastWhere(
        (step) {
          return step <= snapMinutes;
        },
        orElse: () {
          return steps.first;
        },
      ),
      hours: hours.roundedOutTo(slotMinutes),
    );
  }

  /// The step lengths slots of [slotMinutes] take: the lengths of
  /// [CalendarDates.slotMinuteChoices] that divide it, ascending.
  static List<int> snapChoicesOf(int slotMinutes) {
    return <int>[
      for (final step in CalendarDates.slotMinuteChoices)
        if (slotMinutes % step == 0) step,
    ];
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarSettings &&
        other.lockPast == lockPast &&
        other.lockEarlierToday == lockEarlierToday &&
        other.allowsOverlaps == allowsOverlaps &&
        other.weekdays == weekdays &&
        other.hours == hours &&
        other.slotMinutes == slotMinutes &&
        other.snapMinutes == snapMinutes &&
        other.hourLabelFormat == hourLabelFormat &&
        other.monthLayout == monthLayout;
  }

  @override
  int get hashCode {
    return Object.hash(
      lockPast,
      lockEarlierToday,
      allowsOverlaps,
      weekdays,
      hours,
      slotMinutes,
      snapMinutes,
      hourLabelFormat,
      monthLayout,
    );
  }

  @override
  String toString() {
    return "CalendarSettings("
        "${lockPast ? "past locked${lockEarlierToday ? " to now" : ""}, " : ""}"
        "${allowsOverlaps ? "overlaps allowed, " : ""}"
        "$weekdays, $hours, $slotMinutes-minute slots, "
        "$snapMinutes-minute steps, "
        "${hourLabelFormat.name}, "
        "${monthLayout.name})";
  }
}
