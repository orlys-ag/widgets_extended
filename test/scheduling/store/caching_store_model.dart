/// A model of a data source that other clients also change, for a
/// differential fuzz of a [CalendarStore] over it: announcements, reads and
/// writes in flight answered in random orders, failures, retries, zone
/// changes and disposal, each run checked against what the source holds.
/// The source serves on the device's clock, or as a
/// [CalendarZonedDataSource] ([ZonedFuzzSource]) on the store's zone's,
/// holding and answering its entries in `TZDateTime`s of several zones;
/// it may answer a room's and the calendar's availability with each read,
/// which other clients change by the day or whole; and a zoned one may
/// hold series, which other clients put and remove and the store writes
/// by scope and by occurrence.
/// Every microtask runs in a zone [FuzzRun] drains by hand, so a run is
/// deterministic for its seed.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart'
    show deviceEntryOf, zonedEntryOf;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugSeriesDerivationCount, debugSupersededValueCount;

import '../zones.dart';

typedef StoreFactory =
    CalendarStore<String> Function(
      FuzzSource source,
      Stream<CalendarSourceChange<String>> changes,
      Location? zone,
      int readAhead,
    );

class SourceFailure implements Exception {
  SourceFailure(this.n);

  final int n;

  @override
  String toString() {
    return "SourceFailure($n)";
  }
}

/// The calls of one read of the store's, which it sends one after the
/// other for the same days: its entries, over a source of availability
/// its availability, and over a series source its series.
enum ReadCall { entries, availability, series }

/// One read of the store's, of one call of each kind ([ReadCall]) it
/// sends. It is in flight while a call of it is open, and the store takes
/// it to have finished at the first failure of a call, or once every call
/// it sent has answered.
class PendingRead {
  PendingRead(this.first, this.last, this.epoch, {this.zone});

  /// The read's first and last days, on [zone]'s clock, or the device's
  /// where it is null.
  final int first;
  final int last;
  final Location? zone;
  final int epoch;

  /// The calls the store has sent of the read, and those of them open:
  /// sent, not answered within the call, and neither answered nor failed
  /// since; each in the order sent.
  final Set<ReadCall> sent = <ReadCall>{};
  final Set<ReadCall> open = <ReadCall>{};

  /// Whether a call of the read has failed, which finished it.
  bool failed = false;

  /// What each open call answers: what the source held when the read was
  /// sent, or when it was served since.
  List<CalendarEntry<String>> snapshot = const <CalendarEntry<String>>[];
  CalendarSourceAvailability? availability;
  List<CalendarSeries<String>> series = const <CalendarSeries<String>>[];

  final Completer<List<CalendarEntry<String>>> completer =
      Completer<List<CalendarEntry<String>>>();
  final Completer<CalendarSourceAvailability> availabilityCompleter =
      Completer<CalendarSourceAvailability>();
  final Completer<List<CalendarSeries<String>>> seriesCompleter =
      Completer<List<CalendarSeries<String>>>();

  /// Whether the read's series answer holds an [OpaqueRule] value of a
  /// series two or more of whose earlier [OpaqueRule] answers the store
  /// applied after the earliest read or write still in flight was sent
  /// ([FuzzRun._noteOpaqueAnswer]).
  bool supersedesTwice = false;

  bool get isOpen {
    return open.isNotEmpty;
  }
}

/// A room an availability gives hours, the one the source holds.
final class FuzzRoom extends CalendarResource {
  const FuzzRoom(super.id);
}

/// The weekly hours the source's room keeps, one at a time.
final List<CalendarWeeklyHours> fuzzWeeklies = <CalendarWeeklyHours>[
  CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
    CalendarDayHours(9 * 60, 17 * 60),
  ]),
  CalendarWeeklyHours.on(CalendarWeekdaySet.workweek, <CalendarDayHours>[
    CalendarDayHours(8 * 60, 12 * 60),
    CalendarDayHours(13 * 60, 18 * 60),
  ]),
];

/// The calendar's weekly hours, where the source limits the calendar.
final CalendarWeeklyHours fuzzCalendarWeekly = CalendarWeeklyHours.on(
  CalendarWeekdaySet.all,
  <CalendarDayHours>[CalendarDayHours(6 * 60, 22 * 60)],
);

enum WriteKind { create, replace, delete, series }

class PendingWrite {
  PendingWrite(this.kind, {this.entry, this.id, this.seriesWrite});

  final WriteKind kind;
  final CalendarEntry<String>? entry;
  final String? id;

  /// What a series write sent, and what the source answers for it.
  final CalendarZonedSeriesSourceWrite<String>? seriesWrite;
  CalendarZonedSeriesSourceWrite<String>? seriesResult;

  /// Whether the source answered the write within its call.
  bool answeredWithin = false;

  bool applied = false;
  CalendarEntry<String>? result;
  Object? applyFailure;
  final Completer<CalendarEntry<String>> entryCompleter =
      Completer<CalendarEntry<String>>();
  final Completer<void> voidCompleter = Completer<void>();
  final Completer<CalendarZonedSeriesSourceWrite<String>> seriesCompleter =
      Completer<CalendarZonedSeriesSourceWrite<String>>();
  WriteRecord? record;

  /// Answers the write with its result, or fails it with [error].
  void complete(Object? error) {
    switch (kind) {
      case WriteKind.delete:
        if (error == null) {
          voidCompleter.complete();
        } else {
          voidCompleter.completeError(error);
        }
      case WriteKind.series:
        if (error == null) {
          seriesCompleter.complete(seriesResult!);
        } else {
          seriesCompleter.completeError(error);
        }
      case WriteKind.create || WriteKind.replace:
        if (error == null) {
          entryCompleter.complete(result!);
        } else {
          entryCompleter.completeError(error);
        }
    }
  }
}

class WriteRecord {
  WriteRecord(this.kind, this.id, this.step);

  final String kind;
  final String? id;
  final int step;
  bool done = false;
  Object? value;
  Object? error;
  bool expectRefusal = false;
  bool expectDisposed = false;
  bool answered = false;
  bool expectAnswerSet = false;
  CalendarEntry<String>? expectedValue;
  Object? expectedError;
}

/// A series write of the store's not yet matched to what it sent.
typedef UnsentSeriesWrite = ({
  WriteRecord record,
  String? seriesId,
  String? payload,
  int epoch,
});

/// A write in flight on the id it names: its kind, the entry a move shows
/// meanwhile, and its record.
typedef InFlight = ({
  String kind,
  CalendarEntry<String>? requested,
  WriteRecord record,
});

class Queued {
  Queued.change(this.change) : error = false;
  Queued.error() : change = null, error = true;

  final CalendarSourceChange<String>? change;
  final bool error;
}

class Problem {
  Problem(this.kind, this.detail);

  final String kind;
  final String detail;

  @override
  String toString() {
    return "$kind: $detail";
  }
}

const Color _color = Color(0xFF3060C0);
const List<String> _titles = <String>["A", "B"];

/// A rule making the dates of the rule it wraps, [inner], declaring no
/// `==`, so a series holding one equals only a series holding the same
/// instance: a source whose host rule kind has no value equality answers
/// each read a value other than `==` to the one before.
final class OpaqueRule extends CalendarRecurrenceRule {
  const OpaqueRule(this.inner);

  final CalendarRecurrenceRule inner;

  @override
  int? firstDayFrom(int first, int day) {
    return inner.firstDayFrom(first, day);
  }

  @override
  int countBefore(int first, int day) {
    return inner.countBefore(first, day);
  }

  @override
  CalendarRecurrenceRule? shiftedBy(int days) {
    final shifted = inner.shiftedBy(days);
    return shifted == null ? null : OpaqueRule(shifted);
  }
}

/// The rule an [OpaqueRule] wraps, or [rule].
CalendarRecurrenceRule innerOf(CalendarRecurrenceRule rule) {
  return rule is OpaqueRule ? rule.inner : rule;
}

/// Whether [a] and [b] are `==` once each [OpaqueRule] is unwrapped.
bool sameSeries(CalendarSeries<String>? a, CalendarSeries<String>? b) {
  if (a == null || b == null) {
    return a == b;
  }
  return a.copyWith(rule: innerOf(a.rule)) == b.copyWith(rule: innerOf(b.rule));
}

bool coversDays(CalendarEntry<String> entry, int first, int last) {
  return CalendarDates.dayNumber(entry.start) <= last &&
      CalendarDates.lastDayNumberOf(entry.start, entry.end) >= first;
}

class FuzzSource implements CalendarDataSource<String> {
  FuzzSource(this.run);

  final FuzzRun run;
  final Map<String, CalendarEntry<String>> stored =
      <String, CalendarEntry<String>>{};
  final List<PendingRead> reads = <PendingRead>[];
  final List<PendingWrite> writes = <PendingWrite>[];
  final Queue<Queued> announcements = Queue<Queued>();
  int nextId = 1;
  int readCalls = 0;
  int writeCalls = 0;

  /// Each read of the store's in order, whether or not its calls answered
  /// within them.
  final List<PendingRead> readLog = <PendingRead>[];

  /// The read the last call began or joined, which the next call joins
  /// where it is of the same days, zone and epoch and of the kind the read
  /// lacks, as the store sends a read's calls one after the other.
  PendingRead? _lastRead;

  /// The room whose hours the source holds, over a source of availability.
  static const FuzzRoom room = FuzzRoom("1");

  /// The room's weekly hours, its exceptions by day number, each read on
  /// the store's clock, and whether the source limits the calendar to
  /// [fuzzCalendarWeekly].
  CalendarWeeklyHours weekly = fuzzWeeklies[0];
  final Map<int, CalendarDatedHours> exceptions = <int, CalendarDatedHours>{};
  bool calendarLimited = false;

