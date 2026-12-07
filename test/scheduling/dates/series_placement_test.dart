/// The placement of a series' occurrences on a clock that skips or repeats
/// a stretch: a skipped start moved later by the skip's length, a repeated
/// start in its first pass, and an end at the placed start's wall minute
/// plus the series' length, ending a repeated stretch's first pass with it,
/// on a named zone's clock and on the device's.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';

import '../dst_days.dart';
import '../zones.dart';

/// The wall minute of [hour]:[minute] on [year]-[month]-[day].
int wallOf(int year, int month, int day, int hour, [int minute = 0]) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day)) *
          CalendarDates.minutesPerDay +
      hour * 60 +
      minute;
}

/// Checks that [time] is a time of [zone] at the instant [rfc3339] names,
/// read with the offset it names.
void expectAt(DateTime time, tz.Location zone, String rfc3339) {
  final expected = DateTime.parse(rfc3339);
  final sign = rfc3339[rfc3339.length - 6] == "-" ? -1 : 1;
  final hours = int.parse(
    rfc3339.substring(rfc3339.length - 5, rfc3339.length - 3),
  );
  final minutes = int.parse(rfc3339.substring(rfc3339.length - 2));
  expect(time, isA<TZDateTime>(), reason: rfc3339);
  expect((time as TZDateTime).location, zone, reason: rfc3339);
  expect(
    time.microsecondsSinceEpoch,
    expected.microsecondsSinceEpoch,
    reason: "$time is not $rfc3339",
  );
  expect(
    time.timeZoneOffset,
    Duration(minutes: sign * (hours * 60 + minutes)),
    reason: rfc3339,
  );
}

/// The reason PL2 skips: null where the device's clock keeps Havana's or
/// Santiago's changes of 2026, one of whose days it checks.
String? get deviceChangesSkip {
  if (skippedMidnightSkip == null ||
      repeatedMidnightSkip == null ||
      repeatedLastHourSkip == null) {
    return null;
  }
  return "No midnight or last-hour change in this time zone; $havanaRun, "
      "or $santiagoRun";
}

void main() {
  setUpAll(ensureZones);

  test("PL1 on New York, Havana and Santiago, a skipped start moves later "
      "by the skip's length, a repeated one is its first pass, a plain one "
      "its own instant, and an end at a repeated stretch's end ends its "
      "first pass", () {
    final newYork = tz.getLocation("America/New_York");
    final havana = tz.getLocation("America/Havana");
    final santiago = tz.getLocation("America/Santiago");

    // New York skips 02:00 to 03:00 on March 8.
    final skipped = placedStartAtWallMinute(wallOf(2026, 3, 8, 2, 30), newYork);
    expectAt(skipped, newYork, "2026-03-08T03:30:00-04:00");
    expectAt(
      placedEndAtWallMinute(CalendarDates.wallMinuteOf(skipped) + 60, newYork),
      newYork,
      "2026-03-08T04:30:00-04:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 3, 8, 2, 30), newYork),
      newYork,
      "2026-03-08T03:30:00-04:00",
    );
    // New York repeats 01:00 to 02:00 on November 1.
    expectAt(
      placedStartAtWallMinute(wallOf(2026, 11, 1, 1, 30), newYork),
      newYork,
      "2026-11-01T01:30:00-04:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 11, 1, 1, 45), newYork),
      newYork,
      "2026-11-01T01:45:00-04:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 11, 1, 2), newYork),
      newYork,
      "2026-11-01T01:00:00-05:00",
    );
    expectAt(
      placedStartAtWallMinute(wallOf(2026, 3, 8, 9), newYork),
      newYork,
      "2026-03-08T09:00:00-04:00",
    );

    // Havana skips its midnight hour on March 8 and repeats it on November
    // 1.
    expectAt(
      placedStartAtWallMinute(wallOf(2026, 3, 8, 0, 30), havana),
      havana,
      "2026-03-08T01:30:00-04:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 3, 8, 0, 30), havana),
      havana,
      "2026-03-08T01:30:00-04:00",
    );
    expectAt(
      placedStartAtWallMinute(wallOf(2026, 11, 1, 0, 30), havana),
      havana,
      "2026-11-01T00:30:00-04:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 11, 1, 1, 30), havana),
      havana,
      "2026-11-01T01:30:00-05:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 11, 1, 1), havana),
      havana,
      "2026-11-01T00:00:00-05:00",
    );

    // Santiago's clock goes back from 24:00 to 23:00 on April 4.
    expectAt(
      placedStartAtWallMinute(wallOf(2026, 4, 4, 23, 30), santiago),
      santiago,
      "2026-04-04T23:30:00-03:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 4, 4, 23, 45), santiago),
      santiago,
      "2026-04-04T23:45:00-03:00",
    );
    expectAt(
      placedEndAtWallMinute(wallOf(2026, 4, 5, 0), santiago),
      santiago,
      "2026-04-04T23:00:00-04:00",
    );
  });

  test("PL2 on the device's clock, where it keeps Havana's or Santiago's "
      "changes, a skipped midnight moves later by the skip's length, a "
      "repeated midnight or last hour starts in its first pass, and an end "
      "at the repeated stretch's end ends that pass", () {
    final checked = <String>[];
    if (skippedMidnightSkip == null) {
      final day = shortDayStart;
      expectSkippedMidnight(day);
      final wall = CalendarDates.wallMinuteOf(day) - 60 + 30;
      expect(
        placedStartAtWallMinute(wall, null),
        day.add(const Duration(minutes: 30)),
      );
      expect(
        placedEndAtWallMinute(wall, null),
        day.add(const Duration(minutes: 30)),
      );
      // Minute 0 of the day, which the clock skips, is the day's start.
      expect(placedEndAtWallMinute(wall - 30, null), day);
      checked.add("skipped midnight");
    }
    if (repeatedMidnightSkip == null) {
      final day = longDayStart;
      expectRepeatedMidnight(day);
      final wall = CalendarDates.wallMinuteOf(day);
      expect(
        placedStartAtWallMinute(wall + 30, null),
        day.add(const Duration(minutes: 30)),
      );
      expect(placedEndAtWallMinute(wall + 60, null), laterMidnight);
      expect(
        placedEndAtWallMinute(wall + 90, null),
        laterMidnight.add(const Duration(minutes: 90)),
      );
      checked.add("repeated midnight");
    }
    if (repeatedLastHourSkip == null) {
      final day = longDayStart;
      expectRepeatedLastHour(day);
      final wall = CalendarDates.wallMinuteOf(day);
      expect(
        placedStartAtWallMinute(wall + 23 * 60 + 30, null),
        day.add(const Duration(hours: 23, minutes: 30)),
      );
      expect(
        placedEndAtWallMinute(wall + CalendarDates.minutesPerDay, null),
        laterLastHour,
      );
      checked.add("repeated last hour");
    }
    // Setup sanity: the zone's days ran one of the checks.
    expect(checked, isNotEmpty);
  }, skip: deviceChangesSkip);
}
