/// The check of a series write in the in-memory store: each occurrence it
/// writes through a horizon from the later of today and the first written,
/// against the rules over the store as the write leaves it, with the
/// occurrences it refuses named and its warnings answered.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';

const Color blue = Color(0xFF2050A0);

/// Mondays, weeks starting on Monday.
final CalendarWeeklyRecurrence mondays = CalendarWeeklyRecurrence(
  weekdays: CalendarWeekdaySet.of(const <int>[0]),
);

/// Each occurrence [refusal] names, as its original date and the types of
/// the problems refusing it.
List<String> refusedOf(CalendarSeriesRefusedException refusal) {
  return <String>[
    for (final check in refusal.refused)
      "${CalendarDates.isoDate(check.key.date)} "
          "${check.problems.map((problem) {
            return problem.runtimeType;
          }).join(", ")}",
  ];
}

/// A matcher of a [CalendarSeriesRefusedException] naming [refused], as
/// [refusedOf] writes them.
Matcher refusing(Object refused) {
  return throwsA(
    isA<CalendarSeriesRefusedException>().having(refusedOf, "refused", refused),
  );
}

/// The Mondays from [first] through [last], each written as its date and
/// [problem].
List<String> mondaysWith(DateTime first, DateTime last, String problem) {
  return <String>[
    for (
      var day = CalendarDates.dayNumber(first);
      day <= CalendarDates.dayNumber(last);
      day += 7
    )
      "${CalendarDates.isoDate(CalendarDates.dateOfDayNumber(day))} $problem",
  ];
}

/// A rule of the test's own admitting a create only up to [last]'s civil
/// day on [last]'s clock: it refuses with [CalendarScheduleRefused] a
/// create starting on a later day of that clock, its range being the
/// candidate's own times over no resource, and its start limits answer,
/// for a create asked of no day, [last] as `notAfter`, an instant of that
/// last admitted day.
final class LastDay extends CalendarBookingRule<String> {
  const LastDay(this.last);

  /// An instant of the last admitted day, on the clock the rule counts its
  /// days on.
  final tz.TZDateTime last;

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
      resources: const <CalendarResource>{},
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    final start = tz.TZDateTime.from(ask.candidate.start, last.location);
    if (ask.candidate.entry != null ||
        CalendarDates.dayNumber(start) <= CalendarDates.dayNumber(last)) {
      return CalendarBookingAnswer.admitted;
    }
    return const CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
    );
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    if (ask.day != null || ask.entry != null) {
      return null;
    }
    return CalendarStartLimits(notAfter: last);
  }
}

