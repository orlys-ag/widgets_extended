/// The check of a series write before a store applies it
/// ([checkSeriesEdit]), and the reader of the entries the store would
/// hold after it ([SeriesCheckReader]).
library;

import 'dart:math' as math;

import '../dates/calendar_dates.dart';
import '../entries/calendar_data_source.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_resource.dart';
import '../entries/calendar_schedule.dart';
import '../entries/calendar_series.dart';
import '../policy/availability_rules.dart';
import '../policy/booking.dart';
import '../policy/schedule_check.dart';
import '../policy/schedule_problem.dart';
import 'calendar_series_write.dart';
import 'calendar_store.dart';
import 'series_edits.dart';

/// The days of a scratch block a [SeriesCheckReader] files at once, a
/// power of two so a day's block is its day number shifted right.
const int _blockShift = 5;

/// The days of a scratch block.
const int _blockDays = 1 << _blockShift;

/// The days past the asked ones on each side a check's walk of a series'
/// dates reads, which hold every occurrence starting on the asked days
/// whatever the offsets of the series' clock and the store's, and a start
/// a skip pushes past midnight.
const int _margin = 3;

/// The scratch a [SeriesCheckReader] and those it skips share: the
/// entries the write detaches, and the occurrences of the blocks a visit
/// has reached.
final class _Scratch<T> {
  _Scratch(List<CalendarEntry<T>> detached)
    : index = CalendarEntryIndex<T>(opensEveryDay: true) {
    index.putAll(detached);
  }

  /// The detached entries and the occurrences filed, on the store's clock.
  final CalendarEntryIndex<T> index;

  /// The numbers of the blocks whose occurrences [index] holds.
  final Set<int> filed = <int>{};
}

/// A reader of the entries a store would hold after a series write: the
/// store's entries, the write's detached entries, and the occurrences of
/// every series as the write leaves it, filed into a scratch index the
/// first time a visit reaches one of their blocks of 32 days, so a check
/// expands a series only over the days its rules read, and files nothing
/// in the store.
///
/// Every day is read ([isRead]), and its availability is the store's
/// ([visitAvailability]).
final class SeriesCheckReader<T> extends CalendarBookingReader<T> {
  /// The reader over [entries], the store's entries' index, the [series]
  /// as the write leaves them, the write's [detached] entries, and
  /// [store]'s zone and availability.
  SeriesCheckReader({
    required CalendarEntryIndex<T> entries,
    required List<CalendarSeries<T>> series,
    required List<CalendarEntry<T>> detached,
    required CalendarStore<T> store,
  }) : this._(entries, series, store, _Scratch<T>(detached), null);

  SeriesCheckReader._(
    this._entries,
    this._series,
    this._store,
    this._scratch,
    this._skipped,
  );

  final CalendarEntryIndex<T> _entries;
  final List<CalendarSeries<T>> _series;
  final CalendarStore<T> _store;
  final _Scratch<T> _scratch;

  /// The id of the entry this reader leaves out, or null.
  final String? _skipped;

  /// A reader sharing this one's scratch index and filed blocks that
  /// leaves out the entry [id].
  SeriesCheckReader<T> skipping(String id) {
    return SeriesCheckReader<T>._(_entries, _series, _store, _scratch, id);
  }

  /// Files the occurrences of every series over each block from the day
  /// numbered [first]'s to [last]'s that is not filed, with one
  /// [CalendarEntryIndex.putAll], then marks the blocks.
  void _file(int first, int last) {
    final filed = _scratch.filed;
    final lastBlock = last >> _blockShift;
    List<int>? unfiled;
    for (var block = first >> _blockShift; block <= lastBlock; block++) {
      if (!filed.contains(block)) {
        (unfiled ??= <int>[]).add(block);
      }
    }
    if (unfiled == null) {
      return;
    }
    final index = _scratch.index;
    final zone = _store.zone;
    final found = <CalendarEntry<T>>[];
    for (final block in unfiled) {
      final from = block << _blockShift;
      for (final series in _series) {
        for (final entry in occurrencesOverDays(
          series,
          from,
          from + _blockDays - 1,
          zone,
        )) {
          if (index.stored(entry.id!) == null) {
            found.add(entry);
          }
        }
      }
    }
    index.putAll(found);
    filed.addAll(unfiled);
  }

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    _file(first, last);
    final skipped = _skipped;
    bool visitOne(CalendarEntry<T> entry) {
      return entry.id != skipped && visit(entry);
    }

