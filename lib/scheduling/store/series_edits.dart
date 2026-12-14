/// What a write of a series' occurrences changes, computed before a store
/// applies it: the series it stores, changes or removes ([SeriesEditPart])
/// and the edit as a whole ([SeriesEdit]); the occurrences a part writes
/// ([SeriesPartWriting]); the history lock's boundary ([lockBoundaryOf]);
/// the write of one occurrence, as the existing writes make it
/// ([editOfOccurrence]); and the scoped edits and deletes
/// ([editOfOccurrences], [deleteOfOccurrences]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../dates/calendar_recurrence.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_series.dart';
import '../policy/edit_policy.dart';
import '../policy/edit_rules.dart';
import 'calendar_series_write.dart';

/// A series a write changes: [before] as the store holds it, null for one
/// the write adds, and [after] as the write stores it, null for one it
/// removes; [origin], the held series its occurrences come from, [before]
/// itself or the series a split cut it from; [delta], the days its dates
/// moved from [origin]'s; and [firstWritten], its first original date the
/// write changes, a plain local date of its clock, null where it changes
/// none.
typedef SeriesEditPart<T> = ({
  CalendarSeries<T>? before,
  CalendarSeries<T>? after,
  CalendarSeries<T>? origin,
  int delta,
  DateTime? firstWritten,
});

/// A write of a series' occurrences as a store applies it: the series it
/// changes, the plain entries it detaches from them, and the one original
/// date it changes where it writes one occurrence alone.
@immutable
final class SeriesEdit<T> {
  /// The edit of [parts], in date order, detaching [detached], with
  /// [onlyDate] the one original date a write of one occurrence changes,
  /// null where it changes its series whole.
  const SeriesEdit({
    required this.parts,
    this.detached = const <Never>[],
    this.onlyDate,
  });

  /// The series the write changes, in the order of their first dates.
  final List<SeriesEditPart<T>> parts;

  /// The entries the write detaches from a series that no longer makes
  /// their dates, each under its own `entry-<n>` id on the store's clock.
  final List<CalendarEntry<T>> detached;

  /// The original date of the one occurrence the write changes, a plain
  /// local date of its series' clock; null where it changes its series
  /// whole, so a store files every occurrence of the series again.
  final DateTime? onlyDate;
}

/// A live occurrence a series write names, as a store holds it: its held
/// [series], its [key] and the entry the store [shown] it as, on the
/// store's clock.
typedef SeriesOccurrence<T> = ({
  CalendarSeries<T> series,
  CalendarOccurrenceKey key,
  CalendarEntry<T> shown,
});

/// The times a scoped write gives a series: its start minute, wall length
/// and kind on the series' clock, and [delta], the days it moves the
/// series' dates by.
typedef SeriesMove = ({
  int startMinute,
  int wallLengthMinutes,
  bool isAllDay,
  int delta,
});

/// Whether [rules]' current time is on the clock of [zone], the device's
/// where it is null: a `TZDateTime` of [zone], or a plain local time where
/// it is null. Throws the [ArgumentError] of [zoneOf] for a plain UTC
/// time.
bool seriesRulesOnClock<T>(CalendarSeriesRules<T> rules, Location? zone) {
  return zoneOf(rules.now.time) == zone;
}

