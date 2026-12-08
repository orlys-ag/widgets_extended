/// The repeat field: the rules its menu, steppers and weekday buttons
/// report, its endings, its face for no repeat, the value its host moves
/// with the start, and its face alone without a callback and its controls
/// held in place while locked.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_repeat_field.dart'
    show repeatEndDateKey, repeatMenuKey;
import 'package:widgets_extended/widgets_extended.dart';

final DateTime tuesday = DateTime(2026, 12, 8);

/// A host that holds the field's value as the entry form does: it takes
/// each report as its value, and moves its value with its start through
/// [CalendarRepeat.startingOn].
class RepeatHost extends StatefulWidget {
  const RepeatHost({
    super.key,
    required this.start,
    this.initial,
    this.offersNone = true,
    this.locked = false,
    this.takesInput = true,
  });

  final DateTime start;

  final CalendarRepeat? initial;

  final bool offersNone;

  final bool locked;

  final bool takesInput;

  @override
  State<RepeatHost> createState() {
    return RepeatHostState();
  }
}

class RepeatHostState extends State<RepeatHost> {
  late DateTime start = widget.start;

  late CalendarRepeat? value = widget.initial;

  /// Each value the field reported, in order.
  final List<CalendarRepeat?> reports = <CalendarRepeat?>[];

  /// Moves the start to [to], and the value with it.
  void moveStart(DateTime to) {
    setState(() {
      value = value?.startingOn(to, from: start);
      start = to;
    });
  }

  @override
  Widget build(BuildContext context) {
    return CalendarRepeatField(
      value: value,
      startDate: start,
      today: tuesday,
      locked: widget.locked,
      offersNone: widget.offersNone,
      onChanged: widget.takesInput
          ? (repeat) {
              reports.add(repeat);
              setState(() {
                value = repeat;
              });
            }
          : null,
    );
  }
}

final GlobalKey<RepeatHostState> hostKey = GlobalKey<RepeatHostState>();

RepeatHostState get host {
  return hostKey.currentState!;
}

Future<void> pumpField(
  WidgetTester tester, {
  DateTime? start,
  CalendarRepeat? initial,
  bool offersNone = true,
  bool locked = false,
  bool takesInput = true,
  Key? key,
}) async {
  tester.view.physicalSize = const Size(800.0, 1600.0);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: RepeatHost(
            key: key ?? hostKey,
            start: start ?? tuesday,
            initial: initial,
            offersNone: offersNone,
            locked: locked,
            takesInput: takesInput,
          ),
        ),
      ),
    ),
  );
}

/// The menu's item worded [label].
Finder menuItem(String label) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is PopupMenuItem;
    }),
    matching: find.text(label),
  );
}

/// Opens the field's menu and picks the item worded [label].
Future<void> pick(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(repeatMenuKey));
  await tester.pumpAndSettle();
  await tester.tap(menuItem(label));
  await tester.pumpAndSettle();
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The day cell of [day] in the field's day picker.
Finder dayCell(DateTime day) {
  return find.descendant(
    of: find.byKey(repeatEndDateKey),
    matching: find.bySemanticsLabel(
      const DefaultCalendarLocalizations().dayLabel(day),
    ),
  );
}

/// The weekday segment worded [abbreviation].
Finder weekdaySegment(String abbreviation) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is SegmentedButton<int>;
    }),
    matching: find.text(abbreviation),
  );
}

CalendarWeeklyRecurrence weeklyOn(List<int> columns, {int interval = 1}) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(columns),
    interval: interval,
  );
}

