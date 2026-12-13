/// The store that holds the entries and the series the host gives it.
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_resource.dart';
import '../entries/calendar_series.dart';
import '../policy/schedule_problem.dart';
import 'calendar_series_write.dart';
import 'calendar_store.dart';
import 'series_check.dart';
import 'series_edits.dart';

/// Receives each change of an entry a [MemoryCalendarStore] holds as an
/// entry: the [old] entry and the new [entry], [old] null for a create and
/// [entry] null for a delete. A write of a series' occurrence is a change
/// of the series, which a [CalendarSeriesChanged] receives.
typedef CalendarEntryChanged<T> =
    void Function(CalendarEntry<T>? old, CalendarEntry<T>? entry);

/// Receives each change of a series a [MemoryCalendarStore] holds: the
/// [old] series and the new [series], [old] null for a series the store
/// adds and [series] null for one it removes.
typedef CalendarSeriesChanged<T> =
    void Function(CalendarSeries<T>? old, CalendarSeries<T>? series);

/// The blocks of days the in-memory stores' reads have filed occurrences
/// over, in a debug build: one for each block of 32 days a read files,
/// whatever series the store holds. Tests read differences.
int debugSeriesBlockFileCount = 0;

/// Adds one to [debugSeriesBlockFileCount] in a debug build.
void noteSeriesBlockFile() {
  assert(() {
    debugSeriesBlockFileCount++;
    return true;
  }());
}

/// The in-memory stores' looks past their entries for an occurrence, in a
/// debug build: one for each [MemoryCalendarStore.storedEntry] of a store
/// holding a series that finds no entry of the id. Tests read differences.
int debugSeriesLookupCount = 0;

/// Adds one to [debugSeriesLookupCount] in a debug build.
void noteSeriesLookup() {
  assert(() {
    debugSeriesLookupCount++;
    return true;
  }());
}

