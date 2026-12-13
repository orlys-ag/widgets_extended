/// The walk of one lane-day: the grid starts of one civil day for a create
/// or a change booking one set of resources, which
/// `CalendarEditRules.firstSlot` and the slot search test their slots
/// through. Internal: no barrel shows it.
library;

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'edit_policy.dart';

/// The timelines walks have built, in a debug build: one each time a
/// [SlotWalk] sorts its read into the start-sorted timeline it sweeps.
/// Tests read differences.
int debugSlotWalkTimelineCount = 0;

/// One entry of a walk's timeline: its place in the walk's read, its
/// source index, and its times as instants.
typedef _Timed<T> = ({int index, CalendarEntry<T> entry, int start, int end});

/// What a rule answered at its first refusal in a walk: that refusal's
/// answer, and the stretches its start limits closed then, merged, with a
/// pointer past those that end before the last slot asked.
final class _RuleRefusal {
  _RuleRefusal(this.answer, this.closed);

  final CalendarBookingAnswer answer;

  final List<({DateTime start, DateTime end})> closed;

  int at = 0;

  /// Whether the slot from [start] to [end] meets a stretch of [closed];
  /// the slots asked start no earlier than the one before.
  bool meets(DateTime start, DateTime end) {
    while (at < closed.length && !closed[at].end.isAfter(start)) {
      at++;
    }
    return at < closed.length && closed[at].start.isBefore(end);
  }
}

/// The walk of [day] for a create, or a change of [changing], booking
/// [resources]: what a search of the day's grid starts keeps across its
/// starts, and, for the slot search, across its calls on the day.
///
/// It reads the day's bookings once, at the first slot it tests against
/// them ([blocked]), and asks [rules] for their start limits once before
/// its first slot, where it is told the time and [rules] is not empty, and
/// each rule again at the first refusal its `answerOf` answers in the walk
/// ([answeringOf]). The starts it is asked of come in the order of their
/// instants, a debug build asserting it.
final class SlotWalk<T> {
  /// The walk of [day], a day start on its clock, testing the entries of
  /// [clearOf], or under [byResource] those [booked] shows booked on
  /// [resources], less [excludedId]'s, and asking [rules] and [overlapRule]
  /// at [now].
  SlotWalk({
    required DateTime day,
    required Set<CalendarResource> resources,
    required Iterable<CalendarEntry<T>> clearOf,
    required CalendarBookingReader<T>? booked,
    required CalendarNow? now,
    required CalendarOverlapRule<T>? overlapRule,
    required this.rules,
    required bool byResource,
    CalendarEntry<T>? changing,
    String? excludedId,
  }) : _day = day,
       _dayEnd = CalendarDates.addDays(day, 1),
       _resources = resources,
       _clearOf = clearOf,
       _booked = booked,
       _now = now,
       _byResource = byResource,
       _changing = changing,
       _excludedId = excludedId,
       _guarded =
           booked != null &&
           overlapRule != null &&
           overlapRuleReads<T>(overlapRule, resources),
       ruleReader = now == null || rules.isEmpty
           ? null
           : booked ??
                 CalendarBookingReader<T>.of(clearOf, first: day, last: day) {
    final reader = ruleReader;
    if (reader != null) {
      _askLimits(reader, now!);
    }
  }

  final DateTime _day;

  final DateTime _dayEnd;

  final Set<CalendarResource> _resources;

  final Iterable<CalendarEntry<T>> _clearOf;

  final CalendarBookingReader<T>? _booked;

  final CalendarNow? _now;

  final bool _byResource;

  final CalendarEntry<T>? _changing;

  final String? _excludedId;

  /// Whether a slot meeting a day [_booked] has not read is not free: where
  /// the overlap rule names a range for the walk's resources, its own
  /// times, as the booking path refuses a range over an unread day.
  final bool _guarded;

  /// The reader the rules read through: the booked reader, or with none a
  /// [CalendarBookingReader.of] of the walk's `clearOf` holding its day
  /// alone; null where the rules are not asked, with no time or no rules.
  final CalendarBookingReader<T>? ruleReader;

