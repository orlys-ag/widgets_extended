/// The booking rules: the range a rule names and the entries booked on the
/// change's resources it visits, the buffer and the capacity rules, the
/// warnings, how the edit rules and the check ask the rules, and a range
/// over days the reader has not read.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../zones.dart';
import 'booking_doubles.dart';

/// The Monday of the week the tests book in.
final DateTime monday = DateTime(2026, 4, 20);

/// The time the rules are asked at, the Monday before [monday].
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 4, 13, 7),
  today: DateTime(2026, 4, 13),
);

/// [monday] plus [days] days, at [hour]:[minute].
DateTime on(int days, int hour, [int minute = 0]) {
  return DateTime(2026, 4, 20 + days, hour, minute);
}

/// An entry [id] from [start] to [end] booked on [resources].
CalendarEntry<String> booking(
  String id,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources, {
  bool isAllDay = false,
}) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id,
    color: const Color(0xFF336699),
    payload: id,
    isAllDay: isAllDay,
    resources: resources,
  );
}

/// The rules of [policy] over the whole day in slots of [slotMinutes].
CalendarEditRules<String> rulesOf(
  CalendarEditPolicy<String> policy, {
  int slotMinutes = 15,
  CalendarDayHours hours = CalendarDayHours.allDay,
}) {
  return CalendarEditRules<String>(
    policy: policy,
    hours: hours,
    slotMinutes: slotMinutes,
  );
}

/// A store holding [entries], disposed at the test's end.
MemoryCalendarStore<String> storeOf(
  List<CalendarEntry<String>> entries, {
  tz.Location? zone,
}) {
  final store = MemoryCalendarStore<String>(entries: entries, zone: zone);
  addTearDown(store.dispose);
  return store;
}

/// A create from [start] to [end] booking [resources].
CalendarOverlapCandidate<String> create(
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources,
) {
  return CalendarOverlapCandidate<String>(
    start: start,
    end: end,
    resources: resources,
  );
}

/// The check of a new timed schedule from [start] to [end] booking
/// [resources] under [rules], reading through [booked].
CalendarScheduleCheck<String> checkOf(
  CalendarEditRules<String> rules,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources, {
  required CalendarBookingReader<String>? booked,
  List<CalendarEntry<String>> others = const <CalendarEntry<String>>[],
  CalendarNow? now,
}) {
  return CalendarScheduleCheck<String>(
    schedule: CalendarSchedule.of(start, end, isAllDay: false),
    rules: rules,
    now: now ?? earlier,
    others: others,
    resources: resources,
    booked: booked,
  );
}

/// A rule whose range is the candidate's times over [resources], recording
/// each entry it visits in [visited] and admitting every change. Compared
/// by identity.
final class _RangeOver extends CalendarBookingRule<String> {
  _RangeOver(this.resources);

  final Set<CalendarResource>? resources;

  final List<String> visited = <String>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
      resources: resources,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    booked.visit((entry) {
      visited.add(entry.id!);
      return false;
    });
    return CalendarBookingAnswer.admitted;
  }
}

/// A policy that counts each read of its getters in [reads], holding
/// [rule]. Compared by identity.
final class _CountingReads extends CalendarEditPolicy<String> {
  _CountingReads(this.rule);

  final CalendarBookingRule<String> rule;

  final Map<String, int> reads = <String, int>{};

  @override
  bool get allowsOverlaps {
    reads["allowsOverlaps"] = (reads["allowsOverlaps"] ?? 0) + 1;
    return false;
  }

  @override
  bool get refusesOverlapsByResource {
    reads["refusesOverlapsByResource"] =
        (reads["refusesOverlapsByResource"] ?? 0) + 1;
    return true;
  }

  @override
  List<CalendarBookingRule<String>> get bookingRules {
    reads["bookingRules"] = (reads["bookingRules"] ?? 0) + 1;
    return <CalendarBookingRule<String>>[rule];
  }
}

/// A data source holding [entries], which answers each read within a later
/// microtask with the entries covering its days, and records each read's
/// days in [reads].
final class _WeekSource implements CalendarDataSource<String> {
  _WeekSource(this.entries);

  final List<CalendarEntry<String>> entries;

  final List<(DateTime, DateTime)> reads = <(DateTime, DateTime)>[];

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    reads.add((first, last));
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    return Future<List<CalendarEntry<String>>>.value(<CalendarEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= to &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
          entry,
    ]);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError();
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError();
  }
}

