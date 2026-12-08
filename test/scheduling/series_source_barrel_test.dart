/// The series source through the package barrel alone: a host that imports
/// nothing of the package but `package:widgets_extended/widgets_extended.dart`
/// declares a zoned source that stores series, gives it to a zoned caching
/// store, which answers the series' occurrences as entries, and names each
/// type of the series source contract.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

/// A host's zoned source that stores series: no entry, and the series it
/// holds, each answered within the call.
final class HostSeriesSource
    implements CalendarZonedDataSource<String>, CalendarZonedSeriesSource<String> {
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
}