/// The write of [series]' occurrence on [date]'s year, month and day, which
/// the store shows as [shown], null where it is cancelled, and which the
/// write takes to [written], null to cancel it.
///
/// A cancel drops the occurrence's own change. Otherwise each field in
/// which [written] differs from [shown], compared by
/// [occurrenceFieldsDiffering], or every field where [shown] is null,
/// replaces the occurrence's own one, and each own field equal to the
/// series' value for that date is dropped, an empty change with it; a
/// cancelled occurrence written is restored.
///
/// Throws what the payload's `==` throws, and the [ArgumentError]s of
/// [CalendarSeries.copyWith], before anything is built.
SeriesEdit<T> editOfOccurrence<T>({
  required CalendarSeries<T> series,
  required DateTime date,
  CalendarEntry<T>? shown,
  CalendarEntry<T>? written,
}) {
  final day = CalendarDates.dayNumber(date);
  final changes = Map<int, CalendarOccurrenceChange<T>>.of(
    seriesChangesByDay(series),
  );
  final cancelled = Set<int>.of(seriesCancelledDays(series));
  final own = changes.remove(day);
  cancelled.remove(day);
  final differing = written == null || shown == null
      ? null
      : occurrenceFieldsDiffering(written, shown);
  if (written == null) {
    cancelled.add(day);
  } else {
    final change = _changeOf(
      series: series,
      own: own,
      differing: differing,
      written: written,
      pattern: series
          .copyWith(changes: _byDate(changes), cancelled: _datesOf(cancelled))
          .occurrenceOn(date),
    );
    if (change != null) {
      changes[day] = change;
    }
  }
  final after = series.copyWith(
    changes: _byDate(changes),
    cancelled: _datesOf(cancelled),
  );
  // The write stores the occurrence only where it is written, and a
  // cancel stores none; every other date keeps its occurrence.
  final writes = written != null && (differing == null || _differs(differing));
  return SeriesEdit<T>(
    parts: <SeriesEditPart<T>>[
      (
        before: series,
        after: after,
        origin: series,
        delta: 0,
        firstWritten: writes ? CalendarDates.dateOfDayNumber(day) : null,
      ),
    ],
    onlyDate: CalendarDates.dateOfDayNumber(day),
  );
}

/// The own change of an occurrence of [series] that [written] leaves: its
/// [own] change with each field [differing] marks taken from [written],
/// every field where [differing] is null, less each field equal to
/// [pattern], the series' occurrence there with no own change, or to the
/// series' value; null where none is left.
CalendarOccurrenceChange<T>? _changeOf<T>({
  required CalendarSeries<T> series,
  required CalendarOccurrenceChange<T>? own,
  required ({bool times, bool title, bool color, bool payload, bool resources})?
  differing,
  required CalendarEntry<T> written,
  required CalendarEntry<T>? pattern,
}) {
  var times = differing?.times ?? true
      ? (start: written.start, end: written.end, isAllDay: written.isAllDay)
      : own?.times;
  var title = differing?.title ?? true ? written.title : own?.title;
  var color = differing?.color ?? true ? written.color : own?.color;
  var payload = differing?.payload ?? true
      ? (value: written.payload)
      : own?.payload;
  var resources = differing?.resources ?? true
      ? written.resources
      : own?.resources;
  if (times != null &&
      pattern != null &&
      sameTime(times.start, pattern.start) &&
      sameTime(times.end, pattern.end) &&
      times.isAllDay == pattern.isAllDay) {
    times = null;
  }
  if (title == series.title) {
    title = null;
  }
  if (color == series.color) {
    color = null;
  }
  if (payload != null &&
      (identical(payload.value, series.payload) ||
          payload.value == series.payload)) {
    payload = null;
  }
  if (resources != null && setEquals(resources, series.resources)) {
    resources = null;
  }
  if (times == null &&
      title == null &&
      color == null &&
      payload == null &&
      resources == null) {
    return null;
  }
  return CalendarOccurrenceChange<T>(
    times: times,
    title: title,
    color: color,
    payload: payload,
    resources: resources,
  );
}

/// Whether any field of [differing] differs.
bool _differs(
  ({bool times, bool title, bool color, bool payload, bool resources})
  differing,
) {
  return differing.times ||
      differing.title ||
      differing.color ||
      differing.payload ||
      differing.resources;
}

