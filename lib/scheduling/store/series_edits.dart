/// What a write of a series' occurrences changes, computed before a store
/// applies it: the series it stores, changes or removes ([SeriesEditPart])
/// and the edit as a whole ([SeriesEdit]), and the write of one
/// occurrence, as the existing writes make it ([editOfOccurrence]).
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_series.dart';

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
  final changed = differing == null || _differs(differing);
  return SeriesEdit<T>(
    parts: <SeriesEditPart<T>>[
      (
        before: series,
        after: after,
        origin: series,
        delta: 0,
        firstWritten: changed ? CalendarDates.dateOfDayNumber(day) : null,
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
