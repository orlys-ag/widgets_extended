/// The settings sheet over a store that refuses the device's zone: a zone
/// section told it offers no device zone shows no device chip and keeps
/// the chosen zone from removal, and the sheet and its opener hand the
/// section that value.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show manageZonesKey, zoneChipKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';

/// Noon on Wednesday, April 22 2026.
DateTime noonClock() {
  return DateTime(2026, 4, 22, 12);
}

/// [body] in an app's scaffold.
Widget app(Widget body) {
  return MaterialApp(
    theme: ThemeData(splashFactory: NoSplash.splashFactory),
    home: Scaffold(body: body),
  );
}

/// A zone controller of [zones], disposed as the test ends.
CalendarZoneController zoneController(Iterable<Location> zones) {
  final controller = CalendarZoneController(zones: zones);
  addTearDown(controller.dispose);
  return controller;
}

/// The remove button of the chip of the zone named [name].
Finder removeOf(String name) {
  return find.descendant(
    of: find.byKey(zoneChipKey(name)),
    matching: find.byIcon(Icons.close),
  );
}

/// The one zone section's [CalendarSettingsZoneSection.offersDeviceZone].
bool sectionOffers(WidgetTester tester) {
  return tester
      .widget<CalendarSettingsZoneSection>(
        find.byType(CalendarSettingsZoneSection),
      )
      .offersDeviceZone;
}

void main() {
  setUpAll(ensureZones);

  testWidgets("ZK1 a zone section offering no device zone shows no device "
      "chip and gives the chosen zone's chip no remove button, another's "
      "removing it and reporting nothing; by default it shows the device "
      "chip and the chosen chip's removal reports null", (tester) async {
    final newYork = tz.getLocation("America/New_York");
    final lima = tz.getLocation("America/Lima");
    final reported = <Location?>[];
    Future<void> pump(
      CalendarZoneController zones, {
      required bool offersDeviceZone,
    }) {
      return tester.pumpWidget(
        app(
          SingleChildScrollView(
            child: CalendarSettingsZoneSection(
              key: ValueKey<bool>(offersDeviceZone),
              zone: newYork,
              zones: zones,
              clock: noonClock,
              onZoneChanged: reported.add,
              offersDeviceZone: offersDeviceZone,
            ),
          ),
        ),
      );
    }

    final zones = zoneController(<Location>[newYork, lima]);
    await pump(zones, offersDeviceZone: false);
    expect(find.byKey(zoneChipKey("")), findsNothing);
    // Setup sanity: the chips of the held zones show.
    expect(find.byKey(zoneChipKey("America/New_York")), findsOneWidget);
    await tester.tap(find.byKey(manageZonesKey));
    await tester.pumpAndSettle();
    expect(removeOf("America/New_York"), findsNothing);
    expect(removeOf("America/Lima"), findsOneWidget);
    await tester.ensureVisible(removeOf("America/Lima"));
    await tester.tap(removeOf("America/Lima"));
    await tester.pumpAndSettle();
    expect(zones.contains(lima), isFalse);
    expect(reported, isEmpty);

    final defaults = zoneController(<Location>[newYork, lima]);
    await pump(defaults, offersDeviceZone: true);
    expect(find.byKey(zoneChipKey("")), findsOneWidget);
    await tester.tap(find.byKey(manageZonesKey));
    await tester.pumpAndSettle();
    await tester.ensureVisible(removeOf("America/New_York"));
    await tester.tap(removeOf("America/New_York"));
    await tester.pumpAndSettle();
    expect(reported, <Location?>[null]);
  });

  testWidgets("ZK2 the sheet and showCalendarSettings given offersDeviceZone "
      "false build a zone section given false, and given nothing, true", (
    tester,
  ) async {
    final newYork = tz.getLocation("America/New_York");
    final zones = zoneController(<Location>[newYork]);
    Widget sheet({bool? offersDeviceZone}) {
      return app(
        offersDeviceZone == null
            ? CalendarSettingsSheet(
                settings: const CalendarSettings(),
                zone: newYork,
                zones: zones,
                clock: noonClock,
                onChanged: (settings) {},
                onZoneChanged: (zone) {},
              )
            : CalendarSettingsSheet(
                settings: const CalendarSettings(),
                zone: newYork,
                zones: zones,
                clock: noonClock,
                onChanged: (settings) {},
                onZoneChanged: (zone) {},
                offersDeviceZone: offersDeviceZone,
              ),
      );
    }

    await tester.pumpWidget(sheet(offersDeviceZone: false));
    expect(sectionOffers(tester), isFalse);
    await tester.pumpWidget(sheet());
    expect(sectionOffers(tester), isTrue);

    bool? offers;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                final given = offers;
                if (given == null) {
                  showCalendarSettings(
                    context,
                    settings: const CalendarSettings(),
                    zone: newYork,
                    zones: zones,
                    clock: noonClock,
                    onChanged: (settings) {},
                    onZoneChanged: (zone) {},
                  );
                } else {
                  showCalendarSettings(
                    context,
                    settings: const CalendarSettings(),
                    zone: newYork,
                    zones: zones,
                    clock: noonClock,
                    onChanged: (settings) {},
                    onZoneChanged: (zone) {},
                    offersDeviceZone: given,
                  );
                }
              },
              child: const Text("Open"),
            );
          },
        ),
      ),
    );
    offers = false;
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(sectionOffers(tester), isFalse);
    Navigator.of(tester.element(find.byType(CalendarSettingsSheet))).pop();
    await tester.pumpAndSettle();
    offers = null;
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(sectionOffers(tester), isTrue);
  });
}
