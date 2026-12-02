/// What the kit's schedule tests share: their entries, checks and stores,
/// the host that pumps the editor between its heading and its overlap
/// notice, the themes they move under, and the finders of the editor's
/// rows, panels and pickers, the heading's pill, the notice's cards and the
/// summary's text.
library;

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar/composition/calendar_date_time_picker.dart'
    show dateTimePickerTimeSegmentKey;
import 'package:widgets_extended/calendar/views/time_picker.dart'
    show timePickerHourColumnKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show
        scheduleEndKey,
        scheduleEndPanelKey,
        scheduleStartKey,
        scheduleStartPanelKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_heading.dart'
    show scheduleLengthKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_overlap_notice.dart'
    show
        scheduleOverlapAxisKey,
        scheduleOverlapBarKey,
        scheduleOverlapCardKey,
        scheduleOverlapKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_summary.dart'
    show scheduleSummaryKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_driver.dart';

final DateTime wednesday = DateTime(2026, 4, 22);

DateTime at(int hour, [int minute = 0]) {
  return DateTime(2026, 4, 22, hour, minute);
}

/// The colour of each [note].
const Color noteColor = Color(0xFF3F6FB5);

/// A note [id] titled [title] from [start] to [end], whose payload is its
/// title.
CalendarEntry<String> note(
  String id,
  String title,
  DateTime start,
  DateTime end, {
  bool isAllDay = false,
}) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: title,
    color: noteColor,
    payload: title,
    isAllDay: isAllDay,
  );
}

CalendarNow wednesdayStart() {
  return CalendarNow(time: wednesday, today: wednesday);
}

MemoryCalendarStore<String> storeOf(List<CalendarEntry<String>> items) {
  return MemoryCalendarStore<String>(entries: items);
}

/// The check of [schedule] under [policy] at [now] or else Wednesday's
/// start, in the calendar's whole day of 15-minute slots, for the stored
/// [entry] or a new one, with [options] or else
/// [CalendarScheduleOptions.standard], against [others]. The check reads
/// its times on the clock of [now]'s time.
CalendarScheduleCheck<String> checkOf(
  CalendarSchedule schedule, {
  CalendarEditPolicy<String> policy = const UnrestrictedEditPolicy<String>(),
  CalendarEntry<String>? entry,
  CalendarScheduleOptions? options,
  CalendarNow? now,
  List<CalendarEntry<String>> others = const <CalendarEntry<String>>[],
}) {
  return CalendarScheduleCheck<String>(
    schedule: schedule,
    rules: CalendarEditRules<String>(
      policy: policy,
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: now ?? wednesdayStart(),
    others: others,
    entry: entry,
    options: options ?? CalendarScheduleOptions.standard,
  );
}

/// Pumps the editor of [check] under its [CalendarScheduleHeading], titled
/// "Schedule", and over its [CalendarScheduleOverlapNotice], which shows
/// while the check names overlaps, in a form's order, in the calendar's
/// whole day of 15-minute slots on the 24-hour clock, on [zone]'s clock, the
/// editor's store an empty one on it, its clock [now] or else Wednesday's
/// start, the edits of the editor and the notice going to [onChanged] or
/// else nowhere, and locked where [locked]. Where [follows], each edit also
/// makes their check that of the edited schedule
/// ([CalendarScheduleCheck.withSchedule]) before it goes to [onChanged], so
/// the next frame builds the parts of the edit, as a form's does;
/// otherwise they keep [check]. Under [theme], where given, they lie under
/// that [CalendarTheme], from which the kit theme derives its defaults.
/// Under [kitTheme], where given, they draw in that kit theme, under a
/// [CalendarKitTheme] whose standard motion is [theme]'s
/// ([CalendarKitThemeData.standardMotionOf]) where [theme] is given too.
/// They lay out in [textDirection], and the editor shows the messages
/// [errors] ([CalendarScheduleEditor.errors]).
Future<void> pumpSection(
  WidgetTester tester,
  CalendarScheduleCheck<String> check, {
  Location? zone,
  ValueGetter<CalendarNow>? now,
  ValueChanged<CalendarSchedule>? onChanged,
  bool locked = false,
  bool follows = false,
  CalendarThemeData? theme,
  CalendarKitThemeData? kitTheme,
  TextDirection textDirection = TextDirection.ltr,
  Map<String, String> errors = const <String, String>{},
}) {
  final store = MemoryCalendarStore<String>(zone: zone);
  addTearDown(store.dispose);
  Widget sectionOf(
    CalendarScheduleCheck<String> check,
    ValueChanged<CalendarSchedule> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CalendarScheduleHeading(title: "Schedule", check: check, zone: zone),
        CalendarScheduleEditor(
          check: check,
          hours: CalendarDayHours.allDay,
          minuteStep: 15,
          hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
          now: now ?? wednesdayStart,
          store: store,
          locked: locked,
          errors: errors,
          onChanged: onChanged,
        ),
        CalendarScheduleOverlapNotice(
          check: check,
          hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
          zone: zone,
          locked: locked,
          onChanged: onChanged,
        ),
      ],
    );
  }

  final report = onChanged ?? (schedule) {};
  Widget home = Scaffold(
    body: SingleChildScrollView(
      child: follows
          ? _FollowingSection(
              check: check,
              onChanged: report,
              builder: sectionOf,
            )
          : sectionOf(check, report),
    ),
  );
  if (kitTheme != null) {
    home = CalendarKitTheme(
      data: theme == null
          ? kitTheme
          : kitTheme.copyWith(
              standardMotion: CalendarKitThemeData.standardMotionOf(theme),
            ),
      child: home,
    );
  }
  if (theme != null) {
    home = CalendarTheme(data: theme, child: home);
  }
  return tester.pumpWidget(
    MaterialApp(
      home: Directionality(textDirection: textDirection, child: home),
    ),
  );
}