  /// The rules the walk asks, the edit rules' other booking rules, as it
  /// was made with them.
  final List<CalendarBookingRule<T>> rules;

  DateTime? _notBefore;

  DateTime? _notAfter;

  /// The joined `closed` of the limits asked before the first slot,
  /// clipped to the day, sorted and merged where two meet or touch.
  List<({DateTime start, DateTime end})> _closed =
      const <({DateTime start, DateTime end})>[];

  /// The first of [_closed] that does not end at or before the last slot
  /// asked.
  int _closedAt = 0;

  List<({DateTime start, DateTime end})>? _open;

  bool? _dayUnread;

  /// Every entry of the walk's one read, in the order it gave them.
  List<CalendarEntry<T>>? _read;

  /// The read's entries base's test can meet, sorted by start, then by
  /// source index; built at the second slot tested against them.
  List<_Timed<T>>? _timeline;

  /// The next entry of [_timeline] to activate.
  int _activateAt = 0;

  /// The activated entries not yet dropped, in source-index order.
  final List<_Timed<T>> _active = <_Timed<T>>[];

  List<
    CalendarBookingAnswer Function(
      CalendarBookingAsk<T> ask,
      CalendarBookedEntries<T> booked,
    )
  >?
  _answering;

  List<_RuleRefusal?>? _refusals;

  DateTime? _debugLastStart;

  /// The latest start the rules' limits admit on the day, as they answered
  /// before the first slot; null where none gives one.
  DateTime? get notBefore {
    return _notBefore;
  }

  /// The earliest last start the rules' limits admit; null where none
  /// gives one.
  DateTime? get notAfter {
    return _notAfter;
  }

  /// The day, to the next day's start, less the joined `closed` of the
  /// limits asked before the first slot, in order and disjoint; null where
  /// no rule closes any of it.
  List<({DateTime start, DateTime end})>? get open {
    if (_closed.isEmpty) {
      return null;
    }
    return _open ??= _openOf();
  }

  List<({DateTime start, DateTime end})> _openOf() {
    final open = <({DateTime start, DateTime end})>[];
    var from = _day;
    for (final stretch in _closed) {
      if (from.isBefore(stretch.start)) {
        open.add((start: from, end: stretch.start));
      }
      from = stretch.end;
    }
    if (from.isBefore(_dayEnd)) {
      open.add((start: from, end: _dayEnd));
    }
    return open;
  }

  void _askLimits(CalendarBookingReader<T> reader, CalendarNow now) {
    final ask = CalendarStartAsk<T>(
      day: _day,
      resources: _resources,
      now: now,
      reader: reader,
      entry: _changing,
      excludedId: _excludedId,
    );
    List<({DateTime start, DateTime end})>? closed;
    for (final rule in rules) {
      final limits = rule.startLimitsOf(ask);
      if (limits == null) {
        continue;
      }
      final notBefore = limits.notBefore;
      if (notBefore != null &&
          (_notBefore == null || notBefore.isAfter(_notBefore!))) {
        _notBefore = notBefore;
      }
      final notAfter = limits.notAfter;
      if (notAfter != null &&
          (_notAfter == null || notAfter.isBefore(_notAfter!))) {
        _notAfter = notAfter;
      }
      if (limits.closed.isNotEmpty) {
        (closed ??= <({DateTime start, DateTime end})>[]).addAll(limits.closed);
      }
    }
    if (closed != null) {
      _closed = _mergedWithin(closed, _day, _dayEnd);
    }
  }

  /// Whether a start lies in [open], the whole day where it is null, from
  /// [notBefore] to the earlier of [notAfter] and [lastStart], each where
  /// given.
  bool leavesAStart(DateTime? lastStart) {
    final notAfter = _notAfter;
    final last =
        notAfter != null && (lastStart == null || notAfter.isBefore(lastStart))
        ? notAfter
        : lastStart;
    final floor = _notBefore;
    if (_closed.isEmpty && floor == null && last == null) {
      return true;
    }
    for (final window
        in open ??
            <({DateTime start, DateTime end})>[(start: _day, end: _dayEnd)]) {
      final from = floor != null && floor.isAfter(window.start)
          ? floor
          : window.start;
      if (from.isBefore(window.end) && (last == null || !from.isAfter(last))) {
        return true;
      }
    }
    return false;
  }

