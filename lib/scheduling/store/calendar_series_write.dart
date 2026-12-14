/// What a store's series writes take and answer: the scope of an edit of a
/// series' occurrences ([CalendarEditScope]), the rules and the time a
/// write is checked under ([CalendarSeriesRules]), an edit of an
/// occurrence and those it reaches ([CalendarOccurrenceEdit]), a delete of
/// them ([CalendarOccurrenceDelete]), the check of one occurrence
/// ([CalendarOccurrenceCheck]), and what a write stored
/// ([CalendarSeriesWrite]).
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_recurrence.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_occurrence.dart';
import '../entries/calendar_series.dart';
import '../policy/booking.dart';
import '../policy/edit_policy.dart';
import '../policy/edit_rules.dart';
import '../policy/schedule_problem.dart';

/// Which occurrences of a series an edit or a delete of one of them
/// reaches: that occurrence alone, it and every later one, or the whole
/// series. A closed set, over which a host switches exhaustively.
enum CalendarEditScope {
  /// The occurrence alone, as a write of its entry
  /// (`CalendarStore.update`) changes it.
  thisOccurrence,

  /// The occurrence and every later one: the series ends before the
  /// occurrence's date, and a new series carries the edit from it.
  thisAndFollowing,

  /// Every occurrence: the series changes in place, under its id.
  all,
}

/// The rules and the time a store checks a series write under: the edit
/// rules ([editRules]), read in the store's hours, the time [now], and the
/// days, [horizonDays] from the later of today and the first occurrence
/// the write changes, over which each occurrence it writes is checked.
///
/// Compared by value.
@immutable
final class CalendarSeriesRules<T> {
  /// The rules [editRules] at [now], checking the occurrences a write
  /// changes over [horizonDays] days.
  ///
  /// Throws an [ArgumentError], in every build, naming `horizonDays` for
  /// one under 1.
  CalendarSeriesRules({
    required this.editRules,
    required this.now,
    this.horizonDays = defaultHorizonDays,
  }) {
    if (horizonDays < 1) {
      throw ArgumentError.value(
        horizonDays,
        "horizonDays",
        "A horizon holds a day or more",
      );
    }
  }

  /// The days a write is checked over unless it is given others: a year.
  static const int defaultHorizonDays = 365;

  /// The edit rules each occurrence is checked under, in the store's
  /// hours.
  final CalendarEditRules<T> editRules;

  /// The time the write is checked at, on the store's clock.
  final CalendarNow now;

  /// The days, from the later of today and the first occurrence the write
  /// changes, whose occurrences the write's check asks; the first such
  /// occurrence is asked wherever it lies, and so is the first starting
  /// after the booking rules' last start: the earliest, over each
  /// `CalendarStartLimits.notAfter` their
  /// `CalendarBookingRule.startLimitsOf` answers asked of no day, of the
  /// last instant before that `notAfter`'s clock first reads the day after
  /// the one it reads at it.
  final int horizonDays;

  @override
  bool operator ==(Object other) {
    return other is CalendarSeriesRules<T> &&
        other.editRules == editRules &&
        other.now == now &&
        other.horizonDays == horizonDays;
  }

  @override
  int get hashCode {
    return Object.hash(editRules, now, horizonDays);
  }

  @override
  String toString() {
    return "CalendarSeriesRules($editRules, $now, $horizonDays days)";
  }
}

/// An edit of a series' occurrence and those its [scope] reaches: [entry],
/// the occurrence's entry as edited, whose id names it
/// (`CalendarOccurrenceKey.entryId`), and where given a [rule] and an
/// [ending] the series takes from the edited occurrence on.
///
/// The edit changes each field in which [entry] differs from the
/// occurrence as the store shows it; a change of times gives the series
/// [entry]'s start minute, wall length and kind, and moves its dates by
/// the days [entry]'s start date lies from the occurrence's original date.
@immutable
final class CalendarOccurrenceEdit<T> {
  /// The edit of the occurrence [entry]'s id names over [scope], with
  /// [rule] and [ending] where given.
  ///
  /// Throws an [ArgumentError], in every build, naming `entry` for an
  /// entry with no id, and naming `rule` or `ending` for one given with
  /// [CalendarEditScope.thisOccurrence], which changes no series' rule or
  /// ending.
  CalendarOccurrenceEdit({
    required this.entry,
    required this.scope,
    this.rule,
    this.ending,
  }) {
    if (entry.id == null) {
      throw ArgumentError.value(entry, "entry", "An edit's entry has an id");
    }
    if (scope == CalendarEditScope.thisOccurrence) {
      if (rule != null) {
        throw ArgumentError.value(
          rule,
          "rule",
          "An edit of one occurrence changes no rule",
        );
      }
      if (ending != null) {
        throw ArgumentError.value(
          ending,
          "ending",
          "An edit of one occurrence changes no ending",
        );
      }
    }
  }

