/// The default slot search, `CalendarStoreSlotSearch`: the slots it finds
/// within each resource's availability and booking window, in the order of
/// their starts, on a day whose clock repeats a stretch included, and only
/// those no entry shares; and the reads it sends and waits on through a
/// caching store, its failures and its listener.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/policy/edit_policy.dart'
    show debugOverlapCandidateCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/availability_rule_test.dart' show AsksAsGiven;
import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'caching_calendar_store_test.dart'
    show FakeCall, FakeDataSource, SourceFailure, SourceMethod;

/// Monday 2026-04-20 plus [days] days, at [hour]:[minute].
DateTime on(int days, int hour, [int minute = 0]) {
  return DateTime(2026, 4, 20 + days, hour, minute);
}

/// Monday 2026-04-20 plus [days] days, the day.
DateTime dayOf(int days) {
  return DateTime(2026, 4, 20 + days);
}

/// Monday 2026-04-20 at 08:00, the time the search tests ask at.
final CalendarNow mondayMorning = CalendarNow(time: on(0, 8), today: dayOf(0));

/// The stretch from [startHour]:[startMinute] to [endHour]:[endMinute].
CalendarDayHours stretch(
  int startHour,
  int endHour, {
  int startMinute = 0,
  int endMinute = 0,
}) {
  return CalendarDayHours(
    startHour * 60 + startMinute,
    endHour * 60 + endMinute,
  );
}

/// Monday to Friday, 09:00 to 17:00: A's availability unless a test says
/// otherwise.
final CalendarAvailability workweek = CalendarAvailability(
  weekly: CalendarWeeklyHours.on(
    CalendarWeekdaySet.workweek,
    <CalendarDayHours>[stretch(9, 17)],
  ),
);

/// The availability rule giving A [workweek].
final CalendarAvailabilityRule<String> availabilityOfA =
    CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{stylistA: workweek},
    );

/// The stylist C.
const Stylist stylistC = Stylist("c");

/// An entry [id] from [start] to [end] booked on [resources].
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

/// The rules of the per-resource policy, then [rules], in [hours] and
/// slots of [slotMinutes].
CalendarEditRules<String> rulesOf(
  List<CalendarEditPolicy<String>> rules, {
  CalendarDayHours hours = CalendarDayHours.allDay,
  int slotMinutes = 15,
}) {
  return CalendarEditRules<String>(
    policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      ...rules,
    ]),
    hours: hours,
    slotMinutes: slotMinutes,
  );
}

/// The search over [reader] and [rules] at [now], [mondayMorning] where it
/// is null.
CalendarStoreSlotSearch<String> searchOf(
  CalendarEntryReader<String> reader,
  CalendarEditRules<String> rules, {
  CalendarNow? now,
}) {
  return CalendarStoreSlotSearch<String>(
    reader: reader,
    rules: rules,
    now: () {
      return now ?? mondayMorning;
    },
  );
}

/// A's query of [minutes] minutes from Monday plus [from] days, over
/// [days] days.
CalendarSlotQuery queryOfA({
  int minutes = 45,
  int from = 1,
  int days = 3,
  int count = 1,
}) {
  return CalendarSlotQuery(
    length: Duration(minutes: minutes),
    resources: const <CalendarResource>[stylistA],
    from: dayOf(from),
    days: days,
    count: count,
  );
}

/// The slot from [start] to [end] booking [resource].
CalendarSlot slotOf(
  DateTime start,
  DateTime end, [
  CalendarResource? resource,
]) {
  return CalendarSlot(start: start, end: end, resource: resource);
}

/// What a search's future completed with, and how often it completed.
final class Outcome {
  List<CalendarSlot>? slots;
  Object? error;
  int completions = 0;
}

/// Follows [search]'s future into an [Outcome].
Outcome follow(Future<List<CalendarSlot>> search) {
  final outcome = Outcome();
  search.then(
    (slots) {
      outcome.slots = slots;
      outcome.completions++;
    },
    onError: (Object error) {
      outcome.error = error;
      outcome.completions++;
    },
  );
  return outcome;
}

/// Runs the microtasks and the timers due now.
Future<void> settle() {
  return Future<void>.delayed(Duration.zero);
}

/// The reads [source] holds, in the order sent.
List<FakeCall> readsOf(FakeDataSource source) {
  return <FakeCall>[
    for (final call in source.calls)
      if (call.method == SourceMethod.read) call,
  ];
}

/// The first and last day [call] reads, as ISO dates.
(String, String) spanOf(FakeCall call) {
  return (
    CalendarDates.isoDate(call.first!),
    CalendarDates.isoDate(call.last!),
  );
}

/// A store recording each `visitBooked` call's resources, start and end
/// before forwarding it.
final class RecordingStore extends MemoryCalendarStore<String> {
  RecordingStore({super.entries, super.zone});

  final List<({Set<CalendarResource> resources, DateTime start, DateTime end})>
  booked =
      <({Set<CalendarResource> resources, DateTime start, DateTime end})>[];

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    booked.add((
      resources: Set<CalendarResource>.of(resources),
      start: start,
      end: end,
    ));
    return super.visitBooked(resources, start, end, visit);
  }
}

/// A caching store counting its `addListener` and `removeListener` calls.
final class CountingStore extends CachingCalendarStore<String> {
  CountingStore({required super.dataSource, super.zone});

  int added = 0;

  int removed = 0;

  @override
  void addListener(VoidCallback listener) {
    added++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    removed++;
    super.removeListener(listener);
  }
}

/// A caching store on [source], disposed at the test's end.
CountingStore heldStore(FakeDataSource source, {tz.Location? zone}) {
  final store = CountingStore(dataSource: source, zone: zone);
  addTearDown(store.dispose);
  return store;
}

/// A policy closing Tuesday 2026-04-21 and leaving every other day open.
final class ClosedTuesday extends CalendarEditPolicy<String> {
  const ClosedTuesday();

  @override
  DateTime? earliestStartOn(DateTime day, CalendarNow now) {
    if (CalendarDates.dayNumber(day) == CalendarDates.dayNumber(dayOf(1))) {
      return null;
    }
    return day;
  }
}

/// A rule asking [inner] each of its three questions and answering as it
/// does, recording in [asked] the start of each candidate its [answerOf] is
/// asked of.
final class RecordsAnswers extends CalendarBookingRule<String> {
  RecordsAnswers(this.inner);

  final CalendarBookingRule<String> inner;

  final List<DateTime> asked = <DateTime>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return inner.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    asked.add(ask.candidate.start);
    return inner.answerOf(ask, booked);
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    return inner.startLimitsOf(ask);
  }
}

/// A rule whose range [rangeFor] gives, admitting every change.
final class PassRangeRule extends CalendarBookingRule<String> {
  const PassRangeRule(this.rangeFor);

  final CalendarBookingRange? Function(CalendarBookingAsk<String> ask) rangeFor;

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return rangeFor(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return CalendarBookingAnswer.admitted;
  }
}

