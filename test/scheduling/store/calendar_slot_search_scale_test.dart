/// The scale bound of the slot search and the availability rule: over the
/// booking scale data, the search reads only the entries of the resources
/// it searches, within their availability, as over a store of their
/// entries alone; and the rule reads only the asked resources'
/// availability, a lookup or two of its zone each, whether it holds it or
/// reads it from a caching store over the data source's.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/policy/edit_policy.dart'
    show debugCalendarChangeCount, debugOverlapCandidateCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/held_availability.dart'
    show debugHeldAvailabilityLookupCount;

import '../policy/booking_doubles.dart' show Room, Stylist;
import '../policy/booking_scale_test.dart' show earlier, scaleEntries;
import '../zones.dart';
import 'availability_source_doubles.dart' show HeldAvailabilitySource;
import 'calendar_slot_search_test.dart' show RecordingStore;

/// A host's reader forwarding to [store], as a reader holding entries and
/// overriding neither `visitBooked` nor `visitEntries` does: their defaults
/// read through its [entriesBetween], which adds the length of each list
/// it answers to [yielded], and its [entriesOn] of a day is its
/// [entriesBetween] of that day alone.
final class CountingEntriesReader extends CalendarEntryReader<String> {
  CountingEntriesReader(this.store);

  final MemoryCalendarStore<String> store;

  int yielded = 0;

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
    return entriesBetween(day, day);
  }

  @override
  List<CalendarShownEntry<String>> entriesBetween(
    DateTime first,
    DateTime last,
  ) {
    final shown = store.entriesBetween(first, last);
    yielded += shown.length;
    return shown;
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
    return store.isRead(day);
  }

  @override
  bool readFailed(DateTime day) {
    return store.readFailed(day);
  }

  @override
  bool isStale(DateTime day) {
    return store.isStale(day);
  }

  @override
  void prefetch(DateTime first, DateTime last) {
    store.prefetch(first, last);
  }

  @override
  void retry([DateTime? first, DateTime? last]) {
    store.retry(first, last);
  }
}

/// Room a, which SX4's entries book.
const Room roomA = Room("a");

/// SX4's days, 2026-12-07 to 2026-12-11: the first four hold 52
/// back-to-back 15-minute entries on [roomA] from 06:00 to 19:00, and the
/// fifth 48 from 06:00 to 18:00.
List<CalendarEntry<String>> sx4Entries() {
  return <CalendarEntry<String>>[
    for (var offset = 0; offset < 5; offset++)
      for (var index = 0; index < (offset < 4 ? 52 : 48); index++)
        CalendarEntry<String>(
          id: "d$offset-$index",
          start: DateTime(2026, 12, 7 + offset, 6, 15 * index),
          end: DateTime(2026, 12, 7 + offset, 6, 15 * (index + 1)),
          title: "d$offset-$index",
          color: const Color(0xFF336699),
          payload: "d$offset-$index",
          resources: <CalendarResource>{roomA},
        ),
  ];
}