void main() {
  testWidgets("RF1 the menu, the steppers and the weekday buttons report "
      "each kind of rule, and a start on the fifth and last Tuesday offers "
      "and reports both", (tester) async {
    await pumpField(tester);

    await pick(tester, "Daily");
    await tapAndSettle(tester, find.byTooltip("Increase interval"));
    expect(
      host.reports.last,
      CalendarRepeat(rule: CalendarDailyRecurrence(interval: 2)),
    );

    await pick(tester, "Weekly on Tuesday");
    await tapAndSettle(tester, weekdaySegment("Thu"));
    await tapAndSettle(tester, find.byTooltip("Increase interval"));
    expect(
      host.reports.last,
      CalendarRepeat(rule: weeklyOn(<int>[1, 3], interval: 2)),
    );

    await pick(tester, "Monthly on day 8");
    await tapAndSettle(tester, find.byTooltip("Increase interval"));
    await tapAndSettle(tester, find.byTooltip("Increase interval"));
    expect(
      host.reports.last,
      CalendarRepeat(rule: CalendarMonthlyRecurrence(day: 8, interval: 3)),
    );
    await tapAndSettle(tester, find.byTooltip("Decrease interval"));
    expect(
      host.reports.last,
      CalendarRepeat(rule: CalendarMonthlyRecurrence(day: 8, interval: 2)),
    );

    await tester.tap(find.byKey(repeatMenuKey));
    await tester.pumpAndSettle();
    expect(menuItem("Monthly on the second Tuesday"), findsOneWidget);
    expect(menuItem("Monthly on the last Tuesday"), findsNothing);
    await tapAndSettle(tester, menuItem("Monthly on the second Tuesday"));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 2),
      ),
    );

    await pick(tester, "Annually on December 8");
    expect(
      host.reports.last,
      CalendarRepeat(rule: CalendarYearlyRecurrence(month: 12, day: 8)),
    );

    await pumpField(tester, start: DateTime(2026, 12, 29), key: GlobalKey());
    await pumpField(tester, start: DateTime(2026, 12, 29));
    await tester.tap(find.byKey(repeatMenuKey));
    await tester.pumpAndSettle();
    expect(menuItem("Monthly on the fifth Tuesday"), findsOneWidget);
    expect(menuItem("Monthly on the last Tuesday"), findsOneWidget);
    await tapAndSettle(tester, menuItem("Monthly on the fifth Tuesday"));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: 5),
      ),
    );
    await pick(tester, "Monthly on the last Tuesday");
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: CalendarMonthlyWeekdayRecurrence(weekday: 1, ordinal: -1),
      ),
    );
  });

  testWidgets("RF2 the ending's segments, day picker and count stepper "
      "report each ending, and a pick of another kind keeps it", (
    tester,
  ) async {
    final weekly = weeklyOn(<int>[1]);
    await pumpField(
      tester,
      initial: CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 10)),
      ),
    );
    final semantics = tester.ensureSemantics();
    await tapAndSettle(tester, dayCell(DateTime(2026, 12, 7)));
    expect(host.reports, isEmpty);
    await tapAndSettle(tester, dayCell(DateTime(2026, 12, 11)));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 11)),
      ),
    );
    semantics.dispose();

    await tapAndSettle(tester, find.text("Never"));
    expect(host.reports.last, CalendarRepeat(rule: weekly));
    expect(find.byKey(repeatEndDateKey), findsNothing);

    await tapAndSettle(tester, find.text("On date"));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.onDate(DateTime(2027, 3, 8)),
      ),
    );
    expect(find.byKey(repeatEndDateKey), findsOneWidget);

    await tapAndSettle(tester, find.text("After"));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.afterCount(10),
      ),
    );
    expect(find.text("10 times"), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip("Increase count"));
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.afterCount(11),
      ),
    );

    await pick(tester, "Daily");
    expect(
      host.reports.last,
      CalendarRepeat(
        rule: CalendarDailyRecurrence(),
        ending: CalendarRecurrenceEnd.afterCount(11),
      ),
    );

    await pumpField(
      tester,
      initial: CalendarRepeat(
        rule: weekly,
        ending: CalendarRecurrenceEnd.afterCount(1),
      ),
      key: GlobalKey(),
    );
    final decrease = find.widgetWithIcon(IconButton, Icons.remove);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip("Decrease count"),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    expect(decrease, findsNWidgets(2));
  });

  testWidgets("RF3 the face reads Does not repeat for no repeat, the menu "
      "offers it only where the field offers none, and the start's weekday "
      "stays on", (tester) async {
    await pumpField(tester);
    expect(find.text("Does not repeat"), findsOneWidget);
    await tester.tap(find.byKey(repeatMenuKey));
    await tester.pumpAndSettle();
    expect(menuItem("Does not repeat"), findsOneWidget);
    await tapAndSettle(tester, menuItem("Weekly on Tuesday"));
    await pick(tester, "Does not repeat");
    expect(host.reports.last, isNull);
    expect(find.text("Does not repeat"), findsOneWidget);

    await pumpField(
      tester,
      initial: CalendarRepeat(rule: weeklyOn(<int>[1, 3])),
      offersNone: false,
      key: GlobalKey(),
    );
    await pumpField(
      tester,
      initial: CalendarRepeat(rule: weeklyOn(<int>[1, 3])),
      offersNone: false,
    );
    await tester.tap(find.byKey(repeatMenuKey));
    await tester.pumpAndSettle();
    expect(menuItem("Daily"), findsOneWidget);
    expect(menuItem("Does not repeat"), findsNothing);
    await tapAndSettle(tester, menuItem("Weekly on Tuesday"));
    await tapAndSettle(tester, weekdaySegment("Thu"));
    expect(host.reports.last, CalendarRepeat(rule: weeklyOn(<int>[1, 3])));
    await tapAndSettle(tester, weekdaySegment("Tue"));
    expect(host.reports.last, CalendarRepeat(rule: weeklyOn(<int>[1, 3])));
    await tapAndSettle(tester, weekdaySegment("Thu"));
    expect(host.reports.last, CalendarRepeat(rule: weeklyOn(<int>[1])));
  });

  testWidgets("RF4 a value the host moves with its start to Wednesday makes "
      "that Wednesday, for each kind picked", (tester) async {
    final wednesday = DateTime(2026, 12, 9);
    final day = CalendarDates.dayNumber(wednesday);
    for (final label in <String>[
      "Daily",
      "Weekly on Tuesday",
      "Monthly on day 8",
      "Monthly on the second Tuesday",
      "Annually on December 8",
    ]) {
      await pumpField(tester, key: GlobalKey());
      await pumpField(tester);
      await pick(tester, label);
      expect(host.value, isNotNull, reason: label);
      host.moveStart(wednesday);
      await tester.pumpAndSettle();
      expect(host.value!.rule.firstDayFrom(day, day), day, reason: label);
    }
    await tester.tap(find.byKey(repeatMenuKey));
    await tester.pumpAndSettle();
    expect(menuItem("Weekly on Wednesday"), findsOneWidget);
    expect(menuItem("Annually on December 9"), findsOneWidget);
  });

  testWidgets("RF5 with no callback the field shows its summary alone, and "
      "locked it lays out its menu and panel where it lays them out "
      "unlocked, taking no tap", (tester) async {
    final weekly = CalendarRepeat(
      rule: weeklyOn(<int>[1, 3], interval: 2),
      ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 10)),
    );
    await pumpField(tester, initial: weekly, takesInput: false);
    expect(
      find.text(
        "Every 2 weeks on Tuesday and Thursday, until December 10, 2026",
      ),
      findsOneWidget,
    );
    expect(find.byKey(repeatMenuKey), findsNothing);
    expect(find.byKey(repeatEndDateKey), findsNothing);
    expect(find.byType(SegmentedButton<int>), findsNothing);
    expect(find.byType(IconButton), findsNothing);

    final counted = CalendarRepeat(
      rule: weeklyOn(<int>[1, 3], interval: 2),
      ending: CalendarRecurrenceEnd.afterCount(5),
    );
    for (final value in <CalendarRepeat>[weekly, counted]) {
      final controls = <Finder>[
        find.byKey(repeatMenuKey),
        for (final tooltip in <String>[
          "Decrease interval",
          "Increase interval",
          if (value == counted) ...<String>["Decrease count", "Increase count"],
        ])
          find.byTooltip(tooltip),
        weekdaySegment("Thu"),
        weekdaySegment("Fri"),
        find.text("Never"),
        find.text("After"),
        if (value == weekly) find.byKey(repeatEndDateKey),
      ];
      await pumpField(tester, initial: value, key: GlobalKey());
      final open = <Rect>[
        for (final control in controls) tester.getRect(control),
      ];
      await pumpField(tester, initial: value, locked: true, key: GlobalKey());
      await pumpField(tester, initial: value, locked: true);
      expect(<Rect>[
        for (final control in controls) tester.getRect(control),
      ], open);
      final semantics = tester.ensureSemantics();
      for (final control in <Finder>[
        ...controls,
        if (value == weekly) dayCell(DateTime(2026, 12, 11)),
      ]) {
        await tester.tap(control, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(host.reports, isEmpty, reason: "$control");
        expect(
          find.byWidgetPredicate((widget) {
            return widget is PopupMenuItem;
          }),
          findsNothing,
        );
      }
      semantics.dispose();
    }
  });

  testWidgets("RF6 the menu comes in on the kit theme's quick motion, at "
      "once where the platform asks for no animations", (tester) async {
    const quick = AnimationStyle(
      duration: Duration(milliseconds: 800),
      curve: Curves.linear,
    );
    for (final still in <bool>[false, true]) {
      if (still) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: CalendarKitTheme(
            data: CalendarKitThemeData.builtIn.copyWith(quickMotion: quick),
            child: Scaffold(
              body: CalendarRepeatField(
                key: UniqueKey(),
                value: null,
                startDate: tuesday,
                onChanged: (repeat) {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(repeatMenuKey));
      await tester.pump();
      final route = ModalRoute.of(tester.element(menuItem("Daily")))!;
      expect(
        route.transitionDuration,
        still ? Duration.zero : quick.duration,
        reason: "$still",
      );
      await tester.pump(const Duration(milliseconds: 400));
      if (still) {
        expect(route.animation!.value, 1.0);
      } else {
        expect(route.animation!.value, greaterThan(0.0));
        expect(route.animation!.value, lessThan(1.0));
      }
      await tester.pumpAndSettle();
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
    }
  });

  testWidgets("RF7 a weekly value the host moves from Monday to Thursday "
      "keeps its weekday buttons in the field's week, from Monday, and a "
      "weekday picked then keeps the rule's own week start", (tester) async {
    await pumpField(tester, start: DateTime(2026, 12, 7));
    await pick(tester, "Weekly on Monday");
    host.moveStart(DateTime(2026, 12, 10));
    await tester.pumpAndSettle();
    final buttons = tester.widget<SegmentedButton<int>>(
      find.byType(SegmentedButton<int>),
    );
    expect(
      <int>[for (final segment in buttons.segments) segment.value],
      <int>[0, 1, 2, 3, 4, 5, 6],
    );

    final moved = host.value!.rule as CalendarWeeklyRecurrence;
    await tapAndSettle(tester, weekdaySegment("Fri"));
    final picked = host.reports.last!.rule as CalendarWeeklyRecurrence;
    expect(picked.weekdays.columns, <int>[3, 4]);
    expect(picked.weekdays.firstColumn, moved.weekdays.firstColumn);
  });
}
