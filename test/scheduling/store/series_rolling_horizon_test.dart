/// A caching store over a series source that books each occurrence as it
/// comes within a rolling horizon: its series check asks no booking rule
/// answering `appliesPastRollingHorizon` false, a booking window among
/// them, of an occurrence past that horizon, and every other rule as
/// before.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

/// `blocker`, an entry on [stylistA] on 2027-06-28 09:00 to 10:00 New
/// York.
CalendarEntry<String> get blocker {
  return timedEntry("blocker", ny(2027, 6, 28, 9), ny(2027, 6, 28, 10));
}

/// A window rule giving [stylistA] [window], by default one of 30 days.
CalendarBookingWindowRule<String> windowOf([CalendarBookingWindow? window]) {
  return CalendarBookingWindowRule<String>(
    resources: <CalendarResource, CalendarBookingWindow>{
      stylistA: window ?? CalendarBookingWindow(horizonDays: 30),
    },
  );
}

/// A source answering reads within the call with [entries], those with a
/// part in a read's instants, and no series, booking each occurrence
/// within [rollingHorizonDays] where given.
HeldZonedSeriesSource sourceOf({
  int? rollingHorizonDays,
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
}) {
  return HeldZonedSeriesSource(rollingHorizonDays: rollingHorizonDays)
    ..answersNow = true
    ..entriesOf = (read) {
      return <CalendarEntry<String>>[
        for (final entry in entries)
          if (entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
            entry,
      ];
    };
}

/// Such a store over [source], showing week 1.
CachingCalendarStore<String> week1StoreOf(HeldZonedSeriesSource source) {
  final store = seriesStoreOf(source);
  showWeek1(store);
  return store;
}

/// Each occurrence [refusal] names, as its id and the types of the
/// problems refusing it.
List<String> refusedOf(CalendarSeriesRefusedException refusal) {
  return <String>[
    for (final check in refusal.refused)
      "${check.key.entryId} ${check.problems.map((problem) {
        return problem.runtimeType;
      }).join(", ")}",
  ];
}

/// A matcher of a [CalendarSeriesRefusedException] naming [refused], as
/// [refusedOf] writes them.
Matcher refusing(Object refused) {
  return throwsA(
    isA<CalendarSeriesRefusedException>().having(refusedOf, "refused", refused),
  );
}

/// `standup`'s Mondays from [first] through [last], each written as its
/// occurrence's id and [problem].
List<String> mondaysWith(DateTime first, DateTime last, String problem) {
  return <String>[
    for (
      var day = CalendarDates.dayNumber(first);
      day <= CalendarDates.dayNumber(last);
      day += 7
    )
      "standup@${CalendarDates.isoDate(CalendarDates.dateOfDayNumber(day))} "
          "$problem",
  ];
}

/// A rule refusing every create with [CalendarScheduleRefused], whose range
/// is the candidate's own times over no resource, and which a series
/// source with a rolling horizon applies itself.
final class RefusesCreates extends CalendarBookingRule<String> {
  const RefusesCreates();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
      resources: const <CalendarResource>{},
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    if (ask.candidate.entry != null) {
      return CalendarBookingAnswer.admitted;
    }
    return const CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
    );
  }

  @override
  bool get appliesPastRollingHorizon {
    return false;
  }
}

void main() {
  ensureZones();

  group("RH1 a never-ending series past its resource's booking window", () {
    test("is stored over a source booking within a rolling horizon, reading "
        "only the days the window still asks", () async {
      final source = sourceOf(rollingHorizonDays: 14);
      final store = week1StoreOf(source);
      final reads = source.readsNow.length;
      final result = await store.createSeries(standup, rulesOf(windowOf()));
      expect(result.series.single.id, "standup");
      expect(source.seriesWrites, hasLength(1));
      expect(store.storedSeries("standup"), isNotNull);
      final sent = source.readsNow.skip(reads).toList();
      expect(sent, hasLength(1));
      expect(daysOf(sent.single), (
        first: date(2026, 12, 14),
        last: date(2026, 12, 14),
      ));
    });

    final refused = mondaysWith(
      date(2027, 1, 11),
      date(2027, 12, 6),
      "CalendarScheduleTooFar",
    );

    test("is refused over a source booking it whole", () async {
      expect(refused, hasLength(48));
      final source = sourceOf();
      final store = week1StoreOf(source);
      await expectLater(
        store.createSeries(standup, rulesOf(windowOf())),
        refusing(refused),
      );
      expect(source.seriesWrites, isEmpty);
    });

    test("is refused by the in-memory store", () async {
      final store = MemoryCalendarStore<String>(zone: newYork);
      addTearDown(store.dispose);
      await expectLater(
        store.createSeries(standup, rulesOf(windowOf())),
        refusing(refused),
      );
    });
  });

  test("RH2 a window's notice still refuses an occurrence inside the rolling "
      "horizon", () async {
    final source = sourceOf(rollingHorizonDays: 14);
    final store = week1StoreOf(source);
    await expectLater(
      store.createSeries(
        standup,
        rulesOf(
          windowOf(
            CalendarBookingWindow(
              notice: const Duration(days: 2),
              horizonDays: 30,
            ),
          ),
        ),
      ),
      refusing(<String>["standup@2026-12-07 CalendarScheduleTooSoon"]),
    );
    expect(source.seriesWrites, isEmpty);
  });

  test("RH3 a negative rolling horizon is refused", () {
    expect(
      () {
        return CachingCalendarStore<String>.zoned(
          dataSource: HeldZonedSeriesSource(rollingHorizonDays: -1),
          zone: newYork,
        );
      },
      throwsA(
        isA<ArgumentError>().having((error) {
          return error.name;
        }, "name", "dataSource"),
      ),
    );
  });

  test("RH4 past the rolling horizon the policy's overlaps still refuse an "
      "occurrence", () async {
    final source = sourceOf(
      rollingHorizonDays: 14,
      entries: <CalendarEntry<String>>[blocker],
    );
    final store = week1StoreOf(source);
    await expectLater(
      store.createSeries(
        standup,
        rulesOf(
          CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            windowOf(),
            const NoResourceOverlapsPolicy<String, Stylist>(),
          ]),
        ),
      ),
      refusing(<String>["standup@2027-06-28 CalendarScheduleOverlapRefused<String>"]),
    );
    expect(source.seriesWrites, isEmpty);
  });

  test("RH5 a window shorter than the rolling horizon refuses the "
      "occurrences between them alone", () async {
    final source = sourceOf(rollingHorizonDays: 14);
    final store = week1StoreOf(source);
    await expectLater(
      store.createSeries(
        standup,
        rulesOf(windowOf(CalendarBookingWindow(horizonDays: 7))),
      ),
      refusing(<String>["standup@2026-12-14 CalendarScheduleTooFar"]),
    );
    expect(source.seriesWrites, isEmpty);
  });

  test("RH6 past the rolling horizon the check asks no rule answering "
      "appliesPastRollingHorizon false", () async {
    final source = sourceOf(rollingHorizonDays: 14);
    final store = week1StoreOf(source);
    await expectLater(
      store.createSeries(standup, rulesOf(const RefusesCreates())),
      refusing(
        mondaysWith(
          date(2026, 12, 7),
          date(2026, 12, 14),
          "CalendarScheduleRefused",
        ),
      ),
    );
    expect(source.seriesWrites, isEmpty);
  });
}
