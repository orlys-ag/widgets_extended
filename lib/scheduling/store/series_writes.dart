/// The pipeline every store runs a series write through before it checks
/// and commits it ([planSeriesWrite]): the write asked
/// ([SeriesWriteRequest]), the refusals the stores share, the edit of a
/// create ([seriesCreateEditOf]) and the ids a write gives what it adds
/// ([NumberedIds]).
library;

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_series.dart';
import '../policy/schedule_problem.dart';
import 'calendar_series_write.dart';
import 'calendar_store.dart';
import 'series_edits.dart';

/// A series write a store is asked for: a create of [series], an [edit] of
/// an occurrence and those its scope reaches, or a [delete] of them, each
/// under [rules].
final class SeriesWriteRequest<T> {
  /// The create of [series] under [rules].
  SeriesWriteRequest.create(CalendarSeries<T> this.series, this.rules)
    : edit = null,
      delete = null;

  /// The write of [edit] under [rules].
  SeriesWriteRequest.edit(CalendarOccurrenceEdit<T> this.edit, this.rules)
    : series = null,
      delete = null;

  /// The write of [delete] under [rules].
  SeriesWriteRequest.delete(CalendarOccurrenceDelete this.delete, this.rules)
    : series = null,
      edit = null;

  /// The rules each occurrence the write writes is checked under.
  final CalendarSeriesRules<T> rules;

  /// The series a create adds; null for an edit or a delete.
  final CalendarSeries<T>? series;

  /// The edit an update writes; null otherwise.
  final CalendarOccurrenceEdit<T>? edit;

  /// The delete a delete writes; null otherwise.
  final CalendarOccurrenceDelete? delete;

  /// The id of the occurrence an edit or a delete names; null for a
  /// create.
  String? get occurrenceId {
    return edit?.entry.id ?? delete?.id;
  }

  /// The name an edit's or a delete's argument has in a store's refusal of
  /// the occurrence it names: `"edit"` for an edit, `"delete"` otherwise.
  String get argumentName {
    return edit != null ? "edit" : "delete";
  }
}

/// The edit [request] makes of the store, computed once its shared
/// refusals pass, in this order:
///
/// 1. [request]'s rules' current time on the clock of [zone], the store's
///    ([seriesRulesClockRefusal]);
/// 2. for a create, its id where [seriesHeld] or [seriesIdsNamedByEntries]
///    holds it ([seriesIdTakenRefusal]), then [heldRefusal], then the
///    create's edit under its id or [nextSeriesId]'s
///    ([seriesCreateEditOf]);
/// 3. for an edit or a delete, [resolve], the occurrence it names as the
///    store holds it, which throws the store's refusal of an id naming
///    none and answers null to defer the write, then [heldRefusal], then
///    a stop answering null where [resolve] deferred;
/// 4. for a scope past [CalendarEditScope.thisOccurrence], the history
///    lock, computed once, leaving no date of the series open
///    ([seriesLockOf], [seriesLockedRefusal]);
/// 5. the edit of the occurrence ([editOfOccurrence]), of those the scope
///    reaches ([editOfOccurrences]) or their delete
///    ([deleteOfOccurrences]), from the first day the lock leaves open,
///    the series a split adds named by [nextSeriesId] and the entries it
///    detaches by [nextEntryId].
///
/// The refusals name the occurrence [resolve] answers, as the store shows
/// it; the edit is computed against [shownAtCall] where given, the
/// occurrence as the store showed it at the write's call, for a store
/// that resolves the occurrence again after a wait, and against the
/// occurrence [resolve] answers otherwise.
///
/// [heldRefusal] answers the refusal of a write the store holds in flight
/// on the same series or occurrence, null where it holds none; a store
/// that commits within the call gives none. [seriesIdsNamedByEntries], the
/// series ids the store's plain entries' ids name as occurrences', is read
/// only for a create given an id.
///
/// Throws the refusals above, what [resolve], [heldRefusal],
/// [nextSeriesId] and [nextEntryId] throw, and what computing the edit
/// throws. Answers null only where [resolve] deferred.
SeriesEdit<T>? planSeriesWrite<T>({
  required SeriesWriteRequest<T> request,
  required Location? zone,
  required SeriesOccurrence<T>? Function() resolve,
  required bool Function(String id) seriesHeld,
  required Set<String> Function() seriesIdsNamedByEntries,
  required String Function() nextSeriesId,
  required String Function() nextEntryId,
  Object? Function()? heldRefusal,
  CalendarEntry<T>? shownAtCall,
}) {
  final rules = request.rules;
  if (!seriesRulesOnClock<T>(rules, zone)) {
    throw seriesRulesClockRefusal(rules);
  }
  final created = request.series;
  if (created != null) {
    final given = created.id;
    if (given != null &&
        (seriesHeld(given) || seriesIdsNamedByEntries().contains(given))) {
      throw seriesIdTakenRefusal(given, held: seriesHeld(given));
    }
    final held = heldRefusal?.call();
    if (held != null) {
      throw held;
    }
    return seriesCreateEditOf<T>(created, given ?? nextSeriesId(), zone);
  }
  final occurrence = resolve();
  final held = heldRefusal?.call();
  if (held != null) {
    throw held;
  }
  if (occurrence == null) {
    return null;
  }
  final edit = request.edit;
  final scope = edit?.scope ?? request.delete!.scope;
  int? openDay;
  if (scope != CalendarEditScope.thisOccurrence) {
    final lock = seriesLockOf<T>(occurrence.series, rules);
    if (lock.closed) {
      throw seriesLockedRefusal<T>(occurrence);
    }
    openDay = lock.openDay;
  }
  if (edit == null) {
    return deleteOfOccurrences<T>(
      series: occurrence.series,
      date: occurrence.key.date,
      scope: scope,
      openDay: openDay,
    );
  }
  final shown = shownAtCall ?? occurrence.shown;
  if (scope == CalendarEditScope.thisOccurrence) {
    return editOfOccurrence<T>(
      series: occurrence.series,
      date: occurrence.key.date,
      shown: shown,
      written: zonedEntryOf(edit.entry, zone),
    );
  }
  return editOfOccurrences<T>(
    series: occurrence.series,
    shown: shown,
    edit: edit,
    openDay: openDay,
    nextSeriesId: nextSeriesId,
    nextEntryId: nextEntryId,
    zone: zone,
  );
}

