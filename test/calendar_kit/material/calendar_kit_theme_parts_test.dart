/// The kit theme's three sources as the parts draw with them: the schedule
/// editor's field outline and picker panel motion, and the ready settings
/// sheet's zone list outline and motions, under defaults derived from the
/// ambient calendar theme and colour scheme, under a kit theme the Material
/// theme carries, and under a [CalendarKitTheme] over that.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show
        manageZonesKey,
        weekStartKey,
        zoneChoicesKey,
        zoneListKey,
        zoneSearchKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_driver.dart';
import 'schedule_harness.dart';

/// The colour scheme of every host's Material theme.
final ColorScheme seededScheme = ColorScheme.fromSeed(
  seedColor: const Color(0xFF2E7D5B),
);

/// The calendar theme above every host: a linear motion of 480 ms, and an
/// outline that neither the built-in calendar theme nor the one
/// [seededScheme] gives holds.
final CalendarThemeData calendarTheme = CalendarThemeData.builtIn.copyWith(
  motionDuration: const Duration(milliseconds: 480),
  motionCurve: Curves.linear,
  outline: const Color(0xFF8A3B12),
);

/// The kit theme the second host's Material theme carries.
final CalendarKitThemeData extensionTheme = CalendarKitThemeData.builtIn
    .copyWith(
      fieldOutline: const Color(0xFF13579B),
      outline: const Color(0xFF2468AC),
      standardMotion: const AnimationStyle(
        duration: Duration(milliseconds: 600),
        curve: Curves.linear,
      ),
    );

/// The kit theme the third host hands down over [extensionTheme].
final CalendarKitThemeData inheritedTheme = CalendarKitThemeData.builtIn
    .copyWith(
      fieldOutline: const Color(0xFF9B5713),
      outline: const Color(0xFFAC6824),
      standardMotion: const AnimationStyle(
        duration: Duration(milliseconds: 360),
        curve: Curves.linear,
      ),
    );

/// What a host's parts draw with: the editor's field outline, the sheet's
/// zone list outline, and the duration of the standard motion.
typedef Drawn = ({Color fieldOutline, Color outline, Duration motion});

/// Noon on Wednesday, April 22 2026.
DateTime noonClock() {
  return DateTime(2026, 4, 22, 12);
}

/// [body] in a scaffold under [calendarTheme] and a Material theme of
/// [seededScheme] that carries [extension] where given, under a
/// [CalendarKitTheme] of [inherited] where given.
Widget host(
  Widget body, {
  CalendarKitThemeExtension? extension,
  CalendarKitThemeData? inherited,
}) {
  Widget home = Scaffold(body: body);
  if (inherited != null) {
    home = CalendarKitTheme(data: inherited, child: home);
  }
  return MaterialApp(
    theme: ThemeData(
      colorScheme: seededScheme,
      splashFactory: NoSplash.splashFactory,
      extensions: <CalendarKitThemeExtension>[?extension],
    ),
    home: CalendarTheme(data: calendarTheme, child: home),
  );
}

/// The duration of the [AnimatedSize] nearest above the widget keyed
/// [key].
Duration nearestSizeMotion(WidgetTester tester, Key key) {
  return tester
      .widget<AnimatedSize>(
        find
            .ancestor(of: find.byKey(key), matching: find.byType(AnimatedSize))
            .first,
      )
      .duration;
}

