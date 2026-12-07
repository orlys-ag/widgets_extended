/// The recurrence names through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` builds a series of each
/// rule kind, gives them to an in-memory store, reads an occurrence of
/// each, and names each recurrence, series and series write type the
/// scheduling barrel shows.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

const Color blue = Color(0xFF2050A0);

/// A host's rule: every third day from a series' first.
final class EveryThirdDay extends CalendarRecurrenceRule {
  const EveryThirdDay();

  @override
  int? firstDayFrom(int first, int day) {
    return first + (day - first + 2) ~/ 3 * 3;
  }
}

void main() {
  setUpAll(tz.initializeTimeZones);

  test("RB1 a host builds a series of each kind through the package barrel, "
      "reads an occurrence of each from an in-memory store, and names every "
      "recurrence, series and series write type", () async {
    final newYork = tz.getLocation("America/New_York");
    final rules = <String, (DateTime, CalendarRecurrenceRule)>{
      "daily": (DateTime(2027, 1, 4), CalendarDailyRecurrence(interval: 2)),
      "weekly": (
        DateTime(2027, 1, 4),
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
        ),
      ),
      "monthly": (DateTime(2027, 1, 31), CalendarMonthlyRecurrence(day: 31)),
      "nth": (
        DateTime(2027, 1, 29),
        CalendarMonthlyWeekdayRecurrence(weekday: 4, ordinal: -1),
      ),
      "yearly": (
        DateTime(2028, 2, 29),
        CalendarYearlyRecurrence(month: 2, day: 29),
      ),
      "host": (DateTime(2027, 1, 4), const EveryThirdDay()),
    };
    final series = <CalendarSeries<String>>[
      for (final MapEntry(key: id, value: (first, rule)) in rules.entries)
        CalendarSeries<String>.wall(
          id: id,
          firstDate: first,
          startMinute: 9 * 60,
          wallLengthMinutes: 60,
          rule: rule,
          ending: CalendarRecurrenceEnd.afterCount(3),
          zone: newYork,
          title: id,
          color: blue,
          payload: id,
        ),
    ];
    final store = MemoryCalendarStore<String>(zone: newYork, series: series);
    final firsts = <String, String?>{
      for (final one in series)
        one.id!: store
            .storedEntry(
              CalendarOccurrenceKey(
                seriesId: one.id!,
                date: one.firstDate,
              ).entryId,
            )
            ?.occurrenceKey
            ?.entryId,
    };
    expect(firsts, <String, String?>{
      "daily": "daily@2027-01-04",
      "weekly": "weekly@2027-01-04",
      "monthly": "monthly@2027-01-31",
      "nth": "nth@2027-01-29",
      "yearly": "yearly@2028-02-29",
      "host": "host@2027-01-04",
    });
    expect(
      store.storedEntry("host@2027-01-07")?.start,
      tz.TZDateTime(newYork, 2027, 1, 7, 9),
    );
    expect(store.storedEntry("host@2027-01-13"), isNull);

    final rulesOfWrite = CalendarSeriesRules<String>(
      editRules: CalendarEditRules<String>(
        policy: const UnrestrictedEditPolicy<String>(),
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      ),
      now: CalendarNow(
        time: tz.TZDateTime(newYork, 2026, 12, 6, 12),
        today: DateTime(2026, 12, 6),
      ),
    );
    final CalendarSeriesWrite<String> write = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: store.storedEntry("daily@2027-01-06")!.copyWith(title: "Daily"),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      rulesOfWrite,
    );
    expect(
      <String?>[for (final one in write.series) one.id],
      <String?>["daily", "series-1"],
    );
    void reported(CalendarSeries<String>? old, CalendarSeries<String>? next) {}
    final CalendarSeriesChanged<String> report = reported;
    expect(report, isNotNull);
    expect(CalendarEditScope.values, <CalendarEditScope>[
      CalendarEditScope.thisOccurrence,
      CalendarEditScope.thisAndFollowing,
      CalendarEditScope.all,
    ]);
    final scopes = <String>[
      for (final scope in CalendarEditScope.values)
        switch (scope) {
          CalendarEditScope.thisOccurrence => "this",
          CalendarEditScope.thisAndFollowing => "following",
          CalendarEditScope.all => "all",
        },
    ];
    expect(scopes, <String>["this", "following", "all"]);
    final names = <Type>[
      CalendarRecurrenceRule,
      CalendarDailyRecurrence,
      CalendarWeeklyRecurrence,
      CalendarMonthlyRecurrence,
      CalendarMonthlyWeekdayRecurrence,
      CalendarYearlyRecurrence,
      CalendarRecurrenceEnd,
      CalendarOccurrenceKey,
      CalendarOccurrenceChange,
      CalendarSeries,
      CalendarEditScope,
      CalendarSeriesRules,
      CalendarOccurrenceEdit,
      CalendarOccurrenceCheck,
      CalendarSeriesWrite,
      CalendarSeriesRefusedException,
      CalendarSeriesChanged,
    ];
    expect(names.toSet(), hasLength(17));
  });
}
