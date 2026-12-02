/// The words the kit's parts say: the settings sheet and the schedule
/// editor say a host's kit strings, and the three words they share with
/// the calendar, its search hint, chip removal tooltip and All day label, a
/// host's calendar strings.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show manageZonesKey, zoneChipKey, zoneSearchKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_harness.dart';

/// English kit strings with a settings title and a Start label of their
/// own.
final class RenamedKitStrings extends DefaultCalendarKitLocalizations {
  const RenamedKitStrings();

  @override
  String get settingsTitle {
    return "Schedule options";
  }

  @override
  String get startLabel {
    return "Begins";
  }
}

/// English calendar strings with a zone search hint, a chip removal tooltip
/// and an All day label of their own.
final class RenamedCalendarStrings extends DefaultCalendarLocalizations {
  const RenamedCalendarStrings();

  @override
  String get searchZonesHint {
    return "Find a zone";
  }

  @override
  String removeZoneTooltip(String city) {
    return "Drop $city";
  }

  @override
  String get allDay {
    return "Whole day";
  }
}

/// A delegate that loads [strings], of type [T], for every locale.
class StringsDelegate<T> extends LocalizationsDelegate<T> {
  const StringsDelegate(this.strings);

  final T strings;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<T> load(Locale locale) {
    return SynchronousFuture<T>(strings);
  }

  @override
  bool shouldReload(StringsDelegate<T> old) {
    return false;
  }
}

/// Noon on Wednesday, April 22 2026.
DateTime noonClock() {
  return DateTime(2026, 4, 22, 12);
}

/// Pumps [body] in an app's scaffold with [delegate] among the app's
/// localizations.
Future<void> pumpIn(
  WidgetTester tester,
  LocalizationsDelegate<Object?> delegate,
  Widget body,
) {
  return tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      localizationsDelegates: <LocalizationsDelegate<Object?>>[delegate],
      home: Scaffold(body: body),
    ),
  );
}

/// Pumps a ready settings sheet over [zones] with [delegate] among the
/// app's localizations.
Future<void> pumpSheet(
  WidgetTester tester,
  LocalizationsDelegate<Object?> delegate,
  CalendarZoneController zones,
) {
  return pumpIn(
    tester,
    delegate,
    CalendarSettingsSheet(
      settings: const CalendarSettings(),
      zone: null,
      zones: zones,
      clock: noonClock,
      onChanged: (settings) {},
      onZoneChanged: (zone) {},
    ),
  );
}

/// Pumps a schedule editor of a timed schedule with [delegate] among the
/// app's localizations.
Future<void> pumpEditor(
  WidgetTester tester,
  LocalizationsDelegate<Object?> delegate,
) {
  final store = MemoryCalendarStore<String>();
  addTearDown(store.dispose);
  return pumpIn(
    tester,
    delegate,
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
  );
}

void main() {
  setUpAll(ensureZones);

  testWidgets("SP1 under a kit strings subclass that renames the settings "
      "title and the Start label, the sheet and the editor say its words "
      "and neither English default", (tester) async {
    const delegate = StringsDelegate<CalendarKitLocalizations>(
      RenamedKitStrings(),
    );
    final zones = CalendarZoneController();
    addTearDown(zones.dispose);
    await pumpSheet(tester, delegate, zones);
    expect(find.text("Schedule options"), findsOneWidget);
    expect(find.text("Calendar settings"), findsNothing);

    await pumpEditor(tester, delegate);
    expect(find.text("Begins"), findsOneWidget);
    expect(find.text("Start"), findsNothing);
  });

  testWidgets("SP2 under a calendar strings subclass that renames the zone "
      "search hint, the chip removal tooltip and All day, the sheet's "
      "search field and an added zone's chip, and the editor's All day "
      "switch, say its words, and the English defaults show nowhere", (
    tester,
  ) async {
    const delegate = StringsDelegate<CalendarLocalizations>(
      RenamedCalendarStrings(),
    );
    final zones = CalendarZoneController(
      zones: <Location>[tz.getLocation("America/Lima")],
    );
    addTearDown(zones.dispose);
    await pumpSheet(tester, delegate, zones);
    await tester.tap(find.byKey(manageZonesKey));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(zoneSearchKey),
        matching: find.text("Find a zone"),
      ),
      findsOneWidget,
    );
    expect(find.text("Search time zones"), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(zoneChipKey("America/Lima")),
        matching: find.byTooltip("Drop Lima"),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip("Remove Lima"), findsNothing);

    await pumpEditor(tester, delegate);
    expect(find.text("Whole day"), findsOneWidget);
    expect(find.text("All day"), findsNothing);
  });

  testWidgets("SP3 under a calendar strings subclass that renames All day, a "
      "schedule heading's pill of an all-day schedule says its word, alone "
      "for one day and with the count of days for three", (tester) async {
    const delegate = StringsDelegate<CalendarLocalizations>(
      RenamedCalendarStrings(),
    );
    Future<void> pumpHeading(int days) {
      return pumpIn(
        tester,
        delegate,
        CalendarScheduleHeading<String>(
          title: "Schedule",
          check: checkOf(
            CalendarSchedule.of(
              wednesday,
              DateTime(2026, 4, 22 + days),
              isAllDay: true,
            ),
          ),
        ),
      );
    }

    await pumpHeading(1);
    expect(find.text("Whole day"), findsOneWidget);
    await pumpHeading(3);
    expect(find.text("Whole day (3 days)"), findsOneWidget);
  });
}
