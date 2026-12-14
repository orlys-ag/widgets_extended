/// What every calendar store answers and writes, the refusals its writes
/// fail with, the conflict report over a reader, and the index of entries
/// by day both stores keep.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_resource.dart';
import '../entries/calendar_series.dart';
import '../policy/booking.dart';
import '../policy/edit_policy.dart';
import '../policy/edit_rules.dart';
import 'calendar_conflict_report.dart';
import 'calendar_series_write.dart';
import 'series_edits.dart';

/// The days the walks of a [CalendarEntryIndex] over a span of days have
/// looked at, in a debug build: each day of the span, where a walk steps
/// through it, and each day a walk tests against the span, where it reads
/// the keys of a map instead. Tests read differences.
int debugEntryIndexDayLookupCount = 0;

/// Adds one to [debugEntryIndexDayLookupCount] in a debug build.
void noteEntryIndexDayLookup() {
  assert(() {
    debugEntryIndexDayLookupCount++;
    return true;
  }());
}

/// What [CalendarEntryIndex.open] has examined to find the entries covering
/// the days it opens, in a debug build: one for each stored entry a walk
/// reads, and where it looks the days up in the index's span filing, one
/// for each block it looks up and one for each entry it finds there. Tests
/// read differences.
int debugEntryIndexOpenExamineCount = 0;

/// Adds one to [debugEntryIndexOpenExamineCount] in a debug build.
void noteEntryIndexOpenExamine() {
  assert(() {
    debugEntryIndexOpenExamineCount++;
    return true;
  }());
}

/// Whether every day of the range a store shows is read and none is marked
/// [CalendarStore.readFailed] (ready), or a day of it is marked, a read of
/// it having failed before the store read it as its source holds it,
/// though another read of it may be on the way (failed); loading
/// otherwise.
enum CalendarLoadStatus {
  /// No day of the range is marked failed, and one or more is unread; or
  /// no range is shown yet.
  loading,

  /// A day of the range is marked [CalendarStore.readFailed].
  failed,

  /// Every day of the range is read, and none is marked
  /// [CalendarStore.readFailed].
  ready,
}

/// An entry as a view shows it: [pending] while a write on it runs.
@immutable
final class CalendarShownEntry<T> {
  /// The [entry] a view shows, and whether a write on it runs.
  ///
  /// Throws an [ArgumentError], in every build, naming `entry` for an
  /// [entry] with no id: a shown entry is a stored one.
  CalendarShownEntry(this.entry, {required this.pending}) {
    if (entry.id == null) {
      throw ArgumentError.value(entry, "entry", "A shown entry has an id");
    }
  }

  /// The entry to draw: a pending move's requested entry, else the stored
  /// one.
  final CalendarEntry<T> entry;

  /// Whether a write on the entry runs.
  final bool pending;

  /// The entry's id, which the constructor requires.
  String get id {
    return entry.id!;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarShownEntry<T> &&
        other.entry == entry &&
        other.pending == pending;
  }

  @override
  int get hashCode {
    return Object.hash(entry, pending);
  }

  @override
  String toString() {
    return "CalendarShownEntry($id, pending: $pending)";
  }
}

/// A write the store refuses itself, sending nothing of the write to a
/// data source, or a series write a series source refused, which stored
/// nothing of it.
///
/// A host's store declares its own refusals as subclasses, in a class it
/// declares `final` or `base`. The module adds subclasses as it learns new
/// refusals, so a `switch` over a store exception keeps a default case.
abstract base class CalendarStoreException implements Exception {
  /// Const, so a subclass can be const.
  const CalendarStoreException();
}

/// The write creates an entry, or changes an entry's start, end or kind,
/// outside the store's [CalendarStore.hours] ([CalendarDayHours.holdsTimes]).
final class CalendarHoursException extends CalendarStoreException {
  /// The refusal of an entry from [start] to [end] under [hours].
  const CalendarHoursException({
    required this.hours,
    required this.start,
    required this.end,
  });

  /// The store's hours when it refused the write.
  final CalendarDayHours hours;

  /// The refused entry's start.
  final DateTime start;

  /// The refused entry's end.
  final DateTime end;

  /// Whether [hours] do not hold [start]'s minute of its day as a start
  /// ([CalendarDayHours.holdsStart]).
  bool get startOutside {
    return !hours.holdsStart(CalendarDates.minuteOfDay(start));
  }

  /// Whether [hours] do not hold [end]'s minute of its last day as an end
  /// ([CalendarDayHours.holdsEnd], [CalendarDates.endMinuteOfDay]), the end
  /// read as [CalendarDayHours.holdsTimes] reads it, so an end at the later
  /// 00:00 of a day whose clock repeats its midnight, and one in a repeated
  /// stretch's second pass whose time is not after the start's, lie where
  /// Week and Day draw them.
  bool get endOutside {
    return !hours.holdsEnd(hoursEndMinuteOf(start, end));
  }

  @override
  String toString() {
    return "CalendarHoursException($start to $end outside $hours)";
  }
}

/// A series write the store refuses for the occurrences its check refuses
/// ([CalendarStore.createSeries], [CalendarStore.updateOccurrences] and
/// [CalendarStore.deleteOccurrences]), or that the series source a caching
/// store writes through refused for the occurrences its own check refuses
/// (`CalendarZonedSeriesSource.writeSeries`): each refused occurrence's
/// check, in date order and on the store's clock, with the problems that
/// refuse it. The write stores nothing and changes no series or entry; the
/// reads a caching store sent for it before it refused, through its check
/// or around a named occurrence's date, fill their days as any read does.
final class CalendarSeriesRefusedException extends CalendarStoreException {
  /// The refusal of a series write for the occurrences [refused] names.
  CalendarSeriesRefusedException(Iterable<CalendarOccurrenceCheck> refused)
    : refused = List<CalendarOccurrenceCheck>.unmodifiable(refused);

  /// The check of each refused occurrence, in date order; unmodifiable.
  final List<CalendarOccurrenceCheck> refused;

  @override
  String toString() {
    return "CalendarSeriesRefusedException($refused)";
  }
}

/// The entry [id] has a write in flight, so the store sends no other on it,
/// nor, where that write is a caching store's write of a series, on another
/// occurrence of that series or a create of a series under that series'
/// id; or [id] is a series whose create a caching store has in flight, so
/// it sends no write on an occurrence of that series nor another create of
/// it.
final class CalendarWritePendingException extends CalendarStoreException {
  /// The refusal of a write on [id], which has one in flight, or on another
  /// occurrence of a series whose write names [id], or of a create of that
  /// series; or, where [id] is a series whose create a caching store has in
  /// flight, of a write on an occurrence of that series or of another
  /// create of it.
  const CalendarWritePendingException(this.id);

  /// The id of the entry whose write is in flight, or of the series whose
  /// create a caching store has in flight.
  final String id;

  @override
  String toString() {
    return "CalendarWritePendingException($id)";
  }
}

/// The refusal of a write naming an occurrence of a series that the store
/// does not hold: no copy of its series, or, for a write on the occurrence
/// itself, no live occurrence of it in that copy. A caching store over a
/// series source meets it where a read, a change announced or a write since
/// the caller took the occurrence dropped or changed its series. The store
/// sends nothing of the write.
final class CalendarOccurrenceMissingException extends CalendarStoreException {
  /// The refusal of a write naming the occurrence [id].
  const CalendarOccurrenceMissingException(this.id);

  /// The id of the occurrence's entry (`CalendarOccurrenceKey.entryId`).
  final String id;

  @override
  String toString() {
    return "CalendarOccurrenceMissingException($id)";
  }
}

/// The days whose entries may have changed at their source since a reader
/// read them, which a reader reports to its stale-days listeners
/// ([CalendarEntryReader.addStaleDaysListener]): the days from [first] to
/// [last], both inclusive, or every day where both are null.
@immutable
final class CalendarStaleDays {
  /// The days from [first] to [last], both inclusive.
  ///
  /// Throws an [ArgumentError], in every build, naming `last` for a [last]
  /// whose day comes before [first]'s. The days compare by their day
  /// numbers ([CalendarDates.dayNumber]), so a [last] earlier on [first]'s
  /// day is taken.
  CalendarStaleDays(DateTime this.first, DateTime this.last) {
    if (CalendarDates.dayNumber(last!) < CalendarDates.dayNumber(first!)) {
      throw ArgumentError.value(
        last,
        "last",
        "Stale days end on their first day or a later one, $first",
      );
    }
  }

  /// Every day.
  const CalendarStaleDays.all() : first = null, last = null;

  /// The first stale day; null for every day.
  final DateTime? first;

  /// The last stale day; null for every day.
  final DateTime? last;

  @override
  String toString() {
    return first == null
        ? "CalendarStaleDays.all()"
        : "CalendarStaleDays($first, $last)";
  }
}

/// One registration of a stale-days listener with a reader.
final class _StaleDaysRegistration {
  _StaleDaysRegistration(this.listener);

  final ValueChanged<CalendarStaleDays> listener;

  /// Whether the registration still stands, false once it is removed.
  bool registered = true;
}