void main() {
  group("BR1 a weekly cap", () {
    // A's week: 30 hours from Monday to Wednesday and 9 on Thursday, 39 in
    // all, with entries the week does not hold on each side, an all-day
    // entry, and other resources' entries.
    final aWeek = <CalendarEntry<String>>[
      booking("a-mon", on(0, 8), on(0, 18), <CalendarResource>{stylistA}),
      booking("a-tue", on(1, 8), on(1, 18), <CalendarResource>{stylistA}),
      booking("a-wed", on(2, 8), on(2, 18), <CalendarResource>{stylistA}),
      booking("a-thu", on(3, 8), on(3, 17), <CalendarResource>{stylistA}),
      booking(
        "a-away",
        DateTime(2026, 4, 25),
        DateTime(2026, 4, 26),
        <CalendarResource>{stylistA},
        isAllDay: true,
      ),
    ];
    final outside = <CalendarEntry<String>>[
      booking("a-before", on(-1, 8), on(-1, 18), <CalendarResource>{stylistA}),
      booking("a-after", on(7, 8), on(7, 18), <CalendarResource>{stylistA}),
      booking("room", on(4, 8), on(4, 18), <CalendarResource>{const Room("a")}),
    ];
    // B's week: 28 hours.
    final bWeek = <CalendarEntry<String>>[
      booking("b-mon", on(0, 8), on(0, 18), <CalendarResource>{stylistB}),
      booking("b-tue", on(1, 8), on(1, 18), <CalendarResource>{stylistB}),
      booking("b-wed", on(2, 8), on(2, 16), <CalendarResource>{stylistB}),
    ];

    test("visits only the entries booked on the change's resources with a "
        "part in its week, and refuses a change bringing A's week to 41 "
        "hours on admitsBooking, bookingAnswerOf and the check, and not B's "
        "to 30", () {
      final store = storeOf(<CalendarEntry<String>>[
        ...aWeek,
        ...outside,
        ...bWeek,
      ]);
      final cap = WeeklyHoursCap();
      final rules = rulesOf(cap);
      final onA = create(on(4, 8), on(4, 10), <CalendarResource>{stylistA});
      expect(rules.admitsBooking(onA, store, earlier), isFalse);
      expect(
        cap.visited.map((entry) {
          return entry.id;
        }).toSet(),
        <String>{"a-mon", "a-tue", "a-wed", "a-thu", "a-away"},
      );
      expect(cap.visited, hasLength(5));
      expect(
        rules.bookingAnswerOf(onA, store, earlier).refusals,
        const <CalendarScheduleProblem>[WeeklyCapRefused()],
      );
      expect(
        checkOf(rules, on(4, 8), on(4, 10), <CalendarResource>{
          stylistA,
        }, booked: store).problems,
        const <CalendarScheduleProblem>[WeeklyCapRefused()],
      );

      cap.visited.clear();
      final onB = create(on(4, 8), on(4, 10), <CalendarResource>{stylistB});
      expect(rules.admitsBooking(onB, store, earlier), isTrue);
      expect(
        cap.visited.map((entry) {
          return entry.id;
        }).toSet(),
        <String>{"b-mon", "b-tue", "b-wed"},
      );
      expect(
        rules.bookingAnswerOf(onB, store, earlier),
        CalendarBookingAnswer.admitted,
      );
      expect(
        checkOf(rules, on(4, 8), on(4, 10), <CalendarResource>{
          stylistB,
        }, booked: store).problems,
        isEmpty,
      );
    });
  });

  test("BR2 a buffer of 15 minutes refuses a booking on A ending 10 minutes "
      "before A's next or starting 10 after A's last, admits one 15 clear, "
      "and admits B at each, on the edit rules and the check", () {
    final next = booking("next", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
    });
    final last = booking("last", on(1, 14), on(1, 15), <CalendarResource>{
      stylistA,
    });
    final store = storeOf(<CalendarEntry<String>>[next, last]);
    final rules = rulesOf(
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
    );
    final cases = <(String, DateTime, DateTime, CalendarEntry<String>?)>[
      ("ends 10 before the next", on(1, 8, 50), on(1, 9, 50), next),
      ("starts 10 after the last", on(1, 15, 10), on(1, 16, 10), last),
      ("ends 15 before the next", on(1, 8, 45), on(1, 9, 45), null),
      ("starts 15 after the last", on(1, 15, 15), on(1, 16, 15), null),
    ];
    for (final (name, start, end, refusedBy) in cases) {
      for (final stylist in <Stylist>[stylistA, stylistB]) {
        final reason = "$name, on $stylist";
        final refused = refusedBy != null && stylist == stylistA;
        final candidate = create(start, end, <CalendarResource>{stylist});
        expect(
          rules.admitsBooking(candidate, store, earlier),
          !refused,
          reason: reason,
        );
        final expected = refused
            ? <CalendarScheduleProblem>[
                CalendarScheduleBufferRefused<String>(refusedBy, stylistA),
              ]
            : const <CalendarScheduleProblem>[];
        expect(
          rules.bookingAnswerOf(candidate, store, earlier).refusals,
          expected,
          reason: reason,
        );
        expect(
          checkOf(rules, start, end, <CalendarResource>{
            stylist,
          }, booked: store).problems,
          expected,
          reason: reason,
        );
      }
    }
  });

  test("BR3 a capacity of 2 per room, alone and beside the per-resource "
      "policy of stylists, admits a second booking of a room over one "
      "hour, refuses a third, and admits one of another room; beside the "
      "stylists' policy two bookings of one stylist still conflict", () {
    const roomOne = Room("1");
    const roomTwo = Room("2");
    const stylistC = Stylist("c");
    final first = booking("first", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
      roomOne,
    });
    final second = booking("second", on(1, 10), on(1, 11), <CalendarResource>{
      stylistB,
      roomOne,
    });
    final capacity = CalendarCapacityRule<String, Room>(capacity: 2);
    for (final policy in <CalendarEditPolicy<String>>[
      capacity,
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        capacity,
      ]),
    ]) {
      final rules = rulesOf(policy);
      final oneBooked = storeOf(<CalendarEntry<String>>[first]);
      final twoBooked = storeOf(<CalendarEntry<String>>[first, second]);
      final secondOfRoom = create(on(1, 10), on(1, 11), <CalendarResource>{
        stylistB,
        roomOne,
      });
      final thirdOfRoom = create(on(1, 10), on(1, 11), <CalendarResource>{
        stylistC,
        roomOne,
      });
      final otherRoom = create(on(1, 10), on(1, 11), <CalendarResource>{
        stylistC,
        roomTwo,
      });
      final reason = "$policy";
      expect(
        rules.admitsBooking(secondOfRoom, oneBooked, earlier),
        isTrue,
        reason: reason,
      );
      expect(
        rules.admitsBooking(thirdOfRoom, twoBooked, earlier),
        isFalse,
        reason: reason,
      );
      expect(
        rules.bookingAnswerOf(thirdOfRoom, twoBooked, earlier).refusals,
        const <CalendarScheduleProblem>[
          CalendarScheduleCapacityRefused(roomOne, 2),
        ],
        reason: reason,
      );
      expect(
        rules.admitsBooking(otherRoom, twoBooked, earlier),
        isTrue,
        reason: reason,
      );
      expect(
        checkOf(rules, on(1, 10), on(1, 11), <CalendarResource>{
          stylistB,
          roomOne,
        }, booked: oneBooked).problems,
        isEmpty,
        reason: reason,
      );
      expect(
        checkOf(rules, on(1, 10), on(1, 11), <CalendarResource>{
          stylistC,
          roomOne,
        }, booked: twoBooked).problems,
        const <CalendarScheduleProblem>[
          CalendarScheduleCapacityRefused(roomOne, 2),
        ],
        reason: reason,
      );
      expect(
        checkOf(rules, on(1, 10), on(1, 11), <CalendarResource>{
          stylistC,
          roomTwo,
        }, booked: twoBooked).problems,
        isEmpty,
        reason: reason,
      );
    }
    // Beside the stylists' policy, a booking of A in another room conflicts
    // with A's booking.
    final combined = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        capacity,
      ]),
    );
    expect(
      checkOf(combined, on(1, 10), on(1, 11), <CalendarResource>{
        stylistA,
        roomTwo,
      }, booked: storeOf(<CalendarEntry<String>>[first])).problems,
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(first)],
    );
  });

  test("BR4 a change one rule only warns of carries the warning and no "
      "problem, and one another rule refuses is refused with the warning "
      "kept", () {
    final store = storeOf(const <CalendarEntry<String>>[]);
    final warns = rulesOf(WarnsAtNine());
    final atNine = create(on(1, 9), on(1, 10), <CalendarResource>{stylistA});
    final atTen = create(on(1, 10), on(1, 11), <CalendarResource>{stylistA});
    expect(warns.admitsBooking(atNine, store, earlier), isTrue);
    expect(
      warns.bookingAnswerOf(atNine, store, earlier),
      const CalendarBookingAnswer(
        warnings: <CalendarScheduleWarning>[Overtime()],
      ),
    );
    expect(warns.bookingAnswerOf(atNine, store, earlier).refuses, isFalse);
    expect(
      warns.bookingAnswerOf(atTen, store, earlier),
      CalendarBookingAnswer.admitted,
    );
    final warned = checkOf(warns, on(1, 9), on(1, 10), <CalendarResource>{
      stylistA,
    }, booked: store);
    expect(warned.problems, isEmpty);
    expect(warned.warnings, const <CalendarScheduleWarning>[Overtime()]);
    expect(
      checkOf(warns, on(1, 10), on(1, 11), <CalendarResource>{
        stylistA,
      }, booked: store).warnings,
      isEmpty,
    );

    final refused = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        WarnsAtNine(),
        const RefusesAll(),
      ]),
    );
    expect(refused.admitsBooking(atNine, store, earlier), isFalse);
    final answer = refused.bookingAnswerOf(atNine, store, earlier);
    expect(answer.refuses, isTrue);
    expect(answer.refusals, const <CalendarScheduleProblem>[
      CalendarScheduleRefused(),
    ]);
    expect(answer.warnings, const <CalendarScheduleWarning>[Overtime()]);
    final check = checkOf(refused, on(1, 9), on(1, 10), <CalendarResource>{
      stylistA,
    }, booked: store);
    expect(check.problems, const <CalendarScheduleProblem>[
      CalendarScheduleRefused(),
    ]);
    expect(check.warnings, const <CalendarScheduleWarning>[Overtime()]);
  });

  test("BR5 all answers its policies' rules in order, a rule alone answers "
      "itself, and updated keeps both answers without asking the policy "
      "again", () {
    final first = WarnsAtNine();
    final second = WeeklyHoursCap();
    final third = CountingRule(const RefusesAll());
    final overlapRule = CalendarOverlapRule<String>(
      const NoOverlapsPolicy<String>(),
    );
    expect(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        first,
        const NoOverlapsPolicy<String>(),
        CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          second,
          third,
        ]),
      ]).bookingRules,
      <CalendarBookingRule<String>>[first, overlapRule, second, third],
    );
    expect(first.bookingRules, <CalendarBookingRule<String>>[first]);
    expect(rulesOf(first).bookingRules, <CalendarBookingRule<String>>[first]);
    expect(
      const NoOverlapsPolicy<String>().bookingRules,
      <CalendarBookingRule<String>>[overlapRule],
    );
    expect(
      rulesOf(const NoOverlapsPolicy<String>()).bookingRules,
      <CalendarBookingRule<String>>[overlapRule],
    );

    final policy = _CountingReads(first);
    final rules = rulesOf(policy, slotMinutes: 15);
    final reads = Map<String, int>.of(policy.reads);
    expect(reads["allowsOverlaps"], 1);
    expect(reads["refusesOverlapsByResource"], 1);
    expect(reads["bookingRules"], 1);
    expect(rules.refusesOverlapsByResource, isTrue);
    // The overlap rule over the policy, matched without making one, which
    // would read the policy's answers again.
    final overOwnPolicy = isA<CalendarOverlapRule<String>>().having(
      (rule) {
        return rule.policy;
      },
      "policy",
      same(policy),
    );
    expect(rules.bookingRules, <Object>[overOwnPolicy, first]);
    final updated = rules.updated(
      policy: policy,
      hours: CalendarDayHours(8 * 60, 18 * 60),
      slotMinutes: 30,
    );
    expect(updated.refusesOverlapsByResource, isTrue);
    expect(updated.bookingRules, <Object>[overOwnPolicy, first]);
    expect(policy.reads, reads);
    expect(() {
      updated.bookingRules.add(second);
    }, throwsUnsupportedError);
  });

  test("BR6 firstSlot passes over a slot a rule refuses only where it is "
      "told the time, and createSlotOn takes none where the rule refuses "
      "every slot, asking it of each slot once", () {
    // A's entry to 09:45 keeps a 15-minute buffer to 10:00.
    final store = storeOf(<CalendarEntry<String>>[
      booking("early", on(1, 8), on(1, 9, 45), <CalendarResource>{stylistA}),
    ]);
    final rules = rulesOf(
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
      slotMinutes: 60,
      hours: CalendarDayHours(8 * 60, 18 * 60),
    );
    final day = CalendarEarliestStart(on(1, 0), on(1, 0));
    expect(
      rules
          .firstSlot(
            day,
            resources: <CalendarResource>{stylistA},
            booked: store,
            now: earlier,
          )
          ?.start,
      on(1, 10),
    );
    expect(
      rules
          .firstSlot(
            day,
            resources: <CalendarResource>{stylistA},
            booked: store,
          )
          ?.start,
      on(1, 8),
    );

    final counting = CountingRule(const RefusesAll());
    final refusing = rulesOf(
      counting,
      slotMinutes: 60,
      hours: CalendarDayHours(8 * 60, 18 * 60),
    );
    expect(
      refusing.firstSlot(
        day,
        booked: store,
        now: earlier,
        throughSecondPass: true,
      ),
      isNull,
    );
    final searched = counting.rangeAsks.value;
    // Every slot of the hours was asked about.
    expect(searched, 10);
    counting.rangeAsks.value = 0;
    final slot = refusing.createSlotOn(on(1, 0), earlier, booked: store);
    expect(slot, isNull);
    expect(counting.rangeAsks.value, searched);
  });

  test("BR13 a create on a day takes only a slot the rules admit: none "
      "where the policy refuses overlaps and entries fill the day, and where "
      "it allows them the first slot over an entry the booking rules "
      "admit", () {
    final hours = CalendarDayHours(8 * 60, 18 * 60);
    final busy = <CalendarEntry<String>>[
      booking("busy", on(1, 8), on(1, 18), const <CalendarResource>{}),
    ];
    final refusing = rulesOf(
      const NoOverlapsPolicy<String>(),
      slotMinutes: 60,
      hours: hours,
    );
    // Setup sanity: the hours leave a slot where no entry is.
    expect(refusing.createSlotOn(on(1, 0), earlier)?.start, on(1, 8));
    expect(refusing.createSlotOn(on(1, 0), earlier, entries: busy), isNull);

    // A's entry to 09:45 keeps a 15-minute buffer to 10:00, and the busy
    // entry, booked on no one, fills the hours.
    final store = storeOf(<CalendarEntry<String>>[
      booking("early", on(1, 8), on(1, 9, 45), <CalendarResource>{stylistA}),
      ...busy,
    ]);
    final buffered = rulesOf(
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
      slotMinutes: 60,
      hours: hours,
    );
    expect(
      buffered
          .createSlotOn(
            on(1, 0),
            earlier,
            entries: busy,
            resources: <CalendarResource>{stylistA},
            booked: store,
          )
          ?.start,
      on(1, 10),
    );
  });

  test("BR7 a booking range, a buffer rule and a capacity rule throw an "
      "ArgumentError naming the argument they do not take", () {
    expect(
      () {
        CalendarBookingRange(start: on(1, 10), end: on(1, 10));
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
    expect(
      () {
        CalendarBufferRule<String, Stylist>(
          buffer: const Duration(minutes: -1),
        );
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "buffer",
        ),
      ),
    );
    expect(
      () {
        CalendarCapacityRule<String, Room>(capacity: 0);
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "capacity",
        ),
      ),
    );
    // The edges each takes.
    expect(
      CalendarBufferRule<String, Stylist>(buffer: Duration.zero).buffer,
      Duration.zero,
    );
    expect(CalendarCapacityRule<String, Room>(capacity: 1).capacity, 1);
  });

  test("BR8 a rule whose range names only rooms visits no stylist's entries, "
      "and one naming a room the candidate does not book beside one it "
      "does visits none of the first room's entries", () {
    const roomOne = Room("1");
    const roomTwo = Room("2");
    final store = storeOf(<CalendarEntry<String>>[
      booking("stylist", on(1, 10), on(1, 11), <CalendarResource>{stylistA}),
      booking("room-1", on(1, 10), on(1, 11), <CalendarResource>{roomOne}),
      booking("room-2", on(1, 10), on(1, 11), <CalendarResource>{roomTwo}),
    ]);
    final candidate = create(on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
      roomOne,
    });
    final rooms = _RangeOver(<CalendarResource>{roomOne});
    rulesOf(rooms).bookingAnswerOf(candidate, store, earlier);
    expect(rooms.visited, <String>["room-1"]);
    final unbooked = _RangeOver(<CalendarResource>{roomTwo, roomOne});
    rulesOf(unbooked).bookingAnswerOf(candidate, store, earlier);
    expect(unbooked.visited, <String>["room-1"]);
    final all = _RangeOver(null);
    rulesOf(all).bookingAnswerOf(candidate, store, earlier);
    expect(all.visited.toSet(), <String>{"stylist", "room-1"});
  });

  test("BR9 over a store in America/Havana, a weekly cap for the week of "
      "2026-03-02 visits an entry on each of its seven civil days, "
      "2026-03-08, whose clock skips its midnight hour, included", () {
    ensureZones();
    final havana = tz.getLocation("America/Havana");
    tz.TZDateTime at(int day, int hour) {
      return tz.TZDateTime(havana, 2026, 3, day, hour);
    }

    final entries = <CalendarEntry<String>>[
      for (var day = 1; day <= 9; day++)
        booking("a-$day", at(day, 12), at(day, 13), <CalendarResource>{
          stylistA,
        }),
    ];
    final store = storeOf(entries, zone: havana);
    final cap = WeeklyHoursCap();
    final now = CalendarNow(
      time: tz.TZDateTime(havana, 2026, 2, 23, 7),
      today: DateTime(2026, 2, 23),
    );
    expect(
      rulesOf(cap).admitsBooking(
        create(at(4, 15), at(4, 16), <CalendarResource>{stylistA}),
        store,
        now,
      ),
      isTrue,
    );
    expect(
      cap.visited.map((entry) {
        return entry.id;
      }).toList()..sort(),
      <String>["a-2", "a-3", "a-4", "a-5", "a-6", "a-7", "a-8"],
    );
  });

  test("BR10 a weekly cap whose week holds days the store has not read "
      "refuses as unread, naming the first and last of them, reads nothing "
      "and visits nothing, until the store reads the week, as a read-ahead "
      "covering it does", () async {
    // 40 hours of A's on the week's other days, so the cap's own answer
    // refuses a change of an hour on Wednesday.
    final week = <CalendarEntry<String>>[
      for (final day in <int>[0, 1, 3, 4])
        booking("a-$day", on(day, 8), on(day, 18), <CalendarResource>{
          stylistA,
        }),
    ];
    final wednesday = DateTime(2026, 4, 22);
    final change = create(on(2, 10), on(2, 11), <CalendarResource>{stylistA});
    final cap = WeeklyHoursCap();
    final rules = rulesOf(cap);
    final unreadWeek = CalendarScheduleUnreadDays(
      DateTime(2026, 4, 20),
      DateTime(2026, 4, 26),
    );

    final source = _WeekSource(week);
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    store.show(wednesday, wednesday);
    await pumpEventQueue();
    expect(store.isRead(wednesday), isTrue);
    expect(rules.admitsBooking(change, store, earlier), isFalse);
    expect(
      rules.bookingAnswerOf(change, store, earlier).refusals,
      <CalendarScheduleProblem>[unreadWeek],
    );
    expect(
      checkOf(rules, on(2, 10), on(2, 11), <CalendarResource>{
        stylistA,
      }, booked: store).problems,
      <CalendarScheduleProblem>[unreadWeek],
    );
    expect(cap.visited, isEmpty);
    expect(source.reads, <(DateTime, DateTime)>[(wednesday, wednesday)]);

    store.prefetch(DateTime(2026, 4, 20), DateTime(2026, 4, 26));
    await pumpEventQueue();
    expect(
      rules.bookingAnswerOf(change, store, earlier).refusals,
      const <CalendarScheduleProblem>[WeeklyCapRefused()],
    );
    expect(cap.visited, hasLength(4));

    // A read-ahead of six days covers the week in the show's one read.
    final ahead = _WeekSource(week);
    final aheadStore = CachingCalendarStore<String>(
      dataSource: ahead,
      readAhead: 6,
    );
    addTearDown(aheadStore.dispose);
    aheadStore.show(wednesday, wednesday);
    await pumpEventQueue();
    expect(ahead.reads, hasLength(1));
    expect(
      rules.bookingAnswerOf(change, aheadStore, earlier).refusals,
      const <CalendarScheduleProblem>[WeeklyCapRefused()],
    );

    // A reader over the day's list holds the day alone, whatever entries
    // it is given.
    final ofDay = CalendarBookingReader<String>.of(
      week,
      first: wednesday,
      last: wednesday,
    );
    expect(
      rules.bookingAnswerOf(change, ofDay, earlier).refusals,
      <CalendarScheduleProblem>[unreadWeek],
    );
  });

  test("BR11 the reader a list makes answers isRead for its days alone", () {
    final reader = CalendarBookingReader<String>.of(
      const <CalendarEntry<String>>[],
      first: DateTime(2026, 4, 21),
      last: DateTime(2026, 4, 22, 13),
    );
    expect(reader.isRead(DateTime(2026, 4, 20)), isFalse);
    expect(reader.isRead(DateTime(2026, 4, 21)), isTrue);
    expect(reader.isRead(DateTime(2026, 4, 22)), isTrue);
    expect(reader.isRead(DateTime(2026, 4, 23)), isFalse);
  });

  test("BR12 a stored entry's next free range, read through a store, never "
      "counts the entry at its stored times in a buffer or a capacity "
      "rule's range, as the check of that range does not", () {
    // A buffer of 15 minutes beside the per-resource policy: A's entry to
    // 11:00 keeps the stored entry, moved over it, from 11:15 on.
    final aEarly = booking("a-early", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
    });
    final storedOnA = booking(
      "stored",
      on(1, 12),
      on(1, 13),
      <CalendarResource>{stylistA},
    );
    final buffered = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarBufferRule<String, Stylist>(
          buffer: const Duration(minutes: 15),
        ),
      ]),
    );
    // A capacity of 1 per room alone: room 1's entry to 11:00 keeps the
    // stored entry, moved over it, from 11:00 on, though the stored entry
    // at its stored times, from 11:30, would fill the room.
    const roomOne = Room("1");
    final roomEarly = booking(
      "room-early",
      on(1, 10),
      on(1, 11),
      <CalendarResource>{roomOne},
    );
    final storedInRoom = booking(
      "stored",
      on(1, 11, 30),
      on(1, 12, 30),
      <CalendarResource>{roomOne},
    );
    final capped = rulesOf(CalendarCapacityRule<String, Room>(capacity: 1));
    final cases =
        <
          (
            String,
            CalendarEditRules<String>,
            List<CalendarEntry<String>>,
            DateTime,
          )
        >[
          (
            "buffer",
            buffered,
            <CalendarEntry<String>>[aEarly, storedOnA],
            on(1, 11, 15),
          ),
          (
            "capacity",
            capped,
            <CalendarEntry<String>>[roomEarly, storedInRoom],
            on(1, 11),
          ),
        ];
    for (final (name, rules, entries, freeAt) in cases) {
      final store = storeOf(entries);
      for (final reader in <CalendarBookingReader<String>?>[null, store]) {
        final how = "$name, ${reader == null ? "others" : "booked"}";
        final check = CalendarScheduleCheck<String>(
          schedule: CalendarSchedule.of(
            on(1, 10, 30),
            on(1, 11, 30),
            isAllDay: false,
          ),
          rules: rules,
          now: earlier,
          others: entries,
          entry: entries.last,
          booked: reader,
        );
        final free = CalendarSchedule.of(
          freeAt,
          freeAt.add(const Duration(hours: 1)),
          isAllDay: false,
        );
        expect(check.problems, isNotEmpty, reason: how);
        expect(check.nextFree, free, reason: how);
        expect(check.withSchedule(free).problems, isEmpty, reason: how);
      }
    }
  });

  test("BR14 a range over every entry equals another of its times and no "
      "range over resources, refuses an end not after its start, and its "
      "booked entries visit every entry over it whatever its resources", () {
    final every = CalendarBookingRange.everyEntry(
      start: on(1, 10),
      end: on(1, 11),
    );
    final unnamed = CalendarBookingRange(start: on(1, 10), end: on(1, 11));
    expect(every.readsEveryEntry, isTrue);
    expect(unnamed.readsEveryEntry, isFalse);
    expect(every.resources, isNull);
    expect(
      every,
      CalendarBookingRange.everyEntry(start: on(1, 10), end: on(1, 11)),
    );
    expect(
      every.hashCode,
      CalendarBookingRange.everyEntry(
        start: on(1, 10),
        end: on(1, 11),
      ).hashCode,
    );
    expect(every, isNot(unnamed));
    expect(every.toString(), contains(", over every entry"));
    expect(unnamed.toString(), isNot(contains("every entry")));
    expect(
      () {
        return CalendarBookingRange.everyEntry(
          start: on(1, 10),
          end: on(1, 10),
        );
      },
      throwsA(
        isA<ArgumentError>().having((error) {
          return error.name;
        }, "name", "end"),
      ),
    );

    final onA = booking("onA", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
    });
    final inRoom = booking("inRoom", on(1, 10, 30), on(1, 11, 30), <
      CalendarResource
    >{const Room("a")});
    final nobody = booking(
      "nobody",
      on(1, 9, 30),
      on(1, 10, 15),
      const <CalendarResource>{},
    );
    final later = booking(
      "later",
      on(1, 11),
      on(1, 12),
      const <CalendarResource>{},
    );
    final reader = CalendarBookingReader<String>.of(
      <CalendarEntry<String>>[onA, inRoom, nobody, later],
      first: on(1, 0),
      last: on(1, 0),
    );
    final visited = <String?>[];
    final stopped = CalendarBookedEntries<String>(
      reader,
      every,
      resources: <CalendarResource>{stylistB},
    ).visit((entry) {
      visited.add(entry.id);
      return false;
    });
    expect(stopped, isFalse);
    expect(visited, <String>["onA", "inRoom", "nobody"]);
    // Setup sanity: a range over resources visits none of them for B.
    final overB = <String?>[];
    CalendarBookedEntries<String>(
      reader,
      unnamed,
      resources: <CalendarResource>{stylistB},
    ).visit((entry) {
      overB.add(entry.id);
      return false;
    });
    expect(overB, isEmpty);
  });

  group("three entries on A a reader visits out of order", () {
    // Each meets 09:00 to 10:00 on the Tuesday; compareCalendarEntries
    // orders them early, mid, late.
    final late = booking(
      "late",
      on(1, 9, 40),
      on(1, 10, 40),
      <CalendarResource>{stylistA},
    );
    final early = booking(
      "early",
      on(1, 8, 30),
      on(1, 9, 30),
      <CalendarResource>{stylistA},
    );
    final mid = booking("mid", on(1, 9), on(1, 9, 30), <CalendarResource>{
      stylistA,
    });
    final given = <CalendarEntry<String>>[late, early, mid];

    CalendarBookingReader<String> readerOf() {
      final reader = CalendarBookingReader<String>.of(
        given,
        first: on(1, 0),
        last: on(1, 0),
      );
      // Setup sanity: the reader visits them in the order given.
      final visited = <String?>[];
      reader.visitBooked(<CalendarResource>{stylistA}, on(1, 0), on(2, 0), (
        entry,
      ) {
        visited.add(entry.id);
        return false;
      });
      expect(visited, <String>["late", "early", "mid"]);
      return reader;
    }

    test("BR15 a buffer rule names three entries within its buffer that a "
        "reader visits out of order in compareCalendarEntries' order", () {
      final rules = rulesOf(
        CalendarBufferRule<String, Stylist>(
          buffer: const Duration(minutes: 15),
        ),
      );
      expect(
        rules
            .bookingAnswerOf(
              create(on(1, 9), on(1, 10), <CalendarResource>{stylistA}),
              readerOf(),
              earlier,
            )
            .refusals,
        <CalendarScheduleProblem>[
          CalendarScheduleBufferRefused<String>(early, stylistA),
          CalendarScheduleBufferRefused<String>(mid, stylistA),
          CalendarScheduleBufferRefused<String>(late, stylistA),
        ],
      );
    });

    test("BR16 a check's overlaps of three entries given out of order come in "
        "compareCalendarEntries' order, through a booking reader, through "
        "others booked on its resources and through others under a policy "
        "refusing every overlap", () {
      const byResource = NoResourceOverlapsPolicy<String, Stylist>();
      final throughReader = checkOf(
        rulesOf(byResource),
        on(1, 9),
        on(1, 10),
        <CalendarResource>{stylistA},
        booked: readerOf(),
      );
      expect(throughReader.overlaps, <CalendarEntry<String>>[early, mid, late]);
      expect(throughReader.problems, <CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(early),
        CalendarScheduleOverlapRefused<String>(mid),
        CalendarScheduleOverlapRefused<String>(late),
      ]);
      for (final policy in <CalendarEditPolicy<String>>[
        byResource,
        const NoOverlapsPolicy<String>(),
      ]) {
        expect(
          checkOf(
            rulesOf(policy),
            on(1, 9),
            on(1, 10),
            <CalendarResource>{stylistA},
            booked: null,
            others: given,
          ).overlaps,
          <CalendarEntry<String>>[early, mid, late],
          reason: "$policy",
        );
      }
    });

    test("BR17 a check of a timed schedule sharing its time with none of "
        "them answers overlaps a host may copy and add to", () {
      for (final policy in <CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        const NoOverlapsPolicy<String>(),
      ]) {
        final check = checkOf(
          rulesOf(policy),
          on(1, 12),
          on(1, 13),
          <CalendarResource>{stylistA},
          booked: readerOf(),
          others: given,
        );
        // Setup sanity: the schedule shares its time with none of them.
        expect(check.overlaps, isEmpty, reason: "$policy");
        expect(
          (check.overlaps.toList()..add(early)).single,
          early,
          reason: "$policy",
        );
      }
    });
  });
}
