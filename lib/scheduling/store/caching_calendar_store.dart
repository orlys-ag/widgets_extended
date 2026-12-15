/// The store that reads through a data source by days and caches what it
/// read.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_data_source.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_resource.dart';
import '../entries/calendar_series.dart';
import '../policy/schedule_problem.dart';
import 'calendar_series_write.dart';
import 'calendar_store.dart';
import 'held_availability.dart';
import 'series_check.dart';
import 'series_edits.dart';
import 'series_writes.dart';

/// The held entries the test of the records a read leaves unanswered has
/// examined, in a debug build. Tests read differences.
int debugUnansweredRecordExamineCount = 0;

/// Adds one to [debugUnansweredRecordExamineCount] in a debug build.
void noteUnansweredRecordExamine() {
  assert(() {
    debugUnansweredRecordExamineCount++;
    return true;
  }());
}

/// The blocks a caching store has derived a series' owed value over, one
/// per value, in a debug build. Tests read differences.
int debugSeriesDerivationCount = 0;

/// Adds one to [debugSeriesDerivationCount] in a debug build.
void noteSeriesDerivation() {
  assert(() {
    debugSeriesDerivationCount++;
    return true;
  }());
}

/// The blocks a caching store's reads have looked up to find the owed
/// values not yet derived there, and the owed series it has tested at each
/// block it found below them, in a debug build. Tests read differences.
int debugSeriesBlockExamineCount = 0;

/// Adds one to [debugSeriesBlockExamineCount] in a debug build.
void noteSeriesBlockExamine() {
  assert(() {
    debugSeriesBlockExamineCount++;
    return true;
  }());
}

/// The owed values a caching store has kept unworked, after a read replaced
/// them, for the reads and writes sent before that read, in a debug build.
/// Tests read differences.
int debugSupersededValueCount = 0;

/// Adds one to [debugSupersededValueCount] in a debug build.
void noteSupersededValue() {
  assert(() {
    debugSupersededValueCount++;
    return true;
  }());
}

/// The decisions a caching store has replayed from a replaced value, for a
/// comparison of one id by a read or a write sent before the replacement,
/// and for a zone change made while such a write is in flight, in a debug
/// build. Tests read differences.
int debugSupersededReplayCount = 0;

/// Adds one to [debugSupersededReplayCount] in a debug build.
void noteSupersededReplay() {
  assert(() {
    debugSupersededReplayCount++;
    return true;
  }());
}

/// One read in flight, over the store's own [CalendarDates.dayNumber]s
/// [first] to [last], on the clock the store reads: a
/// [CalendarZonedDataSource] is asked for those days, and a
/// [CalendarDataSource] for the device days covering them
/// ([_StoreSource.readOf]).
class _Read {
  _Read(this.first, this.last, this.sentAt, this.done);

  /// The series checks and the writes of a series waiting on the read,
  /// completed as it answers and failed with its error as it fails, or
  /// with a [StateError] at a zone change or [CachingCalendarStore.dispose];
  /// null while none waits.
  List<Completer<void>>? checks;

  final int first;
  final int last;

  /// The store's clock when the read was sent.
  final int sentAt;

  /// The refresh that waits on the read, if any.
  final Completer<void>? done;

  /// The store's clock when a [CachingCalendarStore.show], a
  /// [CachingCalendarStore.retry] or a [CachingCalendarStore.refresh] last
  /// sent the read or took it over as its own; 0 while none has.
  int requestedAt = 0;

  /// Whether a zone change has marked this read, sent under another zone,
  /// so its answer or failure applies nothing and completes nothing.
  bool stale = false;

  /// The span of the read's days announced changed while it was in flight,
  /// and the clock of the latest such change; [changedAt] is 0 while none
  /// is.
  int changedFirst = 0;
  int changedLast = 0;
  int changedAt = 0;

  /// Whether the read covers [first] to [last].
  bool covers(int first, int last) {
    return this.first <= first && this.last >= last;
  }

  /// Records a change at the clock [at] on its days [first] to [last].
  void markChanged(int first, int last, int at) {
    if (changedAt == 0) {
      changedFirst = first;
      changedLast = last;
    } else {
      changedFirst = math.min(changedFirst, first);
      changedLast = math.max(changedLast, last);
    }
    changedAt = math.max(changedAt, at);
  }
}

/// What last set or removed an entry, while a read or a write is in flight
/// ([CachingCalendarStore._setTime]).
@immutable
class _EntryTime {
  const _EntryTime(
    this.at, {
    this.forgottenBy,
    this.checksReadsAfter,
    this.beneath,
  });

  /// The store's clock of what last set or removed the entry: a read's
  /// send, a confirmed write or an announced change.
  final int at;

  /// The read whose answer removed the entry, where that is what [at]
  /// stamps.
  final _Read? forgottenBy;

  /// Where [at] stamps a write's answer, the store's clock after which a
  /// read sent before [at] is checked against the entry the store holds:
  /// the write's send where the store holds the answer, and otherwise the
  /// later of that and the clock of what set the entry it kept.
  final int? checksReadsAfter;

  /// Where [forgottenBy] removed the entry, the latest stamp before that
  /// removal of what else set or removed it: a read sent before it that
  /// answers the entry is still superseded by that stamp, or checked
  /// against it, as before the removal. Never itself a removal by a read,
  /// so no chain runs deeper than one.
  final _EntryTime? beneath;
}

/// A throw a derivation met ([CachingCalendarStore._derive]), which its
/// caller reports once its derivations are done: an expansion's, or a
/// comparison's where [comparing].
typedef _DerivationError = ({
  Object exception,
  StackTrace stack,
  bool comparing,
});

/// The value a series owes, expanded over a run of the days a read opens
/// holding its first or last day, from the run's first day to [last]: what
/// it [made], or its [failure], kept unreported for the test of the
/// records the read leaves unanswered
/// ([CachingCalendarStore._deriveOpenedEdges]).
typedef _EdgeExpansion<T> = ({
  int last,
  List<CalendarEntry<T>> made,
  ({Object exception, StackTrace stack})? failure,
});

/// The failure that marked a day [CachingCalendarStore.readFailed]: the
/// [error] the read failed with, and the [order] of that failure among the
/// store's failed reads.
typedef _Mark = ({Object error, int order});

/// A read day.
class _Day {
  _Day(this.shownAt, this.filledAt, {this.readOrder = 0, this.openedOrder = 0});

  /// The count of [CachingCalendarStore.show] calls made when the day was
  /// first read.
  final int shownAt;

  /// The [CachingCalendarStore._dayOrder] of the read that first filled the
  /// day; 0 for a day a zone change re-keyed.
  final int readOrder;

  /// The [CachingCalendarStore._dayOrder] of the read that opened the day;
  /// 0 where the day was open before that read filled it, as a day a zone
  /// change left open is, and for a day a zone change re-keyed.
  final int openedOrder;

  /// The store's clock when the read that last filled the day was sent.
  int filledAt;

  /// The store's clock when a change on the day was last announced; 0
  /// while none is.
  int changedAt = 0;

  /// The clock of the latest drop of a series' occurrences on the day, or
  /// of a series value withheld there; 0 while none is. While it is later
  /// than [filledAt] the store holds less there than a read answered, and
  /// a write of a series reads the day again before it decides.
  int droppedAt = 0;
}

/// The calls a read sends: [entries], [availability] where the source
/// answers availability, and [series] where it answers series, each
/// closing over the days the read asks for.
typedef _SourceCalls<T> = ({
  Future<List<CalendarEntry<T>>> Function() entries,
  Future<CalendarSourceAvailability> Function()? availability,
  Future<List<CalendarSeries<T>>> Function()? series,
});

/// A series' record ([CachingCalendarStore._series]): its value; [at], the
/// store's clock of what last set it; and [takenAt], the [at] of the set
/// that took it where the store held no record of the series, which every
/// later set keeps.
typedef _SeriesRecord<T> = ({CalendarSeries<T> value, int at, int takenAt});

/// What last set or removed a series while anything is in flight
/// ([CachingCalendarStore._seriesTimes]): its [value], null for a removal,
/// the clock [at], and where it stamps a write's answer, the clock after
/// which a read sent before [at] is checked against it.
typedef _SeriesTime<T> = ({
  CalendarSeries<T>? value,
  int at,
  int? checksReadsAfter,
});

/// A write of a series in flight on a series
/// ([CachingCalendarStore._seriesLocks]): the id the refusal of another
/// write on the series names, the occurrence the write names or, for a
/// create of a series under a given id, that id; and the clock its source
/// write was sent at, null until it is sent.
typedef _SeriesLock = ({String named, int? sentAt});

/// What a read's answer does to the series a store over a series source
/// holds, worked out before anything of the answer is applied
/// ([CachingCalendarStore._seriesAnswerOf]).
final class _SeriesAnswer<T> {
  /// The occurrences of each series the read takes, over its days on the
  /// store's clock, each with the clock of the value it comes from: the
  /// read's send for a value the read answered, and the clock of the later
  /// value it takes in that value's place
  /// ([CachingCalendarStore._laterSeriesTime]). Each is applied with the
  /// read's entries by the read's per-id rules, at that clock.
  final List<({CalendarEntry<T> occurrence, int at})> occurrences =
      <({CalendarEntry<T> occurrence, int at})>[];

  /// The records the read sets once applied, by series id: each value with
  /// the clock it is set at ([CachingCalendarStore._setRecord]).
  final Map<String, ({CalendarSeries<T> value, int at})> records =
      <String, ({CalendarSeries<T> value, int at})>{};

  /// The series whose records the read drops, by id: true where a value
  /// it found out of date drops it, whose days' mark is the store's clock
  /// as the answer is applied, and false where it left the series out,
  /// whose mark is the read's send
  /// ([CachingCalendarStore._testUnansweredRecords]).
  final Map<String, bool> dropped = <String, bool>{};

  /// The series the read answered or that took a later value in place of
  /// its answer, by id: every other record older than the read's send is
  /// one it left unanswered.
  final Set<String> taken = <String>{};

  /// The series whose occurrences the read takes from the record's value
  /// or a value `==` to it, by id: each such occurrence is the record's
  /// own of its date ([CachingCalendarStore._stored]).
  final Set<String> recorded = <String>{};

  /// The values the read answered that a read sent later showed out of
  /// date, by series id: each value's occurrences over the read's days.
  final Map<String, List<CalendarEntry<T>>> withheld =
      <String, List<CalendarEntry<T>>>{};

  /// The values the read sets otherwise than `==` to the record, or with
  /// no record, which it leaves owed over the other blocks holding an open
  /// day ([CachingCalendarStore._oweSeries]), by series id: the runs of
  /// the read days later reads filled over which its expansion threw.
  final Map<String, List<({int first, int last})>> owed =
      <String, List<({int first, int last})>>{};

  /// The series whose write's answer, which the read is checked against,
  /// the read contradicts, by id: the value the read answered, or none
  /// where it left the series out
  /// ([CachingCalendarStore._markContestedSeries]).
  final Map<String, List<CalendarSeries<T>>> contradicted =
      <String, List<CalendarSeries<T>>>{};

  /// Adds [made] to [occurrences], each at the clock [at] of the value
  /// that made it.
  void addOccurrences(List<CalendarEntry<T>> made, int at) {
    for (final occurrence in made) {
      occurrences.add((occurrence: occurrence, at: at));
    }
  }
}

/// A value a read set as a series' record otherwise than `==` to it, which
/// the store applies over each block of 32 days holding an open day
/// outside the read's days the first time it derives that block
/// ([CachingCalendarStore._derive]) while the value is owed; and, once a
/// later read replaces it or it is worked out while its series keeps
/// replaced values, one of those values ([_Superseded]).
final class _OwedValue<T> {
  _OwedValue({
    required this.value,
    required this.at,
    required this.first,
    required this.last,
    required this.number,
    required this.markAt,
    required this.stamps,
    required this.prunes,
    required this.failed,
    required this.kept,
  });

  /// The value the owing read set.
  final CalendarSeries<T> value;

  /// The owing read's send, the clock the value's puts and forgets are
  /// stamped at.
  final int at;

  /// The owing read's days, over which the read applied the value itself.
  final int first;
  final int last;

  /// The value's number, counted up by each value the store owes
  /// ([CachingCalendarStore._owedCount]).
  final int number;

  /// The tick reserved at the owing read's apply, at which the read days
  /// of the runs a derivation's expansion throws over are marked changed.
  final int markAt;

  /// Whether a read or a write was in flight at the owing read's apply, so
  /// the read would have stamped what it put and forgot.
  final bool stamps;

  /// [CachingCalendarStore._entryTimePrunes] at the owing read's apply: a
  /// stamp set then still stands while it is unchanged.
  final int prunes;

  /// The runs of days over which an expansion of [value] threw, which hold
  /// none of the series' occurrences but those another run makes and
  /// which no derivation expands again.
  final List<({int first, int last})> failed;

  /// The ids no derivation of the value resolves: the owing read's
  /// own occurrences of the series, and those a stamp later than [at]
  /// held at its apply.
  final Set<String> kept;

  /// The blocks derived for the value: those a derivation of it
  /// reached, and the blocks of the owing read's days holding no open day
  /// outside them.
  final Set<int> derived = <int>{};

  /// The blocks still to derive for the value.
  int pending = 0;

  /// What the value is among its series' kept values ([_Superseded.values]):
  /// [_KeptKind.replaced] where a later read replaced it while it was owed,
  /// and [_KeptKind.worked] where it was worked out, or its read left no
  /// block pending, while its series kept replaced values.
  _KeptKind kind = _KeptKind.replaced;

  /// The send of the read that answered the series otherwise after this
  /// value, null while the value is its series' newest.
  int? successorAt;

  /// [CachingCalendarStore._dayOrder] before the apply of the read that
  /// replaced the value, as of which its replay reads the days open and
  /// read and the blocks pending for it.
  int order = 0;

  /// Whether the stamps the value's derivations would set stood when it
  /// was replaced or worked out: [stamps], with no prune since its apply.
  bool stood = false;

  /// A replaced value's occurrence of each id's date its replay asked for,
  /// on the store's clock, or whether the lookup threw
  /// ([CachingCalendarStore._replay]).
  final Map<String, ({CalendarEntry<T>? occurrence, bool threw})> lookups =
      <String, ({CalendarEntry<T>? occurrence, bool threw})>{};

  /// A replaced value's expansion of each block its replay or a zone
  /// change's materialization expanded, over the block's open days at its
  /// [order] outside its own days and [failed], or for a value a zone
  /// change carried over the old block's days of [_OldClock.open] on the
  /// old clock: the occurrences it [made], and the runs over which it
  /// [threw].
  final Map<int, _BlockExpansion<T>> expansions = <int, _BlockExpansion<T>>{};

  /// The clock a zone change carried the value from, on which its owing
  /// read's days, its [failed] runs and its blocks are numbered; null for
  /// a value owed on the store's own clock.
  _OldClock? old;
}

/// The clock a zone change made with nothing in flight carried an owed
/// value from ([_OwedValue.old]): the zone before the change, and as they
/// stood on its clock the runs of the [open] days and of the [read] days,
/// and the blocks of 32 of its days still [pending] for the value. Each
/// derivation of the value decides those old blocks as that zone change
/// would have before it refiled, in the order of [pending].
final class _OldClock {
  _OldClock({
    required this.zone,
    required this.open,
    required this.read,
    required this.pending,
  });

  /// The store's zone before the change.
  final Location? zone;

  /// The runs of the days open before the change, on [zone]'s clock.
  final List<({int first, int last})> open;

  /// The runs of the days read before the change, on [zone]'s clock.
  final List<({int first, int last})> read;

  /// The old blocks pending for the value at the change, in the order the
  /// store marked them, each leaving as a derivation decides it; frozen
  /// once a later read replaces the value.
  final List<int> pending;
}

/// What a zone change builds before its commit
/// ([CachingCalendarStore._zoneTail]): the refiled [index], the days [read]
/// under the new zone, each new day's latest drop in [dropped], the spans
/// [others] to read again, and the old clock of each owed value it
/// [carried], by series id.
typedef _ZoneTail<T> = ({
  CalendarEntryIndex<T> index,
  Set<int> read,
  Map<int, int> dropped,
  List<({int first, int last})> others,
  Map<String, _OldClock> carried,
});

/// A replaced value's expansion of one block ([_OwedValue.expansions]).
typedef _BlockExpansion<T> = ({
  List<CalendarEntry<T>> made,
  List<({int first, int last})> threw,
});

/// A span of instants an occurrence's entry held or would hold, in a
/// replay ([CachingCalendarStore._replay]): [replayed] where a replaced
/// value's decision made it, and not where it is the index's own.
typedef _Span = ({DateTime start, DateTime end, bool replayed});

/// The two kinds of value a series keeps once a read replaced its owed
/// value ([_OwedValue.kind]).
enum _KeptKind {
  /// Replaced while owed, its blocks still pending for it at its
  /// replacement never worked out.
  replaced,

  /// Worked out, or left owed nowhere by its read.
  worked,
}

/// What last set or forgot an occurrence's entry while its series keeps
/// replaced values ([_Superseded.decided]): for a forget, the forgotten
/// entry's [start] and [end], and the send of the value whose derivation
/// forgot it, [forgettingValueAt]; and the [stamp] the entry held before
/// a forget, or that a set left.
typedef _Decided = ({
  DateTime? start,
  DateTime? end,
  _EntryTime? stamp,
  int? forgettingValueAt,
});

/// A series' values a later read replaced while a read or a write sent
/// before that read is in flight, with its newest value once worked out
/// ([CachingCalendarStore._superseded]).
final class _Superseded<T> {
  _Superseded(this.bound);

  /// The values, oldest first: each replaced one, with its
  /// [_OwedValue.successorAt], and last the newest, once worked out or left
  /// owed nowhere by its read, with none until a later read answers the
  /// series otherwise.
  final List<_OwedValue<T>> values = <_OwedValue<T>>[];

  /// The send of the series' newest value: a call sent at or after it
  /// compares the stamps as they stand.
  int bound;

  /// By occurrence id, the latest set or forget of the entry while the
  /// series is kept here, from which a comparison of an id the index does
  /// not hold replays the values.
  final Map<String, _Decided> decided = <String, _Decided>{};
}

/// A write of a series on a store over a series source, from its call to
/// its end: a series write ([_SeriesWrite]) or a write of one occurrence's
/// entry ([_OccurrenceWrite]), each sending one
/// [CalendarZonedSeriesSource.writeSeries].
sealed class _WriteOfSeries<T> {
  _WriteOfSeries({required this.named, this.key});

  /// The id of the occurrence the write names; null for a create of a
  /// series.
  final String? named;

  /// The write's entry in [CachingCalendarStore._writeEnds], from the call
  /// once the store takes the write.
  final Completer<void> end = Completer<void>();

  /// The key of the occurrence [named] names, once the call reads it.
  CalendarOccurrenceKey? key;

  /// The id of the series the write locks, while it holds the lock.
  String? locked;

  /// Whether the write holds [named]'s pending mark.
  bool marked = false;

  /// The occurrence the edit is computed against: as the store showed it
  /// at the call, or where the series had no record there, once the reads
  /// around the key's date brought it; null for a create.
  CalendarEntry<T>? shown;

  /// The provisional ids the edit gave the series and entries it adds,
  /// which the store sends as null; none for a write of one occurrence's
  /// entry, which adds neither.
  final Set<String> provisional = <String>{};
}

/// A series write on a store over a series source
/// ([CachingCalendarStore.createSeries],
/// [CachingCalendarStore.updateOccurrences] or
/// [CachingCalendarStore.deleteOccurrences]), from its call to its end.
final class _SeriesWrite<T> extends _WriteOfSeries<T> {
  _SeriesWrite(this.request) : super(named: request.occurrenceId);

  /// The write asked: a create, an edit or a delete, under its rules.
  final SeriesWriteRequest<T> request;

  /// The rules each occurrence the write writes is checked under.
  CalendarSeriesRules<T> get rules {
    return request.rules;
  }

  /// The series a create adds; null for an edit or a delete.
  CalendarSeries<T>? get series {
    return request.series;
  }

  /// What the write's future completes with.
  final Completer<CalendarSeriesWrite<T>> done =
      Completer<CalendarSeriesWrite<T>>();

  /// The edit the shared pipeline computed at the call or after the last
  /// wait ([CachingCalendarStore._planSeriesWrite]), which runs again after
  /// every wait, so the edit is computed again from the records the store
  /// then holds, its provisional ids picked anew; null where the write
  /// waits on the reads around the key's date.
  SeriesEdit<T>? computed;

  /// The days of the runs the check sent or took a read for, once those
  /// reads answered, which the check reads no more.
  final Set<int> covered = <int>{};
}

/// What a write of one occurrence's entry asks of the occurrence.
enum _OccurrenceWriteKind { create, update, move, delete }

/// A write of one occurrence's entry on a store over a series source
/// ([CachingCalendarStore.create], [CachingCalendarStore.update],
/// [CachingCalendarStore.requestMove] or
/// [CachingCalendarStore.requestDelete] of an id naming an occurrence):
/// a write of the occurrence's series alone, sent with no check, from its
/// call to its end.
final class _OccurrenceWrite<T> extends _WriteOfSeries<T> {
  _OccurrenceWrite({
    required String super.named,
    required CalendarOccurrenceKey super.key,
    required this.kind,
    this.written,
  });

  /// What the write asks of the occurrence.
  final _OccurrenceWriteKind kind;

  /// The entry a create, an update or a move writes, on the store's clock;
  /// null for a delete.
  final CalendarEntry<T>? written;

  /// What the write's future completes with: the occurrence the written
  /// key names in the answered series, or null for a delete.
  final Completer<CalendarEntry<T>?> done = Completer<CalendarEntry<T>?>();
}

/// The data source a [CachingCalendarStore] reads and writes through, on
/// the clock that source keeps: the days a read asks for, the store's form
/// of an answered entry, and the form a write sends. The store calls its
/// source only through these members.
sealed class _StoreSource<T> {
  /// Whether the source keeps the device's clock: false for a
  /// [CalendarZonedDataSource], over which the store's zone is never null.
  bool get onDeviceClock;

  /// Whether the source answers availability, which the store then reads,
  /// holds and visits.
  bool get answersAvailability;

  /// Whether the source answers series, as a [CalendarZonedSeriesSource]
  /// does, which the store then reads, holds and writes.
  bool get readsSeries;

  /// The series source's [CalendarZonedSeriesSource.rollingHorizonDays];
  /// null over a source that answers no series.
  int? get rollingHorizonDays;

  /// Sends [write] to the source's series write. Throws an
  /// [UnsupportedError] over a source that answers no series.
  Future<CalendarZonedSeriesSourceWrite<T>> writeSeries(
    CalendarZonedSeriesSourceWrite<T> write,
  );

  /// The calls of one read of the store's days [first] to [last], by
  /// [CalendarDates.dayNumber] on the clock of [zone], the store's zone.
  _SourceCalls<T> readOf(int first, int last, Location? zone);

  /// [entry], which the source answered, in the store's form on [zone]'s
  /// clock.
  ///
  /// Throws an [ArgumentError] for a time the zone cannot represent.
  CalendarEntry<T> held(CalendarEntry<T> entry, Location? zone);

  /// Sends [draft], in the store's form, to the source's create.
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft);

  /// Sends [entry], in the store's form, to the source's replace.
  Future<CalendarEntry<T>> replace(CalendarEntry<T> entry);

  /// Sends [id] to the source's delete.
  Future<void> delete(String id);
}

/// A [CalendarDataSource], on the device's clock, which may also be a
/// [CalendarAvailabilitySource].
final class _DeviceSource<T> extends _StoreSource<T> {
  /// Throws an [ArgumentError] naming `dataSource`, in every build, for a
  /// [source] that is also a [CalendarZonedDataSource], a
  /// [CalendarZonedAvailabilitySource] or a [CalendarZonedSeriesSource],
  /// whose calls are on another clock.
  _DeviceSource(CalendarDataSource<T> source)
    : _entries = source,
      _availability = _availabilityOf(source) {
    if (source is CalendarZonedDataSource ||
        source is CalendarZonedAvailabilitySource ||
        source is CalendarZonedSeriesSource) {
      throw ArgumentError.value(
        source,
        "dataSource",
        "A data source on the device's clock implements neither "
            "CalendarZonedDataSource, CalendarZonedAvailabilitySource nor "
            "CalendarZonedSeriesSource",
      );
    }
  }

  final CalendarDataSource<T> _entries;

  /// [_entries] where it also answers availability, and null otherwise.
  final CalendarAvailabilitySource? _availability;

  /// [source] where it is a [CalendarAvailabilitySource].
  static CalendarAvailabilitySource? _availabilityOf(Object source) {
    return source is CalendarAvailabilitySource ? source : null;
  }

  @override
  bool get onDeviceClock {
    return true;
  }

  @override
  bool get answersAvailability {
    return _availability != null;
  }

  /// False: a source on the device's clock answers no series.
  @override
  bool get readsSeries {
    return false;
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<T>> writeSeries(
    CalendarZonedSeriesSourceWrite<T> write,
  ) {
    throw UnsupportedError("A source on the device's clock holds no series");
  }

  /// Asks for the device days covering the store's days [first] to [last]:
  /// their own numbers with no [zone], and with one the device days holding
  /// those days' instants, widened to hold their numbers too, so an all-day
  /// entry on those dates is read wherever the zone lies. The availability
  /// call asks for the same device days.
  @override
  _SourceCalls<T> readOf(int first, int last, Location? zone) {
    var deviceFirst = first;
    var deviceLast = last;
    if (zone != null) {
      deviceFirst = math.min(
        CachingCalendarStore._dayAt(dayStartMillis(first, zone), null),
        first,
      );
      deviceLast = math.max(
        CachingCalendarStore._dayAt(dayStartMillis(last + 1, zone) - 1, null),
        last,
      );
    }
    final firstAsked = CalendarDates.dateOfDayNumber(deviceFirst);
    final lastAsked = CalendarDates.dateOfDayNumber(deviceLast);
    final availability = _availability;
    return (
      entries: () {
        return _entries.read(firstAsked, lastAsked);
      },
      availability: availability == null
          ? null
          : () {
              return availability.readAvailability(firstAsked, lastAsked);
            },
      series: null,
    );
  }

  /// [zonedEntryOf] of [entry], whose plain times are the device's.
  @override
  int? get rollingHorizonDays {
    return null;
  }

  @override
  CalendarEntry<T> held(CalendarEntry<T> entry, Location? zone) {
    return zonedEntryOf(entry, zone);
  }

  /// Sends [draft] in device form ([deviceEntryOf]).
  @override
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft) {
    return _entries.create(deviceEntryOf(draft));
  }

  /// Sends [entry] in device form ([deviceEntryOf]).
  @override
  Future<CalendarEntry<T>> replace(CalendarEntry<T> entry) {
    return _entries.replace(deviceEntryOf(entry));
  }

  @override
  Future<void> delete(String id) {
    return _entries.delete(id);
  }
}

/// A [CalendarZonedDataSource], on the clock of the store's zone, which may
/// also be a [CalendarZonedAvailabilitySource] and a
/// [CalendarZonedSeriesSource]. The store's zone is never null over it:
/// [CachingCalendarStore.zoned] takes one, and
/// [CachingCalendarStore.prepareZone] refuses null.
final class _ZonedSource<T> extends _StoreSource<T> {
  /// Throws an [ArgumentError] naming `dataSource`, in every build, for a
  /// [source] that is also a [CalendarDataSource] or a
  /// [CalendarAvailabilitySource], whose calls are on the device's clock.
  _ZonedSource(CalendarZonedDataSource<T> source)
    : _entries = source,
      _availability = _availabilityOf(source),
      _series = _seriesOf(source) {
    if (source is CalendarDataSource || source is CalendarAvailabilitySource) {
      throw ArgumentError.value(
        source,
        "dataSource",
        "A zoned data source implements neither CalendarDataSource nor "
            "CalendarAvailabilitySource, which are on the device's clock",
      );
    }
  }

  final CalendarZonedDataSource<T> _entries;

  /// [_entries] where it also answers availability, and null otherwise.
  final CalendarZonedAvailabilitySource? _availability;

  /// [_entries] where it also answers series, and null otherwise.
  final CalendarZonedSeriesSource<T>? _series;

  /// [source] where it is a [CalendarZonedAvailabilitySource].
  static CalendarZonedAvailabilitySource? _availabilityOf(Object source) {
    return source is CalendarZonedAvailabilitySource ? source : null;
  }

  /// [source] where it is a [CalendarZonedSeriesSource] of [T].
  static CalendarZonedSeriesSource<T>? _seriesOf<T>(Object source) {
    return source is CalendarZonedSeriesSource<T> ? source : null;
  }

  @override
  bool get onDeviceClock {
    return false;
  }

  @override
  bool get answersAvailability {
    return _availability != null;
  }

  @override
  bool get readsSeries {
    return _series != null;
  }

  @override
  int? get rollingHorizonDays {
    return _series?.rollingHorizonDays;
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<T>> writeSeries(
    CalendarZonedSeriesSourceWrite<T> write,
  ) {
    final series = _series;
    if (series == null) {
      throw UnsupportedError("The data source holds no series");
    }
    return series.writeSeries(write);
  }

  /// Asks for the store's days [first] to [last] exactly, on [zone]'s
  /// clock, in one [CalendarZonedRead], the instance every call is given.
  @override
  _SourceCalls<T> readOf(int first, int last, Location? zone) {
    // Never null over a zoned source: [CachingCalendarStore.zoned] takes a
    // zone, and [CachingCalendarStore.prepareZone] refuses null.
    final read = CalendarZonedRead(
      zone: zone!,
      first: CalendarDates.dateOfDayNumber(first, zone: zone),
      last: CalendarDates.dateOfDayNumber(last, zone: zone),
    );
    final availability = _availability;
    final series = _series;
    return (
      entries: () {
        return _entries.read(read);
      },
      availability: availability == null
          ? null
          : () {
              return availability.readAvailability(read);
            },
      series: series == null
          ? null
          : () {
              return series.readSeries(read);
            },
    );
  }

  /// [zonedEntryOf] of [entry], whose times are `TZDateTime`s of any zone:
  /// a timed entry at its instants, and an all-day one on its dates.
  ///
  /// Throws an [ArgumentError], in every build, naming `start` or `end`
  /// for a time that is not a `TZDateTime`, which names no clock, and for a
  /// time [zone] cannot represent.
  @override
  CalendarEntry<T> held(CalendarEntry<T> entry, Location? zone) {
    if (entry.start is! TZDateTime) {
      throw ArgumentError.value(
        entry.start,
        "start",
        "A zoned data source answers TZDateTimes, not plain times",
      );
    }
    if (entry.end is! TZDateTime) {
      throw ArgumentError.value(
        entry.end,
        "end",
        "A zoned data source answers TZDateTimes, not plain times",
      );
    }
    return zonedEntryOf(entry, zone);
  }

  /// Sends [draft] as it is, in `TZDateTime`s of the store's zone.
  @override
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft) {
    return _entries.create(draft);
  }

  /// Sends [entry] as it is, in `TZDateTime`s of the store's zone.
  @override
  Future<CalendarEntry<T>> replace(CalendarEntry<T> entry) {
    return _entries.replace(entry);
  }

  @override
  Future<void> delete(String id) {
    return _entries.delete(id);
  }
}