  /// The availability the source holds, as it answers a read of the days
  /// [a] to [b]: the room's weekly hours with the exceptions of the dates
  /// from two before [a] to two after [b], every date the read's instants
  /// reach on any clock the fuzz runs, or with every exception where [a]
  /// is null; and the calendar's hours where [calendarLimited]. Each names
  /// no zone, so the store reads it on its own clock.
  CalendarSourceAvailability availabilityOf([int? a, int? b]) {
    return CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        room: CalendarAvailability(
          weekly: weekly,
          dated: <CalendarDatedHours>[
            for (final MapEntry(key: day, value: hours) in exceptions.entries)
              if (a == null || (day >= a - 2 && day <= b! + 2)) hours,
          ],
        ),
      },
      calendar: calendarLimited
          ? CalendarAvailability(weekly: fuzzCalendarWeekly)
          : null,
    );
  }

  /// The read a call of the days [a] to [b] on [zone]'s clock belongs to:
  /// the last one, where the call joins it, or a new one.
  PendingRead _readFor(int a, int b, Location? zone, ReadCall call) {
    final last = _lastRead;
    if (last != null &&
        last.first == a &&
        last.last == b &&
        last.zone == zone &&
        last.epoch == run.epoch &&
        !last.sent.contains(call)) {
      return last..sent.add(call);
    }
    final read = PendingRead(a, b, run.epoch, zone: zone)..sent.add(call);
    run.sends[read] = run.sendCount++;
    _lastRead = read;
    readLog.add(read);
    return read;
  }

  /// Whether a read call answers within the call: now and then where
  /// [FuzzOptions.syncAnswers], unless the quiesce probes.
  bool _answersWithin() {
    return run.options.syncAnswers && run.rng.nextDouble() < 0.25 && !noSync;
  }

  /// Holds [read] in flight, where it is not.
  void _open(PendingRead read) {
    if (!reads.contains(read)) {
      reads.add(read);
    }
  }

  /// Whether a write call of the store is under way, within which an own
  /// write's announcement may be delivered ([FuzzOptions.announceWithin]).
  bool inCall = false;

  /// Whether no read answers within its call, as while the quiesce probes.
  bool noSync = false;

  /// The entries the source holds on [a] to [b] now, those days on
  /// [zone]'s clock, or the device's where it is null: on a zone's clock,
  /// a timed entry by its instants and an all-day one by its dates
  /// ([zonedEntryOf]).
  List<CalendarEntry<String>> snapshotOf(int a, int b, Location? zone) {
    return <CalendarEntry<String>>[
      for (final entry in stored.values)
        if (coversDays(zone == null ? entry : zonedEntryOf(entry, zone), a, b))
          entry,
    ];
  }

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    return readDays(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
      null,
    );
  }

  /// A read of the days [a] to [b] on [zone]'s clock, or the device's where
  /// it is null: answered within the call now and then where
  /// [FuzzOptions.syncAnswers], and otherwise held in [reads].
  Future<List<CalendarEntry<String>>> readDays(int a, int b, Location? zone) {
    final read = _readFor(a, b, zone, ReadCall.entries);
    final snapshot = snapshotOf(a, b, zone);
    final on = zone == null ? "" : " on ${zone.name}";
    readCalls++;
    if (_answersWithin()) {
      run.log("  source.read($a..$b$on) answers within the call");
      run.count("path:read-answered-within");
      return SynchronousFuture<List<CalendarEntry<String>>>(snapshot);
    }
    read
      ..snapshot = snapshot
      ..open.add(ReadCall.entries);
    _open(read);
    run.log("  source.read($a..$b$on) epoch ${run.epoch}");
    return read.completer.future;
  }

  /// The availability call of a read of the days [a] to [b] on [zone]'s
  /// clock, or the device's where it is null, answered as [readDays]
  /// answers the entries call: what [availabilityOf] the days gives when
  /// it is sent, or when the read is served.
  Future<CalendarSourceAvailability> readAvailabilityDays(
    int a,
    int b,
    Location? zone,
  ) {
    final read = _readFor(a, b, zone, ReadCall.availability);
    final answer = availabilityOf(a, b);
    final on = zone == null ? "" : " on ${zone.name}";
    if (_answersWithin()) {
      run.log("  source.readAvailability($a..$b$on) answers within the call");
      run.count("path:availability-answered-within");
      return SynchronousFuture<CalendarSourceAvailability>(answer);
    }
    read
      ..availability = answer
      ..open.add(ReadCall.availability);
    _open(read);
    run.log("  source.readAvailability($a..$b$on) epoch ${run.epoch}");
    return read.availabilityCompleter.future;
  }

  /// The series the source holds, by id, each written by the store or put
  /// by another client, on the clock of a zone it names.
  final Map<String, CalendarSeries<String>> series =
      <String, CalendarSeries<String>>{};
  int nextSeriesId = 1;

  /// The series the source holds now that make a live occurrence with any
  /// part in the instants of the days [a] to [b] on [zone]'s clock, and now
  /// and then one more that makes none there, as a series read may answer.
  List<CalendarSeries<String>> seriesSnapshotOf(int a, int b, Location zone) {
    final from = CalendarDates.dateOfDayNumber(a, zone: zone);
    final to = CalendarDates.dateOfDayNumber(b + 1, zone: zone);
    final answer = <CalendarSeries<String>>[];
    final others = <CalendarSeries<String>>[];
    for (final value in series.values) {
      final occurrences = value.occurrencesBetween(
        run.date(a - 2),
        run.date(b + 2),
      );
      final within = occurrences.any((occurrence) {
        return occurrence.start.isBefore(to) && occurrence.end.isAfter(from);
      });
      (within ? answer : others).add(value);
    }
    if (others.isNotEmpty && run.rng.nextDouble() < 0.1) {
      run.count("path:series-read-answers-another");
      answer.add(others[run.rng.nextInt(others.length)]);
    }
    if (run.options.opaqueSeries && answer.isNotEmpty && run.rng.nextBool()) {
      run.count("path:series-answer-opaque");
      run.opaqueAnswered = true;
      return <CalendarSeries<String>>[
        for (final value in answer)
          value.copyWith(rule: OpaqueRule(innerOf(value.rule))),
      ];
    }
    return answer;
  }

  /// The series call of a read of the days [a] to [b] on [zone]'s clock,
  /// answered as [readDays] answers the entries call: what
  /// [seriesSnapshotOf] the days gives when it is sent, or when the read is
  /// served.
  Future<List<CalendarSeries<String>>> readSeriesDays(
    int a,
    int b,
    Location zone,
  ) {
    final read = _readFor(a, b, zone, ReadCall.series);
    final answer = seriesSnapshotOf(a, b, zone);
    if (_answersWithin()) {
      run.log(
        "  source.readSeries($a..$b on ${zone.name}) answers within "
        "the call",
      );
      run.count("path:series-answered-within");
      return SynchronousFuture<List<CalendarSeries<String>>>(answer);
    }
    read
      ..series = answer
      ..open.add(ReadCall.series);
    _open(read);
    run.log("  source.readSeries($a..$b on ${zone.name}) epoch ${run.epoch}");
    return read.seriesCompleter.future;
  }

  /// The series writes the store sent that the run has not yet matched to
  /// the store call that sent them, in order.
  final List<PendingWrite> unmatchedSeriesWrites = <PendingWrite>[];

  /// A series write, held as an entry write is: applied and answered
  /// within the call now and then, and otherwise held in [writes].
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    run.log(
      "  source.writeSeries(${[for (final value in write.series) value.id]}, "
      "removed ${[for (final value in write.removed) value.id]}, "
      "${write.detached.length} detached)",
    );
    inCall = true;
    try {
      final pending = _add(PendingWrite(WriteKind.series, seriesWrite: write));
      unmatchedSeriesWrites.add(pending);
      if (lastWriteSync) {
        pending.answeredWithin = true;
        return SynchronousFuture<CalendarZonedSeriesSourceWrite<String>>(
          pending.seriesResult!,
        );
      }
      return pending.seriesCompleter.future;
    } finally {
      inCall = false;
    }
  }

  /// Announces a change of the availability of the days [first] to [last]
  /// on a zone's clock or the device's, each day a store's date may reach
  /// on another clock included, or of every day where they are null.
  void announceAvailability(int? first, int? last) {
    if (run.dropAnnouncements || run.streamMode == 2) {
      return;
    }
    if (first == null || last == null) {
      announcements.add(
        Queued.change(const CalendarAvailabilityChanged<String>()),
      );
      return;
    }
    final zone = run.options.zonedSource && run.rng.nextDouble() < 0.9
        ? run.randomSourceZone()
        : null;
    final from = CalendarDates.dateOfDayNumber(first);
    final to = CalendarDates.dateOfDayNumber(last);
    announcements.add(
      Queued.change(
        zone == null
            ? CalendarAvailabilityDaysChanged<String>(from, to)
            : CalendarZonedAvailabilityDaysChanged<String>(
                from,
                to,
                zone: zone,
              ),
      ),
    );
  }

  /// Whether the last write answered within its call.
  bool lastWriteSync = false;

  /// The answer of the last write answered within its call.
  CalendarEntry<String>? lastSyncResult;

  PendingWrite _add(PendingWrite write) {
    writeCalls++;
    lastWriteSync = false;
    if (run.options.syncAnswers && run.rng.nextDouble() < 0.25) {
      apply(write);
      if (write.applyFailure == null) {
        lastWriteSync = true;
        lastSyncResult = write.result;
        run.log(
          "  ... answered within the call: "
          "${write.result ?? write.seriesResult}",
        );
        run.count("path:write-answered-within");
        return write;
      }
    }
    run.sends[write] = run.sendCount++;
    writes.add(write);
    if (run.rng.nextDouble() < 0.15) {
      apply(write);
    }
    return write;
  }

  Future<CalendarEntry<String>> _entryFuture(PendingWrite write) {
    if (lastWriteSync) {
      return SynchronousFuture<CalendarEntry<String>>(write.result!);
    }
    return write.entryCompleter.future;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    run.log("  source.create(${draft.title})");
    inCall = true;
    try {
      return _entryFuture(_add(PendingWrite(WriteKind.create, entry: draft)));
    } finally {
      inCall = false;
    }
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    run.log("  source.replace($entry)");
    inCall = true;
    try {
      return _entryFuture(
        _add(PendingWrite(WriteKind.replace, entry: entry, id: entry.id)),
      );
    } finally {
      inCall = false;
    }
  }

  @override
  Future<void> delete(String id) {
    run.log("  source.delete($id)");
    inCall = true;
    try {
      final write = _add(PendingWrite(WriteKind.delete, id: id));
      if (lastWriteSync) {
        return SynchronousFuture<void>(null);
      }
      return write.voidCompleter.future;
    } finally {
      inCall = false;
    }
  }

  /// [entry] as the source stores it: now and then retitled, and over a
  /// zoned source now and then in another zone, at the same instants and
  /// dates.
  CalendarEntry<String> _normalized(CalendarEntry<String> entry) {
    var stored = entry;
    if (run.rng.nextDouble() < 0.2) {
      stored = stored.copyWith(title: entry.title == "A" ? "B" : "A");
    }
    if (run.options.zonedSource && run.rng.nextDouble() < 0.3) {
      run.count("path:answered-in-another-zone");
      stored = zonedEntryOf(stored, run.randomSourceZone());
    }
    return stored;
  }

  void apply(PendingWrite write) {
    if (write.applied) {
      return;
    }
    write.applied = true;
    switch (write.kind) {
      case WriteKind.create:
        final id = "s${nextId++}";
        final entry = _normalized(write.entry!.copyWith(id: id));
        stored[id] = entry;
        write.result = entry;
        run.log("  source applies create -> $entry");
        announce(null, entry, own: true);
      case WriteKind.replace:
        final id = write.id!;
        final old = stored[id];
        if (old == null) {
          write.applyFailure = SourceFailure(-1);
          run.log("  source applies replace $id: gone");
          return;
        }
        final entry = _normalized(write.entry!);
        stored[id] = entry;
        write.result = entry;
        run.log("  source applies replace -> $entry");
        announce(old, entry, own: true);
      case WriteKind.delete:
        final old = stored.remove(write.id!);
        run.log("  source applies delete ${write.id}");
        if (old != null) {
          announce(old, null, own: true);
        }
      case WriteKind.series:
        _applySeries(write);
    }
  }

  /// Stores a series write whole, or fails it, storing nothing, where it
  /// names a series the source no longer holds: each series it sends with
  /// no id under a new one, now and then retitled, each it removes gone,
  /// and each entry it detaches as a plain entry of a new id.
  void _applySeries(PendingWrite write) {
    final sent = write.seriesWrite!;
    for (final value in <CalendarSeries<String>>[
      ...sent.series,
      ...sent.removed,
    ]) {
      if (value.id != null && !series.containsKey(value.id)) {
        write.applyFailure = SourceFailure(-1);
        run.log("  source applies series write: ${value.id} gone");
        return;
      }
    }
    final answered = <CalendarSeries<String>>[];
    for (final value in sent.series) {
      final id = value.id ?? "r${nextSeriesId++}";
      var held = value.id == null ? value.copyWith(id: id) : value;
      if (run.rng.nextDouble() < 0.2) {
        run.count("path:series-answer-differs");
        held = held.copyWith(title: held.title == "A" ? "B" : "A");
      }
      final old = series[id];
      series[id] = held;
      answered.add(held);
      announceSeries(old, held, own: true);
    }
    for (final value in sent.removed) {
      final old = series.remove(value.id)!;
      announceSeries(old, null, own: true);
    }
    final detached = <CalendarEntry<String>>[];
    for (final entry in sent.detached) {
      run.count("path:series-detached");
      final id = "s${nextId++}";
      final held = _normalized(
        CalendarEntry<String>(
          id: id,
          start: entry.start,
          end: entry.end,
          isAllDay: entry.isAllDay,
          title: entry.title,
          color: entry.color,
          payload: entry.payload,
          resources: entry.resources,
        ),
      );
      stored[id] = held;
      detached.add(held);
      announce(null, held, own: true);
    }
    write.seriesResult = CalendarZonedSeriesSourceWrite<String>(
      series: answered,
      removed: sent.removed,
      detached: detached,
    );
    run.log("  source applies series write -> ${write.seriesResult!.series}");
  }

  /// Announces a change of the series [old] to [value], one of them null
  /// for a series put or removed whole.
  void announceSeries(
    CalendarSeries<String>? old,
    CalendarSeries<String>? value, {
    bool own = false,
  }) {
    _announce(
      value == null
          ? CalendarSeriesRemoved<String>(old!.id!)
          : CalendarSeriesPut<String>(value),
      <CalendarEntry<String>>[
        for (final changed in <CalendarSeries<String>>[?old, ?value])
          ...run.occurrencesOf(changed),
      ],
      own: own,
    );
  }

  void announce(
    CalendarEntry<String>? old,
    CalendarEntry<String>? entry, {
    bool own = false,
  }) {
    _announce(
      entry == null
          ? CalendarEntryRemoved<String>(old!.id!)
          : CalendarEntryPut<String>(entry),
      <CalendarEntry<String>>[?old, ?entry],
      own: own,
    );
  }

  /// Announces a change: as [direct], the change of what changed, or as a
  /// change of the days [spanned] covers on a zone's clock or the
  /// device's, of all, or a stream error.
  void _announce(
    CalendarSourceChange<String> direct,
    List<CalendarEntry<String>> spanned, {
    bool own = false,
  }) {
    if (run.dropAnnouncements ||
        run.streamMode == 2 ||
        (own && run.streamMode == 3)) {
      return;
    }
    var r = run.rng.nextDouble();
    final within =
        own &&
        inCall &&
        run.options.announceWithin &&
        announcements.isEmpty &&
        run.rng.nextDouble() < 0.6;
    final queuedBefore = announcements.length;
    if (run.streamMode == 1 || run.streamMode == 3) {
      // Mostly changes of days: a change of all marks every day changed,
      // which would hide a stale day from the end-of-run check.
      r = r < 0.92 ? 0.70 : (r < 0.96 ? 0.90 : 0.99);
    }
    if (r < 0.70) {
      announcements.add(Queued.change(direct));
    } else if (r < 0.86 && spanned.isEmpty) {
      announcements.add(Queued.change(const CalendarAllChanged<String>()));
    } else if (r < 0.86) {
      // A zoned source names its days on a zone's clock; a change of device
      // days, which a store over one takes as every day changed, is rare.
      final zone = run.options.zonedSource && run.rng.nextDouble() < 0.9
          ? run.randomSourceZone()
          : null;
      var first = 1 << 30;
      var last = -(1 << 30);
      for (final e in spanned) {
        final onClock = zone == null ? deviceEntryOf(e) : zonedEntryOf(e, zone);
        first = min(first, CalendarDates.dayNumber(onClock.start));
        last = max(
          last,
          CalendarDates.lastDayNumberOf(onClock.start, onClock.end),
        );
      }
      announcements.add(
        Queued.change(
          zone == null
              ? CalendarDaysChanged<String>(
                  CalendarDates.dateOfDayNumber(first),
                  CalendarDates.dateOfDayNumber(last),
                )
              : CalendarZonedDaysChanged<String>(
                  CalendarDates.dateOfDayNumber(first),
                  CalendarDates.dateOfDayNumber(last),
                  zone: zone,
                ),
        ),
      );
    } else if (r < 0.94) {
      announcements.add(Queued.change(const CalendarAllChanged<String>()));
    } else {
      announcements.add(Queued.error());
    }
    if (within && announcements.length == queuedBefore + 1) {
      final queued = announcements.removeLast();
      run.log("  announced within the write call");
      run.count("path:announced-within");
      if (queued.error) {
        run.changes.addError(SourceFailure(0));
      } else {
        run.changes.add(queued.change!);
      }
    }
  }
}

