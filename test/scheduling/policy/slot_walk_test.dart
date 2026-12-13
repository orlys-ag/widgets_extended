/// The slot walk of `CalendarEditRules.firstSlot`: a walk of one day reads
/// the day's bookings at most once, tests its starts against them in the
/// order base's test asks, passes over the slots the rules' start limits
/// close, and asks the booked reader's `isRead` of its day once.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import 'booking_doubles.dart';

/// The AC1 day, a Monday after both test zones' 2026 changes.
final DateTime day = DateTime(2026, 12, 7);

/// The time the rules are asked at, a week before [day].
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 11, 30, 7),
  today: DateTime(2026, 11, 30),
);

/// Room a.
const Room roomA = Room("a");

/// The AC1 day's hours, 06:00 to 19:00.
final CalendarDayHours ac1Hours = CalendarDayHours(6 * 60, 19 * 60);

/// [day] at [hour]:[minute].
DateTime at(int hour, [int minute = 0]) {
  return DateTime(2026, 12, 7, hour, minute);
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

/// [count] back-to-back 15-minute entries on [roomA] from [first], each
/// named [prefix] and its place.
List<CalendarEntry<String>> backToBack(
  DateTime first,
  int count, {
  String prefix = "e",
}) {
  return <CalendarEntry<String>>[
    for (var index = 0; index < count; index++)
      booking(
        "$prefix$index",
        first.add(Duration(minutes: 15 * index)),
        first.add(Duration(minutes: 15 * (index + 1))),
        <CalendarResource>{roomA},
      ),
  ];
}

/// The AC1 day's bookings: 48 back-to-back 15-minute entries on [roomA]
/// from 06:00 to 18:00.
List<CalendarEntry<String>> ac1Entries() {
  return backToBack(at(6), 48);
}

/// A store holding [entries], disposed at the test's end.
MemoryCalendarStore<String> storeOf(List<CalendarEntry<String>> entries) {
  final store = MemoryCalendarStore<String>(entries: entries);
  addTearDown(store.dispose);
  return store;
}

/// The rules of [policy] in [hours] and 15-minute slots.
CalendarEditRules<String> rulesOf(
  CalendarEditPolicy<String> policy, {
  CalendarDayHours? hours,
}) {
  return CalendarEditRules<String>(
    policy: policy,
    hours: hours ?? ac1Hours,
    slotMinutes: 15,
  );
}

/// An iterable of [entries] counting in [yielded] each element its
/// iterators yield.
final class CountingEntries extends Iterable<CalendarEntry<String>> {
  CountingEntries(this._entries);

  final List<CalendarEntry<String>> _entries;

  int yielded = 0;

  @override
  Iterator<CalendarEntry<String>> get iterator {
    return _CountingIterator(this, _entries.iterator);
  }
}

final class _CountingIterator implements Iterator<CalendarEntry<String>> {
  _CountingIterator(this._owner, this._inner);

  final CountingEntries _owner;

  final Iterator<CalendarEntry<String>> _inner;

  @override
  CalendarEntry<String> get current {
    return _inner.current;
  }

  @override
  bool moveNext() {
    final moved = _inner.moveNext();
    if (moved) {
      _owner.yielded++;
    }
    return moved;
  }
}

/// A reader forwarding [visitBooked] and [isRead] to a
/// [CalendarBookingReader.of] of its entries and days, which records in
/// [asked] the day number of each day [isRead] is asked of.
final class DayAsks extends CalendarBookingReader<String> {
  DayAsks(
    Iterable<CalendarEntry<String>> entries, {
    required DateTime first,
    required DateTime last,
  }) : _reader = CalendarBookingReader<String>.of(
         entries,
         first: first,
         last: last,
       );

  final CalendarBookingReader<String> _reader;

  final List<int> asked = <int>[];

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return _reader.visitBooked(resources, start, end, visit);
  }

  @override
  bool isRead(DateTime day) {
    asked.add(CalendarDates.dayNumber(day));
    return _reader.isRead(day);
  }
}