void main() {
  setUpAll(ensureZones);

  test("SX1 the search over the scale data reads only the searched "
      "resources' entries within their availability, as over a store of "
      "their entries alone", () async {
    final entries = scaleEntries();
    const searched = <CalendarResource>[
      Stylist("0"),
      Stylist("1"),
      Stylist("2"),
    ];
    final ofThree = <CalendarEntry<String>>[
      for (final entry in entries)
        if (entry.resources.any(searched.contains)) entry,
    ];
    // Each searched resource's own hours, apart from the others', so a
    // read within one resource's hours is outside another's.
    CalendarAvailability onWorkdays(List<CalendarDayHours> stretches) {
      return CalendarAvailability(
        weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.workweek, stretches),
      );
    }

    final availabilityOf = <CalendarResource, CalendarAvailability>{
      searched[0]: onWorkdays(<CalendarDayHours>[
        CalendarDayHours(8 * 60, 12 * 60),
      ]),
      searched[1]: onWorkdays(<CalendarDayHours>[
        CalendarDayHours(13 * 60, 17 * 60),
      ]),
      searched[2]: onWorkdays(<CalendarDayHours>[
        CalendarDayHours(9 * 60, 11 * 60),
        CalendarDayHours(14 * 60, 16 * 60),
      ]),
    };
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarAvailabilityRule<String>(resources: availabilityOf),
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    final query = CalendarSlotQuery(
      length: const Duration(minutes: 45),
      resources: searched,
      from: DateTime(2026, 4, 21),
      days: 14,
      count: 1000,
    );
    final firstDay = CalendarDates.dayNumber(DateTime(2026, 4, 21));
    final lastDay = firstDay + 13;
    final answers = <List<CalendarSlot>>[];
    final visits = <int>[];
    final candidates = <int>[];
    for (final store in <RecordingStore>[
      RecordingStore(entries: entries),
      RecordingStore(entries: ofThree),
    ]) {
      addTearDown(store.dispose);
      final search = CalendarStoreSlotSearch<String>(
        reader: store,
        rules: rules,
        now: () {
          return earlier;
        },
      );
      final visitsBefore = debugBookedEntryVisitCount;
      final candidatesBefore = debugOverlapCandidateCount;
      final slots = await search.searchSlots(query);
      final visited = debugBookedEntryVisitCount - visitsBefore;
      answers.add(slots);
      visits.add(visited);
      expect(store.booked, isNotEmpty);
      var expected = 0;
      for (final call in store.booked) {
        expect(call.resources, hasLength(1), reason: "$call");
        final resource = call.resources.single;
        expect(searched, contains(resource), reason: "$call");
        final callFirst = CalendarDates.dayNumber(call.start);
        final callLast = CalendarDates.lastDayNumberOf(call.start, call.end);
        expect(callFirst, greaterThanOrEqualTo(firstDay), reason: "$call");
        expect(callLast, lessThanOrEqualTo(lastDay), reason: "$call");
        expect(
          availabilityOf[resource]!.holds(call.start, call.end),
          isTrue,
          reason: "$call",
        );
        for (final entry in ofThree) {
          final day = CalendarDates.dayNumber(entry.start);
          if (entry.resources.contains(resource) &&
              day >= callFirst &&
              day <= callLast) {
            expected++;
          }
        }
      }
      // Setup sanity: the search read the entries of each searched resource.
      expect(<CalendarResource>{
        for (final call in store.booked) ...call.resources,
      }, searched.toSet());
      expect(visited, expected);
      // Each searched resource's day is read at most once, by its lane-day's
      // walk.
      final readDays = <(CalendarResource, int)>{};
      for (final call in store.booked) {
        expect(
          readDays.add((
            call.resources.single,
            CalendarDates.dayNumber(call.start),
          )),
          isTrue,
          reason: "$call",
        );
      }
      candidates.add(debugOverlapCandidateCount - candidatesBefore);
    }
    expect(answers.first, isNotEmpty);
    expect(answers.first.length, lessThan(1000));
    expect(answers.last, answers.first);
    expect(visits.last, visits.first);
    expect(candidates.last, candidates.first);
  });

  test("SX2 the availability rule over 200 resources reads only the asked "
      "resources' zones, a lookup or two each, and visits nothing", () {
    final ny = tz.getLocation("America/New_York");
    final zones = <CountingLocation>[
      for (var r = 0; r < 200; r++) CountingLocation(ny),
    ];
    final rule = CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{
        for (var r = 0; r < 200; r++)
          Stylist("$r"): CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.all,
              const <CalendarDayHours>[CalendarDayHours.allDay],
            ),
            zone: zones[r],
          ),
      },
    );
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        rule,
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    final entries = scaleEntries();
    final store = MemoryCalendarStore<String>(entries: entries);
    addTearDown(store.dispose);
    final ofZero = entries.firstWhere((entry) {
      return entry.resources.contains(const Stylist("0"));
    });

    void expectAsked(
      CalendarOverlapCandidate<String> candidate,
      Set<int> asked,
      int most,
    ) {
      final before = <int>[for (final zone in zones) zone.lookups];
      final candidates = debugOverlapCandidateCount;
      final changes = debugCalendarChangeCount;
      final visits = debugBookedEntryVisitCount;
      final answer = rules.bookingAnswerOf(
        candidate,
        store,
        earlier,
        withOverlapRule: false,
      );
      expect(answer.refusals, isEmpty);
      for (var r = 0; r < 200; r++) {
        final moved = zones[r].lookups - before[r];
        if (asked.contains(r)) {
          expect(moved, inInclusiveRange(1, most), reason: "resource $r");
        } else {
          expect(moved, 0, reason: "resource $r");
        }
      }
      expect(debugOverlapCandidateCount, candidates);
      expect(debugCalendarChangeCount, changes);
      expect(debugBookedEntryVisitCount, visits);
    }

    expectAsked(
      CalendarOverlapCandidate<String>(
        entry: ofZero,
        start: ofZero.start.add(const Duration(hours: 1)),
        end: ofZero.end.add(const Duration(hours: 1)),
      ),
      <int>{0},
      2,
    );
    expectAsked(
      CalendarOverlapCandidate<String>(
        start: DateTime(2026, 4, 21, 13),
        end: DateTime(2026, 4, 21, 14),
        resources: <CalendarResource>{const Stylist("0"), const Stylist("1")},
      ),
      <int>{0, 1},
      2,
    );
    // New York's clock goes back at 06:00 UTC on 2026-11-01.
    expectAsked(
      CalendarOverlapCandidate<String>(
        start: DateTime.utc(2026, 11, 1, 5).toLocal(),
        end: DateTime.utc(2026, 11, 1, 7).toLocal(),
        resources: <CalendarResource>{const Stylist("0")},
      ),
      <int>{0},
      5,
    );
  });

  test("SX3 the availability rule reading a caching store over the data "
      "source's availability of 200 resources reads only the asked "
      "resources' zones, and a visit of one held stretch reads it within "
      "the bound", () async {
    final ny = tz.getLocation("America/New_York");
    final zones = <CountingLocation>[
      for (var r = 0; r < 200; r++) CountingLocation(ny),
    ];
    final availability = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        for (var r = 0; r < 200; r++)
          Stylist("$r"): CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.workweek,
              <CalendarDayHours>[CalendarDayHours(8 * 60, 18 * 60)],
            ),
            zone: zones[r],
          ),
      },
    );
    final entries = scaleEntries();
    final source = HeldAvailabilitySource()
      ..answersNow = true
      ..entriesOf = (first, last) {
        final from = CalendarDates.dayNumber(first);
        final to = CalendarDates.dayNumber(last);
        return <CalendarEntry<String>>[
          for (final entry in entries)
            if (CalendarDates.dayNumber(entry.start) <= to &&
                CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
              entry,
        ];
      }
      ..availabilityOf = (first, last) {
        return availability;
      };
    final store = CachingCalendarStore<String>(
      dataSource: source,
      readAhead: 2,
    );
    addTearDown(store.dispose);
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarAvailabilityRule<String>(fromReader: true),
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    store.show(DateTime(2026, 4, 20), DateTime(2026, 4, 26));
    expect(source.readsNow, hasLength(1));
    expect(source.availabilityReadsNow, source.readsNow);
    expect(store.isRead(DateTime(2026, 4, 21)), isTrue);
    final ofZero = entries.firstWhere((entry) {
      return entry.resources.contains(const Stylist("0"));
    });

    void expectAsked(
      CalendarOverlapCandidate<String> candidate,
      Set<int> asked,
    ) {
      final before = <int>[for (final zone in zones) zone.lookups];
      final candidates = debugOverlapCandidateCount;
      final changes = debugCalendarChangeCount;
      final visits = debugBookedEntryVisitCount;
      final lookups = debugHeldAvailabilityLookupCount;
      final answer = rules.bookingAnswerOf(
        candidate,
        store,
        earlier,
        withOverlapRule: false,
      );
      expect(answer.refusals, isEmpty);
      for (var r = 0; r < 200; r++) {
        final moved = zones[r].lookups - before[r];
        if (asked.contains(r)) {
          expect(moved, inInclusiveRange(1, 2), reason: "resource $r");
        } else {
          expect(moved, 0, reason: "resource $r");
        }
      }
      expect(debugOverlapCandidateCount, candidates);
      expect(debugCalendarChangeCount, changes);
      expect(debugBookedEntryVisitCount, visits);
      expect(
        debugHeldAvailabilityLookupCount - lookups,
        inInclusiveRange(2, 3),
      );
    }

    expectAsked(
      CalendarOverlapCandidate<String>(
        entry: ofZero,
        start: ofZero.start.add(const Duration(hours: 1)),
        end: ofZero.end.add(const Duration(hours: 1)),
      ),
      <int>{0},
    );
    expectAsked(
      CalendarOverlapCandidate<String>(
        start: DateTime(2026, 4, 21, 13),
        end: DateTime(2026, 4, 21, 14),
        resources: <CalendarResource>{const Stylist("0"), const Stylist("1")},
      ),
      <int>{0, 1},
    );

    final before = <int>[for (final zone in zones) zone.lookups];
    final slots =
        await CalendarStoreSlotSearch<String>(
          reader: store,
          rules: rules,
          now: () {
            return earlier;
          },
        ).searchSlots(
          CalendarSlotQuery(
            length: const Duration(minutes: 45),
            resources: const <CalendarResource>[
              Stylist("0"),
              Stylist("1"),
              Stylist("2"),
            ],
            from: DateTime(2026, 4, 21),
            days: 14,
            count: 1000,
          ),
        );
    // Setup sanity: the search found slots of the three.
    expect(slots, isNotEmpty);
    for (var r = 0; r < 200; r++) {
      final moved = zones[r].lookups - before[r];
      if (r < 3) {
        expect(moved, greaterThan(0), reason: "resource $r");
      } else {
        expect(moved, 0, reason: "resource $r");
      }
    }
  });

  group("SX4 the search over five full days of Room a reads each lane-day "
      "at most once, its visits and its reader's yields at most three times "
      "the days' entries", () {
    final earlierNow = CalendarNow(
      time: DateTime(2026, 11, 30, 7),
      today: DateTime(2026, 11, 30),
    );
    for (final (name, policy) in <(String, CalendarEditPolicy<String>)>[
      ("per room", const NoResourceOverlapsPolicy<String, Room>()),
      ("no overlaps", const NoOverlapsPolicy<String>()),
      ("capacity", CalendarCapacityRule<String, Room>(capacity: 1)),
    ]) {
      test("SX4 $name: the slot search past four full days examines and "
          "yields at most 3 times their entries", () async {
        final store = MemoryCalendarStore<String>(entries: sx4Entries());
        addTearDown(store.dispose);
        final reader = CountingEntriesReader(store);
        // Setup sanity: the five days hold 256 entries.
        expect(
          store.entriesBetween(DateTime(2026, 12, 7), DateTime(2026, 12, 11)),
          hasLength(256),
        );
        final search = CalendarStoreSlotSearch<String>(
          reader: reader,
          rules: CalendarEditRules<String>(
            policy: policy,
            hours: CalendarDayHours(6 * 60, 19 * 60),
            slotMinutes: 15,
          ),
          now: () {
            return earlierNow;
          },
        );
        final visits = debugBookedEntryVisitCount;
        final slots = await search.searchSlots(
          CalendarSlotQuery(
            length: const Duration(minutes: 30),
            resources: const <CalendarResource>[roomA],
            from: DateTime(2026, 12, 7),
            days: 5,
            count: 1,
          ),
        );
        expect(slots, <CalendarSlot>[
          CalendarSlot(
            start: DateTime(2026, 12, 11, 18),
            end: DateTime(2026, 12, 11, 18, 30),
            resource: roomA,
          ),
        ]);
        // Except under the per-room policy, the search tests a day's slots
        // against the entries its reader yielded for that day, a pass
        // neither count sees, so those cases bound the reads alone.
        expect(
          debugBookedEntryVisitCount - visits + reader.yielded,
          lessThanOrEqualTo(3 * 256),
        );
      });
    }
  });
}
