/// What the demo adds to the kit's calendar settings: the field errors of
/// an item outside the calendar's hours, and the edit policy with the
/// demo's day limit.
library;

import 'package:widgets_extended/widgets_extended.dart';
import 'package:workspace_calendar/src/calendar_item.dart';
import 'package:workspace_calendar/src/calendar_schema.dart';
import 'package:workspace_calendar/src/calendar_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'midnight_days.dart';

/// [minute] minutes after the midnight of Tuesday, April 21 2026.
DateTime onTuesday(int minute) {
  return DateTime(2026, 4, 21, 0, minute);
}

void main() {
  group("C3 hoursErrorsOf", () {
    final office = CalendarDayHours(8 * 60, 18 * 60);
    const startError =
        "The start is from 08:00 to before 18:00, inside the calendar's "
        "hours.";
    const endError =
        "The end is from after 08:00 to 18:00, inside the calendar's hours.";

    test("is empty for minutes inside the hours, to their edges", () {
      expect(
        hoursErrorsOf(onTuesday(8 * 60), onTuesday(18 * 60), office),
        isEmpty,
      );
      expect(
        hoursErrorsOf(onTuesday(17 * 60 + 45), onTuesday(18 * 60), office),
        isEmpty,
      );
      expect(
        hoursErrorsOf(onTuesday(8 * 60), onTuesday(8 * 60 + 15), office),
        isEmpty,
      );
    });

    test("names a start or an end outside the hours", () {
      expect(
        hoursErrorsOf(onTuesday(7 * 60 + 45), onTuesday(9 * 60), office),
        <String, String>{"start": startError},
      );
      expect(
        hoursErrorsOf(onTuesday(17 * 60), onTuesday(18 * 60 + 15), office),
        <String, String>{"end": endError},
      );
    });

    test("names both for minutes wholly past either end", () {
      expect(
        hoursErrorsOf(onTuesday(18 * 60), onTuesday(18 * 60 + 15), office),
        <String, String>{"start": startError, "end": endError},
      );
      expect(
        hoursErrorsOf(onTuesday(7 * 60), onTuesday(8 * 60), office),
        <String, String>{"start": startError, "end": endError},
      );
    });
  });

  test("DP1 editPolicy is the kit's policy of the settings with a day "
      "limit of maxDayCount: the history lock under lockPast, the day "
      "limit, and no overlaps unless allowsOverlaps", () {
    for (final lockPast in const <bool>[false, true]) {
      for (final lockEarlierToday in const <bool>[false, true]) {
        for (final allowsOverlaps in const <bool>[false, true]) {
          final settings = CalendarSettings(
            lockPast: lockPast,
            lockEarlierToday: lockEarlierToday,
            allowsOverlaps: allowsOverlaps,
          );
          final reason =
              "lockPast $lockPast, lockEarlierToday $lockEarlierToday, "
              "allowsOverlaps $allowsOverlaps";
          final policy = settings.editPolicy;
          expect(
            policy,
            CalendarEditPolicy<ItemPayload>.all(
              <CalendarEditPolicy<ItemPayload>>[
                if (lockPast)
                  HistoryLockPolicy<ItemPayload>(
                    lockEarlierToday: lockEarlierToday,
                  ),
                DayLimitPolicy<ItemPayload>(maxDayCount),
                if (!allowsOverlaps) const NoOverlapsPolicy<ItemPayload>(),
              ],
            ),
            reason: reason,
          );
          expect(policy.dayLimit, maxDayCount, reason: reason);
        }
      }
    }
  });

  group(
    "on the day whose clock repeats its midnight",
    skip: repeatedMidnightSkip,
    () {
      test("MD2 hoursErrorsOf reads an end at the later 00:00 at 01:00, "
          "where the first pass ends", () {
        final day = longDay!.day;
        expectRepeatedMidnight(day);
        final before = DateTime(day.year, day.month, day.day - 1);
        final start = DateTime(before.year, before.month, before.day, 0, 30);
        final end = day.add(const Duration(hours: 1));
        expect(
          hoursErrorsOf(start, end, CalendarDayHours(0, 1425)),
          <String, String>{},
        );
        expect(
          hoursErrorsOf(start, end, CalendarDayHours(60, 1440)),
          <String, String>{
            "start":
                "The start is from 01:00 to before 24:00, inside the "
                "calendar's hours.",
            "end":
                "The end is from after 01:00 to 24:00, inside the calendar's "
                "hours.",
          },
        );
      });
    },
  );

  test("MD1 the midnight tests skip exactly where the zone's DST days do "
      "not change the hour from 00:00, naming the Havana script", () {
    // In the zone the tests run in: the null branch in America/Havana and
    // the other in America/New_York.
    for (final (reason, found) in <(String?, ({DateTime day, int hour})?)>[
      (skippedMidnightSkip, shortDay),
      (repeatedMidnightSkip, longDay),
    ]) {
      expect(reason == null, found?.hour == 0, reason: "$found");
      if (reason != null) {
        expect(
          reason,
          allOf(
            contains("America/Havana"),
            contains("tool/test_calendar_in_havana.sh"),
          ),
        );
      }
    }
  });
}
