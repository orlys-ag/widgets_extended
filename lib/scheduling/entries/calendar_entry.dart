/// One calendar entry, [CalendarEntry]: its id, its start and end, whether
/// it is all-day, its title, its colour, the host's payload, the resources
/// it is booked on and, for an occurrence of a series, its key; and the
/// range of time a create gesture picks, [CalendarCreateRange], whose times
/// an entry takes.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import 'calendar_occurrence.dart';
import 'calendar_resource.dart';

/// One entry of a calendar, carrying a payload of the host's type [T].
///
/// An entry runs from [start] to [end], an exclusive end, both on whole
/// minutes: local times, or `TZDateTime`s of the zone of a store given one.
/// It is all-day where [isAllDay], which it stores: its [start] and [end]
/// are then the starts of their days, the local midnights or the first
/// instants the zone's clock reads those dates, dates rather than instants,
/// so a day of 23 or 25 hours is one whole day. Every other entry is timed,
/// whatever its times. It is immutable, and two entries are equal when
/// every field is, the [resources] compared as sets, the payload compared
/// by its own `==` and times compared as instants where either carries a
/// zone.
///
/// An occurrence of a series, as a store answers it, carries its
/// [occurrenceKey]; every other entry carries none.
@immutable
final class CalendarEntry<T> {
  /// An entry from [start] to [end], all-day where [isAllDay].
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// rules a time breaks, in this order: [start] and then [end] is a local
  /// time or a `TZDateTime`, not a plain UTC time; [start] and then [end]
  /// has no second, millisecond or microsecond on its clock; [end] is after
  /// [start]; and for an all-day entry, [start] and then [end] is the start
  /// of its day on its clock ([CalendarDates.isDayStart]).
  ///
  /// The entry keeps a copy of [resources], which it cannot change, so a
  /// later change of the given set changes nothing of the entry.
  CalendarEntry({
    this.id,
    required this.start,
    required this.end,
    required this.title,
    required this.color,
    required this.payload,
    this.isAllDay = false,
    Set<CalendarResource> resources = const <CalendarResource>{},
    this.occurrenceKey,
  }) : resources = resources.isEmpty
           ? const <CalendarResource>{}
           : Set<CalendarResource>.unmodifiable(resources) {
    if (start.isUtc && start is! TZDateTime) {
      throw ArgumentError.value(
        start,
        "start",
        "An entry starts at a local or a zoned time",
      );
    }
    if (end.isUtc && end is! TZDateTime) {
      throw ArgumentError.value(
        end,
        "end",
        "An entry ends at a local or a zoned time",
      );
    }
    if (start.second != 0 || start.millisecond != 0 || start.microsecond != 0) {
      throw ArgumentError.value(
        start,
        "start",
        "An entry starts on a whole minute",
      );
    }
    if (end.second != 0 || end.millisecond != 0 || end.microsecond != 0) {
      throw ArgumentError.value(end, "end", "An entry ends on a whole minute");
    }
    if (!end.isAfter(start)) {
      throw ArgumentError.value(
        end,
        "end",
        "An entry ends after its start, $start",
      );
    }
    if (isAllDay && !CalendarDates.isDayStart(start)) {
      throw ArgumentError.value(
        start,
        "start",
        "An all-day entry starts at the start of its day on its clock",
      );
    }
    if (isAllDay && !CalendarDates.isDayStart(end)) {
      throw ArgumentError.value(
        end,
        "end",
        "An all-day entry ends at the start of its day on its clock",
      );
    }
  }

  /// The id naming this entry in a store, or null for a draft no store
  /// holds yet. Every entry a store answers has one.
  final String? id;

  /// When the entry starts, a local time or a `TZDateTime`.
  final DateTime start;

  /// When the entry ends, a local time or a `TZDateTime` after [start]; the
  /// entry holds the time up to it, not the minute it names.
  final DateTime end;

  /// The entry's name, which the default builders draw and Month's chips
  /// give a screen reader; a store orders entries of the same start and
  /// end by it.
  final String title;

  /// The entry's colour, which the default builders fill its box with a
  /// tint of and draw its edge in.
  final Color color;

  /// The host's value, compared by its own `==`.
  final T payload;

  /// Whether the entry is all-day, stored as constructed: its [start] and
  /// [end] are then the starts of their days on their clock, dates rather
  /// than instants, and its [end], exclusive, is the start of the day after
  /// its last day, so an entry over April 21 runs from
  /// `DateTime(2026, 4, 21)` to `DateTime(2026, 4, 22)`. False for a timed
  /// entry, whatever its times.
  final bool isAllDay;

  /// The resources the entry is booked on, in no set order: none for an
  /// entry no one is assigned to, as by default. Unmodifiable.
  final Set<CalendarResource> resources;

  /// The key of the occurrence of a series this entry is, its series' id
  /// and its original date, whose `CalendarOccurrenceKey.entryId` is the
  /// entry's [id]; null for an entry that is no occurrence, as by default.
  final CalendarOccurrenceKey? occurrenceKey;

