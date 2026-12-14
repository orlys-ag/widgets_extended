/// The contract of the host's asynchronous reads and writes under the
/// caching store, with the availability source beside it, and of the
/// changes a source announces to it: a source on the device's clock, and
/// its zoned counterpart on the clock of a named zone, with the series
/// source beside that.
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_availability.dart';
import '../dates/calendar_dates.dart';
import 'calendar_entry.dart';
import 'calendar_resource.dart';
import 'calendar_series.dart';

/// The host's store of entries, which a `CachingCalendarStore` reads by days
/// and writes one entry at a time.
///
/// A data source reads and writes on the device's clock: [read] is asked for
/// device days, and every [CalendarEntry] it takes or answers holds plain
/// local times, the local midnights of its dates where it is all-day,
/// whatever zone the store above it reads in. A source that keeps its
/// entries on the clock of a named zone, such as a site's, implements
/// [CalendarZonedDataSource] instead.
///
/// Each call completes with what the source stored, or fails with the
/// source's own error. A write's error reaches the caller of the store's
/// write unchanged. A read's error reaches the store's `loadError`
/// unchanged where its failure marks a day of the shown range
/// `readFailed`, a day the store had not read or had taken to have
/// changed, and while that mark is the latest standing there: a failure on
/// a day marked already leaves the mark's error, and one off the shown
/// range reaches no `loadError`. The error of the read a `refresh` waits
/// on fails the refresh too.
abstract interface class CalendarDataSource<T> {
  /// Every entry with any part in the device days from [first] to [last],
  /// both inclusive, each once, each with its id, in plain local times: an
  /// entry ending at the start of [first] has none there.
  Future<List<CalendarEntry<T>>> read(DateTime first, DateTime last);

  /// Stores [draft] and completes with the entry stored, under the id the
  /// source gives it.
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft);

  /// Replaces the entry stored under `entry.id` with [entry] and completes
  /// with the entry stored, under the same id.
  Future<CalendarEntry<T>> replace(CalendarEntry<T> entry);

  /// Removes the entry stored under [id].
  Future<void> delete(String id);
}

/// A data source's availability: when each of its resources, and the
/// calendar, may be booked, which a `CachingCalendarStore` over a data
/// source that also implements this interface reads with its entries.
///
/// [readAvailability] is asked for device days, as [CalendarDataSource.read]
/// is, in the same read as the entries of those days: the read finishes
/// once both calls have answered, or at the first failure of either, and
/// its error reaches the store as a failed read's does
/// ([CalendarDataSource]), so a day whose availability read failed is
/// marked `readFailed` where a failed entries read would mark it. A source
/// that changes its availability announces it as a
/// [CalendarAvailabilityDaysChanged] or a [CalendarAvailabilityChanged] on
/// the store's stream of changes.
abstract interface class CalendarAvailabilitySource {
  /// The availability of each resource the source holds hours for, and the
  /// calendar's, as it holds at every instant from the start of the device
  /// day [first] to the start of the device day after [last].
  ///
  /// Each [CalendarAvailability] keeps the zone it names, or names none and
  /// is read on the store's clock; the store neither converts nor filters
  /// it. One naming a zone holds the dated exceptions of every date that
  /// zone's clock reads at one of those instants; one naming none holds
  /// those of each date from [first]'s to [last]'s, by year, month and day,
  /// since the source is not told the store's clock. Each
  /// [CalendarRepeatingHours] an availability holds is answered whole, with
  /// its first date and its ending, wherever those lie against the days
  /// asked. A resource the answer gives no availability is not limited by
  /// it.
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  );
}

/// What a [CalendarAvailabilitySource] answers: each resource's
/// availability in [resources], and the calendar's, [calendar], or null for
/// none.
///
/// Compared by [resources] as a map and by [calendar].
@immutable
final class CalendarSourceAvailability {
  /// The answer of each resource's availability in [resources], held as an
  /// unmodifiable copy, and of [calendar], the calendar's, where given.
  CalendarSourceAvailability({
    Map<CalendarResource, CalendarAvailability> resources =
        const <CalendarResource, CalendarAvailability>{},
    this.calendar,
  }) : resources = Map<CalendarResource, CalendarAvailability>.unmodifiable(
         resources,
       );

