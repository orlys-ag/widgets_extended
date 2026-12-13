/// The conflict reports of a store holding series: the occurrences that
/// the booking rules of the store's `conflictPolicy` refuse as they stand,
/// worked out when asked from what the store has read, as it shows it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

/// The error a test fails a source call with.
final class ConflictFailure implements Exception {
  const ConflictFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// `blocker`, an entry on [resource], [stylistA] by default, on
/// 2027-01-04 09:00 to 10:00 New York.
CalendarEntry<String> blockerOn([CalendarResource resource = stylistA]) {
  return timedEntry(
    "blocker",
    ny(2027, 1, 4, 9),
    ny(2027, 1, 4, 10),
    resources: <CalendarResource>{resource},
  );
}

/// The week of 2027-01-04 to 2027-01-10.
final DateTime monday = date(2027, 1, 4);
final DateTime sunday = date(2027, 1, 10);

/// The answers of a read: the entries and series with a part in its
/// instants.
({List<CalendarEntry<String>> entries, List<CalendarSeries<String>> series})
answersOf(
  CalendarZonedRead read,
  List<CalendarEntry<String>> entries,
  List<CalendarSeries<String>> series,
) {
  final first = CalendarDates.dayNumber(read.first);
  final last = CalendarDates.dayNumber(read.last);
  return (
    entries: <CalendarEntry<String>>[
      for (final entry in entries)
        if (entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
          entry,
    ],
    series: <CalendarSeries<String>>[
      for (final one in series)
        if (one
            .occurrencesBetween(
              CalendarDates.dateOfDayNumber(first - 1),
              CalendarDates.dateOfDayNumber(last + 1),
            )
            .any((occurrence) {
              return occurrence.start.isBefore(read.end) &&
                  occurrence.end.isAfter(read.first);
            }))
          one,
    ],
  );
}

/// Answers the last held read of [source] from [entries] and [series],
/// then settles.
Future<void> answerLast(
  HeldZonedSeriesSource source, {
  required List<CalendarEntry<String>> entries,
  required List<CalendarSeries<String>> series,
}) async {
  final read = lastRead(source);
  final answers = answersOf(read.read, entries, series);
  read.answer(entries: answers.entries, series: answers.series);
  await settle();
}

/// Such a store, reads held, under [policy], showing the week of
/// 2027-01-04 once its read has answered with [entries] and [series].
Future<
  ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
>
cachingStoreOf({
  required CalendarEditPolicy<String>? policy,
  required List<CalendarEntry<String>> entries,
  List<CalendarSeries<String>>? series,
}) async {
  final source = HeldZonedSeriesSource();
  final store = seriesStoreOf(source);
  store.conflictPolicy = policy;
  store.show(monday, sunday);
  await answerLast(
    source,
    entries: entries,
    series: series ?? <CalendarSeries<String>>[standup],
  );
  return (source: source, store: store);
}

/// An in-memory New York store of [entries] and `standup` under [policy].
MemoryCalendarStore<String> memoryStoreOf({
  required CalendarEditPolicy<String>? policy,
  required List<CalendarEntry<String>> entries,
}) {
  final store = MemoryCalendarStore<String>(
    entries: entries,
    series: <CalendarSeries<String>>[standup],
    zone: newYork,
  );
  addTearDown(store.dispose);
  store.conflictPolicy = policy;
  return store;
}

/// Each check of [checks] as its key's entry id and the ids of the entries
/// its problems name.
List<String> conflictsOf(List<CalendarOccurrenceCheck> checks) {
  return <String>[
    for (final check in checks)
      "${check.key.entryId}: ${check.problems.map((problem) {
        return (problem as CalendarScheduleOverlapRefused<String>).other.id;
      }).join(", ")}",
  ];
}

/// Each check of [checks] as its key's entry id and the set of the ids of
/// the entries its problems name.
Map<String, Set<String?>> conflictSetsOf(List<CalendarOccurrenceCheck> checks) {
  return <String, Set<String?>>{
    for (final check in checks)
      check.key.entryId: <String?>{
        for (final problem in check.problems)
          (problem as CalendarScheduleOverlapRefused<String>).other.id,
      },
  };
}

/// The one check OX1 gives: `standup@2027-01-04` against `blocker`.
void expectBlockerCheck(List<CalendarOccurrenceCheck> checks) {
  final check = checks.single;
  expect(check.key.entryId, "standup@2027-01-04");
  expect(check.start.isAtSameMomentAs(ny(2027, 1, 4, 9)), isTrue);
  expect(check.end.isAtSameMomentAs(ny(2027, 1, 4, 10)), isTrue);
  expect(check.problems, hasLength(1));
  final problem = check.problems.single;
  expect(problem, isA<CalendarScheduleOverlapRefused<String>>());
  expect(
    (problem as CalendarScheduleOverlapRefused<String>).other.id,
    "blocker",
  );
  expect(check.warnings, isEmpty);
}

