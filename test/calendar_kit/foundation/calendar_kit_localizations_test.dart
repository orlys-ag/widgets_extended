/// The kit's words: the instance `of` reads, and the English of each
/// member that takes an argument.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// The English default with a title of its own.
final class _Renamed extends DefaultCalendarKitLocalizations {
  const _Renamed();

  @override
  String get settingsTitle {
    return "Renamed";
  }
}

class _RenamedDelegate extends LocalizationsDelegate<CalendarKitLocalizations> {
  const _RenamedDelegate();

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(const _Renamed());
  }

  @override
  bool shouldReload(_RenamedDelegate old) {
    return false;
  }
}

void main() {
  testWidgets("LC1 of gives the English default with no Localizations, and "
      "the subclass a Localizations loaded under one", (tester) async {
    late CalendarKitLocalizations seen;
    final probe = Builder(
      builder: (context) {
        seen = CalendarKitLocalizations.of(context);
        return const SizedBox.shrink();
      },
    );
    await tester.pumpWidget(probe);
    expect(seen, isA<DefaultCalendarKitLocalizations>());
    expect(seen, isNot(isA<_Renamed>()));
    expect(seen.settingsTitle, "Calendar settings");

    await tester.pumpWidget(
      Localizations(
        locale: const Locale("en"),
        delegates: const <LocalizationsDelegate<Object?>>[
          DefaultWidgetsLocalizations.delegate,
          _RenamedDelegate(),
        ],
        child: probe,
      ),
    );
    expect(seen, isA<_Renamed>());
    expect(seen.settingsTitle, "Renamed");
  });

  test("LC2 the English of each member that takes an argument", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(strings.scheduleLength(45), "45m");
    expect(strings.scheduleLength(90), "1h 30m");
    expect(strings.scheduleLength(1440), "1d");
    expect(strings.scheduleLength(3030), "2d 2h 30m");
    expect(() {
      strings.scheduleLength(0);
    }, throwsAssertionError);
    expect(strings.allDayLength("All day", 1), "All day");
    expect(strings.allDayLength("All day", 3), "All day (3 days)");
    expect(strings.allDayLength("Whole day", 1), "Whole day");
    expect(strings.allDayLength("Whole day", 3), "Whole day (3 days)");
    expect(strings.overlapHeading(1, 0), "Overlaps 1 item");
    expect(strings.overlapHeading(2, 0), "Overlaps 2 items");
    expect(strings.overlapHeading(2, 1), "Overlaps 2 items, 1 not allowed");
    expect(strings.overlapHeading(2, 2), "Can't overlap 2 items");
    expect(strings.showMoreCards(3), "Show 3 more");
    expect(
      <String>[
        for (
          var weekday = DateTime.monday;
          weekday <= DateTime.sunday;
          weekday++
        )
          strings.weekdayName(weekday),
      ],
      <String>[
        "Monday",
        "Tuesday",
        "Wednesday",
        "Thursday",
        "Friday",
        "Saturday",
        "Sunday",
      ],
    );
    expect(strings.zoneValue("Lima", "UTC-5"), "Lima, UTC-5");
    expect(strings.addZoneLabel("Lima"), "Add Lima");
    expect(strings.minuteChoice(15), "15");
    expect(strings.hoursRange("08:00", "18:00"), "08:00 - 18:00");
    expect(strings.summaryDayTime("Apr 22", "10:00"), "Apr 22, 10:00");
    expect(strings.summaryRange("a", "b"), "a - b");
    expect(strings.nextFreeTimes("10:00-11:00"), "Next free: 10:00-11:00");
    expect(
      strings.sharedTime("10:00-11:00", "1 hr"),
      "Shares 10:00-11:00, 1 hr",
    );
    expect(strings.weekdayTime("Tue", "22:00"), "Tue 22:00");
    expect(
      strings.crossDayRange("Tue 22:00", "Wed 09:30"),
      "Tue 22:00-Wed 09:30",
    );
  });
}