/// A [FuzzSource] that answers its availability with each read, on the
/// device's clock.
class AvailabilityFuzzSource extends FuzzSource
    implements CalendarAvailabilitySource {
  AvailabilityFuzzSource(super.run);

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
    return readAvailabilityDays(
      CalendarDates.dayNumber(first),
      CalendarDates.dayNumber(last),
      null,
    );
  }
}

/// [source] as a [CalendarZonedDataSource]: each read of the store's days
/// on its zone's clock, its writes as [source]'s.
class ZonedFuzzSource implements CalendarZonedDataSource<String> {
  ZonedFuzzSource(this.source);

  final FuzzSource source;

  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    return source.readDays(
      CalendarDates.dayNumber(read.first),
      CalendarDates.dayNumber(read.last),
      read.zone,
    );
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    return source.create(draft);
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return source.replace(entry);
  }

  @override
  Future<void> delete(String id) {
    return source.delete(id);
  }
}

/// The availability call of a [ZonedFuzzSource]'s reads.
mixin ZonedAvailability on ZonedFuzzSource
    implements CalendarZonedAvailabilitySource {
  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
    return source.readAvailabilityDays(
      CalendarDates.dayNumber(read.first),
      CalendarDates.dayNumber(read.last),
      read.zone,
    );
  }
}

/// The series of a [ZonedFuzzSource]: each read's series call and the
/// store's series writes, every occurrence booked as the series is stored.
mixin ZonedSeries on ZonedFuzzSource
    implements CalendarZonedSeriesSource<String> {
  @override
  Future<List<CalendarSeries<String>>> readSeries(CalendarZonedRead read) {
    return source.readSeriesDays(
      CalendarDates.dayNumber(read.first),
      CalendarDates.dayNumber(read.last),
      read.zone,
    );
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    return source.writeSeries(write);
  }

  @override
  int? get rollingHorizonDays {
    return null;
  }
}

/// A [ZonedFuzzSource] that answers its availability with each read.
class ZonedAvailabilityFuzzSource = ZonedFuzzSource with ZonedAvailability;

/// A [ZonedFuzzSource] that holds series.
class ZonedSeriesFuzzSource = ZonedFuzzSource with ZonedSeries;

/// A [ZonedFuzzSource] that holds series and answers its availability.
class ZonedAvailabilitySeriesFuzzSource = ZonedFuzzSource
    with ZonedAvailability, ZonedSeries;

/// [source] as the zoned source its run's options make it: answering its
/// availability where [FuzzOptions.availability], and holding series where
/// [FuzzOptions.series].
ZonedFuzzSource zonedSourceOf(FuzzSource source) {
  final options = source.run.options;
  if (options.series) {
    return options.availability
        ? ZonedAvailabilitySeriesFuzzSource(source)
        : ZonedSeriesFuzzSource(source);
  }
  return options.availability
      ? ZonedAvailabilityFuzzSource(source)
      : ZonedFuzzSource(source);
}

class MicrotaskQueue {
  final Queue<void Function()> queue = Queue<void Function()>();
  final List<Object> uncaught = <Object>[];
  late final Zone zone;

  /// Runs every queued microtask, those they queue included, calling
  /// [before] and [after] around each.
  void drain({void Function()? before, void Function()? after}) {
    var n = 0;
    while (queue.isNotEmpty) {
      if (++n > 1000000) {
        throw StateError("microtask storm");
      }
      before?.call();
      queue.removeFirst()();
      after?.call();
    }
  }
}

class StoreSnapshot {
  StoreSnapshot(
    this.entries,
    this.status,
    this.error,
    this.read,
    this.failed,
    this.marker,
  );

  final List<CalendarShownEntry<String>> entries;
  final CalendarLoadStatus status;
  final Object? error;
  final List<bool> read;
  final List<bool> failed;
  final List<bool> marker;

  bool sameAs(StoreSnapshot other) {
    return listEquals(entries, other.entries) &&
        status == other.status &&
        identical(error, other.error) &&
        listEquals(read, other.read) &&
        listEquals(failed, other.failed) &&
        listEquals(marker, other.marker);
  }
}

class FuzzOptions {
  const FuzzOptions({
    this.dropAnnouncements = false,
    this.otherClients = true,
    this.allowDispose = true,
    this.allowZones = true,
    this.readFailures = true,
    this.writeFailures = true,
    this.steps = 90,
    this.streamMode,
    this.focus = false,
    this.syncAnswers = false,
    this.lateServe = false,
    this.announceWithin = false,
    this.zoneFocus = false,
    this.zonedSource = false,
    this.availability = false,
    this.series = false,
    this.opaqueSeries = false,
    this.skipSnaps = false,
    this.farBlock = false,
  }) : assert(!series || zonedSource, "A series source is zoned"),
       assert(!opaqueSeries || series, "Opaque series are a source's series"),
       assert(!farBlock || series, "A far block holds a source's series");

  /// Whether the run first reads, through one prefetch answered before its
  /// first step, seven days past every block of 32 days holding a day its
  /// calls and checks name, which none of them names again, so a value a
  /// series read owes stays pending there.
  final bool farBlock;

  /// Whether the series source answers, on half its series reads, each
  /// series as a new value of an [OpaqueRule], which equals no value
  /// before it.
  final bool opaqueSeries;

  /// Whether one call in three into a store not disposed runs with no
  /// snapshot before it and no check after it, so a call after it starts
  /// on what that call left underived.
  final bool skipSnaps;

  /// Whether the source, a zoned one, holds series, which other clients
  /// put, change and remove, and the store writes by scope
  /// (`createSeries`, `updateOccurrences`, `deleteOccurrences`) and by
  /// occurrence (`update`, `requestMove` and `requestDelete` of an
  /// occurrence's id).
  final bool series;

  /// Whether the source answers a room's and the calendar's availability
  /// with each read ([AvailabilityFuzzSource], [ZonedAvailabilityFuzzSource]),
  /// which other clients change by the day or whole.
  final bool availability;

  /// Whether the store is a [CachingCalendarStore.zoned] over the source as
  /// a [ZonedFuzzSource], its zone never null, the source holding its
  /// entries in `TZDateTime`s of the non-null [fuzzZones] and answering
  /// some in another zone than it was given them in.
  final bool zonedSource;

  /// Whether a read may be served, its snapshot taken, at any moment
  /// between its send and its answer, not only at its send.
  final bool lateServe;

  /// Whether an own write's announcement may arrive within the store's
  /// write call, before the source answers.
  final bool announceWithin;

  /// Whether every run changes zones, more often, from any first zone.
  final bool zoneFocus;

  /// Whether the source answers some reads and writes within the call.
  final bool syncAnswers;

  /// Weights that favour writes racing reads sent since.
  final bool focus;

  final int? streamMode;

  final bool dropAnnouncements;
  final bool otherClients;
  final bool allowDispose;
  final bool allowZones;
  final bool readFailures;
  final bool writeFailures;
  final int steps;
}

final List<DateTime> _bases = <DateTime>[
  DateTime(2026, 3, 4),
  DateTime(2026, 3, 31),
  DateTime(2026, 10, 28),
  DateTime(2026, 6, 10),
];

List<Location?> fuzzZones() {
  ensureZones();
  return <Location?>[
    null,
    tz.getLocation("America/Havana"),
    tz.getLocation("America/Santiago"),
    tz.getLocation("Asia/Tokyo"),
    tz.getLocation("Pacific/Kiritimati"),
  ];
}

class FuzzRun {
  FuzzRun(this.seed, this.factory, this.options)
    : rng = Random(seed),
      dropAnnouncements = options.dropAnnouncements;

  final int seed;
  final StoreFactory factory;
  final FuzzOptions options;
  final Random rng;
  final bool dropAnnouncements;

  /// 0: every source change announced, mostly as puts and removals; 1: every
  /// change announced as a change of days, of all, or a stream error; 2: a
  /// single writer, this store, and no announcement; 3: as 1 for other
  /// clients' changes, and none for this store's own writes.
  int streamMode = 0;
  final List<String> trace = <String>[];
  final List<Problem> problems = <Problem>[];
  final Map<String, int> counts = <String, int>{};

  late final FuzzSource source = options.availability
      ? AvailabilityFuzzSource(this)
      : FuzzSource(this);
  late final CalendarStore<String> store;
  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>.broadcast(sync: true);
  final MicrotaskQueue micro = MicrotaskQueue();
  int epoch = 0;
  Location? zone;
  late List<Location?> zones;
  int readAhead = 0;
  bool zoneChanges = false;
  bool disposed = false;
  int notifications = 0;
  bool anyReadFailed = false;
  int? shownFirst;
  int? shownLast;
  late int u0;
  int uCount = 10;
  bool tight = false;

  /// The writes in flight by the id they name, each with what it shows
  /// meanwhile, and its record, until which ends it is in flight.
  final Map<String, InFlight> inFlight = <String, InFlight>{};

  /// The store's series writes not yet matched to the source write they
  /// sent, each with the id of the series it names, or else the payload of
  /// the series it creates, which no other create's has, and the [epoch]
  /// of its call.
  final List<UnsentSeriesWrite> unsentSeries = <UnsentSeriesWrite>[];

  /// The series locks by series id, each with the occurrence the write
  /// holding it names and that write's record, until which ends it holds.
  final Map<String, ({String named, WriteRecord record})> seriesLocks =
      <String, ({String named, WriteRecord record})>{};

  /// The number of series the store has created, which names the next
  /// one's payload.
  int createdSeries = 0;
  final List<WriteRecord> records = <WriteRecord>[];
  final List<(Future<void>, List<bool>)> refreshes =
      <(Future<void>, List<bool>)>[];
  final Set<String> knownIds = <String>{};
  int step = 0;

