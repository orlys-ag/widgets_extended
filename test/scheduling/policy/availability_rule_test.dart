/// The availability rule and the notice-and-horizon rule: what each asks of
/// a change, the refusals each answers through the edit rules and the
/// schedule check, the range each reads, and their values; and the
/// availability rule's reading of the availability its reader holds.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart'
    show debugRecurrencePeriodCount;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/policy/edit_policy.dart'
    show debugCalendarChangeCount, debugOverlapCandidateCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../store/availability_source_doubles.dart'
    show salonAvailability, salonCalendarHours, salonHoursOfA;
import '../store/caching_calendar_store_test.dart' show FakeDataSource;
import '../zones.dart';
import 'booking_doubles.dart';

/// Monday 2026-04-20 plus [days] days, at [hour]:[minute].
DateTime on(int days, int hour, [int minute = 0]) {
  return DateTime(2026, 4, 20 + days, hour, minute);
}

/// The time the availability tests ask at, a week before their days.
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 4, 13, 7),
  today: DateTime(2026, 4, 13),
);

/// Monday 2026-04-20 at 08:00, the time the window tests ask at.
final CalendarNow mondayMorning = CalendarNow(
  time: DateTime(2026, 4, 20, 8),
  today: DateTime(2026, 4, 20),
);

/// The stretch from [startHour]:[startMinute] to [endHour].
CalendarDayHours stretch(int startHour, int endHour, {int startMinute = 0}) {
  return CalendarDayHours(startHour * 60 + startMinute, endHour * 60);
}

/// Monday to Friday, 09:00 to 17:00: A's availability unless a test says
/// otherwise.
final CalendarAvailability workweek = CalendarAvailability(
  weekly: CalendarWeeklyHours.on(
    CalendarWeekdaySet.workweek,
    <CalendarDayHours>[stretch(9, 17)],
  ),
);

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

/// The rules of the per-resource policy and [rule], over the whole day in
/// 15-minute slots.
CalendarEditRules<String> rulesOf(CalendarBookingRule<String> rule) {
  return CalendarEditRules<String>(
    policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      rule,
    ]),
    hours: CalendarDayHours.allDay,
    slotMinutes: 15,
  );
}

/// A store holding [entries], disposed at the test's end.
MemoryCalendarStore<String> storeOf(
  List<CalendarEntry<String>> entries, {
  tz.Location? zone,
}) {
  final store = MemoryCalendarStore<String>(entries: entries, zone: zone);
  addTearDown(store.dispose);
  return store;
}

/// The problems the check finds in the change of [entry], or with none a
/// create booking [resources], to [start] to [end], reading through
/// [booked].
List<CalendarScheduleProblem> problemsOf(
  CalendarEditRules<String> rules,
  DateTime start,
  DateTime end, {
  CalendarEntry<String>? entry,
  Set<CalendarResource>? resources,
  required CalendarBookingReader<String> booked,
  CalendarNow? now,
}) {
  return CalendarScheduleCheck<String>(
    schedule: CalendarSchedule.of(start, end, isAllDay: false),
    rules: rules,
    now: now ?? earlier,
    entry: entry,
    resources: resources,
    booked: booked,
  ).problems;
}

/// One stretch a [StretchReader] holds: its availability, or null for one
/// it does not know, from [from] to [to].
typedef Stretch = ({
  CalendarSourceAvailability? availability,
  DateTime from,
  DateTime to,
});

/// The refusals [rules]' booking rules beside their overlap rule answer of
/// [candidate] through [booked] at [earlier], each answer moving
/// `debugOverlapCandidateCount`, `debugCalendarChangeCount` and
/// `debugBookedEntryVisitCount` by none.
List<CalendarScheduleProblem> refusalsOf(
  CalendarEditRules<String> rules,
  CalendarOverlapCandidate<String> candidate,
  CalendarBookingReader<String> booked,
) {
  final candidates = debugOverlapCandidateCount;
  final changes = debugCalendarChangeCount;
  final visits = debugBookedEntryVisitCount;
  final refusals = rules
      .bookingAnswerOf(candidate, booked, earlier, withOverlapRule: false)
      .refusals;
  expect(debugOverlapCandidateCount, candidates);
  expect(debugCalendarChangeCount, changes);
  expect(debugBookedEntryVisitCount, visits);
  return refusals;
}

