/// What the calendar's settings choose: how far the history lock keeps the past
/// as it is, whether items may overlap, and so the calendar's edit policy, the
/// weekdays it shows and the one its weeks start on, the hours it shows and
/// schedules in and the length of its slots, how the timed grid labels its
/// hours, and how Month fits its weeks. Beside them: the field errors, keyed as
/// `validateItemJson` keys them, of an item outside the calendar's hours,
/// [hoursErrorsOf]; and the names of Month's layouts in the settings sheet,
/// [MonthLayoutLabel].
library;

import 'package:flutter/foundation.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'calendar_item.dart';
import 'calendar_schema.dart';

/// The field errors of an item from [start] to [end] that [hours] do not
/// hold ([CalendarDayHours.holdsTimes]), keyed as `validateItemJson` keys
/// them: the start and the end errors are those
/// [CalendarHoursException.startOutside] and
/// [CalendarHoursException.endOutside] name, for the exception of [hours],
/// [start] and [end], each naming the bounds [CalendarDayHours.holdsStart]
/// and [CalendarDayHours.holdsEnd] take any minute between. It reads the
/// range as timed: the hours hold every all-day range, so a store's hours
/// refusal names only a timed one.
Map<String, String> hoursErrorsOf(
  DateTime start,
  DateTime end,
  CalendarDayHours hours,
) {
  if (hours.holdsTimes(start, end, isAllDay: false)) {
    return const <String, String>{};
  }
  final refusal = CalendarHoursException(hours: hours, start: start, end: end);
  return <String, String>{
    if (refusal.startOutside)
      "start":
          "The start is from ${isoTime(hours.start)} to before "
          "${isoTime(hours.end)}, inside the calendar's hours.",
    if (refusal.endOutside)
      "end":
          "The end is from after ${isoTime(hours.start)} to "
          "${isoTime(hours.end)}, inside the calendar's hours.",
  };
}

/// The calendar's settings: whether the history lock holds past days,
/// [lockPast], and earlier today too, [lockEarlierToday], whether items may
/// share time, [allowsOverlaps], the [weekdays] it shows and the one its weeks
/// start on, the [hours] it shows and schedules in, the [slotMinutes] of its
/// slots and the [snapMinutes] of its steps, the [hourLabelFormat] the timed
/// grid labels them in, and Month's [monthLayout]. The settings sheet chooses
/// the weekdays, the slot and step lengths, the hours, their labels and the
/// overlaps.
@immutable
class CalendarSettings {
  /// Settings as given, whose [snapMinutes] divides [slotMinutes], which
  /// the constructor asserts.
  const CalendarSettings({
    this.lockPast = false,
    this.lockEarlierToday = false,
    this.allowsOverlaps = false,
    this.weekdays = CalendarWeekdaySet.all,
    this.hours = CalendarDayHours.allDay,
    this.slotMinutes = 30,
    this.snapMinutes = 15,
    this.hourLabelFormat = CalendarHourLabelFormat.twelveHour,
    this.monthLayout = CalendarMonthLayout.fitScreen,
  }) : assert(
         slotMinutes % snapMinutes == 0,
         "The step length divides the slot length.",
       );

  /// Whether the items before today, and the time before it, are kept as
  /// they are: no item there is moved, resized, edited or deleted, nor
  /// does one move there or start there; an item reaching from before
  /// today into it changes only its end, to a time after the start of
  /// today.
  final bool lockPast;

  /// Whether, under [lockPast], the lock holds today up to the current
  /// minute too, and so an item in progress changes only its end, to a
  /// time after now. Without [lockPast] it holds nothing.
  final bool lockEarlierToday;

  /// Whether items may share time: Week's and Day's moves,
  /// resizes and creates go over other items' times, and the API stores
  /// items that share time. Off, they keep to free time, and the API
  /// refuses an item whose new times share time with another.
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
  /// and Day's rows, the step of their gestures and of the item form's
  /// times, and the length of a create from a hold, from Agenda or from
  /// Month.
  final int snapMinutes;

  final CalendarHourLabelFormat hourLabelFormat;

  final CalendarMonthLayout monthLayout;

  /// The edit policy the calendar and the item form both read: the history
  /// lock, of earlier today too under [lockEarlierToday], under
  /// [lockPast]; a day limit of [maxDayCount] ([DayLimitPolicy]), which
  /// the gestures a `CalendarView` limits by its policy's day limit hold
  /// to; and no overlapping items where [allowsOverlaps] is false
  /// ([NoOverlapsPolicy]). Equal settings give equal policies, so a
  /// rebuild with them cancels no gesture.
  CalendarEditPolicy<ItemPayload> get editPolicy {
    return CalendarEditPolicy<ItemPayload>.all(
      <CalendarEditPolicy<ItemPayload>>[
        if (lockPast)
          HistoryLockPolicy<ItemPayload>(lockEarlierToday: lockEarlierToday),
        DayLimitPolicy<ItemPayload>(maxDayCount),
        if (!allowsOverlaps) const NoOverlapsPolicy<ItemPayload>(),
      ],
    );
  }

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

  /// These settings with slots of [slotMinutes], and the [hours] rounded out
  /// to their grid ([CalendarDayHours.roundedOutTo]), so the calendar never
  /// shows hours off it. The steps stay where they divide the new slots,
  /// and otherwise become the longest of [snapChoicesOf] the new slots not
  /// longer than they were, so a gesture never snaps coarser than before.
  CalendarSettings withSlotMinutes(int slotMinutes) {
    final steps = snapChoicesOf(slotMinutes);
    return copyWith(
      slotMinutes: slotMinutes,
      snapMinutes: steps.lastWhere(
        (step) => step <= snapMinutes,
        orElse: () => steps.first,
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