/// [changes] keyed by the plain local dates of their day numbers.
Map<DateTime, CalendarOccurrenceChange<T>> _byDate<T>(
  Map<int, CalendarOccurrenceChange<T>> changes,
) {
  return <DateTime, CalendarOccurrenceChange<T>>{
    for (final MapEntry(key: day, value: change) in changes.entries)
      CalendarDates.dateOfDayNumber(day): change,
  };
}

/// The plain local dates of [days].
List<DateTime> _datesOf(Iterable<int> days) {
  return <DateTime>[for (final day in days) CalendarDates.dateOfDayNumber(day)];
}

/// The occurrences a part of a series edit writes: each live occurrence of
/// its stored series ([SeriesEditPart.after]) where the occurrence of its
/// origin on the original date less its delta is absent, or differs from
/// it in a field ([occurrenceFieldsDiffering]); every live occurrence where
/// it has no origin.
///
/// The part's pattern, its occurrences on the dates no own change or
/// cancellation of either series names, is compared once: where its
/// delta, its rule or a field of the series differs from its origin's,
/// every occurrence of the pattern is written, a rule changed included, as
/// its pattern is new; where none does, a date of the pattern is written
/// only where it lies outside the origin's dates, which a rule kept makes
/// alike from any date it makes. So each search walks the own dates and at
/// most one date of the pattern past them, and ends on a series that never
/// does.
final class SeriesPartWriting<T> {
  /// The writing of [part].
  SeriesPartWriting(this.part)
    : _patternChanged = _patternDiffers(part),
      _ownDays = _ownDaysOf(part);

  /// The part whose writing this is.
  final SeriesEditPart<T> part;

  /// Whether the part's pattern differs from its origin's, or it has none.
  final bool _patternChanged;

  /// The day numbers, on the stored series' clock, of the own changes and
  /// cancellations of the stored series and of its origin moved by the
  /// delta, sorted.
  final List<int> _ownDays;

  /// Whether the part's pattern differs from its origin's: always where it
  /// has no origin.
  bool get patternChanged {
    return _patternChanged;
  }

  static bool _patternDiffers<T>(SeriesEditPart<T> part) {
    final after = part.after;
    final origin = part.origin;
    if (after == null || origin == null) {
      return true;
    }
    return part.delta != 0 ||
        after.rule != origin.rule ||
        after.zone != origin.zone ||
        after.startMinute != origin.startMinute ||
        after.wallLengthMinutes != origin.wallLengthMinutes ||
        after.isAllDay != origin.isAllDay ||
        after.title != origin.title ||
        after.color != origin.color ||
        !setEquals(after.resources, origin.resources) ||
        !(identical(after.payload, origin.payload) ||
            after.payload == origin.payload);
  }

  static List<int> _ownDaysOf<T>(SeriesEditPart<T> part) {
    final days = <int>{};
    final after = part.after;
    if (after != null) {
      days
        ..addAll(seriesChangesByDay(after).keys)
        ..addAll(seriesCancelledDays(after));
    }
    final origin = part.origin;
    if (origin != null) {
      for (final day in seriesChangesByDay(origin).keys) {
        days.add(day + part.delta);
      }
      for (final day in seriesCancelledDays(origin)) {
        days.add(day + part.delta);
      }
    }
    return List<int>.unmodifiable(days.toList()..sort());
  }

  /// The own dates of the part, as [_ownDays] holds them; unmodifiable.
  List<int> get ownDays {
    return _ownDays;
  }

  /// The live occurrence of the stored series on the day numbered [day],
  /// on its clock; null where it makes none there or cancels it.
  CalendarEntry<T>? occurrenceOn(int day) {
    final after = part.after;
    if (after == null || !seriesMakesDay(after, day)) {
      return null;
    }
    return after.occurrenceOn(CalendarDates.dateOfDayNumber(day));
  }

