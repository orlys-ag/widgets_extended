/// The kit's public names through the package barrel alone: a host that
/// imports nothing of the package but
/// `package:widgets_extended/widgets_extended.dart` names each class, type
/// and function the kit barrel shows, and each type the workspace's
/// members take or return.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile = "test/calendar_kit/calendar_kit_public_names_test.dart";

/// The kit barrel, from the package root.
const String barrelPath = "lib/calendar_kit/calendar_kit.dart";

/// The package barrel, from the package root.
const String packageBarrelPath = "lib/widgets_extended.dart";

/// The barrels of the calendar and scheduling modules, from the package
/// root, which the package barrel re-exports beside the kit's.
const List<String> moduleBarrelPaths = <String>[
  "lib/calendar/calendar.dart",
  "lib/scheduling/scheduling.dart",
];

/// The names the show clauses of [source], a library's text, list.
Set<String> shownNames(String source) {
  return <String>{
    for (final clause in RegExp(
      r"^export\s+'[^']+'\s+show\s+([^;]+);",
      multiLine: true,
    ).allMatches(source))
      for (final name in clause.group(1)!.split(","))
        if (name.trim().isNotEmpty) name.trim(),
  };
}

void main() {
  test("KP1 a file that imports of this package only its barrel names the "
      "kit theme, its strings, the settings value, the ready settings sheet "
      "and its opener, each settings section, the zone section's "
      "controller, the schedule editor, heading, summary and overlap "
      "notice, the styled entry builders with their block, chip and card, "
      "the entry form with its delegate, fields, session, refusal, entry "
      "kinds, labeled field, openers and delete confirmation, the schema "
      "delegate with its field specs and choices, and the workspace with "
      "its controller: every name the kit barrel shows", () {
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
          if (!uri.startsWith("dart:") &&
              !uri.startsWith("package:flutter_test/"))
            uri,
      ],
      <String>["package:widgets_extended/widgets_extended.dart"],
    );

    // Each reference compiles only where the package barrel shows its name.
    final types = <Type>[
      CalendarKitThemeData,
      CalendarKitTheme,
      CalendarKitThemeExtension,
      CalendarKitLocalizations,
      DefaultCalendarKitLocalizations,
      CalendarSettings,
      CalendarRepeat,
      CalendarSettingsSheet,
      CalendarSettingsZoneSection,
      CalendarZoneManagingController,
      CalendarSettingsDaysSection,
      CalendarSettingsSlotSection,
      CalendarSettingsStepSection,
      CalendarSettingsHoursSection,
      CalendarSettingsOverlapSection,
      CalendarScheduleEditor<String>,
      CalendarScheduleEditorState<String>,
      CalendarScheduleHeading<String>,
      CalendarScheduleSummary<String>,
      CalendarScheduleOverlapNotice<String>,
      CalendarKitEntryStyle,
      CalendarKitEntryBuilders<String>,
      CalendarKitEntryBlock<String>,
      CalendarKitEntryChip<String>,
      CalendarKitEntryCard<String>,
      CalendarEntryFormDelegate<String>,
      CalendarEntryFormFields<String>,
      CalendarEntryFormSession<String>,
      CalendarEntryFormRefusal,
      CalendarEntryKind<String>,
      CalendarLabeledFormField,
      CalendarRepeatField,
      CalendarEntryForm<String>,
      CalendarSchemaFormDelegate<String>,
      CalendarFormFieldSpec,
      CalendarFormChoice,
      CalendarWorkspace<String>,
      CalendarWorkspaceController<String>,
    ];
    CalendarKitEntryStyle edgeOf(CalendarEntry<String> entry) {
      return CalendarKitEntryStyle(edge: entry.color);
    }

    final CalendarKitEntryStyleOf<String> styleOf = edgeOf;
    final others = <String, Object>{
      "CalendarKitEntryStyleOf": styleOf,
      "showCalendarSettings": showCalendarSettings,
      "showCalendarEntryCreateForm": showCalendarEntryCreateForm<String>,
      "showCalendarEntryEditForm": showCalendarEntryEditForm<String>,
      "showCalendarEntryDetails": showCalendarEntryDetails<String>,
      "showCalendarEntryDeleteConfirmation":
          showCalendarEntryDeleteConfirmation,
      "calendarRecurrenceSummaryOf": calendarRecurrenceSummaryOf,
      "showCalendarEditScopeChoice": showCalendarEditScopeChoice,
    };

    expect(<String>{
      for (final type in types) "$type".split("<").first,
      ...others.keys,
    }, shownNames(File(barrelPath).readAsStringSync()));
  });

  test("KP2 the kit barrel shows the entry form with its openers, delete "
      "confirmation, delegate, fields, session, refusal, entry kinds and "
      "labeled field, the schema delegate with its field specs and "
      "choices, and the styled entry builders with their block, chip and "
      "card", () {
    const entryParts = <String>{
      "CalendarEntryFormDelegate",
      "CalendarEntryFormFields",
      "CalendarEntryFormRefusal",
      "CalendarEntryFormSession",
      "CalendarEntryKind",
      "CalendarLabeledFormField",
      "CalendarEntryForm",
      "showCalendarEntryCreateForm",
      "showCalendarEntryDeleteConfirmation",
      "showCalendarEntryDetails",
      "showCalendarEntryEditForm",
      "CalendarKitEntryBlock",
      "CalendarKitEntryBuilders",
      "CalendarKitEntryCard",
      "CalendarKitEntryChip",
      "CalendarFormChoice",
      "CalendarFormFieldSpec",
      "CalendarSchemaFormDelegate",
    };
    expect(
      entryParts.difference(shownNames(File(barrelPath).readAsStringSync())),
      isEmpty,
    );
  });

  test("KP3 the kit barrel shows the workspace and its controller", () {
    const workspaceParts = <String>{
      "CalendarWorkspace",
      "CalendarWorkspaceController",
    };
    expect(
      workspaceParts.difference(
        shownNames(File(barrelPath).readAsStringSync()),
      ),
      isEmpty,
    );
  });

  test("KP4 a file that imports of this package only its barrel names the "
      "workspace, its controller and each type their members take or "
      "return, each shown by the kit, calendar or scheduling barrel, which "
      "the package barrel re-exports", () {
    // Each reference compiles only where the package barrel shows its name,
    // and a function type's alias is named by its key, as its Type prints
    // the function type.
    final types = <String, Type>{
      "CalendarWorkspace": CalendarWorkspace<String>,
      "CalendarWorkspaceController": CalendarWorkspaceController<String>,
      "CalendarStore": CalendarStore<String>,
      "CalendarDataSource": CalendarDataSource<String>,
      "CalendarZonedDataSource": CalendarZonedDataSource<String>,
      "CalendarSourceChange": CalendarSourceChange<String>,
      "Location": Location,
      "CalendarSettings": CalendarSettings,
      "CalendarEditPolicy": CalendarEditPolicy<String>,
      "CalendarViewKind": CalendarViewKind,
      "CalendarController": CalendarController,
      "CalendarZoneController": CalendarZoneController,
      "CalendarEntryFormDelegate": CalendarEntryFormDelegate<String>,
      "CalendarCreateRange": CalendarCreateRange,
      "CalendarEntryKind": CalendarEntryKind<String>,
      "CalendarKitEntryStyleOf": CalendarKitEntryStyleOf<String>,
      "CalendarKitThemeData": CalendarKitThemeData,
      "CalendarBlockBuilder": CalendarBlockBuilder<String>,
      "CalendarChipBuilder": CalendarChipBuilder<String>,
      "CalendarCardBuilder": CalendarCardBuilder<String>,
      "CalendarShownEntry": CalendarShownEntry<String>,
      "CalendarLoadingBuilder": CalendarLoadingBuilder,
      "CalendarFailureBuilder": CalendarFailureBuilder,
      "CalendarEntry": CalendarEntry<String>,
      "CalendarSlotSearch": CalendarSlotSearch,
    };
    final shown = <String>{
      for (final path in <String>[barrelPath, ...moduleBarrelPaths])
        ...shownNames(File(path).readAsStringSync()),
    };
    expect(types.keys.toSet().difference(shown), isEmpty);
    final packageBarrel = File(packageBarrelPath).readAsLinesSync();
    for (final path in <String>[barrelPath, ...moduleBarrelPaths]) {
      expect(
        packageBarrel,
        contains("export '${path.substring("lib/".length)}';"),
      );
    }
  });

  test("KP5 a file that imports of this package only its barrel names the "
      "types the workspace's booking members take, each shown by the "
      "calendar or scheduling barrel, which the package barrel "
      "re-exports", () {
    // Each reference compiles only where the package barrel shows its name.
    final types = <String, Type>{
      "CalendarResource": CalendarResource,
      "CalendarMoveRequest": CalendarMoveRequest<String>,
    };
    final shown = <String>{
      for (final path in moduleBarrelPaths)
        ...shownNames(File(path).readAsStringSync()),
    };
    expect(types.keys.toSet().difference(shown), isEmpty);
    final packageBarrel = File(packageBarrelPath).readAsLinesSync();
    for (final path in moduleBarrelPaths) {
      expect(
        packageBarrel,
        contains("export '${path.substring("lib/".length)}';"),
      );
    }
  });
}
