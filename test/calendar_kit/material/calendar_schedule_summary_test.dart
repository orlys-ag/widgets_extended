/// The kit's schedule summary: the band's text, its look, its motion and
/// its move of the page's offset.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_summary.dart'
    show scheduleSummaryKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

/// [testKitTheme] with a standard motion of 480 ms on [Curves.linear], so a
/// band half way through its motion is half shown.
final CalendarKitThemeData summaryTheme = testKitTheme.copyWith(
  standardMotion: const AnimationStyle(
    duration: Duration(milliseconds: 480),
    curve: Curves.linear,
  ),
);

/// Pumps, under [summaryTheme], a summary of Wednesday 09:00-10:00, shown
/// where [shown], over a page in a view 400 high whose scroll view
/// [controller] drives, of 30 rows 50 high, each keyed `row-<n>`.
Future<void> pumpSummary(
  WidgetTester tester,
  ScrollController controller, {
  required bool shown,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: double.infinity,
            height: 400.0,
            child: CalendarKitTheme(
              data: summaryTheme,
              child: CalendarScheduleSummary(
                check: checkOf(
                  CalendarSchedule.of(at(9), at(10), isAllDay: false),
                ),
                hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                shown: shown,
                controller: controller,
                child: SingleChildScrollView(
                  controller: controller,
                  child: Column(
                    children: <Widget>[
                      for (var row = 0; row < 30; row++)
                        SizedBox(
                          key: ValueKey<String>("row-$row"),
                          height: 50.0,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The band around the summary's text: the nearest [DecoratedBox] above it.
Finder bandFinder() {
  return find
      .ancestor(
        of: find.byKey(scheduleSummaryKey),
        matching: find.byType(DecoratedBox),
      )
      .first;
}

/// The opacity of the band, the nearest [FadeTransition] above its text.
double bandOpacity(WidgetTester tester) {
  return tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(scheduleSummaryKey),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;
}

void main() {
  testWidgets("SU1 the summary writes a timed schedule's day and its times "
      "on the form's clock, each day's across days, an end at a day's 24:00 "
      "as it, and an all-day schedule's first day and, where it has more, "
      "its last; each day and time keeping its words on one line", (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    for (final (schedule, format, summary)
        in <(CalendarSchedule, CalendarHourLabelFormat, String)>[
          (
            CalendarSchedule.of(at(9), at(10), isAllDay: false),
            CalendarHourLabelFormat.twentyFourHour,
            unbroken("Wed, Apr 22, 09:00-10:00"),
          ),
          (
            CalendarSchedule.of(at(9), at(10), isAllDay: false),
            CalendarHourLabelFormat.twelveHour,
            unbroken("Wed, Apr 22, 9 AM-10 AM"),
          ),
          (
            CalendarSchedule.of(at(22), DateTime(2026, 4, 23), isAllDay: false),
            CalendarHourLabelFormat.twentyFourHour,
            unbroken("Wed, Apr 22, 22:00-24:00"),
          ),
          (
            CalendarSchedule.of(
              at(22),
              DateTime(2026, 4, 23, 2),
              isAllDay: false,
            ),
            CalendarHourLabelFormat.twentyFourHour,
            "${unbroken("Wed, Apr 22, 22:00")} - ${unbroken("Thu, Apr 23, 02:00")}",
          ),
          (
            CalendarSchedule.of(
              wednesday,
              DateTime(2026, 4, 23),
              isAllDay: true,
            ),
            CalendarHourLabelFormat.twentyFourHour,
            unbroken("Wed, Apr 22"),
          ),
          (
            CalendarSchedule.of(
              wednesday,
              DateTime(2026, 4, 25),
              isAllDay: true,
            ),
            CalendarHourLabelFormat.twentyFourHour,
            "${unbroken("Wed, Apr 22")} - ${unbroken("Fri, Apr 24")}",
          ),
        ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CalendarScheduleSummary(
              check: checkOf(schedule),
              hourLabelFormat: format,
              shown: true,
              controller: controller,
              child: const SizedBox(height: 100.0),
            ),
          ),
        ),
      );
      expect(summaryText(tester), summary);
    }
  });

  testWidgets("SU8 the summary's dry layout and intrinsic heights add the "
      "share of the band that shows to the page's, and its intrinsic widths "
      "are the wider of the band's and the page's", (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<RenderBox> pumpSummary({required bool shown}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: CalendarScheduleSummary(
                check: checkOf(
                  CalendarSchedule.of(at(9), at(10), isAllDay: false),
                ),
                hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                shown: shown,
                controller: controller,
                child: const SizedBox(width: 40.0, height: 100.0),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.renderObject<RenderBox>(
        find.byType(CalendarScheduleSummary<String>),
      );
    }

    final hidden = await pumpSummary(shown: false);
    expect(hidden.size, const Size(40.0, 100.0));
    expect(hidden.getMinIntrinsicHeight(400.0), 100.0);
    expect(hidden.getMaxIntrinsicHeight(400.0), 100.0);
    const loose = BoxConstraints(maxWidth: 400.0, maxHeight: 600.0);
    expect(hidden.getDryLayout(loose).height, 100.0);

    final shown = await pumpSummary(shown: true);
    final band = tester
        .getRect(
          find
              .ancestor(
                of: find.byKey(scheduleSummaryKey),
                matching: find.byType(DecoratedBox),
              )
              .first,
        )
        .size;
    expect(shown.size.height, band.height + 100.0);
    expect(shown.getMinIntrinsicHeight(band.width), band.height + 100.0);
    expect(shown.getMaxIntrinsicHeight(band.width), band.height + 100.0);
    expect(
      shown.getDryLayout(BoxConstraints.tightFor(width: band.width)),
      Size(band.width, band.height + 100.0),
    );
    final text = tester.renderObject<RenderBox>(find.byKey(scheduleSummaryKey));
    expect(
      shown.getMaxIntrinsicWidth(100.0),
      text.getMaxIntrinsicWidth(double.infinity) + 48.0,
    );
    expect(
      shown.getMinIntrinsicWidth(100.0),
      text.getMinIntrinsicWidth(double.infinity) + 48.0,
    );
  });

  testWidgets("SM1 the band draws in the kit theme's surface with a hairline "
      "of its outline along its bottom, and writes in its muted text "
      "colour", (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpSummary(tester, controller, shown: true);
    final decoration =
        tester.widget<DecoratedBox>(bandFinder()).decoration as BoxDecoration;
    expect(decoration.color, testKitTheme.surface);
    expect(
      decoration.border,
      Border(bottom: BorderSide(color: testKitTheme.outline)),
    );
    expect(
      tester.widget<Text>(find.byKey(scheduleSummaryKey)).style!.color,
      testKitTheme.textMuted,
    );
  });

  testWidgets("SM2 as shown turns true the band grows from no height over the "
      "standard motion, sliding down as it fades in, and as it turns false "
      "shrinks back fading out and taking no pointer; a band built shown, "
      "and each change under disabled animations, shows at once", (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final summary = find.byKey(scheduleSummaryKey);
    final page = find.byType(SingleChildScrollView);
    await pumpSummary(tester, controller, shown: false);
    final top = tester.getRect(page).top;
    expect(bandOpacity(tester), 0.0);
    await pumpSummary(tester, controller, shown: true);
    await tester.pump(const Duration(milliseconds: 240));
    final band = tester.getSize(bandFinder()).height;
    // Setup sanity: the band has a height to grow to.
    expect(band, greaterThan(0.0));
    expect(bandOpacity(tester), moreOrLessEquals(0.5, epsilon: 0.05));
    expect(
      tester.getRect(page).top - top,
      moreOrLessEquals(band / 2.0, epsilon: band * 0.05),
    );
    final coming = tester.getRect(summary).top;
    await tester.pumpAndSettle();
    expect(bandOpacity(tester), 1.0);
    expect(tester.getRect(page).top - top, moreOrLessEquals(band));
    final rest = tester.getRect(summary).top;
    expect(coming, lessThan(rest));

    await pumpSummary(tester, controller, shown: false);
    await tester.pump(const Duration(milliseconds: 120));
    expect(summary.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    expect(bandOpacity(tester), moreOrLessEquals(0.5, epsilon: 0.05));
    expect(tester.getRect(summary).top, lessThan(rest));
    await tester.pumpAndSettle();
    expect(tester.getRect(page).top, top);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSummary(tester, controller, shown: true);
    expect(bandOpacity(tester), 1.0);
    expect(tester.getRect(page).top - top, moreOrLessEquals(band));

    disableAnimations(tester);
    await tester.pump();
    await pumpSummary(tester, controller, shown: false);
    expect(bandOpacity(tester), 0.0);
    expect(tester.getRect(page).top, top);
    await pumpSummary(tester, controller, shown: true);
    expect(bandOpacity(tester), 1.0);
    expect(tester.getRect(page).top - top, moreOrLessEquals(band));
  });

  testWidgets("SM4 where the platform turns animations off while the band "
      "grows or shrinks, the band shows whole or goes at once", (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final page = find.byType(SingleChildScrollView);
    await pumpSummary(tester, controller, shown: false);
    final top = tester.getRect(page).top;
    await pumpSummary(tester, controller, shown: true);
    await tester.pumpAndSettle();
    final band = tester.getRect(page).top - top;
    await pumpSummary(tester, controller, shown: false);
    await tester.pumpAndSettle();

    await pumpSummary(tester, controller, shown: true);
    await tester.pump(const Duration(milliseconds: 120));
    // Setup sanity: the band is a quarter of the way in.
    expect(bandOpacity(tester), moreOrLessEquals(0.25, epsilon: 0.05));
    disableAnimations(tester);
    await tester.pump();
    expect(tester.getRect(page).top - top, moreOrLessEquals(band));

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await pumpSummary(tester, controller, shown: false);
    await tester.pump(const Duration(milliseconds: 120));
    // Setup sanity: the band is a quarter of the way out.
    expect(bandOpacity(tester), moreOrLessEquals(0.75, epsilon: 0.05));
    disableAnimations(tester);
    await tester.pump();
    expect(tester.getRect(page).top, top);
  });

  testWidgets("SM3 as the band's height changes, the controller's offset "
      "changes by as much, so what the page shows stays where it lies, the "
      "offset stopping at its least; an animated scroll of the page under "
      "way keeps running, the page moving with the band", (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final row = find.byKey(const ValueKey<String>("row-10"));
    final page = find.byType(SingleChildScrollView);
    await pumpSummary(tester, controller, shown: false);
    controller.jumpTo(200.0);
    await tester.pump();
    final held = tester.getRect(row).top;
    await pumpSummary(tester, controller, shown: true);
    for (var frame = 1; frame <= 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.getRect(row).top,
        moreOrLessEquals(held),
        reason: "frame $frame",
      );
    }
    await tester.pumpAndSettle();
    final band = tester.getSize(bandFinder()).height;
    expect(controller.offset, moreOrLessEquals(200.0 + band));

    controller.jumpTo(0.0);
    await tester.pump();
    final shownTop = tester.getRect(row).top;
    await pumpSummary(tester, controller, shown: false);
    for (var frame = 1; frame <= 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, 0.0, reason: "frame $frame");
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(row).top, moreOrLessEquals(shownTop - band));

    unawaited(
      controller.animateTo(
        300.0,
        duration: const Duration(milliseconds: 960),
        curve: Curves.linear,
      ),
    );
    await pumpSummary(tester, controller, shown: true);
    await tester.pump(const Duration(milliseconds: 240));
    // Setup sanity: the band and the scroll both run.
    final inset = tester.getRect(page).top - tester.getRect(bandFinder()).top;
    expect(controller.offset, greaterThan(0.0));
    expect(controller.offset, lessThan(300.0));
    expect(
      tester.getRect(row).top,
      moreOrLessEquals(tester.getRect(page).top + 500.0 - controller.offset),
    );
    expect(inset, greaterThan(0.0));
    await tester.pumpAndSettle();
    expect(controller.offset, 300.0);
  });
}