  /// The live occurrence of the origin that the occurrence on the day
  /// numbered [day] of the stored series replaces, on the origin's clock;
  /// null where there is none.
  CalendarEntry<T>? originOccurrenceOn(int day) {
    final origin = part.origin;
    final originDay = day - part.delta;
    if (origin == null || !seriesMakesDay(origin, originDay)) {
      return null;
    }
    return origin.occurrenceOn(CalendarDates.dateOfDayNumber(originDay));
  }

  /// Whether the part writes the occurrence on the day numbered [day] of
  /// its stored series: it is live, and its origin's is absent or differs
  /// from it. Throws what the payload's `==` throws.
  bool writes(int day) {
    final occurrence = occurrenceOn(day);
    if (occurrence == null) {
      return false;
    }
    final replaced = originOccurrenceOn(day);
    if (replaced == null) {
      return true;
    }
    if (_ownIndex(day) < 0) {
      return _patternChanged;
    }
    return _differs(occurrenceFieldsDiffering(occurrence, replaced));
  }

  /// The index of [day] in [_ownDays], or -1 where it holds none.
  int _ownIndex(int day) {
    final index = _lowerBound(_ownDays, day);
    return index < _ownDays.length && _ownDays[index] == day ? index : -1;
  }

  /// The first day number on or after [day] whose occurrence the part
  /// writes ([writes]), on its stored series' clock; null where it writes
  /// none from there.
  int? writtenDayFrom(int day) {
    final after = part.after;
    if (after == null) {
      return null;
    }
    if (_patternChanged) {
      // Every live date of the pattern is written, so the walk passes
      // only own dates and cancellations before it finds one.
      var at = seriesDayFrom(after, day);
      while (at != null) {
        if (writes(at)) {
          return at;
        }
        at = seriesDayFrom(after, at + 1);
      }
      return null;
    }
    // The pattern is the origin's: only an own date, or a date outside the
    // origin's first and last, may be written.
    final origin = part.origin!;
    final originFirst = seriesFirstDay(origin);
    final originLast = seriesEndDay(origin);
    var from = day;
    while (true) {
      final ownIndex = _lowerBound(_ownDays, from);
      final own = ownIndex < _ownDays.length ? _ownDays[ownIndex] : null;
      int? outside;
      final next = seriesDayFrom(after, from);
      if (next != null &&
          (next < originFirst || originLast != null && next > originLast)) {
        outside = next;
      } else if (originLast != null) {
        outside = seriesDayFrom(after, math.max(from, originLast + 1));
      }
      final candidate = own == null
          ? outside
          : outside == null
          ? own
          : math.min(own, outside);
      if (candidate == null) {
        return null;
      }
      if (writes(candidate)) {
        return candidate;
      }
      from = candidate + 1;
    }
  }
}

/// The part of a series edit that takes [before] to [after], from
/// [origin] with its dates moved by [delta], with its first written date
/// ([SeriesPartWriting.writtenDayFrom]).
SeriesEditPart<T> seriesEditPartOf<T>({
  required CalendarSeries<T>? before,
  required CalendarSeries<T>? after,
  required CalendarSeries<T>? origin,
  required int delta,
}) {
  final SeriesEditPart<T> part = (
    before: before,
    after: after,
    origin: origin,
    delta: delta,
    firstWritten: null,
  );
  final first = after == null
      ? null
      : SeriesPartWriting<T>(part).writtenDayFrom(seriesFirstDay(after));
  return (
    before: before,
    after: after,
    origin: origin,
    delta: delta,
    firstWritten: first == null ? null : CalendarDates.dateOfDayNumber(first),
  );
}

