/// Availability in the dates layer: weekly hours and dated exceptions
/// folded per date, read on the clock of the zone an availability names or
/// of the times it is read with, across the days a clock skips or repeats
/// an hour.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../dst_days.dart';
import '../zones.dart';

/// The stretch from [startHour]:[startMinute] to [endHour]:[endMinute].
CalendarDayHours stretch(
  int startHour,
  int endHour, {
  int startMinute = 0,
  int endMinute = 0,
}) {
  return CalendarDayHours(
    startHour * 60 + startMinute,
    endHour * 60 + endMinute,
  );
}

/// Each range as its two instants, in microseconds since the epoch.
List<(int, int)> instantsOf(List<({DateTime start, DateTime end})> ranges) {
  return <(int, int)>[
    for (final range in ranges)
      (range.start.microsecondsSinceEpoch, range.end.microsecondsSinceEpoch),
  ];
}

/// The range from [start] to [end] as its two instants.
(int, int) span(DateTime start, DateTime end) {
  return (start.microsecondsSinceEpoch, end.microsecondsSinceEpoch);
}

void main() {
  setUpAll(ensureZones);

  test("AV1 weekly hours of two stretches, a day off and extra hours on a "
      "weekend, read with a New York store's day starts, give each day's "
      "instants as times of New York", () {
    final newYork = tz.getLocation("America/New_York");
    final store = MemoryCalendarStore<String>(zone: newYork);
    addTearDown(store.dispose);
    final availability = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
      ),
      dated: <CalendarDatedHours>[
        CalendarTimeOff(DateTime(2026, 4, 22)),
        CalendarExtraHours(DateTime(2026, 4, 25), <CalendarDayHours>[
          stretch(10, 14),
        ]),
      ],
    );
    DateTime dayOf(int day) {
      return CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2026, 4, day)),
        zone: store.zone,
      );
    }

    DateTime at(int day, int hour) {
      return tz.TZDateTime(newYork, 2026, 4, day, hour);
    }

    final monday = availability.rangesOn(dayOf(20));
    expect(instantsOf(monday), <(int, int)>[
      span(at(20, 9), at(20, 12)),
      span(at(20, 13), at(20, 17)),
    ]);
    expect(availability.rangesOn(dayOf(22)), isEmpty);
    final saturday = availability.rangesOn(dayOf(25));
    expect(instantsOf(saturday), <(int, int)>[span(at(25, 10), at(25, 14))]);
    expect(availability.rangesOn(dayOf(26)), isEmpty);
    for (final range in <({DateTime start, DateTime end})>[
      ...monday,
      ...saturday,
    ]) {
      for (final time in <DateTime>[range.start, range.end]) {
        expect(time, isA<tz.TZDateTime>());
        expect((time as tz.TZDateTime).location, newYork);
      }
    }
  });

  test("AV2 a Los Angeles and a Paris availability give their wall hours on "
      "New York's days, before and after each clock change", () {
    final newYork = tz.getLocation("America/New_York");
    DateTime newYorkDay(int month, int day) {
      return CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2026, month, day)),
        zone: newYork,
      );
    }

    DateTime at(int month, int day, int hour) {
      return tz.TZDateTime(newYork, 2026, month, day, hour);
    }

    final hours = CalendarWeeklyHours.on(
      CalendarWeekdaySet.workweek,
      <CalendarDayHours>[stretch(9, 17)],
    );
    final losAngeles = CalendarAvailability(
      weekly: hours,
      zone: tz.getLocation("America/Los_Angeles"),
    );
    for (final (month, day) in const <(int, int)>[
      (3, 6),
      (3, 9),
      (10, 30),
      (11, 2),
    ]) {
      expect(
        instantsOf(losAngeles.rangesOn(newYorkDay(month, day))),
        <(int, int)>[span(at(month, day, 12), at(month, day, 20))],
        reason: "Los Angeles on $month-$day",
      );
    }
    final paris = CalendarAvailability(
      weekly: hours,
      zone: tz.getLocation("Europe/Paris"),
    );
    for (final (month, day, from) in const <(int, int, int)>[
      (3, 6, 3),
      (3, 30, 3),
      (3, 9, 4),
      (3, 16, 4),
      (10, 26, 4),
    ]) {
      expect(instantsOf(paris.rangesOn(newYorkDay(month, day))), <(int, int)>[
        span(at(month, day, from), at(month, day, from + 8)),
      ], reason: "Paris on $month-$day");
    }
  });

  test("AV3 a Tokyo Monday gives New York's Sunday evening and Monday "
      "morning, held across New York's midnight; and on the device's clock "
      "each range of AV2 and AV3 is held and starts a range of its day", () {
    final newYork = tz.getLocation("America/New_York");
    final tokyo = CalendarAvailability(
      weekly: CalendarWeeklyHours(monday: <CalendarDayHours>[stretch(9, 17)]),
      zone: tz.getLocation("Asia/Tokyo"),
    );
    DateTime newYorkDay(int day) {
      return CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2026, 3, day)),
        zone: newYork,
      );
    }

    final evening = tz.TZDateTime(newYork, 2026, 3, 8, 20);
    final midnight = tz.TZDateTime(newYork, 2026, 3, 9);
    final morning = tz.TZDateTime(newYork, 2026, 3, 9, 4);
    expect(instantsOf(tokyo.rangesOn(newYorkDay(8))), <(int, int)>[
      span(evening, midnight),
    ]);
    expect(instantsOf(tokyo.rangesOn(newYorkDay(9))), <(int, int)>[
      span(midnight, morning),
    ]);
    expect(tokyo.holds(evening, morning), isTrue);
    expect(
      tokyo.holds(evening.subtract(const Duration(minutes: 15)), morning),
      isFalse,
    );

    // The same instants as plain local times, on the device's clock.
    DateTime local(DateTime time) {
      return DateTime.fromMicrosecondsSinceEpoch(time.microsecondsSinceEpoch);
    }

    final workweek = CalendarWeeklyHours.on(
      CalendarWeekdaySet.workweek,
      <CalendarDayHours>[stretch(9, 17)],
    );
    final losAngeles = CalendarAvailability(
      weekly: workweek,
      zone: tz.getLocation("America/Los_Angeles"),
    );
    final paris = CalendarAvailability(
      weekly: workweek,
      zone: tz.getLocation("Europe/Paris"),
    );
    DateTime at(int month, int day, int hour) {
      return tz.TZDateTime(newYork, 2026, month, day, hour);
    }

    final ranges =
        <({CalendarAvailability availability, DateTime start, DateTime end})>[
          for (final (month, day) in const <(int, int)>[
            (3, 6),
            (3, 9),
            (10, 30),
            (11, 2),
          ])
            (
              availability: losAngeles,
              start: at(month, day, 12),
              end: at(month, day, 20),
            ),
          for (final (month, day, from) in const <(int, int, int)>[
            (3, 6, 3),
            (3, 30, 3),
            (3, 9, 4),
            (3, 16, 4),
            (10, 26, 4),
          ])
            (
              availability: paris,
              start: at(month, day, from),
              end: at(month, day, from + 8),
            ),
          (availability: tokyo, start: evening, end: morning),
        ];
    for (final (:availability, :start, :end) in ranges) {
      final from = local(start);
      final to = local(end);
      expect(from, isNot(isA<tz.TZDateTime>()));
      expect(availability.holds(from, to), isTrue, reason: "$start");
      expect(
        availability.holds(from.subtract(const Duration(minutes: 1)), to),
        isFalse,
        reason: "$start",
      );
      final ofDay = availability.rangesOn(CalendarDates.dateOnly(from));
      expect(
        ofDay.where((range) {
          return range.start == from;
        }),
        hasLength(1),
        reason: "$start",
      );
    }
  });

  test("AV4 a zone's skipped and repeated times: a stretch's bound the "
      "clock skips has no instant, and a repeated wall time is available in "
      "both passes", () {
    final havana = tz.getLocation("America/Havana");
    final santiago = tz.getLocation("America/Santiago");
    DateTime dayIn(tz.Location zone, int month, int day) {
      return CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2026, month, day)),
        zone: zone,
      );
    }

    final night = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        stretch(0, 2),
      ]),
    );
    final skipped = night.rangesOn(dayIn(havana, 3, 8));
    expect(skipped, hasLength(1));
    expect(skipped.single.start.hour, 1);
    expect(
      skipped.single.end.difference(skipped.single.start),
      const Duration(hours: 1),
    );
    final repeatedDay = dayIn(havana, 11, 1);
    final repeated = night.rangesOn(repeatedDay);
    expect(repeated, hasLength(1));
    expect(repeated.single.start, repeatedDay);
    expect(
      repeated.single.end.difference(repeated.single.start),
      const Duration(hours: 3),
    );
    expect(repeated.single.end.hour, 2);

    final halfHour = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        stretch(0, 0, endMinute: 30),
      ]),
    );
    final passes = halfHour.rangesOn(repeatedDay);
    expect(passes, hasLength(2));
    for (final pass in passes) {
      expect(pass.end.difference(pass.start), const Duration(minutes: 30));
    }
    expect(passes.first.start, repeatedDay);
    expect(
      passes.last.start.microsecondsSinceEpoch,
      CalendarDates.clockGoesBackOn(repeatedDay)!.microsecondsSinceEpoch,
    );

    final lastHours = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        stretch(22, 24),
      ]),
    );
    final santiagoDay = lastHours.rangesOn(dayIn(santiago, 4, 4));
    expect(santiagoDay, hasLength(1));
    expect(
      santiagoDay.single.end.difference(santiagoDay.single.start),
      const Duration(hours: 3),
    );
  });

  test("AV5 weekly hours and dated exceptions: stretches sort and join, the "
      "two forms agree, each exception kind changes its date, a date's "
      "exceptions fold in order, and each value compares by its fields", () {
    final weekly = CalendarWeeklyHours(
      monday: <CalendarDayHours>[
        stretch(13, 15),
        stretch(9, 11),
        stretch(10, 12),
        stretch(12, 13),
        stretch(16, 17),
      ],
    );
    expect(weekly.hoursOn(0), <CalendarDayHours>[
      stretch(9, 15),
      stretch(16, 17),
    ]);
    expect(weekly.hoursOn(1), isEmpty);
    expect(() {
      weekly.hoursOn(0).add(stretch(20, 21));
    }, throwsUnsupportedError);
    expect(
      () {
        weekly.hoursOn(7);
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "column",
        ),
      ),
    );
    expect(() {
      weekly.hoursOn(-1);
    }, throwsArgumentError);

    final day = <CalendarDayHours>[stretch(9, 17)];
    final named = CalendarWeeklyHours(
      monday: day,
      tuesday: day,
      wednesday: day,
      thursday: day,
      friday: day,
    );
    final on = CalendarWeeklyHours.on(CalendarWeekdaySet.workweek, day);
    expect(on, named);
    expect(on.hashCode, named.hashCode);
    expect(on, isNot(CalendarWeeklyHours(monday: day)));
    expect(on.toString(), contains("Mo 09:00"));

    final weekday = CalendarWeeklyHours.on(
      CalendarWeekdaySet.all,
      <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
    );
    final tuesday = DateTime(2026, 4, 21);
    CalendarAvailability withDated(List<CalendarDatedHours> dated) {
      return CalendarAvailability(weekly: weekday, dated: dated);
    }

    expect(
      withDated(<CalendarDatedHours>[
        CalendarTimeOff(
          tuesday,
          hours: <CalendarDayHours>[stretch(10, 11), stretch(14, 18)],
        ),
      ]).hoursOn(tuesday),
      <CalendarDayHours>[stretch(9, 10), stretch(11, 12), stretch(13, 14)],
    );
    expect(
      withDated(<CalendarDatedHours>[
        CalendarTimeOff(tuesday),
      ]).hoursOn(tuesday),
      isEmpty,
    );
    expect(
      withDated(<CalendarDatedHours>[
        CalendarHoliday(tuesday),
      ]).hoursOn(tuesday),
      isEmpty,
    );
    final extra = CalendarExtraHours(tuesday, <CalendarDayHours>[
      stretch(12, 13),
      stretch(18, 19),
    ]);
    final cut = CalendarTimeOff(
      tuesday,
      hours: <CalendarDayHours>[stretch(11, 14)],
    );
    expect(
      withDated(<CalendarDatedHours>[extra]).hoursOn(tuesday),
      <CalendarDayHours>[stretch(9, 17), stretch(18, 19)],
    );
    expect(
      withDated(<CalendarDatedHours>[extra, cut]).hoursOn(tuesday),
      <CalendarDayHours>[stretch(9, 11), stretch(14, 17), stretch(18, 19)],
    );
    expect(
      withDated(<CalendarDatedHours>[cut, extra]).hoursOn(tuesday),
      <CalendarDayHours>[
        stretch(9, 11),
        stretch(12, 13),
        stretch(14, 17),
        stretch(18, 19),
      ],
    );
    // Another date keeps its weekday's hours.
    expect(
      withDated(<CalendarDatedHours>[
        CalendarHoliday(tuesday),
      ]).hoursOn(DateTime(2026, 4, 28)),
      <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
    );

    final asked = <List<CalendarDayHours>>[];
    final host = withDated(<CalendarDatedHours>[
      CalendarHoliday(tuesday),
      ShortDay(tuesday, asked),
      ShortDay(DateTime(2026, 4, 22), asked),
    ]);
    expect(asked, <List<CalendarDayHours>>[
      <CalendarDayHours>[],
      <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
    ]);
    expect(host.hoursOn(DateTime(2026, 4, 22)), <CalendarDayHours>[
      stretch(9, 12),
    ]);

    // An exception compares by its kind, its date's day number and its own
    // fields.
    final tuesdayNoon = DateTime(2026, 4, 21, 12);
    expect(CalendarHoliday(tuesday), CalendarHoliday(tuesdayNoon));
    expect(
      CalendarHoliday(tuesday).hashCode,
      CalendarHoliday(tuesdayNoon).hashCode,
    );
    expect(CalendarHoliday(tuesday), isNot(CalendarTimeOff(tuesday)));
    expect(
      CalendarHoliday(tuesday),
      isNot(CalendarHoliday(DateTime(2026, 4, 22))),
    );
    expect(
      CalendarTimeOff(tuesday, hours: <CalendarDayHours>[stretch(9, 10)]),
      CalendarTimeOff(tuesdayNoon, hours: <CalendarDayHours>[stretch(9, 10)]),
    );
    expect(
      CalendarTimeOff(tuesday, hours: <CalendarDayHours>[stretch(9, 10)]),
      isNot(CalendarTimeOff(tuesday)),
    );
    expect(
      CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 10)]),
      CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 10)]),
    );
    expect(
      CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 10)]).hashCode,
      CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 10)]).hashCode,
    );
    expect(
      CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 10)]),
      isNot(CalendarExtraHours(tuesday, <CalendarDayHours>[stretch(9, 11)])),
    );

    // An availability compares by its weekly hours, its exceptions in order
    // and its zone.
    final paris = tz.getLocation("Europe/Paris");
    final one = CalendarAvailability(
      weekly: weekday,
      dated: <CalendarDatedHours>[extra, cut],
      zone: paris,
    );
    final same = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        stretch(13, 17),
        stretch(9, 12),
      ]),
      dated: <CalendarDatedHours>[extra, cut],
      zone: tz.getLocation("Europe/Paris"),
    );
    expect(one, same);
    expect(one.hashCode, same.hashCode);
    expect(
      one,
      isNot(
        CalendarAvailability(
          weekly: weekday,
          dated: <CalendarDatedHours>[cut, extra],
          zone: paris,
        ),
      ),
    );
    expect(
      one,
      isNot(
        CalendarAvailability(
          weekly: weekday,
          dated: <CalendarDatedHours>[extra, cut],
        ),
      ),
    );
    expect(
      one,
      isNot(
        CalendarAvailability(
          weekly: named,
          dated: <CalendarDatedHours>[extra, cut],
          zone: paris,
        ),
      ),
    );
    final given = <CalendarDatedHours>[extra];
    final copied = CalendarAvailability(weekly: weekday, dated: given);
    given.add(cut);
    expect(copied.dated, <CalendarDatedHours>[extra]);
    expect(() {
      copied.dated.add(cut);
    }, throwsUnsupportedError);
    expect(one.toString(), contains("Europe/Paris"));
  });

  test("AV6 holds: across a day's midnight where its stretches meet, not "
      "across a break, an end not after the start refused, and on the clock "
      "of the times or of the zone named", () {
    final newYork = tz.getLocation("America/New_York");
    final tokyo = tz.getLocation("Asia/Tokyo");
    final weekly = CalendarWeeklyHours(
      monday: <CalendarDayHours>[stretch(20, 24)],
      tuesday: <CalendarDayHours>[stretch(0, 4), stretch(5, 6)],
    );
    final zoneless = CalendarAvailability(weekly: weekly);
    DateTime at(tz.Location zone, int day, int hour) {
      return tz.TZDateTime(zone, 2026, 4, day, hour);
    }

    expect(zoneless.holds(at(newYork, 20, 20), at(newYork, 21, 4)), isTrue);
    expect(zoneless.holds(at(newYork, 20, 22), at(newYork, 21, 2)), isTrue);
    expect(zoneless.holds(at(newYork, 20, 20), at(newYork, 21, 6)), isFalse);
    expect(zoneless.holds(at(newYork, 21, 3), at(newYork, 21, 5)), isFalse);
    expect(zoneless.holds(at(newYork, 21, 5), at(newYork, 21, 6)), isTrue);
    expect(zoneless.holds(at(newYork, 20, 19), at(newYork, 20, 21)), isFalse);
    for (final end in <DateTime>[at(newYork, 20, 20), at(newYork, 20, 19)]) {
      expect(
        () {
          zoneless.holds(at(newYork, 20, 20), end);
        },
        throwsA(
          isA<ArgumentError>().having(
            (error) {
              return error.name;
            },
            "name",
            "end",
          ),
        ),
      );
    }

    // A zone-less availability reads the clock of the times it is given:
    // Monday 20:00 in Tokyo is its own Monday 20:00.
    expect(zoneless.holds(at(tokyo, 20, 20), at(tokyo, 21, 4)), isTrue);
    // A zone-named one reads its zone's: Tokyo's Monday 20:00 is New York's
    // Monday 07:00, outside New York's hours.
    final inNewYork = CalendarAvailability(weekly: weekly, zone: newYork);
    expect(inNewYork.holds(at(tokyo, 20, 20), at(tokyo, 20, 21)), isFalse);
    expect(inNewYork.holds(at(tokyo, 21, 9), at(tokyo, 21, 13)), isTrue);
    expect(
      inNewYork.holds(
        DateTime.fromMicrosecondsSinceEpoch(
          at(newYork, 20, 20).microsecondsSinceEpoch,
        ),
        DateTime.fromMicrosecondsSinceEpoch(
          at(newYork, 21, 4).microsecondsSinceEpoch,
        ),
      ),
      isTrue,
    );
  });

  group("AV7 on the device's clock, a whole-day availability's range", () {
    final allDay = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        CalendarDayHours.allDay,
      ]),
    );

    test(
      "on the 23-hour day lasts 23 hours",
      skip: dstSkipReason(
        "23-hour day",
        shortDay?.day,
        shortDay?.hour,
        shortDay?.hour ?? -1,
      ),
      () {
        final ranges = allDay.rangesOn(shortDayStart);
        expect(ranges, hasLength(1));
        expect(ranges.single.start, shortDayStart);
        expect(
          ranges.single.end.difference(ranges.single.start),
          const Duration(hours: 23),
        );
      },
    );

    test(
      "on the 25-hour day lasts 25 hours",
      skip: dstSkipReason(
        "25-hour day",
        longDay?.day,
        longDay?.hour,
        longDay?.hour ?? -1,
      ),
      () {
        final ranges = allDay.rangesOn(longDayStart);
        expect(ranges, hasLength(1));
        expect(ranges.single.start, longDayStart);
        expect(
          ranges.single.end.difference(ranges.single.start),
          const Duration(hours: 25),
        );
      },
    );
  });

  test("AV8 time off and extra hours copy the stretches they are given, "
      "which a change to the given list leaves as they were", () {
    final date = DateTime(2026, 4, 22);
    final offGiven = <CalendarDayHours>[stretch(9, 10)];
    final extraGiven = <CalendarDayHours>[stretch(18, 19)];
    final off = CalendarTimeOff(date, hours: offGiven);
    final extra = CalendarExtraHours(date, extraGiven);
    final offText = off.toString();
    final extraText = extra.toString();
    final offHash = off.hashCode;
    final extraHash = extra.hashCode;
    offGiven.add(stretch(11, 12));
    extraGiven.add(stretch(20, 21));

    expect(off.hours, <CalendarDayHours>[stretch(9, 10)]);
    expect(extra.hours, <CalendarDayHours>[stretch(18, 19)]);
    expect(
      off,
      CalendarTimeOff(date, hours: <CalendarDayHours>[stretch(9, 10)]),
    );
    expect(
      extra,
      CalendarExtraHours(date, <CalendarDayHours>[stretch(18, 19)]),
    );
    expect(off.hashCode, offHash);
    expect(extra.hashCode, extraHash);
    expect(off.toString(), offText);
    expect(extra.toString(), extraText);
    expect(() {
      off.hours!.add(stretch(13, 14));
    }, throwsUnsupportedError);
    expect(() {
      extra.hours.add(stretch(13, 14));
    }, throwsUnsupportedError);
  });

  test("AV9 a plain UTC time names no clock: an availability naming no zone "
      "refuses it as a start or a day, naming it, and one naming a zone "
      "reads its instants on that zone's clock", () {
    final newYork = tz.getLocation("America/New_York");
    final weekly = CalendarWeeklyHours(
      monday: <CalendarDayHours>[stretch(9, 17)],
    );
    final zoneless = CalendarAvailability(weekly: weekly);
    final zoned = CalendarAvailability(weekly: weekly, zone: newYork);
    Matcher refusing(String name) {
      return throwsA(
        isArgumentError.having(
          (error) {
            return error.name;
          },
          "name",
          name,
        ),
      );
    }

    // Monday 2026-04-20 at 14:00 and 15:00 UTC, 10:00 and 11:00 in New
    // York; 09:00 and 10:00 UTC are 05:00 and 06:00 there.
    expect(() {
      zoneless.holds(
        DateTime.utc(2026, 4, 20, 14),
        DateTime.utc(2026, 4, 20, 15),
      );
    }, refusing("start"));
    expect(() {
      zoneless.rangesOn(DateTime.utc(2026, 4, 20));
    }, refusing("day"));
    expect(() {
      zoned.rangesOn(DateTime.utc(2026, 4, 20));
    }, refusing("day"));
    expect(
      zoned.holds(DateTime.utc(2026, 4, 20, 14), DateTime.utc(2026, 4, 20, 15)),
      isTrue,
    );
    expect(
      zoned.holds(DateTime.utc(2026, 4, 20, 9), DateTime.utc(2026, 4, 20, 10)),
      isFalse,
    );
  });
}

/// A host's exception kind: the date's stretches cut at 13:00, recording
/// the stretches it is given in [asked].
final class ShortDay extends CalendarDatedHours {
  const ShortDay(super.date, this.asked);

  final List<List<CalendarDayHours>> asked;

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    asked.add(hours);
    return <CalendarDayHours>[
      for (final stretch in hours)
        if (stretch.start < 13 * 60)
          CalendarDayHours(
            stretch.start,
            stretch.end < 13 * 60 ? stretch.end : 13 * 60,
          ),
    ];
  }
}