void main() {
  setUpAll(ensureZones);

  late tz.Location newYork;
  setUp(() {
    newYork = tz.getLocation("America/New_York");
  });

  /// [hour]:[minute] on [year]-[month]-[day] in New York.
  DateTime ny(int year, int month, int day, [int hour = 0, int minute = 0]) {
    return tz.TZDateTime(newYork, year, month, day, hour, minute);
  }

  /// A series [id] on Mondays from 2026-12-07 at [hour]:[minute] for
  /// [minutes], booked on [resource], of [rule] and [ending].
  CalendarSeries<String> weekly({
    String id = "standup",
    int hour = 9,
    int minute = 0,
    int minutes = 60,
    DateTime? first,
    CalendarResource? resource,
    CalendarRecurrenceRule? rule,
    CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
  }) {
    final start = first ?? tz.TZDateTime(newYork, 2026, 12, 7, hour, minute);
    return CalendarSeries<String>(
      id: id,
      start: start,
      end: start.add(Duration(minutes: minutes)),
      rule: rule ?? mondays,
      ending: ending,
      zone: newYork,
      title: id,
      color: blue,
      payload: id,
      resources: <CalendarResource>{resource ?? stylistA},
    );
  }

  /// A plain entry [id] from [start] for an hour on [resource].
  CalendarEntry<String> plain(
    String id,
    DateTime start, {
    CalendarResource? resource,
  }) {
    return CalendarEntry<String>(
      id: id,
      start: start,
      end: start.add(const Duration(hours: 1)),
      title: id,
      color: blue,
      payload: id,
      resources: <CalendarResource>{resource ?? stylistA},
    );
  }

  /// The rules of [policy] in all-day hours on a slot of 15 minutes, at
  /// 2026-12-06 12:00 New York.
  CalendarSeriesRules<String> rulesOf(
    CalendarEditPolicy<String> policy, {
    int horizonDays = CalendarSeriesRules.defaultHorizonDays,
  }) {
    return CalendarSeriesRules<String>(
      editRules: CalendarEditRules<String>(
        policy: policy,
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      ),
      now: CalendarNow(time: ny(2026, 12, 6, 12), today: DateTime(2026, 12, 6)),
      horizonDays: horizonDays,
    );
  }

  /// A New York store holding [entries] and [series].
  MemoryCalendarStore<String> storeOf({
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
    List<CalendarSeries<String>> series = const <CalendarSeries<String>>[],
  }) {
    return MemoryCalendarStore<String>(
      zone: newYork,
      entries: entries,
      series: series,
    );
  }

  const resourceOverlaps = NoResourceOverlapsPolicy<String, Stylist>();

  test("SK1 a series is refused for the one occurrence its horizon reaches "
      "that meets an entry on its resource, changing nothing; it is stored "
      "on another resource or under a horizon that stops before "
      "it", () async {
    final conflict = plain("cut", ny(2027, 6, 28, 9, 30));
    final store = storeOf(entries: <CalendarEntry<String>>[conflict]);
    var notified = 0;
    store.addListener(() {
      notified++;
    });
    await expectLater(
      store.createSeries(weekly(), rulesOf(resourceOverlaps)),
      refusing(<String>["2027-06-28 CalendarScheduleOverlapRefused<String>"]),
    );
    expect(store.series, isEmpty);
    expect(store.entries, <CalendarEntry<String>>[conflict]);
    expect(notified, 0);

    final onB = await store.createSeries(
      weekly(resource: stylistB),
      rulesOf(resourceOverlaps),
    );
    expect(onB.series.single.id, "standup");
    expect(notified, 1);

    final shortly = storeOf(entries: <CalendarEntry<String>>[conflict]);
    await shortly.createSeries(
      weekly(),
      rulesOf(resourceOverlaps, horizonDays: 90),
    );
    expect(shortly.storedSeries("standup"), isNotNull);

    final last = storeOf(
      entries: <CalendarEntry<String>>[plain("cut", ny(2027, 12, 6, 9, 30))],
    );
    await expectLater(
      last.createSeries(weekly(), rulesOf(resourceOverlaps)),
      refusing(<String>["2027-12-06 CalendarScheduleOverlapRefused<String>"]),
    );
    final past = storeOf(
      entries: <CalendarEntry<String>>[plain("cut", ny(2027, 12, 13, 9, 30))],
    );
    await past.createSeries(weekly(), rulesOf(resourceOverlaps));
    expect(past.storedSeries("standup"), isNotNull);
  });

  test("SK2 a series its resource's availability leaves is refused naming "
      "each occurrence of its horizon", () async {
    final store = storeOf();
    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.workweek,
              <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
            ),
            zone: newYork,
          ),
        },
      ),
    );
    final expected = mondaysWith(
      DateTime(2026, 12, 7),
      DateTime(2027, 12, 6),
      "CalendarScheduleUnavailable",
    );
    expect(expected, hasLength(53));
    await expectLater(
      store.createSeries(weekly(hour: 16, minute: 30), rules),
      refusing(expected),
    );
  });

  test("SK3 a series past its resource's booking window is refused naming "
      "each occurrence of its horizon past the window, and one ending "
      "within it is stored", () async {
    final rules = rulesOf(
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          stylistA: CalendarBookingWindow(horizonDays: 30),
        },
      ),
    );
    await expectLater(
      storeOf().createSeries(weekly(), rules),
      refusing(
        mondaysWith(
          DateTime(2027, 1, 11),
          DateTime(2027, 12, 6),
          "CalendarScheduleTooFar",
        ),
      ),
    );
    final store = storeOf();
    await store.createSeries(
      weekly(ending: CalendarRecurrenceEnd.afterCount(4)),
      rules,
    );
    expect(store.storedSeries("standup"), isNotNull);
  });

  test("SK4 a series meeting a held series' occurrences, or its own, is "
      "refused; a rule's warnings come with the write", () async {
    final held = storeOf(series: <CalendarSeries<String>>[weekly()]);
    await expectLater(
      held.createSeries(
        weekly(id: "retro", hour: 9, minute: 30),
        rulesOf(resourceOverlaps),
      ),
      refusing(
        mondaysWith(
          DateTime(2026, 12, 7),
          DateTime(2027, 12, 6),
          "CalendarScheduleOverlapRefused<String>",
        ),
      ),
    );
    final daily = storeOf();
    await expectLater(
      daily.createSeries(
        weekly(minutes: 25 * 60, rule: CalendarDailyRecurrence()),
        rulesOf(resourceOverlaps, horizonDays: 3),
      ),
      refusing(<String>[
        "2026-12-07 CalendarScheduleOverlapRefused<String>",
        "2026-12-08 CalendarScheduleOverlapRefused<String>, "
            "CalendarScheduleOverlapRefused<String>",
        "2026-12-09 CalendarScheduleOverlapRefused<String>, "
            "CalendarScheduleOverlapRefused<String>",
      ]),
    );
    final warned = storeOf();
    final write = await warned.createSeries(
      weekly(),
      rulesOf(WarnsAtNine(), horizonDays: 14),
    );
    expect(
      <String>[
        for (final check in write.warnings)
          "${CalendarDates.isoDate(check.key.date)} ${check.warnings.single}",
      ],
      <String>["2026-12-07 Overtime", "2026-12-14 Overtime"],
    );
    expect(warned.storedSeries("standup"), isNotNull);
  });

  test("SK5 a series from a past day is refused naming its first "
      "occurrence alone", () async {
    await expectLater(
      storeOf().createSeries(
        weekly(first: ny(2026, 11, 30, 9)),
        rulesOf(const HistoryLockPolicy<String>()),
      ),
      refusing(<String>["2026-11-30 CalendarSchedulePastDay"]),
    );
  });

  test("SK6 past a horizon shorter than the booking window, the first "
      "occurrence past the window is still asked", () async {
    await expectLater(
      storeOf().createSeries(
        weekly(),
        rulesOf(
          CalendarBookingWindowRule<String>(
            resources: <CalendarResource, CalendarBookingWindow>{
              stylistA: CalendarBookingWindow(horizonDays: 120),
            },
          ),
          horizonDays: 90,
        ),
      ),
      refusing(<String>["2027-04-12 CalendarScheduleTooFar"]),
    );
  });

  test("SK7 no occurrence meets itself: a series sharing time with nothing "
      "is stored under a capacity of one and under no overlaps, and so are "
      "an all-scoped day move and a this-and-following edit of it", () async {
    for (final policy in <CalendarEditPolicy<String>>[
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        resourceOverlaps,
        CalendarCapacityRule<String, Stylist>(capacity: 1),
      ]),
      const NoOverlapsPolicy<String>(),
    ]) {
      final rules = rulesOf(policy);
      final store = storeOf();
      await store.createSeries(weekly(), rules);
      final monday = store.storedEntry("standup@2026-12-14")!;
      await store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: monday.copyWith(
            start: ny(2026, 12, 15, 9),
            end: ny(2026, 12, 15, 10),
          ),
          scope: CalendarEditScope.all,
        ),
        rules,
      );
      expect(
        store.storedSeries("standup")!.firstDate,
        DateTime(2026, 12, 8),
        reason: "$policy",
      );
      final tuesday = store.storedEntry("standup@2027-01-12")!;
      await store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: tuesday.copyWith(
            start: ny(2027, 1, 12, 9, 30),
            end: ny(2027, 1, 12, 10, 30),
          ),
          scope: CalendarEditScope.thisAndFollowing,
        ),
        rules,
      );
      expect(
        store.storedSeries("series-1")!.firstDate,
        DateTime(2027, 1, 12),
        reason: "$policy",
      );
    }
  });

  test("SK8 a rule whose range reaches past a day reads a held series' "
      "occurrences there, and a check no rule reads expands no held "
      "series", () async {
    final buffered = storeOf(series: <CalendarSeries<String>>[weekly()]);
    final wednesdays = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[2]),
    );
    await expectLater(
      buffered.createSeries(
        weekly(id: "lunch", first: ny(2026, 12, 9, 12), rule: wednesdays),
        rulesOf(
          CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            const UnrestrictedEditPolicy<String>(),
            CalendarBufferRule<String, Stylist>(
              buffer: const Duration(hours: 60),
            ),
          ]),
          horizonDays: 21,
        ),
      ),
      refusing(<String>[
        "2026-12-09 CalendarScheduleBufferRefused<String>",
        "2026-12-16 CalendarScheduleBufferRefused<String>",
        "2026-12-23 CalendarScheduleBufferRefused<String>",
      ]),
    );

    final unrestricted = rulesOf(const UnrestrictedEditPolicy<String>());
    final empty = storeOf();
    final before = debugOccurrenceBuildCount;
    await empty.createSeries(weekly(id: "lunch"), unrestricted);
    final alone = debugOccurrenceBuildCount - before;
    final holding = storeOf(series: <CalendarSeries<String>>[weekly()]);
    final beside = debugOccurrenceBuildCount;
    await holding.createSeries(weekly(id: "lunch"), unrestricted);
    expect(debugOccurrenceBuildCount - beside, alone);
    // Setup sanity: the write expands its own series over its horizon.
    expect(alone, greaterThan(50));
  });

  test("SK9 an occurrence outside the horizon is asked only what reads no "
      "day: a first written before today meets no entry of its day, nor "
      "does the first past a booking window that ends past the "
      "horizon", () async {
    final pastFirst = storeOf(
      entries: <CalendarEntry<String>>[plain("cut", ny(2026, 11, 30, 9, 30))],
    );
    await expectLater(
      pastFirst.createSeries(
        weekly(first: ny(2026, 11, 30, 9)),
        rulesOf(
          CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            const HistoryLockPolicy<String>(),
            resourceOverlaps,
          ]),
        ),
      ),
      refusing(<String>["2026-11-30 CalendarSchedulePastDay"]),
    );
    final pastWindow = storeOf(
      entries: <CalendarEntry<String>>[plain("cut", ny(2027, 4, 12, 9, 30))],
    );
    await expectLater(
      pastWindow.createSeries(
        weekly(),
        rulesOf(
          CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            resourceOverlaps,
            CalendarBookingWindowRule<String>(
              resources: <CalendarResource, CalendarBookingWindow>{
                stylistA: CalendarBookingWindow(horizonDays: 120),
              },
            ),
          ]),
          horizonDays: 90,
        ),
      ),
      refusing(<String>["2027-04-12 CalendarScheduleTooFar"]),
    );
    // Setup sanity: inside the horizon the same entry is met.
    final inside = storeOf(
      entries: <CalendarEntry<String>>[plain("cut", ny(2027, 1, 4, 9, 30))],
    );
    await expectLater(
      inside.createSeries(weekly(), rulesOf(resourceOverlaps, horizonDays: 90)),
      refusing(<String>["2027-01-04 CalendarScheduleOverlapRefused<String>"]),
    );
  });

  test("SK10 a rule reading every entry refuses a series' occurrence over an "
      "entry on another resource, and admits one over none", () async {
    final store = storeOf(
      entries: <CalendarEntry<String>>[
        plain("room", ny(2026, 12, 7, 9, 30), resource: const Room("b")),
      ],
    );
    final rule = EveryEntryRule();
    await expectLater(
      store.createSeries(weekly(), rulesOf(rule, horizonDays: 7)),
      refusing(<String>["2026-12-07 CalendarScheduleRefused"]),
    );
    expect(rule.visited, contains("room"));
    await store.createSeries(
      weekly(first: ny(2026, 12, 14, 9)),
      rulesOf(EveryEntryRule(), horizonDays: 7),
    );
  });

  test("SK11 past the horizon the first occurrence asked is the first past "
      "the booking rules' last start, each rule's bound read by its civil "
      "day on its own clock before the earliest is taken", () async {
    final tokyo = tz.getLocation("Asia/Tokyo");
    final lastDay = LastDay(tz.TZDateTime(newYork, 2027, 4, 12));
    final rules = rulesOf(lastDay, horizonDays: 90);
    // Setup sanity: the rule admits its last day's occurrence and refuses
    // the next.
    List<CalendarScheduleProblem> refusalsAt(DateTime start) {
      return rules.editRules
          .bookingAnswerOf(
            CalendarOverlapCandidate<String>(
              start: start,
              end: start.add(const Duration(hours: 1)),
              resources: <CalendarResource>{stylistA},
            ),
            storeOf(),
            rules.now,
          )
          .refusals;
    }

    expect(refusalsAt(ny(2027, 4, 12, 9)), isEmpty);
    expect(refusalsAt(ny(2027, 4, 19, 9)), const <CalendarScheduleProblem>[
      CalendarScheduleRefused(),
    ]);
    await expectLater(
      storeOf().createSeries(weekly(), rules),
      refusing(<String>["2027-04-19 CalendarScheduleRefused"]),
    );

    // Two rules on different clocks: New York's from 2027-04-12 00:00
    // there, 04:00Z, and Tokyo's from 2027-04-12 23:00 there, 14:00Z, a
    // later instant on an earlier day's end, Tokyo's 2027-04-13 00:00,
    // 15:00Z. Read by its day, Tokyo's bound is the earlier, so the first
    // occurrence asked past it is 2027-04-12 12:00 New York, 16:00Z, which
    // Tokyo's clock reads as 2027-04-13.
    final tokyoDay = LastDay(tz.TZDateTime(tokyo, 2027, 4, 12, 23));
    expect(tz.TZDateTime.from(ny(2027, 4, 12, 12), tokyo).day, 13);
    await expectLater(
      storeOf().createSeries(
        weekly(hour: 12),
        rulesOf(
          CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            lastDay,
            tokyoDay,
          ]),
          horizonDays: 90,
        ),
      ),
      refusing(<String>["2027-04-12 CalendarScheduleRefused"]),
    );
  });

  test("SK12 a daily series written on one stylist over the default horizon "
      "builds as many occurrences beside 0, 50 or 200 daily series on "
      "another stylist, and completes as it does alone", () async {
    int? alone;
    for (final held in <int>[0, 50, 200]) {
      final store = storeOf(
        series: <CalendarSeries<String>>[
          for (var i = 0; i < held; i++)
            weekly(
              id: "held-$i",
              rule: CalendarDailyRecurrence(),
              resource: stylistB,
            ),
        ],
      );
      final before = debugOccurrenceBuildCount;
      final write = await store.createSeries(
        weekly(id: "written", rule: CalendarDailyRecurrence()),
        rulesOf(resourceOverlaps),
      );
      final rise = debugOccurrenceBuildCount - before;
      final reason = "beside $held held series";
      expect(write.series, <CalendarSeries<String>>[
        weekly(id: "written", rule: CalendarDailyRecurrence()),
      ], reason: reason);
      expect(write.series, <CalendarSeries<String>?>[
        store.storedSeries("written"),
      ], reason: reason);
      expect(write.removed, isEmpty, reason: reason);
      expect(write.warnings, isEmpty, reason: reason);
      if (alone == null) {
        alone = rise;
        // Setup sanity: the write expands its own series over its horizon.
        expect(alone, greaterThan(365));
      } else {
        expect(rise, alone, reason: reason);
      }
    }
  }, skip: true);

  test("SK13 a daily series meeting 50 or 200 held daily series on its "
      "stylist is refused for each date of its horizon, each refusal naming "
      "every held occurrence of the date in compareCalendarEntries' "
      "order", () async {
    for (final count in <int>[50, 200]) {
      final held = <CalendarSeries<String>>[
        for (var i = 0; i < count; i++)
          weekly(id: "held-$i", rule: CalendarDailyRecurrence()),
      ];
      final store = storeOf(series: held);
      var notified = 0;
      store.addListener(() {
        notified++;
      });
      CalendarSeriesRefusedException? refusal;
      try {
        await store.createSeries(
          weekly(id: "written", rule: CalendarDailyRecurrence()),
          rulesOf(resourceOverlaps),
        );
      } on CalendarSeriesRefusedException catch (error) {
        refusal = error;
      }
      final reason = "beside $count held series";
      expect(refusal, isNotNull, reason: reason);
      final refused = refusal!.refused;
      expect(
        <DateTime>[for (final check in refused) check.key.date],
        <DateTime>[
          for (
            var day = CalendarDates.dayNumber(DateTime(2026, 12, 7));
            day <= CalendarDates.dayNumber(DateTime(2027, 12, 6));
            day++
          )
            CalendarDates.dateOfDayNumber(day),
        ],
        reason: reason,
      );
      for (final check in refused) {
        final expected = <CalendarScheduleOverlapRefused<String>>[
          for (final series in held)
            CalendarScheduleOverlapRefused<String>(
              series.occurrenceOn(check.key.date)!.onClockOf(newYork)!,
            ),
        ];
        final on = "$reason, on ${CalendarDates.isoDate(check.key.date)}";
        expect(check.problems.toSet(), expected.toSet(), reason: on);
        expect(
          check.problems,
          expected..sort((a, b) {
            return compareCalendarEntries(a.other, b.other);
          }),
          reason: on,
        );
      }
      expect(store.storedSeries("written"), isNull, reason: reason);
      expect(notified, 0, reason: reason);
    }
  }, skip: true);
}