/// The history lock's boundary under [rules] at [now], on [now]'s clock:
/// null where the policy's earliest start of yesterday opens that day;
/// otherwise today's earliest start, or tomorrow's day start where today
/// closes, read as the schedule check reads the first open day
/// (`CalendarScheduleCheck.firstStartDay`). Asks at most those two
/// earliest starts.
DateTime? lockBoundaryOf<T>(CalendarEditRules<T> rules, CalendarNow now) {
  final today = CalendarDates.dayNumber(now.today);
  final yesterday = rules.earliestStartOn(
    CalendarDates.dateOfDayNumber(today - 1),
    now,
  );
  if (!yesterday.closesDay) {
    return null;
  }
  final opening = rules.earliestStartOn(
    CalendarDates.dateOfDayNumber(today),
    now,
  );
  if (opening.closesDay) {
    return CalendarDates.dateOfDayNumber(today + 1, zone: zoneOf(now.time));
  }
  final earliest = opening.earliest!;
  return earliest.isAfter(opening.day) ? earliest : opening.day;
}

/// The first day number of [series]' clock whose occurrence, as its
/// pattern places it with no own change, starts at [boundary] or after it,
/// found by its rule from [boundary]'s date less two; null where the series
/// makes no such date.
int? lockStartDayOf<T>(CalendarSeries<T> series, DateTime boundary) {
  final pattern = series.copyWith(
    cancelled: const <DateTime>[],
    changes: <DateTime, CalendarOccurrenceChange<T>>{},
  );
  final from =
      CalendarDates.dayNumber(
        CalendarDates.inZone(boundary, zone: series.zone),
      ) -
      2;
  var day = seriesDayFrom(series, from);
  while (day != null) {
    final occurrence = pattern.occurrenceOn(CalendarDates.dateOfDayNumber(day));
    if (occurrence != null && !occurrence.start.isBefore(boundary)) {
      return day;
    }
    day = seriesDayFrom(series, day + 1);
  }
  return null;
}

/// The times a scoped write of [entry], on the store's clock, gives
/// [series] from its occurrence on the day numbered [date]: where
/// [timesDiffer] is false, the series' own start minute, wall length and
/// kind with a delta of 0; otherwise [entry]'s on the series' clock, an
/// all-day entry's dates read on its own clock, with the days from [date]
/// to its start's date there.
SeriesMove seriesMoveOf<T>(
  CalendarSeries<T> series,
  CalendarEntry<T> entry,
  int date, {
  required bool timesDiffer,
}) {
  if (!timesDiffer) {
    return (
      startMinute: series.startMinute,
      wallLengthMinutes: series.wallLengthMinutes,
      isAllDay: series.isAllDay,
      delta: 0,
    );
  }
  if (entry.isAllDay) {
    final first = CalendarDates.dayNumber(entry.start);
    return (
      startMinute: 0,
      wallLengthMinutes:
          (CalendarDates.dayNumber(entry.end) - first) *
          CalendarDates.minutesPerDay,
      isAllDay: true,
      delta: first - date,
    );
  }
  final from = CalendarDates.inZone(entry.start, zone: series.zone);
  final to = CalendarDates.inZone(entry.end, zone: series.zone);
  final span = CalendarDates.wallSpanOf(from, to);
  return (
    startMinute: CalendarDates.minuteOfDay(from),
    wallLengthMinutes: span.end - span.start,
    isAllDay: false,
    delta: CalendarDates.dayNumber(from) - date,
  );
}

/// The rule and the ending a scoped write gives [series] where its dates
/// move by [delta]: [rule] where given, else the series' rule, moved by
/// [delta] where it is not 0 ([CalendarRecurrenceRule.shiftedBy]), null
/// where it cannot move; and [ending] where given, else the series'
/// ending, an ending on a date moved by [delta] where its rule moves.
({CalendarRecurrenceRule? rule, CalendarRecurrenceEnd ending})
scopedRuleOf<T>(
  CalendarSeries<T> series, {
  required CalendarRecurrenceRule? rule,
  required CalendarRecurrenceEnd? ending,
  required int delta,
}) {
  if (rule != null || delta == 0) {
    return (rule: rule ?? series.rule, ending: ending ?? series.ending);
  }
  final moved = series.rule.shiftedBy(delta);
  if (moved == null) {
    return (rule: null, ending: ending ?? series.ending);
  }
  final endDate = series.ending.date;
  if (ending != null || endDate == null) {
    return (rule: moved, ending: ending ?? series.ending);
  }
  return (
    rule: moved,
    ending: CalendarRecurrenceEnd.onDate(
      CalendarDates.dateOfDayNumber(CalendarDates.dayNumber(endDate) + delta),
    ),
  );
}