/// A [CalendarStore] holding the entries and the series the host gives it,
/// always loaded.
///
/// It answers each occurrence of a series ([CalendarSeries]) as an entry
/// carrying its `CalendarEntry.occurrenceKey`, beside its entries, filing
/// the occurrences of the blocks of days its reads reach; a store holding
/// no series answers every read from its entries alone.
///
/// It runs the check every store runs, the hours on a create, an update
/// and a move, and refuses no write for sharing time with another entry.
/// A write that passes is applied within the call, so no write is ever
/// pending: the store notifies its listeners once, then calls
/// [onSeriesChanged] with the old and the new series for a write of an
/// occurrence, and [onChanged] with the old and the new entry for a write
/// of an entry. A throw from either is reported through
/// [FlutterError.reportError], as the store reports a listener's
/// ([CalendarStore]), and fails no write: the write has applied its change
/// by then, and completes as it would without the throw. A refused write
/// fails to its caller, changing nothing and notifying nothing. An update,
/// move or delete of an id that names neither an entry nor a live
/// occurrence of a held series fails with an [ArgumentError].
///
/// Every range is shown and every day read: [status] is ready, and [show],
/// [retry] and [prefetch] do nothing. The store is its entries' source,
/// changed through its writes, [entries] and [series], so [invalidate] and
/// [refresh] do nothing either, and it reports no stale day
/// ([notifyStaleDays]): its [isStale] answers false. It holds no
/// availability, so its [visitAvailability] visits nothing; a host on
/// in-memory entries gives an availability rule its availability as
/// values.
base class MemoryCalendarStore<T> extends CalendarStore<T> {
  /// A store holding [entries] and [series], each with an id no other of
  /// its kind has, each entry taken to the store's zone where it has one,
  /// and each series naming no zone held as naming the store's zone where
  /// it has one. An entry keeps no `CalendarEntry.occurrenceKey`.
  ///
  /// Throws an [ArgumentError] naming `series` for a series with no id or
  /// with a repeated one, and naming `entries` for an entry with no id,
  /// with a repeated one or with the id of an occurrence of one of
  /// [series] (`CalendarOccurrenceKey.entryId`), and for a time the zone
  /// cannot represent.
  MemoryCalendarStore({
    Iterable<CalendarEntry<T>> entries = const <Never>[],
    Iterable<CalendarSeries<T>> series = const <Never>[],
    this.onChanged,
    this.onSeriesChanged,
    super.hours,
    super.zone,
  }) {
    final held = _checkedSeries(series);
    _fill(_checked(entries, held.keys.toSet()));
    _series.addAll(held);
  }

  /// The days of a block the reads file occurrences by, a power of two so
  /// a day's block is its day number shifted right, which floors a
  /// negative day.
  static const int _blockDays = 32;

  /// The shift that takes a day number to its block's number.
  static const int _blockShift = 5;

  /// Receives each create, update, move and delete of an entry the store
  /// holds as an entry, after its listeners, and never a write of a
  /// series' occurrence, which [onSeriesChanged] receives as a change of
  /// its series: so what it reports is what [entries] takes back. A throw
  /// from it is reported through [FlutterError.reportError] and fails no
  /// write, which has applied its change by then.
  final CalendarEntryChanged<T>? onChanged;

  /// Receives each change of a held series a write makes, after its
  /// listeners and before [onChanged]: a write of an occurrence changes
  /// its series' own changes or cancellations. So what it reports is what
  /// [series] takes back. A throw from it is reported through
  /// [FlutterError.reportError] and fails no write, which has applied its
  /// change by then.
  final CalendarSeriesChanged<T>? onSeriesChanged;

  CalendarEntryIndex<T> _index = CalendarEntryIndex<T>(opensEveryDay: true);

  /// The series held, by id, in the order the store took them.
  final Map<String, CalendarSeries<T>> _series = <String, CalendarSeries<T>>{};

  /// The occurrences filed, on the store's clock: every occurrence with a
  /// part in a day of a block of [_filedBlocks], as its series makes it.
  final CalendarEntryIndex<T> _occurrences = CalendarEntryIndex<T>(
    opensEveryDay: true,
  );

  /// The numbers of the blocks whose occurrences [_occurrences] holds.
  final Set<int> _filedBlocks = <int>{};

  /// For each held series' id, the ids of its occurrences [_occurrences]
  /// holds.
  final Map<String, Set<String>> _filedIds = <String, Set<String>>{};

  /// The number of the next `entry-<n>` id [create] gives a draft with
  /// none, or a series write an entry it detaches; it only counts up.
  int _nextId = 1;

  /// The number of the next `series-<n>` id [createSeries] gives a series
  /// with none, or a split the series it adds; it only counts up.
  int _nextSeriesId = 1;

  /// Every entry the store holds as an entry, never an occurrence of a
  /// series, in no set order; unmodifiable.
  List<CalendarEntry<T>> get entries {
    return List<CalendarEntry<T>>.unmodifiable(_index.storedEntries);
  }

  /// Replaces every entry with [value], whose entries each have an id no
  /// other has, taken to the store's zone where it has one, and notifies
  /// once; calls no [onChanged]. An entry keeps no
  /// `CalendarEntry.occurrenceKey`. Throws an [ArgumentError] naming
  /// `entries`, changing nothing, for an entry with no id, with a repeated
  /// one or with the id of an occurrence of a held series, and for a time
  /// the zone cannot represent.
  set entries(Iterable<CalendarEntry<T>> value) {
    final checked = _checked(value, _series.keys.toSet());
    _index.clear();
    _fill(checked);
    notifyListeners();
  }

  /// Every series the store holds, in the order it took them; unmodifiable.
  List<CalendarSeries<T>> get series {
    return List<CalendarSeries<T>>.unmodifiable(_series.values);
  }

  /// Replaces every series with [value], whose series each have an id no
  /// other has, each naming no zone held as naming the store's zone where
  /// it has one, and notifies once; calls no [onSeriesChanged].
  ///
  /// Throws an [ArgumentError], changing nothing, naming `series` for a
  /// series with no id or with a repeated one, and naming `entries` where
  /// a held entry has the id of an occurrence of one of [value].
  set series(Iterable<CalendarSeries<T>> value) {
    final held = _checkedSeries(value);
    if (held.isNotEmpty) {
      final ids = held.keys.toSet();
      for (final entry in _index.storedEntries) {
        _checkNoOccurrenceId(entry.id!, ids);
      }
    }
    _series
      ..clear()
      ..addAll(held);
    _forgetOccurrences();
    notifyListeners();
  }

  /// True: the store may hold series, given to its constructor or
  /// [series] or stored by its series writes, whether or not it holds one
  /// now.
  @override
  bool get allowsSeries {
    return true;
  }

  /// The series [id] names as the store holds it, or null where it holds
  /// none of that id.
  @override
  CalendarSeries<T>? storedSeries(String id) {
    return _series[id];
  }

  /// [series] by id as the store holds them, once each id is checked to be
  /// there and unique.
  Map<String, CalendarSeries<T>> _checkedSeries(
    Iterable<CalendarSeries<T>> series,
  ) {
    final held = <String, CalendarSeries<T>>{};
    for (final one in series) {
      final id = one.id;
      if (id == null) {
        throw ArgumentError.value(one, "series", "A series has no id.");
      }
      if (held.containsKey(id)) {
        throw ArgumentError.value(id, "series", "Two series share an id.");
      }
      held[id] = _heldSeries(one);
    }
    return held;
  }

  /// [series] as the store holds it: naming the store's zone where it
  /// names none and the store has one, and else as it is, so a series
  /// keeps the clock it has when the store takes it.
  CalendarSeries<T> _heldSeries(CalendarSeries<T> series) {
    final zone = this.zone;
    if (series.zone != null || zone == null) {
      return series;
    }
    return series.copyWith(zone: zone);
  }

  /// [entries] as a list in the store's zone, without occurrence keys,
  /// once each id is checked to be there, unique and no occurrence's of
  /// the series [seriesIds] names.
  List<CalendarEntry<T>> _checked(
    Iterable<CalendarEntry<T>> entries,
    Set<String> seriesIds,
  ) {
    final list = List<CalendarEntry<T>>.of(entries);
    final ids = <String>{};
    for (var i = 0; i < list.length; i++) {
      final id = list[i].id;
      if (id == null) {
        throw ArgumentError.value(list[i], "entries", "An entry has no id.");
      }
      if (!ids.add(id)) {
        throw ArgumentError.value(id, "entries", "Two entries share an id.");
      }
      if (seriesIds.isNotEmpty) {
        _checkNoOccurrenceId(id, seriesIds);
      }
      list[i] = _plainEntryOf(zonedEntryOf(list[i], zone));
    }
    return list;
  }

  /// Throws an [ArgumentError] naming `entries` where [id] is the id of an
  /// occurrence of a series [seriesIds] names.
  void _checkNoOccurrenceId(String id, Set<String> seriesIds) {
    final key = occurrenceKeyOfId(id);
    if (key != null && seriesIds.contains(key.seriesId)) {
      throw ArgumentError.value(
        id,
        "entries",
        "An entry has the id of an occurrence of a held series.",
      );
    }
  }

  /// [entry] as the store holds an entry: without an occurrence key.
  CalendarEntry<T> _plainEntryOf(CalendarEntry<T> entry) {
    if (entry.occurrenceKey == null) {
      return entry;
    }
    return CalendarEntry<T>(
      id: entry.id,
      start: entry.start,
      end: entry.end,
      title: entry.title,
      color: entry.color,
      payload: entry.payload,
      isAllDay: entry.isAllDay,
      resources: entry.resources,
    );
  }

  void _fill(List<CalendarEntry<T>> entries) {
    for (final entry in entries) {
      _index.addIfAbsent(entry);
    }
    _index.open();
  }

  /// Drops every filed occurrence and block, so the reads file them anew.
  void _forgetOccurrences() {
    _occurrences.clear();
    _filedBlocks.clear();
    _filedIds.clear();
  }

  /// Files the occurrences of every held series over each block of
  /// [_blockDays] days from the day numbered [first]'s to [last]'s that is
  /// not filed: expands them, puts those [_occurrences] does not hold with
  /// one [CalendarEntryIndex.putAll], and only then marks the blocks filed,
  /// so a throw from a rule's hook leaves the blocks unfiled and the index
  /// as it was. Notifies nothing, and builds nothing where every block is
  /// filed.
  void _fileBlocks(int first, int last) {
    final lastBlock = last >> _blockShift;
    List<int>? unfiled;
    for (var block = first >> _blockShift; block <= lastBlock; block++) {
      if (!_filedBlocks.contains(block)) {
        (unfiled ??= <int>[]).add(block);
      }
    }
    if (unfiled == null) {
      return;
    }
    final found = <CalendarEntry<T>>[];
    final zone = this.zone;
    var runStart = 0;
    while (runStart < unfiled.length) {
      // A run of consecutive blocks expands as one range of days.
      var runEnd = runStart + 1;
      while (runEnd < unfiled.length &&
          unfiled[runEnd] == unfiled[runEnd - 1] + 1) {
        runEnd++;
      }
      final firstDay = unfiled[runStart] << _blockShift;
      final lastDay = (unfiled[runEnd - 1] << _blockShift) + _blockDays - 1;
      for (final series in _series.values) {
        for (final entry in occurrencesOverDays(
          series,
          firstDay,
          lastDay,
          zone,
        )) {
          if (_occurrences.stored(entry.id!) == null) {
            found.add(entry);
          }
        }
      }
      runStart = runEnd;
    }
    _occurrences.putAll(found);
    for (final entry in found) {
      (_filedIds[entry.occurrenceKey!.seriesId] ??= <String>{}).add(entry.id!);
    }
    for (final block in unfiled) {
      _filedBlocks.add(block);
      noteSeriesBlockFile();
    }
  }

  /// [entries] and [occurrences], each sorted by [compareCalendarEntries],
  /// merged in that order; one of them itself where the other is empty.
  List<CalendarShownEntry<T>> _merged(
    List<CalendarShownEntry<T>> entries,
    List<CalendarShownEntry<T>> occurrences,
  ) {
    if (occurrences.isEmpty) {
      return entries;
    }
    if (entries.isEmpty) {
      return occurrences;
    }
    final merged = <CalendarShownEntry<T>>[];
    var i = 0;
    var j = 0;
    while (i < entries.length && j < occurrences.length) {
      if (compareCalendarEntries(entries[i].entry, occurrences[j].entry) < 0) {
        merged.add(entries[i]);
        i++;
      } else {
        merged.add(occurrences[j]);
        j++;
      }
    }
    for (; i < entries.length; i++) {
      merged.add(entries[i]);
    }
    for (; j < occurrences.length; j++) {
      merged.add(occurrences[j]);
    }
    return merged;
  }

  /// Ready: every range is read.
  @override
  CalendarLoadStatus get status {
    return CalendarLoadStatus.ready;
  }

  /// Null: no read fails.
  @override
  Object? get loadError {
    return null;
  }

  /// Does nothing: every range shows. Throws an [ArgumentError] naming
  /// `last` for a [last] whose day comes before [first]'s, as
  /// [CalendarStore.show] does.
  @override
  void show(DateTime first, DateTime last) {
    checkShownRange(first, last);
  }

  /// Does nothing: no read fails. Throws an [ArgumentError] where one of
  /// [first] and [last] is given without the other, as
  /// [CalendarStore.retry] does.
  @override
  void retry([DateTime? first, DateTime? last]) {
    if ((first == null) != (last == null)) {
      throw ArgumentError("A retry takes both first and last, or neither.");
    }
  }

  /// Does nothing: every day is read.
  @override
  void prefetch(DateTime first, DateTime last) {}

  /// Does nothing: the store is its entries' source.
  @override
  void invalidate(DateTime first, DateTime last) {}

  /// Completes at once: the store is its entries' source.
  @override
  Future<void> refresh() {
    return Future<void>.value();
  }

  /// True: every day is read.
  @override
  bool isRead(DateTime day) {
    return true;
  }

  /// False: the store is its entries' source, so no day it answers can
  /// have changed elsewhere, and it reports no stale day.
  @override
  bool isStale(DateTime day) {
    return false;
  }

  /// False: no read fails.
  @override
  bool readFailed(DateTime day) {
    return false;
  }

  /// True: every range shows.
  @override
  bool isShown(DateTime first, DateTime last) {
    return true;
  }

  /// True: every range shows.
  @override
  bool isWithinShown(DateTime first, DateTime last) {
    return true;
  }

  /// The entries and the occurrences covering [day], in
  /// [compareCalendarEntries]'s order. Throws what a series' rule throws
  /// while the store files the occurrences of [day]'s block, filing none.
  @override
  List<CalendarShownEntry<T>> entriesOn(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    if (_series.isEmpty) {
      return _index.entriesOn(number);
    }
    _fileBlocks(number, number);
    return _merged(_index.entriesOn(number), _occurrences.entriesOn(number));
  }

  /// The entries and the occurrences with a part in a day from [first] to
  /// [last], each once, in [compareCalendarEntries]'s order. Throws what a
  /// series' rule throws while the store files the occurrences of those
  /// days' blocks, filing none.
  @override
  List<CalendarShownEntry<T>> entriesBetween(DateTime first, DateTime last) {
    final firstDay = CalendarDates.dayNumber(first);
    final lastDay = CalendarDates.dayNumber(last);
    if (_series.isEmpty) {
      return _index.entriesBetween(firstDay, lastDay);
    }
    _fileBlocks(firstDay, lastDay);
    return _merged(
      _index.entriesBetween(firstDay, lastDay),
      _occurrences.entriesBetween(firstDay, lastDay),
    );
  }

  /// Whether an entry or an occurrence covers [day]. Throws what a series'
  /// rule throws while the store files the occurrences of [day]'s block,
  /// filing none.
  @override
  bool dayHasShownEntries(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    if (_series.isEmpty) {
      return _index.hasShownOn(number);
    }
    _fileBlocks(number, number);
    return _index.hasShownOn(number) || _occurrences.hasShownOn(number);
  }

  /// Visits the entries, then the occurrences, booked on [resources] from
  /// the store's filings of each resource, examining none booked on none
  /// of them. Throws what a series' rule throws while the store files the
  /// occurrences of the days' blocks, filing none.
  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    if (_series.isEmpty) {
      return _index.visitBooked(resources, first, last, visit);
    }
    _fileBlocks(first, last);
    return _index.visitBooked(resources, first, last, visit) ||
        _occurrences.visitBooked(resources, first, last, visit);
  }

  /// Visits the entries, then the occurrences, shown over the days from
  /// [start]'s to the last of [start] to [end], whatever their resources,
  /// from the store's filings of each day. Throws what a series' rule
  /// throws while the store files the occurrences of the days' blocks,
  /// filing none.
  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    if (_series.isEmpty) {
      return _index.visitEntries(first, last, visit);
    }
    _fileBlocks(first, last);
    return _index.visitEntries(first, last, visit) ||
        _occurrences.visitEntries(first, last, visit);
  }

  /// False: every write applies within its call.
  @override
  bool isPending(String id) {
    return false;
  }

  /// The entry [id] names, or the occurrence of a held series it names
  /// (`CalendarOccurrenceKey.entryId`) on the store's clock, filed or not;
  /// null for any other id, a cancelled occurrence's included. Files
  /// nothing.
  @override
  CalendarEntry<T>? storedEntry(String id) {
    final stored = _index.stored(id);
    if (stored != null || _series.isEmpty) {
      return stored;
    }
    noteSeriesLookup();
    return _occurrences.stored(id) ?? _occurrenceOf(id);
  }

  /// The occurrence [id] names on the store's clock, worked out from its
  /// series: null where [id] names no live occurrence of a held series, or
  /// where the store's clock cannot hold it.
  CalendarEntry<T>? _occurrenceOf(String id) {
    final key = occurrenceKeyOfId(id);
    if (key == null) {
      return null;
    }
    final series = _series[key.seriesId];
    if (series == null) {
      return null;
    }
    return _onStoreClock(series.occurrenceOn(key.date));
  }

  /// [occurrence] on the store's clock; null for a null [occurrence] or
  /// one the clock cannot hold, such as an all-day date it skips whole.
  CalendarEntry<T>? _onStoreClock(CalendarEntry<T>? occurrence) {
    if (occurrence == null) {
      return null;
    }
    try {
      return zonedEntryOf(occurrence, zone);
    } on ArgumentError {
      return null;
    }
  }

  /// The held series and the original date of the occurrence [id] names
  /// (`CalendarOccurrenceKey.entryId`), made or not; null where it names
  /// no held series' occurrence.
  ({CalendarSeries<T> series, CalendarOccurrenceKey key})? _heldKeyOf(
    String id,
  ) {
    if (_series.isEmpty) {
      return null;
    }
    final key = occurrenceKeyOfId(id);
    if (key == null) {
      return null;
    }
    final series = _series[key.seriesId];
    return series == null ? null : (series: series, key: key);
  }

  /// The live occurrence [id] names, with its series and its original
  /// date, as the store shows it; throws an [ArgumentError] naming [name]
  /// where [id] names none.
  ({
    CalendarSeries<T> series,
    CalendarOccurrenceKey key,
    CalendarEntry<T> shown,
  })
  _liveOccurrence(String id, String name) {
    final held = _heldKeyOf(id);
    final shown = held == null ? null : storedEntry(id);
    if (held == null || shown == null) {
      throw ArgumentError.value(id, name, "No entry.");
    }
    return (series: held.series, key: held.key, shown: shown);
  }

  /// Stores [draft], taken to the store's zone where it has one, and
  /// completes with the stored entry: [draft] under its own id, or, when it
  /// has none, under the next `entry-<n>` no held entry has, counting from
  /// 1; an entry keeps no `CalendarEntry.occurrenceKey`. A draft whose id
  /// names a cancelled occurrence of a held series
  /// (`CalendarOccurrenceKey.entryId`) restores it instead, with the
  /// draft's fields that differ from the series' as its own, and completes
  /// with the occurrence. Fails with a [CalendarHoursException] for a draft
  /// outside [hours], and with an [ArgumentError] for one whose own id a
  /// held entry or a live occurrence has, or names a date its held series
  /// does not make, and for a time the zone cannot represent, changing
  /// nothing.
  @override
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft) async {
    final zoned = zonedEntryOf(draft, zone);
    // Held to the hours whatever held entry its id names: the exemption
    // [hoursRefusalOf] makes for a write keeping a stored entry's times is
    // for a write on that entry.
    if (!hours.holdsTimes(zoned.start, zoned.end, isAllDay: zoned.isAllDay)) {
      throw CalendarHoursException(
        hours: hours,
        start: zoned.start,
        end: zoned.end,
      );
    }
    var id = zoned.id;
    if (id != null && _index.stored(id) != null) {
      throw ArgumentError.value(id, "draft", "An entry has this id.");
    }
    final held = id == null ? null : _heldKeyOf(id);
    if (held != null) {
      final day = occurrenceKeyDay(held.key);
      if (!seriesMakesDay(held.series, day)) {
        throw ArgumentError.value(
          id,
          "draft",
          "The series makes no occurrence on this date.",
        );
      }
      if (!seriesCancelledDays(held.series).contains(day)) {
        throw ArgumentError.value(id, "draft", "An occurrence has this id.");
      }
      return _applyOccurrence(
        editOfOccurrence<T>(
          series: held.series,
          date: held.key.date,
          written: zoned,
        ),
        held.key,
        zoned,
      )!;
    }
    while (id == null) {
      final next = "entry-$_nextId";
      _nextId++;
      if (_index.stored(next) == null) {
        id = next;
      }
    }
    final created = _plainEntryOf(
      zoned.id == id ? zoned : zoned.copyWith(id: id),
    );
    _apply(null, created);
    return created;
  }

  /// Writes [entry], taken to the store's zone where it has one, over the
  /// stored entry its id names and completes with it; an entry keeps no
  /// `CalendarEntry.occurrenceKey`. Over a live occurrence of a held series
  /// the id names (`CalendarOccurrenceKey.entryId`), it records each field
  /// in which [entry] differs from the occurrence as the store shows it as
  /// the occurrence's own, dropping each own field equal to the series',
  /// and completes with the occurrence. Fails with an [ArgumentError] for
  /// an entry with no id or an id that names neither an entry nor a live
  /// occurrence and for a time the zone cannot represent, with a
  /// [CalendarHoursException] when [hoursRefusalOf] refuses it, and with
  /// what the payload's `==` throws, changing nothing.
  @override
  Future<CalendarEntry<T>> update(CalendarEntry<T> entry) async {
    final id = entry.id;
    if (id == null) {
      throw ArgumentError.value(id, "entry", "An update needs an id.");
    }
    final old = _index.stored(id);
    if (old == null) {
      return _writeOccurrence(_liveOccurrence(id, "entry"), entry);
    }
    final zoned = _plainEntryOf(zonedEntryOf(entry, zone));
    final refusal = hoursRefusalOf(zoned);
    if (refusal != null) {
      throw refusal;
    }
    _apply(old, zoned);
    return zoned;
  }

  /// Moves or resizes the stored entry to [requested], taken to the store's
  /// zone where it has one, and completes with it; a move onto another
  /// entry's time is applied, and an entry keeps no
  /// `CalendarEntry.occurrenceKey`. Over a live occurrence of a held series
  /// the id names (`CalendarOccurrenceKey.entryId`), it records the
  /// occurrence's own times, as [update] records its fields, and completes
  /// with the occurrence. Fails with an [ArgumentError] for an entry with
  /// no id or an id that names neither an entry nor a live occurrence and
  /// for a time the zone cannot represent, with a [CalendarHoursException]
  /// when [hoursRefusalOf] refuses it, and with what the payload's `==`
  /// throws, changing nothing.
  @override
  Future<CalendarEntry<T>> requestMove(CalendarEntry<T> requested) async {
    final id = requested.id;
    if (id == null) {
      throw ArgumentError.value(requested, "requested", "A move needs an id.");
    }
    final old = _index.stored(id);
    if (old == null) {
      return _writeOccurrence(_liveOccurrence(id, "id"), requested);
    }
    final zoned = _plainEntryOf(zonedEntryOf(requested, zone));
    final refusal = hoursRefusalOf(zoned);
    if (refusal != null) {
      throw refusal;
    }
    _apply(old, zoned);
    return zoned;
  }

  /// Deletes the entry [id], or cancels the live occurrence of a held
  /// series it names (`CalendarOccurrenceKey.entryId`), and completes.
  /// Fails with an [ArgumentError], changing nothing, when [id] names
  /// neither.
  @override
  Future<void> requestDelete(String id) async {
    final old = _index.stored(id);
    if (old == null) {
      final occurrence = _liveOccurrence(id, "id");
      _applyOccurrence(
        editOfOccurrence<T>(
          series: occurrence.series,
          date: occurrence.key.date,
          shown: occurrence.shown,
        ),
        occurrence.key,
        null,
      );
      return;
    }
    _index.forget(id);
    notifyListeners();
    _reportChange(old, null);
  }

  /// Puts the entries under [next]'s clock, refusing a time it cannot
  /// represent before anything changes, and answers the function that puts
  /// them in place, drops the filed occurrences so the reads file them
  /// under [next]'s clock, and notifies. Each held series keeps its clock.
  @override
  VoidCallback prepareZone(Location? next) {
    final refiled = _index.refiled((entry) {
      return zonedEntryOf(entry, next);
    });
    return () {
      _index = refiled;
      _forgetOccurrences();
      notifyListeners();
    };
  }

  /// Writes [written] over [occurrence], held to the hours as an entry
  /// is, and answers the occurrence as the store then shows it.
  CalendarEntry<T> _writeOccurrence(
    ({
      CalendarSeries<T> series,
      CalendarOccurrenceKey key,
      CalendarEntry<T> shown,
    })
    occurrence,
    CalendarEntry<T> written,
  ) {
    final zoned = zonedEntryOf(written, zone);
    final refusal = hoursRefusalOf(zoned);
    if (refusal != null) {
      throw refusal;
    }
    return _applyOccurrence(
      editOfOccurrence<T>(
        series: occurrence.series,
        date: occurrence.key.date,
        shown: occurrence.shown,
        written: zoned,
      ),
      occurrence.key,
      zoned,
    )!;
  }

  /// Applies [edit], a write of the occurrence [key] names alone
  /// ([_applyEdit]), and answers the occurrence as the store then shows it,
  /// or [written] where the store's clock cannot hold it, and null where
  /// the edit cancels it.
  CalendarEntry<T>? _applyOccurrence(
    SeriesEdit<T> edit,
    CalendarOccurrenceKey key,
    CalendarEntry<T>? written,
  ) {
    _applyEdit(edit);
    final occurrence = _occurrences.stored(key.entryId);
    return occurrence ?? (written == null ? null : _plainEntryOf(written));
  }

  /// Applies [edit], computed and checked: works out every occurrence it
  /// files again before anything changes, so a throw from a rule's hook
  /// leaves the store as it was; then holds its series, forgets the
  /// filings of the series it replaces or removes and files their
  /// occurrences again over the filed blocks, or for a write of one
  /// occurrence ([SeriesEdit.onlyDate]) that occurrence alone, keeping the
  /// series' other filed occurrences as they are, and holds its detached
  /// entries. Then notifies once, and reports each series it changes, in
  /// date order, through [onSeriesChanged], then each entry it detaches
  /// through [onChanged].
  void _applyEdit(SeriesEdit<T> edit) {
    final only = edit.onlyDate;
    final zone = this.zone;
    final refiled = <CalendarEntry<T>>[];
    final forgotten = <String>[];
    if (only != null) {
      final after = edit.parts.single.after!;
      final occurrence = _onStoreClock(after.occurrenceOn(only));
      forgotten.add(
        CalendarOccurrenceKey(seriesId: after.id!, date: only).entryId,
      );
      if (occurrence != null) {
        refiled.add(occurrence);
      }
    } else {
      final runs = _filedRuns();
      for (final part in edit.parts) {
        final before = part.before;
        if (before != null) {
          forgotten.addAll(_filedIds[before.id!] ?? const <String>{});
        }
        final after = part.after;
        if (after == null) {
          continue;
        }
        for (final (:first, :last) in runs) {
          refiled.addAll(occurrencesOverDays(after, first, last, zone));
        }
      }
    }
    for (final part in edit.parts) {
      final before = part.before;
      final after = part.after;
      if (before != null && (after == null || after.id != before.id)) {
        _series.remove(before.id);
        _filedIds.remove(before.id);
      }
      if (after != null) {
        _series[after.id!] = after;
      }
    }
    for (final id in forgotten) {
      _occurrences.forget(id);
      final key = occurrenceKeyOfId(id);
      if (key != null) {
        _filedIds[key.seriesId]?.remove(id);
      }
    }
    _occurrences.putAll(refiled);
    for (final entry in refiled) {
      (_filedIds[entry.occurrenceKey!.seriesId] ??= <String>{}).add(entry.id!);
    }
    for (final entry in edit.detached) {
      _index.put(entry);
    }
    notifyListeners();
    for (final part in edit.parts) {
      _reportSeriesChange(part.before, part.after);
    }
    for (final entry in edit.detached) {
      _reportChange(null, entry);
    }
  }

  /// The runs of consecutive filed blocks, each as its first and last day
  /// numbers, in order.
  List<({int first, int last})> _filedRuns() {
    final blocks = _filedBlocks.toList()..sort();
    final runs = <({int first, int last})>[];
    var index = 0;
    while (index < blocks.length) {
      var end = index + 1;
      while (end < blocks.length && blocks[end] == blocks[end - 1] + 1) {
        end++;
      }
      runs.add((
        first: blocks[index] << _blockShift,
        last: (blocks[end - 1] << _blockShift) + _blockDays - 1,
      ));
      index = end;
    }
    return runs;
  }

  /// Throws an [ArgumentError] naming `rules` where [rules]' current time
  /// is not on the store's clock: a `TZDateTime` of its zone, or a plain
  /// time where it has none.
  void _checkRulesClock(CalendarSeriesRules<T> rules) {
    if (zoneOf(rules.now.time) != zone) {
      throw ArgumentError.value(
        rules,
        "rules",
        "A series write's current time is on the store's clock",
      );
    }
  }

  /// The refusal of a scoped write on [occurrence] that the history lock's
  /// [boundary] leaves no date of its series open to, where it does.
  CalendarSeriesRefusedException? _lockedWhole(
    ({
      CalendarSeries<T> series,
      CalendarOccurrenceKey key,
      CalendarEntry<T> shown,
    })
    occurrence,
    DateTime? boundary,
  ) {
    if (boundary == null ||
        lockStartDayOf(occurrence.series, boundary) != null) {
      return null;
    }
    return CalendarSeriesRefusedException(<CalendarOccurrenceCheck>[
      CalendarOccurrenceCheck(
        key: occurrence.key,
        start: occurrence.shown.start,
        end: occurrence.shown.end,
        problems: const <CalendarScheduleProblem>[CalendarScheduleLocked()],
      ),
    ]);
  }

  /// Checks [edit] under [rules] over the store as it would leave it,
  /// throwing a [CalendarSeriesRefusedException] where the check refuses an
  /// occurrence, and else applies it; answers the checks with warnings.
  List<CalendarOccurrenceCheck> _checkAndApply(
    SeriesEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) {
    final changed = <String>{
      for (final part in edit.parts)
        if (part.before != null) part.before!.id!,
    };
    final checks = checkSeriesEdit<T>(
      edit: edit,
      rules: rules,
      store: this,
      entries: _index,
      unchanged: <CalendarSeries<T>>[
        for (final series in _series.values)
          if (!changed.contains(series.id)) series,
      ],
    );
    if (checks.refused.isNotEmpty) {
      throw CalendarSeriesRefusedException(checks.refused);
    }
    _applyEdit(edit);
    return checks.warned;
  }

  /// Stores [series], naming it the next `series-<n>` no held series has,
  /// counting from 1, where it has no id, and holding it as naming the
  /// store's zone where it names none and the store has one; checks each
  /// occurrence it writes under [rules] over their horizon
  /// ([CalendarSeriesRules.horizonDays]) and completes with it, notifying
  /// once and reporting it through [onSeriesChanged].
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming the occurrences
  /// the check refuses, and with an [ArgumentError] naming `series` for an
  /// id a held series has, or one whose occurrences' ids a held entry has,
  /// and naming `rules` where its current time is not on the store's clock,
  /// changing nothing and notifying nothing.
  @override
  Future<CalendarSeriesWrite<T>> createSeries(
    CalendarSeries<T> series,
    CalendarSeriesRules<T> rules,
  ) async {
    _checkRulesClock(rules);
    final ids = _SeriesIds<T>(_series, _index, _nextSeriesId);
    final given = series.id;
    if (given != null && ids.takes(given)) {
      throw ArgumentError.value(
        given,
        "series",
        _series.containsKey(given)
            ? "A series has this id."
            : "An entry has the id of an occurrence of this series.",
      );
    }
    final id = given ?? ids.take();
    final held = _heldSeries(
      series.id == id ? series : series.copyWith(id: id),
    );
    final edit = SeriesEdit<T>(
      parts: <SeriesEditPart<T>>[
        seriesEditPartOf<T>(before: null, after: held, origin: null, delta: 0),
      ],
    );
    final warned = _checkAndApply(edit, rules);
    _nextSeriesId = ids.next;
    return _writeOf(edit, warned);
  }

  /// Writes [edit] over the live occurrence of a held series its entry's id
  /// names and those its scope reaches: with
  /// [CalendarEditScope.thisOccurrence] as [update] does; otherwise in
  /// place from the series' first date, and else ending the series before
  /// the edit's first date and adding a series from it under the next
  /// `series-<n>`, from the later of the occurrence's date, or the series'
  /// first for [CalendarEditScope.all], and the first date the history
  /// lock leaves open. Own changes move with the series' dates, and one
  /// with times on a date the changed series no longer makes becomes a
  /// plain entry under the next `entry-<n>`. Checks each occurrence it
  /// writes under [rules] over their horizon, and completes with each
  /// series it stored, changed or ended and the checks with warnings,
  /// notifying once, then reporting each series through [onSeriesChanged]
  /// and each entry it detaches through [onChanged].
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming the occurrences
  /// the check refuses, or the edited occurrence as
  /// [CalendarScheduleLocked] where the history lock leaves no date of its
  /// series open; with an [ArgumentError] naming `edit` for an id that
  /// names no live occurrence of a held series, naming `rule` where the
  /// series' rule, given or moved, does not make its new first date or
  /// cannot move, and naming `rules` where its current time is not on the
  /// store's clock; and with what the payload's `==` throws, changing
  /// nothing and notifying nothing.
  @override
  Future<CalendarSeriesWrite<T>> updateOccurrences(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) async {
    _checkRulesClock(rules);
    final occurrence = _liveOccurrence(edit.entry.id!, "edit");
    final SeriesEdit<T> seriesEdit;
    final seriesIds = _SeriesIds<T>(_series, _index, _nextSeriesId);
    var nextEntryId = _nextId;
    if (edit.scope == CalendarEditScope.thisOccurrence) {
      seriesEdit = editOfOccurrence<T>(
        series: occurrence.series,
        date: occurrence.key.date,
        shown: occurrence.shown,
        written: zonedEntryOf(edit.entry, zone),
      );
    } else {
      final boundary = lockBoundaryOf<T>(rules.editRules, rules.now);
      final locked = _lockedWhole(occurrence, boundary);
      if (locked != null) {
        throw locked;
      }
      final detachedIds = <String>{};
      seriesEdit = editOfOccurrences<T>(
        series: occurrence.series,
        shown: occurrence.shown,
        edit: edit,
        boundary: boundary,
        nextSeriesId: seriesIds.take,
        nextEntryId: () {
          while (true) {
            final next = "entry-$nextEntryId";
            nextEntryId++;
            if (_index.stored(next) == null && detachedIds.add(next)) {
              return next;
            }
          }
        },
        zone: zone,
      );
    }
    final warned = _checkAndApply(seriesEdit, rules);
    _nextSeriesId = seriesIds.next;
    _nextId = nextEntryId;
    return _writeOf(seriesEdit, warned);
  }

  /// Deletes the live occurrence of a held series [delete]'s id names and
  /// those its scope reaches: with [CalendarEditScope.thisOccurrence] it
  /// cancels the occurrence, as [requestDelete] does; otherwise, from the
  /// later of the occurrence's date, or the series' first for
  /// [CalendarEditScope.all], and the first date the history lock leaves
  /// open, it removes the series where that is its first date and ends it
  /// on the date before otherwise. Asks [rules]' policy whether each
  /// occurrence it removes that the horizon reaches may be deleted
  /// (`CalendarEditPolicy.mayDelete`), and completes with each series it
  /// changed or ended in [CalendarSeriesWrite.series] and each it removed
  /// in [CalendarSeriesWrite.removed], notifying once, then reporting each
  /// series through [onSeriesChanged].
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming each occurrence
  /// the policy refuses, or the occurrence where the history lock leaves no
  /// date of its series open, as [CalendarScheduleLocked], with an
  /// [ArgumentError] naming `delete` for an id that names no live
  /// occurrence of a held series and naming `rules` where its current time
  /// is not on the store's clock, changing nothing and notifying nothing.
  @override
  Future<CalendarSeriesWrite<T>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) async {
    _checkRulesClock(rules);
    final scope = delete.scope;
    final occurrence = _liveOccurrence(delete.id, "delete");
    DateTime? boundary;
    if (scope != CalendarEditScope.thisOccurrence) {
      boundary = lockBoundaryOf<T>(rules.editRules, rules.now);
      final locked = _lockedWhole(occurrence, boundary);
      if (locked != null) {
        throw locked;
      }
    }
    final seriesEdit = deleteOfOccurrences<T>(
      series: occurrence.series,
      date: occurrence.key.date,
      scope: scope,
      boundary: boundary,
    );
    final warned = _checkAndApply(seriesEdit, rules);
    return _writeOf(seriesEdit, warned);
  }

  /// What [edit] stored, as a series write completes with it: each series
  /// it stores, changes or ends, as stored, each it removes whole, as held
  /// before it, and the checks [warned] of.
  CalendarSeriesWrite<T> _writeOf(
    SeriesEdit<T> edit,
    List<CalendarOccurrenceCheck> warned,
  ) {
    return CalendarSeriesWrite<T>(
      series: <CalendarSeries<T>>[for (final part in edit.parts) ?part.after],
      removed: <CalendarSeries<T>>[
        for (final part in edit.parts)
          if (part.after == null) ?part.before,
      ],
      warnings: warned,
    );
  }

  /// Stores [entry] in place of [old], notifies, then reports the change.
  void _apply(CalendarEntry<T>? old, CalendarEntry<T> entry) {
    _index.put(entry);
    notifyListeners();
    _reportChange(old, entry);
  }

  /// Calls [onChanged] with [old] and [entry], once the change is applied
  /// and the listeners notified. A throw from it is reported through
  /// [FlutterError.reportError], as the store reports a listener's
  /// ([CalendarStore.addListener]), rather than fail a write that applied
  /// its change.
  void _reportChange(CalendarEntry<T>? old, CalendarEntry<T>? entry) {
    final onChanged = this.onChanged;
    if (onChanged == null) {
      return;
    }
    try {
      onChanged(old, entry);
    } on Object catch (exception, stack) {
      _reportCallbackError(exception, stack, "onChanged");
    }
  }

  /// Calls [onSeriesChanged] with [old] and [series], once the change is
  /// applied and the listeners notified, reporting its throw as
  /// [_reportChange] does.
  void _reportSeriesChange(CalendarSeries<T>? old, CalendarSeries<T>? series) {
    final onSeriesChanged = this.onSeriesChanged;
    if (onSeriesChanged == null) {
      return;
    }
    try {
      onSeriesChanged(old, series);
    } on Object catch (exception, stack) {
      _reportCallbackError(exception, stack, "onSeriesChanged");
    }
  }

  /// Reports [exception], thrown by the callback [name], through
  /// [FlutterError.reportError].
  void _reportCallbackError(Object exception, StackTrace stack, String name) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: exception,
        stack: stack,
        library: "widgets_extended calendar",
        context: ErrorDescription(
          "while calling the $name of a MemoryCalendarStore",
        ),
      ),
    );
  }
}

