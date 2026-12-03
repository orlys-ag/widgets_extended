/// The kit's overlap notice: its heading and Next free time, its cards,
/// their bars and styles, its colours, its motions, and what it lists
/// under a per-resource policy.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_overlap_notice.dart'
    show
        scheduleOverlapAfterKey,
        scheduleOverlapAxisKey,
        scheduleOverlapBarKey,
        scheduleOverlapBeforeKey,
        scheduleOverlapCardKey,
        scheduleOverlapKey,
        scheduleOverlapShareKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/policy/booking_doubles.dart';
import 'schedule_harness.dart';

/// [testKitTheme] with a standard motion of 480 ms on [Curves.linear], so a
/// notice half way through its motion is half grown.
final CalendarKitThemeData noticeTheme = testKitTheme.copyWith(
  standardMotion: const AnimationStyle(
    duration: Duration(milliseconds: 480),
    curve: Curves.linear,
  ),
);

/// Pumps the overlap notice of [check] alone in a scroll view, on the
/// 24-hour clock, under [kitTheme] where given, its edits going to
/// [onChanged] or else nowhere, locked where [locked], its cards styled by
/// [entryStyleOf].
Future<void> pumpNotice(
  WidgetTester tester,
  CalendarScheduleCheck<String> check, {
  CalendarKitThemeData? kitTheme,
  ValueChanged<CalendarSchedule>? onChanged,
  bool locked = false,
  CalendarKitEntryStyleOf<String>? entryStyleOf,
}) {
  Widget home = Scaffold(
    body: SingleChildScrollView(
      child: CalendarScheduleOverlapNotice<String>(
        check: check,
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        onChanged: onChanged ?? (schedule) {},
        locked: locked,
        entryStyleOf: entryStyleOf,
      ),
    ),
  );
  if (kitTheme != null) {
    home = CalendarKitTheme(data: kitTheme, child: home);
  }
  return tester.pumpWidget(MaterialApp(home: home));
}

/// The colour of the edge down the leading side of the card of [id].
Color cardEdge(WidgetTester tester, String id) {
  return tester
      .widget<ColoredBox>(
        find.descendant(
          of: find.descendant(
            of: find.byKey(scheduleOverlapCardKey(id)),
            matching: find.byWidgetPredicate((widget) {
              return widget is PositionedDirectional && widget.width == 4.0;
            }),
          ),
          matching: find.byType(ColoredBox),
        ),
      )
      .color;
}

/// The icon before the title of the card of [id].
Icon cardIcon(WidgetTester tester, String id) {
  return tester
      .widgetList<Icon>(
        find.descendant(
          of: find.byKey(scheduleOverlapCardKey(id)),
          matching: find.byType(Icon),
        ),
      )
      .first;
}

/// The decoration of the notice's box.
BoxDecoration noticeBox(WidgetTester tester) {
  return tester.widget<DecoratedBox>(find.byKey(scheduleOverlapKey)).decoration
      as BoxDecoration;
}

/// The opacity of what the notice's box holds.
double noticeContentOpacity(WidgetTester tester) {
  return tester
      .widget<FadeTransition>(
        find
            .descendant(
              of: find.byKey(scheduleOverlapKey),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;
}

/// The texts of the notice's heading: its count, and its next free times
/// where they show.
List<String?> noticeHeading(WidgetTester tester) {
  return <String?>[
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.byKey(scheduleOverlapKey),
        matching: find.byWidgetPredicate((widget) {
          return widget is Text &&
              (widget.data ?? "").startsWith(
                RegExp(r"Overlaps|Can't overlap|Next free:"),
              );
        }),
      ),
    ))
      text.data,
  ];
}

/// The tops of the cards of [ids], in that order.
List<double> cardTops(WidgetTester tester, List<String> ids) {
  return <double>[
    for (final id in ids)
      tester.getRect(find.byKey(scheduleOverlapCardKey(id))).top,
  ];
}

