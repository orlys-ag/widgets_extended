/// The heading of a schedule's form, [CalendarScheduleHeading]: the form's
/// title, the schedule's length in a pill and the zone its times are on.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// The key of the text of the heading's length pill, after its title: the
/// length of a timed schedule of a positive length, such as "1d 2h 30m",
/// or of an all-day schedule, "All day" for one day and "All day" with its
/// count of days in parentheses, such as "All day (3 days)", for more.
const ValueKey<String> scheduleLengthKey = ValueKey<String>("schedule-length");

/// The key of the heading's zone box, at its right end: the zone's city or
/// the device's zone's name, above the zone's offset from UTC.
const ValueKey<String> scheduleZoneKey = ValueKey<String>("schedule-zone");

/// A schedule form's heading: its [title], and 8 pixels after it, where the
/// schedule has a length to show, a pill with a timer icon before [check]'s
/// schedule's length ([CalendarKitLocalizations.allDayLength] of
/// [CalendarLocalizations.allDay] and an all-day schedule's count of civil
/// days, or
/// [CalendarKitLocalizations.scheduleLength] of a timed schedule's minutes,
/// where they are positive). At the heading's right end lies, in a rounded
/// box, [zone]'s name, its city ([CalendarZonePanel.cityOf]) or, for the
/// device's zone, [CalendarLocalizations.deviceZoneName], above the zone's
/// offset from UTC at the start ([CalendarLocalizations.utcOffset]), or at
/// its day's start where the zone's clock skips the start. The title and
/// the pill centre on the heading's height. Where the room before the box
/// cannot hold them on one line, the title wraps; where it cannot hold the
/// pill beside its gap, the pill shrinks to fit.
///
/// The title is in the kit theme's [CalendarKitThemeData.text], the pill's
/// icon and text in its [CalendarKitThemeData.primary] on its
/// [CalendarKitThemeData.primaryTint], and the zone box's text in its
/// [CalendarKitThemeData.textMuted] on its
/// [CalendarKitThemeData.zoneBoxFill], the theme
/// [CalendarKitTheme.of] gives.
class CalendarScheduleHeading<T> extends StatelessWidget {
  /// Creates the heading of [check]'s schedule, titled [title], on [zone]'s
  /// clock.
  const CalendarScheduleHeading({
    super.key,
    required this.title,
    required this.check,
    this.zone,
  });

  /// The form's title, such as "New item".
  final String title;

  /// The check whose schedule the heading shows the length and zone of.
  final CalendarScheduleCheck<T> check;

  /// The zone the times are on, which the heading names; none for the
  /// device's.
  final Location? zone;

  /// The text of the pill for [schedule], null where it shows none: for a
  /// timed schedule of no length.
  static String? _lengthOf(
    CalendarSchedule schedule,
    CalendarKitLocalizations kit,
    CalendarLocalizations strings,
  ) {
    if (schedule.isAllDay) {
      return kit.allDayLength(
        strings.allDay,
        CalendarDates.daysBetween(schedule.startDay, schedule.endDay) + 1,
      );
    }
    if (schedule.lengthMinutes > 0) {
      return kit.scheduleLength(schedule.lengthMinutes);
    }
    return null;
  }

  /// [label] in a pill, a timer icon before it, in [theme]'s colours.
  Widget _pill(String label, CalendarKitThemeData theme) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: theme.primaryTint,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8.0, 3.0, 10.0, 3.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.timer_outlined, size: 14.0, color: theme.primary),
            const SizedBox(width: 4.0),
            Text(
              label,
              key: scheduleLengthKey,
              style: TextStyle(
                fontSize: 14.0,
                fontWeight: FontWeight.w600,
                color: theme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The zone's name above its offset from UTC at the schedule's start, in
  /// a rounded box of [theme]'s zone box fill.
  Widget _zone(CalendarLocalizations strings, CalendarKitThemeData theme) {
    final zone = this.zone;
    final schedule = check.schedule;
    final day = CalendarDates.dayNumber(schedule.startDay);
    final start =
        schedule.timesOn(zone)?.start ??
        CalendarDates.timeAtWallMinute(
          day * CalendarDates.minutesPerDay + schedule.startMinute,
          zone: zone,
        ) ??
        CalendarDates.dateOfDayNumber(day, zone: zone);
    return Container(
      key: scheduleZoneKey,
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      decoration: BoxDecoration(
        color: theme.zoneBoxFill,
        borderRadius: BorderRadius.circular(8.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Text(
            zone == null
                ? strings.deviceZoneName
                : CalendarZonePanel.cityOf(zone),
            style: TextStyle(
              fontSize: 12.0,
              fontWeight: FontWeight.w500,
              color: theme.textMuted,
            ),
          ),
          Text(
            strings.utcOffset(start.timeZoneOffset.inMinutes),
            style: TextStyle(fontSize: 11.0, color: theme.textMuted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final length = _lengthOf(
      check.schedule,
      CalendarKitLocalizations.of(context),
      CalendarLocalizations.of(context),
    );
    final titleStyle = TextStyle(
      fontSize: 20.0,
      fontWeight: FontWeight.w600,
      color: theme.text,
    );
    final pill = length == null ? null : _pill(length, theme);
    return Row(
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Row(
                children: <Widget>[
                  Flexible(child: Text(title, style: titleStyle)),
                  if (pill != null) ...<Widget>[
                    const SizedBox(width: 8.0),
                    // The pill takes its own width before the title takes
                    // the rest, and no more than the room beside the gap.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(0.0, constraints.maxWidth - 8.0),
                      ),
                      child: FittedBox(fit: BoxFit.scaleDown, child: pill),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 12.0),
        _zone(CalendarLocalizations.of(context), theme),
      ],
    );
  }
}
