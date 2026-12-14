/// A series of entries repeating on a recurrence rule ([CalendarSeries]):
/// its first occurrence's wall times on its clock, its rule and ending, the
/// fields of its entries, its cancelled dates and the changes of single
/// occurrences, and its expansion into the entries of a range of civil
/// dates.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../dates/calendar_recurrence.dart';
import 'calendar_entry.dart';
import 'calendar_occurrence.dart';
import 'calendar_resource.dart';

/// The dates the series' expansions have taken, in a debug build: each
/// date a rule makes that an expansion or [CalendarSeries.occurrenceOn]
/// examines, whether or not it builds its entry. Tests read differences.
int debugOccurrenceBuildCount = 0;

/// Adds one to [debugOccurrenceBuildCount] in a debug build.
void noteOccurrenceBuild() {
  assert(() {
    debugOccurrenceBuildCount++;
    return true;
  }());
}

/// The first day on or after [day] that [rule] makes for a series first on
/// [first], null where it makes none.
///
/// Throws a [StateError] naming [rule] where it answers a day before the
/// one asked, which would keep an expansion from ending.
int? _ruleDayFrom(CalendarRecurrenceRule rule, int first, int day) {
  final asked = day < first ? first : day;
  final answer = rule.firstDayFrom(first, asked);
  if (answer != null && answer < asked) {
    throw StateError(
      "$rule answered the day numbered $answer to the day numbered $asked, "
      "a day before the one asked",
    );
  }
  return answer;
}

/// The refusal of a series first on the day numbered [firstDay], from
/// [startMinute] for [wallLengthMinutes] wall minutes, all-day where
/// [isAllDay], on [rule] until [ending]: an [ArgumentError] naming the
/// first of `startMinute`, `wallLengthMinutes`, `rule` and `ending` these
/// values break, as [CalendarSeries.wall] states them, and null where
/// they break none. Asks [rule] for the first day alone.
ArgumentError? seriesShapeRefusal({
  required int firstDay,
  required int startMinute,
  required int wallLengthMinutes,
  required bool isAllDay,
  required CalendarRecurrenceRule rule,
  required CalendarRecurrenceEnd ending,
}) {
  if (startMinute < 0 ||
      startMinute >= CalendarDates.minutesPerDay ||
      isAllDay && startMinute != 0) {
    return ArgumentError.value(
      startMinute,
      "startMinute",
      isAllDay
          ? "An all-day series starts at minute 0"
          : "A start minute is 0 to 1439",
    );
  }
  if (wallLengthMinutes < 1 ||
      isAllDay && wallLengthMinutes % CalendarDates.minutesPerDay != 0) {
    return ArgumentError.value(
      wallLengthMinutes,
      "wallLengthMinutes",
      isAllDay
          ? "An all-day series lasts whole days of 1440 minutes"
          : "A series lasts a minute or more",
    );
  }
  if (rule.firstDayFrom(firstDay, firstDay) != firstDay) {
    return ArgumentError.value(
      rule,
      "rule",
      "The rule does not make the series' first date, "
          "${CalendarDates.isoDate(CalendarDates.dateOfDayNumber(firstDay))}",
    );
  }
  final endDate = ending.date;
  if (endDate != null && CalendarDates.dayNumber(endDate) < firstDay) {
    return ArgumentError.value(
      ending,
      "ending",
      "A series ends on its first date or later",
    );
  }
  return null;
}

/// The last day number of a series first on [first] under [rule] and
/// [ending]: the ending's date, the [CalendarRecurrenceEnd.count]th date
/// the rule makes, or the last it makes where it makes fewer, and null for
/// none.
int? _lastDayOf(
  CalendarRecurrenceRule rule,
  int first,
  CalendarRecurrenceEnd ending,
) {
  final date = ending.date;
  if (date != null) {
    return CalendarDates.dayNumber(date);
  }
  final count = ending.count;
  if (count == null) {
    return null;
  }
  var last = first;
  for (var made = 1; made < count; made++) {
    final next = _ruleDayFrom(rule, first, last + 1);
    if (next == null) {
      break;
    }
    last = next;
  }
  return last;
}

