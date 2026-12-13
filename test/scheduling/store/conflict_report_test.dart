/// The conflict report over a reader and a policy: each entry on a query's
/// days that the policy's booking rules refuse as it stands, the overlap
/// rule among them, with every refusal, in the reader's order.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/calendar_conflict_report.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../policy/booking_doubles.dart';

/// The Monday the tests book on, after both test zones' 2026 changes.
final DateTime monday = DateTime(2026, 12, 7);

/// The Tuesday after [monday].
final DateTime tuesday = DateTime(2026, 12, 8);

/// Room a.
const Room roomA = Room("a");

/// Room b.
const Room roomB = Room("b");

/// The time the report is asked at, a week before [monday].
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 11, 30, 7),
  today: DateTime(2026, 11, 30),
);

/// [day] at [hour]:[minute].
DateTime on(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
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

/// A weekly series [id] on Mondays from [monday], from [hour]:[minute] for
/// [minutes] minutes, booked on [resources].
CalendarSeries<String> mondays(
  String id,
  int hour,
  Set<CalendarResource> resources, {
  int minute = 0,
  int minutes = 60,
}) {
  final start = on(monday, hour, minute);
  return CalendarSeries<String>(
    id: id,
    start: start,
    end: start.add(Duration(minutes: minutes)),
    rule: CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[0])),
    title: id,
    color: const Color(0xFF336699),
    payload: id,
    resources: resources,
  );
}

/// A store holding [entries] and [series], disposed at the test's end.
MemoryCalendarStore<String> storeOf({
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  List<CalendarSeries<String>> series = const <CalendarSeries<String>>[],
}) {
  final store = MemoryCalendarStore<String>(entries: entries, series: series);
  addTearDown(store.dispose);
  return store;
}

/// A host's reader forwarding to [store], which answers [isRead] false for
/// the day numbers of [unread], and records the day numbers of each range
/// [entriesBetween] is asked for in [asked].
final class ForwardingReader extends CalendarEntryReader<String> {
  ForwardingReader(this.store, {this.unread = const <int>{}});

  final MemoryCalendarStore<String> store;

  final Set<int> unread;

  final List<(int, int)> asked = <(int, int)>[];

  @override
  void addListener(VoidCallback listener) {
    store.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    store.removeListener(listener);
  }

  @override
  Location? get zone {
    return store.zone;
  }

  @override
  List<CalendarShownEntry<String>> entriesOn(DateTime day) {
    return store.entriesOn(day);
  }

  @override
  List<CalendarShownEntry<String>> entriesBetween(
    DateTime first,
    DateTime last,
  ) {
    asked.add((CalendarDates.dayNumber(first), CalendarDates.dayNumber(last)));
    return store.entriesBetween(first, last);
  }

  @override
  bool dayHasShownEntries(DateTime day) {
    return store.dayHasShownEntries(day);
  }

  @override
  bool isPending(String id) {
    return store.isPending(id);
  }

  @override
  CalendarEntry<String>? storedEntry(String id) {
    return store.storedEntry(id);
  }

  @override
  bool isRead(DateTime day) {
    return !unread.contains(CalendarDates.dayNumber(day)) && store.isRead(day);
  }

  @override
  bool readFailed(DateTime day) {
    return store.readFailed(day);
  }

  @override
  void prefetch(DateTime first, DateTime last) {
    store.prefetch(first, last);
  }

  @override
  void retry([DateTime? first, DateTime? last]) {
    store.retry(first, last);
  }

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return store.visitBooked(resources, start, end, visit);
  }

  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return store.visitEntries(start, end, visit);
  }
}

/// A policy allowing every overlap, as [allowsOverlaps] answers, whose
/// [mayOverlap] refuses each pair it is asked about, recording in [asked]
/// the id of each other entry it is asked about. Compared by identity.
final class AllowingButRefusing extends CalendarEditPolicy<String> {
  final List<String?> asked = <String?>[];

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    asked.add(other.id);
    return false;
  }
}

/// Each conflict of [conflicts] as its entry's id and the ids of the
/// entries its overlap refusals name.
Map<String?, Set<String?>> overlapsOf(
  List<CalendarEntryConflict<String>> conflicts,
) {
  return <String?, Set<String?>>{
    for (final conflict in conflicts)
      conflict.entry.id: <String?>{
        for (final problem in conflict.problems)
          (problem as CalendarScheduleOverlapRefused<String>).other.id,
      },
  };
}