/// What the calendar's views, its calendar card and its pickers read: the
/// entries on a range of days, whether those days are read, and the asks
/// that read them.
///
/// Every [CalendarStore] is a reader. A host's own reader, such as one
/// filtering a store or merging several, extends this class, in a class it
/// declares `final` or `base`, and answers the members without bodies. It
/// notifies its listeners whenever what it answers changes. A view takes a
/// new reader, not the same object as the last, as a reason to ask for its
/// days again, so a host keeps one reader across builds, as it keeps a
/// controller.
///
/// A reader also reports the days whose entries may have changed at their
/// source since it read them ([notifyStaleDays]), which it answers as they
/// were until a read replaces them: a widget showing such a day asks for
/// it after the frame where [isStale] answers true for it both as the
/// report arrives and then. So a reader reports a day again once [isStale]
/// comes to answer true for it after a report, as a caching store does
/// when a read in flight over a changed day answers. A reader that reports
/// none, as by default, tells its listeners of no such change. A reader
/// over other readers forwards both kinds of registration to each of them,
/// [addListener] and [addStaleDaysListener] with their removals, and
/// answers [isStale] from theirs.
///
/// A reader is a [CalendarBookingReader]: its [visitBooked] answers the
/// entries booked on a set of resources from [entriesBetween], examining
/// every entry of the days it reads, whatever its resources, so a reader
/// over a larger source overrides it with a read of those resources alone,
/// as both stores do; and its [visitEntries] answers every entry of the
/// days from [entriesBetween], which both stores answer from their index.
/// Its [visitAvailability] visits no availability by default; a reader
/// over other readers forwards it too, as it forwards [visitBooked],
/// [visitEntries] and [isRead].
abstract base class CalendarEntryReader<T> extends CalendarBookingReader<T>
    implements Listenable {
  /// The stale-days listeners, one entry per registration, in the order
  /// registered.
  final List<_StaleDaysRegistration> _staleDaysListeners =
      <_StaleDaysRegistration>[];

  /// Registers [listener], called whenever what the reader answers
  /// changes, once for each time it is registered.
  @override
  void addListener(VoidCallback listener);

  /// Removes one registration of [listener], if any.
  @override
  void removeListener(VoidCallback listener);

  /// The zone whose clock the reader reads its days and times on, or null
  /// for the device's.
  Location? get zone;

  /// The entries shown on [day], sorted by start, end, title and id; a new
  /// list.
  List<CalendarShownEntry<T>> entriesOn(DateTime day);

  /// The entries shown on any day from [first] to [last], each once,
  /// sorted as [entriesOn] sorts; a new list.
  List<CalendarShownEntry<T>> entriesBetween(DateTime first, DateTime last);

  /// Whether [day] shows a marker for the entries on it.
  bool dayHasShownEntries(DateTime day);

  /// Whether a write on the entry [id] runs.
  bool isPending(String id);

  /// The entry [id] as stored, without a pending move's requested time.
  CalendarEntry<T>? storedEntry(String id);

  /// Whether [day] is read.
  @override
  bool isRead(DateTime day);

  /// Calls [visit] with each entry [entriesBetween] shows over the days
  /// from [start]'s to the last of [start] to [end] that is booked on one
  /// of [resources], as [CalendarBookingReader.visitBooked] states,
  /// counting each entry of those days it examines.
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
    final last = CalendarDates.dateOfDayNumber(
      CalendarDates.lastDayNumberOf(start, end),
      zone: zone,
    );
    for (final shown in entriesBetween(start, last)) {
      noteBookedEntryVisit();
      if (entryBooksAny(shown.entry, resources) && visit(shown.entry)) {
        return true;
      }
    }
    return false;
  }

  /// Calls [visit] with each entry [entriesBetween] shows over the days
  /// from [start]'s to the last of [start] to [end], whatever its
  /// resources, as [CalendarBookingReader.visitEntries] states, counting
  /// each entry of those days it examines.
  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final last = CalendarDates.dateOfDayNumber(
      CalendarDates.lastDayNumberOf(start, end),
      zone: zone,
    );
    for (final shown in entriesBetween(start, last)) {
      noteBookedEntryVisit();
      if (visit(shown.entry)) {
        return true;
      }
    }
    return false;
  }

  /// Whether a read of [day] failed before the reader read the day as its
  /// source holds it: while the day was unread, or read and taken to have
  /// changed at its source since. True until a read fills the day, a
  /// [retry] reads it, or, in a store, a [CalendarStore.show] or a
  /// [CalendarStore.refresh] reads it or a zone change ends the mark.
  bool readFailed(DateTime day);

  /// Reads the unread days from [first] to [last], both inclusive,
  /// without showing them. The read leaves each [readFailed] mark until
  /// it fills the day. A reader that reports stale days
  /// ([notifyStaleDays]) also reads each day among them that it reported
  /// and has not read since, while [isStale] answers true for it, which a
  /// view's ask for the stale days it shows relies on; a reader that
  /// reports none reads the unread days alone.
  void prefetch(DateTime first, DateTime last);

  /// Ends the [readFailed] marks of the days from [first] to [last], both
  /// inclusive, where given, and reads those of them marked or not read
  /// yet: the marked ones with a read of their own though a read is on the
  /// way, and the other unread ones with one read from the first to the
  /// last of them, or with none where one read on the way covers them all.
  /// A reader that shows a range, as a store does, retries that range too
  /// ([CalendarStore.retry]). Throws an [ArgumentError] where one of
  /// [first] and [last] is given without the other.
  void retry([DateTime? first, DateTime? last]);

  /// The load state of the days from [first] to [last], both inclusive: failed
  /// where one of them is [readFailed], loading where one is not [isRead], and
  /// ready otherwise, and ready for a [first] after [last], a range of no day.
  /// A store answers its shown range's [CalendarStore.status].
  CalendarLoadStatus statusOf(DateTime first, DateTime last) {
    final lastDay = CalendarDates.dayNumber(last);
    var status = CalendarLoadStatus.ready;
    for (
      var day = first;
      CalendarDates.dayNumber(day) <= lastDay;
      day = CalendarDates.addDays(day, 1)
    ) {
      if (readFailed(day)) {
        return CalendarLoadStatus.failed;
      }
      if (!isRead(day)) {
        status = CalendarLoadStatus.loading;
      }
    }
    return status;
  }

  /// The error of the failed read the reader holds for the days from
  /// [first] to [last], both inclusive, while [statusOf] answers failed
  /// for them; null where it holds none, as by default. A store answers
  /// its shown range's [CalendarStore.loadError].
  Object? loadErrorOf(DateTime first, DateTime last) {
    return null;
  }

  /// Registers [listener], which [notifyStaleDays] calls with the days the
  /// reader reports stale, once for each time it is registered.
  void addStaleDaysListener(ValueChanged<CalendarStaleDays> listener) {
    _staleDaysListeners.add(_StaleDaysRegistration(listener));
  }

  /// Removes one registration of [listener], if any.
  void removeStaleDaysListener(ValueChanged<CalendarStaleDays> listener) {
    for (var index = 0; index < _staleDaysListeners.length; index++) {
      final registration = _staleDaysListeners[index];
      if (registration.listener == listener) {
        registration.registered = false;
        _staleDaysListeners.removeAt(index);
        return;
      }
    }
  }

  /// Reports [days], whose entries may have changed at their source since
  /// the reader read them and which it answers as they were until a read
  /// replaces them, to each stale-days listener registered when the report
  /// starts and still registered at its turn, in the order registered. A
  /// throw from one is reported through [FlutterError.reportError] and the
  /// rest are called all the same.
  @protected
  void notifyStaleDays(CalendarStaleDays days) {
    for (final registration in List.of(_staleDaysListeners)) {
      if (!registration.registered) {
        continue;
      }
      try {
        registration.listener(days);
      } on Object catch (exception, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: exception,
            stack: stack,
            library: "widgets_extended calendar",
            context: ErrorDescription(
              "while reporting stale days to the listeners of a calendar "
              "reader",
            ),
          ),
        );
      }
    }
  }

  /// Whether [day] is read, its entries may have changed at their source
  /// since, and the reader reads it again only once a [prefetch] covers
  /// it, so a widget showing it asks for it. True by default, so each day
  /// a reader reports and tells nothing more of counts as stale; a reader
  /// that reads a changed day again itself, as a store reads its shown
  /// range's, answers false for it.
  bool isStale(DateTime day) {
    return true;
  }
}

/// The default conflict report, over a [reader] and a [policy], at the time
/// [now] gives.
///
/// For each timed entry [reader]'s `entriesBetween` shows over the query's
/// days, an occurrence of a series always and a plain entry where
/// [CalendarConflictQuery.includesPlainEntries], with a part in a day of
/// them [reader] has read ([CalendarEntryReader.isRead]), it asks
/// [policy]'s booking rules of the entry as it stands: a candidate of the
/// entry's own times, the entry itself and its resources, the entry left
/// out of the reads, each rule asked as `CalendarEditRules.bookingAnswerOf`
/// asks it, through [reader]. The rules are those the edit rules join of
/// [policy] (`CalendarEditRules.overlapRule` first, then
/// `CalendarEditRules.otherBookingRules`), so each answers by its contract
/// for a kept entry: the overlap, capacity and buffer rules name what
/// shares its time, while the availability and booking window rules ask
/// nothing of a change keeping its times. A rule whose range holds a day
/// [reader] has not read refuses the entry as [CalendarScheduleUnreadDays],
/// which the report lists among its problems, so a host learns which days
/// to read. It answers each entry with a refusal, in [reader]'s order, its
/// problems in the rules' order; none where [policy] holds no booking rule
/// and allows overlaps, and none for a last day before the first. Each day
/// it steps through is a civil day on [reader]'s clock.
///
/// It reads [policy]'s overlap answers and booking rules once, when it is
/// made, and holds no listener and nothing past a call. A rule's throw goes
/// through.
final class CalendarStoreConflictReport<T> extends CalendarConflictReport<T> {
  /// The report over [reader] under [policy], at the time [now] gives, or
  /// with none at the device's time on [reader]'s clock.
  CalendarStoreConflictReport({
    required this.reader,
    required this.policy,
    this.now,
  }) : _rules = _reportedRulesOf<T>(policy);

  /// The reader whose entries, days and reads the report reads.
  final CalendarEntryReader<T> reader;

  /// The policy whose booking rules the report asks.
  final CalendarEditPolicy<T> policy;

  /// The time the report asks at, read once per call; null for the
  /// device's time on [reader]'s clock.
  final ValueGetter<CalendarNow>? now;

  /// [policy]'s booking rules, joined as the edit rules join them.
  final ({
    CalendarOverlapRule<T>? overlapRule,
    List<CalendarBookingRule<T>> others,
  })
  _rules;

  /// Each conflicting entry, as this class states.
  @override
  List<CalendarEntryConflict<T>> conflictsBetween(CalendarConflictQuery query) {
    final zone = reader.zone;
    final clock = now;
    final CalendarNow at;
    if (clock != null) {
      at = clock();
    } else {
      final time = CalendarDates.inZone(DateTime.now(), zone: zone);
      at = CalendarNow(time: time, today: time);
    }
    final overlapRule = _rules.overlapRule;
    final others = _rules.others;
    final firstDay = CalendarDates.dayNumber(query.first);
    final lastDay = CalendarDates.dayNumber(query.last);
    if ((overlapRule == null && others.isEmpty) || lastDay < firstDay) {
      return const <Never>[];
    }
    final conflicts = <CalendarEntryConflict<T>>[];
    for (final shown in reader.entriesBetween(
      CalendarDates.dateOfDayNumber(firstDay, zone: zone),
      CalendarDates.dateOfDayNumber(lastDay, zone: zone),
    )) {
      final entry = shown.entry;
      if (entry.isAllDay ||
          (entry.occurrenceKey == null && !query.includesPlainEntries)) {
        continue;
      }
      final from = math.max(CalendarDates.dayNumber(entry.start), firstDay);
      final to = math.min(
        CalendarDates.lastDayNumberOf(entry.start, entry.end),
        lastDay,
      );
      var read = false;
      for (var day = from; day <= to && !read; day++) {
        read = reader.isRead(CalendarDates.dateOfDayNumber(day, zone: zone));
      }
      if (!read) {
        continue;
      }
      final answer = bookingRulesAnswerOf<T>(
        overlapRule,
        others,
        CalendarOverlapCandidate<T>(
          start: entry.start,
          end: entry.end,
          entry: entry,
        ),
        reader,
        at,
        entry.id,
      );
      if (answer.refuses) {
        conflicts.add(
          CalendarEntryConflict<T>(entry: entry, problems: answer.refusals),
        );
      }
    }
    return conflicts;
  }
}

/// [policy]'s booking rules joined as the edit rules join them
/// ([joinedBookingRulesOf]), reading its overlap answers and its booking
/// rules once each.
({CalendarOverlapRule<T>? overlapRule, List<CalendarBookingRule<T>> others})
_reportedRulesOf<T>(CalendarEditPolicy<T> policy) {
  final allowsOverlaps = policy.allowsOverlaps;
  final refusesOverlapsByResource = policy.refusesOverlapsByResource;
  return joinedBookingRulesOf<T>(
    policy,
    allowsOverlaps: allowsOverlaps,
    refusesOverlapsByResource: refusesOverlapsByResource,
    bookingRules: policy.bookingRules,
  );
}