/// The theme the motion tests give [pumpSection]: a motion of 480 ms on
/// [Curves.linear], so a panel half way through its motion is half open.
final CalendarThemeData motionTheme = CalendarThemeData.builtIn.copyWith(
  motionDuration: const Duration(milliseconds: 480),
  motionCurve: Curves.linear,
);

/// An ease-out curve, Cubic(0.2, 0.0, 0.0, 1.0): played backwards, a
/// motion on it would start slowly.
const Curve easeOut = Cubic(0.2, 0.0, 0.0, 1.0);

/// [motionTheme] on [easeOut].
final CalendarThemeData easedTheme = motionTheme.copyWith(motionCurve: easeOut);

/// The panel under the row of the field labelled [label], "Start date",
/// "Start time", "End date" or "End time", that holds the picker of the
/// row's open field.
Finder pickerPanel([String label = "Start time"]) {
  switch (label) {
    case "Start date":
    case "Start time":
      return find.byKey(scheduleStartPanelKey);
    case "End date":
    case "End time":
      return find.byKey(scheduleEndPanelKey);
  }
  throw ArgumentError.value(label, "label", "names no field");
}

/// The height of the picker panel of the row of the field labelled
/// [label].
double panelHeight(WidgetTester tester, [String label = "Start time"]) {
  return tester.getSize(pickerPanel(label)).height;
}

/// The date-time picker in the panel under the row of the field labelled
/// [label].
Finder panelPicker([String label = "Start time"]) {
  return find.descendant(
    of: pickerPanel(label),
    matching: find.byType(CalendarDateTimePicker<String>),
  );
}

/// The height of the open panel of the row of the field labelled [label]
/// at rest: its picker's, which the panel lays out at full height while it
/// grows or shrinks, and the gap above it.
double settledPanelHeight(WidgetTester tester, [String label = "Start time"]) {
  return tester.getSize(panelPicker(label)).height + 12.0;
}