  /// Each resource's availability; unmodifiable. A resource it gives none
  /// is not limited.
  final Map<CalendarResource, CalendarAvailability> resources;

  /// The calendar's availability, which limits every booking, or null for
  /// none.
  final CalendarAvailability? calendar;

  @override
  bool operator ==(Object other) {
    return other is CalendarSourceAvailability &&
        mapEquals(other.resources, resources) &&
        other.calendar == calendar;
  }

  @override
  int get hashCode {
    return Object.hash(
      Object.hashAllUnordered(<int>[
        for (final MapEntry(:key, :value) in resources.entries)
          Object.hash(key, value),
      ]),
      calendar,
    );
  }

  @override
  String toString() {
    return "CalendarSourceAvailability($resources, calendar: $calendar)";
  }
}

/// A change at a data source, which a `CachingCalendarStore` given a stream
/// of them applies to the entries it holds. Its days and times are on the
/// clock of the source that announces it: a [CalendarDaysChanged]'s and a
/// [CalendarAvailabilityDaysChanged]'s on the device's, a
/// [CalendarZonedDaysChanged]'s and a [CalendarZonedAvailabilityDaysChanged]'s
/// on the zone each names, a [CalendarEntryPut]'s entry on its source's, as
/// that source answers entries, and a [CalendarSeriesPut]'s series on the
/// clock of the zone it names.
///
/// A stream of changes delivers them in the order the source made them, and
/// sends a [CalendarAllChanged] after any stretch in which it may have
/// missed one, such as a lost connection. Its end tells that the source
/// announces nothing more: a `CachingCalendarStore` keeps the stream it is
/// built with for its life, and once the stream ends hears of no change,
/// so a source whose changes go on keeps the stream open across a lost
/// connection rather than end it.
///
/// A host may announce a kind of change of its own, a subclass it declares
/// `final` or `base`, which a `CachingCalendarStore` takes as a
/// [CalendarAllChanged]. The module adds kinds as it learns them, so a
/// `switch` over a source change keeps a default case.
abstract base class CalendarSourceChange<T> {
  /// Const, so a subclass can be const.
  const CalendarSourceChange();
}

/// The source stores [entry] under its id, created or replaced. A
/// [CalendarDataSource] announces the entry in plain local times, and a
/// [CalendarZonedDataSource] in `TZDateTime`s, which a store over it takes
/// as it takes that source's answers, at their instants, an all-day entry
/// on its dates: a plain time from a zoned source stores nothing and is
/// taken as every entry changed.
final class CalendarEntryPut<T> extends CalendarSourceChange<T> {
  /// The change storing [entry]. Throws an [ArgumentError] for an entry
  /// with no id.
  CalendarEntryPut(this.entry) {
    if (entry.id == null) {
      throw ArgumentError.value(entry, "entry", "A stored entry has an id.");
    }
  }

  /// The entry as the source stores it.
  final CalendarEntry<T> entry;
}

/// The source no longer stores an entry under [id].
final class CalendarEntryRemoved<T> extends CalendarSourceChange<T> {
  /// The change removing the entry [id].
  const CalendarEntryRemoved(this.id);

  /// The removed entry's id.
  final String id;
}

/// A [CalendarZonedSeriesSource] stores [series] under its id, created or
/// changed: the whole series as the source now holds it, naming a zone, its
/// own changes' times `TZDateTime`s, as the source answers series.
final class CalendarSeriesPut<T> extends CalendarSourceChange<T> {
  /// The change storing [series].
  ///
  /// Throws an [ArgumentError], in every build, naming `series` for a
  /// series with no id.
  CalendarSeriesPut(this.series) {
    if (series.id == null) {
      throw ArgumentError.value(
        series,
        "series",
        "A stored series has an id.",
      );
    }
  }

  /// The series as the source stores it.
  final CalendarSeries<T> series;
}

/// A [CalendarZonedSeriesSource] no longer stores a series under [id], nor
/// any of its occurrences.
final class CalendarSeriesRemoved<T> extends CalendarSourceChange<T> {
  /// The change removing the series [id].
  const CalendarSeriesRemoved(this.id);