/// The entries a calendar shows, the load state of the range it shows, and
/// its writes.
///
/// A store notifies its listeners whenever what it answers changes. A
/// listener's throw is reported through [FlutterError.reportError],
/// whatever [Listenable.onError] does, as with no Flutter binding, where it
/// rethrows, and the store notifies its other listeners all the same: the
/// throw fails no write and escapes no call into the store. An entry has
/// one write in flight at most: while it runs the entry shows
/// [CalendarShownEntry.pending], and a write on it sends nothing and fails
/// with a [CalendarWritePendingException]. Each write returns a future
/// that completes once the store's source, a data source it writes
/// through or the store itself, has stored the write, with what the
/// source stored, or fails to its caller with the error that kept it from
/// being stored. A host's own store extends this class, in a class it
/// declares `final` or `base`.
///
/// A store is a [CalendarEntryReader]: it answers [statusOf] and
/// [loadErrorOf] of its shown range from [status] and [loadError].
abstract base class CalendarStore<T> extends CalendarEntryReader<T>
    with ChangeNotifier {
  /// A store holding writes to [hours], reading times on the clock of
  /// [zone], or with none on the device's.
  CalendarStore({
    CalendarDayHours hours = CalendarDayHours.allDay,
    Location? zone,
  }) : _hours = hours,
       _zone = zone;

  CalendarDayHours _hours;
  Location? _zone;

  /// Each listener [addListener] registered, by itself: the function
  /// registered in its place, which reports its throw, and how many times
  /// it is registered.
  final Map<VoidCallback, ({VoidCallback guarded, int count})> _guarded =
      <VoidCallback, ({VoidCallback guarded, int count})>{};

  /// Registers [listener], called whenever what the store answers changes,
  /// once for each time it is registered. A throw from it is reported
  /// through [FlutterError.reportError] and the other listeners are called
  /// all the same, whatever [Listenable.onError] does.
  @override
  void addListener(VoidCallback listener) {
    final registered = _guarded[listener];
    final guarded =
        registered?.guarded ??
        () {
          _callReporting(listener);
        };
    super.addListener(guarded);
    _guarded[listener] = (
      guarded: guarded,
      count: (registered?.count ?? 0) + 1,
    );
  }

  /// Removes one registration of [listener], if any.
  @override
  void removeListener(VoidCallback listener) {
    final registered = _guarded[listener];
    if (registered == null) {
      return;
    }
    super.removeListener(registered.guarded);
    if (registered.count == 1) {
      _guarded.remove(listener);
    } else {
      _guarded[listener] = (
        guarded: registered.guarded,
        count: registered.count - 1,
      );
    }
  }

  /// Calls [listener], reporting its throw through
  /// [FlutterError.reportError]: [ChangeNotifier.notifyListeners] hands a
  /// listener's throw to [Listenable.onError], which with no Flutter binding
  /// rethrows it, ending the notification there and leaving the notifier
  /// counted as notifying, which a later [dispose] asserts against.
  static void _callReporting(VoidCallback listener) {
    try {
      listener();
    } on Object catch (exception, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: exception,
          stack: stack,
          library: "widgets_extended calendar",
          context: ErrorDescription(
            "while notifying the listeners of a calendar store",
          ),
        ),
      );
    }
  }

  /// Drops every listener, as [ChangeNotifier.dispose] does, and every
  /// stale-days listener; the store is not used after.
  @override
  void dispose() {
    _guarded.clear();
    for (final registration in _staleDaysListeners) {
      registration.registered = false;
    }
    _staleDaysListeners.clear();
    super.dispose();
  }

  /// The hours a new entry, and a write that changes an entry's start, end
  /// or kind, must lie in ([CalendarDayHours.holdsTimes]), which hold every
  /// all-day entry. A write that keeps the stored start, end and kind is
  /// not held to them, so an entry that lay outside them when they changed
  /// can still be edited. A calendar shows and schedules in its store's
  /// hours.
  ///
  /// Setting hours not `==` to these notifies the listeners once, and
  /// setting equal ones notifies nothing. A calendar listening builds again
  /// at a notify, so a host sets the hours outside a build.
  CalendarDayHours get hours {
    return _hours;
  }

  set hours(CalendarDayHours value) {
    if (value == _hours) {
      return;
    }
    _hours = value;
    notifyListeners();
  }

  /// The zone whose clock this store reads its days, times and hours on, or
  /// null for the device's: its filing, its reads and writes, the hours and
  /// the history lock read that clock. A host loads its zone data itself.
  ///
  /// Setting a zone not `==` to this one refiles the store's entries under
  /// the new zone within the setter and notifies the listeners once, and
  /// setting an equal one notifies nothing. The hours are minutes of a day
  /// on the store's clock and do not move. A time the new zone cannot
  /// represent throws an [ArgumentError], leaving the zone and the entries
  /// as they were. Setting null where [allowsDeviceZone] is false throws an
  /// [ArgumentError] naming `zone`, in every build, changing nothing and
  /// notifying nothing. A calendar listening builds again at a notify, so a
  /// host sets the zone outside a build.
  @override
  Location? get zone {
    return _zone;
  }

  set zone(Location? value) {
    if (value == null && !allowsDeviceZone) {
      throw ArgumentError.value(
        value,
        "zone",
        "This store reads a named zone's clock and takes no device clock",
      );
    }
    if (value == _zone) {
      return;
    }
    final commit = prepareZone(value);
    _zone = value;
    commit();
  }

  /// Whether [zone] may be set to null, the device's clock: true here. A
  /// store whose source keeps no device clock answers false, and its
  /// [zone] setter then throws an [ArgumentError] at null, in every build,
  /// changing nothing and notifying nothing; a host's store opts in by
  /// overriding it. A picker of the store's zone offers the device's zone
  /// only where it is true.
  bool get allowsDeviceZone {
    return true;
  }

  /// Builds what this store will hold under the zone [next], changing
  /// nothing, and answers the function that puts it in place and notifies
  /// the listeners. A store that files entries overrides it, and what it
  /// throws, as a time [next] cannot represent does, leaves the store as it
  /// was. Here it answers [notifyListeners].
  @protected
  VoidCallback prepareZone(Location? next) {
    return notifyListeners;
  }

  /// Follows from the shown range's days alone: ready once none of them is
  /// unread or [readFailed], failed while one is [readFailed], and loading
  /// otherwise.
  CalendarLoadStatus get status;

  /// While [status] is [CalendarLoadStatus.failed], the error of the
  /// latest failed read among those whose [readFailed] marks stand on the
  /// shown range's days; null otherwise.
  Object? get loadError;

  /// Shows [first] to [last], both inclusive, reading its days marked
  /// [readFailed] and those not read yet, which ends their marks: the
  /// marked ones with a read of their own though a read is on the way, as
  /// [retry] does, and the other unread ones with one read from the first
  /// to the last of them, or with none where one read on the way covers
  /// them all. Throws an [ArgumentError], in every build, naming `last` for
  /// a [last] whose day comes before [first]'s.
  ///
  /// A store that reads ahead of the shown range, as a caching store given
  /// a read-ahead does, reads the marked and unread days beside the range
  /// too, and ends their [readFailed] marks with the range's, in the same
  /// read; a read on the way then covers the days to read only where it
  /// covers the read-ahead's days as well.
  void show(DateTime first, DateTime last);

  /// Ends the [readFailed] marks of the shown range's days and, where
  /// given, of the days from [first] to [last], both inclusive, and reads
  /// those of them marked or not read yet: the marked ones with a read of
  /// their own though a read is on the way, and, of each of the two
  /// ranges, the other unread ones with one read from the first to the
  /// last of them, or with none where one read on the way covers them all.
  /// Throws an [ArgumentError] where one of [first] and [last] is given
  /// without the other.
  ///
  /// A store that reads ahead of the shown range, as [show] does, ends the
  /// marks of the read-ahead's days and reads them with the shown range's,
  /// in the same read; a read on the way then covers the days to read only
  /// where it covers the read-ahead's days as well.
  @override
  void retry([DateTime? first, DateTime? last]);

  /// Takes every entry with a part in the days from [first] to [last],
  /// both inclusive, to have changed at its source, so the store answers
  /// those days anew. A store that reads such a day again only once a
  /// [prefetch] or a [show] covers it reports the day stale through
  /// [notifyStaleDays], so the widgets showing it ask for it.
  void invalidate(DateTime first, DateTime last);

  /// Takes every entry to have changed at its source, so the store answers
  /// every day anew. Completes once the shown range is answered anew, or
  /// fails with the error that kept it from being read. A store that reads
  /// a changed day again only once a [prefetch] or a [show] covers it
  /// reports the days stale through [notifyStaleDays], so the widgets
  /// showing them ask for them.
  Future<void> refresh();

  /// Whether the shown range is exactly [first] to [last].
  bool isShown(DateTime first, DateTime last);

  /// Whether the shown range holds every day from [first] to [last].
  bool isWithinShown(DateTime first, DateTime last);

  /// The load state of the days from [first] to [last]: [status] where
  /// they are the shown range ([isShown]), and otherwise the reader's walk
  /// of their days ([CalendarEntryReader.statusOf]).
  @override
  CalendarLoadStatus statusOf(DateTime first, DateTime last) {
    if (isShown(first, last)) {
      return status;
    }
    return super.statusOf(first, last);
  }

  /// The error of the failed read of the days from [first] to [last]:
  /// [loadError] where they are the shown range ([isShown]), and otherwise
  /// the reader's answer ([CalendarEntryReader.loadErrorOf]).
  @override
  Object? loadErrorOf(DateTime first, DateTime last) {
    if (isShown(first, last)) {
      return loadError;
    }
    return super.loadErrorOf(first, last);
  }

  /// Stores [draft]; completes with the entry as the store's source stored
  /// it, which has an id, or fails with the error that kept it from being
  /// stored. A draft outside [hours] fails with a [CalendarHoursException].
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft);

  /// Writes [entry] over the stored entry its id names; completes with the
  /// entry as the store's source stored it, or fails with the error that
  /// kept it from being stored. An entry with no id fails with an
  /// [ArgumentError], and one [hoursRefusalOf] refuses with a
  /// [CalendarHoursException].
  Future<CalendarEntry<T>> update(CalendarEntry<T> entry);

  /// Writes a grid move or resize to [requested], whose id names a stored
  /// entry, whether or not it shares time with another entry; completes
  /// with the entry as the store's source stored it, or fails with the
  /// error that kept it from being stored, the stored entry showing again.
  /// An entry with no id fails with an [ArgumentError], and one
  /// [hoursRefusalOf] refuses with a [CalendarHoursException].
  Future<CalendarEntry<T>> requestMove(CalendarEntry<T> requested);

  /// Deletes the entry [id]; completes once the store's source deleted it,
  /// or fails with the error that kept it from being deleted, the entry
  /// staying stored.
  Future<void> requestDelete(String id);

  /// Whether this store may hold series of entries ([CalendarSeries]):
  /// whether its series writes store them and its reads answer their
  /// occurrences as entries, whether or not it holds one now. False here,
  /// for a store whose series writes fail with an [UnsupportedError]; a
  /// store that may hold series overrides it with [storedSeries] and the
  /// series writes.
  bool get allowsSeries {
    return false;
  }

  /// The series [id] names, as this store holds it, or null where it holds
  /// none of that id: null here, for a store that holds no series.
  CalendarSeries<T>? storedSeries(String id) {
    return null;
  }

  CalendarEditPolicy<T>? _conflictPolicy;

  /// The policy [occurrenceConflictsBetween] asks; null, the default, for
  /// none. Setting one not `==` to this one notifies the listeners once,
  /// and an equal one changes nothing.
  CalendarEditPolicy<T>? get conflictPolicy {
    return _conflictPolicy;
  }

  set conflictPolicy(CalendarEditPolicy<T>? value) {
    if (value == _conflictPolicy) {
      return;
    }
    _conflictPolicy = value;
    notifyListeners();
  }

  /// The occurrences with a part in a read day from [first] to [last] that
  /// [conflictPolicy]'s booking rules refuse as they stand, the overlap
  /// rule among them, each a [CalendarOccurrenceCheck] of its key, its
  /// times and its problems, in the order of the occurrences' starts, then
  /// of their dates, then of the report's answer.
  ///
  /// It asks a [CalendarStoreConflictReport] over this store and
  /// [conflictPolicy], at the device's time on the store's clock, for the
  /// occurrences alone: each timed occurrence [entriesBetween] shows over
  /// the range, with a part in a day of it that [isRead] answers true for,
  /// as the store shows it, a pending move's requested entry in place of
  /// its stored one, is asked of every booking rule as it stands. So under
  /// a per-resource policy such as `NoResourceOverlapsPolicy` an
  /// occurrence is refused for each timed entry sharing one of its
  /// resources and its time, and one booked on no resource reports none;
  /// under `NoOverlapsPolicy` for each timed entry sharing its time,
  /// whatever the resources; and a rule whose range holds a day the store
  /// has not read refuses it as [CalendarScheduleUnreadDays]. It answers
  /// none where the store may hold no series ([allowsSeries]) and where
  /// [conflictPolicy] is null. It works the answer out when asked, from
  /// what the store holds, and changes nothing, so a read or a write that
  /// changes it notifies as its own.
  List<CalendarOccurrenceCheck> occurrenceConflictsBetween(
    DateTime first,
    DateTime last,
  ) {
    final policy = _conflictPolicy;
    if (!allowsSeries || policy == null) {
      return const <CalendarOccurrenceCheck>[];
    }
    final conflicts = CalendarStoreConflictReport<T>(
      reader: this,
      policy: policy,
    ).conflictsBetween(CalendarConflictQuery(first: first, last: last));
    final checks = <CalendarOccurrenceCheck>[
      for (final conflict in conflicts)
        CalendarOccurrenceCheck(
          key: conflict.entry.occurrenceKey!,
          start: conflict.entry.start,
          end: conflict.entry.end,
          problems: conflict.problems,
        ),
    ];
    // A stable sort, so two checks of one start and date keep the
    // report's order.
    mergeSort(
      checks,
      compare: (a, b) {
        final order = a.start.compareTo(b.start);
        return order != 0
            ? order
            : occurrenceKeyDay(a.key).compareTo(occurrenceKeyDay(b.key));
      },
    );
    return checks;
  }

  /// Stores [series], checking each occurrence it writes under [rules]
  /// over their horizon, and completes with what the store stored, or
  /// fails with a [CalendarSeriesRefusedException] naming the occurrences
  /// the check, or the series source a caching store writes through,
  /// refuses, storing nothing of the write, the days a caching store read
  /// for it, through its check or around a named occurrence's date, filling
  /// as any read's do. Here it fails with an
  /// [UnsupportedError], as a store that may hold no series does
  /// ([allowsSeries]).
  Future<CalendarSeriesWrite<T>> createSeries(
    CalendarSeries<T> series,
    CalendarSeriesRules<T> rules,
  ) async {
    throw UnsupportedError("This store holds no series");
  }

  /// Writes [edit] over the occurrences its scope reaches, checking each
  /// occurrence it writes under [rules] over their horizon, and completes
  /// with what the store stored, or fails with a
  /// [CalendarSeriesRefusedException] naming the occurrences the check, or
  /// the series source a caching store writes through, refuses, storing
  /// nothing of the write, the days a caching store read for it, through
  /// its check or around a named occurrence's date, filling as any read's
  /// do. Here it fails with an [UnsupportedError], as a store that may hold
  /// no series does ([allowsSeries]).
  Future<CalendarSeriesWrite<T>> updateOccurrences(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) async {
    throw UnsupportedError("This store holds no series");
  }

  /// What this store takes of [edit] before it writes it: the scopes under
  /// which its [updateOccurrences] of the edit is not refused before its
  /// check, whatever the edit's own scope, whether a repeat changed from
  /// the occurrence may be written, the days the write moves the series'
  /// dates by, and the series' repeat from the occurrence on, as
  /// [CalendarOccurrenceEditOptions] states them. Null where the store may
  /// hold no series ([allowsSeries]) or holds no live occurrence of the
  /// id [edit]'s entry has.
  ///
  /// It answers what the store takes once no write is in flight, works the
  /// answer out when asked, synchronously, and changes nothing: it reads
  /// nothing through a source, asks no booking rule, files nothing and
  /// notifies nothing. Neither answer reads [rules]'
  /// [CalendarSeriesRules.horizonDays], which bounds only a write's check,
  /// so a caller may ask with any horizon.
  ///
  /// By default it answers what the writes of `CalendarSeriesTemplate`
  /// take, over the occurrence [storedSeries] and [storedEntry] answer;
  /// a store whose series writes are its own overrides it to answer what
  /// they take. Throws what [rules]' policy throws.
  CalendarOccurrenceEditOptions? occurrenceEditOptions(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) {
    if (!allowsSeries) {
      return null;
    }
    final occurrence = heldOccurrenceOf<T>(this, edit.entry.id!);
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

  /// What this store takes of [delete] before it deletes: the scopes
  /// under which its [deleteOccurrences] is not refused before its check,
  /// whatever the delete's own scope, as [CalendarOccurrenceDeleteOptions]
  /// states them. Null where the store may hold no series ([allowsSeries])
  /// or holds no live occurrence of [delete]'s id.
  ///
  /// It answers as [occurrenceEditOptions] does: once no write is in
  /// flight, synchronously, changing nothing and reading no source, and
  /// with any horizon, which it does not read. By default it answers what
  /// the writes of `CalendarSeriesTemplate` take, over the occurrence
  /// [storedSeries] and [storedEntry] answer; a store whose series writes
  /// are its own overrides it to answer what they take. Throws what
  /// [rules]' policy throws.
  CalendarOccurrenceDeleteOptions? occurrenceDeleteOptions(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) {
    if (!allowsSeries) {
      return null;
    }
    final occurrence = heldOccurrenceOf<T>(this, delete.id);
    if (occurrence == null) {
      return null;
    }
    return occurrenceDeleteOptionsOf<T>(
      occurrence: occurrence,
      rules: rules,
      zone: zone,
    );
  }

  /// Deletes the occurrence [delete] names and those its scope reaches,
  /// asking [rules]' policy whether each it removes may be deleted, and
  /// completes with what the store stored, or fails with a
  /// [CalendarSeriesRefusedException] naming the occurrences it, or that
  /// series source, refuses, storing nothing of the write, the days a
  /// caching store read for it, through its check or around a named
  /// occurrence's date, filling as any read's do. Here it fails with an
  /// [UnsupportedError], as a store that may hold no series does
  /// ([allowsSeries]).
  Future<CalendarSeriesWrite<T>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) async {
    throw UnsupportedError("This store holds no series");
  }

  /// The refusal of [entry] for [hours], or null when the hours hold its
  /// start and its end as [entry]'s kind ([CalendarDayHours.holdsTimes]),
  /// or when it keeps the start, the end and the kind of the stored entry
  /// its id names. It reads [entry] in the store's zone, where it has one.
  ///
  /// Throws an [ArgumentError] for a time the zone cannot represent, a time
  /// whose offset there is not a whole number of minutes or an all-day date
  /// its clock skips.
  @protected
  CalendarHoursException? hoursRefusalOf(CalendarEntry<T> entry) {
    final zoned = zonedEntryOf(entry, _zone);
    final id = zoned.id;
    final stored = id == null ? null : storedEntry(id);
    if (stored != null &&
        sameTime(stored.start, zoned.start) &&
        sameTime(stored.end, zoned.end) &&
        stored.isAllDay == zoned.isAllDay) {
      return null;
    }
    if (hours.holdsTimes(zoned.start, zoned.end, isAllDay: zoned.isAllDay)) {
      return null;
    }
    return CalendarHoursException(
      hours: hours,
      start: zoned.start,
      end: zoned.end,
    );
  }
}

