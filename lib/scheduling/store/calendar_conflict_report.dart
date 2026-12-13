/// The conflict report: [CalendarConflictReport], the report of the
/// entries a policy's booking rules refuse as they stand, which a host
/// answers itself or leaves to `CalendarStoreConflictReport`, the default
/// over a reader and a policy; with what it is asked,
/// [CalendarConflictQuery], and what it answers, [CalendarEntryConflict].
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../policy/schedule_problem.dart';

/// A report of the entries that conflict: [conflictsBetween] answers a
/// [CalendarConflictQuery] with each entry on its days that a policy's
/// booking rules refuse as it stands, the overlap rule among them, with
/// every refusal of it.
///
/// `CalendarStoreConflictReport` is the default over a reader and a
/// policy; a host's own, such as one asking a server, extends this class
/// in a `final` or `base` class.
abstract base class CalendarConflictReport<T> {
  /// Const, so a subclass can be const.
  const CalendarConflictReport();

  /// Each entry on `query`'s days that conflicts, with its problems, in the
  /// order the report reads them; none where none does.
  List<CalendarEntryConflict<T>> conflictsBetween(CalendarConflictQuery query);
}

/// What a conflict report is asked: the entries on the civil days from
/// [first] to [last], the occurrences of series always and the plain
/// entries where [includesPlainEntries].
///
/// Compared by both days as instants and by [includesPlainEntries].
@immutable
final class CalendarConflictQuery {
  /// The query of the days from [first] to [last], each read by its year,
  /// month and day on the clock of the reader the report reads, with the
  /// plain entries where [includesPlainEntries]. It checks nothing and
  /// throws nothing: a [last] before [first] asks no day.
  const CalendarConflictQuery({
    required this.first,
    required this.last,
    this.includesPlainEntries = false,
  });

  /// The first civil day asked, read by its year, month and day.
  final DateTime first;

  /// The last civil day asked, read by its year, month and day.
  final DateTime last;

  /// Whether the report asks the plain entries too, those of no series;
  /// false by default, for the occurrences alone.
  final bool includesPlainEntries;

  @override
  bool operator ==(Object other) {
    return other is CalendarConflictQuery &&
        sameTime(other.first, first) &&
        sameTime(other.last, last) &&
        other.includesPlainEntries == includesPlainEntries;
  }

  @override
  int get hashCode {
    return Object.hash(
      first.microsecondsSinceEpoch,
      last.microsecondsSinceEpoch,
      includesPlainEntries,
    );
  }

  @override
  String toString() {
    return "CalendarConflictQuery(${CalendarDates.isoDate(first)} to "
        "${CalendarDates.isoDate(last)}"
        "${includesPlainEntries ? ", plain entries included" : ""})";
  }
}

/// What a conflict report answers of one entry: the [entry] as the reader
/// shows it, and the [problems] that refuse it as it stands.
///
/// Compared by [entry] and by [problems] in order.
@immutable
final class CalendarEntryConflict<T> {
  /// The conflict of [entry], refused by [problems], held as an
  /// unmodifiable copy in order.
  CalendarEntryConflict({
    required this.entry,
    required Iterable<CalendarScheduleProblem> problems,
  }) : problems = List<CalendarScheduleProblem>.unmodifiable(problems);

  /// The entry, as the reader shows it.
  final CalendarEntry<T> entry;

  /// The problems that refuse it, in the order of the rules that answered
  /// them; unmodifiable.
  final List<CalendarScheduleProblem> problems;

  @override
  bool operator ==(Object other) {
    return other is CalendarEntryConflict<T> &&
        other.entry == entry &&
        listEquals(other.problems, problems);
  }

  @override
  int get hashCode {
    return Object.hash(entry, Object.hashAll(problems));
  }

  @override
  String toString() {
    return "CalendarEntryConflict(${entry.id}, $problems)";
  }
}