  /// The removed series' id.
  final String id;
}

/// Any entry with a part in the device days from [first] to [last], both
/// inclusive, may have changed. A [CalendarDataSource] announces it, and a
/// `CachingCalendarStore` over one reads those days again, or with a zone
/// the days of its zone their instants touch. A store over a
/// [CalendarZonedDataSource] takes it as every entry changed, since its
/// source keeps no device days; such a source announces a
/// [CalendarZonedDaysChanged].
final class CalendarDaysChanged<T> extends CalendarSourceChange<T> {
  /// The change of the days from [first] to [last].
  ///
  /// Throws an [ArgumentError], in every build, naming `last` for a [last]
  /// whose day comes before [first]'s. The days compare by their year,
  /// month and day, so a [last] earlier on [first]'s day is taken.
  CalendarDaysChanged(this.first, this.last) {
    final before = last.year != first.year
        ? last.year < first.year
        : last.month != first.month
        ? last.month < first.month
        : last.day < first.day;
    if (before) {
      throw ArgumentError.value(
        last,
        "last",
        "A change of days ends on its first day or a later one, $first",
      );
    }
  }

  /// The first changed day.
  final DateTime first;

  /// The last changed day.
  final DateTime last;
}

/// Any entry may have changed.
final class CalendarAllChanged<T> extends CalendarSourceChange<T> {
  /// The change of every entry.
  const CalendarAllChanged();
}

/// The availability a [CalendarAvailabilitySource] answers may have changed
/// at any instant of the device days from [first] to [last], both
/// inclusive. A `CachingCalendarStore` whose data source answers
/// availability reads those days again, entries and availability, as for a
/// [CalendarDaysChanged]: one over a [CalendarZonedAvailabilitySource]
/// reads every day again, as such a source keeps no device days and
/// announces a [CalendarZonedAvailabilityDaysChanged]. One whose source
/// answers none ignores it.
final class CalendarAvailabilityDaysChanged<T> extends CalendarSourceChange<T> {
  /// The change of the availability of the days from [first] to [last].
  ///
  /// Throws an [ArgumentError], in every build, naming `last` for a [last]
  /// whose day comes before [first]'s. The days compare by their year,
  /// month and day, so a [last] earlier on [first]'s day is taken.
  CalendarAvailabilityDaysChanged(this.first, this.last) {
    final before = last.year != first.year
        ? last.year < first.year
        : last.month != first.month
        ? last.month < first.month
        : last.day < first.day;
    if (before) {
      throw ArgumentError.value(
        last,
        "last",
        "A change of availability ends on its first day or a later one, "
            "$first",
      );
    }
  }

  /// The first changed day.
  final DateTime first;

  /// The last changed day.
  final DateTime last;
}

/// The availability a [CalendarAvailabilitySource] or a
/// [CalendarZonedAvailabilitySource] answers may have changed on every day.
/// A `CachingCalendarStore` whose data source answers availability, on
/// either clock, reads every day again, entries and availability, as for a
/// [CalendarAllChanged]; one whose source answers none ignores it.
final class CalendarAvailabilityChanged<T> extends CalendarSourceChange<T> {
  /// The change of every day's availability.
  const CalendarAvailabilityChanged();
}