    return _entries.visitBooked(resources, first, last, visitOne) ||
        _scratch.index.visitBooked(resources, first, last, visitOne);
  }

  /// Lazily, the entries with a part in the days from [start]'s to the last
  /// of [start] to [end] ([CalendarDates.lastDayNumberOf]), the one this
  /// reader skips left out: nothing is filed until the first is read.
  Iterable<CalendarEntry<T>> entriesOver(DateTime start, DateTime end) sync* {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    _file(first, last);
    for (final shown in _entries.entriesBetween(first, last)) {
      if (shown.entry.id != _skipped) {
        yield shown.entry;
      }
    }
    for (final shown in _scratch.index.entriesBetween(first, last)) {
      if (shown.entry.id != _skipped) {
        yield shown.entry;
      }
    }
  }

  /// True: the reader holds every day the store does, and the store reads
  /// every day it is asked of ([CalendarEntryReader.isRead]) where it holds
  /// series.
  @override
  bool isRead(DateTime day) {
    return true;
  }

  /// The store's availability.
  @override
  bool visitAvailability(
    DateTime start,
    DateTime end,
    bool Function(
      CalendarSourceAvailability? availability,
      DateTime from,
      DateTime to,
    )
    visit,
  ) {
    return _store.visitAvailability(start, end, visit);
  }
}

