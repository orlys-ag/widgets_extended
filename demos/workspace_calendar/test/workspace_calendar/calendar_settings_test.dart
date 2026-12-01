/// The values the calendar's settings choose: the weekdays it shows and
/// the hours it shows and schedules in.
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

  group("C4 CalendarSettings", () {
    test("starts on the whole day", () {
      const settings = CalendarSettings();
      expect(settings.hours, CalendarDayHours.allDay);
    });

    test("starts on 30-minute slots", () {
      expect(const CalendarSettings().slotMinutes, 30);
    });

    test("starts on 15-minute steps, which take part in copyWith, == and "
        "hashCode", () {
      const settings = CalendarSettings();
      expect(settings.snapMinutes, 15);
      final fine = settings.copyWith(snapMinutes: 5);
      expect(fine.snapMinutes, 5);
      expect(fine == settings, isFalse);
      expect(fine == settings.copyWith(snapMinutes: 5), isTrue);
      expect(fine.hashCode == settings.hashCode, isFalse);
    });

    test("withSlotMinutes keeps the steps where they divide the new slots, "
        "and otherwise takes the longest step dividing them not longer "
        "than the steps were", () {
      const settings = CalendarSettings();
      expect(settings.withSlotMinutes(60).snapMinutes, 15);
      expect(settings.withSlotMinutes(15).snapMinutes, 15);
      expect(settings.withSlotMinutes(20).snapMinutes, 10);
      expect(settings.withSlotMinutes(10).snapMinutes, 10);
      expect(settings.withSlotMinutes(5).snapMinutes, 5);
      expect(
        settings.copyWith(snapMinutes: 30).withSlotMinutes(60).snapMinutes,
        30,
      );
      expect(CalendarSettings.snapChoicesOf(30), <int>[5, 10, 15, 30]);
      expect(CalendarSettings.snapChoicesOf(20), <int>[5, 10, 20]);
    });

    test("copyWith replaces the hours it is given", () {
      const settings = CalendarSettings();
      final office = CalendarDayHours(8 * 60, 18 * 60);
      final copy = settings.copyWith(hours: office);
      expect(copy.hours, office);
    });

    test("compares by its hours", () {
      // Built at run time, as CalendarDayHours' own comparison test explains.
      CalendarSettings settings({int start = 0}) {
        return CalendarSettings(hours: CalendarDayHours(start, 24 * 60));
      }

      expect(settings(), settings());
      expect(settings().hashCode, settings().hashCode);
      expect(settings() == settings(start: 60), isFalse);
    });
  });

  group("C5 CalendarSettings weekdays", () {
    test("start on every weekday and take part in copyWith and ==", () {
      const settings = CalendarSettings();
      expect(settings.weekdays, CalendarWeekdaySet.all);
      final workweek = settings.copyWith(weekdays: CalendarWeekdaySet.workweek);
      expect(workweek.weekdays, CalendarWeekdaySet.workweek);
      expect(
        workweek.copyWith(hours: CalendarDayHours(8 * 60, 18 * 60)).weekdays,
        CalendarWeekdaySet.workweek,
      );
      expect(workweek == settings, isFalse);
      final again = settings.copyWith(weekdays: CalendarWeekdaySet.workweek);
      expect(workweek == again, isTrue);
      expect(workweek.hashCode == settings.hashCode, isFalse);
    });
  });

  group("C6 CalendarSettings month layout", () {
    test("starts on Fit to screen and takes part in copyWith and ==", () {
      const settings = CalendarSettings();
      expect(settings.monthLayout, CalendarMonthLayout.fitScreen);
      final all = settings.copyWith(monthLayout: CalendarMonthLayout.showAll);
      expect(all.monthLayout, CalendarMonthLayout.showAll);
      expect(
        all.copyWith(hours: CalendarDayHours(8 * 60, 18 * 60)).monthLayout,
        CalendarMonthLayout.showAll,
      );
      expect(all == settings, isFalse);
      final again = settings.copyWith(monthLayout: CalendarMonthLayout.showAll);
      expect(all == again, isTrue);
      expect(all.hashCode == settings.hashCode, isFalse);
    });
  });

  group("C8 CalendarSettings hour label format", () {
    test("starts on 12-hour and takes part in copyWith and ==", () {
      const settings = CalendarSettings();
      expect(settings.hourLabelFormat, CalendarHourLabelFormat.twelveHour);
      final twentyFour = settings.copyWith(
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      );
      expect(
        twentyFour.hourLabelFormat,
        CalendarHourLabelFormat.twentyFourHour,
      );
      expect(
        twentyFour
            .copyWith(hours: CalendarDayHours(8 * 60, 18 * 60))
            .hourLabelFormat,
        CalendarHourLabelFormat.twentyFourHour,
      );
      expect(twentyFour == settings, isFalse);
      final again = settings.copyWith(
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      );
      expect(twentyFour == again, isTrue);
      expect(twentyFour.hashCode == settings.hashCode, isFalse);
    });
  });

  group("OS3 CalendarSettings overlaps", () {
    test("start refused, take part in copyWith, == and hashCode, and leave "
        "the default's text as it is", () {
      const settings = CalendarSettings();
      expect(settings.allowsOverlaps, isFalse);
      final allowing = settings.copyWith(allowsOverlaps: true);
      expect(allowing.allowsOverlaps, isTrue);
      expect(
        allowing
            .copyWith(hours: CalendarDayHours(8 * 60, 18 * 60))
            .allowsOverlaps,
        isTrue,
      );
      expect(allowing == settings, isFalse);
      expect(allowing == settings.copyWith(allowsOverlaps: true), isTrue);
      expect(allowing.hashCode == settings.hashCode, isFalse);
      expect(
        settings.toString(),
        "CalendarSettings("
        "CalendarWeekdaySet(Mo, Tu, We, Th, Fr, Sa, Su; from Mo), "
        "CalendarDayHours(00:00-24:00), 30-minute slots, 15-minute steps, "
        "twelveHour, fitScreen)",
      );
      expect(allowing.toString(), contains("overlaps allowed"));
    });

    test("give the edit policy: the history lock under lockPast, a day "
        "limit of maxDayCount, and no overlaps unless allowsOverlaps, "
        "equal settings giving equal policies", () {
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
            expect(policy.allowsOverlaps, allowsOverlaps, reason: reason);
            expect(policy.dayLimit, maxDayCount, reason: reason);
            expect(
              policy == settings.copyWith().editPolicy,
              isTrue,
              reason: reason,
            );
            expect(
              policy ==
                  settings.copyWith(allowsOverlaps: !allowsOverlaps).editPolicy,
              isFalse,
              reason: reason,
            );
          }
        }
      }
    });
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
