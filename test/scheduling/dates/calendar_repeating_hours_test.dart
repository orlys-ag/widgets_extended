/// Repeating hours in the dates layer: an availability's stretches on the
/// dates a rule makes joined with its weekly hours, the dated exceptions
/// folded over them, under each ending and on clocks that skip or repeat
/// an hour; their checks, equality and text; the lists a read answers; and
/// the questions a build and a read ask a rule.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';

/// The stretch from [startHour] to [endHour].
CalendarDayHours stretch(int startHour, int endHour) {
  return CalendarDayHours(startHour * 60, endHour * 60);
}

/// The day number of [year], [month] and [day], a date `DateTime.utc`
/// normalizes.
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day));
}

/// The plain local date of the day numbered [day].
DateTime dateOf(int day) {
  return CalendarDates.dateOfDayNumber(day);
}

/// Mondays of every other week, the weeks from Monday.
CalendarWeeklyRecurrence everyOtherMonday() {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(const <int>[0]),
    interval: 2,
  );
}

/// Every Monday, the weeks from Monday.
CalendarWeeklyRecurrence everyMonday() {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(const <int>[0]),
  );
}

/// The entry: every other Monday from 2026-12-07, 09:00 to 13:00, under
/// [rule] where given and ending as [ending].
CalendarRepeatingHours theEntry({
  CalendarRecurrenceRule? rule,
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
  List<CalendarDayHours>? hours,
}) {
  return CalendarRepeatingHours(
    rule: rule ?? everyOtherMonday(),
    firstDate: DateTime(2026, 12, 7),
    ending: ending,
    hours: hours ?? <CalendarDayHours>[stretch(9, 13)],
  );
}

/// Every Monday from 2026-12-07, 12:00 to 15:00.
CalendarRepeatingHours everyMondayNoon() {
  return CalendarRepeatingHours(
    rule: everyMonday(),
    firstDate: DateTime(2026, 12, 7),
    hours: <CalendarDayHours>[stretch(12, 15)],
  );
}

/// Weekly hours of Mondays 14:00 to 17:00.
CalendarWeeklyHours mondayAfternoons() {
  return CalendarWeeklyHours(monday: <CalendarDayHours>[stretch(14, 17)]);
}

/// The host kind: the Mondays of every other week, the weeks counted from
/// the one holding the series' first date, overriding `firstDayFrom` alone.
final class EveryOtherMonday extends CalendarRecurrenceRule {
  const EveryOtherMonday();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    final firstMonday = first - CalendarDates.weekdayColumnOfDay(first);
    final fortnights = (from - firstMonday + 13) ~/ 14;
    return firstMonday + fortnights * 14;
  }
}

/// A kind delegating both members to [rule], counting its `firstDayFrom`
/// calls and recording the day of each `countBefore` ask.
final class Counted extends CalendarRecurrenceRule {
  Counted(this.rule);

  final CalendarRecurrenceRule rule;

  int firstDayFromCalls = 0;

  final List<int> countAsks = <int>[];

  @override
  int? firstDayFrom(int first, int day) {
    firstDayFromCalls++;
    return rule.firstDayFrom(first, day);
  }

  @override
  int countBefore(int first, int day) {
    countAsks.add(day);
    return rule.countBefore(first, day);
  }
}

/// A host kind making 2026-12-07, 2026-12-14 and 2026-12-21 and no later
/// date, overriding `firstDayFrom` alone.
final class ThreeMondays extends CalendarRecurrenceRule {
  const ThreeMondays();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    for (final made in <int>[
      dayOf(2026, 12, 7),
      dayOf(2026, 12, 14),
      dayOf(2026, 12, 21),
    ]) {
      if (made >= from) {
        return made;
      }
    }
    return null;
  }
}

/// What [Failing] throws.
final class RuleFailure implements Exception {
  const RuleFailure();
}

/// A host kind making its first date, which throws a [RuleFailure] when
/// asked of any later day.
final class Failing extends CalendarRecurrenceRule {
  const Failing();

  @override
  int? firstDayFrom(int first, int day) {
    if (day > first) {
      throw const RuleFailure();
    }
    return first;
  }
}