/// The entries a store holds, by id and by day, and its pending writes,
/// answering the reads of [CalendarStore].
///
/// Each open day keeps the stored entries covering it in one list, sorted
/// by start, end, title and id, which is a total order since ids are
/// distinct. Each pending write keeps the entry its id shows, the
/// requested entry of a move or else the stored one, in one more list in
/// that order. A read takes each open day's list less its pending ids as
/// one sorted run and the pending list as another, and merges them, so it
/// costs the entries it answers and a log of the runs, with no sort of
/// entries.
///
/// Each stored entry has a head day ([_StoredFiling.headDay]), the least
/// open day it is filed under, and each open day keeps beside its list the
/// heads of that list, the entries whose head day it is, in the list's
/// order. Every open day an entry covers files it, so a read of a range of
/// days takes the whole list of the first day of the range holding one,
/// and only the heads of each later day: it examines each entry once,
/// however many of the days it covers, in the order a read examining every
/// filing and passing over those it has seen visits them.
///
/// A walk over a span of days reads the days of one set that lie in it:
/// the open days, for a read of a range or a write of an entry; and a
/// resource's filed days, for [visitBooked]. It steps through the span,
/// looking each day up in the set, where the span holds no more days than
/// the set, and otherwise sorts the set's days in the span. So a write of
/// an entry covering millions of days costs the open days, not the
/// entry's. With [opensEveryDay], a write walks every day its entry covers
/// instead, filing it under each.
///
/// Without [opensEveryDay], each stored entry is also held in a span
/// filing: in the aligned blocks of a power of two days that tile its days,
/// the largest that fit, at most two of each size. [open] finds the entries
/// covering a day it opens by looking the day up in the one block of each
/// size holding it, so it costs the entries covering the days it opens and
/// one lookup per size, not every entry stored.
///
/// Each resource keeps its own filings beside them: the entries booked on
/// it per open day, as the open days' lists file them, with the heads of
/// each, and the pending entries booked on it, so [visitBooked] examines
/// the entries of the resources it is given and no other.
///
/// With [tracksSeries], it also keeps the ids of the stored occurrences of
/// each series, by the series id of their `occurrenceKey`, which
/// [occurrenceIdsOf] answers.
///
/// Days are [CalendarDates.dayNumber]s, on the clock of the entries' times.
class CalendarEntryIndex<T> {
  /// An empty index. With [opensEveryDay], [put] opens every day an entry
  /// covers, and a day [put] or [forget] empties closes; otherwise only
  /// [open] opens a day, and an open day stays open until [clear]. With
  /// [tracksSeries], each write keeps [occurrenceIdsOf] in step.
  CalendarEntryIndex({required this.opensEveryDay, this.tracksSeries = false})
    : _spans = opensEveryDay ? null : <Map<int, Set<_StoredFiling<T>>>>[];

