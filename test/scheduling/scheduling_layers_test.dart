/// The scheduling module's files: what each imports, the names its barrel
/// shows and how a host builds on each, the package barrel's export of that
/// barrel, the statics that hold the helpers' bodies, the imports of its
/// tests, and the classes and docs of the checks a release build runs.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'class_source.dart';

/// The module barrel, from the package root, where `flutter test` runs.
const String barrelPath = "lib/scheduling/scheduling.dart";

/// The module's layers, each a directory of lib/scheduling/, in the order
/// their files import up.
const List<String> layers = <String>["dates", "entries", "policy", "store"];

/// The first directory under lib/scheduling/ or test/scheduling/ of
/// [path], a path from the package root.
String layerOf(String path) {
  return path.split("/")[2];
}

/// The module's Dart files, the barrel included. Checks that the list
/// holds a file of each layer, so no check passes on an empty module.
List<String> schedulingFiles() {
  final files = trackedDartFiles("lib/scheduling");
  expect(<String>{
    for (final file in files)
      if (file != barrelPath) layerOf(file),
  }, containsAll(layers));
  return files;
}

/// The 33 helpers [CalendarDates] offers as public statics.
const Set<String> calendarDatesStatics = <String>{
  "defaultSlotMinutes",
  "slotMinuteChoices",
  "minutesPerDay",
  "dateOnly",
  "addDays",
  "addMonths",
  "daysBetween",
  "weekdayColumn",
  "dayNumber",
  "weekdayColumnOfDay",
  "shownDayNear",
  "nextShownDay",
  "shownDaysOfWeek",
  "dateOfDayNumber",
  "inZone",
  "loadedZones",
  "isDayStart",
  "minuteOfDay",
  "endMinuteOfDay",
  "wallMinuteOf",
  "endWallMinuteOf",
  "timeAtWallMinute",
  "endAtWallMinute",
  "rangeEndAtWallMinute",
  "repeatedStretchOf",
  "clockGoesBackOn",
  "isLaterOccurrence",
  "firstWallMinuteNotBefore",
  "lastWallMinuteNotAfter",
  "lastDayNumberOf",
  "wallSpanOf",
  "pieceOn",
  "isoDate",
  "isoTime",
};

/// The overlap rule's statics on `NoOverlapsPolicy`.
const Set<String> overlapStatics = <String>{
  "entriesShareTime",
  "rangeSharesTime",
  "timesOverlap",
};

/// A class declaration at the start of a line: its modifiers, and its name.
final RegExp classDeclaration = RegExp(
  r"^((?:(?:abstract|base|final|interface|sealed)\s+)*)class\s+(\w+)",
  multiLine: true,
);

/// The index of the [close] bracket that matches the [open] bracket of
/// [source] at [at].
int matchingBracket(String source, int at, String open, String close) {
  var depth = 0;
  for (var index = at; index < source.length; index++) {
    if (source[index] == open) {
      depth++;
    } else if (source[index] == close) {
      depth--;
      if (depth == 0) {
        return index;
      }
    }
  }
  fail("No $close matches the $open at $at");
}

/// The static members [body], a class body without comments, declares at
/// its own depth: each one's name, and its body for a method, null for a
/// constant or field.
Map<String, String?> staticsOf(String body) {
  final statics = <String, String?>{};
  final declaration = RegExp(
    r"^  static\s+(?:const\s+|final\s+)?"
    r".*?\b([A-Za-z_]\w*)(?:<[^>]*>)?\s*(\(|=)",
    multiLine: true,
  );
  for (final match in declaration.allMatches(body)) {
    final name = match.group(1)!;
    if (match.group(2) == "=") {
      statics[name] = null;
      continue;
    }
    final close = matchingBracket(body, match.end - 1, "(", ")");
    final open = body.indexOf("{", close);
    statics[name] = body.substring(
      open + 1,
      matchingBracket(body, open, "{", "}"),
    );
  }
  return statics;
}

/// The callee of [body], a method body, where the body is one `return` of
/// one call whose arguments call nothing: the called name without its
/// qualifier. Null for any other body.
String? forwardedCallOf(String body) {
  final match = RegExp(
    r"^\s*return\s+(?:[A-Za-z_]\w*\.)*([A-Za-z_]\w*)\s*\(([^()]*)\)\s*;\s*$",
  ).firstMatch(body);
  return match?.group(1);
}

/// The members of the class [name] declares in [source] whose bodies throw
/// an `ArgumentError`: each one's declaration line, trimmed, and its doc
/// comment, its `///` lines above it past its annotation lines, joined by
/// single spaces. A member starts at a line of the class body's own depth,
/// two spaces in, and runs to the next such line.
List<({String declaration, String doc})> throwingMembersOf(
  String source,
  String name,
) {
  final lines = source.replaceAll("\r\n", "\n").split("\n");
  final start = lines.indexWhere((line) {
    return RegExp("^(?:[a-z]+\\s+)*class $name\\b").hasMatch(line);
  });
  expect(start, isNot(-1), reason: name);
  final end = lines.indexWhere((line) {
    return line == "}";
  }, start);
  final members = <({String declaration, String doc})>[];
  ({String declaration, String doc})? current;
  var throws = false;
  for (var index = start + 1; index < end; index++) {
    final line = lines[index];
    if (RegExp(r"^  [^\s/}@)]").hasMatch(line)) {
      if (current != null && throws) {
        members.add(current);
      }
      var at = index - 1;
      while (lines[at].trimLeft().startsWith("@")) {
        at--;
      }
      final doc = <String>[];
      while (lines[at].trimLeft().startsWith("///")) {
        doc.insert(0, lines[at].trimLeft().substring(3).trim());
        at--;
      }
      current = (declaration: line.trim(), doc: doc.join(" "));
      throws = false;
    }
    if (line.contains("throw ArgumentError")) {
      throws = true;
    }
  }
  if (current != null && throws) {
    members.add(current);
  }
  return members;
}

