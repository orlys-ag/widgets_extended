/// The kit barrel's show clauses, the demo's declarations the kit takes
/// over, and the zone scripts' run of the kit's tests.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../scheduling/class_source.dart';

/// The kit barrel, from the package root, where `flutter test` runs.
const String barrelPath = "lib/calendar_kit/calendar_kit.dart";

/// The package barrel.
const String packageBarrelPath = "lib/widgets_extended.dart";

void main() {
  test("KB1 every export of the kit barrel has a show clause and a target "
      "under lib/calendar_kit/, shows no key or debug counter, and the "
      "package barrel exports the kit barrel", () {
    final source = File(barrelPath).readAsStringSync();
    final exports = exportsOf(source, barrelPath);
    // Every directive the barrel holds was read.
    expect(exports, hasLength(directiveUris(source).length));
    expect(exports, isNotEmpty);
    for (final export in exports) {
      expect(export.shown, isNotNull, reason: export.path);
      expect(export.path, startsWith("lib/calendar_kit/"));
      for (final name in export.shown!) {
        expect(name, isNot(endsWith("Key")), reason: export.path);
        expect(name, isNot(startsWith("debug")), reason: export.path);
      }
    }
    expect(
      File(packageBarrelPath).readAsLinesSync(),
      contains("export 'calendar_kit/calendar_kit.dart';"),
    );
  }, skip: true);

  test("KD1 the demo declares none of the parts the kit takes over", () {
    final result = Process.runSync("git", <String>[
      "grep",
      "-nE",
      r"^(abstract |base |final |sealed |interface )*class "
          r"(ScheduleSection|ScheduleHeading|ScheduleSummary|"
          r"ScheduleOverlapNotice|CalendarSettingsSheet|CalendarSettings)"
          r"( |<)|^Future<void> showCalendarSettings\(",
      "--",
      "demos/workspace_calendar/lib",
    ]);
    expect(result.stdout, isEmpty);
    expect(result.exitCode, 1, reason: "${result.stderr}");
  }, skip: true);

  test("KR1 the zone script runs the kit's tests beside the scheduling "
      "and calendar modules' when given no test arguments", () {
    expect(
      File("tool/test_calendar_in_zone.sh").readAsLinesSync(),
      contains("  set -- test/scheduling test/calendar test/calendar_kit"),
    );
  }, skip: true);
}
