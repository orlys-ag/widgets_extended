/// One occurrence of a series: its key, the series' id and its original
/// civil date ([CalendarOccurrenceKey]), and the fields changed on it alone
/// ([CalendarOccurrenceChange]).
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import 'calendar_resource.dart';

/// The key of one occurrence of a series: the series' [seriesId] and the
/// occurrence's original civil date on the series' clock, the date its
/// rule makes, which a change of the occurrence's own times keeps.
///
/// Its [entryId], `"<seriesId>@<yyyy-mm-dd>"`, is the id of the
/// occurrence's entry in a store, formed from the date's day number with no
/// clock. The id names the occurrence while its series keeps its id and its
/// dates: a change of the series' times of day keeps it, while a change of
/// its dates gives each occurrence the key of its new date, and a split
/// gives the occurrences from its first date the new series' id.
@immutable
final class CalendarOccurrenceKey {
  /// The key of the occurrence of the series [seriesId] on [date]'s year,
  /// month and day.
  ///
  /// Throws an [ArgumentError], in every build, naming `seriesId` for an
  /// empty [seriesId].
  CalendarOccurrenceKey({required String seriesId, required DateTime date})
    : this._ofDay(seriesId, CalendarDates.dayNumber(date));

  /// The key of the occurrence of the series [seriesId] on the day
  /// numbered [_day].
  ///
  /// Throws an [ArgumentError], in every build, naming `seriesId` for an
  /// empty [seriesId].
  CalendarOccurrenceKey._ofDay(this.seriesId, this._day) {
    if (seriesId.isEmpty) {
      throw ArgumentError.value(
        seriesId,
        "seriesId",
        "A series id is not empty",
      );
    }
  }

  /// The id of the series the occurrence belongs to.
  final String seriesId;

  /// The day number (`CalendarDates.dayNumber`) of the original date.
  final int _day;

  /// The occurrence's original date, a plain local date.
  DateTime get date {
    return CalendarDates.dateOfDayNumber(_day);
  }

  /// The id of the occurrence's entry: the series' id, `@` and the original
  /// date in the form `CalendarDates.isoDate` writes, such as
  /// `standup@2026-12-14`, written from its day number with no clock.
  String get entryId {
    return "$seriesId@${isoDateOfDayNumber(_day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarOccurrenceKey &&
        other.seriesId == seriesId &&
        other._day == _day;
  }

  @override
  int get hashCode {
    return Object.hash(seriesId, _day);
  }

  @override
  String toString() {
    return "CalendarOccurrenceKey($seriesId, ${isoDateOfDayNumber(_day)})";
  }
}

/// The day number of [key]'s original date.
int occurrenceKeyDay(CalendarOccurrenceKey key) {
  return key._day;
}

/// The key of the occurrence of the series [seriesId] on the day numbered
/// [day] ([CalendarDates.dayNumber]), built with no clock.
///
/// Throws an [ArgumentError], in every build, naming `seriesId` for an
/// empty [seriesId].
CalendarOccurrenceKey occurrenceKeyOfDay(String seriesId, int day) {
  return CalendarOccurrenceKey._ofDay(seriesId, day);
}

/// The key an entry id names in the form [CalendarOccurrenceKey.entryId]
/// writes: split at its last `@`, a series id that is not empty and a real
/// date of four, two and two digits, read with no clock; null for any
/// other id.
CalendarOccurrenceKey? occurrenceKeyOfId(String id) {
  final at = id.lastIndexOf("@");
  if (at <= 0) {
    return null;
  }
  final day = dayNumberOfIsoDate(id.substring(at + 1));
  if (day == null) {
    return null;
  }
  return CalendarOccurrenceKey._ofDay(id.substring(0, at), day);
}