/// The day number of the first day of an entry on its clock.
int _firstDayOfEntry(CalendarEntry<Object?> entry) {
  return CalendarDates.dayNumber(entry.start);
}

/// The day number of the last day an entry has a part in on its clock.
int _lastDayOfEntry(CalendarEntry<Object?> entry) {
  return CalendarDates.lastDayNumberOf(entry.start, entry.end);
}

/// Whether [entry] has a part in the days numbered [first] to [last] on its
/// clock.
bool _meetsDays(CalendarEntry<Object?> entry, int first, int last) {
  return _firstDayOfEntry(entry) <= last && _lastDayOfEntry(entry) >= first;
}

/// An occurrence with own times, on its series' clock: its original date,
/// its entry, and the first and last days that entry has a part in.
typedef _OwnTimed<T> = ({
  int day,
  CalendarEntry<T> entry,
  int firstDay,
  int lastDay,
});

/// A series of entries of the host's type [T] repeating on [rule] from its
/// first date until its [ending]: each occurrence an entry on one civil
/// date the rule makes, from [startMinute] for [wallLengthMinutes] wall
/// minutes on its clock, with [title], [color], [payload] and [resources],
/// except on its [cancelled] dates, which make none, and where a change of
/// that occurrence alone ([changes]) gives its own fields.
///
/// Its dates and wall minutes are on the clock of [zone], or the device's
/// where it names none. A start the clock skips moves later by the gap's
/// length, a start it repeats is its first pass, and an occurrence ends at
/// its placed start's wall minute plus [wallLengthMinutes], read the same
/// way, an end at a repeated stretch's end ending the first pass.
///
/// Each occurrence's entry carries its `CalendarEntry.occurrenceKey`, the
/// series' [id] and its original date, and the id that key forms
/// (`CalendarOccurrenceKey.entryId`); a series with no [id] makes no
/// entry.
///
/// A store compares an occurrence written to it with the occurrence it
/// shows field by field: the times as instants where either carries a
/// zone, with their kind; the title and the colour by `==`; the resources
/// as a set; and the payload by `identical`, then by its own `==`. So a
/// payload type without value equality records its payload as an
/// occurrence's own on every write that passes a new instance, and a throw
/// from the payload's `==` fails the write with what it threw.
///
/// Immutable; two series are equal where every field is.
@immutable
final class CalendarSeries<T> {
  /// The series whose first occurrence runs from [start] to [end], all-day
  /// where [isAllDay], read on [zone]'s clock, or on their own where [zone]
  /// is null: its first date, [startMinute] and [wallLengthMinutes] are the
  /// date, the minute of the day and the wall span of those times there,
  /// and an all-day series' the dates of [start] and [end].
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// its values break, in this order: `start` and `end` as a
  /// `CalendarEntry` would refuse them; `rule`, where it does not make the
  /// first date; `ending`, an ending on a date before the first;
  /// `cancelled`, a date the series does not make; `changes`, a date the
  /// series does not make, one also cancelled, or two changes on one date;
  /// and `id`, an empty one.
  factory CalendarSeries({
    String? id,
    required DateTime start,
    required DateTime end,
    bool isAllDay = false,
    required CalendarRecurrenceRule rule,
    CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
    Location? zone,
    required String title,
    required Color color,
    required T payload,
    Set<CalendarResource> resources = const <CalendarResource>{},
    Iterable<DateTime> cancelled = const <DateTime>[],
    Map<DateTime, CalendarOccurrenceChange<T>> changes =
        const <DateTime, Never>{},
  }) {
    // The entry's constructor states its time rules and throws them.
    CalendarEntry<T>(
      start: start,
      end: end,
      isAllDay: isAllDay,
      title: title,
      color: color,
      payload: payload,
    );
    final int firstDay;
    final int startMinute;
    final int wallLength;
    if (isAllDay) {
      firstDay = CalendarDates.dayNumber(start);
      startMinute = 0;
      wallLength =
          (CalendarDates.dayNumber(end) - firstDay) *
          CalendarDates.minutesPerDay;
    } else {
      final from = zone == null
          ? start
          : CalendarDates.inZone(start, zone: zone);
      final to = zone == null ? end : CalendarDates.inZone(end, zone: zone);
      final span = CalendarDates.wallSpanOf(from, to);
      firstDay = CalendarDates.dayNumber(from);
      startMinute = CalendarDates.minuteOfDay(from);
      wallLength = span.end - span.start;
    }
    return CalendarSeries<T>._checked(
      id: id,
      firstDay: firstDay,
      startMinute: startMinute,
      wallLengthMinutes: wallLength,
      isAllDay: isAllDay,
      rule: rule,
      ending: ending,
      lastDay: null,
      zone: zone,
      title: title,
      color: color,
      payload: payload,
      resources: resources,
      cancelled: cancelled,
      changes: changes,
    );
  }