/// The host's store of entries on the clock of a named zone, such as a
/// site's, which a `CachingCalendarStore.zoned` reads by the days of the
/// store's zone and writes one entry at a time. A host whose server keeps
/// its bookings on a site's clock implements it in place of a
/// [CalendarDataSource], and, where it also keeps hours, the
/// [CalendarZonedAvailabilitySource] beside it, but neither of the device's
/// interfaces: a store refuses a source of both clocks.
///
/// A zoned data source reads and writes on the clock of a zone, and no day
/// or time passes between it and the store on the device's clock: [read] is
/// asked for the days of the store's zone, stated in a [CalendarZonedRead];
/// every entry a write takes holds `TZDateTime`s of the store's zone, an
/// all-day entry its dates' day starts there; and every time it answers is
/// a `TZDateTime`, of the read's zone or another, which the store takes at
/// its instant, an all-day entry on its dates. A plain `DateTime` it
/// answers fails the call it answers with an [ArgumentError]: a read as a
/// failed read, a write to the write's caller.
///
/// Errors reach the store as a [CalendarDataSource]'s do: a write's to the
/// caller of the store's write, a read's to the store's `loadError` where
/// its failure marks a day of the shown range `readFailed`, and the error
/// of the read a `refresh` waits on to the refresh. A change at the source
/// is announced as a [CalendarEntryPut], a [CalendarEntryRemoved], a
/// [CalendarZonedDaysChanged] or a [CalendarAllChanged].
abstract interface class CalendarZonedDataSource<T> {
  /// Every timed entry with any part in the instants from `read.first` to
  /// `read.end`, an entry ending at `read.first` having none there, and
  /// every all-day entry with a date from `read.first`'s to `read.last`'s,
  /// each once, each with its id, in `TZDateTime`s. An all-day entry's
  /// dates compare by year, month and day on whatever clock it was written:
  /// it keeps its dates in every zone, and its instants on another zone's
  /// clock may miss the read's.
  Future<List<CalendarEntry<T>>> read(CalendarZonedRead read);

  /// Stores [draft], whose times are `TZDateTime`s of the store's zone, and
  /// completes with the entry stored, under the id the source gives it.
  Future<CalendarEntry<T>> create(CalendarEntry<T> draft);

  /// Replaces the entry stored under `entry.id` with [entry], whose times
  /// are `TZDateTime`s of the store's zone, and completes with the entry
  /// stored, under the same id.
  Future<CalendarEntry<T>> replace(CalendarEntry<T> entry);

  /// Removes the entry stored under [id].
  Future<void> delete(String id);
}

/// A zoned data source's availability: when each of its resources, and the
/// calendar, may be booked, which a `CachingCalendarStore.zoned` over a
/// [CalendarZonedDataSource] that also implements this interface reads with
/// its entries.
///
/// [readAvailability] is asked in the same read as the entries, given the
/// same [CalendarZonedRead] instance as [CalendarZonedDataSource.read]: the
/// read finishes once every call of it has answered, or at the first
/// failure of any, and its error reaches the store as a failed read's does,
/// so a day whose availability read failed is marked `readFailed` where a
/// failed entries read would mark it. A source that changes its availability
/// announces it as a [CalendarZonedAvailabilityDaysChanged] or a
/// [CalendarAvailabilityChanged] on the store's stream of changes.
abstract interface class CalendarZonedAvailabilitySource {
  /// The availability of each resource the source holds hours for, and the
  /// calendar's, as it holds at every instant from `read.first` to
  /// `read.end`.
  ///
  /// Each [CalendarAvailability] keeps the zone it names, or names none and
  /// is read on the store's clock, the read's zone; the store neither
  /// converts nor filters it. One naming a zone holds the dated exceptions
  /// of every date that zone's clock reads at one of those instants; one
  /// naming none holds those of each date from `read.first`'s to
  /// `read.last`'s on the read's zone. Each [CalendarRepeatingHours] an
  /// availability holds is answered whole, with its first date and its
  /// ending, wherever those lie against the days asked. A resource the
  /// answer gives no availability is not limited by it.
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read);
}

