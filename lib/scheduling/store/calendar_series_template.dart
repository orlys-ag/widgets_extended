/// The series writes a store that commits within the call runs through
/// ([CalendarSeriesTemplate]), and the edit it commits
/// ([CalendarSeriesEdit]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../entries/calendar_entry.dart';
import '../entries/calendar_series.dart';
import 'calendar_series_write.dart';
import 'calendar_store.dart';
import 'series_check.dart';
import 'series_edits.dart';
import 'series_writes.dart';

/// What a series write stores, as a store's
/// [CalendarSeriesTemplate.commitSeriesEdit] receives it once its check
/// has passed: the series it stores, changes, ends or removes, and the
/// plain entries it adds.
@immutable
final class CalendarSeriesEdit<T> {
  CalendarSeriesEdit._(this._edit)
    : series = List<CalendarSeries<T>>.unmodifiable(<CalendarSeries<T>>[
        for (final part in _edit.parts) ?part.after,
      ]),
      removed = List<CalendarSeries<T>>.unmodifiable(<CalendarSeries<T>>[
        for (final part in _edit.parts)
          if (part.after == null) ?part.before,
      ]),
      detached = List<CalendarEntry<T>>.unmodifiable(_edit.detached);

  final SeriesEdit<T> _edit;

  /// Each series the edit stores, changes or ends, as the edit leaves it,
  /// each with its id, in the order of their first dates: a series it
  /// adds under an id the store holds no series of, and one it changes or
  /// ends under the id of the series it replaces; unmodifiable.
  final List<CalendarSeries<T>> series;

  /// Each series the edit removes whole, as the store held it before the
  /// edit; unmodifiable.
  final List<CalendarSeries<T>> removed;

  /// The plain entries the edit adds, detached from a series that no
  /// longer makes their dates, each with an id no held entry has, on the
  /// store's clock; unmodifiable.
  final List<CalendarEntry<T>> detached;

  @override
  String toString() {
    return "CalendarSeriesEdit($series"
        "${removed.isEmpty ? "" : ", removed $removed"}"
        "${detached.isEmpty ? "" : ", detached $detached"})";
  }
}

/// [edit] as the [CalendarSeriesEdit] a store's commit receives.
CalendarSeriesEdit<T> calendarSeriesEditOf<T>(SeriesEdit<T> edit) {
  return CalendarSeriesEdit<T>._(edit);
}

/// The edit [edit] wraps.
SeriesEdit<T> seriesEditInside<T>(CalendarSeriesEdit<T> edit) {
  return edit._edit;
}

