/// The booking fields of what the views report: a move request's
/// `warnings`, and a create's `resources` and `warnings`.
library;

import 'dart:ui' show Color, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/views/create_details.dart';
import 'package:widgets_extended/calendar/views/move_request.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';

import '../../scheduling/policy/booking_doubles.dart';

/// A second warning, so two lists of one warning each differ.
final class RunsLate extends CalendarScheduleWarning {
  const RunsLate();
}

void main() {
  final entry = CalendarEntry<String>(
    id: "a",
    start: DateTime(2026, 4, 21, 9),
    end: DateTime(2026, 4, 21, 10),
    title: "A",
    color: const Color(0xFF336699),
    payload: "a",
  );
  final requested = entry.copyWith(
    start: DateTime(2026, 4, 21, 11),
    end: DateTime(2026, 4, 21, 12),
  );

  test("VB1 a move request's warnings are none by default, read by ==, "
      "and change neither hashCode nor toString where none", () {
    final plain = CalendarMoveRequest<String>(
      entry: entry,
      requested: requested,
      kind: CalendarMoveKind.move,
    );
    expect(plain.warnings, isEmpty);
    final none = CalendarMoveRequest<String>(
      entry: entry,
      requested: requested,
      kind: CalendarMoveKind.move,
      warnings: const <CalendarScheduleWarning>[],
    );
    expect(none, plain);
    expect(none.hashCode, plain.hashCode);
    expect(
      plain.toString(),
      "CalendarMoveRequest(move: a from ${entry.start} to ${entry.end}, to "
      "${requested.start} to ${requested.end})",
    );

    final overtime = CalendarMoveRequest<String>(
      entry: entry,
      requested: requested,
      kind: CalendarMoveKind.move,
      warnings: const <CalendarScheduleWarning>[Overtime()],
    );
    final late = CalendarMoveRequest<String>(
      entry: entry,
      requested: requested,
      kind: CalendarMoveKind.move,
      warnings: const <CalendarScheduleWarning>[RunsLate()],
    );
    expect(overtime.warnings, const <CalendarScheduleWarning>[Overtime()]);
    expect(overtime, isNot(plain));
    expect(overtime, isNot(late));
    expect(
      overtime,
      CalendarMoveRequest<String>(
        entry: entry,
        requested: requested,
        kind: CalendarMoveKind.move,
        warnings: <CalendarScheduleWarning>[const Overtime()],
      ),
    );
    expect(overtime.toString(), contains("Overtime"));
  });

  test("VB2 a create's resources and warnings are none by default, read by "
      "==, and change neither hashCode nor toString where none", () {
    final range = CalendarCreateRange(
      start: DateTime(2026, 4, 21, 9),
      end: DateTime(2026, 4, 21, 10),
    );
    const rect = Rect.fromLTWH(10.0, 20.0, 30.0, 40.0);
    final plain = CalendarCreateDetails(
      range: range,
      globalRect: rect,
      userChoseLength: true,
    );
    expect(plain.resources, isEmpty);
    expect(plain.warnings, isEmpty);
    final none = CalendarCreateDetails(
      range: range,
      globalRect: rect,
      userChoseLength: true,
      resources: <CalendarResource>{},
      warnings: const <CalendarScheduleWarning>[],
    );
    expect(none, plain);
    expect(none.hashCode, plain.hashCode);
    expect(
      plain.toString(),
      "CalendarCreateDetails($range, at $rect, length chosen)",
    );

    final onA = CalendarCreateDetails(
      range: range,
      globalRect: rect,
      userChoseLength: true,
      resources: <CalendarResource>{stylistA},
    );
    expect(onA.resources, <CalendarResource>{stylistA});
    expect(onA, isNot(plain));
    expect(
      onA,
      isNot(
        CalendarCreateDetails(
          range: range,
          globalRect: rect,
          userChoseLength: true,
          resources: <CalendarResource>{stylistB},
        ),
      ),
    );
    expect(
      onA,
      CalendarCreateDetails(
        range: range,
        globalRect: rect,
        userChoseLength: true,
        resources: <CalendarResource>{const Stylist("a")},
      ),
    );
    expect(onA.toString(), contains("Stylist(a)"));

    final overtime = CalendarCreateDetails(
      range: range,
      globalRect: rect,
      userChoseLength: true,
      warnings: const <CalendarScheduleWarning>[Overtime()],
    );
    expect(overtime.warnings, const <CalendarScheduleWarning>[Overtime()]);
    expect(overtime, isNot(plain));
    expect(
      overtime,
      isNot(
        CalendarCreateDetails(
          range: range,
          globalRect: rect,
          userChoseLength: true,
          warnings: const <CalendarScheduleWarning>[RunsLate()],
        ),
      ),
    );
    expect(
      overtime,
      CalendarCreateDetails(
        range: range,
        globalRect: rect,
        userChoseLength: true,
        warnings: <CalendarScheduleWarning>[const Overtime()],
      ),
    );
    expect(overtime.toString(), contains("Overtime"));
  });
}
