/// What the demo adds to the kit's [CalendarSettings]: the edit policy the
/// calendar and the item form both read, [ItemEditPolicy.editPolicy], and the
/// field errors, keyed as `validateItemJson` keys them, of an item outside the
/// calendar's hours, [hoursErrorsOf].
library;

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

/// The demo's edit policy of its settings.
extension ItemEditPolicy on CalendarSettings {
  /// The edit policy the calendar and the item form both read: the history
  /// lock, of earlier today too under [CalendarSettings.lockEarlierToday],
  /// under [CalendarSettings.lockPast]; a day limit of [maxDayCount]
  /// ([DayLimitPolicy]), which the gestures a `CalendarView` limits by its
  /// policy's day limit hold to; and no overlapping items where
  /// [CalendarSettings.allowsOverlaps] is false ([NoOverlapsPolicy]), as
  /// [CalendarSettings.editPolicyFor] builds it. Equal settings give equal
  /// policies, so a rebuild with them cancels no gesture.
  CalendarEditPolicy<ItemPayload> get editPolicy {
    return editPolicyFor<ItemPayload>(dayLimit: maxDayCount);
  }
}
