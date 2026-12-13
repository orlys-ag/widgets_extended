/// The scale bound of the booked reads: over a store of 10,000 entries on
/// 200 resources, the edit rules and the check examine as many entries for
/// a change on one resource as over a store of that resource's entries
/// alone, the count of `debugBookedEntryVisitCount`.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_schedule.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/booking_rules.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_check.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import 'booking_doubles.dart';

/// The first day of the scale data.
final DateTime firstDay = DateTime(2026, 4, 20);

/// The scale data: entry (r, k), for r from 0 to 199 and k from 0 to 49,
/// booked on the stylist of id r, one hour on day (7r + k) mod 60 from
/// [firstDay], from (8 + r mod 10):00.
List<CalendarEntry<String>> scaleEntries() {
  return <CalendarEntry<String>>[
    for (var r = 0; r < 200; r++)
      for (var k = 0; k < 50; k++)
        CalendarEntry<String>(
          id: "$r-$k",
          start: DateTime(2026, 4, 20 + (7 * r + k) % 60, 8 + r % 10),
          end: DateTime(2026, 4, 20 + (7 * r + k) % 60, 9 + r % 10),
          title: "$r-$k",
          color: const Color(0xFF336699),
          payload: "$r",
          resources: <CalendarResource>{Stylist("$r")},
        ),
  ];
}

/// The scale data's policy: stylists exclusive, with a buffer of 15
/// minutes between two bookings of one.
final CalendarEditPolicy<String> scalePolicy =
    CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
    ]);

/// The time the rules are asked at, before the scale data's days.
final CalendarNow earlier = CalendarNow(
  time: DateTime(2026, 4, 13, 7),
  today: DateTime(2026, 4, 13),
);

/// The stylist of id 0.
const Stylist resourceZero = Stylist("0");

void main() {
  final entries = scaleEntries();
  final ofZero = <CalendarEntry<String>>[
    for (final entry in entries)
      if (entry.resources.contains(resourceZero)) entry,
  ];
  late MemoryCalendarStore<String> scale;
  late MemoryCalendarStore<String> zeroOnly;
  late CalendarEditRules<String> rules;

  setUpAll(() {
    scale = MemoryCalendarStore<String>(entries: entries);
    zeroOnly = MemoryCalendarStore<String>(entries: ofZero);
    rules = CalendarEditRules<String>(
      policy: scalePolicy,
      hours: CalendarDayHours.allDay,
      slotMinutes: 60,
    );
  });

  tearDownAll(() {
    scale.dispose();
    zeroOnly.dispose();
  });

  /// Resource 0's entries with a part in a civil day from [start]'s to the
  /// last of [start] to [end], as the index files them.
  int zeroEntriesOn(DateTime start, DateTime end) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    return ofZero.where((entry) {
      return CalendarDates.dayNumber(entry.start) <= last &&
          CalendarDates.lastDayNumberOf(entry.start, entry.end) >= first;
    }).length;
  }

  /// What [ask] answers and how far it moves `debugBookedEntryVisitCount`.
  (T, int) counted<T>(T Function() ask) {
    final before = debugBookedEntryVisitCount;
    final answer = ask();
    return (answer, debugBookedEntryVisitCount - before);
  }

  test("BS1 firstSlot from a free slot and bookingAnswerOf for a change on "
      "resource 0 answer the same, and examine as many entries, over the "
      "scale store as over resource 0's entries alone: resource 0's "
      "entries on the days each read covers", () {
    // The scale data holds 10,000 entries, 165 to 168 on each of its days.
    expect(entries, hasLength(10000));
    expect(ofZero, hasLength(50));
    // 2026-04-22 at 10:00, where resource 0 holds its 08:00 entry.
    final day = DateTime(2026, 4, 22);
    final start = DateTime(2026, 4, 22, 10);
    final end = DateTime(2026, 4, 22, 11);
    ({DateTime start, DateTime end})? slotOver(MemoryCalendarStore<String> s) {
      return rules.firstSlot(
        CalendarEarliestStart(day, day),
        from: 10 * 60,
        resources: <CalendarResource>{resourceZero},
        booked: s,
        now: earlier,
      );
    }

    final (scaleSlot, scaleSlotCount) = counted(() {
      return slotOver(scale);
    });
    final (zeroSlot, zeroSlotCount) = counted(() {
      return slotOver(zeroOnly);
    });
    expect(scaleSlot?.start, start);
    expect(zeroSlot, scaleSlot);
    expect(scaleSlotCount, zeroSlotCount);
    // Two reads: the slot's overlap read, and the buffer's of the slot
    // widened by 15 minutes, both on the slot's day.
    expect(
      scaleSlotCount,
      zeroEntriesOn(start, end) +
          zeroEntriesOn(
            start.subtract(const Duration(minutes: 15)),
            end.add(const Duration(minutes: 15)),
          ),
    );
    expect(scaleSlotCount, 2);

    final change = CalendarOverlapCandidate<String>(
      start: start,
      end: end,
      resources: <CalendarResource>{resourceZero},
    );
    final (scaleAnswer, scaleAnswerCount) = counted(() {
      return rules.bookingAnswerOf(change, scale, earlier);
    });
    final (zeroAnswer, zeroAnswerCount) = counted(() {
      return rules.bookingAnswerOf(change, zeroOnly, earlier);
    });
    expect(scaleAnswer, CalendarBookingAnswer.admitted);
    expect(zeroAnswer, scaleAnswer);
    expect(scaleAnswerCount, zeroAnswerCount);
    // Two reads: the overlap rule's of the change's own times, and the
    // buffer's of its times widened by 15 minutes, both on its day.
    expect(
      scaleAnswerCount,
      zeroEntriesOn(start, end) +
          zeroEntriesOn(
            start.subtract(const Duration(minutes: 15)),
            end.add(const Duration(minutes: 15)),
          ),
    );
  });

  test("BS2 the check of an admitted change on resource 0 answers the same, "
      "and examines as many entries, over the scale store as over resource "
      "0's entries alone: its overlap read's and its rule's", () {
    final start = DateTime(2026, 4, 22, 10);
    final end = DateTime(2026, 4, 22, 11);
    CalendarScheduleCheck<String> checkOver(MemoryCalendarStore<String> s) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(start, end, isAllDay: false),
        rules: rules,
        now: earlier,
        resources: <CalendarResource>{resourceZero},
        booked: s,
      );
    }

    final (scaleCheck, scaleCount) = counted(() {
      return checkOver(scale);
    });
    final (zeroCheck, zeroCount) = counted(() {
      return checkOver(zeroOnly);
    });
    expect(scaleCheck.admitted, isTrue);
    expect(zeroCheck.admitted, isTrue);
    expect(scaleCheck.overlaps, zeroCheck.overlaps);
    expect(scaleCount, zeroCount);
    expect(
      scaleCount,
      zeroEntriesOn(start, end) +
          zeroEntriesOn(
            start.subtract(const Duration(minutes: 15)),
            end.add(const Duration(minutes: 15)),
          ),
    );
  });
}