  /// The series first on [firstDate]'s year, month and day, from
  /// [startMinute] for [wallLengthMinutes] wall minutes on [zone]'s clock,
  /// the device's where it is null; an all-day series from minute 0 for
  /// whole days of 1440 minutes.
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// its values break, in this order: `startMinute`, outside 0 to 1439, or
  /// other than 0 for an all-day series; `wallLengthMinutes`, under 1, or
  /// for an all-day series not a whole number of days; `rule`, where it
  /// does not make the first date; `ending`, an ending on a date before the
  /// first; `cancelled`, a date the series does not make; `changes`, a date
  /// the series does not make, one also cancelled, or two changes on one
  /// date; and `id`, an empty one.
  factory CalendarSeries.wall({
    String? id,
    required DateTime firstDate,
    int startMinute = 0,
    required int wallLengthMinutes,
    bool isAllDay = false,
    required CalendarRecurrenceRule rule,
    CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
    Location? zone,
    required String title,
    required Color color,
    required T payload,
    Set<CalendarResource> resources = const <CalendarResource>{},
    Iterable<DateTime> cancelled = const <DateTime>[],
    Map<DateTime, CalendarOccurrenceChange<T>> changes =
        const <DateTime, Never>{},
  }) {
    return CalendarSeries<T>._checked(
      id: id,
      firstDay: CalendarDates.dayNumber(firstDate),
      startMinute: startMinute,
      wallLengthMinutes: wallLengthMinutes,
      isAllDay: isAllDay,
      rule: rule,
      ending: ending,
      lastDay: null,
      zone: zone,
      title: title,
      color: color,
      payload: payload,
      resources: resources,
      cancelled: cancelled,
      changes: changes,
    );
  }

  /// The series of these values, checked, with the last day [lastDay]
  /// where it is given and walked from [rule], the first day and [ending]
  /// otherwise.
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// its values break, in this order: `startMinute`, `wallLengthMinutes`,
  /// `rule`, `ending`, `cancelled`, `changes` and `id`, as
  /// [CalendarSeries.wall] states them.
  factory CalendarSeries._checked({
    required String? id,
    required int firstDay,
    required int startMinute,
    required int wallLengthMinutes,
    required bool isAllDay,
    required CalendarRecurrenceRule rule,
    required CalendarRecurrenceEnd ending,
    required int? lastDay,
    required Location? zone,
    required String title,
    required Color color,
    required T payload,
    required Set<CalendarResource> resources,
    required Iterable<DateTime> cancelled,
    required Map<DateTime, CalendarOccurrenceChange<T>> changes,
  }) {
    final refusal = seriesShapeRefusal(
      firstDay: firstDay,
      startMinute: startMinute,
      wallLengthMinutes: wallLengthMinutes,
      isAllDay: isAllDay,
      rule: rule,
      ending: ending,
    );
    if (refusal != null) {
      throw refusal;
    }
    final last = lastDay ?? _lastDayOf(rule, firstDay, ending);
    bool makes(int day) {
      return day >= firstDay &&
          (last == null || day <= last) &&
          _ruleDayFrom(rule, firstDay, day) == day;
    }

    final cancelledDays = <int>{};
    for (final date in cancelled) {
      final day = CalendarDates.dayNumber(date);
      if (!makes(day)) {
        throw ArgumentError.value(
          cancelled,
          "cancelled",
          "The series makes no occurrence on ${CalendarDates.isoDate(date)}",
        );
      }
      cancelledDays.add(day);
    }
    final changesByDay = <int, CalendarOccurrenceChange<T>>{};
    for (final MapEntry(key: date, value: change) in changes.entries) {
      final day = CalendarDates.dayNumber(date);
      final problem = !makes(day)
          ? "The series makes no occurrence on"
          : cancelledDays.contains(day)
          ? "A cancelled occurrence has no change, on"
          : changesByDay.containsKey(day)
          ? "Two changes fall on"
          : null;
      if (problem != null) {
        throw ArgumentError.value(
          changes,
          "changes",
          "$problem ${CalendarDates.isoDate(date)}",
        );
      }
      changesByDay[day] = change;
    }
    if (id != null && id.isEmpty) {
      throw ArgumentError.value(id, "id", "A series id is not empty");
    }
    return CalendarSeries<T>._(
      id: id,
      firstDay: firstDay,
      startMinute: startMinute,
      wallLengthMinutes: wallLengthMinutes,
      isAllDay: isAllDay,
      rule: rule,
      ending: ending,
      lastDay: last,
      zone: zone,
      title: title,
      color: color,
      payload: payload,
      resources: resources.isEmpty
          ? const <CalendarResource>{}
          : Set<CalendarResource>.unmodifiable(resources),
      cancelledDays: Set<int>.unmodifiable(cancelledDays),
      changesByDay: Map<int, CalendarOccurrenceChange<T>>.unmodifiable(
        changesByDay,
      ),
    );
  }