  /// Whether the source has answered a read with series of an
  /// [OpaqueRule] ([FuzzOptions.opaqueSeries]).
  bool opaqueAnswered = false;

  /// The series whose last answer the store heard from a read was of an
  /// [OpaqueRule].
  final Set<String> opaqueLast = <String>{};

  /// One count over the sends of reads and writes held in flight and the
  /// applies of reads, and each read's and write's place in it.
  int sendCount = 0;
  final Map<Object, int> sends = Map<Object, int>.identity();

  /// By series id, the applies of the store's reads answering it with an
  /// [OpaqueRule] value, each with its zone epoch and its place in
  /// [sendCount].
  final Map<String, List<({int epoch, int applied})>> opaqueApplied =
      <String, List<({int epoch, int applied})>>{};

  /// The reads whose failure fails a refresh: a refresh's own, and the read
  /// of the shown range a zone change sends while one waits.
  final Set<PendingRead> refreshReads = <PendingRead>{};

  /// The days a failed read of [refreshReads] covered, since which no read
  /// of this zone has answered and no other read of this zone over them has
  /// failed: a changed day among them is left unmarked, its failure told
  /// to the refresh, until a read answers and the store reads it again.
  final Set<int> refreshFailedDays = <int>{};

  int get vFirst {
    return u0 - 3;
  }

  int get vLast {
    return u0 + uCount + 2;
  }

  void log(String line) {
    trace.add(line);
  }

  void problem(String kind, String detail) {
    problems.add(Problem(kind, "step $step: $detail"));
  }

  void count(String key) {
    counts[key] = (counts[key] ?? 0) + 1;
  }

  DateTime date(int day) {
    return CalendarDates.dateOfDayNumber(day);
  }

