/// What a booking rule reads and answers: [CalendarBookingReader], the
/// entries booked on a set of resources, or every entry, over a range of
/// days and the availability it holds over a range of instants, which
/// every calendar reader is; the range a rule names, [CalendarBookingRange],
/// and the entries booked and the availability held over it,
/// [CalendarBookedEntries]; and its answer,
/// [CalendarBookingAnswer], of refusals and [CalendarScheduleWarning]s,
/// with the refusal of a range the reader has not read or whose
/// availability it does not know, [CalendarScheduleUnreadDays].
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_data_source.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'schedule_problem.dart';

/// The entries the booked reads have examined, in a debug build: each
/// entry a [CalendarBookingReader.visitBooked] or a
/// [CalendarBookingReader.visitEntries] looks at, visited or passed over,
/// but an [EntriesBookingReader]'s, which count none. Tests read
/// differences.
int debugBookedEntryVisitCount = 0;

/// Adds one to [debugBookedEntryVisitCount] in a debug build.
void noteBookedEntryVisit() {
  assert(() {
    debugBookedEntryVisitCount++;
    return true;
  }());
}

/// What a booking question reads: the entries booked on a set of resources
/// over a range of days ([visitBooked]), every entry over a range of days
/// ([visitEntries]), whether the reader has read a day ([isRead]), and the
/// availability the reader holds over a range of instants
/// ([visitAvailability]).
///
/// Every calendar reader, a store included, is one; a reader over a list of
/// entries is [CalendarBookingReader.of]. A host's own reader extends this
/// class, in a class it declares `final` or `base`.
abstract base class CalendarBookingReader<T> {
  /// Const, so a subclass can be const.
  const CalendarBookingReader();

  /// A reader over [entries], which holds every entry of the days from
  /// [first] to [last], both inclusive, as a reader shows them: its
  /// [isRead] answers true for those days and false for every other, its
  /// [visitBooked] examines each of [entries], whatever its resources, its
  /// [visitEntries] visits those of [entries] meeting its days in the order
  /// given, and its [visitAvailability] visits no availability.
  factory CalendarBookingReader.of(
    Iterable<CalendarEntry<T>> entries, {
    required DateTime first,
    required DateTime last,
  }) {
    return _ListBookingReader<T>(entries, first: first, last: last);
  }

  /// Calls [visit] with each entry the reader shows booked on one of
  /// [resources] with a part in a civil day from [start]'s day to the last
  /// day of [start] to [end] ([CalendarDates.lastDayNumberOf]), each once,
  /// in no set order, up to the first for which [visit] returns true, and
  /// returns whether one did. Calls it with none for an empty [resources].
  /// The module's own `EntriesBookingReader`, over the entries a schedule
  /// check found sharing its times, visits each entry it holds booked on
  /// one of [resources] whatever its days.
  ///
  /// [start] and [end] are on the reader's clock, as its entries' times
  /// are. Each entry examined to find them counts once in
  /// `debugBookedEntryVisitCount`, in a debug build, but an
  /// `EntriesBookingReader`'s, which count none.
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  );

  /// Calls [visit] with each entry the reader shows with a part in a civil
  /// day from [start]'s day to the last day of [start] to [end]
  /// ([CalendarDates.lastDayNumberOf]), whatever its resources, an entry
  /// booked on none included, each once, in no set order, up to the first
  /// for which [visit] returns true, and returns whether one did. The
  /// module's own `EntriesBookingReader`, over the entries a schedule check
  /// found sharing its times, visits each entry it holds whatever its days.
  ///
  /// [start] and [end] are on the reader's clock, as its entries' times
  /// are. Each entry examined to find them counts once in
  /// `debugBookedEntryVisitCount`, in a debug build, but an
  /// `EntriesBookingReader`'s, which count none.
  ///
  /// Here it visits nothing and returns false, so a rule whose range reads
  /// every entry ([CalendarBookingRange.everyEntry]) reads none through a
  /// reader that does not override it: a reader holding entries overrides
  /// it, as every reader of the module does.
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    return false;
  }

  /// Whether the reader has read [day], so that a [visitBooked] or a
  /// [visitEntries] over it visits every entry there.
  bool isRead(DateTime day);

  /// Calls [visit] with each stretch of instants from [start] to [end], an
  /// exclusive end, both on the reader's clock, over which the reader holds
  /// one availability, in order: with that availability and the stretch's
  /// bounds on the reader's clock, `from` being [start] itself and `to`
  /// [end] itself where the stretch reaches past them, up to the first for
  /// which [visit] returns true; returns whether one did.
  ///
  /// A null availability marks a stretch whose availability the reader does
  /// not know, as a `CachingCalendarStore` over a
  /// [CalendarAvailabilitySource] does not on the days it marks
  /// `readFailed`. An instant no stretch covers is one the reader holds no
  /// availability at, which no rule limits. It visits nothing for an [end]
  /// not after [start].
  ///
  /// Here it visits nothing; a reader over another reader forwards it.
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
    return false;
  }
}

