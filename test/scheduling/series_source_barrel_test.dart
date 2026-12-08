/// The series source through the package barrel alone: a host that imports
/// nothing of the package but `package:widgets_extended/widgets_extended.dart`
/// declares a zoned source that stores series, gives it to a zoned caching
/// store, which answers the series' occurrences as entries, and names each
/// type of the series source contract; and the README's series source
/// samples, which run here as they read there.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/series_source_barrel_test.dart";

/// A host's zoned source that stores series: no entry, and the series it
/// holds, each answered within the call.
final class HostSeriesSource
    implements
        CalendarZonedDataSource<String>,
        CalendarZonedSeriesSource<String> {
  HostSeriesSource(this.held);

  final List<CalendarSeries<String>> held;

  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    return SynchronousFuture<List<CalendarEntry<String>>>(
      <CalendarEntry<String>>[],
    );
  }

  @override
  Future<List<CalendarSeries<String>>> readSeries(CalendarZonedRead read) {
    return SynchronousFuture<List<CalendarSeries<String>>>(held);
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    return SynchronousFuture<CalendarZonedSeriesSourceWrite<String>>(write);
  }

  @override
  int? get rollingHorizonDays {
    return null;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    return SynchronousFuture<CalendarEntry<String>>(
      draft.copyWith(id: "created"),
    );
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return SynchronousFuture<CalendarEntry<String>>(entry);
  }

  @override
  Future<void> delete(String id) {
    return SynchronousFuture<void>(null);
  }
}

// README series source host:
/// A data source over your studio's server, which keeps its bookings and
/// its series on the studio's clock, here in memory.
final class StudioSource
    implements
        CalendarZonedDataSource<String>,
        CalendarZonedSeriesSource<String> {
  StudioSource(Iterable<CalendarSeries<String>> series) {
    for (final one in series) {
      _series[one.id!] = one;
    }
  }

  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  final Map<String, CalendarSeries<String>> _series =
      <String, CalendarSeries<String>>{};
  int _lastId = 0;

  /// Each write of series it stored, as it answered it.
  final List<CalendarZonedSeriesSourceWrite<String>> written =
      <CalendarZonedSeriesSourceWrite<String>>[];

  String _nextId() {
    _lastId += 1;
    return "$_lastId";
  }

  /// A timed entry by its instants, and an all-day entry by its dates,
  /// which it keeps on every clock.
  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) async {
    final firstDay = CalendarDates.dayNumber(read.first);
    final lastDay = CalendarDates.dayNumber(read.last);
    return <CalendarEntry<String>>[
      for (final entry in _entries.values)
        if (entry.isAllDay
            ? CalendarDates.dayNumber(entry.start) <= lastDay &&
                  CalendarDates.dayNumber(entry.end) > firstDay
            : entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
          entry,
    ];
  }

  /// Every series it keeps: a source may answer series with no occurrence
  /// in the read.
  @override
  Future<List<CalendarSeries<String>>> readSeries(
    CalendarZonedRead read,
  ) async {
    return _series.values.toList();
  }

  /// Stores [write] whole, giving an id to each series it adds and to each
  /// entry it detaches, and answers what it stored.
  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) async {
    final stored = CalendarZonedSeriesSourceWrite<String>(
      series: <CalendarSeries<String>>[
        for (final series in write.series)
          series.id == null ? series.copyWith(id: _nextId()) : series,
      ],
      removed: write.removed,
      detached: <CalendarEntry<String>>[
        for (final entry in write.detached) entry.copyWith(id: _nextId()),
      ],
    );
    for (final series in stored.removed) {
      _series.remove(series.id);
    }
    for (final series in stored.series) {
      _series[series.id!] = series;
    }
    for (final entry in stored.detached) {
      _entries[entry.id!] = entry;
    }
    written.add(stored);
    return stored;
  }

  /// None: it books every occurrence when it stores a series.
  @override
  int? get rollingHorizonDays {
    return null;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    final entry = draft.copyWith(id: _nextId());
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) async {
    _entries[entry.id!] = entry;
    return entry;
  }

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }
}
// End of the README series source host.

/// The README's text, with LF line ends: a checkout may hold it with CRLF.
String readmeText() {
  return File("README.md").readAsStringSync().replaceAll("\r\n", "\n");
}

