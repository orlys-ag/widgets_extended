/// The per-resource conflict policy: two entries conflict only where they
/// share a resource of its kind, alone and combined with a policy that
/// does not read by resource, in the schedule check, the first slot a
/// create takes and a long press's slot, with the overlap rule unchanged
/// under NoOverlapsPolicy.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/history_lock_policy.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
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

/// A policy that forbids overlaps and lets every pair share time, keeping
/// [CalendarEditPolicy.refusesOverlapsByResource]'s default, false.
/// Compared by identity.
final class _AllowsEveryPair extends CalendarEditPolicy<String> {
  const _AllowsEveryPair();

  @override
  bool get allowsOverlaps {
    return false;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    return true;
  }
}

/// [byResource] combined with [_AllowsEveryPair]: its
/// [CalendarEditPolicy.refusesOverlapsByResource] is false, so its askers
/// ask [byResource]'s [CalendarEditPolicy.mayOverlap] about every entry
/// sharing the time, whatever its resources.
final CalendarEditPolicy<String> combined = CalendarEditPolicy<String>.all(
  const <CalendarEditPolicy<String>>[byResource, _AllowsEveryPair()],
);

/// The resource sets the tests book, by name; the first two hold A.
final Map<String, Set<CalendarResource>> resourceSets =
    <String, Set<CalendarResource>>{
      "A": <CalendarResource>{stylistA},
      "A and B": <CalendarResource>{stylistA, stylistB},
      "B": <CalendarResource>{stylistB},
      "none": <CalendarResource>{},
    };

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

/// A data source holding [entries], which answers each read in a later
/// microtask with the entries that have a part in its days.
final class _DaySource implements CalendarDataSource<String> {
  _DaySource(this.entries);

