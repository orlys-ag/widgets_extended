/// The names the recurrence UI adds, reached through the package barrel
/// alone, as an app reaches them, and the kit barrel's show clauses that
/// hold them.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// Names each member the recurrence UI adds, in code never run: it is
/// judged by the compiler alone.
void namesEveryMember(
  dynamic context,
  CalendarStore<String> store,
  CalendarEntryFormDelegate<String> delegate,
  CalendarWorkspaceController<String> controller,
  CalendarKitLocalizations kit,
  CalendarLocalizations calendar,
) {
  final repeat = CalendarRepeat(rule: CalendarDailyRecurrence());
  calendarRecurrenceSummaryOf(repeat);
  CalendarRepeatField(
    value: repeat,
    startDate: DateTime(2026, 12, 7),
    onChanged: (value) {},
  );
  showCalendarEditScopeChoice(
    context,
    scopes: <CalendarEditScope>{CalendarEditScope.all},
  );
  CalendarThemeData.builtIn.repeatIcon;
  const CalendarThemeExtension().copyWith(
    repeatIcon: CalendarThemeData.builtIn.repeatIcon,
  );
  calendar.repeatingEntryLabel("Standup");
  <Object?>[
    kit.repeatLabel,
    kit.doesNotRepeatLabel,
    kit.repeatIntervalLabel,
    kit.repeatWeekdaysLabel,
    kit.repeatEndsLabel,
    kit.repeatEndsNeverLabel,
    kit.repeatEndsOnDateLabel,
    kit.repeatEndsAfterCountLabel,
    kit.repeatIntervalDays(1),
    kit.repeatIntervalWeeks(1),
    kit.repeatIntervalMonths(1),
    kit.repeatIntervalYears(1),
    kit.repeatCount(1),
    kit.repeatIntervalDecreaseTooltip,
    kit.repeatIntervalIncreaseTooltip,
    kit.repeatCountDecreaseTooltip,
    kit.repeatCountIncreaseTooltip,
    kit.repeatLockedMessage,
    kit.editScopeTitle,
    kit.deleteScopeTitle,
    kit.thisOccurrenceLabel,
    kit.thisAndFollowingLabel,
    kit.allOccurrencesLabel,
    kit.seriesRefusedMessage("Monday", "Overlaps Cut.", 0),
    kit.dailyRecurrenceSummary(1),
    kit.weeklyRecurrenceSummary(1, <String>["Monday"]),
    kit.monthlyRecurrenceSummary(1, 7),
    kit.monthlyWeekdayRecurrenceSummary(1, 1, "Monday"),
    kit.yearlyRecurrenceSummary(1, "December", 7),
    kit.otherRecurrenceSummary(CalendarDailyRecurrence()),
    kit.recurrenceCountSummary("Daily", 2),
    kit.recurrenceUntilSummary("Daily", "December", 7, 2026),
  ];
  CalendarWorkspace<String>(
    controller: controller,
    delegate: delegate,
    draftPayloadOf: (range) {
      return "";
    },
    draftColor: const Color(0xFF000000),
    offersRepeat: true,
    seriesHorizonDays: 7,
  );
  CalendarEntryForm<String>(
    store: store,
    entry: store.storedEntry("standup@2026-12-07")!,
    delegate: delegate,
    hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
    offersRepeat: true,
    seriesHorizonDays: 7,
  );
  showCalendarEntryCreateForm<String>(
    context,
    store: store,
    range: CalendarCreateRange(
      start: DateTime(2026, 12, 7, 9),
      end: DateTime(2026, 12, 7, 10),
    ),
    payload: "",
    color: const Color(0xFF000000),
    delegate: delegate,
    hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
    offersRepeat: true,
    seriesHorizonDays: 7,
  );
  showCalendarEntryEditForm<String>(
    context,
    store: store,
    id: "standup@2026-12-07",
    delegate: delegate,
    hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
    offersRepeat: true,
    seriesHorizonDays: 7,
  );
}

void main() {
  test("RN1 the package barrel names every member the recurrence UI adds, "
      "and the kit barrel shows its four names", () {
    expect(namesEveryMember, isNotNull);
    final barrel = File(
      "lib/calendar_kit/calendar_kit.dart",
    ).readAsStringSync().replaceAll("\r\n", "\n");
    final shows = RegExp(r"show([^;]*);")
        .allMatches(barrel)
        .map((match) {
          return match.group(1)!;
        })
        .join(",");
    final shown = shows.split(",").map((name) {
      return name.trim();
    }).toSet();
    for (final name in <String>[
      "CalendarRepeat",
      "CalendarRepeatField",
      "showCalendarEditScopeChoice",
      "calendarRecurrenceSummaryOf",
    ]) {
      expect(shown, contains(name));
    }
    final directives =
        File(
          "test/calendar_kit/calendar_kit_recurrence_names_test.dart",
        ).readAsLinesSync().where((line) {
          return line.startsWith("import ") || line.startsWith("export ");
        });
    for (final directive in directives) {
      expect(
        directive.contains("'dart:") ||
            directive.contains("package:flutter_test/flutter_test.dart") ||
            directive.contains(
              "package:widgets_extended/widgets_extended.dart",
            ),
        isTrue,
        reason: directive,
      );
    }
  });
}
