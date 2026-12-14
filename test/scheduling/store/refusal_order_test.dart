/// The order of the overlap rule's refusals of one change, whatever order
/// the reader it reads visits the entries in: through the rule's own
/// answer, a series write's check in either store, and the conflict report.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

void main() {
  setUpAll(ensureZones);

  /// The ids of the entries [problems] refuse an overlap with, in order.
  List<String> overlapIdsOf(List<CalendarScheduleProblem> problems) {
    return <String>[
      for (final problem in problems)
        (problem as CalendarScheduleOverlapRefused<String>).other.id!,
    ];
  }

  /// The ids of the entries [reader] visits booked on [stylistA] over
  /// 2027-06-28 in New York, in its order.
  List<String> visitedBy(CalendarBookingReader<String> reader) {
    final visited = <String>[];
    reader.visitBooked(
      <CalendarResource>{stylistA},
      ny(2027, 6, 28),
      ny(2027, 6, 29),
      (entry) {
        visited.add(entry.id!);
        return false;
      },
    );
    return visited;
  }

  /// The problems of the check of `standup@2027-06-28` in [refusal].
  List<CalendarScheduleProblem> standupProblemsOf(
    CalendarSeriesRefusedException refusal,
  ) {
    return refusal.refused.singleWhere((check) {
      return check.key.entryId == "standup@2027-06-28";
    }).problems;
  }

  test("OR1 an occurrence sharing its time with three entries a reader "
      "visits out of order is refused by the overlap rule naming them in "
      "compareCalendarEntries' order: through the rule's answer, a series "
      "write in the in-memory store and in a caching store, and the "
      "conflict report", () async {
    // Each shares time with standup's occurrence of 2027-06-28, 09:00 to
    // 10:00; compareCalendarEntries orders them early, mid, late.
    final late = timedEntry(
      "late",
      ny(2027, 6, 28, 9, 40),
      ny(2027, 6, 28, 10, 40),
    );
    final early = timedEntry(
      "early",
      ny(2027, 6, 28, 8, 30),
      ny(2027, 6, 28, 9, 30),
    );
    final mid = timedEntry("mid", ny(2027, 6, 28, 9), ny(2027, 6, 28, 9, 30));
    final held = <CalendarEntry<String>>[late, early, mid];
    const expected = <String>["early", "mid", "late"];
    const policy = NoResourceOverlapsPolicy<String, Stylist>();
    final rules = noOverlaps();

    // The rule's own answer, over a reader of the three in the held order.
    final reader = CalendarBookingReader<String>.of(
      held,
      first: date(2027, 6, 28),
      last: date(2027, 6, 28),
    );
    final rule = CalendarOverlapRule<String>(policy);
    final ask = CalendarBookingAsk<String>(
      candidate: CalendarOverlapCandidate<String>(
        start: ny(2027, 6, 28, 9),
        end: ny(2027, 6, 28, 10),
        resources: <CalendarResource>{stylistA},
      ),
      now: rules.now,
    );
    final answer = rule.answerOf(
      ask,
      CalendarBookedEntries<String>(
        reader,
        rule.rangeOf(ask)!,
        resources: <CalendarResource>{stylistA},
      ),
    );
    // Setup sanity: the reader visits late first.
    expect(visitedBy(reader), <String>["late", "early", "mid"]);
    expect(overlapIdsOf(answer.refusals), expected, reason: "the rule");

    // A series write in the in-memory store holding the three.
    final memory = MemoryCalendarStore<String>(zone: newYork, entries: held);
    addTearDown(memory.dispose);
    CalendarSeriesRefusedException? memoryRefusal;
    try {
      await memory.createSeries(standup, rules);
    } on CalendarSeriesRefusedException catch (error) {
      memoryRefusal = error;
    }
    expect(memoryRefusal, isNotNull);
    expect(visitedBy(memory).first, "late");
    expect(
      overlapIdsOf(standupProblemsOf(memoryRefusal!)),
      expected,
      reason: "the in-memory store's write",
    );

    // The same write in a caching store whose source answers the three in
    // the held order.
    final source = HeldZonedSeriesSource()
      ..answersNow = true
      ..entriesOf = (read) {
        return <CalendarEntry<String>>[
          for (final entry in held)
            if (entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
              entry,
        ];
      };
    final caching = seriesStoreOf(source);
    showWeek1(caching);
    CalendarSeriesRefusedException? cachingRefusal;
    try {
      await caching.createSeries(standup, rules);
    } on CalendarSeriesRefusedException catch (error) {
      cachingRefusal = error;
    }
    expect(cachingRefusal, isNotNull);
    expect(visitedBy(caching).first, "late");
    expect(
      overlapIdsOf(standupProblemsOf(cachingRefusal!)),
      expected,
      reason: "the caching store's write",
    );

    // The conflict report over an in-memory store holding standup and the
    // three.
    final holding = MemoryCalendarStore<String>(
      zone: newYork,
      entries: held,
      series: <CalendarSeries<String>>[standup],
    );
    addTearDown(holding.dispose);
    final conflicts =
        CalendarStoreConflictReport<String>(
          reader: holding,
          policy: policy,
          now: () {
            return rules.now;
          },
        ).conflictsBetween(
          CalendarConflictQuery(
            first: date(2027, 6, 28),
            last: date(2027, 6, 28),
          ),
        );
    expect(visitedBy(holding).first, "late");
    expect(
      overlapIdsOf(
        conflicts.singleWhere((conflict) {
          return conflict.entry.id == "standup@2027-06-28";
        }).problems,
      ),
      expected,
      reason: "the conflict report",
    );
  }, skip: true);
}
