/// Finders and actions on the kit's schedule editor, the one place its
/// tests read the editor's structure from, as a user reaches it: its rows'
/// days and times, the pickers they open, and the All day switch.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar/composition/calendar_date_time_picker.dart'
    show
        dateTimePickerDateSegmentKey,
        dateTimePickerTimeKey,
        dateTimePickerTimeSegmentKey;
import 'package:widgets_extended/calendar/views/day_cell.dart' show DayCell;
import 'package:widgets_extended/calendar/views/time_picker.dart'
    show TimePickerRules;
import 'package:widgets_extended/calendar/views/week_strip.dart'
    show weekStripDayKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show
        scheduleAllDayKey,
        scheduleEndKey,
        scheduleEndPanelKey,
        scheduleEndTimeKey,
        scheduleStartKey,
        scheduleStartPanelKey,
        scheduleStartTimeKey;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart'
    show parseIsoDate;
import 'package:widgets_extended/widgets_extended.dart';

/// The text field labelled [label]: the one under a
/// [CalendarLabeledFormField] of [label], as the form's title and the
/// schema delegate's fields lie, or the one whose decoration names it, as
/// a host's own field may.
Finder fieldFinder(String label) {
  return find.byElementPredicate((element) {
    final widget = element.widget;
    if (widget is! TextField) {
      return false;
    }
    if (widget.decoration?.labelText == label) {
      return true;
    }
    return element
            .findAncestorWidgetOfExactType<CalendarLabeledFormField>()
            ?.label ==
        label;
  }, description: 'text field labelled "$label"');
}

/// The text of the text field labelled [label].
String fieldText(WidgetTester tester, String label) {
  return tester.widget<TextField>(fieldFinder(label)).controller!.text;
}

/// Whether [button] takes a press.
bool isEnabled(WidgetTester tester, Finder button) {
  return tester.widget<ButtonStyleButton>(button).onPressed != null;
}

/// The key of the editor's time labelled [label].
ValueKey<String> _timeFieldKey(String label) {
  switch (label) {
    case "Start time":
      return scheduleStartTimeKey;
    case "End time":
      return scheduleEndTimeKey;
  }
  throw ArgumentError.value(label, "label", "names no time");
}

/// The key of the row of the time labelled [label], "Start time" or
/// "End time".
ValueKey<String> _timeRowKey(String label) {
  switch (label) {
    case "Start time":
      return scheduleStartKey;
    case "End time":
      return scheduleEndKey;
  }
  throw ArgumentError.value(label, "label", "names no time");
}

/// The time labelled [label], "Start time" or "End time", that the editor's
/// Start or End row shows after its day for a timed schedule; a tap on it
/// is a tap on its row.
Finder timeFieldFinder(String label) {
  return find.byKey(_timeFieldKey(label));
}

/// The text [time] in the editor's time labelled [label].
Finder timeFieldShows(String label, String time) {
  return find.descendant(of: timeFieldFinder(label), matching: find.text(time));
}

/// The time picker of the row of the editor's time labelled [label]: the
/// [CalendarTimePicker] whose [CalendarTimePicker.subject] is that row's
/// key.
Finder timePickerFinder(String label) {
  final key = _timeRowKey(label);
  return find.byWidgetPredicate((widget) {
    return widget is CalendarTimePicker && widget.subject == key;
  }, description: "the time picker of $label");
}

/// The minute after midnight [time] names, written "HH:MM" on the 24-hour
/// clock: "09:30" is 570, and "24:00" is 1440.
int clockMinute(String time) {
  final match = RegExp(r"^(\d{2}):(\d{2})$").firstMatch(time);
  if (match == null) {
    throw ArgumentError.value(time, "time", "is not HH:MM");
  }
  return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
}