/// The opacity of the picker panel of the row of the field labelled
/// [label], the first [FadeTransition] under it.
double panelOpacity(WidgetTester tester, [String label = "Start time"]) {
  return tester
      .widget<FadeTransition>(
        find
            .descendant(
              of: pickerPanel(label),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;
}

/// Runs [body], then returns the [CalendarTimePicker] elements rebuilt
/// during it.
Future<List<Element>> pickerRebuildsDuring(Future<void> Function() body) async {
  final rebuilt = <Element>[];
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    if (element.widget is CalendarTimePicker) {
      rebuilt.add(element);
    }
  };
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return rebuilt;
}

/// The pill around the heading's length: the nearest [DecoratedBox] around
/// its text.
Finder lengthPill() {
  return find
      .ancestor(
        of: find.byKey(scheduleLengthKey),
        matching: find.byType(DecoratedBox),
      )
      .first;
}

/// The texts of [elements], [Text] widgets, in their order.
List<String> _textsOf(Iterable<Element> elements) {
  return elements.map((element) {
    final text = element.widget as Text;
    return text.data ?? text.textSpan!.toPlainText();
  }).toList();
}

/// The texts of the overlap notice's card of the item [id], in the order
/// they are laid out, its bar's left out.
List<String> overlapCardTexts(WidgetTester tester, String id) {
  final bar = find
      .descendant(
        of: find.byKey(scheduleOverlapBarKey(id)),
        matching: find.byType(Text),
      )
      .evaluate()
      .toSet();
  return _textsOf(
    find
        .descendant(
          of: find.byKey(scheduleOverlapCardKey(id)),
          matching: find.byType(Text),
        )
        .evaluate()
        .where((element) {
          return !bar.contains(element);
        }),
  );
}

/// The Start row or the End row, as [row], "Start" or "End", names it: the
/// [Focus] around its button.
Finder rowFinder(String row) {
  switch (row) {
    case "Start":
      return find.byKey(scheduleStartKey);
    case "End":
      return find.byKey(scheduleEndKey);
  }
  throw ArgumentError.value(row, "row", "names no row");
}

/// The field of the schedule's row [row] finds, under the row's label: the
/// first [DecoratedBox] under the row.
Finder rowField(Finder row) {
  return find.descendant(of: row, matching: find.byType(DecoratedBox)).first;
}

/// The box of the schedule's row [row] finds: the decoration of its field
/// ([rowField]).
BoxDecoration rowBox(WidgetTester tester, Finder row) {
  return tester.widget<DecoratedBox>(rowField(row)).decoration as BoxDecoration;
}

/// The colour of the border of the field of the schedule's row [row]
/// finds, the same on each side; null where the field has none.
Color? rowEdge(WidgetTester tester, Finder row) {
  final border = rowBox(tester, row).border as Border?;
  if (border == null) {
    return null;
  }
  expect(border.isUniform, isTrue);
  return border.top.color;
}

/// The clock icon at the start of the field of the schedule's row [row]
/// finds.
Finder rowIcon(Finder row) {
  return find.descendant(
    of: row,
    matching: find.byIcon(Icons.access_time_rounded),
  );
}

/// The texts the schedule's row [row] finds shows, in their order: its
/// label, its day and, for a timed schedule, its time.
List<Text> rowTexts(WidgetTester tester, Finder row) {
  return tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .toList();
}

/// The colours of the texts the schedule's row [row] finds shows
/// ([rowTexts]).
List<Color> rowInks(WidgetTester tester, Finder row) {
  return <Color>[for (final text in rowTexts(tester, row)) text.style!.color!];
}

/// The semantics node of the button of the schedule's row [row] finds, the
/// node its [InkWell] lies in, inside the row's [Focus].
SemanticsNode rowSemantics(WidgetTester tester, Finder row) {
  return tester.getSemantics(
    find.descendant(of: row, matching: find.byType(InkWell)),
  );
}

/// A chevron that points down in the schedule's row [row] finds, which the
/// rows do not show.
Finder rowChevron(Finder row) {
  return find.descendant(of: row, matching: find.byIcon(Icons.expand_more));
}

/// The label of the Time segment of the view control of the picker in the
/// panel under the row of the field labelled [label].
Finder timeSegment([String label = "Start time"]) {
  return find.descendant(
    of: pickerPanel(label),
    matching: find.byKey(dateTimePickerTimeSegmentKey),
  );
}

/// The focus node of the Hour column of the open time picker of the field
/// labelled [label].
FocusNode hourColumnNode(WidgetTester tester, String label) {
  return tester
      .widget<Focus>(
        find
            .descendant(
              of: inPicker(label, find.byKey(timePickerHourColumnKey)),
              matching: find.byType(Focus),
            )
            .first,
      )
      .focusNode!;
}

/// The left and right of the part of the bar of the overlap notice's card
/// of [id] that [key] names, as fractions of the bar's axis, each to three
/// decimals.
(double, double) overlapSpan(
  WidgetTester tester,
  String id,
  ValueKey<String> Function(String id) key,
) {
  final axis = tester.getRect(find.byKey(scheduleOverlapAxisKey(id)));
  final span = tester.getRect(find.byKey(key(id)));
  double fraction(double x) {
    return ((x - axis.left) / axis.width * 1000).round() / 1000;
  }

  return (fraction(span.left), fraction(span.right));
}

/// Makes the platform ask for no animations until the test ends.
void disableAnimations(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// What [finder] finds in the open time picker of the form's time labelled
/// [label].
Finder inPicker(String label, Finder finder) {
  return find.descendant(of: timePickerFinder(label), matching: finder);
}

/// Whether the row keyed [key] of the time picker of the time labelled
/// [label] takes a tap, which a row with no time the picker may pick, in a
/// picker that takes input, does not.
bool rowTakesTap(WidgetTester tester, String label, Key key) {
  return tester
          .widget<GestureDetector>(inPicker(label, find.byKey(key)))
          .onTap !=
      null;
}

/// Whether the primary focus lies on or under the one element [finder]
/// finds.
bool focusUnder(Finder finder) {
  final target = finder.evaluate().single;
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) {
    return false;
  }
  var under = identical(focused, target);
  focused.visitAncestorElements((ancestor) {
    under = under || identical(ancestor, target);
    return !under;
  });
  return under;
}

/// [text] with each space a no-break space, as the summary keeps a day's
/// and a time's words on one line.
String unbroken(String text) {
  return text.replaceAll(" ", "\u00A0");
}

/// The text of the schedule's summary.
String summaryText(WidgetTester tester) {
  return tester.widget<Text>(find.byKey(scheduleSummaryKey)).data!;
}

/// A [CalendarScheduleEditor], built by [builder], whose check follows its edits:
/// each report makes the check that of the reported schedule
/// ([CalendarScheduleCheck.withSchedule]) and then goes to [onChanged]. A
/// new [check] replaces the one it holds.
class _FollowingSection extends StatefulWidget {
  const _FollowingSection({
    required this.check,
    required this.onChanged,
    required this.builder,
  });

  final CalendarScheduleCheck<String> check;
  final ValueChanged<CalendarSchedule> onChanged;
  final Widget Function(
    CalendarScheduleCheck<String> check,
    ValueChanged<CalendarSchedule> onChanged,
  )
  builder;

  @override
  State<_FollowingSection> createState() {
    return _FollowingSectionState();
  }
}

class _FollowingSectionState extends State<_FollowingSection> {
  late CalendarScheduleCheck<String> _check = widget.check;

  @override
  void didUpdateWidget(_FollowingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.check, widget.check)) {
      _check = widget.check;
    }
  }

  void _report(CalendarSchedule schedule) {
    setState(() {
      _check = _check.withSchedule(schedule);
    });
    widget.onChanged(schedule);
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(_check, _report);
  }
}

