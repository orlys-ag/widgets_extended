/// The slot walk of `CalendarEditRules.firstSlot`: a walk of one day reads
/// the day's bookings at most once, tests its starts against them in the
/// order the read gives them, passes over the slots the rules' start limits
/// close, and asks the booked reader's `isRead` of its day once.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_availability.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/availability_rules.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../zones.dart';
import 'availability_rule_test.dart' show AsksAsGiven;
import 'booking_doubles.dart';
import 'booking_window_zone_test.dart' show todayAloneOn, tokyoNow;

/// The busy day, a Monday after both test zones' 2026 changes.
final DateTime day = DateTime(2026, 12, 7);

/// The time the rules are asked at, a week before [day].
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 11, 30, 7),
  today: DateTime(2026, 11, 30),
);

/// Room a.
const Room roomA = Room("a");

/// Room b.
const Room roomB = Room("b");

/// The busy day's hours, 06:00 to 19:00.
final CalendarDayHours busyDayHours = CalendarDayHours(6 * 60, 19 * 60);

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

/// The busy day's bookings: 48 back-to-back 15-minute entries on [roomA]
/// from 06:00 to 18:00.
List<CalendarEntry<String>> busyDayEntries() {
  return backToBack(at(6), 48);
}

/// A store holding [entries], on [zone]'s clock where it is given,
/// disposed at the test's end.
MemoryCalendarStore<String> storeOf(
  List<CalendarEntry<String>> entries, {
  tz.Location? zone,
}) {
  final store = MemoryCalendarStore<String>(entries: entries, zone: zone);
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
    hours: hours ?? busyDayHours,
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
/// resource, which records in [asked] each candidate's start, and whose
/// start limits name the starts before 14:00.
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

  /// 14:00 on [day] as `notBefore`, every start before which [answerOf]
  /// refuses.
  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    return CalendarStartLimits(notBefore: at(14));
  }
}

/// A rule of the test's own overriding neither `startLimitsOf` nor
/// `appliesPastRollingHorizon`.
final class PlainRule extends CalendarBookingRule<String> {
  const PlainRule();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return null;
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return CalendarBookingAnswer.admitted;
  }
}

/// A recurrence rule making its first date and throwing [StateError] for
/// every later one.
final class ThrowsPastFirst extends CalendarRecurrenceRule {
  const ThrowsPastFirst();

  @override
  int? firstDayFrom(int first, int day) {
    if (day <= first) {
      return first;
    }
    throw StateError("no date past the first");
  }
}

/// The stretches of [day], to the next day's start, outside [ranges], in
/// order and disjoint.
List<({DateTime start, DateTime end})> outside(
  DateTime day,
  List<({DateTime start, DateTime end})> ranges,
) {
  final dayEnd = CalendarDates.addDays(day, 1);
  final gaps = <({DateTime start, DateTime end})>[];
  var from = day;
  for (final range in ranges) {
    if (from.isBefore(range.start)) {
      gaps.add((start: from, end: range.start));
    }
    from = range.end;
  }
  if (from.isBefore(dayEnd)) {
    gaps.add((start: from, end: dayEnd));
  }
  return gaps;
}

/// A rule passing every question to [inner] and answering as it does,
/// recording in [refused] the [CalendarStartAsk.refused] of each ask of its
/// start limits.
final class RecordsRefused extends CalendarBookingRule<String> {
  RecordsRefused(this.inner);

  final CalendarBookingRule<String> inner;

  final List<CalendarOverlapCandidate<String>?> refused =
      <CalendarOverlapCandidate<String>?>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return inner.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return inner.answerOf(ask, booked);
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    refused.add(ask.refused);
    return inner.startLimitsOf(ask);
  }
}

/// A rule passing [rangeOf] and [answerOf] to [inner], answering no start
/// limits, and recording in [asked] each candidate its [answerOf] is
/// asked of.
final class Forwarding extends CalendarBookingRule<String> {
  Forwarding(this.inner);

  final CalendarBookingRule<String> inner;

  final List<CalendarOverlapCandidate<String>> asked =
      <CalendarOverlapCandidate<String>>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return inner.rangeOf(ask);
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    asked.add(ask.candidate);
    return inner.answerOf(ask, booked);
  }
}

/// A policy refusing overlaps whose [mayOverlap] records in [asked] each
/// candidate's start and the other entry's id, and allows only an entry
/// whose id starts with "tentative".
final class PairsAsked extends CalendarEditPolicy<String> {
  PairsAsked();

  final List<(DateTime, String?)> asked = <(DateTime, String?)>[];

  @override
  bool get allowsOverlaps {
    return false;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    asked.add((candidate.start, other.id));
    return other.id?.startsWith("tentative") ?? false;
  }
}

/// A rule refusing, with [CalendarScheduleRefused], a candidate starting
/// before the time it is asked at, whose range is the candidate's own times
/// over no resource, and whose start limits for a create asked before a
/// refusal are that time as `notBefore`.
final class NotBeforeNow extends CalendarBookingRule<String> {
  const NotBeforeNow();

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
    if (ask.candidate.start.isBefore(ask.now.time)) {
      return const CalendarBookingAnswer(
        refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    if (ask.entry != null || ask.refused != null) {
      return null;
    }
    return CalendarStartLimits(notBefore: ask.now.time);
  }
}

/// A rule whose range is the candidate's own times over no resource where
/// the candidate starts from 09:30 to before 10:00 on [day], and the same
/// wall times of the next day otherwise; whose [answerOf] records each
/// candidate's start in [asked] and refuses, with
/// [CalendarScheduleRefused], where its range starts on [day] or the
/// candidate starts before 09:30; and whose start limits, asked after a
/// refusal, close [day] whole, each [CalendarStartAsk.refused] recorded in
/// [refused].
final class MovesItsRange extends CalendarBookingRule<String> {
  MovesItsRange();

  final List<DateTime> asked = <DateTime>[];

  final List<CalendarOverlapCandidate<String>?> refused =
      <CalendarOverlapCandidate<String>?>[];

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    final candidate = ask.candidate;
    if (!candidate.start.isBefore(at(9, 30)) &&
        candidate.start.isBefore(at(10))) {
      return CalendarBookingRange(
        start: candidate.start,
        end: candidate.end,
        resources: const <CalendarResource>{},
      );
    }
    DateTime nextDayOf(DateTime time) {
      return DateTime(
        time.year,
        time.month,
        time.day + 1,
        time.hour,
        time.minute,
      );
    }

    return CalendarBookingRange(
      start: nextDayOf(candidate.start),
      end: nextDayOf(candidate.end),
      resources: const <CalendarResource>{},
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    final start = ask.candidate.start;
    asked.add(start);
    if (CalendarDates.dayNumber(booked.range.start) ==
            CalendarDates.dayNumber(day) ||
        start.isBefore(at(9, 30))) {
      return const CalendarBookingAnswer(
        refusals: <CalendarScheduleProblem>[CalendarScheduleRefused()],
      );
    }
    return CalendarBookingAnswer.admitted;
  }

  @override
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<String> ask) {
    refused.add(ask.refused);
    if (ask.refused == null) {
      return null;
    }
    return CalendarStartLimits(
      closed: <({DateTime start, DateTime end})>[
        (start: day, end: CalendarDates.addDays(day, 1)),
      ],
    );
  }
}