/// [CalendarBookingReader.of]'s reader: each entry with its first and last
/// day, read once when the reader is made.
final class _ListBookingReader<T> extends CalendarBookingReader<T> {
  _ListBookingReader(
    Iterable<CalendarEntry<T>> entries, {
    required DateTime first,
    required DateTime last,
  }) : _first = CalendarDates.dayNumber(first),
       _last = CalendarDates.dayNumber(last),
       _entries = <({CalendarEntry<T> entry, int first, int last})>[
         for (final entry in entries)
           (
             entry: entry,
             first: CalendarDates.dayNumber(entry.start),
             last: CalendarDates.lastDayNumberOf(entry.start, entry.end),
           ),
       ];

  final int _first;

  final int _last;

  final List<({CalendarEntry<T> entry, int first, int last})> _entries;

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    if (resources.isEmpty) {
      return false;
    }
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    for (final filed in _entries) {
      noteBookedEntryVisit();
      if (filed.first > last || filed.last < first) {
        continue;
      }
      if (entryBooksAny(filed.entry, resources) && visit(filed.entry)) {
        return true;
      }
    }
    return false;
  }

  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    for (final filed in _entries) {
      noteBookedEntryVisit();
      if (filed.first > last || filed.last < first) {
        continue;
      }
      if (visit(filed.entry)) {
        return true;
      }
    }
    return false;
  }

  @override
  bool isRead(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    return number >= _first && number <= _last;
  }
}

/// A reader over entries already found, which visits each of them, in the
/// order given, whatever the days asked: its [visitBooked] each booked on
/// one of the resources asked, and its [visitEntries] each. Neither counts
/// in [debugBookedEntryVisitCount], so the entries count only as the read
/// that found them counted them. Its [isRead] answers as the reader of the
/// days given, and is true for every day where none is; it visits no
/// availability. Not shown.
///
/// The schedule check (`CalendarScheduleCheck`) asks its overlap rule
/// through it, over the entries it found sharing its times: on a clock
/// going back across midnight, one of them may have no part in the days
/// of the times, as an entry from the next day's start does beside a range
/// in the later pass of the day's repeated stretch, so a reader keeping to
/// those days would leave it out.
final class EntriesBookingReader<T> extends CalendarBookingReader<T> {
  /// The reader of [entries], held as given and copied nothing of, whose
  /// [isRead] asks [readDays].
  EntriesBookingReader(
    Iterable<CalendarEntry<T>> entries, {
    CalendarBookingReader<T>? readDays,
  }) : _entries = entries,
       _readDays = readDays;

  final Iterable<CalendarEntry<T>> _entries;

