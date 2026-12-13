/// The overlap rule: the booking rule the overlap policies surface, which
/// the edit rules ask, one over their policy and first, through the booking
/// path's unread-day guard, so `admitsBooking`, `bookingAnswerOf`, the
/// schedule check and `firstSlot` answer overlaps through it.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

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

void main() {
  test("OL1 rules over the per-resource policy alone list one booking rule, "
      "and bookingAnswerOf refuses a create sharing the stored entry's room "
      "and time, and admits one on another room or on none", () {
    final rules = rulesOf(const NoResourceOverlapsPolicy<String, Room>());
    final store = storeOf(<CalendarEntry<String>>[stored]);
    expect(rules.bookingRules, hasLength(1));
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
  }, skip: true);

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
  }, skip: true);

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
  }, skip: true);

  test("OL10 firstSlot asked as Agenda's gap row asks it, told the time and "
      "reading the store, builds as many candidates and examines as many "
      "booked entries as it does over the policy's own overlap asks", () {
    final store = storeOf(<CalendarEntry<String>>[
      booking("onA", at(0), at(1), <CalendarResource>{roomA}),
      booking("onB", at(1), at(2), <CalendarResource>{roomB}),
      booking("nobody", at(2), at(3), const <CalendarResource>{}),
    ]);
    final capacity = CalendarCapacityRule<String, Room>(capacity: 1);
    const perRoom = NoResourceOverlapsPolicy<String, Room>();
    const noOverlaps = NoOverlapsPolicy<String>();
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
            policy: noOverlaps,
            slot: at(3),
            candidates: 12,
            visits: 0,
          ),
          "per room": (
            policy: perRoom,
            slot: at(1),
            candidates: 4,
            visits: 5,
          ),
          "no overlaps and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              noOverlaps,
              capacity,
            ]),
            slot: at(3),
            candidates: 13,
            visits: 1,
          ),
          "per room and a capacity": (
            policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              perRoom,
              capacity,
            ]),
            slot: at(1),
            candidates: 5,
            visits: 6,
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
      expect(debugBookedEntryVisitCount - visits, expected.visits, reason: name);
    }
  });
}