void main() {
  testWidgets("FS14 as the schedule changes, a card that comes to overlap "
      "grows in and one that stops shrinks out over the theme's motion, "
      "writing the time it shared until it has gone", (tester) async {
    final others = <CalendarEntry<String>>[
      note("item-3", "Early", at(9), at(9, 30)),
      note("item-4", "Late", at(10, 30), at(11)),
    ];
    final notice = find.byKey(scheduleOverlapKey);
    Future<void> pumpFrom(int startHour, int endHour) async {
      await pumpSection(
        tester,
        checkOf(
          CalendarSchedule.of(at(startHour), at(endHour), isAllDay: false),
          others: others,
        ),
        theme: motionTheme,
      );
      // A row's first tick in or out moves it by nothing.
      await tester.pump();
    }

    await pumpFrom(9, 10);
    await tester.pumpAndSettle();
    final early = overlapCardTexts(tester, "item-3");
    // Setup sanity: Early shares its half hour with 09:00 to 10:00, and
    // Late shares nothing with it.
    expect(early, <String>["Early", "09:00-09:30", "Shares 09:00-09:30, 30m"]);
    expect(find.byKey(scheduleOverlapCardKey("item-4")), findsNothing);
    final one = tester.getSize(notice).height;

    // From 09:00 to 11:00 overlaps Late too.
    await pumpFrom(9, 11);
    await tester.pump(motionTheme.motionDuration ~/ 2);
    final growing = tester.getSize(notice).height;
    await tester.pumpAndSettle();
    final two = tester.getSize(notice).height;
    // Setup sanity: Late's card makes the notice taller.
    expect(two, greaterThan(one + 50.0));
    expect(growing, moreOrLessEquals((one + two) / 2, epsilon: 0.01));

    // From 10:00 to 11:00 no longer overlaps Early.
    await pumpFrom(10, 11);
    await tester.pump(motionTheme.motionDuration ~/ 2);
    expect(overlapCardTexts(tester, "item-3"), early);
    final shrinking = tester.getSize(notice).height;
    await tester.pumpAndSettle();
    expect(
      shrinking,
      moreOrLessEquals(
        (two + tester.getSize(notice).height) / 2,
        epsilon: 0.01,
      ),
    );
  });

  testWidgets("FS15 a card whose item comes to start after another's slides "
      "to its place over the theme's motion", (tester) async {
    Future<void> pumpWith(DateTime firstStart) {
      return pumpSection(
        tester,
        checkOf(
          CalendarSchedule.of(at(9), at(10), isAllDay: false),
          others: <CalendarEntry<String>>[
            note("item-2", "First", firstStart, at(9, 55)),
            note("item-3", "Second", at(9, 15), at(9, 45)),
          ],
        ),
        theme: motionTheme,
      );
    }

    final first = find.byKey(scheduleOverlapCardKey("item-2"));
    await pumpWith(at(9));
    await tester.pumpAndSettle();
    final from = tester.getTopLeft(first).dy;

    await pumpWith(at(9, 30));
    await tester.pump(motionTheme.motionDuration ~/ 2);
    final sliding = tester.getTopLeft(first).dy;
    await tester.pumpAndSettle();
    final to = tester.getTopLeft(first).dy;
    // Setup sanity: First now lies under Second.
    expect(to, greaterThan(from + 50.0));
    expect(sliding, moreOrLessEquals((from + to) / 2, epsilon: 0.01));
  });

  testWidgets("FS18 a notice shrinking out that the schedule comes to "
      "overlap again grows back from where it is, keeping its cards as they "
      "were", (tester) async {
    final others = <CalendarEntry<String>>[
      for (var index = 0; index < 5; index++)
        note(
          "item-${index + 2}",
          "Meeting $index",
          at(9, 10 * index),
          at(10, 10 * index),
        ),
    ];
    Future<void> pumpOver(List<CalendarEntry<String>> others) {
      return pumpSection(
        tester,
        checkOf(
          CalendarSchedule.of(at(9), at(10), isAllDay: false),
          others: others,
        ),
        theme: motionTheme,
      );
    }

    final notice = find.byKey(scheduleOverlapKey);
    await pumpOver(others);
    await tester.tap(await revealNoticeButton(tester, "Show 3 more"));
    await tester.pumpAndSettle();
    final open = tester
        .getSize(find.byType(CalendarScheduleOverlapNotice<String>))
        .height;

    await pumpOver(const <CalendarEntry<String>>[]);
    await tester.pump(motionTheme.motionDuration ~/ 2);
    final half = tester
        .getSize(find.byType(CalendarScheduleOverlapNotice<String>))
        .height;
    // Setup sanity: half way out, the notice is about half its height.
    expect(half, moreOrLessEquals(open / 2, epsilon: 0.01));

    await pumpOver(others);
    expect(
      find.descendant(of: notice, matching: find.text("Show fewer")),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byType(CalendarScheduleOverlapNotice<String>)).height,
      moreOrLessEquals(half, epsilon: 0.01),
    );
    await tester.pump(motionTheme.motionDuration ~/ 4);
    expect(
      tester.getSize(find.byType(CalendarScheduleOverlapNotice<String>)).height,
      moreOrLessEquals(open * 3 / 4, epsilon: 0.01),
    );
    await tester.pumpAndSettle();
  });

  testWidgets("FS20 under a right-to-left text direction a card's bar runs "
      "from its right: its first time and the part before the shared time "
      "lie at its right, and its stripes rise toward its left", (tester) async {
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(10), isAllDay: false),
        others: <CalendarEntry<String>>[
          note("item-2", "Early", at(8), at(9, 15)),
        ],
      ),
      textDirection: TextDirection.rtl,
    );
    await tester.pumpAndSettle();
    // The axis runs from 08:45 to 09:30, Early's before the shared time.
    final axis = tester.getRect(find.byKey(scheduleOverlapAxisKey("item-2")));
    expect(overlapSpan(tester, "item-2", scheduleOverlapBeforeKey), (0.5, 1.0));
    expect(overlapSpan(tester, "item-2", scheduleOverlapAfterKey), (0.0, 0.5));
    Rect timeOf(String text) {
      return tester.getRect(
        find.descendant(
          of: find.byKey(scheduleOverlapBarKey("item-2")),
          matching: find.text(text),
        ),
      );
    }

    expect(timeOf("08:45").right, axis.right);
    expect(timeOf("09:30").left, axis.left);
    // FS9's points, mirrored.
    final shareFinder = find.byKey(scheduleOverlapShareKey("item-2"));
    final width = tester.getSize(shareFinder).width;
    expect(
      tester.renderObject(shareFinder),
      paints..path(
        includes: <Offset>[Offset(width - 2.5, 5.0), Offset(width - 6.5, 1.0)],
        excludes: <Offset>[Offset(width - 5.5, 5.0), Offset(width - 6.5, 9.0)],
      ),
    );
  });

  testWidgets("KN1 over two stored entries under a policy that refuses "
      "overlaps, both titles show, and each card's leading edge, icon and "
      "icon colour are what entryStyleOf gives for its entry", (tester) async {
    const meeting = CalendarKitEntryStyle(
      edge: Color(0xFF117722),
      icon: Icons.groups,
    );
    const review = CalendarKitEntryStyle(
      edge: Color(0xFF771122),
      icon: Icons.rate_review,
    );
    final check = checkOf(
      CalendarSchedule.of(at(9), at(11), isAllDay: false),
      policy: const NoOverlapsPolicy<String>(),
      others: <CalendarEntry<String>>[
        note("item-2", "Standup", at(9), at(10)),
        note("item-3", "Review", at(10), at(11)),
      ],
    );
    // Setup sanity: the policy refuses both overlaps.
    expect(<String?>[
      for (final problem in check.problems)
        if (problem is CalendarScheduleOverlapRefused<String>) problem.other.id,
    ], unorderedEquals(<String>["item-2", "item-3"]));
    await pumpNotice(
      tester,
      check,
      entryStyleOf: (entry) {
        return entry.id == "item-2" ? meeting : review;
      },
    );
    expect(find.text("Standup"), findsOneWidget);
    expect(find.text("Review"), findsOneWidget);
    for (final (id, style) in <(String, CalendarKitEntryStyle)>[
      ("item-2", meeting),
      ("item-3", review),
    ]) {
      expect(cardEdge(tester, id), style.edge, reason: id);
      final icon = cardIcon(tester, id);
      expect(icon.icon, style.icon, reason: id);
      expect(icon.color, style.edge, reason: id);
    }
  });

  testWidgets("KN2 with no entryStyleOf, each card's edge is its entry's "
      "colour and it shows no icon", (tester) async {
    await pumpNotice(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(10), isAllDay: false),
        others: <CalendarEntry<String>>[
          note("item-2", "Standup", at(9), at(10)),
        ],
      ),
    );
    expect(cardEdge(tester, "item-2"), noteColor);
    expect(cardIcon(tester, "item-2").icon, isNull);
  });

  testWidgets("KN3 the notice fills with the kit theme's notice inside its "
      "notice outline and writes in its on-notice colour, or with its error "
      "notice, error notice outline and on-error-notice colour where an "
      "overlap is refused", (tester) async {
    final others = <CalendarEntry<String>>[
      note("item-2", "Standup", at(9), at(10)),
    ];
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    for (final (refused, fill, edge, ink) in <(bool, Color, Color, Color)>[
      (
        false,
        testKitTheme.notice,
        testKitTheme.noticeOutline,
        testKitTheme.onNotice,
      ),
      (
        true,
        testKitTheme.errorNotice,
        testKitTheme.errorNoticeOutline,
        testKitTheme.onErrorNotice,
      ),
    ]) {
      await pumpNotice(
        tester,
        checkOf(
          schedule,
          policy: refused
              ? const NoOverlapsPolicy<String>()
              : const UnrestrictedEditPolicy<String>(),
          others: others,
        ),
        kitTheme: testKitTheme,
      );
      final box = noticeBox(tester);
      expect(box.color, fill, reason: "refused: $refused");
      expect((box.border! as Border).top.color, edge, reason: "$refused");
      final heading = find.textContaining(RegExp(r"^(Overlaps|Can't)"));
      expect(
        tester.widget<Text>(heading).style!.color,
        ink,
        reason: "refused: $refused",
      );
    }
  });

  testWidgets("KN4 the heading counts the overlaps and the refused ones; "
      "Next free time and Next free: show where the next free schedule is "
      "another, the button reporting it, and neither shows where the notice "
      "is locked or the check's start is fixed", (tester) async {
    final schedule = CalendarSchedule.of(at(9), at(11), isAllDay: false);
    final others = <CalendarEntry<String>>[
      note("item-2", "Standup", at(9), at(10)),
      note("item-3", "Review", at(10), at(11)),
    ];
    for (final (policy, heading) in <(CalendarEditPolicy<String>, String)>[
      (const UnrestrictedEditPolicy<String>(), "Overlaps 2 items"),
      (const _RefusesOverlapWith("item-2"), "Overlaps 2 items, 1 not allowed"),
      (const NoOverlapsPolicy<String>(), "Can't overlap 2 items"),
    ]) {
      await pumpNotice(
        tester,
        checkOf(schedule, policy: policy, others: others),
      );
      expect(noticeHeading(tester).first, heading);
    }

    final check = checkOf(schedule, others: others);
    final next = check.nextFree;
    // Setup sanity: the next free schedule is another.
    expect(next, isNotNull);
    expect(next, isNot(schedule));
    final changes = <CalendarSchedule>[];
    await pumpNotice(tester, check, onChanged: changes.add);
    const strings = DefaultCalendarLocalizations();
    expect(noticeHeading(tester), <String>[
      "Overlaps 2 items",
      "Next free: ${strings.formatTimeRange(next!.startMinute, next.endMinute, CalendarHourLabelFormat.twentyFourHour)}",
    ]);
    await tester.tap(find.text("Next free time"));
    await tester.pump();
    expect(changes, <CalendarSchedule>[next]);

    await pumpNotice(tester, check, locked: true);
    expect(noticeHeading(tester), <String>["Overlaps 2 items"]);
    expect(find.text("Next free time"), findsNothing);

    final stored = note("item-1", "Write", at(9), at(11));
    final fixed = checkOf(
      schedule,
      policy: const _KeepsStart(),
      entry: stored,
      others: others,
    );
    // Setup sanity: the start is fixed, and the next free schedule another.
    expect(fixed.startFixed, isTrue);
    expect(fixed.nextFree, isNotNull);
    expect(fixed.nextFree, isNot(fixed.schedule));
    await pumpNotice(tester, fixed);
    expect(noticeHeading(tester), <String>["Overlaps 2 items"]);
    expect(find.text("Next free time"), findsNothing);
  });

  testWidgets("KN5 the cards follow their entries' starts and then their "
      "ends; a card writes its entry's times, the shared time and its length "
      "in a chip, or Covers all of this item, and the weekday at each end of "
      "a range past the schedule's start day, an end at the next midnight as "
      "24:00; its bar's axis reaches the shared time's length past each end, "
      "within the two entries' times", (tester) async {
    const strings = DefaultCalendarLocalizations();
    const kit = DefaultCalendarKitLocalizations();
    const format = CalendarHourLabelFormat.twentyFourHour;
    String times(DateTime start, DateTime end) {
      return strings.entryTimes(start, end, format, isAllDay: false);
    }

    await pumpNotice(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(11), isAllDay: false),
        others: <CalendarEntry<String>>[
          note("item-2", "Long", at(8), at(10)),
          note("item-3", "Early", at(8), at(9, 30)),
        ],
      ),
    );
    final tops = cardTops(tester, <String>["item-3", "item-2"]);
    expect(tops.first, lessThan(tops.last));
    expect(overlapCardTexts(tester, "item-3"), <String>[
      "Early",
      times(at(8), at(9, 30)),
      kit.sharedTime(times(at(9), at(9, 30)), strings.duration(30)),
    ]);
    // The axis runs from 08:30 to 10:00, the shared time's length past
    // each of its ends.
    expect(overlapSpan(tester, "item-3", scheduleOverlapShareKey), (
      0.333,
      0.667,
    ));

    await pumpNotice(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(9, 30), isAllDay: false),
        others: <CalendarEntry<String>>[
          note("item-2", "Inside", at(9), at(9, 30)),
          note("item-3", "Longer", at(9), at(10)),
        ],
      ),
    );
    expect(overlapCardTexts(tester, "item-2"), <String>[
      "Inside",
      times(at(9), at(9, 30)),
      kit.coversWholeEntry,
    ]);
    // The axis starts no earlier than both entries, 09:00, and runs to
    // 10:00.
    expect(overlapSpan(tester, "item-3", scheduleOverlapShareKey), (0.0, 0.5));

    final thursday = DateTime(2026, 4, 23);
    await pumpNotice(
      tester,
      checkOf(
        CalendarSchedule.of(at(22), DateTime(2026, 4, 23, 2), isAllDay: false),
        others: <CalendarEntry<String>>[
          note("item-2", "Late", at(23), thursday),
          note(
            "item-3",
            "Night",
            DateTime(2026, 4, 23, 1),
            DateTime(2026, 4, 23, 3),
          ),
        ],
      ),
    );
    expect(overlapCardTexts(tester, "item-2")[1], "23:00-24:00");
    expect(
      overlapCardTexts(tester, "item-3")[1],
      kit.crossDayRange(
        kit.weekdayTime(strings.weekdayAbbreviation(4), "01:00"),
        kit.weekdayTime(strings.weekdayAbbreviation(4), "03:00"),
      ),
    );
  });

  testWidgets("KN6 with five overlaps, shownCards cards show with Show 3 "
      "more, whose tap grows the rest in over the standard motion and turns "
      "to Show fewer, whose tap shrinks them out; under disabled animations "
      "each in the tap's frame", (tester) async {
    final check = checkOf(
      CalendarSchedule.of(at(9), at(11), isAllDay: false),
      others: <CalendarEntry<String>>[
        for (var index = 2; index <= 6; index++)
          note("item-$index", "Meeting $index", at(9, 5 * index), at(10)),
      ],
    );
    List<bool> cards() {
      return <bool>[
        for (var index = 2; index <= 6; index++)
          find
              .byKey(scheduleOverlapCardKey("item-$index"))
              .evaluate()
              .isNotEmpty,
      ];
    }

    double height() {
      return tester.getSize(find.byKey(scheduleOverlapKey)).height;
    }

    await pumpNotice(tester, check, kitTheme: noticeTheme);
    expect(CalendarScheduleOverlapNotice.shownCards, 2);
    expect(cards(), <bool>[true, true, false, false, false]);
    final folded = height();
    await tester.tap(await revealNoticeButton(tester, "Show 3 more"));
    // The frame of the tap, then the one whose tick starts the motion.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(cards(), <bool>[true, true, true, true, true]);
    final growing = height();
    expect(find.text("Show fewer"), findsOneWidget);
    await tester.pumpAndSettle();
    final expanded = height();
    expect(growing, greaterThan(folded));
    expect(growing, lessThan(expanded));

    await tester.tap(await revealNoticeButton(tester, "Show fewer"));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(height(), lessThan(expanded));
    expect(height(), greaterThan(folded));
    await tester.pumpAndSettle();
    expect(cards(), <bool>[true, true, false, false, false]);
    expect(find.text("Show 3 more"), findsOneWidget);

    disableAnimations(tester);
    await tester.pump();
    await tester.tap(await revealNoticeButton(tester, "Show 3 more"));
    await tester.pump();
    expect(cards(), <bool>[true, true, true, true, true]);
    expect(height(), expanded);
    await tester.tap(await revealNoticeButton(tester, "Show fewer"));
    await tester.pump();
    expect(cards(), <bool>[true, true, false, false, false]);
    expect(height(), folded);
  });

  testWidgets("KN7 as the check comes to name overlaps the notice grows in "
      "over the standard motion, its box fading in over the first half and "
      "what it holds from a fifth to seven tenths, and as they stop shrinks "
      "out still showing them and taking no pointer; a notice built over "
      "overlaps, and each change under disabled animations, shows at once", (
    tester,
  ) async {
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    final free = checkOf(schedule);
    final over = checkOf(
      schedule,
      others: <CalendarEntry<String>>[note("item-2", "Standup", at(9), at(10))],
    );
    final notice = find.byType(CalendarScheduleOverlapNotice<String>);
    double boxAlpha() {
      return noticeBox(tester).color!.a / noticeTheme.notice.a;
    }

    await pumpNotice(tester, free, kitTheme: noticeTheme);
    expect(find.byKey(scheduleOverlapKey), findsNothing);
    await pumpNotice(tester, over, kitTheme: noticeTheme);
    await tester.pumpAndSettle();
    final full = tester.getSize(notice).height;
    await pumpNotice(tester, free, kitTheme: noticeTheme);
    await tester.pumpAndSettle();
    expect(find.byKey(scheduleOverlapKey), findsNothing);

    await pumpNotice(tester, over, kitTheme: noticeTheme);
    await tester.pump(const Duration(milliseconds: 120));
    expect(boxAlpha(), moreOrLessEquals(0.5, epsilon: 0.01));
    expect(noticeContentOpacity(tester), moreOrLessEquals(0.1, epsilon: 0.01));
    expect(
      tester.getSize(notice).height,
      moreOrLessEquals(full / 4.0, epsilon: 1.0),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(boxAlpha(), moreOrLessEquals(1.0, epsilon: 0.01));
    expect(noticeContentOpacity(tester), moreOrLessEquals(0.6, epsilon: 0.01));
    await tester.pumpAndSettle();
    expect(noticeContentOpacity(tester), 1.0);

    await pumpNotice(tester, free, kitTheme: noticeTheme);
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text("Standup"), findsOneWidget);
    expect(find.text("Standup").hitTestable(), findsNothing);
    expect(
      tester.getSize(notice).height,
      moreOrLessEquals(full / 2.0, epsilon: 1.0),
    );
    await tester.pumpAndSettle();
    expect(find.text("Standup"), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpNotice(tester, over, kitTheme: noticeTheme);
    expect(boxAlpha(), 1.0);
    expect(noticeContentOpacity(tester), 1.0);
    expect(tester.getSize(notice).height, full);

    disableAnimations(tester);
    await tester.pump();
    await pumpNotice(tester, free, kitTheme: noticeTheme);
    expect(find.text("Standup"), findsNothing);
    await pumpNotice(tester, over, kitTheme: noticeTheme);
    expect(boxAlpha(), 1.0);
    expect(tester.getSize(notice).height, full);
  });

  testWidgets("KN8 where the platform turns animations off while the notice "
      "grows in or shrinks out, it shows whole or goes at once", (
    tester,
  ) async {
    final schedule = CalendarSchedule.of(at(9), at(10), isAllDay: false);
    final free = checkOf(schedule);
    final over = checkOf(
      schedule,
      others: <CalendarEntry<String>>[note("item-2", "Standup", at(9), at(10))],
    );
    final notice = find.byType(CalendarScheduleOverlapNotice<String>);
    await pumpNotice(tester, over, kitTheme: noticeTheme);
    final full = tester.getSize(notice).height;
    await pumpNotice(tester, free, kitTheme: noticeTheme);
    await tester.pumpAndSettle();

    await pumpNotice(tester, over, kitTheme: noticeTheme);
    await tester.pump(const Duration(milliseconds: 120));
    // Setup sanity: the notice is a quarter grown.
    expect(
      tester.getSize(notice).height,
      moreOrLessEquals(full / 4.0, epsilon: 1.0),
    );
    disableAnimations(tester);
    await tester.pump();
    expect(tester.getSize(notice).height, full);

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await pumpNotice(tester, free, kitTheme: noticeTheme);
    await tester.pump(const Duration(milliseconds: 120));
    // Setup sanity: the notice is a quarter of the way out.
    expect(
      tester.getSize(notice).height,
      moreOrLessEquals(full * 3.0 / 4.0, epsilon: 1.0),
    );
    disableAnimations(tester);
    await tester.pump();
    expect(find.text("Standup"), findsNothing);
  });

  testWidgets("KN9 under the per-resource policy alone, the notice of a "
      "schedule booked on A lists only the entries booked on A, each refused, "
      "and offers the next time they leave free, and one booked on no "
      "resource shows no notice; combined with a policy that forbids "
      "overlaps without reading by resource, it lists every entry sharing "
      "the time, those on A refused, and offers the next time none shares", (
    tester,
  ) async {
    final onA = note(
      "item-2",
      "Standup",
      at(9),
      at(10),
    ).copyWith(resources: <CalendarResource>{stylistA});
    final onB = note(
      "item-3",
      "Review",
      at(9),
      at(11),
    ).copyWith(resources: <CalendarResource>{stylistB});
    final entries = <CalendarEntry<String>>[onA, onB];
    final store = storeOf(entries);
    addTearDown(store.dispose);
    // The check of 09:00 to 10:00 booking [resources] under [policy], as
    // the entry form makes it: against the entries and through the store.
    CalendarScheduleCheck<String> bookingCheck(
      CalendarEditPolicy<String> policy,
      Set<CalendarResource> resources,
    ) {
      return CalendarScheduleCheck<String>(
        schedule: CalendarSchedule.of(at(9), at(10), isAllDay: false),
        rules: CalendarEditRules<String>(
          policy: policy,
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: wednesdayStart(),
        others: entries,
        resources: resources,
        booked: store,
      );
    }

    const strings = DefaultCalendarLocalizations();
    String nextFreeAt(int hour) {
      final times = strings.formatTimeRange(
        hour * 60,
        (hour + 1) * 60,
        CalendarHourLabelFormat.twentyFourHour,
      );
      return "Next free: $times";
    }

    const alone = NoResourceOverlapsPolicy<String, Stylist>();
    final combined = CalendarEditPolicy<String>.all(
      const <CalendarEditPolicy<String>>[alone, _AllowsEveryPair()],
    );
    for (final (policy, resources, heading, cards)
        in <
          (
            CalendarEditPolicy<String>,
            Set<CalendarResource>,
            List<String>,
            Set<String>,
          )
        >[
          (
            alone,
            <CalendarResource>{stylistA},
            <String>["Can't overlap 1 item", nextFreeAt(10)],
            <String>{"item-2"},
          ),
          (
            combined,
            <CalendarResource>{stylistA},
            <String>["Overlaps 2 items, 1 not allowed", nextFreeAt(11)],
            <String>{"item-2", "item-3"},
          ),
          (
            combined,
            <CalendarResource>{},
            <String>["Overlaps 2 items", nextFreeAt(11)],
            <String>{"item-2", "item-3"},
          ),
        ]) {
      final reason = "$policy, booked on $resources";
      await tester.pumpWidget(const SizedBox());
      await pumpNotice(tester, bookingCheck(policy, resources));
      expect(noticeHeading(tester), heading, reason: reason);
      for (final id in <String>["item-2", "item-3"]) {
        expect(
          find.byKey(scheduleOverlapCardKey(id)),
          cards.contains(id) ? findsOneWidget : findsNothing,
          reason: "$reason, $id",
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
    await pumpNotice(tester, bookingCheck(alone, <CalendarResource>{}));
    expect(find.byKey(scheduleOverlapKey), findsNothing);
  });
}

/// A policy that refuses an overlap with the entry [id] alone.
final class _RefusesOverlapWith extends CalendarEditPolicy<String> {
  const _RefusesOverlapWith(this.id);

  final String id;

  @override
  bool get allowsOverlaps {
    return false;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    return other.id != id;
  }
}

/// A policy that keeps every stored entry where it is, neither moving it
/// nor resizing it.
final class _KeepsStart extends CalendarEditPolicy<String> {
  const _KeepsStart();

  @override
  bool mayMove(CalendarEntry<String> entry, CalendarNow now) {
    return false;
  }

  @override
  CalendarResizeEdges resizableEdges(
    CalendarEntry<String> entry,
    CalendarNow now,
  ) {
    return CalendarResizeEdges.none;
  }
}

/// A policy that forbids overlaps and lets every pair share time, keeping
/// [CalendarEditPolicy.refusesOverlapsByResource]'s default, false.
final class _AllowsEveryPair extends CalendarEditPolicy<String> {
  const _AllowsEveryPair();

  @override
  bool get allowsOverlaps {
    return false;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<String> candidate,
    CalendarEntry<String> other,
  ) {
    return true;
  }
}