  /// This entry with each field given replaced. A null argument keeps the
  /// field, so a nullable [T] payload cannot be cleared through it, nor an
  /// [occurrenceKey]. It constructs the copy, so it throws the
  /// constructor's [ArgumentError]s.
  CalendarEntry<T> copyWith({
    String? id,
    DateTime? start,
    DateTime? end,
    String? title,
    Color? color,
    T? payload,
    bool? isAllDay,
    Set<CalendarResource>? resources,
    CalendarOccurrenceKey? occurrenceKey,
  }) {
    return CalendarEntry<T>(
      id: id ?? this.id,
      start: start ?? this.start,
      end: end ?? this.end,
      title: title ?? this.title,
      color: color ?? this.color,
      payload: payload ?? this.payload,
      isAllDay: isAllDay ?? this.isAllDay,
      resources: resources ?? this.resources,
      occurrenceKey: occurrenceKey ?? this.occurrenceKey,
    );
  }

  /// This entry on the clock of [zone], or of the device where it is null,
  /// as a store on that clock holds it: a timed entry's times at their
  /// instants there, and an all-day entry at that clock's starts of the
  /// same dates. The entry itself where none of its times changes. Null
  /// where that clock cannot hold it, as [zonedEntryOf] refuses it with an
  /// [ArgumentError]: a time of [zone] whose offset is not a whole number
  /// of minutes, or an all-day date [zone]'s clock skips whole. On the
  /// device's clock an all-day entry is taken to the plain local midnights
  /// of its dates ([deviceEntryOf]).
  CalendarEntry<T>? onClockOf(Location? zone) {
    try {
      return zonedEntryOf(this, zone);
    } on ArgumentError {
      return null;
    }
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarEntry<T> &&
        other.id == id &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        other.isAllDay == isAllDay &&
        other.title == title &&
        other.color == color &&
        setEquals(other.resources, resources) &&
        other.occurrenceKey == occurrenceKey &&
        other.payload == payload;
  }

  /// The hash of the fields, [occurrenceKey] taking part only where it is
  /// given, so an entry that is no occurrence hashes as one without the
  /// field would.
  @override
  int get hashCode {
    final key = occurrenceKey;
    final int hash;
    if (resources.isEmpty) {
      hash = Object.hash(id, start, end, isAllDay, title, color, payload);
    } else {
      hash = Object.hash(
        id,
        start,
        end,
        isAllDay,
        title,
        color,
        payload,
        Object.hashAllUnordered(resources),
      );
    }
    return key == null ? hash : Object.hash(hash, key);
  }

  @override
  String toString() {
    final key = occurrenceKey;
    final booked =
        "${resources.isEmpty ? "" : ", booked on $resources"}"
        "${key == null ? "" : ", $key"}";
    if (isAllDay) {
      return "CalendarEntry(${id ?? "draft"}, "
          "${CalendarDates.isoDate(start)} to "
          "${CalendarDates.isoDate(end)}, all day, \"$title\", "
          "$payload$booked)";
    }
    return "CalendarEntry(${id ?? "draft"}, ${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} to "
        "${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}, "
        "\"$title\", $payload$booked)";
  }
}

/// The order a store answers entries in: by start, end, title and id, a
/// total order over entries with distinct ids. Where two entries tie on
/// start, end and title, one with no id, a create's draft, comes before one
/// with an id, and two with none compare equal. A host's own
/// `CalendarStore` sorts the entries it answers with it.
int compareCalendarEntries<T>(CalendarEntry<T> a, CalendarEntry<T> b) {
  final byStart = a.start.compareTo(b.start);
  if (byStart != 0) {
    return byStart;
  }
  final byEnd = a.end.compareTo(b.end);
  if (byEnd != 0) {
    return byEnd;
  }
  final byTitle = a.title.compareTo(b.title);
  if (byTitle != 0) {
    return byTitle;
  }
  final aId = a.id;
  final bId = b.id;
  if (aId == null) {
    return bId == null ? 0 : -1;
  }
  if (bId == null) {
    return 1;
  }
  return aId.compareTo(bId);
}

/// The time a create gesture picked: one continuous range from [start] to
/// [end], an exclusive end, both local times or `TZDateTime`s, all-day where
/// [isAllDay].
@immutable
final class CalendarCreateRange {
  /// The range from [start] to [end], all-day where [isAllDay], as the
  /// gesture that picked it tells it.
  ///
  /// Throws an [ArgumentError], in every build, naming the first of
  /// [CalendarEntry]'s rules its times break, in [CalendarEntry]'s order,
  /// so an entry of its times constructs: [start] and then [end] is a local
  /// time or a `TZDateTime`, not a plain UTC time; [start] and then [end]
  /// has no second, millisecond or microsecond on its clock; [end] is after
  /// [start]; and for an all-day range, [start] and then [end] is the start
  /// of its day on its clock ([CalendarDates.isDayStart]).
  CalendarCreateRange({
    required this.start,
    required this.end,
    this.isAllDay = false,
  }) {
    if (start.isUtc && start is! TZDateTime) {
      throw ArgumentError.value(
        start,
        "start",
        "A range starts at a local or a zoned time",
      );
    }
    if (end.isUtc && end is! TZDateTime) {
      throw ArgumentError.value(
        end,
        "end",
        "A range ends at a local or a zoned time",
      );
    }
    if (start.second != 0 || start.millisecond != 0 || start.microsecond != 0) {
      throw ArgumentError.value(
        start,
        "start",
        "A range starts on a whole minute",
      );
    }
    if (end.second != 0 || end.millisecond != 0 || end.microsecond != 0) {
      throw ArgumentError.value(end, "end", "A range ends on a whole minute");
    }
    if (!end.isAfter(start)) {
      throw ArgumentError.value(
        end,
        "end",
        "A range ends after its start, $start",
      );
    }
    if (isAllDay && !CalendarDates.isDayStart(start)) {
      throw ArgumentError.value(
        start,
        "start",
        "An all-day range starts at the start of its day on its clock",
      );
    }
    if (isAllDay && !CalendarDates.isDayStart(end)) {
      throw ArgumentError.value(
        end,
        "end",
        "An all-day range ends at the start of its day on its clock",
      );
    }
  }

