/// The kit's words: the instance `of` reads, the English of each member
/// that takes an argument, of the form's words and of the workspace's.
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

  test("LC3 the English default of each word that opens, saves, deletes "
      "and describes an entry, names the problems of its fields and its "
      "schedule, and labels its actions", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(strings.titleLabel, "Title");
    expect(strings.titleRequiredMessage, "Enter a title.");
    expect(strings.newEntryHeading, "New item");
    expect(strings.newEntryHeadingOf("Task"), "New Task");
    expect(strings.newEntryHeadingOf(null), "New item");
    expect(strings.editEntryHeading("Task"), "Edit Task");
    expect(strings.editEntryHeading(null), "Edit item");
    expect(strings.entryDetailsHeading("Task"), "Task");
    expect(strings.entryDetailsHeading(null), "Item");
    expect(strings.saveLabel, "Save");
    expect(strings.cancelLabel, "Cancel");
    expect(strings.backLabel, "Back");
    expect(strings.closeLabel, "Close");
    expect(strings.deleteLabel, "Delete");
    expect(strings.editLabel, "Edit");
    expect(strings.deleteConfirmationTitle, "Delete item?");
    expect(strings.entryActionsLabel, "Item actions");
    expect(strings.entryPendingMessage, "This item has a change in progress.");
    expect(
      strings.entryWriteRefusedMessage,
      "The calendar refused this change.",
    );
    expect(strings.saveFailedMessage, "The item couldn't be saved.");
    expect(strings.deleteFailedMessage, "The item couldn't be deleted.");
    expect(strings.textListHelper, "Separate names with commas");
    expect(strings.fieldRequiredMessage("Status"), "Status is required.");
    expect(strings.urlInvalidMessage, "Enter an http or https link.");
    expect(
      strings.scheduleEndNotAfterStartMessage,
      "The end must be after the start.",
    );
    expect(
      strings.scheduleTooManyDaysMessage(366),
      "The item covers 1 to 366 days.",
    );
    expect(strings.scheduleTooManyDaysMessage(1), "The item covers 1 day.");
    expect(
      strings.scheduleTooManyDaysMessage(null),
      "The item covers too many days.",
    );
    expect(
      strings.scheduleSpansDaysMessage,
      "This item ends on the day it starts.",
    );
    expect(
      strings.scheduleAllDayNotAllowedMessage,
      "This item can't be all day.",
    );
    expect(
      strings.scheduleSkippedMessage,
      "The clock skips this time on that day.",
    );
    expect(
      strings.scheduleOutsideHoursMessage,
      "Outside the calendar's hours.",
    );
    expect(strings.schedulePastDayMessage, "Past days are locked.");
    expect(
      strings.scheduleBeforeEarliestMessage,
      "The start can't be in the past.",
    );
    expect(strings.scheduleLockedMessage, "Past items are locked.");
    expect(
      strings.scheduleStartKeptMessage,
      "An item in progress keeps its start.",
    );
    expect(
      strings.scheduleKindKeptMessage("All day"),
      "An item in progress keeps its All day setting.",
    );
    expect(strings.scheduleEndInPastMessage, "The end can't be in the past.");
    expect(
      strings.scheduleOverlapRefusedMessage("Standup"),
      "Overlaps Standup.",
    );
    expect(
      strings.scheduleRefusedMessage,
      "The calendar's rules refuse this time.",
    );
    expect(
      strings.scheduleBufferRefusedMessage("Standup"),
      "Too close to Standup.",
    );
    expect(
      strings.scheduleCapacityRefusedMessage(2),
      "No more than 2 bookings at a time.",
    );
    expect(
      strings.scheduleUnreadDaysMessage,
      "This time can't be checked: the calendar hasn't loaded the days it "
      "needs.",
    );
    expect(strings.scheduleOtherProblemMessage, "This time isn't allowed.");
  });

  test("LC4 the English default of the workspace's settings tooltip and "
      "its messages that a day takes no new item or could not be read", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(strings.settingsTooltip, "Calendar settings");
    expect(strings.createRefusedMessage, "No new item can start on this day.");
    expect(
      strings.createReadFailedMessage,
      "This day's items could not be read.",
    );
  });

  test("LC5 the English default of the availability and booking window "
      "refusals, the notice's by its minutes and the horizon's by its "
      "days", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(strings.scheduleUnavailableMessage, "Not available at this time.");
    expect(
      strings.scheduleClosedMessage,
      "The calendar is closed at this time.",
    );
    expect(strings.scheduleTooSoonMessage(0), "This time has passed.");
    expect(strings.scheduleTooSoonMessage(120), "Book at least 2h ahead.");
    expect(strings.scheduleTooSoonMessage(1440), "Book at least 1d ahead.");
    expect(strings.scheduleTooFarMessage(0), "Only today can be booked.");
    expect(strings.scheduleTooFarMessage(1), "Book no more than 1 day ahead.");
    expect(
      strings.scheduleTooFarMessage(30),
      "Book no more than 30 days ahead.",
    );
  });

  test("LC6 the English default of the repeat field's labels, counts and "
      "tooltips, of the edit-scope choice, of a refused series write and of "
      "the repeat a Save can no longer write", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(strings.repeatLabel, "Repeat");
    expect(strings.doesNotRepeatLabel, "Does not repeat");
    expect(strings.repeatIntervalLabel, "Every");
    expect(strings.repeatWeekdaysLabel, "On");
    expect(strings.repeatEndsLabel, "Ends");
    expect(strings.repeatEndsNeverLabel, "Never");
    expect(strings.repeatEndsOnDateLabel, "On date");
    expect(strings.repeatEndsAfterCountLabel, "After");
    expect(strings.repeatIntervalDays(1), "1 day");
    expect(strings.repeatIntervalDays(2), "2 days");
    expect(strings.repeatIntervalWeeks(1), "1 week");
    expect(strings.repeatIntervalWeeks(2), "2 weeks");
    expect(strings.repeatIntervalMonths(1), "1 month");
    expect(strings.repeatIntervalMonths(2), "2 months");
    expect(strings.repeatIntervalYears(1), "1 year");
    expect(strings.repeatIntervalYears(2), "2 years");
    expect(strings.repeatCount(1), "1 time");
    expect(strings.repeatCount(2), "2 times");
    expect(strings.repeatIntervalDecreaseTooltip, "Decrease interval");
    expect(strings.repeatIntervalIncreaseTooltip, "Increase interval");
    expect(strings.repeatCountDecreaseTooltip, "Decrease count");
    expect(strings.repeatCountIncreaseTooltip, "Increase count");
    expect(
      strings.repeatLockedMessage,
      "The repeat can no longer change from this item.",
    );
    expect(strings.editScopeTitle, "Change repeating item");
    expect(strings.deleteScopeTitle, "Delete repeating item");
    expect(strings.thisOccurrenceLabel, "This item");
    expect(strings.thisAndFollowingLabel, "This and following items");
    expect(strings.allOccurrencesLabel, "All items");
    expect(
      strings.seriesRefusedMessage(
        "Monday, December 21, 2026",
        "Overlaps Cut.",
        0,
      ),
      "On Monday, December 21, 2026: Overlaps Cut.",
    );
    expect(
      strings.seriesRefusedMessage(
        "Monday, December 21, 2026",
        "Overlaps Cut.",
        1,
      ),
      "On Monday, December 21, 2026: Overlaps Cut. 1 other date is refused "
      "too.",
    );
    expect(
      strings.seriesRefusedMessage(
        "Monday, December 21, 2026",
        "Overlaps Cut.",
        2,
      ),
      "On Monday, December 21, 2026: Overlaps Cut. 2 other dates are refused "
      "too.",
    );
  });

  test("LC7 the English default of the message a Save gives where the days "
      "its schedule needs could not be read", () {
    const strings = DefaultCalendarKitLocalizations();
    expect(
      strings.scheduleUncheckedMessage,
      "The availability couldn't be checked.",
    );
  });
}
