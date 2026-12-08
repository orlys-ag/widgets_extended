/// The kit barrel's show clauses and the class modifiers of what it
/// shows, the imports of the kit's layers, what the kit and the modules
/// under it may not hold or reach, the demo's declarations the kit takes
/// over, the README's kit section, the plain ASCII of the kit's sources,
/// and the zone scripts' run of the kit's tests.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../scheduling/class_source.dart';

/// The kit barrel, from the package root, where `flutter test` runs.
const String barrelPath = "lib/calendar_kit/calendar_kit.dart";

/// The package barrel.
const String packageBarrelPath = "lib/widgets_extended.dart";

/// The kit's layers, each a directory of lib/calendar_kit/, in the order
/// their files import up.
const List<String> layers = <String>["foundation", "material"];

/// The widgets library and the Flutter libraries its own sources import.
const Set<String> widgetsAndBelow = <String>{
  "widgets",
  "animation",
  "foundation",
  "gestures",
  "painting",
  "physics",
  "rendering",
  "scheduler",
  "semantics",
  "services",
};

/// The libraries of Flutter each layer may import: those of
/// `package:flutter/` by name, and `material_ui` for
/// `package:material_ui/material_ui.dart`.
const Map<String, Set<String>> flutterLibrariesOf = <String, Set<String>>{
  "foundation": widgetsAndBelow,
  "material": <String>{...widgetsAndBelow, "material_ui"},
};

/// The barrels of the package's modules each layer may import.
const Map<String, Set<String>> moduleBarrelsOf = <String, Set<String>>{
  "foundation": <String>{
    "lib/calendar/calendar.dart",
    "lib/scheduling/scheduling.dart",
  },
  "material": <String>{
    "lib/calendar/calendar.dart",
    "lib/scheduling/scheduling.dart",
    "lib/sliver_tree/sliver_tree.dart",
  },
};

/// The name [flutterLibrariesOf] gives the library [uri] names: a
/// `package:flutter/` library's name, `material_ui` for
/// `package:material_ui/material_ui.dart`, and [uri] itself for any other
/// file of a package no layer may import from, Flutter's design packages
/// and package timezone; null for any other URI.
String? flutterLibraryOf(String uri) {
  final flutter = RegExp(
    r"^package:flutter/([a-z_]+)\.dart$",
  ).firstMatch(uri)?.group(1);
  if (flutter != null) {
    return flutter;
  }
  if (uri == "package:material_ui/material_ui.dart") {
    return "material_ui";
  }
  for (final package in const <String>[
    "material_ui",
    "cupertino_ui",
    "timezone",
  ]) {
    if (uri.startsWith("package:$package/")) {
      return uri;
    }
  }
  return null;
}

/// The first directory under lib/calendar_kit/ of [path], a path from the
/// package root.
String layerOf(String path) {
  return path.split("/")[2];
}

/// The kit's Dart files but the barrel. Checks that the list holds a file
/// of each layer.
List<String> kitFiles() {
  final files = <String>[
    for (final file in trackedDartFiles("lib/calendar_kit"))
      if (file != barrelPath) file,
  ];
  expect(<String>{
    for (final file in files) layerOf(file),
  }, containsAll(layers));
  return files;
}

/// The lines `git grep` prints of [pattern], an extended regular
/// expression, over [paths], untracked files included, and checks that it
/// ran: exit 1 where it found nothing.
List<String> grepLines(String pattern, List<String> paths) {
  final result = Process.runSync("git", <String>[
    "grep",
    "--untracked",
    "-nE",
    pattern,
    "--",
    ...paths,
  ]);
  expect(result.exitCode, anyOf(0, 1), reason: "${result.stderr}");
  return <String>[
    for (final line in (result.stdout as String).split("\n"))
      if (line.trim().isNotEmpty) line,
  ];
}

