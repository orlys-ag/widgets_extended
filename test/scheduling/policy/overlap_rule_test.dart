/// The overlap rule: the booking rule the overlap policies surface, which
/// the edit rules ask, one over their policy and first, through the booking
/// path's unread-day guard, so `admitsBooking`, `bookingAnswerOf`, the
/// schedule check and `firstSlot` answer overlaps through it.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/availability_rules.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/policy/slot_walk.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../zones.dart';
import 'booking_doubles.dart';

/// The day the tests book on, a Monday after both test zones' 2026
/// changes.
final DateTime day = DateTime(2026, 12, 7);

/// The day before [day].
final DateTime dayBefore = DateTime(2026, 12, 6);

/// The time the rules are asked at, a week before [day].
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 11, 30, 7),
  today: DateTime(2026, 11, 30),
);

/// Room a.
const Room roomA = Room("a");

/// Room b.
const Room roomB = Room("b");

/// [day] at [hour]:[minute].
DateTime at(int hour, [int minute = 0]) {
  return DateTime(2026, 12, 7, hour, minute);
}

/// A timed entry [id] from [start] to [end] booked on [resources].
CalendarEntry<String> booking(
  String id,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources,
) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id,
    color: const Color(0xFF336699),
    payload: id,
    resources: resources,
  );
}

/// The stored entry: on Room a from 10:00 to 11:00 on [day].
final CalendarEntry<String> stored = booking(
  "stored",
  at(10),
  at(11),
  <CalendarResource>{roomA},
);

/// The rules of [policy] over the whole day in 15-minute slots.
CalendarEditRules<String> rulesOf(CalendarEditPolicy<String> policy) {
  return CalendarEditRules<String>(
    policy: policy,
    hours: CalendarDayHours.allDay,
    slotMinutes: 15,
  );
}

/// A store holding [entries], disposed at the test's end.
MemoryCalendarStore<String> storeOf(List<CalendarEntry<String>> entries) {
  final store = MemoryCalendarStore<String>(entries: entries);
  addTearDown(store.dispose);
  return store;
}

/// OL10's store: an entry on Room a from 00:00 to 01:00 on [day], one on
/// Room b from 01:00 to 02:00 and one on no resource from 02:00 to 03:00.
MemoryCalendarStore<String> ol10Store() {
  return storeOf(<CalendarEntry<String>>[
    booking("onA", at(0), at(1), <CalendarResource>{roomA}),
    booking("onB", at(1), at(2), <CalendarResource>{roomB}),
    booking("nobody", at(2), at(3), const <CalendarResource>{}),
  ]);
}

const NoResourceOverlapsPolicy<String, Room> _perRoom =
    NoResourceOverlapsPolicy<String, Room>();

const NoOverlapsPolicy<String> _noOverlaps = NoOverlapsPolicy<String>();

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

/// The ask about [candidate] at [earlier].
CalendarBookingAsk<String> askOf(CalendarOverlapCandidate<String> candidate) {
  return CalendarBookingAsk<String>(candidate: candidate, now: earlier);
}

/// A host's policy answering the overlap questions itself: [allows] to
/// [allowsOverlaps], true to [refusesOverlapsByResource], and from
/// [mayOverlap] false only for an entry of id "stored", recording the id
/// of each entry it is asked about in [asked]; it surfaces no booking rule,
/// and counts each read of those three answers in [reads]. Compared by
/// identity.
final class HostOverlaps extends CalendarEditPolicy<String> {
  HostOverlaps({this.allows = false});

  final bool allows;

  final Map<String, int> reads = <String, int>{};

  final List<String?> asked = <String?>[];

  void _read(String name) {
    reads[name] = (reads[name] ?? 0) + 1;
  }

  @override
  bool get allowsOverlaps {
    _read("allowsOverlaps");
    return allows;
  }

  @override
  bool get refusesOverlapsByResource {
    _read("refusesOverlapsByResource");
    return true;
  }