void main() {
  setUpAll(ensureZones);

  test("AR1 A's availability refuses A's bookings outside it, leaves B, "
      "which it gives none, unlimited, and refuses a booking of both where "
      "A is not available", () {
    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{stylistA: workweek},
      ),
    );
    final onA = booking("a", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
    });
    final onB = booking("b", on(1, 10), on(1, 11), <CalendarResource>{
      stylistB,
    });
    final onBoth = booking("ab", on(1, 10), on(1, 11), <CalendarResource>{
      stylistA,
      stylistB,
    });
    final store = storeOf(<CalendarEntry<String>>[onA, onB, onBoth]);
    const unavailable = <CalendarScheduleProblem>[
      CalendarScheduleUnavailable(stylistA, atEnd: false),
    ];
    final outside = <(DateTime, DateTime)>[
      (on(0, 17, 30), on(0, 18, 30)),
      (on(5, 10), on(5, 11)),
    ];
    for (final (start, end) in outside) {
      expect(
        problemsOf(rules, start, end, entry: onA, booked: store),
        unavailable,
        reason: "$start",
      );
      expect(
        problemsOf(rules, start, end, entry: onB, booked: store),
        isEmpty,
        reason: "$start",
      );
      expect(
        problemsOf(rules, start, end, entry: onBoth, booked: store),
        unavailable,
        reason: "$start",
      );
    }
    expect(
      problemsOf(rules, on(0, 10), on(0, 11), entry: onBoth, booked: store),
      isEmpty,
    );
  });

  test("AR2 firstSlot, told the time, starts a create on A at A's first "
      "available slot and one on B at the earliest start", () {
    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{stylistA: workweek},
      ),
    );
    final store = storeOf(<CalendarEntry<String>>[]);
    final start = CalendarEarliestStart(on(0, 0), on(0, 8));
    expect(
      rules
          .firstSlot(
            start,
            resources: <CalendarResource>{stylistA},
            booked: store,
            now: earlier,
          )
          ?.start,
      on(0, 9),
    );
    expect(
      rules
          .firstSlot(
            start,
            resources: <CalendarResource>{stylistB},
            booked: store,
            now: earlier,
          )
          ?.start,
      on(0, 8),
    );
  });

  test("AR3 the calendar's availability refuses a booking on no resource "
      "on its holiday and admits it the day before", () {
    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        calendar: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.of(<int>[0, 1, 2, 3, 4, 5]),
            <CalendarDayHours>[stretch(8, 20)],
          ),
          dated: <CalendarDatedHours>[CalendarHoliday(DateTime(2026, 4, 22))],
        ),
      ),
    );
    final plain = booking(
      "plain",
      on(0, 10),
      on(0, 11),
      const <CalendarResource>{},
    );
    final store = storeOf(<CalendarEntry<String>>[plain]);
    expect(
      problemsOf(rules, on(2, 10), on(2, 11), entry: plain, booked: store),
      const <CalendarScheduleProblem>[CalendarScheduleClosed(atEnd: false)],
    );
    expect(
      problemsOf(rules, on(1, 10), on(1, 11), entry: plain, booked: store),
      isEmpty,
    );
  });

  test("AR4 a change that keeps a stored entry's times asks only the "
      "resources it adds", () {
    final evening = booking("a", on(0, 18), on(0, 19), <CalendarResource>{
      stylistA,
    });
    final store = storeOf(<CalendarEntry<String>>[evening]);
    CalendarEditRules<String> withB(CalendarAvailability b) {
      return rulesOf(
        CalendarAvailabilityRule<String>(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: workweek,
            stylistB: b,
          },
        ),
      );
    }

    final eveningsB = withB(
      CalendarAvailability(
        weekly: CalendarWeeklyHours(
          monday: <CalendarDayHours>[stretch(18, 19)],
        ),
      ),
    );
    expect(
      problemsOf(
        eveningsB,
        on(0, 18),
        on(0, 19),
        entry: evening,
        booked: store,
      ),
      isEmpty,
    );
    expect(
      problemsOf(
        eveningsB,
        on(0, 18),
        on(0, 19, 30),
        entry: evening,
        booked: store,
      ),
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(stylistA, atEnd: false),
      ],
    );
    final both = <CalendarResource>{stylistA, stylistB};
    expect(
      problemsOf(
        eveningsB,
        on(0, 18),
        on(0, 19),
        entry: evening,
        resources: both,
        booked: store,
      ),
      isEmpty,
    );
    expect(
      problemsOf(
        withB(workweek),
        on(0, 18),
        on(0, 19),
        entry: evening,
        resources: both,
        booked: store,
      ),
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(stylistB, atEnd: false),
      ],
    );
  });

  test("AR5 the rule's range is the change's own times over no resource: "
      "an unread day refuses as unread, a read one gets the rule's answer, "
      "and no ask visits an entry", () async {
    final source = FakeDataSource();
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    final monday = DateTime(2026, 4, 20);
    final tuesday = DateTime(2026, 4, 21);
    final stored = booking("a", on(0, 10), on(0, 11), <CalendarResource>{
      stylistA,
    });
    store.show(monday, monday);
    source.calls.single.succeed(<CalendarEntry<String>>[stored]);
    await pumpEventQueue();
    expect(store.isRead(monday), isTrue);
    expect(store.isRead(tuesday), isFalse);
    // Setup sanity: a booked read of A's Monday examines its entry.
    final before = debugBookedEntryVisitCount;
    store.visitBooked(<CalendarResource>{stylistA}, monday, tuesday, (_) {
      return false;
    });
    expect(debugBookedEntryVisitCount, greaterThan(before));

    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{stylistA: workweek},
      ),
    );
    CalendarOverlapCandidate<String> moved(int hour) {
      return CalendarOverlapCandidate<String>(
        start: on(1, hour),
        end: on(1, hour + 1),
        entry: stored,
      );
    }

    var visits = debugBookedEntryVisitCount;
    expect(
      rules.bookingAnswerOf(moved(18), store, earlier).refusals,
      <CalendarScheduleProblem>[CalendarScheduleUnreadDays(tuesday, tuesday)],
    );
    expect(debugBookedEntryVisitCount, visits);

    store.prefetch(tuesday, tuesday);
    source.calls.last.succeed(<CalendarEntry<String>>[]);
    await pumpEventQueue();
    expect(store.isRead(tuesday), isTrue);
    visits = debugBookedEntryVisitCount;
    expect(
      rules.bookingAnswerOf(moved(18), store, earlier).refusals,
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(stylistA, atEnd: false),
      ],
    );
    expect(rules.admitsBooking(moved(10), store, earlier), isTrue);
    expect(debugBookedEntryVisitCount, visits);
  });

  test("AR6 a range the availability holds the start of refuses at its "
      "end; the rule and its problems compare by their fields; and the "
      "rule holds a copy of its map", () {
    final given = <CalendarResource, CalendarAvailability>{stylistA: workweek};
    final rule = CalendarAvailabilityRule<String>(resources: given);
    final rules = rulesOf(rule);
    final store = storeOf(<CalendarEntry<String>>[]);
    expect(
      problemsOf(
        rules,
        on(0, 16, 30),
        on(0, 17, 30),
        resources: <CalendarResource>{stylistA},
        booked: store,
      ),
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(stylistA, atEnd: true),
      ],
    );

    final same = CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[stretch(9, 17)],
          ),
        ),
      },
    );
    expect(rule, same);
    expect(rule.hashCode, same.hashCode);
    expect(
      rule,
      isNot(
        CalendarAvailabilityRule<String>(
          resources: <CalendarResource, CalendarAvailability>{
            stylistB: workweek,
          },
        ),
      ),
    );
    expect(
      rule,
      isNot(
        CalendarAvailabilityRule<String>(resources: given, calendar: workweek),
      ),
    );
    expect(rule, isNot(CalendarAvailabilityRule<int>(resources: given)));
    expect(rule.toString(), contains("CalendarAvailabilityRule"));

    const unavailable = CalendarScheduleUnavailable(stylistA, atEnd: false);
    expect(
      unavailable,
      const CalendarScheduleUnavailable(stylistA, atEnd: false),
    );
    expect(
      unavailable.hashCode,
      const CalendarScheduleUnavailable(stylistA, atEnd: false).hashCode,
    );
    expect(
      unavailable,
      isNot(const CalendarScheduleUnavailable(stylistB, atEnd: false)),
    );
    expect(
      unavailable,
      isNot(const CalendarScheduleUnavailable(stylistA, atEnd: true)),
    );
    expect(unavailable.toString(), contains("CalendarScheduleUnavailable"));
    const closed = CalendarScheduleClosed(atEnd: false);
    expect(closed, const CalendarScheduleClosed(atEnd: false));
    expect(
      closed.hashCode,
      const CalendarScheduleClosed(atEnd: false).hashCode,
    );
    expect(closed, isNot(const CalendarScheduleClosed(atEnd: true)));
    expect(closed.toString(), contains("CalendarScheduleClosed"));

    given[stylistB] = workweek;
    given.remove(stylistA);
    expect(rule.resources.keys, <CalendarResource>[stylistA]);
    expect(() {
      rule.resources[stylistB] = workweek;
    }, throwsUnsupportedError);
  });

  group("WN1 A's notice of 24 hours and B's of 2, each with a horizon of 30 "
      "days, at Monday 08:00", () {
    late CalendarEditRules<String> rules;
    late MemoryCalendarStore<String> store;
    setUp(() {
      rules = rulesOf(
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
          },
        ),
      );
      store = storeOf(<CalendarEntry<String>>[]);
    });

    /// Expects every answer of a create booking [resource] from [start] for
    /// an hour to be [refusals]: [CalendarEditRules.bookingAnswerOf]'s and
    /// the check's, and [CalendarEditRules.admitsBooking] true where it is
    /// empty.
    void expectAnswers(
      CalendarResource resource,
      DateTime start,
      List<CalendarScheduleProblem> refusals,
    ) {
      final end = start.add(const Duration(hours: 1));
      final candidate = CalendarOverlapCandidate<String>(
        start: start,
        end: end,
        resources: <CalendarResource>{resource},
      );
      final reason = "$resource at $start";
      expect(
        rules.admitsBooking(candidate, store, mondayMorning),
        refusals.isEmpty,
        reason: reason,
      );
      expect(
        rules.bookingAnswerOf(candidate, store, mondayMorning).refusals,
        refusals,
        reason: reason,
      );
      expect(
        problemsOf(
          rules,
          start,
          end,
          resources: <CalendarResource>{resource},
          booked: store,
          now: mondayMorning,
        ),
        refusals,
        reason: reason,
      );
    }

    test("a start inside A's notice is too soon for A and not for B", () {
      expectAnswers(stylistA, on(0, 15), const <CalendarScheduleProblem>[
        CalendarScheduleTooSoon(stylistA, Duration(hours: 24)),
      ]);
      expectAnswers(stylistB, on(0, 15), const <CalendarScheduleProblem>[]);
    });

    test("a start on the 31st day is too far, and one on the 30th day past "
        "720 elapsed hours is not", () {
      // Setup sanity: the 30th day's 23:00 lies past 720 elapsed hours.
      expect(
        DateTime(2026, 5, 20, 23).difference(mondayMorning.time),
        greaterThan(const Duration(hours: 720)),
      );
      for (final resource in <CalendarResource>[stylistA, stylistB]) {
        expectAnswers(
          resource,
          DateTime(2026, 5, 21, 15),
          <CalendarScheduleProblem>[CalendarScheduleTooFar(resource, 30)],
        );
        expectAnswers(
          resource,
          DateTime(2026, 5, 20, 23),
          const <CalendarScheduleProblem>[],
        );
      }
    });
  });

  test("WN2 a resize of an entry's end inside the notice is admitted and a "
      "move of its start refused; and beside the history lock, the lock "
      "refuses a past start and the rule a start inside the notice", () {
    final window = CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{
        stylistA: CalendarBookingWindow(notice: const Duration(hours: 24)),
      },
    );
    final rules = rulesOf(window);
    final stored = booking("a", on(0, 10), on(0, 11), <CalendarResource>{
      stylistA,
    });
    final store = storeOf(<CalendarEntry<String>>[stored]);
    expect(
      rules.bookingAnswerOf(
        CalendarOverlapCandidate<String>(
          start: on(0, 10),
          end: on(0, 12),
          entry: stored,
        ),
        store,
        mondayMorning,
      ),
      CalendarBookingAnswer.admitted,
    );
    expect(
      rules
          .bookingAnswerOf(
            CalendarOverlapCandidate<String>(
              start: on(0, 10, 30),
              end: on(0, 12),
              entry: stored,
            ),
            store,
            mondayMorning,
          )
          .refusals,
      const <CalendarScheduleProblem>[
        CalendarScheduleTooSoon(stylistA, Duration(hours: 24)),
      ],
    );

    final locked = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const HistoryLockPolicy<String>(lockEarlierToday: true),
        window,
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    List<CalendarScheduleProblem> createAt(DateTime start) {
      return problemsOf(
        locked,
        start,
        start.add(const Duration(hours: 1)),
        resources: <CalendarResource>{stylistA},
        booked: store,
        now: mondayMorning,
      );
    }

    expect(
      createAt(on(0, 7)),
      contains(const CalendarScheduleBeforeEarliest()),
    );
    expect(createAt(on(0, 15)), const <CalendarScheduleProblem>[
      CalendarScheduleTooSoon(stylistA, Duration(hours: 24)),
    ]);
    expect(createAt(on(1, 9)), isEmpty);
  });

  test("WN3 a window refuses a negative or partial-minute notice and a "
      "negative horizon; windows and rules compare by their fields; and a "
      "horizon counts civil days across a clock change", () {
    Matcher namedError(String name) {
      return throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          name,
        ),
      );
    }

    expect(() {
      CalendarBookingWindow(notice: const Duration(minutes: -1));
    }, namedError("notice"));
    expect(() {
      CalendarBookingWindow(notice: const Duration(seconds: 90));
    }, namedError("notice"));
    expect(() {
      CalendarBookingWindow(horizonDays: -1);
    }, namedError("horizonDays"));
    final window = CalendarBookingWindow(
      notice: const Duration(hours: 2),
      horizonDays: 30,
    );
    final same = CalendarBookingWindow(
      notice: const Duration(minutes: 120),
      horizonDays: 30,
    );
    expect(window, same);
    expect(window.hashCode, same.hashCode);
    expect(
      window,
      isNot(CalendarBookingWindow(notice: const Duration(hours: 2))),
    );
    expect(
      window,
      isNot(
        CalendarBookingWindow(
          notice: const Duration(hours: 3),
          horizonDays: 30,
        ),
      ),
    );
    expect(window.toString(), contains("CalendarBookingWindow"));
    final rule = CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{stylistA: window},
    );
    expect(
      rule,
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{stylistA: same},
      ),
    );
    expect(
      rule.hashCode,
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{stylistA: same},
      ).hashCode,
    );
    expect(
      rule,
      isNot(
        CalendarBookingWindowRule<String>(
          resources: <CalendarResource, CalendarBookingWindow>{
            stylistB: window,
          },
        ),
      ),
    );
    const soon = CalendarScheduleTooSoon(stylistA, Duration(hours: 2));
    expect(soon, const CalendarScheduleTooSoon(stylistA, Duration(hours: 2)));
    expect(
      soon,
      isNot(const CalendarScheduleTooSoon(stylistA, Duration(hours: 3))),
    );
    const far = CalendarScheduleTooFar(stylistA, 30);
    expect(far, const CalendarScheduleTooFar(stylistA, 30));
    expect(far, isNot(const CalendarScheduleTooFar(stylistB, 30)));

    final newYork = tz.getLocation("America/New_York");
    final store = storeOf(<CalendarEntry<String>>[], zone: newYork);
    final now = CalendarNow(
      time: tz.TZDateTime(newYork, 2026, 10, 20, 10),
      today: tz.TZDateTime(newYork, 2026, 10, 20),
    );
    final horizon = rulesOf(
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          stylistA: CalendarBookingWindow(horizonDays: 30),
        },
      ),
    );
    bool admits(tz.TZDateTime start) {
      return horizon.admitsBooking(
        CalendarOverlapCandidate<String>(
          start: start,
          end: start.add(const Duration(minutes: 15)),
          resources: <CalendarResource>{stylistA},
        ),
        store,
        now,
      );
    }

    expect(admits(tz.TZDateTime(newYork, 2026, 11, 19, 10)), isTrue);
    expect(admits(tz.TZDateTime(newYork, 2026, 11, 19, 23, 45)), isTrue);
    expect(admits(tz.TZDateTime(newYork, 2026, 11, 20)), isFalse);
    // Setup sanity: 720 elapsed hours from now end at 2026-11-19 09:00
    // there, so an elapsed horizon would refuse that day's 10:00.
    expect(
      tz.TZDateTime(
        newYork,
        2026,
        11,
        19,
        10,
      ).isAfter(now.time.add(const Duration(hours: 720))),
      isTrue,
    );
  });

  test("WN4 the next free range of a change that moved its start inside "
      "the notice is the first the check admits: one at the stored start, "
      "which asks the window nothing, before the notice's floor", () {
    final window = CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{
        stylistA: CalendarBookingWindow(notice: const Duration(hours: 1)),
      },
    );
    final rules = rulesOf(window);
    final stored = booking("a", on(0, 10), on(0, 11), <CalendarResource>{
      stylistA,
    });
    final store = storeOf(<CalendarEntry<String>>[stored]);
    final nineThirty = CalendarNow(time: on(0, 9, 30), today: on(0, 0));
    CalendarScheduleCheck<String> checkFrom(DateTime start) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(start, on(0, 11), isAllDay: false),
        rules: rules,
        now: nineThirty,
        entry: stored,
        resources: <CalendarResource>{stylistA},
        booked: store,
      );
    }

    final moved = checkFrom(on(0, 9, 45));
    // Setup sanity: the moved start lies inside the notice.
    expect(moved.problems, const <CalendarScheduleProblem>[
      CalendarScheduleTooSoon(stylistA, Duration(hours: 1)),
    ]);
    final free = CalendarSchedule.of(on(0, 10), on(0, 11, 15), isAllDay: false);
    expect(moved.nextFree, free);
    expect(moved.withSchedule(free).admitted, isTrue);
  });

  test("AR7 firstSlot, told the time, builds no candidate for a slot whose "
      "start the availability or the window rule refuses: none on a day "
      "they close, one from A's first available slot, one from B's notice, "
      "and none in C's break after its booked morning", () {
    const stylistC = Stylist("c");
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarAvailabilityRule<String>(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: workweek,
            stylistC: CalendarAvailability(
              weekly: CalendarWeeklyHours.on(
                CalendarWeekdaySet.workweek,
                <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
              ),
            ),
          },
        ),
        CalendarBookingWindowRule<String>(
          resources: <CalendarResource, CalendarBookingWindow>{
            stylistA: CalendarBookingWindow(
              notice: const Duration(hours: 24),
              horizonDays: 30,
            ),
            stylistB: CalendarBookingWindow(notice: const Duration(hours: 2)),
          },
        ),
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    final store = storeOf(<CalendarEntry<String>>[
      booking("c-morning", on(1, 9), on(1, 12), <CalendarResource>{stylistC}),
    ]);

    // The first slot of a create booking [resources] on the day [days]
    // after Monday, from its start, and the candidates the search built.
    ({DateTime? start, int candidates}) firstOn(
      int days,
      Set<CalendarResource> resources,
    ) {
      final before = debugOverlapCandidateCount;
      final slot = rules.firstSlot(
        CalendarEarliestStart(on(days, 0), on(days, 0)),
        resources: resources,
        booked: store,
        now: mondayMorning,
      );
      return (
        start: slot?.start,
        candidates: debugOverlapCandidateCount - before,
      );
    }

    // Monday lies within A's notice, Saturday outside A's hours, and
    // 2026-05-21 past A's horizon; 2026-05-20 is its last day.
    expect(firstOn(0, <CalendarResource>{stylistA}), (
      start: null,
      candidates: 0,
    ));
    expect(firstOn(5, <CalendarResource>{stylistA}), (
      start: null,
      candidates: 0,
    ));
    expect(firstOn(31, <CalendarResource>{stylistA}), (
      start: null,
      candidates: 0,
    ));
    expect(firstOn(30, <CalendarResource>{stylistA}), (
      start: on(30, 9),
      candidates: 1,
    ));
    expect(firstOn(1, <CalendarResource>{stylistA}), (
      start: on(1, 9),
      candidates: 1,
    ));
    expect(firstOn(0, <CalendarResource>{stylistB}), (
      start: on(0, 10),
      candidates: 1,
    ));
    expect(firstOn(1, <CalendarResource>{stylistA, stylistB}), (
      start: on(1, 9),
      candidates: 1,
    ));
    // Each of the twelve slots of C's booked morning asks the policy about
    // the booking, and its break from 12:00 to 13:00 is passed over.
    expect(firstOn(1, <CalendarResource>{stylistC}), (
      start: on(1, 13),
      candidates: 13,
    ));
  });

  test("AR8 firstSlot under the module's availability and window rules "
      "answers as under host rules that answer as they do, on the device's "
      "clock and on zones' clocks, across the days those clocks skip or "
      "repeat an hour", () {
    const stylistC = Stylist("c");
    final availability = CalendarAvailabilityRule<String>(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
          ),
          zone: tz.getLocation("America/Los_Angeles"),
        ),
        stylistB: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[CalendarDayHours(30, 150), stretch(22, 24)],
          ),
        ),
        stylistC: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[stretch(8, 18)],
          ),
          dated: <CalendarDatedHours>[
            CalendarTimeOff(
              DateTime(2026, 4, 21),
              hours: <CalendarDayHours>[stretch(10, 15)],
            ),
          ],
          zone: tz.getLocation("Europe/Paris"),
        ),
      },
      calendar: CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          const <CalendarDayHours>[CalendarDayHours.allDay],
        ),
        dated: <CalendarDatedHours>[CalendarHoliday(DateTime(2026, 4, 25))],
      ),
    );
    // B's notice from the day before's 21:52 ends at the day's 23:00, a
    // slot's start, where B's hours hold it.
    final window = CalendarBookingWindowRule<String>(
      resources: <CalendarResource, CalendarBookingWindow>{
        stylistA: CalendarBookingWindow(
          notice: const Duration(hours: 2),
          horizonDays: 2,
        ),
        stylistB: CalendarBookingWindow(
          notice: const Duration(hours: 25, minutes: 8),
        ),
        stylistC: CalendarBookingWindow(horizonDays: 0),
      },
    );
    CalendarEditRules<String> rulesOver(
      CalendarEditPolicy<String> overlaps,
      CalendarDayHours hours,
      List<CalendarBookingRule<String>> rules,
    ) {
      return CalendarEditRules<String>(
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          overlaps,
          ...rules,
        ]),
        hours: hours,
        slotMinutes: 15,
      );
    }

    final variants = <(CalendarEditPolicy<String>, CalendarDayHours)>[
      (
        const NoResourceOverlapsPolicy<String, Stylist>(),
        CalendarDayHours.allDay,
      ),
      (const NoOverlapsPolicy<String>(), stretch(5, 23)),
    ];
    final dates = <DateTime>[
      DateTime(2026, 3, 8),
      DateTime(2026, 3, 9),
      DateTime(2026, 4, 4),
      DateTime(2026, 4, 21),
      DateTime(2026, 4, 25),
      DateTime(2026, 9, 6),
      DateTime(2026, 11, 1),
    ];
    final resourceSets = <Set<CalendarResource>>[
      <CalendarResource>{},
      <CalendarResource>{stylistA},
      <CalendarResource>{stylistB},
      <CalendarResource>{stylistC},
      <CalendarResource>{stylistA, stylistB},
      <CalendarResource>{stylistB, stylistC},
    ];
    var compared = 0;
    var found = 0;
    var limited = 0;
    for (final zone in <tz.Location?>[
      null,
      tz.getLocation("America/New_York"),
      tz.getLocation("America/Havana"),
      tz.getLocation("America/Santiago"),
    ]) {
      // [date]'s wall time [hour]:[minute] on the store's clock, as the
      // device's clock reads that instant.
      DateTime wall(DateTime date, int hour, [int minute = 0]) {
        return zone == null
            ? DateTime(date.year, date.month, date.day, hour, minute)
            : tz.TZDateTime(
                zone,
                date.year,
                date.month,
                date.day,
                hour,
                minute,
              ).toLocal();
      }

      final store = storeOf(<CalendarEntry<String>>[
        booking(
          "a",
          wall(DateTime(2026, 4, 21), 13),
          wall(DateTime(2026, 4, 21), 14),
          <CalendarResource>{stylistA},
        ),
        booking(
          "b",
          wall(DateTime(2026, 11, 1), 0, 30),
          wall(DateTime(2026, 11, 1), 1, 30),
          <CalendarResource>{stylistB},
        ),
        booking(
          "c",
          wall(DateTime(2026, 3, 9), 8),
          wall(DateTime(2026, 3, 9), 12),
          <CalendarResource>{stylistC},
        ),
      ], zone: zone);
      for (final (overlaps, hours) in variants) {
        final module = rulesOver(overlaps, hours, <CalendarBookingRule<String>>[
          availability,
          window,
        ]);
        final host = rulesOver(overlaps, hours, <CalendarBookingRule<String>>[
          AsksAsGiven<String>(availability),
          AsksAsGiven<String>(window),
        ]);
        for (final date in dates) {
          final number = CalendarDates.dayNumber(date);
          final day = CalendarDates.dateOfDayNumber(number, zone: zone);
          final clearOf = <CalendarEntry<String>>[
            for (final shown in store.entriesOn(day)) shown.entry,
          ];
          final nows = <CalendarNow>[
            for (final time in <DateTime>[
              CalendarDates.addDays(
                day,
                -1,
              ).add(const Duration(hours: 21, minutes: 52)),
              day.add(const Duration(hours: 1, minutes: 13)),
            ])
              CalendarNow(time: time, today: time),
          ];
          for (final elapsed in const <Duration>[
            Duration.zero,
            Duration(hours: 2, minutes: 5),
          ]) {
            final start = CalendarEarliestStart(day, day.add(elapsed));
            final occurrence = day.add(elapsed + const Duration(hours: 1));
            for (final resources in resourceSets) {
              for (final now in nows) {
                ({DateTime start, DateTime end})? under(
                  CalendarEditRules<String> rules,
                  int option,
                ) {
                  return switch (option) {
                    0 => rules.firstSlot(
                      start,
                      clearOf: clearOf,
                      throughSecondPass: true,
                      resources: resources,
                      booked: store,
                      now: now,
                    ),
                    1 => rules.firstSlot(
                      start,
                      clearOf: clearOf,
                      occurrence: occurrence,
                      resources: resources,
                      booked: store,
                      now: now,
                    ),
                    2 => rules.firstSlot(
                      start,
                      clearOf: clearOf,
                      lengthMinutes: 45,
                      throughSecondPass: true,
                      resources: resources,
                      booked: store,
                      now: now,
                    ),
                    _ => rules.firstSlot(
                      start,
                      clearOf: clearOf,
                      from: 60,
                      until: 20 * 60,
                      elapsedMinutes: 50,
                      throughSecondPass: true,
                      resources: resources,
                      booked: store,
                      now: now,
                    ),
                  };
                }

                (int, int)? instants(({DateTime start, DateTime end})? slot) {
                  return slot == null
                      ? null
                      : (
                          slot.start.microsecondsSinceEpoch,
                          slot.end.microsecondsSinceEpoch,
                        );
                }

                for (var option = 0; option < 4; option++) {
                  final answer = instants(under(module, option));
                  expect(
                    answer,
                    instants(under(host, option)),
                    reason:
                        "zone ${zone?.name}, $overlaps, "
                        "${CalendarDates.isoDate(date)}, from $elapsed, "
                        "$resources, $now, option $option",
                  );
                  compared++;
                  if (answer != null) {
                    found++;
                  }
                  if (option == 0 &&
                      answer !=
                          instants(
                            module.firstSlot(
                              start,
                              clearOf: clearOf,
                              throughSecondPass: true,
                              resources: resources,
                              booked: store,
                            ),
                          )) {
                    limited++;
                  }
                }
              }
            }
          }
        }
      }
    }
    // Setup sanity: the rules both admitted slots and changed answers.
    expect(compared, 4 * 2 * 7 * 2 * 6 * 2 * 4);
    expect(found, greaterThan(compared ~/ 8));
    expect(limited, greaterThan(compared ~/ 8));
  });

  group("AR9 the rule reads its reader's availability only where its "
      "fromReader is true, every availability it asks limiting the change", () {
    final monday = DateTime(2026, 4, 20);
    final tuesday = DateTime(2026, 4, 21);
    final wednesday = DateTime(2026, 4, 22);
    final sunday = DateTime(2026, 4, 26);
    const stylistC = Stylist("c");
    final a = booking("a", on(6, 10), on(6, 11), <CalendarResource>{stylistA});
    final b = booking("b", on(6, 10), on(6, 11), <CalendarResource>{stylistB});
    final n = booking("n", on(6, 10), on(6, 11), <CalendarResource>{});
    final entries = <CalendarEntry<String>>[a, b, n];

    /// A reader of the week's entries holding [stretches].
    StretchReader readerOf(List<Stretch> stretches) {
      return StretchReader(
        entries,
        first: monday,
        last: sunday,
        stretches: stretches,
      );
    }

    /// One stretch over the whole week holding [availability].
    StretchReader weekOf(CalendarSourceAvailability availability) {
      return readerOf(<Stretch>[
        (availability: availability, from: monday, to: on(7, 0)),
      ]);
    }

    /// Every day from [from] to [to].
    CalendarAvailability daily(int from, int to) {
      return CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          <CalendarDayHours>[stretch(from, to)],
        ),
      );
    }

    /// [entry] moved to [start] to [end], booking [resources] where given.
    CalendarOverlapCandidate<String> moved(
      CalendarEntry<String> entry,
      DateTime start,
      DateTime end, {
      Set<CalendarResource>? resources,
    }) {
      return CalendarOverlapCandidate<String>(
        entry: entry,
        start: start,
        end: end,
        resources: resources,
      );
    }

    /// A create from [start] to [end] booking [resources].
    CalendarOverlapCandidate<String> created(
      DateTime start,
      DateTime end,
      Set<CalendarResource> resources,
    ) {
      return CalendarOverlapCandidate<String>(
        start: start,
        end: end,
        resources: resources,
      );
    }

    const unavailableA = <CalendarScheduleProblem>[
      CalendarScheduleUnavailable(stylistA, atEnd: false),
    ];

    test("where fromReader is false, nothing reads the reader and only the "
        "values limit", () {
      final rule = CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{stylistA: workweek},
      );
      final rules = rulesOf(rule);
      final narrow = weekOf(
        CalendarSourceAvailability(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: daily(9, 12),
          },
          calendar: daily(10, 11),
        ),
      );
      expect(
        rule.rangeOf(
          CalendarBookingAsk<String>(
            candidate: moved(a, on(0, 13), on(0, 14)),
            now: earlier,
          ),
        ),
        isNotNull,
      );
      expect(
        refusalsOf(rules, moved(a, on(0, 13), on(0, 14)), narrow),
        isEmpty,
      );
      expect(
        refusalsOf(rules, moved(a, on(0, 18), on(0, 19)), narrow),
        unavailableA,
      );
      expect(
        refusalsOf(rules, moved(n, on(0, 13), on(0, 14)), narrow),
        isEmpty,
      );
      expect(
        rules
            .firstSlot(
              CalendarEarliestStart(monday, on(0, 12)),
              resources: <CalendarResource>{stylistA},
              booked: narrow,
              now: earlier,
            )
            ?.start,
        on(0, 12),
      );
      expect(
        problemsOf(rules, on(0, 13), on(0, 14), entry: a, booked: narrow),
        isEmpty,
      );
      expect(narrow.visits, 0);
    });

    test("where fromReader is true, the stretch's hours of A and of the "
        "calendar limit the change, and B, which it names nothing for, is "
        "not limited", () {
      final rules = rulesOf(CalendarAvailabilityRule<String>(fromReader: true));
      final salon = weekOf(salonAvailability());
      expect(
        refusalsOf(rules, moved(a, on(0, 18), on(0, 19)), salon),
        unavailableA,
      );
      expect(
        refusalsOf(rules, moved(a, on(0, 16, 30), on(0, 17, 30)), salon),
        const <CalendarScheduleProblem>[
          CalendarScheduleUnavailable(stylistA, atEnd: true),
        ],
      );
      expect(refusalsOf(rules, moved(b, on(0, 18), on(0, 19)), salon), isEmpty);
      expect(
        refusalsOf(rules, moved(n, on(2, 10), on(2, 11)), salon),
        const <CalendarScheduleProblem>[CalendarScheduleClosed(atEnd: false)],
      );
      expect(refusalsOf(rules, moved(n, on(0, 10), on(0, 11)), salon), isEmpty);
      expect(salon.visits, greaterThan(0));
    });

    test("the values and the stretch's hours both limit, one refusal each", () {
      final rules = rulesOf(
        CalendarAvailabilityRule<String>(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: CalendarAvailability(
              weekly: CalendarWeeklyHours.on(
                CalendarWeekdaySet.workweek,
                <CalendarDayHours>[stretch(9, 12)],
              ),
            ),
          },
          fromReader: true,
        ),
      );
      final salon = weekOf(salonAvailability());
      expect(refusalsOf(rules, moved(a, on(0, 10), on(0, 11)), salon), isEmpty);
      expect(
        refusalsOf(rules, moved(a, on(0, 13), on(0, 14)), salon),
        unavailableA,
      );
      expect(
        refusalsOf(rules, moved(a, on(0, 8), on(0, 9)), salon),
        unavailableA,
      );
    });

    test("a change keeping a stored entry's times reads nothing, and one "
        "adding B asks B alone; a create on no resource gets the own-times "
        "range only under fromReader", () {
      final rule = CalendarAvailabilityRule<String>(fromReader: true);
      final rules = rulesOf(rule);
      final both = <CalendarResource>{stylistA, stylistB};
      final kept = moved(a, a.start, a.end);
      final keptWithB = moved(a, a.start, a.end, resources: both);
      expect(
        rule.rangeOf(CalendarBookingAsk<String>(candidate: kept, now: earlier)),
        isNull,
      );
      final closedToB = weekOf(
        CalendarSourceAvailability(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: salonHoursOfA(),
            stylistB: salonHoursOfA(),
          },
          calendar: salonCalendarHours(),
        ),
      );
      expect(refusalsOf(rules, kept, closedToB), isEmpty);
      expect(closedToB.visits, 0);
      expect(
        rule.rangeOf(
          CalendarBookingAsk<String>(candidate: keptWithB, now: earlier),
        ),
        isNotNull,
      );
      expect(
        refusalsOf(rules, keptWithB, closedToB),
        const <CalendarScheduleProblem>[
          CalendarScheduleUnavailable(stylistB, atEnd: false),
        ],
      );
      final openToB = weekOf(
        CalendarSourceAvailability(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: salonHoursOfA(),
            stylistB: daily(0, 24),
          },
          calendar: salonCalendarHours(),
        ),
      );
      expect(refusalsOf(rules, keptWithB, openToB), isEmpty);

      final create = CalendarBookingAsk<String>(
        candidate: created(on(0, 10), on(0, 11), <CalendarResource>{}),
        now: earlier,
      );
      final range = rule.rangeOf(create);
      expect(range?.start, on(0, 10));
      expect(range?.end, on(0, 11));
      expect(range?.resources, isEmpty);
      expect(CalendarAvailabilityRule<String>().rangeOf(create), isNull);
    });

    test("across two stretches each limits its own instants, and the "
        "refusals come in order, the calendar's first", () {
      final rules = rulesOf(CalendarAvailabilityRule<String>(fromReader: true));
      final split = readerOf(<Stretch>[
        (
          availability: CalendarSourceAvailability(
            resources: <CalendarResource, CalendarAvailability>{
              stylistA: daily(0, 24),
              stylistB: daily(8, 24),
            },
          ),
          from: monday,
          to: on(0, 12),
        ),
        (
          availability: CalendarSourceAvailability(
            resources: <CalendarResource, CalendarAvailability>{
              stylistA: daily(13, 17),
            },
          ),
          from: on(0, 12),
          to: on(7, 0),
        ),
      ]);
      expect(
        refusalsOf(rules, moved(a, on(0, 11), on(0, 12, 30)), split),
        const <CalendarScheduleProblem>[
          CalendarScheduleUnavailable(stylistA, atEnd: true),
        ],
      );
      expect(refusalsOf(rules, moved(a, on(0, 11), on(0, 12)), split), isEmpty);
      expect(
        refusalsOf(rules, moved(b, on(0, 11), on(0, 12, 30)), split),
        isEmpty,
      );
      expect(
        refusalsOf(rules, moved(b, on(0, 7), on(0, 8)), split),
        const <CalendarScheduleProblem>[
          CalendarScheduleUnavailable(stylistB, atEnd: false),
        ],
      );

      final closed = weekOf(
        CalendarSourceAvailability(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: salonHoursOfA(),
            stylistC: salonHoursOfA(),
          },
          calendar: salonCalendarHours(),
        ),
      );
      expect(
        refusalsOf(
          rules,
          created(on(2, 18), on(2, 19), <CalendarResource>{stylistA, stylistC}),
          closed,
        ),
        const <CalendarScheduleProblem>[
          CalendarScheduleClosed(atEnd: false),
          CalendarScheduleUnavailable(stylistA, atEnd: false),
          CalendarScheduleUnavailable(stylistC, atEnd: false),
        ],
      );
    });

    test("a stretch whose availability the reader does not know refuses as "
        "unread, alone", () {
      final rules = rulesOf(CalendarAvailabilityRule<String>(fromReader: true));
      final unknown = readerOf(<Stretch>[
        (
          availability: CalendarSourceAvailability(
            resources: <CalendarResource, CalendarAvailability>{
              stylistA: workweek,
            },
          ),
          from: monday,
          to: tuesday,
        ),
        (availability: null, from: tuesday, to: wednesday),
      ]);
      // Setup sanity: the reader has read Tuesday.
      expect(unknown.isRead(tuesday), isTrue);
      final unread = <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(tuesday, tuesday),
      ];
      expect(
        refusalsOf(rules, moved(a, on(0, 16), on(1, 10)), unknown),
        unread,
      );
      expect(
        refusalsOf(rules, moved(b, on(1, 10), on(1, 11)), unknown),
        unread,
      );
      expect(
        refusalsOf(rules, moved(a, on(0, 10), on(0, 11)), unknown),
        isEmpty,
      );
      expect(
        problemsOf(rules, on(1, 10), on(1, 11), entry: b, booked: unknown),
        unread,
      );
    });

    test("over an in-memory store the rule is not limited by the reader", () {
      final store = storeOf(entries);
      final rules = rulesOf(CalendarAvailabilityRule<String>(fromReader: true));
      expect(refusalsOf(rules, moved(a, on(0, 22), on(0, 23)), store), isEmpty);
      expect(refusalsOf(rules, moved(n, on(2, 22), on(2, 23)), store), isEmpty);
    });

    test("fromReader takes part in ==, hashCode and toString", () {
      final reading = CalendarAvailabilityRule<String>(fromReader: true);
      final again = CalendarAvailabilityRule<String>(fromReader: true);
      final values = CalendarAvailabilityRule<String>();
      expect(again, reading);
      expect(again.hashCode, reading.hashCode);
      expect(values, isNot(reading));
      expect(values.hashCode, isNot(reading.hashCode));
      expect(reading.toString(), contains("fromReader: true"));
      expect(values.toString(), "CalendarAvailabilityRule({}, calendar: null)");
    });
  });

  test("AR10 firstSlot under a rule reading its reader answers as under a "
      "host rule asking it of each slot, on the device's clock and New "
      "York's, across a day of two stretches, a day of an unknown "
      "stretch and the days Havana's clock skips or repeats an hour, "
      "building the candidates a values rule of the same hours builds", () {
    const stylistC = Stylist("c");
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final paris = tz.getLocation("Europe/Paris");
    final morning = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[stretch(9, 12), stretch(13, 17)],
          ),
          zone: losAngeles,
        ),
        stylistB: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[CalendarDayHours(30, 150), stretch(22, 24)],
          ),
        ),
        stylistC: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[stretch(8, 18)],
          ),
          dated: <CalendarDatedHours>[
            CalendarTimeOff(
              DateTime(2026, 4, 21),
              hours: <CalendarDayHours>[stretch(10, 15)],
            ),
          ],
          zone: paris,
        ),
      },
      calendar: CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          const <CalendarDayHours>[CalendarDayHours.allDay],
        ),
        dated: <CalendarDatedHours>[CalendarHoliday(DateTime(2026, 4, 25))],
      ),
    );
    final evening = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[stretch(10, 20)],
          ),
          zone: losAngeles,
        ),
        stylistB: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[stretch(6, 18, startMinute: 30)],
          ),
        ),
        stylistC: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            const <CalendarDayHours>[CalendarDayHours.allDay],
          ),
          zone: paris,
        ),
      },
      calendar: CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          <CalendarDayHours>[stretch(7, 22)],
        ),
      ),
    );
    final reading = CalendarAvailabilityRule<String>(fromReader: true);
    CalendarEditRules<String> rulesWith(CalendarBookingRule<String> rule) {
      return CalendarEditRules<String>(
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          const NoResourceOverlapsPolicy<String, Stylist>(),
          rule,
        ]),
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      );
    }

    CalendarEditRules<String> valuesOf(CalendarSourceAvailability held) {
      return rulesWith(
        CalendarAvailabilityRule<String>(
          resources: held.resources,
          calendar: held.calendar,
        ),
      );
    }

    final module = rulesWith(reading);
    final host = rulesWith(AsksAsGiven<String>(reading));
    final ofMorning = valuesOf(morning);
    final ofEvening = valuesOf(evening);
    // The values rule of the day whose stretch from 12:00 is unknown: the
    // evening's resources, and its calendar's hours before 12:00 alone.
    final ofEveningMorning = rulesWith(
      CalendarAvailabilityRule<String>(
        resources: evening.resources,
        calendar: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[stretch(7, 12)],
          ),
        ),
      ),
    );
    final dates = <DateTime>[
      for (var day = 20; day <= 26; day++) DateTime(2026, 4, day),
      DateTime(2026, 3, 8),
      DateTime(2026, 11, 1),
    ];
    final resourceSets = <Set<CalendarResource>>[
      <CalendarResource>{stylistA},
      <CalendarResource>{stylistB},
      <CalendarResource>{stylistC},
      <CalendarResource>{},
    ];
    var compared = 0;
    var found = 0;
    var counted = 0;
    var limited = 0;
    for (final zone in <tz.Location?>[
      null,
      tz.getLocation("America/New_York"),
    ]) {
      // [date]'s wall time [hour]:[minute] on the reader's clock.
      DateTime wall(DateTime date, int hour, [int minute = 0]) {
        return zone == null
            ? DateTime(date.year, date.month, date.day, hour, minute)
            : tz.TZDateTime(
                zone,
                date.year,
                date.month,
                date.day,
                hour,
                minute,
              );
      }

      DateTime dayOf(DateTime date) {
        return CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(date),
          zone: zone,
        );
      }

      final split = DateTime(2026, 4, 22);
      final unknown = DateTime(2026, 4, 24);
      final reader = StretchReader(
        <CalendarEntry<String>>[
          booking(
            "a",
            wall(DateTime(2026, 4, 21), 13),
            wall(DateTime(2026, 4, 21), 14),
            <CalendarResource>{stylistA},
          ),
          booking(
            "b",
            wall(DateTime(2026, 11, 1), 0, 30),
            wall(DateTime(2026, 11, 1), 1, 30),
            <CalendarResource>{stylistB},
          ),
          booking("c", wall(split, 14), wall(split, 16), <CalendarResource>{
            stylistC,
          }),
        ],
        first: dayOf(DateTime(2026, 3, 1)),
        last: dayOf(DateTime(2026, 11, 30)),
        stretches: <Stretch>[
          (
            availability: morning,
            from: dayOf(DateTime(2026, 3, 1)),
            to: wall(split, 12),
          ),
          (availability: evening, from: wall(split, 12), to: wall(unknown, 12)),
          (
            availability: null,
            from: wall(unknown, 12),
            to: dayOf(DateTime(2026, 4, 25)),
          ),
          (
            availability: morning,
            from: dayOf(DateTime(2026, 4, 25)),
            to: dayOf(DateTime(2026, 12, 1)),
          ),
        ],
      );
      for (final date in dates) {
        final day = dayOf(date);
        // The values rule of the availability the day's stretches hold,
        // where one rule holds it.
        final values = switch (date) {
          _ when date == split => null,
          _ when date == unknown => ofEveningMorning,
          _ when date == DateTime(2026, 4, 23) => ofEvening,
          _ => ofMorning,
        };
        final now = CalendarNow(
          time: CalendarDates.addDays(day, -30),
          today: CalendarDates.addDays(day, -30),
        );
        for (final elapsed in const <Duration>[
          Duration.zero,
          Duration(hours: 2, minutes: 5),
          Duration(hours: 12, minutes: 30),
        ]) {
          final start = CalendarEarliestStart(day, day.add(elapsed));
          final occurrence = day.add(elapsed + const Duration(hours: 1));
          for (final resources in resourceSets) {
            ({DateTime start, DateTime end})? under(
              CalendarEditRules<String> rules,
              int option,
            ) {
              return switch (option) {
                0 => rules.firstSlot(
                  start,
                  throughSecondPass: true,
                  resources: resources,
                  booked: reader,
                  now: now,
                ),
                1 => rules.firstSlot(
                  start,
                  occurrence: occurrence,
                  resources: resources,
                  booked: reader,
                  now: now,
                ),
                2 => rules.firstSlot(
                  start,
                  lengthMinutes: 45,
                  throughSecondPass: true,
                  resources: resources,
                  booked: reader,
                  now: now,
                ),
                _ => rules.firstSlot(
                  start,
                  from: 60,
                  until: 20 * 60,
                  elapsedMinutes: 50,
                  throughSecondPass: true,
                  resources: resources,
                  booked: reader,
                  now: now,
                ),
              };
            }

            (int, int)? instants(({DateTime start, DateTime end})? slot) {
              return slot == null
                  ? null
                  : (
                      slot.start.microsecondsSinceEpoch,
                      slot.end.microsecondsSinceEpoch,
                    );
            }

            for (var option = 0; option < 4; option++) {
              final reason =
                  "zone ${zone?.name}, ${CalendarDates.isoDate(date)}, from "
                  "$elapsed, $resources, option $option";
              final before = debugOverlapCandidateCount;
              final answer = instants(under(module, option));
              final asked = debugOverlapCandidateCount - before;
              expect(answer, instants(under(host, option)), reason: reason);
              compared++;
              if (answer != null) {
                found++;
              }
              if (answer !=
                  instants(
                    under(
                      rulesWith(
                        AsksAsGiven<String>(CalendarAvailabilityRule<String>()),
                      ),
                      option,
                    ),
                  )) {
                limited++;
              }
              if (values != null) {
                final valuesBefore = debugOverlapCandidateCount;
                expect(instants(under(values, option)), answer, reason: reason);
                expect(
                  asked,
                  debugOverlapCandidateCount - valuesBefore,
                  reason: reason,
                );
                counted++;
              }
            }
          }
        }
      }
    }
    // Setup sanity: the reader's hours both admitted slots and changed
    // answers, and the counts were compared.
    expect(compared, 2 * 9 * 3 * 4 * 4);
    expect(counted, 2 * 8 * 3 * 4 * 4);
    expect(found, greaterThan(compared ~/ 8));
    expect(limited, greaterThan(compared ~/ 8));
  });

  test("AR11 a moved booking, asked as the drop gate asks it, asks each "
      "repeating entry's rule one firstDayFrom of a date from its first to "
      "its last, nothing of a date past them, and no count", () {
    final monthly = CountedRule(CalendarMonthlyRecurrence(day: 7, interval: 7));
    final host = CountedRule(const EveryOtherMondayRule());
    final first = DateTime(2026, 12, 7);
    final availability = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: monthly,
          firstDate: first,
          ending: CalendarRecurrenceEnd.afterCount(50),
          hours: <CalendarDayHours>[stretch(9, 17)],
        ),
        CalendarRepeatingHours(
          rule: host,
          firstDate: first,
          ending: CalendarRecurrenceEnd.afterCount(2),
          hours: <CalendarDayHours>[stretch(9, 17)],
        ),
      ],
    );
    // Setup sanity: each build found its count's last date by counting.
    expect(monthly.counts, greaterThan(0));
    expect(host.counts, greaterThan(0));
    final rules = rulesOf(
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: availability,
        },
      ),
    );
    final stored = booking(
      "a",
      DateTime(2026, 12, 9, 10),
      DateTime(2026, 12, 9, 11),
      <CalendarResource>{stylistA},
    );
    final store = storeOf(<CalendarEntry<String>>[stored]);
    final now = CalendarNow(
      time: DateTime(2026, 12, 1, 8),
      today: DateTime(2026, 12, 1),
    );
    final firstDay = CalendarDates.dayNumber(first);
    final asked = <String, Object>{};
    for (final day in const <int>[7, 8, 28]) {
      monthly.reset();
      host.reset();
      final periods = debugRecurrencePeriodCount;
      // The drop gate asks the change of the dragged stored entry to the
      // times it would take.
      final admits = rules.admitsBooking(
        CalendarOverlapCandidate<String>(
          start: DateTime(2026, 12, day, 10),
          end: DateTime(2026, 12, day, 11),
          entry: stored,
        ),
        store,
        now,
      );
      final moved = debugRecurrencePeriodCount - periods;
      final once = debugRecurrencePeriodCount;
      CalendarMonthlyRecurrence(day: 7, interval: 7).firstDayFrom(
        firstDay,
        CalendarDates.dayNumber(DateTime(2026, 12, day)),
      );
      final oneAsk = debugRecurrencePeriodCount - once;
      // Setup sanity: the monthly kind examines a period when asked.
      expect(oneAsk, greaterThan(0));
      asked["$day"] = (
        admits: admits,
        monthly: (monthly.firstDayFromCalls, monthly.counts),
        host: (host.firstDayFromCalls, host.counts),
        periods: moved == oneAsk,
      );
    }
    expect(asked, <String, Object>{
      "7": (admits: true, monthly: (1, 0), host: (1, 0), periods: true),
      "8": (admits: false, monthly: (1, 0), host: (1, 0), periods: true),
      // Past the host entry's last date, 2026-12-21, and before the monthly
      // entry's, 2055-07-07.
      "28": (admits: false, monthly: (1, 0), host: (0, 0), periods: true),
    });
  });
}

