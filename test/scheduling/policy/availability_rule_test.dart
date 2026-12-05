/// The availability rule and the notice-and-horizon rule: what each asks of
/// a change, the refusals each answers through the edit rules and the
/// schedule check, the range each reads, and their values.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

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
}