/// A rule whose range is Wednesday 2026-04-22 and whose answer throws
/// [StateError].
final class WednesdayThrower extends CalendarBookingRule<String> {
  const WednesdayThrower();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(start: dayOf(2), end: dayOf(3));
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    throw StateError("Wednesday's rule failed");
  }
}

/// SR2's policy: the per-resource policy, A's availability and a weekly
/// hours cap.
CalendarEditRules<String> sr2Rules() {
  return rulesOf(<CalendarEditPolicy<String>>[
    availabilityOfA,
    WeeklyHoursCap(),
  ]);
}

/// SR2 over [store] on [source]: A's search from Tuesday over 3 days reads
/// Tuesday to Thursday, then the cap week's other days, and finds A at
/// Tuesday 12:00; or where [fail], fails with the first read's error.
Future<void> sr2(
  CountingStore store,
  FakeDataSource source, {
  required bool fail,
}) async {
  final rules = sr2Rules();
  final outcome = follow(searchOf(store, rules).searchSlots(queryOfA()));
  expect(readsOf(source), isEmpty);
  await settle();
  final reads = readsOf(source);
  expect(reads, hasLength(1));
  expect(spanOf(reads.single), ("2026-04-21", "2026-04-23"));
  if (fail) {
    final failure = reads.single.fail("e2");
    await settle();
    expect(outcome.completions, 1);
    expect(outcome.error, same(failure));
    expect(outcome.slots, isNull);
    return;
  }
  // The source holds A's Tuesday entry, which every read of Tuesday answers.
  final held = <CalendarEntry<String>>[
    booking("a", on(1, 9), on(1, 12), <CalendarResource>{stylistA}),
  ];
  reads.single.succeed(held);
  await settle();
  expect(outcome.completions, 0);
  final more = readsOf(source);
  expect(more, hasLength(2));
  expect(spanOf(more.last), ("2026-04-20", "2026-04-26"));
  more.last.succeed(held);
  await settle();
  expect(outcome.completions, 1);
  expect(outcome.slots, <CalendarSlot>[
    slotOf(on(1, 12), on(1, 12, 45), stylistA),
  ]);
  final answer = rules.bookingAnswerOf(
    CalendarOverlapCandidate<String>(
      start: on(1, 12),
      end: on(1, 12, 45),
      resources: <CalendarResource>{stylistA},
    ),
    store,
    mondayMorning,
  );
  expect(answer.refusals.whereType<CalendarScheduleUnreadDays>(), isEmpty);
  expect(answer.refusals, isEmpty);
}

/// SR3's failure at once over [store] on [source]: Tuesday marked
/// `readFailed`, A's search from Tuesday sends no read and fails with
/// that failure's error. Returns that error.
Future<Object> sr3FailsAtOnce(
  CountingStore store,
  FakeDataSource source,
) async {
  store.prefetch(dayOf(1), dayOf(1));
  final failure = readsOf(source).single.fail("e1");
  await settle();
  expect(store.readFailed(dayOf(1)), isTrue);
  final outcome = follow(
    searchOf(
      store,
      rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]),
    ).searchSlots(queryOfA()),
  );
  await settle();
  expect(readsOf(source), hasLength(1));
  expect(outcome.completions, 1);
  expect(outcome.error, same(failure));
  return failure;
}

/// SR8 over [store] on [source], whose zone is America/New_York: setting
/// the zone to America/Los_Angeles while the first read is held ends the
/// wait, and the search finds the slot the new read's answer leaves.
Future<void> sr8(CountingStore store, FakeDataSource source) async {
  final la = tz.getLocation("America/Los_Angeles");
  final rules = rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]);
  final search = CalendarStoreSlotSearch<String>(
    reader: store,
    rules: rules,
    now: () {
      final time = tz.TZDateTime.from(
        DateTime.utc(2026, 4, 20, 12),
        store.zone!,
      );
      return CalendarNow(time: time, today: time);
    },
  );
  final outcome = follow(search.searchSlots(queryOfA()));
  await settle();
  final held = readsOf(source).single;
  store.zone = la;
  await settle();
  expect(outcome.completions, 0);
  final reads = readsOf(source);
  expect(reads, hasLength(2));
  final read = reads.last;
  // The source reads device days, which cover the zone's.
  expect(
    CalendarDates.dayNumber(read.first!),
    lessThanOrEqualTo(CalendarDates.dayNumber(dayOf(1))),
  );
  expect(
    CalendarDates.dayNumber(read.last!),
    greaterThanOrEqualTo(CalendarDates.dayNumber(dayOf(3))),
  );
  read.succeed(<CalendarEntry<String>>[
    booking(
      "a",
      tz.TZDateTime(la, 2026, 4, 21, 9),
      tz.TZDateTime(la, 2026, 4, 21, 12),
      <CalendarResource>{stylistA},
    ),
  ]);
  await settle();
  expect(outcome.completions, 1);
  expect(outcome.slots, <CalendarSlot>[
    slotOf(
      tz.TZDateTime(la, 2026, 4, 21, 12),
      tz.TZDateTime(la, 2026, 4, 21, 12, 45),
      stylistA,
    ),
  ]);
  final tuesday = CalendarDates.dateOfDayNumber(
    CalendarDates.dayNumber(dayOf(1)),
    zone: la,
  );
  final before = <String?>[
    for (final shown in store.entriesOn(tuesday)) shown.entry.id,
  ];
  held.succeed(<CalendarEntry<String>>[
    booking(
      "late",
      tz.TZDateTime(la, 2026, 4, 21, 13),
      tz.TZDateTime(la, 2026, 4, 21, 14),
      <CalendarResource>{stylistA},
    ),
  ]);
  await settle();
  expect(<String?>[
    for (final shown in store.entriesOn(tuesday)) shown.entry.id,
  ], before);
  expect(before, <String?>["a"]);
  expect(outcome.completions, 1);
}

