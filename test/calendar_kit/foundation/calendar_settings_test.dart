/// The kit's calendar settings: their defaults, copyWith, == and text,
/// the slot and step lengths, and the edit policy they build for any
/// payload.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// The day limit the moved tests give the policy.
const int dayLimit = 366;

/// Wednesday, April 22 2026.
final DateTime wednesday = DateTime(2026, 4, 22);

/// [hour] o'clock on [day] days after Wednesday, April 22 2026.
DateTime onDay(int day, int hour) {
  return DateTime(2026, 4, 22 + day, hour);
}

/// A stored entry [id] from [start] to [end].
CalendarEntry<String> stored(String id, DateTime start, DateTime end) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id,
    color: const Color(0xFF336699),
    payload: id,
  );
}

void main() {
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

    test("takes as slot and step lengths those of "
        "CalendarDates.slotMinuteChoices alone, the step one dividing the "
        "slot, and asserts any other, as withSlotMinutes asserts any other "
        "slot length", () {
      for (final slot in CalendarDates.slotMinuteChoices) {
        for (final snap in CalendarSettings.snapChoicesOf(slot)) {
          expect(
            CalendarSettings(slotMinutes: slot, snapMinutes: snap).snapMinutes,
            snap,
          );
        }
      }
      for (var minutes = -60; minutes <= 120; minutes++) {
        if (CalendarDates.slotMinuteChoices.contains(minutes)) {
          continue;
        }
        expect(
          () {
            CalendarSettings(slotMinutes: minutes, snapMinutes: 5);
          },
          throwsAssertionError,
          reason: "slot length $minutes",
        );
        expect(
          () {
            CalendarSettings(slotMinutes: 60, snapMinutes: minutes);
          },
          throwsAssertionError,
          reason: "step length $minutes",
        );
        expect(
          () {
            const CalendarSettings().withSlotMinutes(minutes);
          },
          throwsAssertionError,
          reason: "withSlotMinutes($minutes)",
        );
      }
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
    test("start allowed, take part in copyWith, == and hashCode, and name "
        "themselves in the text only where allowed", () {
      const settings = CalendarSettings();
      expect(settings.allowsOverlaps, isTrue);
      final refusing = settings.copyWith(allowsOverlaps: false);
      expect(refusing.allowsOverlaps, isFalse);
      expect(
        refusing
            .copyWith(hours: CalendarDayHours(8 * 60, 18 * 60))
            .allowsOverlaps,
        isFalse,
      );
      expect(refusing == settings, isFalse);
      expect(refusing == settings.copyWith(allowsOverlaps: false), isTrue);
      expect(refusing.hashCode == settings.hashCode, isFalse);
      expect(
        refusing.toString(),
        "CalendarSettings("
        "CalendarWeekdaySet(Mo, Tu, We, Th, Fr, Sa, Su; from Mo), "
        "CalendarDayHours(00:00-24:00), 30-minute slots, 15-minute steps, "
        "twelveHour, fitScreen)",
      );
      expect(settings.toString(), contains("overlaps allowed"));
    });

    test("give the edit policy: the history lock under lockPast, a day "
        "limit of dayLimit, and no overlaps unless allowsOverlaps, "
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
            final policy = settings.editPolicyFor<String>(dayLimit: dayLimit);
            expect(
              policy,
              CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
                if (lockPast)
                  HistoryLockPolicy<String>(lockEarlierToday: lockEarlierToday),
                DayLimitPolicy<String>(dayLimit),
                if (!allowsOverlaps) const NoOverlapsPolicy<String>(),
              ]),
              reason: reason,
            );
            expect(policy.allowsOverlaps, allowsOverlaps, reason: reason);
            expect(policy.dayLimit, dayLimit, reason: reason);
            expect(
              policy ==
                  settings.copyWith().editPolicyFor<String>(dayLimit: dayLimit),
              isTrue,
              reason: reason,
            );
            expect(
              policy ==
                  settings
                      .copyWith(allowsOverlaps: !allowsOverlaps)
                      .editPolicyFor<String>(dayLimit: dayLimit),
              isFalse,
              reason: reason,
            );
          }
        }
      }
    });
  });

  test("K6 CalendarSettings starts unlocked, and its two lock switches "
      "take part in copyWith and ==", () {
    const settings = CalendarSettings();
    expect(settings.lockPast, isFalse);
    expect(settings.lockEarlierToday, isFalse);
    final locked = settings.copyWith(lockPast: true, lockEarlierToday: true);
    final kept = locked.copyWith(hours: CalendarDayHours(8 * 60, 18 * 60));
    expect(kept.lockPast, isTrue);
    expect(kept.lockEarlierToday, isTrue);
    final pastOnly = settings.copyWith(lockPast: true);
    expect(pastOnly == settings, isFalse);
    expect(pastOnly.hashCode == settings.hashCode, isFalse);
    expect(locked == pastOnly, isFalse);
    expect(locked.hashCode == pastOnly.hashCode, isFalse);
  });

  group("CS1 the policy editPolicyFor builds refuses a schedule as the "
      "settings say", () {
    final moved = stored("moved", onDay(0, 10), onDay(0, 11));
    final other = stored("other", onDay(0, 14), onDay(0, 15));
    final now = CalendarNow(time: wednesday, today: wednesday);
    const locking = CalendarSettings(lockPast: true, allowsOverlaps: false);

    /// The problems of [moved] rescheduled from [start] to [end] under the
    /// policy [settings] give with [limit].
    List<CalendarScheduleProblem> problemsOf(
      CalendarSettings settings,
      int limit,
      DateTime start,
      DateTime end,
    ) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(start, end, isAllDay: false),
        rules: CalendarEditRules<String>(
          policy: settings.editPolicyFor<String>(dayLimit: limit),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: now,
        others: <CalendarEntry<String>>[moved, other],
        entry: moved,
      ).problems;
    }

    test("a move into a past day under lockPast", () {
      expect(
        problemsOf(locking, 3, onDay(-1, 10), onDay(-1, 11)),
        contains(isA<CalendarSchedulePastDay>()),
      );
      expect(
        problemsOf(
          locking.copyWith(lockPast: false),
          3,
          onDay(-1, 10),
          onDay(-1, 11),
        ),
        isNot(contains(isA<CalendarSchedulePastDay>())),
      );
    });

    test("a move onto another stored entry's time with overlaps "
        "refused", () {
      expect(
        problemsOf(locking, 3, onDay(0, 14), onDay(0, 15)),
        contains(CalendarScheduleOverlapRefused<String>(other)),
      );
      expect(
        problemsOf(
          locking.copyWith(allowsOverlaps: true),
          3,
          onDay(0, 14),
          onDay(0, 15),
        ),
        isNot(contains(isA<CalendarScheduleOverlapRefused<String>>())),
      );
    });

    test("four days under a limit of three", () {
      expect(
        problemsOf(locking, 3, onDay(0, 10), onDay(3, 11)),
        contains(isA<CalendarScheduleTooManyDays>()),
      );
      expect(
        problemsOf(locking, 4, onDay(0, 10), onDay(3, 11)),
        isNot(contains(isA<CalendarScheduleTooManyDays>())),
      );
    });
  });

  test("CS2 with no limit the policy holds no day limit, the default "
      "settings give a policy of no part, and equal settings give equal "
      "policies", () {
    const settings = CalendarSettings();
    final policy = settings.editPolicyFor<String>();
    expect(policy.dayLimit, isNull);
    expect(
      policy,
      CalendarEditPolicy<String>.all(const <CalendarEditPolicy<String>>[]),
    );
    expect(
      settings.copyWith(allowsOverlaps: false).editPolicyFor<String>(),
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        NoOverlapsPolicy<String>(),
      ]),
    );
    expect(policy, settings.copyWith().editPolicyFor<String>());
    expect(
      settings.editPolicyFor<String>(dayLimit: 3),
      isNot(settings.editPolicyFor<String>(dayLimit: 4)),
    );
  });
}