/// Opens the time picker of the row of the editor's time labelled [label]
/// where it is not open: a tap on the row, brought into view first, where
/// its panel is closed, then a tap on the Time segment of its picker's view
/// control where the picker shows its day picker; each settles.
Future<void> openTimePicker(WidgetTester tester, String label) async {
  if (timePickerFinder(label).evaluate().isNotEmpty) {
    return;
  }
  final row = find.byKey(_timeRowKey(label));
  final panel = find.byKey(
    label == "Start time" ? scheduleStartPanelKey : scheduleEndPanelKey,
  );
  final picker = find.descendant(
    of: panel,
    matching: find.byType(CalendarDateTimePicker<String>),
  );
  if (picker.evaluate().isEmpty) {
    await revealForTap(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }
  if (timePickerFinder(label).evaluate().isEmpty) {
    final segment = find.descendant(
      of: panel,
      matching: find.byKey(dateTimePickerTimeSegmentKey),
    );
    await revealForTap(tester, segment);
    await tester.tap(segment);
    await tester.pumpAndSettle();
  }
}

/// Closes the picker of the row of the editor's time labelled [label] with a
/// tap on the row where its time picker shows, brought into view first,
/// and lets it settle.
Future<void> closeTimePicker(WidgetTester tester, String label) async {
  if (timePickerFinder(label).evaluate().isEmpty) {
    return;
  }
  final row = find.byKey(_timeRowKey(label));
  await revealForTap(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// The open time picker of the editor's time labelled [label].
CalendarTimePicker _openPicker(WidgetTester tester, String label) {
  return tester.widget<CalendarTimePicker>(timePickerFinder(label));
}

/// Whether the open time picker of the editor's time labelled [label]
/// offers [time], as the [TimePickerRules] it builds its rows from give it:
/// in its range, on its steps, and accepted by its own check. The read
/// builds nothing and leaves the editor as it is.
bool timeEnabled(WidgetTester tester, String label, String time) {
  return TimePickerRules.of(
    _openPicker(tester, label),
  ).offers(clockMinute(time));
}

/// The minutes the open time picker of the editor's time labelled [label]
/// offers, ascending, as the [TimePickerRules] it builds its rows from give
/// them: neither a value it shows out of range or off its steps nor a time
/// it refuses is among them. The read builds nothing and leaves the editor
/// as it is.
List<int> offeredTimes(WidgetTester tester, String label) {
  return TimePickerRules.of(_openPicker(tester, label)).offeredTimes().toList();
}

/// The editor's row of the day named [label]: the Start row for
/// "Start date" and the End row for "End date".
Finder formDateFinder(String label) {
  switch (label) {
    case "Start date":
      return find.byKey(scheduleStartKey);
    case "End date":
      return find.byKey(scheduleEndKey);
  }
  throw ArgumentError.value(label, "label", "names no day");
}

/// The editor's row of the day labelled [label] showing the day [date] names,
/// an ISO date, as the row writes it, with its weekday: "Wed, Apr 22".
Finder formDateShows(String label, String date) {
  return find.descendant(
    of: formDateFinder(label),
    matching: find.text(
      const DefaultMaterialLocalizations().formatMediumDate(
        parseIsoDate(date)!,
      ),
    ),
  );
}

/// The key of the panel under the editor's row of the day labelled [label].
ValueKey<String> _datePanelKey(String label) {
  switch (label) {
    case "Start date":
      return scheduleStartPanelKey;
    case "End date":
      return scheduleEndPanelKey;
  }
  throw ArgumentError.value(label, "label", "names no day");
}

/// The day picker of the editor's row of the day labelled [label],
/// "Start date" or "End date": the [CalendarDayPicker] in the panel under
/// the row.
Finder dayPickerFinder(String label) {
  return find.descendant(
    of: find.byKey(_datePanelKey(label)),
    matching: find.byType(CalendarDayPicker<String>),
  );
}

/// Scrolls what [finder] finds the least into view where part of it lies
/// outside, as a user does before a tap: up until its top shows, or down
/// until its bottom does; and lets it settle. What lies in view stays where
/// it is.
Future<void> revealForTap(WidgetTester tester, Finder finder) async {
  final target = tester.element(finder);
  for (final policy in <ScrollPositionAlignmentPolicy>[
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    await Scrollable.ensureVisible(target, alignmentPolicy: policy);
  }
  await tester.pumpAndSettle();
}

/// Scrolls the row of the day labelled [label] into view where part of it
/// lies outside, as a user does before a tap ([revealForTap]).
Future<void> _revealDateField(WidgetTester tester, String label) {
  return revealForTap(tester, formDateFinder(label));
}

/// Whether the picker in the panel under the row of the day labelled
/// [label] shows its time view, under which its day picker lies hidden.
bool _showsTimeView(String label) {
  return find
      .descendant(
        of: find.byKey(_datePanelKey(label)),
        matching: find.byKey(dateTimePickerTimeKey),
      )
      .evaluate()
      .isNotEmpty;
}

/// Opens the day picker of the editor's day labelled [label] where it does
/// not show: a tap on its row, brought into view first, where its panel is
/// closed, or a tap on the Date segment of its picker's view control where
/// the picker shows its time view; each settles.
Future<void> openDayPicker(WidgetTester tester, String label) async {
  if (dayPickerFinder(label).evaluate().isEmpty) {
    await _revealDateField(tester, label);
    await tester.tap(formDateFinder(label));
    await tester.pumpAndSettle();
  }
  if (_showsTimeView(label)) {
    final segment = find.descendant(
      of: find.byKey(_datePanelKey(label)),
      matching: find.byKey(dateTimePickerDateSegmentKey),
    );
    await revealForTap(tester, segment);
    await tester.tap(segment);
    await tester.pumpAndSettle();
  }
}

/// Closes the day picker of the editor's day labelled [label] with a tap on
/// its row where it is open, brought into view first, and lets it settle.
Future<void> closeDayPicker(WidgetTester tester, String label) async {
  if (dayPickerFinder(label).evaluate().isEmpty) {
    return;
  }
  await _revealDateField(tester, label);
  await tester.tap(formDateFinder(label));
  await tester.pumpAndSettle();
}

/// The cell of [day] in the week row of the day picker of the editor's day
/// labelled [label].
Finder _weekCell(String label, DateTime day) {
  return find.descendant(
    of: dayPickerFinder(label),
    matching: find.byKey(weekStripDayKey(day)),
  );
}

/// Whether the open day picker of the editor's day labelled [label] takes
/// [day], a day its week row holds: whether the [DayCell] of [day]
/// there is drawn other than disabled.
bool dayEnabled(WidgetTester tester, String label, DateTime day) {
  return tester
          .widget<DayCell>(
            find.descendant(
              of: _weekCell(label, day),
              matching: find.byType(DayCell),
            ),
          )
          .enabled !=
      false;
}

/// The editor's All day switch.
Finder allDaySwitch() {
  return find.byKey(scheduleAllDayKey);
}

/// Whether the editor's All day switch is on; false where it does not show.
bool formAllDayOn() {
  final switches = find
      .descendant(
        of: allDaySwitch(),
        matching: find.byType(Switch),
        matchRoot: true,
      )
      .evaluate();
  return switches.isNotEmpty && (switches.single.widget as Switch).value;
}
