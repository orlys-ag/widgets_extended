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

/// What a rule answered at its first refusal in a walk whose range held the
/// walk's day: that refusal's answer, and the stretches its start limits
/// closed then, merged, with a pointer past those that end at or before
/// the last slot asked.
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

/// The walk of a day for a create, or a change of a stored entry, booking a
/// set of resources: what a search of the day's grid starts keeps across
/// its starts, and, for the slot search, across its calls on the day.
///
/// It asks its rules for their start limits once, as it is made, where it
/// is told the time and has rules, and each rule again at the first
/// refusal its `answerOf` answers in the walk whose range holds the
/// walk's day ([answeringOf]). Its entry test ([blocked]) keeps one read
/// of the day's bookings, made at the first slot of the day alone it
/// tests, and tests a slot reaching another day as that slot's own read
/// does. It asks its booked reader's `isRead` of each day a slot meets
/// once ([unreadAt]). The starts it is asked of come in the order of their
/// instants, a debug build asserting it.
final class SlotWalk<T> {
  /// The walk of [day], a day start on its clock, testing the entries of
  /// [clearOf], or under [byResource] those [booked] shows booked on
  /// [resources], or with no [booked] those of [clearOf] booked on one of
  /// them; leaving out [excludedId]'s; and asking [rules], told [now],
  /// for a create, or a change of [changing] where it is given. It asks
  /// the rules' limits where [now] is given and [rules] is not empty.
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
       _dayNumber = CalendarDates.dayNumber(day),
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

  final int _dayNumber;

  /// The next day's start, the end of [_day]'s own instants.
  final DateTime _dayEnd;

  final Set<CalendarResource> _resources;

  final Iterable<CalendarEntry<T>> _clearOf;

  final CalendarBookingReader<T>? _booked;

  final CalendarNow? _now;

  final bool _byResource;

  final CalendarEntry<T>? _changing;

  final String? _excludedId;

  /// Whether a slot meeting a day [_booked] has not read is not free: where
  /// the overlap rule names a range for the walk's resources, the slot's
  /// own times, as the booking path refuses a range over an unread day.
  final bool _guarded;

  /// The reader the rules read through: the booked reader, or with none a
  /// [CalendarBookingReader.of] of the walk's `clearOf` holding its day
  /// alone; null where the rules are not asked, with no time or no rules.
  final CalendarBookingReader<T>? ruleReader;

  /// The rules the walk asks, the edit rules' other booking rules, the list
  /// it was made with.
  final List<CalendarBookingRule<T>> rules;

  DateTime? _notBefore;

  DateTime? _notAfter;

  /// The joined `closed` of the limits asked as the walk was made, clipped
  /// to the day's own instants, sorted and merged where two meet or touch.
  List<({DateTime start, DateTime end})> _closed =
      const <({DateTime start, DateTime end})>[];

  /// The first of [_closed] that does not end at or before the last slot
  /// asked.
  int _closedAt = 0;

  List<({DateTime start, DateTime end})>? _open;

  /// Whether [_booked] has read the walk's day and the next, each asked
  /// once, at the first slot meeting it.
  bool? _dayRead;

  bool? _nextDayRead;

  /// The slot whose last day [_lastDayOf] answered last, and that day.
  DateTime? _lastStart;

  DateTime? _lastEnd;

  int _lastDay = 0;

  /// Every entry of the walk's one read, in the order it gave them.
  List<CalendarEntry<T>>? _read;

  /// The read's entries the entry test can meet, sorted by start, then by
  /// source index; built at the second slot of the day alone tested.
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

  /// The latest floor the rules' limits put on the day's starts; null
  /// where none gives one.
  DateTime? get notBefore {
    return _notBefore;
  }

  /// The earliest bound the rules' limits put on the day's starts; null
  /// where none gives one.
  DateTime? get notAfter {
    return _notAfter;
  }

  /// The day's own instants, from its start to the next day's, less the
  /// joined `closed` of the rules' limits, in order and disjoint; null
  /// where they close none of it.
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

