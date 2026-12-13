/// The scale bound of the slot search and the availability rule: over the
/// booking scale data, the search reads only the entries of the resources
/// it searches, within their availability, as over a store of their
/// entries alone; and the rule reads only the asked resources'
/// availability, a lookup or two of its zone each, whether it holds it or
/// reads it from a caching store over the data source's.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/policy/edit_policy.dart'
    show debugCalendarChangeCount, debugOverlapCandidateCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/held_availability.dart'
    show debugHeldAvailabilityLookupCount;

import '../policy/booking_doubles.dart' show Stylist;
import '../policy/booking_scale_test.dart' show earlier, scaleEntries;
import '../zones.dart';
import 'availability_source_doubles.dart' show HeldAvailabilitySource;
import 'calendar_slot_search_test.dart' show RecordingStore;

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
      expect(
        debugOverlapCandidateCount - candidatesBefore,
        store.booked.length,
      );
    }
    expect(answers.first, isNotEmpty);
    expect(answers.first.length, lessThan(1000));
    expect(answers.last, answers.first);
    expect(visits.last, visits.first);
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
}