  final CalendarBookingReader<T>? _readDays;

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    if (resources.isEmpty) {
      return false;
    }
    for (final entry in _entries) {
      if (entryBooksAny(entry, resources) && visit(entry)) {
        return true;
      }
    }
    return false;
  }

  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    for (final entry in _entries) {
      if (visit(entry)) {
        return true;
      }
    }
    return false;
  }

  @override
  bool isRead(DateTime day) {
    final readDays = _readDays;
    return readDays == null || readDays.isRead(day);
  }
}

/// The first and the last of the civil days from [start]'s to the last
/// that [start] to [end] covers that [reader] has not read
/// ([CalendarBookingReader.isRead]), each a day start on [start]'s clock;
/// null where it has read every one of them. Each day is asked once.
({DateTime first, DateTime last})? unreadDaysOf(
  CalendarBookingReader<Object?> reader,
  DateTime start,
  DateTime end,
) {
  final last = CalendarDates.lastDayNumberOf(start, end);
  DateTime? firstUnread;
  DateTime? lastUnread;
  for (
    var day = CalendarDates.dateOnly(start);
    CalendarDates.dayNumber(day) <= last;
    day = CalendarDates.addDays(day, 1)
  ) {
    if (!reader.isRead(day)) {
      firstUnread ??= day;
      lastUnread = day;
    }
  }
  if (firstUnread == null) {
    return null;
  }
  return (first: firstUnread, last: lastUnread!);
}

/// Whether [entry] is booked on one of [resources], testing the smaller
/// set's members against the larger. Not shown: the readers' own test.
bool entryBooksAny<T>(CalendarEntry<T> entry, Set<CalendarResource> resources) {
  final booked = entry.resources;
  if (booked.isEmpty) {
    return false;
  }
  if (booked.length <= resources.length) {
    for (final resource in booked) {
      if (resources.contains(resource)) {
        return true;
      }
    }
    return false;
  }
  for (final resource in resources) {
    if (booked.contains(resource)) {
      return true;
    }
  }
  return false;
}

/// The range a booking rule reads around a change: from [start] to [end],
/// instants on the reader's clock, over the [resources] of the change's
/// whose entries to read, or all of them where it is null; or, where
/// [readsEveryEntry], over every entry, whatever its resources.
///
/// Compared by both times as instants, by [resources] as a set and by
/// [readsEveryEntry].
@immutable
final class CalendarBookingRange {
  /// The range from [start] to [end] over [resources], held as given.
  ///
  /// Throws an [ArgumentError], in every build, naming `end` where [end]
  /// is not after [start].
  CalendarBookingRange({required this.start, required this.end, this.resources})
    : readsEveryEntry = false {
    _checkEnd(start, end);
  }

  /// The range from [start] to [end] over every entry, whatever its
  /// resources, an entry booked on none included, as a rule reads it where
  /// a change may conflict with an entry it shares no resource with; its
  /// [resources] are null.
  ///
  /// Throws an [ArgumentError], in every build, naming `end` where [end]
  /// is not after [start].
  CalendarBookingRange.everyEntry({required this.start, required this.end})
    : resources = null,
      readsEveryEntry = true {
    _checkEnd(start, end);
  }

  static void _checkEnd(DateTime start, DateTime end) {
    if (!end.isAfter(start)) {
      throw ArgumentError.value(
        end,
        "end",
        "A booking range ends after its start, $start",
      );
    }
  }

  /// Where the range starts, on the reader's clock.
  final DateTime start;

  /// Where the range ends, an exclusive end, on the reader's clock.
  final DateTime end;

  /// The resources of the change's whose entries to read, null for all of
  /// them; a resource the change does not book reads nothing. Null where
  /// [readsEveryEntry].
  final Set<CalendarResource>? resources;

  /// Whether the range reads every entry over it, whatever its resources
  /// ([CalendarBookingRange.everyEntry]); false for a range over the
  /// change's resources.
  final bool readsEveryEntry;