  void runAll() {
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      problem("reported", "${details.exception}");
    };
    micro.zone = Zone.current.fork(
      specification: ZoneSpecification(
        scheduleMicrotask: (self, parent, zone, f) {
          micro.queue.add(() {
            zone.runGuarded(f);
          });
        },
        handleUncaughtError: (self, parent, zone, error, stack) {
          micro.uncaught.add(error);
          problem("uncaught", "$error\n$stack");
        },
      ),
    );
    try {
      micro.zone.run(_body);
    } finally {
      FlutterError.onError = previousOnError;
    }
  }

  /// A zone a zoned source holds and answers times in.
  Location randomSourceZone() {
    final named = <Location>[for (final zone in fuzzZones()) ?zone];
    return named[rng.nextInt(named.length)];
  }

  /// [randomEntry] as the source holds it: over a zoned source, in
  /// `TZDateTime`s of a zone it holds times in.
  CalendarEntry<String> sourceEntry(String id) {
    final entry = randomEntry(id);
    return options.zonedSource
        ? zonedEntryOf(entry, randomSourceZone())
        : entry;
  }

  void _body() {
    zones = <Location?>[
      for (final zone in fuzzZones())
        if (zone != null || !options.zonedSource) zone,
    ];
    final mode = rng.nextDouble();
    if (options.zonedSource) {
      zone = zones[rng.nextInt(zones.length)];
      zoneChanges = options.zoneFocus || mode > 0.6;
    } else if (options.zoneFocus) {
      zone = zones[rng.nextInt(zones.length)];
      zoneChanges = true;
    } else if (!options.allowZones || mode < 0.4) {
      zone = null;
    } else {
      zone = zones[1 + rng.nextInt(zones.length - 1)];
      zoneChanges = mode > 0.7;
    }
    readAhead = rng.nextInt(3);
    final m = rng.nextDouble();
    streamMode =
        options.streamMode ??
        (m < 0.2 ? 0 : (m < 0.45 ? 1 : (m < 0.65 ? 2 : 3)));
    u0 = CalendarDates.dayNumber(_bases[rng.nextInt(_bases.length)]);
    tight = rng.nextBool();
    if (tight) {
      uCount = 4;
    }
    final initial = tight ? 1 + rng.nextInt(3) : 2 + rng.nextInt(6);
    for (var i = 0; i < initial; i++) {
      final id = "s${source.nextId++}";
      source.stored[id] = sourceEntry(id);
    }
    if (options.series) {
      final count = 1 + rng.nextInt(3);
      for (var i = 0; i < count; i++) {
        final id = "r${source.nextSeriesId++}";
        source.series[id] = randomSeries(id);
      }
    }
    store = factory(source, changes.stream, zone, readAhead);
    store.addListener(() {
      notifications++;
    });
    log(
      "seed $seed zone ${zone?.name} readAhead $readAhead u0 $u0 "
      "zoneChanges $zoneChanges streamMode $streamMode"
      "${options.zonedSource ? " zoned source" : ""}",
    );
    if (options.farBlock) {
      _call("prefetch(${u0 + 64}..${u0 + 70})", () {
        store.prefetch(date(u0 + 64), date(u0 + 70));
      });
      _settleAll();
    }
    for (step = 0; step < options.steps; step++) {
      _randomStep();
      if (problems.length > 20) {
        return;
      }
      if (!disposed && rng.nextDouble() < 0.06) {
        _quiesceAndCheck(isFinal: false);
      }
    }
    if (!disposed) {
      _quiesceAndCheck(isFinal: true);
    } else {
      _settleAll();
    }
    _checkFuturesDone();
    if (!disposed) {
      store.dispose();
      disposed = true;
    }
    micro.drain();
  }

  CalendarEntry<String> randomEntry(String? id) {
    final day = u0 + rng.nextInt(uCount);
    final d = date(day);
    final title = _titles[rng.nextInt(_titles.length)];
    if (rng.nextDouble() < 0.25) {
      final k = 1 + rng.nextInt(3);
      return CalendarEntry<String>(
        id: id,
        start: d,
        end: date(day + k),
        title: title,
        color: _color,
        payload: "p",
        isAllDay: true,
      );
    }
    final minute = 60 * rng.nextInt(24);
    final start = DateTime(d.year, d.month, d.day, 0, minute);
    const lengths = <int>[60, 120, 600, 1440, 1500, 2880];
    final end = start.add(Duration(minutes: lengths[rng.nextInt(6)]));
    return CalendarEntry<String>(
      id: id,
      start: start,
      end: end,
      title: title,
      color: _color,
      payload: "p",
    );
  }

  ({int first, int last}) randomRange({int maxLength = 7}) {
    final length = 1 + rng.nextInt(min(maxLength, uCount));
    final first = u0 + rng.nextInt(uCount - length + 1);
    return (first: first, last: first + length - 1);
  }

  StoreSnapshot snap() {
    final builds = debugOccurrenceBuildCount;
    final shown = store.entriesBetween(date(vFirst), date(vLast));
    if (options.opaqueSeries) {
      if (debugOccurrenceBuildCount != builds) {
        count("path:series-derived-in-read");
      }
      if (opaqueAnswered) {
        for (var d = vFirst; d <= vLast; d++) {
          if (!store.isRead(date(d)) &&
              store.entriesOn(date(d)).any((one) {
                return one.entry.occurrenceKey != null;
              })) {
            count("path:series-open-unread-shown");
            break;
          }
        }
      }
    }
    return StoreSnapshot(
      shown,
      store.status,
      store.loadError,
      <bool>[for (var d = vFirst; d <= vLast; d++) store.isRead(date(d))],
      <bool>[for (var d = vFirst; d <= vLast; d++) store.readFailed(date(d))],
      <bool>[
        for (var d = vFirst; d <= vLast; d++) store.dayHasShownEntries(date(d)),
      ],
    );
  }

  /// Runs [action] as one call into the store and checks the notification
  /// promises and the invariants after it.
  void _call(String name, void Function() action) {
    log("[$step] $name");
    if (options.skipSnaps && !disposed && rng.nextInt(3) == 0) {
      // A caller's own check after the call, as [_refuseDeviceZone]'s,
      // reads this call's notifications.
      notifications = 0;
      final derivations = debugSeriesDerivationCount;
      action();
      if (debugSeriesDerivationCount != derivations &&
          !_readAnswer.hasMatch(name)) {
        count("path:series-derived-by-call");
      }
      micro.drain();
      if (options.series) {
        _matchSeriesWrites();
      }
      return;
    }
    final before = disposed ? null : snap();
    notifications = 0;
    action();
    // The most notifications one call into the store gave: the call's
    // own, with the microtasks it queued; and over a series source each
    // microtask's apart, as a series write waiting on a read or a write
    // resumes in a later microtask, in a call into the store of its own.
    var most = notifications;
    if (options.series) {
      var total = notifications;
      micro.drain(
        before: () {
          notifications = 0;
        },
        after: () {
          total += notifications;
          most = max(most, notifications);
        },
      );
      notifications = total;
      _matchSeriesWrites();
    } else {
      micro.drain();
      most = notifications;
    }
    if (disposed || before == null) {
      if (notifications != 0) {
        problem("notify-after-dispose", name);
      }
      return;
    }
    final after = snap();
    if (most > 1) {
      problem("notify-many", "$name notified $most times in one call");
    }
    if (!after.sameAs(before) && notifications == 0) {
      problem("notify-missing", "$name changed state without notifying");
    }
    if (after.sameAs(before) && notifications > 0) {
      count("notify-extra:${name.split(RegExp(r"[ (]")).first}");
    }
    _checkInvariants();
  }

  /// The names of the calls that answer a read's call.
  static final RegExp _readAnswer = RegExp(
    r"^(read|availability read|series read) .* answers ",
  );

  void _checkInvariants() {
    inFlight.removeWhere((id, write) {
      return write.record.done;
    });
    final first = shownFirst;
    final last = shownLast;
    final status = store.status;
    // A mark may stand on a read day, one the store takes to have changed;
    // the quiesce checks that each marked read day is one.
    if (first == null || last == null) {
      if (status != CalendarLoadStatus.loading) {
        problem("status", "no shown range, status $status");
      }
    } else {
      var unread = false;
      var marked = false;
      for (var d = first; d <= last; d++) {
        if (!store.isRead(date(d))) {
          unread = true;
        }
        if (store.readFailed(date(d))) {
          marked = true;
        }
      }
      final expected = marked
          ? CalendarLoadStatus.failed
          : unread
          ? CalendarLoadStatus.loading
          : CalendarLoadStatus.ready;
      if (status != expected) {
        problem("status", "status $status, expected $expected");
      }
      if ((store.loadError != null) != (status == CalendarLoadStatus.failed)) {
        problem("load-error", "loadError ${store.loadError} status $status");
      }
    }
    final shown = store.entriesBetween(date(vFirst), date(vLast));
    for (final entry in shown) {
      if (entry.pending && !inFlight.containsKey(entry.id)) {
        problem("pending-shown", "${entry.id} shown pending with no write");
      }
    }
    for (final id in knownIds) {
      final pending = store.isPending(id);
      final expected = inFlight.containsKey(id);
      if (pending != expected) {
        problem("is-pending", "$id isPending $pending, expected $expected");
      }
    }
    for (final MapEntry(key: id, value: write) in inFlight.entries) {
      final withId = <CalendarShownEntry<String>>[
        for (final entry in shown)
          if (entry.id == id) entry,
      ];
      CalendarEntry<String>? expected;
      if (write.kind == "move") {
        expected = zonedEntryOf(write.requested!, zone);
      } else {
        expected = store.storedEntry(id);
      }
      // A zone change can move the expected entry past the window's edge,
      // where the window shows none of it.
      if (expected == null || !coversDays(expected, vFirst, vLast)) {
        if (withId.isNotEmpty) {
          problem("pending-entry", "$id shows $withId, expected none");
        }
      } else if (withId.length != 1 ||
          !withId.single.pending ||
          withId.single.entry != expected) {
        problem(
          "pending-entry",
          "$id (${write.kind}) shows $withId, expected $expected pending",
        );
      }
    }
  }

  void _randomStep() {
    final f = this.options.focus;
    final options = <(double, void Function())>[
      (f ? 3 : 8, _show),
      (f ? 8 : 4, _prefetch),
      (f ? 1 : 3, _retry),
      (f ? 8 : 3, _invalidate),
      (f ? 1 : 2, _refresh),
      (f ? 2 : 4, _create),
      (
        f ? 6 : 4,
        () {
          _replace(move: false);
        },
      ),
      (
        f ? 6 : 4,
        () {
          _replace(move: true);
        },
      ),
      (f ? 4 : 3, _delete),
      if (this.options.series) (f ? 6 : 4, _writeSeries),
      if (this.options.otherClients && streamMode != 2) (8, _otherClient),
      if (source.announcements.isNotEmpty) (10, _deliver),
      if (source.reads.isNotEmpty)
        (
          14,
          () {
            _answerRead(mayFail: true);
          },
        ),
      if (source.writes.any((write) {
        return !write.applied;
      }))
        (5, _applyWrite),
      if (source.writes.isNotEmpty)
        (
          8,
          () {
            _answerWrite(mayFail: true);
          },
        ),
      if (zoneChanges) (this.options.zoneFocus ? 6 : 2, _changeZone),
      if (this.options.lateServe && source.reads.isNotEmpty) (6, _serveRead),
      if (this.options.allowDispose && !disposed) (0.15, _dispose),
    ];
    var total = 0.0;
    for (final option in options) {
      total += option.$1;
    }
    var r = rng.nextDouble() * total;
    for (final option in options) {
      r -= option.$1;
      if (r <= 0) {
        option.$2();
        return;
      }
    }
    options.last.$2();
  }

  void _show() {
    final range = randomRange();
    final same = range.first == shownFirst && range.last == shownLast;
    _call("show(${range.first}..${range.last})", () {
      store.show(date(range.first), date(range.last));
      if (!disposed) {
        shownFirst = range.first;
        shownLast = range.last;
      }
    });
    if (disposed) {
      return;
    }
    if (!same) {
      _checkRequested(range.first - readAhead, range.last + readAhead, "show");
    }
  }

  /// After a show, a retry or a refresh: no day of [first] to [last] is
  /// marked, and every unread shown day is under a read in flight.
  void _checkRequested(int first, int last, String name) {
    for (var d = first; d <= last; d++) {
      if (store.readFailed(date(d))) {
        problem("mark-after-request", "$name left day $d marked");
      }
    }
    final sf = shownFirst;
    final sl = shownLast;
    if (sf == null || sl == null) {
      return;
    }
    for (var d = max(first, sf); d <= min(last, sl); d++) {
      if (store.isRead(date(d))) {
        continue;
      }
      final covered = source.reads.any((read) {
        return read.epoch == epoch && read.first <= d && d <= read.last;
      });
      if (!covered) {
        problem("unread-uncovered", "$name left unread day $d with no read");
      }
    }
  }

  void _prefetch() {
    final range = randomRange(maxLength: 10);
    _call("prefetch(${range.first}..${range.last})", () {
      store.prefetch(date(range.first), date(range.last));
    });
  }

  void _retry() {
    if (rng.nextBool()) {
      _call("retry()", () {
        store.retry();
      });
      final sf = shownFirst;
      final sl = shownLast;
      if (!disposed && sf != null && sl != null) {
        _checkRequested(sf - readAhead, sl + readAhead, "retry");
      }
    } else {
      final range = randomRange();
      _call("retry(${range.first}..${range.last})", () {
        store.retry(date(range.first), date(range.last));
      });
      final sf = shownFirst;
      final sl = shownLast;
      if (!disposed) {
        if (sf != null && sl != null) {
          _checkRequested(sf - readAhead, sl + readAhead, "retry");
        }
        _checkRequested(range.first, range.last, "retry(given)");
      }
    }
  }

  void _invalidate() {
    final range = randomRange();
    _call("invalidate(${range.first}..${range.last})", () {
      store.invalidate(date(range.first), date(range.last));
    });
  }

  void _refresh() {
    late Future<void> future;
    final done = <bool>[false];
    final logged = source.readLog.length;
    _call("refresh()", () {
      future = store.refresh();
      future.then(
        (_) {
          done[0] = true;
        },
        onError: (Object error) {
          done[0] = true;
        },
      );
    });
    refreshes.add((future, done));
    if (source.readLog.length > logged) {
      refreshReads.add(source.readLog[logged]);
    }
    final sf = shownFirst;
    final sl = shownLast;
    if (!disposed && sf != null && sl != null) {
      _checkRequested(sf, sl, "refresh");
    }
  }

  WriteRecord _record(String kind, String? id, Future<Object?> future) {
    final record = WriteRecord(kind, id, step);
    records.add(record);
    future.then(
      (value) {
        if (record.done) {
          problem("completed-twice", "$kind $id");
        }
        record.done = true;
        record.value = value;
      },
      onError: (Object error) {
        if (record.done) {
          problem("completed-twice", "$kind $id");
        }
        record.done = true;
        record.error = error;
      },
    );
    return record;
  }

  void _create() {
    final draft = randomEntry(null);
    final calls = source.writeCalls;
    late WriteRecord record;
    _call("create(${draft.title})", () {
      record = _record("create", null, store.create(draft));
    });
    if (source.writeCalls > calls) {
      if (source.lastWriteSync) {
        _checkSyncWrite(record);
      } else {
        source.writes.last.record = record;
      }
    }
    _afterWriteCall(record, calls);
  }

  void _afterWriteCall(WriteRecord record, int calls) {
    if (disposed) {
      record.expectDisposed = true;
      if (source.writeCalls != calls) {
        problem("write-after-dispose-sent", record.kind);
      }
      if (!record.done || record.error is! StateError) {
        problem(
          "write-after-dispose",
          "${record.kind} done ${record.done} error ${record.error}",
        );
      }
    }
  }

  String? _targetId({bool allowPending = true}) {
    if (disposed && rng.nextBool()) {
      return knownIds.isEmpty ? "s1" : knownIds.first;
    }
    final held = <String>{
      for (final entry in store.entriesBetween(date(vFirst), date(vLast)))
        entry.id,
    };
    knownIds.addAll(held);
    knownIds.addAll(source.stored.keys);
    final r = rng.nextDouble();
    if (allowPending && r < 0.1 && inFlight.isNotEmpty) {
      return inFlight.keys.elementAt(rng.nextInt(inFlight.length));
    }
    if (r < 0.15 && source.stored.isNotEmpty) {
      return source.stored.keys.elementAt(rng.nextInt(source.stored.length));
    }
    if (held.isEmpty) {
      return null;
    }
    return held.elementAt(rng.nextInt(held.length));
  }

  void _replace({required bool move}) {
    final id = _targetId();
    if (id == null) {
      return;
    }
    knownIds.add(id);
    final entry = randomEntry(id);
    final kind = move ? "move" : "update";
    if (_seriesIdOf(id) case final seriesId?) {
      _writeOccurrence(id, seriesId, kind, entry);
      return;
    }
    final calls = source.writeCalls;
    final refused = inFlight.containsKey(id);
    late WriteRecord record;
    _call("$kind($entry)", () {
      record = _record(
        kind,
        id,
        move ? store.requestMove(entry) : store.update(entry),
      );
      if (!disposed && !refused && !source.lastWriteSync) {
        inFlight[id] = (
          kind: kind,
          requested: move ? entry : null,
          record: record,
        );
      }
    });
    _afterLockCall(record, calls, refused, id);
  }

  void _afterLockCall(WriteRecord record, int calls, bool refused, String id) {
    if (disposed) {
      _afterWriteCall(record, calls);
      return;
    }
    if (refused) {
      record.expectRefusal = true;
      if (source.writeCalls != calls) {
        problem("refused-write-sent", "${record.kind} $id");
      }
      final error = record.error;
      if (!record.done ||
          error is! CalendarWritePendingException ||
          error.id != id) {
        problem("refusal", "${record.kind} $id: ${record.error}");
      }
      return;
    }
    if (source.writeCalls != calls + 1) {
      problem("write-not-sent", "${record.kind} $id");
      inFlight.remove(id);
      return;
    }
    if (source.lastWriteSync) {
      _checkSyncWrite(record);
      return;
    }
    source.writes.last.record = record;
  }

  void _checkSyncWrite(WriteRecord record) {
    if (!record.done) {
      problem("sync-write-not-completed", "${record.kind} ${record.id}");
      return;
    }
    if (record.kind == "delete") {
      if (record.error != null) {
        problem("write-error", "sync delete failed with ${record.error}");
      }
      return;
    }
    final expected = zonedEntryOf(source.lastSyncResult!, zone);
    if (record.value != expected) {
      problem(
        "write-value",
        "sync ${record.kind} completed with ${record.value ?? record.error}, "
            "expected $expected",
      );
    }
  }

  void _delete() {
    final id = _targetId();
    if (id == null) {
      return;
    }
    knownIds.add(id);
    if (_seriesIdOf(id) case final seriesId?) {
      _writeOccurrence(id, seriesId, "delete", null);
      return;
    }
    final calls = source.writeCalls;
    final refused = inFlight.containsKey(id);
    late WriteRecord record;
    _call("delete($id)", () {
      record = _record("delete", id, store.requestDelete(id));
      if (!disposed && !refused && !source.lastWriteSync) {
        inFlight[id] = (kind: "delete", requested: null, record: record);
      }
    });
    _afterLockCall(record, calls, refused, id);
  }

  /// A change of the source's availability by another client: an
  /// exception of a day set or cleared, announced as a change of the days
  /// around it, or the room's weekly hours or the calendar's limit
  /// changed, announced as a change of every day.
  void _changeAvailability() {
    count("path:availability-changed");
    if (rng.nextDouble() < 0.75) {
      final day = u0 + rng.nextInt(uCount);
      if (source.exceptions.containsKey(day) && rng.nextBool()) {
        source.exceptions.remove(day);
        log("[$step] other client clears the exception of day $day");
      } else {
        final exception = _randomException(day);
        source.exceptions[day] = exception;
        log("[$step] other client sets ${exception.runtimeType} on day $day");
      }
      source.announceAvailability(day - 1, day + 1);
      return;
    }
    if (rng.nextBool()) {
      source.weekly = fuzzWeeklies[rng.nextInt(fuzzWeeklies.length)];
      log("[$step] other client sets the room's weekly hours");
    } else {
      source.calendarLimited = !source.calendarLimited;
      log("[$step] other client limits the calendar ${source.calendarLimited}");
    }
    source.announceAvailability(null, null);
  }

  CalendarDatedHours _randomException(int day) {
    final date = CalendarDates.dateOfDayNumber(day);
    switch (rng.nextInt(3)) {
      case 0:
        return CalendarHoliday(date);
      case 1:
        return CalendarExtraHours(date, <CalendarDayHours>[
          CalendarDayHours(18 * 60, 21 * 60),
        ]);
      default:
        return CalendarTimeOff(
          date,
          hours: <CalendarDayHours>[CalendarDayHours(10 * 60, 12 * 60)],
        );
    }
  }

  void _otherClient() {
    if (options.availability && rng.nextDouble() < 0.3) {
      _changeAvailability();
      return;
    }
    if (options.series && rng.nextDouble() < 0.35) {
      _changeSeries();
      return;
    }
    final r = rng.nextDouble();
    if (r < 0.35 || source.stored.isEmpty) {
      final id = "s${source.nextId++}";
      final entry = sourceEntry(id);
      log("[$step] other client puts new $entry");
      source.stored[id] = entry;
      source.announce(null, entry);
    } else if (r < 0.8) {
      final targets = <String>[
        for (final id in inFlight.keys)
          if (source.stored.containsKey(id)) id,
      ];
      final id = targets.isNotEmpty && rng.nextBool()
          ? targets[rng.nextInt(targets.length)]
          : source.stored.keys.elementAt(rng.nextInt(source.stored.length));
      final old = source.stored[id]!;
      final entry = rng.nextBool()
          ? sourceEntry(id)
          : old.copyWith(title: old.title == "A" ? "B" : "A");
      log("[$step] other client puts $entry");
      source.stored[id] = entry;
      source.announce(old, entry);
    } else {
      final id = source.stored.keys.elementAt(
        rng.nextInt(source.stored.length),
      );
      final old = source.stored.remove(id)!;
      log("[$step] other client removes $id");
      source.announce(old, null);
    }
  }

  void _deliver() {
    final queued = source.announcements.removeFirst();
    final change = queued.change;
    final name = queued.error
        ? "announce error"
        : switch (change!) {
            CalendarEntryPut<String>(:final entry) => "announce put $entry",
            CalendarEntryRemoved<String>(:final id) => "announce removed $id",
            CalendarDaysChanged<String>(:final first, :final last) =>
              "announce days "
                  "${CalendarDates.dayNumber(first)}.."
                  "${CalendarDates.dayNumber(last)}",
            CalendarAllChanged<String>() => "announce all",
            _ => "announce $change",
          };
    _call(name, () {
      if (queued.error) {
        changes.addError(SourceFailure(0));
      } else {
        changes.add(change!);
      }
    });
  }

  /// Serves a read in flight now: its answer becomes what the source holds
  /// on its days at this moment.
  void _serveRead() {
    final read = source.reads[rng.nextInt(source.reads.length)];
    _serve(read);
    log("[$step] source serves read ${read.first}..${read.last} now");
  }

  /// Makes what [read]'s open calls answer what the source holds on its
  /// days now.
  void _serve(PendingRead read) {
    if (read.open.contains(ReadCall.entries)) {
      final served = source.snapshotOf(read.first, read.last, read.zone);
      if (!listEquals(served, read.snapshot)) {
        count("path:late-serve-changed");
      }
      read.snapshot = served;
    }
    if (read.open.contains(ReadCall.availability)) {
      read.availability = source.availabilityOf(read.first, read.last);
    }
    if (read.open.contains(ReadCall.series)) {
      read.series = source.seriesSnapshotOf(read.first, read.last, read.zone!);
    }
  }

  /// Answers or fails one open call of a read in flight: the store takes
  /// the read to have finished at the first failure of a call, or once
  /// every call it sent has answered, when the read's days are checked.
  void _answerRead({required bool mayFail}) {
    final read = source.reads[rng.nextInt(source.reads.length)];
    final kind = read.open.length == 1
        ? read.open.single
        : read.open.elementAt(rng.nextInt(read.open.length));
    if (options.lateServe && rng.nextBool()) {
      _serve(read);
      log("[$step] source serves read ${read.first}..${read.last} at answer");
    }
    read.open.remove(kind);
    if (!read.isOpen) {
      source.reads.remove(read);
    }
    final call = switch (kind) {
      ReadCall.entries => "read",
      ReadCall.availability => "availability read",
      ReadCall.series => "series read",
    };
    final fail = mayFail && options.readFailures && rng.nextDouble() < 0.2;
    final stale = read.epoch != epoch;
    final othersInFlight = source.reads.any((other) {
      return other != read && other.epoch == epoch;
    });
    if (fail) {
      final failure = SourceFailure(step);
      final finished = read.failed;
      read.failed = true;
      _call("$call ${read.first}..${read.last} fails", () {
        switch (kind) {
          case ReadCall.entries:
            read.completer.completeError(failure);
          case ReadCall.availability:
            read.availabilityCompleter.completeError(failure);
          case ReadCall.series:
            read.seriesCompleter.completeError(failure);
        }
      });
      if (finished) {
        return;
      }
      anyReadFailed = anyReadFailed || !stale;
      if (!stale) {
        final days = <int>[for (var d = read.first; d <= read.last; d++) d];
        if (refreshReads.contains(read)) {
          refreshFailedDays.addAll(days);
        } else {
          refreshFailedDays.removeAll(days);
        }
      }
      if (!disposed && !stale && _readsStoreDays && !othersInFlight) {
        for (var d = read.first; d <= read.last; d++) {
          if (!store.isRead(date(d)) && !store.readFailed(date(d))) {
            problem("failure-unmarked", "day $d of a failed read not marked");
          }
        }
      }
    } else {
      final unreadBefore = <int>{
        if (!disposed)
          for (var d = read.first; d <= read.last; d++)
            if (!store.isRead(date(d))) d,
      };
      final answer = switch (kind) {
        ReadCall.entries => "${read.snapshot.length}",
        ReadCall.availability => "availability",
        ReadCall.series => "${[for (final value in read.series) value.id]}",
      };
      if (kind == ReadCall.series && options.opaqueSeries && !stale) {
        _noteOpaqueAnswer(read);
      }
      final superseded = debugSupersededValueCount;
      _call("$call ${read.first}..${read.last} answers $answer", () {
        switch (kind) {
          case ReadCall.entries:
            read.completer.complete(
              List<CalendarEntry<String>>.of(read.snapshot),
            );
          case ReadCall.availability:
            read.availabilityCompleter.complete(read.availability);
          case ReadCall.series:
            read.seriesCompleter.complete(
              List<CalendarSeries<String>>.of(read.series),
            );
        }
      });
      if (read.failed) {
        return;
      }
      if (read.isOpen) {
        count("path:read-awaits-its-other-call");
        return;
      }
      if (options.opaqueSeries && !stale) {
        if (read.supersedesTwice && debugSupersededValueCount > superseded) {
          count("path:series-superseded-twice");
        }
        _noteOpaqueApplied(read);
      }
      if (!stale) {
        refreshFailedDays.clear();
      }
      if (!disposed && !stale && _readsStoreDays) {
        for (var d = read.first; d <= read.last; d++) {
          // A read day this read does not fill, as one a later read filled,
          // keeps its mark; an unread one it fills ends it.
          if (!store.isRead(date(d)) ||
              (unreadBefore.contains(d) && store.readFailed(date(d)))) {
            problem("answer-unfilled", "day $d of an answered read unread");
          }
        }
      }
    }
  }

  /// Whether a read's days are the store's days: those of a read on the
  /// device's clock where the store has no zone, and those of every read
  /// of a zoned source, which asks the store's days on its zone's clock.
  bool get _readsStoreDays {
    return zone == null || options.zonedSource;
  }

  void _applyWrite() {
    final unapplied = <PendingWrite>[
      for (final write in source.writes)
        if (!write.applied) write,
    ];
    final write = unapplied[rng.nextInt(unapplied.length)];
    log("[$step] source applies a ${write.kind.name}");
    source.apply(write);
  }

  void _answerWrite({required bool mayFail}) {
    final write = source.writes.removeAt(rng.nextInt(source.writes.length));
    final fail =
        mayFail &&
        options.writeFailures &&
        !write.applied &&
        rng.nextDouble() < 0.15;
    Object? error;
    if (fail) {
      error = SourceFailure(step);
    } else {
      source.apply(write);
      error = write.applyFailure;
    }
    final lockId = write.kind == WriteKind.create ? null : write.id;
    _call("${write.kind.name} ${write.id} answers "
        "${error ?? write.result ?? write.seriesResult?.series}", () {
      write.complete(error);
      if (lockId != null) {
        inFlight.remove(lockId);
      }
    });
    // A series write's record is matched to it as the call that sent it
    // ends ([_matchSeriesWrites]), so it has one by now.
    final matched = write.record;
    if (matched == null) {
      problem("harness", "write with no record");
      return;
    }
    if (write.kind == WriteKind.series) {
      _checkSeriesAnswer(write, matched, error);
      return;
    }
    final record = matched;
    record.answered = true;
    if (!record.done) {
      problem("write-not-completed", "${record.kind} ${record.id}");
      return;
    }
    if (error != null) {
      if (!identical(record.error, error)) {
        problem(
          "write-error",
          "${record.kind} ${record.id} failed with ${record.error}, "
              "expected $error",
        );
      }
    } else if (write.kind == WriteKind.delete) {
      if (record.error != null) {
        problem("write-error", "delete failed with ${record.error}");
      }
    } else {
      final expected = zonedEntryOf(write.result!, zone);
      if (record.value != expected) {
        problem(
          "write-value",
          "${record.kind} completed with ${record.value ?? record.error}, "
              "expected $expected",
        );
      }
    }
  }

  void _changeZone() {
    if (options.zonedSource && !disposed && rng.nextDouble() < 0.1) {
      _refuseDeviceZone();
      return;
    }
    final next = zones[rng.nextInt(zones.length)];
    if (next == zone) {
      return;
    }
    // A refresh waiting on a read of this zone passes its wait to the read
    // of the shown range the change sends first.
    final waiting = source.reads.any((read) {
      return read.epoch == epoch && refreshReads.contains(read);
    });
    epoch++;
    final previous = zone;
    zone = next;
    if (inFlight.isNotEmpty || source.writes.isNotEmpty) {
      count("path:zone-change-with-writes");
    }
    final logged = source.readLog.length;
    _call("zone ${previous?.name} -> ${next?.name}", () {
      store.zone = next;
    });
    refreshFailedDays.clear();
    if (waiting && !disposed && source.readLog.length > logged) {
      refreshReads.add(source.readLog[logged]);
    }
  }

  /// Sets a zoned store's zone to null, the device's clock, which it refuses
  /// with an [ArgumentError], changing and notifying nothing.
  void _refuseDeviceZone() {
    Object? error;
    _call("zone ${zone?.name} -> null, refused", () {
      try {
        store.zone = null;
      } on ArgumentError catch (thrown) {
        error = thrown;
      }
    });
    count("path:device-zone-refused");
    if (error == null) {
      problem("device-zone-taken", "a zoned store took a null zone");
    }
    if (notifications != 0) {
      problem("device-zone-notified", "the refused zone notified");
    }
    if (store.zone != zone) {
      problem("device-zone-changed", "zone ${store.zone?.name}");
    }
  }

  void _dispose() {
    log("[$step] dispose");
    store.dispose();
    disposed = true;
    inFlight.clear();
  }

  /// Answers everything in flight, successfully, until nothing is.
  void _settleAll() {
    for (var i = 0; ; i++) {
      if (i > 4000) {
        problem("endless", "still in flight after $i answers");
        return;
      }
      final choices = <void Function()>[
        if (source.announcements.isNotEmpty) _deliver,
        if (source.reads.isNotEmpty)
          () {
            _answerRead(mayFail: false);
          },
        if (source.writes.isNotEmpty)
          () {
            _answerWrite(mayFail: false);
          },
      ];
      if (choices.isEmpty) {
        return;
      }
      choices[rng.nextInt(choices.length)]();
    }
  }

  List<CalendarEntry<String>> expectedOn(int day) {
    final expected = <CalendarEntry<String>>[
      for (final entry in <CalendarEntry<String>>[
        ...source.stored.values,
        for (final value in source.series.values) ...occurrencesOf(value),
      ])
        if (coversDays(zonedEntryOf(entry, zone), day, day))
          zonedEntryOf(entry, zone),
    ];
    expected.sort(compareCalendarEntries);
    return expected;
  }

  /// The instants, in milliseconds since the epoch, that [availability]
  /// leaves open from [from] to [to], both on the store's clock, merged:
  /// all of them where it is null, as it limits nothing.
  List<(int, int)> _openOf(
    CalendarAvailability? availability,
    DateTime from,
    DateTime to,
  ) {
    final start = from.millisecondsSinceEpoch;
    final end = to.millisecondsSinceEpoch;
    if (availability == null) {
      return <(int, int)>[(start, end)];
    }
    final open = <(int, int)>[];
    final first = CalendarDates.dayNumber(from) - 1;
    final last = CalendarDates.dayNumber(to) + 1;
    for (var d = first; d <= last; d++) {
      final day = CalendarDates.dateOfDayNumber(d, zone: zone);
      for (final range in availability.rangesOn(day)) {
        final a = max(start, range.start.millisecondsSinceEpoch);
        final b = min(end, range.end.millisecondsSinceEpoch);
        if (a < b) {
          open.add((a, b));
        }
      }
    }
    return _merged(open);
  }

  /// [open] sorted, each two that overlap or touch joined.
  static List<(int, int)> _merged(List<(int, int)> open) {
    final sorted = List<(int, int)>.of(open)
      ..sort((a, b) {
        return a.$1.compareTo(b.$1);
      });
    final merged = <(int, int)>[];
    for (final (a, b) in sorted) {
      if (merged.isNotEmpty && merged.last.$2 >= a) {
        final (first, end) = merged.removeLast();
        merged.add((first, max(end, b)));
      } else {
        merged.add((a, b));
      }
    }
    return merged;
  }

  /// How the availability the store holds over the read day [day] differs
  /// from what the source holds now, or null where it does not:
  /// "unknown" where a stretch over it is of unknown availability, and
  /// otherwise where a stretch leaves the day uncovered or the room's or
  /// the calendar's open instants differ.
  String? availabilityDiffOn(int day) {
    final from = CalendarDates.dateOfDayNumber(day, zone: zone);
    final to = CalendarDates.dateOfDayNumber(day + 1, zone: zone);
    final room = <(int, int)>[];
    final calendar = <(int, int)>[];
    var unknown = false;
    var covered = from.millisecondsSinceEpoch;
    var gap = false;
    store.visitAvailability(from, to, (availability, stretchFrom, stretchTo) {
      if (stretchFrom.millisecondsSinceEpoch != covered) {
        gap = true;
      }
      covered = stretchTo.millisecondsSinceEpoch;
      if (availability == null) {
        unknown = true;
        return false;
      }
      room.addAll(
        _openOf(
          availability.resources[FuzzSource.room],
          stretchFrom,
          stretchTo,
        ),
      );
      calendar.addAll(_openOf(availability.calendar, stretchFrom, stretchTo));
      return false;
    });
    if (unknown) {
      return "unknown";
    }
    if (gap || covered != to.millisecondsSinceEpoch) {
      return "a stretch leaves day $day uncovered";
    }
    final now = source.availabilityOf();
    final expectedRoom = _openOf(now.resources[FuzzSource.room], from, to);
    final expectedCalendar = _openOf(now.calendar, from, to);
    final heldRoom = _merged(room);
    final heldCalendar = _merged(calendar);
    if (listEquals(heldRoom, expectedRoom) &&
        listEquals(heldCalendar, expectedCalendar)) {
      return null;
    }
    return "room $heldRoom, source $expectedRoom; calendar $heldCalendar, "
        "source $expectedCalendar";
  }

  List<CalendarEntry<String>> heldOn(int day) {
    return <CalendarEntry<String>>[
      for (final entry in store.entriesOn(date(day))) entry.entry,
    ];
  }

  void _quiesceAndCheck({required bool isFinal}) {
    log("[$step] quiesce${isFinal ? " (final)" : ""}");
    _settleAll();
    if (disposed) {
      return;
    }
    final sf = shownFirst;
    final sl = shownLast;
    if (sf != null &&
        sl != null &&
        store.status == CalendarLoadStatus.loading) {
      problem("stuck-loading", "status loading with nothing in flight");
    }
    // A read day whose entries differ from the source's, or marked
    // readFailed, is probed: a prefetch sends a read of it only where the
    // store takes it to have changed.
    final probed = <({int day, bool stale, bool marked})>[];
    for (var d = vFirst; d <= vLast; d++) {
      if (!store.isRead(date(d))) {
        continue;
      }
      final marked = store.readFailed(date(d));
      // Over a source of availability, the availability of a day is
      // unknown exactly where the day is marked.
      final availability = options.availability ? availabilityDiffOn(d) : null;
      if (marked && options.availability && availability != "unknown") {
        problem("availability-known-on-marked-day", "day $d: $availability");
      }
      if (!marked && availability == "unknown") {
        problem("availability-unknown-on-unmarked-day", "day $d");
      }
      final stale =
          !listEquals(heldOn(d), expectedOn(d)) ||
          (!marked && availability != null);
      if (stale || marked) {
        probed.add((day: d, stale: stale, marked: marked));
      }
    }
    for (final (:day, :stale, :marked) in probed) {
      final d = day;
      final detail =
          "day $d holds ${heldOn(d)}, source ${expectedOn(d)}"
          "${options.availability ? "; ${availabilityDiffOn(d)}" : ""}";
      final before = source.readCalls;
      // No probe's read answers within its call, so no answer applies and
      // sets off a read of a later probed day.
      source.noSync = true;
      store.prefetch(date(d), date(d));
      source.noSync = false;
      micro.drain();
      final sent = source.readCalls > before;
      final inShown = sf != null && sl != null && d >= sf && d <= sl;
      // With nothing in flight, a stale day the store does not take to have
      // changed is always a divergence. One it takes to have changed may
      // wait outside the shown range until a show or a prefetch covers it,
      // or while a mark stands on it, or after the read a refresh waited on
      // failed over it; a shown one with none of these is read at once, so
      // it is a divergence too.
      if (!sent) {
        if (stale) {
          problem(inShown ? "stale-shown-fresh" : "stale-fresh", detail);
        }
        if (marked) {
          problem("mark-on-fresh-day", "day $d is read, unchanged, marked");
        }
      } else if (!stale) {
        count("marked-changed-current");
      } else if (!inShown) {
        count("stale-outside-changed");
      } else if (marked) {
        count("stale-shown-marked");
      } else if (refreshFailedDays.contains(d)) {
        count("stale-shown-after-refresh-failed");
      } else {
        problem("stale-shown-changed", detail);
      }
    }
    if (!isFinal) {
      return;
    }
    _settleAll();
    _call("final retry", () {
      store.retry();
    });
    _call("final prefetch", () {
      store.prefetch(date(vFirst), date(vLast));
    });
    _settleAll();
    for (var d = vFirst; d <= vLast; d++) {
      if (!store.isRead(date(d))) {
        continue;
      }
      if (!listEquals(heldOn(d), expectedOn(d))) {
        problem(
          "stale-after-reread",
          "day $d holds ${heldOn(d)}, source ${expectedOn(d)}",
        );
      }
      if (options.availability && !store.readFailed(date(d))) {
        final diff = availabilityDiffOn(d);
        if (diff != null) {
          problem("availability-after-reread", "day $d: $diff");
        }
      }
      if (options.series && !store.readFailed(date(d))) {
        _checkSeriesRecords(d);
      }
    }
    if (options.series) {
      _checkRecordsOfReadDays();
    }
  }

  /// Notes, of the series [read] answers, each of an [OpaqueRule] whose
  /// last answer the store heard was of one too, while a read sent before
  /// [read] or a write is in flight.
  void _noteOpaqueAnswer(PendingRead read) {
    final sent = source.readLog.indexOf(read);
    final earlier =
        inFlight.isNotEmpty ||
        source.writes.isNotEmpty ||
        source.reads.any((other) {
          return other != read &&
              other.epoch == epoch &&
              source.readLog.indexOf(other) < sent;
        });
    for (final value in read.series) {
      final id = value.id!;
      if (value.rule is! OpaqueRule) {
        opaqueLast.remove(id);
        continue;
      }
      if (!opaqueLast.add(id) && earlier) {
        count("path:series-reowed-kept");
      }
      if (_opaqueAppliedSince(read, id) >= 2) {
        read.supersedesTwice = true;
      }
    }
  }

  /// How many [OpaqueRule] answers of the series [id], of this zone epoch,
  /// the store applied after the earliest send of a read of this epoch
  /// other than [read], or of a write, still in flight; 0 where none is.
  int _opaqueAppliedSince(PendingRead read, String id) {
    int? earliest;
    for (final other in source.reads) {
      final sent = sends[other];
      if (other != read &&
          other.epoch == epoch &&
          sent != null &&
          (earliest == null || sent < earliest)) {
        earliest = sent;
      }
    }
    for (final write in source.writes) {
      final sent = sends[write];
      if (sent != null && (earliest == null || sent < earliest)) {
        earliest = sent;
      }
    }
    if (earliest == null) {
      return 0;
    }
    return <({int epoch, int applied})>[
      for (final one
          in opaqueApplied[id] ?? const <({int epoch, int applied})>[])
        if (one.epoch == epoch && one.applied > earliest) one,
    ].length;
  }

  /// Notes the apply of [read], finished with its series answer, of each
  /// [OpaqueRule] value it answered.
  void _noteOpaqueApplied(PendingRead read) {
    if (!read.sent.contains(ReadCall.series)) {
      return;
    }
    final applied = sendCount++;
    for (final value in read.series) {
      if (value.rule is OpaqueRule) {
        (opaqueApplied[value.id!] ??= <({int epoch, int applied})>[]).add((
          epoch: epoch,
          applied: applied,
        ));
      }
    }
  }

  /// Checks, after the final reads, that the store's record of each series
  /// making a live occurrence on a read, unmarked day, by the source's
  /// value or by the record's, is the source's value: the reads of those
  /// days, or the change or the write that last set the series, gave it.
  void _checkRecordsOfReadDays() {
    bool onReadDay(CalendarSeries<String> value) {
      return occurrencesOf(value).any((occurrence) {
        final onClock = zonedEntryOf(occurrence, zone);
        final first = CalendarDates.dayNumber(onClock.start);
        final last = CalendarDates.lastDayNumberOf(onClock.start, onClock.end);
        for (var d = max(first, vFirst); d <= min(last, vLast); d++) {
          if (store.isRead(date(d)) && !store.readFailed(date(d))) {
            return true;
          }
        }
        return false;
      });
    }

    for (var n = 1; n < source.nextSeriesId; n++) {
      final id = "r$n";
      final held = source.series[id];
      final record = store.storedSeries(id);
      if (sameSeries(record, held)) {
        continue;
      }
      if ((held != null && onReadDay(held)) ||
          (record != null && onReadDay(record))) {
        problem("series-record-stale", "$id recorded $record, source $held");
      }
    }
  }

  /// Checks that each occurrence the store holds on the read day [day] is
  /// the occurrence of its key that the store's record of its series
  /// makes.
  void _checkSeriesRecords(int day) {
    for (final held in heldOn(day)) {
      final key = held.occurrenceKey;
      if (key == null) {
        continue;
      }
      final record = store.storedSeries(key.seriesId);
      final occurrence = record?.occurrenceOn(key.date);
      if (occurrence == null || zonedEntryOf(occurrence, zone) != held) {
        problem(
          "series-record",
          "day $day holds $held, its series' record making $occurrence",
        );
      }
    }
  }

  /// The series' occurrences within days of the fuzz's days, every one a
  /// series of the run makes.
  List<CalendarEntry<String>> occurrencesOf(CalendarSeries<String> series) {
    return series.occurrencesBetween(date(u0 - 10), date(u0 + uCount + 10));
  }

  /// A daily series of an hour or two on a zone a source holds times in,
  /// from a day of the fuzz's days to an ending on one, with [payload].
  CalendarSeries<String> randomSeries(String? id, {String payload = "p"}) {
    final clock = randomSourceZone();
    final day = u0 - 1 + rng.nextInt(uCount);
    final d = date(day);
    final start = tz.TZDateTime(clock, d.year, d.month, d.day, rng.nextInt(24));
    final end = start.add(Duration(minutes: rng.nextBool() ? 60 : 120));
    return CalendarSeries<String>(
      id: id,
      start: start,
      end: end,
      rule: CalendarDailyRecurrence(interval: 1 + rng.nextInt(2)),
      ending: CalendarRecurrenceEnd.onDate(date(day + rng.nextInt(uCount + 2))),
      zone: clock,
      title: _titles[rng.nextInt(_titles.length)],
      color: _color,
      payload: payload,
    );
  }

  /// A change of the source's series by another client: a series put
  /// new, changed or removed, announced as each change of the source is.
  void _changeSeries() {
    final r = rng.nextDouble();
    if (r < 0.3 || source.series.isEmpty) {
      final id = "r${source.nextSeriesId++}";
      final value = randomSeries(id);
      count("path:series-put-new");
      log("[$step] other client puts series $value");
      source.series[id] = value;
      source.announceSeries(null, value);
      return;
    }
    final id = source.series.keys.elementAt(rng.nextInt(source.series.length));
    final old = source.series[id]!;
    if (r < 0.8) {
      final value = _changedSeries(old);
      count("path:series-changed");
      log("[$step] other client changes series $id to $value");
      source.series[id] = value;
      source.announceSeries(old, value);
    } else {
      count("path:series-removed");
      log("[$step] other client removes series $id");
      source.series.remove(id);
      source.announceSeries(old, null);
    }
  }

  /// [old] retitled, with one of its occurrences cancelled, ending on
  /// another date, or replaced by a new series of its id.
  CalendarSeries<String> _changedSeries(CalendarSeries<String> old) {
    final retitled = old.copyWith(title: old.title == "A" ? "B" : "A");
    try {
      switch (rng.nextInt(4)) {
        case 0:
          return retitled;
        case 1:
          final occurrences = occurrencesOf(old);
          if (occurrences.isEmpty) {
            return retitled;
          }
          final original =
              occurrences[rng.nextInt(occurrences.length)].occurrenceKey!.date;
          final day = CalendarDates.dayNumber(original);
          return old.copyWith(
            cancelled: <DateTime>[...old.cancelled, original],
            changes: <DateTime, CalendarOccurrenceChange<String>>{
              for (final MapEntry(:key, :value) in old.changes.entries)
                if (CalendarDates.dayNumber(key) != day) key: value,
            },
          );
        case 2:
          final first = CalendarDates.dayNumber(old.firstDate);
          return old.copyWith(
            ending: CalendarRecurrenceEnd.onDate(
              date(first + rng.nextInt(uCount + 2)),
            ),
          );
        default:
          return randomSeries(old.id);
      }
    } on ArgumentError {
      return retitled;
    }
  }

  /// The id of the series whose occurrence [id] names, or null for the id
  /// of a plain entry.
  String? _seriesIdOf(String id) {
    final at = id.indexOf("@");
    return at < 0 ? null : id.substring(0, at);
  }

  /// The lock on the series [seriesId], where a write in flight holds one.
  ({String named, WriteRecord record})? _lockOf(String seriesId) {
    final lock = seriesLocks[seriesId];
    return lock == null || lock.record.done ? null : lock;
  }

  /// The rules the store's series writes are checked under: unrestricted,
  /// now a month before the fuzz's days, on the store's clock.
  CalendarSeriesRules<String> _seriesRules() {
    final today = date(u0 - 30);
    return CalendarSeriesRules<String>(
      editRules: CalendarEditRules<String>(
        policy: const UnrestrictedEditPolicy<String>(),
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      ),
      now: CalendarNow(
        time: tz.TZDateTime(zone!, today.year, today.month, today.day, 12),
        today: today,
      ),
    );
  }

  /// A series write of the store's: a series created, or an occurrence it
  /// shows edited or deleted by a scope.
  void _writeSeries() {
    final occurrences = <CalendarEntry<String>>[
      for (final shown in store.entriesBetween(date(vFirst), date(vLast)))
        if (shown.entry.occurrenceKey != null) shown.entry,
    ];
    final r = rng.nextDouble();
    if (r < 0.3 || occurrences.isEmpty) {
      _createSeries();
      return;
    }
    final occurrence = occurrences[rng.nextInt(occurrences.length)];
    final id = occurrence.id!;
    knownIds.add(id);
    final seriesId = occurrence.occurrenceKey!.seriesId;
    final scope =
        CalendarEditScope.values[rng.nextInt(CalendarEditScope.values.length)];
    final lock = _lockOf(seriesId);
    final calls = source.writeCalls;
    late WriteRecord record;
    if (r < 0.7) {
      // An all-day occurrence, one an occurrence write made so, is
      // retitled, as an hour's move would not start it at a day start.
      final edited = rng.nextBool() || occurrence.isAllDay
          ? occurrence.copyWith(title: occurrence.title == "A" ? "B" : "A")
          : occurrence.copyWith(
              start: occurrence.start.add(const Duration(hours: 1)),
              end: occurrence.end.add(const Duration(hours: 1)),
            );
      _call("updateOccurrences($edited, ${scope.name})", () {
        record = _record(
          "updateOccurrences",
          id,
          store.updateOccurrences(
            CalendarOccurrenceEdit<String>(entry: edited, scope: scope),
            _seriesRules(),
          ),
        );
        _holdSeriesWrite(record, id, seriesId, lock, "series", null);
      });
    } else {
      _call("deleteOccurrences($id, ${scope.name})", () {
        record = _record(
          "deleteOccurrences",
          id,
          store.deleteOccurrences(
            CalendarOccurrenceDelete(id: id, scope: scope),
            _seriesRules(),
          ),
        );
        _holdSeriesWrite(record, id, seriesId, lock, "series", null);
      });
    }
    _afterSeriesCall(record, calls, lock?.named);
  }

  void _createSeries() {
    final payload = "c${createdSeries++}";
    final value = randomSeries(null, payload: payload);
    final calls = source.writeCalls;
    late WriteRecord record;
    _call("createSeries($value)", () {
      record = _record(
        "createSeries",
        null,
        store.createSeries(value, _seriesRules()),
      );
      if (!disposed) {
        unsentSeries.add((
          record: record,
          seriesId: null,
          payload: payload,
          epoch: epoch,
        ));
      }
    });
    if (disposed) {
      _afterWriteCall(record, calls);
    }
  }

  /// A write of one occurrence's entry, by its id ([kind] "update",
  /// "move" or "delete"), which the store routes through its series.
  void _writeOccurrence(
    String id,
    String seriesId,
    String kind,
    CalendarEntry<String>? entry,
  ) {
    count("path:occurrence-write");
    final lock = _lockOf(seriesId);
    final calls = source.writeCalls;
    late WriteRecord record;
    _call("$kind of occurrence $id", () {
      record = _record(kind, id, switch (kind) {
        "move" => store.requestMove(entry!),
        "update" => store.update(entry!),
        _ => store.requestDelete(id),
      });
      _holdSeriesWrite(
        record,
        id,
        seriesId,
        lock,
        kind == "move" ? "move" : "series",
        kind == "move" ? entry : null,
      );
    });
    _afterSeriesCall(record, calls, lock?.named);
  }

  /// Takes [record], a write naming the occurrence [id] of the series
  /// [seriesId], to be in flight, holding the series' lock, until it ends,
  /// unless the store is disposed or [lock] refuses it.
  void _holdSeriesWrite(
    WriteRecord record,
    String id,
    String seriesId,
    ({String named, WriteRecord record})? lock,
    String kind,
    CalendarEntry<String>? requested,
  ) {
    if (disposed || lock != null) {
      return;
    }
    inFlight[id] = (kind: kind, requested: requested, record: record);
    seriesLocks[seriesId] = (named: id, record: record);
    unsentSeries.add((
      record: record,
      seriesId: seriesId,
      payload: null,
      epoch: epoch,
    ));
  }

  /// Checks a series write's call: after disposal as every write's, and
  /// where the lock of the occurrence [lockedBy] names refuses it, that it
  /// failed at once with that occurrence's pending write, sending nothing.
  void _afterSeriesCall(WriteRecord record, int calls, String? lockedBy) {
    if (disposed) {
      _afterWriteCall(record, calls);
      return;
    }
    if (lockedBy == null) {
      return;
    }
    count("path:series-lock-refused");
    record.expectRefusal = true;
    if (source.writeCalls != calls) {
      problem("refused-write-sent", "${record.kind} ${record.id}");
    }
    final error = record.error;
    if (!record.done ||
        error is! CalendarWritePendingException ||
        error.id != lockedBy) {
      problem(
        "refusal",
        "${record.kind} ${record.id}: ${record.error}, expected the pending "
            "write of $lockedBy",
      );
    }
  }

  /// Matches each series write the source received to the store call
  /// that sent it: the one naming a series the write names, or else the
  /// create of a series the write adds; and checks each store call that
  /// ended with nothing sent, which only fails, with what refused it, or a
  /// [StateError] where the store was disposed or its zone set meanwhile.
  void _matchSeriesWrites() {
    while (source.unmatchedSeriesWrites.isNotEmpty) {
      final write = source.unmatchedSeriesWrites.removeAt(0);
      final sent = write.seriesWrite!;
      final named = <String>{
        for (final value in <CalendarSeries<String>>[
          ...sent.series,
          ...sent.removed,
        ])
          ?value.id,
      };
      final payloads = <String>{
        for (final value in sent.series)
          if (value.id == null) value.payload,
      };
      var index = unsentSeries.indexWhere((unsent) {
        return named.contains(unsent.seriesId);
      });
      if (index < 0) {
        index = unsentSeries.indexWhere((unsent) {
          return payloads.contains(unsent.payload);
        });
      }
      if (index < 0) {
        problem("series-write-unmatched", "$named, adding $payloads");
        continue;
      }
      final record = unsentSeries.removeAt(index).record;
      write.record = record;
      if (write.answeredWithin) {
        _checkSeriesAnswer(write, record, null);
      }
    }
    unsentSeries.removeWhere((unsent) {
      final record = unsent.record;
      if (!record.done) {
        return false;
      }
      final error = record.error;
      if (error == null) {
        problem(
          "series-write-unsent",
          "${record.kind} ${record.id} completed with ${record.value}, "
              "sending nothing",
        );
      } else if (!(error is CalendarOccurrenceMissingException ||
          error is ArgumentError ||
          error is SourceFailure ||
          (error is StateError && (disposed || unsent.epoch != epoch)))) {
        problem(
          "series-write-failed",
          "${record.kind} ${record.id} failed with $error, sending nothing",
        );
      } else {
        count("path:series-write-failed-unsent");
      }
      return true;
    });
  }

  /// Checks [record], the store call whose series write [write] the source
  /// answered, or failed with [error]: it fails with that error, and
  /// otherwise completes with what the source answered: a series write
  /// with its series and removed ones, a delete of an occurrence with
  /// nothing, and an update or a move of one with the occurrence of its
  /// key in the answered series, on the store's clock.
  void _checkSeriesAnswer(
    PendingWrite write,
    WriteRecord record,
    Object? error,
  ) {
    record.answered = true;
    if (!record.done) {
      problem("write-not-completed", "${record.kind} ${record.id}");
      return;
    }
    if (error != null) {
      if (!identical(record.error, error)) {
        problem(
          "write-error",
          "${record.kind} ${record.id} failed with ${record.error}, "
              "expected $error",
        );
      }
      return;
    }
    count("path:series-write-answered");
    final result = write.seriesResult!;
    final value = record.value;
    switch (record.kind) {
      case "createSeries" || "updateOccurrences" || "deleteOccurrences":
        if (value is! CalendarSeriesWrite<String> ||
            !listEquals(value.series, result.series) ||
            !listEquals(
              <String?>[for (final gone in value.removed) gone.id],
              <String?>[for (final gone in result.removed) gone.id],
            )) {
          problem(
            "series-write-value",
            "${record.kind} ${record.id} completed with "
                "${value ?? record.error}, the source answering "
                "${result.series}, removing "
                "${[for (final gone in result.removed) gone.id]}",
          );
        }
      case "delete":
        if (record.error != null) {
          problem("write-error", "delete failed with ${record.error}");
        }
      default:
        final id = record.id!;
        final original = DateTime.parse(id.substring(id.indexOf("@") + 1));
        final occurrence = result.series.single.occurrenceOn(original);
        CalendarEntry<String>? expected;
        try {
          expected = occurrence == null ? null : zonedEntryOf(occurrence, zone);
        } on ArgumentError {
          return;
        }
        if (value != expected) {
          problem(
            "write-value",
            "${record.kind} $id completed with ${value ?? record.error}, "
                "expected $expected",
          );
        }
    }
  }

  void _checkFuturesDone() {
    for (final record in records) {
      if (!record.done) {
        problem(
          "write-never-completed",
          "${record.kind} ${record.id} "
              "of step ${record.step}",
        );
      }
    }
    for (final (_, done) in refreshes) {
      if (!done[0]) {
        problem("refresh-never-completed", "");
      }
    }
  }
}

