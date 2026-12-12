/// The availability and slot search names through the package barrel
/// alone: a host that imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a dated
/// exception kind and a slot search of its own, and names each
/// availability, rule, refusal and search type the scheduling barrel shows,
/// repeating hours among them; and the README's availability, repeating
/// hours and slot search samples, which run here as they read there.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/availability_barrel_test.dart";

/// A host's kind of resource: a stylist.
final class HostStylist extends CalendarResource {
  const HostStylist(super.id);
}

/// The README's kind of resource: a stylist.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A host's dated exception: its date's stretches end by 13:00.
final class ShortDay extends CalendarDatedHours {
  const ShortDay(super.date);

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    return <CalendarDayHours>[
      for (final stretch in hours)
        if (stretch.start < 13 * 60)
          CalendarDayHours(stretch.start, stretch.end.clamp(0, 13 * 60)),
    ];
  }
}

/// A host's slot search, such as one asking a server: it answers [slots]
/// whatever it is asked.
final class ServerSearch extends CalendarSlotSearch {
  const ServerSearch(this.slots);

  final List<CalendarSlot> slots;

  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    return Future<List<CalendarSlot>>.value(slots);
  }
}

// README slot search host:
/// A slot search that asks your server.
final class ServerSlotSearch extends CalendarSlotSearch {
  const ServerSlotSearch(this.ask);

