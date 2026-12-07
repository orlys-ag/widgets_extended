/// A series in the entries layer: the dates its rule and ending make, its
/// last date, the checks of its values, its occurrences' keys, ids and own
/// changes, the cost of an expansion, its two constructors, the clock of a
/// series naming no zone, and the occurrence key's id.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_occurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart';

import '../zones.dart';

const Color blue = Color(0xFF2050A0);

/// A desk, the resource kind the series here are booked on.
final class Desk extends CalendarResource {
  const Desk(super.id);
}

const Desk deskA = Desk("a");

/// The day number of [year]-[month]-[day].
int dayOf(int year, int month, int day) {
  return CalendarDates.dayNumber(DateTime.utc(year, month, day));
}

/// A series on [zone] of [rule] and [ending] from [first] at 09:00 for 60
/// minutes, titled "Standup".
CalendarSeries<String> nineOClock(
  tz.Location? zone,
  DateTime first,
  CalendarRecurrenceRule rule, {
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
  String? id = "standup",
  Iterable<DateTime> cancelled = const <DateTime>[],
  Map<DateTime, CalendarOccurrenceChange<String>> changes =
      const <DateTime, Never>{},
}) {
  return CalendarSeries<String>.wall(
    id: id,
    firstDate: first,
    startMinute: 9 * 60,
    wallLengthMinutes: 60,
    rule: rule,
    ending: ending,
    zone: zone,
    title: "Standup",
    color: blue,
    payload: "daily",
    cancelled: cancelled,
    changes: changes,
  );
}

/// The start dates of [series]' occurrences from 2024 through 2033, each
/// checked to start at 09:00 on its clock.
List<String> startDatesOf(CalendarSeries<String> series) {
  return <String>[
    for (final entry in series.occurrencesBetween(
      DateTime.utc(2024),
      DateTime.utc(2033, 12, 31),
    ))
      () {
        expect(
          (entry.start.hour, entry.start.minute),
          (9, 0),
          reason: "${entry.start}",
        );
        return CalendarDates.isoDate(entry.start);
      }(),
  ];
}

/// A host's kind answering, for every day, the series' first date: a day
/// before the one asked once the first has passed.
final class AnswersFirst extends CalendarRecurrenceRule {
  const AnswersFirst();

  @override
  int? firstDayFrom(int first, int day) {
    return first;
  }
}

