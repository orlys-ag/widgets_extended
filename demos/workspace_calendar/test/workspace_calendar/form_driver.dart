/// Finders and actions on the item form, the one place the demo's tests
/// read the form's structure from; `calendar_harness.dart` exports it.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/composition/calendar_date_time_picker.dart'
    show
        dateTimePickerDateSegmentKey,
        dateTimePickerTimeKey,
        dateTimePickerTimeSegmentKey;
import 'package:widgets_extended/calendar/views/time_picker.dart'
    show
        TimePickerRules,
        timePickerAmKey,
        timePickerAmPmColumnKey,
        timePickerHourColumnKey,
        timePickerHourRowKey,
        timePickerMinuteColumnKey,
        timePickerMinuteRowKey,
        timePickerPmKey;
import 'package:widgets_extended/calendar/views/day_cell.dart' show DayCell;
import 'package:widgets_extended/calendar/views/week_strip.dart'
    show weekStripDayKey;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart'
    show parseIsoDate;
import 'package:widgets_extended/widgets_extended.dart';
import 'package:workspace_calendar/src/calendar_item.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show
        scheduleAllDayKey,
        scheduleEndErrorKey,
        scheduleEndKey,
        scheduleEndPanelKey,
        scheduleEndTimeKey,
        scheduleStartErrorKey,
        scheduleStartKey,
        scheduleStartPanelKey,
        scheduleStartTimeKey;
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show formKindPickerKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_heading.dart'
    show
        scheduleLengthKey;

/// The form's labelled field of [label]: the one under a
/// [CalendarLabeledFormField] of [label].
Finder _labeled(String label) {
  return find.widgetWithText(CalendarLabeledFormField, label);
}

/// The form's text field labelled [label].
Finder fieldFinder(String label) {
  return find.descendant(of: _labeled(label), matching: find.byType(TextField));
}

/// The text of the form's text field labelled [label].
String fieldText(WidgetTester tester, String label) {
  return tester.widget<TextField>(fieldFinder(label)).controller!.text;
}

/// The form's dropdown labelled [label].
Finder dropdownFinder(String label) {
  return find.descendant(
    of: _labeled(label),
    matching: find.byWidgetPredicate((widget) {
      return widget is DropdownButtonFormField;
    }),
  );
}

/// The text [option] in the form's dropdown labelled [label].
Finder dropdownShows(String label, String option) {
  return find.descendant(
    of: dropdownFinder(label),
    matching: find.text(option),
  );
}

/// The create flow's type picker, the sheet's first page.
Finder typePickerFinder() {
  return find.byKey(formKindPickerKey);
}

/// Taps [type]'s row in the create flow's type picker, which grows the
/// sheet into the form for a new item of that type.
Future<void> pickType(WidgetTester tester, String type) async {
  expect(typePickerFinder(), findsOneWidget);
  await tester.tap(
    find.descendant(of: typePickerFinder(), matching: find.text(type)),
  );
  await tester.pumpAndSettle();
}

/// Leaves a new item's open form and closes its sheet: Back to the type
/// picker, then the picker's Cancel; each settles.
Future<void> leaveCreate(WidgetTester tester) async {
  await tester.tap(formButton("Back"));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(of: typePickerFinder(), matching: find.text("Cancel")),
  );
  await tester.pumpAndSettle();
}

/// The form's Save button.
Finder saveFinder() {
  return find.byType(FilledButton);
}

/// The form's text button labelled [label]: Cancel, Delete or Close.
Finder formButton(String label) {
  return find.widgetWithText(TextButton, label);
}

/// Whether [button] takes a press.
bool isEnabled(WidgetTester tester, Finder button) {
  return tester.widget<ButtonStyleButton>(button).onPressed != null;
}

/// The key of the form's time labelled [label].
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

/// The time labelled [label], "Start time" or "End time", that the form's
/// Start or End row shows after its day for a timed schedule; a tap on it
/// is a tap on its row.
Finder timeFieldFinder(String label) {
  return find.byKey(_timeFieldKey(label));
}

