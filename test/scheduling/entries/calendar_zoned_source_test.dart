/// The zoned data-source contract: the read a zoned source is asked,
/// [CalendarZonedRead], the two zoned change kinds,
/// [CalendarZonedDaysChanged] and [CalendarZonedAvailabilityDaysChanged],
/// and the two zoned interfaces, which extend neither device-clock one.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';

/// A class implementing both zoned interfaces and nothing else.
final class BothZoned
    implements
        CalendarZonedDataSource<String>,
        CalendarZonedAvailabilitySource {
  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    throw UnimplementedError("The contract's tests read nothing.");
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
    throw UnimplementedError("The contract's tests read nothing.");
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError("The contract's tests write nothing.");
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError("The contract's tests write nothing.");
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError("The contract's tests write nothing.");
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

void main() {
  setUpAll(ensureZones);

  test("ZE1 a zoned read holds the day starts of its first and last dates "
      "and of the date after, across a 23-hour day, and compares by zone and "
      "days", () {
    final newYork = tz.getLocation("America/New_York");
    final read = CalendarZonedRead(
      zone: newYork,
      first: tz.TZDateTime(newYork, 2026, 3, 7, 12),
      last: tz.TZDateTime(newYork, 2026, 3, 9, 12),
    );
    expect(read.zone, newYork);
    expect(read.first, tz.TZDateTime(newYork, 2026, 3, 7));
    expect(read.last, tz.TZDateTime(newYork, 2026, 3, 9));
    expect(read.end, tz.TZDateTime(newYork, 2026, 3, 10));
    // New York's 2026-03-08 has 23 hours.
    expect(read.end.difference(read.first), const Duration(hours: 71));

    final same = CalendarZonedRead(
      zone: newYork,
      first: tz.TZDateTime(newYork, 2026, 3, 7, 1),
      last: tz.TZDateTime(newYork, 2026, 3, 9, 23),
    );
    expect(same, read);
    expect(same.hashCode, read.hashCode);
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final elsewhere = CalendarZonedRead(
      zone: losAngeles,
      first: tz.TZDateTime(losAngeles, 2026, 3, 7, 12),
      last: tz.TZDateTime(losAngeles, 2026, 3, 9, 12),
    );
    expect(elsewhere, isNot(read));
    expect(elsewhere.hashCode, isNot(read.hashCode));
  });

  test("ZE2 a zoned read refuses a day that is not a TZDateTime of its zone, "
      "naming first and then last, and a last day before the first", () {
    final newYork = tz.getLocation("America/New_York");
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final day = tz.TZDateTime(newYork, 2026, 3, 9);
    expect(() {
      CalendarZonedRead(zone: newYork, first: DateTime(2026, 3, 9), last: day);
    }, throwsArgumentNaming("first"));
    expect(() {
      CalendarZonedRead(
        zone: newYork,
        first: tz.TZDateTime(losAngeles, 2026, 3, 9),
        last: day,
      );
    }, throwsArgumentNaming("first"));
    expect(() {
      CalendarZonedRead(zone: newYork, first: day, last: DateTime(2026, 3, 9));
    }, throwsArgumentNaming("last"));
    expect(() {
      CalendarZonedRead(
        zone: newYork,
        first: day,
        last: tz.TZDateTime(losAngeles, 2026, 3, 9),
      );
    }, throwsArgumentNaming("last"));
    expect(() {
      CalendarZonedRead(
        zone: newYork,
        first: day,
        last: tz.TZDateTime(newYork, 2026, 3, 8, 23),
      );
    }, throwsArgumentNaming("last"));
  });

  test("ZE3 each zoned change kind refuses a last date before the first, "
      "takes a last earlier on the first's date, and refuses a TZDateTime of "
      "another zone than its own", () {
    final newYork = tz.getLocation("America/New_York");
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final kinds =
        <
          String,
          CalendarSourceChange<String> Function(
            DateTime first,
            DateTime last,
            Location zone,
          )
        >{
          "days": (first, last, zone) {
            return CalendarZonedDaysChanged<String>(first, last, zone: zone);
          },
          "availability": (first, last, zone) {
            return CalendarZonedAvailabilityDaysChanged<String>(
              first,
              last,
              zone: zone,
            );
          },
        };
    for (final MapEntry(key: name, value: changeOf) in kinds.entries) {
      expect(
        () {
          changeOf(
            tz.TZDateTime(newYork, 2026, 3, 10),
            tz.TZDateTime(newYork, 2026, 3, 9, 23),
            newYork,
          );
        },
        throwsArgumentNaming("last"),
        reason: name,
      );
      expect(
        () {
          changeOf(DateTime(2026, 3, 10), DateTime(2026, 3, 9), newYork);
        },
        throwsArgumentNaming("last"),
        reason: name,
      );
      final change = changeOf(
        tz.TZDateTime(newYork, 2026, 3, 10, 12),
        tz.TZDateTime(newYork, 2026, 3, 10, 1),
        newYork,
      );
      expect(change, isA<CalendarSourceChange<String>>(), reason: name);
      expect(
        () {
          changeOf(
            tz.TZDateTime(losAngeles, 2026, 3, 10),
            tz.TZDateTime(newYork, 2026, 3, 10),
            newYork,
          );
        },
        throwsArgumentNaming("first"),
        reason: name,
      );
      expect(
        () {
          changeOf(
            tz.TZDateTime(newYork, 2026, 3, 10),
            tz.TZDateTime(losAngeles, 2026, 3, 10),
            newYork,
          );
        },
        throwsArgumentNaming("last"),
        reason: name,
      );
    }
  });

  test("ZE4 a class implementing both zoned interfaces is neither a data "
      "source nor an availability source of the device's clock", () {
    final Object source = BothZoned();
    expect(source, isNot(isA<CalendarDataSource<String>>()));
    expect(source, isNot(isA<CalendarAvailabilitySource>()));
  });
}