  /// Whether every day a stored entry covers is open, and only those.
  final bool opensEveryDay;

  /// Whether the index keeps the stored ids of each series' occurrences.
  final bool tracksSeries;

  /// The stored ids of each series' occurrences, by series id, each set
  /// not empty; filled only with [tracksSeries].
  final Map<String, Set<String>> _bySeries = <String, Set<String>>{};

  /// The record of each stored entry, by id, in the order the entries were
  /// stored: a [put] of a held id stores its entry last, and a [putAll] of
  /// one keeps its place. Each record's [_StoredFiling.order] follows it.
  final Map<String, _StoredFiling<T>> _stored = <String, _StoredFiling<T>>{};

  /// The [_StoredFiling.order] of the next record [_stored] appends.
  int _nextOrder = 0;

  /// The span filing, null with [opensEveryDay]: at each level `l`, by a
  /// block's number `i`, the records held in the block of the days from
  /// `i * 2^l` to `(i + 1) * 2^l - 1`. Each record is held in the aligned
  /// blocks tiling its days ([_spanBlocksOf]); a block holding none, and
  /// the last levels holding no block, are dropped.
  final List<Map<int, Set<_StoredFiling<T>>>>? _spans;

  /// Each open day's stored entries, in [compareCalendarEntries]'s order.
  final Map<int, List<CalendarEntry<T>>> _byDay =
      <int, List<CalendarEntry<T>>>{};

  /// Each open day's heads: the entries of its [_byDay] list whose
  /// [_StoredFiling.headDay] it is, in that list's order; a day with none
  /// has no list.
  final Map<int, List<CalendarEntry<T>>> _headsByDay =
      <int, List<CalendarEntry<T>>>{};

  /// An entry per pending id: what it files in [_pendingList], or null
  /// when it files none.
  final Map<String, _Filed<T>?> _pending = <String, _Filed<T>?>{};

  /// The entries the pending ids show, in [compareCalendarEntries]'s order,
  /// each with the days it covers.
  final List<_Filed<T>> _pendingList = <_Filed<T>>[];

  /// The pending ids that show the stored entry, as it is stored meanwhile.
  final Set<String> _showsStored = <String>{};

  /// Each resource's stored entries per open day, in no set order: exactly
  /// the filings of [_byDay] of the entries booked on it, each the entry's
  /// record, so a read takes an entry's days and head day without working
  /// them out.
  final Map<CalendarResource, Map<int, List<_StoredFiling<T>>>> _byResource =
      <CalendarResource, Map<int, List<_StoredFiling<T>>>>{};

  /// Each resource's heads per open day: the filings of its [_byResource]
  /// list of the day whose [_StoredFiling.headDay] it is, in that list's
  /// order; a day with none has no list, and a resource with no day no map.
  final Map<CalendarResource, Map<int, List<_StoredFiling<T>>>>
  _headsByResource = <CalendarResource, Map<int, List<_StoredFiling<T>>>>{};

  /// Each resource's entries of [_pendingList] booked on it, in no set
  /// order.
  final Map<CalendarResource, List<_Filed<T>>> _pendingByResource =
      <CalendarResource, List<_Filed<T>>>{};

  /// The entry [id] as stored.
  CalendarEntry<T>? stored(String id) {
    return _stored[id]?.entry;
  }

  /// The ids of the stored entries whose `occurrenceKey` names the series
  /// [seriesId]: an unmodifiable view, which the index's later writes
  /// change, empty where none is stored or the index does not track series
  /// ([tracksSeries]).
  Set<String> occurrenceIdsOf(String seriesId) {
    final ids = _bySeries[seriesId];
    if (ids == null) {
      return const <String>{};
    }
    return UnmodifiableSetView<String>(ids);
  }

  /// Files [entry]'s id under its series, where the index tracks series and
  /// [entry] is an occurrence.
  void _trackSeries(CalendarEntry<T> entry) {
    if (!tracksSeries) {
      return;
    }
    final key = entry.occurrenceKey;
    if (key == null) {
      return;
    }
    (_bySeries[key.seriesId] ??= <String>{}).add(entry.id!);
  }

  /// Unfiles [entry]'s id from its series, where the index tracks series
  /// and [entry] is an occurrence.
  void _untrackSeries(CalendarEntry<T> entry) {
    if (!tracksSeries) {
      return;
    }
    final key = entry.occurrenceKey;
    if (key == null) {
      return;
    }
    final ids = _bySeries[key.seriesId];
    if (ids == null) {
      return;
    }
    ids.remove(entry.id);
    if (ids.isEmpty) {
      _bySeries.remove(key.seriesId);
    }
  }

  /// Every stored entry, in no set order.
  Iterable<CalendarEntry<T>> get storedEntries {
    return _stored.values.map((stored) {
      return stored.entry;
    });
  }

  /// The record of [entry], stored [order]th, filed under no day.
  _StoredFiling<T> _recordOf(CalendarEntry<T> entry, int order) {
    return _StoredFiling<T>(
      entry,
      _firstDayOf(entry),
      _lastDayOf(entry),
      order,
    );
  }

  /// Calls [block] with the level and the number of each aligned block
  /// tiling the days from [first] to [last]: from the first day on, the
  /// largest block that starts there, is aligned to its size and ends by
  /// [last]. A block of level `l` holds `2^l` days, and a day's block at it
  /// is the day shifted right by `l`, which floors a negative day. None
  /// where [last] is before [first].
  static void _spanBlocksOf(
    int first,
    int last,
    void Function(int level, int number) block,
  ) {
    var day = first;
    while (day <= last) {
      var level = 0;
      while (true) {
        final next = level + 1;
        if ((day >> next) << next != day || day + (1 << next) - 1 > last) {
          break;
        }
        level = next;
      }
      block(level, day >> level);
      day += 1 << level;
    }
  }

  /// Holds [record] in the span filing, where the index keeps one.
  void _holdSpans(_StoredFiling<T> record) {
    final spans = _spans;
    if (spans == null) {
      return;
    }
    _spanBlocksOf(record.firstDay, record.lastDay, (level, number) {
      while (spans.length <= level) {
        spans.add(<int, Set<_StoredFiling<T>>>{});
      }
      (spans[level][number] ??= <_StoredFiling<T>>{}).add(record);
    });
  }

  /// Takes [record] out of the span filing, where the index keeps one,
  /// dropping a block it empties and the last levels left holding none.
  void _releaseSpans(_StoredFiling<T> record) {
    final spans = _spans;
    if (spans == null) {
      return;
    }
    _spanBlocksOf(record.firstDay, record.lastDay, (level, number) {
      final blocks = spans[level];
      final held = blocks[number];
      if (held != null && held.remove(record) && held.isEmpty) {
        blocks.remove(number);
      }
    });
    while (spans.isNotEmpty && spans.last.isEmpty) {
      spans.removeLast();
    }
  }

  /// The stored entries filed under [day], in order; a new list, empty
  /// when [day] is not open.
  List<CalendarEntry<T>> storedOn(int day) {
    return List<CalendarEntry<T>>.of(_byDay[day] ?? const <Never>[]);
  }

  /// Whether [day] is open.
  bool isOpen(int day) {
    return _byDay.containsKey(day);
  }

  /// The open days, in no set order.
  Iterable<int> get openDays {
    return _byDay.keys;
  }

  /// Stores [entry], whose id no stored entry has, without filing it under
  /// any day; false, changing nothing, when one has. A pending id that
  /// shows the stored entry shows this one.
  bool addIfAbsent(CalendarEntry<T> entry) {
    final id = entry.id!;
    if (_stored.containsKey(id)) {
      return false;
    }
    final record = _recordOf(entry, _nextOrder++);
    _stored[id] = record;
    _holdSpans(record);
    _trackSeries(entry);
    _showStored(id, entry);
    return true;
  }

  /// Opens each of [days] that is not open, or, given none, every day a
  /// stored entry covers that is not open, and files under the days it
  /// opens every stored entry covering them, moving an entry's head day to
  /// the least of them where it precedes its head day or it has none.
  ///
  /// Given days without [opensEveryDay], it looks each day it opens up in
  /// the span filing, one block per level, and files the entries it finds
  /// there in the order they were stored. Otherwise one pass over the
  /// stored entries files each under the opened days it covers. One sort
  /// per opened day orders its list. Once every day is filed, the heads of
  /// each opened day are taken once, and each heads list an entry's head
  /// left is filtered once.
  void open([Iterable<int>? days]) {
    final opened = <int, List<_StoredFiling<T>>>{};
    // Each record whose head the walk moves, with its head day before the
    // call.
    final moved = Map<_StoredFiling<T>, int?>.identity();
    void file(_StoredFiling<T> record, int day) {
      final head = record.headDay;
      if (head == null || day < head) {
        if (!moved.containsKey(record)) {
          moved[record] = head;
        }
        record.headDay = day;
      }
      if (record.entry.resources.isNotEmpty) {
        _fileBooked(record, day);
      }
    }

    if (days == null) {
      for (final record in _stored.values) {
        noteEntryIndexOpenExamine();
        for (var day = record.firstDay; day <= record.lastDay; day++) {
          if (_byDay.containsKey(day)) {
            continue;
          }
          (opened[day] ??= <_StoredFiling<T>>[]).add(record);
          file(record, day);
        }
      }
    } else {
      int? first;
      int? last;
      for (final day in days) {
        if (!_byDay.containsKey(day) && !opened.containsKey(day)) {
          opened[day] = <_StoredFiling<T>>[];
          first = first == null ? day : math.min(first, day);
          last = last == null ? day : math.max(last, day);
        }
      }
      if (first == null || last == null) {
        return;
      }
      final spans = _spans;
      if (spans != null) {
        for (final MapEntry(key: day, value: records) in opened.entries) {
          for (var level = 0; level < spans.length; level++) {
            noteEntryIndexOpenExamine();
            final held = spans[level][day >> level];
            if (held == null) {
              continue;
            }
            for (final record in held) {
              noteEntryIndexOpenExamine();
              records.add(record);
            }
          }
          // Filed in the order [_stored] holds them, as a walk of it files.
          records.sort(_compareOrder);
          for (final record in records) {
            file(record, day);
          }
        }
        _fileOpened(opened, moved);
        return;
      }
      for (final record in _stored.values) {
        noteEntryIndexOpenExamine();
        final from = math.max(record.firstDay, first);
        final to = math.min(record.lastDay, last);
        for (final day in _daysIn(opened, from, to)) {
          final list = opened[day];
          if (list == null) {
            continue;
          }
          list.add(record);
          file(record, day);
        }
      }
    }
    _fileOpened(opened, moved);
  }

