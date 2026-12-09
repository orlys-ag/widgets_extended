/// The kit's settings sheet and its six sections: the route that opens
/// the sheet, the order the sheet composes its sections in, what each
/// section shows and reports, the time zone section's manage mode, its
/// search and list, its controller and the mode swap's layout of quick
/// toggles, the room the sheet keeps beside a keyboard and a status bar,
/// and the motions the kit theme gives them.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show
        allowsOverlapsKey,
        hourLabelFormatKey,
        hoursSliderKey,
        manageZonesKey,
        shownDaysKey,
        slotLengthKey,
        snapLengthKey,
        weekStartKey,
        zoneChipKey,
        zoneChoicesKey,
        zoneListKey,
        zoneRowKey,
        zoneSearchKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';

/// The standard motion of [testTheme], which the tests step through.
const Duration motion = Duration(milliseconds: 400);

/// A quarter of [motion].
const Duration quarter = Duration(milliseconds: 100);

/// A kit theme whose standard motion is [motion].
final CalendarKitThemeData testTheme = CalendarKitThemeData.builtIn.copyWith(
  standardMotion: const AnimationStyle(duration: motion, curve: Curves.easeOut),
);

/// Noon on Wednesday, April 22 2026.
DateTime noonClock() {
  return DateTime(2026, 4, 22, 12);
}

/// The key of the settings mode's column of the ready sheet.
const ValueKey<String> settingsColumnKey = ValueKey<String>(
  "settings-settings",
);

/// The key of the manage mode's column.
const ValueKey<String> managingColumnKey = ValueKey<String>(
  "settings-managing",
);