  CalendarSeries._({
    required this.id,
    required int firstDay,
    required this.startMinute,
    required this.wallLengthMinutes,
    required this.isAllDay,
    required this.rule,
    required this.ending,
    required int? lastDay,
    required this.zone,
    required this.title,
    required this.color,
    required this.payload,
    required this.resources,
    required Set<int> cancelledDays,
    required Map<int, CalendarOccurrenceChange<T>> changesByDay,
  }) : _firstDay = firstDay,
       _lastDay = lastDay,
       _cancelledDays = cancelledDays,
       _changesByDay = changesByDay;

  /// The id naming this series in a store, or null for a draft no store
  /// holds yet; the series' occurrences' ids are formed from it.
  final String? id;

  /// The zone whose clock the series' dates and wall minutes are on; null
  /// for the device's clock.
  final Location? zone;

  /// The minute of its day an occurrence starts at, 0 to 1439, before a
  /// skip moves it; 0 for an all-day series.
  final int startMinute;

  /// The wall minutes an occurrence lasts from its placed start on the
  /// series' clock: the wall span of the first occurrence's times there,
  /// or whole days times 1440 for an all-day series.
  final int wallLengthMinutes;

  /// Whether each occurrence is all-day, covering whole civil days from its
  /// date.
  final bool isAllDay;

  /// The pattern of civil dates the series repeats on.
  final CalendarRecurrenceRule rule;

  /// How the series ends.
  final CalendarRecurrenceEnd ending;

  /// The title of each occurrence an own change does not give one.
  final String title;

  /// The colour of each occurrence an own change does not give one.
  final Color color;

  /// The payload of each occurrence an own change does not give one.
  final T payload;

  /// The resources each occurrence an own change does not give its own is
  /// booked on; unmodifiable.
  final Set<CalendarResource> resources;

  final int _firstDay;

  /// The day number of the series' last date: its ending's date, or the
  /// date its count reaches; null where it never ends.
  final int? _lastDay;

  final Set<int> _cancelledDays;

  final Map<int, CalendarOccurrenceChange<T>> _changesByDay;

  /// The first date, a plain local date.
  DateTime get firstDate {
    return CalendarDates.dateOfDayNumber(_firstDay);
  }

  /// The dates whose occurrences are cancelled, plain local dates;
  /// unmodifiable.
  Set<DateTime> get cancelled {
    return _cancelled;
  }

  late final Set<DateTime> _cancelled = Set<DateTime>.unmodifiable(<DateTime>[
    for (final day in _cancelledDays) CalendarDates.dateOfDayNumber(day),
  ]);