  /// Files the records [open] found for each day it opens in [opened], in
  /// the order its walk filed them under the resources, under [_byDay] in
  /// order; then takes each opened day's heads, and filters each heads list
  /// a head of [moved], each with its head day before the call, left.
  void _fileOpened(
    Map<int, List<_StoredFiling<T>>> opened,
    Map<_StoredFiling<T>, int?> moved,
  ) {
    for (final MapEntry(key: day, value: records) in opened.entries) {
      // The resource lists of a day just opened hold its records in this
      // order, so their heads are appended in it before the sort.
      for (final record in records) {
        if (record.headDay == day) {
          _fileBookedHead(record, day);
        }
      }
      records.sort(_compareFiled);
      _byDay[day] = <CalendarEntry<T>>[
        for (final record in records) record.entry,
      ];
      final heads = <CalendarEntry<T>>[
        for (final record in records)
          if (record.headDay == day) record.entry,
      ];
      if (heads.isNotEmpty) {
        _headsByDay[day] = heads;
      }
    }
    final leftDays = <int, Set<String>>{};
    final leftResourceDays = <CalendarResource, Set<int>>{};
    for (final MapEntry(key: record, value: head) in moved.entries) {
      if (head == null) {
        continue;
      }
      (leftDays[head] ??= <String>{}).add(record.entry.id!);
      for (final resource in record.entry.resources) {
        (leftResourceDays[resource] ??= <int>{}).add(head);
      }
    }
    for (final MapEntry(key: day, value: ids) in leftDays.entries) {
      final heads = _headsByDay[day]!;
      heads.removeWhere((entry) {
        return ids.contains(entry.id);
      });
      if (heads.isEmpty) {
        _headsByDay.remove(day);
      }
    }
    for (final MapEntry(key: resource, value: days)
        in leftResourceDays.entries) {
      final byDay = _headsByResource[resource]!;
      for (final day in days) {
        final heads = byDay[day]!;
        heads.removeWhere((filed) {
          return filed.headDay != day;
        });
        if (heads.isEmpty) {
          byDay.remove(day);
        }
      }
      if (byDay.isEmpty) {
        _headsByResource.remove(resource);
      }
    }
  }

  /// Stores [entry] in place of the entry its id names, if any: unfiles
  /// the old one and files the new one under the days it covers, every one
  /// with [opensEveryDay], otherwise the open ones. A pending id that
  /// shows the stored entry shows this one.
  void put(CalendarEntry<T> entry) {
    final id = entry.id!;
    forget(id);
    final record = _recordOf(entry, _nextOrder++);
    _stored[id] = record;
    _holdSpans(record);
    _trackSeries(entry);
    _showStored(id, entry);
    for (final day in _filedDaysIn(record.firstDay, record.lastDay)) {
      var list = _byDay[day];
      if (list == null) {
        if (!opensEveryDay) {
          continue;
        }
        list = _byDay[day] = <CalendarEntry<T>>[];
      }
      _insert(list, entry);
      // The walk is in ascending order, so the first day filed is the head.
      if (record.headDay == null) {
        record.headDay = day;
        _insert(_headsByDay[day] ??= <CalendarEntry<T>>[], entry);
      }
      if (entry.resources.isNotEmpty) {
        _fileBooked(record, day);
        if (record.headDay == day) {
          _fileBookedHead(record, day);
        }
      }
    }
  }

  /// Stores each of [entries] as [put] does, the last of those sharing an
  /// id in its place. Each day the entries or those they replace cover is
  /// filtered once and merged once, and so is each day's heads list, so
  /// filing many entries under a day costs a sort of them and the day's
  /// length, not a shift of the day's list per entry.
  void putAll(Iterable<CalendarEntry<T>> entries) {
    final byId = <String, CalendarEntry<T>>{
      for (final entry in entries) entry.id!: entry,
    };
    final removed = <int, Set<String>>{};
    final removedHeads = <int, Set<String>>{};
    final added = <int, List<CalendarEntry<T>>>{};
    final addedHeads = <int, List<CalendarEntry<T>>>{};
    // The resource days whose heads an unfiling's swap moved, rebuilt once
    // each after every filing.
    final rebuilt = <CalendarResource, Set<int>>{};
    for (final MapEntry(key: id, value: entry) in byId.entries) {
      final old = _stored[id];
      if (old != null) {
        _releaseSpans(old);
        _untrackSeries(old.entry);
        final head = old.headDay;
        if (head != null) {
          (removedHeads[head] ??= <String>{}).add(id);
        }
        for (final day in _filedDaysIn(old.firstDay, old.lastDay)) {
          if (_byDay.containsKey(day)) {
            (removed[day] ??= <String>{}).add(id);
            _unfileBooked(old, day, rebuilt);
          }
        }
      }
      final record = _recordOf(entry, old?.order ?? _nextOrder++);
      _stored[id] = record;
      _holdSpans(record);
      _trackSeries(entry);
      _showStored(id, entry);
      for (final day in _filedDaysIn(record.firstDay, record.lastDay)) {
        if (opensEveryDay || _byDay.containsKey(day)) {
          (added[day] ??= <CalendarEntry<T>>[]).add(entry);
          if (record.headDay == null) {
            record.headDay = day;
            (addedHeads[day] ??= <CalendarEntry<T>>[]).add(entry);
          }
          if (entry.resources.isNotEmpty) {
            _fileBooked(record, day);
            if (record.headDay == day) {
              _fileBookedHead(record, day);
            }
          }
        }
      }
    }
    for (final MapEntry(key: day, value: ids) in removed.entries) {
      final list = _byDay[day]!;
      list.removeWhere((entry) {
        return ids.contains(entry.id);
      });
      if (opensEveryDay && list.isEmpty) {
        _byDay.remove(day);
      }
    }
    for (final MapEntry(key: day, value: ids) in removedHeads.entries) {
      final heads = _headsByDay[day]!;
      heads.removeWhere((entry) {
        return ids.contains(entry.id);
      });
      if (heads.isEmpty) {
        _headsByDay.remove(day);
      }
    }
    for (final MapEntry(key: day, value: list) in added.entries) {
      _insertAll(_byDay[day] ??= <CalendarEntry<T>>[], list);
    }
    for (final MapEntry(key: day, value: list) in addedHeads.entries) {
      _insertAll(_headsByDay[day] ??= <CalendarEntry<T>>[], list);
    }
    for (final MapEntry(key: resource, value: days) in rebuilt.entries) {
      for (final day in days) {
        _rebuildHeads(resource, day);
      }
    }
  }

  /// Removes the entry [id] and unfiles it; answers it, or null when none
  /// is stored. A pending id that shows the stored entry then shows none.
  CalendarEntry<T>? forget(String id) {
    final old = _stored.remove(id);
    if (old == null) {
      return null;
    }
    final entry = old.entry;
    _releaseSpans(old);
    _untrackSeries(entry);
    _showStored(id, null);
    for (final day in _filedDaysIn(old.firstDay, old.lastDay)) {
      final list = _byDay[day];
      if (list == null) {
        continue;
      }
      _remove(list, entry);
      if (old.headDay == day) {
        final heads = _headsByDay[day]!;
        _remove(heads, entry);
        if (heads.isEmpty) {
          _headsByDay.remove(day);
        }
      }
      _unfileBooked(old, day, null);
      if (opensEveryDay && list.isEmpty) {
        _byDay.remove(day);
      }
    }
    return entry;
  }

  /// Removes every entry, day and pending write.
  void clear() {
    _stored.clear();
    _nextOrder = 0;
    _spans?.clear();
    _byDay.clear();
    _headsByDay.clear();
    _pending.clear();
    _pendingList.clear();
    _showsStored.clear();
    _byResource.clear();
    _headsByResource.clear();
    _pendingByResource.clear();
    _bySeries.clear();
  }

  /// Whether a write on [id] runs.
  bool isPending(String id) {
    return _pending.containsKey(id);
  }

  /// Marks [id] pending, showing [shown] or, when null, the stored entry
  /// if there is one, as [put], [putAll] and [forget] change it meanwhile.
  /// False, changing nothing, when [id] is pending already.
  bool lock(String id, CalendarEntry<T>? shown) {
    if (_pending.containsKey(id)) {
      return false;
    }
    if (shown == null) {
      _showsStored.add(id);
    }
    final filed = _filedOf(shown ?? _stored[id]?.entry);
    _pending[id] = filed;
    if (filed != null) {
      _insertPending(filed);
    }
    return true;
  }

  /// Ends the pending write on [id], if any.
  void release(String id) {
    if (!_pending.containsKey(id)) {
      return;
    }
    _showsStored.remove(id);
    final filed = _pending.remove(id);
    if (filed != null) {
      _removePending(filed);
    }
  }

  /// Shows [entry], or none when null, for [id] where its pending write
  /// shows the stored entry.
  void _showStored(String id, CalendarEntry<T>? entry) {
    if (!_showsStored.contains(id)) {
      return;
    }
    final filed = _pending[id];
    if (filed != null) {
      _removePending(filed);
    }
    final shown = _filedOf(entry);
    _pending[id] = shown;
    if (shown != null) {
      _insertPending(shown);
    }
  }

  /// A new index holding each stored and pending entry through [convert],
  /// of the same [opensEveryDay] and [tracksSeries], with the pending ids
  /// locked as they are here and [days] opened as [open] opens them, none
  /// given opening every day an entry covers. Throws what [convert] throws,
  /// leaving this index as it was.
  CalendarEntryIndex<T> refiled(
    CalendarEntry<T> Function(CalendarEntry<T> entry) convert, {
    Iterable<int>? days,
  }) {
    final next = CalendarEntryIndex<T>(
      opensEveryDay: opensEveryDay,
      tracksSeries: tracksSeries,
    );
    for (final MapEntry(key: id, value: stored) in _stored.entries) {
      final converted = convert(stored.entry);
      final record = next._recordOf(converted, next._nextOrder++);
      next._stored[id] = record;
      next._holdSpans(record);
      next._trackSeries(converted);
    }
    next.open(days);
    for (final MapEntry(key: id, value: filed) in _pending.entries) {
      final CalendarEntry<T>? shown;
      if (_showsStored.contains(id)) {
        next._showsStored.add(id);
        shown = next._stored[id]?.entry;
      } else {
        shown = filed == null ? null : convert(filed.entry);
      }
      final refiled = _filedOf(shown);
      next._pending[id] = refiled;
      if (refiled != null) {
        next._pendingList.add(refiled);
        next._filePendingBooked(refiled);
      }
    }
    next._pendingList.sort(_compareFiled);
    return next;
  }

