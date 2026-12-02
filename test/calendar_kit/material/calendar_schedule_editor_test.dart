/// The kit's schedule editor: its All day switch and its Start and End
/// rows, the fields' look, the pickers the rows open in their panels, the
/// days and times they offer and refuse, the panels' motion and reveal,
/// where the focus goes, and the state's contexts.
library;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/composition/calendar_card.dart'
    show calendarPullTabKey;
import 'package:widgets_extended/calendar/composition/calendar_date_time_picker.dart'
    show dateTimePickerDateSegmentKey, dateTimePickerTimeSegmentKey;
import 'package:widgets_extended/calendar/views/day_cell.dart' show DayCell;
import 'package:widgets_extended/calendar/views/month_strip.dart'
    show MonthStrip;
import 'package:widgets_extended/calendar/views/time_picker.dart'
    show timePickerHourRowKey;
import 'package:widgets_extended/calendar/views/week_strip.dart'
    show WeekStrip, weekStripDayKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show
        debugScheduleDayRangeAsks,
        debugSchedulePickerAsks,
        scheduleEndErrorKey,
        scheduleStartErrorKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_driver.dart';
import 'schedule_harness.dart';

void main() {
  setUpAll(ensureZones);

  testWidgets("SS6 options that refuse all-day and spanning days show no All "
      "day switch; their End row takes its time, its day picker taking the "
      "start's day alone, while an all-day item on one day has no End to "
      "take and its End row takes no tap", (tester) async {
    bool endTakesTap() {
      return tester
              .widget<InkWell>(
                find.descendant(
                  of: rowFinder("End"),
                  matching: find.byType(InkWell),
                ),
              )
              .onTap !=
          null;
    }

    final thursday = DateTime(2026, 4, 23);
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    await pumpSection(tester, checkOf(schedule));
    expect(allDaySwitch(), findsOneWidget);
    await openDayPicker(tester, "End date");
    // Setup sanity: under the standard options End's picker takes Thursday.
    expect(dayEnabled(tester, "End date", thursday), isTrue);

    const options = CalendarScheduleOptions(
      allowsAllDay: false,
      spansDays: false,
    );
    await pumpSection(tester, checkOf(schedule, options: options));
    expect(allDaySwitch(), findsNothing);
    expect(find.text("All day"), findsNothing);
    expect(dayEnabled(tester, "End date", wednesday), isTrue);
    expect(dayEnabled(tester, "End date", thursday), isFalse);
    await closeDayPicker(tester, "End date");
    expect(endTakesTap(), isTrue);

    // An all-day item on one day has nothing for its End row to take, and
    // one that spans days takes it, which can bring it back onto one day.
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, thursday, isAllDay: true),
        options: options,
      ),
    );
    expect(endTakesTap(), isFalse);
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 24), isAllDay: true),
        options: options,
      ),
    );
    expect(endTakesTap(), isTrue);
  });

  testWidgets("SS8 an item in progress keeps its kind: the All day switch "
      "takes no tap, of an all-day item or a timed one", (tester) async {
    const lock = HistoryLockPolicy<String>();
    final allDay = note(
      "item-1",
      "Trip",
      DateTime(2026, 4, 21),
      DateTime(2026, 4, 24),
      isAllDay: true,
    );
    final allDayCheck = checkOf(
      CalendarSchedule.of(allDay.start, allDay.end, isAllDay: true),
      policy: lock,
      entry: allDay,
    );
    expect(allDayCheck.startFixed, isTrue);
    await pumpSection(tester, allDayCheck);
    expect(formAllDayOn(), isTrue);
    expect(tester.widget<Switch>(allDaySwitch()).onChanged, isNull);

    final timed = note("item-2", "Write", DateTime(2026, 4, 21, 22), at(10));
    final timedCheck = checkOf(
      CalendarSchedule.of(timed.start, timed.end, isAllDay: false),
      policy: lock,
      entry: timed,
    );
    expect(timedCheck.startFixed, isTrue);
    await pumpSection(tester, timedCheck);
    expect(formAllDayOn(), isFalse);
    expect(tester.widget<Switch>(allDaySwitch()).onChanged, isNull);
  });

  testWidgets("TF9 a picker opened past the bottom of the view scrolls into "
      "it once its panel has opened", (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390.0, 250.0);
    addTearDown(tester.view.reset);
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.pixels, 0.0);

    await tester.tap(timeFieldFinder("Start time"));
    await tester.pumpAndSettle();
    // Setup sanity: the picker opened past the view's bottom, so the view
    // scrolled to reveal it.
    expect(position.pixels, greaterThan(0.0));
    final picker = tester.getRect(panelPicker());
    expect(picker.top, greaterThanOrEqualTo(0.0));
    expect(picker.bottom, lessThanOrEqualTo(250.0));
  });

  testWidgets("TF11 an open picker stays open as its row locks and takes no "
      "pick, and closed from its row gives the row the focus", (tester) async {
    final timed = note("item-2", "Write", DateTime(2026, 4, 21, 22), at(10));
    final schedule = CalendarSchedule.of(
      timed.start,
      timed.end,
      isAllDay: false,
    );
    final changes = <CalendarSchedule>[];
    await pumpSection(
      tester,
      checkOf(schedule, entry: timed),
      onChanged: changes.add,
    );
    await openTimePicker(tester, "Start time");
    hourColumnNode(tester, "Start time").requestFocus();
    await tester.pump();

    final fixed = checkOf(
      schedule,
      policy: const HistoryLockPolicy<String>(),
      entry: timed,
    );
    expect(fixed.startFixed, isTrue);
    await pumpSection(tester, fixed, onChanged: changes.add);
    await tester.pumpAndSettle();
    expect(timePickerFinder("Start time"), findsOneWidget);
    await tester.tap(
      inPicker("Start time", find.byKey(timePickerHourRowKey(23))),
    );
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await revealForTap(tester, rowFinder("Start"));
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(timePickerFinder("Start time"), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context,
      same(tester.element(rowFinder("Start"))),
    );

    await openTimePicker(tester, "End time");
    hourColumnNode(tester, "End time").requestFocus();
    await tester.pump();
    await pumpSection(tester, fixed, onChanged: changes.add, locked: true);
    await tester.pumpAndSettle();
    expect(timePickerFinder("End time"), findsOneWidget);
    // Setup sanity: the End picker offers 11:00.
    expect(timeEnabled(tester, "End time", "11:00"), isTrue);
    await tester.tap(
      inPicker("End time", find.byKey(timePickerHourRowKey(11))),
    );
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await revealForTap(tester, rowFinder("End"));
    await tester.tap(rowFinder("End"));
    await tester.pumpAndSettle();
    expect(timePickerFinder("End time"), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context,
      same(tester.element(rowFinder("End"))),
    );
  });

  testWidgets("TF14 a stored item's start picker offers every start its "
      "policy admits a change to, and a new entry's refuses each start "
      "before the first the check allows, its own included, which still "
      "shows selected", (tester) async {
    final item = note("item-1", "Write", at(9), at(10));
    final schedule = CalendarSchedule.of(item.start, item.end, isAllDay: false);
    final stored = checkOf(
      schedule,
      policy: const _StartsFromTen(),
      entry: item,
    );
    // Setup sanity: the check's first start lies after the item's start.
    expect(stored.firstStartMinute, 10 * 60);
    await pumpSection(tester, stored);
    await openTimePicker(tester, "Start time");
    // The policy keeps the default refusalsOf, which refuses no change of a
    // stored item.
    expect(offeredTimes(tester, "Start time"), <int>[
      for (var minute = 0; minute <= 23 * 60 + 45; minute += 15) minute,
    ]);

    await pumpSection(
      tester,
      checkOf(schedule, policy: const _StartsFromTen()),
    );
    await tester.pumpAndSettle();
    expect(offeredTimes(tester, "Start time"), <int>[
      for (var minute = 10 * 60; minute <= 23 * 60 + 45; minute += 15) minute,
    ]);
    // The start, 09:00, still shows, refused.
    expect(rowTakesTap(tester, "Start time", timePickerHourRowKey(9)), isFalse);
  });

  testWidgets("TF15 the start's and the end's pickers play haptic "
      "feedback", (tester) async {
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    await pumpSection(tester, checkOf(schedule));
    for (final label in <String>["Start time", "End time"]) {
      await openTimePicker(tester, label);
      expect(
        tester
            .widget<CalendarTimePicker>(timePickerFinder(label))
            .hapticFeedback,
        isTrue,
        reason: label,
      );
    }
  });

  testWidgets("FR2 an all-day item's Start row and End row each lie across "
      "the section, one above the other", (tester) async {
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 24), isAllDay: true),
      ),
    );
    final section = tester.getRect(find.byType(CalendarScheduleEditor<String>));
    final start = tester.getRect(formDateFinder("Start date"));
    final end = tester.getRect(formDateFinder("End date"));
    for (final date in <Rect>[start, end]) {
      expect(date.left, section.left);
      expect(date.right, section.right);
    }
    expect(start.bottom, lessThanOrEqualTo(end.top));
  });

  testWidgets("FR3 the Start row's picker opens in a panel between the "
      "Start row and the End row, and the End row's in a panel "
      "under the End row", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
    );
    await openTimePicker(tester, "Start time");
    final start = tester.getRect(timePickerFinder("Start time"));
    expect(
      start.top,
      greaterThan(tester.getRect(timeFieldFinder("Start time")).bottom),
    );
    expect(
      start.bottom,
      lessThan(tester.getRect(timeFieldFinder("End time")).top),
    );
    expect(
      find.descendant(
        of: pickerPanel("Start time"),
        matching: timePickerFinder("Start time"),
      ),
      findsOneWidget,
    );
    await closeTimePicker(tester, "Start time");

    await openTimePicker(tester, "End time");
    final end = tester.getRect(timePickerFinder("End time"));
    expect(
      end.top,
      greaterThan(tester.getRect(timeFieldFinder("End time")).bottom),
    );
    expect(
      find.descendant(
        of: pickerPanel("End time"),
        matching: timePickerFinder("End time"),
      ),
      findsOneWidget,
    );
  });

  testWidgets("FR4 a tap on the End row while Start's picker is open shrinks "
      "Start's panel while End's grows, over the theme's motion, Start's "
      "picker fading out over the motion's last half as End's fades in over "
      "its first, the closing picker taking no pick; then End's picker "
      "alone shows, the End row holding the focus", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(12), isAllDay: false)),
      theme: motionTheme,
    );
    await openTimePicker(tester, "Start time");
    final startFull = settledPanelHeight(tester, "Start time");
    // Setup sanity: Start's panel is open at rest.
    expect(panelHeight(tester, "Start time"), startFull);
    await tester.ensureVisible(timeFieldFinder("End time"));
    await tester.pumpAndSettle();

    await tester.tap(timeFieldFinder("End time"));
    await tester.pump();
    // 120 ms after the tap's own frame, a quarter of the theme's linear
    // 480 ms.
    await tester.pump(const Duration(milliseconds: 120));
    final endFull = settledPanelHeight(tester, "End time");
    expect(
      panelHeight(tester, "Start time"),
      moreOrLessEquals(startFull * 3 / 4, epsilon: 1.0),
    );
    expect(panelOpacity(tester, "Start time"), 1.0);
    expect(
      panelHeight(tester, "End time"),
      moreOrLessEquals(endFull / 4, epsilon: 1.0),
    );
    expect(
      panelOpacity(tester, "End time"),
      moreOrLessEquals(0.5, epsilon: 0.01),
    );
    expect(
      tester
          .widget<CalendarTimePicker>(timePickerFinder("Start time"))
          .onChanged,
      isNull,
    );
    // Three quarters of the motion.
    await tester.pump(const Duration(milliseconds: 240));
    expect(
      panelHeight(tester, "Start time"),
      moreOrLessEquals(startFull / 4, epsilon: 1.0),
    );
    expect(
      panelOpacity(tester, "Start time"),
      moreOrLessEquals(0.5, epsilon: 0.01),
    );
    expect(
      panelHeight(tester, "End time"),
      moreOrLessEquals(endFull * 3 / 4, epsilon: 1.0),
    );
    expect(panelOpacity(tester, "End time"), 1.0);

    await tester.pumpAndSettle();
    expect(timePickerFinder("Start time"), findsNothing);
    expect(panelHeight(tester, "Start time"), 0.0);
    expect(
      panelHeight(tester, "End time"),
      settledPanelHeight(tester, "End time"),
    );
    expect(focusUnder(rowFinder("End")), isTrue);
  });

  testWidgets("FR5 where the platform asks for no animations a tap on the "
      "End row while Start's picker is open closes Start's panel and opens "
      "End's at full height in the tap's own frame", (tester) async {
    disableAnimations(tester);
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(12), isAllDay: false)),
      theme: motionTheme,
    );
    await openTimePicker(tester, "Start time");
    await tester.ensureVisible(timeFieldFinder("End time"));
    await tester.pumpAndSettle();
    await tester.tap(timeFieldFinder("End time"));
    await tester.pump();
    expect(timePickerFinder("Start time"), findsNothing);
    expect(panelHeight(tester, "Start time"), 0.0);
    expect(
      panelHeight(tester, "End time"),
      settledPanelHeight(tester, "End time"),
    );
  });

  testWidgets("FP1 the panel grows over the theme's motion as the Start row "
      "opens it, its picker fading in over the motion's first half, "
      "and shrinks over it as the row closes it, the picker fading "
      "out over the motion's last half, the picker neither rebuilt "
      "nor asked in between", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
    );
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    var full = 0.0;
    var asks = debugSchedulePickerAsks;
    final opening = await pickerRebuildsDuring(() async {
      // 120 ms after the tap's own frame, a quarter of the theme's linear
      // 480 ms.
      await tester.pump(const Duration(milliseconds: 120));
      full = settledPanelHeight(tester);
      expect(panelHeight(tester), moreOrLessEquals(full / 4, epsilon: 1.0));
      expect(panelOpacity(tester), moreOrLessEquals(0.5, epsilon: 0.01));
      // Half the motion.
      await tester.pump(const Duration(milliseconds: 120));
      expect(panelHeight(tester), moreOrLessEquals(full / 2, epsilon: 1.0));
      expect(panelOpacity(tester), 1.0);
      await tester.pump(const Duration(milliseconds: 240));
      expect(panelHeight(tester), full);
      expect(panelOpacity(tester), 1.0);
    });
    expect(opening, isEmpty);
    expect(debugSchedulePickerAsks, asks);

    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    asks = debugSchedulePickerAsks;
    final closing = await pickerRebuildsDuring(() async {
      // Half the motion.
      await tester.pump(const Duration(milliseconds: 240));
      expect(panelHeight(tester), moreOrLessEquals(full / 2, epsilon: 1.0));
      expect(panelOpacity(tester), 1.0);
      // Three quarters of the motion.
      await tester.pump(const Duration(milliseconds: 120));
      expect(panelHeight(tester), moreOrLessEquals(full / 4, epsilon: 1.0));
      expect(panelOpacity(tester), moreOrLessEquals(0.5, epsilon: 0.01));
      await tester.pump(const Duration(milliseconds: 120));
      expect(panelHeight(tester), 0.0);
      // The motion is done, and drops the picker, in its first frame past
      // its duration: AnimationController's simulation is done only past it.
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CalendarTimePicker), findsNothing);
      expect(panelHeight(tester), 0.0);
    });
    expect(closing, isEmpty);
    expect(debugSchedulePickerAsks, asks);
  });

  testWidgets("FP2 where the platform asks for no animations the panel is at "
      "full height in the opening tap's own frame and in view in the next, "
      "and gone in the closing tap's own frame", (tester) async {
    disableAnimations(tester);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390.0, 250.0);
    addTearDown(tester.view.reset);
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    expect(panelHeight(tester), settledPanelHeight(tester));
    await tester.pump();
    // The panel completed inside the tap's own frame, and the frame after
    // it scrolled the picker, opened past the view's bottom, into view.
    expect(position.pixels, greaterThan(0.0));
    final picker = tester.getRect(panelPicker());
    expect(picker.top, greaterThanOrEqualTo(0.0));
    expect(picker.bottom, lessThanOrEqualTo(250.0));

    // Revealing the picker scrolled its row out of the view.
    await tester.ensureVisible(timeFieldFinder("Start time"));
    await tester.pump();
    // Setup sanity: the panel stays open.
    expect(panelHeight(tester), settledPanelHeight(tester));
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    expect(panelPicker(), findsNothing);
    expect(panelHeight(tester), 0.0);
  });

  testWidgets("FP3 the Start row keeps its open panel and picker as the All "
      "day switch above it goes, the panel at full height, and as the switch "
      "comes back; and one tap on the row closes it", (tester) async {
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    await pumpSection(tester, checkOf(schedule), theme: motionTheme);
    await openTimePicker(tester, "Start time");
    final before = tester.state(timePickerFinder("Start time"));
    await pumpSection(
      tester,
      checkOf(
        schedule,
        options: const CalendarScheduleOptions(allowsAllDay: false),
      ),
      theme: motionTheme,
    );
    // Setup sanity: the switch goes.
    expect(allDaySwitch(), findsNothing);
    expect(tester.state(timePickerFinder("Start time")), same(before));
    expect(panelHeight(tester), settledPanelHeight(tester));
    final gone = tester.state(timePickerFinder("Start time"));

    await pumpSection(tester, checkOf(schedule), theme: motionTheme);
    // Setup sanity: the switch comes back.
    expect(allDaySwitch(), findsOneWidget);
    expect(tester.state(timePickerFinder("Start time")), same(gone));

    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    // The first frame past the theme's 480 ms, where the motion is done.
    await tester.pump(const Duration(milliseconds: 480));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(CalendarTimePicker), findsNothing);
  });

  testWidgets("FP4 where the platform asks for no animations while the panel "
      "grows or shrinks, the panel ends its motion in the next frame", (
    tester,
  ) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
    );
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Setup sanity: the panel is growing.
    expect(panelHeight(tester), lessThan(settledPanelHeight(tester)));
    disableAnimations(tester);
    await tester.pump();
    expect(panelHeight(tester), settledPanelHeight(tester));
    expect(panelOpacity(tester), 1.0);

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Setup sanity: the panel is shrinking.
    expect(panelHeight(tester), greaterThan(0.0));
    expect(panelHeight(tester), lessThan(settledPanelHeight(tester)));
    disableAnimations(tester);
    await tester.pump();
    expect(find.byType(CalendarTimePicker), findsNothing);
    expect(panelHeight(tester), 0.0);
  });

  testWidgets("FP5 once the panel has closed, a build of the section makes no "
      "picker: it reads no clock", (tester) async {
    var reads = 0;
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      now: () {
        reads++;
        return wednesdayStart();
      },
    );
    reads = 0;
    await openTimePicker(tester, "Start time");
    // Setup sanity: a build of the section with the panel open reads the
    // clock, for the day picker's today.
    expect(reads, greaterThan(0));

    await closeTimePicker(tester, "Start time");
    // Setup sanity: the panel has closed.
    expect(find.byType(CalendarTimePicker), findsNothing);
    reads = 0;
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(11), isAllDay: false)),
      now: () {
        reads++;
        return wednesdayStart();
      },
    );
    // Setup sanity: the section built again.
    expect(timeFieldShows("End time", "11:00"), findsOneWidget);
    expect(reads, 0);
  });

  testWidgets("FP6 on an ease-out curve the panel closes easing out, as it "
      "opens: a quarter of the way through the motion it has shrunk by the "
      "curve at a quarter, and three quarters through, its picker has "
      "faded by the curve at a half", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: easedTheme,
    );
    await openTimePicker(tester, "Start time");
    final full = settledPanelHeight(tester);
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    // 120 ms after the tap's own frame, a quarter of the theme's 480 ms.
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      panelHeight(tester),
      moreOrLessEquals(full * (1.0 - easeOut.transform(0.25)), epsilon: 1.0),
    );
    expect(panelOpacity(tester), 1.0);
    // Three quarters of the motion: half of the picker's fade.
    await tester.pump(const Duration(milliseconds: 240));
    expect(
      panelOpacity(tester),
      moreOrLessEquals(1.0 - easeOut.transform(0.5), epsilon: 0.01),
    );
  });

  testWidgets("FP7 each opening of either row shows the view either picker "
      "last turned to, its day picker at first, and a tap on a day keeps "
      "the day picker", (tester) async {
    final changes = <CalendarSchedule>[];
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      onChanged: changes.add,
    );
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pumpAndSettle();
    // Setup sanity: Start's picker opened.
    expect(panelPicker("Start time"), findsOneWidget);
    expect(timePickerFinder("Start time"), findsNothing);
    await revealForTap(tester, timeSegment("Start time"));
    await tester.tap(timeSegment("Start time"));
    await tester.pumpAndSettle();
    // Setup sanity: the control showed Start's time.
    expect(timePickerFinder("Start time"), findsOneWidget);

    await tester.tap(timeFieldFinder("End time"));
    await tester.pumpAndSettle();
    // Setup sanity: End's picker opened.
    expect(panelPicker("End time"), findsOneWidget);
    // It opens on the time view Start's picker turned to.
    expect(timePickerFinder("End time"), findsOneWidget);
    final endDate = find.descendant(
      of: pickerPanel("End time"),
      matching: find.byKey(dateTimePickerDateSegmentKey),
    );
    await revealForTap(tester, endDate);
    await tester.tap(endDate);
    await tester.pumpAndSettle();
    // Setup sanity: the control showed End's days.
    expect(timePickerFinder("End time"), findsNothing);

    await tester.tap(timeFieldFinder("Start time"));
    await tester.pumpAndSettle();
    expect(panelPicker("Start time"), findsOneWidget);
    expect(timePickerFinder("Start time"), findsNothing);
    final thursday = find.descendant(
      of: pickerPanel("Start time"),
      matching: find.byKey(weekStripDayKey(DateTime(2026, 4, 23))),
    );
    await revealForTap(tester, thursday);
    await tester.tap(thursday);
    await tester.pumpAndSettle();
    // Setup sanity: the tap picked Thursday.
    expect(changes.last.startDay, DateTime(2026, 4, 23));
    expect(timePickerFinder("Start time"), findsNothing);
    expect(thursday.hitTestable(), findsOneWidget);
  });

  testWidgets("FP8 a panel opened past the view's bottom scrolls into view "
      "over the theme's motion once it has opened, not at once", (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390.0, 250.0);
    addTearDown(tester.view.reset);
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final start = position.pixels;
    await tester.tap(timeFieldFinder("Start time"));
    await tester.pump();
    // Each frame's scroll offset, through the panel's own 480 ms motion and
    // the reveal's after it.
    final seen = <double>[];
    for (var elapsed = 0; elapsed < 1440; elapsed += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(position.pixels);
    }
    // Setup sanity: the panel is open.
    expect(panelHeight(tester), settledPanelHeight(tester));
    final end = seen.last;
    expect(end, greaterThan(start));
    final between = seen.where((pixels) {
      return pixels > start + 1.0 && pixels < end - 1.0;
    });
    // Most of the theme's 480 ms, frame by frame, lies between the two.
    expect(between.length, greaterThanOrEqualTo(20));
    final picker = tester.getRect(panelPicker());
    expect(picker.bottom, lessThanOrEqualTo(250.0));
  });

  testWidgets("IP3 the Start row's panel grows and fades in over the "
      "theme's motion as the row opens it, and where the platform "
      "asks for no animations is open in the tap's own frame", (tester) async {
    final check = checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false));
    await pumpSection(tester, check, theme: motionTheme);
    await tester.tap(formDateFinder("Start date"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final full = settledPanelHeight(tester, "Start date");
    expect(panelHeight(tester, "Start date"), greaterThan(0.0));
    expect(panelHeight(tester, "Start date"), lessThan(full));
    expect(panelOpacity(tester, "Start date"), lessThan(1.0));
    await tester.pump(const Duration(milliseconds: 480));
    expect(panelHeight(tester, "Start date"), full);
    expect(panelOpacity(tester, "Start date"), 1.0);

    await tester.tap(formDateFinder("Start date"));
    await tester.pumpAndSettle();
    // Setup sanity: the panel has closed.
    expect(panelHeight(tester, "Start date"), 0.0);
    disableAnimations(tester);
    await tester.pump();
    await tester.tap(formDateFinder("Start date"));
    await tester.pump();
    expect(
      panelHeight(tester, "Start date"),
      settledPanelHeight(tester, "Start date"),
    );
    expect(panelOpacity(tester, "Start date"), 1.0);
  });

  testWidgets("IP4 a tap on the End row while the Start row's picker is open "
      "closes it, its picker taking no tap as it shrinks, and opens End's", (
    tester,
  ) async {
    final reports = <CalendarSchedule>[];
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      onChanged: reports.add,
      follows: true,
      theme: motionTheme,
    );
    await openDayPicker(tester, "Start date");
    await tester.ensureVisible(rowFinder("End"));
    await tester.pumpAndSettle();
    reports.clear();
    await tester.tap(rowFinder("End"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final friday = find.descendant(
      of: dayPickerFinder("Start date"),
      matching: find.byKey(weekStripDayKey(DateTime(2026, 4, 24))),
    );
    // Setup sanity: the Start panel shrinks with Friday in reach.
    expect(friday.hitTestable(), findsOneWidget);
    await tester.tap(friday);
    await tester.pump();
    expect(reports, isEmpty);
    expect(formDateShows("Start date", "2026-04-22"), findsOneWidget);
    expect(formDateShows("End date", "2026-04-22"), findsOneWidget);
    await tester.pumpAndSettle();
    expect(panelPicker("Start date"), findsNothing);
    expect(panelHeight(tester, "Start date"), 0.0);
    expect(dayPickerFinder("End date"), findsOneWidget);
  });

  testWidgets("IP9 each opening of the Start row's picker builds a new one, "
      "on the row's own month in the view the last one left, a reopening "
      "while the panel closes included", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
    );
    final picker = dayPickerFinder("Start date");
    Finder inPicker(Finder finder) {
      return find.descendant(of: picker, matching: finder);
    }

    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    await revealForTap(tester, inPicker(find.byKey(calendarPullTabKey)));
    await tester.tap(inPicker(find.byKey(calendarPullTabKey)));
    await tester.pumpAndSettle();
    await revealForTap(tester, inPicker(find.byTooltip("Next month")));
    await tester.tap(inPicker(find.byTooltip("Next month")));
    await tester.pumpAndSettle();
    // Setup sanity: the picker browsed to May.
    expect(inPicker(find.text("May 2026")), findsOneWidget);

    await revealForTap(tester, rowFinder("Start"));
    await tester.tap(rowFinder("Start"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Setup sanity: the panel still closes.
    expect(panelHeight(tester, "Start date"), greaterThan(0.0));
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: pickerPanel("Start date"),
        matching: find.byType(MonthStrip<String>),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: pickerPanel("Start date"),
        matching: find.text("Apr 2026"),
      ),
      findsOneWidget,
    );
  });

  testWidgets("IP18 the End row's picker browses back, by its previous "
      "chevron or a fling of its week row, to no week before the "
      "start day's, the chevron drawn disabled there, while the "
      "Start row's browses past its first day", (tester) async {
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(10), isAllDay: false),
        policy: const HistoryLockPolicy<String>(),
      ),
    );
    Finder inPicker(String label, Finder finder) {
      return find.descendant(of: dayPickerFinder(label), matching: finder);
    }

    bool shows(String label, DateTime day) {
      return inPicker(
        label,
        find.byKey(weekStripDayKey(day)),
      ).hitTestable().evaluate().isNotEmpty;
    }

    bool previousEnabled(String label) {
      return tester
              .widget<IconButton>(
                inPicker(
                  label,
                  find.widgetWithIcon(IconButton, Icons.chevron_left),
                ),
              )
              .onPressed !=
          null;
    }

    // The start day, Wednesday April 22, lies in the week from Monday
    // April 20.
    final monday = DateTime(2026, 4, 20);
    await openDayPicker(tester, "End date");
    expect(previousEnabled("End date"), isFalse);
    await tester.tap(inPicker("End date", find.byTooltip("Previous week")));
    await tester.pumpAndSettle();
    expect(shows("End date", monday), isTrue);
    await tester.fling(
      inPicker("End date", find.byType(WeekStrip<String>)),
      const Offset(300.0, 0.0),
      3000.0,
    );
    await tester.pumpAndSettle();
    expect(shows("End date", monday), isTrue);
    expect(shows("End date", DateTime(2026, 4, 19)), isFalse);

    await openDayPicker(tester, "Start date");
    // Setup sanity: the lock refuses starts before today, Wednesday.
    expect(dayEnabled(tester, "Start date", DateTime(2026, 4, 21)), isFalse);
    expect(previousEnabled("Start date"), isTrue);
    await tester.tap(inPicker("Start date", find.byTooltip("Previous week")));
    await tester.pumpAndSettle();
    expect(shows("Start date", DateTime(2026, 4, 13)), isTrue);
  });

  testWidgets("IP19 a day picker opens on the view the last one turned to, "
      "on its own day: End's on its month where Start's unfolded, Start's "
      "on the month picker of its own year where End's opened it, closing on "
      "the month; a fold brings the week row back in the next one, and the "
      "same row reopened opens on its last view", (tester) async {
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(
          DateTime(2026, 12, 30, 9),
          DateTime(2027, 1, 2, 10),
          isAllDay: false,
        ),
      ),
    );
    Finder inPicker(String label, Finder finder) {
      return find.descendant(of: dayPickerFinder(label), matching: finder);
    }

    Future<void> tapIn(String label, Finder finder) async {
      await tester.tap(inPicker(label, finder));
      await tester.pumpAndSettle();
    }

    await openDayPicker(tester, "Start date");
    await tapIn("Start date", find.byKey(calendarPullTabKey));
    // Setup sanity: the pull tab unfolded Start date's picker.
    expect(inPicker("Start date", find.byTooltip("Next month")), findsOne);
    await openDayPicker(tester, "End date");
    expect(inPicker("End date", find.byTooltip("Next month")), findsOne);
    expect(inPicker("End date", find.text("Jan 2027")), findsOne);

    await tapIn("End date", find.byTooltip("Pick a month"));
    await openDayPicker(tester, "Start date");
    expect(
      inPicker("Start date", find.byTooltip("Close the months")),
      findsOne,
    );
    expect(inPicker("Start date", find.text("2026")), findsOne);
    await tapIn("Start date", find.byTooltip("Close the months"));
    expect(inPicker("Start date", find.byTooltip("Next month")), findsOne);

    await tapIn("Start date", find.byKey(calendarPullTabKey));
    await openDayPicker(tester, "End date");
    expect(inPicker("End date", find.byTooltip("Next week")), findsOne);

    await tapIn("End date", find.byKey(calendarPullTabKey));
    await closeDayPicker(tester, "End date");
    // Setup sanity: the picker closed.
    expect(dayPickerFinder("End date"), findsNothing);
    await openDayPicker(tester, "End date");
    expect(inPicker("End date", find.byTooltip("Next month")), findsOne);
  });

  testWidgets("SB1 the Start row and the End row each show their label, "
      "Start or End, above their field, 4 pixels in and 2 above it, and the "
      "field a clock icon 9 pixels in, inside its border, before their day, "
      "10 pixels after the icon; a screen reader hears a row's label, day and "
      "time as one button, expanded while open; an all-day schedule's rows "
      "show their label and day alone", (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
    );
    for (final (name, time) in <(String, String)>[
      ("Start", "09:00"),
      ("End", "10:00"),
    ]) {
      final row = rowFinder(name);
      final field = tester.getRect(rowField(row));
      final label = tester.getRect(
        find.descendant(of: row, matching: find.text(name)),
      );
      final icon = tester.getRect(rowIcon(row));
      final day = tester.getRect(
        find.descendant(of: row, matching: find.text("Wed, Apr 22")),
      );
      expect(label.top, tester.getRect(row).top, reason: name);
      expect(label.left, field.left + 4.0, reason: name);
      expect(field.top, label.bottom + 2.0, reason: name);
      expect(field.left, tester.getRect(row).left, reason: name);
      expect(field.right, tester.getRect(row).right, reason: name);
      expect(icon.left, field.left + 9.0, reason: name);
      expect(icon.center.dy, moreOrLessEquals(field.center.dy), reason: name);
      expect(day.left, icon.right + 10.0, reason: name);
      expect(
        rowSemantics(tester, row),
        isSemantics(
          label: "$name\nWed, Apr 22\n$time",
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: false,
        ),
        reason: name,
      );
    }
    for (final name in <String>[
      "Start date",
      "Start time",
      "End date",
      "End time",
    ]) {
      expect(find.text(name), findsNothing, reason: name);
    }
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(
      rowSemantics(tester, rowFinder("Start")),
      isSemantics(hasExpandedState: true, isExpanded: true),
    );

    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
      ),
    );
    // Setup sanity: the rows hold their days alone.
    expect(timeFieldFinder("Start time"), findsNothing);
    expect(
      rowSemantics(tester, rowFinder("End")),
      isSemantics(label: "End\nWed, Apr 22", isButton: true),
    );
    handle.dispose();
  });

  testWidgets("SB2 a field is a white box with corners rounded by 8 and a "
      "1-pixel border in the field outline grey, 8 pixels in at its sides "
      "and 6 at its top and bottom inside the border, its content at least "
      "28 high; its label is in the theme's small label style in a bold "
      "weight in the field label grey, and its 20-pixel clock icon, day and "
      "time in the field text grey, the day and time in the theme's medium "
      "body style; it shows no chevron, and a tap anywhere on it opens its "
      "picker", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      kitTheme: testKitTheme,
    );
    for (final name in <String>["Start", "End"]) {
      final row = rowFinder(name);
      final textTheme = Theme.of(tester.element(row)).textTheme;
      final box = rowBox(tester, row);
      expect(box.color, testKitTheme.surface, reason: name);
      expect(
        box.borderRadius,
        const BorderRadius.all(Radius.circular(8.0)),
        reason: name,
      );
      expect(
        box.border,
        Border.all(color: testKitTheme.fieldOutline),
        reason: name,
      );
      // Setup sanity: the body text's line is shorter than the content's
      // least height, which sets the field's.
      expect(
        tester
            .getSize(
              find.descendant(of: row, matching: find.text("Wed, Apr 22")),
            )
            .height,
        lessThan(28.0),
        reason: name,
      );
      expect(
        tester.getSize(rowField(row)).height,
        28.0 + 2.0 * 6.0 + 2.0,
        reason: name,
      );
      expect(rowInks(tester, row), <Color>[
        testKitTheme.fieldLabel,
        testKitTheme.fieldText,
        testKitTheme.fieldText,
      ], reason: name);
      final texts = rowTexts(tester, row);
      expect(
        (texts.first.style!.fontSize, texts.first.style!.fontWeight),
        (textTheme.labelSmall!.fontSize, FontWeight.bold),
        reason: name,
      );
      for (final text in texts.skip(1)) {
        expect(
          (text.style!.fontSize, text.style!.fontWeight),
          (textTheme.bodyMedium!.fontSize, textTheme.bodyMedium!.fontWeight),
          reason: name,
        );
      }
      final icon = tester.widget<Icon>(rowIcon(row));
      expect((icon.size, icon.color), (20.0, testKitTheme.fieldText));
      expect(rowChevron(row), findsNothing, reason: name);
    }
    final end = tester.getRect(rowField(rowFinder("End")));
    await tester.tapAt(end.bottomRight - const Offset(3.0, 3.0));
    await tester.pumpAndSettle();
    expect(panelPicker("End time"), findsOneWidget);
  });

  testWidgets("SB3 a field whose picker is open turns its border the "
      "primary colour, its fill, its label and what it shows keeping their "
      "colours, the other field keeping its look; it turns so over the "
      "theme's motion as its picker opens, and back as it closes, and at "
      "once where the platform asks for no animations", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      theme: motionTheme,
      kitTheme: testKitTheme,
    );
    final row = rowFinder("Start");
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    final half = Color.lerp(
      testKitTheme.fieldOutline,
      testKitTheme.primary,
      0.5,
    );
    expect(rowEdge(tester, row), half);
    await tester.pump(const Duration(milliseconds: 240));
    expect(rowEdge(tester, row), testKitTheme.primary);
    expect(rowBox(tester, row).color, testKitTheme.surface);
    expect(rowInks(tester, row), <Color>[
      testKitTheme.fieldLabel,
      testKitTheme.fieldText,
      testKitTheme.fieldText,
    ]);
    expect(tester.widget<Icon>(rowIcon(row)).color, testKitTheme.fieldText);
    expect(rowEdge(tester, rowFinder("End")), testKitTheme.fieldOutline);

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(rowEdge(tester, row), half);
    await tester.pumpAndSettle();
    expect(rowEdge(tester, row), testKitTheme.fieldOutline);

    disableAnimations(tester);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    expect(rowEdge(tester, row), testKitTheme.primary);
  });

  testWidgets("SB4 a field that takes no input shows its icon, day and time "
      "in the disabled field grey with no fill and no border, 2 pixels in at "
      "its top and bottom, which a screen reader hears as a disabled button: "
      "an all-day item's End row where the options refuse spanning days and "
      "the item ends on its start's day, and each row of a locked section; a "
      "message outlines it in the error colour", (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
        options: const CalendarScheduleOptions(
          allowsAllDay: false,
          spansDays: false,
        ),
      ),
      kitTheme: testKitTheme,
    );
    final end = rowFinder("End");
    expect(rowBox(tester, end).color, isNull);
    expect(rowEdge(tester, end), isNull);
    expect(rowInks(tester, end).last, testKitTheme.fieldTextDisabled);
    expect(
      tester.widget<Icon>(rowIcon(end)).color,
      testKitTheme.fieldTextDisabled,
    );
    expect(tester.getSize(rowField(end)).height, 28.0 + 2.0 * 2.0);
    expect(
      rowSemantics(tester, end),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
    // Setup sanity: the Start row takes input.
    expect(rowBox(tester, rowFinder("Start")).color, testKitTheme.surface);

    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    await pumpSection(
      tester,
      checkOf(schedule),
      locked: true,
      kitTheme: testKitTheme,
    );
    for (final name in <String>["Start", "End"]) {
      final row = rowFinder(name);
      expect(rowBox(tester, row).color, isNull, reason: name);
      expect(rowEdge(tester, row), isNull, reason: name);
      expect(rowInks(tester, row).last, testKitTheme.fieldTextDisabled);
    }
    await pumpSection(
      tester,
      checkOf(schedule),
      locked: true,
      errors: const <String, String>{"end": "Too late."},
      kitTheme: testKitTheme,
    );
    expect(rowEdge(tester, end), testKitTheme.error);
    expect(rowBox(tester, end).color, isNull);
    expect(rowEdge(tester, rowFinder("Start")), isNull);
    handle.dispose();
  });

  testWidgets("SB5 a row's message shows under its field, at its left and 6 "
      "pixels under it, in the error colour, and outlines the field and "
      "colours the row's label in the error colour; while the row's picker is "
      "open the field's border is the primary colour, the label keeping the "
      "error colour; the other row keeps its look", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      errors: const <String, String>{"end": "Too late."},
      kitTheme: testKitTheme,
    );
    final message = find.byKey(scheduleEndErrorKey);
    final end = rowFinder("End");
    final field = tester.getRect(rowField(end));
    expect(tester.widget<Text>(message).data, "Too late.");
    expect(tester.widget<Text>(message).style!.color, testKitTheme.error);
    expect(tester.getRect(message).left, field.left);
    expect(tester.getRect(message).top, field.bottom + 6.0);
    expect(find.byKey(scheduleStartErrorKey), findsNothing);
    expect(rowEdge(tester, end), testKitTheme.error);
    expect(rowInks(tester, end), <Color>[
      testKitTheme.error,
      testKitTheme.fieldText,
      testKitTheme.fieldText,
    ]);
    expect(rowEdge(tester, rowFinder("Start")), testKitTheme.fieldOutline);
    expect(rowInks(tester, rowFinder("Start")).first, testKitTheme.fieldLabel);
    await tester.tap(end);
    await tester.pumpAndSettle();
    expect(rowEdge(tester, end), testKitTheme.primary);
    expect(rowInks(tester, end).first, testKitTheme.error);
    await revealForTap(tester, end);
    await tester.tap(end);
    await tester.pumpAndSettle();
    expect(rowEdge(tester, end), testKitTheme.error);

    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
      ),
      errors: const <String, String>{"start": "Too early."},
      kitTheme: testKitTheme,
    );
    await tester.pumpAndSettle();
    final start = rowFinder("Start");
    expect(rowEdge(tester, start), testKitTheme.error);
    expect(
      tester.getRect(find.byKey(scheduleStartErrorKey)).top,
      tester.getRect(rowField(start)).bottom + 6.0,
    );
    expect(rowEdge(tester, rowFinder("End")), testKitTheme.fieldOutline);
  });

  testWidgets("SB6 a row's day and time too wide for its field, as a 12-hour "
      "time in a narrow section, shrink together to fit between the clock "
      "icon and the field's end, 9 pixels in, inside its border, whole", (
    tester,
  ) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    tester.view.physicalSize = const Size(240.0, 900.0);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalendarScheduleEditor<String>(
            check: checkOf(
              CalendarSchedule.of(at(12, 30), at(23, 45), isAllDay: false),
            ),
            hours: CalendarDayHours.allDay,
            minuteStep: 15,
            hourLabelFormat: CalendarHourLabelFormat.twelveHour,
            now: wednesdayStart,
            store: store,
            onChanged: (schedule) {},
          ),
        ),
      ),
    );
    final row = rowFinder("Start");
    final text = find.descendant(of: row, matching: find.text("12:30 PM"));
    final paragraph = tester.renderObject<RenderParagraph>(text);
    // The time shows narrower than it lays out, on its one line.
    expect(tester.getRect(text).width, lessThan(paragraph.size.width));
    expect(
      tester.getRect(text).right,
      moreOrLessEquals(tester.getRect(rowField(row)).right - 9.0),
    );
    expect(
      tester
          .getRect(find.descendant(of: row, matching: find.text("Wed, Apr 22")))
          .left,
      moreOrLessEquals(tester.getRect(rowIcon(row)).right + 10.0),
    );
  });

  testWidgets("KE1 over a memory store, a tap on a day of the Start row's "
      "day picker reports a schedule starting on that day, and a pick of its "
      "time picker a schedule starting at that time", (tester) async {
    final changes = <CalendarSchedule>[];
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      onChanged: changes.add,
    );
    // Setup sanity: the editor reads the days through a memory store.
    expect(
      tester
          .widget<CalendarScheduleEditor<String>>(
            find.byType(CalendarScheduleEditor<String>),
          )
          .store,
      isA<MemoryCalendarStore<String>>(),
    );
    final thursday = DateTime(2026, 4, 23);
    await openDayPicker(tester, "Start date");
    await tester.tap(
      find.descendant(
        of: dayPickerFinder("Start date"),
        matching: find.byKey(weekStripDayKey(thursday)),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
    expect(changes.single.startDay, thursday);
    expect(changes.single.startMinute, 9 * 60);

    changes.clear();
    await openTimePicker(tester, "Start time");
    await tester.tap(
      inPicker("Start time", find.byKey(timePickerHourRowKey(11))),
    );
    await tester.pumpAndSettle();
    expect(changes, isNotEmpty);
    expect(changes.last.startDay, wednesday);
    expect(changes.last.startMinute, 11 * 60);
  });

  testWidgets("KE2 the state's errorFieldOf gives the Start and End rows' "
      "contexts by their message keys, and startRowContext the Start row's, "
      "after the first build", (tester) async {
    final key = GlobalKey<CalendarScheduleEditorState<String>>();
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalendarScheduleEditor<String>(
            key: key,
            check: checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
            hours: CalendarDayHours.allDay,
            hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
            now: wednesdayStart,
            store: store,
            onChanged: (schedule) {},
          ),
        ),
      ),
    );
    final state = key.currentState!;
    expect(
      state.errorFieldOf("start"),
      same(tester.element(rowFinder("Start"))),
    );
    expect(state.errorFieldOf("end"), same(tester.element(rowFinder("End"))));
    expect(state.startRowContext, same(tester.element(rowFinder("Start"))));
  });

  testWidgets("KE3 the All day switch turned on reports an all-day schedule, "
      "the rows hiding their times, and turned off the times the schedule "
      "kept; an all-day schedule's picker shows its day picker alone and "
      "picks days", (tester) async {
    final changes = <CalendarSchedule>[];
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      follows: true,
      onChanged: changes.add,
    );
    // Setup sanity: the rows show their times.
    expect(timeFieldShows("Start time", "09:00"), findsOneWidget);
    await tester.tap(allDaySwitch());
    await tester.pumpAndSettle();
    expect(changes.last.isAllDay, isTrue);
    expect(formAllDayOn(), isTrue);
    expect(timeFieldFinder("Start time"), findsNothing);
    expect(timeFieldFinder("End time"), findsNothing);
    await tester.tap(allDaySwitch());
    await tester.pumpAndSettle();
    expect(changes.last.isAllDay, isFalse);
    expect(
      (changes.last.startMinute, changes.last.endMinute),
      (9 * 60, 10 * 60),
    );
    expect(timeFieldShows("Start time", "09:00"), findsOneWidget);

    changes.clear();
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
      ),
      onChanged: changes.add,
    );
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(dayPickerFinder("Start date"), findsOneWidget);
    expect(find.byType(CalendarTimePicker), findsNothing);
    expect(
      find.descendant(
        of: pickerPanel("Start date"),
        matching: find.byKey(dateTimePickerTimeSegmentKey),
      ),
      findsNothing,
    );
    final thursday = DateTime(2026, 4, 23);
    await tester.tap(
      find.descendant(
        of: dayPickerFinder("Start date"),
        matching: find.byKey(weekStripDayKey(thursday)),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes.single.isAllDay, isTrue);
    expect(changes.single.startDay, thursday);
  });

  testWidgets("KE4 a row's tap gives its field the focus; the All day switch "
      "turned on takes it from the open picker; a row opened while All day is "
      "on shows its day picker alone and, as the switch turns off, the "
      "picker either row's control last turned to", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      follows: true,
    );
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(focusUnder(rowFinder("Start")), isTrue);
    await tester.tap(rowFinder("End"));
    await tester.pumpAndSettle();
    expect(focusUnder(rowFinder("End")), isTrue);

    await openTimePicker(tester, "End time");
    hourColumnNode(tester, "End time").requestFocus();
    await tester.pump();
    // Setup sanity: a control of End's picker has the focus.
    expect(focusUnder(panelPicker("End time")), isTrue);
    await tester.tap(allDaySwitch());
    await tester.pumpAndSettle();
    // Setup sanity: the schedule turned all-day, End's picker still open.
    expect(formAllDayOn(), isTrue);
    expect(panelPicker("End time"), findsOneWidget);
    expect(focusUnder(allDaySwitch()), isTrue);

    await tester.tap(rowFinder("End"));
    await tester.pumpAndSettle();
    await tester.tap(rowFinder("Start"));
    await tester.pumpAndSettle();
    expect(dayPickerFinder("Start date"), findsOneWidget);
    expect(find.byType(CalendarTimePicker), findsNothing);
    await tester.tap(allDaySwitch());
    await tester.pumpAndSettle();
    // Setup sanity: the schedule turned timed.
    expect(formAllDayOn(), isFalse);
    expect(timePickerFinder("Start time"), findsOneWidget);
  });

  testWidgets("KE5 a row's day picker lies on the week of the row's day, that "
      "day selected and now's today ringed, its weeks starting on "
      "firstColumn; Start's draws disabled and takes no tap before the "
      "check's first start day, End's outside its end days; and the editor "
      "reads the day ranges once per check", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final changes = <CalendarSchedule>[];
    final thursday = DateTime(2026, 4, 23);
    Future<void> pumpEditor(CalendarScheduleCheck<String> check) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CalendarScheduleEditor<String>(
                check: check,
                hours: CalendarDayHours.allDay,
                hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                now: () {
                  return CalendarNow(time: at(8), today: wednesday);
                },
                store: store,
                firstColumn: 6,
                onChanged: changes.add,
              ),
            ),
          ),
        ),
      );
    }

    DayCell cellOf(String label, DateTime day) {
      return tester.widget<DayCell>(
        find.descendant(
          of: find.descendant(
            of: dayPickerFinder(label),
            matching: find.byKey(weekStripDayKey(day)),
          ),
          matching: find.byType(DayCell),
        ),
      );
    }

    final check = checkOf(
      CalendarSchedule.of(
        DateTime(2026, 4, 23, 9),
        DateTime(2026, 4, 23, 10),
        isAllDay: false,
      ),
      policy: const HistoryLockPolicy<String>(),
      options: const CalendarScheduleOptions(spansDays: false),
      now: CalendarNow(time: at(8), today: wednesday),
    );
    debugScheduleDayRangeAsks = 0;
    await pumpEditor(check);
    await openDayPicker(tester, "Start date");
    expect(debugScheduleDayRangeAsks, 1);
    final days = tester
        .widgetList<DayCell>(
          find.descendant(
            of: dayPickerFinder("Start date"),
            matching: find.byType(DayCell),
          ),
        )
        .toList();
    expect(days.first.day, DateTime(2026, 4, 19));
    expect(
      days.map((cell) {
        return cell.day;
      }),
      contains(thursday),
    );
    expect(cellOf("Start date", thursday).isSelected, isTrue);
    expect(cellOf("Start date", wednesday).isSelected, isFalse);
    expect(cellOf("Start date", wednesday).isToday, isTrue);
    expect(cellOf("Start date", thursday).isToday, isFalse);
    expect(dayEnabled(tester, "Start date", DateTime(2026, 4, 21)), isFalse);
    expect(dayEnabled(tester, "Start date", wednesday), isTrue);
    await tester.tap(
      find.descendant(
        of: dayPickerFinder("Start date"),
        matching: find.byKey(weekStripDayKey(DateTime(2026, 4, 21))),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await openDayPicker(tester, "End date");
    expect(dayEnabled(tester, "End date", thursday), isTrue);
    expect(dayEnabled(tester, "End date", DateTime(2026, 4, 24)), isFalse);
    expect(dayEnabled(tester, "End date", wednesday), isFalse);
    await tester.tap(
      find.descendant(
        of: dayPickerFinder("End date"),
        matching: find.byKey(weekStripDayKey(DateTime(2026, 4, 24))),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    // Both rows' pickers, opened and built again, read the ranges once.
    await closeDayPicker(tester, "End date");
    await openDayPicker(tester, "Start date");
    expect(debugScheduleDayRangeAsks, 1);

    await pumpEditor(check.withSchedule(check.schedule.withStartMinute(600)));
    await tester.pumpAndSettle();
    expect(debugScheduleDayRangeAsks, 2);
  });

  testWidgets("KE6 a tap on a day of Start's picker moves the end by as many "
      "days, the start keeping its time where the time picker offers it on "
      "the new day, and moving to the nearest time offered there where it "
      "does not", (tester) async {
    final thursday = DateTime(2026, 4, 23);
    final changes = <CalendarSchedule>[];
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    await pumpSection(tester, checkOf(schedule), onChanged: changes.add);
    Future<void> tapThursday() async {
      await openDayPicker(tester, "Start date");
      await tester.tap(
        find.descendant(
          of: dayPickerFinder("Start date"),
          matching: find.byKey(weekStripDayKey(thursday)),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tapThursday();
    expect(changes.single.startDay, thursday);
    expect(changes.single.endDay, thursday);
    expect(
      (changes.single.startMinute, changes.single.endMinute),
      (9 * 60, 10 * 60),
    );

    changes.clear();
    await pumpSection(
      tester,
      checkOf(
        schedule,
        policy: const NoOverlapsPolicy<String>(),
        others: <CalendarEntry<String>>[
          note(
            "item-2",
            "Busy",
            DateTime(2026, 4, 23, 9),
            DateTime(2026, 4, 23, 9, 30),
          ),
        ],
      ),
      onChanged: changes.add,
    );
    await tapThursday();
    expect(changes.single.startDay, thursday);
    expect(changes.single.startMinute, 9 * 60 + 30);
  });

  testWidgets("KE7 Start's picker offers the hours' starts and End's their "
      "ends, on the start day only those after the start; a policy's refusal "
      "that other times avoid refuses a time, a problem every checked time "
      "names refuses none, and only times whose check reads both times are "
      "witnesses", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
    );
    await openTimePicker(tester, "Start time");
    expect(offeredTimes(tester, "Start time"), <int>[
      for (var minute = 0; minute <= 23 * 60 + 45; minute += 15) minute,
    ]);
    await openTimePicker(tester, "End time");
    expect(offeredTimes(tester, "End time"), <int>[
      for (var minute = 9 * 60 + 15; minute <= 24 * 60; minute += 15) minute,
    ]);

    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(at(11), at(12), isAllDay: false),
        policy: const _StartsFromTen(),
      ),
    );
    await tester.pumpAndSettle();
    await openTimePicker(tester, "Start time");
    expect(timeEnabled(tester, "Start time", "09:45"), isFalse);
    expect(timeEnabled(tester, "Start time", "10:00"), isTrue);

    const lock = HistoryLockPolicy<String>(lockEarlierToday: true);
    CalendarNow lateMorning() {
      return CalendarNow(time: at(10, 20), today: wednesday);
    }

    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(10), isAllDay: false),
        policy: lock,
        now: lateMorning(),
      ),
      now: lateMorning,
    );
    await tester.pumpAndSettle();
    await openTimePicker(tester, "Start time");
    // Setup sanity: the start lies before now, which the lock refuses.
    expect(timeEnabled(tester, "Start time", "09:00"), isFalse);
    // Every end keeps that start, so no end avoids its problem.
    await openTimePicker(tester, "End time");
    expect(offeredTimes(tester, "End time"), <int>[
      for (var minute = 9 * 60 + 15; minute <= 24 * 60; minute += 15) minute,
    ]);

    final havana = tz.getLocation("America/Havana");
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(
          DateTime(2026, 3, 7, 22),
          DateTime(2026, 3, 8, 2),
          isAllDay: false,
        ),
        policy: lock,
        now: CalendarNow(
          time: tz.TZDateTime(havana, 2026, 3, 7, 23),
          today: tz.TZDateTime(havana, 2026, 3, 7),
        ),
      ),
      zone: havana,
    );
    await tester.pumpAndSettle();
    await openTimePicker(tester, "End time");
    // Havana's clock skips 00:00 to 01:00 on 2026-03-08: an end there is
    // refused, though its check stops before the lock's problem.
    for (final time in <String>["00:15", "00:30", "00:45"]) {
      expect(timeEnabled(tester, "End time", time), isFalse, reason: time);
    }
    for (final time in <String>["01:00", "02:00"]) {
      expect(timeEnabled(tester, "End time", time), isTrue, reason: time);
    }
  });

  testWidgets("KE8 a resting End picker at the bottom of a short scroll view "
      "that unfolds into its month scrolls into view once the unfold ends, "
      "also while an unrelated animation runs", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final view = find.byType(SingleChildScrollView);
    Future<void> pumpShort() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 420.0,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SizedBox(height: 200.0),
                      CalendarScheduleEditor<String>(
                        check: checkOf(
                          CalendarSchedule.of(at(9), at(10), isAllDay: false),
                        ),
                        hours: CalendarDayHours.allDay,
                        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                        now: wednesdayStart,
                        store: store,
                        onChanged: (schedule) {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await openDayPicker(tester, "End date");
    }

    Finder pullTab() {
      return find.descendant(
        of: dayPickerFinder("End date"),
        matching: find.byKey(calendarPullTabKey),
      );
    }

    await pumpShort();
    final bottom = tester.getRect(view).bottom;
    final opened = tester.getRect(pickerPanel("End date"));
    // Setup sanity: the opened panel was revealed, at the view's bottom.
    expect(opened.bottom, moreOrLessEquals(bottom, epsilon: 0.5));
    await tester.tap(pullTab());
    await tester.pumpAndSettle();
    // Setup sanity: the picker unfolded into its month, and the panel grew.
    expect(
      find.descendant(
        of: dayPickerFinder("End date"),
        matching: find.byType(MonthStrip<String>),
      ),
      findsOneWidget,
    );
    expect(
      tester.getRect(pickerPanel("End date")).height,
      greaterThan(opened.height),
    );
    expect(
      tester.getRect(pickerPanel("End date")).bottom,
      lessThanOrEqualTo(bottom + 0.5),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpShort();
    final unrelated = AnimationController(
      vsync: tester,
      duration: const Duration(seconds: 1),
    )..repeat();
    try {
      await tester.tap(pullTab());
      for (var frame = 0; frame < 50; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      // Setup sanity: the unrelated animation still runs, and the panel
      // grew.
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(
        tester.getRect(pickerPanel("End date")).height,
        greaterThan(opened.height),
      );
      expect(
        tester.getRect(pickerPanel("End date")).bottom,
        lessThanOrEqualTo(bottom + 0.5),
      );
    } finally {
      unrelated.dispose();
    }
  });

  testWidgets("KE9 the editor pads its controls by nothing: the All day "
      "switch's whole touch target at its top, its label at its side, the "
      "rows at its sides, and the End row, or its open panel, at its "
      "bottom, for a timed and an all-day schedule", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    Future<Rect> pumpEditor(CalendarSchedule schedule) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: CalendarScheduleEditor<String>(
                  check: checkOf(schedule),
                  hours: CalendarDayHours.allDay,
                  hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                  now: wednesdayStart,
                  store: store,
                  onChanged: (schedule) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(find.byType(CalendarScheduleEditor<String>));
    }

    var editor = await pumpEditor(
      CalendarSchedule.of(at(9), at(10), isAllDay: false),
    );
    final switchBox = tester.getRect(allDaySwitch());
    // Setup sanity: the switch's box holds its padded touch target.
    expect(switchBox.height, kMinInteractiveDimension * 0.75);
    expect(switchBox.top, editor.top);
    expect(tester.getRect(find.text("All day")).left, editor.left);
    for (final row in <String>["Start", "End"]) {
      expect(tester.getRect(rowFinder(row)).left, editor.left, reason: row);
      expect(tester.getRect(rowFinder(row)).right, editor.right, reason: row);
    }
    expect(tester.getRect(rowFinder("End")).bottom, editor.bottom);
    await tester.tap(rowFinder("End"));
    await tester.pumpAndSettle();
    editor = tester.getRect(find.byType(CalendarScheduleEditor<String>));
    expect(tester.getRect(pickerPanel("End date")).bottom, editor.bottom);

    // A new editor, with no panel open.
    await tester.pumpWidget(const SizedBox.shrink());
    editor = await pumpEditor(
      CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
    );
    // Setup sanity: the schedule is all-day.
    expect(formAllDayOn(), isTrue);
    expect(tester.getRect(rowFinder("End")).bottom, editor.bottom);
  });

  testWidgets("KE10 under a kit theme whose standard motion takes no time, "
      "with animations on, a tap opens a panel at full height in its own "
      "frame, and a panel opened past the view's bottom is in view in the "
      "next frame, with no exception", (tester) async {
    const viewBottom = 300.0;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, viewBottom);
    addTearDown(tester.view.reset);
    final instant = CalendarKitThemeData.builtIn.copyWith(
      standardMotion: const AnimationStyle(
        duration: Duration.zero,
        curve: Curves.easeOut,
      ),
    );
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      kitTheme: instant,
    );
    final page = find.byType(SingleChildScrollView);
    ScrollPosition position() {
      return tester
          .state<ScrollableState>(
            find.descendant(of: page, matching: find.byType(Scrollable)).first,
          )
          .position;
    }

    // Setup sanity: animations are on, and the End row shows whole.
    expect(
      MediaQuery.disableAnimationsOf(tester.element(rowFinder("End"))),
      isFalse,
    );
    expect(tester.getRect(rowFinder("End")).bottom, lessThan(viewBottom));
    expect(position().pixels, 0.0);
    await tester.tap(rowFinder("End"));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      panelHeight(tester, "End date"),
      settledPanelHeight(tester, "End date"),
    );
    // Setup sanity: the open panel reaches past the view.
    expect(position().maxScrollExtent, greaterThan(0.0));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(position().pixels, greaterThan(0.0));
    expect(
      tester.getRect(pickerPanel("End date")).bottom,
      lessThanOrEqualTo(viewBottom + 0.5),
    );
  });
}

/// A policy whose earliest start on a day is 10:00 of it.
final class _StartsFromTen extends CalendarEditPolicy<String> {
  const _StartsFromTen();

  @override
  DateTime? earliestStartOn(DateTime day, CalendarNow now) {
    return DateTime(day.year, day.month, day.day, 10);
  }
}
