/// An entry taken to another clock ([CalendarEntry.onClockOf]): a timed
/// entry at its instants, an all-day entry at the clock's starts of its
/// dates, and none where the clock cannot hold it.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';

const Color blue = Color(0xFF2050A0);

/// An entry from [start] to [end], all-day where [isAllDay].
CalendarEntry<String> entryOf(
  DateTime start,
  DateTime end, {
  bool isAllDay = false,
}) {
  return CalendarEntry<String>(
    id: "a",
    start: start,
    end: end,
    isAllDay: isAllDay,
    title: "A",
    color: blue,
    payload: "A",
  );
}

/// Whether a time is a `TZDateTime` of [zone] reading [wall].
Matcher onZoneAt(tz.Location zone, DateTime wall) {
  return predicate<DateTime>((time) {
    return time is tz.TZDateTime &&
        time.location == zone &&
        time.year == wall.year &&
        time.month == wall.month &&
        time.day == wall.day &&
        time.hour == wall.hour &&
        time.minute == wall.minute;
  }, "${zone.name}'s $wall");
}

void main() {
  setUpAll(ensureZones);

  test("EC1 an entry on a zone's clock: a timed entry at its instants, an "
      "all-day entry at the zone's day starts of its dates, and none for a "
      "date the clock skips whole or an offset of no whole minutes", () {
    final newYork = tz.getLocation("America/New_York");
    final london = tz.getLocation("Europe/London");
    final timed = entryOf(
      tz.TZDateTime(newYork, 2026, 12, 14, 9),
      tz.TZDateTime(newYork, 2026, 12, 14, 10, 30),
    );
    final onLondon = timed.onClockOf(london)!;
    expect(onLondon.start, onZoneAt(london, DateTime(2026, 12, 14, 14)));
    expect(onLondon.end, onZoneAt(london, DateTime(2026, 12, 14, 15, 30)));
    expect(onLondon.start.isAtSameMomentAs(timed.start), isTrue);
    expect(onLondon.title, timed.title);
    expect(identical(timed.onClockOf(newYork), timed), isTrue);
    final onDevice = timed.onClockOf(null)!;
    expect(onDevice.start, isNot(isA<tz.TZDateTime>()));
    expect(onDevice.start.isAtSameMomentAs(timed.start), isTrue);
    expect(onDevice.end.isAtSameMomentAs(timed.end), isTrue);

    final allDay = entryOf(
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 16),
      isAllDay: true,
    );
    final allDayOnLondon = allDay.onClockOf(london)!;
    expect(allDayOnLondon.isAllDay, isTrue);
    expect(allDayOnLondon.start, onZoneAt(london, DateTime(2026, 12, 14)));
    expect(allDayOnLondon.end, onZoneAt(london, DateTime(2026, 12, 16)));
    final allDayOnDevice = allDayOnLondon.onClockOf(null)!;
    expect(allDayOnDevice.start, isNot(isA<tz.TZDateTime>()));
    expect(allDayOnDevice.start, DateTime(2026, 12, 14));
    expect(allDayOnDevice.end, DateTime(2026, 12, 16));

    final apia = tz.getLocation("Pacific/Apia");
    final skipped = entryOf(
      DateTime(2011, 12, 30),
      DateTime(2011, 12, 31),
      isAllDay: true,
    );
    // Setup sanity: Apia's clock reads no 2011-12-30, and an all-day entry
    // of days it reads is held.
    expect(tz.TZDateTime(apia, 2011, 12, 30).day, isNot(30));
    expect(
      entryOf(
        DateTime(2011, 12, 28),
        DateTime(2011, 12, 29),
        isAllDay: true,
      ).onClockOf(apia),
      isNotNull,
    );
    expect(skipped.onClockOf(apia), isNull);

    final monrovia = tz.getLocation("Africa/Monrovia");
    final early = entryOf(
      tz.TZDateTime.utc(1960, 6, 1, 12),
      tz.TZDateTime.utc(1960, 6, 1, 13),
    );
    // Setup sanity: Monrovia's offset then is no whole number of minutes.
    expect(
      tz.TZDateTime.from(early.start, monrovia).timeZoneOffset.inSeconds % 60,
      isNot(0),
    );
    expect(early.onClockOf(monrovia), isNull);
  });
}
