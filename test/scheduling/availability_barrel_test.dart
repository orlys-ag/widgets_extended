/// The availability and slot search names through the package barrel
/// alone: a host that imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` declares a dated
/// exception kind and a slot search of its own, and names each
/// availability, rule, refusal and search type the scheduling barrel shows.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/availability_barrel_test.dart";

/// A host's kind of resource: a stylist.
final class HostStylist extends CalendarResource {
  const HostStylist(super.id);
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

void main() {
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
}
