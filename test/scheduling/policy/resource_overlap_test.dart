/// The per-resource conflict policy: two entries conflict only where they
/// share a resource of its kind, in the schedule check, the first slot a
/// create takes and a long press's slot, with the overlap rule unchanged
/// under NoOverlapsPolicy.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/history_lock_policy.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import 'booking_doubles.dart';

/// A Tuesday.
final DateTime tuesday = DateTime(2026, 4, 21);

/// 07:00 on the Monday before [tuesday], so no rule of time limits a
/// change on [tuesday].
final CalendarNow mondayMorning = CalendarNow(
  time: DateTime(2026, 4, 20, 7),
  today: DateTime(2026, 4, 20),
);

/// The per-resource policy over every kind.
const CalendarEditPolicy<String> byResource = NoResourceOverlapsPolicy();

/// [hour]:[minute] on [tuesday].
DateTime at(int hour, [int minute = 0]) {
  return DateTime(2026, 4, 21, hour, minute);
}

/// An entry [id] on [tuesday] from [start] to [end], booked on
/// [resources].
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

/// The rules of [policy] in 08:00 to 18:00 and slots of [slotMinutes].
CalendarEditRules<String> rulesOf(
  CalendarEditPolicy<String> policy, {
  int slotMinutes = 60,
}) {
  return CalendarEditRules<String>(
    policy: policy,
    hours: CalendarDayHours(8 * 60, 18 * 60),
    slotMinutes: slotMinutes,
  );
}

/// A store holding [entries], disposed at the test's end.
MemoryCalendarStore<String> storeOf(List<CalendarEntry<String>> entries) {
  final store = MemoryCalendarStore<String>(entries: entries);
  addTearDown(store.dispose);
  return store;
}

/// The overlaps [CalendarScheduleCheck.problems] refuses.
List<CalendarEntry<String>> refusedOf(CalendarScheduleCheck<String> check) {
  return <CalendarEntry<String>>[
    for (final problem in check.problems)
      if (problem is CalendarScheduleOverlapRefused<String>) problem.other,
  ];
}

/// The start of the slot [rules]' [CalendarEditRules.firstSlot] gives a
/// create on [tuesday] from 10:00 booking [resources], over [clearOf] and,
/// where given, through [booked].
DateTime? firstSlotFromTen(
  CalendarEditRules<String> rules, {
  required Set<CalendarResource> resources,
  List<CalendarEntry<String>> clearOf = const <CalendarEntry<String>>[],
  CalendarBookingReader<String>? booked,
}) {
  return rules
      .firstSlot(
        CalendarEarliestStart(tuesday, tuesday),
        clearOf: clearOf,
        from: 10 * 60,
        resources: resources,
        booked: booked,
      )
      ?.start;
}

