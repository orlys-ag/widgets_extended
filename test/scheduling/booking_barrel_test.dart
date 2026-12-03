/// The booking names through the package barrel alone: a host that imports
/// nothing of the package but `package:widgets_extended/widgets_extended.dart`
/// declares its resource kinds, a booking rule and a warning, and names
/// each booking type the scheduling barrel shows; and the README's booking
/// samples, which run here as they read there.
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

// README booking kinds:
/// A stylist an entry is booked on.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A room an entry is booked in.
final class Room extends CalendarResource {
  const Room(super.id);
}
// End of the README booking kinds.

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

  test("RS3 the README's booking samples run and are verbatim: its kinds, "
      "and an entry booked on two stylists in a store under the "
      "per-resource policy and a buffer rule, whose check refuses a time "
      "within a stylist's buffer", () async {
    // A checkout may hold either file with CRLF line ends.
    final readme = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n");
    final own = File(thisFile).readAsStringSync().replaceAll("\r\n", "\n");

    // The text between [startMark] and [endMark], each line less [indent]
    // spaces: the first marks of this file for the top-level kinds, and
    // the last for the statements below, past the marks' constants.
    String sampleOf(
      String startMark,
      String endMark, {
      required bool first,
      required int indent,
    }) {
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

    const kindsStart = "// README booking kinds:";
    const kindsEnd = "// End of the README booking kinds.";
    const sampleStart = "// README booking sample:";
    const sampleEnd = "// End of the README booking sample.";
    final kinds = sampleOf(kindsStart, kindsEnd, first: true, indent: 0);
    final statements = sampleOf(
      sampleStart,
      sampleEnd,
      first: false,
      indent: 4,
    );
    // Setup sanity: each sample is the code its marks hold.
    expect(kinds, startsWith("/// A stylist"));
    expect(statements, startsWith("const ana"));
    expect(readme, contains(kinds), reason: "The README holds the kinds.");
    expect(
      readme,
      contains(statements),
      reason: "The README holds the statements.",
    );

    // README booking sample:
    const ana = Stylist("ana");
    const ben = Stylist("ben");
    final store = MemoryCalendarStore<String>();
    await store.create(
      CalendarEntry<String>(
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 21, 10),
        title: "Color and cut",
        color: const Color(0xFF3366CC),
        payload: "salon",
        resources: <CalendarResource>{ana, ben},
      ),
    );
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarBufferRule<String, Stylist>(buffer: const Duration(minutes: 15)),
    ]);
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(
        DateTime(2026, 4, 21, 10, 5),
        DateTime(2026, 4, 21, 11),
        isAllDay: false,
      ),
      rules: CalendarEditRules<String>(
        policy: policy,
        hours: store.hours,
        slotMinutes: 15,
      ),
      now: CalendarNow(
        time: DateTime(2026, 4, 21, 8),
        today: DateTime(2026, 4, 21),
      ),
      resources: <CalendarResource>{ana},
      booked: store,
    );
    // check.problems holds one CalendarScheduleBufferRefused: Ana's booking
    // ends 5 minutes before 10:05.
    // End of the README booking sample.

    addTearDown(store.dispose);
    final refusal = check.problems.single;
    expect(refusal, isA<CalendarScheduleBufferRefused<String>>());
    refusal as CalendarScheduleBufferRefused<String>;
    expect(refusal.other.title, "Color and cut");
    expect(refusal.resource, ana);
    expect(
      check
          .withSchedule(
            CalendarSchedule.of(
              DateTime(2026, 4, 21, 10, 15),
              DateTime(2026, 4, 21, 11),
              isAllDay: false,
            ),
          )
          .problems,
      isEmpty,
    );
    final sharing = CalendarSchedule.of(
      DateTime(2026, 4, 21, 9, 30),
      DateTime(2026, 4, 21, 10, 30),
      isAllDay: false,
    );
    CalendarScheduleCheck<String> checkOf(Set<CalendarResource> resources) {
      return CalendarScheduleCheck<String>(
        schedule: sharing,
        rules: check.rules,
        now: check.now,
        resources: resources,
        booked: store,
      );
    }

    expect(checkOf(<CalendarResource>{ben}).overlaps, hasLength(1));
    expect(checkOf(<CalendarResource>{const Stylist("cleo")}).admitted, isTrue);
    expect(checkOf(<CalendarResource>{const Room("ana")}).admitted, isTrue);
  });
}