/// A zoned data source's series, which a source that stores series
/// implements on the object that is its [CalendarZonedDataSource]: each a
/// `CalendarSeries` repeating an entry on a rule, which the source holds
/// whole, with its cancelled dates and the changes of single occurrences,
/// beside the entries [CalendarZonedDataSource] holds.
///
/// The source holds each series on the clock of the zone it names, as a
/// zoned data source holds its entries, and no time passes between it and
/// the store on the device's clock: every series it answers or announces
/// names a zone, and each of its own changes' times is a `TZDateTime`, of
/// that zone or another, taken at its instant; every time a write sends is
/// a `TZDateTime` of the store's zone. A series' civil dates, its first
/// date, its cancelled dates, the dates of its changes and an ending's
/// date, are the plain dates `CalendarSeries` holds, read by their year,
/// month and day.
///
/// [readSeries] answers each series as the source stored it when the read
/// was sent, as the entries of the same read are answered. [writeSeries]
/// stores one write of series whole, or nothing, and answers in kind
/// ([CalendarZonedSeriesSourceWrite]), giving each series the write adds
/// an id it never gave a series before, a removed one included. A source
/// that checks the occurrences a write stores refuses it by failing with a
/// `CalendarSeriesRefusedException` of the occurrences that conflict.
/// [rollingHorizonDays] tells how the source books: each occurrence as its
/// day comes within that many days, or every occurrence when the series is
/// stored.
///
/// A `CachingCalendarStore.zoned` over the [CalendarZonedDataSource] that
/// also implements this interface asks [readSeries] in the same read as
/// the entries, given the same [CalendarZonedRead] instance: the read
/// finishes once every call of it has answered, or at the first failure of
/// any, and its error reaches the store as a failed read's does, as
/// [CalendarZonedAvailabilitySource] states. The store writes its series
/// writes through [writeSeries], and where [rollingHorizonDays] is given,
/// its check of a series write asks no booking rule answering
/// `CalendarBookingRule.appliesPastRollingHorizon` false, a booking window
/// among them, of an occurrence starting after that many days past today,
/// and every other rule as of any occurrence. It routes a `create`,
/// `update`, `requestMove` or `requestDelete` by its id alone: an id of an
/// occurrence's form (`CalendarOccurrenceKey.entryId`) that names no plain
/// entry the store holds writes that occurrence through [writeSeries], so
/// a plain entry a host creates over this source takes an id of another
/// form. A read answering each series
/// `==` to the store's copy costs the store the expansion of the read's
/// own days, and what one answering a series otherwise costs, as each read
/// does of a source whose payload type or host rule kind has no value
/// equality, and in which later calls, `CachingCalendarStore` states.
///
/// A source that changes its series announces each as a [CalendarSeriesPut]
/// of the whole series as it now holds it, or a [CalendarSeriesRemoved] of
/// its id, on the store's stream of changes.
abstract interface class CalendarZonedSeriesSource<T> {
  /// Every series making a live occurrence with any part in the instants
  /// from `read.first` to `read.end`, an all-day one by its dates, as the
  /// source stored them when the read was sent, each whole, once, with its
  /// id, naming a zone, its own changes' times `TZDateTime`s; it may answer
  /// others.
  Future<List<CalendarSeries<T>>> readSeries(CalendarZonedRead read);

  /// Stores [write] whole, or nothing, and completes with what it stored,
  /// each series [write] sends with no id under an id the source never
  /// gave a series before, a removed one included, or fails.
  ///
  /// [write]'s `series` are the series the write stores, changes or ends,
  /// whole, one it adds with a null id; its `removed` the series it removes
  /// whole, as held; and its `detached` the entries it makes of occurrences
  /// leaving their series, each with a null id. The answer is a write of
  /// the same kind: its `series` in the order sent, each with its id, a
  /// sent id kept and one added given its id by the source, an id never
  /// given a series before; its `removed`
  /// the sent series' ids; and its `detached` in the order sent, each with
  /// the id the source gives it.
  ///
  /// A refusal is a `CalendarSeriesRefusedException` of the occurrences
  /// that conflict, in date order, their times `TZDateTime`s of any zone,
  /// an occurrence of a series [write] sends with no id keyed by a series
  /// id that the source chooses and no series of [write] has.
  Future<CalendarZonedSeriesSourceWrite<T>> writeSeries(
    CalendarZonedSeriesSourceWrite<T> write,
  );

  /// The civil days after today, on the clock of the store writing
  /// through the source, within which the source books each occurrence as
  /// it comes, 0 or more; null where it books every occurrence when the
  /// series is stored. Today is the `today` of the current time a write
  /// is checked at, which a store takes only on its own clock.
  int? get rollingHorizonDays;
}