void main() {
  test("SY1 each file imports, of packages, only Flutter's foundation and, "
      "in lib/scheduling/dates/calendar_dates.dart alone, "
      "package:timezone/timezone.dart, of dart:ui only Color, and nothing of "
      "the calendar, board, sliver_tree or sectioned_sliver_list modules, "
      "nor the package barrel", () {
    const outside = <String>[
      "lib/calendar/",
      "lib/board/",
      "lib/sliver_tree/",
      "lib/sectioned_sliver_list/",
    ];
    for (final path in schedulingFiles()) {
      final source = File(path).readAsStringSync();
      for (final uri in directiveUris(source)) {
        if (uri.startsWith("dart:")) {
          continue;
        }
        if (Uri.parse(uri).hasScheme) {
          expect(
            <String>{
              "package:flutter/foundation.dart",
              if (path == "lib/scheduling/dates/calendar_dates.dart")
                "package:timezone/timezone.dart",
            },
            contains(uri),
            reason: path,
          );
          continue;
        }
        final target = Uri.parse(path).resolve(uri).path;
        expect(target, isNot("lib/widgets_extended.dart"), reason: path);
        for (final module in outside) {
          expect(target, isNot(startsWith(module)), reason: "$path: $uri");
        }
      }
      for (final match in RegExp(
        r"""^\s*import\s+['"]dart:ui['"]([^;]*);""",
        multiLine: true,
      ).allMatches(source)) {
        expect(match.group(1)!.trim(), "show Color", reason: path);
      }
    }
  });

  test("SY2 each file imports the module's files only from its own layer "
      "and the layers before it, and never the barrel", () {
    for (final path in schedulingFiles()) {
      if (path == barrelPath) {
        continue;
      }
      final layer = layerOf(path);
      expect(layers, contains(layer), reason: path);
      for (final uri in directiveUris(File(path).readAsStringSync())) {
        if (Uri.parse(uri).hasScheme) {
          continue;
        }
        final target = Uri.parse(path).resolve(uri).path;
        expect(target, isNot(barrelPath), reason: "$path: $uri");
        expect(target, startsWith("lib/scheduling/"), reason: "$path: $uri");
        expect(
          layers.indexOf(layerOf(target)),
          inInclusiveRange(0, layers.indexOf(layer)),
          reason: "$path: $uri",
        );
      }
    }
  });

  test("SY3 the barrel exports each file by name, the shown names of each "
      "file exactly those of the module's public surface; and the package "
      "barrel exports the barrel", () {
    schedulingFiles();
    final source = File(barrelPath).readAsStringSync();
    final exports = exportsOf(source, barrelPath);
    // Every directive the barrel holds was read.
    expect(exports, hasLength(directiveUris(source).length));
    expect(
      <String, Set<String>?>{
        for (final export in exports) export.path: export.shown?.toSet(),
      },
      <String, Set<String>>{
        "lib/scheduling/dates/calendar_availability.dart": <String>{
          "CalendarAvailability",
          "CalendarDatedHours",
          "CalendarExtraHours",
          "CalendarHoliday",
          "CalendarRepeatingHours",
          "CalendarTimeOff",
          "CalendarWeeklyHours",
        },
        "lib/scheduling/dates/calendar_dates.dart": <String>{
          "CalendarDates",
          "CalendarDayHours",
          "CalendarHourLabelFormat",
          "CalendarMonthGrid",
          "CalendarWeekdaySet",
          "Location",
        },
        "lib/scheduling/dates/calendar_recurrence.dart": <String>{
          "CalendarDailyRecurrence",
          "CalendarMonthlyRecurrence",
          "CalendarMonthlyWeekdayRecurrence",
          "CalendarRecurrenceEnd",
          "CalendarRecurrenceRule",
          "CalendarWeeklyRecurrence",
          "CalendarYearlyRecurrence",
        },
        "lib/scheduling/entries/calendar_data_source.dart": <String>{
          "CalendarAllChanged",
          "CalendarAvailabilityChanged",
          "CalendarAvailabilityDaysChanged",
          "CalendarAvailabilitySource",
          "CalendarDataSource",
          "CalendarDaysChanged",
          "CalendarEntryPut",
          "CalendarEntryRemoved",
          "CalendarSeriesPut",
          "CalendarSeriesRemoved",
          "CalendarSourceAvailability",
          "CalendarSourceChange",
          "CalendarZonedAvailabilityDaysChanged",
          "CalendarZonedAvailabilitySource",
          "CalendarZonedDataSource",
          "CalendarZonedDaysChanged",
          "CalendarZonedRead",
          "CalendarZonedSeriesSource",
          "CalendarZonedSeriesSourceWrite",
        },
        "lib/scheduling/entries/calendar_entry.dart": <String>{
          "CalendarCreateRange",
          "CalendarEntry",
        },
        "lib/scheduling/entries/calendar_occurrence.dart": <String>{
          "CalendarOccurrenceChange",
          "CalendarOccurrenceKey",
        },
        "lib/scheduling/entries/calendar_resource.dart": <String>{
          "CalendarResource",
        },
        "lib/scheduling/entries/calendar_schedule.dart": <String>{
          "CalendarSchedule",
        },
        "lib/scheduling/entries/calendar_series.dart": <String>{
          "CalendarSeries",
        },
        "lib/scheduling/policy/availability_rules.dart": <String>{
          "CalendarAvailabilityRule",
          "CalendarBookingWindow",
          "CalendarBookingWindowRule",
          "CalendarScheduleClosed",
          "CalendarScheduleTooFar",
          "CalendarScheduleTooSoon",
          "CalendarScheduleUnavailable",
        },
        "lib/scheduling/policy/booking.dart": <String>{
          "CalendarBookedEntries",
          "CalendarBookingAnswer",
          "CalendarBookingRange",
          "CalendarBookingReader",
          "CalendarScheduleUnreadDays",
          "CalendarScheduleWarning",
          "CalendarStartLimits",
        },
        "lib/scheduling/policy/booking_rules.dart": <String>{
          "CalendarBufferRule",
          "CalendarCapacityRule",
          "CalendarScheduleBufferRefused",
          "CalendarScheduleCapacityRefused",
        },
        "lib/scheduling/policy/edit_policy.dart": <String>{
          "CalendarBookingAsk",
          "CalendarBookingRule",
          "CalendarChange",
          "CalendarEditPolicy",
          "CalendarNow",
          "CalendarOverlapCandidate",
          "CalendarOverlapRule",
          "CalendarResizeEdges",
          "CalendarStartAsk",
          "DayLimitPolicy",
          "NoOverlapsPolicy",
          "NoResourceOverlapsPolicy",
          "UnrestrictedEditPolicy",
        },
        "lib/scheduling/policy/edit_rules.dart": <String>{
          "CalendarEarliestStart",
          "CalendarEditRules",
        },
        "lib/scheduling/policy/history_lock_policy.dart": <String>{
          "HistoryLockPolicy",
        },
        "lib/scheduling/policy/schedule_check.dart": <String>{
          "CalendarScheduleCheck",
          "CalendarScheduleOptions",
        },
        "lib/scheduling/policy/schedule_problem.dart": <String>{
          "CalendarScheduleAllDayNotAllowed",
          "CalendarScheduleBeforeEarliest",
          "CalendarScheduleEndInPast",
          "CalendarScheduleEndNotAfterStart",
          "CalendarScheduleEndSkipped",
          "CalendarScheduleKindKept",
          "CalendarScheduleLocked",
          "CalendarScheduleOutsideHours",
          "CalendarScheduleOverlapRefused",
          "CalendarSchedulePastDay",
          "CalendarScheduleProblem",
          "CalendarScheduleRefused",
          "CalendarScheduleSpansDays",
          "CalendarScheduleStartKept",
          "CalendarScheduleStartSkipped",
          "CalendarScheduleTooManyDays",
        },
        "lib/scheduling/store/caching_calendar_store.dart": <String>{
          "CachingCalendarStore",
        },
        "lib/scheduling/store/calendar_conflict_report.dart": <String>{
          "CalendarConflictQuery",
          "CalendarConflictReport",
          "CalendarEntryConflict",
        },
        "lib/scheduling/store/calendar_series_template.dart": <String>{
          "CalendarSeriesEdit",
          "CalendarSeriesTemplate",
        },
        "lib/scheduling/store/calendar_series_write.dart": <String>{
          "CalendarEditScope",
          "CalendarOccurrenceCheck",
          "CalendarOccurrenceDelete",
          "CalendarOccurrenceDeleteOptions",
          "CalendarOccurrenceEdit",
          "CalendarOccurrenceEditOptions",
          "CalendarSeriesRules",
          "CalendarSeriesWrite",
        },
        "lib/scheduling/store/calendar_slot_search.dart": <String>{
          "CalendarSlot",
          "CalendarSlotQuery",
          "CalendarSlotSearch",
          "CalendarStoreSlotSearch",
        },
        "lib/scheduling/store/calendar_store.dart": <String>{
          "CalendarEntryReader",
          "CalendarHoursException",
          "CalendarLoadStatus",
          "CalendarOccurrenceMissingException",
          "CalendarSeriesRefusedException",
          "CalendarShownEntry",
          "CalendarStaleDays",
          "CalendarStore",
          "CalendarStoreConflictReport",
          "CalendarStoreException",
          "CalendarWritePendingException",
          "compareCalendarEntries",
        },
        "lib/scheduling/store/memory_calendar_store.dart": <String>{
          "CalendarEntryChanged",
          "CalendarSeriesChanged",
          "MemoryCalendarStore",
        },
      },
    );

    // The calendar barrel's show brings every name to the package barrel
    // without this export, so no compiled read of the package barrel sees
    // it go.
    final package = File("lib/widgets_extended.dart").readAsStringSync();
    expect(package, contains("export 'scheduling/scheduling.dart';"));
  });

  test("SY4 the barrel's show clauses name no CalendarEntryTime", () {
    schedulingFiles();
    final exports = exportsOf(File(barrelPath).readAsStringSync(), barrelPath);
    final entries = <List<String>?>[
      for (final export in exports)
        if (export.path == "lib/scheduling/entries/calendar_entry.dart")
          export.shown,
    ];
    // The barrel shows the entry's file, by name.
    expect(entries, hasLength(1));
    expect(entries.single, contains("CalendarEntry"));
    for (final export in exports) {
      expect(
        export.shown,
        isNot(contains("CalendarEntryTime")),
        reason: export.path,
      );
    }
  });

  test("SY5 each class the barrel shows says how a host builds on it: the "
      "reader, the stores, the edit policy, the schedule problem, the store "
      "exception and the source change bases, the data source an "
      "interface, and every other class final or sealed; and each function "
      "or constant it shows names the calendar", () {
    final files = schedulingFiles();
    const bases = <String>{
      "CalendarEntryReader",
      "CalendarStore",
      "MemoryCalendarStore",
      "CachingCalendarStore",
      "CalendarEditPolicy",
      "CalendarScheduleProblem",
      "CalendarStoreException",
      "CalendarSourceChange",
      "CalendarResource",
      "CalendarBookingReader",
      "CalendarBookingRule",
      "CalendarScheduleWarning",
      "CalendarDatedHours",
      "CalendarSlotSearch",
      "CalendarConflictReport",
      "CalendarRecurrenceRule",
      "CalendarSeriesTemplate",
    };
    const interfaces = <String>{
      "CalendarDataSource",
      "CalendarAvailabilitySource",
      "CalendarZonedDataSource",
      "CalendarZonedAvailabilitySource",
      "CalendarZonedSeriesSource",
    };
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...export.shown!,
    };
    final mixinDeclaration = RegExp(
      r"^((?:base\s+)?)mixin\s+(\w+)",
      multiLine: true,
    );
    final otherDeclaration = RegExp(
      r"^(?:enum|typedef|extension\s+type)\s+(\w+)"
      r"|^(?:const|final)\s+(?:[\w<>?, ]+\s+)?(\w+)\s*="
      r"|^[A-Za-z][\w<>?, ]*\s+(\w+)(?:<[^>(]*>)?\(",
      multiLine: true,
    );
    final declared = <String>{};
    final kindOf = <String, String>{};
    final functionsAndConstants = <String>{};
    for (final file in files) {
      final source = File(file).readAsStringSync();
      for (final match in classDeclaration.allMatches(source)) {
        final name = match.group(2)!;
        declared.add(name);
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
      for (final match in mixinDeclaration.allMatches(source)) {
        final name = match.group(2)!;
        declared.add(name);
        if (match.group(1)!.isNotEmpty) {
          kindOf[name] = "base";
        }
      }
      for (final match in otherDeclaration.allMatches(source)) {
        final name = (match.group(1) ?? match.group(2) ?? match.group(3))!;
        declared.add(name);
        if (match.group(1) == null) {
          functionsAndConstants.add(name);
        }
      }
    }
    // The names the dates layer re-exports from package:timezone, which
    // the barrel shows and the module does not declare.
    const datesPath = "lib/scheduling/dates/calendar_dates.dart";
    final foreign = <String>{
      for (final export in exportsOf(
        File(datesPath).readAsStringSync(),
        datesPath,
      ))
        if (export.path == "timezone/timezone.dart") ...export.shown!,
    };
    expect(foreign, contains("Location"));
    // Every other name the barrel shows has a declaration the scan reads,
    // and the scan reads a class of each kind.
    expect(shown.difference(foreign).difference(declared), isEmpty);
    expect(
      kindOf.keys,
      containsAll(<String>{
        ...bases,
        ...interfaces,
        "CalendarEntry",
        "CalendarStoreException",
      }),
    );
    expect(<String, String>{
      for (final name in shown)
        if (kindOf.containsKey(name) &&
            kindOf[name] !=
                (bases.contains(name)
                    ? "base"
                    : interfaces.contains(name)
                    ? "interface"
                    : "closed"))
          name: kindOf[name]!,
    }, isEmpty);
    // The scan reads a function the barrel shows.
    expect(functionsAndConstants, contains("compareCalendarEntries"));
    expect(<String>{
      for (final name in shown)
        if (functionsAndConstants.contains(name) &&
            !name.toLowerCase().contains("calendar"))
          name,
    }, isEmpty);
  });

  test("SY6 no file under lib/scheduling names what the demo owns", () {
    final demoNames = RegExp(
      r"CalendarSettings|hoursErrorsOf|lockErrorsOf|\berrorsOf\b|"
      r"validateItemJson|ItemPayload|Harbor|[Ww]orkspace|Show all items|"
      r"Fit to screen",
    );
    for (final path in schedulingFiles()) {
      final source = File(path).readAsStringSync();
      expect(
        <String>[
          for (final match in demoNames.allMatches(source)) match.group(0)!,
        ],
        isEmpty,
        reason: path,
      );
    }
  });

  test("SY7 the layers' tests and the helpers beside them import of the "
      "package only the scheduling module, and nothing of test/calendar", () {
    final files = <String>[
      for (final file in trackedDartFiles("test/scheduling"))
        if (layers.contains(layerOf(file)) ||
            file == "test/scheduling/dst_days.dart" ||
            file == "test/scheduling/zones.dart" ||
            file == "test/scheduling/class_source.dart")
          file,
    ];
    expect(<String>{
      for (final file in files)
        if (file.endsWith("_test.dart")) layerOf(file),
    }, containsAll(layers));
    expect(
      files,
      containsAll(<String>[
        "test/scheduling/dst_days.dart",
        "test/scheduling/zones.dart",
        "test/scheduling/class_source.dart",
      ]),
    );
    for (final path in files) {
      for (final uri in directiveUris(File(path).readAsStringSync())) {
        if (uri.startsWith("package:widgets_extended/")) {
          expect(
            uri,
            startsWith("package:widgets_extended/scheduling/"),
            reason: path,
          );
        } else if (!Uri.parse(uri).hasScheme) {
          expect(
            Uri.parse(path).resolve(uri).path,
            isNot(startsWith("test/calendar/")),
            reason: "$path: $uri",
          );
        }
      }
    }
  });

  group("SY8 the checks a release build runs", () {
    setUp(schedulingFiles);

    test("each class whose values a host gives checks them with a throw of "
        "an ArgumentError, and with no assert and no debug-only branch", () {
      const classes = <({String path, String name})>[
        (
          path: "lib/scheduling/dates/calendar_dates.dart",
          name: "CalendarWeekdaySet",
        ),
        (
          path: "lib/scheduling/dates/calendar_dates.dart",
          name: "CalendarDayHours",
        ),
        (
          path: "lib/scheduling/dates/calendar_dates.dart",
          name: "CalendarDates",
        ),
        (
          path: "lib/scheduling/policy/edit_policy.dart",
          name: "DayLimitPolicy",
        ),
        (
          path: "lib/scheduling/policy/edit_rules.dart",
          name: "CalendarEarliestStart",
        ),
        (
          path: "lib/scheduling/policy/edit_rules.dart",
          name: "CalendarEditRules",
        ),
        (
          path: "lib/scheduling/entries/calendar_data_source.dart",
          name: "CalendarDaysChanged",
        ),
        (
          path: "lib/scheduling/store/calendar_store.dart",
          name: "CalendarShownEntry",
        ),
        (
          path: "lib/scheduling/store/calendar_store.dart",
          name: "CalendarStaleDays",
        ),
        (
          path: "lib/scheduling/entries/calendar_entry.dart",
          name: "CalendarCreateRange",
        ),
        (
          path: "lib/scheduling/store/caching_calendar_store.dart",
          name: "CachingCalendarStore",
        ),
      ];
      final asserts = RegExp(r"\bassert\(");
      for (final (:path, :name) in classes) {
        final body = classBody(File(path).readAsStringSync(), name);
        expect(body, contains("throw ArgumentError"), reason: name);
        expect(body, isNot(contains("kDebugMode")), reason: name);
        // CalendarDayHours keeps slotCountOf's assert, of a method's
        // argument.
        expect(
          asserts.allMatches(body),
          hasLength(name == "CalendarDayHours" ? 1 : 0),
          reason: name,
        );
      }
    });

    test("the day checks build no DateTime of their own on a valid value "
        "but the one isDayStart builds", () {
      final dayChecks = <({String path, String declaration, bool dayStarts})>[
        (
          path: "lib/scheduling/policy/edit_rules.dart",
          declaration: "  CalendarEarliestStart(",
          dayStarts: true,
        ),
        (
          path: "lib/scheduling/entries/calendar_entry.dart",
          declaration: "  CalendarCreateRange({",
          dayStarts: true,
        ),
        (
          path: "lib/scheduling/entries/calendar_data_source.dart",
          declaration: "  CalendarDaysChanged(",
          dayStarts: false,
        ),
      ];
      for (final (:path, :declaration, :dayStarts) in dayChecks) {
        final body = constructorBody(path, declaration);
        expect(body, contains("throw ArgumentError"), reason: declaration);
        expect(body.contains("isDayStart("), dayStarts, reason: declaration);
        expect(body, isNot(contains("DateTime(")), reason: declaration);
      }
    });

    test("the doc of each check says it throws an [ArgumentError] in every "
        "build, and none says it asserts or runs in a debug build", () {
      const declarations = <String, List<String>>{
        "dates/calendar_dates.dart": <String>[
          "factory CalendarWeekdaySet.of(",
          "CalendarWeekdaySet startingOn(",
          "CalendarDayHours(",
          "static DateTime nextShownDay(",
        ],
        "entries/calendar_data_source.dart": <String>["CalendarDaysChanged("],
        "entries/calendar_entry.dart": <String>["CalendarCreateRange({"],
        "policy/edit_policy.dart": <String>["DayLimitPolicy("],
        "policy/edit_rules.dart": <String>[
          "CalendarEarliestStart(",
          "CalendarEditRules({",
          "CalendarEditRules<T> updated(",
        ],
        "store/calendar_store.dart": <String>[
          "CalendarShownEntry(",
          "CalendarStaleDays(",
        ],
        "store/caching_calendar_store.dart": <String>["CachingCalendarStore({"],
      };
      final collected = <String>[];
      for (final MapEntry(key: file, value: names) in declarations.entries) {
        final source = File("lib/scheduling/$file").readAsStringSync();
        for (final declaration in names) {
          final doc = docOf(source, declaration);
          final lower = doc.toLowerCase();
          if (!doc.contains("[ArgumentError]") ||
              !doc.contains("in every build") ||
              lower.contains("assert") ||
              lower.contains("debug build")) {
            collected.add("$file: $declaration");
          }
        }
      }
      expect(collected, isEmpty);
    });
  });

  test("SY9 CalendarDates and NoOverlapsPolicy declare exactly their "
      "public statics, which hold their bodies: no top-level declaration "
      "shares a name with one, and none but the two wall-minute statics "
      "only forwards to another declaration of the module", () {
    final sources = <String, String>{
      for (final path in schedulingFiles())
        path: withoutComments(File(path).readAsStringSync()),
    };
    final dates = staticsOf(
      classBody(
        File("lib/scheduling/dates/calendar_dates.dart").readAsStringSync(),
        "CalendarDates",
      ),
    );
    final overlap = staticsOf(
      classBody(
        File("lib/scheduling/policy/edit_policy.dart").readAsStringSync(),
        "NoOverlapsPolicy",
      ),
    );
    expect(<String>{
      for (final name in dates.keys)
        if (!name.startsWith("_")) name,
    }, calendarDatesStatics);
    expect(
      <String>{
        for (final name in dates.keys)
          if (name.startsWith("_")) name,
      },
      <String>{"_instantAtWallMinute"},
    );
    expect(overlap.keys.toSet(), overlapStatics);
    // A declaration at a line's start, outside every class: a function,
    // a getter or a variable of the name.
    final allSource = sources.values.join("\n");
    for (final name in <String>{...calendarDatesStatics, ...overlapStatics}) {
      expect(
        RegExp(
          "^(?![\\s/}@]).*[\\s)?>]$name\\s*(?:<[^>\\n]*>)?\\s*(?:\\(|=)",
          multiLine: true,
        ).hasMatch(allSource),
        isFalse,
        reason: name,
      );
    }
    // The names of the functions and methods the module declares: a type
    // and a name before a parameter list, at a line's start, where no
    // statement's keyword stands for the type.
    final declaredFunctions = <String>{
      for (final match in RegExp(
        r"^\s*(?:static\s+)?"
        r"(?!(?:return|throw|await|yield|else|new|const|final|var|case)\b)"
        r"(?:[\w<>?,\[\]]+|\([^)\n]*\))\??\s+([A-Za-z_]\w*)"
        r"\s*(?:<[^>()\n]*>)?\s*\(",
        multiLine: true,
      ).allMatches(allSource))
        match.group(1)!,
    };
    expect(
      declaredFunctions,
      containsAll(<String>{"_instantAtWallMinute", "daysInMonth"}),
    );
    expect(declaredFunctions, isNot(contains("DateTime")));
    final forwards = <String, String>{
      for (final MapEntry(key: name, value: body) in <String, String?>{
        ...dates,
        ...overlap,
      }.entries)
        if (!name.startsWith("_") &&
            body != null &&
            declaredFunctions.contains(forwardedCallOf(body)))
          name: forwardedCallOf(body)!,
    };
    // The two wall-minute statics are one call of the instant they share,
    // which the reading of the bodies finds.
    expect(forwards, <String, String>{
      "timeAtWallMinute": "_instantAtWallMinute",
      "endAtWallMinute": "_instantAtWallMinute",
    });
  });
  test("SY10 only calendar_dates.dart imports package:timezone, and nothing "
      "imports its data", () {
    const importer = "lib/scheduling/dates/calendar_dates.dart";
    const barrels = <String>[
      "lib/scheduling/scheduling.dart",
      "lib/calendar/calendar.dart",
      "lib/widgets_extended.dart",
    ];
    const timezoneUri = "package:timezone/timezone.dart";
    final files = trackedDartFiles("lib");
    expect(files, containsAll(<String>[importer, ...barrels]));
    var imports = 0;
    final foreign = RegExp(
      r"package:timezone/(?:data/|browser\.dart|standalone\.dart)",
    );
    for (final path in files) {
      final source = File(path).readAsStringSync();
      final importing = directiveUris(source).contains(timezoneUri);
      if (importing) {
        imports++;
        expect(path, importer);
      }
      expect(foreign.hasMatch(source), isFalse, reason: path);
    }
    expect(imports, 1);
    for (final barrel in barrels) {
      expect(
        File(barrel).readAsStringSync(),
        isNot(contains("package:timezone")),
        reason: barrel,
      );
    }
  });

  test("SY11 a device-path helper keeps its body after its guard", () {
    const guards = <String, String>{
      "dateOnly": "if (date is TZDateTime) {",
      "addDays": "if (date is TZDateTime) {",
      "addMonths": "if (date is TZDateTime) {",
      "isDayStart": "if (time is TZDateTime) {",
      "rangeEndAtWallMinute": "if (start is TZDateTime) {",
      "isLaterOccurrence": "if (time is TZDateTime) {",
      "firstWallMinuteNotBefore": "if (time is TZDateTime) {",
      "lastWallMinuteNotAfter": "if (time is TZDateTime) {",
      "dateOfDayNumber": "if (zone != null) {",
      "_instantAtWallMinute":
          "final location = zone ?? (from is TZDateTime ? from.location : null); if (location != null) {",
    };
    const deviceBodies = <String, String>{
      "dateOnly": "return DateTime(date.year, date.month, date.day);",
      "addDays": "return DateTime(date.year, date.month, date.day + days);",
      "addMonths":
          "final first = DateTime(date.year, date.month + months); final day "
          "= math.min(date.day, daysInMonth(first.year, first.month)); return "
          "DateTime(first.year, first.month, day);",
      "isDayStart":
          "refusePlainUtc(time); return time == DateTime(time.year, "
          "time.month, time.day);",
      "rangeEndAtWallMinute":
          "refusePlainUtc(start, \"start\"); final moved = start.add(Duration(minutes: wall - "
          "wallMinuteOf(start))); if (moved.isAfter(start) && "
          "wallMinuteOf(moved) <= wallMinuteOf(start) && moved.timeZoneOffset "
          "< moved.subtract(const Duration(minutes: 1)).timeZoneOffset) { "
          "return moved; } return endAtWallMinute(wall, from: from);",
      "isLaterOccurrence":
          "refusePlainUtc(time); final minute = time.subtract( "
          "Duration( seconds: time.second, "
          "milliseconds: time.millisecond, microseconds: time.microsecond, ), "
          "); return minute != timeAtWallMinute(wallMinuteOf(time));",
      "firstWallMinuteNotBefore":
          "refusePlainUtc(time); var wall = wallMinuteOf(time); while (!(timeAtWallMinute(wall - 1, "
          "from: from)?.isBefore(time) ?? true)) { wall--; } while "
          "(timeAtWallMinute(wall, from: from)?.isBefore(time) ?? true) { "
          "wall++; } return wall;",
      "lastWallMinuteNotAfter":
          "refusePlainUtc(time); DateTime? endAt(int wall) { return start == null ? "
          "endAtWallMinute(wall, from: from) : rangeEndAtWallMinute(start, "
          "wall, from: from); } var wall = endWallMinuteOf(time); while "
          "(!(endAt(wall + 1)?.isAfter(time) ?? true)) { wall++; } while "
          "(endAt(wall)?.isAfter(time) ?? true) { wall--; } return wall;",
      "dateOfDayNumber":
          "final utc = DateTime.fromMillisecondsSinceEpoch( day * "
          "Duration.millisecondsPerDay, isUtc: true, ); return "
          "DateTime(utc.year, utc.month, utc.day);",
      "_instantAtWallMinute":
          "final minute = wall % minutesPerDay; final day = (wall - minute) "
          "~/ minutesPerDay; final date = dateOfDayNumber(day); final hour = "
          "minute ~/ 60; final ofHour = minute % 60; bool reads(DateTime "
          "time) { return time.year == date.year && time.month == date.month "
          "&& time.day == date.day && time.hour == hour && time.minute == "
          "ofHour; } final time = minute == 0 ? date : DateTime(date.year, "
          "date.month, date.day, hour, ofHour); if (!reads(time)) { return "
          "end && minute == 0 ? date : null; } final fall = "
          "_deviceFallAround(day); if (fall == 0) { return time; } final "
          "change = Duration(milliseconds: fall); DateTime? earliest; "
          "DateTime? latest; for (final candidate "
          "in <DateTime>[ time.subtract(change), time, time.add(change), ]) { "
          "if (reads(candidate)) { earliest ??= candidate; latest = "
          "candidate; } } final fromHere = from?.toLocal(); if (fromHere != "
          "null) { final fromDay = dayNumber(fromHere); if ((fromDay == day "
          "|| end && minute == 0 && fromDay == day - 1) && "
          "isLaterOccurrence(fromHere)) { return latest; } } return earliest;",
    };
    final statics = staticsOf(
      classBody(
        File("lib/scheduling/dates/calendar_dates.dart").readAsStringSync(),
        "CalendarDates",
      ),
    );
    for (final MapEntry(key: name, value: guard) in guards.entries) {
      final body = statics[name]!.replaceAll(RegExp(r"\s+"), " ").trim();
      expect(body, startsWith(guard), reason: name);
      final close = matchingBracket(body, guard.length - 1, "{", "}");
      expect(
        body.substring(close + 1).trim(),
        deviceBodies[name],
        reason: name,
      );
    }
  });

  test("SY12 the store exception and the source change are abstract base "
      "classes, so a host declares its own refusals and changes", () {
    const files = <String, String>{
      "CalendarStoreException": "lib/scheduling/store/calendar_store.dart",
      "CalendarSourceChange":
          "lib/scheduling/entries/calendar_data_source.dart",
    };
    // Each name's declarations, by their modifiers, so a missing or a
    // second declaration fails as a wrong one does.
    expect(
      <String, List<String>>{
        for (final MapEntry(key: name, value: path) in files.entries)
          name: <String>[
            for (final match in classDeclaration.allMatches(
              File(path).readAsStringSync(),
            ))
              if (match.group(2) == name)
                match.group(1)!.trim().split(RegExp(r"\s+")).join(" "),
          ],
      },
      <String, List<String>>{
        "CalendarStoreException": <String>["abstract base"],
        "CalendarSourceChange": <String>["abstract base"],
      },
    );
  });

  test("SY14 the read model is an abstract base class, which the store "
      "extends with ChangeNotifier", () {
    const path = "lib/scheduling/store/calendar_store.dart";
    final source = withoutComments(File(path).readAsStringSync());
    // Each name's declarations, by their modifiers, so a missing or a
    // second declaration fails as a wrong one does.
    expect(
      <String, List<String>>{
        for (final name in <String>["CalendarEntryReader", "CalendarStore"])
          name: <String>[
            for (final match in classDeclaration.allMatches(source))
              if (match.group(2) == name)
                match.group(1)!.trim().split(RegExp(r"\s+")).join(" "),
          ],
      },
      <String, List<String>>{
        "CalendarEntryReader": <String>["abstract base"],
        "CalendarStore": <String>["abstract base"],
      },
    );
    expect(
      source,
      matches(
        RegExp(
          r"^abstract base class CalendarStore<T>\s+extends\s+"
          r"CalendarEntryReader<T>\s+with\s+ChangeNotifier\s*\{",
          multiLine: true,
        ),
      ),
    );
  });

  test("SY15 the read model declares exactly the members the views and "
      "the pickers read, its two load queries and its stale days", () {
    final body = classBody(
      File("lib/scheduling/store/calendar_store.dart").readAsStringSync(),
      "CalendarEntryReader",
    );
    // Each line of the class's own depth that opens a member: its name is
    // the last identifier before its parameters, its initializer, its
    // body or its semicolon.
    final members = <String>{
      for (final line in body.split("\n"))
        if (RegExp(r"^  [^\s@})]").hasMatch(line))
          RegExp(
            r"(\w+)\s*$",
          ).firstMatch(line.substring(2).split(RegExp(r"[(=;{]")).first)![1]!,
    };
    expect(
      <String>{
        for (final name in members)
          if (!name.startsWith("_")) name,
      },
      <String>{
        "addListener",
        "removeListener",
        "zone",
        "entriesOn",
        "entriesBetween",
        "dayHasShownEntries",
        "isPending",
        "storedEntry",
        "isRead",
        "visitBooked",
        "visitEntries",
        "readFailed",
        "prefetch",
        "retry",
        "statusOf",
        "loadErrorOf",
        "addStaleDaysListener",
        "removeStaleDaysListener",
        "notifyStaleDays",
        "isStale",
      },
    );
    // Setup sanity: the scan reads the private list beside the members.
    expect(members, contains("_staleDaysListeners"));
  });

  test("SY13 schedule_problem.dart declares exactly the problem classes the "
      "barrel shows from it, and imports only Flutter's foundation and the "
      "entry, so the edit policy names the problems without an import "
      "cycle", () {
    const path = "lib/scheduling/policy/schedule_problem.dart";
    final source = withoutComments(File(path).readAsStringSync());
    final declared = <String>[
      for (final match in classDeclaration.allMatches(source)) match.group(2)!,
    ];
    final shown = exportsOf(File(barrelPath).readAsStringSync(), barrelPath)
        .singleWhere((export) {
          return export.path == path;
        })
        .shown!;
    expect(declared.toSet(), shown.toSet());
    expect(declared, hasLength(16));
    expect(
      declared,
      containsAll(<String>[
        "CalendarScheduleProblem",
        "CalendarScheduleOverlapRefused",
      ]),
    );
    expect(
      directiveUris(source),
      unorderedEquals(<String>[
        "package:flutter/foundation.dart",
        "../entries/calendar_entry.dart",
      ]),
    );
  });

  test("SY16 the barrel shows the resources, the per-resource policy, the "
      "booking rules, their reader, ranges, answers and warnings, their "
      "start limits and the ask of them, and the refusals of the shipped "
      "rules and of unread days", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarEditPolicy"));
    const booking = <String>[
      "CalendarResource",
      "NoResourceOverlapsPolicy",
      "CalendarBufferRule",
      "CalendarCapacityRule",
      "CalendarBookingRule",
      "CalendarBookingRange",
      "CalendarBookingAnswer",
      "CalendarBookingReader",
      "CalendarBookingAsk",
      "CalendarBookedEntries",
      "CalendarScheduleWarning",
      "CalendarScheduleUnreadDays",
      "CalendarScheduleBufferRefused",
      "CalendarScheduleCapacityRefused",
      "CalendarStartLimits",
      "CalendarStartAsk",
    ];
    expect(<String>[
      for (final name in booking)
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY17 the booking file names nothing of the edit policy's file in a "
      "directive, and the edit policy's file imports it, so the two hold "
      "no import cycle", () {
    const booking = "lib/scheduling/policy/booking.dart";
    const editPolicy = "lib/scheduling/policy/edit_policy.dart";
    Set<String> targetsOf(String path) {
      return <String>{
        for (final uri in directiveUris(File(path).readAsStringSync()))
          if (!Uri.parse(uri).hasScheme) Uri.parse(path).resolve(uri).path,
      };
    }

    final fromBooking = targetsOf(booking);
    // Setup sanity: the scan reads the booking file's relative imports.
    expect(
      fromBooking,
      contains("lib/scheduling/policy/schedule_problem.dart"),
    );
    expect(fromBooking, isNot(contains(editPolicy)));
    expect(targetsOf(editPolicy), contains(booking));
  });

  test("SY18 the barrel shows availability, its dated exceptions, the "
      "availability and notice-and-horizon rules with their refusals, and "
      "the slot search with its query, slot and default", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarEditPolicy"));
    const availability = <String>[
      "CalendarWeeklyHours",
      "CalendarAvailability",
      "CalendarDatedHours",
      "CalendarTimeOff",
      "CalendarHoliday",
      "CalendarExtraHours",
      "CalendarAvailabilityRule",
      "CalendarBookingWindow",
      "CalendarBookingWindowRule",
      "CalendarScheduleUnavailable",
      "CalendarScheduleClosed",
      "CalendarScheduleTooSoon",
      "CalendarScheduleTooFar",
      "CalendarSlotSearch",
      "CalendarSlotQuery",
      "CalendarSlot",
      "CalendarStoreSlotSearch",
    ];
    expect(<String>[
      for (final name in availability)
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY19 each availability, window, query, zoned, recurrence, "
      "occurrence, series and series write class whose values a host "
      "gives checks them with a throw of an ArgumentError and no assert, and "
      "the doc of each member that throws says it throws an [ArgumentError] "
      "in every build, and none says it asserts or runs in a debug build", () {
    schedulingFiles();
    const classes = <({String path, String name})>[
      (
        path: "lib/scheduling/dates/calendar_availability.dart",
        name: "CalendarWeeklyHours",
      ),
      (
        path: "lib/scheduling/dates/calendar_availability.dart",
        name: "CalendarAvailability",
      ),
      (
        path: "lib/scheduling/policy/availability_rules.dart",
        name: "CalendarBookingWindow",
      ),
      (path: "lib/scheduling/policy/booking.dart", name: "CalendarStartLimits"),
      (
        path: "lib/scheduling/store/calendar_slot_search.dart",
        name: "CalendarSlotQuery",
      ),
      (
        path: "lib/scheduling/entries/calendar_data_source.dart",
        name: "CalendarZonedRead",
      ),
      (
        path: "lib/scheduling/entries/calendar_data_source.dart",
        name: "CalendarZonedDaysChanged",
      ),
      (
        path: "lib/scheduling/entries/calendar_data_source.dart",
        name: "CalendarZonedAvailabilityDaysChanged",
      ),
      (
        path: "lib/scheduling/entries/calendar_data_source.dart",
        name: "CalendarZonedSeriesSourceWrite",
      ),
      (
        path: "lib/scheduling/entries/calendar_data_source.dart",
        name: "CalendarSeriesPut",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarDailyRecurrence",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarWeeklyRecurrence",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarMonthlyRecurrence",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarMonthlyWeekdayRecurrence",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarYearlyRecurrence",
      ),
      (
        path: "lib/scheduling/dates/calendar_recurrence.dart",
        name: "CalendarRecurrenceEnd",
      ),
      (
        path: "lib/scheduling/entries/calendar_occurrence.dart",
        name: "CalendarOccurrenceKey",
      ),
      (
        path: "lib/scheduling/entries/calendar_occurrence.dart",
        name: "CalendarOccurrenceChange",
      ),
      (
        path: "lib/scheduling/entries/calendar_series.dart",
        name: "CalendarSeries",
      ),
      (
        path: "lib/scheduling/store/calendar_series_write.dart",
        name: "CalendarSeriesRules",
      ),
      (
        path: "lib/scheduling/store/calendar_series_write.dart",
        name: "CalendarOccurrenceEdit",
      ),
      (
        path: "lib/scheduling/store/calendar_series_write.dart",
        name: "CalendarOccurrenceDelete",
      ),
    ];
    final asserts = RegExp(r"\bassert\(");
    final collected = <String>[];
    for (final (:path, :name) in classes) {
      final source = File(path).readAsStringSync();
      final body = classBody(source, name);
      expect(body, contains("throw ArgumentError"), reason: name);
      expect(body, isNot(contains("kDebugMode")), reason: name);
      expect(asserts.allMatches(body), isEmpty, reason: name);
      final members = throwingMembersOf(source, name);
      // Setup sanity: the scan finds the members that throw.
      expect(members, isNotEmpty, reason: name);
      for (final (:declaration, :doc) in members) {
        final lower = doc.toLowerCase();
        if (!doc.contains("[ArgumentError]") ||
            !doc.contains("in every build") ||
            lower.contains("assert") ||
            lower.contains("debug build")) {
          collected.add("$name: $declaration");
        }
      }
    }
    expect(collected, isEmpty);
  });

  test("SY20 the barrel shows the availability source, its answer and its "
      "two change kinds", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarDataSource"));
    const source = <String>[
      "CalendarAvailabilitySource",
      "CalendarSourceAvailability",
      "CalendarAvailabilityChanged",
      "CalendarAvailabilityDaysChanged",
    ];
    expect(<String>[
      for (final name in source)
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY21 the barrel shows the zoned data source, the zoned availability "
      "source, their read and their two change kinds", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarDataSource"));
    const zoned = <String>[
      "CalendarZonedDataSource",
      "CalendarZonedAvailabilitySource",
      "CalendarZonedRead",
      "CalendarZonedDaysChanged",
      "CalendarZonedAvailabilityDaysChanged",
    ];
    expect(<String>[
      for (final name in zoned)
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY22 the store's refusals of a null zone, of a source of the other "
      "clock and of a plain time from a zoned source throw an "
      "ArgumentError in every build, with no assert and no debug-only "
      "branch, and the docs of the zone and of the zoned store say so", () {
    schedulingFiles();
    const storePath = "lib/scheduling/store/calendar_store.dart";
    const cachingPath = "lib/scheduling/store/caching_calendar_store.dart";
    final asserts = RegExp(r"\bassert\(");
    final bodies = <String, ({String body, String reads})>{
      "zone setter": (
        body: constructorBody(storePath, "  set zone(Location? value) {"),
        reads: "allowsDeviceZone",
      ),
      "prepareZone": (
        body: constructorBody(
          cachingPath,
          "  VoidCallback prepareZone(Location? next) {",
        ),
        reads: "onDeviceClock",
      ),
    };
    for (final MapEntry(key: name, value: (:body, :reads)) in bodies.entries) {
      expect(body, contains("throw ArgumentError"), reason: name);
      expect(body, contains(reads), reason: name);
      expect(body, isNot(contains("kDebugMode")), reason: name);
      expect(asserts.allMatches(body), isEmpty, reason: name);
    }

    final caching = File(cachingPath).readAsStringSync();
    final throwing = <String, List<String>>{
      for (final name in <String>["_DeviceSource", "_ZonedSource"])
        name: <String>[
          for (final member in throwingMembersOf(caching, name))
            member.declaration,
        ],
    };
    expect(throwing["_DeviceSource"], contains(startsWith("_DeviceSource(")));
    expect(
      throwing["_ZonedSource"],
      containsAll(<Matcher>[startsWith("_ZonedSource("), contains("held(")]),
    );
    for (final name in <String>["_DeviceSource", "_ZonedSource"]) {
      final body = classBody(caching, name);
      expect(body, isNot(contains("kDebugMode")), reason: name);
      expect(asserts.allMatches(body), isEmpty, reason: name);
    }

    final docs = <String, String>{
      "zone": docOf(File(storePath).readAsStringSync(), "Location? get zone {"),
      "CachingCalendarStore.zoned": docOf(
        caching,
        "CachingCalendarStore.zoned({",
      ),
    };
    for (final MapEntry(key: name, value: doc) in docs.entries) {
      expect(doc, contains("[ArgumentError]"), reason: name);
      expect(doc, contains("in every build"), reason: name);
    }
  });

  test("SY23 the barrel shows the recurrence rules and their ending, the "
      "occurrence key and change, the series, and the series writes' scope, "
      "rules, edit, check, write, refusal and report, each from its file", () {
    schedulingFiles();
    const recurrence = <String, String>{
      "CalendarRecurrenceRule": "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarDailyRecurrence":
          "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarWeeklyRecurrence":
          "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarMonthlyRecurrence":
          "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarMonthlyWeekdayRecurrence":
          "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarYearlyRecurrence":
          "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarRecurrenceEnd": "lib/scheduling/dates/calendar_recurrence.dart",
      "CalendarOccurrenceKey":
          "lib/scheduling/entries/calendar_occurrence.dart",
      "CalendarOccurrenceChange":
          "lib/scheduling/entries/calendar_occurrence.dart",
      "CalendarSeries": "lib/scheduling/entries/calendar_series.dart",
      "CalendarEditScope": "lib/scheduling/store/calendar_series_write.dart",
      "CalendarSeriesRules": "lib/scheduling/store/calendar_series_write.dart",
      "CalendarOccurrenceEdit":
          "lib/scheduling/store/calendar_series_write.dart",
      "CalendarOccurrenceDelete":
          "lib/scheduling/store/calendar_series_write.dart",
      "CalendarOccurrenceCheck":
          "lib/scheduling/store/calendar_series_write.dart",
      "CalendarSeriesWrite": "lib/scheduling/store/calendar_series_write.dart",
      "CalendarSeriesRefusedException":
          "lib/scheduling/store/calendar_store.dart",
      "CalendarSeriesChanged":
          "lib/scheduling/store/memory_calendar_store.dart",
    };
    final shownByPath = <String, Set<String>>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        export.path: <String>{...?export.shown},
    };
    // Setup sanity: the scan reads the barrel's show clauses by file.
    expect(
      shownByPath["lib/scheduling/store/calendar_store.dart"],
      contains("CalendarStore"),
    );
    expect(<String>[
      for (final MapEntry(key: name, value: path) in recurrence.entries)
        if (!(shownByPath[path]?.contains(name) ?? false)) name,
    ], isEmpty);
  });

  test("SY24 the barrel shows the series source, its write, the two series "
      "change kinds and the refusal of a missing occurrence", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarDataSource"));
    const series = <String>[
      "CalendarZonedSeriesSource",
      "CalendarZonedSeriesSourceWrite",
      "CalendarSeriesPut",
      "CalendarSeriesRemoved",
      "CalendarOccurrenceMissingException",
    ];
    expect(<String>[
      for (final name in series)
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY25 the barrel shows the repeating hours from the availability's "
      "file", () {
    schedulingFiles();
    final shownByPath = <String, Set<String>>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        export.path: <String>{...?export.shown},
    };
    final availability =
        shownByPath["lib/scheduling/dates/calendar_availability.dart"];
    // Setup sanity: the scan reads the availability file's show clause.
    expect(availability, contains("CalendarAvailability"));
    expect(availability, contains("CalendarRepeatingHours"));
  });

  test("SY26 the repeating hours check their values with a throw of an "
      "ArgumentError and no assert, and the doc of each member that throws "
      "says it throws an [ArgumentError] in every build, and none says it "
      "asserts or runs in a debug build", () {
    schedulingFiles();
    const name = "CalendarRepeatingHours";
    final source = File(
      "lib/scheduling/dates/calendar_availability.dart",
    ).readAsStringSync();
    final body = classBody(source, name);
    expect(body, contains("throw ArgumentError"));
    expect(body, isNot(contains("kDebugMode")));
    expect(RegExp(r"\bassert\(").allMatches(body), isEmpty);
    final members = throwingMembersOf(source, name);
    // Setup sanity: the scan finds the members that throw.
    expect(members, isNotEmpty);
    for (final (:declaration, :doc) in members) {
      final lower = doc.toLowerCase();
      expect(doc, contains("[ArgumentError]"), reason: declaration);
      expect(doc, contains("in every build"), reason: declaration);
      expect(lower, isNot(contains("assert")), reason: declaration);
      expect(lower, isNot(contains("debug build")), reason: declaration);
    }
  });

  test("SY27 the schedule check, the edit rules, the slot walk and the "
      "store ask no policy's mayOverlap, comments included, while the edit "
      "policy's file does", () {
    schedulingFiles();
    const asking = "lib/scheduling/policy/edit_policy.dart";
    // Setup sanity: the scan finds the ask where the module makes it.
    expect(File(asking).readAsStringSync(), contains(".mayOverlap("));
    for (final path in const <String>[
      "lib/scheduling/policy/schedule_check.dart",
      "lib/scheduling/policy/edit_rules.dart",
      "lib/scheduling/policy/slot_walk.dart",
      "lib/scheduling/store/calendar_store.dart",
    ]) {
      expect(
        File(path).readAsStringSync(),
        isNot(contains(".mayOverlap(")),
        reason: path,
      );
    }
  });

  test("SY28 the barrel shows the start limits and the start ask", () {
    schedulingFiles();
    final shown = <String>{
      for (final export in exportsOf(
        File(barrelPath).readAsStringSync(),
        barrelPath,
      ))
        ...?export.shown,
    };
    // Setup sanity: the scan reads the barrel's show clauses.
    expect(shown, contains("CalendarBookingRule"));
    expect(<String>[
      for (final name in const <String>[
        "CalendarStartLimits",
        "CalendarStartAsk",
      ])
        if (!shown.contains(name)) name,
    ], isEmpty);
  });

  test("SY29 the slot walk's file names nothing of the edit rules' file in a "
      "directive, and the edit rules' file imports it, so the two hold no "
      "import cycle", () {
    const slotWalk = "lib/scheduling/policy/slot_walk.dart";
    const editRules = "lib/scheduling/policy/edit_rules.dart";
    Set<String> targetsOf(String path) {
      return <String>{
        for (final uri in directiveUris(File(path).readAsStringSync()))
          if (!Uri.parse(uri).hasScheme) Uri.parse(path).resolve(uri).path,
      };
    }

    final fromWalk = targetsOf(slotWalk);
    // Setup sanity: the scan reads the slot walk's relative imports.
    expect(fromWalk, contains("lib/scheduling/policy/edit_policy.dart"));
    expect(fromWalk, isNot(contains(editRules)));
    expect(targetsOf(editRules), contains(slotWalk));
  });
}
