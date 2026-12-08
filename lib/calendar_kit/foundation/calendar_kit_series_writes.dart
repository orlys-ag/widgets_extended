/// The kit's series writes: the rules a kit write of a series is checked
/// under, the scopes it offers for an edit or a delete of an occurrence,
/// whether an occurrence's form may change its series' repeat, the repeat
/// a series holds from an occurrence on, and the seam that writes a chosen
/// scope through a store's series writes and answers the occurrence the
/// store then holds. The kit barrel shows none of it.
library;

import '../../calendar/calendar.dart';
import 'calendar_repeat.dart';

/// [now] on [store]'s clock: its time taken to the store's zone
/// (`CalendarDates.inZone`), its today kept.
CalendarNow _onStoreClock<T>(CalendarStore<T> store, CalendarNow now) {
  return CalendarNow(
    time: CalendarDates.inZone(now.time, zone: store.zone),
    today: now.today,
  );
}

/// The rules a kit series write on [store] is checked under: [editRules]
/// at [now], its time taken to the store's clock, since a series write
/// refuses a time off it, over [horizonDays] days.
///
/// Throws the [ArgumentError] [CalendarSeriesRules] throws for a
/// [horizonDays] under 1.
CalendarSeriesRules<T> calendarKitSeriesRulesOf<T>(
  CalendarStore<T> store, {
  required CalendarEditRules<T> editRules,
  required CalendarNow now,
  required int horizonDays,
}) {
  return CalendarSeriesRules<T>(
    editRules: editRules,
    now: _onStoreClock(store, now),
    horizonDays: horizonDays,
  );
}

/// The days the store moves [series]' dates by for an edit of [shown], an
/// occurrence of [series], to the times [start] and [end], all-day where
/// [isAllDay], as `CalendarStore.updateOccurrences` computes its move: 0
/// where those times are [shown]'s, the starts and the ends at the same
/// moment and the kind alike; otherwise the day number of the start's date
/// on the series' clock, an all-day start's own date and a timed one's
/// date there (`CalendarDates.inZone`), less that of [shown]'s key's
/// original date.
int calendarKitMovedDays<T>(
  CalendarSeries<T> series, {
  required CalendarEntry<T> shown,
  required DateTime start,
  required DateTime end,
  required bool isAllDay,
}) {
  if (start.isAtSameMomentAs(shown.start) &&
      end.isAtSameMomentAs(shown.end) &&
      isAllDay == shown.isAllDay) {
    return 0;
  }
  final date = isAllDay
      ? start
      : CalendarDates.inZone(start, zone: series.zone);
  return CalendarDates.dayNumber(date) -
      CalendarDates.dayNumber(shown.occurrenceKey!.date);
}

/// The scopes the kit offers for an edit of [shown], an occurrence of
/// [series], to [edited], in [CalendarEditScope]'s order: only those the
/// store writes as asked. [CalendarEditScope.thisAndFollowing] alone where
/// [repeatChanged], since a changed repeat starts a series there;
/// [CalendarEditScope.thisOccurrence] alone where [series] is null, the
/// store holding no series of the key; the same where the store's move of
/// the dates ([calendarKitMovedDays]) is not 0 and the series' rule cannot
/// move by it ([CalendarRecurrenceRule.shiftedBy] answering null), which
/// the store refuses for the other scopes; and every scope otherwise. It
/// asks the rule's `shiftedBy` alone and expands nothing.
Set<CalendarEditScope> calendarKitEditScopesOf<T>({
  required CalendarSeries<T>? series,
  required CalendarEntry<T> shown,
  required CalendarEntry<T> edited,
  bool repeatChanged = false,
}) {
  if (repeatChanged) {
    return <CalendarEditScope>{CalendarEditScope.thisAndFollowing};
  }
  if (series == null) {
    return <CalendarEditScope>{CalendarEditScope.thisOccurrence};
  }
  final moved = calendarKitMovedDays(
    series,
    shown: shown,
    start: edited.start,
    end: edited.end,
    isAllDay: edited.isAllDay,
  );
  if (moved != 0 && series.rule.shiftedBy(moved) == null) {
    return <CalendarEditScope>{CalendarEditScope.thisOccurrence};
  }
  return CalendarEditScope.values.toSet();
}

