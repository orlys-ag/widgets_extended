/// The booking window's zone: a window naming one counts its horizon's
/// days on that zone's clock, and one naming none on the clock of the
/// current time it is asked at.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';
import 'booking_doubles.dart';

/// The window rule giving [stylistA] no notice and a horizon of today
/// alone, its days counted on [zone]'s clock where it is given.
CalendarBookingWindowRule<String> todayAloneOn(tz.Location? zone) {
  return CalendarBookingWindowRule<String>(
    resources: <CalendarResource, CalendarBookingWindow>{
      stylistA: CalendarBookingWindow(horizonDays: 0, zone: zone),
    },
  );
}

/// 2026-03-10 23:30 in New York, read on Tokyo's clock, where it is
/// 2026-03-11.
CalendarNow tokyoNow() {
  final newYork = tz.getLocation("America/New_York");
  return CalendarNow(
    time: tz.TZDateTime.from(
      tz.TZDateTime(newYork, 2026, 3, 10, 23, 30),
      tz.getLocation("Asia/Tokyo"),
    ),
    today: DateTime(2026, 3, 11),
  );
}

void main() {
  setUpAll(ensureZones);

  test("ZW1 a window naming New York refuses a create its clock puts on "
      "tomorrow, which the window naming no zone admits on Tokyo's today, "
      "over a store on Tokyo given its times on its own clock", () {
    final newYork = tz.getLocation("America/New_York");
    final tokyo = tz.getLocation("Asia/Tokyo");
    final now = tokyoNow();
    final store = MemoryCalendarStore<String>(zone: tokyo);
    addTearDown(store.dispose);
    List<CalendarScheduleProblem> refusalsFrom(
      CalendarBookingWindowRule<String> rule,
      DateTime start,
    ) {
      final rules = CalendarEditRules<String>(
        policy: rule,
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      );
      return rules
          .bookingAnswerOf(
            CalendarOverlapCandidate<String>(
              start: start,
              end: start.add(const Duration(minutes: 30)),
              resources: <CalendarResource>{stylistA},
            ),
            store,
            now,
          )
          .refusals;
    }

    final beforeMidnight = tz.TZDateTime.from(
      tz.TZDateTime(newYork, 2026, 3, 10, 23, 45),
      tokyo,
    );
    final afterMidnight = tz.TZDateTime.from(
      tz.TZDateTime(newYork, 2026, 3, 11, 0, 15),
      tokyo,
    );
    final zoned = todayAloneOn(newYork);
    expect(
      <List<CalendarScheduleProblem>>[
        refusalsFrom(zoned, beforeMidnight),
        refusalsFrom(zoned, afterMidnight),
      ],
      const <List<CalendarScheduleProblem>>[
        <CalendarScheduleProblem>[],
        <CalendarScheduleProblem>[CalendarScheduleTooFar(stylistA, 0)],
      ],
    );
    final unzoned = todayAloneOn(null);
    expect(
      <List<CalendarScheduleProblem>>[
        refusalsFrom(unzoned, beforeMidnight),
        refusalsFrom(unzoned, afterMidnight),
      ],
      const <List<CalendarScheduleProblem>>[
        <CalendarScheduleProblem>[],
        <CalendarScheduleProblem>[],
      ],
    );
  });

  test("ZW2 the last start a window's horizon admits ends its last day on "
      "the window's zone, held on the clock the window counts its days "
      "on", () {
    final now = tokyoNow();
    ({int instant, String? zone}) lastStartOf(tz.Location? zone) {
      final last = todayAloneOn(zone)
          .startLimitsOf(
            CalendarStartAsk<String>(
              day: null,
              resources: <CalendarResource>{stylistA},
              now: now,
              reader: CalendarBookingReader<String>.of(
                const <CalendarEntry<String>>[],
                first: now.today,
                last: now.today,
              ),
            ),
          )!
          .notAfter!;
      return (
        instant: last.microsecondsSinceEpoch,
        zone: last is tz.TZDateTime ? last.location.name : null,
      );
    }

    const lessOne = Duration(microseconds: 1);
    expect(lastStartOf(tz.getLocation("America/New_York")), (
      instant: tz.TZDateTime(
        tz.getLocation("America/New_York"),
        2026,
        3,
        11,
      ).subtract(lessOne).microsecondsSinceEpoch,
      zone: "America/New_York",
    ));
    expect(lastStartOf(null), (
      instant: tz.TZDateTime(
        tz.getLocation("Asia/Tokyo"),
        2026,
        3,
        12,
      ).subtract(lessOne).microsecondsSinceEpoch,
      zone: "Asia/Tokyo",
    ));
  });
}