/// The day number a scoped write of [series] starts at, on its clock: the
/// later of [date], or the series' first day for
/// [CalendarEditScope.all], and [openDay], the first day the history lock
/// leaves open where it closes any ([lockStartDayOf]).
int scopedStartDayOf<T>(
  CalendarSeries<T> series, {
  required CalendarEditScope scope,
  required int date,
  required int? openDay,
}) {
  final start = scope == CalendarEditScope.all ? seriesFirstDay(series) : date;
  return openDay == null ? start : math.max(start, openDay);
}

/// [series]' ending from the day numbered [day] on: an ending after a
/// count less the dates the series makes before [day]
/// ([CalendarSeries.countBefore]), and any other ending as it holds it.
CalendarRecurrenceEnd seriesEndingFrom<T>(CalendarSeries<T> series, int day) {
  final count = series.ending.count;
  if (count == null) {
    return series.ending;
  }
  return CalendarRecurrenceEnd.afterCount(
    count - series.countBefore(CalendarDates.dateOfDayNumber(day)),
  );
}

/// The edit of [series]' occurrence [shown], as the store shows it, to
/// [edit]'s entry over [edit]'s scope, under the history lock's [boundary]
/// where given, with [nextSeriesId] naming a series a split adds and
/// [nextEntryId] an entry it detaches, on the store's clock of [zone].
///
/// With [CalendarEditScope.thisOccurrence] it is [editOfOccurrence]'s
/// write. Otherwise the edit changes each field in which the entry differs
/// from [shown] ([occurrenceFieldsDiffering]): a change of times gives the
/// series the entry's start minute, wall length and kind on its clock and
/// moves its dates by the days the entry's start date there lies from the
/// occurrence's original date; the edited occurrence drops its own change
/// of each field the edit changes. A rule given replaces the series', and
/// an ending given its ending; with no rule given and a move, the series
/// takes its rule's [CalendarRecurrenceRule.shiftedBy] of the move, and a
/// kept ending on a date moves with it.
///
/// The edit starts at the later of the occurrence's date, or the series'
/// first date for [CalendarEditScope.all], and the first date the
/// boundary leaves open ([lockStartDayOf]). From the series' first date it
/// changes the series in place under its id; from a later date it ends the
/// series on the date before and adds a series from that date moved,
/// carrying the edit, a count less the dates made before it, and the own
/// changes and cancellations from that date on. Each own change and
/// cancellation the changed series takes moves with its dates, own times
/// staying the instants agreed; where it no longer makes the moved date,
/// an own change with times becomes a plain entry of the occurrence as it
/// showed, under [nextEntryId], and any other is dropped.
///
/// Throws an [ArgumentError] naming `rule` where the rule, given or moved,
/// does not make the series' new first date, or where the rule cannot move
/// its dates; what the payload's `==` throws; and a [StateError] where
/// [boundary] leaves no date of the series open, which a store tests first
/// ([lockStartDayOf]).
SeriesEdit<T> editOfOccurrences<T>({
  required CalendarSeries<T> series,
  required CalendarEntry<T> shown,
  required CalendarOccurrenceEdit<T> edit,
  required DateTime? boundary,
  required String Function() nextSeriesId,
  required String Function() nextEntryId,
  required Location? zone,
}) {
  final entry = zonedEntryOf(edit.entry, zone);
  final key = shown.occurrenceKey!;
  final date = occurrenceKeyDay(key);
  if (edit.scope == CalendarEditScope.thisOccurrence) {
    return editOfOccurrence<T>(
      series: series,
      date: key.date,
      shown: shown,
      written: entry,
    );
  }
  final differing = occurrenceFieldsDiffering(entry, shown);
  final move = seriesMoveOf<T>(
    series,
    entry,
    date,
    timesDiffer: differing.times,
  );
  final startMinute = move.startMinute;
  final wallLength = move.wallLengthMinutes;
  final isAllDay = move.isAllDay;
  final delta = move.delta;
  final scoped = scopedRuleOf<T>(
    series,
    rule: edit.rule,
    ending: edit.ending,
    delta: delta,
  );
  final rule = scoped.rule;
  if (rule == null) {
    throw ArgumentError.value(
      series.rule,
      "rule",
      "The rule cannot move its dates by $delta days; give a rule",
    );
  }
  var ending = scoped.ending;
  final first = seriesFirstDay(series);
  int? open;
  if (boundary != null) {
    open = lockStartDayOf(series, boundary);
    if (open == null) {
      throw StateError("The history lock leaves no date of $series open");
    }
  }
  final start = scopedStartDayOf<T>(
    series,
    scope: edit.scope,
    date: date,
    openDay: open,
  );
  if (edit.ending == null && ending.count != null && start > first) {
    ending = seriesEndingFrom<T>(series, start);
  }
  final changes = seriesChangesByDay(series);
  final cancelled = seriesCancelledDays(series);
  final title = differing.title ? entry.title : series.title;
  final color = differing.color ? entry.color : series.color;
  final payload = differing.payload ? entry.payload : series.payload;
  final resources = differing.resources ? entry.resources : series.resources;
  // The pattern the changed series makes, before its own changes, tells
  // which moved dates it still makes.
  final pattern = CalendarSeries<T>.wall(
    id: series.id,
    firstDate: CalendarDates.dateOfDayNumber(start + delta),
    startMinute: startMinute,
    wallLengthMinutes: wallLength,
    isAllDay: isAllDay,
    rule: rule,
    ending: ending,
    zone: series.zone,
    title: title,
    color: color,
    payload: payload,
    resources: resources,
  );
  final movedChanges = <DateTime, CalendarOccurrenceChange<T>>{};
  final movedCancelled = <DateTime>[];
  final detached = <CalendarEntry<T>>[];
  for (final MapEntry(key: day, value: change) in changes.entries) {
    if (day < start) {
      continue;
    }
    final own = day == date ? _withoutFields(change, differing) : change;
    final moved = day + delta;
    if (seriesMakesDay(pattern, moved)) {
      if (own != null) {
        movedChanges[CalendarDates.dateOfDayNumber(moved)] = own;
      }
    } else if (own?.times != null) {
      final showed = series.occurrenceOn(CalendarDates.dateOfDayNumber(day));
      if (showed != null) {
        detached.add(_detachedOf(zonedEntryOf(showed, zone), nextEntryId()));
      }
    }
  }
  for (final day in cancelled) {
    final moved = day + delta;
    if (day >= start && seriesMakesDay(pattern, moved)) {
      movedCancelled.add(CalendarDates.dateOfDayNumber(moved));
    }
  }
  final inPlace = start == first;
  final changed = pattern.copyWith(
    id: inPlace ? series.id : nextSeriesId(),
    cancelled: movedCancelled,
    changes: movedChanges,
  );
  if (inPlace) {
    return SeriesEdit<T>(
      parts: <SeriesEditPart<T>>[
        seriesEditPartOf<T>(
          before: series,
          after: changed,
          origin: series,
          delta: delta,
        ),
      ],
      detached: detached,
    );
  }
  return SeriesEdit<T>(
    parts: <SeriesEditPart<T>>[
      seriesEditPartOf<T>(
        before: series,
        after: _endedBefore(series, start),
        origin: series,
        delta: 0,
      ),
      seriesEditPartOf<T>(
        before: null,
        after: changed,
        origin: series,
        delta: delta,
      ),
    ],
    detached: detached,
  );
}