/// The scopes the kit offers for a delete of an occurrence of [series], in
/// [CalendarEditScope]'s order: every scope of a held series, and
/// [CalendarEditScope.thisOccurrence] alone where [series] is null.
Set<CalendarEditScope> calendarKitDeleteScopesOf<T>(CalendarSeries<T>? series) {
  if (series == null) {
    return <CalendarEditScope>{CalendarEditScope.thisOccurrence};
  }
  return CalendarEditScope.values.toSet();
}

/// Whether a rule given with [CalendarEditScope.thisAndFollowing] on
/// [shown], an occurrence of [series] that [store] holds, is written from
/// [shown]'s key date, so that a rule made for that date makes the new
/// series' first date: with [now] taken to the store's clock, true where
/// the series is on the store's clock (package timezone's `Location`
/// compares names), the occurrence has no own times, and the store's
/// history lock under [editRules] leaves that date open. That holds where
/// the lock has no boundary, [editRules]' earliest start of the day before
/// today not closing that day; where the key date lies after today; and
/// where it is today, today's earliest start does not close the day, and
/// [shown] does not start before it. These are the calls the store's lock
/// boundary makes.
bool calendarKitRepeatMayChange<T>(
  CalendarStore<T> store, {
  required CalendarSeries<T> series,
  required CalendarEntry<T> shown,
  required CalendarEditRules<T> editRules,
  required CalendarNow now,
}) {
  final key = shown.occurrenceKey!;
  if (series.zone != store.zone) {
    return false;
  }
  if (series.changes[key.date]?.times != null) {
    return false;
  }
  final at = _onStoreClock(store, now);
  final today = CalendarDates.dayNumber(at.today);
  final yesterday = editRules.earliestStartOn(
    CalendarDates.dateOfDayNumber(today - 1),
    at,
  );
  if (!yesterday.closesDay) {
    return true;
  }
  final day = CalendarDates.dayNumber(key.date);
  if (day > today) {
    return true;
  }
  if (day < today) {
    return false;
  }
  final opening = editRules.earliestStartOn(
    CalendarDates.dateOfDayNumber(today),
    at,
  );
  return !opening.closesDay && !shown.start.isBefore(opening.earliest!);
}

/// [series]' repeat as it holds from [date] on: its rule, and its ending,
/// an ending after a count less the dates its rule makes from the series'
/// first date before [date], cancelled ones included, as the store counts
/// them. Null where those dates reach the count, the series making no date
/// from [date] on, since an ending after a count of under 1 is refused.
///
/// It walks the rule's [CalendarRecurrenceRule.firstDayFrom] at most the
/// count's steps, and only for an ending after a count.
CalendarRepeat? calendarKitRepeatFrom<T>(
  CalendarSeries<T> series,
  DateTime date,
) {
  final ending = series.ending;
  final count = ending.count;
  if (count == null) {
    return CalendarRepeat(rule: series.rule, ending: ending);
  }
  final first = CalendarDates.dayNumber(series.firstDate);
  final target = CalendarDates.dayNumber(date);
  var made = 0;
  int? at = first;
  while (made < count && at != null && at < target) {
    made++;
    at = series.rule.firstDayFrom(first, at + 1);
  }
  if (made >= count) {
    return null;
  }
  return CalendarRepeat(
    rule: series.rule,
    ending: CalendarRecurrenceEnd.afterCount(count - made),
  );
}

/// [entry] on the clock of [zone], as a store given [zone] holds an entry:
/// a timed entry's times at their instants there (`CalendarDates.inZone`),
/// and an all-day entry's at [zone]'s day starts of the same dates; null
/// where such a day start reads another date, a date the clock skips
/// whole.
CalendarEntry<T>? _onClockOf<T>(CalendarEntry<T> entry, Location? zone) {
  if (!entry.isAllDay) {
    return entry.copyWith(
      start: CalendarDates.inZone(entry.start, zone: zone),
      end: CalendarDates.inZone(entry.end, zone: zone),
    );
  }
  final startDay = CalendarDates.dayNumber(entry.start);
  final endDay = CalendarDates.dayNumber(entry.end);
  final start = CalendarDates.dateOfDayNumber(startDay, zone: zone);
  final end = CalendarDates.dateOfDayNumber(endDay, zone: zone);
  if (CalendarDates.dayNumber(start) != startDay ||
      CalendarDates.dayNumber(end) != endDay) {
    return null;
  }
  return entry.copyWith(start: start, end: end);
}

