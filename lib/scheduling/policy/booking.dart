/// What a booking read answers: [CalendarBookingReader], the entries booked
/// on a set of resources over a range of days, which every calendar reader
/// is.
library;

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';

/// The entries the booked reads have examined, in a debug build: each
/// entry a [CalendarBookingReader.visitBooked] looks at, visited or passed
/// over. Tests read differences.
int debugBookedEntryVisitCount = 0;

/// Adds one to [debugBookedEntryVisitCount] in a debug build.
void noteBookedEntryVisit() {
  assert(() {
    debugBookedEntryVisitCount++;
    return true;
  }());
}

/// What a booking question reads: the entries booked on a set of resources
/// over a range of days ([visitBooked]), and whether the reader has read a
/// day ([isRead]).
///
/// Every calendar reader, a store included, is one; a reader over a list of
/// entries is [CalendarBookingReader.of]. A host's own reader extends this
/// class, in a class it declares `final` or `base`.
abstract base class CalendarBookingReader<T> {
  /// Const, so a subclass can be const.
  const CalendarBookingReader();

  /// A reader over [entries], which holds every entry of the days from
  /// [first] to [last], both inclusive, as a reader shows them: its
  /// [isRead] answers true for those days and false for every other, and
  /// its [visitBooked] examines each of [entries], whatever its resources.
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
  ///
  /// [start] and [end] are on the reader's clock, as its entries' times
  /// are. Each entry examined to find them counts once in
  /// `debugBookedEntryVisitCount`, in a debug build.
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  );

  /// Whether the reader has read [day], so that a [visitBooked] over it
  /// visits every entry booked there.
  bool isRead(DateTime day);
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
  bool isRead(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    return number >= _first && number <= _last;
  }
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