void main() {
  // The entry on A from 10:00 to 11:00 that a change to 10:30 to 11:30
  // shares time with, and the stored entry the change moves.
  final onA = booking("on-a", at(10), at(11), <CalendarResource>{stylistA});
  final moved = booking("moved", at(14), at(15), <CalendarResource>{stylistA});
  final change = CalendarSchedule.of(at(10, 30), at(11, 30), isAllDay: false);
  final others = <String, CalendarEntry<String>>{
    "A": booking("other", at(10), at(11), <CalendarResource>{stylistA}),
    "A and B": booking("other", at(10), at(11), <CalendarResource>{
      stylistA,
      stylistB,
    }),
    "B": booking("other", at(10), at(11), <CalendarResource>{stylistB}),
    "none": booking("other", at(10), at(11), <CalendarResource>{}),
  };

  test("RO1 under the per-resource policy a change sharing time with an "
      "entry on its own stylist, alone or beside another, is refused, and "
      "one sharing it with an entry on another stylist or on none is "
      "admitted, read from the others and through a store", () {
    expect(
      refusedOf(
        CalendarScheduleCheck<String>(
          schedule: change,
          rules: rulesOf(byResource),
          now: mondayMorning,
          others: <CalendarEntry<String>>[onA],
          entry: moved,
        ),
      ),
      <CalendarEntry<String>>[onA],
    );
    for (final MapEntry(key: name, value: other) in others.entries) {
      final refused = name.startsWith("A");
      final fromOthers = CalendarScheduleCheck<String>(
        schedule: change,
        rules: rulesOf(byResource),
        now: mondayMorning,
        others: <CalendarEntry<String>>[other],
        entry: moved,
      );
      final throughStore = CalendarScheduleCheck<String>(
        schedule: change,
        rules: rulesOf(byResource),
        now: mondayMorning,
        others: <CalendarEntry<String>>[other],
        entry: moved,
        booked: storeOf(<CalendarEntry<String>>[other, moved]),
      );
      for (final check in <CalendarScheduleCheck<String>>[
        fromOthers,
        throughStore,
      ]) {
        expect(
          refusedOf(check),
          refused ? <CalendarEntry<String>>[other] : isEmpty,
          reason: name,
        );
        expect(check.admitted, !refused, reason: name);
      }
    }
  });

  test("RO2 under the per-resource policy the first slot from 10:00 is "
      "11:00 for a create on A past A's entry, and 10:00 for one on B or on "
      "none, from the entries given and through a store", () {
    final rules = rulesOf(byResource);
    final booked = storeOf(<CalendarEntry<String>>[onA]);
    for (final reader in <CalendarBookingReader<String>?>[null, booked]) {
      final clearOf = reader == null
          ? <CalendarEntry<String>>[onA]
          : const <CalendarEntry<String>>[];
      final how = reader == null ? "clearOf" : "booked";
      expect(
        firstSlotFromTen(
          rules,
          resources: <CalendarResource>{stylistA},
          clearOf: clearOf,
          booked: reader,
        ),
        at(11),
        reason: how,
      );
      expect(
        firstSlotFromTen(
          rules,
          resources: <CalendarResource>{stylistB},
          clearOf: clearOf,
          booked: reader,
        ),
        at(10),
        reason: how,
      );
      expect(
        firstSlotFromTen(
          rules,
          resources: <CalendarResource>{},
          clearOf: clearOf,
          booked: reader,
        ),
        at(10),
        reason: how,
      );
    }
  });

  test("RO3 under NoOverlapsPolicy every change sharing time is refused and "
      "every create moves past the entry, whatever the resources", () {
    const noOverlaps = NoOverlapsPolicy<String>();
    for (final MapEntry(key: name, value: other) in others.entries) {
      final check = CalendarScheduleCheck<String>(
        schedule: change,
        rules: rulesOf(noOverlaps),
        now: mondayMorning,
        others: <CalendarEntry<String>>[other],
        entry: moved,
        booked: storeOf(<CalendarEntry<String>>[other, moved]),
      );
      expect(refusedOf(check), <CalendarEntry<String>>[other], reason: name);
    }
    final rules = rulesOf(noOverlaps);
    for (final resources in <Set<CalendarResource>>[
      <CalendarResource>{stylistA},
      <CalendarResource>{stylistB},
      <CalendarResource>{},
    ]) {
      expect(
        firstSlotFromTen(
          rules,
          resources: resources,
          clearOf: <CalendarEntry<String>>[onA],
        ),
        at(11),
        reason: "$resources",
      );
      expect(
        firstSlotFromTen(
          rules,
          resources: resources,
          clearOf: <CalendarEntry<String>>[onA],
          booked: storeOf(<CalendarEntry<String>>[onA]),
        ),
        at(11),
        reason: "$resources through a store",
      );
    }
  });

  test("RO4 refusesOverlapsByResource is false for the module's other "
      "policies and true for the per-resource one, and all answers it "
      "only where every policy forbidding overlaps does; the policy's kind "
      "decides which shared resource refuses; and a candidate's resources "
      "default to its entry's, in its equality and string", () {
    expect(
      const UnrestrictedEditPolicy<String>().refusesOverlapsByResource,
      isFalse,
    );
    expect(const NoOverlapsPolicy<String>().refusesOverlapsByResource, isFalse);
    expect(HistoryLockPolicy<String>().refusesOverlapsByResource, isFalse);
    expect(byResource.refusesOverlapsByResource, isTrue);
    expect(byResource.allowsOverlaps, isFalse);
    expect(byResource.refusesEveryOverlap, isFalse);
    expect(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        HistoryLockPolicy<String>(),
        byResource,
      ]).refusesOverlapsByResource,
      isTrue,
    );
    expect(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        byResource,
        const NoOverlapsPolicy<String>(),
      ]).refusesOverlapsByResource,
      isFalse,
    );
    expect(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const UnrestrictedEditPolicy<String>(),
      ]).refusesOverlapsByResource,
      isFalse,
    );
    expect(
      CalendarEditPolicy<String>.all(
        <CalendarEditPolicy<String>>[],
      ).refusesOverlapsByResource,
      isFalse,
    );

    // The policy's kind: a stylist policy refuses a pair sharing a stylist
    // and allows one sharing only a room; one of every kind refuses both.
    const stylists = NoResourceOverlapsPolicy<String, Stylist>();
    final roomOnly = booking("room", at(10), at(11), <CalendarResource>{
      const Room("1"),
    });
    final stylistAndRoom = CalendarOverlapCandidate<String>(
      start: at(10),
      end: at(11),
      resources: <CalendarResource>{stylistA, const Room("1")},
    );
    expect(stylists.mayOverlap(stylistAndRoom, onA), isFalse);
    expect(stylists.mayOverlap(stylistAndRoom, roomOnly), isTrue);
    expect(byResource.mayOverlap(stylistAndRoom, onA), isFalse);
    expect(byResource.mayOverlap(stylistAndRoom, roomOnly), isFalse);
    // A room of the stylist's id is another resource.
    expect(
      byResource.mayOverlap(
        stylistAndRoom,
        booking("room-a", at(10), at(11), <CalendarResource>{const Room("a")}),
      ),
      isTrue,
    );
    expect(stylists, const NoResourceOverlapsPolicy<String, Stylist>());
    expect(stylists, isNot(byResource));
    expect(stylists.toString(), "NoResourceOverlapsPolicy<Stylist>()");
    expect(
      byResource.toString(),
      "NoResourceOverlapsPolicy<CalendarResource>()",
    );

    // The candidate's resources.
    final ofEntry = CalendarOverlapCandidate<String>(
      start: at(10, 30),
      end: at(11, 30),
      entry: moved,
    );
    expect(ofEntry.resources, <CalendarResource>{stylistA});
    final given = CalendarOverlapCandidate<String>(
      start: at(10, 30),
      end: at(11, 30),
      entry: moved,
      resources: <CalendarResource>{stylistB},
    );
    expect(given.resources, <CalendarResource>{stylistB});
    expect(
      CalendarOverlapCandidate<String>(start: at(10), end: at(11)).resources,
      isEmpty,
    );
    expect(given, isNot(ofEntry));
    expect(
      CalendarOverlapCandidate<String>(
        start: at(10, 30),
        end: at(11, 30),
        entry: moved,
        resources: <CalendarResource>{stylistA},
      ),
      ofEntry,
    );
    expect(
      CalendarOverlapCandidate<String>(
        start: at(10),
        end: at(11),
        resources: <CalendarResource>{stylistA},
      ),
      isNot(CalendarOverlapCandidate<String>(start: at(10), end: at(11))),
    );
    expect(
      CalendarOverlapCandidate<String>(start: at(10), end: at(11)).toString(),
      "CalendarOverlapCandidate(2026-04-21 10:00 to 2026-04-21 11:00, "
      "a create)",
    );
    expect(
      CalendarOverlapCandidate<String>(
        start: at(10),
        end: at(11),
        resources: <CalendarResource>{stylistB},
      ).toString(),
      "CalendarOverlapCandidate(2026-04-21 10:00 to 2026-04-21 11:00, "
      "a create, booked on {Stylist(b)})",
    );
  });

  test("RO5 a long press's slot under the per-resource policy, a B entry "
      "holding the day's first slots and an A entry the first of them, is "
      "for a create on A the first slot free of A's entries, which the B "
      "entry shares, and with no resources the day's first slot", () {
    final rules = rulesOf(byResource);
    final entries = <CalendarEntry<String>>[
      booking("b", at(8), at(10), <CalendarResource>{stylistB}),
      booking("a", at(8), at(9), <CalendarResource>{stylistA}),
    ];
    final booked = storeOf(entries);
    for (final reader in <CalendarBookingReader<String>?>[null, booked]) {
      final how = reader == null ? "entries" : "booked";
      expect(
        rules
            .createSlotOn(
              tuesday,
              mondayMorning,
              entries: entries,
              resources: <CalendarResource>{stylistA},
              booked: reader,
            )
            ?.start,
        at(9),
        reason: how,
      );
      expect(
        rules
            .createSlotOn(
              tuesday,
              mondayMorning,
              entries: entries,
              booked: reader,
            )
            ?.start,
        at(8),
        reason: how,
      );
    }
  });

  test("RO6 for a change on A the check's overlaps and next free range read "
      "only A's entries, and withSchedule keeps its resources and its "
      "reader", () {
    final onB = booking("on-b", at(12), at(13), <CalendarResource>{stylistB});
    final elevenOnA = booking("on-a", at(11), at(12), <CalendarResource>{
      stylistA,
    });
    final bAtEleven = booking("b-11", at(11), at(12), <CalendarResource>{
      stylistB,
    });
    final entries = <CalendarEntry<String>>[elevenOnA, bAtEleven, onB];
    final store = storeOf(entries);
    final schedule = CalendarSchedule.of(at(11), at(12), isAllDay: false);
    for (final reader in <CalendarBookingReader<String>?>[null, store]) {
      final how = reader == null ? "others" : "booked";
      final check = CalendarScheduleCheck<String>(
        schedule: schedule,
        rules: rulesOf(byResource, slotMinutes: 15),
        now: mondayMorning,
        others: entries,
        resources: <CalendarResource>{stylistA},
        booked: reader,
      );
      expect(check.resources, <CalendarResource>{stylistA}, reason: how);
      expect(check.overlaps, <CalendarEntry<String>>[elevenOnA], reason: how);
      // 12:00 to 13:00, which B's entry shares and A's leaves free.
      expect(
        check.nextFree,
        CalendarSchedule.of(at(12), at(13), isAllDay: false),
        reason: how,
      );
      final next = check.withSchedule(
        CalendarSchedule.of(at(12), at(13), isAllDay: false),
      );
      expect(next.resources, <CalendarResource>{stylistA}, reason: how);
      expect(identical(next.booked, reader), isTrue, reason: how);
      expect(next.overlaps, isEmpty, reason: how);
    }
    // A stored entry's check books its resources unless given others.
    final storedCheck = CalendarScheduleCheck<String>(
      schedule: schedule,
      rules: rulesOf(byResource, slotMinutes: 15),
      now: mondayMorning,
      others: entries,
      entry: moved,
    );
    expect(storedCheck.resources, <CalendarResource>{stylistA});
    expect(storedCheck.overlaps, <CalendarEntry<String>>[elevenOnA]);
    expect(
      CalendarScheduleCheck<String>(
        schedule: schedule,
        rules: rulesOf(byResource, slotMinutes: 15),
        now: mondayMorning,
        others: entries,
      ).overlaps,
      isEmpty,
    );
  });
}