/// A rule kind delegating both members to [rule], counting its
/// `firstDayFrom` calls and its `countBefore` calls.
final class CountedRule extends CalendarRecurrenceRule {
  CountedRule(this.rule);

  final CalendarRecurrenceRule rule;

  int firstDayFromCalls = 0;

  int counts = 0;

  /// Sets both counts to 0.
  void reset() {
    firstDayFromCalls = 0;
    counts = 0;
  }

  @override
  int? firstDayFrom(int first, int day) {
    firstDayFromCalls++;
    return rule.firstDayFrom(first, day);
  }

  @override
  int countBefore(int first, int day) {
    counts++;
    return rule.countBefore(first, day);
  }
}

/// The host kind: the Mondays of every other week, the weeks counted from
/// the one holding the series' first date, overriding `firstDayFrom` alone.
final class EveryOtherMondayRule extends CalendarRecurrenceRule {
  const EveryOtherMondayRule();

  @override
  int? firstDayFrom(int first, int day) {
    final from = day > first ? day : first;
    final firstMonday = first - CalendarDates.weekdayColumnOfDay(first);
    final fortnights = (from - firstMonday + 13) ~/ 14;
    return firstMonday + fortnights * 14;
  }
}

/// A host's rule that asks [inner] each question and answers as it does, so
/// the edit rules know it for no rule of the module's.
final class AsksAsGiven<T> extends CalendarBookingRule<T> {
  const AsksAsGiven(this.inner);