/// The checks of [edit] under [rules] in [store]'s hours, over the store as
/// the write leaves it: [entries], the store's entries' index, the series
/// [unchanged] the write leaves as they are, and the edit's own series and
/// detached entries, read through a [SeriesCheckReader].
///
/// Where a part of the edit writes an occurrence
/// ([SeriesPartWriting.writes]), each written occurrence the horizon
/// reaches is asked through a [CalendarScheduleCheck] of its times, on the
/// store's clock: the first written; each starting from the later of today
/// and the first's day through [CalendarSeriesRules.horizonDays] days; and,
/// where `bookingWindowBoundsOf` gives the series' resources a last start,
/// the first starting after it. Its entry is the stored occurrence it
/// replaces, and the reader leaves it out, so no occurrence meets itself.
/// The first written and the one past the last start, where they start
/// outside those days, are asked with no other entry and no reader, so the
/// check reads no day outside them.
/// Where no part writes one, the write is a delete, and each occurrence it
/// removes that the same horizon reaches is asked of the policy's
/// `CalendarEditPolicy.mayDelete`, a refusal being
/// [CalendarScheduleLocked].
///
/// Answers the checks with problems in [refused] and the others with
/// warnings in [warned], each in the order of the occurrences' starts.
/// Throws what a rule's hook or the payload's `==` throws.
({List<CalendarOccurrenceCheck> refused, List<CalendarOccurrenceCheck> warned})
checkSeriesEdit<T>({
  required SeriesEdit<T> edit,
  required CalendarSeriesRules<T> rules,
  required CalendarStore<T> store,
  required CalendarEntryIndex<T> entries,
  required Iterable<CalendarSeries<T>> unchanged,
}) {
  final editRules = rules.editRules.updated(
    policy: rules.editRules.policy,
    hours: store.hours,
    slotMinutes: rules.editRules.slotMinutes,
  );
  final now = rules.now;
  final zone = store.zone;
  final writings = <SeriesPartWriting<T>>[
    for (final part in edit.parts) SeriesPartWriting<T>(part),
  ];
  final refused = <CalendarOccurrenceCheck>[];
  final warned = <CalendarOccurrenceCheck>[];
  final reader = SeriesCheckReader<T>(
    entries: entries,
    series: <CalendarSeries<T>>[
      ...unchanged,
      for (final part in edit.parts)
        if (part.after != null) part.after!,
    ],
    detached: edit.detached,
    store: store,
  );

  CalendarEntry<T>? onStoreClock(CalendarEntry<T>? occurrence) {
    if (occurrence == null) {
      return null;
    }
    try {
      return zonedEntryOf(occurrence, zone);
    } on ArgumentError {
      return null;
    }
  }

  var writes = false;
  for (final writing in writings) {
    final firstWritten = writing.part.firstWritten;
    final after = writing.part.after;
    if (firstWritten == null || after == null) {
      continue;
    }
    writes = true;
    final checked = _checkedDays<T>(
      first: CalendarDates.dayNumber(firstWritten),
      nextFrom: writing.writtenDayFrom,
      isChecked: writing.writes,
      entryOf: (day) {
        return onStoreClock(writing.occurrenceOn(day));
      },
      ownDays: writing.ownDays,
      seriesZone: after.zone,
      today: CalendarDates.dayNumber(now.today),
      horizonDays: rules.horizonDays,
      lastStart: bookingWindowBoundsOf(
        editRules.bookingRules,
        after.resources,
        now,
      ).lastStart,
    );
    for (final day in checked.days) {
      final occurrence = onStoreClock(writing.occurrenceOn(day));
      if (occurrence == null) {
        continue;
      }
      final replaced = writing.originOccurrenceOn(day);
      final stored = replaced == null ? null : store.storedEntry(replaced.id!);
      final booked = checked.outside.contains(day)
          ? null
          : reader.skipping(occurrence.id!);
      final check = CalendarScheduleCheck<T>(
        schedule: CalendarSchedule.of(
          occurrence.start,
          occurrence.end,
          isAllDay: occurrence.isAllDay,
        ),
        rules: editRules,
        now: now,
        others:
            booked?.entriesOver(occurrence.start, occurrence.end) ??
            const <Never>[],
        entry: stored,
        resources: occurrence.resources,
        booked: booked,
      );
      if (check.problems.isEmpty && check.warnings.isEmpty) {
        continue;
      }
      final result = CalendarOccurrenceCheck(
        key: occurrence.occurrenceKey!,
        start: occurrence.start,
        end: occurrence.end,
        problems: check.problems,
        warnings: check.warnings,
      );
      (check.problems.isEmpty ? warned : refused).add(result);
    }
  }
  if (!writes) {
    final origins = <String, CalendarSeries<T>>{
      for (final writing in writings)
        if (writing.part.origin != null)
          writing.part.origin!.id!: writing.part.origin!,
    };
    for (final origin in origins.values) {
      final covering = <SeriesPartWriting<T>>[
        for (final writing in writings)
          if (identical(writing.part.origin, origin) &&
              writing.part.after != null)
            writing,
      ];
      final first = _removedDayFrom(origin, covering, seriesFirstDay(origin));
      if (first == null) {
        continue;
      }
      final ownDays = <int>[
        ...seriesChangesByDay(origin).keys,
        ...seriesCancelledDays(origin),
      ]..sort();
      CalendarEntry<T>? removedOn(int day) {
        return store.storedEntry(occurrenceKeyOfDay(origin.id!, day).entryId);
      }

      final checked = _checkedDays<T>(
        first: first,
        nextFrom: (day) {
          return _removedDayFrom(origin, covering, day);
        },
        isChecked: (day) {
          return _removedDayFrom(origin, covering, day) == day;
        },
        entryOf: removedOn,
        ownDays: ownDays,
        seriesZone: origin.zone,
        today: CalendarDates.dayNumber(now.today),
        horizonDays: rules.horizonDays,
        lastStart: bookingWindowBoundsOf(
          editRules.bookingRules,
          origin.resources,
          now,
        ).lastStart,
      );
      for (final day in checked.days) {
        final removed = removedOn(day);
        if (removed == null || editRules.policy.mayDelete(removed, now)) {
          continue;
        }
        refused.add(
          CalendarOccurrenceCheck(
            key: removed.occurrenceKey!,
            start: removed.start,
            end: removed.end,
            problems: const <CalendarScheduleProblem>[CalendarScheduleLocked()],
          ),
        );
      }
    }
  }
  int byStart(CalendarOccurrenceCheck a, CalendarOccurrenceCheck b) {
    final order = a.start.compareTo(b.start);
    return order != 0
        ? order
        : occurrenceKeyDay(a.key).compareTo(occurrenceKeyDay(b.key));
  }

  refused.sort(byStart);
  warned.sort(byStart);
  return (refused: refused, warned: warned);
}

