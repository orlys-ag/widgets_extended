/// The availability source through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a data source
/// that also answers availability, gives it to a caching store, and names
/// each type of the availability source; and the README's availability
/// source samples, which run here as they read there.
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

/// The README's kind of resource: a stylist.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

// README availability source host:
/// A data source that keeps your salon's bookings and your stylists' hours,
/// here in memory.
final class SalonSource
    implements CalendarDataSource<String>, CalendarAvailabilitySource {
  SalonSource(this.hours);

  /// Each stylist's hours.
  final Map<CalendarResource, CalendarAvailability> hours;

  final Map<String, CalendarEntry<String>> _entries =
      <String, CalendarEntry<String>>{};
  int _lastId = 0;

  @override
  Future<List<CalendarEntry<String>>> read(
    DateTime first,
    DateTime last,
  ) async {
    final end = CalendarDates.addDays(last, 1);
    return <CalendarEntry<String>>[
      for (final entry in _entries.values)
        if (entry.start.isBefore(end) && entry.end.isAfter(first)) entry,
    ];
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) async {
    return CalendarSourceAvailability(resources: hours);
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
// End of the README availability source host.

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

  test("RS7 the README's availability source samples run and are verbatim: "
      "a source that answers its stylists' hours beside its bookings, and "
      "the default search over a caching store on it finds Ana's first hour "
      "the source gives", () async {
    const hostStart = "// README availability source host:";
    const hostEnd = "// End of the README availability source host.";
    const sampleStart = "// README availability source sample:";
    const sampleEnd = "// End of the README availability source sample.";
    final host = sampleOf(hostStart, hostEnd, first: true, indent: 0);
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: each sample is the code its marks hold.
    expect(host, startsWith("/// A data source that keeps your salon's"));
    expect(statements, startsWith("const ana"));
    final readme = readmeText();
    expect(readme, contains(host), reason: "The README holds the host.");
    expect(
      readme,
      contains(statements),
      reason: "The README holds the statements.",
    );

    // README availability source sample:
    const ana = Stylist("ana");
    final store = CachingCalendarStore<String>(
      dataSource: SalonSource(<CalendarResource, CalendarAvailability>{
        ana: CalendarAvailability(
          weekly: CalendarWeeklyHours.on(
            CalendarWeekdaySet.workweek,
            <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
          ),
        ),
      }),
    );
    final search = CalendarStoreSlotSearch<String>(
      reader: store,
      rules: CalendarEditRules<String>(
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          const NoResourceOverlapsPolicy<String, Stylist>(),
          CalendarAvailabilityRule<String>(fromReader: true),
        ]),
        hours: store.hours,
        slotMinutes: 15,
      ),
      now: () {
        return CalendarNow(
          time: DateTime(2026, 4, 20, 8),
          today: DateTime(2026, 4, 20),
        );
      },
    );
    final slots = await search.searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 45),
        resources: const <CalendarResource>[ana],
        from: DateTime(2026, 4, 21),
        days: 7,
      ),
    );
    // slots: Ana at 09:00 on Tuesday, the first hour the source gives her.
    // End of the README availability source sample.

    addTearDown(store.dispose);
    expect(slots, <CalendarSlot>[
      CalendarSlot(
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 21, 9, 45),
        resource: ana,
      ),
    ]);
  });
}