  final CalendarBookingRule<T> inner;

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    return inner.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    return inner.answerOf(ask, booked);
  }
}

/// A reader over entries of the days from its first to its last, as
/// [CalendarBookingReader.of] reads them, whose availability is its
/// [stretches], in order and disjoint: its `visitAvailability` visits each
/// that meets the range, passing the range's own bounds where a stretch
/// reaches past them, and counts its calls in [visits].
final class StretchReader extends CalendarBookingReader<String> {
  StretchReader(
    Iterable<CalendarEntry<String>> entries, {
    required DateTime first,
    required DateTime last,
    this.stretches = const <Stretch>[],
  }) : _entries = CalendarBookingReader<String>.of(
         entries,
         first: first,
         last: last,
       );

  final CalendarBookingReader<String> _entries;

  /// The stretches of availability the reader holds.
  final List<Stretch> stretches;

  /// The calls of `visitAvailability`.
  int visits = 0;

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return _entries.visitBooked(resources, start, end, visit);
  }

  @override
  bool isRead(DateTime day) {
    return _entries.isRead(day);
  }

  @override
  bool visitAvailability(
    DateTime start,
    DateTime end,
    bool Function(
      CalendarSourceAvailability? availability,
      DateTime from,
      DateTime to,
    )
    visit,
  ) {
    visits++;
    for (final held in stretches) {
      if (!held.to.isAfter(start) || !held.from.isBefore(end)) {
        continue;
      }
      final from = held.from.isAfter(start) ? held.from : start;
      final to = held.to.isBefore(end) ? held.to : end;
      if (visit(held.availability, from, to)) {
        return true;
      }
    }
    return false;
  }
}