/// The day numbers, on a series' clock, of the occurrences a check asks
/// of, sorted in [days]: [first], the first [nextFrom] answers; each
/// [nextFrom] answers whose entry ([entryOf], on the store's clock) starts
/// on a day of the horizon, from D0, the later of [today] and [first]'s
/// entry's start day, through D0 plus [horizonDays] less one, the walk
/// reading [_margin] days past them and each of [ownDays] [isChecked]
/// answers true for; and, where [lastStart] is given, the one starting
/// first after it, the walk from its date less [_margin] and [ownDays]
/// alike. [outside] holds those of [days] whose entry starts on no day of
/// the horizon: at most [first] and the one after [lastStart].
({List<int> days, Set<int> outside}) _checkedDays<T>({
  required int first,
  required int? Function(int day) nextFrom,
  required bool Function(int day) isChecked,
  required CalendarEntry<T>? Function(int day) entryOf,
  required List<int> ownDays,
  required Location? seriesZone,
  required int today,
  required int horizonDays,
  required DateTime? lastStart,
}) {
  final days = <int>{first};
  final firstEntry = entryOf(first);
  if (firstEntry == null) {
    return (days: <int>[first], outside: <int>{first});
  }
  final start = math.max(today, CalendarDates.dayNumber(firstEntry.start));
  final end = start + horizonDays - 1;
  bool inHorizon(int day) {
    final entry = entryOf(day);
    if (entry == null) {
      return false;
    }
    final startDay = CalendarDates.dayNumber(entry.start);
    return startDay >= start && startDay <= end;
  }

  final outside = <int>{if (!inHorizon(first)) first};
  var at = nextFrom(start - _margin);
  while (at != null && at <= end + _margin) {
    if (inHorizon(at)) {
      days.add(at);
    }
    at = nextFrom(at + 1);
  }
  for (final own in ownDays) {
    if ((own < start - _margin || own > end + _margin) &&
        isChecked(own) &&
        inHorizon(own)) {
      days.add(own);
    }
  }
  if (lastStart != null) {
    int? past;
    DateTime? pastStart;
    void consider(int day) {
      final entry = entryOf(day);
      if (entry != null &&
          entry.start.isAfter(lastStart) &&
          (pastStart == null || entry.start.isBefore(pastStart!))) {
        past = day;
        pastStart = entry.start;
      }
    }

    var from = nextFrom(
      CalendarDates.dayNumber(
            CalendarDates.inZone(lastStart, zone: seriesZone),
          ) -
          _margin,
    );
    while (from != null) {
      final entry = entryOf(from);
      if (entry != null && entry.start.isAfter(lastStart)) {
        consider(from);
        break;
      }
      from = nextFrom(from + 1);
    }
    for (final own in ownDays) {
      if (isChecked(own)) {
        consider(own);
      }
    }
    final found = past;
    if (found != null && days.add(found) && !inHorizon(found)) {
      outside.add(found);
    }
  }
  return (days: days.toList()..sort(), outside: outside);
}

/// The first day number on or after [day] of [origin]'s clock whose live
/// occurrence no series of [covering], each cut from [origin], makes live
/// on that date moved by its delta: an occurrence the write removes. Null
/// where it removes none from there.
///
/// A part whose pattern is [origin]'s ([SeriesPartWriting.patternChanged]
/// false) makes every date of [origin] from its first to its last but its
/// own dates, so the walk jumps from a date it covers to its next own date
/// or past its last, and ends.
int? _removedDayFrom<T>(
  CalendarSeries<T> origin,
  List<SeriesPartWriting<T>> covering,
  int day,
) {
  final cancelled = seriesCancelledDays(origin);
  var from = day;
  while (true) {
    final at = seriesDayFrom(origin, from);
    if (at == null) {
      return null;
    }
    if (cancelled.contains(at) ||
        origin.occurrenceOn(CalendarDates.dateOfDayNumber(at)) == null) {
      from = at + 1;
      continue;
    }
    SeriesPartWriting<T>? cover;
    for (final writing in covering) {
      if (writing.occurrenceOn(at + writing.part.delta) != null) {
        cover = writing;
        break;
      }
    }
    if (cover == null) {
      return at;
    }
    if (cover.patternChanged) {
      from = at + 1;
      continue;
    }
    final delta = cover.part.delta;
    final last = seriesEndDay(cover.part.after!);
    int? jump = last == null ? null : last - delta + 1;
    for (final own in cover.ownDays) {
      if (own - delta > at) {
        jump = jump == null ? own - delta : math.min(jump, own - delta);
        break;
      }
    }
    if (jump == null) {
      return null;
    }
    from = jump;
  }
}