/// The least whole number of halvings that takes [n] + 1 to 1 or less.
int log2Ceil(int n) {
  var bits = 0;
  while ((1 << bits) < n + 1) {
    bits++;
  }
  return bits;
}

/// The first hour of a day no stretch of [hours] meets.
int freeHourOf(List<CalendarDayHours> hours) {
  for (var hour = 0; hour < 24; hour++) {
    final meets = hours.any((stretch) {
      return stretch.start < (hour + 1) * 60 && hour * 60 < stretch.end;
    });
    if (!meets) {
      return hour;
    }
  }
  fail("Every hour meets a stretch of $hours");
}

/// Checks that [availability] holds exactly [expected] on [date], a date of
/// December 2026 or January 2027 on the device's clock: through `hoursOn`,
/// `rangesOn` of the date and `holds` of each stretch and of an hour
/// outside them.
void expectHours(
  CalendarAvailability availability,
  DateTime date,
  List<CalendarDayHours> expected,
) {
  final reason = CalendarDates.isoDate(date);
  DateTime at(int minute) {
    return DateTime(date.year, date.month, date.day, 0, minute);
  }

  expect(availability.hoursOn(date), expected, reason: reason);
  expect(
    <(DateTime, DateTime)>[
      for (final range in availability.rangesOn(date)) (range.start, range.end),
    ],
    <(DateTime, DateTime)>[
      for (final stretch in expected) (at(stretch.start), at(stretch.end)),
    ],
    reason: reason,
  );
  for (final stretch in expected) {
    expect(
      availability.holds(at(stretch.start), at(stretch.end)),
      isTrue,
      reason: "$reason $stretch",
    );
  }
  final free = freeHourOf(expected);
  expect(
    availability.holds(at(free * 60), at(free * 60 + 60)),
    isFalse,
    reason: "$reason at $free:00",
  );
}

/// The dates from [first] to [last] on which [availability] holds hours.
List<DateTime> datesHolding(
  CalendarAvailability availability,
  DateTime first,
  DateTime last,
) {
  return <DateTime>[
    for (
      var day = CalendarDates.dayNumber(first);
      day <= CalendarDates.dayNumber(last);
      day++
    )
      if (availability.hoursOn(dateOf(day)).isNotEmpty) dateOf(day),
  ];
}