  /// Where the range starts.
  final DateTime start;

  /// Where the range ends, after [start].
  final DateTime end;

  /// Whether the range is all-day, stored as constructed: true for a range
  /// a create across the all-day strip picks, whose [start] and [end] are
  /// day starts, and false for every other, a range of slots from a day
  /// start to a day start included.
  final bool isAllDay;

  @override
  bool operator ==(Object other) {
    return other is CalendarCreateRange &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        other.isAllDay == isAllDay;
  }

  @override
  int get hashCode {
    return Object.hash(start, end, isAllDay);
  }

  @override
  String toString() {
    return "CalendarCreateRange("
        "${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} "
        "to ${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}"
        "${isAllDay ? ", all day" : ""})";
  }
}

/// [entry] as a store given [zone] holds it: each time of a timed entry a
/// `TZDateTime` of [zone] at its instant, and an all-day entry at [zone]'s
/// day starts of the same dates. With no [zone], [deviceEntryOf]'s answer.
/// A time already in that form is kept, and an entry none of whose times
/// changes is answered itself.
///
/// Throws an [ArgumentError], naming `start` or `end` and the time, for a
/// time of [zone] whose offset is not a whole number of minutes, and for
/// an all-day date [zone]'s clock skips altogether.
CalendarEntry<T> zonedEntryOf<T>(CalendarEntry<T> entry, Location? zone) {
  if (zone == null) {
    return deviceEntryOf(entry);
  }
  final start = _zonedTimeIn(entry.start, "start", zone, entry.isAllDay);
  final end = _zonedTimeIn(entry.end, "end", zone, entry.isAllDay);
  if (identical(start, entry.start) && identical(end, entry.end)) {
    return entry;
  }
  return entry.copyWith(start: start, end: end);
}

/// [entry] in the form a data source takes: each time of a timed entry a
/// plain local time at its instant, and an all-day entry's times the plain
/// local midnights of the same dates. [entry] itself where neither time is
/// a `TZDateTime`.
CalendarEntry<T> deviceEntryOf<T>(CalendarEntry<T> entry) {
  if (entry.start is! TZDateTime && entry.end is! TZDateTime) {
    return entry;
  }
  if (entry.isAllDay) {
    return entry.copyWith(
      start: DateTime(entry.start.year, entry.start.month, entry.start.day),
      end: DateTime(entry.end.year, entry.end.month, entry.end.day),
    );
  }
  return entry.copyWith(
    start: DateTime.fromMillisecondsSinceEpoch(
      entry.start.millisecondsSinceEpoch,
    ),
    end: DateTime.fromMillisecondsSinceEpoch(entry.end.millisecondsSinceEpoch),
  );
}

/// [time], named [name], as [zonedEntryOf] holds it: of an all-day entry,
/// [zone]'s day start of its date, unless it is a `TZDateTime` of [zone],
/// which the entry's constructor took as such a day start; of a timed one,
/// `TZDateTime.from`'s in [zone] at its instant, unless it is already a
/// `TZDateTime` of [zone].
DateTime _zonedTimeIn(
  DateTime time,
  String name,
  Location zone,
  bool isAllDay,
) {
  final DateTime zoned;
  if (time is TZDateTime && time.location == zone) {
    zoned = time;
  } else if (isAllDay) {
    final number = CalendarDates.dayNumber(time);
    zoned = CalendarDates.dateOfDayNumber(number, zone: zone);
    // Where the clock skips the date whole, the day's start reads a later
    // one.
    if (CalendarDates.dayNumber(zoned) != number) {
      throw ArgumentError.value(
        time,
        name,
        "${zone.name}'s clock skips the date of this all-day time",
      );
    }
  } else {
    zoned = TZDateTime.from(time, zone);
  }
  if (zoned.timeZoneOffset.inMicroseconds % Duration.microsecondsPerMinute !=
      0) {
    throw ArgumentError.value(
      time,
      name,
      "${zone.name}'s offset at this time is not a whole number of minutes",
    );
  }
  return zoned;
}