const NoResourceOverlapsPolicy<String, Stylist> byStylist =
    NoResourceOverlapsPolicy<String, Stylist>();

/// A policy allowing every overlap, as [allowsOverlaps] answers, whose
/// [mayOverlap] refuses each pair it is asked about, recording in [asked]
/// the id of each other entry it is asked about. Compared by identity.
final class AllowingButRefusingPolicy extends CalendarEditPolicy<String> {
  /// The id of the other entry of each [mayOverlap] ask, in order.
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

void main() {
  ensureZones();

  test("OX1 the caching store reports an occurrence sharing its resource's "
      "time with an entry once the read of its day answers", () async {
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    store.conflictPolicy = byStylist;
    var notified = 0;
    store.addListener(() {
      notified++;
    });
    store.show(monday, sunday);
    expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
    final read = lastRead(source);
    expect(read.series, isNotNull);
    notified = 0;
    final answers = answersOf(
      read.read,
      <CalendarEntry<String>>[blockerOn()],
      <CalendarSeries<String>>[standup],
    );
    read.answer(entries: answers.entries, series: answers.series);
    await settle();
    expect(notified, greaterThan(0));
    expectBlockerCheck(store.occurrenceConflictsBetween(monday, sunday));
  });

  group("OX2 the in-memory store reports it", () {
    test("with no call before the query", () {
      final store = memoryStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn()],
      );
      expectBlockerCheck(store.occurrenceConflictsBetween(monday, sunday));
    });

    test("after a read of its day", () {
      final store = memoryStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn()],
      );
      expect(
        <String?>[
          for (final shown in store.entriesOn(monday)) shown.id,
        ],
        unorderedEquals(<String>["blocker", "standup@2027-01-04"]),
      );
      expectBlockerCheck(store.occurrenceConflictsBetween(monday, sunday));
    });
  });

  group("OX3 neither store reports", () {
    test("an entry on another resource", () async {
      final (:source, :store) = await cachingStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn(stylistB)],
      );
      expect(store.entriesOn(monday), hasLength(2));
      expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
      final memory = memoryStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn(stylistB)],
      );
      expect(memory.occurrenceConflictsBetween(monday, sunday), isEmpty);
    });

    test("with no conflict policy", () async {
      final (:source, :store) = await cachingStoreOf(
        policy: null,
        entries: <CalendarEntry<String>>[blockerOn()],
      );
      expect(store.entriesOn(monday), hasLength(2));
      expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
      final memory = memoryStoreOf(
        policy: null,
        entries: <CalendarEntry<String>>[blockerOn()],
      );
      expect(memory.occurrenceConflictsBetween(monday, sunday), isEmpty);
    });
  });

  test("OX4 setting another conflict policy notifies once, and an equal one "
      "nothing", () {
    final store = seriesStoreOf(HeldZonedSeriesSource());
    var notified = 0;
    store.addListener(() {
      notified++;
    });
    store.conflictPolicy = byStylist;
    expect(notified, 1);
    expect(store.conflictPolicy, byStylist);
    store.conflictPolicy = const NoResourceOverlapsPolicy<String, Stylist>();
    expect(notified, 1);
    store.conflictPolicy = const NoOverlapsPolicy<String>();
    expect(notified, 2);
    store.conflictPolicy = null;
    expect(notified, 3);
    expect(store.conflictPolicy, isNull);
  });

  group("OX5 a report", () {
    final onA = timedEntry(
      "onA",
      ny(2027, 1, 4, 9, 30),
      ny(2027, 1, 4, 10, 30),
    );
    final onB = timedEntry(
      "onB",
      ny(2027, 1, 4, 9, 30),
      ny(2027, 1, 4, 10, 30),
      resources: <CalendarResource>{stylistB},
    );
    final nobody = weekly(id: "nobody", resources: const <CalendarResource>{});
    final allDay = CalendarSeries<String>(
      id: "allday",
      start: ny(2027, 1, 4),
      end: ny(2027, 1, 5),
      isAllDay: true,
      rule: mondays,
      zone: newYork,
      title: "allday",
      color: seriesBlue,
      payload: "allday",
      resources: <CalendarResource>{stylistA},
    );

    test("under NoOverlapsPolicy names every timed entry sharing an "
        "occurrence's time, whatever its resources, an occurrence on no "
        "resource included, and none for an occurrence all day", () async {
      final (:source, :store) = await cachingStoreOf(
        policy: const NoOverlapsPolicy<String>(),
        entries: <CalendarEntry<String>>[onA, onB],
        series: <CalendarSeries<String>>[standup, nobody, allDay],
      );
      expect(store.entriesOn(monday), hasLength(5));
      expect(
        conflictSetsOf(store.occurrenceConflictsBetween(monday, sunday)),
        <String, Set<String?>>{
          "standup@2027-01-04": <String>{"onA", "onB", "nobody@2027-01-04"},
          "nobody@2027-01-04": <String>{"standup@2027-01-04", "onA", "onB"},
        },
      );
    });

    test("under UnrestrictedEditPolicy names none", () async {
      final (:source, :store) = await cachingStoreOf(
        policy: const UnrestrictedEditPolicy<String>(),
        entries: <CalendarEntry<String>>[onA, onB],
      );
      expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
    });

    test("under a policy allowing overlaps names none, asking its "
        "mayOverlap nothing", () async {
      final policy = AllowingButRefusingPolicy();
      final (:source, :store) = await cachingStoreOf(
        policy: policy,
        entries: <CalendarEntry<String>>[onA, onB],
      );
      expect(store.entriesOn(monday), hasLength(3));
      expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
      expect(policy.asked, isEmpty);
    });

    test("names no occurrence whose days in the range are unread", () async {
      final late = CalendarSeries<String>(
        id: "late",
        start: ny(2027, 1, 3, 22),
        end: ny(2027, 1, 3, 23),
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(<int>[6]),
        ),
        zone: newYork,
        title: "late",
        color: seriesBlue,
        payload: "late",
        resources: <CalendarResource>{stylistA},
      );
      final lateEntry = timedEntry(
        "lateEntry",
        ny(2027, 1, 10, 22),
        ny(2027, 1, 10, 23),
      );
      final (:source, :store) = await cachingStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn(), lateEntry],
        series: <CalendarSeries<String>>[standup, late],
      );
      expect(conflictsOf(store.occurrenceConflictsBetween(monday, sunday)), <
        String
      >["standup@2027-01-04: blocker", "late@2027-01-10: lateEntry"]);
      store.zone = tz.getLocation("America/Los_Angeles");
      expect(store.isRead(sunday), isFalse);
      expect(store.isRead(monday), isTrue);
      expect(
        <String?>[for (final shown in store.entriesOn(sunday)) shown.id],
        unorderedEquals(<String>["late@2027-01-10", "lateEntry"]),
      );
      expect(conflictsOf(store.occurrenceConflictsBetween(monday, sunday)), <
        String
      >["standup@2027-01-04: blocker"]);
    });
  });

  group("OX6 a report follows a move in flight", () {
    test("which leaves the occurrence's time, and is reported again once the "
        "move fails", () async {
      final (:source, :store) = await cachingStoreOf(
        policy: byStylist,
        entries: <CalendarEntry<String>>[blockerOn()],
      );
      expectBlockerCheck(store.occurrenceConflictsBetween(monday, sunday));
      source.holdsWrites = true;
      final move = store.requestMove(
        blockerOn().copyWith(
          start: ny(2027, 1, 4, 11),
          end: ny(2027, 1, 4, 12),
        ),
      );
      expect(store.isPending("blocker"), isTrue);
      expect(store.occurrenceConflictsBetween(monday, sunday), isEmpty);
      const failure = ConflictFailure("E");
      source.heldWrites.single.completeError(failure);
      await expectLater(move, throwsA(same(failure)));
      expectBlockerCheck(store.occurrenceConflictsBetween(monday, sunday));
    });
  });

  test("OX7 under a capacity rule of one per room, both stores report each "
      "of two occurrences sharing Room a's time with the capacity's "
      "refusal", () async {
    const roomA = Room("a");
    final first = weekly(
      id: "first",
      hour: 10,
      resources: <CalendarResource>{roomA},
    );
    final second = weekly(
      id: "second",
      hour: 10,
      resources: <CalendarResource>{roomA},
    );
    final policy = CalendarCapacityRule<String, Room>(capacity: 1);
    final memory = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[first, second],
      zone: newYork,
    );
    addTearDown(memory.dispose);
    memory.conflictPolicy = policy;
    final (:source, :store) = await cachingStoreOf(
      policy: policy,
      entries: <CalendarEntry<String>>[],
      series: <CalendarSeries<String>>[first, second],
    );
    for (final reader in <CalendarStore<String>>[memory, store]) {
      // Setup sanity: the store shows both occurrences of the Monday.
      expect(
        <String?>[for (final shown in reader.entriesOn(monday)) shown.id],
        unorderedEquals(<String>["first@2027-01-04", "second@2027-01-04"]),
      );
      final checks = reader.occurrenceConflictsBetween(monday, monday);
      expect(
        <String>[for (final check in checks) check.key.entryId],
        unorderedEquals(<String>["first@2027-01-04", "second@2027-01-04"]),
      );
      for (final check in checks) {
        expect(
          check.problems,
          contains(const CalendarScheduleCapacityRefused(roomA, 1)),
        );
      }
    }
  });
}
