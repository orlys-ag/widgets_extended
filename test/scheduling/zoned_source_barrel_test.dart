/// The zoned data source through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a source of
/// both zoned interfaces, gives it to a zoned caching store, and names each
/// type of the zoned contract.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/zoned_source_barrel_test.dart";

/// A host's kind of resource: a stylist.
final class HostStylist extends CalendarResource {
  const HostStylist(super.id);
}

/// The host's stylist A.
const HostStylist hostA = HostStylist("a");

/// A host's zoned source that answers availability too: no entry, and A's
/// hours, both within the call.
final class HostZonedSource
    implements
        CalendarZonedDataSource<String>,
        CalendarZonedAvailabilitySource {
  HostZonedSource(this.hoursOfA);

  final CalendarAvailability hoursOfA;

  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    return SynchronousFuture<List<CalendarEntry<String>>>(
      <CalendarEntry<String>>[],
    );
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
    return SynchronousFuture<CalendarSourceAvailability>(
      CalendarSourceAvailability(
        resources: <CalendarResource, CalendarAvailability>{hostA: hoursOfA},
      ),
    );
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
  test("ZB1 a file that imports of this package only its barrel declares a "
      "source of both zoned interfaces, gives it to a zoned caching store, "
      "visits the hours it answers, and names each type of the zoned "
      "contract", () {
    final directives = <String>[
      for (final match in RegExp(
        r"^(?:import|export)\s+'([^']+)'",
        multiLine: true,
      ).allMatches(File(thisFile).readAsStringSync()))
        match.group(1)!,
    ];
    expect(
      <String>[
        for (final uri in directives)
          if (uri.startsWith("package:widgets_extended/")) uri,
      ],
      <String>["package:widgets_extended/widgets_extended.dart"],
    );

    // Each reference compiles only where the package barrel shows its name.
    final types = <Type>[
      CalendarZonedDataSource<String>,
      CalendarZonedAvailabilitySource,
      CalendarZonedRead,
      CalendarZonedDaysChanged<String>,
      CalendarZonedAvailabilityDaysChanged<String>,
    ];
    expect(types.toSet(), hasLength(5));

    tz.initializeTimeZones();
    final newYork = tz.getLocation("America/New_York");
    final hoursOfA = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
      ),
    );
    final store = CachingCalendarStore<String>.zoned(
      dataSource: HostZonedSource(hoursOfA),
      zone: newYork,
    );
    addTearDown(store.dispose);
    store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    final visited = <CalendarSourceAvailability?>[];
    store.visitAvailability(
      tz.TZDateTime(newYork, 2026, 3, 9),
      tz.TZDateTime(newYork, 2026, 3, 10),
      (availability, from, to) {
        visited.add(availability);
        return false;
      },
    );
    expect(visited, hasLength(1));
    expect(visited.single?.resources[hostA], hoursOfA);
  });
}