  /// The changes of single occurrences, by their original dates, plain
  /// local dates; unmodifiable.
  Map<DateTime, CalendarOccurrenceChange<T>> get changes {
    return _changes;
  }

  late final Map<DateTime, CalendarOccurrenceChange<T>> _changes =
      Map<DateTime, CalendarOccurrenceChange<T>>.unmodifiable(
        <DateTime, CalendarOccurrenceChange<T>>{
          for (final MapEntry(key: day, value: change) in _changesByDay.entries)
            CalendarDates.dateOfDayNumber(day): change,
        },
      );

  /// The occurrences with own times, sorted by their first days, then by
  /// their original dates; built once, on first read.
  late final List<_OwnTimed<T>> _ownTimed = _buildOwnTimed();

  /// The most days past its first that an occurrence of [_ownTimed] has a
  /// part in.
  late final int _ownTimedSpan = _ownTimed.fold<int>(0, (longest, own) {
    final span = own.lastDay - own.firstDay;
    return span > longest ? span : longest;
  });

  List<_OwnTimed<T>> _buildOwnTimed() {
    final id = this.id;
    if (id == null) {
      return const <Never>[];
    }
    final owns = <_OwnTimed<T>>[];
    for (final MapEntry(key: day, value: change) in _changesByDay.entries) {
      final times = change.times;
      if (times == null) {
        continue;
      }
      final key = occurrenceKeyOfDay(id, day);
      final CalendarEntry<T> entry;
      try {
        entry = zonedEntryOf(
          CalendarEntry<T>(
            id: key.entryId,
            start: times.start,
            end: times.end,
            isAllDay: times.isAllDay,
            title: change.title ?? title,
            color: change.color ?? color,
            payload: change.payload == null ? payload : change.payload!.value,
            resources: change.resources ?? resources,
            occurrenceKey: key,
          ),
          zone,
        );
      } on ArgumentError {
        // The series' clock cannot hold these times, such as an all-day
        // date it skips whole, so the occurrence is not answered.
        continue;
      }
      owns.add((
        day: day,
        entry: entry,
        firstDay: _firstDayOfEntry(entry),
        lastDay: _lastDayOfEntry(entry),
      ));
    }
    owns.sort((a, b) {
      final byDay = a.firstDay.compareTo(b.firstDay);
      return byDay != 0 ? byDay : a.day.compareTo(b.day);
    });
    return List<_OwnTimed<T>>.unmodifiable(owns);
  }

  /// The first day on or after [day] the series makes, within its ending;
  /// null where it makes none.
  int? _dayFrom(int day) {
    final answer = _ruleDayFrom(rule, _firstDay, day);
    final last = _lastDay;
    if (answer == null || last != null && answer > last) {
      return null;
    }
    return answer;
  }

  /// Whether the series makes the day numbered [day], cancelled or not.
  bool _makes(int day) {
    return day >= _firstDay && _dayFrom(day) == day;
  }

  /// How many days before [first] an occurrence may start and still have a
  /// part in the day numbered [first]: for a timed series, the days its
  /// start minute, its length and the minutes its clock's offset rises
  /// over them span, so a start a skip pushes past midnight is found; for
  /// an all-day series, its days less one.
  int _lookBack(int first) {
    if (isAllDay) {
      return wallLengthMinutes ~/ CalendarDates.minutesPerDay - 1;
    }
    final reach = startMinute + wallLengthMinutes;
    final before = first - reach ~/ CalendarDates.minutesPerDay - 1;
    final rise =
        offsetMillisAt(dayStartMillis(first, zone), zone) -
        offsetMillisAt(dayStartMillis(before, zone), zone);
    final riseMinutes = rise > 0 ? rise ~/ Duration.millisecondsPerMinute : 0;
    return (reach + riseMinutes) ~/ CalendarDates.minutesPerDay;
  }