/// The fields changed on one occurrence of a series alone, each null where
/// the occurrence takes the series' value: its own times, the start, the
/// end and whether it is all-day as one, its title, its colour, its
/// payload and its resources.
///
/// Its own times are instants agreed for that occurrence, which a change of
/// the series' times leaves as they are.
@immutable
final class CalendarOccurrenceChange<T> {
  /// A change of each field given.
  ///
  /// Throws an [ArgumentError], in every build, naming `times` where no
  /// field is given, and for [times] a `CalendarEntry` would refuse: a
  /// plain UTC time, a time off a whole minute, an end not after the start,
  /// or for all-day times a time that is not its day's start on its clock.
  CalendarOccurrenceChange({
    this.times,
    this.title,
    this.color,
    this.payload,
    Set<CalendarResource>? resources,
  }) : resources = resources == null
           ? null
           : Set<CalendarResource>.unmodifiable(resources) {
    if (times == null &&
        title == null &&
        color == null &&
        payload == null &&
        resources == null) {
      throw ArgumentError.value(
        times,
        "times",
        "An occurrence's change holds a field",
      );
    }
    final own = times;
    if (own == null) {
      return;
    }
    final (:start, :end, :isAllDay) = own;
    for (final time in <DateTime>[start, end]) {
      if (time.isUtc && time is! TZDateTime) {
        throw ArgumentError.value(
          own,
          "times",
          "An occurrence's times are local or zoned times",
        );
      }
      if (time.second != 0 || time.millisecond != 0 || time.microsecond != 0) {
        throw ArgumentError.value(
          own,
          "times",
          "An occurrence's times are whole minutes",
        );
      }
    }
    if (!end.isAfter(start)) {
      throw ArgumentError.value(
        own,
        "times",
        "An occurrence ends after its start",
      );
    }
    if (isAllDay &&
        !(CalendarDates.isDayStart(start) && CalendarDates.isDayStart(end))) {
      throw ArgumentError.value(
        own,
        "times",
        "An all-day occurrence's times are the starts of their days",
      );
    }
  }

  /// The occurrence's own start, end and kind, null where it takes the
  /// series'.
  final ({DateTime start, DateTime end, bool isAllDay})? times;

  /// The occurrence's own title, null where it takes the series'.
  final String? title;

  /// The occurrence's own colour, null where it takes the series'.
  final Color? color;

  /// The occurrence's own payload, as a record so a null payload of a
  /// nullable [T] is a payload; null where it takes the series'.
  final ({T value})? payload;

  /// The occurrence's own resources, unmodifiable, null where it takes the
  /// series'.
  final Set<CalendarResource>? resources;

  @override
  bool operator ==(Object other) {
    if (other is! CalendarOccurrenceChange<T>) {
      return false;
    }
    final mine = times;
    final theirs = other.times;
    final sameTimes = mine == null || theirs == null
        ? mine == theirs
        : sameTime(mine.start, theirs.start) &&
              sameTime(mine.end, theirs.end) &&
              mine.isAllDay == theirs.isAllDay;
    final ownResources = resources;
    final otherResources = other.resources;
    return sameTimes &&
        other.title == title &&
        other.color == color &&
        other.payload == payload &&
        (ownResources == null || otherResources == null
            ? ownResources == otherResources
            : setEquals(ownResources, otherResources));
  }

  @override
  int get hashCode {
    final own = times;
    final ownResources = resources;
    return Object.hash(
      own?.start.microsecondsSinceEpoch,
      own?.end.microsecondsSinceEpoch,
      own?.isAllDay,
      title,
      color,
      payload,
      ownResources == null ? null : Object.hashAllUnordered(ownResources),
    );
  }

  @override
  String toString() {
    final own = times;
    return "CalendarOccurrenceChange(${<String>[if (own != null) "times: ${own.start} to ${own.end}"
          "${own.isAllDay ? ", all day" : ""}", if (title != null) "title: \"$title\"", if (color != null) "color: $color", if (payload != null) "payload: ${payload!.value}", if (resources != null) "resources: $resources"].join(", ")})";
  }
}
