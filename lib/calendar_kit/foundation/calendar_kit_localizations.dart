/// The calendar kit's words: [CalendarKitLocalizations] and its English
/// default, [DefaultCalendarKitLocalizations].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';

/// Every word the calendar kit's parts show or a screen reader hears that
/// the calendar's own `CalendarLocalizations` does not give: the settings
/// sheet's titles, labels, notes and hints, the schedule editor's,
/// heading's, summary's and overlap notice's labels, the words that open,
/// save, delete and describe an entry, name the problems of its fields and
/// its schedule, and label its actions, the workspace's settings tooltip
/// and its messages that a day takes no new entry or could not be read,
/// the repeat field's labels and the summary of how a series repeats, the
/// choice of which occurrences of a series a change reaches, and the
/// message of a refused series write.
///
/// A part says the words the calendar already has, such as a zone search's
/// hint, a zone chip's removal tooltip and the All day label, through
/// `CalendarLocalizations`, and formats times, days and offsets with it
/// and with Material's localizations before it hands them to the member
/// here that joins them.
///
/// [CalendarKitLocalizations.of] reads the instance the nearest
/// [Localizations] loaded, and [DefaultCalendarKitLocalizations] where it
/// loaded none. To translate the kit, a host extends this class, or
/// [DefaultCalendarKitLocalizations] to change some of its words, in a
/// class it declares `final` or `base`, and adds a [LocalizationsDelegate]
/// of it to its app's localization delegates.
///
/// Each member returns a whole label, sentence or hint, so a translation
/// orders its words and forms its plurals as its language needs. A weekday
/// is a [DateTime.weekday], [DateTime.monday] 1 to [DateTime.sunday] 7. A
/// member that has a body gives its English words, which a translation
/// overrides.
abstract base class CalendarKitLocalizations {
  /// Lets a subclass have a const constructor.
  const CalendarKitLocalizations();

  /// The localizations of the nearest [Localizations] that loaded them,
  /// and [DefaultCalendarKitLocalizations] where none did. Makes [context]
  /// depend on that [Localizations], so it rebuilds when they change.
  static CalendarKitLocalizations of(BuildContext context) {
    return Localizations.of<CalendarKitLocalizations>(
          context,
          CalendarKitLocalizations,
        ) ??
        const DefaultCalendarKitLocalizations();
  }

  /// The settings sheet's title.
  String get settingsTitle;

  /// The settings sheet's title while its time zone section manages its
  /// zones.
  String get zoneSelectionTitle;

  /// The title of the time zone section.
  String get zoneTitle;

  /// The time zone section's value: the chosen zone's [name] and its
  /// [offset] from UTC, as `CalendarLocalizations.utcOffset` wrote it.
  String zoneValue(String name, String offset);

  /// The name of the device's zone on its chip.
  String get deviceZoneLabel;

  /// The label of the chip that opens the zones' management.
  String get manageZonesLabel;

  /// The label of the chip that closes the zones' management.
  String get doneManagingLabel;

  /// The tooltip of the chip that opens the zones' management.
  String get manageZonesTooltip;

  /// The tooltip of the chip that closes the zones' management.
  String get doneManagingTooltip;

  /// The tooltip of the button that clears the zone search.
  String get clearSearchTooltip;

  /// The message where no zone to add matches the search.
  String get noZoneMatchesMessage;

  /// The hint a screen reader hears on the row that adds the zone of
  /// [city].
  String addZoneLabel(String city);

  /// The title of the days section.
  String get daysShownTitle;

  /// The label and tooltip of the week start menu.
  String get weekStartsOnLabel;

  /// The name of [weekday], as the week start menu lists it.
  String weekdayName(int weekday);

  /// The title of the slot section.
  String get slotLengthTitle;

  /// The note under the slot section.
  String get slotLengthNote;

  /// The title of the step section.
  String get stepLengthTitle;

  /// The note under the step section.
  String get stepLengthNote;

  /// A choice of [minutes] in the slot and step sections.
  String minuteChoice(int minutes);

  /// The title of the hours section.
  String get hoursTitle;

  /// The hours from [start] to [end], each as
  /// `CalendarLocalizations.formatTime` wrote it.
  String hoursRange(String start, String end);

  /// The label of the switch to the 12-hour clock.
  String get twelveHourLabel;

  /// The title of the overlap section.
  String get allowOverlapsTitle;

  /// The note under the overlap section.
  String get allowOverlapsNote;

  /// The label of the schedule editor's start row.
  String get startLabel;

  /// The label of the schedule editor's end row.
  String get endLabel;

  /// [minutes], a positive count of minutes, as a schedule's heading
  /// writes a timed schedule's length.
  String scheduleLength(int minutes);

  /// The length of an all-day schedule of [days] civil days, at least
  /// one, as a schedule's heading writes it, [allDay] the calendar's word
  /// for it (`CalendarLocalizations.allDay`).
  String allDayLength(String allDay, int days);

  /// A [day] and a [time] in a schedule's summary.
  String summaryDayTime(String day, String time);

  /// A range [from] one end [to] the other in a schedule's summary.
  String summaryRange(String from, String to);

  /// The overlap notice's heading for [count] overlapped entries, at least
  /// one, [refused] of them refused.
  String overlapHeading(int count, int refused);

  /// The label of the button that moves the schedule to the next free
  /// time.
  String get nextFreeTimeButton;

  /// The line naming the next free [times].
  String nextFreeTimes(String times);

  /// The label of the button that shows only the first overlap cards.
  String get showFewerCards;

  /// The label of the button that shows the [count] overlap cards hidden.
  String showMoreCards(int count);

  /// An overlap card's chip where the schedule covers all of the card's
  /// entry.
  String get coversWholeEntry;

  /// An overlap card's chip naming the time it shares, [range], and that
  /// time's [length], as `CalendarLocalizations.duration` wrote it.
  String sharedTime(String range, String length);

  /// A [time] after the abbreviation of its day's [weekday], in an overlap
  /// card's times.
  String weekdayTime(String weekday, String time);

  /// An overlap card's times across days, [from] one end [to] the other,
  /// each as [weekdayTime] wrote it.
  String crossDayRange(String from, String to);

  /// The label of an entry's title field: "Title".
  String get titleLabel {
    return "Title";
  }

  /// The message under an entry's title field where its title is blank:
  /// "Enter a title.".
  String get titleRequiredMessage {
    return "Enter a title.";
  }

  /// The heading of the form that creates an entry: "New item".
  String get newEntryHeading {
    return "New item";
  }

  /// The heading of the form that creates an entry of the [kind] it names,
  /// or of no named kind where [kind] is null: "New $kind", or
  /// [newEntryHeading].
  String newEntryHeadingOf(String? kind) {
    return kind == null ? newEntryHeading : "New $kind";
  }

  /// The heading of the form that edits an entry of the [kind] it names,
  /// or of no named kind where [kind] is null: "Edit $kind", or
  /// "Edit item".
  String editEntryHeading(String? kind) {
    return kind == null ? "Edit item" : "Edit $kind";
  }

  /// The heading of the form that shows an entry without editing it, of
  /// the [kind] it names, or of no named kind where [kind] is null: [kind]
  /// itself, or "Item".
  String entryDetailsHeading(String? kind) {
    return kind ?? "Item";
  }

  /// The label of the button that saves an entry: "Save".
  String get saveLabel {
    return "Save";
  }

  /// The label of the button that leaves an entry's form, or a
  /// confirmation, without its change: "Cancel".
  String get cancelLabel {
    return "Cancel";
  }

  /// The label of the button that leaves a create's form for the step
  /// before it, such as its kind picker: "Back".
  String get backLabel {
    return "Back";
  }

  /// The label of the button that closes the form that shows an entry
  /// without editing it: "Close".
  String get closeLabel {
    return "Close";
  }

  /// The label of the button or menu item that deletes an entry, and of
  /// the confirmation's button that confirms it: "Delete".
  String get deleteLabel {
    return "Delete";
  }

  /// The label of the menu item that edits an entry: "Edit".
  String get editLabel {
    return "Edit";
  }

  /// The title of the dialog that asks whether to delete an entry:
  /// "Delete item?".
  String get deleteConfirmationTitle {
    return "Delete item?";
  }

  /// What a screen reader hears for the button that opens an entry's
  /// menu of actions: "Item actions".
  String get entryActionsLabel {
    return "Item actions";
  }

  /// The message where a change to an entry is refused because another
  /// change to it is in progress: "This item has a change in progress.".
  String get entryPendingMessage {
    return "This item has a change in progress.";
  }

  /// The message where the calendar refuses a change to an entry for a
  /// reason no other message names: "The calendar refused this change.".
  String get entryWriteRefusedMessage {
    return "The calendar refused this change.";
  }

  /// The message where saving an entry failed for a reason no other
  /// message names: "The item couldn't be saved.".
  String get saveFailedMessage {
    return "The item couldn't be saved.";
  }

  /// The message where deleting an entry failed for a reason no other
  /// message names: "The item couldn't be deleted.".
  String get deleteFailedMessage {
    return "The item couldn't be deleted.";
  }

  /// The helper under a field that takes a list of names separated by
  /// commas: "Separate names with commas".
  String get textListHelper {
    return "Separate names with commas";
  }

  /// The message under the field of [label] where it is required and
  /// left blank: "$label is required.".
  String fieldRequiredMessage(String label) {
    return "$label is required.";
  }

  /// The message under a link field whose text is not an `http` or
  /// `https` link with a host: "Enter an http or https link.".
  String get urlInvalidMessage {
    return "Enter an http or https link.";
  }

  /// The message where a schedule's end is not after its start:
  /// "The end must be after the start.".
  String get scheduleEndNotAfterStartMessage {
    return "The end must be after the start.";
  }

  /// The message where a schedule covers more civil days than its
  /// calendar's rules allow, [dayLimit] the most they allow, or null where
  /// that limit is not known: "The item covers 1 to $dayLimit days." for a
  /// limit over 1, "The item covers 1 day." for 1, and "The item covers
  /// too many days." for null.
  String scheduleTooManyDaysMessage(int? dayLimit) {
    if (dayLimit == null) {
      return "The item covers too many days.";
    }
    if (dayLimit == 1) {
      return "The item covers 1 day.";
    }
    return "The item covers 1 to $dayLimit days.";
  }

  /// The message where a schedule ends on a later day than it starts,
  /// which its entry's schedule options do not take: "This item ends on
  /// the day it starts.".
  String get scheduleSpansDaysMessage {
    return "This item ends on the day it starts.";
  }

  /// The message where a schedule is all day, which its entry's schedule
  /// options do not take: "This item can't be all day.".
  String get scheduleAllDayNotAllowedMessage {
    return "This item can't be all day.";
  }

  /// The message where a schedule's start or end lies in a time its
  /// clock skips on that day: "The clock skips this time on that day.".
  String get scheduleSkippedMessage {
    return "The clock skips this time on that day.";
  }

  /// The message where a schedule lies outside its calendar's hours:
  /// "Outside the calendar's hours.".
  String get scheduleOutsideHoursMessage {
    return "Outside the calendar's hours.";
  }

  /// The message where a schedule starts on a day on which the calendar's
  /// rules take no new start: "Past days are locked.".
  String get schedulePastDayMessage {
    return "Past days are locked.";
  }

  /// The message where a schedule starts before the earliest time its
  /// calendar's rules allow: "The start can't be in the past.".
  String get scheduleBeforeEarliestMessage {
    return "The start can't be in the past.";
  }

  /// The message where the calendar's rules lock an entry, so it may not
  /// change: "Past items are locked.".
  String get scheduleLockedMessage {
    return "Past items are locked.";
  }

  /// The message where a schedule moves the start of an entry whose start
  /// the calendar's rules keep: "An item in progress keeps its start.".
  String get scheduleStartKeptMessage {
    return "An item in progress keeps its start.";
  }

  /// The message where a schedule turns all day, or timed, an entry whose
  /// start the calendar's rules keep, [allDay] the calendar's word for an
  /// all-day schedule (`CalendarLocalizations.allDay`): "An item in
  /// progress keeps its $allDay setting.".
  String scheduleKindKeptMessage(String allDay) {
    return "An item in progress keeps its $allDay setting.";
  }

  /// The message where the calendar's rules refuse the end of a schedule
  /// for an entry whose start they keep: "The end can't be in the past.".
  String get scheduleEndInPastMessage {
    return "The end can't be in the past.";
  }

  /// The message where a schedule overlaps the entry of [title] and the
  /// calendar's rules refuse that overlap: "Overlaps $title.".
  String scheduleOverlapRefusedMessage(String title) {
    return "Overlaps $title.";
  }

  /// The message where the calendar's rules refuse a change to an entry
  /// for a reason no other message names: "The calendar's rules refuse
  /// this time.".
  String get scheduleRefusedMessage {
    return "The calendar's rules refuse this time.";
  }

  /// The message where a booking rule keeps a buffer between two bookings
  /// of a resource and the schedule lies within that buffer of the entry
  /// of [title] (`CalendarScheduleBufferRefused`): "Too close to $title.".
  String scheduleBufferRefusedMessage(String title) {
    return "Too close to $title.";
  }

  /// The message where a booking rule lets a resource hold at most
  /// [capacity] bookings at a time and the schedule would book it past
  /// that (`CalendarScheduleCapacityRefused`): "No more than $capacity
  /// bookings at a time.".
  String scheduleCapacityRefusedMessage(int capacity) {
    return "No more than $capacity bookings at a time.";
  }

  /// The message of a rule that checks the schedule against days the
  /// calendar's store has not read, or whose availability it does not know
  /// because their read failed (`CalendarScheduleUnreadDays`), which
  /// `CalendarEntryForm.scheduleProblemMessage` still answers for it: "This
  /// time can't be checked: the calendar hasn't loaded the days it
  /// needs.". The kit's entry form shows it no longer: it reads those days
  /// itself, and says [scheduleUncheckedMessage] where a Save finds their
  /// read failed.
  String get scheduleUnreadDaysMessage {
    return "This time can't be checked: the calendar hasn't loaded the days "
        "it needs.";
  }

  /// The message of the entry form's Save where its schedule's check names
  /// days unread (`CalendarScheduleUnreadDays`) whose read failed, or which
  /// the store has read: the Save sends nothing, and the form shows the
  /// message with a Retry, which reads those days again: "The availability
  /// couldn't be checked.".
  String get scheduleUncheckedMessage {
    return "The availability couldn't be checked.";
  }

  /// The message where an availability rule finds a resource unavailable
  /// at the schedule's times (`CalendarScheduleUnavailable`): "Not
  /// available at this time.".
  String get scheduleUnavailableMessage {
    return "Not available at this time.";
  }

  /// The message where an availability rule finds the calendar closed at
  /// the schedule's times (`CalendarScheduleClosed`): "The calendar is
  /// closed at this time.".
  String get scheduleClosedMessage {
    return "The calendar is closed at this time.";
  }

  /// The message where a booking window's notice of [minutes] refuses the
  /// schedule's start as too soon (`CalendarScheduleTooSoon`): "This time
  /// has passed." for 0, and otherwise "Book at least $length ahead.",
  /// `$length` the notice as [scheduleLength] writes it.
  String scheduleTooSoonMessage(int minutes) {
    if (minutes == 0) {
      return "This time has passed.";
    }
    return "Book at least ${scheduleLength(minutes)} ahead.";
  }

  /// The message where a booking window's horizon of [days] civil days
  /// refuses the schedule's start as too far ahead
  /// (`CalendarScheduleTooFar`): "Only today can be booked." for 0, "Book
  /// no more than 1 day ahead." for 1, and "Book no more than $days days
  /// ahead." otherwise.
  String scheduleTooFarMessage(int days) {
    if (days == 0) {
      return "Only today can be booked.";
    }
    if (days == 1) {
      return "Book no more than 1 day ahead.";
    }
    return "Book no more than $days days ahead.";
  }

  /// The message for a schedule problem no other message names:
  /// "This time isn't allowed.".
  String get scheduleOtherProblemMessage {
    return "This time isn't allowed.";
  }

  /// The tooltip of the workspace's header button that opens the settings
  /// sheet: "Calendar settings".
  String get settingsTooltip {
    return "Calendar settings";
  }

  /// The message where a create asked on a day finds no time left on it
  /// for a new entry to start, as on a past day under the history lock:
  /// "No new item can start on this day.".
  String get createRefusedMessage {
    return "No new item can start on this day.";
  }

  /// The message where a create asked on a day the calendar had not read
  /// finds that day's read failed: "This day's items could not be read.".
  String get createReadFailedMessage {
    return "This day's items could not be read.";
  }

  /// The label of the repeat field: "Repeat".
  String get repeatLabel {
    return "Repeat";
  }

  /// The repeat field's face and menu item for no repeat: "Does not
  /// repeat".
  String get doesNotRepeatLabel {
    return "Does not repeat";
  }

  /// The label of the repeat field's interval: "Every".
  String get repeatIntervalLabel {
    return "Every";
  }

  /// The label of the repeat field's weekday buttons: "On".
  String get repeatWeekdaysLabel {
    return "On";
  }

  /// The label of the repeat field's ending: "Ends".
  String get repeatEndsLabel {
    return "Ends";
  }

  /// The repeat field's ending of a series that never ends: "Never".
  String get repeatEndsNeverLabel {
    return "Never";
  }

  /// The repeat field's ending on a date: "On date".
  String get repeatEndsOnDateLabel {
    return "On date";
  }

  /// The repeat field's ending after a count: "After".
  String get repeatEndsAfterCountLabel {
    return "After";
  }

  /// The repeat field's interval of [count] days: "1 day" at 1 and
  /// "$count days" otherwise.
  String repeatIntervalDays(int count) {
    return count == 1 ? "1 day" : "$count days";
  }

  /// The repeat field's interval of [count] weeks: "1 week" at 1 and
  /// "$count weeks" otherwise.
  String repeatIntervalWeeks(int count) {
    return count == 1 ? "1 week" : "$count weeks";
  }

  /// The repeat field's interval of [count] months: "1 month" at 1 and
  /// "$count months" otherwise.
  String repeatIntervalMonths(int count) {
    return count == 1 ? "1 month" : "$count months";
  }

  /// The repeat field's interval of [count] years: "1 year" at 1 and
  /// "$count years" otherwise.
  String repeatIntervalYears(int count) {
    return count == 1 ? "1 year" : "$count years";
  }

  /// The repeat field's ending after [count] dates: "1 time" at 1 and
  /// "$count times" otherwise.
  String repeatCount(int count) {
    return count == 1 ? "1 time" : "$count times";
  }

  /// The tooltip of the button that lowers the repeat field's interval:
  /// "Decrease interval".
  String get repeatIntervalDecreaseTooltip {
    return "Decrease interval";
  }

  /// The tooltip of the button that raises the repeat field's interval:
  /// "Increase interval".
  String get repeatIntervalIncreaseTooltip {
    return "Increase interval";
  }

  /// The tooltip of the button that lowers the repeat field's count:
  /// "Decrease count".
  String get repeatCountDecreaseTooltip {
    return "Decrease count";
  }

  /// The tooltip of the button that raises the repeat field's count:
  /// "Increase count".
  String get repeatCountIncreaseTooltip {
    return "Increase count";
  }

  /// The form's message where a Save meets a repeat changed on an
  /// occurrence that its field no longer takes, as once the minute
  /// carries the occurrence past the history lock: "The repeat can no
  /// longer change from this item.".
  String get repeatLockedMessage {
    return "The repeat can no longer change from this item.";
  }

  /// The title of the choice of which occurrences of a series a change
  /// reaches: "Change repeating item".
  String get editScopeTitle {
    return "Change repeating item";
  }

  /// The title of the choice of which occurrences of a series a delete
  /// reaches: "Delete repeating item".
  String get deleteScopeTitle {
    return "Delete repeating item";
  }

  /// The choice's button that reaches the occurrence alone: "This item".
  String get thisOccurrenceLabel {
    return "This item";
  }

  /// The choice's button that reaches the occurrence and every later one:
  /// "This and following items".
  String get thisAndFollowingLabel {
    return "This and following items";
  }

  /// The choice's button that reaches every occurrence: "All items".
  String get allOccurrencesLabel {
    return "All items";
  }

  /// The message where the calendar refuses a series write: its first
  /// refused occurrence's [date], as Material's localizations write a full
  /// date, its first [problem], a sentence, and the count of the [others]
  /// it refuses: "On $date: $problem" with no others, and then " 1 other
  /// date is refused too." or " $others other dates are refused too.".
  String seriesRefusedMessage(String date, String problem, int others) {
    if (others == 0) {
      return "On $date: $problem";
    }
    if (others == 1) {
      return "On $date: $problem 1 other date is refused too.";
    }
    return "On $date: $problem $others other dates are refused too.";
  }

  /// The summary of a daily rule of [interval] days: "Daily" at 1 and
  /// "Every $interval days" otherwise.
  String dailyRecurrenceSummary(int interval) {
    return interval == 1 ? "Daily" : "Every $interval days";
  }

  /// The summary of a weekly rule of [interval] weeks on [weekdays], each
  /// as [weekdayName] gives it, in week order: "Weekly on $list" at 1 and
  /// "Every $interval weeks on $list" otherwise, `$list` one name alone,
  /// two as "A and B" and more as "A, B and C".
  String weeklyRecurrenceSummary(int interval, List<String> weekdays) {
    final list = _joined(weekdays);
    return interval == 1 ? "Weekly on $list" : "Every $interval weeks on $list";
  }

  /// The summary of a monthly rule of [interval] months on [day] of the
  /// month: "Monthly on day $day" at 1 and "Every $interval months on day
  /// $day" otherwise.
  String monthlyRecurrenceSummary(int interval, int day) {
    return interval == 1
        ? "Monthly on day $day"
        : "Every $interval months on day $day";
  }

  /// The summary of a monthly rule of [interval] months on the [ordinal]th
  /// [weekday], a name as [weekdayName] gives it, an ordinal of 1 to 5 from
  /// the month's start or -1 to -5 from its end: "Monthly on the $ord
  /// $weekday" at 1 and "Every $interval months on the $ord $weekday"
  /// otherwise, `$ord` "first" to "fifth", "last", or "second to last" to
  /// "fifth to last".
  String monthlyWeekdayRecurrenceSummary(
    int interval,
    int ordinal,
    String weekday,
  ) {
    final ord = _ordinalName(ordinal);
    return interval == 1
        ? "Monthly on the $ord $weekday"
        : "Every $interval months on the $ord $weekday";
  }

  /// The summary of a yearly rule of [interval] years on [month], a name
  /// as `CalendarLocalizations.monthName` gives it, and [day]: "Annually
  /// on $month $day" at 1 and "Every $interval years on $month $day"
  /// otherwise.
  String yearlyRecurrenceSummary(int interval, String month, int day) {
    return interval == 1
        ? "Annually on $month $day"
        : "Every $interval years on $month $day";
  }

  /// The summary of a rule of a host's own kind: "Repeats".
  String otherRecurrenceSummary(CalendarRecurrenceRule rule) {
    return "Repeats";
  }

  /// [summary], a rule's, joined with an ending after [count] dates:
  /// "$summary, once" at 1 and "$summary, $count times" otherwise.
  String recurrenceCountSummary(String summary, int count) {
    return count == 1 ? "$summary, once" : "$summary, $count times";
  }

  /// [summary], a rule's, joined with an ending on the date of [month], a
  /// name as `CalendarLocalizations.monthName` gives it, [day] and [year]:
  /// "$summary, until $month $day, $year".
  String recurrenceUntilSummary(
    String summary,
    String month,
    int day,
    int year,
  ) {
    return "$summary, until $month $day, $year";
  }

  /// [names] joined as English lists them: one alone, two with "and", and
  /// more with commas and a last "and".
  static String _joined(List<String> names) {
    if (names.length <= 1) {
      return names.join();
    }
    final head = names.sublist(0, names.length - 1).join(", ");
    return "$head and ${names.last}";
  }

  /// The English name of [ordinal], 1 to 5 from a month's start or -1 to
  /// -5 from its end.
  static String _ordinalName(int ordinal) {
    const names = <String>["first", "second", "third", "fourth", "fifth"];
    if (ordinal == -1) {
      return "last";
    }
    if (ordinal < 0) {
      return "${names[-ordinal - 1]} to last";
    }
    return names[ordinal - 1];
  }
}