  /// The occurrence's entry as edited.
  final CalendarEntry<T> entry;

  /// The occurrences the edit reaches.
  final CalendarEditScope scope;

  /// The rule the series takes, or null to keep its rule, moved with its
  /// dates where the edit moves them.
  final CalendarRecurrenceRule? rule;

  /// The ending the series takes, or null to keep its ending, an ending
  /// on a date moved with its dates where the edit moves them and gives no
  /// rule.
  final CalendarRecurrenceEnd? ending;

  @override
  String toString() {
    return "CalendarOccurrenceEdit(${entry.id}, ${scope.name}"
        "${rule == null ? "" : ", $rule"}"
        "${ending == null ? "" : ", $ending"})";
  }
}

/// A delete of a series' occurrence and those its [scope] reaches: [id],
/// the id of the occurrence's entry (`CalendarOccurrenceKey.entryId`).
@immutable
final class CalendarOccurrenceDelete {
  /// The delete of the occurrence [id] names over [scope].
  ///
  /// Throws an [ArgumentError], in every build, naming `id` for an empty
  /// [id].
  CalendarOccurrenceDelete({required this.id, required this.scope}) {
    if (id.isEmpty) {
      throw ArgumentError.value(id, "id", "A delete's id is not empty");
    }
  }

  /// The id of the occurrence's entry.
  final String id;

  /// The occurrences the delete reaches.
  final CalendarEditScope scope;

  @override
  String toString() {
    return "CalendarOccurrenceDelete($id, ${scope.name})";
  }
}

/// What a series write's check answered of one occurrence: its [key], its
/// times on the store's clock, and the [problems] that refuse it or the
/// [warnings] that let it go ahead.
@immutable
final class CalendarOccurrenceCheck {
  /// The check of the occurrence [key] names, from [start] to [end], with
  /// [problems] and [warnings].
  CalendarOccurrenceCheck({
    required this.key,
    required this.start,
    required this.end,
    Iterable<CalendarScheduleProblem> problems = const <Never>[],
    Iterable<CalendarScheduleWarning> warnings = const <Never>[],
  }) : problems = List<CalendarScheduleProblem>.unmodifiable(problems),
       warnings = List<CalendarScheduleWarning>.unmodifiable(warnings);

  /// The occurrence checked.
  final CalendarOccurrenceKey key;

  /// Its start, on the store's clock.
  final DateTime start;

  /// Its end, on the store's clock.
  final DateTime end;

  /// The problems that refuse it, in the order the schedule check gives
  /// them; unmodifiable.
  final List<CalendarScheduleProblem> problems;

  /// The warnings the booking rules answer for it; unmodifiable.
  final List<CalendarScheduleWarning> warnings;

  @override
  String toString() {
    return "CalendarOccurrenceCheck($key, $start to $end"
        "${problems.isEmpty ? "" : ", $problems"}"
        "${warnings.isEmpty ? "" : ", warned $warnings"})";
  }
}

/// What a series write stored: each series it stored, changed or ended,
/// as stored, each it removed whole, as it was held, and the occurrences
/// its check warned of.
@immutable
final class CalendarSeriesWrite<T> {
  /// The write of [series] and [removed], each in date order, with
  /// [warnings].
  CalendarSeriesWrite({
    required Iterable<CalendarSeries<T>> series,
    Iterable<CalendarSeries<T>> removed = const <Never>[],
    Iterable<CalendarOccurrenceCheck> warnings = const <Never>[],
  }) : series = List<CalendarSeries<T>>.unmodifiable(series),
       removed = List<CalendarSeries<T>>.unmodifiable(removed),
       warnings = List<CalendarOccurrenceCheck>.unmodifiable(warnings);

  /// Each series the write stored, changed or ended, as stored, in the
  /// order of their first dates; unmodifiable.
  final List<CalendarSeries<T>> series;

  /// Each series the write removed whole, as the store held it before the
  /// write, in the order of their first dates; unmodifiable.
  final List<CalendarSeries<T>> removed;

  /// The checks of the occurrences the booking rules warned of, in date
  /// order, each with its warnings; unmodifiable.
  final List<CalendarOccurrenceCheck> warnings;

  @override
  String toString() {
    return "CalendarSeriesWrite($series"
        "${removed.isEmpty ? "" : ", removed $removed"}"
        "${warnings.isEmpty ? "" : ", warned $warnings"})";
  }
}