  /// The entries shown on [day]: its stored entries whose ids are not
  /// pending, and the pending entries covering it, merged in order.
  List<CalendarShownEntry<T>> entriesOn(int day) {
    final stored = _byDay[day] ?? const <Never>[];
    final anyPending = _pending.isNotEmpty;
    final shown = <CalendarShownEntry<T>>[];
    var i = 0;
    var j = 0;
    while (true) {
      while (anyPending &&
          i < stored.length &&
          _pending.containsKey(stored[i].id)) {
        i++;
      }
      while (j < _pendingList.length && !_pendingList[j].covers(day)) {
        j++;
      }
      if (i == stored.length && j == _pendingList.length) {
        return shown;
      }
      if (j == _pendingList.length ||
          (i < stored.length &&
              compareCalendarEntries(stored[i], _pendingList[j].entry) < 0)) {
        shown.add(CalendarShownEntry<T>(stored[i], pending: false));
        i++;
      } else {
        shown.add(CalendarShownEntry<T>(_pendingList[j].entry, pending: true));
        j++;
      }
    }
  }

  /// The entries shown on any day from [first] to [last], each once.
  ///
  /// Each open day of the range adds as one run, less its pending ids, its
  /// list on the first such day and its heads list on each later one, so
  /// no entry comes in two runs; and the pending entries meeting the range
  /// add one more. The runs are merged in rounds through one scratch list.
  List<CalendarShownEntry<T>> entriesBetween(int first, int last) {
    final anyPending = _pending.isNotEmpty;
    var runs = <CalendarShownEntry<T>>[];
    var whole = true;
    for (final day in _daysIn(_byDay, first, last)) {
      final list = whole ? _byDay[day] : _headsByDay[day];
      if (list == null) {
        continue;
      }
      whole = false;
      for (final entry in list) {
        if (!anyPending || !_pending.containsKey(entry.id)) {
          runs.add(CalendarShownEntry<T>(entry, pending: false));
        }
      }
    }
    for (final filed in _pendingList) {
      if (filed.firstDay <= last && filed.lastDay >= first) {
        runs.add(CalendarShownEntry<T>(filed.entry, pending: true));
      }
    }
    // A run is a stretch in strictly ascending order, so every day's list
    // and the pending list are each one, or part of one.
    List<CalendarShownEntry<T>>? scratch;
    while (_runEnd(runs, 0) < runs.length) {
      final merged = scratch ?? <CalendarShownEntry<T>>[];
      merged.clear();
      var start = 0;
      while (start < runs.length) {
        final middle = _runEnd(runs, start);
        final end = middle == runs.length ? middle : _runEnd(runs, middle);
        _mergeRuns(runs, start, middle, end, merged);
        start = end;
      }
      scratch = runs;
      runs = merged;
    }
    return runs;
  }