/// The delete of [series]' occurrence on [date]'s year, month and day and
/// those [scope] reaches, under the history lock's [boundary] where given:
/// with [CalendarEditScope.thisOccurrence] the occurrence's cancel, as
/// [editOfOccurrence] makes it; otherwise, from the later of the
/// occurrence's date, or the series' first date for
/// [CalendarEditScope.all], and the first date the boundary leaves open
/// ([lockStartDayOf]), the series' removal where that is its first date,
/// and its end on the date before otherwise.
///
/// Throws a [StateError] where [boundary] leaves no date of the series
/// open, which a store tests first ([lockStartDayOf]).
SeriesEdit<T> deleteOfOccurrences<T>({
  required CalendarSeries<T> series,
  required DateTime date,
  required CalendarEditScope scope,
  required DateTime? boundary,
}) {
  if (scope == CalendarEditScope.thisOccurrence) {
    return editOfOccurrence<T>(series: series, date: date);
  }
  final first = seriesFirstDay(series);
  int? open;
  if (boundary != null) {
    open = lockStartDayOf(series, boundary);
    if (open == null) {
      throw StateError("The history lock leaves no date of $series open");
    }
  }
  final start = scopedStartDayOf<T>(
    series,
    scope: scope,
    date: CalendarDates.dayNumber(date),
    openDay: open,
  );
  return SeriesEdit<T>(
    parts: <SeriesEditPart<T>>[
      seriesEditPartOf<T>(
        before: series,
        after: start == first ? null : _endedBefore(series, start),
        origin: series,
        delta: 0,
      ),
    ],
  );
}