  /// Sends the query to the server and reads its answer.
  final Future<List<CalendarSlot>> Function(CalendarSlotQuery query) ask;

  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    return ask(query);
  }
}
// End of the README slot search host.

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
  setUpAll(tz.initializeTimeZones);

  test("AB1 a file that imports of this package only its barrel declares a "
      "dated exception kind and a slot search, names each availability and "
      "slot search type, and both answer as the host declares", () async {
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
      CalendarWeeklyHours,
      CalendarAvailability,
      CalendarDatedHours,
      CalendarTimeOff,
      CalendarHoliday,
      CalendarExtraHours,
      CalendarAvailabilityRule<String>,
      CalendarBookingWindow,
      CalendarBookingWindowRule<String>,
      CalendarScheduleUnavailable,
      CalendarScheduleClosed,
      CalendarScheduleTooSoon,
      CalendarScheduleTooFar,
      CalendarSlotSearch,
      CalendarSlotQuery,
      CalendarSlot,
      CalendarStoreSlotSearch<String>,
    ];
    expect(types.toSet(), hasLength(17));

    final tuesday = DateTime(2026, 4, 21);
    final availability = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
      ),
      dated: <CalendarDatedHours>[ShortDay(tuesday)],
    );
    expect(availability.hoursOn(tuesday), <CalendarDayHours>[
      CalendarDayHours(9 * 60, 13 * 60),
    ]);
    expect(availability.hoursOn(DateTime(2026, 4, 22)), <CalendarDayHours>[
      CalendarDayHours(9 * 60, 17 * 60),
    ]);

    final slots = <CalendarSlot>[
      CalendarSlot(
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 21, 9, 45),
        resource: const HostStylist("a"),
      ),
    ];
    final CalendarSlotSearch search = ServerSearch(slots);
    final answer = await search.searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 45),
        resources: const <CalendarResource>[HostStylist("a")],
        from: tuesday,
        days: 7,
      ),
    );
    expect(answer, slots);
  });

  test("AB3 a resource's repeating hours, named through the package barrel, "
      "limit the slot search and the schedule check to the dates their "
      "rule makes", () async {
    const ana = HostStylist("ana");
    final hours = CalendarAvailability(
      weekly: CalendarWeeklyHours(),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0]),
            interval: 2,
          ),
          firstDate: DateTime(2026, 12, 7),
          hours: <CalendarDayHours>[CalendarDayHours(9 * 60, 13 * 60)],
        ),
      ],
    );
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final rules = CalendarEditRules<String>(
      policy: CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{ana: hours},
      ),
      hours: store.hours,
      slotMinutes: 60,
    );
    final now = CalendarNow(
      time: DateTime(2026, 12, 1, 8),
      today: DateTime(2026, 12, 1),
    );
    final search = CalendarStoreSlotSearch<String>(
      reader: store,
      rules: rules,
      now: () {
        return now;
      },
    );
    final slots = await search.searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 60),
        resources: const <CalendarResource>[ana],
        from: DateTime(2026, 12, 7),
        days: 21,
        count: 20,
        slotMinutes: 60,
      ),
    );
    expect(slots, <CalendarSlot>[
      for (final day in const <int>[7, 21])
        for (final hour in const <int>[9, 10, 11, 12])
          CalendarSlot(
            start: DateTime(2026, 12, day, hour),
            end: DateTime(2026, 12, day, hour + 1),
            resource: ana,
          ),
    ]);

    List<CalendarScheduleProblem> unavailableAt(
      int day,
      (int, int) from,
      (int, int) to,
    ) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(
          DateTime(2026, 12, day, from.$1, from.$2),
          DateTime(2026, 12, day, to.$1, to.$2),
          isAllDay: false,
        ),
        rules: rules,
        now: now,
        resources: <CalendarResource>{ana},
        booked: store,
      ).problems.whereType<CalendarScheduleUnavailable>().toList();
    }

    expect(unavailableAt(14, (9, 0), (10, 0)), const <CalendarScheduleProblem>[
      CalendarScheduleUnavailable(ana, atEnd: false),
    ]);
    expect(
      unavailableAt(7, (12, 30), (13, 30)),
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(ana, atEnd: true),
      ],
    );
    expect(unavailableAt(21, (9, 0), (13, 0)), isEmpty);
  });

  test("RS5 the README's availability sample runs and is verbatim: Ana's "
      "hours on Los Angeles's clock, with time off and extra hours, under "
      "the availability and booking window rules, refuse a time before "
      "them on a store on New York's clock", () async {
    const sampleStart = "// README availability sample:";
    const sampleEnd = "// End of the README availability sample.";
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: the sample is the code its marks hold.
    expect(statements, startsWith("const ana"));
    expect(statements, endsWith("before Ana's hours."));
    expect(
      readmeText(),
      contains(statements),
      reason: "The README holds the availability sample.",
    );

    // README availability sample:
    const ana = Stylist("ana");
    final pacific = tz.getLocation("America/Los_Angeles");
    final hours = CalendarAvailability(
      weekly: CalendarWeeklyHours.on(
        CalendarWeekdaySet.workweek,
        <CalendarDayHours>[
          CalendarDayHours(9 * 60, 12 * 60),
          CalendarDayHours(13 * 60, 17 * 60),
        ],
      ),
      dated: <CalendarDatedHours>[
        CalendarTimeOff(DateTime(2026, 4, 22)),
        CalendarExtraHours(DateTime(2026, 4, 25), <CalendarDayHours>[
          CalendarDayHours(10 * 60, 14 * 60),
        ]),
      ],
      zone: pacific,
    );
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{ana: hours},
      ),
      CalendarBookingWindowRule<String>(
        resources: <CalendarResource, CalendarBookingWindow>{
          ana: CalendarBookingWindow(
            notice: const Duration(hours: 24),
            horizonDays: 30,
          ),
        },
      ),
    ]);
    final eastern = tz.getLocation("America/New_York");
    final store = MemoryCalendarStore<String>(zone: eastern);
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(
        tz.TZDateTime(eastern, 2026, 4, 21, 10),
        tz.TZDateTime(eastern, 2026, 4, 21, 11),
        isAllDay: false,
      ),
      rules: CalendarEditRules<String>(
        policy: policy,
        hours: store.hours,
        slotMinutes: 15,
      ),
      now: CalendarNow(
        time: tz.TZDateTime(eastern, 2026, 4, 20, 8),
        today: tz.TZDateTime(eastern, 2026, 4, 20),
      ),
      resources: <CalendarResource>{ana},
      booked: store,
    );
    // check.problems holds one CalendarScheduleUnavailable: 10:00 in New York
    // is 07:00 in Los Angeles, before Ana's hours.
    // End of the README availability sample.

    addTearDown(store.dispose);
    expect(check.problems, const <CalendarScheduleProblem>[
      CalendarScheduleUnavailable(ana, atEnd: false),
    ]);
    // Setup sanity: the same hour in Los Angeles, 13:00 in New York, is
    // within Ana's hours, a day and more after now.
    expect(
      hours.holds(
        tz.TZDateTime(eastern, 2026, 4, 21, 13),
        tz.TZDateTime(eastern, 2026, 4, 21, 14),
      ),
      isTrue,
    );
  });

  test("RS6 the README's slot search samples run and are verbatim: a host's "
      "search answers what its server does, and the default finds Ana's "
      "first free slots after her trim", () async {
    const hostStart = "// README slot search host:";
    const hostEnd = "// End of the README slot search host.";
    const sampleStart = "// README slot search sample:";
    const sampleEnd = "// End of the README slot search sample.";
    final host = sampleOf(hostStart, hostEnd, first: true, indent: 0);
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: each sample is the code its marks hold.
    expect(host, startsWith("/// A slot search that asks your server."));
    expect(statements, startsWith("const ana"));
    final readme = readmeText();
    expect(readme, contains(host), reason: "The README holds the host.");
    expect(
      readme,
      contains(statements),
      reason: "The README holds the statements.",
    );

    final served = <CalendarSlot>[
      CalendarSlot(
        start: DateTime(2026, 4, 22, 9),
        end: DateTime(2026, 4, 22, 10),
      ),
    ];
    final asked = <CalendarSlotQuery>[];
    final server = ServerSlotSearch((query) async {
      asked.add(query);
      return served;
    });
    final query = CalendarSlotQuery(
      length: const Duration(hours: 1),
      resources: const <CalendarResource>[],
      from: DateTime(2026, 4, 22),
      days: 1,
    );
    expect(await server.searchSlots(query), served);
    expect(asked, <CalendarSlotQuery>[query]);

    // README slot search sample:
    const ana = Stylist("ana");
    final store = MemoryCalendarStore<String>();
    await store.create(
      CalendarEntry<String>(
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 21, 10),
        title: "Trim",
        color: const Color(0xFF3366CC),
        payload: "salon",
        resources: <CalendarResource>{ana},
      ),
    );
    final search = CalendarStoreSlotSearch<String>(
      reader: store,
      rules: CalendarEditRules<String>(
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          const NoResourceOverlapsPolicy<String, Stylist>(),
          CalendarAvailabilityRule<String>(
            resources: <CalendarResource, CalendarAvailability>{
              ana: CalendarAvailability(
                weekly: CalendarWeeklyHours.on(
                  CalendarWeekdaySet.workweek,
                  <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
                ),
              ),
            },
          ),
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
        count: 3,
      ),
    );
    // slots: Ana at 10:00, 10:15 and 10:30 on Tuesday, after her trim.
    // End of the README slot search sample.

    addTearDown(store.dispose);
    expect(slots, <CalendarSlot>[
      for (final minute in <int>[0, 15, 30])
        CalendarSlot(
          start: DateTime(2026, 4, 21, 10, minute),
          end: DateTime(2026, 4, 21, 10, minute + 45),
          resource: ana,
        ),
    ]);
  });

  test("RS13 the README's repeating hours sample runs and is verbatim: every "
      "Friday's morning, and every other Friday's afternoon too", () {
    const sampleStart = "// README repeating hours sample:";
    const sampleEnd = "// End of the README repeating hours sample.";
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: the sample is the code its marks hold.
    expect(statements, startsWith("final fridays"));
    expect(statements, endsWith("also from 13:00 to 17:00."));
    expect(
      readmeText(),
      contains(statements),
      reason: "The README holds the repeating hours sample.",
    );

    // README repeating hours sample:
    final fridays = CalendarAvailability(
      weekly: CalendarWeeklyHours(
        friday: <CalendarDayHours>[CalendarDayHours(9 * 60, 12 * 60)],
      ),
      repeating: <CalendarRepeatingHours>[
        CalendarRepeatingHours(
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[4]),
            interval: 2,
          ),
          firstDate: DateTime(2026, 12, 11),
          hours: <CalendarDayHours>[CalendarDayHours(13 * 60, 17 * 60)],
        ),
      ],
    );
    // Every Friday from 09:00 to 12:00, and every other Friday from
    // 2026-12-11 also from 13:00 to 17:00.
    // End of the README repeating hours sample.

    for (final day in const <int>[11, 25]) {
      expect(fridays.hoursOn(DateTime(2026, 12, day)), <CalendarDayHours>[
        CalendarDayHours(9 * 60, 12 * 60),
        CalendarDayHours(13 * 60, 17 * 60),
      ], reason: "2026-12-$day");
    }
    expect(fridays.hoursOn(DateTime(2026, 12, 18)), <CalendarDayHours>[
      CalendarDayHours(9 * 60, 12 * 60),
    ]);
  });
}
