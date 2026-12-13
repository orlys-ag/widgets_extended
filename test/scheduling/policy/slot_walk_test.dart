/// The slot walk of `CalendarEditRules.firstSlot`: a walk of one day reads
/// the day's bookings at most once, tests its starts against them in the
/// order base's test asks, passes over the slots the rules' start limits
/// close, and asks the booked reader's `isRead` of its day once.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_availability.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/policy/availability_rules.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../zones.dart';
import 'booking_doubles.dart';
import 'booking_window_zone_test.dart' show todayAloneOn, tokyoNow;

/// The AC1 day, a Monday after both test zones' 2026 changes.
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

/// A rule of the test's own overriding none of the start limits' hooks.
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

void main() {
  setUpAll(ensureZones);

  group("WT1 a walk of the AC1 day examines at most three times its "
      "bookings, as booked visits plus clearOf's yields", () {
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
        // Setup sanity: the window's last start is the instant the
        // bookings' bounds answer on the current time's clock.
        expect(
          bookingWindowBoundsOf(
            <CalendarBookingRule<String>>[rule],
            <CalendarResource>{stylistA},
            now,
          ).lastStart!.isAtSameMomentAs(last),
          isTrue,
          reason: zone?.name,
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
}
