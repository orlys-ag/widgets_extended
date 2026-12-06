/// The zoned data source through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a source of
/// both zoned interfaces, gives it to a zoned caching store, and names each
/// type of the zoned contract; and the README's zoned source samples, which
/// run here as they read there.
library;

import 'dart:io';
import 'dart:ui' show Color;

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

// README zoned source host:
/// A data source over your site's server, which keeps its bookings on the
/// site's clock, here in memory.
final class SiteSource implements CalendarZonedDataSource<String> {
  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  int _lastId = 0;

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

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    _lastId += 1;
    final entry = draft.copyWith(id: "$_lastId");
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
// End of the README zoned source host.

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

  test("RS9 the README's zoned source samples run and are verbatim: a "
      "source on a site's clock takes a create through a zoned caching "
      "store on New York's clock and answers it on that clock, and answers "
      "an all-day entry by its dates to a store on another zone", () async {
    const hostStart = "// README zoned source host:";
    const hostEnd = "// End of the README zoned source host.";
    const sampleStart = "// README zoned source sample:";
    const sampleEnd = "// End of the README zoned source sample.";
    final host = sampleOf(hostStart, hostEnd, first: true, indent: 0);
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: each sample is the code its marks hold.
    expect(host, startsWith("/// A data source over your site's server"));
    expect(statements, startsWith("final site"));
    final readme = readmeText();
    expect(readme, contains(host), reason: "The README holds the host.");
    expect(
      readme,
      contains(statements),
      reason: "The README holds the statements.",
    );

    tz.initializeTimeZones();
    // README zoned source sample:
    final site = tz.getLocation("America/New_York");
    final store = CachingCalendarStore<String>.zoned(
      dataSource: SiteSource(),
      zone: site,
    );
    final opening = await store.create(
      CalendarEntry<String>(
        start: tz.TZDateTime(site, 2026, 3, 9, 9),
        end: tz.TZDateTime(site, 2026, 3, 9, 10),
        title: "Opening",
        color: const Color(0xFF3366CC),
        payload: "site",
      ),
    );
    // opening.start: 09:00 on New York's clock, as the source stored it,
    // whatever zone the device is in.
    // End of the README zoned source sample.

    addTearDown(store.dispose);
    // A TZDateTime equals only a TZDateTime of the same location and
    // instant.
    expect(opening.start, tz.TZDateTime(site, 2026, 3, 9, 9));

    // Pacific/Pago_Pago's clock runs 25 hours behind Pacific/Kiritimati's,
    // so Pago Pago's 2026-03-10 lies at Kiritimati's 2026-03-11 01:00 to
    // 2026-03-12 01:00, after every instant of Kiritimati's 2026-03-10.
    final pagoPago = tz.getLocation("Pacific/Pago_Pago");
    final kiritimati = tz.getLocation("Pacific/Kiritimati");
    final source = SiteSource();
    final writer = CachingCalendarStore<String>.zoned(
      dataSource: source,
      zone: pagoPago,
    );
    addTearDown(writer.dispose);
    await writer.create(
      CalendarEntry<String>(
        start: tz.TZDateTime(pagoPago, 2026, 3, 10),
        end: tz.TZDateTime(pagoPago, 2026, 3, 11),
        isAllDay: true,
        title: "Inventory",
        color: const Color(0xFF3366CC),
        payload: "site",
      ),
    );
    final reader = CachingCalendarStore<String>.zoned(
      dataSource: source,
      zone: kiritimati,
    );
    addTearDown(reader.dispose);
    final tuesday = DateTime(2026, 3, 10);
    reader.show(tuesday, tuesday);
    await pumpEventQueue();
    // Setup sanity: the read of Kiritimati's 2026-03-10 has answered.
    expect(reader.isRead(tuesday), isTrue);
    expect(<String>[
      for (final shown in reader.entriesOn(tuesday)) shown.entry.title,
    ], <String>["Inventory"]);
  });
}