/// The occurrence of [date] that a kit opener answers after [write], from
/// [store] alone, taking from [write] only the ids of its series, tried
/// from the last: the first entry `CalendarEntryReader.storedEntry`
/// answers for the key of [date] under each id; where it answers none, the
/// first occurrence of [date] that a series `CalendarStore.storedSeries`
/// answers for those ids makes, taken to the store's clock; where neither
/// answers and [created] is given, [created]'s occurrence of [date] under
/// the last written id, taken to the store's clock; and null otherwise.
CalendarEntry<T>? calendarKitWrittenOccurrence<T>(
  CalendarStore<T> store, {
  required CalendarSeriesWrite<T> write,
  required DateTime date,
  CalendarSeries<T>? created,
}) {
  final ids = <String>[
    for (final series in write.series.reversed)
      if (series.id != null) series.id!,
  ];
  for (final id in ids) {
    final stored = store.storedEntry(
      CalendarOccurrenceKey(seriesId: id, date: date).entryId,
    );
    if (stored != null) {
      return stored;
    }
  }
  for (final id in ids) {
    final occurrence = store.storedSeries(id)?.occurrenceOn(date);
    if (occurrence == null) {
      continue;
    }
    final held = _onClockOf(occurrence, store.zone);
    if (held != null) {
      return held;
    }
  }
  if (created == null || write.series.isEmpty) {
    return null;
  }
  final occurrence = created
      .copyWith(id: write.series.last.id)
      .occurrenceOn(date);
  return occurrence == null ? null : _onClockOf(occurrence, store.zone);
}

/// Writes [edited], the edit of [shown], an occurrence [store] shows, over
/// [scope] through `CalendarStore.updateOccurrences`, with [rule] and
/// [ending] where given, checked under [rules]; completes with the edited
/// occurrence as [calendarKitWrittenOccurrence] finds it after the write,
/// on the date the occurrence then has: the key's own for
/// [CalendarEditScope.thisOccurrence], whose own times keep it, and
/// otherwise the key's date moved by the days the store moves the series'
/// dates ([calendarKitMovedDays]) of the series it held before the write.
/// Where the store holds none, it completes with [edited], carrying
/// [shown]'s key where [edited] carries none. Fails with what the store's
/// write fails with.
Future<CalendarEntry<T>> calendarKitWriteOccurrence<T>(
  CalendarStore<T> store, {
  required CalendarEntry<T> shown,
  required CalendarEntry<T> edited,
  required CalendarEditScope scope,
  required CalendarSeriesRules<T> rules,
  CalendarRecurrenceRule? rule,
  CalendarRecurrenceEnd? ending,
}) async {
  final key = shown.occurrenceKey!;
  final series = store.storedSeries(key.seriesId);
  final moved = scope == CalendarEditScope.thisOccurrence || series == null
      ? 0
      : calendarKitMovedDays(
          series,
          shown: shown,
          start: edited.start,
          end: edited.end,
          isAllDay: edited.isAllDay,
        );
  final write = await store.updateOccurrences(
    CalendarOccurrenceEdit<T>(
      entry: edited,
      scope: scope,
      rule: rule,
      ending: ending,
    ),
    rules,
  );
  final answer = calendarKitWrittenOccurrence(
    store,
    write: write,
    date: CalendarDates.addDays(key.date, moved),
  );
  return answer ?? edited.copyWith(occurrenceKey: edited.occurrenceKey ?? key);
}

/// Deletes the occurrence [id] names and those [scope] reaches through
/// `CalendarStore.deleteOccurrences`, under [rules]; fails with what the
/// store's delete fails with.
Future<void> calendarKitDeleteOccurrence<T>(
  CalendarStore<T> store, {
  required String id,
  required CalendarEditScope scope,
  required CalendarSeriesRules<T> rules,
}) async {
  await store.deleteOccurrences(
    CalendarOccurrenceDelete(id: id, scope: scope),
    rules,
  );
}