  /// Whether the limits asked before the first slot admit the slot from
  /// [start] to [end]: it starts neither before [notBefore] nor after
  /// [notAfter] and meets no stretch they closed. Each slot asked starts no
  /// earlier than the one before.
  bool admitsStart(DateTime start, DateTime end) {
    assert(() {
      final last = _debugLastStart;
      if (last != null && start.isBefore(last)) {
        throw StateError(
          "A slot walk was asked of $start after $last, an earlier start",
        );
      }
      if (CalendarDates.dayNumber(start) != CalendarDates.dayNumber(_day) ||
          CalendarDates.lastDayNumberOf(start, end) !=
              CalendarDates.dayNumber(_day)) {
        throw StateError(
          "A slot walk of ${CalendarDates.isoDate(_day)} was asked of a "
          "slot from $start to $end, off its day",
        );
      }
      _debugLastStart = start;
      return true;
    }());
    final notBefore = _notBefore;
    if (notBefore != null && start.isBefore(notBefore)) {
      return false;
    }
    final notAfter = _notAfter;
    if (notAfter != null && start.isAfter(notAfter)) {
      return false;
    }
    final closed = _closed;
    while (_closedAt < closed.length && !closed[_closedAt].end.isAfter(start)) {
      _closedAt++;
    }
    return _closedAt == closed.length || !closed[_closedAt].start.isBefore(end);
  }

  /// Whether the booked reader has not read the walk's day, where the
  /// overlap rule names a range for the walk's resources, so no slot of it
  /// is free: asked of the reader once per walk, at the first slot asked
  /// that the limits admit. False where it reads no booked reader or the
  /// overlap rule names no range.
  bool get dayUnread {
    if (!_guarded) {
      return false;
    }
    return _dayUnread ??= !_booked!.isRead(_day);
  }