/// The filings a booked read of [resources] over [day] examines: the
/// entries [store] shows on the day booked on one of them.
int filedOn(
  MemoryCalendarStore<String> store,
  DateTime day,
  Set<CalendarResource> resources,
) {
  return store.entriesOn(day).where((shown) {
    return shown.entry.resources.any(resources.contains);
  }).length;
}

void main() {
  test("CQ1 the report over a host's reader under the per-room policy "
      "names two plain entries sharing Room a's time, each refused by the "
      "other, where it is asked for plain entries, and none where it is "
      "not", () {
    final first = booking("first", on(monday, 10), on(monday, 11), {roomA});
    final second = booking("second", on(monday, 10), on(monday, 11), {roomA});
    final reader = ForwardingReader(
      storeOf(entries: <CalendarEntry<String>>[first, second]),
    );
    final report = CalendarStoreConflictReport<String>(
      reader: reader,
      policy: const NoResourceOverlapsPolicy<String, Room>(),
      now: () {
        return earlier;
      },
    );
    expect(
      report.conflictsBetween(
        CalendarConflictQuery(
          first: monday,
          last: monday,
          includesPlainEntries: true,
        ),
      ),
      <CalendarEntryConflict<String>>[
        CalendarEntryConflict<String>(
          entry: first,
          problems: <CalendarScheduleProblem>[
            CalendarScheduleOverlapRefused<String>(second),
          ],
        ),
        CalendarEntryConflict<String>(
          entry: second,
          problems: <CalendarScheduleProblem>[
            CalendarScheduleOverlapRefused<String>(first),
          ],
        ),
      ],
    );
    expect(
      report.conflictsBetween(
        CalendarConflictQuery(first: monday, last: monday),
      ),
      isEmpty,
    );
  });

  test("CQ2 the report answers in the reader's order, asks no all-day "
      "entry and no entry on no read day, and answers none, reading "
      "nothing, for a last day before the first", () {
    final early = booking("early", on(monday, 10), on(monday, 11), {roomA});
    final late = booking("late", on(monday, 10, 30), on(monday, 11, 30), {
      roomA,
    });
    final allDay = CalendarEntry<String>(
      id: "allDay",
      start: monday,
      end: tuesday,
      title: "allDay",
      color: const Color(0xFF336699),
      payload: "allDay",
      isAllDay: true,
      resources: <CalendarResource>{roomA},
    );
    final unreadFirst = booking("unreadFirst", on(tuesday, 10), on(tuesday, 11), {
      roomA,
    });
    final unreadSecond = booking(
      "unreadSecond",
      on(tuesday, 10),
      on(tuesday, 11),
      {roomA},
    );
    final store = storeOf(
      entries: <CalendarEntry<String>>[
        late,
        allDay,
        unreadSecond,
        early,
        unreadFirst,
      ],
    );
    final reader = ForwardingReader(
      store,
      unread: <int>{CalendarDates.dayNumber(tuesday)},
    );
    final report = CalendarStoreConflictReport<String>(
      reader: reader,
      policy: const NoOverlapsPolicy<String>(),
      now: () {
        return earlier;
      },
    );
    final conflicts = report.conflictsBetween(
      CalendarConflictQuery(
        first: monday,
        last: tuesday,
        includesPlainEntries: true,
      ),
    );
    // Setup sanity: the reader shows the all-day entry and Tuesday's.
    expect(
      <String?>[
        for (final shown in store.entriesBetween(monday, tuesday)) shown.id,
      ],
      containsAll(<String>["allDay", "unreadFirst", "unreadSecond"]),
    );
    expect(
      <String?>[for (final conflict in conflicts) conflict.entry.id],
      <String>["early", "late"],
    );
    expect(overlapsOf(conflicts), <String?, Set<String?>>{
      "early": <String>{"late"},
      "late": <String>{"early"},
    });

    reader.asked.clear();
    expect(
      report.conflictsBetween(
        CalendarConflictQuery(
          first: tuesday,
          last: monday,
          includesPlainEntries: true,
        ),
      ),
      isEmpty,
    );
    expect(reader.asked, isEmpty);
  });

  test("CQ3 an occurrence whose buffer range runs into a day the reader "
      "has not read is reported with that day unread", () {
    final store = storeOf(
      series: <CalendarSeries<String>>[
        mondays("lateShow", 23, <CalendarResource>{roomA}, minutes: 30),
      ],
    );
    final reader = ForwardingReader(
      store,
      unread: <int>{CalendarDates.dayNumber(tuesday)},
    );
    final conflicts = CalendarStoreConflictReport<String>(
      reader: reader,
      policy: CalendarBufferRule<String, Room>(
        buffer: const Duration(hours: 1),
      ),
      now: () {
        return earlier;
      },
    ).conflictsBetween(CalendarConflictQuery(first: monday, last: monday));
    expect(conflicts, hasLength(1));
    expect(conflicts.single.entry.occurrenceKey, isNotNull);
    expect(conflicts.single.problems, <CalendarScheduleProblem>[
      CalendarScheduleUnreadDays(tuesday, tuesday),
    ]);
  });

  test("CQ4 the store's query under the per-room policy examines the "
      "entries filed on each occurrence's rooms over its days, and the "
      "report under a capacity rule alone the entries its ranges read", () {
    final store = storeOf(
      entries: <CalendarEntry<String>>[
        booking("onA", on(monday, 10, 30), on(monday, 11, 30), {roomA}),
        booking("onB", on(monday, 10), on(monday, 11), {roomB}),
        booking("nobody", on(monday, 10), on(monday, 11), {}),
      ],
      series: <CalendarSeries<String>>[
        mondays("standup", 10, <CalendarResource>{roomA}),
        mondays("free", 10, const <CalendarResource>{}),
      ],
    );
    store.conflictPolicy = const NoResourceOverlapsPolicy<String, Room>();
    // Setup sanity: the store shows both occurrences and the three
    // entries, and each room holds a filing to read.
    expect(store.entriesOn(monday), hasLength(5));
    final onRoomA = filedOn(store, monday, <CalendarResource>{roomA});
    final onRoomB = filedOn(store, monday, <CalendarResource>{roomB});
    expect(onRoomA, 2);
    expect(onRoomB, 1);

    var visits = debugBookedEntryVisitCount;
    final checks = store.occurrenceConflictsBetween(monday, monday);
    // Only standup books a room, so only its read of Room a examines
    // filings.
    expect(debugBookedEntryVisitCount - visits, onRoomA);
    expect(<String>[for (final check in checks) check.key.entryId], <String>[
      "standup@2026-12-07",
    ]);

    visits = debugBookedEntryVisitCount;
    final conflicts =
        CalendarStoreConflictReport<String>(
          reader: store,
          policy: CalendarCapacityRule<String, Room>(capacity: 1),
          now: () {
            return earlier;
          },
        ).conflictsBetween(
          CalendarConflictQuery(
            first: monday,
            last: monday,
            includesPlainEntries: true,
          ),
        );
    // standup and onA each read Room a's filings, onB Room b's, and the
    // entries on no room read nothing.
    expect(debugBookedEntryVisitCount - visits, 2 * onRoomA + onRoomB);
    expect(
      <String?>[for (final conflict in conflicts) conflict.entry.id],
      unorderedEquals(<String>["standup@2026-12-07", "onA"]),
    );
  });

  test("CQ5 under NoOverlapsPolicy the report names an occurrence's overlap "
      "with an entry on another room; a policy allowing overlaps with no "
      "rule answers none, asking its mayOverlap nothing; and the time is "
      "read once per call", () {
    final onB = booking("onB", on(monday, 10), on(monday, 11), {roomB});
    final store = storeOf(
      entries: <CalendarEntry<String>>[
        onB,
        booking("nobody", on(monday, 10), on(monday, 11), {}),
      ],
      series: <CalendarSeries<String>>[
        mondays("standup", 10, <CalendarResource>{roomA}),
      ],
    );
    var reads = 0;
    final report = CalendarStoreConflictReport<String>(
      reader: store,
      policy: const NoOverlapsPolicy<String>(),
      now: () {
        reads++;
        return earlier;
      },
    );
    final occurrences = report.conflictsBetween(
      CalendarConflictQuery(first: monday, last: monday),
    );
    expect(reads, 1);
    expect(overlapsOf(occurrences), <String?, Set<String?>>{
      "standup@2026-12-07": <String>{"onB", "nobody"},
    });
    final withPlain = report.conflictsBetween(
      CalendarConflictQuery(
        first: monday,
        last: monday,
        includesPlainEntries: true,
      ),
    );
    // Setup sanity: the call asks three entries.
    expect(withPlain, hasLength(3));
    expect(reads, 2);

    final allowing = AllowingButRefusing();
    expect(
      CalendarStoreConflictReport<String>(
        reader: store,
        policy: allowing,
        now: () {
          return earlier;
        },
      ).conflictsBetween(
        CalendarConflictQuery(
          first: monday,
          last: monday,
          includesPlainEntries: true,
        ),
      ),
      isEmpty,
    );
    expect(allowing.asked, isEmpty);
  });
}