  /// Calls [visit] with each entry shown on a day from [first] to [last]
  /// that is booked on one of [resources]: each stored one whose id is not
  /// pending, and each pending one, once across days and resources, in no
  /// set order, up to the first for which [visit] returns true; returns
  /// whether one did.
  ///
  /// It reads only the filings of [resources], counting each it examines
  /// (`noteBookedEntryVisit`), and builds no collection but, where the
  /// range holds more days than a resource has filings on, the list of
  /// those days in the range ([_keysWithin]). Of a resource's days in the
  /// range it reads the first holding filings whole, and each later one's
  /// heads alone, so an entry filed under several of the days is examined
  /// and visited once, on the first of them, which need not be its first
  /// day or [first], as a day stays unopened until [open] opens it where
  /// [opensEveryDay] is false; and one booked on several of [resources] is
  /// visited for the one [_Filed.isVisitedFor] picks.
  bool visitBooked(
    Set<CalendarResource> resources,
    int first,
    int last,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    if (resources.isEmpty) {
      return false;
    }
    final anyPending = _pending.isNotEmpty;
    for (final resource in resources) {
      final days = _byResource[resource];
      if (days == null) {
        continue;
      }
      final heads = _headsByResource[resource];
      // Whether no day read so far holds a filing of [resource]. Every
      // open day an entry covers files it, so on a later day only the
      // filings whose head day it is were not examined on an earlier one.
      var whole = true;
      // Walks by index rather than through [_daysIn]'s iterator, so a read
      // whose range is the shorter allocates nothing.
      final within = _keysWithin(days, first, last);
      final count = within == null ? last - first + 1 : within.length;
      for (var at = 0; at < count; at++) {
        final int day;
        if (within == null) {
          day = first + at;
          noteEntryIndexDayLookup();
        } else {
          day = within[at];
        }
        final list = whole ? days[day] : heads?[day];
        if (list == null) {
          continue;
        }
        whole = false;
        for (var index = 0; index < list.length; index++) {
          final filed = list[index];
          noteBookedEntryVisit();
          if (anyPending && _pending.containsKey(filed.entry.id)) {
            continue;
          }
          if (!filed.isVisitedFor(resource, resources)) {
            continue;
          }
          if (visit(filed.entry)) {
            return true;
          }
        }
      }
    }
    if (!anyPending) {
      return false;
    }
    for (final resource in resources) {
      final list = _pendingByResource[resource];
      if (list == null) {
        continue;
      }
      for (var index = 0; index < list.length; index++) {
        final filed = list[index];
        noteBookedEntryVisit();
        if (filed.firstDay > last || filed.lastDay < first) {
          continue;
        }
        if (!filed.isVisitedFor(resource, resources)) {
          continue;
        }
        if (visit(filed.entry)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Calls [visit] with each entry shown on a day from [first] to [last],
  /// whatever its resources: each stored one whose id is not pending, and
  /// each pending one, once across days, in no set order, up to the first
  /// for which [visit] returns true; returns whether one did.
  ///
  /// It reads the open days of the range as [visitBooked] reads a
  /// resource's, the first holding a list whole and each later one's heads
  /// alone, counting each filing it examines (`noteBookedEntryVisit`), and
  /// builds no collection but, where the range holds more days than the
  /// index has open days, the list of those in the range ([_keysWithin]).
  /// An entry filed under several of the days is examined and visited once,
  /// on the first of them, as [visitBooked] visits one.
  bool visitEntries(
    int first,
    int last,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    final anyPending = _pending.isNotEmpty;
    // Whether no open day has been walked so far: past the first, a day's
    // heads alone were not examined on an earlier one.
    var whole = true;
    final within = _keysWithin(_byDay, first, last);
    final count = within == null ? last - first + 1 : within.length;
    for (var at = 0; at < count; at++) {
      final int day;
      if (within == null) {
        day = first + at;
        noteEntryIndexDayLookup();
      } else {
        day = within[at];
      }
      final list = whole ? _byDay[day] : _headsByDay[day];
      if (list == null) {
        continue;
      }
      whole = false;
      for (var index = 0; index < list.length; index++) {
        final entry = list[index];
        noteBookedEntryVisit();
        if (anyPending && _pending.containsKey(entry.id)) {
          continue;
        }
        if (visit(entry)) {
          return true;
        }
      }
    }
    for (var index = 0; index < _pendingList.length; index++) {
      final filed = _pendingList[index];
      noteBookedEntryVisit();
      if (filed.firstDay > last || filed.lastDay < first) {
        continue;
      }
      if (visit(filed.entry)) {
        return true;
      }
    }
    return false;
  }

  /// Files [record] under [day] for each resource its entry is booked on,
  /// last in each list; its heads are [_fileBookedHead]'s.
  void _fileBooked(_StoredFiling<T> record, int day) {
    for (final resource in record.entry.resources) {
      ((_byResource[resource] ??= <int, List<_StoredFiling<T>>>{})[day] ??=
              <_StoredFiling<T>>[])
          .add(record);
    }
  }

  /// Files [record], filed last under [day] for each resource its entry is
  /// booked on and heading there, last among each resource's heads of the
  /// day, so they keep the order of the resource's list.
  void _fileBookedHead(_StoredFiling<T> record, int day) {
    for (final resource in record.entry.resources) {
      ((_headsByResource[resource] ??= <int, List<_StoredFiling<T>>>{})[day] ??=
              <_StoredFiling<T>>[])
          .add(record);
    }
  }

  /// Takes [record]'s filing under [day] out of each resource it is booked
  /// on, moving the list's last filing into its place, and removes a list
  /// it empties, with its heads, and a resource left with no day. Where the
  /// removed filing or the one moved heads [day], the resource's heads of
  /// the day no longer follow its list: they are rebuilt from it at once,
  /// or, given [later], once the caller has filed what it files, by adding
  /// the resource's day to [later].
  void _unfileBooked(
    _StoredFiling<T> record,
    int day,
    Map<CalendarResource, Set<int>>? later,
  ) {
    for (final resource in record.entry.resources) {
      final days = _byResource[resource];
      final list = days?[day];
      if (days == null || list == null) {
        continue;
      }
      var at = 0;
      while (at < list.length && !identical(list[at], record)) {
        at++;
      }
      if (at == list.length) {
        continue;
      }
      final last = list.removeLast();
      _StoredFiling<T>? moved;
      if (at < list.length) {
        list[at] = last;
        moved = last;
      }
      if (list.isEmpty) {
        days.remove(day);
        if (days.isEmpty) {
          _byResource.remove(resource);
        }
        final heads = _headsByResource[resource];
        if (heads != null) {
          heads.remove(day);
          if (heads.isEmpty) {
            _headsByResource.remove(resource);
          }
        }
      } else if (record.headDay == day || moved?.headDay == day) {
        if (later != null) {
          (later[resource] ??= <int>{}).add(day);
        } else {
          _rebuildHeads(resource, day);
        }
      }
    }
  }

  /// Takes [resource]'s heads of [day] anew from its list of the day: the
  /// filings whose head day it is, in the list's order; none where it has
  /// no list.
  void _rebuildHeads(CalendarResource resource, int day) {
    final list = _byResource[resource]?[day];
    List<_StoredFiling<T>>? heads;
    if (list != null) {
      for (final filed in list) {
        if (filed.headDay == day) {
          (heads ??= <_StoredFiling<T>>[]).add(filed);
        }
      }
    }
    if (heads != null) {
      (_headsByResource[resource] ??= <int, List<_StoredFiling<T>>>{})[day] =
          heads;
      return;
    }
    final byDay = _headsByResource[resource];
    if (byDay != null) {
      byDay.remove(day);
      if (byDay.isEmpty) {
        _headsByResource.remove(resource);
      }
    }
  }

  /// Files [filed], a pending entry, for each resource it is booked on.
  void _filePendingBooked(_Filed<T> filed) {
    for (final resource in filed.entry.resources) {
      (_pendingByResource[resource] ??= <_Filed<T>>[]).add(filed);
    }
  }

  /// Takes [filed], a pending entry, by its id, out of each resource it is
  /// booked on, removing a list it empties.
  void _unfilePendingBooked(_Filed<T> filed) {
    for (final resource in filed.entry.resources) {
      final list = _pendingByResource[resource];
      if (list == null) {
        continue;
      }
      _removeFiled(list, filed.entry.id);
      if (list.isEmpty) {
        _pendingByResource.remove(resource);
      }
    }
  }

  /// Takes the filing of the entry [id] out of [list], an unordered list,
  /// moving its last element into its place.
  static void _removeFiled<T>(List<_Filed<T>> list, String? id) {
    for (var index = 0; index < list.length; index++) {
      if (list[index].entry.id == id) {
        list[index] = list[list.length - 1];
        list.removeLast();
        return;
      }
    }
  }

  /// Whether [day] shows an entry: a stored one whose id is not pending, or
  /// a pending one covering it.
  bool hasShownOn(int day) {
    final stored = _byDay[day];
    if (stored != null) {
      if (stored.isNotEmpty && _pending.isEmpty) {
        return true;
      }
      for (final entry in stored) {
        if (!_pending.containsKey(entry.id)) {
          return true;
        }
      }
    }
    for (final filed in _pendingList) {
      if (filed.covers(day)) {
        return true;
      }
    }
    return false;
  }

  /// The [CalendarDates.dayNumber] of the first day [entry] has a part in.
  static int _firstDayOf<T>(CalendarEntry<T> entry) {
    return CalendarDates.dayNumber(entry.start);
  }

  /// The [CalendarDates.dayNumber] of the last day [entry] has a part in
  /// ([CalendarDates.lastDayNumberOf]), never a day its end is the start of.
  static int _lastDayOf<T>(CalendarEntry<T> entry) {
    return CalendarDates.lastDayNumberOf(entry.start, entry.end);
  }

  /// The days a write walks to file or unfile an entry from [first] to
  /// [last], in ascending order: every one of them with [opensEveryDay],
  /// and otherwise those [_daysIn] walks of the open days.
  Iterable<int> _filedDaysIn(int first, int last) sync* {
    if (opensEveryDay) {
      for (var day = first; day <= last; day++) {
        noteEntryIndexDayLookup();
        yield day;
      }
    } else {
      yield* _daysIn(_byDay, first, last);
    }
  }

  /// The days a walk from [first] to [last] over [days] looks at, in
  /// ascending order: every day of the span, which [days] need not hold,
  /// where the span holds no more days than [days], and otherwise the keys
  /// of [days] in the span ([_keysWithin]). Notes each day of the span it
  /// steps through (`noteEntryIndexDayLookup`).
  static Iterable<int> _daysIn<V>(Map<int, V> days, int first, int last) sync* {
    final within = _keysWithin(days, first, last);
    if (within == null) {
      for (var day = first; day <= last; day++) {
        noteEntryIndexDayLookup();
        yield day;
      }
    } else {
      yield* within;
    }
  }

  /// The keys of [days] from [first] to [last], sorted, where [days] holds
  /// fewer days than the span; null otherwise, as stepping through the span
  /// costs no more. Notes each key it tests (`noteEntryIndexDayLookup`).
  static List<int>? _keysWithin<V>(Map<int, V> days, int first, int last) {
    if (last - first < days.length) {
      return null;
    }
    final within = <int>[];
    for (final day in days.keys) {
      noteEntryIndexDayLookup();
      if (day >= first && day <= last) {
        within.add(day);
      }
    }
    return within..sort();
  }

  /// The end of the strictly ascending run of [shown] that starts at
  /// [start]: [shown]'s length when [start] is past its last entry.
  int _runEnd(List<CalendarShownEntry<T>> shown, int start) {
    if (start >= shown.length) {
      return shown.length;
    }
    var end = start + 1;
    while (end < shown.length &&
        compareCalendarEntries(shown[end - 1].entry, shown[end].entry) < 0) {
      end++;
    }
    return end;
  }

  /// Appends to [into] the runs of [from] from [start] to [middle] and from
  /// [middle] to [end], merged, keeping one of two entries that compare
  /// equal.
  void _mergeRuns(
    List<CalendarShownEntry<T>> from,
    int start,
    int middle,
    int end,
    List<CalendarShownEntry<T>> into,
  ) {
    var i = start;
    var j = middle;
    while (i < middle && j < end) {
      final order = compareCalendarEntries(from[i].entry, from[j].entry);
      if (order < 0) {
        into.add(from[i]);
        i++;
      } else if (order > 0) {
        into.add(from[j]);
        j++;
      } else {
        into.add(from[i]);
        i++;
        j++;
      }
    }
    while (i < middle) {
      into.add(from[i]);
      i++;
    }
    while (j < end) {
      into.add(from[j]);
      j++;
    }
  }

  /// Files [entry] in [list] at its place in [compareCalendarEntries]'s order.
  void _insert(List<CalendarEntry<T>> list, CalendarEntry<T> entry) {
    list.insert(_lowerBound(list, entry), entry);
  }

  /// Files [entries], in no set order, in [list] at their places in
  /// [compareCalendarEntries]'s order: sorts them, then merges them in from
  /// the back, so no entry of [list] moves more than once.
  void _insertAll(List<CalendarEntry<T>> list, List<CalendarEntry<T>> entries) {
    entries.sort(compareCalendarEntries);
    var i = list.length - 1;
    var j = entries.length - 1;
    list.addAll(entries);
    for (var k = list.length - 1; j >= 0; k--) {
      if (i >= 0 && compareCalendarEntries(list[i], entries[j]) > 0) {
        list[k] = list[i];
        i--;
      } else {
        list[k] = entries[j];
        j--;
      }
    }
  }

  /// Takes [entry], which [list] holds, out of [list].
  void _remove(List<CalendarEntry<T>> list, CalendarEntry<T> entry) {
    final index = _lowerBound(list, entry);
    if (index < list.length && list[index].id == entry.id) {
      list.removeAt(index);
    }
  }

  /// [entry] with the days it covers, or null for a null [entry].
  _Filed<T>? _filedOf(CalendarEntry<T>? entry) {
    return entry == null
        ? null
        : _Filed<T>(entry, _firstDayOf(entry), _lastDayOf(entry));
  }

  int _compareFiled(_Filed<T> a, _Filed<T> b) {
    return compareCalendarEntries(a.entry, b.entry);
  }

  /// The order [_stored] holds [a] and [b] in.
  static int _compareOrder<T>(_StoredFiling<T> a, _StoredFiling<T> b) {
    return a.order.compareTo(b.order);
  }

  /// Files [filed] in [_pendingList] at its place in
  /// [compareCalendarEntries]'s order.
  void _insertPending(_Filed<T> filed) {
    _pendingList.insert(_lowerBoundPending(filed), filed);
    _filePendingBooked(filed);
  }

  /// Takes [filed], which [_pendingList] holds, out of it.
  void _removePending(_Filed<T> filed) {
    final index = _lowerBoundPending(filed);
    if (index < _pendingList.length &&
        _pendingList[index].entry.id == filed.entry.id) {
      _pendingList.removeAt(index);
      _unfilePendingBooked(filed);
    }
  }

  /// The first index of [_pendingList] whose entry does not sort before
  /// [filed]'s.
  int _lowerBoundPending(_Filed<T> filed) {
    var low = 0;
    var high = _pendingList.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_compareFiled(_pendingList[middle], filed) < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// The first index of [list] whose entry does not sort before [entry].
  int _lowerBound(List<CalendarEntry<T>> list, CalendarEntry<T> entry) {
    var low = 0;
    var high = list.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (compareCalendarEntries(list[middle], entry) < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}

/// An entry filed with its first and last [CalendarDates.dayNumber], read
/// once where it is filed, so a read of the pending entries or of a
/// resource's filings asks no zone for the days they cover; and, where it
/// books several resources, with them in a list.
final class _Filed<T> {
  _Filed(this.entry, this.firstDay, this.lastDay)
    : _booked = entry.resources.length < 2
          ? null
          : List<CalendarResource>.of(entry.resources, growable: false);

  /// The entry filed: the one a pending id shows, or a stored one.
  final CalendarEntry<T> entry;

  /// The first day [entry] has a part in.
  final int firstDay;

  /// The last day [entry] has a part in.
  final int lastDay;

  /// [entry]'s resources in the order of its set where it books two or
  /// more, and null otherwise.
  final List<CalendarResource>? _booked;

  /// Whether [entry] has a part in [day].
  bool covers(int day) {
    return day >= firstDay && day <= lastDay;
  }

  /// Whether a read of [resources] visits [entry] for [resource], one of
  /// them that [entry] books: where it is the first of [entry]'s resources
  /// in [_booked]'s order that [resources] holds, so a read that finds
  /// [entry] under each of them visits it once, whatever order it reads
  /// [resources] in, and builds no collection to tell.
  bool isVisitedFor(
    CalendarResource resource,
    Set<CalendarResource> resources,
  ) {
    final booked = _booked;
    if (booked == null) {
      return true;
    }
    for (var index = 0; index < booked.length; index++) {
      final candidate = booked[index];
      if (resources.contains(candidate)) {
        return candidate == resource;
      }
    }
    return false;
  }
}

/// The one record of a stored entry, which the index files under every
/// day and resource it files the entry under.
final class _StoredFiling<T> extends _Filed<T> {
  _StoredFiling(super.entry, super.firstDay, super.lastDay, this.order);

  /// The record's place among those `CalendarEntryIndex` stores, in the
  /// order its map of them holds them: a record stored later takes a
  /// greater one, and a record replacing one of its id in place keeps that
  /// one's.
  final int order;

  /// The least open day the entry is filed under, null while it is filed
  /// under none, as an entry `CalendarEntryIndex.addIfAbsent` stores is
  /// until `CalendarEntryIndex.open` opens a day it covers.
  int? headDay;
}

/// The live occurrence [id] names in [store], as its reads hold it: the
/// series [CalendarStore.storedSeries] answers for the key's series id
/// and the occurrence [CalendarStore.storedEntry] answers for [id]; null
/// where [id] names no occurrence's key, the store holds no series of its
/// id, or no live occurrence of it.
SeriesOccurrence<T>? heldOccurrenceOf<T>(CalendarStore<T> store, String id) {
  final key = occurrenceKeyOfId(id);
  if (key == null) {
    return null;
  }
  final series = store.storedSeries(key.seriesId);
  if (series == null) {
    return null;
  }
  final shown = store.storedEntry(id);
  if (shown == null) {
    return null;
  }
  return (series: series, key: key, shown: shown);
}

/// Throws an [ArgumentError] naming `last` where [last]'s day comes before
/// [first]'s, as [CalendarStore.show] does: a shown range holds one day or
/// more.
void checkShownRange(DateTime first, DateTime last) {
  if (CalendarDates.dayNumber(last) < CalendarDates.dayNumber(first)) {
    throw ArgumentError.value(
      last,
      "last",
      "A shown range ends on its first day or a later one, $first",
    );
  }
}

/// The order a store answers entries in: by start, end, title and id, a
/// total order over entries with distinct ids. [a] and [b] have ids. A
/// host's own [CalendarStore] sorts the entries it answers with it.
int compareCalendarEntries<T>(CalendarEntry<T> a, CalendarEntry<T> b) {
  final byStart = a.start.compareTo(b.start);
  if (byStart != 0) {
    return byStart;
  }
  final byEnd = a.end.compareTo(b.end);
  if (byEnd != 0) {
    return byEnd;
  }
  final byTitle = a.title.compareTo(b.title);
  if (byTitle != 0) {
    return byTitle;
  }
  return a.id!.compareTo(b.id!);
}