/// The text [time] in the form's time labelled [label].
Finder timeFieldShows(String label, String time) {
  return find.descendant(of: timeFieldFinder(label), matching: find.text(time));
}

/// Whether the [InkWell] of the row of the form's time labelled [label] has
/// a tap, which a row whose picker is closed has where it takes input.
bool timeFieldTakesInput(WidgetTester tester, String label) {
  return tester
          .widget<InkWell>(
            find.descendant(
              of: find.byKey(_timeRowKey(label)),
              matching: find.byType(InkWell),
            ),
          )
          .onTap !=
      null;
}

/// The time picker of the row of the form's time labelled [label]: the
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

/// Opens the time picker of the row of the form's time labelled [label]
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
    matching: find.byType(CalendarDateTimePicker<ItemPayload>),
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

/// Closes the picker of the row of the form's time labelled [label] with a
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

/// The open time picker of the form's time labelled [label].
CalendarTimePicker _openPicker(WidgetTester tester, String label) {
  return tester.widget<CalendarTimePicker>(timePickerFinder(label));
}

/// Whether the open time picker of the form's time labelled [label]
/// offers [time], as the [TimePickerRules] it builds its rows from give it:
/// in its range, on its steps, and accepted by its own check. The read
/// builds nothing and leaves the form as it is.
bool timeEnabled(WidgetTester tester, String label, String time) {
  return TimePickerRules.of(
    _openPicker(tester, label),
  ).offers(clockMinute(time));
}

/// The minutes the open time picker of the form's time labelled [label]
/// offers, ascending, as the [TimePickerRules] it builds its rows from give
/// them: neither a value it shows out of range or off its steps nor a time
/// it refuses is among them. The read builds nothing and leaves the form as
/// it is.
List<int> offeredTimes(WidgetTester tester, String label) {
  return TimePickerRules.of(_openPicker(tester, label)).offeredTimes().toList();
}

/// Picks [time] as the form's time labelled [label] as a user does:
/// opens its picker, expects it to offer [time], brings it into view, and
/// drags onto its pill each of its rows of [time] that lies off it, the
/// AM/PM column's on the 12-hour clock, then the Hour column's and the
/// Minute column's, each column's pick settling before the next drag. It
/// expects the picker's value to be [time] after the last, brings the row
/// back into view, and closes the picker.
///
/// Each drag is a pick the form takes, so the form passes through the
/// times between, and a time the picker offers only while the form holds
/// it cannot be picked back once a drag has left it.
Future<void> pickTime(WidgetTester tester, String label, String time) async {
  await openTimePicker(tester, label);
  expect(
    timeEnabled(tester, label, time),
    isTrue,
    reason: "$label takes $time",
  );
  await tester.ensureVisible(timePickerFinder(label));
  await tester.pumpAndSettle();
  final minute = clockMinute(time);
  final rules = TimePickerRules.of(_openPicker(tester, label));
  if (rules.twelveHour) {
    await _dragToPill(
      tester,
      label,
      timePickerAmPmColumnKey,
      TimePickerRules.isPm(minute) ? timePickerPmKey : timePickerAmKey,
    );
  }
  await _dragToPill(
    tester,
    label,
    timePickerHourColumnKey,
    timePickerHourRowKey(rules.hourOf(minute)),
  );
  await _dragToPill(
    tester,
    label,
    timePickerMinuteColumnKey,
    timePickerMinuteRowKey(minute % 60),
  );
  expect(
    _openPicker(tester, label).value,
    minute,
    reason: "$label shows $time",
  );
  await closeTimePicker(tester, label);
}