  @override
  bool operator ==(Object other) {
    return other is CalendarBookingRange &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        setEquals(other.resources, resources) &&
        other.readsEveryEntry == readsEveryEntry;
  }

  @override
  int get hashCode {
    final resources = this.resources;
    return Object.hash(
      start.microsecondsSinceEpoch,
      end.microsecondsSinceEpoch,
      resources == null ? null : Object.hashAllUnordered(resources),
      readsEveryEntry,
    );
  }

  @override
  String toString() {
    final resources = this.resources;
    return "CalendarBookingRange(${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} to "
        "${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}"
        "${resources == null ? "" : ", over $resources"}"
        "${readsEveryEntry ? ", over every entry" : ""})";
  }
}

/// The slots a booking rule's limits name, which an asker passes over
/// without asking the rule's `CalendarBookingRule.answerOf`: every slot
/// starting before [notBefore]; of the asked day, every slot starting after
/// [notAfter], or for an ask of no day, every slot starting on a later
/// civil day than the one [notAfter]'s clock reads at it, each start's day
/// read on that clock, a `TZDateTime`'s zone or the device's for a local
/// time; and every slot of the asked day meeting a stretch of [closed], a
/// start before the stretch's end and an end after its start. [notBefore],
/// [closed] and, for an asked day, [notAfter] are compared as instants.
///
/// Which slots a rule may name is `CalendarBookingRule.startLimitsOf`'s to
/// say.
///
/// Compared by [notBefore] as an instant, by [notAfter] as an instant and
/// by its clock, since two on different clocks name different slots for an
/// ask of no day, each null equal only to null, and by [closed] stretch by
/// stretch in order, each start and end as an instant.
@immutable
final class CalendarStartLimits {
  /// The limits of [notBefore], [notAfter] and [closed], each stretch of
  /// [closed] held in the order given in an unmodifiable copy.
  ///
  /// Throws an [ArgumentError], in every build, naming `notAfter` for a
  /// plain UTC time, a UTC time that is no `TZDateTime`, which names no
  /// clock, and naming `closed` for a stretch whose end is not after its
  /// start.
  CalendarStartLimits({
    this.notBefore,
    this.notAfter,
    Iterable<({DateTime start, DateTime end})> closed = const <Never>[],
  }) : closed = List<({DateTime start, DateTime end})>.unmodifiable(closed) {
    final notAfter = this.notAfter;
    if (notAfter != null) {
      refusePlainUtc(notAfter, "notAfter");
    }
    for (final stretch in this.closed) {
      if (!stretch.end.isAfter(stretch.start)) {
        throw ArgumentError.value(
          stretch,
          "closed",
          "A closed stretch ends after its start",
        );
      }
    }
  }

  /// The earliest start the rule admits; null for none.
  final DateTime? notBefore;

  /// The latest start the rule admits on the asked day, or with no day
  /// asked, a time of the last civil day its clock reads on which it
  /// admits a start; null for none.
  final DateTime? notAfter;

  /// The stretches of the asked day no slot the rule admits meets;
  /// unmodifiable.
  final List<({DateTime start, DateTime end})> closed;

  static bool _sameInstant(DateTime? a, DateTime? b) {
    return a == null ? b == null : b != null && a.isAtSameMomentAs(b);
  }

  /// Whether [a] and [b] are the same instant on the same clock, each a
  /// local time or a `TZDateTime`, which the constructor holds [notAfter]
  /// to, so [zoneOf] throws for neither.
  static bool _sameInstantOnClock(DateTime? a, DateTime? b) {
    return _sameInstant(a, b) && (a == null || zoneOf(a) == zoneOf(b!));
  }