/// A kit theme each of whose colour roles is a colour no other role and no
/// default holds, so a part that draws a role draws it alone.
final CalendarKitThemeData testKitTheme = CalendarKitThemeData.builtIn.copyWith(
  primary: const Color(0xFF0A1B01),
  onPrimary: const Color(0xFF0A1B02),
  primaryTint: const Color(0xFF0A1B03),
  surface: const Color(0xFF0A1B04),
  outline: const Color(0xFF0A1B05),
  text: const Color(0xFF0A1B06),
  textSecondary: const Color(0xFF0A1B07),
  textMuted: const Color(0xFF0A1B08),
  error: const Color(0xFF0A1B09),
  notice: const Color(0xFF0A1B0A),
  noticeOutline: const Color(0xFF0A1B0B),
  onNotice: const Color(0xFF0A1B0C),
  fieldOutline: const Color(0xFF0A1B0D),
  fieldText: const Color(0xFF0A1B0E),
  fieldTextDisabled: const Color(0xFF0A1B0F),
  fieldLabel: const Color(0xFF0A1B10),
  errorNotice: const Color(0xFF0A1B11),
  errorNoticeOutline: const Color(0xFF0A1B12),
  onErrorNotice: const Color(0xFF0A1B13),
  zoneBoxFill: const Color(0xFF0A1B14),
);

/// Brings the button of the overlap notice that reads [label] into view.
Future<Finder> revealNoticeButton(WidgetTester tester, String label) async {
  final button = find.descendant(
    of: find.byKey(scheduleOverlapKey),
    matching: find.text(label),
  );
  await revealForTap(tester, button);
  return button;
}