void main() {
  setUpAll(ensureZones);

  test("RQ1 a repeating entry's stretches join the weekly hours on each date "
      "its rule makes, and the dated exceptions fold over that union", () {
    final availability = CalendarAvailability(
      weekly: mondayAfternoons(),
      repeating: <CalendarRepeatingHours>[theEntry()],
    );
    expectHours(availability, DateTime(2026, 12, 7), <CalendarDayHours>[
      stretch(9, 13),
      stretch(14, 17),
    ]);
    expectHours(availability, DateTime(2026, 12, 14), <CalendarDayHours>[
      stretch(14, 17),
    ]);

    final joining = CalendarAvailability(
      weekly: CalendarWeeklyHours(monday: <CalendarDayHours>[stretch(9, 13)]),
      repeating: <CalendarRepeatingHours>[
        theEntry(hours: <CalendarDayHours>[stretch(12, 15)]),
      ],
    );
    expectHours(joining, DateTime(2026, 12, 7), <CalendarDayHours>[
      stretch(9, 15),
    ]);

    final excepted = CalendarAvailability(
      weekly: mondayAfternoons(),
      repeating: <CalendarRepeatingHours>[theEntry()],
      dated: <CalendarDatedHours>[
        CalendarHoliday(DateTime(2026, 12, 21)),
        CalendarTimeOff(
          DateTime(2026, 12, 7),
          hours: <CalendarDayHours>[stretch(9, 10)],
        ),
        CalendarExtraHours(DateTime(2026, 12, 14), <CalendarDayHours>[
          stretch(18, 19),
        ]),
      ],
    );
    expectHours(excepted, DateTime(2026, 12, 21), const <CalendarDayHours>[]);
    expectHours(excepted, DateTime(2026, 12, 7), <CalendarDayHours>[
      stretch(10, 13),
      stretch(14, 17),
    ]);
    expectHours(excepted, DateTime(2026, 12, 14), <CalendarDayHours>[
      stretch(14, 17),
      stretch(18, 19),
    ]);
    // Setup sanity: without the holiday the entry holds 2026-12-21.
    expect(availability.hoursOn(DateTime(2026, 12, 21)), <CalendarDayHours>[
      stretch(9, 13),
      stretch(14, 17),
    ]);
  });

  test("RQ2 two entries answer the same hours in either order", () {
    final everyOther = theEntry();
    final every = everyMondayNoon();
    final one = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[everyOther, every],
    );
    final other = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[every, everyOther],
    );
    final differing = <String>[
      for (var day = dayOf(2026, 12, 1); day <= dayOf(2027, 1, 31); day++)
        if (!_sameHours(one.hoursOn(dateOf(day)), other.hoursOn(dateOf(day))))
          CalendarDates.isoDate(dateOf(day)),
    ];
    expect(differing, isEmpty);
    expect(one.hoursOn(DateTime(2026, 12, 7)), <CalendarDayHours>[
      stretch(9, 15),
    ]);
    expect(one.hoursOn(DateTime(2026, 12, 14)), <CalendarDayHours>[
      stretch(12, 15),
    ]);
  });

  test("RQ3 an entry, of a shipped kind or a host's, holds hours on the "
      "dates its rule makes from its first date within each ending", () {
    for (final rule in <CalendarRecurrenceRule>[
      everyOtherMonday(),
      const EveryOtherMonday(),
    ]) {
      CalendarAvailability endingAs(CalendarRecurrenceEnd ending) {
        return CalendarAvailability(
          weekly: CalendarWeeklyHours(),
          repeating: <CalendarRepeatingHours>[
            theEntry(rule: rule, ending: ending),
          ],
        );
      }

      final three = endingAs(CalendarRecurrenceEnd.afterCount(3));
      expect(
        datesHolding(three, DateTime(2026, 11, 1), DateTime(2027, 1, 31)),
        <DateTime>[
          DateTime(2026, 12, 7),
          DateTime(2026, 12, 21),
          DateTime(2027, 1, 4),
        ],
        reason: "$rule",
      );
      expect(three.hoursOn(DateTime(2027, 1, 18)), isEmpty, reason: "$rule");

      final until = endingAs(
        CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 21)),
      );
      expect(
        datesHolding(until, DateTime(2026, 11, 1), DateTime(2027, 1, 31)),
        <DateTime>[DateTime(2026, 12, 7), DateTime(2026, 12, 21)],
        reason: "$rule",
      );
      expect(until.hoursOn(DateTime(2027, 1, 4)), isEmpty, reason: "$rule");

      final never = endingAs(const CalendarRecurrenceEnd.never());
      expect(never.hoursOn(DateTime(2027, 12, 20)), <CalendarDayHours>[
        stretch(9, 13),
      ], reason: "$rule");
      expect(never.hoursOn(DateTime(2027, 12, 27)), isEmpty, reason: "$rule");
      expect(never.hoursOn(DateTime(2026, 11, 23)), isEmpty, reason: "$rule");
    }
  });

  test("RQ4 an entry throws an ArgumentError naming rule for a first date "
      "its rule does not make, then ending for an ending before it; and the "
      "availability's fold over an exception the entry spans lets its "
      "rule's throw through", () {
    Matcher naming(String name) {
      return throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          name,
        ),
      );
    }

    for (final rule in <CalendarRecurrenceRule>[
      everyOtherMonday(),
      const EveryOtherMonday(),
    ]) {
      expect(() {
        CalendarRepeatingHours(
          rule: rule,
          firstDate: DateTime(2026, 12, 8),
          hours: <CalendarDayHours>[stretch(9, 13)],
        );
      }, naming("rule"));
      expect(() {
        theEntry(
          rule: rule,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 6)),
        );
      }, naming("ending"));
      expect(() {
        CalendarRepeatingHours(
          rule: rule,
          firstDate: DateTime(2026, 12, 8),
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 6)),
          hours: <CalendarDayHours>[stretch(9, 13)],
        );
      }, naming("rule"));
      // Setup sanity: the entry builds on its first date.
      expect(theEntry(rule: rule).firstDate, DateTime(2026, 12, 7));
    }

    final failing = theEntry(rule: const Failing());
    expect(() {
      CalendarAvailability(
        weekly: CalendarWeeklyHours(),
        repeating: <CalendarRepeatingHours>[failing],
        dated: <CalendarDatedHours>[CalendarTimeOff(DateTime(2026, 12, 21))],
      );
    }, throwsA(isA<RuleFailure>()));
    final before = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[failing],
      dated: <CalendarDatedHours>[CalendarTimeOff(DateTime(2026, 11, 30))],
    );
    expect(() {
      before.hoursOn(DateTime(2026, 12, 14));
    }, throwsA(isA<RuleFailure>()));
  });

  test("RQ5 on the days whose clocks skip or repeat an hour, an entry on "
      "each date's weekday answers as weekly hours on that weekday do", () {
    final cases = <({String zone, DateTime date})>[
      (zone: "America/Havana", date: DateTime.utc(2026, 3, 8)),
      (zone: "America/Santiago", date: DateTime.utc(2026, 4, 4)),
    ];
    final mismatches = <String>[];
    for (final (:zone, :date) in cases) {
      final location = tz.getLocation(zone);
      final changing = CalendarDates.dayNumber(date);
      for (var day = changing - 7; day <= changing + 7; day++) {
        final column = CalendarDates.weekdayColumnOfDay(day);
        final hours = <CalendarDayHours>[stretch(0, 2), stretch(22, 24)];
        final repeating = CalendarAvailability(
          weekly: CalendarWeeklyHours(),
          repeating: <CalendarRepeatingHours>[
            CalendarRepeatingHours(
              rule: CalendarWeeklyRecurrence(
                weekdays: CalendarWeekdaySet.of(<int>[column]),
              ),
              firstDate: dateOf(day - 14),
              hours: hours,
            ),
          ],
          zone: location,
        );
        final weekly = CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.of(<int>[column]),
            hours,
          ),
          zone: location,
        );
        final start = dayOfNumberIn(day, location);
        final next = dayOfNumberIn(day + 1, location);
        final name = "$zone ${CalendarDates.isoDate(dateOf(day))}";
        if (!_sameRanges(repeating.rangesOn(start), weekly.rangesOn(start))) {
          mismatches.add("$name rangesOn");
        }
        // Setup sanity: the weekly hours hold the date's first quarter
        // hour where its clock reads 00:00 to 02:00 there.
        if (day == changing - 7) {
          expect(weekly.rangesOn(start), isNotEmpty, reason: name);
        }
        for (
          var at = start;
          at.isBefore(next);
          at = at.add(const Duration(minutes: 15))
        ) {
          final to = at.add(const Duration(minutes: 15));
          if (repeating.holds(at, to) != weekly.holds(at, to)) {
            mismatches.add("$name holds at $at");
          }
        }
      }
    }
    expect(mismatches, isEmpty);
  });

  test("RQ6 availabilities compare and hash their repeating entries as a "
      "set, and an entry by its rule, first date, ending and stretches; "
      "both print them", () {
    CalendarAvailability holding(List<CalendarRepeatingHours> repeating) {
      return CalendarAvailability(
        weekly: mondayAfternoons(),
        repeating: repeating,
      );
    }

    final both = holding(<CalendarRepeatingHours>[
      theEntry(),
      everyMondayNoon(),
    ]);
    final reversed = holding(<CalendarRepeatingHours>[
      everyMondayNoon(),
      theEntry(),
    ]);
    expect(reversed, both);
    expect(reversed.hashCode, both.hashCode);
    for (final other in <CalendarRepeatingHours>[
      theEntry(hours: <CalendarDayHours>[stretch(9, 12)]),
      theEntry(
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0]),
          interval: 3,
        ),
      ),
      CalendarRepeatingHours(
        rule: everyOtherMonday(),
        firstDate: DateTime(2026, 12, 14),
        hours: <CalendarDayHours>[stretch(9, 13)],
      ),
      theEntry(ending: CalendarRecurrenceEnd.afterCount(3)),
    ]) {
      expect(
        holding(<CalendarRepeatingHours>[other, everyMondayNoon()]),
        isNot(both),
        reason: "$other",
      );
    }
    expect(
      CalendarAvailability(weekly: mondayAfternoons()),
      isNot(holding(<CalendarRepeatingHours>[theEntry()])),
    );

    final entry = theEntry();
    expect(
      entry.toString(),
      "CalendarRepeatingHours(${everyOtherMonday()}, from 2026-12-07, "
      "CalendarRecurrenceEnd.never(), 09:00-13:00)",
    );
    final alone = holding(<CalendarRepeatingHours>[entry]);
    expect(alone.toString(), contains("repeating: {$entry}"));
    expect(
      CalendarAvailability(weekly: mondayAfternoons()).toString(),
      "CalendarAvailability(${mondayAfternoons()}, dated: [], "
      "zone: the times' clock)",
    );

    final shaped = CalendarRepeatingHours(
      rule: everyOtherMonday(),
      firstDate: DateTime(2026, 12, 7, 15, 30),
      hours: <CalendarDayHours>[
        stretch(12, 15),
        stretch(9, 13),
        stretch(16, 17),
      ],
    );
    expect(shaped.hours, <CalendarDayHours>[stretch(9, 15), stretch(16, 17)]);
    expect(() {
      shaped.hours.add(stretch(20, 21));
    }, throwsUnsupportedError);
    expect(shaped.firstDate, DateTime(2026, 12, 7));
    expect(shaped.firstDate.isUtc, isFalse);
    expect(
      shaped,
      theEntry(hours: <CalendarDayHours>[stretch(9, 15), stretch(16, 17)]),
    );
    expect(() {
      alone.repeating.add(everyMondayNoon());
    }, throwsUnsupportedError);
    expect(
      identical(
        CalendarAvailability(weekly: mondayAfternoons()).repeating,
        const <CalendarRepeatingHours>{},
      ),
      isTrue,
    );
  });

  test("RQ7 a date at most one entry makes answers a list held since the "
      "build, the weekly hours' own where none does", () {
    final weekly = mondayAfternoons();
    final plain = CalendarAvailability(weekly: weekly);
    final one = CalendarAvailability(
      weekly: weekly,
      repeating: <CalendarRepeatingHours>[theEntry()],
    );
    final two = CalendarAvailability(
      weekly: weekly,
      repeating: <CalendarRepeatingHours>[theEntry(), everyMondayNoon()],
    );
    final notIdentical = <String>[];
    for (var day = dayOf(2026, 12, 1); day <= dayOf(2027, 1, 31); day++) {
      final date = dateOf(day);
      final name = CalendarDates.isoDate(date);
      final own = weekly.hoursOn(CalendarDates.weekdayColumnOfDay(day));
      if (!identical(plain.hoursOn(date), own)) {
        notIdentical.add("plain $name");
      }
      final makes =
          day >= dayOf(2026, 12, 7) && (day - dayOf(2026, 12, 7)) % 14 == 0;
      if (!makes) {
        if (!identical(one.hoursOn(date), own)) {
          notIdentical.add("one $name");
        }
        continue;
      }
      final first = one.hoursOn(date);
      if (!identical(one.hoursOn(date), first)) {
        notIdentical.add("one, made, $name");
      }
      expect(first, <CalendarDayHours>[stretch(9, 13), stretch(14, 17)]);
      expect(two.hoursOn(date), <CalendarDayHours>[stretch(9, 17)]);
      expect(two.hoursOn(date), <CalendarDayHours>[stretch(9, 17)]);
    }
    expect(notIdentical, isEmpty);

    final onlySecond = DateTime(2026, 12, 14);
    final read = two.hoursOn(onlySecond);
    expect(read, <CalendarDayHours>[stretch(12, 17)]);
    expect(identical(two.hoursOn(onlySecond), read), isTrue);
  });

  test("RQ8 building an entry ending after a count asks its rule's count a "
      "bounded number of times; a read of a date asks firstDayFrom at most "
      "once and no count, once per span of one offset of the clock", () {
    final counted = Counted(everyOtherMonday());
    final entry = theEntry(
      rule: counted,
      ending: CalendarRecurrenceEnd.afterCount(10000),
    );
    final first = dayOf(2026, 12, 7);
    final last = first + 14 * 9999;
    expect(counted.firstDayFromCalls, 1);
    expect(
      counted.countAsks.length,
      lessThanOrEqualTo(2 * log2Ceil(last - first) + 3),
    );
    // Setup sanity: the search asked the count.
    expect(counted.countAsks, isNotEmpty);

    final availability = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[entry],
    );
    counted.firstDayFromCalls = 0;
    counted.countAsks.clear();
    final asked = <String, int>{};
    for (final day in <int>[
      first + 14,
      first + 14 * 99,
      last,
      first + 14 * 500 + 1,
    ]) {
      final before = counted.firstDayFromCalls;
      availability.hoursOn(dateOf(day));
      asked[CalendarDates.isoDate(dateOf(day))] =
          counted.firstDayFromCalls - before;
    }
    expect(asked.values, everyElement(1));
    expect(availability.hoursOn(dateOf(last)), <CalendarDayHours>[
      stretch(9, 13),
    ]);
    var before = counted.firstDayFromCalls;
    availability.hoursOn(dateOf(first + 14));
    availability.hoursOn(dateOf(first + 14));
    expect(counted.firstDayFromCalls - before, 2);
    before = counted.firstDayFromCalls;
    expect(availability.hoursOn(dateOf(last + 14)), isEmpty);
    expect(availability.hoursOn(DateTime(2026, 11, 30)), isEmpty);
    expect(counted.firstDayFromCalls, before);
    expect(counted.countAsks, isEmpty);

    for (final ending in <CalendarRecurrenceEnd>[
      CalendarRecurrenceEnd.afterCount(1),
      const CalendarRecurrenceEnd.never(),
      CalendarRecurrenceEnd.onDate(DateTime(2027, 6, 1)),
    ]) {
      final quiet = Counted(everyOtherMonday());
      theEntry(rule: quiet, ending: ending);
      expect(quiet.countAsks, isEmpty, reason: "$ending");
    }

    // Santiago's clock goes back from 24:00 to 23:00 on 2026-04-04, so the
    // day holds two spans of one offset, each reading the date.
    final santiago = tz.getLocation("America/Santiago");
    final daily = Counted(CalendarDailyRecurrence());
    final zoned = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: daily,
          firstDate: DateTime(2026, 4, 1),
          hours: <CalendarDayHours>[stretch(9, 13)],
        ),
      ],
      zone: santiago,
    );
    daily.firstDayFromCalls = 0;
    zoned.rangesOn(dayOfNumberIn(dayOf(2026, 4, 4), santiago));
    expect(daily.firstDayFromCalls, 2);
    expect(daily.countAsks, isEmpty);
  });

  test("RQ9 a stretch to 24:00 meets the next date's from 00:00 across "
      "weekly and repeating hours", () {
    final sundayEvenings = CalendarAvailability(
      weekly: CalendarWeeklyHours(sunday: <CalendarDayHours>[stretch(22, 24)]),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: everyMonday(),
          firstDate: DateTime(2026, 12, 7),
          hours: <CalendarDayHours>[stretch(0, 2)],
        ),
      ],
    );
    final mondayNights = CalendarAvailability(
      weekly: CalendarWeeklyHours(monday: <CalendarDayHours>[stretch(0, 2)]),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[6]),
          ),
          firstDate: DateTime(2026, 12, 6),
          hours: <CalendarDayHours>[stretch(22, 24)],
        ),
      ],
    );
    for (final availability in <CalendarAvailability>[
      sundayEvenings,
      mondayNights,
    ]) {
      expect(
        availability.holds(
          DateTime(2026, 12, 13, 23),
          DateTime(2026, 12, 14, 1),
        ),
        isTrue,
        reason: "$availability",
      );
    }
  });

  test("RQ10 an entry of no stretches adds no hours, and neither a read "
      "nor the fold of a dated exception asks its rule anything", () {
    final counted = Counted(everyOtherMonday());
    final entry = theEntry(rule: counted, hours: const <CalendarDayHours>[]);
    // Setup sanity: the entry's build asked its first date.
    expect(counted.firstDayFromCalls, 1);
    counted.firstDayFromCalls = 0;
    final availability = CalendarAvailability(
      weekly: mondayAfternoons(),
      repeating: <CalendarRepeatingHours>[entry],
    );
    final plain = CalendarAvailability(weekly: mondayAfternoons());
    for (var day = dayOf(2026, 12, 1); day <= dayOf(2027, 1, 31); day++) {
      final date = dateOf(day);
      expect(
        availability.hoursOn(date),
        plain.hoursOn(date),
        reason: CalendarDates.isoDate(date),
      );
      availability.rangesOn(date);
      availability.holds(
        DateTime(date.year, date.month, date.day, 14),
        DateTime(date.year, date.month, date.day, 15),
      );
    }
    expect(counted.firstDayFromCalls, 0);

    final folded = CalendarAvailability(
      weekly: mondayAfternoons(),
      repeating: <CalendarRepeatingHours>[entry],
      dated: <CalendarDatedHours>[
        CalendarTimeOff(
          DateTime(2026, 12, 21),
          hours: <CalendarDayHours>[stretch(14, 15)],
        ),
      ],
    );
    expect(folded.hoursOn(DateTime(2026, 12, 21)), <CalendarDayHours>[
      stretch(15, 17),
    ]);
    expect(counted.firstDayFromCalls, 0);
    expect(counted.countAsks, isEmpty);
  });

  test("RQ11 an ending after a count the rule's dates do not reach before "
      "the last date a DateTime holds leaves the rule's own last date to end "
      "the entry, its search asking within that date", () {
    final lastDate = dayOf(275760, 9, 13);
    expect(lastDate, 100000000);
    final first = dayOf(2000, 2, 29);
    final lastMade = dayOf(275600, 2, 29);
    for (final (:count, :reach) in <({int count, int reach})>[
      (count: 685, reach: lastMade),
      (count: 686, reach: lastDate),
      (count: -1 >>> 1, reach: lastDate),
    ]) {
      final counted = Counted(
        CalendarYearlyRecurrence(month: 2, day: 29, interval: 400),
      );
      final entry = CalendarRepeatingHours(
        rule: counted,
        firstDate: dateOf(first),
        ending: CalendarRecurrenceEnd.afterCount(count),
        hours: <CalendarDayHours>[stretch(9, 13)],
      );
      final asks = List<int>.of(counted.countAsks);
      final reason = "after $count";
      expect(asks, contains(lastDate), reason: reason);
      expect(
        asks,
        everyElement(inInclusiveRange(first, lastDate)),
        reason: reason,
      );
      expect(
        asks.length,
        lessThanOrEqualTo(2 * log2Ceil(reach - first) + 3),
        reason: reason,
      );
      if (count == 685) {
        expect(
          asks.sublist(asks.indexOf(lastDate) + 1),
          everyElement(lessThan(lastDate)),
          reason: reason,
        );
        expect(asks.length, greaterThan(asks.indexOf(lastDate) + 1));
      } else {
        expect(asks.last, lastDate, reason: reason);
      }
      if (count == -1 >>> 1) {
        expect(asks, <int>[lastDate], reason: reason);
      }
      final availability = CalendarAvailability(
        weekly: CalendarWeeklyHours(),
        repeating: <CalendarRepeatingHours>[entry],
      );
      for (final year in const <int>[275200, 275600]) {
        expect(availability.hoursOn(DateTime(year, 2, 29)), <CalendarDayHours>[
          stretch(9, 13),
        ], reason: "$reason, $year");
      }
    }

    final three = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[
        theEntry(
          rule: const ThreeMondays(),
          ending: CalendarRecurrenceEnd.afterCount(5),
        ),
      ],
    );
    expect(
      datesHolding(three, DateTime(2026, 12, 1), DateTime(2027, 1, 31)),
      <DateTime>[
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 21),
      ],
    );
    expect(three.hoursOn(DateTime(2026, 12, 28)), isEmpty);
  });
}

/// Whether [a] and [b] hold equal stretches in order.
bool _sameHours(List<CalendarDayHours> a, List<CalendarDayHours> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) {
      return false;
    }
  }
  return true;
}

/// Whether [a] and [b] hold ranges of equal instants in order.
bool _sameRanges(
  List<({DateTime start, DateTime end})> a,
  List<({DateTime start, DateTime end})> b,
) {
  if (a.length != b.length) {
    return false;
  }
  for (var index = 0; index < a.length; index++) {
    if (!a[index].start.isAtSameMomentAs(b[index].start) ||
        !a[index].end.isAtSameMomentAs(b[index].end)) {
      return false;
    }
  }
  return true;
}