/// Drags the column keyed [columnKey] of the open time picker of the
/// form's time labelled [label] until its row keyed [rowKey] lies on the
/// column's centre, where its pill is, and lets the pick settle; a row
/// within 0.5 px of the centre is left.
///
/// The finger goes down on the column's centre row and moves 20 px up and
/// back, past the touch slop, so the column takes the drag. It then moves
/// by the row's distance to the centre, read as the row lies then, in
/// steps of at most 8 px 50 ms apart, and rests 200 ms before its lift, so
/// it lifts with no speed and the column lands on the row. A row the
/// column does not paint has a centre too, through the column's paint
/// transform.
Future<void> _dragToPill(
  WidgetTester tester,
  String label,
  Key columnKey,
  Key rowKey,
) async {
  final column = find.descendant(
    of: timePickerFinder(label),
    matching: find.byKey(columnKey),
  );
  final row = find.descendant(
    of: timePickerFinder(label),
    matching: find.byKey(rowKey),
  );
  final centre = tester.getCenter(column).dy;
  if ((tester.getCenter(row).dy - centre).abs() < 0.5) {
    return;
  }
  final gesture = await tester.startGesture(tester.getCenter(column));
  await gesture.moveBy(const Offset(0.0, -20.0));
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(0.0, 20.0));
  await tester.pump(const Duration(milliseconds: 50));
  var left = centre - tester.getCenter(row).dy;
  while (left.abs() > 0.0) {
    final step = left.abs() > 8.0 ? 8.0 * left.sign : left;
    await gesture.moveBy(Offset(0.0, step));
    await tester.pump(const Duration(milliseconds: 50));
    left -= step;
  }
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Picks [option] in the form's dropdown labelled [label]: opens its menu,
/// which opens scrolled to the value it shows, jumps the menu to its top
/// and scrolls down until the option shows.
Future<void> chooseOption(
  WidgetTester tester,
  String label,
  String option,
) async {
  await tester.tap(dropdownFinder(label));
  await tester.pumpAndSettle();
  final menu = find.byType(Scrollable).last;
  final position = tester.state<ScrollableState>(menu).position;
  position.jumpTo(position.minScrollExtent);
  await tester.pump();
  final item = find.descendant(of: menu, matching: find.text(option));
  await tester.scrollUntilVisible(item, 100.0, scrollable: menu);
  // Centred, as an item scrolled to the menu's edge can sit under it.
  await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

/// The form's row of the day named [label]: the Start row for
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

/// The message under the form's Start or End row, [row], that reads
/// [message].
Finder rowMessage(String row, String message) {
  final ValueKey<String> key;
  switch (row) {
    case "Start":
      key = scheduleStartErrorKey;
    case "End":
      key = scheduleEndErrorKey;
    default:
      throw ArgumentError.value(row, "row", "names no row");
  }
  return find.descendant(
    of: find.byKey(key),
    matching: find.text(message),
    matchRoot: true,
  );
}

/// The day the form's Start or End row, [row], shows: of the texts it
/// shows, its label, its day and, for a timed schedule, its time, the
/// second.
String _rowDay(WidgetTester tester, Finder row) {
  return tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .elementAt(1)
      .data!;
}

/// The form's row of the day labelled [label] showing the day [date] names,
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

/// The key of the panel under the form's row of the day labelled [label].
ValueKey<String> _datePanelKey(String label) {
  switch (label) {
    case "Start date":
      return scheduleStartPanelKey;
    case "End date":
      return scheduleEndPanelKey;
  }
  throw ArgumentError.value(label, "label", "names no day");
}

/// The day picker of the form's row of the day labelled [label],
/// "Start date" or "End date": the [CalendarDayPicker] in the panel under
/// the row.
Finder dayPickerFinder(String label) {
  return find.descendant(
    of: find.byKey(_datePanelKey(label)),
    matching: find.byType(CalendarDayPicker<ItemPayload>),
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

/// Opens the day picker of the form's day labelled [label] where it does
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

/// Closes the day picker of the form's day labelled [label] with a tap on
/// its row where it is open, brought into view first, and lets it settle.
Future<void> closeDayPicker(WidgetTester tester, String label) async {
  if (dayPickerFinder(label).evaluate().isEmpty) {
    return;
  }
  await _revealDateField(tester, label);
  await tester.tap(formDateFinder(label));
  await tester.pumpAndSettle();
}

/// The cell of [day] in the week row of the day picker of the form's day
/// labelled [label].
Finder _weekCell(String label, DateTime day) {
  return find.descendant(
    of: dayPickerFinder(label),
    matching: find.byKey(weekStripDayKey(day)),
  );
}

/// Picks [day] as the form's day labelled [label] as a user does: opens
/// its day picker, expects the picker's week row to hold [day], taps it,
/// brings the row back into view and closes the picker.
Future<void> pickFormDay(
  WidgetTester tester,
  String label,
  DateTime day,
) async {
  await openDayPicker(tester, label);
  final cell = _weekCell(label, day);
  expect(cell, findsOneWidget, reason: "$label's week row holds $day");
  await tester.tap(cell);
  await tester.pumpAndSettle();
  await closeDayPicker(tester, label);
}

/// Whether the open day picker of the form's day labelled [label] takes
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

/// Expects the form's Start date to name [day], an ISO date, and its End
/// date the day [days] - 1 days after it ([formDateShows]).
void expectFormDays(String day, int days) {
  expect(formDateShows("Start date", day), findsOneWidget);
  expect(
    formDateShows(
      "End date",
      CalendarDates.isoDate(
        CalendarDates.addDays(parseIsoDate(day)!, days - 1),
      ),
    ),
    findsOneWidget,
  );
}

/// The schedule the open form shows, its lines joined by "\n": its start,
/// then its end, each its row's day and, for a timed schedule, a comma and
/// its row's time; then the length its heading's pill writes, where it
/// shows one: "Wed, Apr 22, 09:00\nWed, Apr 22, 10:00\n1h".
String formSchedule(WidgetTester tester) {
  String timeOf(String label) {
    return tester
        .widget<Text>(
          find.descendant(
            of: timeFieldFinder(label),
            matching: find.byType(Text),
          ),
        )
        .data!;
  }

  final timed = timeFieldFinder("Start time").evaluate().isNotEmpty;
  final length = find.byKey(scheduleLengthKey);
  return <String>[
    for (final (date, time) in <(String, String)>[
      ("Start date", "Start time"),
      ("End date", "End time"),
    ])
      timed
          ? "${_rowDay(tester, formDateFinder(date))}, ${timeOf(time)}"
          : _rowDay(tester, formDateFinder(date)),
    if (length.evaluate().isNotEmpty) tester.widget<Text>(length).data!,
  ].join("\n");
}

/// The form's All day switch.
Finder allDaySwitch() {
  return find.byKey(scheduleAllDayKey);
}

/// Whether the form's All day switch is on; false where it does not show.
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

/// Expects the create flow, picks [type], and expects its form prefilled
/// with [day], [start] to [end], ending on [day]; then leaves it.
Future<void> expectCreateForm(
  WidgetTester tester, {
  required String type,
  required String day,
  required String start,
  required String end,
}) async {
  expect(find.text("New item"), findsOneWidget);
  await pickType(tester, type);
  expectFormDays(day, 1);
  expect(timeFieldShows("Start time", start), findsOneWidget);
  expect(timeFieldShows("End time", end), findsOneWidget);
  await leaveCreate(tester);
}

/// The form's errors, keyed `start` and `end`, for a change of the stored
/// [from], or of a new entry where it is null, to the times [to] under
/// [policy] at [now], in the calendar's whole day of 15-minute slots: what
/// [CalendarEntryForm.scheduleMessagesOf] makes of the check's problems.
Map<String, String> formErrorsOf<T>(
  CalendarEditPolicy<T> policy,
  CalendarNow now,
  CalendarEntry<T>? from,
  ({DateTime start, DateTime end}) to, {
  required bool isAllDay,
}) {
  return CalendarEntryForm.scheduleMessagesOf(
    CalendarScheduleCheck<T>(
      schedule: CalendarSchedule.of(to.start, to.end, isAllDay: isAllDay),
      rules: CalendarEditRules<T>(
        policy: policy,
        hours: CalendarDayHours.allDay,
        slotMinutes: CalendarDates.defaultSlotMinutes,
      ),
      now: now,
      entry: from,
    ).problems,
  );
}