  @override
  List<CalendarBookingRule<String>> get bookingRules {
    _read("bookingRules");
    return const <Never>[];
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    asked.add(other.id);
    return other.id != "stored";
  }
}

void main() {
  setUpAll(ensureZones);

  test("OL1 rules over the per-resource policy alone list one booking rule, "
      "and bookingAnswerOf refuses a create sharing the stored entry's room "
      "and time, and admits one on another room or on none", () {
    final rules = rulesOf(const NoResourceOverlapsPolicy<String, Room>());
    final store = storeOf(<CalendarEntry<String>>[stored]);
    expect(rules.bookingRules, hasLength(1));
    expect(rules.bookingRules.single, isA<CalendarOverlapRule<String>>());
    expect(
      rules
          .bookingAnswerOf(
            create(at(10, 30), at(11, 30), <CalendarResource>{roomA}),
            store,
            earlier,
          )
          .refusals,
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(stored)],
    );
    expect(
      rules.bookingAnswerOf(
        create(at(10, 30), at(11, 30), <CalendarResource>{roomB}),
        store,
        earlier,
      ),
      CalendarBookingAnswer.admitted,
    );
    expect(
      rules.bookingAnswerOf(
        create(at(10, 30), at(11, 30), const <CalendarResource>{}),
        store,
        earlier,
      ),
      CalendarBookingAnswer.admitted,
    );
  });

  test("OL2 under NoOverlapsPolicy alone, bookingAnswerOf of a create on no "
      "resource refuses it once, naming the stored entry on no resource it "
      "shares time with", () {
    final nobody = booking(
      "nobody",
      at(10),
      at(11),
      const <CalendarResource>{},
    );
    final store = storeOf(<CalendarEntry<String>>[nobody]);
    final answer = rulesOf(const NoOverlapsPolicy<String>()).bookingAnswerOf(
      create(at(10, 30), at(11, 30), const <CalendarResource>{}),
      store,
      earlier,
    );
    expect(answer, isNot(CalendarBookingAnswer.admitted));
    expect(answer.refusals, <CalendarScheduleProblem>[
      CalendarScheduleOverlapRefused<String>(nobody),
    ]);
  });

  test("OL3 under NoOverlapsPolicy alone, through a reader that has read "
      "only the day before, the check of a create on the day is refused as "
      "its unread day alone, and firstSlot takes no slot there", () {
    final rules = rulesOf(const NoOverlapsPolicy<String>());
    final reader = CalendarBookingReader<String>.of(
      const <CalendarEntry<String>>[],
      first: dayBefore,
      last: dayBefore,
    );
    // Setup sanity: the reader has not read the day.
    expect(reader.isRead(day), isFalse);
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(at(10), at(11), isAllDay: false),
      rules: rules,
      now: earlier,
      booked: reader,
    );
    expect(check.problems, <CalendarScheduleProblem>[
      CalendarScheduleUnreadDays(day, day),
    ]);
    expect(
      rules.firstSlot(rules.createStartOn(day, earlier), booked: reader),
      isNull,
    );
    // Setup sanity: with no reader the day's first slot is free.
    expect(rules.firstSlot(rules.createStartOn(day, earlier)), isNotNull);
  });

  test("OL4 the rule's range is the candidate's own times, over its "
      "resources under the per-resource answer and over every entry "
      "otherwise, and none where overlaps are allowed, the times are empty "
      "or the per-resource answer meets no resource; it refuses no all-day "
      "entry, forwards the overlap answers, and compares by its policy", () {
    const perRoom = NoResourceOverlapsPolicy<String, Room>();
    const noOverlaps = NoOverlapsPolicy<String>();
    final onA = create(at(10), at(11), <CalendarResource>{roomA});
    final onNone = create(at(10), at(11), const <CalendarResource>{});
    expect(
      CalendarOverlapRule<String>(
        const UnrestrictedEditPolicy<String>(),
      ).rangeOf(askOf(onA)),
      isNull,
    );
    expect(
      CalendarOverlapRule<String>(
        noOverlaps,
      ).rangeOf(askOf(create(at(11), at(11), <CalendarResource>{roomA}))),
      isNull,
    );
    expect(CalendarOverlapRule<String>(perRoom).rangeOf(askOf(onNone)), isNull);
    expect(
      CalendarOverlapRule<String>(perRoom).rangeOf(askOf(onA)),
      CalendarBookingRange(start: at(10), end: at(11)),
    );
    expect(
      CalendarOverlapRule<String>(noOverlaps).rangeOf(askOf(onNone)),
      CalendarBookingRange.everyEntry(start: at(10), end: at(11)),
    );

    // An all-day entry over the day shares time with nothing.
    final allDay = CalendarEntry<String>(
      id: "allDay",
      start: day,
      end: CalendarDates.addDays(day, 1),
      title: "allDay",
      color: const Color(0xFF336699),
      payload: "allDay",
      isAllDay: true,
      resources: <CalendarResource>{roomA},
    );
    final store = storeOf(<CalendarEntry<String>>[allDay, stored]);
    expect(
      rulesOf(noOverlaps)
          .bookingAnswerOf(create(at(10), at(11), {roomA}), store, earlier)
          .refusals,
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(stored)],
    );
    expect(
      rulesOf(
        noOverlaps,
      ).bookingAnswerOf(create(at(12), at(13), {roomA}), store, earlier),
      CalendarBookingAnswer.admitted,
    );

    final byRoom = CalendarOverlapRule<String>(perRoom);
    expect(byRoom.allowsOverlaps, isFalse);
    expect(byRoom.refusesOverlapsByResource, isTrue);
    expect(byRoom.refusesEveryOverlap, isFalse);
    expect(CalendarOverlapRule<String>(noOverlaps).refusesEveryOverlap, isTrue);
    expect(
      CalendarOverlapRule<String>(noOverlaps).refusesOverlapsByResource,
      isFalse,
    );
    expect(byRoom.mayOverlap(onA, stored), isFalse);
    expect(
      byRoom.mayOverlap(
        create(at(10), at(11), <CalendarResource>{roomB}),
        stored,
      ),
      isTrue,
    );
    expect(byRoom.bookingRules, <CalendarBookingRule<String>>[byRoom]);

    // Made over a policy allowing overlaps, it reads that answer alone.
    final allowing = HostOverlaps(allows: true);
    final over = CalendarOverlapRule<String>(allowing);
    expect(allowing.reads, <String, int>{"allowsOverlaps": 1});
    expect(over.allowsOverlaps, isTrue);
    expect(over.refusesOverlapsByResource, isFalse);
    final refusing = HostOverlaps();
    CalendarOverlapRule<String>(refusing);
    expect(refusing.reads, <String, int>{
      "allowsOverlaps": 1,
      "refusesOverlapsByResource": 1,
    });

    expect(byRoom, CalendarOverlapRule<String>(perRoom));
    expect(byRoom.hashCode, CalendarOverlapRule<String>(perRoom).hashCode);
    expect(byRoom, isNot(CalendarOverlapRule<String>(noOverlaps)));
    expect(
      CalendarOverlapRule<String>(noOverlaps).toString(),
      "CalendarOverlapRule(NoOverlapsPolicy())",
    );
  });

  test("OL5 rules over the buffer rule, the per-room policy and "
      "NoOverlapsPolicy combined list one overlap rule, over the combined "
      "policy, first, then the buffer rule, and refuse an entry sharing a "
      "room and time once", () {
    final buffer = CalendarBufferRule<String, Room>(
      buffer: const Duration(minutes: 15),
    );
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      buffer,
      const NoResourceOverlapsPolicy<String, Room>(),
      const NoOverlapsPolicy<String>(),
    ]);
    // Setup sanity: the combined policy surfaces both overlap rules.
    expect(
      policy.bookingRules.whereType<CalendarOverlapRule<String>>(),
      hasLength(2),
    );
    final rules = rulesOf(policy);
    expect(rules.overlapRule, CalendarOverlapRule<String>(policy));
    expect(rules.bookingRules, <CalendarBookingRule<String>>[
      CalendarOverlapRule<String>(policy),
      buffer,
    ]);
    final store = storeOf(<CalendarEntry<String>>[stored]);
    expect(
      rules
          .bookingAnswerOf(
            create(at(10, 30), at(11, 30), <CalendarResource>{roomA}),
            store,
            earlier,
          )
          .refusals,
      <CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(stored),
        CalendarScheduleBufferRefused<String>(stored, roomA),
      ],
    );
  });

  test("OL6 a host policy answering the overlap questions itself and "
      "surfacing no rule is asked them through the edit rules' overlap "
      "rule, and the rules read each of its answers once", () {
    final policy = HostOverlaps();
    final rules = rulesOf(policy);
    expect(policy.reads, <String, int>{
      "allowsOverlaps": 1,
      "refusesOverlapsByResource": 1,
      "bookingRules": 1,
    });
    expect(rules.overlapRule?.policy, same(policy));
    expect(rules.otherBookingRules, isEmpty);
    final allowed = booking("allowed", at(10, 30), at(11), <CalendarResource>{
      roomA,
    });
    final store = storeOf(<CalendarEntry<String>>[stored, allowed]);
    expect(
      rules
          .bookingAnswerOf(
            create(at(10, 30), at(11, 30), <CalendarResource>{roomA}),
            store,
            earlier,
          )
          .refusals,
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(stored)],
    );
    expect(policy.asked.toSet(), <String>{"stored", "allowed"});
    expect(
      rules.admitsBooking(
        create(at(10, 30), at(11, 30), <CalendarResource>{roomB}),
        store,
        earlier,
      ),
      isTrue,
    );
    expect(policy.asked, hasLength(2));
    expect(policy.reads, <String, int>{
      "allowsOverlaps": 1,
      "refusesOverlapsByResource": 1,
      "bookingRules": 1,
    });
  });

  test("OL7 withOverlapRule: false asks the other booking rules alone, "
      "which are the booking rules less the overlap rule, and updated and "
      "rulesPastRollingHorizon keep both", () {
    final buffer = CalendarBufferRule<String, Room>(
      buffer: const Duration(minutes: 15),
    );
    final window = CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{
        roomA: CalendarBookingWindow(),
      },
    );
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Room>(),
      buffer,
      window,
    ]);
    final rules = rulesOf(policy);
    final overlapRule = rules.overlapRule!;
    expect(rules.otherBookingRules, <CalendarBookingRule<String>>[
      buffer,
      window,
    ]);
    expect(rules.bookingRules, <CalendarBookingRule<String>>[
      overlapRule,
      buffer,
      window,
    ]);

    final store = storeOf(<CalendarEntry<String>>[stored]);
    final sharing = create(at(10, 30), at(11, 30), <CalendarResource>{roomA});
    expect(
      rules
          .bookingAnswerOf(sharing, store, earlier, withOverlapRule: false)
          .refusals,
      <CalendarScheduleProblem>[
        CalendarScheduleBufferRefused<String>(stored, roomA),
      ],
    );
    final overlapsOnly = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Room>(),
        window,
      ]),
    );
    expect(overlapsOnly.admitsBooking(sharing, store, earlier), isFalse);
    expect(
      overlapsOnly.admitsBooking(
        sharing,
        store,
        earlier,
        withOverlapRule: false,
      ),
      isTrue,
    );

    final updated = rules.updated(
      policy: policy,
      hours: CalendarDayHours(8 * 60, 18 * 60),
      slotMinutes: 30,
    );
    expect(updated.overlapRule, same(overlapRule));
    expect(updated.otherBookingRules, <CalendarBookingRule<String>>[
      buffer,
      window,
    ]);
    expect(updated.bookingRules, rules.bookingRules);

    final windowless = rulesPastRollingHorizon<String>(rules);
    expect(windowless.overlapRule, same(overlapRule));
    expect(windowless.otherBookingRules, <CalendarBookingRule<String>>[buffer]);
    expect(windowless.bookingRules, <CalendarBookingRule<String>>[
      overlapRule,
      buffer,
    ]);
    expect(() {
      windowless.otherBookingRules.add(window);
    }, throwsUnsupportedError);
    expect(() {
      windowless.bookingRules.add(window);
    }, throwsUnsupportedError);
  });

  test("OL8 under NoOverlapsPolicy the check of a schedule over a day its "
      "reader has not read lists those days before the refused overlaps of "
      "the day read, and under the per-resource policy with a capacity "
      "rule it lists the overlap refusals before the rule's, and an unread "
      "day once", () {
    final nextDay = CalendarDates.addDays(day, 1);
    final late = booking("late", at(22), at(23), const <CalendarResource>{});
    final firstDayOnly = CalendarBookingReader<String>.of(
      <CalendarEntry<String>>[late],
      first: day,
      last: day,
    );
    // Setup sanity: the reader has read the first day alone.
    expect(firstDayOnly.isRead(day), isTrue);
    expect(firstDayOnly.isRead(nextDay), isFalse);
    final acrossMidnight = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(
        at(22, 30),
        DateTime(2026, 12, 8, 0, 30),
        isAllDay: false,
      ),
      rules: rulesOf(const NoOverlapsPolicy<String>()),
      now: earlier,
      others: <CalendarEntry<String>>[late],
      booked: firstDayOnly,
    );
    expect(acrossMidnight.problems, <CalendarScheduleProblem>[
      CalendarScheduleUnreadDays(nextDay, nextDay),
      CalendarScheduleOverlapRefused<String>(late),
    ]);

    final rules = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        CalendarCapacityRule<String, Stylist>(capacity: 1),
        const NoResourceOverlapsPolicy<String, Stylist>(),
      ]),
    );
    final onA = booking("onA", at(10), at(11), <CalendarResource>{stylistA});
    CalendarScheduleCheck<String> checkThrough(
      CalendarBookingReader<String> booked,
    ) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(at(10, 30), at(11, 30), isAllDay: false),
        rules: rules,
        now: earlier,
        resources: <CalendarResource>{stylistA},
        booked: booked,
      );
    }

    expect(
      checkThrough(storeOf(<CalendarEntry<String>>[onA])).problems,
      <CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(onA),
        const CalendarScheduleCapacityRefused(stylistA, 1),
      ],
    );
    expect(
      checkThrough(
        CalendarBookingReader<String>.of(
          const <CalendarEntry<String>>[],
          first: dayBefore,
          last: dayBefore,
        ),
      ).problems,
      <CalendarScheduleProblem>[CalendarScheduleUnreadDays(day, day)],
    );
  });

  test("OL9 under NoOverlapsPolicy firstSlot reading a reader that has read "
      "the day takes the slot it takes with none, and createSlotOn under a "
      "per-pair policy holds the first slot whose sharing entries it "
      "allows", () {
    final rules = rulesOf(const NoOverlapsPolicy<String>());
    final early = booking("early", at(0), at(1), const <CalendarResource>{});
    final entries = <CalendarEntry<String>>[early];
    final start = rules.createStartOn(day, earlier);
    final unread = rules.firstSlot(start, clearOf: entries);
    // Setup sanity: the entry keeps the day's first slot from the create.
    expect(unread?.start, at(1));
    expect(
      rules.firstSlot(
        start,
        clearOf: entries,
        booked: CalendarBookingReader<String>.of(
          entries,
          first: day,
          last: day,
        ),
      ),
      unread,
    );

    final perPair = rulesOf(HostOverlaps());
    final held = perPair.createSlotOn(
      day,
      earlier,
      entries: <CalendarEntry<String>>[
        booking("stored", at(0), at(12), <CalendarResource>{roomA}),
        booking("allowed", at(12), DateTime(2026, 12, 8), <CalendarResource>{
          roomA,
        }),
      ],
      resources: <CalendarResource>{roomA},
    );
    expect(held, (start: at(12), end: at(12, 15)));
  });

  test("OL10 firstSlot asked as Agenda's gap row asks it, told the time and "
      "reading the store, builds as many candidates as it does over the "
      "policy's own overlap asks, examines the room's day once in its walk, "
      "and sorts its read once", () {
    final store = ol10Store();
    final cases =
        <
          String,
          ({
            CalendarEditPolicy<String> policy,
            DateTime slot,
            int candidates,
            int visits,
          })
        >{
          "no overlaps": (
            policy: _noOverlaps,
            slot: at(3),
            candidates: 12,
            visits: 0,
          ),
          "per room": (policy: _perRoom, slot: at(1), candidates: 4, visits: 1),
          "no overlaps and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              _noOverlaps,
              CalendarCapacityRule<String, Room>(capacity: 1),
            ]),
            slot: at(3),
            candidates: 13,
            visits: 1,
          ),
          "per room and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              _perRoom,
              CalendarCapacityRule<String, Room>(capacity: 1),
            ]),
            slot: at(1),
            candidates: 5,
            visits: 2,
          ),
        };
    for (final MapEntry(key: name, value: expected) in cases.entries) {
      final rules = rulesOf(expected.policy);
      final earliest = rules.earliestStartOn(day, earlier);
      final shown = store.entriesOn(day).map((shown) {
        return shown.entry;
      });
      final candidates = debugOverlapCandidateCount;
      final visits = debugBookedEntryVisitCount;
      final timelines = debugSlotWalkTimelineCount;
      final slot = rules.firstSlot(
        earliest,
        clearOf: shown,
        resources: <CalendarResource>{roomA},
        booked: store,
        now: earlier,
      );
      expect(slot?.start, expected.slot, reason: name);
      expect(
        debugOverlapCandidateCount - candidates,
        expected.candidates,
        reason: name,
      );
      expect(
        debugBookedEntryVisitCount - visits,
        expected.visits,
        reason: name,
      );
      // One timeline per walk, built at its second slot reaching the entry
      // test.
      expect(debugSlotWalkTimelineCount - timelines, 1, reason: name);
    }
  });

  test("OL13 firstSlot asked from the gap after the day's entries, as "
      "Agenda's gap row asks it, answers its first slot, building a candidate "
      "only for the capacity rule and examining the room's day once at most, "
      "and builds no timeline", () {
    final store = ol10Store();
    final cases =
        <
          String,
          ({CalendarEditPolicy<String> policy, int candidates, int visits})
        >{
          "no overlaps": (policy: _noOverlaps, candidates: 0, visits: 0),
          "per room": (policy: _perRoom, candidates: 0, visits: 1),
          "no overlaps and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              _noOverlaps,
              CalendarCapacityRule<String, Room>(capacity: 1),
            ]),
            candidates: 1,
            visits: 1,
          ),
          "per room and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              _perRoom,
              CalendarCapacityRule<String, Room>(capacity: 1),
            ]),
            candidates: 1,
            visits: 2,
          ),
        };
    for (final MapEntry(key: name, value: expected) in cases.entries) {
      final rules = rulesOf(expected.policy);
      final earliest = rules.earliestStartOn(day, earlier);
      final shown = store.entriesOn(day).map((shown) {
        return shown.entry;
      });
      final candidates = debugOverlapCandidateCount;
      final visits = debugBookedEntryVisitCount;
      final timelines = debugSlotWalkTimelineCount;
      final slot = rules.firstSlot(
        earliest,
        clearOf: shown,
        from: 3 * 60,
        until: CalendarDates.minutesPerDay,
        resources: <CalendarResource>{roomA},
        booked: store,
        now: earlier,
      );
      expect(slot, (start: at(3), end: at(3, 15)), reason: name);
      expect(
        debugOverlapCandidateCount - candidates,
        expected.candidates,
        reason: name,
      );
      expect(
        debugBookedEntryVisitCount - visits,
        expected.visits,
        reason: name,
      );
      expect(debugSlotWalkTimelineCount - timelines, 0, reason: name);
    }
  });

  test("OL11 the shared booking path drops another rule's unread days equal "
      "to the overlap rule's, and keeps the other rules' equal ones", () {
    final reader = CalendarBookingReader<String>.of(
      const <CalendarEntry<String>>[],
      first: dayBefore,
      last: dayBefore,
    );
    final rules = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarCapacityRule<String, Stylist>(capacity: 1),
      ]),
    );
    // Setup sanity: the rules ask an overlap rule beside the capacity rule.
    expect(rules.overlapRule, isNotNull);
    expect(rules.otherBookingRules, hasLength(1));
    expect(
      rules
          .bookingAnswerOf(
            create(at(10), at(11), <CalendarResource>{stylistA}),
            reader,
            earlier,
          )
          .refusals,
      <CalendarScheduleProblem>[CalendarScheduleUnreadDays(day, day)],
    );

    final twoCapacities = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        CalendarCapacityRule<String, Stylist>(capacity: 1),
        CalendarCapacityRule<String, Room>(capacity: 1),
      ]),
    );
    expect(
      twoCapacities
          .bookingAnswerOf(
            create(at(10), at(11), <CalendarResource>{stylistA, roomA}),
            reader,
            earlier,
          )
          .refusals,
      <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(day, day),
        CalendarScheduleUnreadDays(day, day),
      ],
    );
  });

  test("OL12 under NoOverlapsPolicy the check of a change and of a create "
      "running into a day its reader has not read lists the unread days and "
      "then the refused overlap of the day read, and bookingAnswerOf the "
      "unread days alone", () {
    final rules = rulesOf(const NoOverlapsPolicy<String>());
    final nextDay = CalendarDates.addDays(day, 1);
    final moved = booking("moved", at(14), at(15), <CalendarResource>{roomA});
    final reader = CalendarBookingReader<String>.of(
      <CalendarEntry<String>>[stored, moved],
      first: day,
      last: day,
    );
    // Setup sanity: the reader has read the day and not the next.
    expect(reader.isRead(day), isTrue);
    expect(reader.isRead(nextDay), isFalse);
    final start = at(10, 30);
    final end = DateTime(2026, 12, 8, 0, 30);
    final schedule = CalendarSchedule.of(start, end, isAllDay: false);
    final cases =
        <
          ({
            String name,
            CalendarScheduleCheck<String> check,
            CalendarOverlapCandidate<String> candidate,
          })
        >[
          (
            name: "the move of moved",
            check: CalendarScheduleCheck<String>(
              schedule: schedule,
              rules: rules,
              now: earlier,
              others: <CalendarEntry<String>>[stored, moved],
              entry: moved,
              booked: reader,
            ),
            candidate: CalendarOverlapCandidate<String>(
              start: start,
              end: end,
              entry: moved,
            ),
          ),
          (
            name: "a create on Room a",
            check: CalendarScheduleCheck<String>(
              schedule: schedule,
              rules: rules,
              now: earlier,
              others: <CalendarEntry<String>>[stored],
              resources: <CalendarResource>{roomA},
              booked: reader,
            ),
            candidate: create(start, end, <CalendarResource>{roomA}),
          ),
        ];
    for (final (:name, :check, :candidate) in cases) {
      // Setup sanity: the check's overlaps are the stored entry alone, the
      // change's leaving out the entry it moves by its id.
      expect(check.overlaps, <CalendarEntry<String>>[stored], reason: name);
      expect(check.problems, <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(nextDay, nextDay),
        CalendarScheduleOverlapRefused<String>(stored),
      ], reason: name);
      expect(
        rules.bookingAnswerOf(candidate, reader, earlier).refusals,
        <CalendarScheduleProblem>[CalendarScheduleUnreadDays(nextDay, nextDay)],
        reason: name,
      );
    }
  });

  test("OL14 on a clock going back across midnight the check of a "
      "later-pass create lists the refused overlap of an entry of the next "
      "day alone", () {
    // St. John's goes back from 00:01 NDT on 2010-11-07, 02:31Z, to 23:01
    // NST of Nov 6, and reads Nov 7's 00:00 again at 03:30Z.
    final stJohns = tz.getLocation("America/St_Johns");
    DateTime inStJohns(int hour, int minute) {
      return tz.TZDateTime.from(
        DateTime.utc(2010, 11, 7, hour, minute),
        stJohns,
      );
    }

    final nov6 = CalendarDates.dayNumber(DateTime(2010, 11, 6));
    final nov7 = CalendarDates.dayNumber(DateTime(2010, 11, 7));
    // From Nov 7's day start to 01:00 there, booked on Room a.
    final next = booking(
      "next",
      inStJohns(2, 30),
      inStJohns(4, 30),
      <CalendarResource>{roomA},
    );
    // Nov 6's 23:15 to 23:30 in the later pass of the stretch it repeats.
    final start = inStJohns(2, 45);
    final end = inStJohns(3, 0);
    // Setup sanity: next's days are Nov 7 alone, and the create's Nov 6
    // alone, so no day of the create's times holds a part of next.
    expect(CalendarDates.dayNumber(next.start), nov7);
    expect(CalendarDates.lastDayNumberOf(next.start, next.end), nov7);
    expect(CalendarDates.dayNumber(start), nov6);
    expect(CalendarDates.lastDayNumberOf(start, end), nov6);
    final now = CalendarNow(
      time: tz.TZDateTime(stJohns, 2010, 11, 1, 12),
      today: tz.TZDateTime(stJohns, 2010, 11, 1),
    );
    final cases =
        <
          ({CalendarEditPolicy<String> policy, Set<CalendarResource> resources})
        >[
          (
            policy: const NoOverlapsPolicy<String>(),
            resources: const <CalendarResource>{},
          ),
          (
            policy: const NoResourceOverlapsPolicy<String, Room>(),
            resources: <CalendarResource>{roomA},
          ),
        ];
    for (final (:policy, :resources) in cases) {
      final check = CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(start, end, isAllDay: false),
        rules: rulesOf(policy),
        now: now,
        others: <CalendarEntry<String>>[next],
        resources: resources,
      );
      expect(check.overlaps, <CalendarEntry<String>>[next], reason: "$policy");
      expect(check.problems, <CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(next),
      ], reason: "$policy");
    }
  });

  test("OL15 under NoOverlapsPolicy a check given no booked reader and no "
      "other booking rule builds no candidate where it shares time with no "
      "entry, and one where it does", () {
    final rules = rulesOf(const NoOverlapsPolicy<String>());
    // Setup sanity: the overlap rule is the rules' one booking rule.
    expect(rules.overlapRule, isNotNull);
    expect(rules.otherBookingRules, isEmpty);
    CalendarScheduleCheck<String> checkOf(DateTime start, DateTime end) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(start, end, isAllDay: false),
        rules: rules,
        now: earlier,
        others: <CalendarEntry<String>>[stored],
        resources: <CalendarResource>{roomA},
      );
    }

    var before = debugOverlapCandidateCount;
    final free = checkOf(at(14), at(15));
    expect(free.overlaps, isEmpty);
    expect(free.problems, isEmpty);
    expect(debugOverlapCandidateCount - before, 0);

    // Setup sanity: the counter moves for the check's candidate.
    before = debugOverlapCandidateCount;
    final shared = checkOf(at(10, 30), at(11, 30));
    expect(shared.overlaps, <CalendarEntry<String>>[stored]);
    expect(shared.problems, <CalendarScheduleProblem>[
      CalendarScheduleOverlapRefused<String>(stored),
    ]);
    expect(debugOverlapCandidateCount - before, 1);
  });
}