/// Turns the platform's animations off for the rest of the test.
void disableAnimations(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// [body] in an app's scaffold, under a [CalendarKitTheme] of [theme]
/// where given, and with [delegates] among the app's localizations.
Widget app(
  Widget body, {
  CalendarKitThemeData? theme,
  List<LocalizationsDelegate<Object?>> delegates =
      const <LocalizationsDelegate<Object?>>[],
}) {
  return MaterialApp(
    theme: ThemeData(splashFactory: NoSplash.splashFactory),
    localizationsDelegates: delegates,
    home: Scaffold(
      body: theme == null ? body : CalendarKitTheme(data: theme, child: body),
    ),
  );
}

/// A zone controller disposed as the test ends.
CalendarZoneController zoneController([
  Iterable<Location> zones = const <Location>[],
]) {
  final controller = CalendarZoneController(zones: zones);
  addTearDown(controller.dispose);
  return controller;
}

/// A manage mode controller disposed as the test ends.
CalendarZoneManagingController managingController({bool isManaging = false}) {
  final controller = CalendarZoneManagingController(isManaging: isManaging);
  addTearDown(controller.dispose);
  return controller;
}

/// What a ready sheet reports.
class SheetReports {
  final List<CalendarSettings> settings = <CalendarSettings>[];
  final List<Location?> zones = <Location?>[];
}

/// Pumps a ready sheet on [settings], [zone] and [zones], under [theme]
/// where given, and returns what it reports.
Future<SheetReports> pumpSheet(
  WidgetTester tester, {
  CalendarSettings settings = const CalendarSettings(),
  Location? zone,
  CalendarZoneController? zones,
  CalendarKitThemeData? theme,
  List<LocalizationsDelegate<Object?>> delegates =
      const <LocalizationsDelegate<Object?>>[],
  bool offersOverlapSection = true,
}) async {
  final reports = SheetReports();
  final held = zones ?? zoneController();
  await tester.pumpWidget(
    app(
      CalendarSettingsSheet(
        settings: settings,
        zone: zone,
        zones: held,
        clock: noonClock,
        onChanged: reports.settings.add,
        onZoneChanged: reports.zones.add,
        offersOverlapSection: offersOverlapSection,
      ),
      theme: theme,
      delegates: delegates,
    ),
  );
  return reports;
}

/// Pumps [section] alone, over a [CalendarSettings] it shows and keeps,
/// built by [build] from the current settings and the change handler, and
/// returns the settings each change reported.
Future<List<CalendarSettings>> pumpSection(
  WidgetTester tester,
  Widget Function(CalendarSettings settings, ValueChanged<CalendarSettings>)
  build, {
  CalendarSettings settings = const CalendarSettings(),
}) async {
  final reported = <CalendarSettings>[];
  var current = settings;
  await tester.pumpWidget(
    app(
      StatefulBuilder(
        builder: (context, setState) {
          return SingleChildScrollView(
            child: build(current, (changed) {
              reported.add(changed);
              setState(() {
                current = changed;
              });
            }),
          );
        },
      ),
    ),
  );
  return reported;
}

/// The names of the zones the manage mode's list holds, in its order, a
/// row leaving the list excluded; none where it builds no tree, as for no
/// row.
List<String> listedZones(WidgetTester tester) {
  final tree = find.descendant(
    of: find.byKey(zoneListKey),
    matching: find.byType(SliverTree<String, Location>),
    skipOffstage: false,
  );
  if (tree.evaluate().isEmpty) {
    return const <String>[];
  }
  return tester
      .widget<SliverTree<String, Location>>(tree)
      .controller
      .liveRootKeys;
}

/// The names of the loaded zones, sorted, that [zones] does not hold and
/// whose id or city holds [query], as the manage mode filters them.
List<String> zonesMatching(String query, [CalendarZoneController? zones]) {
  final text = query.trim().toLowerCase();
  return <String>[
    for (final zone in CalendarDates.loadedZones())
      if (!(zones?.contains(zone) ?? false) &&
          (zone.name.toLowerCase().contains(text) ||
              CalendarZonePanel.cityOf(zone).toLowerCase().contains(text)))
        zone.name,
  ];
}

/// The search field's text field.
TextField searchField(WidgetTester tester) {
  return tester.widget<TextField>(find.byKey(zoneSearchKey));
}

/// The open sheet's slot length buttons.
SegmentedButton<int> slotLengthButtons(WidgetTester tester) {
  return tester.widget<SegmentedButton<int>>(find.byKey(slotLengthKey));
}

/// Taps the open sheet's slot length button of [minutes].
Future<void> chooseSlotLength(WidgetTester tester, int minutes) async {
  final button = find.descendant(
    of: find.byKey(slotLengthKey),
    matching: find.text("$minutes"),
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// Taps the Manage chip, which reads Done in the manage mode.
Future<void> tapManage(WidgetTester tester) async {
  await tester.tap(find.byKey(manageZonesKey));
}

/// Whether the throwing strings' settings title throws.
var throwTitle = false;

/// English strings whose manage mode title throws while [throwTitle].
final class ThrowingTitle extends DefaultCalendarKitLocalizations {
  const ThrowingTitle();

  @override
  String get zoneSelectionTitle {
    if (throwTitle) {
      throw StateError("The title throws.");
    }
    return super.zoneSelectionTitle;
  }
}

/// A delegate that loads [strings] for every locale.
class KitStringsDelegate
    extends LocalizationsDelegate<CalendarKitLocalizations> {
  const KitStringsDelegate(this.strings);

  final CalendarKitLocalizations strings;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(strings);
  }

  @override
  bool shouldReload(KitStringsDelegate old) {
    return false;
  }
}

void main() {
  setUpAll(ensureZones);

  testWidgets("SL3 from 08:10-17:50 at slot 10, choosing 30 minutes gives "
      "08:00-18:00", (tester) async {
    final off = CalendarDayHours(8 * 60 + 10, 17 * 60 + 50);
    final office = CalendarDayHours(8 * 60, 18 * 60);
    final start = CalendarSettings(
      hours: off,
      slotMinutes: 10,
      snapMinutes: 10,
    );
    expect(
      start.withSlotMinutes(30),
      start.copyWith(hours: office, slotMinutes: 30),
    );
    expect(
      start.withSlotMinutes(5),
      start.copyWith(slotMinutes: 5, snapMinutes: 5),
    );

    final zones = CalendarZoneController();
    addTearDown(zones.dispose);
    final chosen = <CalendarSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: Scaffold(
          body: CalendarSettingsSheet(
            settings: start,
            zone: null,
            zones: zones,
            clock: DateTime.now,
            onZoneChanged: (zone) {},
            onChanged: chosen.add,
          ),
        ),
      ),
    );
    expect(slotLengthButtons(tester).selected, <int>{10});
    await chooseSlotLength(tester, 30);
    expect(chosen, hasLength(1));
    expect(chosen.single.slotMinutes, 30);
    expect(chosen.single.hours, office);
  });

  testWidgets("OS1 the sheet's overlap switch is on by default, and a tap "
      "reports settings that refuse overlaps", (tester) async {
    final zones = CalendarZoneController();
    addTearDown(zones.dispose);
    final chosen = <CalendarSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: Scaffold(
          body: CalendarSettingsSheet(
            settings: const CalendarSettings(),
            zone: null,
            zones: zones,
            clock: DateTime.now,
            onZoneChanged: (zone) {},
            onChanged: chosen.add,
          ),
        ),
      ),
    );
    final overlaps = find.byKey(allowsOverlapsKey);
    expect(find.text("Allow overlapping items"), findsOneWidget);
    expect(tester.widget<Switch>(overlaps).value, isTrue);
    await tester.ensureVisible(overlaps);
    await tester.pumpAndSettle();
    await tester.tap(overlaps);
    await tester.pumpAndSettle();
    expect(chosen, <CalendarSettings>[
      const CalendarSettings(allowsOverlaps: false),
    ]);
    expect(tester.widget<Switch>(overlaps).value, isFalse);
  });

  testWidgets("OS5 the overlap switch is as small as the AM/PM switch and "
      "lies 8 px after its title, which is in the sections' title style and "
      "starts where the note under it does; a tap on the title flips it, and "
      "a screen reader hears the two as one switch", (tester) async {
    final handle = tester.ensureSemantics();
    final zones = CalendarZoneController();
    addTearDown(zones.dispose);
    final chosen = <CalendarSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: Scaffold(
          body: CalendarSettingsSheet(
            settings: const CalendarSettings(),
            zone: null,
            zones: zones,
            clock: DateTime.now,
            onZoneChanged: (zone) {},
            onChanged: chosen.add,
          ),
        ),
      ),
    );
    final overlaps = find.byKey(allowsOverlapsKey);
    final title = find.text("Allow overlapping items");
    await tester.ensureVisible(overlaps);
    await tester.pumpAndSettle();
    final shown = tester.getRect(overlaps);
    final amPm = tester.getRect(find.byKey(hourLabelFormatKey));
    expect(shown.width, moreOrLessEquals(amPm.width));
    expect(shown.height, moreOrLessEquals(amPm.height));
    final titleBox = tester.getRect(title);
    expect(shown.left, moreOrLessEquals(titleBox.right + 8.0));
    expect(shown.center.dy, moreOrLessEquals(titleBox.center.dy));
    expect(
      titleBox.left,
      tester.getRect(find.textContaining("Items can be moved")).left,
    );
    final style = tester.widget<Text>(title).style!;
    final theme = CalendarKitTheme.of(tester.element(title));
    expect(style.fontSize, 14.0);
    expect(style.fontWeight, FontWeight.w600);
    expect(style.color, theme.text);
    expect(
      tester.getSemantics(overlaps),
      isSemantics(
        label: "Allow overlapping items",
        hasToggledState: true,
        isToggled: true,
      ),
    );

    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(chosen, <CalendarSettings>[
      const CalendarSettings(allowsOverlaps: false),
    ]);
    handle.dispose();
  });

  testWidgets("SH1 a host of the zone section over the overlap section "
      "alone adds a zone through Manage, a search, a row tap and Done; the "
      "zone's chip reports it; the switch reports settings that refuse "
      "overlaps", (tester) async {
    final zones = zoneController();
    final chosen = <Location?>[];
    final reported = <CalendarSettings>[];
    Location? zone;
    var settings = const CalendarSettings();
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            return SingleChildScrollView(
              child: CalendarSettingsZoneSection(
                zone: zone,
                zones: zones,
                clock: noonClock,
                onZoneChanged: (picked) {
                  chosen.add(picked);
                  setState(() {
                    zone = picked;
                  });
                },
                child: CalendarSettingsOverlapSection(
                  settings: settings,
                  onChanged: (changed) {
                    reported.add(changed);
                    setState(() {
                      settings = changed;
                    });
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
    await tapManage(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(zoneSearchKey), "lima");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(zoneRowKey("America/Lima")));
    await tester.pumpAndSettle();
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(
      <String>[for (final held in zones.zones) held.name],
      <String>["America/Lima"],
    );
    expect(chosen, isEmpty);

    await tester.tap(find.byKey(zoneChipKey("America/Lima")));
    await tester.pumpAndSettle();
    expect(
      <String?>[for (final picked in chosen) picked?.name],
      <String?>["America/Lima"],
    );
    expect(
      tester
          .widget<InputChip>(find.byKey(zoneChipKey("America/Lima")))
          .selected,
      isTrue,
    );

    await tester.tap(find.byKey(allowsOverlapsKey));
    await tester.pumpAndSettle();
    expect(reported, <CalendarSettings>[
      const CalendarSettings(allowsOverlaps: false),
    ]);
  });

  testWidgets("SH2 the ready sheet composes its six sections in order, the "
      "five under the zone section's settings mode", (tester) async {
    const settings = CalendarSettings(slotMinutes: 60);
    await pumpSheet(tester, settings: settings);
    final order = <Type>[
      CalendarSettingsZoneSection,
      CalendarSettingsDaysSection,
      CalendarSettingsSlotSection,
      CalendarSettingsStepSection,
      CalendarSettingsHoursSection,
      CalendarSettingsOverlapSection,
    ];
    final tops = <double>[];
    for (final type in order) {
      expect(find.byType(type), findsOneWidget, reason: "$type");
      tops.add(tester.getTopLeft(find.byType(type)).dy);
    }
    for (var index = 1; index < tops.length; index++) {
      expect(
        tops[index],
        greaterThan(tops[index - 1]),
        reason: "${order[index]}",
      );
    }
    for (final type in order.skip(1)) {
      expect(
        find.descendant(
          of: find.byKey(settingsColumnKey),
          matching: find.byType(type),
        ),
        findsOneWidget,
        reason: "$type",
      );
    }
    expect(
      tester
          .widget<CalendarSettingsHoursSection>(
            find.byType(CalendarSettingsHoursSection),
          )
          .settings,
      settings,
    );
  });

  testWidgets("SH18 a sheet that offers no overlap section shows the other "
      "five in order, the hours section last in the settings mode, and "
      "showCalendarSettings passes the choice on", (tester) async {
    await pumpSheet(tester, offersOverlapSection: false);
    final order = <Type>[
      CalendarSettingsZoneSection,
      CalendarSettingsDaysSection,
      CalendarSettingsSlotSection,
      CalendarSettingsStepSection,
      CalendarSettingsHoursSection,
    ];
    final tops = <double>[];
    for (final type in order) {
      expect(find.byType(type), findsOneWidget, reason: "$type");
      tops.add(tester.getTopLeft(find.byType(type)).dy);
    }
    for (var index = 1; index < tops.length; index++) {
      expect(
        tops[index],
        greaterThan(tops[index - 1]),
        reason: "${order[index]}",
      );
    }
    expect(find.byType(CalendarSettingsOverlapSection), findsNothing);
    expect(find.byKey(allowsOverlapsKey), findsNothing);
    final column = tester.widget<Column>(find.byKey(settingsColumnKey));
    expect(column.children.last, isA<CalendarSettingsHoursSection>());

    final zones = zoneController();
    Future<void> open({required bool offersOverlapSection}) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) {
              return TextButton(
                onPressed: () {
                  showCalendarSettings(
                    context,
                    settings: const CalendarSettings(),
                    zone: null,
                    zones: zones,
                    clock: noonClock,
                    onChanged: (settings) {},
                    onZoneChanged: (zone) {},
                    offersOverlapSection: offersOverlapSection,
                  );
                },
                child: const Text("Open"),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text("Open"));
      await tester.pumpAndSettle();
    }

    await open(offersOverlapSection: false);
    expect(find.byType(CalendarSettingsSheet), findsOneWidget);
    expect(
      tester
          .widget<CalendarSettingsSheet>(find.byType(CalendarSettingsSheet))
          .offersOverlapSection,
      isFalse,
    );
    expect(find.byType(CalendarSettingsOverlapSection), findsNothing);
  });

  testWidgets("SH3 showCalendarSettings's route takes the kit theme's "
      "surface motion, and the barrier colour it is given, or else the "
      "Material theme's modal barrier colour", (tester) async {
    const surface = AnimationStyle(
      duration: Duration(milliseconds: 321),
      reverseDuration: Duration(milliseconds: 123),
    );
    const themeBarrier = Color(0x33102030);
    const givenBarrier = Color(0x22405060);
    final zones = zoneController();
    Color? barrierColor;
    await tester.pumpWidget(
      app(
        Theme(
          data: ThemeData(
            splashFactory: NoSplash.splashFactory,
            bottomSheetTheme: const BottomSheetThemeData(
              modalBarrierColor: themeBarrier,
            ),
          ),
          child: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () {
                  showCalendarSettings(
                    context,
                    settings: const CalendarSettings(),
                    zone: null,
                    zones: zones,
                    clock: noonClock,
                    onChanged: (settings) {},
                    onZoneChanged: (zone) {},
                    barrierColor: barrierColor,
                  );
                },
                child: const Text("Open"),
              );
            },
          ),
        ),
        theme: testTheme.copyWith(surfaceMotion: surface),
      ),
    );
    ModalBottomSheetRoute<void> openRoute() {
      return ModalRoute.of(tester.element(find.byType(CalendarSettingsSheet)))!
          as ModalBottomSheetRoute<void>;
    }

    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(openRoute().sheetAnimationStyle, same(surface));
    expect(openRoute().transitionDuration, surface.duration);
    expect(openRoute().barrierColor, themeBarrier);

    Navigator.of(tester.element(find.byType(CalendarSettingsSheet))).pop();
    await tester.pumpAndSettle();
    barrierColor = givenBarrier;
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(openRoute().barrierColor, givenBarrier);
  });

  testWidgets("SH4 the days section: a weekday button hides and shows its "
      "day and never hides the last one shown; the menu sets the week "
      "start", (tester) async {
    const strings = DefaultCalendarLocalizations();
    Finder dayButton(int weekday) {
      return find.descendant(
        of: find.byKey(shownDaysKey),
        matching: find.text(strings.weekdayAbbreviation(weekday)),
      );
    }

    var reported = await pumpSection(tester, (settings, onChanged) {
      return CalendarSettingsDaysSection(
        settings: settings,
        onChanged: onChanged,
      );
    });
    await tester.tap(dayButton(DateTime.saturday));
    await tester.pumpAndSettle();
    expect(reported.single.weekdays.columns, isNot(contains(5)));
    expect(reported.single.weekdays.columns, hasLength(6));
    await tester.tap(dayButton(DateTime.saturday));
    await tester.pumpAndSettle();
    expect(reported.last.weekdays, CalendarWeekdaySet.all);

    await tester.tap(find.byKey(weekStartKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Wednesday").last);
    await tester.pumpAndSettle();
    expect(reported.last.weekdays.firstColumn, 2);
    expect(reported.last.weekdays.columns, hasLength(7));

    reported = await pumpSection(
      tester,
      (settings, onChanged) {
        return CalendarSettingsDaysSection(
          settings: settings,
          onChanged: onChanged,
        );
      },
      settings: CalendarSettings(
        weekdays: CalendarWeekdaySet.of(const <int>{2}, firstColumn: 0),
      ),
    );
    await tester.tap(dayButton(DateTime.wednesday));
    await tester.pumpAndSettle();
    expect(reported, isEmpty);
  });

  testWidgets("SH5 the slot section reports withSlotMinutes of the chosen "
      "length, and the step section offers the steps that divide the "
      "slot", (tester) async {
    List<int> steps() {
      return <int>[
        for (final segment
            in tester
                .widget<SegmentedButton<int>>(find.byKey(snapLengthKey))
                .segments)
          segment.value,
      ];
    }

    final reported = await pumpSection(tester, (settings, onChanged) {
      return Column(
        children: <Widget>[
          CalendarSettingsSlotSection(settings: settings, onChanged: onChanged),
          CalendarSettingsStepSection(settings: settings, onChanged: onChanged),
        ],
      );
    });
    expect(steps(), CalendarSettings.snapChoicesOf(30));
    await chooseSlotLength(tester, 20);
    expect(reported, <CalendarSettings>[
      const CalendarSettings().withSlotMinutes(20),
    ]);
    expect(steps(), CalendarSettings.snapChoicesOf(20));
    await tester.tap(
      find.descendant(of: find.byKey(snapLengthKey), matching: find.text("5")),
    );
    await tester.pumpAndSettle();
    expect(reported.last, reported.first.copyWith(snapMinutes: 5));
  });

  testWidgets("SH6 the hours section reports whole hours at least one "
      "apart, shows no label over its thumbs and reads them as the format "
      "writes times; its AM/PM switch sets the format, at three quarters "
      "of its Material size", (tester) async {
    const strings = DefaultCalendarLocalizations();
    final office = CalendarDayHours(8 * 60, 18 * 60);
    final reported = await pumpSection(tester, (settings, onChanged) {
      return CalendarSettingsHoursSection(
        settings: settings,
        onChanged: onChanged,
      );
    }, settings: CalendarSettings(hours: office));
    RangeSlider slider() {
      return tester.widget<RangeSlider>(find.byKey(hoursSliderKey));
    }

    expect(slider().labels, isNull);
    expect(
      slider().semanticFormatterCallback!(9.0),
      strings.formatTime(9 * 60, CalendarHourLabelFormat.twelveHour),
    );
    slider().onChanged!(const RangeValues(9.2, 16.8));
    await tester.pump();
    expect(reported.single.hours, CalendarDayHours(9 * 60, 17 * 60));
    slider().onChanged!(const RangeValues(9.2, 9.4));
    await tester.pump();
    expect(reported, hasLength(1));

    final natural = tester.getSize(find.byKey(hourLabelFormatKey));
    final shown = tester.getRect(find.byKey(hourLabelFormatKey)).size;
    expect(shown.width, moreOrLessEquals(natural.width * 0.75));
    expect(shown.height, moreOrLessEquals(natural.height * 0.75));

    await tester.tap(find.byKey(hourLabelFormatKey));
    await tester.pumpAndSettle();
    expect(
      reported.last.hourLabelFormat,
      CalendarHourLabelFormat.twentyFourHour,
    );
    expect(
      slider().semanticFormatterCallback!(9.0),
      strings.formatTime(9 * 60, CalendarHourLabelFormat.twentyFourHour),
    );
  });

  testWidgets("SH7 the zone section names the chosen zone and its offset "
      "over its chips; the manage mode reads Done and lists the loaded "
      "zones not held, two fifths of the room tall from two rows to "
      "320 px; the search matches id or city; removing the chosen zone "
      "reports null", (tester) async {
    const strings = DefaultCalendarLocalizations();
    final lima = tz.getLocation("America/Lima");
    final tokyo = tz.getLocation("Asia/Tokyo");
    final zones = zoneController(<Location>[lima, tokyo]);
    final chosen = <Location?>[];
    Location? zone = lima;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            return SingleChildScrollView(
              child: CalendarSettingsZoneSection(
                zone: zone,
                zones: zones,
                clock: noonClock,
                onZoneChanged: (picked) {
                  chosen.add(picked);
                  setState(() {
                    zone = picked;
                  });
                },
              ),
            );
          },
        ),
      ),
    );
    String offsetIn(Location zone) {
      return strings.utcOffset(
        CalendarDates.inZone(noonClock(), zone: zone).timeZoneOffset.inMinutes,
      );
    }

    expect(
      find.textContaining("Lima, ${offsetIn(lima)}", findRichText: true),
      findsOneWidget,
    );
    expect(
      <Key?>[
        for (final chip
            in tester.widget<Wrap>(find.byKey(zoneChoicesKey)).children)
          chip.key,
      ],
      <Key>[
        zoneChipKey(""),
        zoneChipKey("America/Lima"),
        zoneChipKey("Asia/Tokyo"),
        manageZonesKey,
      ],
    );
    expect(
      tester
          .widget<InputChip>(find.byKey(zoneChipKey("America/Lima")))
          .selected,
      isTrue,
    );
    expect(
      tester.widget<InputChip>(find.byKey(zoneChipKey(""))).selected,
      isFalse,
    );

    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(manageZonesKey),
        matching: find.text("Done"),
      ),
      findsOneWidget,
    );
    final listed = listedZones(tester);
    expect(listed, zonesMatching("", zones));
    expect(listed, isNot(contains("America/Lima")));
    expect(listed, <String>[...listed]..sort());
    final row = find.byKey(zoneRowKey(listed.first));
    final first = tz.getLocation(listed.first);
    for (final text in <String>[
      CalendarZonePanel.cityOf(first),
      first.name,
      offsetIn(first),
    ]) {
      expect(
        find.descendant(of: row, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    expect(tester.getSize(find.byKey(zoneListKey)).height, 600.0 * 0.4);

    await tester.enterText(find.byKey(zoneSearchKey), "  PARIS ");
    await tester.pumpAndSettle();
    expect(listedZones(tester), zonesMatching("paris", zones));
    expect(listedZones(tester), contains("Europe/Paris"));
    await tester.enterText(find.byKey(zoneSearchKey), "europe/par");
    await tester.pumpAndSettle();
    expect(listedZones(tester), <String>["Europe/Paris"]);

    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(800.0, 1400.0);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(zoneListKey)).height, 320.0);
    tester.view.physicalSize = const Size(800.0, 250.0);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(zoneListKey)).height, 112.0);
    tester.view.reset();
    await tester.pumpAndSettle();

    final remove = find.descendant(
      of: find.byKey(zoneChipKey("America/Lima")),
      matching: find.byIcon(Icons.close),
    );
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(zones.contains(lima), isFalse);
    expect(chosen, <Location?>[null]);
  });

  testWidgets("SH8 a tap that leaves the settings or the zone equal "
      "reports nothing: the current week start picked again, and the "
      "chosen zone's chip", (tester) async {
    final reported = await pumpSection(tester, (settings, onChanged) {
      return CalendarSettingsDaysSection(
        settings: settings,
        onChanged: onChanged,
      );
    });
    await tester.tap(find.byKey(weekStartKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Monday").last);
    await tester.pumpAndSettle();
    expect(reported, isEmpty);

    final lima = tz.getLocation("America/Lima");
    final zones = zoneController(<Location>[lima]);
    final chosen = <Location?>[];
    await tester.pumpWidget(
      app(
        SingleChildScrollView(
          child: CalendarSettingsZoneSection(
            zone: lima,
            zones: zones,
            clock: noonClock,
            onZoneChanged: chosen.add,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(zoneChipKey("America/Lima")));
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    await tester.tap(find.byKey(zoneChipKey("")));
    await tester.pumpAndSettle();
    expect(chosen, <Location?>[null]);
  });

  testWidgets("SH9 under disabled animations, and under a standard motion "
      "of no duration with animations on, the sheet builds no AnimatedSize "
      "or AnimatedSwitcher and its zone rows run no motion", (tester) async {
    Future<void> expectStill(String reason) async {
      for (final key in <Key>[zoneChoicesKey, weekStartKey]) {
        expect(
          find.ancestor(
            of: find.byKey(key),
            matching: find.byType(AnimatedSize),
          ),
          findsNothing,
          reason: "$reason: $key",
        );
        expect(
          find.ancestor(
            of: find.byKey(key),
            matching: find.byType(AnimatedSwitcher),
          ),
          findsNothing,
          reason: "$reason: $key",
        );
      }
      await tapManage(tester);
      await tester.pump();
      expect(
        tester
            .widget<SyncedSliverTree<String, Location>>(
              find.byType(SyncedSliverTree<String, Location>),
            )
            .animationStyle,
        TreeAnimationStyle.disabled,
        reason: reason,
      );
      expect(
        find.ancestor(
          of: find.byKey(zoneSearchKey),
          matching: find.byType(AnimatedSwitcher),
        ),
        findsNothing,
        reason: reason,
      );
    }

    await pumpSheet(
      tester,
      theme: testTheme.copyWith(
        standardMotion: testTheme.standardMotion.copyWith(
          duration: Duration.zero,
        ),
      ),
    );
    await expectStill("zero standard motion");

    disableAnimations(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSheet(tester, theme: testTheme);
    await expectStill("disabled animations");
  });

  testWidgets("SH10 the ready sheet's title and mode change in one frame, "
      "with animations off and on", (tester) async {
    const titleManaging = ValueKey<String>("settings-title-managing");
    const titleSettings = ValueKey<String>("settings-title-settings");
    await pumpSheet(tester, theme: testTheme);
    await tapManage(tester);
    await tester.pump();
    expect(find.byKey(titleManaging), findsOneWidget);
    expect(find.byKey(managingColumnKey), findsOneWidget);
    await tester.pumpAndSettle();
    await tapManage(tester);
    await tester.pump();
    expect(find.byKey(titleSettings), findsOneWidget);
    expect(find.byKey(settingsColumnKey), findsOneWidget);
    await tester.pumpAndSettle();

    disableAnimations(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSheet(tester, theme: testTheme);
    await tapManage(tester);
    await tester.pump();
    expect(find.text("Time zone selection"), findsOneWidget);
    expect(find.text("Calendar settings"), findsNothing);
    expect(find.byKey(managingColumnKey), findsOneWidget);
    expect(find.byKey(settingsColumnKey), findsNothing);
    await tapManage(tester);
    await tester.pump();
    expect(find.text("Calendar settings"), findsOneWidget);
    expect(find.text("Time zone selection"), findsNothing);
    expect(find.byKey(settingsColumnKey), findsOneWidget);
    expect(find.byKey(managingColumnKey), findsNothing);
  });

  testWidgets("SH11 a zone section mounted in the manage mode shows it and "
      "reports nothing; a zone section the ready sheet builds anew after a "
      "build that threw opens in the mode the title shows", (tester) async {
    final zones = zoneController(<Location>[tz.getLocation("Asia/Tokyo")]);
    final modes = <bool>[];
    await tester.pumpWidget(
      app(
        SingleChildScrollView(
          child: CalendarSettingsZoneSection(
            zone: null,
            zones: zones,
            clock: noonClock,
            onZoneChanged: (zone) {},
            initiallyManaging: true,
            onManagingChanged: modes.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(listedZones(tester), zonesMatching("", zones));
    expect(modes, isEmpty);

    addTearDown(() {
      throwTitle = false;
    });
    late StateSetter rebuild;
    final held = zoneController();
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return CalendarSettingsSheet(
              settings: const CalendarSettings(),
              zone: null,
              zones: held,
              clock: noonClock,
              onChanged: (settings) {},
              onZoneChanged: (zone) {},
            );
          },
        ),
        delegates: const <LocalizationsDelegate<Object?>>[
          KitStringsDelegate(ThrowingTitle()),
        ],
      ),
    );
    await tapManage(tester);
    await tester.pumpAndSettle();
    final before = tester.state(find.byType(CalendarSettingsZoneSection));

    throwTitle = true;
    rebuild(() {});
    await tester.pump();
    expect(tester.takeException(), isStateError);
    expect(find.byType(CalendarSettingsZoneSection), findsNothing);

    throwTitle = false;
    rebuild(() {});
    await tester.pumpAndSettle();
    expect(find.text("Time zone selection"), findsOneWidget);
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(find.byKey(managingColumnKey), findsOneWidget);
    expect(find.byKey(settingsColumnKey), findsNothing);
    expect(
      tester.state(find.byType(CalendarSettingsZoneSection)),
      isNot(same(before)),
    );
  });

  /// The columns of the manage mode in the tree, whatever their key's
  /// suffix.
  final managingColumns = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return widget is Column &&
        key is ValueKey<String> &&
        key.value.startsWith("settings-managing");
  });

  testWidgets("SH12 Manage, Done and Manage within one standard motion keep "
      "one manage column holding the one search field, which takes the "
      "keyboard and what is typed during the fade and after", (tester) async {
    await pumpSheet(tester, theme: testTheme);
    await tapManage(tester);
    await tester.pumpAndSettle();
    final controller = searchField(tester).controller;
    final focusNode = searchField(tester).focusNode;

    await tapManage(tester);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(quarter);
    expect(tester.takeException(), isNull);
    await tapManage(tester);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(managingColumns, findsOneWidget);
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(searchField(tester).controller, same(controller));
    expect(searchField(tester).focusNode, same(focusNode));

    await tester.showKeyboard(find.byKey(zoneSearchKey));
    expect(tester.takeException(), isNull);
    tester.testTextInput.enterText("paris");
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byKey(zoneSearchKey),
        matching: find.text("paris"),
      ),
      findsOneWidget,
    );
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    for (var step = 0; step < 40; step++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    expect(listedZones(tester), zonesMatching("paris"));
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(managingColumns, findsOneWidget);
    expect(find.byKey(zoneSearchKey), findsOneWidget);

    tester.testTextInput.enterText("tokyo");
    await tester.pump();
    for (var step = 0; step < 40; step++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    expect(
      find.descendant(
        of: find.byKey(zoneSearchKey),
        matching: find.text("tokyo"),
      ),
      findsOneWidget,
    );
    expect(listedZones(tester), zonesMatching("tokyo"));
  });

  testWidgets("SH13 a host's controller opens and closes the manage mode "
      "after mount, reported once a change; the Manage chip sets it; a "
      "section opens in the mode a new controller holds and reports no "
      "swap; the section disposes no host's controller", (tester) async {
    final zones = zoneController();
    final modes = <bool>[];
    Widget section(CalendarZoneManagingController? controller, {Key? key}) {
      return app(
        SingleChildScrollView(
          child: CalendarSettingsZoneSection(
            key: key,
            zone: null,
            zones: zones,
            clock: noonClock,
            onZoneChanged: (zone) {},
            controller: controller,
            onManagingChanged: modes.add,
          ),
        ),
        theme: testTheme,
      );
    }

    final host = managingController();
    await tester.pumpWidget(section(host));
    expect(find.byKey(zoneSearchKey), findsNothing);
    host.open();
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(find.byKey(zoneListKey), findsOneWidget);
    expect(modes, <bool>[true]);
    host.close();
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsNothing);
    expect(find.byKey(zoneListKey), findsNothing);
    expect(modes, <bool>[true, false]);
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(host.isManaging, isTrue);
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(host.isManaging, isFalse);
    expect(modes, <bool>[true, false, true, false]);

    // A section mounted on an open controller opens, reporting nothing.
    modes.clear();
    final open = managingController(isManaging: true);
    await tester.pumpWidget(section(open, key: const ValueKey<String>("b")));
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(modes, isEmpty);

    // A rebuild with a second controller, closed, then open, takes its mode.
    final second = managingController();
    await tester.pumpWidget(section(second, key: const ValueKey<String>("b")));
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsNothing);
    final third = managingController(isManaging: true);
    await tester.pumpWidget(section(third, key: const ValueKey<String>("b")));
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(modes, isEmpty);

    // From the host's controller to none while open: the mode stays.
    await tester.pumpWidget(section(null, key: const ValueKey<String>("b")));
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(modes, isEmpty);
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsNothing);
    expect(modes, <bool>[false]);
    expect(third.isManaging, isTrue);
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(modes, <bool>[false, true]);

    // From the section's own controller to an open host's: the mode stays.
    final fourth = managingController(isManaging: true);
    await tester.pumpWidget(section(fourth, key: const ValueKey<String>("b")));
    await tester.pumpAndSettle();
    expect(find.byKey(zoneSearchKey), findsOneWidget);
    expect(modes, <bool>[false, true]);
    await tapManage(tester);
    await tester.pumpAndSettle();
    expect(fourth.isManaging, isFalse);

    // Once the section is gone, each host's controller still listens.
    await tester.pumpWidget(const SizedBox.shrink());
    for (final controller in <CalendarZoneManagingController>[
      host,
      open,
      second,
      third,
      fourth,
    ]) {
      var fired = 0;
      void listener() {
        fired++;
      }

      controller.addListener(listener);
      if (controller.isManaging) {
        controller.close();
      } else {
        controller.open();
      }
      expect(fired, 1);
      controller.removeListener(listener);
    }

    expect(() {
      CalendarSettingsZoneSection(
        zone: null,
        zones: zones,
        clock: noonClock,
        onZoneChanged: (zone) {},
        controller: host,
        initiallyManaging: true,
      );
    }, throwsAssertionError);
  });

  group("SH14 quick toggles of the manage mode lay out at most one column "
      "of each mode in every frame", () {
    /// Pumps [taps] each a quarter of the standard motion after the one
    /// before, and then to the motion's end, checking at each pump that
    /// nothing threw, that at most one manage column and one search
    /// field are in the tree, and that the field's controller and focus
    /// node are [controller] and [focusNode], and calling [check].
    Future<void> toggle(
      WidgetTester tester,
      List<Future<void> Function()> taps, {
      required TextEditingController? controller,
      required FocusNode? focusNode,
      void Function()? check,
    }) async {
      void expectOneOfEach() {
        expect(tester.takeException(), isNull);
        expect(managingColumns.evaluate().length, lessThanOrEqualTo(1));
        final fields = find.byKey(zoneSearchKey).evaluate();
        expect(fields.length, lessThanOrEqualTo(1));
        if (fields.isNotEmpty) {
          expect(searchField(tester).controller, same(controller));
          expect(searchField(tester).focusNode, same(focusNode));
        }
        check?.call();
      }

      for (var index = 0; index < taps.length; index++) {
        await taps[index]();
        await tester.pump();
        expectOneOfEach();
        if (index < taps.length - 1) {
          await tester.pump(quarter);
          expectOneOfEach();
        }
      }
      for (var step = 0; step < 25; step++) {
        await tester.pump(const Duration(milliseconds: 20));
        expectOneOfEach();
      }
    }

    testWidgets("in the ready sheet, Done, Manage and Done from the manage "
        "mode", (tester) async {
      await pumpSheet(tester, theme: testTheme);
      await tapManage(tester);
      await tester.pumpAndSettle();
      final field = searchField(tester);
      Future<void> tap() {
        return tester.tap(find.byKey(manageZonesKey));
      }

      await toggle(
        tester,
        <Future<void> Function()>[tap, tap, tap],
        controller: field.controller,
        focusNode: field.focusNode,
      );
      expect(managingColumns, findsNothing);
      expect(find.byKey(settingsColumnKey), findsOneWidget);
    });

    testWidgets("in a host of the zone section alone, Manage, Done and "
        "Manage from the settings mode, its child under a global key shown "
        "once, the newest of the leaving ones", (tester) async {
      final zones = zoneController();
      final hostKey = GlobalKey();
      var changes = 0;
      await tester.pumpWidget(
        app(
          StatefulBuilder(
            builder: (context, setState) {
              return SingleChildScrollView(
                child: CalendarSettingsZoneSection(
                  zone: null,
                  zones: zones,
                  clock: noonClock,
                  onZoneChanged: (zone) {},
                  onManagingChanged: (managing) {
                    setState(() {
                      changes++;
                    });
                  },
                  child: Column(
                    key: const ValueKey<String>("host-child"),
                    children: <Widget>[
                      SizedBox(key: hostKey, height: 10.0),
                      Text("Changes $changes"),
                    ],
                  ),
                ),
              );
            },
          ),
          theme: testTheme,
        ),
      );
      TextEditingController? controller;
      FocusNode? focusNode;
      Future<void> tap() async {
        await tester.tap(find.byKey(manageZonesKey));
      }

      final hostChild = find.byKey(const ValueKey<String>("host-child"));
      var taps = 0;
      Future<void> step() async {
        await tap();
        await tester.pump();
        taps++;
        if (controller == null &&
            find.byKey(zoneSearchKey).evaluate().isNotEmpty) {
          controller = searchField(tester).controller;
          focusNode = searchField(tester).focusNode;
        }
      }

      void expectOneOfEach() {
        expect(tester.takeException(), isNull);
        expect(managingColumns.evaluate().length, lessThanOrEqualTo(1));
        expect(
          find.byKey(zoneSearchKey).evaluate().length,
          lessThanOrEqualTo(1),
        );
        if (find.byKey(zoneSearchKey).evaluate().isNotEmpty) {
          expect(searchField(tester).controller, same(controller));
          expect(searchField(tester).focusNode, same(focusNode));
        }
        expect(hostChild.evaluate().length, lessThanOrEqualTo(1));
        expect(find.byKey(hostKey).evaluate().length, lessThanOrEqualTo(1));
      }

      for (var index = 0; index < 3; index++) {
        await step();
        expectOneOfEach();
        if (index == 2) {
          expect(hostChild, findsOneWidget);
          expect(find.text("Changes 2"), findsOneWidget);
          expect(find.text("Changes 0"), findsNothing);
        } else {
          await tester.pump(quarter);
          expectOneOfEach();
        }
      }
      expect(taps, 3);
      for (var index = 0; index < 25; index++) {
        await tester.pump(const Duration(milliseconds: 20));
        expectOneOfEach();
      }
      expect(hostChild, findsNothing);
      expect(managingColumns, findsOneWidget);
    });

    testWidgets("in a host of the zone section alone on an open controller, "
        "close, open and close", (tester) async {
      final zones = zoneController();
      final controller = managingController(isManaging: true);
      await tester.pumpWidget(
        app(
          SingleChildScrollView(
            child: CalendarSettingsZoneSection(
              zone: null,
              zones: zones,
              clock: noonClock,
              onZoneChanged: (zone) {},
              controller: controller,
            ),
          ),
          theme: testTheme,
        ),
      );
      final field = searchField(tester);
      await toggle(
        tester,
        <Future<void> Function()>[
          () async {
            controller.close();
          },
          () async {
            controller.open();
          },
          () async {
            controller.close();
          },
        ],
        controller: field.controller,
        focusNode: field.focusNode,
      );
      expect(managingColumns, findsNothing);
    });
  });

  testWidgets("SH15 a host's child that changes type and key between builds, "
      "with no toggle, replaces the one before at once", (tester) async {
    final zones = zoneController();
    final shared = GlobalKey();
    var second = false;
    late StateSetter rebuild;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return SingleChildScrollView(
              child: CalendarSettingsZoneSection(
                zone: null,
                zones: zones,
                clock: noonClock,
                onZoneChanged: (zone) {},
                child: second
                    ? Row(
                        key: const ValueKey<String>("host-b"),
                        children: <Widget>[SizedBox(key: shared, width: 10.0)],
                      )
                    : Column(
                        key: const ValueKey<String>("host-a"),
                        children: <Widget>[SizedBox(key: shared, height: 10.0)],
                      ),
              ),
            );
          },
        ),
        theme: testTheme,
      ),
    );
    expect(find.byKey(const ValueKey<String>("host-a")), findsOneWidget);
    rebuild(() {
      second = true;
    });
    for (var step = 0; step < 25; step++) {
      await tester.pump(
        step == 0 ? Duration.zero : const Duration(milliseconds: 20),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>("host-b")), findsOneWidget);
      expect(find.byKey(const ValueKey<String>("host-a")), findsNothing);
    }
  });

  testWidgets("SH17 a sheet its host rebuilds with other settings or another "
      "zone shows them, and one rebuilt with those it opened on keeps the "
      "user's choices", (tester) async {
    final lima = tz.getLocation("America/Lima");
    final zones = zoneController(<Location>[lima]);
    final overlaps = find.byKey(allowsOverlapsKey);
    bool overlapsOn() {
      return tester.widget<Switch>(overlaps).value;
    }

    bool chipSelected(String name) {
      return tester.widget<InputChip>(find.byKey(zoneChipKey(name))).selected;
    }

    final reports = await pumpSheet(tester, zones: zones);
    await tester.tap(find.byKey(zoneChipKey("America/Lima")));
    await tester.pumpAndSettle();
    await tester.ensureVisible(overlaps);
    await tester.pumpAndSettle();
    await tester.tap(overlaps);
    await tester.pumpAndSettle();
    // Setup sanity: the user's choices took.
    expect(reports.settings, <CalendarSettings>[
      const CalendarSettings(allowsOverlaps: false),
    ]);
    expect(reports.zones, <Location?>[lima]);

    await pumpSheet(tester, zones: zones);
    expect(overlapsOn(), isFalse);
    expect(chipSelected("America/Lima"), isTrue);

    await pumpSheet(
      tester,
      settings: const CalendarSettings(slotMinutes: 60),
      zone: lima,
      zones: zones,
    );
    expect(overlapsOn(), isTrue);

    await pumpSheet(
      tester,
      settings: const CalendarSettings(slotMinutes: 60),
      zones: zones,
    );
    expect(chipSelected(""), isTrue);
  });

  testWidgets("SH16 the sheet showCalendarSettings opens rises above the "
      "keyboard, keeps to nine tenths of the height the keyboard and the "
      "status bar leave beside its drag handle, keeps the manage mode's "
      "list at two fifths of that height, from two rows to 320 px, above "
      "the keyboard, and scrolls the search field to its top as a keyboard "
      "comes", (tester) async {
    const screen = 844.0;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390.0, screen);
    addTearDown(tester.view.reset);
    final zones = zoneController();
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                showCalendarSettings(
                  context,
                  settings: const CalendarSettings(),
                  zone: null,
                  zones: zones,
                  clock: noonClock,
                  onChanged: (settings) {},
                  onZoneChanged: (zone) {},
                );
              },
              child: const Text("Open"),
            );
          },
        ),
        theme: testTheme,
      ),
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    await tapManage(tester);
    await tester.pumpAndSettle();
    final route = find.byType(BottomSheet);
    final field = find.byKey(zoneSearchKey);
    final list = find.byKey(zoneListKey);
    // The sheet's own scroll view, which holds the search field.
    final view = find
        .ancestor(of: field, matching: find.byType(Scrollable))
        .first;
    expect(tester.getSize(list).height, 320.0);
    // Setup sanity: with no keyboard, the title and the chips put the
    // field below the top of the sheet's scroll view.
    expect(
      tester.getRect(field).top,
      greaterThan(tester.getRect(view).top + 40.0),
    );
    await tester.tap(field);
    await tester.pump();

    void expectRoom(double keyboard, double top, {bool listFits = true}) {
      final reason = "keyboard $keyboard, status bar $top";
      final room = screen - keyboard - top;
      expect(
        tester.getSize(list).height,
        moreOrLessEquals(clampDouble(room * 0.4, 112.0, 320.0)),
        reason: reason,
      );
      expect(
        tester.getRect(view).bottom,
        lessThanOrEqualTo(screen - keyboard + 0.5),
        reason: reason,
      );
      if (listFits) {
        expect(
          tester.getRect(list).bottom,
          lessThanOrEqualTo(screen - keyboard + 0.5),
          reason: reason,
        );
      }
      expect(
        tester.getRect(view).height,
        lessThanOrEqualTo(room * 0.9 - kMinInteractiveDimension + 0.5),
        reason: reason,
      );
      expect(
        tester.getRect(view).top,
        moreOrLessEquals(tester.getRect(route).top + kMinInteractiveDimension),
        reason: reason,
      );
      expect(
        tester.getRect(route).top,
        greaterThanOrEqualTo(top),
        reason: reason,
      );
    }

    tester.view.viewInsets = const FakeViewPadding(bottom: 300.0);
    await tester.pumpAndSettle();
    expectRoom(300.0, 0.0);

    tester.view.viewInsets = const FakeViewPadding(bottom: 600.0);
    await tester.pumpAndSettle();
    expectRoom(600.0, 0.0);
    // The sheet's rows outgrow this room, so it fills nine tenths of it.
    expect(
      tester.getRect(view).height,
      moreOrLessEquals((screen - 600.0) * 0.9 - kMinInteractiveDimension),
    );
    expect(
      tester.getRect(field).top,
      moreOrLessEquals(tester.getRect(view).top),
    );

    tester.view.padding = const FakeViewPadding(top: 47.0);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300.0);
    await tester.pumpAndSettle();
    expectRoom(300.0, 47.0);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600.0);
    await tester.pumpAndSettle();
    // The search field at the top, the list runs on under the keyboard,
    // where the scroll view clips it.
    expectRoom(600.0, 47.0, listFits: false);
    expect(
      tester.getRect(view).height,
      moreOrLessEquals(
        (screen - 600.0 - 47.0) * 0.9 - kMinInteractiveDimension,
      ),
    );
  });
}
