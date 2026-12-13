/// The names the scheduling barrel shows: the same declarations through the
/// calendar's barrel and the package's, and every static helper on the
/// class that holds it.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/calendar.dart' as calendar;
import 'package:widgets_extended/scheduling/scheduling.dart' as scheduling;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/widgets_extended.dart' as widgets_extended;

import 'class_source.dart' show classBody;

void main() {
  test("SB1 the calendar barrel and the package barrel show each name the "
      "scheduling barrel shows as the same declaration", () {
    // Setup sanity: two different names read as two values.
    expect(scheduling.CalendarEntry, isNot(scheduling.CalendarStore));
    final names = <String, List<Object>>{
      "CalendarDates": <Object>[
        scheduling.CalendarDates,
        calendar.CalendarDates,
        widgets_extended.CalendarDates,
      ],
      "CalendarDayHours": <Object>[
        scheduling.CalendarDayHours,
        calendar.CalendarDayHours,
        widgets_extended.CalendarDayHours,
      ],
      "CalendarHourLabelFormat": <Object>[
        scheduling.CalendarHourLabelFormat,
        calendar.CalendarHourLabelFormat,
        widgets_extended.CalendarHourLabelFormat,
      ],
      "CalendarMonthGrid": <Object>[
        scheduling.CalendarMonthGrid,
        calendar.CalendarMonthGrid,
        widgets_extended.CalendarMonthGrid,
      ],
      "CalendarWeekdaySet": <Object>[
        scheduling.CalendarWeekdaySet,
        calendar.CalendarWeekdaySet,
        widgets_extended.CalendarWeekdaySet,
      ],
      "Location": <Object>[
        scheduling.Location,
        calendar.Location,
        widgets_extended.Location,
      ],
      "CalendarAllChanged": <Object>[
        scheduling.CalendarAllChanged,
        calendar.CalendarAllChanged,
        widgets_extended.CalendarAllChanged,
      ],
      "CalendarDataSource": <Object>[
        scheduling.CalendarDataSource,
        calendar.CalendarDataSource,
        widgets_extended.CalendarDataSource,
      ],
      "CalendarDaysChanged": <Object>[
        scheduling.CalendarDaysChanged,
        calendar.CalendarDaysChanged,
        widgets_extended.CalendarDaysChanged,
      ],
      "CalendarEntryPut": <Object>[
        scheduling.CalendarEntryPut,
        calendar.CalendarEntryPut,
        widgets_extended.CalendarEntryPut,
      ],
      "CalendarEntryRemoved": <Object>[
        scheduling.CalendarEntryRemoved,
        calendar.CalendarEntryRemoved,
        widgets_extended.CalendarEntryRemoved,
      ],
      "CalendarSourceChange": <Object>[
        scheduling.CalendarSourceChange,
        calendar.CalendarSourceChange,
        widgets_extended.CalendarSourceChange,
      ],
      "CalendarCreateRange": <Object>[
        scheduling.CalendarCreateRange,
        calendar.CalendarCreateRange,
        widgets_extended.CalendarCreateRange,
      ],
      "CalendarEntry": <Object>[
        scheduling.CalendarEntry,
        calendar.CalendarEntry,
        widgets_extended.CalendarEntry,
      ],
      "CalendarChange": <Object>[
        scheduling.CalendarChange,
        calendar.CalendarChange,
        widgets_extended.CalendarChange,
      ],
      "CalendarEditPolicy": <Object>[
        scheduling.CalendarEditPolicy,
        calendar.CalendarEditPolicy,
        widgets_extended.CalendarEditPolicy,
      ],
      "CalendarNow": <Object>[
        scheduling.CalendarNow,
        calendar.CalendarNow,
        widgets_extended.CalendarNow,
      ],
      "CalendarOverlapCandidate": <Object>[
        scheduling.CalendarOverlapCandidate,
        calendar.CalendarOverlapCandidate,
        widgets_extended.CalendarOverlapCandidate,
      ],
      "CalendarRepeatingHours": <Object>[
        scheduling.CalendarRepeatingHours,
        calendar.CalendarRepeatingHours,
        widgets_extended.CalendarRepeatingHours,
      ],
      "CalendarResizeEdges": <Object>[
        scheduling.CalendarResizeEdges,
        calendar.CalendarResizeEdges,
        widgets_extended.CalendarResizeEdges,
      ],
      "DayLimitPolicy": <Object>[
        scheduling.DayLimitPolicy,
        calendar.DayLimitPolicy,
        widgets_extended.DayLimitPolicy,
      ],
      "NoOverlapsPolicy": <Object>[
        scheduling.NoOverlapsPolicy,
        calendar.NoOverlapsPolicy,
        widgets_extended.NoOverlapsPolicy,
      ],
      "UnrestrictedEditPolicy": <Object>[
        scheduling.UnrestrictedEditPolicy,
        calendar.UnrestrictedEditPolicy,
        widgets_extended.UnrestrictedEditPolicy,
      ],
      "CalendarEarliestStart": <Object>[
        scheduling.CalendarEarliestStart,
        calendar.CalendarEarliestStart,
        widgets_extended.CalendarEarliestStart,
      ],
      "CalendarEditRules": <Object>[
        scheduling.CalendarEditRules,
        calendar.CalendarEditRules,
        widgets_extended.CalendarEditRules,
      ],
      "HistoryLockPolicy": <Object>[
        scheduling.HistoryLockPolicy,
        calendar.HistoryLockPolicy,
        widgets_extended.HistoryLockPolicy,
      ],
      "CachingCalendarStore": <Object>[
        scheduling.CachingCalendarStore,
        calendar.CachingCalendarStore,
        widgets_extended.CachingCalendarStore,
      ],
      "CalendarEntryReader": <Object>[
        scheduling.CalendarEntryReader,
        calendar.CalendarEntryReader,
        widgets_extended.CalendarEntryReader,
      ],
      "CalendarHoursException": <Object>[
        scheduling.CalendarHoursException,
        calendar.CalendarHoursException,
        widgets_extended.CalendarHoursException,
      ],
      "CalendarLoadStatus": <Object>[
        scheduling.CalendarLoadStatus,
        calendar.CalendarLoadStatus,
        widgets_extended.CalendarLoadStatus,
      ],
      "CalendarShownEntry": <Object>[
        scheduling.CalendarShownEntry,
        calendar.CalendarShownEntry,
        widgets_extended.CalendarShownEntry,
      ],
      "CalendarStaleDays": <Object>[
        scheduling.CalendarStaleDays,
        calendar.CalendarStaleDays,
        widgets_extended.CalendarStaleDays,
      ],
      "CalendarStore": <Object>[
        scheduling.CalendarStore,
        calendar.CalendarStore,
        widgets_extended.CalendarStore,
      ],
      "CalendarStoreException": <Object>[
        scheduling.CalendarStoreException,
        calendar.CalendarStoreException,
        widgets_extended.CalendarStoreException,
      ],
      "CalendarWritePendingException": <Object>[
        scheduling.CalendarWritePendingException,
        calendar.CalendarWritePendingException,
        widgets_extended.CalendarWritePendingException,
      ],
      "compareCalendarEntries": <Object>[
        scheduling.compareCalendarEntries,
        calendar.compareCalendarEntries,
        widgets_extended.compareCalendarEntries,
      ],
      "CalendarEntryChanged": <Object>[
        scheduling.CalendarEntryChanged,
        calendar.CalendarEntryChanged,
        widgets_extended.CalendarEntryChanged,
      ],
      "MemoryCalendarStore": <Object>[
        scheduling.MemoryCalendarStore,
        calendar.MemoryCalendarStore,
        widgets_extended.MemoryCalendarStore,
      ],
      "CalendarSchedule": <Object>[
        scheduling.CalendarSchedule,
        calendar.CalendarSchedule,
        widgets_extended.CalendarSchedule,
      ],
      "CalendarScheduleAllDayNotAllowed": <Object>[
        scheduling.CalendarScheduleAllDayNotAllowed,
        calendar.CalendarScheduleAllDayNotAllowed,
        widgets_extended.CalendarScheduleAllDayNotAllowed,
      ],
      "CalendarScheduleBeforeEarliest": <Object>[
        scheduling.CalendarScheduleBeforeEarliest,
        calendar.CalendarScheduleBeforeEarliest,
        widgets_extended.CalendarScheduleBeforeEarliest,
      ],
      "CalendarScheduleCheck": <Object>[
        scheduling.CalendarScheduleCheck,
        calendar.CalendarScheduleCheck,
        widgets_extended.CalendarScheduleCheck,
      ],
      "CalendarScheduleEndInPast": <Object>[
        scheduling.CalendarScheduleEndInPast,
        calendar.CalendarScheduleEndInPast,
        widgets_extended.CalendarScheduleEndInPast,
      ],
      "CalendarScheduleEndNotAfterStart": <Object>[
        scheduling.CalendarScheduleEndNotAfterStart,
        calendar.CalendarScheduleEndNotAfterStart,
        widgets_extended.CalendarScheduleEndNotAfterStart,
      ],
      "CalendarScheduleEndSkipped": <Object>[
        scheduling.CalendarScheduleEndSkipped,
        calendar.CalendarScheduleEndSkipped,
        widgets_extended.CalendarScheduleEndSkipped,
      ],
      "CalendarScheduleKindKept": <Object>[
        scheduling.CalendarScheduleKindKept,
        calendar.CalendarScheduleKindKept,
        widgets_extended.CalendarScheduleKindKept,
      ],
      "CalendarScheduleLocked": <Object>[
        scheduling.CalendarScheduleLocked,
        calendar.CalendarScheduleLocked,
        widgets_extended.CalendarScheduleLocked,
      ],
      "CalendarScheduleOptions": <Object>[
        scheduling.CalendarScheduleOptions,
        calendar.CalendarScheduleOptions,
        widgets_extended.CalendarScheduleOptions,
      ],
      "CalendarScheduleOutsideHours": <Object>[
        scheduling.CalendarScheduleOutsideHours,
        calendar.CalendarScheduleOutsideHours,
        widgets_extended.CalendarScheduleOutsideHours,
      ],
      "CalendarScheduleOverlapRefused": <Object>[
        scheduling.CalendarScheduleOverlapRefused,
        calendar.CalendarScheduleOverlapRefused,
        widgets_extended.CalendarScheduleOverlapRefused,
      ],
      "CalendarSchedulePastDay": <Object>[
        scheduling.CalendarSchedulePastDay,
        calendar.CalendarSchedulePastDay,
        widgets_extended.CalendarSchedulePastDay,
      ],
      "CalendarScheduleProblem": <Object>[
        scheduling.CalendarScheduleProblem,
        calendar.CalendarScheduleProblem,
        widgets_extended.CalendarScheduleProblem,
      ],
      "CalendarScheduleRefused": <Object>[
        scheduling.CalendarScheduleRefused,
        calendar.CalendarScheduleRefused,
        widgets_extended.CalendarScheduleRefused,
      ],
      "CalendarScheduleSpansDays": <Object>[
        scheduling.CalendarScheduleSpansDays,
        calendar.CalendarScheduleSpansDays,
        widgets_extended.CalendarScheduleSpansDays,
      ],
      "CalendarScheduleStartKept": <Object>[
        scheduling.CalendarScheduleStartKept,
        calendar.CalendarScheduleStartKept,
        widgets_extended.CalendarScheduleStartKept,
      ],
      "CalendarScheduleStartSkipped": <Object>[
        scheduling.CalendarScheduleStartSkipped,
        calendar.CalendarScheduleStartSkipped,
        widgets_extended.CalendarScheduleStartSkipped,
      ],
      "CalendarScheduleTooManyDays": <Object>[
        scheduling.CalendarScheduleTooManyDays,
        calendar.CalendarScheduleTooManyDays,
        widgets_extended.CalendarScheduleTooManyDays,
      ],
    };
    expect(names, hasLength(57));
    for (final MapEntry(key: name, value: values) in names.entries) {
      expect(values[1], values[0], reason: "calendar: $name");
      expect(values[2], values[0], reason: "package: $name");
    }
  });

  test("SB2 the scheduling barrel shows each CalendarDates static, the "
      "overlap rule's statics on NoOverlapsPolicy, and CalendarMonthGrid "
      "with its factories", () {
    // Compile-time only: a static that moves off its class, or a name the
    // barrel stops showing, stops this file compiling.
    <Object>[
      scheduling.CalendarDates.defaultSlotMinutes,
      scheduling.CalendarDates.slotMinuteChoices,
      scheduling.CalendarDates.minutesPerDay,
      scheduling.CalendarDates.dateOnly,
      scheduling.CalendarDates.addDays,
      scheduling.CalendarDates.addMonths,
      scheduling.CalendarDates.daysBetween,
      scheduling.CalendarDates.weekdayColumn,
      scheduling.CalendarDates.dayNumber,
      scheduling.CalendarDates.weekdayColumnOfDay,
      scheduling.CalendarDates.shownDayNear,
      scheduling.CalendarDates.nextShownDay,
      scheduling.CalendarDates.shownDaysOfWeek,
      scheduling.CalendarDates.dateOfDayNumber,
      scheduling.CalendarDates.inZone,
      scheduling.CalendarDates.loadedZones,
      scheduling.CalendarDates.isDayStart,
      scheduling.CalendarDates.minuteOfDay,
      scheduling.CalendarDates.endMinuteOfDay,
      scheduling.CalendarDates.wallMinuteOf,
      scheduling.CalendarDates.endWallMinuteOf,
      scheduling.CalendarDates.timeAtWallMinute,
      scheduling.CalendarDates.endAtWallMinute,
      scheduling.CalendarDates.rangeEndAtWallMinute,
      scheduling.CalendarDates.repeatedStretchOf,
      scheduling.CalendarDates.isLaterOccurrence,
      scheduling.CalendarDates.firstWallMinuteNotBefore,
      scheduling.CalendarDates.lastWallMinuteNotAfter,
      scheduling.CalendarDates.lastDayNumberOf,
      scheduling.CalendarDates.wallSpanOf,
      scheduling.CalendarDates.pieceOn,
      scheduling.CalendarDates.isoDate,
      scheduling.CalendarDates.isoTime,
      scheduling.NoOverlapsPolicy.entriesShareTime,
      scheduling.NoOverlapsPolicy.timesOverlap,
      scheduling.NoOverlapsPolicy.rangeSharesTime,
      scheduling.CalendarMonthGrid.new,
      scheduling.CalendarMonthGrid.of,
    ];
  });
  test("SB4 the scheduling barrel shows the repeating hours with their "
      "parameters, the availability's repeating hours, and the counts of a "
      "rule and of a series, each declared with exactly its parameters", () {
    // Compile-time: a name the barrel stops showing, a parameter renamed or
    // dropped, a required parameter's type or a return type other than
    // these stops this file compiling.
    final hours = scheduling.CalendarRepeatingHours(
      rule: scheduling.CalendarWeeklyRecurrence(
        weekdays: scheduling.CalendarWeekdaySet.of(const <int>[0]),
        interval: 2,
      ),
      firstDate: DateTime(2026, 12, 7),
      ending: const scheduling.CalendarRecurrenceEnd.never(),
      hours: <scheduling.CalendarDayHours>[
        scheduling.CalendarDayHours(9 * 60, 13 * 60),
      ],
    );
    final availability = scheduling.CalendarAvailability(
      weekly: scheduling.CalendarWeeklyHours(),
      repeating: <scheduling.CalendarRepeatingHours>[hours],
    );
    final scheduling.CalendarRecurrenceRule rule = hours.rule;
    final series = scheduling.CalendarSeries<Object?>.wall(
      id: "standup",
      firstDate: DateTime(2026, 12, 7),
      startMinute: 9 * 60,
      wallLengthMinutes: 60,
      rule: rule,
      title: "Standup",
      color: const Color(0xFF3366CC),
      payload: null,
    );
    final int Function(int, int) ruleCount = rule.countBefore;
    final int Function(DateTime) seriesCount = series.countBefore;
    expect(<Object>[ruleCount, seriesCount], hasLength(2));
    final Set<scheduling.CalendarRepeatingHours> repeating =
        availability.repeating;
    expect(repeating, <scheduling.CalendarRepeatingHours>{hours});

    // A tear-off's type takes a member of more optional parameters or
    // wider parameter types, so the declarations' parameter lists are read
    // from their source.
    String bodyOf(String path, String name) {
      return classBody(
        File(path).readAsStringSync(),
        name,
      ).replaceAll(RegExp(r"\s+"), " ");
    }

    const availabilityPath = "lib/scheduling/dates/calendar_availability.dart";
    final declared = <String, String>{
      "CalendarRecurrenceRule": bodyOf(
        "lib/scheduling/dates/calendar_recurrence.dart",
        "CalendarRecurrenceRule",
      ),
      "CalendarSeries": bodyOf(
        "lib/scheduling/entries/calendar_series.dart",
        "CalendarSeries",
      ),
      "CalendarRepeatingHours": bodyOf(
        availabilityPath,
        "CalendarRepeatingHours",
      ),
      "CalendarAvailability": bodyOf(availabilityPath, "CalendarAvailability"),
    };
    const declarations = <String, List<String>>{
      "CalendarRecurrenceRule": <String>[
        " int countBefore(int first, int day) {",
      ],
      "CalendarSeries": <String>[" int countBefore(DateTime date) {"],
      "CalendarRepeatingHours": <String>[
        " factory CalendarRepeatingHours({ "
            "required CalendarRecurrenceRule rule, "
            "required DateTime firstDate, "
            "CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(), "
            "required Iterable<CalendarDayHours> hours, }) {",
      ],
      "CalendarAvailability": <String>[
        " CalendarAvailability({ required CalendarWeeklyHours weekly, "
            "Iterable<CalendarRepeatingHours> repeating = "
            "const <CalendarRepeatingHours>[], "
            "Iterable<CalendarDatedHours> dated = const <CalendarDatedHours>[], "
            "Location? zone, })",
        " final Set<CalendarRepeatingHours> repeating;",
      ],
    };
    expect(<String>[
      for (final MapEntry(key: name, value: wanted) in declarations.entries)
        for (final declaration in wanted)
          if (!declared[name]!.contains(declaration)) "$name:$declaration",
    ], isEmpty);
  });

  test("RS1 the README's zone sample runs and is verbatim", () async {
    // A checkout may hold either file with CRLF line ends.
    final readme = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n");
    final own = File(
      "test/scheduling/scheduling_test.dart",
    ).readAsStringSync().replaceAll("\r\n", "\n");
    const startMark = "// README zone sample:";
    const endMark = "// End of the README zone sample.";
    final from = own.lastIndexOf(startMark) + startMark.length;
    final to = own.lastIndexOf(endMark);
    // The statements between the two marks are the README's sample, each
    // line less the indent of this test's body.
    final sample = own
        .substring(from, to)
        .split("\n")
        .map((line) {
          return line.startsWith("    ") ? line.substring(4) : line;
        })
        .join("\n")
        .trim();
    final at = readme.indexOf(sample);
    expect(at, isNot(-1), reason: "The README holds the sample verbatim.");
    final after = readme.substring(at + sample.length);
    expect(after, contains("tz.local"));
    expect(after, contains("latest_10y"));

    // README zone sample:
    tz.initializeTimeZones();
    final zone = tz.getLocation("America/Havana");
    final store = MemoryCalendarStore<String>(zone: zone);
    await store.create(
      CalendarEntry<String>(
        id: "standup",
        start: tz.TZDateTime(zone, 2026, 4, 21, 9),
        end: tz.TZDateTime(zone, 2026, 4, 21, 10),
        title: "Standup",
        color: const Color(0xFF3366CC),
        payload: "team",
      ),
    );
    // End of the README zone sample.

    addTearDown(store.dispose);
    final held = store.entriesOn(DateTime(2026, 4, 21)).single.entry;
    expect(held.start, isA<tz.TZDateTime>());
    expect((held.start as tz.TZDateTime).location, zone);
    expect(held.start.hour, 9);
  });

  test("RS2 the README's Scheduling section, before the Calendar one, "
      "names the resources, the per-resource policy, the booking rules, "
      "the warnings and the read-ahead a rule's range needs", () {
    final lines = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final calendar = lines.indexOf("## Calendar");
    // Setup sanity: the scan finds the Calendar heading.
    expect(calendar, isNot(-1));
    final scheduling = lines.indexOf("## Scheduling");
    final missing = <String>[];
    if (scheduling == -1 || scheduling > calendar) {
      missing.add("## Scheduling before ## Calendar");
    }
    var end = lines.length;
    if (scheduling != -1) {
      for (var index = scheduling + 1; index < lines.length; index++) {
        if (lines[index].startsWith("## ")) {
          end = index;
          break;
        }
      }
    }
    final section = scheduling == -1
        ? ""
        : lines.sublist(scheduling, end).join("\n");
    for (final name in <String>[
      "CalendarResource",
      "NoResourceOverlapsPolicy",
      "CalendarBookingRule",
      "CalendarBufferRule",
      "CalendarCapacityRule",
      "CalendarScheduleWarning",
      "readAhead",
    ]) {
      if (!section.contains("`$name`")) {
        missing.add(name);
      }
    }
    if (!section.contains("resources:")) {
      missing.add("resources:");
    }
    expect(missing, isEmpty);
  });

  test("RS4 the README's Scheduling section names availability, its rules, "
      "the slot search and the calendar's members that reach it, and gives "
      "an availability its zone", () {
    final lines = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final scheduling = lines.indexOf("## Scheduling");
    // Setup sanity: the scan finds the Scheduling heading.
    expect(scheduling, isNot(-1));
    var end = lines.length;
    for (var index = scheduling + 1; index < lines.length; index++) {
      if (lines[index].startsWith("## ")) {
        end = index;
        break;
      }
    }
    final section = lines.sublist(scheduling, end).join("\n");
    final missing = <String>[];
    for (final name in <String>[
      "CalendarAvailability",
      "CalendarWeeklyHours",
      "CalendarAvailabilityRule",
      "CalendarBookingWindowRule",
      "CalendarSlotSearch",
      "CalendarStoreSlotSearch",
      "slotSearch",
      "searchSlots",
    ]) {
      if (!section.contains("`$name`")) {
        missing.add(name);
      }
    }
    if (!section.contains("zone:")) {
      missing.add("zone:");
    }
    expect(missing, isEmpty);
  });

  test("RS8 the README's Scheduling section names the availability source, "
      "its answer, its two change kinds and the rule's reading of it", () {
    final lines = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final scheduling = lines.indexOf("## Scheduling");
    // Setup sanity: the scan finds the Scheduling heading.
    expect(scheduling, isNot(-1));
    var end = lines.length;
    for (var index = scheduling + 1; index < lines.length; index++) {
      if (lines[index].startsWith("## ")) {
        end = index;
        break;
      }
    }
    final section = lines.sublist(scheduling, end).join("\n");
    final missing = <String>[];
    for (final name in <String>[
      "CalendarAvailabilitySource",
      "readAvailability",
      "CalendarSourceAvailability",
      "CalendarAvailabilityChanged",
      "CalendarAvailabilityDaysChanged",
      "fromReader",
    ]) {
      if (!section.contains("`$name`")) {
        missing.add(name);
      }
    }
    expect(missing, isEmpty);
  });

  test("RS10 the README's Scheduling section names the zoned sources, their "
      "read, their two change kinds and the zoned caching store, its Time "
      "zones paragraph the two zoned sources, and its Calendar kit section "
      "the zoned workspace controller", () {
    final lines = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    // The lines from the one equal to heading to the next "## " heading.
    String sectionOf(String heading) {
      final start = lines.indexOf(heading);
      // Setup sanity: the scan finds the heading.
      expect(start, isNot(-1), reason: heading);
      var end = lines.length;
      for (var index = start + 1; index < lines.length; index++) {
        if (lines[index].startsWith("## ")) {
          end = index;
          break;
        }
      }
      return lines.sublist(start, end).join("\n");
    }

    final scheduling = sectionOf("## Scheduling");
    final kit = sectionOf("## Calendar kit");
    final zonesAt = lines.indexWhere((line) {
      return line.startsWith("**Time zones.**");
    });
    // Setup sanity: the scan finds the Time zones paragraph.
    expect(zonesAt, isNot(-1));
    var zonesEnd = zonesAt;
    while (zonesEnd < lines.length && lines[zonesEnd].trim().isNotEmpty) {
      zonesEnd++;
    }
    final zones = lines.sublist(zonesAt, zonesEnd).join("\n");
    final missing = <String>[
      for (final name in <String>[
        "CalendarZonedDataSource",
        "CalendarZonedAvailabilitySource",
        "CalendarZonedRead",
        "CalendarZonedDaysChanged",
        "CalendarZonedAvailabilityDaysChanged",
        "CachingCalendarStore.zoned",
      ])
        if (!scheduling.contains("`$name`")) "Scheduling: $name",
      for (final name in <String>[
        "CalendarZonedDataSource",
        "CalendarZonedAvailabilitySource",
      ])
        if (!zones.contains("`$name`")) "Time zones: $name",
      if (!kit.contains("`CalendarWorkspaceController.zoned`"))
        "Calendar kit: CalendarWorkspaceController.zoned",
    ];
    expect(missing, isEmpty);
  });

  test("RS14 the README's Scheduling section names the overlap rule, the "
      "conflict report, its default over a reader, its query with its "
      "plain entries option, and its answer", () {
    final lines = File(
      "README.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final scheduling = lines.indexOf("## Scheduling");
    // Setup sanity: the scan finds the Scheduling heading.
    expect(scheduling, isNot(-1));
    var end = lines.length;
    for (var index = scheduling + 1; index < lines.length; index++) {
      if (lines[index].startsWith("## ")) {
        end = index;
        break;
      }
    }
    final section = lines.sublist(scheduling, end).join("\n");
    final missing = <String>[
      for (final name in <String>[
        "CalendarOverlapRule",
        "CalendarConflictReport",
        "CalendarStoreConflictReport",
        "CalendarConflictQuery",
        "CalendarEntryConflict",
        "includesPlainEntries",
      ])
        if (!section.contains("`$name`")) name,
    ];
    expect(missing, isEmpty);
  });

  test("ZG1 the scheduling rule's interface sentence names each interface "
      "the scheduling barrel shows, and the changelog bullet after the "
      "availability source's names each addition of the zoned sources", () {
    // The names the barrel shows, by the file each show clause exports.
    final barrel = File(
      "lib/scheduling/scheduling.dart",
    ).readAsStringSync().replaceAll("\r\n", "\n");
    final shownBy = <String, Set<String>>{
      for (final match in RegExp(
        r"^export '([^']+)'\s+show\s+([^;]+);",
        multiLine: true,
      ).allMatches(barrel))
        match.group(1)!: <String>{
          for (final name in match.group(2)!.split(",")) name.trim(),
        },
    };
    final shown = <String>{for (final names in shownBy.values) ...names};
    final interfaces = <String>{
      for (final file in Directory(
        "lib/scheduling",
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith(".dart"))
          for (final match in RegExp(
            r"^(?:abstract\s+)?interface\s+class\s+(\w+)",
            multiLine: true,
          ).allMatches(file.readAsStringSync()))
            if (shown.contains(match.group(1))) match.group(1)!,
    };
    // Setup sanity: the scan finds a device and a zoned interface.
    expect(
      interfaces,
      containsAll(<String>["CalendarDataSource", "CalendarZonedDataSource"]),
    );
    final rule = File(
      ".claude/rules/scheduling.md",
    ).readAsStringSync().replaceAll(RegExp(r"\s+"), " ");
    final sentence = RegExp(
      r"are `base`,(.*?) are `interface`s",
    ).firstMatch(rule)?.group(1);
    // Setup sanity: the rule holds the sentence naming the interfaces.
    expect(sentence, isNotNull);
    expect(<String>{
      for (final match in RegExp(r"`(\w+)`").allMatches(sentence!))
        match.group(1)!,
    }, interfaces);

    final lines = File(
      "CHANGELOG.md",
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final release = lines.indexOf("## 0.0.36");
    var releaseEnd = lines.length;
    for (var index = release + 1; index < lines.length; index++) {
      if (lines[index].startsWith("## ")) {
        releaseEnd = index;
        break;
      }
    }
    // The release's bullets, each a "- " line and the lines up to the next.
    final bullets = <String>[];
    for (final line in lines.sublist(release + 1, releaseEnd)) {
      if (line.startsWith("- ")) {
        bullets.add(line);
      } else if (bullets.isNotEmpty) {
        bullets.last = "${bullets.last}\n$line";
      }
    }
    final sourceAt = bullets.indexWhere((bullet) {
      return bullet.startsWith("- Added an availability source to ");
    });
    // Setup sanity: the scan finds the availability source's bullet.
    expect(sourceAt, isNot(-1));
    final zonedAt = bullets.indexWhere((bullet) {
      return bullet.contains("`CalendarZonedDataSource`");
    });
    final missing = <String>[
      if (zonedAt != sourceAt + 1) "a bullet after the availability source's",
      if (zonedAt != -1)
        for (final name in <String>[
          for (final name in shownBy["entries/calendar_data_source.dart"]!)
            if (name.contains("Zoned")) name,
          "CachingCalendarStore.zoned",
          "CalendarWorkspaceController.zoned",
          "CalendarStore.allowsDeviceZone",
          "offersDeviceZone",
          "CalendarSettingsSheet",
          "CalendarSettingsZoneSection",
          "showCalendarSettings",
          "CalendarZonePanel",
        ])
          if (!bullets[zonedAt].contains("`$name`")) name,
    ];
    expect(missing, isEmpty);
  });
}