/// The text of this file between [startMark] and [endMark], each line less
/// [indent] spaces, trimmed: the first marks where [first], for a
/// top-level block above the marks' own constants, and otherwise the last,
/// for statements below them.
String sampleOf(
  String startMark,
  String endMark, {
  required bool first,
  required int indent,
}) {
  final own = File(thisFile).readAsStringSync().replaceAll("\r\n", "\n");
  final from =
      (first ? own.indexOf(startMark) : own.lastIndexOf(startMark)) +
      startMark.length;
  final to = first ? own.indexOf(endMark) : own.lastIndexOf(endMark);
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
  test("SSB1 a host's series source, through the barrel alone, gives a "
      "zoned store its series' occurrences as entries", () {
    tz.initializeTimeZones();
    final newYork = tz.getLocation("America/New_York");
    final standup = CalendarSeries<String>.wall(
      id: "standup",
      firstDate: DateTime(2026, 12, 7),
      startMinute: 9 * 60,
      wallLengthMinutes: 60,
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0]),
      ),
      zone: newYork,
      title: "Standup",
      color: const Color(0xFF3366CC),
      payload: "standup",
    );
    final store = CachingCalendarStore<String>.zoned(
      dataSource: HostSeriesSource(<CalendarSeries<String>>[standup]),
      zone: newYork,
    );
    addTearDown(store.dispose);
    store.show(DateTime(2026, 12, 7), DateTime(2026, 12, 13));
    final occurrence = store.storedEntry("standup@2026-12-07");
    expect(occurrence, isNotNull);
    expect(
      occurrence!.occurrenceKey,
      CalendarOccurrenceKey(seriesId: "standup", date: DateTime(2026, 12, 7)),
    );
    expect(
      occurrence.start.isAtSameMomentAs(tz.TZDateTime(newYork, 2026, 12, 7, 9)),
      isTrue,
    );
    expect(occurrence.title, "Standup");
    expect(store.storedSeries("standup"), standup);
    expect(store.allowsSeries, isTrue);

    final types = <Type>[
      CalendarZonedSeriesSource<String>,
      CalendarZonedSeriesSourceWrite<String>,
      CalendarSeriesPut<String>,
      CalendarSeriesRemoved<String>,
      CalendarOccurrenceMissingException,
    ];
    expect(types.toSet(), hasLength(5));
  });

  test("RS12 the README's series source samples run and are verbatim: a "
      "zoned caching store on New York's clock over a host's series source "
      "shows a week and moves one occurrence, which the host stores as one "
      "series write of that occurrence's own change", () async {
    const hostStart = "// README series source host:";
    const hostEnd = "// End of the README series source host.";
    const sampleStart = "// README series source sample:";
    const sampleEnd = "// End of the README series source sample.";
    final host = sampleOf(hostStart, hostEnd, first: true, indent: 0);
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: each sample is the code its marks hold.
    expect(host, startsWith("/// A data source over your studio's server"));
    expect(host, endsWith("_entries.remove(id);\n  }\n}"));
    expect(statements, startsWith("final studio"));
    expect(statements, endsWith("holding that change."));
    final readme = readmeText();
    expect(readme, contains(host), reason: "The README holds the host.");
    expect(
      readme,
      contains(statements),
      reason: "The README holds the statements.",
    );

    tz.initializeTimeZones();
    // README series source sample:
    final studio = tz.getLocation("America/New_York");
    final standup = CalendarSeries<String>(
      id: "standup",
      start: tz.TZDateTime(studio, 2026, 12, 7, 9),
      end: tz.TZDateTime(studio, 2026, 12, 7, 10),
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0]),
      ),
      zone: studio,
      title: "Standup",
      color: const Color(0xFF3366CC),
      payload: "studio",
    );
    final source = StudioSource(<CalendarSeries<String>>[standup]);
    final store = CachingCalendarStore<String>.zoned(
      dataSource: source,
      zone: studio,
    );
    store.show(DateTime(2026, 12, 7), DateTime(2026, 12, 13));
    final moved = await store.requestMove(
      standup
          .occurrenceOn(DateTime(2026, 12, 7))!
          .copyWith(
            start: tz.TZDateTime(studio, 2026, 12, 7, 11),
            end: tz.TZDateTime(studio, 2026, 12, 7, 12),
          ),
    );
    // moved: standup@2026-12-07 at 11:00 to 12:00 on New York's clock, the
    // occurrence's own time. source.written: one write, of the standup
    // series holding that change.
    // End of the README series source sample.

    addTearDown(store.dispose);
    final key = CalendarOccurrenceKey(
      seriesId: "standup",
      date: DateTime(2026, 12, 7),
    );
    // A TZDateTime equals only a TZDateTime of the same location and
    // instant.
    expect(moved.id, "standup@2026-12-07");
    expect(moved.occurrenceKey, key);
    expect(moved.start, tz.TZDateTime(studio, 2026, 12, 7, 11));
    expect(moved.end, tz.TZDateTime(studio, 2026, 12, 7, 12));
    expect(store.isPending("standup@2026-12-07"), isFalse);
    expect(
      store.storedEntry("standup@2026-12-07")?.start,
      tz.TZDateTime(studio, 2026, 12, 7, 11),
    );
    expect(source.written, hasLength(1));
    final write = source.written.single;
    expect(write.series, <CalendarSeries<String>>[
      standup.copyWith(
        changes: <DateTime, CalendarOccurrenceChange<String>>{
          DateTime(2026, 12, 7): CalendarOccurrenceChange<String>(
            times: (
              start: tz.TZDateTime(studio, 2026, 12, 7, 11),
              end: tz.TZDateTime(studio, 2026, 12, 7, 12),
              isAllDay: false,
            ),
          ),
        },
      ),
    ]);
    expect(write.removed, isEmpty);
    expect(write.detached, isEmpty);
  });
}
