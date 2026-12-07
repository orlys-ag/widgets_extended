/// The recurrence names through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` builds a series of each
/// rule kind, gives them to an in-memory store, reads an occurrence of
/// each, and names each recurrence, series and series write type the
/// scheduling barrel shows; and the README's series sample, which runs
/// here as it reads there.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/recurrence_barrel_test.dart";

const Color blue = Color(0xFF2050A0);

/// The README's kind of resource: a stylist.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A host's rule: every third day from a series' first.
final class EveryThirdDay extends CalendarRecurrenceRule {
  const EveryThirdDay();

  @override
  int? firstDayFrom(int first, int day) {
    return first + (day - first + 2) ~/ 3 * 3;
  }
}

/// The README's text, with LF line ends: a checkout may hold it with CRLF.
String readmeText() {
  return File("README.md").readAsStringSync().replaceAll("\r\n", "\n");
}

/// The text of this file between the last [startMark] and the last
/// [endMark], each line less [indent] spaces, trimmed: the statements below
/// the marks' own constants.
String sampleOf(String startMark, String endMark, {required int indent}) {
  final own = File(thisFile).readAsStringSync().replaceAll("\r\n", "\n");
  final from = own.lastIndexOf(startMark) + startMark.length;
  final to = own.lastIndexOf(endMark);
  final pad = " " * indent;
  return own
      .substring(from, to)
      .split("\n")
      .map((line) {
        return line.startsWith(pad) ? line.substring(indent) : line;
      })
      .join("\n")
      .trim();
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
      CalendarOccurrenceDelete,
      CalendarOccurrenceCheck,
      CalendarSeriesWrite,
      CalendarSeriesRefusedException,
      CalendarSeriesChanged,
    ];
    expect(names.toSet(), hasLength(18));
  });

  test("RS11 the README's series sample runs and is verbatim: a weekly "
      "series on a store on New York's clock answers its occurrences as "
      "entries, a move of one moves it alone, and a this-and-following "
      "edit splits the series at the edited occurrence", () async {
    const sampleStart = "// README series sample:";
    const sampleEnd = "// End of the README series sample.";
    final statements = sampleOf(sampleStart, sampleEnd, indent: 4);
    // Setup sanity: the sample is the code its marks hold.
    expect(statements, startsWith("const ana"));
    expect(statements, endsWith("at 10:00 from January 4."));
    expect(
      readmeText(),
      contains(statements),
      reason: "The README holds the series sample.",
    );

    // README series sample:
    const ana = Stylist("ana");
    final eastern = tz.getLocation("America/New_York");
    final store = MemoryCalendarStore<String>(
      zone: eastern,
      series: <CalendarSeries<String>>[
        CalendarSeries<String>(
          id: "trim",
          start: tz.TZDateTime(eastern, 2026, 12, 7, 9),
          end: tz.TZDateTime(eastern, 2026, 12, 7, 10),
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0]),
          ),
          ending: CalendarRecurrenceEnd.afterCount(10),
          title: "Trim",
          color: const Color(0xFF3366CC),
          payload: "salon",
          resources: <CalendarResource>{ana},
        ),
      ],
    );
    final second = store.storedEntry("trim@2026-12-14")!;
    await store.requestMove(
      second.copyWith(
        start: tz.TZDateTime(eastern, 2026, 12, 14, 11),
        end: tz.TZDateTime(eastern, 2026, 12, 14, 12),
      ),
    );
    final fifth = store.storedEntry("trim@2027-01-04")!;
    final write = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: fifth.copyWith(
          start: tz.TZDateTime(eastern, 2027, 1, 4, 10),
          end: tz.TZDateTime(eastern, 2027, 1, 4, 11),
        ),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: const NoResourceOverlapsPolicy<String, Stylist>(),
          hours: store.hours,
          slotMinutes: 15,
        ),
        now: CalendarNow(
          time: tz.TZDateTime(eastern, 2026, 12, 6, 12),
          today: tz.TZDateTime(eastern, 2026, 12, 6),
        ),
      ),
    );
    // December 14's trim alone is at 11:00, its id still "trim@2026-12-14".
    // write.series: "trim", now ending on January 3, and "series-1", its
    // last six trims, at 10:00 from January 4.
    // End of the README series sample.

    addTearDown(store.dispose);
    final moved = store.storedEntry("trim@2026-12-14");
    expect(moved?.start, tz.TZDateTime(eastern, 2026, 12, 14, 11));
    expect(
      moved?.occurrenceKey,
      CalendarOccurrenceKey(seriesId: "trim", date: DateTime(2026, 12, 14)),
    );
    expect(
      store.storedEntry("trim@2026-12-28")?.start,
      tz.TZDateTime(eastern, 2026, 12, 28, 9),
    );
    expect(store.storedEntry("trim@2027-01-04"), isNull);
    expect(
      <(String?, CalendarRecurrenceEnd)>[
        for (final one in write.series) (one.id, one.ending),
      ],
      <(String?, CalendarRecurrenceEnd)>[
        ("trim", CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 3))),
        ("series-1", CalendarRecurrenceEnd.afterCount(6)),
      ],
    );
    expect(
      <DateTime>[
        for (final entry in store.entriesBetween(
          tz.TZDateTime(eastern, 2027, 1, 1),
          tz.TZDateTime(eastern, 2027, 3, 1),
        ))
          entry.entry.start,
      ],
      <DateTime>[
        for (final (month, day) in <(int, int)>[
          (1, 4),
          (1, 11),
          (1, 18),
          (1, 25),
          (2, 1),
          (2, 8),
        ])
          tz.TZDateTime(eastern, 2027, month, day, 10),
      ],
    );
  });
}