  /// The occurrence of the day numbered [day], placed on the series' clock
  /// with [change]'s fields other than times; null where the clock skips
  /// an all-day date whole.
  CalendarEntry<T>? _placed(
    String id,
    int day,
    CalendarOccurrenceChange<T>? change,
  ) {
    final DateTime start;
    final DateTime end;
    if (isAllDay) {
      start = CalendarDates.dateOfDayNumber(day, zone: zone);
      // A date the clock skips whole has no day start of its own.
      if (CalendarDates.dayNumber(start) != day) {
        return null;
      }
      end = CalendarDates.dateOfDayNumber(
        day + wallLengthMinutes ~/ CalendarDates.minutesPerDay,
        zone: zone,
      );
    } else {
      start = placedStartAtWallMinute(
        day * CalendarDates.minutesPerDay + startMinute,
        zone,
      );
      end = placedEndAtWallMinute(
        CalendarDates.wallMinuteOf(start) + wallLengthMinutes,
        zone,
      );
    }
    final key = occurrenceKeyOfDay(id, day);
    return CalendarEntry<T>(
      id: key.entryId,
      start: start,
      end: end,
      isAllDay: isAllDay,
      title: change?.title ?? title,
      color: change?.color ?? color,
      payload: change?.payload == null ? payload : change!.payload!.value,
      resources: change?.resources ?? resources,
      occurrenceKey: key,
    );
  }