/// The series writes of a [CalendarStore] that commits within the call:
/// a store that mixes it in holds series ([allowsSeries]) and writes them
/// by scope with no code of its own past [commitSeriesEdit], which stores
/// a checked edit, and the reads [CalendarStore] asks of every store,
/// [storedSeries] among them. `MemoryCalendarStore` writes through it.
///
/// Each write runs, within its call, the pipeline every store shares: the
/// rules' current time on the store's clock, the series' id or the
/// occurrence named, the history lock, the edit; then the check of each
/// occurrence it writes ([seriesEditChecks]), then [commitSeriesEdit], so
/// nothing is committed for a refused write and no second write plans
/// over the store before the first has committed. A series or a plain
/// entry a write adds takes the next `series-<n>` or `entry-<n>`, counting
/// up from 1 across the store's life, that no held series, held entry or
/// held entry's id naming an occurrence of that series has; a refused
/// write takes no number, and a write the store's listeners make while a
/// commit notifies takes the next ones. A store whose [allowsSeries] is
/// false fails each write with [CalendarStore]'s [UnsupportedError].
base mixin CalendarSeriesTemplate<T> on CalendarStore<T> {
  /// The number of the next `series-<n>` a write tries; it only counts up.
  int _nextSeriesNumber = 1;

  /// The number of the next `entry-<n>` a write or [takeEntryId] tries; it
  /// only counts up.
  int _nextEntryNumber = 1;

  /// True: the store writes series through the template.
  @override
  bool get allowsSeries {
    return true;
  }

  /// Stores [series], naming it the next `series-<n>` where it has no id,
  /// and holding it as naming the store's zone where it names none and the
  /// store has one; checks each occurrence it writes under [rules] over
  /// their horizon ([CalendarSeriesRules.horizonDays]), commits it
  /// ([commitSeriesEdit]) and completes with it and the checks with
  /// warnings.
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming the occurrences
  /// the check refuses, and with an [ArgumentError] naming `rules` where
  /// [rules]' current time is not on the store's clock, and naming
  /// `series` for an id a held series has, or one whose occurrences' ids a
  /// held entry has, committing nothing.
  @override
  Future<CalendarSeriesWrite<T>> createSeries(
    CalendarSeries<T> series,
    CalendarSeriesRules<T> rules,
  ) async {
    if (!allowsSeries) {
      return super.createSeries(series, rules);
    }
    return _write(SeriesWriteRequest<T>.create(series, rules));
  }

  /// Writes [edit] over the live occurrence of a held series its entry's id
  /// names and those its scope reaches: with
  /// [CalendarEditScope.thisOccurrence] that occurrence alone, recording
  /// each field in which the entry differs from it as the store shows it
  /// as its own; otherwise in place from the series' first date, and else
  /// ending the series before the edit's first date and adding a series
  /// from it under the next `series-<n>`, from the later of the
  /// occurrence's date, or the series' first for [CalendarEditScope.all],
  /// and the first date the history lock leaves open. Own changes move with
  /// the series' dates, and one with times on a date the changed series no
  /// longer makes becomes a plain entry under the next `entry-<n>`. Checks
  /// each occurrence it writes under [rules] over their horizon, commits
  /// the edit ([commitSeriesEdit]) and completes with each series it
  /// stored, changed or ended and the checks with warnings.
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming the occurrences
  /// the check refuses, or the edited occurrence as
  /// `CalendarScheduleLocked` where the history lock leaves no date of its
  /// series open; with an [ArgumentError] naming `edit` for an id that
  /// names no live occurrence of a held series, and for a repeat stated
  /// from the occurrence on ([CalendarOccurrenceEdit.repeatFromOccurrence])
  /// whose series would not make the occurrence's moved date, or whose
  /// ending on a date lies before it, naming `rule` where the series' rule,
  /// given or moved, does not make its new first date or cannot move, and
  /// naming `rules` where its current time is not on the store's clock; and
  /// with what the payload's `==` throws, committing nothing.
  @override
  Future<CalendarSeriesWrite<T>> updateOccurrences(
    CalendarOccurrenceEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) async {
    if (!allowsSeries) {
      return super.updateOccurrences(edit, rules);
    }
    return _write(SeriesWriteRequest<T>.edit(edit, rules));
  }

  /// Deletes the live occurrence of a held series [delete]'s id names and
  /// those its scope reaches: with [CalendarEditScope.thisOccurrence] it
  /// cancels the occurrence; otherwise, from the later of the occurrence's
  /// date, or the series' first for [CalendarEditScope.all], and the first
  /// date the history lock leaves open, it removes the series where that
  /// is its first date and ends it on the date before otherwise. Asks
  /// [rules]' policy whether each occurrence it removes that the horizon
  /// reaches may be deleted (`CalendarEditPolicy.mayDelete`), commits the
  /// edit ([commitSeriesEdit]) and completes with each series it changed
  /// or ended in [CalendarSeriesWrite.series] and each it removed in
  /// [CalendarSeriesWrite.removed].
  ///
  /// Fails with a [CalendarSeriesRefusedException] naming each occurrence
  /// the policy refuses, or the occurrence where the history lock leaves no
  /// date of its series open, as `CalendarScheduleLocked`, and with an
  /// [ArgumentError] naming `delete` for an id that names no live
  /// occurrence of a held series and naming `rules` where its current time
  /// is not on the store's clock, committing nothing.
  @override
  Future<CalendarSeriesWrite<T>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<T> rules,
  ) async {
    if (!allowsSeries) {
      return super.deleteOccurrences(delete, rules);
    }
    return _write(SeriesWriteRequest<T>.delete(delete, rules));
  }

  /// Stores [edit] whole within the call: replaces each held series of an
  /// id in [CalendarSeriesEdit.series] with it and holds the others, drops
  /// each of [CalendarSeriesEdit.removed] and holds each entry of
  /// [CalendarSeriesEdit.detached] under its id; then notifies the
  /// listeners. A throw fails the write, which takes no number.
  @protected
  void commitSeriesEdit(CalendarSeriesEdit<T> edit);

  /// The checks of each occurrence [edit] writes, or for a delete removes,
  /// under [rules] over the store as the edit leaves it: those refused,
  /// with problems, first and then those warned, each group in the order
  /// of the occurrences' starts, then of their original dates. Throws what
  /// a rule's hook or the payload's `==` throws, which fails the write.
  ///
  /// By default the check every store runs, over the store's own reads:
  /// its entries from [visitBooked], [visitEntries] and [entriesBetween],
  /// less the occurrences of each series [edit] changes or removes, beside
  /// [edit]'s own series and detached entries, each day read where
  /// [isRead] answers true for it. A store that reads its days through a
  /// source answers false for a day it has not read, which a booking rule
  /// reading that day refuses (`CalendarScheduleUnreadDays`).
  @protected
  List<CalendarOccurrenceCheck> seriesEditChecks(
    CalendarSeriesEdit<T> edit,
    CalendarSeriesRules<T> rules,
  ) {
    final inside = edit._edit;
    final checks = checkSeriesEdit<T>(
      edit: inside,
      rules: rules,
      store: this,
      stored: SeriesCheckStored<T>.reader(
        this,
        hiddenSeriesIds: <String>{
          for (final part in inside.parts) ?part.before?.id,
        },
      ),
      unchanged: const <Never>[],
    );
    return <CalendarOccurrenceCheck>[...checks.refused, ...checks.warned];
  }

  /// The series ids the store's plain entries' ids name as occurrences'
  /// (`CalendarOccurrenceKey.entryId`), which no series a write adds takes;
  /// none by default. Read at most once per write, and only where it adds
  /// a series or a create gives an id.
  @protected
  Set<String> seriesIdsNamedByEntries() {
    return const <String>{};
  }

  /// Whether the store holds an entry of [id], so no entry a write adds
  /// takes it: by default where [storedEntry] answers one.
  @protected
  bool entryIdTaken(String id) {
    return storedEntry(id) != null;
  }

  /// The next `entry-<n>` that [entryIdTaken] does not answer true for,
  /// from the number the store's writes have counted to, counting past it,
  /// for a plain entry the store adds with no id of its own.
  @nonVirtual
  @protected
  String takeEntryId() {
    final ids = NumberedIds(
      "entry",
      next: _nextEntryNumber,
      taken: entryIdTaken,
    );
    final id = ids.take();
    _nextEntryNumber = math.max(_nextEntryNumber, ids.next);
    return id;
  }

  /// Runs [request] through the shared pipeline ([planSeriesWrite]), its
  /// check and its commit, within the call, and answers what it stored.
  CalendarSeriesWrite<T> _write(SeriesWriteRequest<T> request) {
    late final named = seriesIdsNamedByEntries();
    final seriesIds = NumberedIds(
      "series",
      next: _nextSeriesNumber,
      taken: (id) {
        return storedSeries(id) != null || named.contains(id);
      },
    );
    final entryIds = NumberedIds(
      "entry",
      next: _nextEntryNumber,
      taken: entryIdTaken,
    );
    final planned = planSeriesWrite<T>(
      request: request,
      zone: zone,
      resolve: () {
        final id = request.occurrenceId!;
        final occurrence = heldOccurrenceOf<T>(this, id);
        if (occurrence == null) {
          throw ArgumentError.value(id, request.argumentName, "No entry.");
        }
        return occurrence;
      },
      seriesHeld: (id) {
        return storedSeries(id) != null;
      },
      seriesIdsNamedByEntries: () {
        return named;
      },
      nextSeriesId: seriesIds.take,
      nextEntryId: entryIds.take,
    )!;
    final edit = CalendarSeriesEdit<T>._(planned);
    final checks = seriesEditChecks(edit, request.rules);
    final refused = <CalendarOccurrenceCheck>[
      for (final check in checks)
        if (check.problems.isNotEmpty) check,
    ];
    if (refused.isNotEmpty) {
      throw CalendarSeriesRefusedException(refused);
    }
    commitSeriesEdit(edit);
    // A listener's write while the commit notifies may have counted
    // further; the counters only count up.
    _nextSeriesNumber = math.max(_nextSeriesNumber, seriesIds.next);
    _nextEntryNumber = math.max(_nextEntryNumber, entryIds.next);
    return CalendarSeriesWrite<T>(
      series: edit.series,
      removed: edit.removed,
      warnings: <CalendarOccurrenceCheck>[
        for (final check in checks)
          if (check.problems.isEmpty) check,
      ],
    );
  }
}