  @override
  bool operator ==(Object other) {
    if (other is! CalendarStartLimits ||
        !_sameInstant(other.notBefore, notBefore) ||
        !_sameInstantOnClock(other.notAfter, notAfter) ||
        other.closed.length != closed.length) {
      return false;
    }
    for (var index = 0; index < closed.length; index++) {
      final stretch = closed[index];
      final otherStretch = other.closed[index];
      if (!stretch.start.isAtSameMomentAs(otherStretch.start) ||
          !stretch.end.isAtSameMomentAs(otherStretch.end)) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode {
    final notAfter = this.notAfter;
    return Object.hash(
      notBefore?.microsecondsSinceEpoch,
      notAfter?.microsecondsSinceEpoch,
      notAfter == null ? null : zoneOf(notAfter),
      Object.hashAll(<int>[
        for (final stretch in closed) ...<int>[
          stretch.start.microsecondsSinceEpoch,
          stretch.end.microsecondsSinceEpoch,
        ],
      ]),
    );
  }

  @override
  String toString() {
    return "CalendarStartLimits(notBefore: $notBefore, notAfter: $notAfter, "
        "closed: ${<String>[for (final stretch in closed) "${stretch.start} to ${stretch.end}"]})";
  }
}

/// The resources a booking rule's range reads: [booked], the change's,
/// where the range names none ([named] null); [named] where the change
/// books each of them; and otherwise a set of those of [named] the change
/// books, built only then.
Set<CalendarResource> bookedResourcesOf(
  Set<CalendarResource> booked,
  Set<CalendarResource>? named,
) {
  if (named == null) {
    return booked;
  }
  if (booked.containsAll(named)) {
    return named;
  }
  return <CalendarResource>{
    for (final resource in named)
      if (booked.contains(resource)) resource,
  };
}

/// The entries booked over a booking rule's range, which the rule visits
/// in place: those its reader shows booked on [resources] whose times meet
/// the [range]'s, or where the range reads every entry
/// ([CalendarBookingRange.readsEveryEntry]) every entry whose times meet
/// it whatever its resources, the entry [excludedId] names left out; and
/// the availability its reader holds over the [range]
/// ([visitAvailability]).
///
/// A rule keeps it no longer than the ask it was given for.
final class CalendarBookedEntries<T> {
  /// The entries [reader] shows booked on [resources] over [range], or
  /// every entry over it where the range reads every entry, less the entry
  /// [excludedId].
  CalendarBookedEntries(
    CalendarBookingReader<T> reader,
    this.range, {
    required this.resources,
    this.excludedId,
  }) : _reader = reader;

  final CalendarBookingReader<T> _reader;

  /// The range read.
  final CalendarBookingRange range;

  /// The resources read, as the edit rules give them: those of the
  /// change's the range names, or all of the change's where it names none.
  /// A range that reads every entry reads every entry over it whatever
  /// these are.
  final Set<CalendarResource> resources;

  /// The id of the entry the change moves or resizes, which is never
  /// visited; null for a create.
  final String? excludedId;

  /// Calls [visit] with each entry the reader shows booked on [resources],
  /// or where the [range] reads every entry each entry the reader shows
  /// whatever its resources ([CalendarBookingReader.visitEntries]), whose
  /// times meet the [range]'s, a start before its end and an end after its
  /// start, all-day ones included, the entry [excludedId] left out, each
  /// once, in no set order, up to the first for which [visit] returns
  /// true; returns whether one did. It allocates nothing per entry.
  bool visit(bool Function(CalendarEntry<T> entry) visit) {
    final start = range.start;
    final end = range.end;
    final excluded = excludedId;
    bool meets(CalendarEntry<T> entry) {
      if (excluded != null && entry.id == excluded) {
        return false;
      }
      if (!entry.start.isBefore(end) || !start.isBefore(entry.end)) {
        return false;
      }
      return visit(entry);
    }

    if (range.readsEveryEntry) {
      return _reader.visitEntries(start, end, meets);
    }
    return _reader.visitBooked(resources, start, end, meets);
  }

  /// Calls [visit] with each stretch of the [range]'s instants over which
  /// its reader holds one availability, null where the reader does not know
  /// it, in order, up to the first for which [visit] returns true; returns
  /// whether one did, as [CalendarBookingReader.visitAvailability] states.
  bool visitAvailability(
    bool Function(
      CalendarSourceAvailability? availability,
      DateTime from,
      DateTime to,
    )
    visit,
  ) {
    return _reader.visitAvailability(range.start, range.end, visit);
  }
}

/// What a booking rule answers of a change: the [refusals] that refuse it,
/// and the [warnings] that let it go ahead with a note for the host.
///
/// Compared by both lists, in order.
@immutable
final class CalendarBookingAnswer {
  /// An answer of [refusals] and [warnings], each empty by default.
  const CalendarBookingAnswer({
    this.refusals = const <CalendarScheduleProblem>[],
    this.warnings = const <CalendarScheduleWarning>[],
  });

  /// The answer that neither refuses nor warns.
  static const CalendarBookingAnswer admitted = CalendarBookingAnswer();

  /// Why the change is refused; empty where it is not.
  final List<CalendarScheduleProblem> refusals;

  /// The notes the change goes ahead with.
  final List<CalendarScheduleWarning> warnings;

  /// Whether [refusals] is not empty.
  bool get refuses {
    return refusals.isNotEmpty;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarBookingAnswer &&
        listEquals(other.refusals, refusals) &&
        listEquals(other.warnings, warnings);
  }

  @override
  int get hashCode {
    return Object.hash(Object.hashAll(refusals), Object.hashAll(warnings));
  }

  @override
  String toString() {
    return "CalendarBookingAnswer(refusals: $refusals, warnings: $warnings)";
  }
}

/// Why a booking rule lets a change go ahead with a note for the host, such
/// as overtime: answered beside a rule's refusals
/// ([CalendarBookingAnswer.warnings]), it refuses nothing. A host extends
/// it, in a class it declares `final` or `base`, and names each in its own
/// words.
///
/// Compared by type, and by the data a subclass carries.
@immutable
abstract base class CalendarScheduleWarning {
  /// Const, so a subclass can be const.
  const CalendarScheduleWarning();

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType;
  }

  @override
  int get hashCode {
    return runtimeType.hashCode;
  }

  @override
  String toString() {
    return "$runtimeType";
  }
}

/// A booking rule's range holds days from [first] to [last] the reader has
/// not read, or whose availability it does not know, so the change is
/// refused: a rule never answers over entries or availability the reader
/// does not hold.
///
/// For a day the reader has not read, the edit rules refuse the change so
/// without asking the rule. A day it has read but whose availability it
/// does not know, as a `CachingCalendarStore` over a
/// `CalendarAvailabilitySource` does not on the days it marks
/// `readFailed`, is refused so by a `CalendarAvailabilityRule` whose
/// `fromReader` is true, which answers this refusal itself.
final class CalendarScheduleUnreadDays extends CalendarScheduleProblem {
  /// The refusal of a range whose first such day is [first] and whose last
  /// is [last].
  const CalendarScheduleUnreadDays(this.first, this.last);

  /// The first day of the range the reader has not read, or whose
  /// availability it does not know, a day start on the reader's clock, so
  /// a host can prefetch or retry from it.
  final DateTime first;

  /// The last day of the range the reader has not read, or whose
  /// availability it does not know, a day start on the reader's clock.
  final DateTime last;

  @override
  bool get atEnd {
    return false;
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarScheduleUnreadDays &&
        sameTime(other.first, first) &&
        sameTime(other.last, last);
  }

  @override
  int get hashCode {
    return Object.hash(
      first.microsecondsSinceEpoch,
      last.microsecondsSinceEpoch,
    );
  }

  @override
  String toString() {
    return "CalendarScheduleUnreadDays(${CalendarDates.isoDate(first)} to "
        "${CalendarDates.isoDate(last)})";
  }
}
