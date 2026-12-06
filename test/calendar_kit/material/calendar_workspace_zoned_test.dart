/// The workspace over a zoned data source: the controller's zoned
/// constructor and what it makes, the sheet over its store, which offers
/// no device zone and marks the store's, and the zones a controller of a
/// store that refuses the device's zone starts with.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show zoneChipKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/store/caching_store_zoned_test.dart'
    show DeviceWithZonedAvailability, ZonedWithDeviceAvailability;
import '../../scheduling/store/zoned_source_doubles.dart';
import '../../scheduling/zones.dart';
import 'workspace_harness.dart';

/// America/New_York, the site's zone.
tz.Location get newYork {
  return tz.getLocation("America/New_York");
}

/// [zone]'s [hour]:[minute] of Wednesday, April 22 2026.
tz.TZDateTime onWednesday(tz.Location zone, [int hour = 0, int minute = 0]) {
  return tz.TZDateTime(zone, 2026, 4, 22, hour, minute);
}

/// A matcher of an [ArgumentError] naming [name].
Matcher throwsArgumentNaming(String name) {
  return throwsA(
    isA<ArgumentError>().having(
      (error) {
        return error.name;
      },
      "name",
      name,
    ),
  );
}

void main() {
  setUpAll(ensureZones);

  testWidgets("WZ1 a workspace over the zoned controller reads New York's "
      "days, shows the source's entry, offers no device zone and marks New "
      "York's chip, moves the store to a zone the user picks, and its "
      "controller disposes the store", (tester) async {
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final source = HeldZonedSource()
      ..answersNow = true
      ..entriesOf = (read) {
        return <CalendarEntry<String>>[
          CalendarEntry<String>(
            id: "site",
            start: onWednesday(newYork, 10),
            end: onWednesday(newYork, 11),
            title: "Site opening",
            color: const Color(0xFF3F6FB5),
            payload: "site",
          ),
        ];
      };
    final controller = CalendarWorkspaceController<String>.zoned(
      dataSource: source,
      zone: newYork,
      settings: workspaceSettings,
      view: CalendarViewKind.week,
      selectedDay: onWednesday(newYork),
    );
    final store = controller.store;
    await pumpWorkspace(
      tester,
      controller,
      clock: () {
        return onWednesday(newYork, 11, 7);
      },
    );
    expect(store.zone, newYork);
    // Setup sanity: the calendar read through the source.
    expect(source.readsNow, isNotEmpty);
    expect(
      <String>{for (final read in source.readsNow) read.zone.name},
      <String>{"America/New_York"},
    );
    expect(find.text("Site opening"), findsOneWidget);

    await openSettings(tester);
    expect(find.byKey(zoneChipKey("")), findsNothing);
    expect(
      tester
          .widget<InputChip>(find.byKey(zoneChipKey("America/New_York")))
          .selected,
      isTrue,
    );

    controller.zones.add(losAngeles);
    await tester.pumpAndSettle();
    final chip = find.byKey(zoneChipKey("America/Los_Angeles"));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    final sent = source.readsNow.length;
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(store.zone, losAngeles);
    expect(source.readsNow.length, greaterThan(sent));
    expect(source.readsNow.last.zone, losAngeles);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    expect(() {
      store.addListener(() {});
    }, throwsA(isA<FlutterError>()));
  });

  testWidgets("WZ2 the zoned constructor makes a zoned caching store of the "
      "zone, the read-ahead and the hours given, applying the changes "
      "announced, with zones holding the zone; a negative read-ahead and a "
      "source of both clocks are refused before the store listens; the "
      "plain constructor holds a zoned store's zone in its zones", (
    tester,
  ) async {
    final source = HeldZonedSource()..answersNow = true;
    final changes = StreamController<CalendarSourceChange<String>>();
    addTearDown(changes.close);
    final settings = workspaceSettings.copyWith(
      hours: CalendarDayHours(9 * 60, 17 * 60),
    );
    final controller = CalendarWorkspaceController<String>.zoned(
      dataSource: source,
      zone: newYork,
      changes: changes.stream,
      settings: settings,
    );
    addTearDown(controller.dispose);
    final store = controller.store;
    expect(store, isA<CachingCalendarStore<String>>());
    expect((store as CachingCalendarStore<String>).readAhead, 2);
    expect(store.zone, newYork);
    expect(store.hours, CalendarDayHours(9 * 60, 17 * 60));
    expect(store.allowsDeviceZone, isFalse);
    expect(controller.zones.zones, <Location>[newYork]);
    store.show(onWednesday(newYork), onWednesday(newYork));
    changes.add(
      CalendarEntryPut<String>(
        CalendarEntry<String>(
          id: "p",
          start: onWednesday(newYork, 9),
          end: onWednesday(newYork, 10),
          title: "Put",
          color: const Color(0xFF3F6FB5),
          payload: "p",
        ),
      ),
    );
    await tester.pump();
    expect(store.storedEntry("p"), isNotNull);

    final refusals =
        <
          String,
          (
            String,
            CalendarWorkspaceController<String> Function(
              Stream<CalendarSourceChange<String>>,
            ),
          )
        >{
          "negative read-ahead": (
            "readAhead",
            (stream) {
              return CalendarWorkspaceController<String>.zoned(
                dataSource: HeldZonedSource(),
                zone: newYork,
                changes: stream,
                readAhead: -1,
              );
            },
          ),
          "zoned over a device availability source": (
            "dataSource",
            (stream) {
              return CalendarWorkspaceController<String>.zoned(
                dataSource: ZonedWithDeviceAvailability(),
                zone: newYork,
                changes: stream,
              );
            },
          ),
          "caching over a zoned availability source": (
            "dataSource",
            (stream) {
              return CalendarWorkspaceController<String>.caching(
                dataSource: DeviceWithZonedAvailability(),
                changes: stream,
              );
            },
          ),
        };
    for (final MapEntry(key: name, value: (argument, make))
        in refusals.entries) {
      final refused = StreamController<CalendarSourceChange<String>>();
      addTearDown(() {
        unawaited(refused.close());
      });
      expect(
        () {
          make(refused.stream);
        },
        throwsArgumentNaming(argument),
        reason: name,
      );
      expect(refused.hasListener, isFalse, reason: name);
    }

    final lima = tz.getLocation("America/Lima");
    final zonedStore = CachingCalendarStore<String>.zoned(
      dataSource: HeldZonedSource(),
      zone: lima,
    );
    addTearDown(zonedStore.dispose);
    final overZoned = CalendarWorkspaceController<String>(store: zonedStore);
    addTearDown(overZoned.dispose);
    expect(overZoned.zones.zones, <Location>[lima]);
    final memory = MemoryCalendarStore<String>(zone: lima);
    addTearDown(memory.dispose);
    final overMemory = CalendarWorkspaceController<String>(store: memory);
    addTearDown(overMemory.dispose);
    expect(overMemory.zones.zones, isEmpty);
  });
}