/// [slot]'s start and end as instants, so slots on different clocks
/// compare by their times alone; null for none.
(int, int)? instantsOf(({DateTime start, DateTime end})? slot) {
  return slot == null
      ? null
      : (slot.start.microsecondsSinceEpoch, slot.end.microsecondsSinceEpoch);
}

void main() {
  setUpAll(ensureZones);

  for (final (name, policy, withClearOf)
      in <(String, CalendarEditPolicy<String>, bool)>[
        ("per room", const NoResourceOverlapsPolicy<String, Room>(), true),
        ("no overlaps", const NoOverlapsPolicy<String>(), true),
        ("capacity", CalendarCapacityRule<String, Room>(capacity: 1), true),
        (
          "capacity, no clearOf",
          CalendarCapacityRule<String, Room>(capacity: 1),
          false,
        ),
      ]) {
    test("WT1 $name: firstSlot past 48 bookings examines and yields at most "
        "3n entries", () {
      final store = storeOf(busyDayEntries());
      final shown = <CalendarEntry<String>>[
        for (final shown in store.entriesOn(day)) shown.entry,
      ];
      // Setup sanity: the store holds the day's 48 bookings.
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
    });
  }

  test("WT2 a host rule's start limits spare its answerOf every start they "
      "name", () {
    final rule = NoStartBeforeTwo();
    final slot = rulesOf(rule, hours: CalendarDayHours.allDay).firstSlot(
      CalendarEarliestStart(day, day),
      booked: storeOf(const <CalendarEntry<String>>[]),
      now: earlier,
    );
    expect(slot?.start, at(14));
    expect(rule.asked, <DateTime>[at(14)]);
  });

  test("WT7 firstSlot asks its booked reader's isRead of the walk's day "
      "once", () {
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
  });

  group("WT3 the start limits and their ask", () {
    test("the limits keep their stretches unmodifiable, compare by their "
        "fields, notAfter by its instant and its clock, and refuse a "
        "stretch that does not end after its start and a plain UTC "
        "notAfter", () {
      final newYork = tz.getLocation("America/New_York");
      final tokyo = tz.getLocation("Asia/Tokyo");
      final notAfter = tz.TZDateTime.from(at(17), newYork);
      final local = CalendarStartLimits(
        notBefore: at(9),
        notAfter: notAfter,
        closed: <({DateTime start, DateTime end})>[
          (start: at(12), end: at(13)),
        ],
      );
      final zoned = CalendarStartLimits(
        notBefore: tz.TZDateTime.from(at(9), newYork),
        notAfter: tz.TZDateTime.from(at(17), newYork),
        closed: <({DateTime start, DateTime end})>[
          (
            start: tz.TZDateTime.from(at(12), newYork),
            end: tz.TZDateTime.from(at(13), newYork),
          ),
        ],
      );
      expect(zoned, local);
      expect(zoned.hashCode, local.hashCode);
      final stretches = <({DateTime start, DateTime end})>[
        (start: at(12), end: at(13)),
      ];
      expect(
        CalendarStartLimits(
          notBefore: at(8),
          notAfter: notAfter,
          closed: stretches,
        ),
        isNot(local),
      );
      expect(
        CalendarStartLimits(
          notBefore: at(9),
          notAfter: tz.TZDateTime.from(at(18), newYork),
          closed: stretches,
        ),
        isNot(local),
      );
      expect(
        CalendarStartLimits(
          notBefore: at(9),
          notAfter: notAfter,
          closed: <({DateTime start, DateTime end})>[
            (start: at(12), end: at(14)),
          ],
        ),
        isNot(local),
      );
      expect(
        CalendarStartLimits(notAfter: notAfter, closed: stretches),
        isNot(local),
      );
      // One instant on New York's clock and on Tokyo's names different
      // slots for an ask of no day.
      final onTokyo = tz.TZDateTime.from(notAfter, tokyo);
      // Setup sanity: the two are one instant.
      expect(onTokyo.isAtSameMomentAs(notAfter), isTrue);
      expect(
        CalendarStartLimits(
          notBefore: at(9),
          notAfter: onTokyo,
          closed: stretches,
        ),
        isNot(local),
      );
      expect(CalendarStartLimits(), CalendarStartLimits());
      expect(() {
        local.closed.add((start: at(14), end: at(15)));
      }, throwsUnsupportedError);
      Matcher argumentErrorNaming(String name) {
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
        return CalendarStartLimits(
          closed: <({DateTime start, DateTime end})>[
            (start: at(12), end: at(12)),
          ],
        );
      }, argumentErrorNaming("closed"));
      expect(() {
        return CalendarStartLimits(notAfter: DateTime.utc(2026, 12, 7, 17));
      }, argumentErrorNaming("notAfter"));
    });

    test("the ask compares its resources as a set, its reader by identity "
        "and its day by its instant and its clock, takes no day and "
        "refuses a plain UTC day", () {
      final reader = CalendarBookingReader<String>.of(
        const <CalendarEntry<String>>[],
        first: day,
        last: day,
      );
      final sameEntries = CalendarBookingReader<String>.of(
        const <CalendarEntry<String>>[],
        first: day,
        last: day,
      );
      CalendarStartAsk<String> askOf(
        Set<CalendarResource> resources,
        CalendarBookingReader<String> reader, {
        DateTime? on,
      }) {
        return CalendarStartAsk<String>(
          day: on ?? day,
          resources: resources,
          now: earlier,
          reader: reader,
        );
      }

      final ask = askOf(<CalendarResource>{roomA, stylistA}, reader);
      final reordered = askOf(<CalendarResource>{stylistA, roomA}, reader);
      expect(reordered, ask);
      expect(reordered.hashCode, ask.hashCode);
      expect(
        askOf(<CalendarResource>{roomA, stylistA}, sameEntries),
        isNot(ask),
      );
      expect(askOf(<CalendarResource>{roomA}, reader), isNot(ask));
      final noDay = CalendarStartAsk<String>(
        day: null,
        resources: <CalendarResource>{roomA, stylistA},
        now: earlier,
        reader: reader,
      );
      expect(noDay.day, isNull);
      expect(noDay, isNot(ask));
      final onUtc = tz.TZDateTime(tz.UTC, 2010, 11, 7);
      final onLondon = tz.TZDateTime(
        tz.getLocation("Europe/London"),
        2010,
        11,
        7,
      );
      // Setup sanity: the two day starts are one instant.
      expect(onUtc.isAtSameMomentAs(onLondon), isTrue);
      expect(
        askOf(<CalendarResource>{roomA}, reader, on: onUtc),
        askOf(<CalendarResource>{roomA}, reader, on: onUtc),
      );
      expect(
        askOf(<CalendarResource>{roomA}, reader, on: onUtc),
        isNot(askOf(<CalendarResource>{roomA}, reader, on: onLondon)),
      );
      expect(
        () {
          return askOf(
            <CalendarResource>{roomA},
            reader,
            on: DateTime.utc(2010, 11, 7),
          );
        },
        throwsA(
          isA<ArgumentError>().having(
            (error) {
              return error.name;
            },
            "name",
            "day",
          ),
        ),
      );
    });

    test("a rule overriding nothing limits nothing", () {
      expect(
        const PlainRule().startLimitsOf(
          CalendarStartAsk<String>(
            day: day,
            resources: <CalendarResource>{roomA},
            now: earlier,
            reader: CalendarBookingReader<String>.of(
              const <CalendarEntry<String>>[],
              first: day,
              last: day,
            ),
          ),
        ),
        isNull,
      );
    });

    test("the availability rule closes a create's day outside its "
        "availability, across a skipped and a repeated hour, and limits "
        "nothing for a change, after a refusal or of no day", () {
      final hours = CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          <CalendarDayHours>[
            CalendarDayHours(30, 150),
            CalendarDayHours(9 * 60, 17 * 60),
          ],
        ),
      );
      final rule = CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{roomA: hours},
      );
      for (final zone in <tz.Location>[
        tz.getLocation("America/Havana"),
        tz.getLocation("America/New_York"),
      ]) {
        for (final date in <DateTime>[
          DateTime(2026, 3, 8),
          DateTime(2026, 11, 1),
        ]) {
          final zonedDay = CalendarDates.dateOfDayNumber(
            CalendarDates.dayNumber(date),
            zone: zone,
          );
          final reader = CalendarBookingReader<String>.of(
            const <CalendarEntry<String>>[],
            first: zonedDay,
            last: zonedDay,
          );
          final ask = CalendarStartAsk<String>(
            day: zonedDay,
            resources: <CalendarResource>{roomA},
            now: earlier,
            reader: reader,
          );
          final reason = "${zone.name} ${CalendarDates.isoDate(date)}";
          final closed = outside(zonedDay, hours.rangesOn(zonedDay));
          // Setup sanity: the availability leaves the day open in part.
          expect(closed, isNotEmpty, reason: reason);
          expect(
            rule.startLimitsOf(ask),
            CalendarStartLimits(closed: closed),
            reason: reason,
          );
          final stored = booking(
            "stored",
            zonedDay.add(const Duration(hours: 10)),
            zonedDay.add(const Duration(hours: 11)),
            <CalendarResource>{roomA},
          );
          expect(
            rule.startLimitsOf(
              CalendarStartAsk<String>(
                day: zonedDay,
                resources: <CalendarResource>{roomA},
                now: earlier,
                reader: reader,
                entry: stored,
              ),
            ),
            isNull,
            reason: reason,
          );
          expect(
            rule.startLimitsOf(
              CalendarStartAsk<String>(
                day: zonedDay,
                resources: <CalendarResource>{roomA},
                now: earlier,
                reader: reader,
                refused: CalendarOverlapCandidate<String>(
                  start: zonedDay,
                  end: zonedDay.add(const Duration(minutes: 15)),
                  resources: <CalendarResource>{roomA},
                ),
              ),
            ),
            isNull,
            reason: reason,
          );
        }
      }

      final throwing = CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          roomA: CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.all,
              <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
            ),
            repeating: <CalendarRepeatingHours>[
              CalendarRepeatingHours(
                rule: const ThrowsPastFirst(),
                firstDate: DateTime(2026, 11, 30),
                hours: <CalendarDayHours>[CalendarDayHours(18 * 60, 20 * 60)],
              ),
            ],
          ),
        },
      );
      final reader = CalendarBookingReader<String>.of(
        const <CalendarEntry<String>>[],
        first: day,
        last: day,
      );
      // Setup sanity: an ask of a day past the repeating hours' first date
      // reads the rule, which throws.
      expect(() {
        return throwing.startLimitsOf(
          CalendarStartAsk<String>(
            day: day,
            resources: <CalendarResource>{roomA},
            now: earlier,
            reader: reader,
          ),
        );
      }, throwsStateError);
      expect(
        throwing.startLimitsOf(
          CalendarStartAsk<String>(
            day: null,
            resources: <CalendarResource>{roomA},
            now: earlier,
            reader: reader,
          ),
        ),
        isNull,
      );
      // A create on a resource the rule holds no availability for, with no
      // calendar availability, is not limited: with fromReader false, and
      // with it true over a reader holding no availability.
      for (final fromReader in <bool>[false, true]) {
        expect(
          CalendarAvailabilityRule<String>(
            resources: <CalendarResource, CalendarAvailability>{roomB: hours},
            fromReader: fromReader,
          ).startLimitsOf(
            CalendarStartAsk<String>(
              day: day,
              resources: <CalendarResource>{roomA},
              now: earlier,
              reader: reader,
            ),
          ),
          isNull,
          reason: "fromReader: $fromReader",
        );
      }
    });

    test("the window rule bounds a create's starts by its floor and by "
        "its horizon's last start, held on its window's clock, and limits "
        "nothing for a change", () {
      final now = tokyoNow();
      final newYork = tz.getLocation("America/New_York");
      final tokyo = tz.getLocation("Asia/Tokyo");
      const lessOne = Duration(microseconds: 1);
      for (final (zone, last) in <(tz.Location?, DateTime)>[
        (newYork, tz.TZDateTime(newYork, 2026, 3, 11).subtract(lessOne)),
        (null, tz.TZDateTime(tokyo, 2026, 3, 12).subtract(lessOne)),
      ]) {
        final rule = todayAloneOn(zone);
        final today = CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(now.today),
          zone: tokyo,
        );
        final reader = CalendarBookingReader<String>.of(
          const <CalendarEntry<String>>[],
          first: today,
          last: today,
        );
        final expected = CalendarStartLimits(
          notBefore: now.time,
          notAfter: last,
        );
        for (final asked in <DateTime?>[today, null]) {
          expect(
            rule.startLimitsOf(
              CalendarStartAsk<String>(
                day: asked,
                resources: <CalendarResource>{stylistA},
                now: now,
                reader: reader,
              ),
            ),
            expected,
            reason: "${zone?.name} $asked",
          );
        }
        expect(
          rule.startLimitsOf(
            CalendarStartAsk<String>(
              day: today,
              resources: <CalendarResource>{stylistA},
              now: now,
              reader: reader,
              entry: booking(
                "stored",
                today.add(const Duration(hours: 10)),
                today.add(const Duration(hours: 11)),
                <CalendarResource>{stylistA},
              ),
            ),
          ),
          isNull,
        );
      }
    });

    test("on a clock going back across midnight at its horizon's end, the "
        "window rule's bound of its last day, or of another clock's day, "
        "is the end of that day's later pass, and of a later day or of no "
        "day its last start", () {
      final stJohns = tz.getLocation("America/St_Johns");
      const lessOne = Duration(microseconds: 1);
      final lastStart = tz.TZDateTime.from(
        DateTime.utc(2010, 11, 7, 2, 30),
        stJohns,
      ).subtract(lessOne);
      final laterPassEnd = tz.TZDateTime.from(
        DateTime.utc(2010, 11, 7, 3, 30),
        stJohns,
      ).subtract(lessOne);
      DateTime dayOn(tz.Location zone, int date) {
        return CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(DateTime(2010, 11, date)),
          zone: zone,
        );
      }

      final nov6 = dayOn(stJohns, 6);
      // Setup sanity: Nov 6's clock reads its last stretch again from
      // 02:31Z, after Nov 7's day start, 02:30Z, for 59 minutes.
      expect(
        CalendarDates.clockGoesBackOn(nov6)!.toUtc(),
        DateTime.utc(2010, 11, 7, 2, 31),
      );
      expect(dayOn(stJohns, 7).toUtc(), DateTime.utc(2010, 11, 7, 2, 30));
      expect(
        CalendarDates.repeatedStretchOf(nov6),
        const Duration(minutes: 59),
      );
      CalendarStartLimits? limitsOf(
        CalendarBookingWindowRule<String> rule,
        CalendarNow now,
        DateTime? asked,
      ) {
        return rule.startLimitsOf(
          CalendarStartAsk<String>(
            day: asked,
            resources: <CalendarResource>{roomA},
            now: now,
            reader: CalendarBookingReader<String>.of(
              const <CalendarEntry<String>>[],
              first: nov6,
              last: nov6,
            ),
          ),
        );
      }

      // A window of no notice and a horizon of 5 days counted on St_Johns'
      // clock, through the current time's or naming the zone, now
      // 2010-11-01 12:00 there: its last day is Nov 6.
      final onStJohns = CalendarNow(
        time: tz.TZDateTime(stJohns, 2010, 11, 1, 12),
        today: dayOn(stJohns, 1),
      );
      for (final named in <tz.Location?>[null, stJohns]) {
        final rule = CalendarBookingWindowRule<String>(
          resources: <CalendarResource, CalendarBookingWindow>{
            roomA: CalendarBookingWindow(horizonDays: 5, zone: named),
          },
        );
        final reason = named?.name ?? "the current time's clock";
        expect(
          limitsOf(rule, onStJohns, nov6),
          CalendarStartLimits(
            notBefore: onStJohns.time,
            notAfter: laterPassEnd,
          ),
          reason: reason,
        );
        expect(
          limitsOf(rule, onStJohns, dayOn(stJohns, 7)),
          CalendarStartLimits(notBefore: onStJohns.time, notAfter: lastStart),
          reason: "$reason, Nov 7",
        );
        expect(
          limitsOf(rule, onStJohns, null),
          CalendarStartLimits(notBefore: onStJohns.time, notAfter: lastStart),
          reason: "$reason, no day",
        );
      }

      // The window naming St_Johns, now 2010-11-01 12:00 on UTC's clock,
      // asked of UTC's Nov 7, whose 02:45Z St_Johns reads as Nov 6.
      final onUtc = CalendarNow(
        time: tz.TZDateTime(tz.UTC, 2010, 11, 1, 12),
        today: dayOn(tz.UTC, 1),
      );
      final named = CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          roomA: CalendarBookingWindow(horizonDays: 5, zone: stJohns),
        },
      );
      expect(
        limitsOf(named, onUtc, dayOn(tz.UTC, 7)),
        CalendarStartLimits(notBefore: onUtc.time, notAfter: laterPassEnd),
      );
    });

    test("of two windows on different clocks the window rule's bound is "
        "the earliest instant, held on the clock of the window giving it", () {
      final newYork = tz.getLocation("America/New_York");
      final tokyo = tz.getLocation("Asia/Tokyo");
      const lessOne = Duration(microseconds: 1);
      final now = CalendarNow(
        time: tz.TZDateTime(tz.UTC, 2026, 3, 5, 12),
        today: tz.TZDateTime(tz.UTC, 2026, 3, 5),
      );
      final rule = CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          roomB: CalendarBookingWindow(horizonDays: 5, zone: newYork),
          roomA: CalendarBookingWindow(horizonDays: 5, zone: tokyo),
        },
      );
      final tokyoLast = tz.TZDateTime(tokyo, 2026, 3, 11).subtract(lessOne);
      // Setup sanity: Tokyo's last start, 2026-03-10 15:00Z less a
      // microsecond, comes before New York's, 2026-03-11 04:00Z less one.
      expect(
        tokyoLast.toUtc(),
        DateTime.utc(2026, 3, 10, 15).subtract(lessOne),
      );
      expect(
        tz.TZDateTime(newYork, 2026, 3, 11).subtract(lessOne).toUtc(),
        DateTime.utc(2026, 3, 11, 4).subtract(lessOne),
      );
      expect(
        rule.startLimitsOf(
          CalendarStartAsk<String>(
            day: null,
            resources: <CalendarResource>{roomB, roomA},
            now: now,
            reader: CalendarBookingReader<String>.of(
              const <CalendarEntry<String>>[],
              first: now.today,
              last: now.today,
            ),
          ),
        ),
        CalendarStartLimits(notBefore: now.time, notAfter: tokyoLast),
      );
    });

    test("after a refusal the capacity rule closes the stretch the asked "
        "day's bookings fill to its capacity, and the buffer rule each of "
        "the day's bookings widened by its buffer within the day; before a "
        "refusal neither limits anything", () {
      final refused = CalendarOverlapCandidate<String>(
        start: at(10),
        end: at(10, 15),
        resources: <CalendarResource>{roomA},
      );
      CalendarStartAsk<String> askOver(
        List<CalendarEntry<String>> entries, {
        required bool afterRefusal,
      }) {
        return CalendarStartAsk<String>(
          day: day,
          resources: <CalendarResource>{roomA},
          now: earlier,
          reader: CalendarBookingReader<String>.of(
            entries,
            first: CalendarDates.addDays(day, -1),
            last: day,
          ),
          refused: afterRefusal ? refused : null,
        );
      }

      final capacity = CalendarCapacityRule<String, Room>(capacity: 2);
      final overlapping = <CalendarEntry<String>>[
        booking("x", at(9), at(11), <CalendarResource>{roomA}),
        booking("y", at(10), at(12), <CalendarResource>{roomA}),
      ];
      expect(
        capacity.startLimitsOf(askOver(overlapping, afterRefusal: true)),
        CalendarStartLimits(
          closed: <({DateTime start, DateTime end})>[
            (start: at(10), end: at(11)),
          ],
        ),
      );
      expect(
        capacity.startLimitsOf(askOver(overlapping, afterRefusal: false)),
        isNull,
      );

      final buffer = CalendarBufferRule<String, Room>(
        buffer: const Duration(minutes: 15),
      );
      final buffered = <CalendarEntry<String>>[
        booking(
          "before",
          DateTime(2026, 12, 6, 23),
          DateTime(2026, 12, 6, 23, 55),
          <CalendarResource>{roomA},
        ),
        booking("early", at(0, 5), at(1), <CalendarResource>{roomA}),
        booking("noon", at(12), at(13), <CalendarResource>{roomA}),
        booking(
          "late",
          at(23, 30),
          DateTime(2026, 12, 8, 0, 30),
          <CalendarResource>{roomA},
        ),
      ];
      expect(
        buffer.startLimitsOf(askOver(buffered, afterRefusal: true)),
        CalendarStartLimits(
          closed: <({DateTime start, DateTime end})>[
            (start: at(0), end: at(1, 15)),
            (start: at(11, 45), end: at(13, 15)),
            (start: at(23, 15), end: DateTime(2026, 12, 8)),
          ],
        ),
      );
      expect(
        buffer.startLimitsOf(askOver(buffered, afterRefusal: false)),
        isNull,
      );
    });
  });

  test("WT4 every rule but the booking window applies past a series "
      "source's rolling horizon", () {
    expect(
      <String, bool>{
        for (final rule in <CalendarBookingRule<String>>[
          const PlainRule(),
          CalendarOverlapRule<String>(const NoOverlapsPolicy<String>()),
          CalendarAvailabilityRule<String>(),
          CalendarBufferRule<String, Room>(buffer: const Duration(minutes: 15)),
          CalendarCapacityRule<String, Room>(capacity: 1),
          CalendarBookingWindowRule<String>(
            resources: const <CalendarResource, CalendarBookingWindow>{},
          ),
        ])
          "${rule.runtimeType}": rule.appliesPastRollingHorizon,
      },
      <String, bool>{
        "PlainRule": true,
        "CalendarOverlapRule<String>": true,
        "CalendarAvailabilityRule<String>": true,
        "CalendarBufferRule<String, Room>": true,
        "CalendarCapacityRule<String, Room>": true,
        "CalendarBookingWindowRule<String>": false,
      },
    );
  });

  test("WT5 firstSlot under the capacity and buffer rules answers as under "
      "host rules that answer as they do and answer no limits, on AR8's "
      "clocks and dates", () {
    final capacity = CalendarCapacityRule<String, Room>(capacity: 2);
    final buffer = CalendarBufferRule<String, Room>(
      buffer: const Duration(minutes: 15),
    );
    final now = CalendarNow(
      time: DateTime(2026, 1, 1, 7),
      today: DateTime(2026, 1, 1),
    );
    final dates = <DateTime>[
      DateTime(2026, 3, 8),
      DateTime(2026, 3, 9),
      DateTime(2026, 4, 4),
      DateTime(2026, 4, 21),
      DateTime(2026, 4, 25),
      DateTime(2026, 9, 6),
      DateTime(2026, 11, 1),
    ];
    var compared = 0;
    var found = 0;
    var fewer = 0;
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

      // Room a's bookings at the capacity of two from 01:00 to 02:30, from
      // 10:00 to 11:00 and from 23:00 to 23:30 of each date.
      final entries = <CalendarEntry<String>>[];
      for (final date in dates) {
        final next = CalendarDates.addDays(date, 1);
        final number = CalendarDates.dayNumber(date);
        for (final (id, start, end) in <(String, DateTime, DateTime)>[
          ("x", wall(date, 9), wall(date, 11)),
          ("y", wall(date, 10), wall(date, 12)),
          ("z", wall(date, 0, 30), wall(date, 2, 30)),
          ("w", wall(date, 1), wall(date, 3)),
          ("u", wall(date, 22, 30), wall(date, 23, 30)),
          ("v", wall(date, 23), wall(next, 0)),
        ]) {
          if (end.isAfter(start)) {
            entries.add(
              booking("$id$number", start, end, <CalendarResource>{roomA}),
            );
          }
        }
      }
      final store = storeOf(entries, zone: zone);
      for (final asked in <List<CalendarBookingRule<String>>>[
        <CalendarBookingRule<String>>[capacity],
        <CalendarBookingRule<String>>[buffer],
        <CalendarBookingRule<String>>[capacity, buffer],
      ]) {
        CalendarEditRules<String> rulesOver(
          List<CalendarBookingRule<String>> rules,
        ) {
          return rulesOf(
            CalendarEditPolicy<String>.all(rules),
            hours: CalendarDayHours.allDay,
          );
        }

        final module = rulesOver(asked);
        final host = rulesOver(<CalendarBookingRule<String>>[
          for (final rule in asked) AsksAsGiven<String>(rule),
        ]);
        for (final date in dates) {
          final dayStart = CalendarDates.dateOfDayNumber(
            CalendarDates.dayNumber(date),
            zone: zone,
          );
          for (final earliest in <DateTime>[
            dayStart,
            wall(date, 1),
            wall(date, 10),
          ]) {
            final start = CalendarEarliestStart(dayStart, earliest);
            for (var option = 0; option < 3; option++) {
              ({DateTime start, DateTime end})? under(
                CalendarEditRules<String> rules,
              ) {
                return rules.firstSlot(
                  start,
                  lengthMinutes: switch (option) {
                    0 => 15,
                    1 => 45,
                    _ => null,
                  },
                  elapsedMinutes: option == 2 ? 50 : null,
                  throughSecondPass: true,
                  resources: <CalendarResource>{roomA},
                  booked: store,
                  now: now,
                );
              }

              final moduleBefore = debugBookedEntryVisitCount;
              final answer = instantsOf(under(module));
              final moduleVisits = debugBookedEntryVisitCount - moduleBefore;
              final hostBefore = debugBookedEntryVisitCount;
              final expected = instantsOf(under(host));
              final hostVisits = debugBookedEntryVisitCount - hostBefore;
              expect(
                answer,
                expected,
                reason:
                    "zone ${zone?.name}, $asked, "
                    "${CalendarDates.isoDate(date)}, from $earliest, "
                    "option $option",
              );
              compared++;
              if (answer != null) {
                found++;
              }
              if (moduleVisits < hostVisits) {
                fewer++;
              }
            }
          }
        }
      }
    }
    // Setup sanity: the walks answered slots, and the module's rules' limits
    // spared some of their reads.
    expect(found, greaterThan(compared ~/ 2));
    expect(fewer, greaterThan(0));
  });

  test("WT5 a rule's start limits are asked before the walk and at its "
      "first refusal, not at a refusal of a day its reader has not read", () {
    final rule = RecordsRefused(
      CalendarBufferRule<String, Room>(buffer: const Duration(minutes: 15)),
    );
    final slot = rulesOf(rule, hours: CalendarDayHours.allDay).firstSlot(
      CalendarEarliestStart(day, day),
      resources: <CalendarResource>{roomA},
      booked: CalendarBookingReader<String>.of(
        <CalendarEntry<String>>[
          booking("early", at(0, 30), at(1), <CalendarResource>{roomA}),
        ],
        first: day,
        last: day,
      ),
      now: earlier,
    );
    expect(slot, (start: at(1, 15), end: at(1, 30)));
    // The 00:00 slot's range, widened by the buffer, holds the day before,
    // which the reader has not read; the 00:15 slot's is the first the rule
    // refuses.
    expect(
      <DateTime?>[for (final candidate in rule.refused) candidate?.start],
      <DateTime?>[null, at(0, 15)],
    );
  });

  test("WT6 firstSlot over seeded random entries answers what "
      "firstReadableSlot answers testing each slot against its own read of "
      "the entries", () {
    final days = <DateTime>[
      for (final zone in <tz.Location?>[
        null,
        tz.getLocation("America/New_York"),
        tz.getLocation("America/Havana"),
        tz.getLocation("America/Santiago"),
      ])
        for (final date in <DateTime>[
          DateTime(2026, 3, 8),
          DateTime(2026, 4, 4),
          DateTime(2026, 11, 1),
          DateTime(2026, 12, 7),
        ])
          CalendarDates.dateOfDayNumber(
            CalendarDates.dayNumber(date),
            zone: zone,
          ),
      for (final date in <DateTime>[
        DateTime(2010, 11, 6),
        DateTime(2010, 11, 7),
      ])
        CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(date),
          zone: tz.getLocation("America/St_Johns"),
        ),
    ];
    final stJohnsNov7 = days.last;
    var nulls = 0;
    var answered = 0;
    var secondPass = 0;
    for (final walkDay in days) {
      final nextDay = CalendarDates.addDays(walkDay, 1);
      final stJohns =
          walkDay is tz.TZDateTime &&
          walkDay.location.name == "America/St_Johns";
      for (var seed = 0; seed < 12; seed++) {
        final random = math.Random(
          seed * 7919 + CalendarDates.dayNumber(walkDay),
        );
        final rooms = <Set<CalendarResource>>[
          <CalendarResource>{roomA},
          <CalendarResource>{roomB},
          <CalendarResource>{roomA, roomB},
          <CalendarResource>{},
        ];
        final entries = <CalendarEntry<String>>[
          for (var index = 0; index < random.nextInt(9); index++)
            () {
              final start = walkDay.add(
                Duration(minutes: random.nextInt(29 * 60) - 3 * 60),
              );
              return booking(
                "e$index",
                start,
                start.add(Duration(minutes: 15 + random.nextInt(345))),
                rooms[random.nextInt(rooms.length)],
              );
            }(),
          if (stJohns && random.nextBool())
            () {
              return booking(
                "atNov7",
                stJohnsNov7,
                stJohnsNov7.add(Duration(minutes: 15 + random.nextInt(120))),
                rooms[random.nextInt(2) * 2],
              );
            }(),
        ];
        final reader = CalendarBookingReader<String>.of(
          entries,
          first: walkDay,
          last: random.nextBool() ? nextDay : walkDay,
        );
        for (final hours in <CalendarDayHours>[
          CalendarDayHours.allDay,
          CalendarDayHours(20 * 60, 24 * 60),
        ]) {
          for (final policy in <CalendarEditPolicy<String>>[
            const NoOverlapsPolicy<String>(),
            const NoResourceOverlapsPolicy<String, Room>(),
          ]) {
            final perRoom = policy is NoResourceOverlapsPolicy<String, Room>;
            final rules = rulesOf(policy, hours: hours);
            for (final booked in <CalendarBookingReader<String>?>[
              null,
              reader,
            ]) {
              for (final (length, elapsed) in const <(int, bool)>[
                (15, false),
                (30, false),
                (45, true),
              ]) {
                final earliest = CalendarEarliestStart(walkDay, walkDay);
                final slot = rules.firstSlot(
                  earliest,
                  clearOf: entries,
                  lengthMinutes: elapsed ? null : length,
                  elapsedMinutes: elapsed ? length : null,
                  throughSecondPass: true,
                  resources: <CalendarResource>{roomA},
                  booked: booked,
                );
                // Each slot tested on its own: not free where a day it meets
                // is unread, and otherwise where an entry it is tested
                // against, read for it alone, shares its time.
                bool isFree(DateTime start, DateTime end) {
                  if (booked != null) {
                    final last = CalendarDates.lastDayNumberOf(start, end);
                    for (
                      var number = CalendarDates.dayNumber(start);
                      number <= last;
                      number++
                    ) {
                      if (!booked.isRead(
                        CalendarDates.dateOfDayNumber(
                          number,
                          zone: zoneOf(walkDay),
                        ),
                      )) {
                        return false;
                      }
                    }
                  }
                  final tested = <CalendarEntry<String>>[];
                  if (!perRoom) {
                    tested.addAll(entries);
                  } else if (booked == null) {
                    tested.addAll(
                      entries.where((entry) {
                        return entry.resources.contains(roomA);
                      }),
                    );
                  } else {
                    booked.visitBooked(<CalendarResource>{roomA}, start, end, (
                      entry,
                    ) {
                      tested.add(entry);
                      return false;
                    });
                  }
                  return !tested.any((entry) {
                    return NoOverlapsPolicy.rangeSharesTime(start, end, entry);
                  });
                }

                final back = CalendarDates.clockGoesBackOn(walkDay);
                final read = back == null
                    ? null
                    : CalendarDates.timeAtWallMinute(
                        CalendarDates.dayNumber(walkDay) *
                                CalendarDates.minutesPerDay +
                            CalendarDates.minuteOfDay(back),
                        zone: zoneOf(walkDay),
                      );
                final expected = firstReadableSlot(
                  walkDay,
                  hours.start,
                  hours.end,
                  15,
                  length: length,
                  elapsed: elapsed,
                  isFree: isFree,
                  secondPass:
                      back == null || read == null || !read.isBefore(back)
                      ? null
                      : (at: back, from: hours.start),
                );
                expect(
                  instantsOf(slot),
                  instantsOf(expected),
                  reason:
                      "$walkDay seed $seed $hours $policy "
                      "${booked == null ? "clearOf" : "booked"} $length"
                      "${elapsed ? " elapsed" : ""}",
                );
                if (slot == null) {
                  nulls++;
                } else {
                  answered++;
                  if (stJohns && CalendarDates.isLaterOccurrence(slot.start)) {
                    secondPass++;
                  }
                }
              }
            }
          }
        }
      }
    }
    // Setup sanity: some walks answer none and some a slot, and on
    // St_Johns' days some a slot of the second pass.
    expect(nulls, greaterThan(0));
    expect(answered, greaterThan(0));
    expect(secondPass, greaterThan(0));
  });

  test("WT8 at the walk's first slot sorted by start, the walk asks the "
      "policy of the entries sharing it in the order its read gave them", () {
    final policy = PairsAsked();
    final slot = rulesOf(policy, hours: CalendarDayHours(8 * 60, 12 * 60))
        .firstSlot(
          CalendarEarliestStart(day, day),
          clearOf: <CalendarEntry<String>>[
            booking(
              "tentative-x",
              at(8, 15),
              at(8, 45),
              const <CalendarResource>{},
            ),
            booking("busy-1", at(8), at(8, 15), const <CalendarResource>{}),
            booking("busy-y", at(8), at(8, 30), const <CalendarResource>{}),
          ],
          lengthMinutes: 15,
        );
    expect(slot, (start: at(8, 45), end: at(9)));
    expect(policy.asked, <(DateTime, String?)>[
      (at(8), "busy-1"),
      (at(8, 15), "tentative-x"),
      (at(8, 15), "busy-y"),
      (at(8, 30), "tentative-x"),
    ]);
  });

  group("WT9 on a clock going back across midnight", () {
    // St. John's goes back from 00:01 NDT on 2010-11-07, 02:31Z, to 23:01
    // NST of Nov 6, and reads Nov 7's 00:00 again at 03:30Z.
    late tz.Location stJohns;
    late DateTime nov6;
    late DateTime nov7;
    late CalendarEntry<String> late;
    late CalendarEntry<String> next;
    late CalendarNow novFirst;

    tz.TZDateTime inStJohns(int hour, int minute) {
      return tz.TZDateTime.from(
        DateTime.utc(2010, 11, 7, hour, minute),
        stJohns,
      );
    }

    ({DateTime start, DateTime end}) slotOf(int hour, int minute) {
      final start = inStJohns(hour, minute);
      return (start: start, end: start.add(const Duration(minutes: 15)));
    }

    CalendarNow nowAt(int hour, int minute) {
      return CalendarNow(time: inStJohns(hour, minute), today: nov6);
    }

    CalendarEditRules<String> rulesIn(
      int start,
      int end,
      List<CalendarEditPolicy<String>> policies,
    ) {
      return rulesOf(
        CalendarEditPolicy<String>.all(policies),
        hours: CalendarDayHours(start, end),
      );
    }

    CalendarAvailabilityRule<String> lateHalfHour() {
      return CalendarAvailabilityRule<String>(
        calendar: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[CalendarDayHours(23 * 60 + 30, 24 * 60)],
          ),
        ),
      );
    }

    CalendarBookingWindowRule<String> windowOf({
      int? horizonDays,
      tz.Location? zone,
    }) {
      return CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          roomA: CalendarBookingWindow(horizonDays: horizonDays, zone: zone),
        },
      );
    }

    // Whether the booking path admits a create of [slot] on Room a at
    // [now], through a reader of [entries] that has read [first] to
    // [last].
    bool admitted(
      CalendarEditRules<String> rules,
      ({DateTime start, DateTime end}) slot,
      CalendarNow now,
      List<CalendarEntry<String>> entries, {
      DateTime? first,
      DateTime? last,
    }) {
      return rules
          .bookingAnswerOf(
            CalendarOverlapCandidate<String>(
              start: slot.start,
              end: slot.end,
              resources: <CalendarResource>{roomA},
            ),
            CalendarBookingReader<String>.of(
              entries,
              first: first ?? nov6,
              last: last ?? nov6,
            ),
            now,
          )
          .refusals
          .isEmpty;
    }

    setUp(() {
      stJohns = tz.getLocation("America/St_Johns");
      nov6 = CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2010, 11, 6)),
        zone: stJohns,
      );
      nov7 = CalendarDates.addDays(nov6, 1);
      late = booking(
        "late",
        inStJohns(1, 30),
        inStJohns(2, 31),
        <CalendarResource>{roomA},
      );
      next = booking(
        "next",
        inStJohns(2, 30),
        inStJohns(4, 30),
        <CalendarResource>{roomA},
      );
      novFirst = CalendarNow(
        time: tz.TZDateTime(stJohns, 2010, 11, 1, 12),
        today: CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(DateTime(2010, 11, 1)),
          zone: stJohns,
        ),
      );
    });

    test("the clock's setup", () {
      // Setup sanity: the second pass's last slot also meets Nov 7, and the
      // one before it Nov 6 alone; 02:40Z reads the repeated stretch in its
      // later pass; 02:30Z reads Nov 7 and 02:45Z Nov 6.
      expect(
        CalendarDates.lastDayNumberOf(inStJohns(3, 15), inStJohns(3, 30)),
        CalendarDates.dayNumber(nov7),
      );
      expect(
        CalendarDates.lastDayNumberOf(inStJohns(2, 45), inStJohns(3, 0)),
        CalendarDates.dayNumber(nov6),
      );
      expect(CalendarDates.isLaterOccurrence(inStJohns(2, 40)), isTrue);
      expect(
        CalendarDates.dayNumber(inStJohns(2, 30)),
        CalendarDates.dayNumber(nov7),
      );
      expect(
        CalendarDates.dayNumber(inStJohns(2, 45)),
        CalendarDates.dayNumber(nov6),
      );
    });

    ({DateTime start, DateTime end})? walk(
      CalendarEditRules<String> rules, {
      List<CalendarEntry<String>> clearOf = const <CalendarEntry<String>>[],
      CalendarBookingReader<String>? booked,
      CalendarNow? now,
      DateTime? earliest,
      bool throughSecondPass = true,
    }) {
      return rules.firstSlot(
        CalendarEarliestStart(nov6, earliest ?? nov6),
        clearOf: clearOf,
        lengthMinutes: 15,
        throughSecondPass: throughSecondPass,
        resources: <CalendarResource>{roomA},
        booked: booked,
        now: now,
      );
    }

    test("(i) under no overlaps, an entry from Nov 7's day start shares the "
        "second pass's slots", () {
      expect(
        walk(
          rulesIn(23 * 60, 24 * 60, const <CalendarEditPolicy<String>>[
            NoOverlapsPolicy<String>(),
          ]),
          clearOf: <CalendarEntry<String>>[late, next],
        ),
        isNull,
      );
    });

    test("(ii) under the per-resource policy, the read of a second-pass "
        "slot of Nov 6 alone leaves out an entry of Nov 7 alone", () {
      expect(
        instantsOf(
          walk(
            rulesIn(23 * 60, 24 * 60, const <CalendarEditPolicy<String>>[
              NoResourceOverlapsPolicy<String, Room>(),
            ]),
            booked: CalendarBookingReader<String>.of(
              <CalendarEntry<String>>[late, next],
              first: nov6,
              last: nov7,
            ),
          ),
        ),
        instantsOf(slotOf(2, 45)),
      );
    });

    test("(iii) under the per-resource policy, the read of the slot ending "
        "at Nov 7's later 00:00 visits Nov 7's entries", () {
      expect(
        walk(
          rulesIn(23 * 60 + 45, 24 * 60, const <CalendarEditPolicy<String>>[
            NoResourceOverlapsPolicy<String, Room>(),
          ]),
          booked: CalendarBookingReader<String>.of(
            <CalendarEntry<String>>[late, next],
            first: nov6,
            last: nov7,
          ),
        ),
        isNull,
      );
    });

    test("(iv) the guard asks Nov 6 and then Nov 7, each once, and takes no "
        "slot meeting the unread Nov 7", () {
      final booked = DayAsks(
        <CalendarEntry<String>>[late],
        first: nov6,
        last: nov6,
      );
      expect(
        walk(
          rulesIn(23 * 60 + 45, 24 * 60, const <CalendarEditPolicy<String>>[
            NoResourceOverlapsPolicy<String, Room>(),
          ]),
          booked: booked,
        ),
        isNull,
      );
      expect(booked.asked, <int>[
        CalendarDates.dayNumber(nov6),
        CalendarDates.dayNumber(nov7),
      ]);
    });

    test("(v) beside an availability rule, the walk takes the second pass's "
        "23:30, which every rule admits", () {
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        lateHalfHour(),
      ]);
      final slot = walk(
        rules,
        clearOf: <CalendarEntry<String>>[late],
        now: novFirst,
      );
      if (slot != null) {
        expect(
          admitted(rules, slot, novFirst, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (v)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(vi) beside the availability rule and a window whose last day is "
        "Nov 6, the walk takes the second pass's 23:30", () {
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        lateHalfHour(),
        windowOf(horizonDays: 5),
      ]);
      final slot = walk(
        rules,
        clearOf: <CalendarEntry<String>>[late],
        now: novFirst,
      );
      if (slot != null) {
        expect(
          admitted(rules, slot, novFirst, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (vi)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(vii) beside a window of no notice at 02:50Z, after Nov 7's day "
        "start, the walk takes the second pass's 23:30", () {
      final now = nowAt(2, 50);
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        windowOf(),
      ]);
      final slot = walk(
        rules,
        clearOf: <CalendarEntry<String>>[late],
        now: now,
      );
      if (slot != null) {
        expect(
          admitted(rules, slot, now, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (vii)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(viii) beside a host rule's notBefore at 02:40Z, the walk asks "
        "the rule at the second pass's 23:15", () {
      expect(
        instantsOf(
          walk(
            rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
              const NoOverlapsPolicy<String>(),
              const NotBeforeNow(),
            ]),
            clearOf: <CalendarEntry<String>>[late],
            now: nowAt(2, 40),
          ),
        ),
        instantsOf(slotOf(2, 45)),
      );
    });

    test("(ix) from an earliest start in the repeated stretch's later pass, "
        "reading no second pass, the walk asks the rule at 23:15", () {
      expect(
        instantsOf(
          walk(
            rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
              const NoOverlapsPolicy<String>(),
              const NotBeforeNow(),
            ]),
            clearOf: <CalendarEntry<String>>[late],
            now: nowAt(2, 40),
            earliest: inStJohns(2, 40),
            throughSecondPass: false,
          ),
        ),
        instantsOf(slotOf(2, 45)),
      );
    });

    test("(x) from the fold, as Agenda's gap row past a fold asks, the walk "
        "takes the later pass's 23:30 beside the availability rule", () {
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        lateHalfHour(),
      ]);
      final fold = CalendarDates.clockGoesBackOn(nov6)!;
      // Setup sanity: the fold is 02:31Z.
      expect(fold.isAtSameMomentAs(inStJohns(2, 31)), isTrue);
      final slot = walk(
        rules,
        clearOf: <CalendarEntry<String>>[late],
        now: novFirst,
        earliest: fold,
        throughSecondPass: false,
      );
      if (slot != null) {
        expect(
          admitted(rules, slot, novFirst, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (x)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(xi) createSlotOn takes the second pass's 23:30 beside the "
        "availability rule", () {
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        lateHalfHour(),
      ]);
      final slot = rules.createSlotOn(
        nov6,
        novFirst,
        entries: <CalendarEntry<String>>[late],
        resources: <CalendarResource>{roomA},
      );
      if (slot != null) {
        expect(
          admitted(rules, slot, novFirst, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (xi)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(xii) the schedule check's next free range is the second pass's "
        "23:30 beside the availability rule", () {
      final rules = rulesIn(23 * 60, 24 * 60, <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        lateHalfHour(),
      ]);
      final free = CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(
          inStJohns(1, 30),
          inStJohns(1, 45),
          isAllDay: false,
        ),
        rules: rules,
        now: novFirst,
        others: <CalendarEntry<String>>[late],
        resources: <CalendarResource>{roomA},
      ).nextFree;
      final times = free?.timesOn(stJohns);
      final slot = times == null ? null : (start: times.start, end: times.end);
      if (slot != null) {
        expect(
          admitted(rules, slot, novFirst, <CalendarEntry<String>>[late]),
          isTrue,
          reason: "the booking path admits (xii)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(3, 0)));
    });

    test("(xiii) on UTC's Nov 7, beside a window naming St_Johns whose last "
        "day is Nov 6 there, the walk takes 02:45Z, St_Johns' Nov 6 23:15", () {
      final utcNov7 = tz.TZDateTime(tz.UTC, 2010, 11, 7);
      final now = CalendarNow(
        time: tz.TZDateTime(tz.UTC, 2010, 11, 1, 12),
        today: tz.TZDateTime(tz.UTC, 2010, 11, 1),
      );
      final rules = rulesIn(
        2 * 60 + 30,
        3 * 60 + 30,
        <CalendarEditPolicy<String>>[
          const NoOverlapsPolicy<String>(),
          windowOf(horizonDays: 5, zone: stJohns),
        ],
      );
      final slot = rules.firstSlot(
        CalendarEarliestStart(utcNov7, utcNov7),
        lengthMinutes: 15,
        resources: <CalendarResource>{roomA},
        now: now,
      );
      if (slot != null) {
        expect(
          admitted(
            rules,
            slot,
            now,
            const <CalendarEntry<String>>[],
            first: utcNov7,
            last: utcNov7,
          ),
          isTrue,
          reason: "the booking path admits (xiii)'s slot",
        );
      }
      expect(instantsOf(slot), instantsOf(slotOf(2, 45)));
    });
  });

  test("WT10 a rule's refusal-time limits stand in for its answerOf only "
      "where its range holds the walk's day", () {
    final rule = MovesItsRange();
    final slot = rulesOf(rule, hours: CalendarDayHours(9 * 60, 11 * 60))
        .firstSlot(
          CalendarEarliestStart(day, day),
          lengthMinutes: 15,
          booked: CalendarBookingReader<String>.of(
            const <CalendarEntry<String>>[],
            first: day,
            last: CalendarDates.addDays(day, 1),
          ),
          now: earlier,
        );
    expect(slot, (start: at(10), end: at(10, 15)));
    expect(
      <DateTime?>[for (final candidate in rule.refused) candidate?.start],
      <DateTime?>[null, at(9, 30)],
    );
    expect(rule.asked, <DateTime>[at(9), at(9, 15), at(9, 30), at(10)]);
  });

  test("WT11 on a clock going back across midnight, firstSlot beside the "
      "availability rule answers as beside a rule passing it every slot", () {
    final stJohns = tz.getLocation("America/St_Johns");
    final nov6 = CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(DateTime(2010, 11, 6)),
      zone: stJohns,
    );
    final nov7Start = CalendarDates.addDays(nov6, 1);
    final now = CalendarNow(
      time: tz.TZDateTime(stJohns, 2010, 11, 1, 12),
      today: CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(DateTime(2010, 11, 1)),
        zone: stJohns,
      ),
    );
    var crossing = 0;
    var answered = 0;
    for (final from in const <int>[23 * 60 + 15, 23 * 60]) {
      final rule = CalendarAvailabilityRule<String>(
        calendar: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.all,
            <CalendarDayHours>[CalendarDayHours(from, 23 * 60 + 45)],
          ),
        ),
      );
      // The rule's windows of a create, its availability's instants within
      // Nov 6's own, from its start to Nov 7's.
      final windows = <({DateTime start, DateTime end})>[
        for (final range in rule.calendar!.rangesOn(nov6))
          if (range.start.isBefore(nov7Start))
            (
              start: range.start,
              end: range.end.isAfter(nov7Start) ? nov7Start : range.end,
            ),
      ];
      final forwarding = Forwarding(rule);
      for (final (length, elapsed) in const <(int, bool)>[
        (30, true),
        (50, true),
        (15, false),
        (30, false),
      ]) {
        ({DateTime start, DateTime end})? beside(
          CalendarBookingRule<String> rule,
        ) {
          return rulesOf(
            CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
              const NoOverlapsPolicy<String>(),
              rule,
            ]),
            hours: CalendarDayHours(23 * 60, 24 * 60),
          ).firstSlot(
            CalendarEarliestStart(nov6, nov6),
            lengthMinutes: elapsed ? null : length,
            elapsedMinutes: elapsed ? length : null,
            resources: <CalendarResource>{roomA},
            now: now,
          );
        }

        final answer = beside(rule);
        expect(
          instantsOf(answer),
          instantsOf(beside(forwarding)),
          reason: "from $from, $length${elapsed ? " elapsed" : ""}",
        );
        if (answer != null) {
          answered++;
        }
      }
      for (final candidate in forwarding.asked) {
        // A slot starting in a window, ending past Nov 7's day start, and
        // meeting the instant that window ends at before it, which no
        // window holds.
        for (final window in windows) {
          if (!candidate.start.isBefore(window.start) &&
              candidate.start.isBefore(window.end) &&
              candidate.end.isAfter(nov7Start) &&
              window.end.isBefore(nov7Start)) {
            crossing++;
          }
        }
      }
    }
    // Setup sanity: some slot the rule was asked of starts in a window and
    // ends past Nov 7's day start, meeting an instant the windows leave out
    // before it, and some walk answers a slot.
    expect(crossing, greaterThan(0));
    expect(answered, greaterThan(0));
  });
}