/// One write of series to a [CalendarZonedSeriesSource], or the source's
/// answer to one: the [series] it stores, changes or ends, whole, the
/// series it [removed] whole, and the entries it [detached] from their
/// series as entries of their own.
///
/// Sent, a series it adds and each detached entry have a null id; answered,
/// each holds the id the source stored it under. Immutable.
@immutable
final class CalendarZonedSeriesSourceWrite<T> {
  /// The write of [series], [removed] and [detached], each held as an
  /// unmodifiable copy in the order given.
  ///
  /// Throws an [ArgumentError], in every build, naming `removed` for a
  /// removed series with no id.
  CalendarZonedSeriesSourceWrite({
    Iterable<CalendarSeries<T>> series = const <Never>[],
    Iterable<CalendarSeries<T>> removed = const <Never>[],
    Iterable<CalendarEntry<T>> detached = const <Never>[],
  }) : series = List<CalendarSeries<T>>.unmodifiable(series),
       removed = List<CalendarSeries<T>>.unmodifiable(removed),
       detached = List<CalendarEntry<T>>.unmodifiable(detached) {
    for (final gone in this.removed) {
      if (gone.id == null) {
        throw ArgumentError.value(
          removed,
          "removed",
          "A removed series has an id.",
        );
      }
    }
  }

  /// The series the write stores, changes or ends, whole, in order;
  /// unmodifiable.
  final List<CalendarSeries<T>> series;

  /// The series the write removes whole, in order; unmodifiable.
  final List<CalendarSeries<T>> removed;

  /// The entries the write makes of occurrences leaving their series, in
  /// order; unmodifiable.
  final List<CalendarEntry<T>> detached;

  @override
  String toString() {
    return "CalendarZonedSeriesSourceWrite(series: $series, "
        "removed: $removed, detached: $detached)";
  }
}

/// The days a read asks a [CalendarZonedDataSource] and a
/// [CalendarZonedAvailabilitySource] for, on the clock of [zone]: [first]
/// and [last], the starts of the first and the last date there, and [end],
/// the start of the date after the last, each a `TZDateTime` of [zone]. A
/// `CachingCalendarStore.zoned` builds one per read, of its own zone and
/// days, and gives the same instance to every call of the read, a
/// [CalendarZonedSeriesSource]'s included; a host builds one to test its
/// source.
///
/// Compared by [zone], [first] and [last].
@immutable
final class CalendarZonedRead {
  /// The read of the dates from [first]'s to [last]'s on [zone]'s clock,
  /// both inclusive, each given as a `TZDateTime` of [zone] at any time of
  /// its date.
  ///
  /// Throws an [ArgumentError], in every build, naming `first` and then
  /// `last` for a time that is not a `TZDateTime` of [zone], and `last` for
  /// a [last] whose date on that clock comes before [first]'s.
  factory CalendarZonedRead({
    required Location zone,
    required DateTime first,
    required DateTime last,
  }) {
    if (first is! TZDateTime || first.location != zone) {
      throw ArgumentError.value(
        first,
        "first",
        "A zoned read's days are TZDateTimes of ${zone.name}",
      );
    }
    if (last is! TZDateTime || last.location != zone) {
      throw ArgumentError.value(
        last,
        "last",
        "A zoned read's days are TZDateTimes of ${zone.name}",
      );
    }
    final before = last.year != first.year
        ? last.year < first.year
        : last.month != first.month
        ? last.month < first.month
        : last.day < first.day;
    if (before) {
      throw ArgumentError.value(
        last,
        "last",
        "A zoned read ends on its first day or a later one, $first",
      );
    }
    return CalendarZonedRead._(
      zone,
      CalendarDates.dateOnly(first),
      CalendarDates.dateOnly(last),
      CalendarDates.addDays(last, 1),
    );
  }

  const CalendarZonedRead._(this.zone, this.first, this.last, this.end);

  /// The zone whose clock the read's days are on, the store's.
  final Location zone;

  /// The start of the first date on [zone]'s clock, a `TZDateTime` of
  /// [zone].
  final DateTime first;

  /// The start of the last date on [zone]'s clock, a `TZDateTime` of
  /// [zone].
  final DateTime last;

  /// The start of the date after [last] on [zone]'s clock, a `TZDateTime`
  /// of [zone]: the read's instants run from [first] up to it.
  final DateTime end;