/// [CalendarKitLocalizations] in US English.
///
/// Its words call an entry an item and the form that edits one the item
/// form, as [DefaultCalendarLocalizations] calls an entry an item; an app
/// that names its entries otherwise overrides the labels that say so.
base class DefaultCalendarKitLocalizations extends CalendarKitLocalizations {
  /// The US English words.
  const DefaultCalendarKitLocalizations();

  /// A [LocalizationsDelegate] that loads [DefaultCalendarKitLocalizations]
  /// for English. [CalendarKitLocalizations.of] finds the English default
  /// without it; listed among an app's localization delegates, it makes a
  /// debug build report an app locale that no delegate of
  /// [CalendarKitLocalizations] supports.
  static const LocalizationsDelegate<CalendarKitLocalizations> delegate =
      _DefaultCalendarKitLocalizationsDelegate();

  static const List<String> _weekdayNames = <String>[
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
    "Sunday",
  ];

  @override
  String get settingsTitle {
    return "Calendar settings";
  }

  @override
  String get zoneSelectionTitle {
    return "Time zone selection";
  }

  @override
  String get zoneTitle {
    return "Time zone";
  }

  @override
  String zoneValue(String name, String offset) {
    return "$name, $offset";
  }

  @override
  String get deviceZoneLabel {
    return "This device";
  }

  @override
  String get manageZonesLabel {
    return "Manage";
  }

  @override
  String get doneManagingLabel {
    return "Done";
  }

  @override
  String get manageZonesTooltip {
    return "Add or remove time zones";
  }

  @override
  String get doneManagingTooltip {
    return "Done with time zones";
  }

  @override
  String get clearSearchTooltip {
    return "Clear search";
  }

  @override
  String get noZoneMatchesMessage {
    return "No time zone to add matches.";
  }

  @override
  String addZoneLabel(String city) {
    return "Add $city";
  }

  @override
  String get daysShownTitle {
    return "Days shown";
  }

  @override
  String get weekStartsOnLabel {
    return "Week starts on";
  }

  @override
  String weekdayName(int weekday) {
    return _weekdayNames[weekday - 1];
  }

  @override
  String get slotLengthTitle {
    return "Slot length";
  }

  @override
  String get slotLengthNote {
    return "Minutes between the lines in Week and Day; the hours widen to "
        "whole slots.";
  }

  @override
  String get stepLengthTitle {
    return "Step length";
  }

  @override
  String get stepLengthNote {
    return "The step of moves, resizes, new items and the item form's times.";
  }

  @override
  String minuteChoice(int minutes) {
    return "$minutes";
  }

  @override
  String get hoursTitle {
    return "Hours";
  }

  @override
  String hoursRange(String start, String end) {
    return "$start - $end";
  }

  @override
  String get twelveHourLabel {
    return "AM/PM";
  }

  @override
  String get allowOverlapsTitle {
    return "Allow overlapping items";
  }

  @override
  String get allowOverlapsNote {
    return "Items can be moved, resized and added over other items' "
        "times, and show side by side. Off, they keep to free time.";
  }

  @override
  String get startLabel {
    return "Start";
  }

  @override
  String get endLabel {
    return "End";
  }

  @override
  String scheduleLength(int minutes) {
    assert(minutes > 0, "A schedule's length is positive.");
    final days = minutes ~/ CalendarDates.minutesPerDay;
    final hours = minutes % CalendarDates.minutesPerDay ~/ 60;
    final rest = minutes % 60;
    return <String>[
      if (days > 0) "${days}d",
      if (hours > 0) "${hours}h",
      if (rest > 0) "${rest}m",
    ].join(" ");
  }

  @override
  String allDayLength(String allDay, int days) {
    return days > 1 ? "$allDay ($days days)" : allDay;
  }

  @override
  String summaryDayTime(String day, String time) {
    return "$day, $time";
  }

  @override
  String summaryRange(String from, String to) {
    return "$from - $to";
  }

  @override
  String overlapHeading(int count, int refused) {
    final items = count == 1 ? "1 item" : "$count items";
    if (refused == 0) {
      return "Overlaps $items";
    }
    if (refused == count) {
      return "Can't overlap $items";
    }
    return "Overlaps $items, $refused not allowed";
  }

  @override
  String get nextFreeTimeButton {
    return "Next free time";
  }

  @override
  String nextFreeTimes(String times) {
    return "Next free: $times";
  }

  @override
  String get showFewerCards {
    return "Show fewer";
  }

  @override
  String showMoreCards(int count) {
    return "Show $count more";
  }

  @override
  String get coversWholeEntry {
    return "Covers all of this item";
  }

  @override
  String sharedTime(String range, String length) {
    return "Shares $range, $length";
  }

  @override
  String weekdayTime(String weekday, String time) {
    return "$weekday $time";
  }

  @override
  String crossDayRange(String from, String to) {
    return "$from-$to";
  }
}

class _DefaultCalendarKitLocalizationsDelegate
    extends LocalizationsDelegate<CalendarKitLocalizations> {
  const _DefaultCalendarKitLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return locale.languageCode == "en";
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(
      const DefaultCalendarKitLocalizations(),
    );
  }

  @override
  bool shouldReload(_DefaultCalendarKitLocalizationsDelegate old) {
    return false;
  }

  @override
  String toString() {
    return "DefaultCalendarKitLocalizations.delegate(en)";
  }
}