  /// The occurrences with a part in the days numbered [first] to [last] of
  /// the series' clock, sorted by start, then by original date.
  List<CalendarEntry<T>> _between(int first, int last) {
    final id = this.id;
    if (id == null || last < first) {
      return <CalendarEntry<T>>[];
    }
    final found = <({int day, CalendarEntry<T> entry})>[];
    var day = _dayFrom(math.max(_firstDay, first - _lookBack(first)));
    while (day != null && day <= last) {
      noteOccurrenceBuild();
      final change = _changesByDay[day];
      if (!_cancelledDays.contains(day) && change?.times == null) {
        final entry = _placed(id, day, change);
        if (entry != null && _meetsDays(entry, first, last)) {
          found.add((day: day, entry: entry));
        }
      }
      day = _dayFrom(day + 1);
    }
    final owns = _ownTimed;
    if (owns.isNotEmpty) {
      // The first own occurrence whose first day is no earlier than the
      // longest own span before [first].
      final from = first - _ownTimedSpan;
      var low = 0;
      var high = owns.length;
      while (low < high) {
        final middle = (low + high) >> 1;
        if (owns[middle].firstDay < from) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      for (var index = low; index < owns.length; index++) {
        final own = owns[index];
        if (own.firstDay > last) {
          break;
        }
        if (own.lastDay >= first) {
          found.add((day: own.day, entry: own.entry));
        }
      }
    }
    found.sort((a, b) {
      final byStart = a.entry.start.microsecondsSinceEpoch.compareTo(
        b.entry.start.microsecondsSinceEpoch,
      );
      return byStart != 0 ? byStart : a.day.compareTo(b.day);
    });
    return <CalendarEntry<T>>[for (final item in found) item.entry];
  }

  /// The series' occurrences with a part in the civil dates from [first]'s
  /// to [last]'s, read by their years, months and days on the series'
  /// clock, its zone's or the device's: entries on that clock, sorted by
  /// start, then by original date, each carrying its key and its id; none
  /// for a series with no [id].
  ///
  /// It costs the dates the rule makes in the range and a look-back of the
  /// days an occurrence spans, not every date since the first, and the own
  /// times of occurrences moved near the range.
  List<CalendarEntry<T>> occurrencesBetween(DateTime first, DateTime last) {
    return _between(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
    );
  }

  /// The occurrence whose original date is [date]'s year, month and day,
  /// an entry on the series' clock carrying its key and its id; null where
  /// the series makes no date there, where it is cancelled, where the
  /// series' clock skips an all-day date whole, and for a series with no
  /// [id].
  CalendarEntry<T>? occurrenceOn(DateTime date) {
    final id = this.id;
    final day = CalendarDates.dayNumber(date);
    if (id == null || !_makes(day)) {
      return null;
    }
    noteOccurrenceBuild();
    if (_cancelledDays.contains(day)) {
      return null;
    }
    final change = _changesByDay[day];
    if (change?.times != null) {
      for (final own in _ownTimed) {
        if (own.day == day) {
          return own.entry;
        }
      }
      return null;
    }
    return _placed(id, day, change);
  }

  /// How many dates the series makes before [date]'s year, month and day,
  /// from its first date and within its ending: each date its rule makes,
  /// cancelled and moved occurrences counting at their original dates.
  ///
  /// It answers through the rule's [CalendarRecurrenceRule.countBefore], so
  /// it costs what that count costs, and past the last date of an ending
  /// after a count it asks the rule nothing past that date. A throw of the
  /// rule's count goes through.
  int countBefore(DateTime date) {
    final day = CalendarDates.dayNumber(date);
    final last = _lastDay;
    if (last == null || day <= last) {
      return rule.countBefore(_firstDay, day);
    }
    if (ending.count != null) {
      // The count's last date is one the rule makes.
      return rule.countBefore(_firstDay, last) + 1;
    }
    return rule.countBefore(_firstDay, last + 1);
  }

  /// This series with each field given replaced; a null argument keeps the
  /// field, so [zone] and a nullable [T] payload cannot be cleared through
  /// it. It keeps the walked last day where it keeps [rule], [firstDate]
  /// and [ending], and walks it anew otherwise.
  ///
  /// Throws the [ArgumentError]s [CalendarSeries.wall] states, in every
  /// build, for the values of the copy.
  CalendarSeries<T> copyWith({
    String? id,
    DateTime? firstDate,
    int? startMinute,
    int? wallLengthMinutes,
    bool? isAllDay,
    CalendarRecurrenceRule? rule,
    CalendarRecurrenceEnd? ending,
    Location? zone,
    String? title,
    Color? color,
    T? payload,
    Set<CalendarResource>? resources,
    Iterable<DateTime>? cancelled,
    Map<DateTime, CalendarOccurrenceChange<T>>? changes,
  }) {
    final firstDay = firstDate == null
        ? _firstDay
        : CalendarDates.dayNumber(firstDate);
    final keepsLast =
        firstDay == _firstDay &&
        (rule == null || rule == this.rule) &&
        (ending == null || ending == this.ending);
    return CalendarSeries<T>._checked(
      id: id ?? this.id,
      firstDay: firstDay,
      startMinute: startMinute ?? this.startMinute,
      wallLengthMinutes: wallLengthMinutes ?? this.wallLengthMinutes,
      isAllDay: isAllDay ?? this.isAllDay,
      rule: rule ?? this.rule,
      ending: ending ?? this.ending,
      lastDay: keepsLast ? _lastDay : null,
      zone: zone ?? this.zone,
      title: title ?? this.title,
      color: color ?? this.color,
      payload: payload ?? this.payload,
      resources: resources ?? this.resources,
      cancelled: cancelled ?? this.cancelled,
      changes: changes ?? this.changes,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarSeries<T> &&
        other.id == id &&
        other.zone == zone &&
        other._firstDay == _firstDay &&
        other.startMinute == startMinute &&
        other.wallLengthMinutes == wallLengthMinutes &&
        other.isAllDay == isAllDay &&
        other.rule == rule &&
        other.ending == ending &&
        other.title == title &&
        other.color == color &&
        setEquals(other.resources, resources) &&
        setEquals(other._cancelledDays, _cancelledDays) &&
        mapEquals(other._changesByDay, _changesByDay) &&
        (identical(other.payload, payload) || other.payload == payload);
  }

  @override
  int get hashCode {
    return Object.hash(
      id,
      zone,
      _firstDay,
      startMinute,
      wallLengthMinutes,
      isAllDay,
      rule,
      ending,
      title,
      color,
      payload,
      Object.hashAllUnordered(resources),
      Object.hashAllUnordered(_cancelledDays),
      Object.hashAllUnordered(<int>[
        for (final MapEntry(key: day, value: change) in _changesByDay.entries)
          Object.hash(day, change),
      ]),
    );
  }

  @override
  String toString() {
    final first = CalendarDates.isoDate(firstDate);
    final days = wallLengthMinutes ~/ CalendarDates.minutesPerDay;
    final times = isAllDay
        ? "$first, all day for $days days"
        : "$first ${CalendarDates.isoTime(startMinute)} for "
              "$wallLengthMinutes minutes";
    final cancelledText = _cancelledDays.isEmpty
        ? ""
        : ", ${_cancelledDays.length} cancelled";
    final changedText = _changesByDay.isEmpty
        ? ""
        : ", ${_changesByDay.length} changed";
    return "CalendarSeries(${id ?? "draft"}, $times, $rule, $ending"
        "${zone == null ? "" : ", ${zone!.name}"}, \"$title\", $payload"
        "${resources.isEmpty ? "" : ", booked on $resources"}"
        "$cancelledText$changedText)";
  }
}

/// The day number of [series]' first date, on its clock.
int seriesFirstDay(CalendarSeries<Object?> series) {
  return series._firstDay;
}

/// The day number of [series]' last date, on its clock: its ending's date,
/// or its count's last date, which cancellations and moves play no part
/// in; null where it never ends.
int? seriesEndDay(CalendarSeries<Object?> series) {
  return series._lastDay;
}

/// Whether [series] makes the day numbered [day] of its clock, cancelled
/// or not.
bool seriesMakesDay(CalendarSeries<Object?> series, int day) {
  return series._makes(day);
}

/// The first day number on or after [day] that [series] makes, cancelled
/// or not, within its ending; null where it makes none.
int? seriesDayFrom(CalendarSeries<Object?> series, int day) {
  return series._dayFrom(day);
}

/// The day numbers of [series]' cancelled dates; unmodifiable.
Set<int> seriesCancelledDays(CalendarSeries<Object?> series) {
  return series._cancelledDays;
}

/// [series]' changes of single occurrences, by the day numbers of their
/// original dates; unmodifiable.
Map<int, CalendarOccurrenceChange<T>> seriesChangesByDay<T>(
  CalendarSeries<T> series,
) {
  return series._changesByDay;
}

/// [series]' occurrences with a part in the days numbered [first] to
/// [last] of [zone]'s clock, the device's where it is null, each taken
/// there by [zonedEntryOf], in the order of their starts, then of their
/// original dates. Where [series]' clock is another, it expands the
/// series' dates from two before [first] to two after [last], which hold
/// every occurrence with a part in those days whatever the two clocks'
/// offsets, and leaves out an occurrence [zone]'s clock cannot hold, such
/// as an all-day date it skips whole.
List<CalendarEntry<T>> occurrencesOverDays<T>(
  CalendarSeries<T> series,
  int first,
  int last,
  Location? zone,
) {
  if (series.zone == zone) {
    return series._between(first, last);
  }
  final taken = <CalendarEntry<T>>[];
  for (final entry in series._between(first - 2, last + 2)) {
    final held = entry.onClockOf(zone);
    if (held != null && _meetsDays(held, first, last)) {
      taken.add(held);
    }
  }
  return taken;
}

/// The fields in which [a] and [b] differ, compared as a store compares an
/// occurrence written with the one it shows: the times by `sameTime`, as
/// instants where either is a `TZDateTime`, with their kind; the title and
/// the colour by `==`; the resources as a set; and the payload by
/// `identical`, then by its own `==`, whose throw it throws.
({bool times, bool title, bool color, bool payload, bool resources})
occurrenceFieldsDiffering<T>(CalendarEntry<T> a, CalendarEntry<T> b) {
  return (
    times: occurrenceTimesDiffer(a, b),
    title: a.title != b.title,
    color: a.color != b.color,
    payload: !identical(a.payload, b.payload) && a.payload != b.payload,
    resources: !setEquals(a.resources, b.resources),
  );
}

/// Whether the times of [a] and [b] differ as a store compares an
/// occurrence written with the one it shows ([occurrenceFieldsDiffering]):
/// their starts or their ends by `sameTime`, as instants where either is a
/// `TZDateTime`, or their kinds.
bool occurrenceTimesDiffer<T>(CalendarEntry<T> a, CalendarEntry<T> b) {
  return !sameTime(a.start, b.start) ||
      !sameTime(a.end, b.end) ||
      a.isAllDay != b.isAllDay;
}