/// Checks that the editor and the ready sheet, each mounted alone in
/// [mount], draw with [drawn], the host named [name].
Future<void> expectDrawn(
  WidgetTester tester,
  Widget Function(Widget body) mount,
  Drawn drawn,
  String name,
) async {
  // A host of its own each time, so no theme animates from the one before.
  await tester.pumpWidget(const SizedBox.shrink());
  final store = MemoryCalendarStore<String>();
  addTearDown(store.dispose);
  await tester.pumpWidget(
    mount(
      SingleChildScrollView(
        child: CalendarScheduleEditor<String>(
          check: checkOf(CalendarSchedule.of(at(9), at(10), isAllDay: false)),
          hours: CalendarDayHours.allDay,
          minuteStep: 15,
          hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
          now: wednesdayStart,
          store: store,
          onChanged: (schedule) {},
        ),
      ),
    ),
  );
  expect(
    rowEdge(tester, rowFinder("Start")),
    drawn.fieldOutline,
    reason: "$name: the Start field's outline",
  );
  await tester.tap(timeFieldFinder("Start time"));
  await tester.pump();
  // Half the linear motion after the tap's own frame, the panel is half
  // open, which no other duration gives.
  await tester.pump(drawn.motion ~/ 2);
  expect(
    panelHeight(tester),
    moreOrLessEquals(settledPanelHeight(tester) / 2, epsilon: 1.0),
    reason: "$name: the panel half way through its motion",
  );

  await tester.pumpWidget(const SizedBox.shrink());
  final zones = CalendarZoneController();
  addTearDown(zones.dispose);
  await tester.pumpWidget(
    mount(
      CalendarSettingsSheet(
        settings: const CalendarSettings(),
        zone: null,
        zones: zones,
        clock: noonClock,
        onChanged: (settings) {},
        onZoneChanged: (zone) {},
      ),
    ),
  );
  expect(
    nearestSizeMotion(tester, zoneChoicesKey),
    drawn.motion,
    reason: "$name: the zone chips' resize",
  );
  expect(
    nearestSizeMotion(tester, weekStartKey),
    drawn.motion,
    reason: "$name: the mode swap",
  );
  await tester.tap(find.byKey(manageZonesKey));
  await tester.pumpAndSettle();
  final list = tester.widget<DecoratedBox>(
    find
        .ancestor(
          of: find.byKey(zoneListKey),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  expect(
    ((list.decoration as BoxDecoration).border! as Border).top.color,
    drawn.outline,
    reason: "$name: the zone list's outline",
  );
  expect(
    tester.widget<TextField>(find.byKey(zoneSearchKey)).decoration!.border,
    OutlineInputBorder(borderRadius: BorderRadius.circular(12.0)),
    reason: "$name: the zone search field's border",
  );
}

void main() {
  setUpAll(ensureZones);

  testWidgets("TP2 the editor's All day label draws in the kit theme's text, "
      "and where the editor takes no input in its fieldTextDisabled, the "
      "Material theme's colours drawn by neither", (tester) async {
    final kit = CalendarKitThemeData.builtIn.copyWith(
      text: const Color(0xFF7A1F5C),
      fieldTextDisabled: const Color(0xFF5C7A1F),
    );
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    Future<Color?> labelColor({required bool locked}) async {
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: CalendarScheduleEditor<String>(
              check: checkOf(
                CalendarSchedule.of(at(9), at(10), isAllDay: false),
              ),
              hours: CalendarDayHours.allDay,
              minuteStep: 15,
              hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
              now: wednesdayStart,
              store: store,
              locked: locked,
              onChanged: (schedule) {},
            ),
          ),
          inherited: kit,
        ),
      );
      return tester.widget<Text>(find.text("All day")).style?.color;
    }

    expect(await labelColor(locked: false), kit.text);
    expect(await labelColor(locked: true), kit.fieldTextDisabled);
  });

  testWidgets("TP1 the editor's field outline and panel motion, and the "
      "ready sheet's zone list outline, chip resize and mode swap, come from "
      "defaults derived from the ambient calendar theme and colour scheme, "
      "then from a kit theme the Material theme carries, then from a "
      "CalendarKitTheme over it; the zone search field keeps its Material "
      "border in each", (tester) async {
    final derived = (
      fieldOutline: seededScheme.outlineVariant,
      outline: calendarTheme.outline,
      motion: calendarTheme.motionDuration,
    );
    final carried = (
      fieldOutline: extensionTheme.fieldOutline,
      outline: extensionTheme.outline,
      motion: extensionTheme.standardMotion.duration!,
    );
    final handedDown = (
      fieldOutline: inheritedTheme.fieldOutline,
      outline: inheritedTheme.outline,
      motion: inheritedTheme.standardMotion.duration!,
    );
    Drawn drawnBy(CalendarKitThemeData kit) {
      return (
        fieldOutline: kit.fieldOutline,
        outline: kit.outline,
        motion: kit.standardMotion.duration!,
      );
    }

    // What a part would draw with that skipped a source or fell back too
    // far: the built-in kit theme; the scheme's defaults over the calendar
    // theme the scheme gives, the ambient calendar theme ignored; and the
    // ambient calendar theme's defaults, the scheme ignored.
    final builtIn = drawnBy(CalendarKitThemeData.builtIn);
    final schemeAlone = drawnBy(
      CalendarKitThemeExtension.fromColorScheme(seededScheme).data,
    );
    final calendarAlone = drawnBy(
      CalendarKitThemeData.fromCalendarTheme(calendarTheme),
    );
    // So each source draws apart from the others and from each of those,
    // but where the derived defaults take a role from the calendar theme
    // or the scheme by design.
    for (final drawn in <Drawn>[carried, handedDown]) {
      for (final other in <Drawn>[
        derived,
        if (drawn != carried) carried,
        if (drawn != handedDown) handedDown,
        builtIn,
        schemeAlone,
        calendarAlone,
      ]) {
        expect(drawn.fieldOutline, isNot(other.fieldOutline));
        expect(drawn.outline, isNot(other.outline));
        expect(drawn.motion, isNot(other.motion));
      }
    }
    for (final other in <Drawn>[builtIn, calendarAlone]) {
      expect(derived.fieldOutline, isNot(other.fieldOutline));
    }
    for (final other in <Drawn>[builtIn, schemeAlone]) {
      expect(derived.outline, isNot(other.outline));
      expect(derived.motion, isNot(other.motion));
    }

    await expectDrawn(tester, host, derived, "derived");
    await expectDrawn(
      tester,
      (body) {
        return host(
          body,
          extension: CalendarKitThemeExtension(data: extensionTheme),
        );
      },
      carried,
      "extension",
    );
    await expectDrawn(
      tester,
      (body) {
        return host(
          body,
          extension: CalendarKitThemeExtension(data: extensionTheme),
          inherited: inheritedTheme,
        );
      },
      handedDown,
      "inherited",
    );
  });
}