void main() {
  setUpAll(ensureZones);

  late tz.Location newYork;
  setUp(() {
    newYork = tz.getLocation("America/New_York");
  });

  test("OC1 each kind, ending on a date and after a count, expands on New "
      "York to the dates it makes at 09:00", () {
    final everyTwoDays = CalendarDailyRecurrence(interval: 2);
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026),
          everyTwoDays,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 1, 9)),
        ),
      ),
      ["2026-01-01", "2026-01-03", "2026-01-05", "2026-01-07", "2026-01-09"],
    );
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026),
          everyTwoDays,
          ending: CalendarRecurrenceEnd.afterCount(4),
        ),
      ),
      ["2026-01-01", "2026-01-03", "2026-01-05", "2026-01-07"],
    );
    final mondayWednesday = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
      interval: 2,
    );
    const mondayWednesdayDates = <String>[
      "2026-01-05",
      "2026-01-07",
      "2026-01-19",
      "2026-01-21",
      "2026-02-02",
      "2026-02-04",
    ];
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 5),
          mondayWednesday,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 2, 4)),
        ),
      ),
      mondayWednesdayDates,
    );
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 5),
          mondayWednesday,
          ending: CalendarRecurrenceEnd.afterCount(5),
        ),
      ),
      mondayWednesdayDates.take(5).toList(),
    );
    const thirtyFirsts = <String>[
      "2026-01-31",
      "2026-03-31",
      "2026-05-31",
      "2026-07-31",
      "2026-08-31",
    ];
    for (final ending in <CalendarRecurrenceEnd>[
      CalendarRecurrenceEnd.onDate(DateTime(2026, 8, 31)),
      CalendarRecurrenceEnd.afterCount(5),
    ]) {
      expect(
        startDatesOf(
          nineOClock(
            newYork,
            DateTime(2026, 1, 31),
            CalendarMonthlyRecurrence(day: 31),
            ending: ending,
          ),
        ),
        thirtyFirsts,
        reason: "$ending",
      );
    }
    final lastFriday = CalendarMonthlyWeekdayRecurrence(
      weekday: 4,
      ordinal: -1,
    );
    const lastFridays = <String>[
      "2026-01-30",
      "2026-02-27",
      "2026-03-27",
      "2026-04-24",
    ];
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 30),
          lastFriday,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 4, 30)),
        ),
      ),
      lastFridays,
    );
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 30),
          lastFriday,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
      ),
      lastFridays.take(3).toList(),
    );
    final secondTuesday = CalendarMonthlyWeekdayRecurrence(
      weekday: 1,
      ordinal: 2,
      interval: 3,
    );
    const secondTuesdays = <String>[
      "2026-01-13",
      "2026-04-14",
      "2026-07-14",
      "2026-10-13",
    ];
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 13),
          secondTuesday,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 10, 13)),
        ),
      ),
      secondTuesdays,
    );
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2026, 1, 13),
          secondTuesday,
          ending: CalendarRecurrenceEnd.afterCount(3),
        ),
      ),
      secondTuesdays.take(3).toList(),
    );
    final leapDay = CalendarYearlyRecurrence(month: 2, day: 29);
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2024, 2, 29),
          leapDay,
          ending: CalendarRecurrenceEnd.onDate(DateTime(2032, 2, 29)),
        ),
      ),
      ["2024-02-29", "2028-02-29", "2032-02-29"],
    );
    expect(
      startDatesOf(
        nineOClock(
          newYork,
          DateTime(2024, 2, 29),
          leapDay,
          ending: CalendarRecurrenceEnd.afterCount(2),
        ),
      ),
      ["2024-02-29", "2028-02-29"],
    );
  });

  test("OC2 a date a month or a year lacks makes no occurrence and counts "
      "for nothing", () {
    final thirtyFirst = nineOClock(
      newYork,
      DateTime(2026, 1, 31),
      CalendarMonthlyRecurrence(day: 31),
      ending: CalendarRecurrenceEnd.afterCount(5),
    );
    for (final month in const <int>[2, 4, 6]) {
      expect(
        thirtyFirst.occurrencesBetween(
          DateTime.utc(2026, month),
          DateTime.utc(2026, month + 1, 0),
        ),
        isEmpty,
        reason: "month $month",
      );
    }
    expect(seriesEndDay(thirtyFirst), dayOf(2026, 8, 31));
    final leapDay = nineOClock(
      newYork,
      DateTime(2024, 2, 29),
      CalendarYearlyRecurrence(month: 2, day: 29),
      ending: CalendarRecurrenceEnd.afterCount(2),
    );
    expect(
      leapDay.occurrencesBetween(
        DateTime.utc(2025),
        DateTime.utc(2027, 12, 31),
      ),
      isEmpty,
    );
    expect(seriesEndDay(leapDay), dayOf(2028, 2, 29));
  });

  test("OC3 a count counts the cancelled dates, so a cancellation never "
      "extends a series", () {
    final series = nineOClock(
      newYork,
      DateTime(2026, 1, 31),
      CalendarMonthlyRecurrence(day: 31),
      ending: CalendarRecurrenceEnd.afterCount(5),
      cancelled: <DateTime>[DateTime(2026, 5, 31)],
    );
    expect(seriesEndDay(series), dayOf(2026, 8, 31));
    expect(startDatesOf(series), [
      "2026-01-31",
      "2026-03-31",
      "2026-07-31",
      "2026-08-31",
    ]);
  });

  test("OC4 the constructors throw an ArgumentError naming each value they "
      "refuse", () {
    Matcher naming(String name) {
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

    CalendarSeries<String> timed({
      DateTime? start,
      DateTime? end,
      bool isAllDay = false,
    }) {
      return CalendarSeries<String>(
        start: start ?? DateTime(2026, 12, 7, 9),
        end: end ?? DateTime(2026, 12, 7, 10),
        isAllDay: isAllDay,
        rule: CalendarDailyRecurrence(),
        title: "Standup",
        color: blue,
        payload: "daily",
      );
    }

    expect(() {
      timed(start: DateTime.utc(2026, 12, 7, 9));
    }, naming("start"));
    expect(() {
      timed(end: DateTime(2026, 12, 7, 9));
    }, naming("end"));
    expect(() {
      timed(start: DateTime(2026, 12, 7, 9, 0, 30));
    }, naming("start"));
    expect(() {
      timed(start: DateTime(2026, 12, 7, 9), isAllDay: true);
    }, naming("start"));
    CalendarSeries<String> wall({
      int startMinute = 540,
      int wallLengthMinutes = 60,
      bool isAllDay = false,
      CalendarRecurrenceRule? rule,
      CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
      Iterable<DateTime> cancelled = const <DateTime>[],
      Map<DateTime, CalendarOccurrenceChange<String>> changes =
          const <DateTime, Never>{},
      String? id = "standup",
    }) {
      return CalendarSeries<String>.wall(
        id: id,
        firstDate: DateTime(2026, 12, 7),
        startMinute: startMinute,
        wallLengthMinutes: wallLengthMinutes,
        isAllDay: isAllDay,
        rule:
            rule ??
            CalendarWeeklyRecurrence(
              weekdays: CalendarWeekdaySet.of(const <int>[0]),
            ),
        ending: ending,
        title: "Standup",
        color: blue,
        payload: "daily",
        cancelled: cancelled,
        changes: changes,
      );
    }

    expect(() {
      wall(startMinute: -1);
    }, naming("startMinute"));
    expect(() {
      wall(startMinute: 1440);
    }, naming("startMinute"));
    expect(() {
      wall(startMinute: 60, wallLengthMinutes: 1440, isAllDay: true);
    }, naming("startMinute"));
    expect(() {
      wall(wallLengthMinutes: 0);
    }, naming("wallLengthMinutes"));
    expect(() {
      wall(startMinute: 0, wallLengthMinutes: 1500, isAllDay: true);
    }, naming("wallLengthMinutes"));
    // The weekly Tuesday rule does not make Monday the 7th.
    expect(() {
      wall(
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1]),
        ),
      );
    }, naming("rule"));
    expect(() {
      wall(ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 6)));
    }, naming("ending"));
    expect(() {
      wall(cancelled: <DateTime>[DateTime(2026, 12, 8)]);
    }, naming("cancelled"));
    // A cancellation past the ending is a date the series does not make.
    expect(() {
      wall(
        ending: CalendarRecurrenceEnd.afterCount(2),
        cancelled: <DateTime>[DateTime(2026, 12, 21)],
      );
    }, naming("cancelled"));
    final retitled = CalendarOccurrenceChange<String>(title: "Retro");
    expect(() {
      wall(
        changes: <DateTime, CalendarOccurrenceChange<String>>{
          DateTime(2026, 12, 9): retitled,
        },
      );
    }, naming("changes"));
    expect(() {
      wall(
        cancelled: <DateTime>[DateTime(2026, 12, 14)],
        changes: <DateTime, CalendarOccurrenceChange<String>>{
          DateTime(2026, 12, 14): retitled,
        },
      );
    }, naming("changes"));
    expect(() {
      wall(id: "");
    }, naming("id"));
    // The first value refused is named: a bad start minute before a bad id.
    expect(() {
      wall(startMinute: -1, id: "");
    }, naming("startMinute"));
    // A change holds a field, and times an entry takes.
    expect(() {
      CalendarOccurrenceChange<String>();
    }, naming("times"));
    expect(() {
      CalendarOccurrenceChange<String>(
        times: (
          start: DateTime(2026, 12, 14, 10),
          end: DateTime(2026, 12, 14, 9),
          isAllDay: false,
        ),
      );
    }, naming("times"));
    expect(() {
      CalendarOccurrenceChange<String>(
        times: (
          start: DateTime(2026, 12, 14, 10),
          end: DateTime(2026, 12, 15),
          isAllDay: true,
        ),
      );
    }, naming("times"));
  });

  test("OC5 each occurrence carries its key and id; own times and an own "
      "title apply, a cancelled date is absent, and a series with no id "
      "answers no entry", () {
    final monday = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0]),
    );
    final movedStart = tz.TZDateTime(newYork, 2026, 12, 21, 11);
    final series = nineOClock(
      newYork,
      DateTime(2026, 12, 7),
      monday,
      cancelled: <DateTime>[DateTime(2027, 1, 4)],
      changes: <DateTime, CalendarOccurrenceChange<String>>{
        DateTime(2026, 12, 21): CalendarOccurrenceChange<String>(
          times: (
            start: movedStart,
            end: movedStart.add(const Duration(hours: 1)),
            isAllDay: false,
          ),
        ),
        DateTime(2026, 12, 28): CalendarOccurrenceChange<String>(
          title: "Retro",
        ),
      },
    );
    final entries = series.occurrencesBetween(
      DateTime.utc(2026, 12, 7),
      DateTime.utc(2027, 1, 11),
    );
    expect(
      <(String?, String, int, String)>[
        for (final entry in entries)
          (
            entry.id,
            CalendarDates.isoDate(entry.occurrenceKey!.date),
            entry.start.hour,
            entry.title,
          ),
      ],
      <(String?, String, int, String)>[
        ("standup@2026-12-07", "2026-12-07", 9, "Standup"),
        ("standup@2026-12-14", "2026-12-14", 9, "Standup"),
        ("standup@2026-12-21", "2026-12-21", 11, "Standup"),
        ("standup@2026-12-28", "2026-12-28", 9, "Retro"),
        ("standup@2027-01-11", "2027-01-11", 9, "Standup"),
      ],
    );
    for (final entry in entries) {
      expect(entry.occurrenceKey!.seriesId, "standup");
      expect(entry.occurrenceKey!.entryId, entry.id);
      expect(entry.start, isA<tz.TZDateTime>());
      expect((entry.start as tz.TZDateTime).location, newYork);
    }
    expect(
      entries[2].start.isAtSameMomentAs(movedStart),
      isTrue,
      reason: "the own start is the instant agreed",
    );
    expect(series.occurrenceOn(DateTime(2027, 1, 4)), isNull);
    expect(series.occurrenceOn(DateTime(2026, 12, 28))!.title, "Retro");
    expect(series.occurrenceOn(DateTime(2026, 12, 29)), isNull);
    final draft = nineOClock(newYork, DateTime(2026, 12, 7), monday, id: null);
    expect(
      draft.occurrencesBetween(DateTime.utc(2026, 12), DateTime.utc(2027)),
      isEmpty,
    );
    expect(draft.occurrenceOn(DateTime(2026, 12, 7)), isNull);
  });

  test("OC6 an expansion takes the dates in its range, not every date since "
      "the series' first, and an occurrence's read its one date", () {
    final daily = nineOClock(
      newYork,
      DateTime(2016, 3, 7),
      CalendarDailyRecurrence(),
    );
    final mondayWednesday = nineOClock(
      newYork,
      DateTime(2016, 3, 7),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
      ),
    );
    for (final (series, dates) in <(CalendarSeries<String>, int)>[
      (daily, 7),
      (mondayWednesday, 2),
    ]) {
      final before = debugOccurrenceBuildCount;
      final entries = series.occurrencesBetween(
        DateTime.utc(2026, 3, 2),
        DateTime.utc(2026, 3, 8),
      );
      expect(
        debugOccurrenceBuildCount - before,
        dates,
        reason: series.rule.toString(),
      );
      // Setup sanity: each date taken built its entry.
      expect(entries, hasLength(dates));
    }
    final before = debugOccurrenceBuildCount;
    expect(daily.occurrenceOn(DateTime(2026, 3, 4)), isNotNull);
    expect(debugOccurrenceBuildCount - before, 1);
  });

  test("OC7 the wall constructor and the times constructor give equal "
      "series, and an all-day length off whole days throws", () {
    final monday = CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0]),
    );
    final fromTimes = CalendarSeries<String>(
      id: "standup",
      start: tz.TZDateTime(newYork, 2026, 12, 7, 9),
      end: tz.TZDateTime(newYork, 2026, 12, 7, 10),
      rule: monday,
      zone: newYork,
      title: "Standup",
      color: blue,
      payload: "daily",
      resources: <CalendarResource>{deskA},
    );
    final fromWall = CalendarSeries<String>.wall(
      id: "standup",
      firstDate: DateTime(2026, 12, 7),
      startMinute: 9 * 60,
      wallLengthMinutes: 60,
      rule: monday,
      zone: newYork,
      title: "Standup",
      color: blue,
      payload: "daily",
      resources: <CalendarResource>{deskA},
    );
    expect(fromTimes, fromWall);
    expect(fromTimes.hashCode, fromWall.hashCode);
    expect(fromTimes.copyWith(title: "Retro"), isNot(fromWall));
    // A time read on the series' zone: 15:00 in Lisbon is 09:00 in New
    // York.
    final lisbon = tz.getLocation("Europe/Lisbon");
    expect(
      CalendarSeries<String>(
        id: "standup",
        start: tz.TZDateTime(lisbon, 2026, 12, 7, 14),
        end: tz.TZDateTime(lisbon, 2026, 12, 7, 15),
        rule: monday,
        zone: newYork,
        title: "Standup",
        color: blue,
        payload: "daily",
        resources: <CalendarResource>{deskA},
      ),
      fromWall,
    );
    final allDay = CalendarSeries<String>(
      id: "trip",
      start: DateTime(2026, 12, 7),
      end: DateTime(2026, 12, 9),
      isAllDay: true,
      rule: monday,
      title: "Trip",
      color: blue,
      payload: "away",
    );
    expect(allDay.wallLengthMinutes, 2 * CalendarDates.minutesPerDay);
    expect(allDay.startMinute, 0);
    expect(
      allDay,
      CalendarSeries<String>.wall(
        id: "trip",
        firstDate: DateTime(2026, 12, 7),
        wallLengthMinutes: 2 * CalendarDates.minutesPerDay,
        isAllDay: true,
        rule: monday,
        title: "Trip",
        color: blue,
        payload: "away",
      ),
    );
    expect(
      () {
        CalendarSeries<String>.wall(
          firstDate: DateTime(2026, 12, 7),
          wallLengthMinutes: 60,
          isAllDay: true,
          rule: monday,
          title: "Trip",
          color: blue,
          payload: "away",
        );
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "wallLengthMinutes",
        ),
      ),
    );
  });

  test("OC8 a series naming no zone repeats on the device's clock, each "
      "occurrence's times plain local times at 09:00 and 10:00", () {
    final series = nineOClock(
      null,
      DateTime(2026, 2, 25),
      CalendarDailyRecurrence(),
    );
    for (final (first, last) in <(DateTime, DateTime)>[
      (DateTime.utc(2026, 3, 1), DateTime.utc(2026, 3, 10)),
      (DateTime.utc(2026, 4, 1), DateTime.utc(2026, 4, 8)),
      (DateTime.utc(2026, 9, 3), DateTime.utc(2026, 9, 9)),
      (DateTime.utc(2026, 10, 29), DateTime.utc(2026, 11, 3)),
    ]) {
      final entries = series.occurrencesBetween(first, last);
      expect(entries, hasLength(CalendarDates.daysBetween(first, last) + 1));
      for (final entry in entries) {
        expect(entry.start, isNot(isA<tz.TZDateTime>()));
        expect(entry.start.isUtc, isFalse);
        expect((entry.start.hour, entry.start.minute), (9, 0));
        expect((entry.end.hour, entry.end.minute), (10, 0));
        expect(
          entry.start,
          DateTime(entry.start.year, entry.start.month, entry.start.day, 9),
        );
      }
    }
  });

  test("OC9 a host kind answering a day before the one asked makes an "
      "expansion and a count's walk throw a StateError naming it", () {
    final series = CalendarSeries<String>.wall(
      id: "standup",
      firstDate: DateTime(2026, 12, 7),
      startMinute: 540,
      wallLengthMinutes: 60,
      rule: const AnswersFirst(),
      title: "Standup",
      color: blue,
      payload: "daily",
    );
    final refusal = throwsA(
      isA<StateError>().having(
        (error) {
          return error.message;
        },
        "message",
        contains("AnswersFirst"),
      ),
    );
    expect(() {
      series.occurrencesBetween(DateTime.utc(2026, 12), DateTime.utc(2027));
    }, refusal);
    expect(() {
      CalendarSeries<String>.wall(
        id: "standup",
        firstDate: DateTime(2026, 12, 7),
        startMinute: 540,
        wallLengthMinutes: 60,
        rule: const AnswersFirst(),
        ending: CalendarRecurrenceEnd.afterCount(3),
        title: "Standup",
        color: blue,
        payload: "daily",
      );
    }, refusal);
  });

  test("OC10 no kind's firstDayFrom steps from the series' first date: for "
      "a series first on the earliest date a DateTime holds, ten thousand "
      "asks of each kind of days of 2026 answer within five seconds", () {
    // A rule counting its firstDayFrom calls sees the asks, not the steps
    // a kind takes inside one, so the asks are made where a kind stepping
    // from the first date would take some hundred thousand to a hundred
    // million steps each.
    final first = CalendarDates.dayNumber(DateTime.utc(-271821, 4, 20));
    expect(first, -100000000);
    final asked = dayOf(2026, 1, 1);
    final kinds = <CalendarRecurrenceRule>[
      CalendarDailyRecurrence(interval: 3),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[1, 4]),
        interval: 2,
      ),
      CalendarMonthlyRecurrence(day: 20),
      CalendarMonthlyWeekdayRecurrence(weekday: 2, ordinal: 3),
      CalendarYearlyRecurrence(month: 4, day: 20),
    ];
    final watch = Stopwatch()..start();
    for (final rule in kinds) {
      for (var offset = 0; offset < 10000; offset++) {
        final answer = rule.firstDayFrom(first, asked + offset);
        expect(answer, isNotNull, reason: "$rule");
        expect(answer, greaterThanOrEqualTo(asked + offset), reason: "$rule");
      }
    }
    // A kind that jumps to the asked day answers them in milliseconds; one
    // stepping from the first date takes minutes.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test("OK1 keys compare by series id and date, form an id the store reads "
      "back, and refuse an empty series id", () {
    final key = CalendarOccurrenceKey(
      seriesId: "standup",
      date: DateTime(2026, 12, 14, 15),
    );
    expect(
      key,
      CalendarOccurrenceKey(seriesId: "standup", date: DateTime(2026, 12, 14)),
    );
    expect(
      key.hashCode,
      CalendarOccurrenceKey(
        seriesId: "standup",
        date: DateTime(2026, 12, 14),
      ).hashCode,
    );
    expect(
      key,
      isNot(
        CalendarOccurrenceKey(
          seriesId: "standup",
          date: DateTime(2026, 12, 15),
        ),
      ),
    );
    expect(
      key,
      isNot(
        CalendarOccurrenceKey(seriesId: "retro", date: DateTime(2026, 12, 14)),
      ),
    );
    expect(key.date, DateTime(2026, 12, 14));
    expect(key.entryId, "standup@2026-12-14");
    expect(occurrenceKeyOfId("standup@2026-12-14"), key);
    expect(
      occurrenceKeyOfId("a@b@2026-12-14"),
      CalendarOccurrenceKey(seriesId: "a@b", date: DateTime(2026, 12, 14)),
    );
    expect(occurrenceKeyOfId("standup@2026-02-30"), isNull);
    expect(occurrenceKeyOfId("standup@26-12-14"), isNull);
    expect(occurrenceKeyOfId("@2026-12-14"), isNull);
    expect(occurrenceKeyOfId("standup"), isNull);
    expect(
      () {
        CalendarOccurrenceKey(seriesId: "", date: DateTime(2026, 12, 14));
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "seriesId",
        ),
      ),
    );
  });

  test("OK2 a zoned series keys each occurrence by its civil date with no "
      "device clock: Pacific/Apia's December 30, 2011, a date its clock "
      "skips whole, keys its occurrence on that date, whose id reads back, "
      "whatever the device's zone", () {
    final apia = tz.getLocation("Pacific/Apia");
    final series = CalendarSeries<String>(
      id: "daily",
      start: tz.TZDateTime(apia, 2011, 12, 28, 9),
      end: tz.TZDateTime(apia, 2011, 12, 28, 10),
      rule: CalendarDailyRecurrence(),
      zone: apia,
      title: "Daily",
      color: blue,
      payload: "daily",
    );
    final ids = <String>[
      for (final entry in series.occurrencesBetween(
        DateTime(2011, 12, 28),
        DateTime(2012, 1, 1),
      ))
        entry.id!,
    ];
    expect(ids, <String>[
      "daily@2011-12-28",
      "daily@2011-12-29",
      "daily@2011-12-30",
      "daily@2011-12-31",
      "daily@2012-01-01",
    ]);
    final skipped = occurrenceKeyOfId("daily@2011-12-30");
    expect(skipped?.entryId, "daily@2011-12-30");
    expect(skipped.toString(), "CalendarOccurrenceKey(daily, 2011-12-30)");
  });

  test("OK3 a key's id and its reading back hold on the first and last day "
      "of every month of years sampled from 0 to 9999, and a date that does "
      "not exist names no key", () {
    for (final year in <int>[0, 1, 1600, 1900, 1970, 2000, 2024, 9999]) {
      for (var month = 1; month <= 12; month++) {
        final last = DateTime.utc(year, month + 1, 0).day;
        for (final day in <int>[1, last]) {
          final text =
              "${year.toString().padLeft(4, "0")}-"
              "${month.toString().padLeft(2, "0")}-"
              "${day.toString().padLeft(2, "0")}";
          final key = occurrenceKeyOfId("s@$text");
          expect(key?.entryId, "s@$text", reason: text);
          expect(
            occurrenceKeyDay(key!),
            DateTime.utc(year, month, day).millisecondsSinceEpoch ~/
                Duration.millisecondsPerDay,
            reason: text,
          );
        }
      }
    }
    expect(occurrenceKeyOfId("s@2023-02-29"), isNull);
    expect(occurrenceKeyOfId("s@2024-02-29")?.entryId, "s@2024-02-29");
    expect(occurrenceKeyOfId("s@2024-13-01"), isNull);
    expect(occurrenceKeyOfId("s@2024-00-10"), isNull);
    expect(occurrenceKeyOfId("s@2024-04-31"), isNull);
    expect(occurrenceKeyOfId("s@2024-04-00"), isNull);
  });
}