/// A [CalendarStore] over a data source, a [CalendarDataSource] on the
/// device's clock or a [CalendarZonedDataSource] on the clock of the
/// store's zone: a copy of the entries on the days it has read, the range
/// the calendar shows, and the writes in flight. A read asks a
/// [CalendarDataSource] for the device days covering the store's days, and
/// a [CalendarZonedDataSource] for the store's days exactly, stated with
/// its zone in one [CalendarZonedRead]. A zone change can leave a day open
/// and unread: its entries are answered, it reports [isRead] and
/// [dayHasShownEntries] false, and an announced put on it is filed, until a
/// read fills it.
///
/// A read's answer is what the source stored on the read's days when it
/// was sent. It replaces what the store holds there: each entry it answers
/// takes the place of the held one, and each held entry it does not answer
/// is forgotten, except where a later read, a write confirmed since or a
/// change announced since told the store otherwise. A forgotten entry that
/// also lay on read days outside the read leaves those days changed, since
/// what the source holds there is unknown. A failed read leaves its unread
/// days unread, so the next read that covers them reads them again, and
/// marks [readFailed] each of them, and each of its read days taken to
/// have changed since the read that last filled it, that no read a
/// [show], a [retry] or a [refresh] asked for since it was sent covers in
/// flight; the read a refresh waits on marks only its unread days, since
/// its failure fails the refresh. A mark ends
/// once a read fills the day or a [show], a [retry] or a [refresh] reads
/// it, which each does with a read of its own though a read in flight
/// covers the day, since that read may fail as the last one did, and at
/// a zone change, which ends every mark; a read
/// the store sends in the background, such as a [prefetch], ends a mark
/// only by filling the day, and keeps no failed read from making one. The
/// shown range's [status] and [loadError] follow from its days and their
/// marks alone: a mark keeps the error of the failure that made it, and
/// [loadError] is the latest such error on the range's days.
///
/// A day once read stays read, except that a zone change re-keys the read
/// days to those its earlier reads fully cover under the new zone, each read
/// again in the background. Given a [readAhead], a [show] and a [retry]
/// also read the unread days that many days before the shown range and
/// after it, in the same read, while [status] and [loadError] follow the
/// shown range alone. A host whose users switch zones sets a [readAhead] of
/// 2, which keeps the shown days read across a change between any two
/// zones once the store's reads have answered, the last zone change's
/// re-reads included. [invalidate], [refresh], a zone change and the
/// changes the source announces take a read day's entries to have
/// changed: the day still shows what the store holds, and is read again in
/// the background, at once where the shown range holds it and otherwise
/// once a [show] or a [prefetch] covers it. Where that read fails, the day
/// is marked [readFailed] as above, so a shown range holding it is failed
/// rather than ready with what the source may no longer hold, until a
/// read fills the day or a [show], a [retry] or a [refresh] reads it. So
/// that whoever shows such a day outside the shown range can ask for it
/// again, the store reports stale ([notifyStaleDays]), as each call into
/// it ends, the read days the call left changed, a zone change's
/// excepted, as it reads again every day it keeps, and the read days a
/// [show] or a refresh's failed read leaves stale outside the shown
/// range; [isStale] answers which of them a [prefetch] alone reads again,
/// none of the shown range, whose changed days the store reads again
/// itself. A background read of the shown range's changed days runs from
/// the first to the last of them that no read in flight covers; a shown
/// day changed since the read covering it was sent is read once more when
/// that read answers, so a burst of changes on a shown day being read
/// costs one more read.
///
/// Where the data source also answers availability, as a
/// [CalendarAvailabilitySource] asked for the read's device days or a
/// [CalendarZonedAvailabilitySource] given the read's [CalendarZonedRead],
/// each read asks it for the availability of the read's days too, in a
/// call made once the entries call has returned and the read is still in
/// flight: the read finishes once every call of it has answered, with
/// every answer, or at the first failure of any, with its error, and
/// drops the other calls' later answers or failures. Every rule above
/// holds for availability as the read's own: a day is read once a read
/// carrying every answer fills it, and a read that fails in any call
/// marks the days a failed read marks. The store holds a read's availability over the
/// instants of each run of consecutive days it fills, from the run's first
/// day start to the day start after its last on the store's clock,
/// replacing what it held there. Nothing else changes what it holds: a
/// failed read, a write, an announced change, [invalidate] and [refresh]
/// change nothing held until a read fills the days, and a zone change
/// keeps it, as it lies over instants. [visitAvailability] visits what the
/// store holds, and a null availability over each run of consecutive days
/// marked [readFailed], whose availability the store does not know there;
/// a read day no failure marks answers what the store holds, as it answers
/// its entries. A fill that changes what the store holds notifies, as a
/// change of what it answers. Where the data source answers none, the
/// store sends no availability call, and holds and visits no availability,
/// its [readFailed] days included.
///
/// Over a [CalendarZonedDataSource] that is also a
/// [CalendarZonedSeriesSource], the store holds series ([allowsSeries]).
/// Each read asks the source for the series of the read's days too, given
/// the same [CalendarZonedRead], in a last call made as the availability
/// call is, and answers each occurrence of a series it holds as an entry,
/// keyed by the series' id and the occurrence's date, filed on the read
/// days as a read's entries are. The store keeps a record of each series
/// as it last learned it, from a read, a [CalendarSeriesPut] or a
/// [CalendarSeriesRemoved] announced, which it applies without a read, or
/// a series write's answer, at the clock of what told it, so a read's
/// answer of a series replaces the record unless what the store learned
/// since the read was sent told it otherwise. A read whose answer shows a
/// record out of date, a read sent later having filled a day on which the
/// record's series makes an occurrence it did not answer, or the read leaving
/// out a series that makes a live occurrence on a day it opens, drops the
/// record with every occurrence of its series, the days they lay on read again
/// as changed days are. A read answering a series otherwise than `==` to the
/// store's copy, as each read does of a source whose payload type has no value
/// equality, shows that value on every day the store has read from the read's
/// own call on, owing it over the blocks of 32 days outside the read that hold
/// read days. A read costs the expansion of its own days, and where it opens
/// days, of the runs it opens holding its first or last day for the value each
/// series owes there, whatever reads and writes are in flight, beside what its
/// answer's comparisons with replaced values cost; each other block costs, in
/// the first later call that reads it, the expansion of that block's days for
/// the value each series owes there where the call reads the block's days,
/// [visitBooked], a conflict report, a slot search and a series write's check
/// included, and of the one series it names where the call reads one
/// occurrence, [storedEntry] and the options queries included. A value a later
/// read replaces puts no occurrence on a day after the replacement. A read or
/// write sent before the replacement still finds, for each id it answers or
/// writes that the store does not hold, what the replaced values set on it, at
/// one occurrence lookup per replaced value and the expansion of each block of
/// 32 days that holds the id and that value had not worked out, or of every
/// block it had not worked out where that lookup throws, each block expanded
/// once per value. A contested series expands the series it names over the
/// blocks not yet worked out for it.
/// With no other read or write in flight, a removal ends the series' owed value
/// without working any of its occurrences out; so does a put whose value
/// differs from the record, where comparing the two throws nothing, and a
/// series write's answer naming one series in all, answered or removed, where
/// no detached entry it carries names an occurrence of that series, nothing
/// announced or read since the write's send set or removed the series, no read
/// sent since the later of that send and the record's setting filled a day,
/// and, for an answered series, its value differs from the record and comparing
/// the two throws nothing. None of them reports a throw of the value it ends.
/// Where such a put is refused or such an answer fails its check, the value
/// stays owed, its throw reported in the first call reading each of its blocks.
/// Every other removal, put or answer, an answer naming two series or more
/// among them, works the value out first. A read dropping a series as out of
/// date first works out the value still owed over the days it is owed on, whose
/// occurrences' days are among those the drop reads again. A throw of an
/// expansion that works a value out is reported
/// through [FlutterError.reportError] within the call that works out the block,
/// once per block, and the days it leaves without the series' occurrences are
/// taken as changed, and so read again, from a call of the store's own right
/// after that call; a value a later read replaces reports none, and leaves no
/// day taken as changed, over the blocks no call worked out before the
/// replacement, whether or not a call sent before the replacement is in flight.
/// A zone change with a read or write in flight works out every owed value over
/// the days it is owed on, and, with a write in flight, expands each value a
/// later read replaced over every block of 32 days it had not worked out.
/// A zone change with no read or write in flight works out none of the values
/// reads left owed, where the new zone keeps whole-minute offsets and skips no
/// date whole from two days and the values' longest length before each run of
/// days the store holds open to as long after it, and over the times of each of
/// their own changes meeting those spans, and can hold every entry the store
/// holds; otherwise it first works every owed value out, so it is refused
/// exactly where the new zone cannot hold an entry that leaves held. A value it
/// does not work out stays owed over the days its instants lie on, until a call
/// reads them, a read answering the series otherwise replaces it, or a later
/// zone change works it out; its throw is reported once, in the call that works
/// its block out, and its days are not taken as changed.
/// Beyond what such a call works out, reports and takes as changed, a call that
/// reads what the store holds changes nothing. A
/// zone change keeps the records and reads their occurrences again with the
/// days.
///
/// The series writes over a series source, [createSeries],
/// [updateOccurrences] and [deleteOccurrences], lock the series they name,
/// a [createSeries] of a series with an id locking that id, from the call
/// until they end: every other write on an occurrence of a locked series,
/// and every create of a series under a locked id, sends nothing and fails
/// with a [CalendarWritePendingException] of the id the lock names, the
/// named occurrence or the created series' id. They mark the occurrence
/// they name pending, showing it as stored, until they end. Each waits for
/// every write in flight at its call to end, and where the store holds no
/// record of the named occurrence's series, for a read of each of the days
/// around its date that the store has not read there or that a drop
/// emptied since they were filled; after every wait it computes its edit
/// again from the series as the store then holds it, a series it adds
/// named anew by the next `series-<n>` no series the store holds has. It
/// then checks each occurrence it writes over the store as the write
/// leaves it, as [CalendarStore.updateOccurrences] states, read through
/// the store's own reads, [visitBooked], [visitEntries], [entriesBetween]
/// and [isRead], a subclass's overrides of them included, reading through
/// the source, before it decides, each day the
/// check needs on which what it asks is unknown to the store: an unread
/// day, one a drop emptied since its last fill, and, where the check
/// visits the store's availability over it and the store reads
/// availability, one marked [readFailed]. It reads each such day once at
/// most, with one read per run of consecutive days, taking over a read in
/// flight that fills them, and checks every other day, a changed one
/// included, over the store's copy. Where the source declares a rolling
/// booking horizon ([CalendarZonedSeriesSource.rollingHorizonDays]), the
/// check asks no booking rule answering
/// `CalendarBookingRule.appliesPastRollingHorizon` false, a booking window
/// among them, of an occurrence starting past it, and every other rule as
/// of any occurrence. It then sends one
/// [CalendarZonedSeriesSource.writeSeries] of what the edit stores, a
/// series it adds naming no id, and decides the answer per series as a
/// write's answer is decided per entry: a series a change announced or a
/// read sent since the send contradicts keeps the store's record, the days
/// of both values read again, and any other is recorded with its
/// occurrences stored. The write completes with the source's answer all
/// the same. A source's [CalendarSeriesRefusedException] fails the write
/// in the store's form: its times in the store's zone, and an occurrence of
/// the series the write adds keyed by a provisional `series-<n>` id picked
/// as the refusal arrives, one no series the store then holds has, as the
/// store's check keys it.
///
/// Over a series source, a [create], an [update], a [requestMove] or a
/// [requestDelete] is routed by its id alone. One whose id has the form of
/// an occurrence's id (`CalendarOccurrenceKey.entryId`) and names no plain
/// entry the store holds writes that occurrence alone, as the in-memory
/// store writes one, through one [CalendarZonedSeriesSource.writeSeries]
/// of its series sent with no check, its answer stored as a series
/// write's: it locks the series and marks the occurrence pending as a
/// series write does, a move showing its requested entry, and where the
/// store holds no record of the series it first reads the days around
/// the key's date that a series write reads. A series write whose edit
/// adds a series with no id, a create's or a split's, may have added the
/// written occurrence's series from its send, since the source names that
/// series as it stores the write: so before it sends, where such a write
/// is in flight that was sent before the store took its record of the
/// series, the write of one occurrence waits for it to end, then runs its
/// refusals again over the record the store then holds; one of a series
/// the store held before that send goes out at once. It fails with a
/// [CalendarOccurrenceMissingException] where the store then holds no
/// record of the series, or, but for a create, no live occurrence of the
/// key. Any other write goes to the data source's own write, its entry
/// sent and stored without an occurrence key, so no plain entry the store
/// holds carries one.
///
/// A write takes its entry pending from the call until the data source
/// answers: a move or a resize shows the requested entry meanwhile, and an
/// update or a delete the stored one. A create shows nothing until the
/// source answers. A write on a pending entry or on an occurrence of a
/// series a write in flight writes sends nothing and fails with a
/// [CalendarWritePendingException], and so does one
/// [hoursRefusalOf] refuses, with a [CalendarHoursException]. The store
/// refuses no write for sharing time with another entry; a data source
/// that forbids it fails the write. A write's answer takes the entry's
/// place unless a change announced since the write was sent set or
/// removed the entry and left it other than the write's answer, or a read
/// sent since contradicts it, by answering the entry otherwise or a day
/// the answer covers without it, whether that read answers before the
/// write's answer or after it: which of the two the source holds is then
/// unknown, so the store keeps what it holds and reads the days of both
/// again. A read whose answer removed the entry from days the write's
/// answer does not cover leaves that answer standing, unless a change
/// announced or a read sent since the write was sent set or removed the
/// entry before that read. A write completes
/// with the data source's answer once the source answers, whether or not
/// the store keeps it.
///
/// A call into the store, a public one or an answer that arrives later,
/// notifies its listeners once at most. A read or a write that answers
/// within the call, as a [SynchronousFuture]'s does, is applied within
/// it and notified with it, so the listeners see the call's final state.
/// A write returns a future of its own, never the data source's, whose
/// callbacks run in a later microtask than the call that ends the write,
/// so after that call has notified. A write after [dispose] sends nothing
/// and fails with a [StateError].
///
/// The store holds the source to its contract: a read answering an entry
/// with no id fails as a read does, a create answering one with no id
/// fails to its caller, and a write answered under another id than the one
/// written fails as that write fails, each with a [StateError]; and a read
/// answering a time the zone cannot represent, as a date its clock skips,
/// or a plain `DateTime` from a [CalendarZonedDataSource], which names no
/// clock, fails as a read does, with an [ArgumentError], as a write
/// answered with one fails to its caller. A source
/// call that throws instead of answering a future fails within the call,
/// with the error it threw. Only the first answer or failure of a source
/// call's future is heard: a future whose `then` throws once it answered
/// is taken at its answer.
///
/// An entry a read, an announced change or a write's answer brings is
/// compared with the one the store holds only to tell whether it
/// changes anything: a comparison that throws, as a payload's `==` can,
/// is reported through [FlutterError.reportError] and counts as a
/// change.
base class CachingCalendarStore<T> extends CalendarStore<T> {
  /// A store reading and writing through [dataSource], on the device's
  /// clock, loading until the first [show], and applying each change
  /// [changes] announces, if given, until it is disposed: a
  /// [CalendarEntryPut] or a [CalendarEntryRemoved] is applied without a
  /// read, a [CalendarDaysChanged] is an [invalidate] of its days, or with a
  /// zone of the zone days its device days touch, a
  /// [CalendarZonedDaysChanged] is an [invalidate] of the days its zone's
  /// days touch on the store's clock, widened to hold its dates, and a
  /// [CalendarAllChanged], a change of a kind it does not know, or an
  /// error on the stream, is an [invalidate] of every day. Where
  /// [dataSource] is a [CalendarAvailabilitySource], a
  /// [CalendarAvailabilityDaysChanged] is applied as a [CalendarDaysChanged],
  /// a [CalendarZonedAvailabilityDaysChanged] as a
  /// [CalendarZonedDaysChanged], and a [CalendarAvailabilityChanged] as a
  /// [CalendarAllChanged], so the days' entries and availability are read
  /// again; where it is not, the three are ignored, as the store holds no
  /// availability. A [CalendarSeriesPut] and a [CalendarSeriesRemoved] are
  /// ignored, as the store, over a source that answers no series, holds
  /// none. The end of
  /// [changes] ends the announcements, and reads nothing: the store then
  /// hears of no change at the source, as a store given no stream, so a
  /// change made there shows once the store reads its day again, as at an
  /// [invalidate] or a [refresh]. [changes] is the store's for its life, so
  /// a source whose announcements can stop for a while, as across a lost
  /// connection, keeps the stream open ([CalendarSourceChange]). A [show]
  /// and a [retry] also read the [readAhead] days on each side of the shown
  /// range.
  ///
  /// Throws an [ArgumentError], in every build, naming `dataSource` for a
  /// [dataSource] that is also a [CalendarZonedDataSource], a
  /// [CalendarZonedAvailabilitySource] or a [CalendarZonedSeriesSource],
  /// which are on another clock, and naming `readAhead` for a negative
  /// [readAhead].
  CachingCalendarStore({
    required CalendarDataSource<T> dataSource,
    Stream<CalendarSourceChange<T>>? changes,
    CalendarDayHours hours = CalendarDayHours.allDay,
    Location? zone,
    int readAhead = 0,
  }) : this._(
         _DeviceSource<T>(dataSource),
         changes: changes,
         hours: hours,
         zone: zone,
         readAhead: readAhead,
       );

  /// A store reading and writing through [dataSource], a source on the
  /// clock of a named zone, on the clock of [zone], as the unnamed
  /// constructor's store does through a [CalendarDataSource] on the
  /// device's, except in what passes between it and [dataSource]: a read
  /// asks for the store's days exactly, stated with its zone in one
  /// [CalendarZonedRead], which a [dataSource] that is also a
  /// [CalendarZonedAvailabilitySource] is given for the availability call
  /// too; a write sends its entry in `TZDateTime`s of the store's zone; and
  /// every time [dataSource] answers or a [CalendarEntryPut] holds is a
  /// `TZDateTime`, of any zone, held at its instant, an all-day entry on
  /// its dates. A plain `DateTime` there fails the read or the write it
  /// answers with an [ArgumentError], and a put of one stores nothing and
  /// is taken as every entry changed.
  ///
  /// The store's [zone] moves to any named zone, and never to null: setting
  /// null throws an [ArgumentError], in every build, changing nothing
  /// ([allowsDeviceZone] is false). [changes] is applied as the unnamed
  /// constructor applies it, except that a [CalendarDaysChanged], and where
  /// [dataSource] answers availability a [CalendarAvailabilityDaysChanged],
  /// whose days are on the device's clock, which the source does not keep,
  /// is taken as every day changed; a [CalendarZonedDaysChanged], and where
  /// [dataSource] answers availability a
  /// [CalendarZonedAvailabilityDaysChanged], is an [invalidate] of the days
  /// its zone's days touch on the store's clock, widened to hold its dates.
  ///
  /// Where [dataSource] is also a [CalendarZonedSeriesSource], the store
  /// holds series ([CachingCalendarStore]): each read asks it for the series
  /// of the read's days, given the same [CalendarZonedRead], and the store
  /// writes series through it. A read answering a series with no id, two
  /// series of one id, or an entry carrying an occurrence key, which a
  /// series source answers as its series, fails with a [StateError], and
  /// one answering a series naming no zone or holding an own time that is
  /// not a `TZDateTime` fails with an [ArgumentError], as a write answered
  /// with one fails to its caller. A [CalendarSeriesPut] and a
  /// [CalendarSeriesRemoved] are applied without a read, a put of a series
  /// naming no zone, holding a plain own time or whose occurrences cannot
  /// be worked out storing nothing and taken as every entry changed, as is
  /// a [CalendarEntryPut] or a [CalendarEntryRemoved] naming an
  /// occurrence, whose change a series source announces as its series'.
  /// Over a source that answers no series, the two are ignored.
  ///
  /// Where [dataSource] declares a rolling booking horizon
  /// ([CalendarZonedSeriesSource.rollingHorizonDays]), which the store
  /// reads once, here, its series writes' check asks no booking rule
  /// answering `CalendarBookingRule.appliesPastRollingHorizon` false, a
  /// `CalendarBookingWindowRule` among them, of an occurrence starting on
  /// the store's clock after that many days past the check's today, and
  /// every other rule as of any occurrence.
  ///
  /// Throws an [ArgumentError], in every build, naming `dataSource` for a
  /// [dataSource] that is also a [CalendarDataSource] or a
  /// [CalendarAvailabilitySource], which are on the device's clock, and for
  /// a series source whose rolling booking horizon is negative, and naming
  /// `readAhead` for a negative [readAhead].
  CachingCalendarStore.zoned({
    required CalendarZonedDataSource<T> dataSource,
    required Location zone,
    Stream<CalendarSourceChange<T>>? changes,
    CalendarDayHours hours = CalendarDayHours.allDay,
    int readAhead = 0,
  }) : this._(
         _ZonedSource<T>(dataSource),
         changes: changes,
         hours: hours,
         zone: zone,
         readAhead: readAhead,
       );

  /// A store over [_source], which each public constructor makes for the
  /// data source it takes.
  CachingCalendarStore._(
    this._source, {
    required Stream<CalendarSourceChange<T>>? changes,
    required super.hours,
    required super.zone,
    required this.readAhead,
  }) : _readsAvailability = _source.answersAvailability,
       _rollingHorizonDays = _source.rollingHorizonDays,
       _index = CalendarEntryIndex<T>(
         opensEveryDay: false,
         tracksSeries: _source.readsSeries,
       ) {
    final rolling = _rollingHorizonDays;
    if (rolling != null && rolling < 0) {
      throw ArgumentError.value(
        rolling,
        "dataSource",
        "A series source's rolling booking horizon is 0 days or more.",
      );
    }
    if (readAhead < 0) {
      throw ArgumentError.value(
        readAhead,
        "readAhead",
        "A read-ahead is a count of days, 0 or more.",
      );
    }
    _changes = changes?.listen(_applyChange, onError: _changesFailed);
  }

  /// The days a [show] and a [retry] also read before the shown range's
  /// first day and after its last, in the read each sends for the range,
  /// so a range's neighbours are read before a move of the range or a zone
  /// change brings them into it. 0 reads the shown range alone.
  ///
  /// The read-ahead's days take no part in [status] and [loadError], which
  /// follow the shown range alone. A host whose users switch zones sets 2,
  /// which keeps the shown days read across a change between any two zones
  /// once the store's reads have answered, the last zone change's re-reads
  /// included.
  final int readAhead;

  /// The data source, through which alone the store reads and writes.
  final _StoreSource<T> _source;

  /// Whether [_source] answers availability; false leaves the store
  /// reading, holding and visiting no availability.
  final bool _readsAvailability;

  /// The series source's rolling booking horizon, read once at
  /// construction: past that many days after today the series writes'
  /// check asks no booking rule answering
  /// `CalendarBookingRule.appliesPastRollingHorizon` false, a booking window
  /// among them, and every other rule as of any occurrence. Null over a
  /// source that books every occurrence when a series is stored, and over
  /// one that answers no series.
  final int? _rollingHorizonDays;

  /// The subscription to the changes the source announces, if any.
  StreamSubscription<CalendarSourceChange<T>>? _changes;

  /// The store's clock, counted up by each read and write sent, write
  /// confirmed and change announced, which orders what each tells of the
  /// source, and by each read a [show] or a [retry] takes over
  /// ([_takeOver]).
  int _clock = 0;

  /// Each read day, by [CalendarDates.dayNumber].
  final Map<int, _Day> _days = <int, _Day>{};

  /// The clock when every entry was last taken to have changed.
  int _allChangedAt = 0;

  /// The clock of the latest-sent read that has filled a day, so a read
  /// sent before it is the only kind that checks for days filled later.
  int _newestFillAt = 0;

  /// By id, what last set or removed the entry. Kept only while a read or
  /// a write is in flight, since whatever is sent later is newer than all
  /// of them.
  final Map<String, _EntryTime> _entryTimes = <String, _EntryTime>{};

  /// By id, the clock when the write in flight on the entry was sent.
  final Map<String, int> _writesSentAt = <String, int>{};

  /// The creates in flight.
  int _creating = 0;

  /// The [show] calls that changed the shown range.
  int _showCount = 0;

  /// The entries the cache knows, filed under the read days and any day a
  /// zone change left open and unread, and the pending writes; over a
  /// series source it tracks each series' occurrences.
  CalendarEntryIndex<T> _index;

  /// Over a series source, each series' record: its value as the store
  /// holds it, the clock of what last set it, a read's send, a stamp's
  /// clock a read took the value from, a write's answer or an announced
  /// put, and the clock at which the store took it, set only through
  /// [_setRecord]. Every occurrence the store holds is one of the record of
  /// its series.
  final Map<String, _SeriesRecord<T>> _series = <String, _SeriesRecord<T>>{};

  /// By series id, what last set or removed the series, while anything is
  /// in flight ([_inFlight]): a write's answer stored or an announced put or
  /// removal, which supersedes a read sent before it.
  final Map<String, _SeriesTime<T>> _seriesTimes = <String, _SeriesTime<T>>{};

  /// By series id, the one value the series still owes over a block: the
  /// value a read set otherwise than `==` to the record while a block
  /// holding an open day outside its days was not derived for it
  /// ([_derive]). Its keys are records of [_series], and each value is its
  /// record's or one `==` to it. A read answering the series otherwise
  /// replaces it ([_oweSeries]), and no derivation works it out after.
  final Map<String, _OwedValue<T>> _owed = <String, _OwedValue<T>>{};

  /// By series id, the values reads replaced while a read or a write sent
  /// before the replacing read is in flight, kept unworked to answer that
  /// call's comparisons of the ids the index does not hold ([_timeOf]).
  final Map<String, _Superseded<T>> _superseded = <String, _Superseded<T>>{};

  /// The owed values the store has added, which numbers the next.
  int _owedCount = 0;

  /// By block of 32 days (`day >> 5`), for each block holding an open day,
  /// the number of the owed value through which the block has derived
  /// every owed value: [_owedCount] when its first day opens and again
  /// once [_deriveBlock] derives it. A block is pending for an owed value
  /// numbered above its mark that has not derived it ([_isPending]).
  final Map<int, int> _blockMarks = <int, int>{};

  /// By block of 32 days, the mark [_blockMarks] gave the block when its
  /// first day opened, which no derivation raises: a block is pending for
  /// a value no derivation works out any more where this mark is below the
  /// value's number and the value had not derived it.
  final Map<int, int> _blockFirstMarks = <int, int>{};

  /// The applies of reads since the last zone change, counted up at the
  /// start of each ([_applyRead]), which orders the days the reads open
  /// and fill ([_Day.openedOrder], [_Day.readOrder]).
  int _dayOrder = 0;

  /// The times [_pruneEntryTimes] has cleared [_entryTimes], so a stamp a
  /// value's owing read set still stands while the count is the one the
  /// value took ([_OwedValue.prunes]).
  int _entryTimePrunes = 0;

  /// The days each read filled while a read sent before it was in flight,
  /// with its send, as runs: the read days a read sent earlier tests a
  /// value it answers against ([_laterFilledRuns]).
  final List<({int sentAt, List<({int first, int last})> runs})> _laterFills =
      <({int sentAt, List<({int first, int last})> runs})>[];

  /// The runs of days a derivation's expansion threw over, each with the
  /// tick its read days are marked changed at, for [_flushDerivedMarks].
  List<({int first, int last, int at})> _derivedMarks =
      <({int first, int last, int at})>[];

  /// Whether a microtask runs [_flushDerivedMarks].
  bool _derivedMarksScheduled = false;

  /// The ids [_stored] has settled while [_owed] is not empty since a
  /// value was last owed, so a later lookup of one costs one set lookup
  /// before the index's. It holds each id once, so no more ids than the
  /// store was asked for or answered over that time, and empties when a
  /// value is owed, when nothing is owed and at a zone change.
  final Set<String> _settled = <String>{};

  /// The series under a write of a series, a series write or a write of one
  /// occurrence's entry, by id, from the write's call to its end.
  final Map<String, _SeriesLock> _seriesLocks = <String, _SeriesLock>{};

  /// The writes of a series, the series writes and the writes of one
  /// occurrence's entry, from the store taking them to their end, which
  /// [_inFlight] counts, so a stamp a change announced during any of them
  /// writes stands until it ends.
  int _seriesWriting = 0;

  /// Over a series source, one completer per write in flight, entry or
  /// series, completed and removed as the write ends, never with an error.
  final Set<Completer<void>> _writeEnds = <Completer<void>>{};

  /// Of [_writeEnds], each adding write's entry with the clock it was sent
  /// at: a series write whose sent edit adds a series with no id, which
  /// the source names as it stores the write, so a read or a change may
  /// bring that series back before the write's answer. Added as the write
  /// sends, before the source is called, and removed as its entry leaves
  /// [_writeEnds]. A series write sends only once every write in flight at
  /// its call has ended, so it holds one write at most.
  final Map<Completer<void>, int> _addingWrites = <Completer<void>, int>{};

  /// The writes waiting on writes in flight: each wait, with the completers
  /// of [_writeEnds] it still waits on: a series write's check, on the
  /// writes in flight at its call, and a write of one occurrence's entry,
  /// on the adding writes sent before the store took its series' record.
  /// As a write ends, each wait it leaves holding none completes; a zone
  /// change or [dispose] fails each still held with a [StateError].
  final Map<Completer<void>, Set<Completer<void>>> _writeWaits =
      <Completer<void>, Set<Completer<void>>>{};

  /// The writes of series waiting in [_awaitSeriesWrite] for their waits
  /// to end. A zone change fails each within the call that sets the zone,
  /// so its mark and its lock end there, under that call's one
  /// notification; the wait's later end then resumes nothing.
  final Set<_WriteOfSeries<T>> _awaitingSeriesWrites = <_WriteOfSeries<T>>{};

  /// The reads in flight, in the order they were sent.
  final List<_Read> _reads = <_Read>[];

  /// The days, by [CalendarDates.dayNumber], whose read failed while they
  /// were unread or changed ([readFailed]), each with the failure that
  /// marked it, until a read fills them, a [show], a [retry] or a [refresh]
  /// reads them, or a zone change, which ends every mark. Each is unread or
  /// changed: a mark is made only on such a day, and a read day stays
  /// changed until a read fills it, which ends its mark.
  final Map<int, _Mark> _failedDays = <int, _Mark>{};

  /// The count of failed reads, which orders their marks in [_failedDays].
  int _failures = 0;

  /// The availability the reads answered, each over the instants of a run
  /// of days a read filled. Only a read's fill writes it
  /// ([HeldAvailability.hold]), on the store's clock, and nothing clears
  /// it, so between zone changes every bound is a day start on the store's
  /// clock, and every instant of a read day lies in one stretch. Empty
  /// where [_readsAvailability] is false.
  final HeldAvailability _held = HeldAvailability();

  /// The days whose marks the [retry] or [refresh] under way ended, while
  /// it sends its reads ([_sendEnded]); null otherwise. A read that fails
  /// within the call and marks one of them again leaves the notification
  /// to that call.
  Set<int>? _endedMarks;

  int? _shownFirst;
  int? _shownLast;

  CalendarLoadStatus _status = CalendarLoadStatus.loading;
  Object? _loadError;
  bool _disposed = false;

  /// How many [_batch] calls are under way, nested ones included.
  int _depth = 0;

  /// Whether a [_notify] came while a [_batch] call was under way, which
  /// the outermost one has yet to notify.
  bool _notifyPending = false;

  /// The span of the days, by [CalendarDates.dayNumber], that the call
  /// under way has left stale ([isStale]) or may have, which the outermost
  /// [_batch] call reports as it ends; null while it has noted none.
  int? _staleFirst;
  int? _staleLast;

  /// Whether the call under way took every entry to have changed, which the
  /// outermost [_batch] call reports as every day stale.
  bool _staleAll = false;

  /// Follows from the shown range's days alone: ready once none of them is
  /// unread or [readFailed], failed while one is [readFailed], whether or
  /// not another read of it is in flight, and otherwise loading, as before
  /// the first [show]. A failed range stays failed while a read it did not
  /// ask for, such as a [prefetch], reads its failed days, until a [show], a
  /// [retry] or a [refresh] reads them, reads fill them, or a zone change,
  /// which ends every mark. A read day changed at its source stays ready
  /// while it is read again, and makes the range failed once that read
  /// fails, unless a refresh waited on it.
  @override
  CalendarLoadStatus get status {
    return _status;
  }

  /// While [status] is failed, the error of the latest failed read among
  /// those whose marks stand on the shown range's days ([readFailed]): the
  /// data source's error, a [StateError] where the read answered an entry
  /// with no id, or an [ArgumentError] where it answered a time the zone
  /// cannot represent or, from a [CalendarZonedDataSource], a plain
  /// `DateTime`. A mark keeps the error of the failure that made it,
  /// which a later failure on its day does not replace. Null otherwise.
  @override
  Object? get loadError {
    return _loadError;
  }

  /// The load state of the days from [first] to [last]: [status] where
  /// they are the shown range, and otherwise from their days and their
  /// marks alone, as [status] follows from the shown range's: ready once
  /// none is unread or [readFailed], failed once one is [readFailed], and
  /// otherwise loading. Ready for a [first] after [last].
  @override
  CalendarLoadStatus statusOf(DateTime first, DateTime last) {
    if (isShown(first, last)) {
      return super.statusOf(first, last);
    }
    return _loadOf(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
    ).status;
  }

  /// The error of the failed read of the days from [first] to [last]:
  /// [loadError] where they are the shown range, and otherwise, while
  /// [statusOf] answers failed for them, the error of the latest failure
  /// among the [readFailed] marks on their days, as [loadError] is the
  /// shown range's; null otherwise.
  @override
  Object? loadErrorOf(DateTime first, DateTime last) {
    if (isShown(first, last)) {
      return super.loadErrorOf(first, last);
    }
    return _loadOf(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
    ).error;
  }

  /// Whether [day] lies outside the shown range, as every day does before
  /// the first [show], and is read, taken to have changed at its source
  /// since the read that last filled it, not marked [readFailed], and
  /// under no read in flight. The store reads such a day again only once a
  /// [show] or a [prefetch] covers it, and reads the shown range's changed
  /// days again itself, so it answers false for every shown day.
  @override
  bool isStale(DateTime day) {
    return _isStaleDay(CalendarDates.dayNumber(day));
  }

  /// Shows [first] to [last], both inclusive. A range whose days are all
  /// read is ready at once; otherwise it is loading. Where no read in
  /// flight covers its unread days, the show sends one read of them, of its
  /// changed days and of its [readFailed] days. Where one does, or none is
  /// unread, the show takes that read, if any, over as its own, and reads
  /// the range's [readFailed] days again with a read of its own, as [retry]
  /// does, since a read in flight may fail as the last one did. Changed
  /// days of the range that no read in flight covers are read again too, in
  /// one read with those [readFailed] days, and the range does not wait on
  /// them. The show ends the [readFailed] mark of each day it reads, so it
  /// leaves no day of the range marked.
  /// A read the source answers within the call, as a [SynchronousFuture]'s
  /// does, is applied within it, so the call can leave the range ready, or
  /// failed where such a read failed and marked a day of it with no read
  /// asked for since in flight. Showing the range already shown changes
  /// nothing, and so does a show after [dispose]. As the call ends, the
  /// show reports stale ([notifyStaleDays]) the read days of the range it
  /// leaves that it leaves stale ([isStale]): changed, unmarked and under
  /// no read, as a refresh whose read failed leaves them. Throws an
  /// [ArgumentError]
  /// naming `last`, in every build, for a [last] whose day comes before
  /// [first]'s, also after [dispose].
  ///
  /// The unread and [readFailed] days the [readAhead] adds on each side of
  /// the range are read as the range's own: in the read the show sends,
  /// which a read in flight replaces only where it covers them too, and
  /// their [readFailed] marks end with the range's. [status] follows the
  /// range alone.
  @override
  void show(DateTime first, DateTime last) {
    checkShownRange(first, last);
    final firstDay = CalendarDates.dayNumber(first);
    final lastDay = CalendarDates.dayNumber(last);
    if (_disposed || (firstDay == _shownFirst && lastDay == _shownLast)) {
      return;
    }
    _batch(() {
      final leftFirst = _shownFirst;
      final leftLast = _shownLast;
      _shownFirst = firstDay;
      _shownLast = lastDay;
      _showCount++;
      var failed = _failedSpanOf(firstDay - readAhead, lastDay + readAhead);
      final unread = _unreadSpan();
      final covering = unread == null
          ? null
          : _inFlightCovering(unread.first, unread.last);
      if (unread != null && covering == null) {
        _readShown(_joined(unread, failed)!);
        failed = null;
      } else if (covering != null) {
        _takeOver(covering);
      }
      _readChangedShown(requested: true, failed: failed);
      _settleStatus();
      _notify();
      if (leftFirst != null && leftLast != null) {
        _noteStaleIn(leftFirst, leftLast);
      }
    });
  }

  /// Whether [day] is read: its entries and, where the data source answers
  /// availability, as a [CalendarAvailabilitySource] or a
  /// [CalendarZonedAvailabilitySource] does, its availability, which one
  /// read fills together. A changed day stays read.
  @override
  bool isRead(DateTime day) {
    return _days.containsKey(CalendarDates.dayNumber(day));
  }

  /// Whether a read of [day] failed while [day] was unread, or read and
  /// changed since the read that last filled it, and while no read a
  /// [show], a [retry] or a [refresh] asked for since it was sent was in
  /// flight over it, and neither a read has filled it nor a [show], a
  /// [retry] or a [refresh] has read it since, nor a zone change, which ends
  /// every mark, has come since. The read a refresh waits on marks no read
  /// day, its failure failing the refresh. A read the store sends in the
  /// background, as a [prefetch] or the read of changed days does, leaves
  /// the mark until it fills the day.
  @override
  bool readFailed(DateTime day) {
    return _failedDays.containsKey(CalendarDates.dayNumber(day));
  }

  /// Whether the shown range is exactly [first] to [last].
  @override
  bool isShown(DateTime first, DateTime last) {
    return _shownFirst == CalendarDates.dayNumber(first) &&
        _shownLast == CalendarDates.dayNumber(last);
  }

  /// Whether the shown range holds every day from [first] to [last]. False
  /// before the first [show].
  @override
  bool isWithinShown(DateTime first, DateTime last) {
    final shownFirst = _shownFirst;
    final shownLast = _shownLast;
    return shownFirst != null &&
        shownLast != null &&
        shownFirst <= CalendarDates.dayNumber(first) &&
        CalendarDates.dayNumber(last) <= shownLast;
  }

  /// Ends the [readFailed] mark of each day of the shown range and, where
  /// given, of each day from [first] to [last], both inclusive, and reads
  /// each of the two ranges again: the days whose marks it ends, though a
  /// read in flight covers them, since that read may fail as the last one
  /// did; and the rest of their unread and changed days as [prefetch] does,
  /// except that a read in flight that covers the unread ones is taken over
  /// as the retry's own, with no second read sent. Where the spans the two
  /// ranges leave to read overlap or touch, they are sent as one read, and
  /// otherwise as one each. [first] after [last] gives no day, as for
  /// [prefetch]. With no shown range it covers the given days alone, and
  /// with neither it does nothing. A failed shown range is failed no longer
  /// once no day of it is left [readFailed]. Notifies once at most, as the
  /// call ends, and only where [status], [loadError] or what the store
  /// answers changed, or a mark it ended is still ended, counting what the
  /// source answers within the call, as a [SynchronousFuture]'s does: a
  /// read that fails within the call and marks again the days whose marks
  /// it ended, leaving [status] and [loadError] as they were, notifies
  /// nothing. Throws an [ArgumentError] where one of [first] and [last] is
  /// given without the other. Does nothing after [dispose].
  ///
  /// The shown range's part takes in the [readAhead] days on each side of
  /// it: their marks end, and they are read, with the range's; the given
  /// days take none.
  @override
  void retry([DateTime? first, DateTime? last]) {
    if ((first == null) != (last == null)) {
      throw ArgumentError("A retry takes both first and last, or neither.");
    }
    if (_disposed) {
      return;
    }
    _batch(() {
      final ended = <int>{};
      final shownFirst = _shownFirst;
      final shownLast = _shownLast;
      ({int first, int last})? shownSpan;
      if (shownFirst != null && shownLast != null) {
        final aheadFirst = shownFirst - readAhead;
        final aheadLast = shownLast + readAhead;
        shownSpan = _retrySpan(aheadFirst, aheadLast);
        _endFailed(aheadFirst, aheadLast, ended);
      }
      ({int first, int last})? givenSpan;
      if (first != null && last != null) {
        final firstDay = CalendarDates.dayNumber(first);
        final lastDay = CalendarDates.dayNumber(last);
        givenSpan = _retrySpan(firstDay, lastDay);
        _endFailed(firstDay, lastDay, ended);
      }
      _sendEnded(ended, () {
        if (shownSpan != null &&
            givenSpan != null &&
            shownSpan.first <= givenSpan.last + 1 &&
            givenSpan.first <= shownSpan.last + 1) {
          _send(
            math.min(shownSpan.first, givenSpan.first),
            math.max(shownSpan.last, givenSpan.last),
            requested: true,
          );
        } else {
          if (shownSpan != null) {
            _send(shownSpan.first, shownSpan.last, requested: true);
          }
          if (givenSpan != null) {
            _send(givenSpan.first, givenSpan.last, requested: true);
          }
        }
      });
    });
  }

  /// Runs [send], the reads of a [retry] or a [refresh] that ended the
  /// marks of [ended], with [ended] as [_endedMarks], then notifies where
  /// [status] or [loadError] changed, or a mark of [ended] is still ended,
  /// counting what the source answers within the call: a read that fails
  /// within it and marks those days again, leaving [status] and
  /// [loadError] as they were, changes nothing.
  void _sendEnded(Set<int> ended, void Function() send) {
    final outer = _endedMarks;
    _endedMarks = ended;
    try {
      send();
    } finally {
      _endedMarks = outer;
    }
    if (_settleStatus() ||
        ended.any((day) {
          return !_failedDays.containsKey(day);
        })) {
      _notify();
    }
  }

  /// Reads the unread and the changed days from [first] to [last], both
  /// inclusive, without showing them, so the markers of days about to show
  /// appear once read. Sends nothing where a read in flight covers them,
  /// and nothing after [dispose]. Changes no shown range. It reads the days
  /// in the background: it leaves each [readFailed] mark until its read
  /// fills the day, and notifies nothing itself, so a failed shown range
  /// stays failed while it reads the range's failed days. Its read counts
  /// toward [status] once it answers, as any read does: one leaving the
  /// shown range with no unread or [readFailed] day makes it ready, and a
  /// failed one leaves its unread days unread and marks [readFailed] those
  /// and its changed days that no read a [show], a [retry] or a [refresh]
  /// asked for since covers in flight, which makes a shown range holding
  /// one failed. [first] after [last] gives no day.
  @override
  void prefetch(DateTime first, DateTime last) {
    if (_disposed) {
      return;
    }
    final span = _spanToRead(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
    );
    if (span != null) {
      _send(span.first, span.last);
    }
  }

  /// Takes the entries on the days from [first] to [last], both inclusive,
  /// to have changed. Each read day of them still shows what the store
  /// holds, and is read again: at once where the shown range holds it, and
  /// otherwise once a [show] or a [prefetch] covers it. A read in flight
  /// over them leaves them changed once it answers. Where the read of a
  /// changed day fails, the day is marked [readFailed], which makes a shown
  /// range holding it failed. It notifies nothing itself: a read it sends
  /// notifies once it changes what the store answers or marks a day,
  /// within the call where the source answers within it. [first] after
  /// [last] gives no day. Does nothing after [dispose]. As the call ends,
  /// after any read it sends, it reports the read days it leaves changed
  /// as stale ([notifyStaleDays]), of which [isStale] answers true for
  /// those outside the shown range that no read in flight covers; a read
  /// in flight over them reports them as it answers.
  @override
  void invalidate(DateTime first, DateTime last) {
    final firstDay = CalendarDates.dayNumber(first);
    final lastDay = CalendarDates.dayNumber(last);
    if (_disposed || firstDay > lastDay) {
      return;
    }
    _batch(() {
      _markChanged(firstDay, lastDay, ++_clock);
      _readChangedShown();
    });
  }

  /// Takes every entry to have changed, as [invalidate] does for every
  /// day, and reads the whole shown range again at once, ending the
  /// [readFailed] mark of each of its days, so a failed shown range is
  /// loading again, as after [retry], unless the source answers that read
  /// within the call, as for [show]. A range whose days are all read
  /// stays ready, also once the read fails: its failure fails the refresh,
  /// whose caller hears it, and marks [readFailed] the range's unread days
  /// alone, leaving its read days changed. Notifies as a
  /// [retry] does, only where it changes something: a read that fails
  /// within the call with the error the range's marks hold notifies
  /// nothing. Completes once that read answers, or fails with the error it
  /// failed with; a zone change before it answers passes the wait to the
  /// read of the shown range that change sends. Completes at once before the
  /// first [show] and after [dispose], and when the store is disposed before
  /// the read answers. As the call ends, after the read it sends, it
  /// reports every day stale ([notifyStaleDays]), at once before the first
  /// [show]; [isStale] answers true for the read days outside the shown
  /// range that no read in flight covers. A read in flight when it is
  /// called reports the days it fills as it answers. Where the read fails,
  /// it leaves the shown range's read days changed and unmarked, which the
  /// next read's answer reads again, and reports them stale as it fails or
  /// as a [show] leaves them, once they lie outside the shown range.
  @override
  Future<void> refresh() {
    if (_disposed) {
      return Future<void>.value();
    }
    return _batch(() {
      _markAllChanged();
      final first = _shownFirst;
      final last = _shownLast;
      if (first == null || last == null) {
        return Future<void>.value();
      }
      final done = Completer<void>();
      final ended = <int>{};
      _endFailed(first, last, ended);
      _sendEnded(ended, () {
        _send(first, last, done: done, requested: true);
      });
      return done.future;
    });
  }

  /// The first to the last unread day of the shown range and of the
  /// [readAhead] days on each side of it, or null when every day of them
  /// is read.
  ({int first, int last})? _unreadSpan() {
    return _unreadSpanOf(_shownFirst! - readAhead, _shownLast! + readAhead);
  }

  /// The first to the last unread day from [firstDay] to [lastDay], or
  /// null when every day of them is read.
  ({int first, int last})? _unreadSpanOf(int firstDay, int lastDay) {
    int? first;
    int? last;
    for (var day = firstDay; day <= lastDay; day++) {
      if (!_days.containsKey(day)) {
        first ??= day;
        last = day;
      }
    }
    if (first == null) {
      return null;
    }
    return (first: first, last: last!);
  }

  /// The first to the last changed day from [firstDay] to [lastDay], or
  /// null when none is; with [uncovered], of those that no read in flight
  /// covers. A changed day is a read day with a change announced on it
  /// since the read that last filled it was sent.
  ({int first, int last})? _changedSpanOf(
    int firstDay,
    int lastDay, {
    bool uncovered = false,
  }) {
    int? first;
    int? last;
    for (var day = firstDay; day <= lastDay; day++) {
      final record = _days[day];
      if (record == null) {
        continue;
      }
      if (_isChanged(record) &&
          !(uncovered && _inFlightCovering(day, day) != null)) {
        first ??= day;
        last = day;
      }
    }
    if (first == null) {
      return null;
    }
    return (first: first, last: last!);
  }

  /// Whether [record], a read day, is changed: a change on it, or on every
  /// day, was announced since the read that last filled it was sent.
  bool _isChanged(_Day record) {
    return math.max(record.changedAt, _allChangedAt) > record.filledAt;
  }

  /// The span a [prefetch] of [firstDay] to [lastDay] reads: from the
  /// first to the last of their unread days and their changed days,
  /// leaving out the unread ones, or the changed ones, where a read in
  /// flight covers all of them; null when that leaves nothing to read.
  /// Where [takeOver], the read in flight that covers the unread ones is
  /// taken over as the caller's own ([_takeOver]).
  ({int first, int last})? _spanToRead(
    int firstDay,
    int lastDay, {
    bool takeOver = false,
  }) {
    int? from;
    int? to;
    final unread = _unreadSpanOf(firstDay, lastDay);
    if (unread != null) {
      final covering = _inFlightCovering(unread.first, unread.last);
      if (covering == null) {
        from = unread.first;
        to = unread.last;
      } else if (takeOver) {
        _takeOver(covering);
      }
    }
    final changed = _changedSpanOf(firstDay, lastDay);
    if (changed != null &&
        _inFlightCovering(changed.first, changed.last) == null) {
      from = math.min(from ?? changed.first, changed.first);
      to = math.max(to ?? changed.last, changed.last);
    }
    if (from == null || to == null) {
      return null;
    }
    return (first: from, last: to);
  }

  /// The span a [retry] of [firstDay] to [lastDay] reads: from the first
  /// to the last of their [readFailed] days, which it reads though a read
  /// in flight covers them ([_failedSpanOf]), and of the days
  /// [_spanToRead] leaves to read, taking over the read in flight that
  /// covers the unread days it leaves out; null when that leaves nothing
  /// to read. Called before the retry ends the marks.
  ({int first, int last})? _retrySpan(int firstDay, int lastDay) {
    return _joined(
      _failedSpanOf(firstDay, lastDay),
      _spanToRead(firstDay, lastDay, takeOver: true),
    );
  }

  /// The first to the last [readFailed] day from [firstDay] to [lastDay],
  /// or null when none is, walking the shorter of the span and the marked
  /// days.
  ({int first, int last})? _failedSpanOf(int firstDay, int lastDay) {
    int? from;
    int? to;
    void take(int day) {
      if (day >= firstDay && day <= lastDay) {
        from = math.min(from ?? day, day);
        to = math.max(to ?? day, day);
      }
    }

    if (lastDay - firstDay < _failedDays.length) {
      for (var day = firstDay; day <= lastDay; day++) {
        if (_failedDays.containsKey(day)) {
          take(day);
        }
      }
    } else {
      _failedDays.keys.forEach(take);
    }
    final spanFirst = from;
    final spanLast = to;
    if (spanFirst == null || spanLast == null) {
      return null;
    }
    return (first: spanFirst, last: spanLast);
  }

  /// The span from the first to the last day of [a] and [b], either of
  /// which may be null; null when both are.
  ({int first, int last})? _joined(
    ({int first, int last})? a,
    ({int first, int last})? b,
  ) {
    if (a == null) {
      return b;
    }
    if (b == null) {
      return a;
    }
    return (first: math.min(a.first, b.first), last: math.max(a.last, b.last));
  }

  /// Takes [read] over as the own read of a [show] or a [retry] asked now,
  /// at a new tick of the clock, so a read sent before now that fails marks
  /// no day [read] covers ([_requestedSince]). A [refresh] takes over no
  /// read: it sends its own.
  void _takeOver(_Read read) {
    read.requestedAt = ++_clock;
  }

  /// Ends the [readFailed] mark of each day from [first] to [last], adds
  /// those days to [ended], if given, and returns whether one had a mark.
  bool _endFailed(int first, int last, [Set<int>? ended]) {
    if (_failedDays.isEmpty || first > last) {
      return false;
    }
    final before = _failedDays.length;
    _failedDays.removeWhere((day, mark) {
      final ends = day >= first && day <= last;
      if (ends) {
        ended?.add(day);
      }
      return ends;
    });
    return _failedDays.length != before;
  }

  /// The [CalendarDates.dayNumber]s of the read days from [first] to [last],
  /// walking the shorter of the span and the read days.
  Iterable<int> _readDaysIn(int first, int last) sync* {
    if (last - first < _days.length) {
      for (var day = first; day <= last; day++) {
        if (_days.containsKey(day)) {
          yield day;
        }
      }
    } else {
      for (final day in _days.keys) {
        if (day >= first && day <= last) {
          yield day;
        }
      }
    }
  }

  /// Marks changed at the clock [at] the days [entry] covers
  /// ([_markChanged]), except those of [except], if given.
  void _markDaysOf(CalendarEntry<T> entry, int at, {_Read? except}) {
    final first = CalendarDates.dayNumber(entry.start);
    final last = CalendarDates.lastDayNumberOf(entry.start, entry.end);
    if (except == null) {
      _markChanged(first, last, at);
      return;
    }
    if (first < except.first) {
      _markChanged(first, math.min(last, except.first - 1), at);
    }
    if (last > except.last) {
      _markChanged(math.max(first, except.last + 1), last, at);
    }
  }

  /// Marks changed at the clock [at] the read days from [first] to [last],
  /// and those days of each read in flight, so a read sent before [at]
  /// leaves the days it fills changed.
  void _markChanged(int first, int last, int at) {
    for (final day in _readDaysIn(first, last)) {
      _markDayChanged(day, _days[day]!, at);
    }
    for (final read in _reads) {
      if (read.first <= last && read.last >= first) {
        read.markChanged(
          math.max(first, read.first),
          math.min(last, read.last),
          at,
        );
      }
    }
  }

  /// Whether a read in flight over [day] was sent or taken over by a
  /// [show], a [retry] or a [refresh] after [read] was sent.
  bool _requestedSince(_Read read, int day) {
    for (final other in _reads) {
      if (other.requestedAt > read.sentAt &&
          other.first <= day &&
          day <= other.last) {
        return true;
      }
    }
    return false;
  }

  /// The earliest-sent read in flight covering [first] to [last].
  _Read? _inFlightCovering(int first, int last) {
    for (final read in _reads) {
      if (read.covers(first, last)) {
        return read;
      }
    }
    return null;
  }

  /// Sends a read of [days], the span of the unread and [readFailed] days
  /// of the shown range and its [readAhead], and of the range's changed
  /// days, as one span, which a [show] asked for, so it ends the
  /// [readFailed] marks over that span.
  void _readShown(({int first, int last}) days) {
    final changed = _changedSpanOf(_shownFirst!, _shownLast!);
    final first = changed == null
        ? days.first
        : math.min(days.first, changed.first);
    final last = changed == null
        ? days.last
        : math.max(days.last, changed.last);
    _endFailed(first, last);
    _send(first, last, requested: true);
  }

  /// Sends a read from the first to the last of the shown range's changed
  /// days that no read in flight covers and, where given, of [failed], the
  /// span of the shown range's [readFailed] days a [show] reads though a
  /// read in flight covers them: in the background, or where [requested],
  /// as a [show]'s own read, which ends the [readFailed] marks over its
  /// span.
  void _readChangedShown({
    bool requested = false,
    ({int first, int last})? failed,
  }) {
    final first = _shownFirst;
    final last = _shownLast;
    if (first == null || last == null) {
      return;
    }
    final span = _joined(_changedSpanOf(first, last, uncovered: true), failed);
    if (span == null) {
      return;
    }
    if (requested) {
      _endFailed(span.first, span.last);
    }
    _send(span.first, span.last, requested: requested);
  }

  /// Sets [status] and [loadError] from the shown range's days and their
  /// marks alone, and returns whether either changed: ready once none is
  /// unread or [readFailed]; failed once one is [readFailed], with the
  /// error of the latest failure among the marks on its days; and
  /// otherwise loading.
  bool _settleStatus() {
    final first = _shownFirst;
    final last = _shownLast;
    if (first == null || last == null) {
      return false;
    }
    final (:status, :error) = _loadOf(first, last);
    if (status == _status && identical(error, _loadError)) {
      return false;
    }
    _status = status;
    _loadError = error;
    return true;
  }

  /// The load state of the days from [first] to [last], by
  /// [CalendarDates.dayNumber], and its error, from their days and their
  /// marks alone: ready once none is unread or [readFailed]; failed once
  /// one is [readFailed], with the error of the latest failure among the
  /// marks on its days; and otherwise loading. Ready, with no error, for a
  /// [first] after [last].
  ({CalendarLoadStatus status, Object? error}) _loadOf(int first, int last) {
    var unread = false;
    _Mark? latest;
    for (var day = first; day <= last; day++) {
      if (!_days.containsKey(day)) {
        unread = true;
      }
      final mark = _failedDays[day];
      if (mark != null && (latest == null || mark.order > latest.order)) {
        latest = mark;
      }
    }
    return (
      status: latest != null
          ? CalendarLoadStatus.failed
          : unread
          ? CalendarLoadStatus.loading
          : CalendarLoadStatus.ready,
      error: latest?.error,
    );
  }

  /// Runs [body] as one call into the store. A [_notify] while a [_batch]
  /// call is under way is left to the outermost one, which notifies once
  /// as it ends if any came.
  R _batch<R>(R Function() body) {
    _depth++;
    try {
      return body();
    } finally {
      _depth--;
      if (_depth == 0) {
        if (_notifyPending) {
          _notifyPending = false;
          // [body] can dispose the store, as a data source's write can from
          // within its call, after which [notifyListeners] throws in debug
          // builds.
          if (!_disposed) {
            notifyListeners();
          }
        }
        _reportStale();
      }
    }
  }

  /// Clears the stale days the call noted and, unless the store is
  /// disposed, reports them ([notifyStaleDays]): every day where it took
  /// every entry to have changed, and otherwise the span it noted, as day
  /// starts on the store's clock.
  void _reportStale() {
    final all = _staleAll;
    final first = _staleFirst;
    final last = _staleLast;
    _staleAll = false;
    _staleFirst = null;
    _staleLast = null;
    if (_disposed) {
      return;
    }
    if (all) {
      notifyStaleDays(const CalendarStaleDays.all());
    } else if (first != null && last != null) {
      notifyStaleDays(
        CalendarStaleDays(
          CalendarDates.dateOfDayNumber(first, zone: zone),
          CalendarDates.dateOfDayNumber(last, zone: zone),
        ),
      );
    }
  }

  /// Widens the stale span the call under way reports to take [day].
  void _noteStale(int day) {
    final first = _staleFirst;
    final last = _staleLast;
    _staleFirst = first == null ? day : math.min(first, day);
    _staleLast = last == null ? day : math.max(last, day);
  }

  /// Widens the stale span to take each day from [first] to [last] that
  /// [_isStaleDay] answers true for.
  void _noteStaleIn(int first, int last) {
    for (var day = first; day <= last; day++) {
      if (_isStaleDay(day)) {
        _noteStale(day);
      }
    }
  }

  /// Takes [record], the read day [day], to have changed at the clock
  /// [at], and notes it stale.
  void _markDayChanged(int day, _Day record, int at) {
    record.changedAt = math.max(record.changedAt, at);
    _noteStale(day);
  }

  /// Takes every entry to have changed, and notes every day stale.
  void _markAllChanged() {
    _allChangedAt = ++_clock;
    _staleAll = true;
  }

  /// Whether [day] lies outside the shown range, as every day does before
  /// the first [show], and is read, changed, not marked [readFailed], and
  /// under no read in flight: a day that only a [prefetch] reads again
  /// ([isStale]).
  bool _isStaleDay(int day) {
    final shownFirst = _shownFirst;
    final shownLast = _shownLast;
    if (shownFirst != null &&
        shownLast != null &&
        day >= shownFirst &&
        day <= shownLast) {
      return false;
    }
    final record = _days[day];
    return record != null &&
        _isChanged(record) &&
        !_failedDays.containsKey(day) &&
        _inFlightCovering(day, day) == null;
  }

  /// Notes that what the store answers changed: the outermost [_batch]
  /// call under way notifies as it ends, and with none under way this
  /// notifies at once.
  void _notify() {
    if (_depth > 0) {
      _notifyPending = true;
    } else {
      notifyListeners();
    }
  }

  /// Sends a read of the store's days [first] to [last], which [done], if
  /// given, waits on, and which a [show], a [retry] or a [refresh] asked for
  /// where [requested]. The data source is asked for the days
  /// [_StoreSource.readOf] names. It ends no [readFailed] mark: a [show], a
  /// [retry] or a [refresh] ends the marks of the days it reads itself. The
  /// read is in flight, holding [check] in its [_Read.checks], before the
  /// source is called, so an answer that arrives within the call, as a
  /// [SynchronousFuture]'s does, finishes it and completes [check]. After
  /// [dispose], as when a source call disposed the store, it sends nothing,
  /// completes [done], as [dispose] completes a refresh's, and fails
  /// [check] with a [StateError].
  ///
  /// Where the store reads availability and series, the availability call
  /// and then the series call over the same days follow the entries call,
  /// each made only where the read is still in flight once the call before
  /// it returns: not finished within it, nor made stale by a zone change or
  /// the store disposed from within it. The read finishes at the last
  /// answer, with all of them, or at the first failure, with its error; a
  /// call's later answer or failure is dropped.
  void _send(
    int first,
    int last, {
    Completer<void>? done,
    bool requested = false,
    Completer<void>? check,
  }) {
    if (_disposed) {
      done?.complete();
      check?.completeError(_disposedError());
      return;
    }
    final calls = _source.readOf(first, last, zone);
    final read = _Read(first, last, ++_clock, done);
    if (requested) {
      read.requestedAt = read.sentAt;
    }
    if (check != null) {
      read.checks = <Completer<void>>[check];
    }
    _reads.add(read);
    final availabilityCall = calls.availability;
    final seriesCall = calls.series;
    // The calls' answers, each kept until the last arrives, the calls still
    // to answer, and whether the read has finished, after which a call's
    // answer or failure is dropped.
    List<CalendarEntry<T>>? entriesAnswer;
    CalendarSourceAvailability? availabilityAnswer;
    List<CalendarSeries<T>>? seriesAnswer;
    var remaining =
        1 + (availabilityCall == null ? 0 : 1) + (seriesCall == null ? 0 : 1);
    var finished = false;

    void fail(Object error, StackTrace stackTrace) {
      if (finished) {
        return;
      }
      finished = true;
      _finishRead(read, error: error);
    }

    void answered() {
      remaining--;
      if (remaining == 0) {
        finished = true;
        _finishRead(
          read,
          entries: entriesAnswer,
          availability: availabilityAnswer,
          series: seriesAnswer,
        );
      }
    }

    bool inFlight() {
      return !finished && !read.stale && !_disposed;
    }

    _callSource<List<CalendarEntry<T>>>(calls.entries, (entries) {
      if (finished) {
        return;
      }
      entriesAnswer = entries;
      answered();
    }, fail);
    if (availabilityCall != null && inFlight()) {
      _callSource<CalendarSourceAvailability>(availabilityCall, (
        availability,
      ) {
        if (finished) {
          return;
        }
        availabilityAnswer = availability;
        answered();
      }, fail);
    }
    if (seriesCall != null && inFlight()) {
      _callSource<List<CalendarSeries<T>>>(seriesCall, (series) {
        if (finished) {
          return;
        }
        seriesAnswer = series;
        answered();
      }, fail);
    }
  }

  /// Calls the data source through [call], and hears only the first answer
  /// or failure of the future it returns, whatever that future does:
  /// [answered] or [failed] runs once at most. A throw within [call] is
  /// its failure, heard within the call. A throw from the future's `then`
  /// before an answer or a failure is heard is its failure too; one after
  /// is dropped, as [answered] or [failed] has run. A throw from [answered]
  /// or [failed] is the store's own, never the source's failure: it
  /// escapes the call where the future answers within it, as a
  /// [SynchronousFuture]'s does, and otherwise fails the future `then`
  /// returns, as any callback's throw does.
  void _callSource<A>(
    Future<A> Function() call,
    void Function(A answer) answered,
    void Function(Object error, StackTrace stackTrace) failed,
  ) {
    var heard = false;
    Object? own;

    void answer(A value) {
      if (heard) {
        return;
      }
      heard = true;
      try {
        answered(value);
      } on Object catch (error) {
        own = error;
        rethrow;
      }
    }

    void fail(Object error, StackTrace stackTrace) {
      if (heard) {
        return;
      }
      heard = true;
      try {
        failed(error, stackTrace);
      } on Object catch (error) {
        own = error;
        rethrow;
      }
    }

    try {
      call().then<void>(answer, onError: fail);
    } on Object catch (error, stackTrace) {
      if (identical(error, own)) {
        rethrow;
      }
      fail(error, stackTrace);
    }
  }

  /// A read's answer. A read sent before a zone change applies nothing,
  /// answered or failed, and completes nothing, its wait having passed to
  /// the read of the shown range that zone change sent. One that answers
  /// ends the [readFailed] mark of each day it fills, and sends the read
  /// again of the shown range's changed days, a day announced changed
  /// meanwhile or marked [readFailed] among them. A failed one marks
  /// [readFailed] each of its days that is unread or changed, the read
  /// days only where no refresh waits on it ([_Read.done]), and that no
  /// read a [show], a [retry] or a [refresh] asked for since it was sent
  /// covers in flight ([_requestedSince]), whatever a read in flight in the
  /// background will answer; a day marked already keeps its mark and the
  /// mark's error. It
  /// notifies when it changed [status], [loadError], what the store
  /// answers, or [readFailed], except that it leaves to a [retry] or a
  /// [refresh] under way the marks it makes again on the days that call
  /// ended ([_endedMarks]).
  void _finishRead(
    _Read read, {
    List<CalendarEntry<T>>? entries,
    CalendarSourceAvailability? availability,
    List<CalendarSeries<T>>? series,
    Object? error,
  }) {
    if (_disposed || read.stale) {
      return;
    }
    _batch(() {
      final failure = _applyAnswer(
        read,
        entries: entries,
        availability: availability,
        series: series,
        error: error,
      );
      final checks = read.checks;
      read.checks = null;
      if (checks != null) {
        for (final check in checks) {
          if (failure == null) {
            check.complete();
          } else {
            check.completeError(failure);
          }
        }
      }
    });
  }

  /// The body of [_finishRead], in one call into the store; answers the
  /// error the read failed with, or null where it was applied.
  ///
  /// Over a series source, [series], the series call's answer, is checked
  /// first, with the entries: a series with no id, two series of one id, an
  /// entry carrying an occurrence key, or an entry whose id an answered
  /// series makes as an occurrence's on the read's days fails the read
  /// with a [StateError], a series naming no zone with an [ArgumentError]
  /// naming `zone`, and one whose own change holds a plain time with one
  /// naming `times`; and so does what an expansion of the answer throws,
  /// each run before anything of the answer is applied
  /// ([_seriesAnswerOf]), so a failed read stores nothing.
  Object? _applyAnswer(
    _Read read, {
    List<CalendarEntry<T>>? entries,
    CalendarSourceAvailability? availability,
    List<CalendarSeries<T>>? series,
    Object? error,
  }) {
    _reads.remove(read);
    var answered = entries;
    var failure = error;
    if (answered != null) {
      for (final entry in answered) {
        if (entry.id == null) {
          failure = StateError("The data source read an entry with no id.");
          answered = null;
          break;
        }
        if (entry.occurrenceKey != null && _source.readsSeries) {
          failure = StateError(
            "The data source read the entry ${entry.id} carrying an "
            "occurrence key; a series source answers occurrences as series.",
          );
          answered = null;
          break;
        }
      }
    }
    if (answered != null && _source.readsSeries) {
      try {
        _checkAnsweredSeries(series ?? const <Never>[]);
      } on Error catch (invalid) {
        failure = invalid;
        answered = null;
      }
    }
    if (answered != null) {
      try {
        answered = _zonedAnswer(read, answered);
      } on ArgumentError catch (conversion) {
        failure = conversion;
        answered = null;
      }
    }
    _SeriesAnswer<T>? seriesAnswer;
    if (answered != null && _source.readsSeries) {
      try {
        seriesAnswer = _seriesAnswerOf(
          read,
          series ?? const <Never>[],
          answered,
        );
      } on Object catch (expansion) {
        failure = expansion;
        answered = null;
      }
    }
    if (answered != null && _owed.isNotEmpty) {
      // A value a zone change carried that the read replaces is worked out
      // nowhere: the read forgets what it leaves on the read's days.
      final replaced = <String>{
        for (final id in seriesAnswer?.owed.keys ?? const <String>[])
          if (_owed[id]?.old != null) id,
      };
      for (var block = read.first >> 5; block <= read.last >> 5; block++) {
        final mark = _blockMarks[block];
        if (mark != null && mark < _owedCount) {
          _deriveBlock(block, skip: replaced);
        }
      }
    }
    final changed =
        answered != null &&
        _applyRead(
          read,
          answered,
          availability: availability,
          seriesAnswer: seriesAnswer,
        );
    _pruneEntryTimes();
    _pruneLaterFills();
    final endedMarks = _endedMarks;
    var failed = false;
    if (answered == null) {
      final mark = (error: failure!, order: ++_failures);
      // The failure of a read a refresh waits on reaches the refresh's
      // caller, so of the read days it marks none.
      final heard = read.done != null;
      for (var day = read.first; day <= read.last; day++) {
        final record = _days[day];
        if ((record == null || (!heard && _isChanged(record))) &&
            !_requestedSince(read, day) &&
            !_failedDays.containsKey(day)) {
          _failedDays[day] = mark;
          failed = failed || endedMarks == null || !endedMarks.contains(day);
        }
      }
    }
    if (answered == null && read.done != null) {
      // The read days a refresh's failed read leaves changed and unmarked
      // that a show has moved the shown range off are stale.
      _noteStaleIn(read.first, read.last);
    }
    final settled = _settleStatus();
    if (settled || changed || failed) {
      _notify();
    }
    if (answered != null) {
      _readChangedShown();
    }
    final done = read.done;
    if (done != null) {
      if (answered != null) {
        done.complete();
      } else {
        done.completeError(failure!);
      }
    }
    return answered == null ? failure : null;
  }

  /// [entries], the answer of [read], in the store's form
  /// ([_StoreSource.held]), less, with a zone, each entry with no part in
  /// the read's days: the device days a read of a [CalendarDataSource]
  /// asked for hold entries of other store days, and so does a zoned read
  /// whose last day its zone's clock skips altogether, whose last day's
  /// start, and so its end, lie a day later.
  ///
  /// Throws an [ArgumentError] for a time the zone cannot represent, and
  /// for a plain time from a [CalendarZonedDataSource].
  List<CalendarEntry<T>> _zonedAnswer(
    _Read read,
    List<CalendarEntry<T>> entries,
  ) {
    final zone = this.zone;
    final zoned = <CalendarEntry<T>>[];
    for (final entry in entries) {
      final converted = _source.held(entry, zone);
      if (zone == null ||
          (CalendarDates.dayNumber(converted.start) <= read.last &&
              CalendarDates.lastDayNumberOf(converted.start, converted.end) >=
                  read.first)) {
        zoned.add(converted);
      }
    }
    return zoned;
  }

  /// Applies [entries], the answer of [read], and returns whether what the
  /// store answers, or a day's [readFailed] mark, changed.
  ///
  /// The read fills its unread days, and its read ones that no read sent later
  /// filled, ending the mark of each day it fills. Each entry it answers
  /// replaces the held one, and each held entry
  /// on a day it fills that it does not answer is forgotten, except an entry a
  /// write confirmed, a change announced or a read sent since set or removed. A
  /// read sent later that removed an entry told nothing of the days it did not
  /// cover, so the entry is answered still, at this read's clock, which a read
  /// sent before this one does not override; unless a write confirmed, a change
  /// announced or a read sent since this one set or removed the entry before
  /// that removal ([_EntryTime.beneath]), which supersedes this read's answer
  /// as it did before the removal, or, for a write's answer it is checked
  /// against, leaves the days of the answered entry changed, to be read again,
  /// where no read sent later filled one of them. A forgotten entry leaves
  /// changed the read days it covers outside the read. An answered entry
  /// covering a day a read sent later filled without it is out of date there,
  /// so the days it covers here are left changed, to be read again; so are
  /// those with a change announced while the read was in flight.
  ///
  /// An occurrence of a later value the read takes in place of its own
  /// answer of a series ([_SeriesAnswer.occurrences]) is the store's own,
  /// applied at that value's clock rather than the read's: an entry time
  /// set after that clock keeps what the store holds, and one covering a
  /// day a read sent after that clock filled leaves the days it covers here
  /// changed. A stamp between the read's send and that clock, as of the
  /// held occurrence a write's answer forgot as it moved the occurrence onto
  /// days not yet open, does not keep the value's occurrence from them.
  ///
  /// The answer of a write sent before the read and stored since it was
  /// sent stays, though the read may contradict it, as it can whichever of
  /// the two answers first: where the read answers the entry otherwise, or
  /// fills a day the answer covers without it, the days of both entries
  /// are left changed ([_markBoth]), and the shown ones are read again once
  /// the read answers.
  ///
  /// Where given, [availability], the read's availability answer, is held
  /// over each run of consecutive days the read fills
  /// ([HeldAvailability.hold]); a change of
  /// what is held counts as a change.
  bool _applyRead(
    _Read read,
    List<CalendarEntry<T>> entries, {
    CalendarSourceAvailability? availability,
    _SeriesAnswer<T>? seriesAnswer,
  }) {
    final at = read.sentAt;
    final order = ++_dayOrder;
    final opened = <int>[
      for (var day = read.first; day <= read.last; day++)
        if (!_days.containsKey(day)) day,
    ];
    final wasOpen = <int>{
      for (final day in opened)
        if (_index.isOpen(day)) day,
    };
    _index.open(opened);
    if (_source.readsSeries) {
      for (final day in opened) {
        final block = day >> 5;
        if (!_blockMarks.containsKey(block)) {
          _blockMarks[block] = _owedCount;
          _blockFirstMarks[block] = _owedCount;
        }
      }
    }
    final edges = opened.isEmpty || _owed.isEmpty
        ? null
        : _deriveOpenedEdges(read, opened, seriesAnswer);
    final filled = <int>[];
    var unmarked = false;
    for (var day = read.first; day <= read.last; day++) {
      final record = _days[day];
      if (record == null) {
        _days[day] = _Day(
          _showCount,
          at,
          readOrder: order,
          openedOrder: wasOpen.contains(day) ? 0 : order,
        );
        _failedDays.remove(day);
        filled.add(day);
      } else if (record.filledAt < at) {
        record.filledAt = at;
        filled.add(day);
        unmarked = _failedDays.remove(day) != null || unmarked;
      }
    }
    if (filled.isNotEmpty) {
      _newestFillAt = math.max(_newestFillAt, at);
      if (_source.readsSeries &&
          _reads.any((other) {
            return other.sentAt < at;
          })) {
        _laterFills.add((sentAt: at, runs: _runsOf(filled)));
      }
      // A read sent before every entry was taken to have changed leaves the
      // days it fills changed.
      if (at < _allChangedAt) {
        _noteStale(filled.first);
        _noteStale(filled.last);
      }
    }
    if (read.changedAt != 0) {
      for (var day = read.changedFirst; day <= read.changedLast; day++) {
        _markDayChanged(day, _days[day]!, read.changedAt);
      }
    }
    var changed = opened.isNotEmpty || unmarked;
    if (availability != null && filled.isNotEmpty) {
      var runFirst = filled.first;
      for (var at = 1; at <= filled.length; at++) {
        if (at < filled.length && filled[at] == filled[at - 1] + 1) {
          continue;
        }
        changed =
            _held.hold(runFirst, filled[at - 1], availability, zone: zone) ||
            changed;
        if (at < filled.length) {
          runFirst = filled[at];
        }
      }
    }
    if (seriesAnswer != null) {
      changed =
          _applySeriesAnswer(read, seriesAnswer, filled, opened, edges) ||
          changed;
    }
    final answered = <String>{};
    final updated = <CalendarEntry<T>>[];
    // Takes [entry] as of the clock [taken]: the read's send for what the
    // read answered, or a later value's clock for an occurrence of the
    // value the read takes in place of its own, which is the store's own
    // and so no answer of the source a write's answer is checked against.
    void take(CalendarEntry<T> entry, int taken, [CalendarEntry<T>? own]) {
      final id = entry.id!;
      answered.add(id);
      _stored(id, own);
      final time = _timeOf(id, at);
      if (time != null && time.at > taken) {
        if (taken != at) {
          return;
        }
        if (_checksRead(time, at)) {
          final held = _stored(id);
          if (_differs(held, entry)) {
            _markBoth(held, entry);
          }
          return;
        }
        if (time.forgottenBy == null) {
          return;
        }
        final beneath = time.beneath;
        if (beneath != null && beneath.at > at) {
          if (!_checksRead(beneath, at)) {
            return;
          }
          // The entry held under the write's stamp is forgotten, by a read
          // that filled its days, so only this read's entry is read again.
          if (!(_newestFillAt > at && _filledAfter(entry, at))) {
            _markBoth(null, entry);
            return;
          }
        }
      }
      if (_newestFillAt > taken && _filledAfter(entry, taken)) {
        final first = math.max(
          CalendarDates.dayNumber(entry.start),
          read.first,
        );
        final last = math.min(
          CalendarDates.lastDayNumberOf(entry.start, entry.end),
          read.last,
        );
        for (var day = first; day <= last; day++) {
          final record = _days[day]!;
          if (record.filledAt == at) {
            _markDayChanged(day, record, _clock);
          }
        }
        return;
      }
      _setTime(id, taken);
      if (_differs(_stored(id), entry)) {
        updated.add(entry);
      }
    }

    for (final entry in entries) {
      take(entry, at);
    }
    for (final (:occurrence, at: taken)
        in seriesAnswer?.occurrences ??
            const <({CalendarEntry<Never> occurrence, int at})>[]) {
      final recorded = seriesAnswer!.recorded.contains(
        occurrence.occurrenceKey!.seriesId,
      );
      take(occurrence, taken, recorded ? occurrence : null);
    }
    if (updated.isNotEmpty) {
      _index.putAll(updated);
      changed = true;
    }
    Set<String>? contradicted;
    for (final day in filled) {
      for (final entry in _index.storedOn(day)) {
        final id = entry.id!;
        if (answered.contains(id)) {
          continue;
        }
        final time = _entryTimes[id];
        if (time != null && time.at > at) {
          if (_checksRead(time, at) && (contradicted ??= <String>{}).add(id)) {
            _markBoth(entry, null);
          }
          continue;
        }
        _index.forget(id);
        _setTime(
          id,
          at,
          forgottenBy: read,
          beneath: time == null || time.forgottenBy == null
              ? time
              : time.beneath,
        );
        _markDaysOf(entry, at, except: read);
        changed = true;
      }
    }
    if (seriesAnswer != null) {
      for (final MapEntry(key: id, value: (:value, :at))
          in seriesAnswer.records.entries) {
        _setRecord(id, value, at);
      }
    }
    return changed;
  }

  /// Throws, for the series a series source answered, a [StateError] for
  /// one with no id or two of one id, and the [ArgumentError]s of
  /// [_checkSeriesClock].
  void _checkAnsweredSeries(List<CalendarSeries<T>> series) {
    final ids = <String>{};
    for (final one in series) {
      final id = one.id;
      if (id == null) {
        throw StateError("The series source read a series with no id.");
      }
      if (!ids.add(id)) {
        throw StateError("The series source read two series of the id $id.");
      }
      _checkSeriesClock(one);
    }
  }

  /// Throws an [ArgumentError] naming `zone` for [series] naming no zone,
  /// and naming `times` for one whose own change holds a time that is not
  /// a `TZDateTime`: a series crosses from a series source on named clocks
  /// only.
  static void _checkSeriesClock(CalendarSeries<Object?> series) {
    if (series.zone == null) {
      throw ArgumentError.value(
        series,
        "zone",
        "A series source answers series naming a zone",
      );
    }
    for (final change in seriesChangesByDay(series).values) {
      final times = change.times;
      if (times != null &&
          (times.start is! TZDateTime || times.end is! TZDateTime)) {
        throw ArgumentError.value(
          series,
          "times",
          "A series source answers own times as TZDateTimes",
        );
      }
    }
  }

  /// [series]' occurrences with a part in the store's days [first] to
  /// [last], on the store's clock ([occurrencesOverDays]).
  List<CalendarEntry<T>> _occurrencesOver(
    CalendarSeries<T> series,
    int first,
    int last,
  ) {
    return occurrencesOverDays(series, first, last, zone);
  }

  /// The occurrences the index holds of the series [id].
  List<CalendarEntry<T>> _heldOccurrences(String id) {
    return <CalendarEntry<T>>[
      for (final occurrence in _index.occurrenceIdsOf(id))
        ?_index.stored(occurrence),
    ];
  }

  /// Sets the record of the series [id] to [value] at the clock [at],
  /// keeping the clock at which the store took the record where it holds
  /// one ([_SeriesRecord.takenAt]), and taking [at] as that clock where it
  /// holds none: a series held since before an adding write was sent is
  /// one the source held then, however often a read, a put or a write's
  /// answer sets its record again.
  void _setRecord(String id, CalendarSeries<T> value, int at) {
    _series[id] = (
      value: value,
      at: at,
      takenAt: _series[id]?.takenAt ?? at,
    );
  }

  /// What set or removed the series [id] after the clock [at]: its record
  /// or its stamp in [_seriesTimes], the later of the two, null where
  /// neither is later; with whether it stamps a write's answer against
  /// which a read sent at [at] is checked.
  ({CalendarSeries<T>? value, int at, bool checksRead})? _laterSeriesTime(
    String id,
    int at,
  ) {
    final record = _series[id];
    final stamp = _seriesTimes[id];
    final recordLater = record != null && record.at > at;
    final stampLater = stamp != null && stamp.at > at;
    if (stampLater && (!recordLater || stamp.at >= record.at)) {
      final after = stamp.checksReadsAfter;
      return (
        value: stamp.value,
        at: stamp.at,
        checksRead: after != null && after < at,
      );
    }
    if (recordLater) {
      return (value: record.value, at: record.at, checksRead: false);
    }
    return null;
  }

  /// Works out what [read]'s answer of [answered] series and [entries]
  /// does to the series the store holds, changing nothing:
  ///
  /// - each answered series that something later than the read's send set
  ///   or removed, a record or a stamp ([_laterSeriesTime]), takes that
  ///   later value in place of the read's, or stays removed, and so does a
  ///   series the read did not answer whose record or stamp is that late,
  ///   joining the answer; the value keeps the clock of what set it, a
  ///   record set at the stamp's clock where it has none. Where that value,
  ///   or that removal, is a write's answer the read is checked against and
  ///   the read answers it otherwise, or leaves out one making an
  ///   occurrence on a day the read fills, the days, read or under a read
  ///   in flight, of the occurrences of either are left changed
  ///   ([_markContestedSeries]);
  /// - each other answered series sets its record at the read's send where
  ///   it makes an occurrence on the read's days, has a record or has an
  ///   occurrence the index holds; a value other than the record's, or one
  ///   the store holds no record of, is first tested over its own days and
  ///   the read days outside them that reads sent later filled
  ///   ([_laterFilledRuns]), an expansion there that throws reported and
  ///   its run taken to hold none of its occurrences: where it makes a live
  ///   occurrence on a day a read sent later filled, it is out of date and
  ///   withheld, the record dropped; otherwise it is applied over the
  ///   read's days and owed over the other read days
  ///   ([_SeriesAnswer.owed]), those runs failed there;
  /// - each series it answered or took a later value of joins
  ///   [_SeriesAnswer.taken], so the records older than the read's send of
  ///   the series it did not answer are tested once the read applies
  ///   ([_testUnansweredRecords]), and a read failing this check tests
  ///   none.
  ///
  /// Throws a [StateError] for an entry whose id an answered series makes
  /// on the read's days, and what an expansion of the read's days throws.
  _SeriesAnswer<T> _seriesAnswerOf(
    _Read read,
    List<CalendarSeries<T>> answered,
    List<CalendarEntry<T>> entries,
  ) {
    final at = read.sentAt;
    final result = _SeriesAnswer<T>();
    final taken = result.taken;
    final made = <String>{};
    List<({int first, int last})>? laterRuns;
    List<CalendarEntry<T>> overRead(CalendarSeries<T> series) {
      final occurrences = _occurrencesOver(series, read.first, read.last);
      for (final occurrence in occurrences) {
        made.add(occurrence.id!);
      }
      return occurrences;
    }

    for (final value in answered) {
      final id = value.id!;
      taken.add(id);
      final record = _series[id];
      final later = _laterSeriesTime(id, at);
      if (later != null) {
        final laterValue = later.value;
        if (later.checksRead && _seriesDiffers(laterValue, value)) {
          result.contradicted[id] = <CalendarSeries<T>>[value];
        }
        if (laterValue == null) {
          continue;
        }
        final occurrences = overRead(laterValue);
        result.addOccurrences(occurrences, later.at);
        if (identical(laterValue, record?.value)) {
          result.recorded.add(id);
        }
        if (record == null && occurrences.isNotEmpty) {
          result.records[id] = (value: laterValue, at: later.at);
        }
        continue;
      }
      final occurrences = overRead(value);
      if (record == null &&
          occurrences.isEmpty &&
          _index.occurrenceIdsOf(id).isEmpty) {
        continue;
      }
      if (record != null && !_seriesDiffers(record.value, value)) {
        result.addOccurrences(occurrences, at);
        result.recorded.add(id);
        result.records[id] = (value: value, at: at);
        continue;
      }
      final failed = <({int first, int last})>[];
      var late = false;
      if (_newestFillAt > at) {
        final later = _occurrencesOverRuns(
          value,
          laterRuns ??= _laterFilledRuns(read),
          failed,
        );
        late =
            occurrences.any((occurrence) {
              return _filledAfter(occurrence, at);
            }) ||
            later.any((occurrence) {
              return _filledAfter(occurrence, at);
            });
      }
      if (late) {
        result.withheld[id] = occurrences;
        if (record != null) {
          result.dropped[id] = true;
        }
        continue;
      }
      result.addOccurrences(occurrences, at);
      result.owed[id] = failed;
      result.records[id] = (value: value, at: at);
    }
    for (final id in <String>{..._series.keys, ..._seriesTimes.keys}) {
      if (taken.contains(id)) {
        continue;
      }
      final later = _laterSeriesTime(id, at);
      final laterValue = later?.value;
      if (later == null || laterValue == null) {
        continue;
      }
      taken.add(id);
      final occurrences = overRead(laterValue);
      result.addOccurrences(occurrences, later.at);
      if (identical(laterValue, _series[id]?.value)) {
        result.recorded.add(id);
      }
      if (later.checksRead &&
          occurrences.any((occurrence) {
            return _fillsDayOf(read, occurrence);
          })) {
        result.contradicted[id] = <CalendarSeries<T>>[];
      }
      if (_series[id] == null && occurrences.isNotEmpty) {
        result.records[id] = (value: laterValue, at: later.at);
      }
    }
    for (final entry in entries) {
      if (made.contains(entry.id)) {
        throw StateError(
          "The data source read the entry ${entry.id}, an occurrence's id "
          "that an answered series makes on the read's days.",
        );
      }
    }
    return result;
  }

  /// The runs of the read days outside [read] that reads sent after it
  /// filled ([_laterFills]).
  List<({int first, int last})> _laterFilledRuns(_Read read) {
    final days = <int>{};
    for (final (:sentAt, :runs) in _laterFills) {
      if (sentAt <= read.sentAt) {
        continue;
      }
      for (final (:first, :last) in runs) {
        for (var day = first; day <= last; day++) {
          if (day < read.first || day > read.last) {
            days.add(day);
          }
        }
      }
    }
    return _runsOf(days);
  }

  /// The occurrences [value] makes over [runs], by one expansion of each,
  /// adding to [failed] each run over which its expansion threw, reported
  /// through [FlutterError.reportError].
  List<CalendarEntry<T>> _occurrencesOverRuns(
    CalendarSeries<T> value,
    List<({int first, int last})> runs,
    List<({int first, int last})> failed,
  ) {
    final made = <CalendarEntry<T>>[];
    for (final run in runs) {
      try {
        made.addAll(_occurrencesOver(value, run.first, run.last));
      } on Object catch (exception, stack) {
        _reportSeriesError(exception, stack);
        failed.add(run);
      }
    }
    return made;
  }

  /// Drops the entries of [_laterFills] that no read in flight was sent
  /// before, so the log holds only what a read in flight tests against.
  void _pruneLaterFills() {
    if (_reads.isEmpty) {
      _laterFills.clear();
      return;
    }
    _laterFills.removeWhere((fill) {
      return !_reads.any((read) {
        return read.sentAt < fill.sentAt;
      });
    });
  }

  /// Whether [entry] covers a day [read] fills: one it opens, or a read day
  /// whose last fill was sent before it.
  bool _fillsDayOf(_Read read, CalendarEntry<T> entry) {
    final first = math.max(CalendarDates.dayNumber(entry.start), read.first);
    final last = math.min(
      CalendarDates.lastDayNumberOf(entry.start, entry.end),
      read.last,
    );
    for (var day = first; day <= last; day++) {
      final record = _days[day];
      if (record == null || record.filledAt < read.sentAt) {
        return true;
      }
    }
    return false;
  }

  /// Joins to [answer]'s drops each record older than [read]'s send of a
  /// series the read left unanswered ([_SeriesAnswer.taken]) that the read
  /// shows out of date, in the order of [_series]: first one walk of the
  /// entries the index holds on [filled], the days the read fills, finds
  /// those of which an occurrence there is stamped no later than the read's
  /// send; then each other is expanded over the runs of [opened], the days
  /// the read opened, in order, up to the first run where it makes an
  /// occurrence, which shows it out of date, an expansion that throws
  /// reported and taking it as out of date. So the walk costs the entries
  /// on the filled days, whatever else the store holds of those series.
  void _testUnansweredRecords(
    _Read read,
    _SeriesAnswer<T> answer,
    List<int> filled,
    List<int> opened,
    Map<String, Map<int, _EdgeExpansion<T>>>? edges,
  ) {
    final at = read.sentAt;
    final tested = <String>{
      for (final MapEntry(key: id, value: record) in _series.entries)
        if (!answer.taken.contains(id) && record.at < at) id,
    };
    if (tested.isEmpty) {
      return;
    }
    final outOfDate = <String>{};
    for (final day in filled) {
      for (final entry in _index.storedOn(day)) {
        noteUnansweredRecordExamine();
        final seriesId = entry.occurrenceKey?.seriesId;
        if (seriesId == null ||
            !tested.contains(seriesId) ||
            outOfDate.contains(seriesId)) {
          continue;
        }
        final time = _entryTimes[entry.id!];
        if (time == null || time.at <= at) {
          outOfDate.add(seriesId);
        }
      }
    }
    for (final id in tested) {
      var dropped = outOfDate.contains(id);
      if (!dropped && opened.isNotEmpty) {
        final expanded = edges?[id];
        try {
          for (final (:first, :last) in _runsOf(opened)) {
            final edge = expanded?[first];
            if (edge != null && edge.last == last) {
              final failure = edge.failure;
              if (failure != null) {
                _reportSeriesError(failure.exception, failure.stack);
                dropped = true;
                break;
              }
              if (edge.made.isNotEmpty) {
                dropped = true;
                break;
              }
              continue;
            }
            if (_occurrencesOver(_series[id]!.value, first, last).isNotEmpty) {
              dropped = true;
              break;
            }
          }
        } on Object catch (exception, stack) {
          _reportSeriesError(exception, stack);
          dropped = true;
        }
      }
      if (dropped) {
        answer.dropped[id] = false;
      }
    }
  }

  /// Applies to the series what [answer] says [read] does to them, before
  /// its entries and occurrences are applied, and returns whether what the
  /// store answers changed, a drop counting as a change. It first tests
  /// the records the read left unanswered over [filled] and [opened], the
  /// days the read fills and those of them it opened
  /// ([_testUnansweredRecords]), which only a read that passed its
  /// answer's check reaches, and last applies each value it sets otherwise
  /// than `==` to the record over the read's days, owing it over the other
  /// blocks and deriving them ([_oweSeries]), whose puts and forgets count
  /// as a change.
  bool _applySeriesAnswer(
    _Read read,
    _SeriesAnswer<T> answer,
    List<int> filled,
    List<int> opened,
    Map<String, Map<int, _EdgeExpansion<T>>>? edges,
  ) {
    _testUnansweredRecords(read, answer, filled, opened, edges);
    final at = read.sentAt;
    var changed = false;
    if (answer.contradicted.isNotEmpty) {
      final tick = ++_clock;
      for (final MapEntry(key: id, value: values)
          in answer.contradicted.entries) {
        _markContestedSeries(id, values, tick);
      }
    }
    for (final MapEntry(key: id, value: outOfDate) in answer.dropped.entries) {
      _dropSeries(id, read, outOfDate ? _clock : at);
      changed = true;
    }
    for (final occurrences in answer.withheld.values) {
      for (final occurrence in occurrences) {
        final first = math.max(
          CalendarDates.dayNumber(occurrence.start),
          read.first,
        );
        final last = math.min(
          CalendarDates.lastDayNumberOf(occurrence.start, occurrence.end),
          read.last,
        );
        for (var day = first; day <= last; day++) {
          final record = _days[day]!;
          if (record.filledAt == at) {
            _markDayChanged(day, record, _clock);
            record.droppedAt = math.max(record.droppedAt, _clock);
          }
        }
      }
    }
    for (final MapEntry(key: id, value: failed) in answer.owed.entries) {
      changed = _oweSeries(read, answer, id, failed) || changed;
    }
    return changed;
  }

  /// Applies the value [read] sets as the record of the series [id]
  /// otherwise than `==` to it ([_SeriesAnswer.owed]), before the read's
  /// entries and occurrences are taken, and returns whether what the store
  /// answers changed. It first replaces the value the series owes, if any,
  /// which no derivation works out after ([_supersede]). It then forgets
  /// each held occurrence of the series filed under the read's days that
  /// the read does not answer and no stamp later than its send keeps,
  /// stamping it at that send, and where the replaced value is one a zone
  /// change carried, which no derivation worked out over the read's days
  /// before the apply, leaving the forget's record for the replay
  /// ([_Superseded.decided]); marks changed each of [failed], the runs of
  /// the read days later reads filled over which the value's expansion
  /// threw; and owes the value ([_OwedValue]) over each block holding an
  /// open day, less those of the read's days holding none outside them. A
  /// read leaving no block pending owes nothing, its value then joining
  /// the series' kept values as their newest where it has any.
  bool _oweSeries(
    _Read read,
    _SeriesAnswer<T> answer,
    String id,
    List<({int first, int last})> failed,
  ) {
    final at = read.sentAt;
    final replacesCarried = _owed[id]?.old != null;
    _supersede(id, at);
    final own = <String>{
      for (final (:occurrence, at: _) in answer.occurrences)
        if (occurrence.occurrenceKey?.seriesId == id) occurrence.id!,
    };
    var changed = false;
    final seen = <String>{};
    for (var day = read.first; day <= read.last; day++) {
      for (final entry in _index.storedOn(day)) {
        final entryId = entry.id!;
        if (entry.occurrenceKey?.seriesId != id ||
            own.contains(entryId) ||
            !seen.add(entryId)) {
          continue;
        }
        final time = _entryTimes[entryId];
        if (time != null && time.at > at) {
          continue;
        }
        final forgotten = _index.forget(entryId);
        if (forgotten != null) {
          _setTime(entryId, at);
          if (replacesCarried) {
            _superseded[id]?.decided[entryId] = (
              start: forgotten.start,
              end: forgotten.end,
              stamp: time,
              forgettingValueAt: at,
            );
          }
          changed = true;
        }
      }
    }
    for (final (:first, :last) in failed) {
      _markChanged(first, last, ++_clock);
    }
    final kept = <String>{...own};
    for (final MapEntry(key: entryId, value: time) in _entryTimes.entries) {
      if (time.at > at && occurrenceKeyOfId(entryId)?.seriesId == id) {
        kept.add(entryId);
      }
    }
    final owed = _OwedValue<T>(
      value: answer.records[id]!.value,
      at: at,
      first: read.first,
      last: read.last,
      number: _owedCount + 1,
      markAt: ++_clock,
      stamps: _inFlight,
      prunes: _entryTimePrunes,
      failed: List<({int first, int last})>.of(failed),
      kept: kept,
    );
    for (var block = read.first >> 5; block <= read.last >> 5; block++) {
      if (_blockMarks.containsKey(block) &&
          !_holdsOpenDayOutside(block, read.first, read.last)) {
        owed.derived.add(block);
      }
    }
    owed.pending = _blockMarks.length - owed.derived.length;
    final superseded = _superseded[id];
    if (owed.pending == 0) {
      if (superseded != null) {
        _keepWorked(superseded, owed);
      }
      return changed;
    }
    _owedCount = owed.number;
    _settled.clear();
    _owed[id] = owed;
    superseded?.bound = at;
    final named = _seriesLocks[id]?.named;
    if (named != null) {
      _stored(named);
    }
    return true;
  }

  /// Replaces the value the series [id] owes, if any, as a read sent at
  /// the clock [at] answers the series otherwise: the value leaves
  /// [_owed] unworked and is kept as a replaced value in [_superseded]
  /// while a read or a write sent before [at] is in flight, noted in
  /// [debugSupersededValueCount]; where the series owes none, its newest
  /// kept value, if any, takes [at] as its successor's send. The series'
  /// kept values are then pruned ([_pruneSuperseded]).
  void _supersede(String id, int at) {
    final owed = _owed.remove(id);
    if (owed != null) {
      if (_owed.isEmpty) {
        _settled.clear();
      }
      owed
        ..kind = _KeptKind.replaced
        ..successorAt = at
        ..order = _dayOrder - 1
        ..stood = owed.stamps && owed.prunes == _entryTimePrunes;
      final superseded = _superseded[id] ??= _Superseded<T>(owed.at);
      superseded.values.add(owed);
      _pruneSuperseded(id);
      if (identical(_superseded[id]?.values.last, owed)) {
        noteSupersededValue();
      }
      return;
    }
    final superseded = _superseded[id];
    if (superseded == null) {
      return;
    }
    superseded.values.last.successorAt ??= at;
    _pruneSuperseded(id);
  }

  /// Adds [owed], worked out or owed nowhere by its read, to [superseded],
  /// its series' kept values, as their newest, whose send bounds the calls
  /// that replay them ([_Superseded.bound]).
  void _keepWorked(_Superseded<T> superseded, _OwedValue<T> owed) {
    owed
      ..kind = _KeptKind.worked
      ..order = _dayOrder
      ..stood = owed.stamps && owed.prunes == _entryTimePrunes;
    superseded.values.add(owed);
    superseded.bound = owed.at;
  }

  /// Drops the values of the series [id] kept in [_superseded], oldest
  /// first, that no read or write in flight was sent before the send of
  /// the read that answered the series after them
  /// ([_earliestSendInFlight]), and the series' entry once it keeps no
  /// value with such a successor: no call left compares the stamps they
  /// would set.
  void _pruneSuperseded(String id) {
    final superseded = _superseded[id];
    if (superseded == null) {
      return;
    }
    final earliest = _earliestSendInFlight();
    final values = superseded.values;
    var dropped = 0;
    while (dropped < values.length) {
      final successorAt = values[dropped].successorAt;
      if (successorAt == null ||
          (earliest != null && earliest < successorAt)) {
        break;
      }
      dropped++;
    }
    if (dropped > 0) {
      values.removeRange(0, dropped);
    }
    if (values.every((value) {
      return value.successorAt == null;
    })) {
      _superseded.remove(id);
    }
  }

  /// The stamp that a comparison of [id] by a call sent at the clock
  /// [sentAt] reads: [_entryTimes]' own, but where [id] names an
  /// occurrence of a series keeping replaced values ([_superseded]), the
  /// call was sent before the series' newest value and the index does not
  /// hold the id, the stamp the derivations of every value the series kept
  /// would have left on it ([_replay]). A read's take, a write's answer and
  /// its contradiction test read it, each once the id is settled
  /// ([_stored]).
  _EntryTime? _timeOf(String id, int sentAt) {
    if (_superseded.isEmpty) {
      return _entryTimes[id];
    }
    final key = occurrenceKeyOfId(id);
    final superseded = key == null ? null : _superseded[key.seriesId];
    if (key == null ||
        superseded == null ||
        sentAt >= superseded.bound ||
        _index.stored(id) != null) {
      return _entryTimes[id];
    }
    return _replay(id, key, superseded);
  }

  /// The stamp the derivations of every value [superseded] keeps for the
  /// series of [key], [id]'s, and of the value it owes, would have left on
  /// [id], the index holding none of it: from the id's latest set or forget
  /// ([_Superseded.decided]), or with none from its stamp and no span, it
  /// folds the values oldest first. A value applies the recorded forget
  /// where it made it, a span being held; leaves the id where it or a later
  /// value keeps it, or the stamp is above its send; and otherwise, where
  /// replaced, decides the id as its own derivation of its id blocks would
  /// have ([_replayValue]), noted in [debugSupersededReplayCount], and
  /// where worked out or owed, drops a span an earlier value replayed. Each
  /// value that drops or makes the span stamps its send where its stamps
  /// stood. Nothing it expands is reported or marks a day.
  _EntryTime? _replay(
    String id,
    CalendarOccurrenceKey key,
    _Superseded<T> superseded,
  ) {
    final record = superseded.decided[id];
    final recordStart = record?.start;
    final recordEnd = record?.end;
    _Span? span = recordStart == null || recordEnd == null
        ? null
        : (start: recordStart, end: recordEnd, replayed: false);
    var stamp = record == null ? _entryTimes[id] : record.stamp;
    final forgettingValueAt = record?.forgettingValueAt;
    final owed = _owed[key.seriesId];
    final values = <_OwedValue<T>>[...superseded.values, ?owed];
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      final isOwed = identical(value, owed);
      final stood = isOwed
          ? value.stamps && value.prunes == _entryTimePrunes
          : value.stood;
      final stampOf = stood ? _EntryTime(value.at) : stamp;
      if (span != null && value.at == forgettingValueAt) {
        span = null;
        stamp = stampOf;
        continue;
      }
      var leaves = stamp != null && stamp.at > value.at;
      for (var later = i; !leaves && later < values.length; later++) {
        leaves = values[later].kept.contains(id);
      }
      if (leaves) {
        continue;
      }
      if (!isOwed && value.kind == _KeptKind.replaced) {
        noteSupersededReplay();
        final decision = _replayValue(value, key, id, span);
        span = decision.span;
        if (decision.stamps) {
          stamp = stampOf;
        }
      } else if (span != null && span.replayed) {
        span = null;
        stamp = stampOf;
      }
    }
    return stamp;
  }

  /// The decision of [id], of [key], that [value], a replaced value, would
  /// have made in its derivations of its id blocks, [span] held before it:
  /// the span after it and whether it stamps. Its id blocks are the blocks
  /// pending for it at its order that hold an open day at its order of
  /// [span] or of its occurrence of [key]'s date, every block pending for
  /// it where that lookup throws, taken in the order [_pendingBlocksOf]
  /// gives them: ascending, or [_OldClock.pending]'s for a value a zone
  /// change carried. Each block's expansion over its runs at the value's
  /// order ([_expansionOf]) makes the span its occurrence of the id where
  /// that has a part on a read day at its order outside its own days, its
  /// failed runs and the runs thrown in the blocks taken so far; and
  /// otherwise drops a span with an open day in the block, unless the span
  /// lies on a run that threw there and on an open day of another block
  /// outside those failed runs, which decides it: taken next where pending
  /// for the value, and leaving the span otherwise. Where no block made or
  /// dropped the span, one replayed by an earlier value with an open day in
  /// a block the value had worked out is dropped, as that derivation would
  /// have.
  ({_Span? span, bool stamps}) _replayValue(
    _OwedValue<T> value,
    CalendarOccurrenceKey key,
    String id,
    _Span? span,
  ) {
    final lookup = value.lookups[id] ??= _lookupOf(value, key);
    final pending = _pendingBlocksOf(value);
    final List<int> queue;
    if (lookup.threw) {
      queue = pending;
    } else {
      final blocks = <int>{
        if (span != null) ..._blocksAtOrder(value, span.start, span.end),
        if (lookup.occurrence case final occurrence?)
          ..._blocksAtOrder(value, occurrence.start, occurrence.end),
      };
      queue = <int>[
        for (final block in pending)
          if (blocks.contains(block)) block,
      ];
    }
    var held = span;
    final thrown = <({int first, int last})>[];
    final taken = <int>{};
    var decided = false;
    var stamps = false;
    while (queue.isNotEmpty) {
      final block = queue.removeAt(0);
      if (!taken.add(block)) {
        continue;
      }
      final expansion = _expansionOf(value, block);
      thrown.addAll(expansion.threw);
      CalendarEntry<T>? made;
      for (final occurrence in expansion.made) {
        if (occurrence.id == id) {
          made = occurrence;
          break;
        }
      }
      if (made != null &&
          _onReadDayAtOrder(value, made.start, made.end, thrown)) {
        held = (start: made.start, end: made.end, replayed: true);
        decided = true;
        stamps = true;
        continue;
      }
      final current = held;
      if (current == null ||
          !_blocksAtOrder(value, current.start, current.end).contains(block)) {
        continue;
      }
      final other = _replayDecidingBlock(
        value,
        current,
        expansion.threw,
        block,
        thrown,
      );
      if (other != null) {
        if (!taken.contains(other) && _isPendingAtOrder(value, other)) {
          queue.insert(0, other);
        }
        continue;
      }
      held = null;
      decided = true;
      stamps = true;
    }
    final current = held;
    if (!decided &&
        current != null &&
        current.replayed &&
        value.old == null) {
      for (final block in _blocksAtOrder(value, current.start, current.end)) {
        if (value.derived.contains(block)) {
          held = null;
          stamps = true;
          break;
        }
      }
    }
    return (span: held, stamps: stamps);
  }

  /// [value]'s occurrence of [key]'s date on the store's clock, or on the
  /// old clock of a value a zone change carried, or whether the lookup
  /// threw, for its replay.
  ({CalendarEntry<T>? occurrence, bool threw}) _lookupOf(
    _OwedValue<T> value,
    CalendarOccurrenceKey key,
  ) {
    final clock = value.old == null ? zone : value.old!.zone;
    try {
      return (
        occurrence: value.value.occurrenceOn(key.date)?.onClockOf(clock),
        threw: false,
      );
    } on Object {
      return (occurrence: null, threw: true);
    }
  }

  /// [value]'s expansion of [block], once per value and block: over the
  /// runs of the block's days open at the value's order outside its own
  /// days and its failed runs, on the old clock for a value a zone change
  /// carried, each run whose expansion throws making nothing, its throw
  /// neither reported nor marking a day.
  _BlockExpansion<T> _expansionOf(_OwedValue<T> value, int block) {
    return value.expansions[block] ??= () {
      final start = block << 5;
      final clock = value.old == null ? zone : value.old!.zone;
      final made = <CalendarEntry<T>>[];
      final threw = <({int first, int last})>[];
      for (final run in _runsOf(<int>[
        for (var day = start; day < start + 32; day++)
          if (_isOpenAtOrder(value, day) &&
              (day < value.first || day > value.last) &&
              !_inRuns(value.failed, day))
            day,
      ])) {
        try {
          made.addAll(
            occurrencesOverDays(value.value, run.first, run.last, clock),
          );
        } on Object {
          threw.add(run);
        }
      }
      return (made: made, threw: threw);
    }();
  }

  /// The blocks pending for [value], a replaced value, at its replacement:
  /// ascending, those whose first mark is below its number that it had not
  /// derived ([_blockFirstMarks]); and for a value a zone change carried,
  /// its old blocks still pending, in [_OldClock.pending]'s order.
  List<int> _pendingBlocksOf(_OwedValue<T> value) {
    final old = value.old;
    if (old != null) {
      return List<int>.of(old.pending);
    }
    return <int>[
      for (final block in _blockFirstMarks.keys)
        if (_isPendingAtOrder(value, block)) block,
    ]..sort();
  }

  /// Whether [block] was pending for [value], a replaced value, at its
  /// replacement.
  bool _isPendingAtOrder(_OwedValue<T> value, int block) {
    final old = value.old;
    if (old != null) {
      return old.pending.contains(block);
    }
    final mark = _blockFirstMarks[block];
    return mark != null &&
        mark < value.number &&
        !value.derived.contains(block);
  }

  /// Whether [day] was open at [value]'s order: open, and opened by no
  /// read applied after it; for a value a zone change carried, a day of
  /// [_OldClock.open].
  bool _isOpenAtOrder(_OwedValue<T> value, int day) {
    final old = value.old;
    if (old != null) {
      return _inRuns(old.open, day);
    }
    return _index.isOpen(day) &&
        (_days[day]?.openedOrder ?? 0) <= value.order;
  }

  /// The first and last of the days from [start] to [end] on [value]'s
  /// clock: the store's, or the old clock of a value a zone change carried.
  ({int first, int last}) _daysOfValue(
    _OwedValue<T> value,
    DateTime start,
    DateTime end,
  ) {
    final old = value.old;
    if (old != null) {
      return _daysOnClock(start, end, old.zone);
    }
    return (
      first: CalendarDates.dayNumber(start),
      last: CalendarDates.lastDayNumberOf(start, end),
    );
  }

  /// The first and last of the days from [start] to [end] on [clock]'s
  /// clock, the device's where it is null.
  static ({int first, int last}) _daysOnClock(
    DateTime start,
    DateTime end,
    Location? clock,
  ) {
    final from = clock == null ? start.toLocal() : TZDateTime.from(start, clock);
    final to = clock == null ? end.toLocal() : TZDateTime.from(end, clock);
    return (
      first: CalendarDates.dayNumber(from),
      last: CalendarDates.lastDayNumberOf(from, to),
    );
  }

  /// The blocks of the days from [start] to [end] on [value]'s clock open
  /// at [value]'s order.
  Set<int> _blocksAtOrder(_OwedValue<T> value, DateTime start, DateTime end) {
    final (:first, :last) = _daysOfValue(value, start, end);
    return <int>{
      for (var day = first; day <= last; day++)
        if (_isOpenAtOrder(value, day)) day >> 5,
    };
  }

  /// Whether the days from [start] to [end] on [value]'s clock hold a day
  /// read at [value]'s order, or of [_OldClock.read] for a value a zone
  /// change carried, outside its own days, its failed runs and [thrown].
  bool _onReadDayAtOrder(
    _OwedValue<T> value,
    DateTime start,
    DateTime end,
    List<({int first, int last})> thrown,
  ) {
    final (:first, :last) = _daysOfValue(value, start, end);
    final old = value.old;
    for (var day = first; day <= last; day++) {
      final read = old != null
          ? _inRuns(old.read, day)
          : (_days[day]?.readOrder ?? value.order + 1) <= value.order;
      if (read &&
          (day < value.first || day > value.last) &&
          !_inRuns(value.failed, day) &&
          !_inRuns(thrown, day)) {
        return true;
      }
    }
    return false;
  }

  /// The block other than [block] that decides [span] in [value]'s replay,
  /// as [_decidingBlock] answers for a derivation: where the span lies on
  /// a run of [threw], those [block]'s expansion threw over, and on a day
  /// of another block open at the value's order outside its failed runs
  /// and [thrown], the runs thrown so far, that block; null otherwise.
  int? _replayDecidingBlock(
    _OwedValue<T> value,
    _Span span,
    List<({int first, int last})> threw,
    int block,
    List<({int first, int last})> thrown,
  ) {
    final (:first, :last) = _daysOfValue(value, span.start, span.end);
    var onThrown = false;
    int? other;
    for (var day = first; day <= last; day++) {
      if (day >> 5 == block) {
        onThrown = onThrown || _inRuns(threw, day);
      } else if (other == null &&
          _isOpenAtOrder(value, day) &&
          !_inRuns(value.failed, day) &&
          !_inRuns(thrown, day)) {
        other = day >> 5;
      }
    }
    return onThrown ? other : null;
  }

  /// Writes into [_entryTimes] the stamp each series' kept values leave on
  /// each id they may decide that the index does not hold ([_replay]), so
  /// a write or a create in flight across a zone change, which clears
  /// them, compares what they set: the ids of their records, and those
  /// each replaced value makes over the blocks pending for it at its
  /// order, which it expands there unreported.
  void _materializeSuperseded() {
    for (final superseded in _superseded.values) {
      final candidates = <String>{...superseded.decided.keys};
      for (final value in superseded.values) {
        if (value.kind != _KeptKind.replaced) {
          continue;
        }
        for (final block in _pendingBlocksOf(value)) {
          for (final occurrence in _expansionOf(value, block).made) {
            candidates.add(occurrence.id!);
          }
        }
      }
      for (final id in candidates) {
        final key = occurrenceKeyOfId(id);
        if (key == null || _index.stored(id) != null) {
          continue;
        }
        final stamp = _replay(id, key, superseded);
        if (stamp == null) {
          _entryTimes.remove(id);
        } else {
          _entryTimes[id] = stamp;
        }
      }
    }
  }

  /// The earliest send of a read or a write in flight, null where none is:
  /// an entry write by its send, a series write holding a lock by its
  /// lock's send and not before it is sent, and a create, whose send the
  /// store keeps nowhere, as 0, before every send. A series write holding
  /// no lock, a create of a series with no id, detaches no entry, so its
  /// answer compares no entry's stamp, and it does not count.
  int? _earliestSendInFlight() {
    if (_creating > 0) {
      return 0;
    }
    int? earliest;
    void take(int sent) {
      final now = earliest;
      if (now == null || sent < now) {
        earliest = sent;
      }
    }

    for (final read in _reads) {
      take(read.sentAt);
    }
    _writesSentAt.values.forEach(take);
    for (final lock in _seriesLocks.values) {
      final sent = lock.sentAt;
      if (sent != null) {
        take(sent);
      }
    }
    return earliest;
  }

  /// Derives each series [_owed] holds pending at [block], over a copy of
  /// their ids, then raises the block's mark to the [_owedCount] it read
  /// on entry, noting each series it tests in
  /// [debugSeriesBlockExamineCount]. Once its derivations are done it
  /// reports the throws they met, then runs again while a read re-entering
  /// the store from a report has left a value owed above the mark it
  /// raised. It derives none of the series in [skip], and where one of
  /// them is pending at [block] it raises no mark, so the block stays
  /// pending for them.
  void _deriveBlock(int block, {Set<String> skip = const <String>{}}) {
    while (true) {
      final count = _owedCount;
      final errors = <_DerivationError>[];
      var skipped = false;
      for (final id in List<String>.of(_owed.keys)) {
        noteSeriesBlockExamine();
        final owed = _owed[id];
        if (owed != null && skip.contains(id)) {
          skipped = skipped || _isPending(owed, block);
          continue;
        }
        _deriveIfPending(id, block, errors);
      }
      final mark = _blockMarks[block];
      if (!skipped && mark != null && mark < count) {
        _blockMarks[block] = count;
      }
      _reportDerivationErrors(errors);
      final now = _blockMarks[block];
      if (now == null ||
          now >= _owedCount ||
          _owed.isEmpty ||
          (skipped && _owedCount == count)) {
        return;
      }
    }
  }

  /// Derives the block of [day] where it is marked below [_owedCount]
  /// ([_deriveBlock]), looking nothing up while nothing is owed.
  void _deriveDay(int day) {
    if (_owed.isEmpty) {
      return;
    }
    noteSeriesBlockExamine();
    final block = day >> 5;
    final mark = _blockMarks[block];
    if (mark != null && mark < _owedCount) {
      _deriveBlock(block);
    }
  }

  /// Derives each block of the days [first] to [last] marked below
  /// [_owedCount] ([_deriveBlock]), looking nothing up while nothing is
  /// owed: it walks the span's blocks, or where the span holds more blocks
  /// than are marked, the marked blocks within it, collected first, since
  /// a derivation's report may re-enter the store and open days. It walks
  /// again while a read re-entering the store from a report has left a
  /// value owed, which may be pending at a block it has passed.
  void _deriveDays(int first, int last) {
    if (_owed.isEmpty) {
      return;
    }
    final from = first >> 5;
    final to = last >> 5;
    int? count;
    while (_owed.isNotEmpty && count != _owedCount) {
      count = _owedCount;
      if (to - from + 1 > _blockMarks.length) {
        final blocks = <int>[
          for (final block in _blockMarks.keys)
            if (block >= from && block <= to) block,
        ];
        for (final block in blocks) {
          _deriveMarkedBlock(block);
        }
      } else {
        for (var block = from; block <= to; block++) {
          _deriveMarkedBlock(block);
        }
      }
    }
  }

  /// Derives [block] ([_deriveBlock]) where its mark is below
  /// [_owedCount], an owed value being pending there.
  void _deriveMarkedBlock(int block) {
    noteSeriesBlockExamine();
    final mark = _blockMarks[block];
    if (mark != null && mark < _owedCount) {
      _deriveBlock(block);
    }
  }

  /// The entry the index stores under [id], once the value the series of
  /// the occurrence [id] names owes is derived where the occurrence lies
  /// ([_settle]). While nothing is owed, for an id it settled since a
  /// value was last owed ([_settled]), and for an occurrence the owed
  /// value keeps, it reads the index alone. It reports the throws its
  /// derivations met once they are done, and settles the id again while a
  /// read re-entering the store from a report has left a value owed.
  CalendarEntry<T>? _stored(String id, [CalendarEntry<T>? own]) {
    while (_owed.isNotEmpty && !_settled.contains(id)) {
      _settled.add(id);
      final count = _owedCount;
      final errors = <_DerivationError>[];
      _settle(id, own, errors);
      _reportDerivationErrors(errors);
      if (_owedCount == count) {
        break;
      }
    }
    return _index.stored(id);
  }

  /// Derives, for [_stored], the value the series of the occurrence [id]
  /// names owes over the pending blocks of the held entry's open days, and
  /// where the index then holds no entry of the id, over those of the open
  /// days of the value's occurrence of its date, [own], an occurrence of a
  /// read's answer made from the record or a value `==` to it, standing for
  /// it: a lookup that throws derives the series whole, unreported. A value
  /// a read replaced is derived nowhere. Adds the derivations' throws to
  /// [errors].
  void _settle(
    String id,
    CalendarEntry<T>? own,
    List<_DerivationError> errors,
  ) {
    final key = occurrenceKeyOfId(id);
    if (key == null) {
      return;
    }
    final seriesId = key.seriesId;
    final owed = _owed[seriesId];
    if (owed == null || owed.kept.contains(id)) {
      return;
    }
    final held = _index.stored(id);
    if (held != null) {
      for (final block in _blocksOf(held)) {
        _deriveIfPending(seriesId, block, errors);
      }
      if (_index.stored(id) != null) {
        return;
      }
    }
    final now = _owed[seriesId];
    if (now == null) {
      return;
    }
    CalendarEntry<T>? occurrence = own;
    if (occurrence == null) {
      try {
        occurrence = now.value.occurrenceOn(key.date)?.onClockOf(zone);
      } on Object {
        _deriveWhole(seriesId, errors);
        return;
      }
    }
    if (occurrence != null) {
      for (final block in _blocksOf(occurrence)) {
        _deriveIfPending(seriesId, block, errors);
      }
    }
  }

  /// The blocks of the open days [entry] covers.
  Set<int> _blocksOf(CalendarEntry<T> entry) {
    final first = CalendarDates.dayNumber(entry.start);
    final last = CalendarDates.lastDayNumberOf(entry.start, entry.end);
    return <int>{
      for (var day = first; day <= last; day++)
        if (_index.isOpen(day)) day >> 5,
    };
  }

  /// Derives [block] for the series [id] where it is pending for the value
  /// the series owes ([_derive]), adding the throws to [errors].
  void _deriveIfPending(String id, int block, List<_DerivationError> errors) {
    final owed = _owed[id];
    if (owed != null && _isPending(owed, block)) {
      _derive(id, block, errors);
    }
  }

  /// Derives the series [id] over every block pending for the value it
  /// owes, adding the throws to [errors], and returns whether what the
  /// store answers changed: for a value a zone change carried, each old
  /// block still pending for it, in [_OldClock.pending]'s order
  /// ([_decideOldBlock]).
  bool _deriveWhole(String id, List<_DerivationError> errors) {
    final carried = _owed[id];
    final old = carried?.old;
    if (carried != null && old != null) {
      final decided = <int>[];
      var changed = false;
      while (old.pending.isNotEmpty && identical(_owed[id], carried)) {
        changed =
            _decideOldBlock(id, carried, old, old.pending.first, errors, decided) ||
            changed;
      }
      _noteCarriedDerived(id, carried, old, null, decided);
      return changed;
    }
    var changed = false;
    for (final block in List<int>.of(_blockMarks.keys)) {
      final owed = _owed[id];
      if (owed == null) {
        break;
      }
      if (_isPending(owed, block)) {
        changed = _derive(id, block, errors) || changed;
      }
    }
    return changed;
  }

  /// For [read], which opens [opened], derives what the opening's filings
  /// need before the read's days become read: for each owed series, its
  /// owed value is expanded over each run of [opened] holding the read's
  /// first or last day, and over that day alone where the read does not
  /// open it, its occurrences being the read's own where it answered the
  /// series from its record or a value `==` to it
  /// ([_SeriesAnswer.recorded]); then the series is derived over the
  /// pending blocks of the open days of each held occurrence filed under
  /// those two days and of each occurrence those expansions make, an
  /// occurrence covering an opened day and a day outside the read covering
  /// one of those two, and the throws of those derivations are reported.
  /// An expansion that throws derives the series whole and is kept
  /// unreported. Answers, by series id and by a run's first day, the owed
  /// value's expansions of the runs of [opened], each throw kept with its
  /// run, which the test of the records the read leaves unanswered takes
  /// in place of its own ([_testUnansweredRecords]). A value a zone change
  /// carried that [answer] replaces is expanded nowhere.
  Map<String, Map<int, _EdgeExpansion<T>>> _deriveOpenedEdges(
    _Read read,
    List<int> opened,
    _SeriesAnswer<T>? answer,
  ) {
    final runs = _runsOf(opened);
    final firstRun = runs.first.first == read.first
        ? runs.first
        : (first: read.first, last: read.first);
    final lastRun = runs.last.last == read.last
        ? runs.last
        : (first: read.last, last: read.last);
    final edges = <({int first, int last})>[
      firstRun,
      if (lastRun.first != firstRun.first) lastRun,
    ];
    final expansions = <String, Map<int, _EdgeExpansion<T>>>{};
    final errors = <_DerivationError>[];
    for (final id in List<String>.of(_owed.keys)) {
      final owed = _owed[id];
      if (owed == null ||
          (owed.old != null && (answer?.owed.containsKey(id) ?? false))) {
        continue;
      }
      final blocks = <int>{};
      for (final day in <int>{read.first, read.last}) {
        for (final entry in _index.storedOn(day)) {
          if (entry.occurrenceKey?.seriesId == id) {
            blocks.addAll(_blocksOf(entry));
          }
        }
      }
      final own = answer != null && answer.recorded.contains(id);
      var whole = false;
      for (final run in edges) {
        final opens = opened.contains(run.first);
        List<CalendarEntry<T>> made;
        if (own) {
          made = <CalendarEntry<T>>[
            for (final (:occurrence, at: _) in answer.occurrences)
              if (occurrence.occurrenceKey?.seriesId == id &&
                  CalendarDates.dayNumber(occurrence.start) <= run.last &&
                  CalendarDates.lastDayNumberOf(
                        occurrence.start,
                        occurrence.end,
                      ) >=
                      run.first)
                occurrence,
          ];
        } else {
          try {
            made = _occurrencesOver(owed.value, run.first, run.last);
          } on Object catch (exception, stack) {
            whole = true;
            if (opens) {
              (expansions[id] ??= <int, _EdgeExpansion<T>>{})[run.first] = (
                last: run.last,
                made: const <Never>[],
                failure: (exception: exception, stack: stack),
              );
            }
            continue;
          }
        }
        if (opens) {
          (expansions[id] ??= <int, _EdgeExpansion<T>>{})[run.first] = (
            last: run.last,
            made: made,
            failure: null,
          );
        }
        for (final occurrence in made) {
          blocks.addAll(_blocksOf(occurrence));
        }
      }
      if (whole) {
        _deriveWhole(id, errors);
        continue;
      }
      for (final block in blocks) {
        _deriveIfPending(id, block, errors);
      }
    }
    _reportDerivationErrors(errors);
    return expansions;
  }

  /// Whether the block [block] holds an open day outside [first] to
  /// [last].
  bool _holdsOpenDayOutside(int block, int first, int last) {
    final start = block << 5;
    for (var day = start; day < start + 32; day++) {
      if ((day < first || day > last) && _index.isOpen(day)) {
        return true;
      }
    }
    return false;
  }

  /// Whether [block] is pending for [owed], the value its series owes:
  /// marked below its number and not derived for it.
  bool _isPending(_OwedValue<T> owed, int block) {
    final mark = _blockMarks[block];
    return mark != null && mark < owed.number && !owed.derived.contains(block);
  }

  /// Derives the series [id] alone over each block pending for the value
  /// it owes, and returns whether what the store answers changed. Once
  /// every block is derived it reports the throws it met through
  /// [FlutterError.reportError], then runs again while a read re-entering
  /// the store from a report has left the series owing a value it added.
  bool _deriveSeries(String id) {
    var changed = false;
    while (true) {
      final count = _owedCount;
      final errors = <_DerivationError>[];
      changed = _deriveWhole(id, errors) || changed;
      _reportDerivationErrors(errors);
      if (_owedCount == count || !_owed.containsKey(id)) {
        return changed;
      }
    }
  }

  /// Derives the block [block] for the value the series [id] owes, where
  /// it is pending there ([_deriveGeneration]), noting it derived first,
  /// then each block whose derivation decides a held occurrence this one
  /// left ([_deriveGeneration]'s `chained`), and returns whether what the
  /// store answers changed. It adds the throws it meets to [errors] for
  /// its caller to report once its derivations are done, and once the
  /// value is left pending nowhere drops it from [_owed], keeping it as
  /// the newest of its series' kept values where the series keeps any
  /// ([_keepWorked]). It notifies nothing and marks no day: the owing read
  /// announced what it puts, and the days its expansions throw over are
  /// marked by [_flushDerivedMarks].
  bool _derive(String id, int block, List<_DerivationError> errors) {
    final owed = _owed[id];
    if (owed == null || !_isPending(owed, block)) {
      return false;
    }
    final old = owed.old;
    if (old != null) {
      return _deriveCarried(id, owed, old, block, errors);
    }
    owed.derived.add(block);
    owed.pending--;
    noteSeriesDerivation();
    final chained = <int>{};
    var changed = _deriveGeneration(id, owed, block, errors, chained);
    if (owed.pending == 0 && identical(_owed[id], owed)) {
      _owed.remove(id);
      if (_owed.isEmpty) {
        _settled.clear();
      }
      final superseded = _superseded[id];
      if (superseded != null) {
        _keepWorked(superseded, owed);
      }
    }
    for (final other in chained) {
      final now = _owed[id];
      if (now != null && _isPending(now, other)) {
        changed = _derive(id, other, errors) || changed;
      }
    }
    return changed;
  }

  /// Derives [block] for [owed], the value the series [id] owes, and
  /// returns whether what the store answers changed. It expands the value
  /// over each run of the block's open days outside the value's days and
  /// its failed runs, keeping each occurrence with a part on a read day
  /// outside them, in any block; a run whose expansion throws makes
  /// nothing, joins the failed runs and queues its days' marks. It then
  /// resolves each made occurrence and each held occurrence of the series
  /// filed under the block's open days, but the ids the value keeps and
  /// those a stamp later than the owing read's send holds: each is stamped
  /// as the owing read's apply would have stamped it where that stamp
  /// would still stand, each made occurrence differing from the held one
  /// is put and each other held one forgotten, except one on a run that
  /// threw here and on an open day of another block outside the failed
  /// runs, which that block decides, added to [chained]. Where the series
  /// keeps replaced values, each forget leaves the id's record there
  /// ([_Superseded.decided]): the forgotten entry's instants, the stamp it
  /// held before, and the value's send.
  bool _deriveGeneration(
    String id,
    _OwedValue<T> owed,
    int block,
    List<_DerivationError> errors,
    Set<int> chained,
  ) {
    final start = block << 5;
    final open = <int>[
      for (var day = start; day < start + 32; day++)
        if (_index.isOpen(day)) day,
    ];
    final expanded = <CalendarEntry<T>>[];
    final threw = <({int first, int last})>[];
    for (final run in _runsOf(<int>[
      for (final day in open)
        if ((day < owed.first || day > owed.last) &&
            !_inRuns(owed.failed, day))
          day,
    ])) {
      try {
        expanded.addAll(_occurrencesOver(owed.value, run.first, run.last));
      } on Object catch (exception, stack) {
        errors.add((exception: exception, stack: stack, comparing: false));
        owed.failed.add(run);
        threw.add(run);
        _queueDerivedMarks(run.first, run.last, owed.markAt);
      }
    }
    final made = <String, CalendarEntry<T>>{
      for (final occurrence in expanded)
        if (_onOutsideDay(owed, occurrence)) occurrence.id!: occurrence,
    };
    final held = <String, CalendarEntry<T>>{};
    for (final day in open) {
      for (final entry in _index.storedOn(day)) {
        if (entry.occurrenceKey?.seriesId == id) {
          held[entry.id!] = entry;
        }
      }
    }
    return _resolveDerived(id, owed, made, held, errors, chained, (entry) {
      return _decidingBlock(owed, entry, threw, block);
    });
  }

  /// Resolves, for a derivation of [owed], the value the series [id] owes,
  /// each of [made], its occurrences there, and of [held], the series'
  /// occurrences the index holds there, but the ids the value keeps and
  /// those a stamp later than the owing read's send holds: each is stamped
  /// as the owing read's apply would have stamped it where that stamp
  /// would still stand, each made occurrence differing from the held one
  /// is put, and each other held one forgotten, except one [deciding]
  /// leaves to another block, which it adds to [chained]. Where the series
  /// keeps replaced values, each forget leaves the id's record there
  /// ([_Superseded.decided]). Returns whether the index changed.
  bool _resolveDerived(
    String id,
    _OwedValue<T> owed,
    Map<String, CalendarEntry<T>> made,
    Map<String, CalendarEntry<T>> held,
    List<_DerivationError> errors,
    Set<int> chained,
    int? Function(CalendarEntry<T> entry) deciding,
  ) {
    final at = owed.at;
    bool leaves(String entryId) {
      if (owed.kept.contains(entryId)) {
        return true;
      }
      final time = _entryTimes[entryId];
      return time != null && time.at > at;
    }

    final resolved = <String>{
      for (final entryId in <String>{...made.keys, ...held.keys})
        if (!leaves(entryId)) entryId,
    };
    final stamps = owed.stamps && _entryTimePrunes == owed.prunes;
    final superseded = _superseded[id];
    var changed = false;
    final puts = <CalendarEntry<T>>[];
    for (final entryId in resolved) {
      final occurrence = made[entryId];
      if (occurrence == null) {
        final other = deciding(held[entryId]!);
        if (other != null) {
          chained.add(other);
          continue;
        }
      }
      final before = _entryTimes[entryId];
      if (stamps) {
        _entryTimes[entryId] = _EntryTime(at);
      }
      if (occurrence == null) {
        final forgotten = _index.forget(entryId);
        if (forgotten != null) {
          changed = true;
          superseded?.decided[entryId] = (
            start: forgotten.start,
            end: forgotten.end,
            stamp: before,
            forgettingValueAt: at,
          );
        }
      } else if (_differsQuietly(_index.stored(entryId), occurrence, errors)) {
        puts.add(occurrence);
      }
    }
    if (puts.isNotEmpty) {
      _index.putAll(puts);
      changed = true;
    }
    return changed;
  }

  /// Derives the new block [block] for [owed], the value the series [id]
  /// owes on the [old] clock a zone change carried it from: decides each
  /// old block still pending for it whose open days meet the instants of
  /// the new block's open days, in [_OldClock.pending]'s order
  /// ([_decideOldBlock]), then notes the blocks that leaves derived
  /// ([_noteCarriedDerived]). Returns whether what the store answers
  /// changed.
  bool _deriveCarried(
    String id,
    _OwedValue<T> owed,
    _OldClock old,
    int block,
    List<_DerivationError> errors,
  ) {
    final meeting = _oldBlocksMeeting(old, block);
    final decided = <int>[];
    var changed = false;
    for (final oldBlock in List<int>.of(old.pending)) {
      if (meeting.contains(oldBlock) &&
          old.pending.contains(oldBlock) &&
          identical(_owed[id], owed)) {
        changed =
            _decideOldBlock(id, owed, old, oldBlock, errors, decided) ||
            changed;
      }
    }
    _noteCarriedDerived(id, owed, old, block, decided);
    return changed;
  }

  /// Decides the old block [oldBlock] for [owed], a value a zone change
  /// carried on the [old] clock, as that zone change's derivation of it
  /// would have before it refiled ([_deriveOldBlock]): takes it out of
  /// [_OldClock.pending], adds it to [decided], then decides each old block
  /// still pending that its derivation leaves a held occurrence to.
  bool _decideOldBlock(
    String id,
    _OwedValue<T> owed,
    _OldClock old,
    int oldBlock,
    List<_DerivationError> errors,
    List<int> decided,
  ) {
    old.pending.remove(oldBlock);
    decided.add(oldBlock);
    noteSeriesDerivation();
    final chained = <int>{};
    var changed = _deriveOldBlock(id, owed, old, oldBlock, errors, chained);
    for (final other in chained) {
      if (identical(_owed[id], owed) && old.pending.contains(other)) {
        changed =
            _decideOldBlock(id, owed, old, other, errors, decided) || changed;
      }
    }
    return changed;
  }

  /// Derives the old block [oldBlock] for [owed] on the [old] clock, as
  /// [_deriveGeneration] derives a block on the store's: expands the value
  /// over each run of the block's days of [_OldClock.open] outside its own
  /// days and its failed runs, a run that throws making nothing and joining
  /// the failed runs, its throw added to [errors] with no day queued to be
  /// marked; keeps each occurrence with a part on a day of
  /// [_OldClock.read] outside them, taken to the store's clock; and
  /// resolves those and the series' held occurrences whose days on the old
  /// clock meet the block's open days ([_resolveDerived]), a held one on a
  /// run that threw here and on an open day of another old block left to
  /// that block, added to [chained].
  bool _deriveOldBlock(
    String id,
    _OwedValue<T> owed,
    _OldClock old,
    int oldBlock,
    List<_DerivationError> errors,
    Set<int> chained,
  ) {
    final start = oldBlock << 5;
    final open = <int>[
      for (var day = start; day < start + 32; day++)
        if (_inRuns(old.open, day)) day,
    ];
    final expanded = <CalendarEntry<T>>[];
    final threw = <({int first, int last})>[];
    for (final run in _runsOf(<int>[
      for (final day in open)
        if ((day < owed.first || day > owed.last) &&
            !_inRuns(owed.failed, day))
          day,
    ])) {
      try {
        expanded.addAll(
          occurrencesOverDays(owed.value, run.first, run.last, old.zone),
        );
      } on Object catch (exception, stack) {
        errors.add((exception: exception, stack: stack, comparing: false));
        owed.failed.add(run);
        threw.add(run);
      }
    }
    final made = <String, CalendarEntry<T>>{
      for (final occurrence in expanded)
        if (_onOldReadDay(owed, old, occurrence))
          occurrence.id!: zonedEntryOf(occurrence, zone),
    };
    final held = <String, CalendarEntry<T>>{};
    for (final (:first, :last) in _runsOf(open)) {
      final from = _dayAt(dayStartMillis(first, old.zone), zone);
      final to = _dayAt(dayStartMillis(last + 1, old.zone) - 1, zone);
      for (var day = from; day <= to; day++) {
        for (final entry in _index.storedOn(day)) {
          if (entry.occurrenceKey?.seriesId == id &&
              _meetsOldBlock(old, entry, oldBlock)) {
            held[entry.id!] = entry;
          }
        }
      }
    }
    return _resolveDerived(id, owed, made, held, errors, chained, (entry) {
      final (:first, :last) = _daysOnClock(entry.start, entry.end, old.zone);
      var onThrown = false;
      int? other;
      for (var day = first; day <= last; day++) {
        if (day >> 5 == oldBlock) {
          onThrown = onThrown || _inRuns(threw, day);
        } else if (other == null &&
            _inRuns(old.open, day) &&
            !_inRuns(owed.failed, day)) {
          other = day >> 5;
        }
      }
      return onThrown ? other : null;
    });
  }

  /// Whether [occurrence], on the [old] clock, has a part on a day of
  /// [_OldClock.read] outside [owed]'s own days and its failed runs.
  bool _onOldReadDay(
    _OwedValue<T> owed,
    _OldClock old,
    CalendarEntry<T> occurrence,
  ) {
    final (:first, :last) = _daysOnClock(
      occurrence.start,
      occurrence.end,
      old.zone,
    );
    for (var day = first; day <= last; day++) {
      if (_inRuns(old.read, day) &&
          (day < owed.first || day > owed.last) &&
          !_inRuns(owed.failed, day)) {
        return true;
      }
    }
    return false;
  }

  /// Whether [entry]'s days on the [old] clock hold a day of
  /// [_OldClock.open] in [oldBlock].
  bool _meetsOldBlock(_OldClock old, CalendarEntry<T> entry, int oldBlock) {
    final (:first, :last) = _daysOnClock(entry.start, entry.end, old.zone);
    for (var day = first; day <= last; day++) {
      if (day >> 5 == oldBlock && _inRuns(old.open, day)) {
        return true;
      }
    }
    return false;
  }

  /// The old blocks holding a day of [_OldClock.open] whose instants meet
  /// those of the new block [block]'s open days.
  Set<int> _oldBlocksMeeting(_OldClock old, int block) {
    final start = block << 5;
    final blocks = <int>{};
    for (final (:first, :last) in _runsOf(<int>[
      for (var day = start; day < start + 32; day++)
        if (_index.isOpen(day)) day,
    ])) {
      final from = _dayAt(dayStartMillis(first, zone), old.zone);
      final to = _dayAt(dayStartMillis(last + 1, zone) - 1, old.zone);
      for (var day = from; day <= to; day++) {
        if (_inRuns(old.open, day)) {
          blocks.add(day >> 5);
        }
      }
    }
    return blocks;
  }

  /// Notes derived for [owed], a value a zone change carried on the [old]
  /// clock, the new block [block] where given, and each new block meeting
  /// one of [decided], the old blocks a derivation decided, that meets no
  /// old block still pending; and once no old block is pending, drops the
  /// value from [_owed], keeping it as the newest of its series' kept
  /// values where the series keeps any ([_keepWorked]).
  void _noteCarriedDerived(
    String id,
    _OwedValue<T> owed,
    _OldClock old,
    int? block,
    List<int> decided,
  ) {
    if (block != null) {
      owed.derived.add(block);
    }
    final candidates = <int>{};
    for (final oldBlock in decided) {
      final start = oldBlock << 5;
      for (final (:first, :last) in _runsOf(<int>[
        for (var day = start; day < start + 32; day++)
          if (_inRuns(old.open, day)) day,
      ])) {
        final from = _dayAt(dayStartMillis(first, old.zone), zone);
        final to = _dayAt(dayStartMillis(last + 1, old.zone) - 1, zone);
        for (var day = from; day <= to; day++) {
          if (_index.isOpen(day)) {
            candidates.add(day >> 5);
          }
        }
      }
    }
    for (final candidate in candidates) {
      if (!owed.derived.contains(candidate) &&
          !_oldBlocksMeeting(old, candidate).any(old.pending.contains)) {
        owed.derived.add(candidate);
      }
    }
    if (old.pending.isEmpty && identical(_owed[id], owed)) {
      _owed.remove(id);
      if (_owed.isEmpty) {
        _settled.clear();
      }
      final superseded = _superseded[id];
      if (superseded != null) {
        _keepWorked(superseded, owed);
      }
    }
  }

  /// Whether [day] lies in one of [runs].
  static bool _inRuns(List<({int first, int last})> runs, int day) {
    for (final (:first, :last) in runs) {
      if (day >= first && day <= last) {
        return true;
      }
    }
    return false;
  }

  /// Whether [occurrence] has a part on a read day outside [owed]'s days
  /// and its failed runs.
  bool _onOutsideDay(_OwedValue<T> owed, CalendarEntry<T> occurrence) {
    for (final day in _readDaysIn(
      CalendarDates.dayNumber(occurrence.start),
      CalendarDates.lastDayNumberOf(occurrence.start, occurrence.end),
    )) {
      if ((day < owed.first || day > owed.last) &&
          !_inRuns(owed.failed, day)) {
        return true;
      }
    }
    return false;
  }

  /// The block other than [block] that decides [entry], a held occurrence
  /// [owed]'s expansion of [block] did not make: where it lies on a run of
  /// [threw] and on an open day of another block outside the value's
  /// failed runs, that block; null otherwise.
  int? _decidingBlock(
    _OwedValue<T> owed,
    CalendarEntry<T> entry,
    List<({int first, int last})> threw,
    int block,
  ) {
    final first = CalendarDates.dayNumber(entry.start);
    final last = CalendarDates.lastDayNumberOf(entry.start, entry.end);
    var onThrown = false;
    int? other;
    for (var day = first; day <= last; day++) {
      if (day >> 5 == block) {
        onThrown = onThrown || _inRuns(threw, day);
      } else if (other == null &&
          _index.isOpen(day) &&
          !_inRuns(owed.failed, day)) {
        other = day >> 5;
      }
    }
    return onThrown ? other : null;
  }

  /// Whether [entry] differs from [held], as [_differs] answers, adding a
  /// throw of the comparison to [errors] for its caller to report rather
  /// than reporting it.
  bool _differsQuietly(
    CalendarEntry<T>? held,
    CalendarEntry<T> entry,
    List<_DerivationError> errors,
  ) {
    try {
      return held != entry;
    } on Object catch (exception, stack) {
      errors.add((exception: exception, stack: stack, comparing: true));
      return true;
    }
  }

  /// Reports each of [errors] through [FlutterError.reportError], as
  /// [_reportSeriesError] and [_differs] report theirs.
  void _reportDerivationErrors(List<_DerivationError> errors) {
    for (final (:exception, :stack, :comparing) in errors) {
      if (!comparing) {
        _reportSeriesError(exception, stack);
        continue;
      }
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: exception,
          stack: stack,
          library: "widgets_extended calendar",
          context: ErrorDescription("while comparing calendar entries"),
        ),
      );
    }
  }

  /// Queues the read days from [first] to [last], over which a
  /// derivation's expansion threw, to be marked changed at the clock [at]
  /// by [_flushDerivedMarks], in a microtask of its own.
  void _queueDerivedMarks(int first, int last, int at) {
    _derivedMarks.add((first: first, last: last, at: at));
    if (!_derivedMarksScheduled) {
      _derivedMarksScheduled = true;
      scheduleMicrotask(_flushDerivedMarks);
    }
  }

  /// Marks changed, as one call into the store, the days [_derivedMarks]
  /// queued: each read day of a queued run filled before the run's clock
  /// at that clock, and each read in flight sent before it and covering
  /// the run, as [_markChanged] marks; then reads the shown range's
  /// changed days, the call reporting the stale ones. It first clears its
  /// scheduled flag and takes the queue, so marks queued while it runs, as
  /// by a read answering within it, schedule another. A disposed store, and
  /// a queue a zone change cleared, mark nothing.
  void _flushDerivedMarks() {
    _derivedMarksScheduled = false;
    final marks = _derivedMarks;
    _derivedMarks = <({int first, int last, int at})>[];
    if (_disposed || marks.isEmpty) {
      return;
    }
    _batch(() {
      for (final (:first, :last, :at) in marks) {
        for (final day in _readDaysIn(first, last)) {
          final record = _days[day]!;
          if (record.filledAt < at) {
            _markDayChanged(day, record, at);
          }
        }
        for (final read in _reads) {
          if (read.sentAt < at && read.first <= last && read.last >= first) {
            read.markChanged(
              math.max(first, read.first),
              math.min(last, read.last),
              at,
            );
          }
        }
      }
      _readChangedShown();
    });
  }

  /// Drops the record of the series [id] and forgets every occurrence the
  /// index holds of it, on every day: as the answer of [read], if given,
  /// forgets an entry, leaving the read days outside it changed, and with
  /// [mark] as the [_Day.droppedAt] of each read day it forgot one on.
  ///
  /// As [read]'s answer it also removes the series' stamp older than
  /// [read]'s send ([_seriesTimes]), which the drop supersedes, so a read
  /// sent before that stamp that answers after [read] takes no value from
  /// it ([_laterSeriesTime]) and brings back no record.
  void _dropSeries(String id, _Read? read, int mark) {
    _deriveSeries(id);
    _series.remove(id);
    if (read != null) {
      final stamp = _seriesTimes[id];
      if (stamp != null && stamp.at < read.sentAt) {
        _seriesTimes.remove(id);
      }
    }
    for (final occurrenceId in List<String>.of(_index.occurrenceIdsOf(id))) {
      final entry = _index.forget(occurrenceId);
      if (entry == null) {
        continue;
      }
      if (read != null) {
        final time = _entryTimes[occurrenceId];
        _setTime(
          occurrenceId,
          read.sentAt,
          forgottenBy: read,
          beneath: time == null || time.forgottenBy == null
              ? time
              : time.beneath,
        );
        _markDaysOf(entry, read.sentAt, except: read);
      }
      for (final day in _readDaysIn(
        CalendarDates.dayNumber(entry.start),
        CalendarDates.lastDayNumberOf(entry.start, entry.end),
      )) {
        final record = _days[day]!;
        record.droppedAt = math.max(record.droppedAt, mark);
      }
    }
  }

  /// Whether [series] differs from [held], as `!=` answers; where comparing
  /// them throws, as a payload's or a host rule's `==` can, the throw is
  /// reported through [FlutterError.reportError] and the two count as
  /// differing, rather than leave a read, a change or a write's answer half
  /// applied.
  bool _seriesDiffers(CalendarSeries<T>? held, CalendarSeries<T>? series) {
    try {
      return held != series;
    } on Object catch (exception, stack) {
      _reportSeriesError(exception, stack);
      return true;
    }
  }

  /// Whether [series] differs from [held], as `!=` answers, or null where
  /// comparing them throws, the throw held unreported for the caller to
  /// compare again through [_seriesDiffers].
  bool? _seriesDiffersQuietly(
    CalendarSeries<T>? held,
    CalendarSeries<T>? series,
  ) {
    try {
      return held != series;
    } on Object {
      return null;
    }
  }

  /// Reports [exception], thrown by a series' rule or payload while the
  /// store worked out or compared its occurrences, through
  /// [FlutterError.reportError].
  static void _reportSeriesError(Object exception, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: exception,
        stack: stack,
        library: "widgets_extended calendar",
        context: ErrorDescription("while applying the series of a read"),
      ),
    );
  }

  /// Whether [entry] differs from [held], the entry the store holds under
  /// its id, as `!=` answers. The store compares the two only to tell
  /// whether [entry] changes what it holds, so where comparing them
  /// throws, as a payload's `==` can, the throw is reported through
  /// [FlutterError.reportError] and [entry] counts as a change, rather
  /// than leave a read, an announced change or a write half applied.
  bool _differs(CalendarEntry<T>? held, CalendarEntry<T>? entry) {
    try {
      return held != entry;
    } on Object catch (exception, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: exception,
          stack: stack,
          library: "widgets_extended calendar",
          context: ErrorDescription("while comparing calendar entries"),
        ),
      );
      return true;
    }
  }

  /// Whether a read sent after the clock [at] filled a day [entry] covers.
  bool _filledAfter(CalendarEntry<T> entry, int at) {
    final first = CalendarDates.dayNumber(entry.start);
    final last = CalendarDates.lastDayNumberOf(entry.start, entry.end);
    for (final day in _readDaysIn(first, last)) {
      if (_days[day]!.filledAt > at) {
        return true;
      }
    }
    return false;
  }

  /// Whether a read or a write is in flight, which [_entryTimes] is kept
  /// for.
  bool get _inFlight {
    return _reads.isNotEmpty ||
        _writesSentAt.isNotEmpty ||
        _creating > 0 ||
        _seriesWriting > 0;
  }

  /// Records that what happened at the clock [at] set or removed the entry
  /// [id], while a read or a write is in flight: the answer of the read
  /// [forgottenBy], if given, removed it, over the stamp [beneath] of what
  /// else last set or removed it; and where [checksReadsAfter] is given, a
  /// write's answer was stamped, against which a read sent after that
  /// clock and before [at] is checked. Where [id] names an occurrence of a
  /// series that keeps replaced values, the stamp is also the id's record
  /// there ([_Superseded.decided]), from which a comparison replays them.
  void _setTime(
    String id,
    int at, {
    _Read? forgottenBy,
    int? checksReadsAfter,
    _EntryTime? beneath,
  }) {
    if (!_inFlight) {
      return;
    }
    final time = _EntryTime(
      at,
      forgottenBy: forgottenBy,
      checksReadsAfter: checksReadsAfter,
      beneath: beneath,
    );
    _entryTimes[id] = time;
    if (_superseded.isEmpty) {
      return;
    }
    final superseded = _superseded[occurrenceKeyOfId(id)?.seriesId];
    if (superseded != null) {
      superseded.decided[id] = (
        start: null,
        end: null,
        stamp: time,
        forgettingValueAt: null,
      );
    }
  }

  /// Drops [_entryTimes] once no read or write is in flight, counting the
  /// clear in [_entryTimePrunes], and prunes each series' kept values
  /// ([_pruneSuperseded]).
  void _pruneEntryTimes() {
    if (!_inFlight) {
      _entryTimes.clear();
      _seriesTimes.clear();
      _entryTimePrunes++;
    }
    for (final id in List<String>.of(_superseded.keys)) {
      _pruneSuperseded(id);
    }
  }

  /// Whether [time] stamps a write's answer against which a read sent at
  /// the clock [at], before the answer was stamped, is checked: one sent
  /// after its [_EntryTime.checksReadsAfter], which the source may have
  /// served before it applied the write, and which nothing set since it
  /// was sent supersedes.
  bool _checksRead(_EntryTime time, int at) {
    final after = time.checksReadsAfter;
    return after != null && after < at;
  }

  /// Leaves changed, at a new tick of the clock, the days of [held], the
  /// entry the store holds, and of [other], an entry that contradicts it,
  /// either of which may be null; which of the two the source holds is
  /// unknown, so both are read again.
  void _markBoth(CalendarEntry<T>? held, CalendarEntry<T>? other) {
    final at = ++_clock;
    if (held != null) {
      _markDaysOf(held, at);
    }
    if (other != null) {
      _markDaysOf(other, at);
    }
  }

  /// Applies [change], which the source announced: a change of
  /// availability only where the store reads availability, as it holds none
  /// otherwise.
  void _applyChange(CalendarSourceChange<T> change) {
    if (_disposed) {
      return;
    }
    _batch(() {
      switch (change) {
        case CalendarEntryPut<T>(:final entry):
          if (_source.readsSeries && _namesOccurrence(entry.id!, entry)) {
            _changeAll();
          } else {
            _applyPut(entry);
          }
        case CalendarEntryRemoved<T>(:final id):
          if (_source.readsSeries && _namesOccurrence(id, null)) {
            _changeAll();
          } else {
            _applyRemoved(id);
          }
        case CalendarSeriesPut<T>(:final series):
          if (_source.readsSeries) {
            _applySeriesPut(series);
          }
        case CalendarSeriesRemoved<T>(:final id):
          if (_source.readsSeries) {
            _applySeriesRemoved(id);
          }
        case CalendarDaysChanged<T>(:final first, :final last):
          // A zoned source keeps no device days, so its store takes a
          // change of them as a change of a kind it does not know.
          if (_source.onDeviceClock) {
            _invalidateDeviceDays(first, last);
          } else {
            _changeAll();
          }
        case CalendarZonedDaysChanged<T>(
          :final first,
          :final last,
          :final zone,
        ):
          _invalidateZonedDays(first, last, zone);
        case CalendarAllChanged<T>():
          _changeAll();
        case CalendarAvailabilityDaysChanged<T>(:final first, :final last):
          if (_readsAvailability) {
            if (_source.onDeviceClock) {
              _invalidateDeviceDays(first, last);
            } else {
              _changeAll();
            }
          }
        case CalendarZonedAvailabilityDaysChanged<T>(
          :final first,
          :final last,
          :final zone,
        ):
          if (_readsAvailability) {
            _invalidateZonedDays(first, last, zone);
          }
        case CalendarAvailabilityChanged<T>():
          if (_readsAvailability) {
            _changeAll();
          }
        default:
          // A kind of change the store does not know, which may have
          // changed any entry.
          _changeAll();
      }
    });
  }

  /// Takes the entries on the days from [first] to [last] on [dayZone]'s
  /// clock to have changed, over a source of either clock: the store's days
  /// from the one the start of [first]'s day on [dayZone]'s clock lies on
  /// to that of the instant before the start of the day after [last]'s,
  /// widened to hold their numbers too, where an all-day entry of those
  /// dates lies on the store's clock.
  void _invalidateZonedDays(DateTime first, DateTime last, Location dayZone) {
    final zone = this.zone;
    final firstNumber = CalendarDates.dayNumber(first);
    final lastNumber = CalendarDates.dayNumber(last);
    final firstDay = math.min(
      _dayAt(dayStartMillis(firstNumber, dayZone), zone),
      firstNumber,
    );
    final lastDay = math.max(
      _dayAt(dayStartMillis(lastNumber + 1, dayZone) - 1, zone),
      lastNumber,
    );
    _markChanged(firstDay, lastDay, ++_clock);
    _readChangedShown();
  }

  /// Takes the entries on the device days from [first] to [last] to have
  /// changed, as [invalidate] does: with no zone its own days, and with one
  /// the zone days those device days touch, from the zone's day of the
  /// start of [first]'s device day to its day of the instant before the
  /// device day after [last], widened to hold their numbers too.
  void _invalidateDeviceDays(DateTime first, DateTime last) {
    final zone = this.zone;
    if (zone == null) {
      invalidate(first, last);
      return;
    }
    final firstNumber = CalendarDates.dayNumber(first);
    final lastNumber = CalendarDates.dayNumber(last);
    final firstDay = math.min(
      _dayAt(
        CalendarDates.dateOfDayNumber(firstNumber).millisecondsSinceEpoch,
        zone,
      ),
      firstNumber,
    );
    final lastDay = math.max(
      _dayAt(
        CalendarDates.dateOfDayNumber(lastNumber + 1).millisecondsSinceEpoch -
            1,
        zone,
      ),
      lastNumber,
    );
    _markChanged(firstDay, lastDay, ++_clock);
    _readChangedShown();
  }

  /// The [CalendarDates.dayNumber] of the instant [instant], in milliseconds
  /// since the epoch, on [zone]'s clock, the device's where it is null.
  static int _dayAt(int instant, Location? zone) {
    return CalendarDates.dayNumber(
      zone == null
          ? DateTime.fromMillisecondsSinceEpoch(instant)
          : TZDateTime.fromMillisecondsSinceEpoch(zone, instant),
    );
  }

  /// An error on the stream of changes: the store cannot tell what it
  /// missed, so every entry is taken to have changed.
  void _changesFailed(Object error) {
    if (_disposed) {
      return;
    }
    _batch(_changeAll);
  }

  /// Takes every entry to have changed, and reads the shown range's read
  /// days again.
  void _changeAll() {
    _markAllChanged();
    _readChangedShown();
  }

  /// Stores [entry], which the source announced stored, in the store's
  /// form, where it covers a read day, a day a zone change left open or a
  /// day a read in flight covers; otherwise forgets the entry its id names,
  /// which left the days the store holds. A time the zone cannot represent,
  /// or a plain time from a [CalendarZonedDataSource], stores nothing and
  /// takes every entry to have changed, so what the source holds is read
  /// anew, since no caller waits on an announced change to fail to.
  void _applyPut(CalendarEntry<T> entry) {
    final CalendarEntry<T> zoned;
    try {
      zoned = _source.held(entry, zone);
    } on ArgumentError {
      _changeAll();
      return;
    }
    final id = zoned.id!;
    _setTime(id, ++_clock);
    if (_coversHeldDay(zoned)) {
      if (_differs(_stored(id), zoned)) {
        _index.put(zoned);
        _notify();
      }
    } else if (_index.forget(id) != null) {
      _notify();
    }
  }

  /// Forgets the entry [id], which the source announced removed.
  void _applyRemoved(String id) {
    _setTime(id, ++_clock);
    if (_index.forget(id) != null) {
      _notify();
    }
  }

  /// Whether an announced entry change names an occurrence: [entry], where
  /// given, carries an occurrence key, or [id] names an occurrence the
  /// index holds. A series source announces an occurrence's change as its
  /// series', so such a change is taken as every entry changed.
  bool _namesOccurrence(String id, CalendarEntry<T>? entry) {
    return entry?.occurrenceKey != null ||
        _stored(id)?.occurrenceKey != null;
  }

  /// Applies [series], which the series source announced stored, without a
  /// read: stamps it at a new tick, sets its record where it has one, has
  /// an occurrence the index holds or makes one on an open day, and puts
  /// each occurrence it makes over the open days and forgets each held one
  /// it does not make, each stamped at that tick. A series naming no zone
  /// or holding a plain own time, or whose expansion throws, which runs
  /// before anything of it is applied, stores nothing and takes every
  /// entry to have changed, since no caller waits on an announced change to
  /// fail to.
  ///
  /// It first decides which value the series owes it ends unworked: where
  /// nothing is in flight ([_endsUnworked]) and [series] differs from the
  /// record, compared with a throw of `==` held unreported, the value
  /// owed, which the put ends once it stores [series] ([_settleOwed]), so
  /// it reports none of its throws. Otherwise it first works out the value
  /// the series owes ([_deriveSeries]), so a read re-entering the store
  /// from that derivation's report comes before the put, which supersedes
  /// it. A put that stores nothing leaves the value it decided to end
  /// owed.
  void _applySeriesPut(CalendarSeries<T> series) {
    final id = series.id!;
    final owed = _owed[id];
    final differs = owed != null && _endsUnworked()
        ? _seriesDiffersQuietly(_series[id]?.value, series)
        : null;
    final ending = differs == true ? owed : null;
    if (ending == null) {
      _deriveSeries(id);
    }
    final List<CalendarEntry<T>> made;
    try {
      _checkSeriesClock(series);
      made = <CalendarEntry<T>>[
        for (final (:first, :last) in _runsOf(_index.openDays))
          ..._occurrencesOver(series, first, last),
      ];
    } on Object {
      _changeAll();
      return;
    }
    final at = ++_clock;
    _setSeriesTime(id, series, at);
    final held = _index.occurrenceIdsOf(id);
    var changed = false;
    if (_series.containsKey(id) || held.isNotEmpty || made.isNotEmpty) {
      changed = ending != null || _seriesDiffers(_series[id]?.value, series);
      _setRecord(id, series, at);
    }
    changed = _putOccurrences(id, made, at, ending: ending) || changed;
    if (changed) {
      _notify();
    }
  }

  /// Puts each of [made], the occurrences of the series [id] over the open
  /// days, where it differs from the held one, and forgets each held
  /// occurrence of the series it does not make, each stamped at the clock
  /// [at], with [checksReadsAfter] where a write's answer is stored;
  /// returns whether the index changed. It first ends [ending], the value
  /// its caller decided to end unworked, and works out what the series
  /// still owes ([_settleOwed]).
  bool _putOccurrences(
    String id,
    List<CalendarEntry<T>> made,
    int at, {
    int? checksReadsAfter,
    _OwedValue<T>? ending,
  }) {
    _settleOwed(id, ending);
    var changed = false;
    final madeIds = <String>{};
    final puts = <CalendarEntry<T>>[];
    for (final occurrence in made) {
      final occurrenceId = occurrence.id!;
      if (!madeIds.add(occurrenceId)) {
        continue;
      }
      _setTime(occurrenceId, at, checksReadsAfter: checksReadsAfter);
      if (_differs(_index.stored(occurrenceId), occurrence)) {
        puts.add(occurrence);
      }
    }
    for (final held in List<String>.of(_index.occurrenceIdsOf(id))) {
      if (madeIds.contains(held)) {
        continue;
      }
      _setTime(held, at, checksReadsAfter: checksReadsAfter);
      _index.forget(held);
      changed = true;
    }
    if (puts.isNotEmpty) {
      _index.putAll(puts);
      changed = true;
    }
    return changed;
  }

  /// Removes the series [id], which the series source announced removed:
  /// stamps it removed at a new tick, forgets its held occurrences, each
  /// stamped at that tick, and drops its record. Where nothing is in
  /// flight ([_endsUnworked]) it ends the value the series owes unworked
  /// before it forgets them ([_settleOwed]), reporting none of its throws;
  /// otherwise it first works that value out ([_deriveSeries]).
  void _applySeriesRemoved(String id) {
    final ending = _endsUnworked() ? _owed[id] : null;
    if (ending == null) {
      _deriveSeries(id);
    }
    final at = ++_clock;
    _setSeriesTime(id, null, at);
    var changed = _series.remove(id) != null;
    _settleOwed(id, ending);
    for (final held in List<String>.of(_index.occurrenceIdsOf(id))) {
      _setTime(held, at);
      _index.forget(held);
      changed = true;
    }
    if (changed) {
      _notify();
    }
  }

  /// Whether a change may end a series' owed value without working it out:
  /// no read, no entry write and no create is in flight, and no write of a
  /// series but, where [answering], the one whose answer is being stored.
  /// Nothing then compares a stamp the value's working-out would set, so
  /// ending it changes nothing a later call reads.
  bool _endsUnworked({bool answering = false}) {
    return _reads.isEmpty &&
        _writesSentAt.isEmpty &&
        _creating == 0 &&
        _seriesWriting == (answering ? 1 : 0);
  }

  /// Ends [ending], the value a change decided to end unworked, where the
  /// series [id] still owes that same value ([_endOwed]), then works out
  /// whatever the series still owes ([_deriveSeries]): a value a read
  /// re-entering the store after the change's first step left owed.
  void _settleOwed(String id, _OwedValue<T>? ending) {
    if (ending != null && identical(_owed[id], ending)) {
      _endOwed(id);
    }
    _deriveSeries(id);
  }

  /// Removes the value the series [id] owes, unworked, clearing [_settled]
  /// once nothing is owed.
  void _endOwed(String id) {
    _owed.remove(id);
    if (_owed.isEmpty) {
      _settled.clear();
    }
  }

  /// Records that what happened at the clock [at] set the series [id] to
  /// [value], or removed it where [value] is null, while anything is in
  /// flight, as [_setTime] records an entry's; with [checksReadsAfter]
  /// where a write's answer is stored.
  void _setSeriesTime(
    String id,
    CalendarSeries<T>? value,
    int at, {
    int? checksReadsAfter,
  }) {
    if (!_inFlight) {
      return;
    }
    _seriesTimes[id] = (
      value: value,
      at: at,
      checksReadsAfter: checksReadsAfter,
    );
  }

  /// Whether [entry] covers an open day, read or left open by a zone
  /// change, or a day a read in flight covers.
  bool _coversHeldDay(CalendarEntry<T> entry) {
    final first = CalendarDates.dayNumber(entry.start);
    final last = CalendarDates.lastDayNumberOf(entry.start, entry.end);
    for (final read in _reads) {
      if (read.first <= last && read.last >= first) {
        return true;
      }
    }
    return _openDayIn(first, last);
  }

  /// Whether a day from [first] to [last] is open in the index, walking the
  /// shorter of the span and the open days.
  bool _openDayIn(int first, int last) {
    final openDays = _index.openDays;
    if (last - first < openDays.length) {
      for (var day = first; day <= last; day++) {
        if (_index.isOpen(day)) {
          return true;
        }
      }
      return false;
    }
    return openDays.any((day) {
      return day >= first && day <= last;
    });
  }

  /// The entries shown on [day], sorted by start, end, title and id: those
  /// filed under it when it is read or left open and unread by a zone
  /// change, and the pending entries covering it.
  @override
  List<CalendarShownEntry<T>> entriesOn(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    _deriveDay(number);
    return _index.entriesOn(number);
  }

  /// The entries shown on any day from [first] to [last], each once,
  /// sorted as [entriesOn] sorts.
  @override
  List<CalendarShownEntry<T>> entriesBetween(DateTime first, DateTime last) {
    final firstDay = CalendarDates.dayNumber(first);
    final lastDay = CalendarDates.dayNumber(last);
    _deriveDays(firstDay, lastDay);
    return _index.entriesBetween(firstDay, lastDay);
  }

  /// Visits the entries booked on [resources] that [entriesBetween] shows,
  /// from the store's filings of each resource, examining no entry booked
  /// on none of them beyond the expansions of the blocks it works out, which
  /// [CachingCalendarStore] states; it visits the occurrences it works out
  /// in the order it files them.
  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    _deriveDays(first, last);
    return _index.visitBooked(resources, first, last, visit);
  }

  /// Visits the entries [entriesBetween] shows over the days from
  /// [start]'s to the last of [start] to [end], whatever their resources,
  /// from the store's filings of each day.
  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    _deriveDays(first, last);
    return _index.visitEntries(first, last, visit);
  }

  /// Visits the availability the reads answered over the instants from
  /// [start] to [end], each stretch as the read that last filled its days
  /// answered it, and a null availability over the instants of each run of
  /// consecutive days marked [readFailed] the range meets, from the run's
  /// first day start to the day start after its last on the store's clock,
  /// in place of what the store holds there. Visits nothing where the data
  /// source is neither a [CalendarAvailabilitySource] nor a
  /// [CalendarZonedAvailabilitySource], its [readFailed] days included.
  ///
  /// It visits the held stretches as [HeldAvailability.visit] does, which
  /// looks up the mark of each store day the range covers while a day is
  /// marked; it reads no entry and sends no read.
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
    if (!_readsAvailability) {
      return false;
    }
    return _held.visit(
      start,
      end,
      visit,
      zone: zone,
      marked: _failedDays.isEmpty ? null : _failedDays.containsKey,
    );
  }

  /// Whether [day] shows a marker: it has shown entries, and, while the
  /// shown range is not ready, it was read under an earlier [show] call. A
  /// day a zone change left open and unread shows none, until a read fills
  /// it.
  @override
  bool dayHasShownEntries(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    final record = _days[number];
    if (record == null) {
      return false;
    }
    if (_status != CalendarLoadStatus.ready && record.shownAt >= _showCount) {
      return false;
    }
    _deriveDay(number);
    return _index.hasShownOn(number);
  }

  /// Whether a write on [id] runs.
  @override
  bool isPending(String id) {
    return _index.isPending(id);
  }

  /// The entry as the data source last confirmed it.
  @override
  CalendarEntry<T>? storedEntry(String id) {
    return _stored(id);
  }

  /// Stores [draft] through the data source; completes with the source's
  /// answer, the entry it stored, or fails with the source's error. The
  /// store keeps that answer unless a change announced or a read sent
  /// since contradicts it, as for every write ([CachingCalendarStore]).
  /// Nothing is shown before the source answers, and an answer that
  /// arrives within the call, as a [SynchronousFuture]'s does, is stored
  /// within it. It sends nothing and fails with a [StateError] after
  /// [dispose], with a [CalendarHoursException] for a draft outside
  /// [hours], and with an [ArgumentError] for a time the zone cannot
  /// represent. An answer with no id fails with a [StateError] and stores
  /// nothing, and so does one holding a time the zone cannot represent, or
  /// a plain time from a [CalendarZonedDataSource], with an
  /// [ArgumentError]; one whose id has a write in flight, as after a read
  /// that brought the entry and a move of it, completes and changes
  /// nothing. A [CalendarDataSource] receives device form
  /// ([deviceEntryOf]), and a [CalendarZonedDataSource] the store's form,
  /// `TZDateTime`s of its zone; the answer is taken to the store's form as
  /// it arrives.
  ///
  /// Over a [CalendarZonedSeriesSource], a draft whose id has the form of
  /// an occurrence's id (`CalendarOccurrenceKey.entryId`) and names no
  /// plain entry the store holds names that occurrence, whatever series
  /// the store holds, and restores it where it is cancelled, as the
  /// occurrence writes of [update] do: the store sends the source one
  /// [CalendarZonedSeriesSource.writeSeries] of the series with the
  /// occurrence restored, the draft's fields that differ from the series'
  /// its own, stores the answer as a series write's, and completes with
  /// the occurrence of the key's date in the answered series, on the
  /// store's clock, or with the draft where that clock cannot hold it.
  /// It sends after the reads and the wait [update] names. Such a create
  /// fails, beside the refusals above, with a
  /// [CalendarOccurrenceMissingException] where the store holds no record
  /// of the series once it has read the days around the key's date that
  /// [update] names; with an [ArgumentError] naming `draft` where the
  /// series makes no occurrence on that date or its occurrence there is
  /// live; with a [CalendarWritePendingException] where a write in flight
  /// writes the series; with a [StateError] where [dispose] or a zone
  /// change comes while it reads or waits, or where the answered series
  /// makes no live occurrence of the key; and with the error of a read it
  /// waits on, sending nothing of the write. Any other draft is sent to the
  /// data source's create, without an occurrence key, which the store
  /// keeps off the answer too.
  @override
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft) {
    if (_disposed) {
      return _refuse(_disposedError());
    }
    final CalendarEntry<T> zoned;
    try {
      zoned = zonedEntryOf(draft, zone);
    } on ArgumentError catch (error) {
      return _refuse(error);
    }
    // Held to the hours whatever stored entry its id names: the exemption
    // [hoursRefusalOf] makes for a write keeping a stored entry's times is
    // for a write on that entry.
    if (!hours.holdsTimes(zoned.start, zoned.end, isAllDay: zoned.isAllDay)) {
      return _refuse(
        CalendarHoursException(
          hours: hours,
          start: zoned.start,
          end: zoned.end,
        ),
      );
    }
    final key = _occurrenceKeyOfWrite(zoned.id);
    if (key != null) {
      return _occurrenceWritten(
        _OccurrenceWrite<T>(
          named: zoned.id!,
          key: key,
          kind: _OccurrenceWriteKind.create,
          written: zoned,
        ),
      );
    }
    final sent = _plainOverSeries(zoned);
    return _write<CalendarEntry<T>, CalendarEntry<T>>(
      send: () {
        return _source.create(sent);
      },
      store: (created, sentAt) {
        final id = created.id;
        if (id == null) {
          throw StateError("The data source created an entry with no id.");
        }
        final answer = _plainOverSeries(_source.held(created, zone));
        if (!_disposed && !_index.isPending(id)) {
          _storeAnswer(id, answer, sentAt);
          _notify();
        }
        return answer;
      },
    );
  }

  /// The future of [write], a create, an update or a move of one
  /// occurrence's entry ([_startOccurrenceWrite]), completing with the
  /// occurrence it wrote.
  Future<CalendarEntry<T>> _occurrenceWritten(_OccurrenceWrite<T> write) {
    return _startOccurrenceWrite(write).then<CalendarEntry<T>>((occurrence) {
      return occurrence!;
    });
  }

  /// Writes [entry], whose id names a stored entry; the entry shows
  /// pending, as stored, until the data source answers. Completes with the
  /// source's answer, the entry it stored, which the store keeps unless a
  /// change announced or a read sent since contradicts it
  /// ([CachingCalendarStore]), or fails with the source's error. It sends
  /// nothing and fails with a [StateError] after [dispose], with an
  /// [ArgumentError] for an entry with no id or a time the zone cannot
  /// represent, with a [CalendarHoursException] when [hoursRefusalOf]
  /// refuses it, and with a [CalendarWritePendingException] on a pending
  /// entry or on an occurrence of a series a write in flight writes. An
  /// answer under another id fails with a [StateError], the entry showing
  /// as stored again, and one holding a time the zone cannot
  /// represent, or a plain time from a [CalendarZonedDataSource], with an
  /// [ArgumentError]. An answer that arrives within the call, as a
  /// [SynchronousFuture]'s does, is stored within it. A
  /// [CalendarDataSource] receives device form ([deviceEntryOf]), and a
  /// [CalendarZonedDataSource] the store's form, `TZDateTime`s of its zone;
  /// the answer is taken to the store's form as it arrives.
  ///
  /// Over a [CalendarZonedSeriesSource], the write is routed by [entry]'s
  /// id alone. An id that has the form of an occurrence's id
  /// (`CalendarOccurrenceKey.entryId`) and names no plain entry the store
  /// holds names that occurrence, whatever series the store holds: the
  /// write records each field in which [entry] differs from the occurrence
  /// as the store shows it when the write first finds it, its stored one
  /// or else the one its series' record makes on the key's date, as the
  /// occurrence's own, on the series as the store holds it when the write
  /// sends, as the in-memory store writes an occurrence. The occurrence
  /// shows pending, as stored, its series locked against every other write
  /// on its occurrences, while the store sends the source one
  /// [CalendarZonedSeriesSource.writeSeries] of the series, unchecked, and
  /// stores the answer as a series write's ([CachingCalendarStore]); the
  /// update completes with the occurrence of the key's date in the
  /// answered series, whatever day its times fall on, on the store's
  /// clock, or with [entry] where that clock cannot hold it. A write
  /// keeping the start, the end and the kind of the occurrence as the
  /// store shows it passes [hours]. Where the store holds no record of the
  /// key's series, it first reads, one read per run, each of the days from
  /// two before the key's date to two after that a drop or a withheld
  /// value emptied since its last fill, and the key's date where it is
  /// unread, taking a read in flight that fills a run, and again while
  /// they end without the record and such a day remains. Before it sends,
  /// where a series write adding a series with no id is in flight that was
  /// sent before the store took its record of the key's series, as where
  /// that write may have added the series, it waits for that write to end,
  /// answered, failed or refused, and then runs its refusals again over the
  /// record the store then holds, waiting again or reading again as they
  /// find; it waits on no other write. The update fails,
  /// beside the refusals above, with a
  /// [CalendarOccurrenceMissingException] where the store then holds no
  /// record of the series, or its record makes no live occurrence of the
  /// key; with a [StateError] where [dispose] or a zone change comes while
  /// it reads or waits, or where the answered series makes no live
  /// occurrence of the key; and with the error of a read it waits on,
  /// sending nothing of the write. Any other entry is sent to the data
  /// source's replace, without an occurrence key, which the store keeps
  /// off the answer too.
  @override
  Future<CalendarEntry<T>> update(CalendarEntry<T> entry) {
    final id = entry.id;
    if (_disposed) {
      return _refuse(_disposedError());
    }
    if (id == null) {
      return _refuse(
        ArgumentError.value(entry, "entry", "An update needs an id."),
      );
    }
    final CalendarEntry<T> written;
    try {
      written = zonedEntryOf(entry, zone);
    } on ArgumentError catch (error) {
      return _refuse(error);
    }
    final key = _occurrenceKeyOfWrite(id);
    if (key != null) {
      return _occurrenceWritten(
        _OccurrenceWrite<T>(
          named: id,
          key: key,
          kind: _OccurrenceWriteKind.update,
          written: written,
        ),
      );
    }
    final zoned = _plainOverSeries(written);
    final refusal = hoursRefusalOf(zoned);
    if (refusal != null) {
      return _refuse(refusal);
    }
    return _write<CalendarEntry<T>, CalendarEntry<T>>(
      lock: id,
      send: () {
        return _source.replace(zoned);
      },
      store: (updated, sentAt) {
        return _storeReplaced(id, updated, sentAt);
      },
    );
  }

  /// Writes a grid move or resize: [requested] shows, pending, until the
  /// data source answers. Completes with the source's answer, the entry it
  /// stored, which the store keeps unless a change announced or a read
  /// sent since contradicts it ([CachingCalendarStore]), or fails with the
  /// source's error, the stored entry showing again. It sends nothing
  /// and fails with a [StateError] after [dispose], with an
  /// [ArgumentError] for an entry with no id or a time the zone cannot
  /// represent, with a [CalendarHoursException] when [hoursRefusalOf]
  /// refuses it, and with a [CalendarWritePendingException] on a pending
  /// entry or on an occurrence of a series a write in flight writes; a move
  /// onto another entry's time is sent. An answer under
  /// another id fails with a [StateError], and one holding a time the zone
  /// cannot represent, or a plain time from a [CalendarZonedDataSource],
  /// with an [ArgumentError]. An answer that arrives within the call, as a
  /// [SynchronousFuture]'s does, is stored within it. A
  /// [CalendarDataSource] receives device form ([deviceEntryOf]), and a
  /// [CalendarZonedDataSource] the store's form, `TZDateTime`s of its zone;
  /// the answer is taken to the store's form as it arrives.
  ///
  /// Over a [CalendarZonedSeriesSource], the write is routed by
  /// [requested]'s id as [update] routes it: an id naming an occurrence
  /// records [requested]'s times as the occurrence's own, [requested]
  /// showing pending meanwhile, through one
  /// [CalendarZonedSeriesSource.writeSeries] of its series, after the
  /// reads and the wait [update] names, and fails as [update] does; it
  /// completes with
  /// the occurrence of the key's date in the answered series, whatever day
  /// its times fall on, on the store's clock. Any other entry is sent to
  /// the data source's replace, without an occurrence key, which the store
  /// keeps off the answer too.
  @override
  Future<CalendarEntry<T>> requestMove(CalendarEntry<T> requested) {
    final id = requested.id;
    if (_disposed) {
      return _refuse(_disposedError());
    }
    if (id == null) {
      return _refuse(
        ArgumentError.value(requested, "requested", "A move needs an id."),
      );
    }
    final CalendarEntry<T> written;
    try {
      written = zonedEntryOf(requested, zone);
    } on ArgumentError catch (error) {
      return _refuse(error);
    }
    final key = _occurrenceKeyOfWrite(id);
    if (key != null) {
      return _occurrenceWritten(
        _OccurrenceWrite<T>(
          named: id,
          key: key,
          kind: _OccurrenceWriteKind.move,
          written: written,
        ),
      );
    }
    final zoned = _plainOverSeries(written);
    final refusal = hoursRefusalOf(zoned);
    if (refusal != null) {
      return _refuse(refusal);
    }
    return _write<CalendarEntry<T>, CalendarEntry<T>>(
      lock: id,
      shown: zoned,
      send: () {
        return _source.replace(zoned);
      },
      store: (moved, sentAt) {
        return _storeReplaced(id, moved, sentAt);
      },
    );
  }

  /// Deletes [id]: the stored entry shows pending until the data source
  /// answers, and leaves once it confirms, unless a change announced or a
  /// read sent since contradicts that ([CachingCalendarStore]). Completes
  /// then, or fails with the source's error, the entry showing as stored
  /// again. It sends nothing and fails with a [StateError] after
  /// [dispose], and with a [CalendarWritePendingException] on a pending
  /// entry or on an occurrence of a series a write in flight writes. An
  /// answer that arrives within the call, as a
  /// [SynchronousFuture]'s does, is stored within it.
  ///
  /// Over a [CalendarZonedSeriesSource], [id] is routed as [update] routes
  /// an entry's: an id naming an occurrence cancels it through one
  /// [CalendarZonedSeriesSource.writeSeries] of its series, after the
  /// reads and the wait [update] names, the occurrence showing pending, as
  /// stored,
  /// meanwhile, and fails as [update] does, but for its answer, of which
  /// it asks nothing more; any other id is sent to the data source's
  /// delete.
  @override
  Future<void> requestDelete(String id) {
    if (_disposed) {
      return _refuse(_disposedError());
    }
    final key = _occurrenceKeyOfWrite(id);
    if (key != null) {
      return _startOccurrenceWrite(
        _OccurrenceWrite<T>(
          named: id,
          key: key,
          kind: _OccurrenceWriteKind.delete,
        ),
      );
    }
    return _write<void, void>(
      lock: id,
      send: () {
        return _source.delete(id);
      },
      store: (_, sentAt) {
        if (!_disposed) {
          _storeAnswer(id, null, sentAt);
        }
      },
    );
  }

  /// Whether the store may hold series: true over a
  /// [CalendarZonedSeriesSource], whose series it reads with its entries
  /// and writes through that source, answering their occurrences as
  /// entries, and false over any other source.
  @override
  bool get allowsSeries {
    return _source.readsSeries;
  }

  /// The series [id] names as the store last learned it, from a read, an
  /// announced put or a write's answer; null where it holds no record of
  /// it, as where a later answer showed the series out of date, and over
  /// a source that answers no series.
  @override
  CalendarSeries<T>? storedSeries(String id) {
    return _series[id]?.value;
  }

  /// Over a [CalendarZonedSeriesSource], stores [series] through it, as the
  /// series writes over a series source do ([CachingCalendarStore]): where
  /// [series] has an id, locks it from the call until the write ends, so
  /// every write on an occurrence of a series of that id and every other
  /// create of it fails meanwhile with a [CalendarWritePendingException]
  /// of that id; waits for every write in flight at the call to end, checks
  /// each occurrence it writes under [rules], reading the days the check
  /// needs, and sends
  /// one [CalendarZonedSeriesSource.writeSeries], completing with the
  /// source's answer, its series with the id the source gave it. It sends
  /// nothing and fails with a [StateError] after [dispose], and where
  /// [dispose] or a zone change comes while it waits; with an
  /// [ArgumentError] naming `rules` where [rules]' current time is on
  /// another clock than the store's, and naming `series` where a held
  /// series has [series]' id or a held entry's id names an occurrence of a
  /// series of that id, at the call or once a wait ends; with a
  /// [CalendarWritePendingException] where a write in flight writes a
  /// series of that id; with the error of a read it waits on; and with a
  /// [CalendarSeriesRefusedException] naming the occurrences the check
  /// refuses. Sent, it fails with the source's error, its refusal in the
  /// store's form, and with a [StateError] or an [ArgumentError] for an
  /// answer the store refuses, storing nothing of the write. Over any
  /// other source it fails with an [UnsupportedError], as
  /// [CalendarStore.createSeries] does.
  @override
  Future<CalendarSeriesWrite<T>> createSeries(
    CalendarSeries<T> series,
    CalendarSeriesRules<T> rules,
  ) {
    if (!_source.readsSeries) {
      return super.createSeries(series, rules);
    }
    return _startSeriesWrite(
      _SeriesWrite<T>(SeriesWriteRequest<T>.create(series, rules)),
    );
  }

  /// Over a [CalendarZonedSeriesSource], writes [edit] through it, as the
  /// series writes over a series source do ([CachingCalendarStore]): locks
  /// the series and marks the edited occurrence pending, waits for every
  /// write in flight at the call to end, and for the reads of the days
  /// around the occurrence's date where the store holds no record of its
  /// series, computes the edit against the series as the store last
  /// learned it, checks each occurrence it writes under [rules], reading
  /// the days the check needs, and sends one
  /// [CalendarZonedSeriesSource.writeSeries], completing with the source's
  /// answer. It sends nothing and fails with a [StateError] after
  /// [dispose], and where [dispose] or a zone change comes while it waits;
  /// with an [ArgumentError] naming `rules` where [rules]' current time is
  /// on another clock than the store's, and naming `edit` where the edited
  /// entry's id names no occurrence; with a
  /// [CalendarOccurrenceMissingException] where the store holds no record
  /// of the series once those reads have answered, or its record makes no
  /// live occurrence of that date, at the call or once a wait ends; with a
  /// [CalendarWritePendingException] where the occurrence is pending or a
  /// write in flight writes its series; with a
  /// [CalendarSeriesRefusedException] where a history lock leaves no date
  /// of the series open to a scope past [CalendarEditScope.thisOccurrence],
  /// and naming the occurrences the check refuses; with the error of a read
  /// it waits on; and with what computing the edit throws. Sent, it fails
  /// with the source's error, its refusal in the store's form, and with a
  /// [StateError] or an [ArgumentError] for an answer the store refuses,
  /// storing nothing of the write. Over any other source it fails with an
  /// [UnsupportedError], as [CalendarStore.updateOccurrences] does.
  @override
  Future<CalendarSeriesWrite<T>> updateOccurrences(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) {
    if (!_source.readsSeries) {
      return super.updateOccurrences(edit, rules);
    }
    return _startSeriesWrite(
      _SeriesWrite<T>(SeriesWriteRequest<T>.edit(edit, rules)),
    );
  }

  /// Over a [CalendarZonedSeriesSource], deletes the occurrences [delete]
  /// reaches through it, as [updateOccurrences] writes an edit, asking
  /// [rules]' policy whether each occurrence it removes may be deleted
  /// where [CalendarStore.deleteOccurrences] does, and completes with the
  /// source's answer, a series it removes whole in its removed. It fails as
  /// [updateOccurrences] does, its [ArgumentError] for an id that names no
  /// occurrence naming `delete`. Over any other source it fails with an
  /// [UnsupportedError], as [CalendarStore.deleteOccurrences] does.
  @override
  Future<CalendarSeriesWrite<T>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) {
    if (!_source.readsSeries) {
      return super.deleteOccurrences(delete, rules);
    }
    return _startSeriesWrite(
      _SeriesWrite<T>(SeriesWriteRequest<T>.delete(delete, rules)),
    );
  }

  /// What the store's [updateOccurrences] takes of [edit] once no write is
  /// in flight, as [CalendarStore.occurrenceEditOptions] states it, over
  /// the occurrence as the store shows it and its series' record, as the
  /// write resolves them. Null after [dispose], over a source that answers
  /// no series, for an id that names no occurrence, and where the store
  /// holds no record of the series or its record makes no live occurrence
  /// of the key's date: the write would read or refuse there, and the
  /// query reads nothing.
  @override
  CalendarOccurrenceEditOptions? occurrenceEditOptions(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) {
    final occurrence = _heldOccurrence(edit.entry.id!);
    if (occurrence == null) {
      return null;
    }
    return occurrenceEditOptionsOf<T>(
      occurrence: occurrence,
      edit: edit,
      rules: rules,
      zone: zone,
    );
  }

  /// What the store's [deleteOccurrences] takes of [delete] once no write
  /// is in flight, as [CalendarStore.occurrenceDeleteOptions] states it,
  /// over the occurrence the write resolves; null where
  /// [occurrenceEditOptions] answers null.
  @override
  CalendarOccurrenceDeleteOptions? occurrenceDeleteOptions(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) {
    final occurrence = _heldOccurrence(delete.id);
    if (occurrence == null) {
      return null;
    }
    return occurrenceDeleteOptionsOf<T>(
      occurrence: occurrence,
      rules: rules,
      zone: zone,
    );
  }

  /// The live occurrence [id] names as a series write resolves it: its
  /// series' record and the occurrence as the store shows it
  /// ([_shownOccurrence]); null after [dispose], over a source that answers
  /// no series, and where [id] names no occurrence's key, the store holds
  /// no record of its series, or the record makes no live occurrence of
  /// it.
  SeriesOccurrence<T>? _heldOccurrence(String id) {
    if (_disposed || !_source.readsSeries) {
      return null;
    }
    final key = occurrenceKeyOfId(id);
    if (key == null) {
      return null;
    }
    final record = _series[key.seriesId];
    if (record == null) {
      return null;
    }
    final shown = _shownOccurrence(key, record.value);
    if (shown == null) {
      return null;
    }
    return (series: record.value, key: key, shown: shown);
  }

  /// Runs the call of [write], a series write over a series source: its
  /// refusal after [dispose], then the shared pipeline
  /// ([_planSeriesWrite]), then, once its refusals pass, takes the store
  /// for it: locks the series it names and marks its occurrence pending,
  /// waits on the writes in flight at the call and on the reads around the
  /// key's date where the series has no record ([_awaitSeriesWrite]), and
  /// checks it ([_checkSeriesWrite]), within the call where it waits on
  /// nothing.
  Future<CalendarSeriesWrite<T>> _startSeriesWrite(_SeriesWrite<T> write) {
    if (_disposed) {
      return _refuse(_disposedError());
    }
    final List<int>? toRead;
    try {
      toRead = _planSeriesWrite(write, atCall: true);
    } on Object catch (error) {
      return _refuse(error);
    }
    _batch(() {
      final writesAtCall = Set<Completer<void>>.of(_writeEnds);
      _seriesWriting++;
      _writeEnds.add(write.end);
      final key = write.key;
      final locked = key?.seriesId ?? write.series?.id;
      if (locked != null) {
        write.locked = locked;
        _seriesLocks[locked] = (named: write.named ?? locked, sentAt: null);
      }
      if (key != null) {
        _stored(write.named!);
      }
      if (key != null && _index.lock(write.named!, null)) {
        write.marked = true;
        _notify();
      }
      final waits = <Future<void>>[];
      if (writesAtCall.isNotEmpty) {
        final wait = Completer<void>();
        _writeWaits[wait] = writesAtCall;
        waits.add(wait.future);
      }
      if (toRead != null) {
        waits.addAll(_takeReads(toRead));
      }
      if (waits.isEmpty) {
        _checkSeriesWrite(write);
      } else {
        _awaitSeriesWrite(write, waits);
      }
    });
    return write.done.future;
  }

  /// Runs [write] through the pipeline every store shares
  /// ([planSeriesWrite]) over the store as it now is, keeping the edit it
  /// computes in [_SeriesWrite.computed] and the occurrence it names as
  /// the store shows it in [_SeriesWrite.shown], where that has none yet;
  /// answers the days around the key's date to read first where the series
  /// it names has no record ([_occurrenceDaysToRead]), computing nothing,
  /// and null otherwise. A series the edit adds names the next
  /// `series-<n>` and an entry it detaches the next `entry-<n>`, counting
  /// from 1, that no record, held entry or tracked id has as it is
  /// computed, each provisional ([_SeriesWrite.provisional]), so none names
  /// a series a read recorded while the write waited.
  ///
  /// Throws, in order: an [ArgumentError] naming `rules` where the rules'
  /// current time is on another clock than the store's; for a create, an
  /// [ArgumentError] naming `series` for an id a record holds or whose
  /// occurrences' ids a held entry has, then, at the call ([atCall]), a
  /// [CalendarWritePendingException] where a write in flight locks that
  /// id; for an edit or a delete, an [ArgumentError] naming `edit` or
  /// `delete` for an id that names no occurrence's key, a
  /// [CalendarOccurrenceMissingException] for an occurrence of a series of
  /// no record and no such day to read, or whose record makes no live
  /// occurrence of it, then, at the call, a
  /// [CalendarWritePendingException] of the occurrence a write in flight
  /// on its series names, or of the occurrence where it is pending, and a
  /// [CalendarSeriesRefusedException] naming the occurrence as
  /// [CalendarScheduleLocked] where a history lock leaves no date of the
  /// series open; and what computing the edit throws.
  List<int>? _planSeriesWrite(_SeriesWrite<T> write, {required bool atCall}) {
    write.computed = null;
    final provisional = write.provisional..clear();
    late final named = _seriesIdsNamedByEntries();
    final seriesIds = _newSeriesIds(() {
      return named;
    }, provisional);
    final entryIds = NumberedIds(
      "entry",
      taken: (id) {
        return provisional.contains(id) || _stored(id) != null;
      },
    );
    final request = write.request;
    List<int>? toRead;
    CalendarEntry<T>? found;
    final edit = planSeriesWrite<T>(
      request: request,
      zone: zone,
      resolve: () {
        final id = write.named!;
        final key = occurrenceKeyOfId(id);
        if (key == null) {
          throw ArgumentError.value(
            id,
            request.argumentName,
            "No occurrence has this id.",
          );
        }
        write.key = key;
        final record = _series[key.seriesId];
        if (record == null) {
          final days = _occurrenceDaysToRead(occurrenceKeyDay(key));
          if (days.isEmpty) {
            throw CalendarOccurrenceMissingException(id);
          }
          toRead = days;
          return null;
        }
        final shown = _shownOccurrence(key, record.value);
        if (shown == null) {
          throw CalendarOccurrenceMissingException(id);
        }
        found = shown;
        return (series: record.value, key: key, shown: shown);
      },
      seriesHeld: _series.containsKey,
      seriesIdsNamedByEntries: () {
        return named;
      },
      nextSeriesId: () {
        final id = seriesIds.take();
        provisional.add(id);
        return id;
      },
      nextEntryId: () {
        final id = entryIds.take();
        provisional.add(id);
        return id;
      },
      heldRefusal: atCall
          ? () {
              return _heldSeriesWriteRefusal(write);
            }
          : null,
      shownAtCall: write.shown,
    );
    if (edit == null) {
      return toRead;
    }
    write.shown ??= found;
    write.computed = edit;
    return null;
  }

  /// The refusal, at its call, of [write], whose occurrence's key the
  /// store has read, where a write in flight holds what it writes: a
  /// [CalendarWritePendingException] of the occurrence a write in flight
  /// on its series names, or for a create of the series of its given id;
  /// and of [write]'s occurrence where it is pending. Null where none
  /// does.
  Object? _heldSeriesWriteRefusal(_SeriesWrite<T> write) {
    final created = write.series;
    final lockedId = created == null ? write.key!.seriesId : created.id;
    final lock = lockedId == null ? null : _seriesLocks[lockedId];
    if (lock != null) {
      return CalendarWritePendingException(lock.named);
    }
    final id = write.named;
    if (id != null && _index.isPending(id)) {
      return CalendarWritePendingException(id);
    }
    return null;
  }

  /// The series ids the held entries' ids name as occurrences'
  /// (`CalendarOccurrenceKey.entryId`).
  Set<String> _seriesIdsNamedByEntries() {
    return <String>{
      for (final entry in _index.storedEntries)
        ?occurrenceKeyOfId(entry.id!)?.seriesId,
    };
  }

  /// The `series-<n>` ids, counting from 1, that no record has, no
  /// occurrence the index tracks names, no id of [named] holds and
  /// [provisional] does not hold; [named], the series ids the held
  /// entries' ids name, is read at the first id no record or tracked
  /// occurrence takes.
  NumberedIds _newSeriesIds(
    Set<String> Function() named,
    Set<String> provisional,
  ) {
    return NumberedIds(
      "series",
      taken: (id) {
        return provisional.contains(id) ||
            _series.containsKey(id) ||
            _index.occurrenceIdsOf(id).isNotEmpty ||
            named().contains(id);
      },
    );
  }

  /// The occurrence [key] names as the store shows it: the index's, and
  /// otherwise [series]' occurrence of the key's date on the store's
  /// clock; null where the series makes no live occurrence of it there.
  CalendarEntry<T>? _shownOccurrence(
    CalendarOccurrenceKey key,
    CalendarSeries<T> series,
  ) {
    final stored = _stored(key.entryId);
    if (stored != null) {
      return stored;
    }
    return series.occurrenceOn(key.date)?.onClockOf(zone);
  }

  /// The key of the occurrence a write of [id] names, which takes the
  /// occurrence's path ([_startOccurrenceWrite]), or null where the write
  /// takes the base's path: over a source that answers no series, and for
  /// a null [id], one the index holds as a plain entry, and one that names
  /// no occurrence's key ([occurrenceKeyOfId]), whatever series the store
  /// holds.
  CalendarOccurrenceKey? _occurrenceKeyOfWrite(String? id) {
    if (!_source.readsSeries || id == null) {
      return null;
    }
    final stored = _stored(id);
    if (stored != null && stored.occurrenceKey == null) {
      return null;
    }
    return occurrenceKeyOfId(id);
  }

  /// [entry] as the base's path writes it over a series source: without an
  /// occurrence key, so no plain entry the store holds carries one; as it
  /// is over any other source.
  CalendarEntry<T> _plainOverSeries(CalendarEntry<T> entry) {
    if (!_source.readsSeries || entry.occurrenceKey == null) {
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

  /// Runs the call of [write], a write of one occurrence's entry over a
  /// series source: its refusals, then, once they pass, takes the store
  /// for it: locks its series and marks its occurrence pending, a move
  /// showing its written entry and a create marking none; then sends it
  /// ([_sendSeriesWrite]) with no check, or where its series has no record,
  /// first reads the days around the key's date ([_occurrenceDaysToRead]),
  /// or where an adding write in flight was sent before the store took its
  /// series' record ([_addingWritesBefore]), first waits on that write, and
  /// routes it again once they end ([_resumeSeriesWrite]).
  Future<CalendarEntry<T>?> _startOccurrenceWrite(_OccurrenceWrite<T> write) {
    final List<int>? toRead;
    Set<Completer<void>>? adding;
    SeriesEdit<T>? edit;
    try {
      final refusal = _occurrenceWriteRefusal(write, atCall: true);
      final error = refusal.error;
      if (error != null) {
        return _refuse(error);
      }
      toRead = refusal.toRead;
      if (toRead == null) {
        adding = _addingWritesBefore(write);
        if (adding.isEmpty) {
          edit = _occurrenceEditOf(write);
        }
      }
    } on Object catch (error) {
      return _refuse(error);
    }
    _batch(() {
      _seriesWriting++;
      _writeEnds.add(write.end);
      final id = write.named!;
      final seriesId = write.key!.seriesId;
      write.locked = seriesId;
      _seriesLocks[seriesId] = (named: id, sentAt: null);
      _stored(id);
      if (write.kind != _OccurrenceWriteKind.create &&
          _index.lock(
            id,
            write.kind == _OccurrenceWriteKind.move ? write.written : null,
          )) {
        write.marked = true;
        _notify();
      }
      if (edit != null) {
        _sendSeriesWrite(write, edit, const <CalendarOccurrenceCheck>[]);
      } else if (toRead != null) {
        _awaitSeriesWrite(write, _takeReads(toRead));
      } else {
        _awaitAddingWrites(write, adding!);
      }
    });
    return write.done.future;
  }

  /// The adding writes in flight ([_addingWrites]) that [write], a write of
  /// one occurrence's entry, waits on before it sends: each sent before the
  /// clock at which the store took the record of its series
  /// ([_SeriesRecord.takenAt]), which may have added that series, whose id
  /// the store learns only from that write's answer. A record taken before
  /// an adding write was sent holds a series the source held before it,
  /// since a series source answers a read as of its send and never gives
  /// an added series an id it gave before.
  Set<Completer<void>> _addingWritesBefore(_OccurrenceWrite<T> write) {
    if (_addingWrites.isEmpty) {
      return <Completer<void>>{};
    }
    final takenAt = _series[write.key!.seriesId]!.takenAt;
    return <Completer<void>>{
      for (final MapEntry(key: end, value: sentAt) in _addingWrites.entries)
        if (sentAt < takenAt) end,
    };
  }

  /// Waits [write], a write of one occurrence's entry, on [adding], the
  /// adding writes it waits on ([_addingWritesBefore]), held in
  /// [_writeWaits], and routes it again once they have ended
  /// ([_resumeSeriesWrite]).
  void _awaitAddingWrites(
    _OccurrenceWrite<T> write,
    Set<Completer<void>> adding,
  ) {
    final wait = Completer<void>();
    _writeWaits[wait] = adding;
    _awaitSeriesWrite(write, <Future<void>>[wait.future]);
  }

  /// The refusal of [write], a write of one occurrence's entry, by the
  /// store as it now is, or the days around the key's date it reads first
  /// where the store holds no record of the key's series
  /// ([_occurrenceDaysToRead]), deferring to them each refusal that reads
  /// the record. First, at the call ([atCall]) alone, a series a write of
  /// a series locks, whether or not the index holds the occurrence, or a
  /// pending occurrence, with a [CalendarWritePendingException] of the id
  /// that lock names. Then, in the in-memory store's order: an occurrence
  /// of a series of no record and no such day to read, or for an update, a
  /// move or a delete, one the record makes no live occurrence of, with a
  /// [CalendarOccurrenceMissingException]; an update's or a move's times
  /// outside [hours], unless they keep the start, the end and the kind of
  /// the occurrence as the store shows it, with a
  /// [CalendarHoursException]; and a create of a date the series does not
  /// make or of a live occurrence's id, with an [ArgumentError] naming
  /// `draft`. Where all pass, the occurrence is as the store showed it when
  /// [write] first found it, at its call or once its reads brought the
  /// series' record back, which [write] keeps and the hours exemption
  /// reads.
  ({Object? error, List<int>? toRead}) _occurrenceWriteRefusal(
    _OccurrenceWrite<T> write, {
    required bool atCall,
  }) {
    final id = write.named!;
    final key = write.key!;
    if (atCall) {
      final lock = _seriesLocks[key.seriesId];
      if (lock != null) {
        return (error: CalendarWritePendingException(lock.named), toRead: null);
      }
      if (_index.isPending(id)) {
        return (error: CalendarWritePendingException(id), toRead: null);
      }
    }
    final record = _series[key.seriesId];
    List<int>? toRead;
    if (record == null) {
      toRead = _occurrenceDaysToRead(occurrenceKeyDay(key));
      if (toRead.isEmpty) {
        return (error: CalendarOccurrenceMissingException(id), toRead: null);
      }
    } else if (write.kind == _OccurrenceWriteKind.create) {
      final day = occurrenceKeyDay(key);
      if (!seriesMakesDay(record.value, day)) {
        return (
          error: ArgumentError.value(
            id,
            "draft",
            "The series makes no occurrence on this date.",
          ),
          toRead: null,
        );
      }
      if (!seriesCancelledDays(record.value).contains(day)) {
        return (
          error: ArgumentError.value(id, "draft", "An occurrence has this id."),
          toRead: null,
        );
      }
    } else {
      final shown = _shownOccurrence(key, record.value);
      if (shown == null) {
        return (error: CalendarOccurrenceMissingException(id), toRead: null);
      }
      final found = write.shown ?? shown;
      final written = write.written;
      if (written != null &&
          !(sameTime(found.start, written.start) &&
              sameTime(found.end, written.end) &&
              found.isAllDay == written.isAllDay)) {
        final refusal = hoursRefusalOf(written);
        if (refusal != null) {
          return (error: refusal, toRead: null);
        }
      }
      write.shown = found;
    }
    return (error: null, toRead: toRead);
  }

  /// [write]'s edit, a write of one occurrence's entry, of the record of
  /// the key's series as the store now holds it ([editOfOccurrence]): a
  /// create restores the cancelled occurrence, an update or a move records
  /// each field in which the written entry differs from the occurrence the
  /// write found ([_WriteOfSeries.shown]), and a delete cancels it.
  ///
  /// Throws what [editOfOccurrence] throws.
  SeriesEdit<T> _occurrenceEditOf(_OccurrenceWrite<T> write) {
    final key = write.key!;
    final series = _series[key.seriesId]!.value;
    return switch (write.kind) {
      _OccurrenceWriteKind.create => editOfOccurrence<T>(
        series: series,
        date: key.date,
        written: write.written,
      ),
      _OccurrenceWriteKind.update ||
      _OccurrenceWriteKind.move => editOfOccurrence<T>(
        series: series,
        date: key.date,
        shown: write.shown,
        written: write.written,
      ),
      _OccurrenceWriteKind.delete => editOfOccurrence<T>(
        series: series,
        date: key.date,
        shown: write.shown,
      ),
    };
  }

  /// The days a write naming an occurrence of a series of no record reads
  /// before it is refused, of the store days from two before [keyDay], the
  /// key's date, to two after, one of which holds the occurrence's start
  /// whatever the series' clock: each read day a drop or a withheld value
  /// emptied since its last fill ([_Day.droppedAt]), and [keyDay] itself
  /// where it is unread.
  List<int> _occurrenceDaysToRead(int keyDay) {
    final days = <int>[];
    for (var day = keyDay - 2; day <= keyDay + 2; day++) {
      final record = _days[day];
      if (record == null ? day == keyDay : record.droppedAt > record.filledAt) {
        days.add(day);
      }
    }
    return days;
  }

  /// For each run of consecutive [days], the future of a wait on a read of
  /// it: the read in flight covering the run that fills each of its days
  /// and ends its marks ([_readFilling]), and otherwise a background read
  /// of the run, sent as a [prefetch] sends one. Each wait completes as
  /// its read answers and fails with its error as it fails, or with a
  /// [StateError] at a zone change or [dispose].
  List<Future<void>> _takeReads(Iterable<int> days) {
    final waits = <Future<void>>[];
    for (final (:first, :last) in _runsOf(days)) {
      final waiter = Completer<void>();
      waits.add(waiter.future);
      final read = _readFilling(first, last);
      if (read == null) {
        _send(first, last, check: waiter);
      } else {
        (read.checks ??= <Completer<void>>[]).add(waiter);
      }
    }
    return waits;
  }

  /// The earliest-sent read in flight covering [first] to [last] that
  /// fills each of those days and ends its marks: one sent after the
  /// [_Day.filledAt] of each read day, since [_applyRead] fills only such
  /// a day, and no earlier than its [_Day.droppedAt].
  _Read? _readFilling(int first, int last) {
    for (final read in _reads) {
      if (!read.covers(first, last)) {
        continue;
      }
      var fills = true;
      for (var day = first; day <= last; day++) {
        final record = _days[day];
        if (record != null &&
            (read.sentAt <= record.filledAt ||
                read.sentAt < record.droppedAt)) {
          fills = false;
          break;
        }
      }
      if (fills) {
        return read;
      }
    }
    return null;
  }

  /// Resumes [write] once each of [waits] has completed, or at the first
  /// that fails, with its error; [checked], the days of the runs a series
  /// write's check read for, then count as read for the rest of the check.
  /// A write a zone change failed while it waited
  /// ([_awaitingSeriesWrites]) is not resumed.
  void _awaitSeriesWrite(
    _WriteOfSeries<T> write,
    List<Future<void>> waits, [
    List<int> checked = const <int>[],
  ]) {
    _awaitingSeriesWrites.add(write);
    unawaited(
      Future.wait<void>(waits, eagerError: true).then<void>(
        (_) {
          if (!_awaitingSeriesWrites.remove(write)) {
            return;
          }
          if (write case _SeriesWrite<T>(:final covered)) {
            covered.addAll(checked);
          }
          _resumeSeriesWrite(write, null, null);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!_awaitingSeriesWrites.remove(write)) {
            return;
          }
          _resumeSeriesWrite(write, error, stackTrace);
        },
      ),
    );
  }

  /// Resumes [write] after a wait, in one call into the store: fails it
  /// with [error], the wait's, where given; with a [StateError] where the
  /// store was disposed since the call; and where the call's refusals then
  /// refuse it. A zone change fails a waiting write itself
  /// ([_awaitingSeriesWrites]), which is then not resumed. Where its series has no record, it
  /// reads the days around the key's date again and waits on them;
  /// otherwise it checks a series write, and sends a write of one
  /// occurrence's entry.
  void _resumeSeriesWrite(
    _WriteOfSeries<T> write,
    Object? error,
    StackTrace? stackTrace,
  ) {
    _batch(() {
      if (error != null) {
        _failSeriesWrite(write, error, stackTrace);
        return;
      }
      if (_disposed) {
        _failSeriesWrite(
          write,
          StateError("The store was disposed while a write of a series waited."),
        );
        return;
      }
      switch (write) {
        case _SeriesWrite<T>():
          _resumeSeriesEdit(write);
        case _OccurrenceWrite<T>():
          _resumeOccurrenceWrite(write);
      }
    });
  }

  /// Resumes [write], a series write, after a wait: runs the shared
  /// pipeline again ([_planSeriesWrite]), failing the write where it
  /// refuses it, waiting on the reads around the key's date where its
  /// series still has no record, and else checking it.
  void _resumeSeriesEdit(_SeriesWrite<T> write) {
    final List<int>? toRead;
    try {
      toRead = _planSeriesWrite(write, atCall: false);
    } on Object catch (thrown, stack) {
      _failSeriesWrite(write, thrown, stack);
      return;
    }
    if (toRead != null) {
      _awaitSeriesWrite(write, _takeReads(toRead));
      return;
    }
    _checkSeriesWrite(write);
  }

  /// Resumes [write], a write of one occurrence's entry, after a wait:
  /// fails it where the call's refusals then refuse it, waits on the reads
  /// around the key's date where its series has no record, and on the
  /// writes adding series before it, and else sends it.
  void _resumeOccurrenceWrite(_OccurrenceWrite<T> write) {
    final ({Object? error, List<int>? toRead}) refusal;
    try {
      refusal = _occurrenceWriteRefusal(write, atCall: false);
    } on Object catch (thrown, stack) {
      _failSeriesWrite(write, thrown, stack);
      return;
    }
    final refused = refusal.error;
    if (refused != null) {
      _failSeriesWrite(write, refused);
      return;
    }
    final toRead = refusal.toRead;
    if (toRead != null) {
      _awaitSeriesWrite(write, _takeReads(toRead));
      return;
    }
    final adding = _addingWritesBefore(write);
    if (adding.isNotEmpty) {
      _awaitAddingWrites(write, adding);
      return;
    }
    final SeriesEdit<T> edit;
    try {
      edit = _occurrenceEditOf(write);
    } on Object catch (thrown, stack) {
      _failSeriesWrite(write, thrown, stack);
      return;
    }
    _sendSeriesWrite(write, edit, const <CalendarOccurrenceCheck>[]);
  }

  /// Runs [write]'s check over the store's own reads ([checkSeriesEdit]),
  /// recording the days it needs that are to read: where it records some,
  /// takes a read for each run of them and waits; otherwise fails the
  /// write where the check refuses an occurrence, and sends it where it
  /// does not.
  void _checkSeriesWrite(_SeriesWrite<T> write) {
    final edit = write.computed!;
    final SeriesCheckReads<T> reads;
    final ({
      List<CalendarOccurrenceCheck> refused,
      List<CalendarOccurrenceCheck> warned,
    })
    checks;
    try {
      reads = SeriesCheckReads<T>(
        needsRead: (day, availability) {
          return _checkReadsDay(write, day, availability);
        },
      );
      checks = checkSeriesEdit<T>(
        edit: edit,
        rules: write.rules,
        store: this,
        reads: reads,
        rollingDays: _rollingHorizonDays,
      );
    } on Object catch (error, stackTrace) {
      _failSeriesWrite(write, error, stackTrace);
      return;
    }
    if (reads.toRead.isNotEmpty) {
      final days = reads.toRead.toList();
      _awaitSeriesWrite(write, _takeReads(days), days);
      return;
    }
    if (checks.refused.isNotEmpty) {
      _failSeriesWrite(write, CalendarSeriesRefusedException(checks.refused));
      return;
    }
    _sendSeriesWrite(write, edit, checks.warned);
  }

  /// Whether [write]'s check reads [day] before it decides, [availability]
  /// true where it visits the store's availability over it: a day of no
  /// run it read for that is unread, emptied by a drop or a withheld value
  /// since its last fill, or, where the store reads availability and the
  /// check visits it, marked [readFailed].
  bool _checkReadsDay(_SeriesWrite<T> write, int day, bool availability) {
    if (write.covered.contains(day)) {
      return false;
    }
    final record = _days[day];
    if (record == null || record.droppedAt > record.filledAt) {
      return true;
    }
    return availability && _readsAvailability && _failedDays.containsKey(day);
  }

  /// Sends [edit], [write]'s edit, checked for a series write, as one
  /// source write at a new tick of the clock, the write's sent clock, which
  /// every read its check sent is older than: each series it stores,
  /// changes or ends, a provisional id sent as null, each it removes whole,
  /// and each entry it detaches, a provisional id sent as null, every time
  /// a `TZDateTime` of the store's zone. [warned] are the check's warnings,
  /// none for a write of one occurrence's entry.
  void _sendSeriesWrite(
    _WriteOfSeries<T> write,
    SeriesEdit<T> edit,
    List<CalendarOccurrenceCheck> warned,
  ) {
    final sentAt = ++_clock;
    final locked = write.locked;
    if (locked != null) {
      _seriesLocks[locked] = (
        named: _seriesLocks[locked]!.named,
        sentAt: sentAt,
      );
    }
    final provisional = write.provisional;
    final CalendarZonedSeriesSourceWrite<T> sent;
    try {
      sent = CalendarZonedSeriesSourceWrite<T>(
        series: <CalendarSeries<T>>[
          for (final part in edit.parts)
            if (part.after case final after?) _sentSeries(after, provisional),
        ],
        removed: <CalendarSeries<T>>[
          for (final part in edit.parts)
            if (part.after == null)
              if (part.before case final before?)
                _sentSeries(before, const <String>{}),
        ],
        detached: <CalendarEntry<T>>[
          for (final entry in edit.detached) _sentEntry(entry, provisional),
        ],
      );
    } on Object catch (error, stackTrace) {
      _failSeriesWrite(write, error, stackTrace);
      return;
    }
    // Joins before the source is called, so a write the source answers
    // within the call has left by the time that call returns.
    if (edit.parts.any((part) {
      return provisional.contains(part.after?.id);
    })) {
      _addingWrites[write.end] = sentAt;
    }
    _callSource<CalendarZonedSeriesSourceWrite<T>>(
      () {
        return _source.writeSeries(sent);
      },
      (answer) {
        _batch(() {
          _seriesWriteAnswered(write, edit, sent, answer, sentAt, warned);
        });
      },
      (error, stackTrace) {
        _batch(() {
          _failSeriesWrite(
            write,
            _storeFormOfRefusal(error, edit, sent, provisional),
            stackTrace,
          );
        });
      },
    );
  }

  /// [series] as the store sends it: a provisional id of [provisional]
  /// sent as null, and each own change's times as `TZDateTime`s of the
  /// store's zone, taken at their instants, an all-day change on its
  /// dates.
  CalendarSeries<T> _sentSeries(
    CalendarSeries<T> series,
    Set<String> provisional,
  ) {
    Map<DateTime, CalendarOccurrenceChange<T>>? changes;
    for (final MapEntry(key: date, value: change) in series.changes.entries) {
      final times = change.times;
      if (times == null) {
        continue;
      }
      final start = _timeOnStoreClock(times.start, times.isAllDay);
      final end = _timeOnStoreClock(times.end, times.isAllDay);
      if (identical(start, times.start) && identical(end, times.end)) {
        continue;
      }
      (changes ??= Map<DateTime, CalendarOccurrenceChange<T>>.of(
        series.changes,
      ))[date] = CalendarOccurrenceChange<T>(
        times: (start: start, end: end, isAllDay: times.isAllDay),
        title: change.title,
        color: change.color,
        payload: change.payload,
        resources: change.resources,
      );
    }
    if (!provisional.contains(series.id)) {
      return changes == null ? series : series.copyWith(changes: changes);
    }
    return CalendarSeries<T>.wall(
      firstDate: series.firstDate,
      startMinute: series.startMinute,
      wallLengthMinutes: series.wallLengthMinutes,
      isAllDay: series.isAllDay,
      rule: series.rule,
      ending: series.ending,
      zone: series.zone,
      title: series.title,
      color: series.color,
      payload: series.payload,
      resources: series.resources,
      cancelled: series.cancelled,
      changes: changes ?? series.changes,
    );
  }

  /// [entry] as the store sends it: in `TZDateTime`s of the store's zone,
  /// a provisional id of [provisional] sent as null.
  CalendarEntry<T> _sentEntry(CalendarEntry<T> entry, Set<String> provisional) {
    final zoned = zonedEntryOf(entry, zone);
    if (!provisional.contains(entry.id)) {
      return zoned;
    }
    return CalendarEntry<T>(
      start: zoned.start,
      end: zoned.end,
      title: zoned.title,
      color: zoned.color,
      payload: zoned.payload,
      isAllDay: zoned.isAllDay,
      resources: zoned.resources,
    );
  }

  /// [time] on the store's clock, a `TZDateTime` of its zone: a timed
  /// time at its instant, and an all-day one the day start of its date;
  /// [time] itself where it is one already.
  DateTime _timeOnStoreClock(DateTime time, bool isAllDay) {
    // Never null over a series source, a zoned one.
    final zone = this.zone!;
    if (time is TZDateTime && time.location == zone) {
      return time;
    }
    if (isAllDay) {
      return CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(time),
        zone: zone,
      );
    }
    return TZDateTime.from(time, zone);
  }

  /// [error], a series source's failure of [sent], in the store's form: a
  /// [CalendarSeriesRefusedException] of the source's checks, in their
  /// order, each check's times taken to the store's zone at their instants
  /// and a key naming no series [sent] sends re-keyed to a provisional id
  /// of the series [edit] adds, picked as the refusal arrives: the next
  /// `series-<n>` that no record, held entry or tracked id then has, so no
  /// key names a series a read recorded during the source call; any other
  /// error as it is. A check with a time that is not a `TZDateTime` gives
  /// an [ArgumentError] naming `start` or `end`, and one keyed to no sent
  /// series where [edit] adds none a [StateError].
  Object _storeFormOfRefusal(
    Object error,
    SeriesEdit<T> edit,
    CalendarZonedSeriesSourceWrite<T> sent,
    Set<String> provisional,
  ) {
    if (error is! CalendarSeriesRefusedException) {
      return error;
    }
    final sentIds = <String>{
      for (final series in sent.series) ?series.id,
      for (final series in sent.removed) series.id!,
    };
    final adds = edit.parts.any((part) {
      return provisional.contains(part.after?.id);
    });
    String? added;
    final zone = this.zone!;
    final refused = <CalendarOccurrenceCheck>[];
    for (final check in error.refused) {
      for (final (time, name) in <(DateTime, String)>[
        (check.start, "start"),
        (check.end, "end"),
      ]) {
        if (time is! TZDateTime) {
          return ArgumentError.value(
            time,
            name,
            "A series source refuses with TZDateTimes, not plain times",
          );
        }
      }
      var key = check.key;
      if (!sentIds.contains(key.seriesId)) {
        if (!adds) {
          return StateError(
            "The series source refused the occurrence ${key.entryId} of a "
            "series the write sends no id of, where it adds none.",
          );
        }
        late final named = _seriesIdsNamedByEntries();
        added ??= _newSeriesIds(() {
          return named;
        }, const <String>{}).take();
        key = CalendarOccurrenceKey(seriesId: added, date: key.date);
      }
      refused.add(
        CalendarOccurrenceCheck(
          key: key,
          start: TZDateTime.from(check.start, zone),
          end: TZDateTime.from(check.end, zone),
          problems: check.problems,
          warnings: check.warnings,
        ),
      );
    }
    return CalendarSeriesRefusedException(refused);
  }

  /// Takes [answer], the series source's answer of [sent], [write]'s source
  /// write of [edit] sent at the clock [sentAt]: validates it, failing the
  /// write with what it finds, storing nothing; then, unless the store is
  /// disposed, stores it ([_storeSeriesAnswer]); and completes a series
  /// write with the answered series, the removed ones as held, and
  /// [warned], the check's warnings, keyed by the answered ids, and a write
  /// of one occurrence's entry as [_completeOccurrenceWrite] does.
  ///
  /// It first decides which owed value it ends unworked
  /// ([_answerEnding]): one of the one series an answer names, which the
  /// store ends once it stores the answer ([_storeSeriesAnswer]), so it
  /// reports none of its throws, and which stays owed where the answer
  /// fails. It works out the values each other series the answer names
  /// still owes ([_deriveSeries]), so a read re-entering the store from
  /// that derivation's report comes before the answer is expanded and
  /// stored.
  void _seriesWriteAnswered(
    _WriteOfSeries<T> write,
    SeriesEdit<T> edit,
    CalendarZonedSeriesSourceWrite<T> sent,
    CalendarZonedSeriesSourceWrite<T> answer,
    int sentAt,
    List<CalendarOccurrenceCheck> warned,
  ) {
    _OwedValue<T>? ending;
    if (!_disposed) {
      ending = _answerEnding(answer, sentAt);
      for (final series in <CalendarSeries<T>>[
        ...answer.series,
        ...answer.removed,
      ]) {
        if (series.id case final id? when ending == null) {
          _deriveSeries(id);
        }
      }
    }
    final List<CalendarEntry<T>> detached;
    final List<List<CalendarEntry<T>>> made;
    try {
      _checkSeriesWriteAnswer(sent, answer);
      detached = <CalendarEntry<T>>[
        for (final entry in answer.detached) _source.held(entry, zone),
      ];
      made = <List<CalendarEntry<T>>>[
        for (final series in answer.series) _occurrencesOverOpenDays(series),
      ];
    } on Object catch (error, stackTrace) {
      _failSeriesWrite(write, error, stackTrace);
      return;
    }
    final answeredIds = <String, String>{};
    final added = <String?>[
      for (final part in edit.parts)
        if (part.after case final after?) after.id,
    ];
    for (var index = 0; index < sent.series.length; index++) {
      final provisional = added[index];
      if (sent.series[index].id == null && provisional != null) {
        answeredIds[provisional] = answer.series[index].id!;
      }
    }
    final result = CalendarSeriesWrite<T>(
      series: answer.series,
      removed: <CalendarSeries<T>>[
        for (final part in edit.parts)
          if (part.after == null) ?part.before,
      ],
      warnings: <CalendarOccurrenceCheck>[
        for (final check in warned)
          if (answeredIds[check.key.seriesId] case final id?)
            CalendarOccurrenceCheck(
              key: CalendarOccurrenceKey(seriesId: id, date: check.key.date),
              start: check.start,
              end: check.end,
              problems: check.problems,
              warnings: check.warnings,
            )
          else
            check,
      ],
    );
    if (!_disposed) {
      _storeSeriesAnswer(answer, made, detached, sentAt, ending: ending);
    }
    _endSeriesWrite(write);
    switch (write) {
      case _SeriesWrite<T>():
        write.done.complete(result);
      case _OccurrenceWrite<T>():
        _completeOccurrenceWrite(write, answer.series.single);
    }
  }

  /// The value owed by the one series [answer], a series write's answer
  /// sent at the clock [sentAt], names in all, answered or removed, that
  /// the store ends unworked once it stores the answer; null where it ends
  /// none. It ends it where nothing but the answering write is in flight
  /// ([_endsUnworked]) and no detached entry names an occurrence of the
  /// series; where nothing announced or read since [sentAt] set or removed
  /// the series ([_laterSeriesTime]) and no read sent since the later of
  /// [sentAt] and the record's clock filled a day, so the answer cannot be
  /// contested ([_seriesAnswerContradicted]); and, for an answered series,
  /// where it differs from the record, compared with a throw of `==` held
  /// unreported, so storing it changes what the store holds.
  _OwedValue<T>? _answerEnding(
    CalendarZonedSeriesSourceWrite<T> answer,
    int sentAt,
  ) {
    if (answer.series.length + answer.removed.length != 1) {
      return null;
    }
    final answered = answer.series.isEmpty ? null : answer.series.single;
    final id = (answered ?? answer.removed.single).id;
    final owed = id == null ? null : _owed[id];
    if (id == null || owed == null || !_endsUnworked(answering: true)) {
      return null;
    }
    for (final entry in answer.detached) {
      if (occurrenceKeyOfId(entry.id ?? "")?.seriesId == id) {
        return null;
      }
    }
    if (_laterSeriesTime(id, sentAt) != null ||
        _newestFillAt > math.max(sentAt, _series[id]?.at ?? 0)) {
      return null;
    }
    if (answered != null &&
        !(_seriesDiffersQuietly(_series[id]?.value, answered) ?? false)) {
      return null;
    }
    return owed;
  }

  /// Completes [write], a write of one occurrence's entry whose answer
  /// holds [answered]: a delete with null, and a create, an update or a
  /// move with the occurrence of the key's original date in [answered],
  /// whatever day its times fall on, on the store's clock, or with the
  /// written entry where that clock cannot hold it. Fails it with a
  /// [StateError] where [answered] makes no live occurrence of the key,
  /// and with what working out the occurrence throws.
  void _completeOccurrenceWrite(
    _OccurrenceWrite<T> write,
    CalendarSeries<T> answered,
  ) {
    if (write.kind == _OccurrenceWriteKind.delete) {
      write.done.complete(null);
      return;
    }
    final key = write.key!;
    final CalendarEntry<T>? occurrence;
    try {
      occurrence = answered.occurrenceOn(key.date);
    } on Object catch (error, stackTrace) {
      write.done.completeError(error, stackTrace);
      return;
    }
    if (occurrence == null) {
      write.done.completeError(
        StateError(
          "The series source answered no live occurrence of ${key.entryId}.",
        ),
        StackTrace.current,
      );
      return;
    }
    write.done.complete(occurrence.onClockOf(zone) ?? write.written);
  }

  /// Throws a [StateError] where [answer] is not what the series source
  /// answers for [sent]: its series in the order sent, each with an id, a
  /// sent id kept and no two of one id; its removed the sent ids, in order;
  /// and its detached entries as many as sent, each with an id; and the
  /// [ArgumentError]s of [_checkSeriesClock] for an answered series.
  void _checkSeriesWriteAnswer(
    CalendarZonedSeriesSourceWrite<T> sent,
    CalendarZonedSeriesSourceWrite<T> answer,
  ) {
    if (answer.series.length != sent.series.length) {
      throw StateError(
        "The series source answered ${answer.series.length} series for "
        "${sent.series.length} sent.",
      );
    }
    final ids = <String>{};
    for (var index = 0; index < answer.series.length; index++) {
      final id = answer.series[index].id;
      final sentId = sent.series[index].id;
      if (id == null) {
        throw StateError("The series source answered a series with no id.");
      }
      if (sentId != null && id != sentId) {
        throw StateError(
          "The series source answered the series $sentId under $id.",
        );
      }
      if (!ids.add(id)) {
        throw StateError("The series source answered two series of id $id.");
      }
    }
    if (answer.removed.length != sent.removed.length) {
      throw StateError(
        "The series source answered other removed series than sent.",
      );
    }
    for (var index = 0; index < answer.removed.length; index++) {
      if (answer.removed[index].id != sent.removed[index].id) {
        throw StateError(
          "The series source answered other removed series than sent.",
        );
      }
    }
    if (answer.detached.length != sent.detached.length ||
        answer.detached.any((entry) {
          return entry.id == null;
        })) {
      throw StateError(
        "The series source answered other detached entries than sent.",
      );
    }
    for (final series in answer.series) {
      _checkSeriesClock(series);
    }
  }

  /// [series]' occurrences over the open days, read or left open by a
  /// zone change, on the store's clock.
  List<CalendarEntry<T>> _occurrencesOverOpenDays(CalendarSeries<T> series) {
    return <CalendarEntry<T>>[
      for (final (:first, :last) in _runsOf(_index.openDays))
        ..._occurrencesOver(series, first, last),
    ];
  }

  /// Stores [answer], a series write's answer sent at the clock [sentAt],
  /// series by series: each answered series' [made] occurrences over the
  /// open days, and each removed one; then [detached], its detached
  /// entries in the store's form, as a create's answer is stored; then
  /// reads the shown range's changed days once.
  ///
  /// A series that a change announced or a read sent since [sentAt] set
  /// otherwise, or whose answered value makes a live occurrence on a read
  /// day that a read sent since [sentAt], and since its record's clock,
  /// filled, which so left the series out, is kept as the store holds it,
  /// at the clock of what set it, with none of the answer's occurrences of
  /// it, and the days, read or under a read in flight, of both values'
  /// occurrences are left changed ([_markContestedSeries]).
  /// Every other answered value becomes its series' record, or a removal
  /// drops it, at a new tick of the clock, applied over the open days as
  /// an announced put or removal is, each occurrence stamped at that tick
  /// with [sentAt] as the clock after which a read is checked against it.
  /// Where [ending] is given, the value the answer's one series owes that
  /// [_seriesWriteAnswered] decided to end unworked, the answer is known
  /// to differ from the record, and its put ends that value
  /// ([_putOccurrences]).
  void _storeSeriesAnswer(
    CalendarZonedSeriesSourceWrite<T> answer,
    List<List<CalendarEntry<T>>> made,
    List<CalendarEntry<T>> detached,
    int sentAt, {
    _OwedValue<T>? ending,
  }) {
    final at = ++_clock;
    var changed = false;
    for (var index = 0; index < answer.series.length; index++) {
      final value = answer.series[index];
      final id = value.id!;
      final occurrences = made[index];
      if (_seriesAnswerContradicted(id, value, occurrences, sentAt)) {
        _markContestedSeries(id, <CalendarSeries<T>>[value], ++_clock);
        continue;
      }
      changed =
          ending != null ||
          _seriesDiffers(_series[id]?.value, value) ||
          changed;
      _setRecord(id, value, at);
      _setSeriesTime(id, value, at, checksReadsAfter: sentAt);
      changed =
          _putOccurrences(
            id,
            occurrences,
            at,
            checksReadsAfter: sentAt,
            ending: ending,
          ) ||
          changed;
    }
    for (final removed in answer.removed) {
      final id = removed.id!;
      final later = _laterSeriesTime(id, sentAt);
      if (later != null && later.value != null) {
        _markContestedSeries(id, const <Never>[], ++_clock);
        continue;
      }
      changed = _series.remove(id) != null || changed;
      _setSeriesTime(id, null, at, checksReadsAfter: sentAt);
      changed =
          _putOccurrences(
            id,
            const <Never>[],
            at,
            checksReadsAfter: sentAt,
            ending: ending,
          ) ||
          changed;
    }
    for (final entry in detached) {
      final id = entry.id!;
      if (!_index.isPending(id)) {
        _storeAnswer(id, entry, sentAt, readsChanged: false);
        changed = true;
      }
    }
    if (changed) {
      _notify();
    }
    _readChangedShown();
  }

  /// Whether a change announced or a read sent since the clock [sentAt]
  /// set the series [id] otherwise than [value], a write's answer, or a
  /// read sent since [sentAt], and since the series' record's clock, filled
  /// a read day on which [occurrences], [value]'s, has one.
  bool _seriesAnswerContradicted(
    String id,
    CalendarSeries<T> value,
    List<CalendarEntry<T>> occurrences,
    int sentAt,
  ) {
    final later = _laterSeriesTime(id, sentAt);
    if (later != null && _seriesDiffers(later.value, value)) {
      return true;
    }
    final after = math.max(sentAt, _series[id]?.at ?? 0);
    return _newestFillAt > after &&
        occurrences.any((occurrence) {
          return _filledAfter(occurrence, after);
        });
  }

  /// Leaves changed at the clock [at] every day, read or under a read in
  /// flight, on which the series [id] has or may have an occurrence while
  /// a write's answer of it and a read or a change are at odds, the store
  /// keeping one of them and [others], the values of the rest, being what
  /// the source may hold instead: each day of an occurrence the index holds
  /// of it, and of each occurrence that its record, its stamp and each of
  /// [others] make over the read days and the days of the reads in flight
  /// ([_markChanged]). So a read in flight, which fills its days with what
  /// the store keeps, leaves them changed too, to be read again, as are the
  /// read days. An expansion that throws over a run of those days is
  /// reported through [FlutterError.reportError], and the run left changed
  /// whole.
  void _markContestedSeries(
    String id,
    List<CalendarSeries<T>> others,
    int at,
  ) {
    _deriveSeries(id);
    for (final occurrence in _heldOccurrences(id)) {
      _markDaysOf(occurrence, at);
    }
    final values = <CalendarSeries<T>>{
      ?_series[id]?.value,
      ?_seriesTimes[id]?.value,
      ...others,
    };
    if (values.isEmpty) {
      return;
    }
    final runs = _runsOf(<int>{
      ..._days.keys,
      for (final read in _reads)
        for (var day = read.first; day <= read.last; day++) day,
    });
    for (final value in values) {
      for (final (:first, :last) in runs) {
        try {
          for (final occurrence in _occurrencesOver(value, first, last)) {
            _markDaysOf(occurrence, at);
          }
        } on Object catch (exception, stack) {
          _reportSeriesError(exception, stack);
          _markChanged(first, last, at);
        }
      }
    }
  }

  /// Ends [write], which took the store: releases its series' lock and
  /// its occurrence's pending mark, notifying, and its entry of
  /// [_writeEnds], completing each wait that leaves holding none.
  void _endSeriesWrite(_WriteOfSeries<T> write) {
    final locked = write.locked;
    if (locked != null) {
      _seriesLocks.remove(locked);
      write.locked = null;
    }
    if (write.marked) {
      write.marked = false;
      _index.release(write.named!);
      _notify();
    }
    _seriesWriting--;
    _endWriteEnd(write.end);
    _pruneEntryTimes();
  }

  /// Ends [write], which took the store, and fails it with [error].
  void _failSeriesWrite(
    _WriteOfSeries<T> write,
    Object error, [
    StackTrace? stackTrace,
  ]) {
    _endSeriesWrite(write);
    final trace = stackTrace ?? StackTrace.current;
    switch (write) {
      case _SeriesWrite<T>(:final done):
        done.completeError(error, trace);
      case _OccurrenceWrite<T>(:final done):
        done.completeError(error, trace);
    }
  }

  /// Runs a write in one call into the store ([_batch]), and returns a
  /// [Completer]'s future, never the data source's own, whose callbacks
  /// run in a later microtask than the call that ends the write.
  ///
  /// The write marks [lock] pending, showing [shown] ([_lock]), or
  /// counts toward [_creating] for a create, which locks nothing. [send]
  /// then calls the data source, and [store] takes its answer and the
  /// clock the write was sent at, stores the answer unless the store is
  /// disposed, and gives what the future completes with. [send]'s future
  /// is listened to within the call, so an answer that arrives within it,
  /// as a [SynchronousFuture]'s does, is stored within it. Where [send]
  /// throws, its future fails or [store] throws, the write ends and the
  /// future fails with that error, a throw within the call ending the
  /// write within it. A write ends, releasing [lock] and notifying,
  /// before its future's callbacks run. A write on a pending [lock], or on
  /// an occurrence the index holds of a series a write of a series writes,
  /// sends nothing and fails with a [CalendarWritePendingException]. Over a
  /// series source, a write the store takes holds an entry of [_writeEnds]
  /// until it ends.
  Future<R> _write<A, R>({
    String? lock,
    CalendarEntry<T>? shown,
    required Future<A> Function() send,
    required R Function(A answer, int sentAt) store,
  }) {
    final done = Completer<R>();
    _batch(() {
      final int sentAt;
      final writing = lock == null ? null : _seriesWritingOn(lock);
      if (lock == null) {
        sentAt = ++_clock;
        _creating++;
      } else if (writing == null && _lock(lock, shown)) {
        sentAt = _writesSentAt[lock]!;
      } else {
        done.completeError(
          CalendarWritePendingException(writing ?? lock),
          StackTrace.current,
        );
        return;
      }
      final end = _source.readsSeries ? Completer<void>() : null;
      if (end != null) {
        _writeEnds.add(end);
      }

      void fail(Object error, StackTrace stackTrace) {
        _endWrite(lock, end);
        done.completeError(error, stackTrace);
      }

      // [_callSource] hears one answer or failure, so the write ends once,
      // even where [send]'s future answers again from within [store].
      _callSource<A>(
        send,
        (answer) {
          _batch(() {
            final R value;
            try {
              value = store(answer, sentAt);
            } on Object catch (error, stackTrace) {
              fail(error, stackTrace);
              return;
            }
            _endWrite(lock, end);
            done.complete(value);
          });
        },
        (error, stackTrace) {
          _batch(() {
            fail(error, stackTrace);
          });
        },
      );
    });
    return done.future;
  }

  /// Ends the write on [lock], showing the stored entry again and
  /// notifying, or for a null [lock], a create's, ends its count in
  /// [_creating]; and ends [end], its entry of [_writeEnds], if given.
  void _endWrite(String? lock, Completer<void>? end) {
    if (lock == null) {
      _creating--;
      _pruneEntryTimes();
    } else {
      _release(lock);
      _notify();
    }
    if (end != null) {
      _endWriteEnd(end);
    }
  }

  /// Removes [end] from [_writeEnds] and [_addingWrites] and completes it,
  /// then removes it from each wait of [_writeWaits], completing and
  /// removing each wait it leaves holding none.
  void _endWriteEnd(Completer<void> end) {
    _writeEnds.remove(end);
    _addingWrites.remove(end);
    end.complete();
    if (_writeWaits.isEmpty) {
      return;
    }
    final ended = <Completer<void>>[];
    for (final MapEntry(key: wait, value: held) in _writeWaits.entries) {
      if (held.remove(end) && held.isEmpty) {
        ended.add(wait);
      }
    }
    for (final wait in ended) {
      _writeWaits.remove(wait);
      wait.complete();
    }
  }

  /// The id of the occurrence a write of a series names, where [id] is an
  /// occurrence the index holds of the series that write writes; null
  /// otherwise.
  String? _seriesWritingOn(String id) {
    if (_seriesLocks.isEmpty) {
      return null;
    }
    final key = _stored(id)?.occurrenceKey;
    if (key == null) {
      return null;
    }
    final lock = _seriesLocks[key.seriesId];
    if (lock == null) {
      return null;
    }
    return lock.named;
  }

  /// A future failing with [error], a refused write's, with the stack
  /// trace of the call that refused it.
  Future<R> _refuse<R>(Object error) {
    return Future<R>.error(error, StackTrace.current);
  }

  /// The error of a write after [dispose].
  StateError _disposedError() {
    return StateError("A disposed store sends no write.");
  }

  /// Marks [id] pending, showing [shown] or, when null, the stored entry.
  /// False, changing nothing, when [id] is pending already: every update,
  /// move and delete passes here ([_write]), so an id has one write in
  /// flight at most.
  bool _lock(String id, CalendarEntry<T>? shown) {
    _stored(id);
    if (!_index.lock(id, shown)) {
      return false;
    }
    _writesSentAt[id] = ++_clock;
    _notify();
    return true;
  }

  /// Ends the pending write on [id].
  void _release(String id) {
    _index.release(id);
    _writesSentAt.remove(id);
    _pruneEntryTimes();
  }

  /// Stores [answer], what the data source replaced [id] with for a write
  /// sent at the clock [sentAt] ([_storeAnswer]), in the store's form,
  /// without an occurrence key over a series source, unless the store is
  /// disposed, and returns it, what the write completes with, whether or
  /// not it is stored; throws a [StateError] for an answer under another
  /// id, and an [ArgumentError] for a time the zone cannot represent or a
  /// plain time from a [CalendarZonedDataSource].
  CalendarEntry<T> _storeReplaced(
    String id,
    CalendarEntry<T> answer,
    int sentAt,
  ) {
    if (answer.id != id) {
      throw StateError(
        "The data source replaced $id with an entry under ${answer.id}.",
      );
    }
    final zoned = _plainOverSeries(_source.held(answer, zone));
    if (!_disposed) {
      _storeAnswer(id, zoned, sentAt);
    }
    return zoned;
  }

  /// Stores [answer], what a write sent at the clock [sentAt] left under
  /// [id], or forgets the entry for a null [answer], a delete's; unless it
  /// differs from the entry held and a change announced or a read sent
  /// since contradicts it ([_contradicted]). Which of the two the source
  /// holds is then unknown, so the store keeps what it holds and reads the
  /// days of both again.
  ///
  /// Either way the answer is stamped at a new tick of the clock, so a
  /// read sent since that answers after it is checked against the entry
  /// held ([_applyRead]): one sent since [sentAt] where the store holds
  /// the answer. Where it keeps what it holds, over a contradicted answer
  /// or over one that changes nothing because a change announced or a
  /// read sent since set the entry as the answer does, one sent since
  /// what set the entry it keeps, which supersedes a read sent before it.
  ///
  /// The shown range's changed days are read again where it keeps what it
  /// holds, unless [readsChanged] is false, as for an entry a series
  /// write's answer detaches, whose caller reads them once the whole
  /// answer is applied.
  void _storeAnswer(
    String id,
    CalendarEntry<T>? answer,
    int sentAt, {
    bool readsChanged = true,
  }) {
    final held = _stored(id);
    final differs = _differs(held, answer);
    final time = _timeOf(id, sentAt);
    if (differs && _contradicted(time, answer, sentAt)) {
      _markBoth(held, answer);
      _stampKept(id, time, sentAt);
      if (readsChanged) {
        _readChangedShown();
      }
      return;
    }
    if (!differs &&
        time != null &&
        time.at > sentAt &&
        time.forgottenBy == null) {
      _stampKept(id, time, sentAt);
      return;
    }
    if (answer == null) {
      _index.forget(id);
    } else {
      _index.put(answer);
    }
    _setTime(id, ++_clock, checksReadsAfter: sentAt);
  }

  /// Stamps the answer of a write sent at the clock [sentAt] under [id],
  /// over which the store keeps what it holds, as [time], if given, last
  /// set or removed it: a read sent after the later of [sentAt] and the
  /// clock of the read's answer or the change that set what [time] stamps
  /// is checked against the entry held. A read whose answer removed the
  /// entry supersedes no read that answers it elsewhere, so then the check
  /// runs from [sentAt].
  void _stampKept(String id, _EntryTime? time, int sentAt) {
    final setAt = time != null && time.forgottenBy == null ? time.at : sentAt;
    _setTime(id, ++_clock, checksReadsAfter: math.max(sentAt, setAt));
  }

  /// Whether a change announced since the clock [sentAt], or a read sent
  /// since, contradicts [answer], a write's answer other than the entry
  /// held, whose id [time] stamps ([_timeOf]): the change or the read's
  /// answer set or removed the entry, unless the latest to do so was a read
  /// whose answer removed it from days [answer] does not cover and nothing
  /// else set or removed it since [sentAt] before that read
  /// ([_EntryTime.beneath]); or the read filled a day [answer] covers, and
  /// so left the entry other than [answer] there.
  bool _contradicted(_EntryTime? time, CalendarEntry<T>? answer, int sentAt) {
    if (time != null && time.at > sentAt) {
      final beneath = time.beneath;
      if (!_removedElsewhere(time, answer) ||
          (beneath != null && beneath.at > sentAt)) {
        return true;
      }
    }
    return answer != null && _filledAfter(answer, sentAt);
  }

  /// Whether [time] stamps a read whose answer removed the entry, over days
  /// [answer] does not cover.
  bool _removedElsewhere(_EntryTime time, CalendarEntry<T>? answer) {
    final read = time.forgottenBy;
    if (read == null || answer == null) {
      return false;
    }
    final first = CalendarDates.dayNumber(answer.start);
    final last = CalendarDates.lastDayNumberOf(answer.start, answer.end);
    return last < read.first || first > read.last;
  }

  /// False over a [CalendarZonedDataSource], which keeps no device clock,
  /// and true over a [CalendarDataSource]. A subclass does not override it:
  /// over a zoned source [prepareZone] refuses a null zone whatever it
  /// answers.
  @override
  @nonVirtual
  bool get allowsDeviceZone {
    return _source.onDeviceClock;
  }

  /// Under a zone [next] to come, builds the entries filed under [next],
  /// the days read and open under it and the spans to read again, changing
  /// nothing beyond what the store's own reads do, as it first works out
  /// every owed value they would: with no read or write in flight, each
  /// value an earlier zone change left owed, and then the others only where
  /// [next]'s clock cannot hold every time they can make near the days the
  /// store holds or the refile with them unworked throws, carrying them
  /// unworked otherwise, each still owed on the clock before the change
  /// until a call reads its days; with a read or write in flight, every
  /// owed value. It answers the function that puts them
  /// in place: every read
  /// in flight goes stale and hands its wait to the read of the shown range,
  /// which is sent first, and then each other re-read span goes out, all in
  /// the background; each write of a series still waiting on a read or on
  /// writes in flight fails with a [StateError], its occurrence's pending
  /// mark and its series' lock ending; and the listeners are notified once. Coverage comes
  /// from runs of consecutive days under the old zone: a day [next]'s clock
  /// reads wholly inside the instants a run of read days covers, whose date
  /// lies in that run, stays read; every other day of a run of open days,
  /// widened to the instants and dates the run holds under [next], stays
  /// open and unread, so its entries stay answered through a second zone
  /// change or a failed re-read. After [dispose] it builds nothing.
  ///
  /// Throws an [ArgumentError] naming `zone`, in every build, for a null
  /// [next] over a [CalendarZonedDataSource], changing nothing, whatever
  /// [allowsDeviceZone] answers. Anything else it throws leaves the store
  /// answering as it did, every owed value worked out.
  @override
  VoidCallback prepareZone(Location? next) {
    if (next == null && !_source.onDeviceClock) {
      throw ArgumentError.value(
        next,
        "zone",
        "A store over a zoned data source reads a named zone's clock",
      );
    }
    if (_disposed) {
      return () {};
    }
    if (!_inFlight) {
      _workOutOwed(carriedOnly: true);
    }
    var carry = !_inFlight && _owed.isNotEmpty && _carriedClockHolds(next);
    if (!carry) {
      _workOutOwed();
    }
    _ZoneTail<T> tail;
    try {
      tail = _zoneTail(next, carry: carry);
    } on Object {
      if (!carry) {
        rethrow;
      }
      // The refile throws where an entry the store holds lies at a time the
      // new clock cannot hold, an occurrence a carried value's working-out
      // would forget among them, so the values are worked out first and the
      // tail runs again over what that leaves.
      carry = false;
      _workOutOwed();
      tail = _zoneTail(next, carry: false);
    }
    final (:index, :read, :dropped, :others, :carried) = tail;
    // The commit clears the replaced values, so their replays go into the
    // stamps first for a write or a create in flight across it. A refile
    // that throws leaves them kept for its comparisons, and so comes first.
    if (_writesSentAt.isNotEmpty ||
        _creating > 0 ||
        _seriesLocks.values.any((lock) {
          return lock.sentAt != null;
        })) {
      _materializeSuperseded();
    }
    final owedBefore = Map<String, _OwedValue<T>>.of(_owed);
    return () {
      _batch(() {
        final waiters = <Completer<void>>[];
        final checks = <Completer<void>>[];
        for (final stale in _reads) {
          stale.stale = true;
          final done = stale.done;
          if (done != null) {
            waiters.add(done);
          }
          checks.addAll(stale.checks ?? const <Never>[]);
          stale.checks = null;
        }
        _reads.clear();
        _index = index;
        _owed.clear();
        _superseded.clear();
        _settled.clear();
        _laterFills.clear();
        _derivedMarks.clear();
        _blockMarks.clear();
        _blockFirstMarks.clear();
        _dayOrder = 0;
        if (_source.readsSeries) {
          for (final day in index.openDays) {
            _blockMarks[day >> 5] = _owedCount;
            _blockFirstMarks[day >> 5] = _owedCount;
          }
        }
        _carryOwed(owedBefore, carried);
        _days.clear();
        for (final day in read) {
          _days[day] = _Day(0, 0)..droppedAt = dropped[day] ?? 0;
        }
        final zoneError = StateError(
          "The store's zone changed while a write of a series waited.",
        );
        for (final check in checks) {
          check.completeError(zoneError);
        }
        _failWriteWaits(zoneError);
        final awaiting = List<_WriteOfSeries<T>>.of(_awaitingSeriesWrites);
        _awaitingSeriesWrites.clear();
        for (final write in awaiting) {
          _failSeriesWrite(write, zoneError);
        }
        _failedDays.clear();
        _allChangedAt = ++_clock;
        _newestFillAt = 0;
        final shownFirst = _shownFirst;
        final shownLast = _shownLast;
        if (shownFirst != null && shownLast != null) {
          _send(shownFirst, shownLast, done: _waitingOn(waiters));
        }
        for (final span in others) {
          _send(span.first, span.last);
        }
        _pruneEntryTimes();
        _settleStatus();
        _notify();
      });
    };
  }

  /// Works out every owed value whole ([_deriveSeries]), or with
  /// [carriedOnly] each a zone change carried, again until a pass adds no
  /// owed value, as a read re-entering the store from a derivation's report
  /// may leave another series owed.
  void _workOutOwed({bool carriedOnly = false}) {
    int? count;
    while (count != _owedCount) {
      count = _owedCount;
      final ids = <String>[
        for (final MapEntry(key: id, value: owed) in _owed.entries)
          if (!carriedOnly || owed.old != null) id,
      ];
      for (final id in ids) {
        _deriveSeries(id);
      }
    }
  }

  /// Whether a zone change to [next] may carry every owed value unworked:
  /// [next]'s clock holds every time ([_clockHoldsEveryTime]) over each run
  /// of open days widened by two days and the values' longest length on
  /// each side, and over the times of each own change of the values meeting
  /// such a span, so an occurrence a value makes with a part on a read day,
  /// and an entry the refile takes, lies at a time it holds.
  bool _carriedClockHolds(Location? next) {
    if (next == null) {
      return false;
    }
    var longest = 0;
    for (final owed in _owed.values) {
      longest = math.max(longest, owed.value.wallLengthMinutes);
    }
    final margin = longest * Duration.millisecondsPerMinute;
    final ranges = <({int from, int to})>[
      for (final (:first, :last) in _runsOf(_index.openDays))
        (
          from: dayStartMillis(first - 2, zone) - margin,
          to: dayStartMillis(last + 3, zone) + margin,
        ),
    ];
    final own = <({int from, int to})>[];
    for (final owed in _owed.values) {
      for (final change in owed.value.changes.values) {
        final times = change.times;
        if (times == null) {
          continue;
        }
        final from = times.start.millisecondsSinceEpoch;
        final to = times.end.millisecondsSinceEpoch;
        if (ranges.any((range) {
          return from < range.to && to > range.from;
        })) {
          own.add((from: from, to: to));
        }
      }
    }
    for (final (:from, :to) in <({int from, int to})>[...ranges, ...own]) {
      if (!_clockHoldsEveryTime(next, from, to)) {
        return false;
      }
    }
    return true;
  }

  /// Whether [zone]'s clock holds every time from [fromMs] to [toMs]: each
  /// of its offsets there a whole number of minutes, and no transition
  /// there raising its offset by 24 hours or more, which skips a date whole.
  static bool _clockHoldsEveryTime(Location zone, int fromMs, int toMs) {
    var span = zone.lookupTimeZone(fromMs);
    while (true) {
      final offset = span.timeZone.offset;
      if (offset.inMilliseconds % Duration.millisecondsPerMinute != 0) {
        return false;
      }
      if (span.end >= toMs) {
        return true;
      }
      final following = zone.lookupTimeZone(span.end);
      if (following.timeZone.offset - offset >= const Duration(hours: 24)) {
        return false;
      }
      span = following;
    }
  }

  /// The tail of a zone change to [next], built before its commit from the
  /// store as it stands: the entries refiled under [next] over the days
  /// open under it, the days read under it, each new day's latest drop,
  /// the spans to read again, and where [carry] holds each owed value's old
  /// clock ([_OldClock]). Throws what the refile throws.
  _ZoneTail<T> _zoneTail(Location? next, {required bool carry}) {
    final old = zone;
    final opened = <int>{};
    final spans = <({int first, int last})>[];
    for (final (:first, :last) in _runsOf(_index.openDays)) {
      final startMs = dayStartMillis(first, old);
      final endMs = dayStartMillis(last + 1, old);
      final from = math.min(_dayAt(startMs, next), first);
      final to = math.max(_dayAt(endMs - 1, next), last);
      opened.addAll(<int>[for (var day = from; day <= to; day++) day]);
      spans.add((first: from, last: to));
    }
    final read = <int>{};
    for (final (:first, :last) in _runsOf(_days.keys)) {
      final startMs = dayStartMillis(first, old);
      final endMs = dayStartMillis(last + 1, old);
      final firstIn = _dayAt(startMs, next);
      final lastIn = _dayAt(endMs - 1, next);
      final readFrom = dayStartMillis(firstIn, next) >= startMs
          ? firstIn
          : firstIn + 1;
      final readTo = dayStartMillis(lastIn + 1, next) <= endMs
          ? lastIn
          : lastIn - 1;
      final lastRead = math.min(readTo, last);
      for (var day = math.max(readFrom, first); day <= lastRead; day++) {
        read.add(day);
      }
    }
    // Each new day covering an instant of an old day a drop or a withheld
    // value emptied since its last fill takes the latest such mark, so a
    // write of a series reads it until a read fills it.
    final dropped = <int, int>{};
    for (final MapEntry(key: day, value: record) in _days.entries) {
      if (record.droppedAt <= record.filledAt) {
        continue;
      }
      final from = _dayAt(dayStartMillis(day, old), next);
      final to = _dayAt(dayStartMillis(day + 1, old) - 1, next);
      for (var at = from; at <= to; at++) {
        dropped[at] = math.max(dropped[at] ?? 0, record.droppedAt);
      }
    }
    final index = _index.refiled((entry) {
      return zonedEntryOf(entry, next);
    }, days: opened);
    final others = _rereadSpans(spans);
    final carried = <String, _OldClock>{};
    if (carry) {
      final open = _runsOf(_index.openDays);
      final readRuns = _runsOf(_days.keys);
      for (final MapEntry(key: id, value: owed) in _owed.entries) {
        carried[id] = _OldClock(
          zone: old,
          open: open,
          read: readRuns,
          pending: <int>[
            for (final block in _blockMarks.keys)
              if (_isPending(owed, block)) block,
          ],
        );
      }
    }
    return (
      index: index,
      read: read,
      dropped: dropped,
      others: others,
      carried: carried,
    );
  }

  /// Owes again, at the commit of a zone change, each value of [owed], the
  /// values owed before it, that [carried] gives an old clock with an old
  /// block pending: on that clock, under the next number, with each new
  /// block derived whose open days meet no day of [_OldClock.open] in an
  /// old block pending for it.
  void _carryOwed(
    Map<String, _OwedValue<T>> owed,
    Map<String, _OldClock> carried,
  ) {
    if (carried.isEmpty) {
      return;
    }
    final meeting = <int, Set<int>>{
      for (final block in _blockMarks.keys)
        block: _oldBlocksMeeting(carried.values.first, block),
    };
    for (final MapEntry(key: id, value: clock) in carried.entries) {
      final value = owed[id];
      if (value == null || clock.pending.isEmpty) {
        continue;
      }
      final again = _OwedValue<T>(
        value: value.value,
        at: value.at,
        first: value.first,
        last: value.last,
        number: ++_owedCount,
        markAt: value.markAt,
        stamps: value.stamps,
        prunes: value.prunes,
        failed: value.failed,
        kept: value.kept,
      )..old = clock;
      for (final MapEntry(key: block, value: olds) in meeting.entries) {
        if (!olds.any(clock.pending.contains)) {
          again.derived.add(block);
        }
      }
      again.pending = _blockMarks.length - again.derived.length;
      _owed[id] = again;
    }
  }

  /// The maximal runs of consecutive days of [days], ascending.
  static List<({int first, int last})> _runsOf(Iterable<int> days) {
    final sorted = days.toList()..sort();
    final runs = <({int first, int last})>[];
    for (final day in sorted) {
      if (runs.isNotEmpty && runs.last.last == day - 1) {
        runs[runs.length - 1] = (first: runs.last.first, last: day);
      } else {
        runs.add((first: day, last: day));
      }
    }
    return runs;
  }

  /// [spans] merged where they overlap or touch, less the shown range, which
  /// is read as a span of its own.
  List<({int first, int last})> _rereadSpans(
    List<({int first, int last})> spans,
  ) {
    spans.sort((a, b) {
      return a.first.compareTo(b.first);
    });
    final merged = <({int first, int last})>[];
    for (final span in spans) {
      if (merged.isNotEmpty && span.first <= merged.last.last + 1) {
        merged[merged.length - 1] = (
          first: merged.last.first,
          last: math.max(merged.last.last, span.last),
        );
      } else {
        merged.add(span);
      }
    }
    final shownFirst = _shownFirst;
    final shownLast = _shownLast;
    if (shownFirst == null || shownLast == null) {
      return merged;
    }
    final others = <({int first, int last})>[];
    for (final span in merged) {
      if (span.last < shownFirst || span.first > shownLast) {
        others.add(span);
        continue;
      }
      if (span.first < shownFirst) {
        others.add((first: span.first, last: shownFirst - 1));
      }
      if (span.last > shownLast) {
        others.add((first: shownLast + 1, last: span.last));
      }
    }
    return others;
  }

  /// A completer that passes its outcome to every one of [waiters], or null
  /// where none waits.
  Completer<void>? _waitingOn(List<Completer<void>> waiters) {
    if (waiters.isEmpty) {
      return null;
    }
    final passing = Completer<void>();
    unawaited(
      passing.future.then(
        (_) {
          for (final waiter in waiters) {
            waiter.complete();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          for (final waiter in waiters) {
            waiter.completeError(error, stackTrace);
          }
        },
      ),
    );
    return passing;
  }

  /// Fails with [error] each series check still waiting on writes in
  /// flight ([_writeWaits]).
  void _failWriteWaits(Object error) {
    final waits = List<Completer<void>>.of(_writeWaits.keys);
    _writeWaits.clear();
    for (final wait in waits) {
      wait.completeError(error);
    }
  }

  /// Stops listening to the source's changes, completes each refresh still
  /// waiting on a read, and fails with a [StateError] each write of a
  /// series still waiting on a read or on writes in flight.
  @override
  void dispose() {
    _disposed = true;
    _changes?.cancel();
    final disposed = StateError("The store was disposed.");
    for (final read in _reads) {
      read.done?.complete();
      final checks = read.checks;
      read.checks = null;
      for (final check in checks ?? const <Completer<void>>[]) {
        check.completeError(disposed);
      }
    }
    _failWriteWaits(disposed);
    _derivedMarks.clear();
    super.dispose();
  }
}
