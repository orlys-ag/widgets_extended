/// The series source contract: the write a series source is sent and
/// answers, [CalendarZonedSeriesSourceWrite], the two series change kinds,
/// [CalendarSeriesPut] and [CalendarSeriesRemoved], and the interface
/// [CalendarZonedSeriesSource], which extends no data source.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';

/// A class implementing the series source alone.
final class SeriesOnly implements CalendarZonedSeriesSource<String> {
  @override
  Future<List<CalendarSeries<String>>> readSeries(CalendarZonedRead read) {
    throw UnimplementedError("The contract's tests read nothing.");
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    throw UnimplementedError("The contract's tests write nothing.");
  }

  @override
  int? get rollingHorizonDays {
    return 14;
  }
}

/// A matcher of an [ArgumentError] naming [name].
Matcher throwsArgumentNaming(String name) {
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

/// A weekly series on Mondays 09:00 to 10:00 New York from 2026-12-07,
/// under [id].
CalendarSeries<String> weekly(String? id, {String title = "Standup"}) {
  final newYork = tz.getLocation("America/New_York");
  return CalendarSeries<String>(
    id: id,
    start: tz.TZDateTime(newYork, 2026, 12, 7, 9),
    end: tz.TZDateTime(newYork, 2026, 12, 7, 10),
    rule: CalendarWeeklyRecurrence(
      weekdays: CalendarWeekdaySet.of(const <int>[0]),
    ),
    zone: newYork,
    title: title,
    color: const Color(0xFF2196F3),
    payload: title,
  );
}

void main() {
  setUpAll(ensureZones);

  test("SRC1 a series source write holds its three lists in order, each "
      "unmodifiable and empty by default, and refuses a removed series with "
      "no id", () {
    final empty = CalendarZonedSeriesSourceWrite<String>();
    expect(empty.series, isEmpty);
    expect(empty.removed, isEmpty);
    expect(empty.detached, isEmpty);

    final newYork = tz.getLocation("America/New_York");
    final first = weekly("standup");
    final second = weekly(null, title: "Retro");
    final gone = weekly("old", title: "Old");
    final entry = CalendarEntry<String>(
      start: tz.TZDateTime(newYork, 2026, 12, 14, 15),
      end: tz.TZDateTime(newYork, 2026, 12, 14, 16),
      title: "Detached",
      color: const Color(0xFF4CAF50),
      payload: "Detached",
    );
    final given = <CalendarSeries<String>>[first, second];
    final write = CalendarZonedSeriesSourceWrite<String>(
      series: given,
      removed: <CalendarSeries<String>>[gone],
      detached: <CalendarEntry<String>>[entry],
    );
    expect(write.series, <CalendarSeries<String>>[first, second]);
    expect(write.removed, <CalendarSeries<String>>[gone]);
    expect(write.detached, <CalendarEntry<String>>[entry]);
    // A copy: a change of the list given leaves the write as it was.
    given.add(gone);
    expect(write.series, hasLength(2));
    expect(() {
      write.series.add(gone);
    }, throwsUnsupportedError);
    expect(() {
      write.removed.add(gone);
    }, throwsUnsupportedError);
    expect(() {
      write.detached.add(entry);
    }, throwsUnsupportedError);
    expect(() {
      empty.series.add(gone);
    }, throwsUnsupportedError);

    expect(() {
      CalendarZonedSeriesSourceWrite<String>(
        removed: <CalendarSeries<String>>[gone, weekly(null)],
      );
    }, throwsArgumentNaming("removed"));
    // A series it adds may have no id.
    expect(
      CalendarZonedSeriesSourceWrite<String>(
        series: <CalendarSeries<String>>[weekly(null)],
      ).series.single.id,
      isNull,
    );
  });

  test("SRC2 a series put refuses a series with no id and holds one with an "
      "id; a series removal holds its id and is const", () {
    expect(() {
      CalendarSeriesPut<String>(weekly(null));
    }, throwsArgumentNaming("series"));
    final series = weekly("standup");
    final put = CalendarSeriesPut<String>(series);
    expect(put.series, same(series));
    expect(put, isA<CalendarSourceChange<String>>());

    const removed = CalendarSeriesRemoved<String>("standup");
    expect(removed.id, "standup");
    expect(removed, isA<CalendarSourceChange<String>>());
    expect(identical(removed, const CalendarSeriesRemoved<String>("standup")),
        isTrue);
  });

  test("SRC3 a class implementing the series source alone compiles with its "
      "three members and is no zoned data source", () {
    final Object source = SeriesOnly();
    expect(source, isA<CalendarZonedSeriesSource<String>>());
    expect(source, isNot(isA<CalendarZonedDataSource<String>>()));
    expect(source, isNot(isA<CalendarDataSource<String>>()));
    expect((source as SeriesOnly).rollingHorizonDays, 14);
  });
}
