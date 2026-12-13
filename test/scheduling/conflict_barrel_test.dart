/// The overlap rule and the conflict report through the package barrel
/// alone: a host that imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` builds the overlap rule
/// over a policy, asks a conflict report over its store, typed as the
/// report's base, and reads the conflicts it answers.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// A host's kind of resource: a room.
final class HostRoom extends CalendarResource {
  const HostRoom(super.id);
}

/// A timed entry [id] on 2026-12-07 from 10:00 to 11:00, booked on [room].
CalendarEntry<String> bookingOn(String id, HostRoom room) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(2026, 12, 7, 10),
    end: DateTime(2026, 12, 7, 11),
    title: id,
    color: const Color(0xFF336699),
    payload: id,
    resources: <CalendarResource>{room},
  );
}

void main() {
  test("CB1 a host builds the overlap rule, a conflict query and the store's "
      "conflict report typed as its base, and reads each conflict's entry "
      "and problems", () {
    const policy = NoResourceOverlapsPolicy<String, HostRoom>();
    final rule = CalendarOverlapRule<String>(policy);
    expect(rule.policy, same(policy));
    expect(rule.refusesOverlapsByResource, isTrue);
    const room = HostRoom("a");
    final first = bookingOn("first", room);
    final second = bookingOn("second", room);
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[first, second],
    );
    addTearDown(store.dispose);
    final CalendarConflictReport<String> report =
        CalendarStoreConflictReport<String>(
          reader: store,
          policy: policy,
          now: () {
            return CalendarNow(
              time: DateTime(2026, 11, 30, 7),
              today: DateTime(2026, 11, 30),
            );
          },
        );
    final query = CalendarConflictQuery(
      first: DateTime(2026, 12, 7),
      last: DateTime(2026, 12, 7),
      includesPlainEntries: true,
    );
    final List<CalendarEntryConflict<String>> conflicts = report
        .conflictsBetween(query);
    expect(<CalendarEntry<String>>[
      for (final conflict in conflicts) conflict.entry,
    ], <CalendarEntry<String>>[first, second]);
    expect(<List<CalendarScheduleProblem>>[
      for (final conflict in conflicts) conflict.problems,
    ], <List<CalendarScheduleProblem>>[
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(second)],
      <CalendarScheduleProblem>[CalendarScheduleOverlapRefused<String>(first)],
    ]);
  });
}