  /// Whether an instant from [notBefore] to the earlier of [notAfter] and
  /// [lastStart], each where given, lies in [open], the day's own instants
  /// where it is null, or, where the day's clock reads a stretch twice
  /// whose later pass starts at or after the next day's start, in that
  /// pass ([CalendarDates.clockGoesBackOn], [CalendarDates.repeatedStretchOf]),
  /// where every start of the walk past the next day's start lies; it asks
  /// the clock only where those bounds reach the next day's start and no
  /// instant of [open] lies within them. Where none does, the limits name
  /// every start the walk could take.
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
    if (last != null && last.isBefore(_dayEnd)) {
      return false;
    }
    final back = CalendarDates.clockGoesBackOn(_day);
    if (back == null || back.isBefore(_dayEnd)) {
      return false;
    }
    final passEnd = back.add(CalendarDates.repeatedStretchOf(_day));
    final from = floor != null && floor.isAfter(back) ? floor : back;
    return from.isBefore(passEnd) && (last == null || !from.isAfter(last));
  }

  /// Whether the limits asked as the walk was made admit the slot from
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

  /// The [CalendarDates.lastDayNumberOf] of the slot from [start] to [end],
  /// computed once for the slot both [unreadAt] and [blocked] test.
  int _lastDayOf(DateTime start, DateTime end) {
    if (!identical(start, _lastStart) || !identical(end, _lastEnd)) {
      _lastStart = start;
      _lastEnd = end;
      _lastDay = CalendarDates.lastDayNumberOf(start, end);
    }
    return _lastDay;
  }

  /// Whether the slot from [start] to [end] meets a civil day the booked
  /// reader has not read, from its start's day to its last
  /// ([CalendarDates.lastDayNumberOf]), none where the last precedes the
  /// first, where the overlap rule names a range for the walk's resources:
  /// the walk asks the reader's `isRead` of each day once, at the first
  /// slot meeting it, the walk's day and the next. False where it reads no
  /// booked reader or the overlap rule names no range.
  bool unreadAt(DateTime start, DateTime end) {
    if (!_guarded) {
      return false;
    }
    final first = CalendarDates.dayNumber(start);
    final last = _lastDayOf(start, end);
    for (var number = first; number <= last; number++) {
      if (!_isRead(number)) {
        return true;
      }
    }
    return false;
  }

  bool _isRead(int number) {
    final booked = _booked!;
    if (number == _dayNumber) {
      return _dayRead ??= booked.isRead(_day);
    }
    if (number == _dayNumber + 1) {
      return _nextDayRead ??= booked.isRead(_dayEnd);
    }
    return booked.isRead(
      CalendarDates.dateOfDayNumber(number, zone: zoneOf(_day)),
    );
  }

  /// Whether an entry the slot from [start] to [end] is tested against
  /// blocks it, as [blocks] answers, handed the entries in the order the
  /// slot's read gives them up to the first it answers true for.
  ///
  /// The entries are those of [clearOf]; under the per-resource answer
  /// those the booked reader shows booked on the walk's resources over the
  /// slot (`CalendarBookingReader.visitBooked`), none for no resource, or
  /// with no booked reader those of `clearOf` booked on one of them. At the
  /// first slot whose days are the walk's day alone it tests, it reads them
  /// and keeps each; at a later such slot it hands [blocks] the kept
  /// entries that can share its time, in the order the read gave them,
  /// from a timeline of the read sorted by start, built once. A slot
  /// reaching another day is tested through its own read, keeping nothing.
  bool blocked(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) blocks,
  ) {
    if (CalendarDates.dayNumber(start) != _dayNumber ||
        _lastDayOf(start, end) != _dayNumber) {
      return _visitSlot(start, end, blocks);
    }
    final read = _read;
    if (read == null) {
      final kept = <CalendarEntry<T>>[];
      var hit = false;
      _visitSlot(start, end, (entry) {
        kept.add(entry);
        if (!hit) {
          hit = blocks(entry);
        }
        return false;
      });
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

  /// Hands [visit] the entries the slot from [start] to [end] is tested
  /// against, in the order its read gives them, up to the first it answers
  /// true for, and answers whether one did.
  bool _visitSlot(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    if (!_byResource) {
      return _clearOf.any(visit);
    }
    final booked = _booked;
    if (booked != null) {
      return _resources.isNotEmpty &&
          booked.visitBooked(_resources, start, end, visit);
    }
    return _clearOf.any((entry) {
      return entryBooksAny(entry, _resources) && visit(entry);
    });
  }

  /// [read]'s entries a slot can share time with, the timed ones other than
  /// the excluded entry, whatever their days, sorted by start, then by
  /// their index in [read], a total order.
  List<_Timed<T>> _timelineOf(List<CalendarEntry<T>> read) {
    assert(() {
      debugSlotWalkTimelineCount++;
      return true;
    }());
    final excluded = _excludedId;
    final timeline = <_Timed<T>>[];
    for (var index = 0; index < read.length; index++) {
      final entry = read[index];
      if (entry.isAllDay || (excluded != null && entry.id == excluded)) {
        continue;
      }
      timeline.add((
        index: index,
        entry: entry,
        start: entry.start.microsecondsSinceEpoch,
        end: entry.end.microsecondsSinceEpoch,
      ));
    }
    timeline.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.index.compareTo(b.index);
    });
    return timeline;
  }

  /// The answer that stands in for the `answerOf` of [rules]' rule at
  /// [index], asked once the booking path has tested its range's days:
  /// where the rule refused at an earlier slot of the walk whose range held
  /// the walk's day, its start limits asked then close a stretch the slot
  /// meets, and the range of this ask holds the walk's day, that first
  /// refusal's answer; otherwise the rule's `answerOf`, and at its first
  /// refusal in the walk whose range holds the walk's day, the rule's start
  /// limits asked once, told the refused slot's candidate. One function per
  /// rule, made at the walk's first rule stage and held for the walk.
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
      final range = booked.range;
      final holdsDay =
          CalendarDates.dayNumber(range.start) <= _dayNumber &&
          CalendarDates.lastDayNumberOf(range.start, range.end) >= _dayNumber;
      final refusal = _refusals?[index];
      final candidate = ask.candidate;
      if (refusal != null &&
          holdsDay &&
          refusal.meets(candidate.start, candidate.end)) {
        return refusal.answer;
      }
      final answer = rule.answerOf(ask, booked);
      if (refusal == null && holdsDay && answer.refuses) {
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
/// two meet or touch, so a slot meets one of the result exactly where it
/// meets one of [stretches] within [from] to [to].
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