  /// Whether an entry the slot from [start] to [end] is tested against
  /// blocks it, as [blocks] answers, handed the entries in the order the
  /// walk's read gave them up to the first it answers true for.
  ///
  /// At the first slot it tests, it reads the day's bookings once: under
  /// the per-resource answer with a booked reader, those it shows booked on
  /// the walk's resources over the slot, none for no resource; with no
  /// booked reader, those of `clearOf` booked on one of them; and under any
  /// other answer every entry of `clearOf`; keeping each. At a later slot
  /// it hands [blocks] only the entries of that read that share time with
  /// the slot's neighbourhood: those starting before [end] and ending after
  /// [start], from a timeline of the read sorted by start, built once.
  bool blocked(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) blocks,
  ) {
    final read = _read;
    if (read == null) {
      final kept = <CalendarEntry<T>>[];
      var hit = false;
      bool keep(CalendarEntry<T> entry) {
        kept.add(entry);
        if (!hit) {
          hit = blocks(entry);
        }
        return false;
      }

      final booked = _booked;
      if (!_byResource) {
        for (final entry in _clearOf) {
          keep(entry);
        }
      } else if (booked != null) {
        if (_resources.isNotEmpty) {
          booked.visitBooked(_resources, start, end, keep);
        }
      } else {
        for (final entry in _clearOf) {
          if (entryBooksAny(entry, _resources)) {
            keep(entry);
          }
        }
      }
      _read = kept;
      return hit;
    }
    final timeline = _timeline ??= _timelineOf(read);
    final from = start.microsecondsSinceEpoch;
    final until = end.microsecondsSinceEpoch;
    final active = _active;
    while (_activateAt < timeline.length &&
        timeline[_activateAt].start < until) {
      final timed = timeline[_activateAt++];
      var low = 0;
      var high = active.length;
      while (low < high) {
        final middle = (low + high) >> 1;
        if (active[middle].index < timed.index) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      active.insert(low, timed);
    }
    // An entry ending at or before [start] shares time with no later slot,
    // whose start is not before this one's.
    var hit = false;
    var kept = 0;
    for (var index = 0; index < active.length; index++) {
      final timed = active[index];
      if (timed.end <= from) {
        continue;
      }
      active[kept++] = timed;
      if (!hit) {
        hit = blocks(timed.entry);
      }
    }
    active.length = kept;
    return hit;
  }

  /// [read]'s entries a slot of the day can share time with, timed ones
  /// other than the excluded entry meeting the day, sorted by start, then
  /// by their index in [read], a total order.
  List<_Timed<T>> _timelineOf(List<CalendarEntry<T>> read) {
    assert(() {
      debugSlotWalkTimelineCount++;
      return true;
    }());
    final excluded = _excludedId;
    final dayStart = _day.microsecondsSinceEpoch;
    final dayEnd = _dayEnd.microsecondsSinceEpoch;
    final timeline = <_Timed<T>>[];
    for (var index = 0; index < read.length; index++) {
      final entry = read[index];
      if (entry.isAllDay || (excluded != null && entry.id == excluded)) {
        continue;
      }
      final start = entry.start.microsecondsSinceEpoch;
      final end = entry.end.microsecondsSinceEpoch;
      if (start >= dayEnd || end <= dayStart) {
        continue;
      }
      timeline.add((index: index, entry: entry, start: start, end: end));
    }
    timeline.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.index.compareTo(b.index);
    });
    return timeline;
  }

  /// The answer that stands in for [rules]' rule at [index]'s
  /// [CalendarBookingRule.answerOf], asked once the booking path has
  /// tested its range's days: where the rule refused at an earlier slot of
  /// the walk and its start limits asked then close a stretch the slot
  /// meets, that first refusal's answer; otherwise the rule's `answerOf`,
  /// and at its first refusal in the walk, the rule's start limits asked
  /// once, told the refused slot's candidate. One function per rule, made
  /// at the walk's first rule stage and held for the walk.
  CalendarBookingAnswer Function(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  )
  answeringOf(int index) {
    final answering = _answering ??=
        List<
          CalendarBookingAnswer Function(
            CalendarBookingAsk<T> ask,
            CalendarBookedEntries<T> booked,
          )
        >.generate(rules.length, _answeringFor, growable: false);
    return answering[index];
  }

  CalendarBookingAnswer Function(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  )
  _answeringFor(int index) {
    final rule = rules[index];
    return (ask, booked) {
      final refusal = _refusals?[index];
      final candidate = ask.candidate;
      if (refusal != null && refusal.meets(candidate.start, candidate.end)) {
        return refusal.answer;
      }
      final answer = rule.answerOf(ask, booked);
      if (refusal == null && answer.refuses) {
        final limits = rule.startLimitsOf(
          CalendarStartAsk<T>(
            day: _day,
            resources: _resources,
            now: _now!,
            reader: ruleReader!,
            entry: _changing,
            excludedId: _excludedId,
            refused: candidate,
          ),
        );
        final closed = limits?.closed;
        (_refusals ??= List<_RuleRefusal?>.filled(
          rules.length,
          null,
        ))[index] = _RuleRefusal(
          answer,
          closed == null || closed.isEmpty
              ? const <({DateTime start, DateTime end})>[]
              : _mergedWithin(closed, _day, _dayEnd),
        );
      }
      return answer;
    };
  }
}

/// [stretches] clipped to [from] to [to], sorted by start and merged where
/// two meet or touch.
List<({DateTime start, DateTime end})> _mergedWithin(
  List<({DateTime start, DateTime end})> stretches,
  DateTime from,
  DateTime to,
) {
  final clipped =
      <({DateTime start, DateTime end})>[
        for (final stretch in stretches)
          if (stretch.start.isBefore(to) && stretch.end.isAfter(from))
            (
              start: stretch.start.isBefore(from) ? from : stretch.start,
              end: stretch.end.isAfter(to) ? to : stretch.end,
            ),
      ]..sort((a, b) {
        return a.start.compareTo(b.start);
      });
  final merged = <({DateTime start, DateTime end})>[];
  for (final stretch in clipped) {
    if (merged.isNotEmpty && !stretch.start.isAfter(merged.last.end)) {
      if (stretch.end.isAfter(merged.last.end)) {
        merged.last = (start: merged.last.start, end: stretch.end);
      }
    } else {
      merged.add(stretch);
    }
  }
  return merged;
}