void main() {
  setUpAll(ensureZones);

  test("SR1 the search finds each resource's first free slots within its "
      "availability and booking window, merged by start, ties in the "
      "query's order, each admitted by the schedule check", () async {
    final aHours = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
      ),
    );
    final bHours = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[stretch(9, 16, startMinute: 30)],
      ),
    );
    final cHours = CalendarAvailability(
      weekly: CalendarWeeklyHours(
        tuesday: <CalendarDayHours>[stretch(8, 12)],
        thursday: <CalendarDayHours>[stretch(8, 12)],
      ),
    );
    final rules = rulesOf(<CalendarEditPolicy<String>>[
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: aHours,
          stylistB: bHours,
          stylistC: cHours,
        },
      ),
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          stylistA: CalendarBookingWindow(
            notice: const Duration(hours: 24),
            horizonDays: 30,
          ),
          stylistB: CalendarBookingWindow(
            notice: const Duration(hours: 2),
            horizonDays: 30,
          ),
          stylistC: CalendarBookingWindow(horizonDays: 30),
        },
      ),
    ]);
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        booking("a1", on(1, 9), on(1, 10), <CalendarResource>{stylistA}),
        booking("a2", on(1, 10, 30), on(1, 12), <CalendarResource>{stylistA}),
        booking("b1", on(1, 10, 30), on(1, 11, 30), <CalendarResource>{
          stylistB,
        }),
        booking("c1", on(1, 8), on(1, 9, 15), <CalendarResource>{stylistC}),
      ],
    );
    addTearDown(store.dispose);
    final search = searchOf(store, rules);
    Future<List<CalendarSlot>> searchFor(
      List<CalendarResource> resources, {
      int minutes = 45,
      int count = 1,
    }) {
      return search.searchSlots(
        CalendarSlotQuery(
          length: Duration(minutes: minutes),
          resources: resources,
          from: dayOf(1),
          days: 14,
          count: count,
        ),
      );
    }

    final ofA = await searchFor(<CalendarResource>[stylistA]);
    expect(ofA, <CalendarSlot>[slotOf(on(1, 13), on(1, 13, 45), stylistA)]);
    final abc = await searchFor(<CalendarResource>[
      stylistA,
      stylistB,
      stylistC,
    ]);
    expect(abc, <CalendarSlot>[slotOf(on(1, 9, 30), on(1, 10, 15), stylistB)]);
    final acb = await searchFor(<CalendarResource>[
      stylistA,
      stylistC,
      stylistB,
    ]);
    expect(acb, <CalendarSlot>[slotOf(on(1, 9, 30), on(1, 10, 15), stylistC)]);
    final three = await searchFor(<CalendarResource>[
      stylistA,
      stylistB,
      stylistC,
    ], count: 3);
    expect(three, <CalendarSlot>[
      slotOf(on(1, 9, 30), on(1, 10, 15), stylistB),
      slotOf(on(1, 9, 30), on(1, 10, 15), stylistC),
      slotOf(on(1, 9, 45), on(1, 10, 30), stylistC),
    ]);
    final long = await searchFor(<CalendarResource>[stylistA], minutes: 300);
    expect(long, isEmpty);
    for (final slot in <CalendarSlot>[...ofA, ...three]) {
      final check = CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(slot.start, slot.end, isAllDay: false),
        rules: rules,
        now: mondayMorning,
        resources: <CalendarResource>{slot.resource!},
        booked: store,
      );
      expect(check.problems, isEmpty, reason: "$slot");
    }
  });

  test("SR2 the search reads the unread days it searches, then the unread "
      "days a rule's range holds, and answers once they are read; a failed "
      "read fails it with the source's error", () async {
    final source = FakeDataSource();
    final store = heldStore(source);
    await sr2(store, source, fail: false);
    final failing = FakeDataSource();
    await sr2(heldStore(failing), failing, fail: true);
  });

  test(
    "SR3 a failed day fails the search at once until a retry reads it "
    "again, and the days before today are neither searched nor read",
    () async {
      final source = FakeDataSource();
      final store = heldStore(source);
      await sr3FailsAtOnce(store, source);
      store.retry(dayOf(1), dayOf(1));
      final outcome = follow(
        searchOf(
          store,
          rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]),
        ).searchSlots(queryOfA()),
      );
      await settle();
      expect(outcome.completions, 0);
      for (final call in readsOf(source).skip(1)) {
        call.succeed(<CalendarEntry<String>>[]);
      }
      await settle();
      expect(outcome.completions, 1);
      expect(outcome.slots, <CalendarSlot>[
        slotOf(on(1, 9), on(1, 9, 45), stylistA),
      ]);

      final fresh = FakeDataSource();
      final unread = heldStore(fresh);
      unread.prefetch(DateTime(2026, 4, 18), DateTime(2026, 4, 18));
      readsOf(fresh).single.fail("e0");
      await settle();
      expect(unread.readFailed(DateTime(2026, 4, 18)), isTrue);
      final past = follow(
        searchOf(
          unread,
          rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]),
        ).searchSlots(
          CalendarSlotQuery(
            length: const Duration(minutes: 45),
            resources: const <CalendarResource>[stylistA],
            from: DateTime(2026, 4, 17),
            days: 7,
          ),
        ),
      );
      await settle();
      final reads = readsOf(fresh);
      expect(reads, hasLength(2));
      expect(spanOf(reads.last), ("2026-04-20", "2026-04-23"));
      reads.last.succeed(<CalendarEntry<String>>[]);
      await settle();
      expect(past.completions, 1);
      expect(past.slots, <CalendarSlot>[
        slotOf(on(0, 9), on(0, 9, 45), stylistA),
      ]);
    },
  );

  test("SR4 on a day whose clock repeats a stretch the search answers both "
      "passes' slots in the order of their instants, tests only slots "
      "within the availability, and starts where a create does", () async {
    final havana = tz.getLocation("America/Havana");
    // 2026-11-01: 00:00 to 01:00 runs twice, first at UTC-4, then UTC-5.
    tz.TZDateTime first(int hour, int minute) {
      return tz.TZDateTime.from(
        DateTime.utc(2026, 11, 1, 4 + hour, minute),
        havana,
      );
    }

    tz.TZDateTime second(int hour, int minute) {
      return tz.TZDateTime.from(
        DateTime.utc(2026, 11, 1, 5 + hour, minute),
        havana,
      );
    }

    final noon = tz.TZDateTime(havana, 2026, 10, 31, 12);
    final now = CalendarNow(time: noon, today: noon);
    final day = DateTime(2026, 11, 1);
    final store = MemoryCalendarStore<String>(zone: havana);
    addTearDown(store.dispose);
    final plain = searchOf(
      store,
      rulesOf(const <CalendarEditPolicy<String>>[]),
      now: now,
    );
    Future<List<CalendarSlot>> none(int minutes, int step, int count) {
      return plain.searchSlots(
        CalendarSlotQuery(
          length: Duration(minutes: minutes),
          resources: const <CalendarResource>[],
          from: day,
          days: 1,
          count: count,
          slotMinutes: step,
        ),
      );
    }

    expect(await none(60, 60, 4), <CalendarSlot>[
      slotOf(first(0, 0), second(0, 0)),
      slotOf(second(0, 0), second(1, 0)),
      slotOf(second(1, 0), second(2, 0)),
      slotOf(second(2, 0), second(3, 0)),
    ]);
    expect(await none(60, 15, 6), <CalendarSlot>[
      slotOf(first(0, 0), second(0, 0)),
      slotOf(first(0, 15), second(0, 15)),
      slotOf(first(0, 30), second(0, 30)),
      slotOf(first(0, 45), second(0, 45)),
      slotOf(second(0, 0), second(1, 0)),
      slotOf(second(0, 15), second(1, 15)),
    ]);

    final early = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
        stretch(0, 0, endMinute: 15),
        stretch(0, 2, startMinute: 45),
      ]),
    );
    final recording = RecordingStore(zone: havana);
    addTearDown(recording.dispose);
    final availability = CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{stylistA: early},
    );
    final slots =
        await searchOf(
          recording,
          rulesOf(<CalendarEditPolicy<String>>[availability]),
          now: now,
        ).searchSlots(
          CalendarSlotQuery(
            length: const Duration(minutes: 30),
            resources: const <CalendarResource>[stylistA],
            from: day,
            days: 1,
            count: 3,
            slotMinutes: 15,
          ),
        );
    expect(slots, <CalendarSlot>[
      slotOf(first(0, 45), second(0, 15), stylistA),
      slotOf(second(0, 45), second(1, 15), stylistA),
      slotOf(second(1, 0), second(1, 30), stylistA),
    ]);
    expect(recording.booked, isNotEmpty);
    for (final call in recording.booked) {
      expect(call.resources, <CalendarResource>{stylistA});
      expect(early.holds(call.start, call.end), isTrue, reason: "$call");
    }

    final late = CalendarNow(time: first(0, 50), today: first(0, 50));
    final windowRules = rulesOf(<CalendarEditPolicy<String>>[
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          stylistA: CalendarBookingWindow(),
        },
      ),
    ]);
    final fromLate = await searchOf(store, windowRules, now: late).searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 60),
        resources: const <CalendarResource>[stylistA],
        from: day,
        days: 1,
        count: 2,
        slotMinutes: 15,
      ),
    );
    expect(fromLate, <CalendarSlot>[
      slotOf(second(0, 0), second(1, 0), stylistA),
      slotOf(second(0, 15), second(1, 15), stylistA),
    ]);
    final created = windowRules.createSlotOn(
      CalendarDates.dateOfDayNumber(CalendarDates.dayNumber(day), zone: havana),
      late,
      entries: const <CalendarEntry<String>>[],
      notBeforeNow: true,
      resources: <CalendarResource>{stylistA},
      booked: store,
    );
    expect(created, isNotNull);
    expect(created!.start.isAtSameMomentAs(fromLate.first.start), isTrue);
  });

  test("SR5 a query checks its values with an ArgumentError naming each, "
      "and queries and slots compare by their fields", () {
    void throwsNaming(String name, CalendarSlotQuery Function() make) {
      expect(
        make,
        throwsA(
          isA<ArgumentError>().having(
            (error) {
              return error.name;
            },
            "name",
            name,
          ),
        ),
      );
    }

    CalendarSlotQuery queryWith({
      Duration length = const Duration(minutes: 45),
      List<CalendarResource> resources = const <CalendarResource>[stylistA],
      int days = 1,
      int count = 1,
      int? slotMinutes,
    }) {
      return CalendarSlotQuery(
        length: length,
        resources: resources,
        from: dayOf(1),
        days: days,
        count: count,
        slotMinutes: slotMinutes,
      );
    }

    throwsNaming("length", () {
      return queryWith(length: Duration.zero);
    });
    throwsNaming("length", () {
      return queryWith(length: const Duration(minutes: -15));
    });
    throwsNaming("length", () {
      return queryWith(length: const Duration(minutes: 45, seconds: 30));
    });
    throwsNaming("resources", () {
      return queryWith(
        resources: const <CalendarResource>[stylistA, stylistB, stylistA],
      );
    });
    throwsNaming("days", () {
      return queryWith(days: 0);
    });
    throwsNaming("count", () {
      return queryWith(count: 0);
    });
    throwsNaming("slotMinutes", () {
      return queryWith(slotMinutes: 7);
    });
    expect(queryWith(slotMinutes: 30).slotMinutes, 30);

    final query = queryWith(
      resources: const <CalendarResource>[stylistA, stylistB],
    );
    expect(
      query,
      queryWith(resources: const <CalendarResource>[stylistA, stylistB]),
    );
    expect(
      query.hashCode,
      queryWith(
        resources: const <CalendarResource>[stylistA, stylistB],
      ).hashCode,
    );
    expect(
      query,
      isNot(queryWith(resources: const <CalendarResource>[stylistB, stylistA])),
    );
    expect(
      query,
      isNot(
        queryWith(
          resources: const <CalendarResource>[stylistA, stylistB],
          length: const Duration(minutes: 60),
        ),
      ),
    );
    expect(
      query,
      isNot(
        queryWith(
          resources: const <CalendarResource>[stylistA, stylistB],
          days: 2,
        ),
      ),
    );
    expect(
      query,
      isNot(
        queryWith(
          resources: const <CalendarResource>[stylistA, stylistB],
          count: 2,
        ),
      ),
    );
    expect(
      query,
      isNot(
        queryWith(
          resources: const <CalendarResource>[stylistA, stylistB],
          slotMinutes: 15,
        ),
      ),
    );
    expect(
      query,
      isNot(
        CalendarSlotQuery(
          length: const Duration(minutes: 45),
          resources: const <CalendarResource>[stylistA, stylistB],
          from: dayOf(2),
          days: 1,
        ),
      ),
    );
    expect(() {
      query.resources.add(stylistC);
    }, throwsUnsupportedError);

    final slot = slotOf(on(1, 9), on(1, 10), stylistA);
    expect(slot, slotOf(on(1, 9), on(1, 10), stylistA));
    expect(slot.hashCode, slotOf(on(1, 9), on(1, 10), stylistA).hashCode);
    expect(slot, isNot(slotOf(on(1, 9), on(1, 10), stylistB)));
    expect(slot, isNot(slotOf(on(1, 9), on(1, 10))));
    expect(slot, isNot(slotOf(on(1, 9, 15), on(1, 10), stylistA)));
    expect(slot, isNot(slotOf(on(1, 9), on(1, 10, 15), stylistA)));
  });

  test(
    "SR6 the search's days, grid, resources, windows and closed days",
    () async {
      final hours = stretch(8, 18);
      final store = RecordingStore();
      addTearDown(store.dispose);
      final plainRules = rulesOf(
        const <CalendarEditPolicy<String>>[],
        hours: hours,
      );
      final plain = searchOf(store, plainRules);
      final spanned = await plain.searchSlots(
        queryOfA(minutes: 60, days: 1, count: 1000),
      );
      expect(spanned, hasLength(37));
      expect(spanned.first, slotOf(on(1, 8), on(1, 9), stylistA));
      expect(spanned.last, slotOf(on(1, 17), on(1, 18), stylistA));

      final ofNone = await plain.searchSlots(
        CalendarSlotQuery(
          length: const Duration(minutes: 60),
          resources: const <CalendarResource>[],
          from: dayOf(1),
          days: 1,
          count: 2,
        ),
      );
      expect(ofNone, <CalendarSlot>[
        slotOf(on(1, 8), on(1, 9)),
        slotOf(on(1, 8, 15), on(1, 9, 15)),
      ]);

      final past = await plain.searchSlots(
        CalendarSlotQuery(
          length: const Duration(minutes: 60),
          resources: const <CalendarResource>[stylistA],
          from: DateTime(2026, 4, 18),
          days: 2,
          count: 1000,
        ),
      );
      expect(past, isEmpty);

      final allDay = rulesOf(const <CalendarEditPolicy<String>>[]);
      final today = await searchOf(
        store,
        allDay,
      ).searchSlots(queryOfA(minutes: 60, from: 0, days: 1, count: 1000));
      expect(today.first, slotOf(on(0, 8), on(0, 9), stylistA));
      for (final slot in today) {
        expect(slot.start.isBefore(mondayMorning.timeOnToday), isFalse);
        expect(slot.start.minute % 15, 0);
      }

      final halfHours = await plain.searchSlots(
        CalendarSlotQuery(
          length: const Duration(minutes: 60),
          resources: const <CalendarResource>[stylistA],
          from: dayOf(1),
          days: 1,
          count: 3,
          slotMinutes: 30,
        ),
      );
      expect(halfHours, <CalendarSlot>[
        slotOf(on(1, 8), on(1, 9), stylistA),
        slotOf(on(1, 8, 30), on(1, 9, 30), stylistA),
        slotOf(on(1, 9), on(1, 10), stylistA),
      ]);

      final offGrid = searchOf(
        store,
        rulesOf(
          const <CalendarEditPolicy<String>>[],
          hours: stretch(8, 18, startMinute: 15),
        ),
      );
      await expectLater(
        offGrid.searchSlots(
          CalendarSlotQuery(
            length: const Duration(minutes: 60),
            resources: const <CalendarResource>[stylistA],
            from: dayOf(1),
            days: 1,
            slotMinutes: 30,
          ),
        ),
        throwsArgumentError,
      );

      final horizon = await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[
          CalendarBookingWindowRule<String>(
            resources: <CalendarResource, CalendarBookingWindow>{
              stylistA: CalendarBookingWindow(horizonDays: 1),
            },
          ),
        ]),
      ).searchSlots(queryOfA(minutes: 60, from: 0, days: 7, count: 1000));
      expect(horizon, hasLength(154));
      expect(horizon.first, slotOf(on(0, 8), on(0, 9), stylistA));
      expect(horizon.last, slotOf(on(1, 23), on(2, 0), stylistA));

      store.booked.clear();
      final notice = await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[
          CalendarBookingWindowRule<String>(
            resources: <CalendarResource, CalendarBookingWindow>{
              stylistA: CalendarBookingWindow(
                notice: const Duration(hours: 24),
              ),
            },
          ),
        ]),
      ).searchSlots(queryOfA(minutes: 60, from: 0, days: 2));
      expect(notice, <CalendarSlot>[slotOf(on(1, 8), on(1, 9), stylistA)]);
      expect(store.booked, isNotEmpty);
      for (final call in store.booked) {
        expect(call.resources, <CalendarResource>{stylistA});
        expect(
          CalendarDates.dayNumber(call.start),
          isNot(CalendarDates.dayNumber(dayOf(0))),
          reason: "$call",
        );
      }

      // A booking at the end of A's Tuesday leaves its window's last starts
      // taken, and the walk tests no start after the window's last.
      final bounded = RecordingStore(
        entries: <CalendarEntry<String>>[
          booking("late", on(1, 16, 30), on(1, 17), <CalendarResource>{
            stylistA,
          }),
        ],
      );
      addTearDown(bounded.dispose);
      final inWindow = await searchOf(
        bounded,
        rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]),
      ).searchSlots(queryOfA(days: 1, count: 1000));
      expect(inWindow, hasLength(28));
      expect(inWindow.last, slotOf(on(1, 15, 45), on(1, 16, 30), stylistA));
      expect(bounded.booked, isNotEmpty);
      for (final call in bounded.booked) {
        expect(workweek.holds(call.start, call.end), isTrue, reason: "$call");
      }

      final closed = await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[
          const ClosedTuesday(),
          availabilityOfA,
        ]),
      ).searchSlots(queryOfA(minutes: 60, from: 1, days: 2, count: 1000));
      expect(closed, hasLength(29));
      for (final slot in closed) {
        expect(
          CalendarDates.isoDate(slot.start),
          "2026-04-22",
          reason: "$slot",
        );
      }
      expect(closed.first, slotOf(on(2, 9), on(2, 10), stylistA));
      expect(closed.last, slotOf(on(2, 16), on(2, 17), stylistA));
    },
  );

  test("SR7 a stale day is read again and answered at once over the entries "
      "the store holds there", () async {
    final source = FakeDataSource();
    final store = heldStore(source);
    store.show(dayOf(0), dayOf(0));
    readsOf(source).single.succeed(<CalendarEntry<String>>[]);
    await settle();
    store.prefetch(dayOf(1), dayOf(3));
    readsOf(source).last.succeed(<CalendarEntry<String>>[
      booking("a", on(1, 9), on(1, 10), <CalendarResource>{stylistA}),
    ]);
    await settle();
    store.invalidate(dayOf(1), dayOf(3));
    await settle();
    for (var day = 1; day <= 3; day++) {
      expect(store.isStale(dayOf(day)), isTrue);
    }
    expect(readsOf(source), hasLength(2));
    final outcome = follow(
      searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]),
      ).searchSlots(queryOfA()),
    );
    await settle();
    final reads = readsOf(source);
    expect(reads, hasLength(3));
    expect(spanOf(reads.last), ("2026-04-21", "2026-04-23"));
    expect(outcome.completions, 1);
    expect(outcome.slots, <CalendarSlot>[
      slotOf(on(1, 10), on(1, 10, 45), stylistA),
    ]);
  });

  test("SR8 a zone change ends the search's wait, which reads the query's "
      "days on the new clock", () async {
    final source = FakeDataSource();
    final store = heldStore(source, zone: tz.getLocation("America/New_York"));
    await sr8(store, source);
  });

  test("SR9 the search completes once on a read answered or failed within "
      "the call, and removes each listener it adds", () async {
    final rules = rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]);

    final answering = FakeDataSource()..answerNow = <CalendarEntry<String>>[];
    final answered = heldStore(answering);
    final found = follow(searchOf(answered, rules).searchSlots(queryOfA()));
    await settle();
    expect(found.completions, 1);
    expect(found.slots, <CalendarSlot>[
      slotOf(on(1, 9), on(1, 9, 45), stylistA),
    ]);
    expect(answered.removed, answered.added);

    final failure = SourceFailure("thrown");
    final throwing = FakeDataSource()..thrown = failure;
    final thrown = heldStore(throwing);
    final failed = follow(searchOf(thrown, rules).searchSlots(queryOfA()));
    await settle();
    expect(failed.completions, 1);
    expect(failed.error, same(failure));
    expect(thrown.added, greaterThan(0));
    expect(thrown.removed, thrown.added);

    final staleSource = FakeDataSource()..answerNow = <CalendarEntry<String>>[];
    final stale = heldStore(staleSource);
    stale.show(dayOf(0), dayOf(0));
    stale.prefetch(dayOf(1), dayOf(3));
    await settle();
    stale.invalidate(dayOf(1), dayOf(3));
    await settle();
    expect(stale.isStale(dayOf(1)), isTrue);
    staleSource.thrown = failure;
    final staleFailed = follow(
      searchOf(
        stale,
        CalendarEditRules<String>(
          policy: const NoResourceOverlapsPolicy<String, Stylist>(),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
      ).searchSlots(queryOfA()),
    );
    await settle();
    expect(staleFailed.completions, 1);
    expect(staleFailed.error, same(failure));
    expect(staleFailed.slots, isNull);
    expect(stale.readFailed(dayOf(1)), isTrue);
    expect(stale.removed, stale.added);

    for (final fail in <bool>[false, true]) {
      final source = FakeDataSource();
      final store = heldStore(source);
      await sr2(store, source, fail: fail);
      expect(store.added, greaterThan(0));
      expect(store.removed, store.added, reason: "SR2, fail: $fail");
    }
    final atOnceSource = FakeDataSource();
    final atOnce = heldStore(atOnceSource);
    await sr3FailsAtOnce(atOnce, atOnceSource);
    expect(atOnce.removed, atOnce.added);
    final zoneSource = FakeDataSource();
    final zoned = heldStore(
      zoneSource,
      zone: tz.getLocation("America/New_York"),
    );
    await sr8(zoned, zoneSource);
    expect(zoned.added, greaterThan(0));
    expect(zoned.removed, zoned.added);
  });

  test("SR10 a rule's throw after a read fails the search and reports "
      "nothing", () async {
    final reported = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() {
      FlutterError.onError = onError;
    });
    final source = FakeDataSource();
    final store = heldStore(source);
    store.prefetch(dayOf(1), dayOf(1));
    readsOf(source).single.succeed(<CalendarEntry<String>>[]);
    await settle();
    final outcome = follow(
      searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[const WednesdayThrower()]),
      ).searchSlots(queryOfA(days: 1)),
    );
    await settle();
    final reads = readsOf(source);
    expect(reads, hasLength(2));
    expect(spanOf(reads.last), ("2026-04-22", "2026-04-22"));
    expect(outcome.completions, 0);
    reads.last.succeed(<CalendarEntry<String>>[]);
    await settle();
    expect(outcome.completions, 1);
    expect(outcome.error, isA<StateError>());
    expect(reported, isEmpty);
  });

  test(
    "SR11 a caller searching at each notify sends one read per failure",
    () async {
      final source = FakeDataSource();
      final store = heldStore(source);
      final rules = rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]);
      final outcomes = <Outcome>[];
      var notified = 0;
      store.addListener(() {
        notified++;
        outcomes.add(follow(searchOf(store, rules).searchSlots(queryOfA())));
      });
      outcomes.add(follow(searchOf(store, rules).searchSlots(queryOfA())));
      await settle();
      expect(readsOf(source), hasLength(1));
      final failure = readsOf(source).single.fail("e1");
      await settle();
      await settle();
      expect(notified, 1);
      expect(outcomes, hasLength(2));
      for (final outcome in outcomes) {
        expect(outcome.completions, 1);
        expect(outcome.error, same(failure));
      }
      expect(readsOf(source), hasLength(1));
    },
  );

  group("marks", () {
    final rules = rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]);

    /// Reads Wednesday through [store] with A booked 09:00 to 12:00, takes
    /// it to have changed and fails its next read, so it is read and
    /// marked. Returns that failure.
    Future<Object> markWednesday(
      CountingStore store,
      FakeDataSource source,
    ) async {
      store.prefetch(dayOf(2), dayOf(2));
      readsOf(source).last.succeed(<CalendarEntry<String>>[
        booking("w", on(2, 9), on(2, 12), <CalendarResource>{stylistA}),
      ]);
      await settle();
      store.invalidate(dayOf(2), dayOf(2));
      store.prefetch(dayOf(2), dayOf(2));
      final failure = readsOf(source).last.fail("e1");
      await settle();
      expect(store.isRead(dayOf(2)), isTrue);
      expect(store.readFailed(dayOf(2)), isTrue);
      expect(store.isStale(dayOf(2)), isFalse);
      return failure;
    }

    /// Reads [day] through [store], empty.
    Future<void> readEmpty(
      CountingStore store,
      FakeDataSource source,
      int day,
    ) async {
      store.prefetch(dayOf(day), dayOf(day));
      readsOf(source).last.succeed(<CalendarEntry<String>>[]);
      await settle();
    }

    /// Fails [store]'s read of [day], unread, with [message].
    Future<Object> failRead(
      CountingStore store,
      FakeDataSource source,
      int day,
      String message,
    ) async {
      store.prefetch(dayOf(day), dayOf(day));
      final failure = readsOf(source).last.fail(message);
      await settle();
      expect(store.readFailed(dayOf(day)), isTrue);
      return failure;
    }

    test("SR12 a day the round searches whose read failed, read or unread, "
        "fails the search at once with its mark's error", () async {
      final source = FakeDataSource();
      final store = heldStore(source);
      final e1 = await markWednesday(store, source);
      await readEmpty(store, source, 1);
      await readEmpty(store, source, 3);
      final sent = readsOf(source).length;
      final wednesday = follow(
        searchOf(store, rules).searchSlots(queryOfA(from: 2, days: 1)),
      );
      await settle();
      expect(readsOf(source), hasLength(sent));
      expect(wednesday.completions, 1);
      expect(wednesday.error, same(e1));
      final thursday = follow(
        searchOf(store, rules).searchSlots(queryOfA(from: 3, days: 1)),
      );
      await settle();
      expect(thursday.slots, <CalendarSlot>[
        slotOf(on(3, 9), on(3, 9, 45), stylistA),
      ]);

      final unreadSource = FakeDataSource();
      final unread = heldStore(unreadSource);
      final wednesdayError = await markWednesday(unread, unreadSource);
      final e0 = await failRead(unread, unreadSource, 1, "e0");
      final e3 = await failRead(unread, unreadSource, 3, "e3");
      expect(e3, isNot(same(e0)));
      final before = readsOf(unreadSource).length;
      final fromTuesday = follow(
        searchOf(unread, rules).searchSlots(queryOfA(from: 1, days: 3)),
      );
      final fromWednesday = follow(
        searchOf(unread, rules).searchSlots(queryOfA(from: 2, days: 2)),
      );
      await settle();
      expect(readsOf(unreadSource), hasLength(before));
      expect(fromTuesday.error, same(e0));
      expect(fromWednesday.error, same(wednesdayError));
    });

    test("SR13 a day a rule's range holds whose read failed, read or unread, "
        "fails the search at once with the earliest such mark's error, and "
        "the unread days the pass records are read in one span whose marks "
        "end no wait", () async {
      Future<(CountingStore, FakeDataSource, Object)> setUpStore() async {
        final source = FakeDataSource();
        final store = heldStore(source);
        final e1 = await markWednesday(store, source);
        await readEmpty(store, source, 1);
        await readEmpty(store, source, 3);
        expect(store.isRead(dayOf(0)), isFalse);
        expect(store.isRead(dayOf(4)), isFalse);
        return (store, source, e1);
      }

      CalendarEditRules<String> passRules(
        CalendarBookingRange? Function(CalendarBookingAsk<String> ask) range,
      ) {
        return rulesOf(<CalendarEditPolicy<String>>[
          availabilityOfA,
          PassRangeRule(range),
        ]);
      }

      final (store, source, e1) = await setUpStore();
      final sent = readsOf(source).length;
      final ofWednesday = follow(
        searchOf(
          store,
          passRules((ask) {
            return CalendarBookingRange(start: dayOf(2), end: dayOf(3));
          }),
        ).searchSlots(queryOfA(days: 1)),
      );
      await settle();
      expect(readsOf(source), hasLength(sent));
      expect(ofWednesday.completions, 1);
      expect(ofWednesday.error, same(e1));

      final (later, laterSource, laterE1) = await setUpStore();
      final e4 = await failRead(later, laterSource, 4, "e4");
      final laterSent = readsOf(laterSource).length;
      final toSaturday = follow(
        searchOf(
          later,
          passRules((ask) {
            return CalendarBookingRange(start: dayOf(2), end: dayOf(5));
          }),
        ).searchSlots(queryOfA(days: 1)),
      );
      await settle();
      expect(readsOf(laterSource), hasLength(laterSent));
      expect(toSaturday.error, same(laterE1));
      expect(toSaturday.error, isNot(same(e4)));

      // A range holding only an unread failed day fails the search at once,
      // as a read failed day does, rather than reading it.
      final (unreadOnly, unreadSource, _) = await setUpStore();
      final fridayError = await failRead(unreadOnly, unreadSource, 4, "e4");
      expect(unreadOnly.isRead(dayOf(4)), isFalse);
      final unreadSent = readsOf(unreadSource).length;
      final ofFriday = follow(
        searchOf(
          unreadOnly,
          passRules((ask) {
            return CalendarBookingRange(start: dayOf(4), end: dayOf(5));
          }),
        ).searchSlots(queryOfA(days: 1)),
      );
      await settle();
      expect(readsOf(unreadSource), hasLength(unreadSent));
      expect(ofFriday.completions, 1);
      expect(ofFriday.error, same(fridayError));

      final (split, splitSource, _) = await setUpStore();
      final splitSent = readsOf(splitSource).length;
      final bySlot = follow(
        searchOf(
          split,
          passRules((ask) {
            final day = ask.candidate.start.hour < 12 ? 0 : 4;
            return CalendarBookingRange(start: dayOf(day), end: dayOf(day + 1));
          }),
        ).searchSlots(queryOfA(days: 1)),
      );
      await settle();
      final reads = readsOf(splitSource);
      expect(reads, hasLength(splitSent + 1));
      expect(spanOf(reads.last), ("2026-04-20", "2026-04-24"));
      expect(bySlot.completions, 0);
      reads.last.succeed(<CalendarEntry<String>>[]);
      await settle();
      expect(bySlot.completions, 1);
      expect(bySlot.slots, <CalendarSlot>[
        slotOf(on(1, 9), on(1, 9, 45), stylistA),
      ]);
    });
  });

  test(
    "SR14 a slot sharing time with an entry the policy lets a create "
    "share is not free: a room's search answers the slots no entry "
    "shares, in the order of their starts, testing each start once",
    () async {
      const room = Room("r");
      final store = RecordingStore(
        entries: <CalendarEntry<String>>[
          booking("r1", on(1, 9), on(1, 10), <CalendarResource>{room}),
          booking("r2", on(1, 16), on(1, 18), <CalendarResource>{room}),
        ],
      );
      addTearDown(store.dispose);
      final rules = rulesOf(
        const <CalendarEditPolicy<String>>[],
        hours: stretch(8, 18),
      );
      // Setup sanity: the per-stylist policy lets a create on the room share
      // the room's entries, so its walk holds a sharing slot it may fall back
      // to.
      expect(
        rules.policy.mayOverlap(
          CalendarOverlapCandidate<String>(
            start: on(1, 9),
            end: on(1, 10),
            resources: <CalendarResource>{room},
          ),
          store.storedEntry("r1")!,
        ),
        isTrue,
      );
      expect(
        rules.firstSlot(
          CalendarEarliestStart(dayOf(1), on(1, 15, 15)),
          throughSecondPass: true,
          elapsedMinutes: 60,
          resources: <CalendarResource>{room},
          booked: store,
        ),
        (start: on(1, 15, 15), end: on(1, 16, 15)),
      );
      store.booked.clear();
      final candidates = debugOverlapCandidateCount;
      final slots = await searchOf(store, rules).searchSlots(
        CalendarSlotQuery(
          length: const Duration(minutes: 60),
          resources: const <CalendarResource>[room],
          from: dayOf(1),
          days: 1,
          count: 1000,
        ),
      );
      expect(slots, <CalendarSlot>[
        slotOf(on(1, 8), on(1, 9), room),
        for (var minute = 10 * 60; minute <= 15 * 60; minute += 15)
          slotOf(on(1, 0, minute), on(1, 1, minute), room),
      ]);
      // The room's day is read once, by the lane-day's walk that tests each
      // start of the hours from 08:00 to 17:00, the last a 60-minute slot
      // has.
      expect(store.booked, hasLength(1));
      // Only the two walks that meet the room's entries ask the policy, once
      // each, on the first slot they share.
      expect(debugOverlapCandidateCount - candidates, 2);
    },
  );
  test("SR18 a search's later slot of a resource's day, from a start inside "
      "the stretches a buffer rule's refusal closed in an earlier slot's "
      "search, answers as under a rule asking the buffer rule as given, "
      "asking its answerOf less", () async {
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        booking("first", on(1, 10), on(1, 10, 30), <CalendarResource>{
          stylistA,
        }),
        booking("second", on(1, 11, 30), on(1, 12), <CalendarResource>{
          stylistA,
        }),
      ],
    );
    addTearDown(store.dispose);
    final buffer = CalendarBufferRule<String, Stylist>(
      buffer: const Duration(minutes: 15),
    );
    Future<(List<CalendarSlot>, List<DateTime>)> searchUnder(
      CalendarBookingRule<String> rule,
    ) async {
      final recording = RecordsAnswers(rule);
      final slots = await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[recording], hours: stretch(9, 14)),
      ).searchSlots(queryOfA(minutes: 15, days: 1, count: 6));
      return (slots, recording.asked);
    }

    final (slots, asked) = await searchUnder(buffer);
    final (given, askedAsGiven) = await searchUnder(
      AsksAsGiven<String>(buffer),
    );
    // Setup sanity: the search under the rule asked as given answers six
    // slots, the sixth slot's search starting at 11:15, inside the stretch
    // 11:15 to 12:15 that the refusal of 09:45, in the fourth slot's
    // search, closes beside 09:45 to 10:45; and it asks the rule of 10:30,
    // 11:15 and 12:00, which those stretches hold.
    expect(given, <CalendarSlot>[
      slotOf(on(1, 9), on(1, 9, 15), stylistA),
      slotOf(on(1, 9, 15), on(1, 9, 30), stylistA),
      slotOf(on(1, 9, 30), on(1, 9, 45), stylistA),
      slotOf(on(1, 10, 45), on(1, 11), stylistA),
      slotOf(on(1, 11), on(1, 11, 15), stylistA),
      slotOf(on(1, 12, 15), on(1, 12, 30), stylistA),
    ]);
    expect(askedAsGiven, <DateTime>[
      on(1, 9),
      on(1, 9, 15),
      on(1, 9, 30),
      on(1, 9, 45),
      on(1, 10, 30),
      on(1, 10, 45),
      on(1, 11),
      on(1, 11, 15),
      on(1, 12),
      on(1, 12, 15),
      on(1, 12, 30),
    ]);
    expect(slots, given);
    expect(asked, <DateTime>[
      on(1, 9),
      on(1, 9, 15),
      on(1, 9, 30),
      on(1, 9, 45),
      on(1, 10, 45),
      on(1, 11),
      on(1, 12, 15),
      on(1, 12, 30),
    ]);
  });

  test("SR17 on UTC's clock, beside a window naming St_Johns whose last day "
      "is Nov 6 there, the search answers 02:45Z of UTC's Nov 7, which "
      "St_Johns' clock reads as Nov 6 23:15", () async {
    final stJohns = tz.getLocation("America/St_Johns");
    // Setup sanity: St_Johns' clock reads 02:30Z as Nov 7 and 02:45Z as Nov
    // 6.
    expect(
      tz.TZDateTime.from(DateTime.utc(2010, 11, 7, 2, 30), stJohns).day,
      7,
    );
    expect(
      tz.TZDateTime.from(DateTime.utc(2010, 11, 7, 2, 45), stJohns).day,
      6,
    );
    final store = MemoryCalendarStore<String>(zone: tz.UTC);
    addTearDown(store.dispose);
    final now = CalendarNow(
      time: tz.TZDateTime(tz.UTC, 2010, 11, 1, 12),
      today: tz.TZDateTime(tz.UTC, 2010, 11, 1),
    );
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        CalendarBookingWindowRule<String>(
          resources: <CalendarResource, CalendarBookingWindow>{
            const Room("a"): CalendarBookingWindow(
              horizonDays: 5,
              zone: stJohns,
            ),
          },
        ),
      ]),
      hours: stretch(2, 3, startMinute: 30, endMinute: 30),
      slotMinutes: 15,
    );
    final slots = await searchOf(store, rules, now: now).searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 15),
        resources: const <CalendarResource>[Room("a")],
        from: tz.TZDateTime(tz.UTC, 2010, 11, 7),
        days: 2,
        count: 1,
      ),
    );
    for (final slot in slots) {
      expect(
        rules
            .bookingAnswerOf(
              CalendarOverlapCandidate<String>(
                start: slot.start,
                end: slot.end,
                resources: <CalendarResource>{const Room("a")},
              ),
              store,
              now,
            )
            .refusals,
        isEmpty,
        reason: "the booking path admits the slot from ${slot.start}",
      );
    }
    expect(
      <(int, int, CalendarResource?)>[
        for (final slot in slots)
          (
            slot.start.microsecondsSinceEpoch,
            slot.end.microsecondsSinceEpoch,
            slot.resource,
          ),
      ],
      <(int, int, CalendarResource?)>[
        (
          DateTime.utc(2010, 11, 7, 2, 45).microsecondsSinceEpoch,
          DateTime.utc(2010, 11, 7, 3).microsecondsSinceEpoch,
          const Room("a"),
        ),
      ],
    );
  });

  test("SR15 a search reads on only while it lacks slots: a failed day past "
      "the days its answer needs fails nothing and is not read, and each "
      "read on spans twice the days of the one before", () async {
    final source = FakeDataSource();
    final store = heldStore(source);
    final rules = rulesOf(<CalendarEditPolicy<String>>[availabilityOfA]);
    // Day 60, a Friday in June, read and failed.
    store.prefetch(dayOf(60), dayOf(60));
    readsOf(source).single.fail("far");
    await settle();
    expect(store.readFailed(dayOf(60)), isTrue);

    final one = follow(searchOf(store, rules).searchSlots(queryOfA(days: 200)));
    await settle();
    expect(readsOf(source).skip(1).map(spanOf), <(String, String)>[
      ("2026-04-21", "2026-04-27"),
    ]);
    readsOf(source).last.succeed(<CalendarEntry<String>>[]);
    await settle();
    expect(one.error, isNull);
    expect(one.slots, <CalendarSlot>[slotOf(on(1, 9), on(1, 9, 45), stylistA)]);

    // A week from Tuesday holds five workdays of 30 starts each, every 15
    // minutes from 09:00 to 16:15, so a 151st slot lies past it.
    final emptySource = FakeDataSource();
    final empty = heldStore(emptySource);
    final many = follow(
      searchOf(empty, rules).searchSlots(queryOfA(days: 200, count: 151)),
    );
    await settle();
    readsOf(emptySource).single.succeed(<CalendarEntry<String>>[]);
    await settle();
    expect(readsOf(emptySource).map(spanOf), <(String, String)>[
      ("2026-04-21", "2026-04-27"),
      ("2026-04-28", "2026-05-11"),
    ]);
    readsOf(emptySource).last.succeed(<CalendarEntry<String>>[]);
    await settle();
    expect(many.error, isNull);
    expect(many.slots, hasLength(151));
    expect(many.slots!.last, slotOf(on(8, 9), on(8, 9, 45), stylistA));
  });

  test("SR16 under a rule reading every entry the search skips Room a's "
      "time an entry on Room b holds", () async {
    const roomA = Room("a");
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        booking("roomB", on(1, 9), on(1, 10), <CalendarResource>{
          const Room("b"),
        }),
      ],
    );
    addTearDown(store.dispose);
    final hours = CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{roomA: workweek},
    );
    final query = CalendarSlotQuery(
      length: const Duration(minutes: 45),
      resources: const <CalendarResource>[roomA],
      from: dayOf(1),
      days: 1,
    );
    // Setup sanity: with no rule reading every entry, 09:00 is free.
    expect(
      await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[hours]),
      ).searchSlots(query),
      <CalendarSlot>[slotOf(on(1, 9), on(1, 9, 45), roomA)],
    );
    expect(
      await searchOf(
        store,
        rulesOf(<CalendarEditPolicy<String>>[hours, EveryEntryRule()]),
      ).searchSlots(query),
      <CalendarSlot>[slotOf(on(1, 10), on(1, 10, 45), roomA)],
    );
  });
}