class FuzzSummary {
  int runs = 0;
  final Map<String, List<int>> problemSeeds = <String, List<int>>{};
  final Map<String, int> counts = <String, int>{};
  final Map<int, FuzzRun> divergent = <int, FuzzRun>{};

  @override
  String toString() {
    final buffer = StringBuffer("runs $runs\n");
    for (final MapEntry(key: kind, value: seeds) in problemSeeds.entries) {
      buffer.writeln(
        "  $kind: ${seeds.length} runs, seeds ${seeds.take(12).join(", ")}",
      );
    }
    final keys = counts.keys.toList()..sort();
    for (final key in keys) {
      buffer.writeln("  count $key: ${counts[key]}");
    }
    return buffer.toString();
  }
}

FuzzSummary runFuzz(
  StoreFactory factory, {
  required int firstSeed,
  required int runs,
  FuzzOptions options = const FuzzOptions(),
  bool keepRuns = false,
}) {
  final summary = FuzzSummary();
  for (var seed = firstSeed; seed < firstSeed + runs; seed++) {
    final run = FuzzRun(seed, factory, options);
    try {
      run.runAll();
    } on Object catch (error, stack) {
      run.problems.add(Problem("harness-throw", "$error\n$stack"));
    }
    summary.runs++;
    final kinds = <String>{for (final p in run.problems) p.kind};
    for (final kind in kinds) {
      (summary.problemSeeds[kind] ??= <int>[]).add(seed);
    }
    for (final MapEntry(key: key, value: value) in run.counts.entries) {
      summary.counts[key] = (summary.counts[key] ?? 0) + value;
    }
    if (kinds.isNotEmpty && keepRuns && summary.divergent.length < 50) {
      summary.divergent[seed] = run;
    }
  }
  return summary;
}

/// The run of [seed], with its trace and problems, for a replay.
FuzzRun replay(
  StoreFactory factory,
  int seed, {
  FuzzOptions options = const FuzzOptions(),
}) {
  final run = FuzzRun(seed, factory, options);
  run.runAll();
  return run;
}