  @override
  bool operator ==(Object other) {
    return other is CalendarZonedRead &&
        other.zone == zone &&
        other.first == first &&
        other.last == last;
  }

  @override
  int get hashCode {
    return Object.hash(zone, first, last);
  }

  @override
  String toString() {
    return "CalendarZonedRead(${zone.name}, "
        "${CalendarDates.isoDate(first)} to ${CalendarDates.isoDate(last)})";
  }
}

/// Any entry with a part in the days from [first] to [last] on [zone]'s
/// clock, both inclusive, may have changed: a [CalendarZonedDataSource]
/// announces it. A `CachingCalendarStore`, over a source of either clock,
/// reads again the days of its own clock that those days' instants touch,
/// from the day the start of [first]'s date lies on to the day of the
/// instant before the start of the date after [last]'s, widened to hold
/// [first]'s and [last]'s dates, where an all-day entry of them lies, as an
/// `invalidate` of those days.
final class CalendarZonedDaysChanged<T> extends CalendarSourceChange<T> {
  /// The change of the days from [first] to [last] on [zone]'s clock.
  ///
  /// Throws an [ArgumentError], in every build, naming `first` or `last`
  /// for a `TZDateTime` whose location is not [zone], then `last` for a
  /// [last] whose day comes before [first]'s. The days compare by their
  /// year, month and day, so a [last] earlier on [first]'s day is taken.
  CalendarZonedDaysChanged(this.first, this.last, {required this.zone}) {
    final start = first;
    if (start is TZDateTime && start.location != zone) {
      throw ArgumentError.value(
        start,
        "first",
        "A change of ${zone.name}'s days names its days on that clock",
      );
    }
    final end = last;
    if (end is TZDateTime && end.location != zone) {
      throw ArgumentError.value(
        end,
        "last",
        "A change of ${zone.name}'s days names its days on that clock",
      );
    }
    final before = last.year != first.year
        ? last.year < first.year
        : last.month != first.month
        ? last.month < first.month
        : last.day < first.day;
    if (before) {
      throw ArgumentError.value(
        last,
        "last",
        "A change of days ends on its first day or a later one, $first",
      );
    }
  }

  /// The first changed day.
  final DateTime first;

  /// The last changed day.
  final DateTime last;

  /// The zone whose clock [first] and [last] are on.
  final Location zone;
}

/// The availability a [CalendarZonedAvailabilitySource] answers may have
/// changed at any instant of the days from [first] to [last] on [zone]'s
/// clock, both inclusive. A `CachingCalendarStore` whose data source
/// answers availability reads again, entries and availability, the days of
/// its own clock a [CalendarZonedDaysChanged] of the same days reads; one
/// whose source answers none ignores it.
final class CalendarZonedAvailabilityDaysChanged<T>
    extends CalendarSourceChange<T> {
  /// The change of the availability of the days from [first] to [last] on
  /// [zone]'s clock.
  ///
  /// Throws an [ArgumentError], in every build, naming `first` or `last`
  /// for a `TZDateTime` whose location is not [zone], then `last` for a
  /// [last] whose day comes before [first]'s. The days compare by their
  /// year, month and day, so a [last] earlier on [first]'s day is taken.
  CalendarZonedAvailabilityDaysChanged(
    this.first,
    this.last, {
    required this.zone,
  }) {
    final start = first;
    if (start is TZDateTime && start.location != zone) {
      throw ArgumentError.value(
        start,
        "first",
        "A change of ${zone.name}'s days names its days on that clock",
      );
    }
    final end = last;
    if (end is TZDateTime && end.location != zone) {
      throw ArgumentError.value(
        end,
        "last",
        "A change of ${zone.name}'s days names its days on that clock",
      );
    }
    final before = last.year != first.year
        ? last.year < first.year
        : last.month != first.month
        ? last.month < first.month
        : last.day < first.day;
    if (before) {
      throw ArgumentError.value(
        last,
        "last",
        "A change of availability ends on its first day or a later one, "
            "$first",
      );
    }
  }

  /// The first changed day.
  final DateTime first;

  /// The last changed day.
  final DateTime last;

  /// The zone whose clock [first] and [last] are on.
  final Location zone;
}
