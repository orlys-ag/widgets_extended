/// What a store's series writes take and answer: the scope of an edit of a
/// series' occurrences ([CalendarEditScope]), the rules and the time a
/// write is checked under ([CalendarSeriesRules]), an edit of an
/// occurrence and those it reaches ([CalendarOccurrenceEdit]), a delete of
/// them ([CalendarOccurrenceDelete]), the check of one occurrence
/// ([CalendarOccurrenceCheck]), what a write stored
/// ([CalendarSeriesWrite]), and what a store takes of an edit or a delete
/// before it writes ([CalendarOccurrenceEditOptions],
/// [CalendarOccurrenceDeleteOptions]).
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
///
/// A given [rule] and [ending] apply from the written series' first date:
/// an ending after a count counts the dates from there. Where
/// [repeatFromOccurrence] is true they are stated from the edited
/// occurrence on instead: the series written makes, from the
/// occurrence's moved date on, the dates [rule] and [ending] make for a
/// series first on that date, and a write whose series would not make
/// that date is refused.
@immutable
final class CalendarOccurrenceEdit<T> {
  /// The edit of the occurrence [entry]'s id names over [scope], with
  /// [rule] and [ending] where given, stated from the edited occurrence on
  /// where [repeatFromOccurrence].
  ///
  /// Throws an [ArgumentError], in every build, naming `entry` for an
  /// entry with no id, naming `rule` or `ending` for one given with
  /// [CalendarEditScope.thisOccurrence], which changes no series' rule or
  /// ending, and naming `repeatFromOccurrence` where it is true and no
  /// [rule] or no [ending] is given.
  CalendarOccurrenceEdit({
    required this.entry,
    required this.scope,
    this.rule,
    this.ending,
    this.repeatFromOccurrence = false,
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
    if (repeatFromOccurrence && (rule == null || ending == null)) {
      throw ArgumentError.value(
        repeatFromOccurrence,
        "repeatFromOccurrence",
        "A repeat stated from the occurrence on gives a rule and an ending",
      );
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
  /// rule. An ending after a count given counts from the written series'
  /// first date, or where [repeatFromOccurrence] from the edited
  /// occurrence's moved date.
  final CalendarRecurrenceEnd? ending;

  /// Whether [rule] and [ending] are stated from the edited occurrence on:
  /// the series written makes, from the occurrence's moved date on, the
  /// dates they make for a series first on that date, its count of the
  /// dates before it added to an ending after a count, and a write whose
  /// series would not make that date, or whose ending on a date lies
  /// before it, is refused with an [ArgumentError] naming `edit`. False by
  /// default, where they apply from the written series' first date.
  final bool repeatFromOccurrence;

  @override
  String toString() {
    return "CalendarOccurrenceEdit(${entry.id}, ${scope.name}"
        "${rule == null ? "" : ", $rule"}"
        "${ending == null ? "" : ", $ending"}"
        "${repeatFromOccurrence ? ", from the occurrence" : ""})";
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

/// What a store takes of an edit of a series' occurrence before it writes
/// it (`CalendarStore.occurrenceEditOptions`): the [scopes] it writes the
/// edit under, whether a repeat changed from the occurrence is written
/// ([mayChangeRule]), the days the write moves the series' dates by
/// ([movedDays]), and the series' repeat from the occurrence on ([rule],
/// [ending]), which a repeat field shows. Compared by value.
@immutable
final class CalendarOccurrenceEditOptions {
  /// The options of an edit the store writes under [scopes], with
  /// [mayChangeRule], [movedDays], [rule] and [ending].
  CalendarOccurrenceEditOptions({
    required Set<CalendarEditScope> scopes,
    required this.mayChangeRule,
    required this.movedDays,
    required this.rule,
    required this.ending,
  }) : scopes = Set<CalendarEditScope>.unmodifiable(<CalendarEditScope>[
         for (final scope in CalendarEditScope.values)
           if (scopes.contains(scope)) scope,
       ]);

  /// The scopes under which the store's `updateOccurrences` of the edit
  /// is not refused before its check, in [CalendarEditScope.values]' order;
  /// unmodifiable. [CalendarEditScope.thisOccurrence] is among them where
  /// the edit gives no rule and no ending; each needs the rules' current
  /// time and the edit's entry on the store's clock, and the two wider
  /// scopes also need the history lock to leave a date of the series open,
  /// a rule given or the series' rule moving by [movedDays], that rule
  /// making the scope's first written date, which the ending does not end
  /// before, and, for an edit stated from the occurrence on, that rule
  /// making the occurrence's moved date for a series first on that date.
  final Set<CalendarEditScope> scopes;

  /// Whether every [CalendarEditScope.thisAndFollowing] edit of the same
  /// entry stated from the occurrence on
  /// ([CalendarOccurrenceEdit.repeatFromOccurrence]), giving a rule that
  /// makes the entry's start date on the store's clock and an ending not
  /// before it, is not refused before its check: the rules' current time
  /// and the entry are on the store's clock, the history lock leaves the
  /// occurrence's own date open, and that date moved by [movedDays] is the
  /// entry's start date.
  final bool mayChangeRule;

  /// The days the write moves the series' dates by: 0 where the entry's
  /// start, end and kind are the occurrence's as the store shows it, or
  /// where the store's clock cannot hold the entry, and otherwise the
  /// entry's start date on the series' clock, an all-day start's own
  /// date, less the occurrence's original date.
  final int movedDays;

  /// The series' rule from the occurrence on, as a write of the entry
  /// giving no rule leaves it: moved by [movedDays] where that is not 0
  /// and the rule moves (`CalendarRecurrenceRule.shiftedBy`), and the
  /// series' own otherwise.
  final CalendarRecurrenceRule rule;

  /// The series' ending from the occurrence's original date on: an ending
  /// after a count less the dates the series makes before that date, at
  /// least 1; an ending on a date, moved by [movedDays] where [rule] is
  /// moved, and as held otherwise; and never as held. An edit giving a
  /// repeat in this frame states it from the occurrence on
  /// ([CalendarOccurrenceEdit.repeatFromOccurrence]).
  final CalendarRecurrenceEnd ending;

  @override
  bool operator ==(Object other) {
    return other is CalendarOccurrenceEditOptions &&
        setEquals(other.scopes, scopes) &&
        other.mayChangeRule == mayChangeRule &&
        other.movedDays == movedDays &&
        other.rule == rule &&
        other.ending == ending;
  }

  @override
  int get hashCode {
    return Object.hash(
      Object.hashAll(scopes),
      mayChangeRule,
      movedDays,
      rule,
      ending,
    );
  }

  @override
  String toString() {
    return "CalendarOccurrenceEditOptions("
        "${scopes.map((scope) {
          return scope.name;
        }).join(", ")}, "
        "${mayChangeRule ? "may change the rule" : "keeps the rule"}, "
        "moved $movedDays days, $rule, $ending)";
  }
}

/// What a store takes of a delete of a series' occurrence before it
/// deletes (`CalendarStore.occurrenceDeleteOptions`): the [scopes] it
/// deletes under. Compared by value.
@immutable
final class CalendarOccurrenceDeleteOptions {
  /// The options of a delete the store makes under [scopes].
  CalendarOccurrenceDeleteOptions({required Set<CalendarEditScope> scopes})
    : scopes = Set<CalendarEditScope>.unmodifiable(<CalendarEditScope>[
        for (final scope in CalendarEditScope.values)
          if (scopes.contains(scope)) scope,
      ]);

  /// The scopes under which the store's `deleteOccurrences` is not refused
  /// before its check, in [CalendarEditScope.values]' order; unmodifiable.
  /// [CalendarEditScope.thisOccurrence] is among them where the rules'
  /// current time is on the store's clock, and the other two where the
  /// history lock also leaves a date of the series open.
  final Set<CalendarEditScope> scopes;

  @override
  bool operator ==(Object other) {
    return other is CalendarOccurrenceDeleteOptions &&
        setEquals(other.scopes, scopes);
  }

  @override
  int get hashCode {
    return Object.hashAll(scopes);
  }

  @override
  String toString() {
    return "CalendarOccurrenceDeleteOptions(${scopes.map((scope) {
      return scope.name;
    }).join(", ")})";
  }
}