/// [series] ending on the day before the day numbered [day], with its own
/// changes and cancellations before it.
CalendarSeries<T> _endedBefore<T>(CalendarSeries<T> series, int day) {
  return series.copyWith(
    ending: CalendarRecurrenceEnd.onDate(
      CalendarDates.dateOfDayNumber(day - 1),
    ),
    cancelled: <DateTime>[
      for (final cancelled in seriesCancelledDays(series))
        if (cancelled < day) CalendarDates.dateOfDayNumber(cancelled),
    ],
    changes: <DateTime, CalendarOccurrenceChange<T>>{
      for (final MapEntry(key: changed, value: change) in seriesChangesByDay(
        series,
      ).entries)
        if (changed < day) CalendarDates.dateOfDayNumber(changed): change,
    },
  );
}

/// [change] less each field [differing] marks, which an edit of every
/// occurrence gives the series; null where none is left.
CalendarOccurrenceChange<T>? _withoutFields<T>(
  CalendarOccurrenceChange<T> change,
  ({bool times, bool title, bool color, bool payload, bool resources})
  differing,
) {
  final times = differing.times ? null : change.times;
  final title = differing.title ? null : change.title;
  final color = differing.color ? null : change.color;
  final payload = differing.payload ? null : change.payload;
  final resources = differing.resources ? null : change.resources;
  if (times == null &&
      title == null &&
      color == null &&
      payload == null &&
      resources == null) {
    return null;
  }
  return CalendarOccurrenceChange<T>(
    times: times,
    title: title,
    color: color,
    payload: payload,
    resources: resources,
  );
}

/// [occurrence] as a plain entry of the id [id], with no occurrence key.
CalendarEntry<T> _detachedOf<T>(CalendarEntry<T> occurrence, String id) {
  return CalendarEntry<T>(
    id: id,
    start: occurrence.start,
    end: occurrence.end,
    title: occurrence.title,
    color: occurrence.color,
    payload: occurrence.payload,
    isAllDay: occurrence.isAllDay,
    resources: occurrence.resources,
  );
}

/// The first index of [days], sorted, whose day is not before [day].
int _lowerBound(List<int> days, int day) {
  var low = 0;
  var high = days.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (days[middle] < day) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}
