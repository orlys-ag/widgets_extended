/// The availability source through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a data source
/// that also answers availability, gives it to a caching store, and names
/// each type of the availability source.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/availability_source_barrel_test.dart";

/// A host's kind of resource: a stylist.
final class HostStylist extends CalendarResource {
  const HostStylist(super.id);
}

/// The host's stylist A.
const HostStylist hostA = HostStylist("a");

/// A host's data source that answers availability too: no entry, and A
/// Monday to Friday 09:00 to 17:00, both within the call.
final class HostSource
    implements CalendarDataSource<String>, CalendarAvailabilitySource {
  HostSource(this.hoursOfA);

  final CalendarAvailability hoursOfA;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    return SynchronousFuture<List<CalendarEntry<String>>>(
      <CalendarEntry<String>>[],
    );
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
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
  test("AB2 a file that imports of this package only its barrel declares a "
      "source answering availability, gives it to a caching store and names "
      "each type of the availability source", () {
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
      CalendarAvailabilitySource,
      CalendarSourceAvailability,
      CalendarAvailabilityChanged<String>,
      CalendarAvailabilityDaysChanged<String>,
    ];
    expect(types.toSet(), hasLength(4));

    final hoursOfA = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
      ),
    );
    final store = CachingCalendarStore<String>(
      dataSource: HostSource(hoursOfA),
    );
    addTearDown(store.dispose);
    final monday = DateTime(2026, 4, 20);
    final tuesday = DateTime(2026, 4, 21);
    store.show(monday, DateTime(2026, 4, 26));
    final visited = <CalendarSourceAvailability?>[];
    store.visitAvailability(monday, tuesday, (availability, from, to) {
      visited.add(availability);
      return false;
    });
    expect(visited, hasLength(1));
    expect(visited.single?.resources[hostA], hoursOfA);
  });
}
