/// The calendar kit's words: [CalendarKitLocalizations] and its English
/// default, [DefaultCalendarKitLocalizations].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';

/// Every word the calendar kit's parts show or a screen reader hears that
/// the calendar's own `CalendarLocalizations` does not give: the settings
/// sheet's titles, labels, notes and hints, and the schedule editor's,
/// heading's, summary's and overlap notice's labels.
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
/// is a [DateTime.weekday], [DateTime.monday] 1 to [DateTime.sunday] 7.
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