  final List<CalendarEntry<String>> entries;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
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

/// The overlaps [CalendarScheduleCheck.problems] refuses.
List<CalendarEntry<String>> refusedOf(CalendarScheduleCheck<String> check) {
  return <CalendarEntry<String>>[
    for (final problem in check.problems)
      if (problem is CalendarScheduleOverlapRefused<String>) problem.other,
  ];
}

/// The check under [policy] of a change to 10:30-11:30 on [tuesday] of
/// [stored], or where it is null of a create booking [resources], against
/// [others] and, where given, through [booked].
CalendarScheduleCheck<String> checkAtTenThirty(
  CalendarEditPolicy<String> policy, {
  CalendarEntry<String>? stored,
  Set<CalendarResource>? resources,
  Iterable<CalendarEntry<String>> others = const <CalendarEntry<String>>[],
  CalendarBookingReader<String>? booked,
}) {
  return CalendarScheduleCheck<String>(
    schedule: CalendarSchedule.of(at(10, 30), at(11, 30), isAllDay: false),
    rules: rulesOf(policy),
    now: mondayMorning,
    others: others,
    entry: stored,
    resources: resources,
    booked: booked,
  );
}

/// Expects [check] to refuse its overlap with [other] alone where
/// [refused], and to admit its schedule otherwise.
void expectRefusal(
  CalendarScheduleCheck<String> check,
  CalendarEntry<String> other, {
  required bool refused,
  required String reason,
}) {
  expect(
    refusedOf(check),
    refused ? <CalendarEntry<String>>[other] : isEmpty,
    reason: reason,
  );
  expect(check.admitted, !refused, reason: reason);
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
  // shares time with, and a stored entry on A away from that time.
  final onA = booking("on-a", at(10), at(11), <CalendarResource>{stylistA});
  final moved = booking("moved", at(14), at(15), <CalendarResource>{stylistA});
  // The eight changes to 10:30-11:30, each of a stored entry whose stored
  // times, 11:00 to 12:00, share that time: of an entry booked on each set
  // over the entry on A, and of an entry on A over an entry from 10:00 to
  // 11:00 booked on each set. Those sharing A are refused under the
  // per-resource policy.
  final changes =
      <
        ({
          String name,
          CalendarEntry<String> stored,
          CalendarEntry<String> other,
          bool refused,
        })
      >[
        for (final MapEntry(key: name, value: resources)
            in resourceSets.entries)
          (
            name: "a change on $name over A's entry",
            stored: booking("stored", at(11), at(12), resources),
            other: onA,
            refused: name.startsWith("A"),
          ),
        for (final MapEntry(key: name, value: resources)
            in resourceSets.entries)
          (
            name: "a change on A over an entry on $name",
            stored: booking("stored", at(11), at(12), <CalendarResource>{
              stylistA,
            }),
            other: booking("other", at(10), at(11), resources),
            refused: name.startsWith("A"),
          ),
      ];

  test("RO1 under the per-resource policy a change or a create sharing time "
      "with an entry on its own stylist, alone or beside another, is refused, "
      "and one sharing it with an entry on another stylist or on none is "
      "admitted, read from the others and through a store, the stored entry "
      "left out at its stored times; the same answers from the others under "
      "a combination that does not read by resource", () {
    // Setup sanity: the policy alone reads by resource and the combination
    // does not.
    expect(rulesOf(byResource).refusesOverlapsByResource, isTrue);
    expect(rulesOf(combined).refusesOverlapsByResource, isFalse);
    for (final (:name, :stored, :other, :refused) in changes) {
      final entries = <CalendarEntry<String>>[other, stored];
      expectRefusal(
        checkAtTenThirty(byResource, stored: stored, others: entries),
        other,
        refused: refused,
        reason: "$name, from the others",
      );
      expectRefusal(
        checkAtTenThirty(byResource, stored: stored, booked: storeOf(entries)),
        other,
        refused: refused,
        reason: "$name, through a store",
      );
      expectRefusal(
        checkAtTenThirty(combined, stored: stored, others: entries),
        other,
        refused: refused,
        reason: "$name, combined",
      );
    }
    // A create books the resources it is given.
    for (final MapEntry(key: name, value: resources) in resourceSets.entries) {
      final refused = name.startsWith("A");
      expectRefusal(
        checkAtTenThirty(
          byResource,
          resources: resources,
          others: <CalendarEntry<String>>[onA],
        ),
        onA,
        refused: refused,
        reason: "a create on $name, from the others",
      );
      expectRefusal(
        checkAtTenThirty(
          byResource,
          resources: resources,
          booked: storeOf(<CalendarEntry<String>>[onA]),
        ),
        onA,
        refused: refused,
        reason: "a create on $name, through a store",
      );
      expectRefusal(
        checkAtTenThirty(
          combined,
          resources: resources,
          others: <CalendarEntry<String>>[onA],
        ),
        onA,
        refused: refused,
        reason: "a create on $name, combined",
      );
    }
  });

  test("RO2 under the per-resource policy the first slot from 10:00 is "
      "11:00 for a create on A past A's entry, and 10:00 for one on B or on "
      "none, from the entries given and through a store; under a "
      "combination that does not read by resource, over an entry on A every "
      "slot shares, it is 10:00 for a create on B or on none, and none for "
      "one on A", () {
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

    final tenToSix = booking("ten-to-six", at(10), at(18), <CalendarResource>{
      stylistA,
    });
    // Setup sanity: every slot from 10:00 in the hours shares its time.
    expect(
      firstSlotFromTen(
        rulesOf(const NoOverlapsPolicy<String>()),
        resources: <CalendarResource>{},
        clearOf: <CalendarEntry<String>>[tenToSix],
      ),
      isNull,
    );
    for (final MapEntry(key: name, value: resources) in resourceSets.entries) {
      expect(
        firstSlotFromTen(
          rulesOf(combined),
          resources: resources,
          clearOf: <CalendarEntry<String>>[tenToSix],
        ),
        name.startsWith("A") ? isNull : at(10),
        reason: name,
      );
    }
  });

  test("RO3 under NoOverlapsPolicy every change and create sharing time is "
      "refused, read from the others whether or not a store is given, and "
      "every create moves past the entry, whatever the resources", () {
    final noOverlaps = rulesOf(const NoOverlapsPolicy<String>());
    for (final (:name, :stored, :other, refused: _) in changes) {
      final entries = <CalendarEntry<String>>[other, stored];
      expectRefusal(
        checkAtTenThirty(noOverlaps.policy, stored: stored, others: entries),
        other,
        refused: true,
        reason: name,
      );
      // The others stay what the check reads, beside a store holding none
      // of them.
      expectRefusal(
        checkAtTenThirty(
          noOverlaps.policy,
          stored: stored,
          others: entries,
          booked: storeOf(const <CalendarEntry<String>>[]),
        ),
        other,
        refused: true,
        reason: "$name, beside a store",
      );
    }
    for (final MapEntry(key: name, value: resources) in resourceSets.entries) {
      expectRefusal(
        checkAtTenThirty(
          noOverlaps.policy,
          resources: resources,
          others: <CalendarEntry<String>>[onA],
        ),
        onA,
        refused: true,
        reason: "a create on $name",
      );
      expect(
        firstSlotFromTen(
          noOverlaps,
          resources: resources,
          clearOf: <CalendarEntry<String>>[onA],
        ),
        at(11),
        reason: "a create on $name",
      );
    }
  });

  test("RO4 refusesOverlapsByResource is false for the module's other "
      "policies and true for the per-resource one, and all answers it "
      "only where every policy forbidding overlaps does; the policy's kind "
      "decides which shared resource refuses, and asked directly it lets a "
      "side booked on no resource share time; and a candidate's resources "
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
    // Asked directly, each lets a side booked on no resource share time.
    final createOnNone = CalendarOverlapCandidate<String>(
      start: at(10),
      end: at(11),
    );
    final createOnA = CalendarOverlapCandidate<String>(
      start: at(10),
      end: at(11),
      resources: <CalendarResource>{stylistA},
    );
    final onNone = booking("none", at(10), at(11), <CalendarResource>{});
    for (final policy in <CalendarEditPolicy<String>>[stylists, byResource]) {
      expect(policy.mayOverlap(createOnNone, onA), isTrue, reason: "$policy");
      expect(policy.mayOverlap(createOnA, onNone), isTrue, reason: "$policy");
    }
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
      "only A's entries, never the stored entry at its stored times, and "
      "withSchedule keeps its resources and its reader", () {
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
    // A stored entry on A whose stored times, 12:00 to 13:00, are the slot
    // the next free search takes and its closing test reads: the search
    // never tests it against itself.
    final storedOnA = booking("stored", at(12), at(13), <CalendarResource>{
      stylistA,
    });
    final withStored = <CalendarEntry<String>>[...entries, storedOnA];
    final storeWithStored = storeOf(withStored);
    for (final reader in <CalendarBookingReader<String>?>[
      null,
      storeWithStored,
    ]) {
      final how = reader == null ? "others" : "booked";
      final check = CalendarScheduleCheck<String>(
        schedule: schedule,
        rules: rulesOf(byResource, slotMinutes: 15),
        now: mondayMorning,
        others: withStored,
        entry: storedOnA,
        booked: reader,
      );
      expect(check.overlaps, <CalendarEntry<String>>[
        elevenOnA,
      ], reason: "$how, stored");
      expect(
        check.nextFree,
        CalendarSchedule.of(at(12), at(13), isAllDay: false),
        reason: "$how, stored",
      );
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

  test("RO7 a check reading through a caching store that has read the day "
      "an entry on A ends on and not the day it starts on refuses a change "
      "on A sharing its time from that unread day", () async {
    final monday = DateTime(2026, 4, 20);
    // From 23:00 on Monday to 01:00 on Tuesday.
    final lateOnA = booking(
      "late",
      DateTime(2026, 4, 20, 23),
      at(1),
      <CalendarResource>{stylistA},
    );
    final store = CachingCalendarStore<String>(
      dataSource: _DaySource(<CalendarEntry<String>>[lateOnA]),
    );
    addTearDown(store.dispose);
    store.show(tuesday, tuesday);
    await pumpEventQueue();
    // Setup sanity: the store has read Tuesday alone, and shows the entry
    // from it.
    expect(store.isRead(tuesday), isTrue);
    expect(store.isRead(monday), isFalse);
    expect(
      <CalendarEntry<String>>[
        for (final shown in store.entriesBetween(monday, tuesday)) shown.entry,
      ],
      <CalendarEntry<String>>[lateOnA],
    );
    // From 22:00 on Monday to 02:00 on Tuesday, in hours of the whole day.
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(
        DateTime(2026, 4, 20, 22),
        at(2),
        isAllDay: false,
      ),
      rules: CalendarEditRules<String>(
        policy: byResource,
        hours: CalendarDayHours.allDay,
        slotMinutes: 60,
      ),
      now: mondayMorning,
      resources: <CalendarResource>{stylistA},
      booked: store,
    );
    expect(check.overlaps, <CalendarEntry<String>>[lateOnA]);
    expectRefusal(check, lateOnA, refused: true, reason: "booked");
  });

  test("RO8 under the per-resource policy, a check and the first slot "
      "booking A through a reader that has not read the day refuse it as "
      "unread, as a booking rule's range does, and answer no slot; one "
      "booking no resource, which conflicts with nothing, reads no day", () {
    final monday = DateTime(2026, 4, 20);
    // A reader that has read Monday alone, so Tuesday is unread.
    final mondayOnly = CalendarBookingReader<String>.of(
      const <CalendarEntry<String>>[],
      first: monday,
      last: monday,
    );
    final onA = <CalendarResource>{stylistA};
    final check = checkAtTenThirty(
      byResource,
      resources: onA,
      booked: mondayOnly,
    );
    expect(check.problems, <CalendarScheduleProblem>[
      CalendarScheduleUnreadDays(tuesday, tuesday),
    ]);
    expect(
      firstSlotFromTen(rulesOf(byResource), resources: onA, booked: mondayOnly),
      isNull,
    );
    expect(check.nextFree, isNull);

    final onNone = checkAtTenThirty(
      byResource,
      resources: const <CalendarResource>{},
      booked: mondayOnly,
    );
    expect(onNone.problems, isEmpty);
    expect(
      firstSlotFromTen(
        rulesOf(byResource),
        resources: const <CalendarResource>{},
        booked: mondayOnly,
      ),
      at(10),
    );
  });
}