/// The refusal of a series write whose [rules]' current time is not on the
/// store's clock: an [ArgumentError] naming `rules`.
ArgumentError seriesRulesClockRefusal(Object rules) {
  return ArgumentError.value(
    rules,
    "rules",
    "A series write's current time is on the store's clock",
  );
}

/// The refusal of a create of a series of the id [id] the store holds: a
/// series' id where [held], and otherwise a series id its plain entries'
/// ids name as occurrences'. An [ArgumentError] naming `series`.
ArgumentError seriesIdTakenRefusal(String id, {required bool held}) {
  return ArgumentError.value(
    id,
    "series",
    held
        ? "A series has this id."
        : "An entry has the id of an occurrence of this series.",
  );
}

/// The refusal of a write past one occurrence of [occurrence]'s series
/// that the history lock leaves no date of open: [occurrence], as the
/// store shows it, refused as [CalendarScheduleLocked].
CalendarSeriesRefusedException seriesLockedRefusal<T>(
  SeriesOccurrence<T> occurrence,
) {
  return CalendarSeriesRefusedException(<CalendarOccurrenceCheck>[
    CalendarOccurrenceCheck(
      key: occurrence.key,
      start: occurrence.shown.start,
      end: occurrence.shown.end,
      problems: const <CalendarScheduleProblem>[CalendarScheduleLocked()],
    ),
  ]);
}

/// The edit of a create of [series] under [id], holding it as naming
/// [zone], the store's, where it names none and [zone] is given.
SeriesEdit<T> seriesCreateEditOf<T>(
  CalendarSeries<T> series,
  String id,
  Location? zone,
) {
  final held = series.id == id && (series.zone != null || zone == null)
      ? series
      : series.copyWith(id: id, zone: series.zone ?? zone);
  return SeriesEdit<T>(
    parts: <SeriesEditPart<T>>[
      seriesEditPartOf<T>(before: null, after: held, origin: null, delta: 0),
    ],
  );
}

/// The ids `<prefix>-<n>` a write gives the series or the entries it adds:
/// counting up from [next], each the first that [taken] answers false for.
final class NumberedIds {
  /// The ids of [prefix] from [next] on that [taken] does not hold.
  NumberedIds(this._prefix, {this.next = 1, required this.taken});

  final String _prefix;

  /// Whether the store holds the id, so [take] passes it.
  final bool Function(String id) taken;

  /// The number of the id the next [take] tries first.
  int next;

  /// The first `<prefix>-<n>` from [next] on that [taken] answers false
  /// for, counting [next] past it.
  String take() {
    while (true) {
      final id = "$_prefix-$next";
      next++;
      if (!taken(id)) {
        return id;
      }
    }
  }
}
