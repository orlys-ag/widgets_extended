/// The kit's series writes: the rules a kit write of a series is checked
/// under, and the seam that writes a chosen scope through a store's series
/// writes and answers the occurrence the store then holds. The scopes the
/// kit offers, whether an occurrence's repeat may change, the repeat it
/// shows and the days a write moves come from the store's own options
/// query (`CalendarStore.occurrenceEditOptions` and
/// `CalendarStore.occurrenceDeleteOptions`). The kit barrel shows none of
/// it.
library;

import '../../calendar/calendar.dart';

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

/// The occurrence of [date] that a kit opener answers after [write], from
/// [store] alone, taking from [write] only the ids of its series, tried
/// from the last: the first entry `CalendarEntryReader.storedEntry`
/// answers for the key of [date] under each id; where it answers none, the
/// first occurrence of [date] that a series `CalendarStore.storedSeries`
/// answers for those ids makes, taken to the store's clock
/// ([CalendarEntry.onClockOf]), passing over one the clock cannot hold;
/// where neither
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
    final held = occurrence.onClockOf(store.zone);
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
  return occurrence?.onClockOf(store.zone);
}

/// Writes [edited], the edit of [shown], an occurrence [store] shows, over
/// [scope] through `CalendarStore.updateOccurrences`, with [rule] and
/// [ending] where given, stated from the edited occurrence on
/// ([CalendarOccurrenceEdit.repeatFromOccurrence]) where both are given,
/// checked under [rules]; completes with the edited occurrence as
/// [calendarKitWrittenOccurrence] finds it after the write, on the date the
/// occurrence then has: the key's own for
/// [CalendarEditScope.thisOccurrence], whose own times keep it, and
/// otherwise the key's date moved by the days the store moves the series'
/// dates, which the store's `CalendarStore.occurrenceEditOptions` of
/// [edited] with no rule answers under [rules] right before the write, 0
/// where it answers null. Where the store holds none, it completes with
/// [edited], carrying [shown]'s key where [edited] carries none. Fails with
/// what the store's write fails with, and throws what that ask throws.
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
  final options = store.occurrenceEditOptions(
    CalendarOccurrenceEdit<T>(entry: edited, scope: CalendarEditScope.all),
    rules,
  );
  final moved = scope == CalendarEditScope.thisOccurrence || options == null
      ? 0
      : options.movedDays;
  final write = await store.updateOccurrences(
    CalendarOccurrenceEdit<T>(
      entry: edited,
      scope: scope,
      rule: rule,
      ending: ending,
      repeatFromOccurrence: rule != null && ending != null,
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
