/// The calendar loads the zone database its settings sheet lists zones from
/// where its host has loaded none, and keeps the database and the local
/// zone of a host that has loaded its own.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_latest;
import 'package:timezone/data/latest_all.dart' as tz_all;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

import 'calendar_harness.dart';

/// Loads `latest.dart`'s database over `latest_all.dart`'s, sets the local
/// zone to America/Havana, as a host may, and returns the size of each
/// database.
({int all, int latest}) loadHostZones() {
  tz_all.initializeTimeZones();
  final all = tz.timeZoneDatabase.locations.length;
  tz_latest.initializeTimeZones();
  final latest = tz.timeZoneDatabase.locations.length;
  tz.setLocalLocation(tz.getLocation("America/Havana"));
  return (all: all, latest: latest);
}

void main() {
  testWidgets("ZD1 the calendar loads the zone database where none is "
      "loaded", (tester) async {
    tz.timeZoneDatabase.clear();
    expect(CalendarDates.loadedZones(), isEmpty);
    await pumpCalendar(tester);
    expect(CalendarDates.loadedZones(), isNotEmpty);
  });

  testWidgets("ZD2 the calendar keeps a zone database its host has "
      "loaded", (tester) async {
    final sizes = loadHostZones();
    // A load of the calendar's own database over the host's would change
    // the database's size.
    expect(sizes.latest, isNot(sizes.all));
    await pumpCalendar(tester);
    expect(tz.timeZoneDatabase.locations.length, sizes.latest);
  });

  testWidgets("ZD3 the calendar keeps the local zone its host has set", (
    tester,
  ) async {
    loadHostZones();
    await pumpCalendar(tester);
    expect(tz.local.name, "America/Havana");
  });
}