/// The paragraphs of the README's kit section, the lines of [readme] from
/// the line `## Calendar kit` to the next line starting `## `, split at
/// blank lines, each paragraph's runs of whitespace joined into one space.
/// Checks that the section's heading is there.
List<String> kitSectionParagraphs(List<String> readme) {
  final start = readme.indexOf("## Calendar kit");
  expect(start, isNot(-1));
  var end = readme.indexWhere((line) => line.startsWith("## "), start + 1);
  if (end == -1) {
    end = readme.length;
  }
  return <String>[
    for (final paragraph
        in readme
            .sublist(start + 1, end)
            .join("\n")
            .split(RegExp(r"\n[ \t]*\n")))
      if (paragraph.trim().isNotEmpty)
        paragraph.trim().replaceAll(RegExp(r"\s+"), " "),
  ];
}

/// What [paragraphs], the kit section's, lack of the workspace, each item
/// a line: one paragraph starting `**Workspace.**`, which names
/// `CalendarWorkspace` and `CalendarWorkspaceController` between
/// backticks, each with an optional `<T>`, and holds each whole phrase of
/// what an app supplies; and a last paragraph that names
/// `demos/workspace_calendar/` as the reference app.
List<String> workspaceGapsOf(List<String> paragraphs) {
  final missing = <String>[];
  final workspace = <String>[
    for (final paragraph in paragraphs)
      if (paragraph.startsWith("**Workspace.**")) paragraph,
  ];
  if (workspace.length != 1) {
    missing.add(
      "one **Workspace.** paragraph, where the section holds "
      "${workspace.length}",
    );
  } else {
    final text = workspace.single;
    for (final name in const <String>[
      r"`CalendarWorkspace(<T>)?`",
      r"`CalendarWorkspaceController(<T>)?`",
    ]) {
      if (!RegExp(name).hasMatch(text)) {
        missing.add("the name $name");
      }
    }
    final lowered = text.toLowerCase();
    for (final phrase in const <String>[
      "store",
      "data source",
      "payload type",
      "form delegate",
      "entry style",
      "theme values",
      "app bar",
      "add button",
    ]) {
      if (!RegExp("\\b${RegExp.escape(phrase)}\\b").hasMatch(lowered)) {
        missing.add("the phrase \"$phrase\"");
      }
    }
  }
  final last = paragraphs.isEmpty ? "" : paragraphs.last;
  for (final needle in const <String>[
    "demos/workspace_calendar/",
    "reference app",
  ]) {
    if (!last.contains(needle)) {
      missing.add("$needle in the last paragraph");
    }
  }
  return missing;
}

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
  });

  test("KB2 each class the barrel shows says how a host builds on it: a "
      "class a host extends is base, the widgets neither, and every other "
      "class final; each function or constant it shows names the "
      "calendar", () {
    const bases = <String>{
      "CalendarKitLocalizations",
      "DefaultCalendarKitLocalizations",
      "CalendarEntryFormDelegate",
      "CalendarEntryFormFields",
    };
    const widgetBases = <String>{
      "StatelessWidget",
      "StatefulWidget",
      "InheritedWidget",
      "InheritedTheme",
    };
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...export.shown!,
    };
    final classDeclaration = RegExp(
      r"^((?:(?:abstract|base|final|interface|sealed)\s+)*)class\s+(\w+)"
      r"(?:<[^{]*?>)?(?:\s+extends\s+(\w+))?",
      multiLine: true,
    );
    final otherDeclaration = RegExp(
      r"^(?:enum|typedef|mixin|extension\s+type)\s+(\w+)"
      r"|^(?:const|final)\s+(?:[\w<>?, ]+\s+)?(\w+)\s*="
      r"|^[A-Za-z][\w<>?, ]*\s+(\w+)(?:<[^>(]*>)?\(",
      multiLine: true,
    );
    final declared = <String>{};
    final kindOf = <String, String>{};
    final widgets = <String>{};
    final functionsAndConstants = <String>{};
    for (final file in kitFiles()) {
      final source = withoutComments(File(file).readAsStringSync());
      for (final match in classDeclaration.allMatches(source)) {
        final name = match.group(2)!;
        declared.add(name);
        if (widgetBases.contains(match.group(3))) {
          widgets.add(name);
        }
        final modifiers = match.group(1)!.split(RegExp(r"\s+")).toSet();
        kindOf[name] =
            modifiers.contains("final") || modifiers.contains("sealed")
            ? "closed"
            : modifiers.contains("base")
            ? "base"
            : modifiers.contains("interface")
            ? "interface"
            : "open";
      }
      for (final match in otherDeclaration.allMatches(source)) {
        final name = (match.group(1) ?? match.group(2) ?? match.group(3))!;
        declared.add(name);
        if (match.group(1) == null) {
          functionsAndConstants.add(name);
        }
      }
    }
    // Every name the barrel shows has a declaration the scan reads, and
    // the scan reads a widget, a base class and a final class.
    expect(shown.difference(declared), isEmpty);
    expect(
      kindOf.keys,
      containsAll(<String>{
        "CalendarKitTheme",
        "CalendarKitLocalizations",
        "CalendarKitThemeData",
      }),
    );
    expect(widgets, contains("CalendarKitTheme"));
    expect(<String, String>{
      for (final name in shown)
        if (kindOf.containsKey(name) &&
            kindOf[name] !=
                (widgets.contains(name)
                    ? "open"
                    : bases.contains(name)
                    ? "base"
                    : "closed"))
          name: kindOf[name]!,
    }, isEmpty);
    expect(<String>{
      for (final name in shown)
        if (functionsAndConstants.contains(name) &&
            !name.toLowerCase().contains("calendar"))
          name,
    }, isEmpty);
  });

  test("KY1 each kit file imports the kit's files by relative paths, the "
      "foundation layer none of the Material layer's, and of the package's "
      "other files only the barrels its layer may, never the package "
      "barrel", () {
    for (final path in kitFiles()) {
      final layer = layerOf(path);
      expect(layers, contains(layer), reason: path);
      final source = File(path).readAsStringSync();
      for (final uri in directiveUris(source)) {
        if (uri.startsWith("dart:") || flutterLibraryOf(uri) != null) {
          continue;
        }
        expect(Uri.parse(uri).hasScheme, isFalse, reason: "$path: $uri");
        final target = Uri.parse(path).resolve(uri).path;
        expect(target, isNot(barrelPath), reason: "$path: $uri");
        expect(target, isNot(packageBarrelPath), reason: "$path: $uri");
        final upTheTable =
            target.startsWith("lib/calendar_kit/") &&
            layers.contains(layerOf(target)) &&
            layers.indexOf(layerOf(target)) <= layers.indexOf(layer);
        final moduleBarrel = moduleBarrelsOf[layer]!.contains(target);
        expect(upTheTable || moduleBarrel, isTrue, reason: "$path: $uri");
      }
    }
  });

  test("KY2 each layer imports only the Flutter libraries it may: the "
      "foundation the widgets library and those below it, the Material "
      "layer those and Material's own package", () {
    for (final path in <String>[...kitFiles(), barrelPath]) {
      final allowed = path == barrelPath
          ? const <String>{}
          : flutterLibrariesOf[layerOf(path)]!;
      final source = File(path).readAsStringSync();
      for (final uri in directiveUris(source)) {
        final library = flutterLibraryOf(uri);
        if (library == null) {
          continue;
        }
        expect(allowed, contains(library), reason: "$path: $uri");
      }
    }
  });

  test("KD2 no file of the calendar or scheduling modules reaches the kit, "
      "nothing under lib/ reaches the demo or loads the zone data, and "
      "neither the kit nor its tests name the demo's types, theme, API or "
      "data source, nor hold a literal colour or curve", () {
    final reaching = <String>[];
    for (final path in trackedDartFiles("lib")) {
      for (final uri in directiveUris(File(path).readAsStringSync())) {
        final target = Uri.parse(uri).hasScheme
            ? (uri.startsWith("package:widgets_extended/")
                  ? "lib/${uri.substring("package:widgets_extended/".length)}"
                  : uri)
            : Uri.parse(path).resolve(uri).path;
        final module =
            path.startsWith("lib/calendar/") ||
            path.startsWith("lib/scheduling/");
        if ((module && target.startsWith("lib/calendar_kit/")) ||
            target.contains("demos/") ||
            target.startsWith("package:workspace_calendar/")) {
          reaching.add("$path: $uri");
        }
      }
    }
    expect(reaching, isEmpty);
    expect(
      grepLines(
        "initialize"
        "TimeZones",
        <String>["lib"],
      ),
      isEmpty,
    );
    // Each name in fragments, so this file does not hold the pattern.
    final demoNames = <String>[
      "Item"
          "Payload",
      "Calendar"
          "Item",
      "Har"
          "bor",
      "Mock"
          "CalendarApi",
      "CalendarApi"
          "Source",
    ].join("|");
    expect(
      grepLines(demoNames, <String>["lib/calendar_kit", "test/calendar_kit"]),
      isEmpty,
    );
    final literals = <String>[];
    for (final path in trackedDartFiles("lib/calendar_kit")) {
      final lines = File(path).readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains(
              "Color("
              "0x",
            ) ||
            lines[i].contains("Cubic(")) {
          literals.add("$path:${i + 1}: ${lines[i].trim()}");
        }
      }
    }
    expect(literals, isEmpty);
  });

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
  });

  test("KD3 the demo declares none of the entry form's or the styled "
      "builders' parts the kit takes over, and reaches the kit's openers, "
      "builders, schema delegate and workspace", () {
    // The demo's widget names in fragments, so this file does not hold the
    // names KD2 searches for.
    final result = Process.runSync("git", <String>[
      "grep",
      "-nE",
      "^(abstract |base |final |sealed |interface )*class "
          "(_ItemForm|_ItemFormState|_KeyboardInset|"
          "Har"
          "borBlock|"
          "Har"
          "borChip|ItemCard|_BlockLinesDelegate)( |<)",
      "--",
      "demos/workspace_calendar/lib",
    ]);
    expect(result.stdout, isEmpty);
    expect(result.exitCode, 1, reason: "${result.stderr}");
    const src = "demos/workspace_calendar/lib/src";
    const reached = <String, String>{
      "showCalendarEntryCreateForm": "$src/item_form.dart",
      "showCalendarEntryEditForm": "$src/item_form.dart",
      "showCalendarEntryDetails": "$src/item_form.dart",
      "CalendarKitEntryBuilders": "$src/item_builders.dart",
      "CalendarSchemaFormDelegate": "$src/item_form.dart",
      "CalendarWorkspace": "$src/workspace_calendar_example.dart",
    };
    final missing = <String>[];
    for (final MapEntry(key: name, value: path) in reached.entries) {
      final count = Process.runSync("git", <String>[
        "grep",
        "-c",
        name,
        "--",
        path,
      ]);
      expect(count.exitCode, anyOf(0, 1), reason: "${count.stderr}");
      if (count.exitCode != 0) {
        missing.add("$name in $path");
      }
    }
    expect(missing, isEmpty);
  });

  test("KD4 the demo's screen holds no calendar composition of its own: no "
      "calendar widget or state of the demo's, and no handler of the "
      "calendar's taps, creates, moves, edits or deletes", () {
    final result = Process.runSync("git", <String>[
      "grep",
      "-nE",
      r"class _WorkspaceCalendar(State)?\b|onEntryTap:|onCreateRange:|"
          r"onMoveRequest:|onEditRequest:|onDeleteRequest:",
      "--",
      "demos/workspace_calendar/lib",
    ]);
    expect(result.stdout, isEmpty);
    expect(result.exitCode, 1, reason: "${result.stderr}");
  });

  test("KR2 the README's kit section holds one Workspace paragraph naming "
      "the workspace and its controller and what an app supplies to them, "
      "and its last paragraph points at the demo as the reference app", () {
    expect(
      workspaceGapsOf(
        kitSectionParagraphs(File("README.md").readAsLinesSync()),
      ),
      isEmpty,
    );
  });

  test("KA1 each Dart file of the kit and of its tests is plain ASCII", () {
    final result = Process.runSync("git", <String>[
      "ls-files",
      "--cached",
      "--others",
      "--exclude-standard",
      "--",
      "lib/calendar_kit",
      "test/calendar_kit",
    ]);
    expect(result.exitCode, 0, reason: "${result.stderr}");
    final paths = <String>[
      for (final line in (result.stdout as String).split("\n"))
        if (line.trim().endsWith(".dart")) line.trim(),
    ];
    // Setup sanity: the listing reaches both directories.
    expect(paths, contains(barrelPath));
    expect(paths, contains("test/calendar_kit/calendar_kit_test.dart"));
    final offenders = <String>[];
    for (final path in paths) {
      final bytes = File(path).readAsBytesSync();
      var line = 1;
      for (final byte in bytes) {
        if (byte > 0x7F) {
          offenders.add("$path:$line");
          break;
        }
        if (byte == 0x0A) {
          line++;
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test("KR1 the zone script runs the kit's tests beside the scheduling "
      "and calendar modules' when given no test arguments", () {
    expect(
      File("tool/test_calendar_in_zone.sh").readAsLinesSync(),
      contains("  set -- test/scheduling test/calendar test/calendar_kit"),
    );
  });

  test("KR3 the README's kit section holds one Recurrence paragraph after "
      "the Workspace paragraph and before the last, naming the repeat "
      "field, its value and summary, the scope choice and the repeat "
      "icon", () {
    final paragraphs = kitSectionParagraphs(
      File("README.md").readAsLinesSync(),
    );
    final recurrence = <int>[
      for (var index = 0; index < paragraphs.length; index++)
        if (paragraphs[index].startsWith("**Recurrence.**")) index,
    ];
    expect(recurrence, hasLength(1));
    final workspace = paragraphs.indexWhere((paragraph) {
      return paragraph.startsWith("**Workspace.**");
    });
    expect(recurrence.single, greaterThan(workspace));
    expect(recurrence.single, lessThan(paragraphs.length - 1));
    final text = paragraphs[recurrence.single];
    for (final name in <String>[
      "`offersRepeat",
      "`seriesHorizonDays`",
      "`CalendarRepeatField`",
      "`CalendarRepeat`",
      "`showCalendarEditScopeChoice`",
      "`calendarRecurrenceSummaryOf`",
      "repeatIcon`",
    ]) {
      expect(text, contains(name));
    }
  });

  test("KG1 the kit's rule, AGENTS.md and the delivery profile name the "
      "repeat field, its value and summary and the edit-scope choice", () {
    final rule = File(".claude/rules/calendar-kit.md").readAsLinesSync();
    final foundation = rule.singleWhere((line) {
      return line.startsWith("| Foundation |");
    });
    expect(foundation, contains("`CalendarRepeat`"));
    expect(foundation, contains("`calendarRecurrenceSummaryOf`"));
    final material = rule.singleWhere((line) {
      return line.startsWith("| Material |");
    });
    expect(material, contains("`CalendarRepeatField`"));
    expect(material, contains("`showCalendarEditScopeChoice`"));
    expect(
      rule.join(" ").replaceAll(RegExp(r"\s+"), " "),
      contains(
        "`dialogMotion` for the delete confirmation and the edit-scope "
        "choice",
      ),
    );
    final kitBullet = File("AGENTS.md").readAsLinesSync().singleWhere((line) {
      return line.startsWith("- **calendar_kit**");
    });
    expect(kitBullet, contains("`CalendarRepeatField`"));
    expect(kitBullet, contains("`showCalendarEditScopeChoice`"));
    final profile =
        jsonDecode(File("doc/agents/delivery-profile.json").readAsStringSync())
            as Map<String, Object?>;
    final vocabulary = jsonEncode(profile)
        .split(
          "lib/calendar_kit/, the "
          "calendar kit",
        )
        .last;
    expect(vocabulary, contains("repeat field"));
    expect(vocabulary, contains("scope choice"));
  });

  test("KG2 the changelog's 0.0.36 section ends with the recurrence item, "
      "naming what it adds", () {
    final lines = File("CHANGELOG.md").readAsLinesSync();
    final start = lines.indexOf("## 0.0.36");
    final end = lines.indexWhere((line) {
      return line.startsWith("## ");
    }, start + 1);
    final section = lines.sublist(start + 1, end).join("\n");
    final last = section.split("\n- ").last;
    expect(
      last,
      startsWith("Added recurrence to the calendar kit and the calendar"),
    );
    for (final name in <String>[
      "`CalendarRepeat`",
      "`CalendarRepeatField`",
      "`showCalendarEditScopeChoice`",
      "`calendarRecurrenceSummaryOf`",
      "`offersRepeat`",
      "`seriesHorizonDays`",
      "`CalendarThemeData.repeatIcon`",
      "`CalendarLocalizations.repeatingEntryLabel`",
      "refused series write",
    ]) {
      expect(last, contains(name));
    }
  });
}
