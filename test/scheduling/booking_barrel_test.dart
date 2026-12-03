/// The booking names through the package barrel alone: a host that imports
/// nothing of the package but `package:widgets_extended/widgets_extended.dart`
/// declares its resource kinds, a booking rule and a warning, and names
/// each booking type the scheduling barrel shows.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/scheduling/booking_barrel_test.dart";

/// A host's kind of resource: a stylist.
final class HostStylist extends CalendarResource {
  const HostStylist(super.id);
}

/// A host's second kind of resource: a chair.
final class HostChair extends CalendarResource {
  const HostChair(super.id);
}

/// A host's warning: the booking runs late.
final class RunsLate extends CalendarScheduleWarning {
  const RunsLate();
}

/// A host's rule over the candidate's own times and its chairs, warning
/// [RunsLate] for a candidate ending after 18:00 and refusing one that
/// shares a chair with a visited entry.
final class LateChairRule extends CalendarBookingRule<String> {
  const LateChairRule();

  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    final CalendarOverlapCandidate<String> candidate = ask.candidate;
    final CalendarNow now = ask.now;
    if (candidate.end.isBefore(now.time)) {
      return null;
    }
    return CalendarBookingRange(
      start: candidate.start,
      end: candidate.end,
      resources: <CalendarResource>{
        for (final resource in candidate.resources)
          if (resource is HostChair) resource,
      },
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    var shared = false;
    booked.visit((CalendarEntry<String> entry) {
      shared = true;
      return true;
    });
    final end = ask.candidate.end;
    return CalendarBookingAnswer(
      refusals: shared
          ? const <CalendarScheduleProblem>[CalendarScheduleRefused()]
          : const <CalendarScheduleProblem>[],
      warnings: end.isAfter(DateTime(end.year, end.month, end.day, 18))
          ? const <CalendarScheduleWarning>[RunsLate()]
          : const <CalendarScheduleWarning>[],
    );
  }
}

void main() {
  test("BK1 a file that imports of this package only its barrel declares "
      "resource kinds, a booking rule and a warning, names each booking "
      "type, and its rule's warning comes back from the edit rules over a "
      "reader of a list", () {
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
      CalendarResource,
      NoResourceOverlapsPolicy<String, HostStylist>,
      CalendarBufferRule<String, HostStylist>,
      CalendarCapacityRule<String, HostChair>,
      CalendarBookingRule<String>,
      CalendarBookingRange,
      CalendarBookingAnswer,
      CalendarBookingReader<String>,
      CalendarBookingAsk<String>,
      CalendarBookedEntries<String>,
      CalendarScheduleWarning,
      CalendarScheduleUnreadDays,
      CalendarScheduleBufferRefused<String>,
      CalendarScheduleCapacityRefused,
      CalendarOverlapCandidate<String>,
      CalendarNow,
      CalendarEntry<String>,
    ];
    expect(types.toSet(), hasLength(17));

    final day = DateTime(2026, 4, 21);
    const chair = HostChair("7");
    final held = CalendarEntry<String>(
      id: "held",
      start: DateTime(2026, 4, 21, 9),
      end: DateTime(2026, 4, 21, 10),
      title: "Held",
      color: const Color(0xFF336699),
      payload: "held",
      resources: <CalendarResource>{const HostStylist("7"), chair},
    );
    final rules = CalendarEditRules<String>(
      policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const NoResourceOverlapsPolicy<String, HostStylist>(),
        const LateChairRule(),
      ]),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    final reader = CalendarBookingReader<String>.of(
      <CalendarEntry<String>>[held],
      first: day,
      last: day,
    );
    final now = CalendarNow(time: DateTime(2026, 4, 21, 7), today: day);
    final late = CalendarOverlapCandidate<String>(
      start: DateTime(2026, 4, 21, 17, 30),
      end: DateTime(2026, 4, 21, 18, 30),
      resources: <CalendarResource>{const HostStylist("8"), chair},
    );
    expect(
      rules.bookingAnswerOf(late, reader, now),
      const CalendarBookingAnswer(
        warnings: <CalendarScheduleWarning>[RunsLate()],
      ),
    );
    final sharing = CalendarOverlapCandidate<String>(
      start: DateTime(2026, 4, 21, 9, 30),
      end: DateTime(2026, 4, 21, 10, 30),
      resources: <CalendarResource>{const HostStylist("8"), chair},
    );
    expect(rules.bookingAnswerOf(sharing, reader, now).refuses, isTrue);
  });
}