/// A rule refusing, with [CalendarScheduleRefused], a create starting
/// before 14:00 on [day], whose range is the candidate's own times over no
/// resource, and which records in [asked] each candidate's start.
final class NoStartBeforeTwo extends CalendarBookingRule<String> {
  NoStartBeforeTwo();

  final List<DateTime> asked = <DateTime>[];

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
    asked.add(ask.candidate.start);
    if (ask.candidate.start.isBefore(at(14))) {
      return const CalendarBookingAnswer(
        refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }
}

void main() {
  group("WT1 a walk of the AC1 day examines at most three times its "
      "bookings, as booked visits plus clearOf's yields", () {
    for (final (name, policy, withClearOf) in <(
      String,
      CalendarEditPolicy<String>,
      bool,
    )>[
      ("per room", const NoResourceOverlapsPolicy<String, Room>(), true),
      ("no overlaps", const NoOverlapsPolicy<String>(), true),
      ("capacity", CalendarCapacityRule<String, Room>(capacity: 1), true),
      (
        "capacity, no clearOf",
        CalendarCapacityRule<String, Room>(capacity: 1),
        false,
      ),
    ]) {
      test("WT1 $name: the slot after the bookings, the day read once", () {
        final store = storeOf(ac1Entries());
        final shown = <CalendarEntry<String>>[
          for (final shown in store.entriesOn(day)) shown.entry,
        ];
        // Setup sanity: the store holds the AC1 day's 48 bookings.
        expect(shown, hasLength(48));
        final clearOf = CountingEntries(
          withClearOf ? shown : const <CalendarEntry<String>>[],
        );
        final visits = debugBookedEntryVisitCount;
        final slot = rulesOf(policy).firstSlot(
          CalendarEarliestStart(day, day),
          clearOf: clearOf,
          lengthMinutes: 30,
          resources: <CalendarResource>{roomA},
          booked: store,
          now: earlier,
        );
        expect(slot, (start: at(18), end: at(18, 30)));
        expect(
          debugBookedEntryVisitCount - visits + clearOf.yielded,
          lessThanOrEqualTo(3 * 48),
        );
      }, skip: true);
    }
  });

  test("WT2 a host rule's start limits pass over the starts before them, "
      "asking its answerOf of none", () {
    final rule = NoStartBeforeTwo();
    final slot = rulesOf(rule, hours: CalendarDayHours.allDay).firstSlot(
      CalendarEarliestStart(day, day),
      booked: storeOf(const <CalendarEntry<String>>[]),
      now: earlier,
    );
    expect(slot?.start, at(14));
    expect(rule.asked, <DateTime>[at(14)]);
  }, skip: true);

  test("WT7 a walk asks its booked reader's isRead of its day once, and "
      "takes no slot on a day it has not read", () {
    final rules = rulesOf(const NoResourceOverlapsPolicy<String, Room>());
    final dayBefore = CalendarDates.addDays(day, -1);
    final readDay = DayAsks(
      <CalendarEntry<String>>[
        booking("morning", at(6), at(12), <CalendarResource>{roomA}),
      ],
      first: day,
      last: day,
    );
    final unreadDay = DayAsks(
      const <CalendarEntry<String>>[],
      first: dayBefore,
      last: dayBefore,
    );
    ({DateTime start, DateTime end})? through(DayAsks booked) {
      return rules.firstSlot(
        CalendarEarliestStart(day, day),
        lengthMinutes: 30,
        resources: <CalendarResource>{roomA},
        booked: booked,
        now: earlier,
      );
    }

    expect(through(readDay), (start: at(12), end: at(12, 30)));
    expect(through(unreadDay), isNull);
    expect(readDay.asked, <int>[CalendarDates.dayNumber(day)]);
    expect(unreadDay.asked, <int>[CalendarDates.dayNumber(day)]);
  }, skip: true);
}
