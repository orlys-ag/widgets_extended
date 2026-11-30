/// The demo app builds on the package's public API alone: every file under
/// lib/ imports the package only through its barrel. A host app sees the
/// demo through its facade alone, which shows only the calendar's screen.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The package's barrel, the one import of the package the app takes.
const String barrel = "package:widgets_extended/widgets_extended.dart";

/// The app's facade, the one library of the app a host imports.
const String facade = "lib/workspace_calendar.dart";

void main() {
  test("PA1 each file of the app imports the package only through its "
      "barrel", () {
    final directive = RegExp(
      r"""^\s*(?:import|export)\s+['"](package:widgets_extended/[^'"]+)['"]""",
      multiLine: true,
    );
    final urisOf = <String, Set<String>>{};
    for (final entity in Directory("lib").listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith(".dart")) {
        continue;
      }
      for (final match in directive.allMatches(entity.readAsStringSync())) {
        (urisOf[entity.path] ??= <String>{}).add(match.group(1)!);
      }
    }
    // The scan reads the app's imports of the package.
    expect(urisOf, isNotEmpty);
    expect(<String, Set<String>>{
      for (final entry in urisOf.entries)
        if (entry.value.any((uri) {
          return uri != barrel;
        }))
          entry.key: entry.value,
    }, isEmpty);
  });

  test("PA2 the app's public libraries are its facade and its entry "
      "point: every other file under lib/ lies under lib/src/", () {
    final paths = <String>{
      for (final entity in Directory("lib").listSync(recursive: true))
        if (entity is File && entity.path.endsWith(".dart")) entity.uri.path,
    };
    // The scan reads the app's files under lib/src/.
    expect(
      paths.where((path) {
        return path.startsWith("lib/src/");
      }),
      isNotEmpty,
    );
    expect(
      paths.where((path) {
        return !path.startsWith("lib/src/");
      }).toSet(),
      <String>{facade, "lib/main.dart"},
    );
  });

  test("PA3 the facade shows only WorkspaceCalendarExample", () {
    final directive = RegExp(
      r"""^\s*(import|export)\s+['"]([^'"]+)['"]([^;]*);""",
      multiLine: true,
    );
    final source = File(facade).readAsStringSync();
    expect(
      <String>[
        for (final match in directive.allMatches(source))
          "${match.group(1)} ${match.group(2)} ${match.group(3)}"
              .replaceAll(RegExp(r"\s+"), " ")
              .trim(),
      ],
      <String>[
        "export src/workspace_calendar_example.dart "
            "show WorkspaceCalendarExample",
      ],
    );
  });
}