/// The ids a series write may give a series it adds: `series-<n>`,
/// counting from [next], skipping each id a held series has or a held
/// entry's id names as an occurrence's (`CalendarOccurrenceKey.entryId`),
/// so no id a write gives names two entries. The store takes [next] back
/// once the write is applied, so a refused write uses up no number.
final class _SeriesIds<T> {
  _SeriesIds(this._series, this._entries, this.next);

  final Map<String, CalendarSeries<T>> _series;
  final CalendarEntryIndex<T> _entries;

  /// The number of the next `series-<n>` id [take] tries.
  int next;

  /// The series ids held entries' ids name as occurrences', read once, at
  /// the first id a held series does not take.
  late final Set<String> _namedByEntries = <String>{
    for (final entry in _entries.storedEntries)
      if (occurrenceKeyOfId(entry.id!) case final key?) key.seriesId,
  };

  /// Whether [id] is taken: a held series has it, or a held entry's id
  /// names an occurrence of a series of that id.
  bool takes(String id) {
    return _series.containsKey(id) || _namedByEntries.contains(id);
  }

  /// The next `series-<n>` id from [next] that is not taken, counting
  /// [next] past it.
  String take() {
    while (true) {
      final id = "series-$next";
      next++;
      if (!takes(id)) {
        return id;
      }
    }
  }
}
