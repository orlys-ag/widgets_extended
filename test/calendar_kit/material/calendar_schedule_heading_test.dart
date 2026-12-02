/// The kit's schedule heading: its title, its length pill and its zone
/// box.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_heading.dart'
    show scheduleLengthKey, scheduleZoneKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';
import '../../scheduling/zones.dart';

void main() {
  setUpAll(ensureZones);

  testWidgets("FS2 the pill writes a timed schedule's days, hours and "
      "minutes, each that is not none, a day being 24 hours of real time, "
      "and an all-day one's All day for one day or All day and its count of "
      "days in parentheses for more, across a change of the clock "
      "included", (tester) async {
    final havana = tz.getLocation("America/Havana");
    final santiago = tz.getLocation("America/Santiago");
    final newYork = tz.getLocation("America/New_York");
    for (final (schedule, pill) in <(CalendarSchedule, String)>[
      (CalendarSchedule.of(at(9), at(9, 45), isAllDay: false), "45m"),
      (CalendarSchedule.of(at(9), at(10), isAllDay: false), "1h"),
      (CalendarSchedule.of(at(9), at(10, 30), isAllDay: false), "1h 30m"),
      (
        CalendarSchedule.of(DateTime(2026, 4, 21, 22), at(2), isAllDay: false),
        "4h",
      ),
      (
        CalendarSchedule.of(at(9), DateTime(2026, 4, 23, 9), isAllDay: false),
        "1d",
      ),
      (
        CalendarSchedule.of(
          at(9),
          DateTime(2026, 4, 23, 9, 30),
          isAllDay: false,
        ),
        "1d 30m",
      ),
      (
        CalendarSchedule.of(at(9), DateTime(2026, 4, 23, 11), isAllDay: false),
        "1d 2h",
      ),
      (
        CalendarSchedule.of(
          at(9),
          DateTime(2026, 4, 24, 11, 30),
          isAllDay: false,
        ),
        "2d 2h 30m",
      ),
      (
        CalendarSchedule.of(at(9), DateTime(2026, 4, 24, 9), isAllDay: false),
        "2d",
      ),
      // Havana's clock skips its midnight on March 8, and Santiago's repeats
      // an hour on April 4; across each, the same time the next day is 23
      // and 25 hours on.
      (
        CalendarSchedule.of(
          tz.TZDateTime(havana, 2026, 3, 7, 9),
          tz.TZDateTime(havana, 2026, 3, 8, 9),
          isAllDay: false,
        ),
        "23h",
      ),
      (
        CalendarSchedule.of(
          tz.TZDateTime(santiago, 2026, 4, 4, 9),
          tz.TZDateTime(santiago, 2026, 4, 5, 9),
          isAllDay: false,
        ),
        "1d 1h",
      ),
      // New York's clock repeats 01:00 to 02:00 on 2026-11-01 and skips
      // 02:00 to 03:00 on 2027-03-14: 00:30 EDT to 03:00 EST lasts three
      // and a half hours, and 01:00 EST to 04:00 EDT two.
      (
        CalendarSchedule.of(
          tz.TZDateTime.from(DateTime.utc(2026, 11, 1, 4, 30), newYork),
          tz.TZDateTime.from(DateTime.utc(2026, 11, 1, 8), newYork),
          isAllDay: false,
        ),
        "3h 30m",
      ),
      (
        CalendarSchedule.of(
          tz.TZDateTime.from(DateTime.utc(2027, 3, 14, 6), newYork),
          tz.TZDateTime.from(DateTime.utc(2027, 3, 14, 8), newYork),
          isAllDay: false,
        ),
        "2h",
      ),
      (
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 23), isAllDay: true),
        "All day",
      ),
      (
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 24), isAllDay: true),
        "All day (2 days)",
      ),
      (
        CalendarSchedule.of(wednesday, DateTime(2026, 4, 25), isAllDay: true),
        "All day (3 days)",
      ),
      // Havana's clock skips its midnight on March 8 and repeats an hour on
      // November 1; each is one day of the count.
      (
        CalendarSchedule.of(
          DateTime(2026, 3, 7),
          DateTime(2026, 3, 10),
          isAllDay: true,
        ),
        "All day (3 days)",
      ),
      (
        CalendarSchedule.of(
          DateTime(2026, 10, 31),
          DateTime(2026, 11, 3),
          isAllDay: true,
        ),
        "All day (3 days)",
      ),
    ]) {
      await pumpSection(tester, checkOf(schedule));
      expect(
        tester.widget<Text>(find.byKey(scheduleLengthKey)).data,
        pill,
        reason: "$schedule",
      );
    }
  });

  testWidgets("FS6 a heading whose title and pill do not fit on one line "
      "before the zone box wraps the title and keeps the pill's width 8 "
      "pixels after it, centred on the title, one that holds them exactly "
      "keeps the title on one line, and one that cannot hold the pill "
      "shrinks the pill to fit, overflowing nothing", (tester) async {
    final check = checkOf(
      CalendarSchedule.of(at(9), at(10, 30), isAllDay: false),
    );
    Future<void> pumpHeading(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: CalendarScheduleHeading(
                  title: "Edit Request",
                  check: check,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final title = find.text("Edit Request");
    await pumpHeading(780.0);
    final oneLine = tester.getSize(title);
    final pillSize = tester.getRect(lengthPill()).size;
    final zoneWidth = tester.getSize(find.byKey(scheduleZoneKey)).width;
    // The room the title and the pill share before the zone box.
    double widthFor(double room) {
      return room + 12.0 + zoneWidth;
    }

    await pumpHeading(widthFor(oneLine.width + 8.0 + pillSize.width));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(title).height, oneLine.height);
    expect(tester.getRect(lengthPill()).size, pillSize);

    await pumpHeading(widthFor(oneLine.width / 2.0 + 8.0 + pillSize.width));
    expect(tester.takeException(), isNull);
    final wrapped = tester.getRect(title);
    expect(wrapped.height, greaterThanOrEqualTo(2.0 * oneLine.height));
    final pill = tester.getRect(lengthPill());
    expect(pill.size, pillSize);
    expect(pill.left, wrapped.right + 8.0);
    expect(pill.center.dy, moreOrLessEquals(wrapped.center.dy));

    final narrow = pillSize.width / 2.0;
    await pumpHeading(widthFor(narrow));
    expect(tester.takeException(), isNull);
    final shrunk = tester.getRect(lengthPill());
    expect(shrunk.width, lessThanOrEqualTo(narrow - 8.0));
    expect(
      shrunk.right,
      lessThanOrEqualTo(tester.getRect(find.byKey(scheduleZoneKey)).left),
    );
  });

  testWidgets("HD1 the title draws in the kit theme's text colour, the pill "
      "in its primary on its primary tint, and the zone box in its muted "
      "text on its zone box fill", (tester) async {
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
      kitTheme: testKitTheme,
    );
    expect(
      tester.widget<Text>(find.text("Schedule")).style!.color,
      testKitTheme.text,
    );
    expect(
      tester.widget<Text>(find.byKey(scheduleLengthKey)).style!.color,
      testKitTheme.primary,
    );
    expect(
      (tester.widget<DecoratedBox>(lengthPill()).decoration as ShapeDecoration)
          .color,
      testKitTheme.primaryTint,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: lengthPill(),
              matching: find.byIcon(Icons.timer_outlined),
            ),
          )
          .color,
      testKitTheme.primary,
    );
    final zone = find.byKey(scheduleZoneKey);
    expect(
      (tester.widget<Container>(zone).decoration! as BoxDecoration).color,
      testKitTheme.zoneBoxFill,
    );
    for (final text in tester.widgetList<Text>(
      find.descendant(of: zone, matching: find.byType(Text)),
    )) {
      expect(text.style!.color, testKitTheme.textMuted, reason: text.data);
    }
  });

  testWidgets("HD2 the zone box names a zone by its city and the device's by "
      "the calendar's device zone name, above the offset at the start, or at "
      "the start's day start where the zone's clock skips the start; a timed "
      "schedule of no length shows no pill", (tester) async {
    final zone = find.byKey(scheduleZoneKey);
    List<String?> zoneTexts() {
      return <String?>[
        for (final text in tester.widgetList<Text>(
          find.descendant(of: zone, matching: find.byType(Text)),
        ))
          text.data,
      ];
    }

    const strings = DefaultCalendarLocalizations();
    await pumpSection(
      tester,
      checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
    );
    expect(zoneTexts(), <String>[
      strings.deviceZoneName,
      strings.utcOffset(at(9).timeZoneOffset.inMinutes),
    ]);

    final newYork = tz.getLocation("America/New_York");
    final now = CalendarNow(
      time: tz.TZDateTime(newYork, 2026, 3, 7, 9),
      today: tz.TZDateTime(newYork, 2026, 3, 7),
    );
    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(
          DateTime(2026, 3, 8, 9),
          DateTime(2026, 3, 8, 10),
          isAllDay: false,
        ),
        now: now,
      ),
      zone: newYork,
      now: () {
        return now;
      },
    );
    // New York's clock skips 02:00 to 03:00 on 2026-03-08, whose day
    // starts on standard time.
    expect(zoneTexts(), <String>["New York", "UTC-04:00"]);
    await pumpSection(
      tester,
      checkOf(
        // A wall minute set whole, as a device on a clock that skips it
        // too would read DateTime(2026, 3, 8, 2, 30) as 03:30.
        CalendarSchedule.of(
          DateTime(2026, 3, 8, 1),
          DateTime(2026, 3, 8, 4),
          isAllDay: false,
        ).withStartMinute(150),
        now: now,
      ),
      zone: newYork,
      now: () {
        return now;
      },
    );
    expect(zoneTexts(), <String>["New York", "UTC-05:00"]);

    await pumpSection(
      tester,
      checkOf(
        CalendarSchedule.of(at(9), at(10), isAllDay: false).withEndMinute(540),
      ),
    );
    // Setup sanity: the heading shows a timed schedule of no length.
    expect(find.text("Schedule"), findsOneWidget);
    expect(find.text("09:00"), findsWidgets);
    expect(find.byKey(scheduleLengthKey), findsNothing);
  });
}
