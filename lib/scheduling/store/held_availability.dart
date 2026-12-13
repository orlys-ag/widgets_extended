/// The availability a caching store's reads answered, held over instants
/// ([HeldAvailability]), and the debug count of what its visits look at
/// ([debugHeldAvailabilityLookupCount]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_data_source.dart';

/// The held stretches and the marks [HeldAvailability.visit] has looked
/// at, in a debug build: each held stretch its search or its walk reads,
/// and each day whose mark it looks up. Tests read differences.
int debugHeldAvailabilityLookupCount = 0;

/// Adds one to [debugHeldAvailabilityLookupCount] in a debug build.
void _noteLookup() {
  assert(() {
    debugHeldAvailabilityLookupCount++;
    return true;
  }());
}

/// An answer held over the instants from [from] to [to], in microseconds
/// since the epoch, an exclusive end.
typedef _Held = ({int from, int to, CalendarSourceAvailability availability});

/// The availability a caching store's reads answered, each answer held over
/// the instants of a run of days a read filled ([hold]), as stretches sorted
/// by start and disjoint, neighbours holding an `identical` answer joined;
/// and the visit of what it holds over a range of instants, the days the
/// store marks failed visited as unknown ([visit]).
///
/// Only [hold] writes it, and nothing clears it, so while every hold names
/// one clock every bound is a day start on that clock, and every instant of
/// a day held lies in one stretch.
final class HeldAvailability {
  final List<_Held> _held = <_Held>[];

  /// Holds [availability] over the instants from the day start of [first]
  /// to the day start after [last] on [zone]'s clock, the device's where
  /// null, replacing what is held there: a stretch it meets is trimmed, or
  /// split where it reaches past both ends, and one it covers removed; then
  /// neighbours holding an `identical` answer are joined. Returns whether
  /// what is held changed: an instant there held nothing, or a replaced
  /// answer differs from [availability] ([_differs]), compared up to the
  /// first that does.
  bool hold(
    int first,
    int last,
    CalendarSourceAvailability availability, {
    required Location? zone,
  }) {
    final from =
        dayStartMillis(first, zone) * Duration.microsecondsPerMillisecond;
    final to =
        dayStartMillis(last + 1, zone) * Duration.microsecondsPerMillisecond;
    if (to <= from) {
      return false;
    }
    // The first stretch ending after [from], and the first starting at [to]
    // or later: those between them meet the new one.
    var start = _firstEndingAfter(from);
    var end = start;
    while (end < _held.length && _held[end].from < to) {
      end++;
    }
    var changed = false;
    var covered = from;
    for (var index = start; index < end; index++) {
      final stretch = _held[index];
      if (stretch.from > covered) {
        changed = true;
      }
      covered = stretch.to;
      if (!changed && _differs(stretch.availability, availability)) {
        changed = true;
      }
    }
    if (covered < to) {
      changed = true;
    }
    final replacing = <_Held>[];
    if (start < end) {
      final head = _held[start];
      if (head.from < from) {
        replacing.add((
          from: head.from,
          to: from,
          availability: head.availability,
        ));
      }
    }
    replacing.add((from: from, to: to, availability: availability));
    if (start < end) {
      final tail = _held[end - 1];
      if (tail.to > to) {
        replacing.add((from: to, to: tail.to, availability: tail.availability));
      }
    }
    _held.replaceRange(start, end, replacing);
    // Join the new stretches with their neighbours where they hold an
    // `identical` answer.
    end = start + replacing.length;
    if (start > 0) {
      start--;
    }
    if (end < _held.length) {
      end++;
    }
    for (var index = end - 1; index > start; index--) {
      final before = _held[index - 1];
      final after = _held[index];
      if (before.to == after.from &&
          identical(before.availability, after.availability)) {
        _held[index - 1] = (
          from: before.from,
          to: after.to,
          availability: before.availability,
        );
        _held.removeAt(index);
      }
    }
    return changed;
  }

  /// Visits what is held over the instants from [start] to [end], each
  /// stretch with the answer held there, and a null availability over the
  /// instants of each run of consecutive days [marked] answers true for
  /// that the range meets, from the run's first day start to the day start
  /// after its last on [zone]'s clock, the device's where null, in place of
  /// what is held there; [marked] is null where no day is marked. Visits
  /// nothing over instants that hold nothing and lie on no marked day, and
  /// stops at the first [visitor] call that answers true, answering true;
  /// otherwise answers false.
  ///
  /// It finds the first stretch by a binary search and walks on from it,
  /// one [visitor] call per stretch the range meets, and, where [marked] is
  /// not null, asks it of each day the range covers. A range within one
  /// stretch and no marked day passes [start] and [end] themselves to
  /// [visitor], building no time and no list. Each stretch it reads and
  /// each day it asks [marked] of counts once in
  /// [debugHeldAvailabilityLookupCount], in a debug build.
  bool visit(
    DateTime start,
    DateTime end,
    bool Function(
      CalendarSourceAvailability? availability,
      DateTime from,
      DateTime to,
    )
    visitor, {
    required Location? zone,
    bool Function(int day)? marked,
  }) {
    final from = start.microsecondsSinceEpoch;
    final to = end.microsecondsSinceEpoch;
    if (to <= from) {
      return false;
    }
    final unknown = marked == null
        ? const <({int from, int to})>[]
        : _unknownStretches(start, end, from, to, zone, marked);
    DateTime timeAt(int instant) {
      if (instant == from) {
        return start;
      }
      if (instant == to) {
        return end;
      }
      return zone == null
          ? DateTime.fromMicrosecondsSinceEpoch(instant)
          : TZDateTime.fromMicrosecondsSinceEpoch(zone, instant);
    }

    // The next unknown stretch to visit, and the end of the last one
    // visited, which no held stretch is visited before.
    var next = 0;
    var visitedTo = from;
    var index = _firstEndingAfter(from, noting: true);
    while (index < _held.length) {
      _noteLookup();
      final stretch = _held[index];
      if (stretch.from >= to) {
        break;
      }
      index++;
      var at = math.max(math.max(stretch.from, from), visitedTo);
      final until = math.min(stretch.to, to);
      while (at < until) {
        if (next < unknown.length && unknown[next].from <= at) {
          final gap = unknown[next];
          next++;
          if (visitor(null, timeAt(gap.from), timeAt(gap.to))) {
            return true;
          }
          visitedTo = gap.to;
          at = math.max(at, gap.to);
        } else if (next < unknown.length && unknown[next].from < until) {
          final gapFrom = unknown[next].from;
          if (visitor(stretch.availability, timeAt(at), timeAt(gapFrom))) {
            return true;
          }
          at = gapFrom;
        } else {
          if (visitor(stretch.availability, timeAt(at), timeAt(until))) {
            return true;
          }
          at = until;
        }
      }
    }
    for (; next < unknown.length; next++) {
      final gap = unknown[next];
      if (visitor(null, timeAt(gap.from), timeAt(gap.to))) {
        return true;
      }
    }
    return false;
  }

  /// The index of the first stretch ending after [instant], in
  /// microseconds since the epoch, or the count of stretches where none
  /// does, by a binary search that halves its bounds until they meet.
  /// Where [noting], for [visit], each stretch it reads is noted
  /// ([debugHeldAvailabilityLookupCount]).
  int _firstEndingAfter(int instant, {bool noting = false}) {
    var low = 0;
    var high = _held.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (noting) {
        _noteLookup();
      }
      if (_held[middle].to > instant) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }

  /// The instants, in microseconds since the epoch and within [from] to
  /// [to], the instants of [start] and [end], of each run of consecutive
  /// days [marked] answers true for, from [start]'s day to the last day the
  /// range covers, each from the run's first day start to the day start
  /// after its last on [zone]'s clock, in order. Each day [marked] is asked
  /// of is noted ([debugHeldAvailabilityLookupCount]).
  static List<({int from, int to})> _unknownStretches(
    DateTime start,
    DateTime end,
    int from,
    int to,
    Location? zone,
    bool Function(int day) marked,
  ) {
    final stretches = <({int from, int to})>[];
    void add(int first, int last) {
      final runFrom =
          dayStartMillis(first, zone) * Duration.microsecondsPerMillisecond;
      final runTo =
          dayStartMillis(last + 1, zone) * Duration.microsecondsPerMillisecond;
      final clippedFrom = math.max(runFrom, from);
      final clippedTo = math.min(runTo, to);
      if (clippedFrom < clippedTo) {
        stretches.add((from: clippedFrom, to: clippedTo));
      }
    }

    final last = CalendarDates.lastDayNumberOf(start, end);
    int? runFirst;
    for (var day = CalendarDates.dayNumber(start); day <= last; day++) {
      _noteLookup();
      if (marked(day)) {
        runFirst ??= day;
      } else if (runFirst != null) {
        add(runFirst, day - 1);
        runFirst = null;
      }
    }
    if (runFirst != null) {
      add(runFirst, last);
    }
    return stretches;
  }

  /// Whether [answer] differs from [held], the answer held where a read's
  /// answer replaces it: false where they are `identical`, and otherwise
  /// as `!=` answers. They are compared only to tell whether a hold changes
  /// what is held, so where comparing them throws, as a host's
  /// [CalendarDatedHours]'s `==` can, the throw is reported through
  /// [FlutterError.reportError] and [answer] counts as a change.
  static bool _differs(
    CalendarSourceAvailability held,
    CalendarSourceAvailability answer,
  ) {
    if (identical(held, answer)) {
      return false;
    }
    try {
      return held != answer;
    } on Object catch (exception, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: exception,
          stack: stack,
          library: "widgets_extended calendar",
          context: ErrorDescription("while comparing calendar availability"),
        ),
      );
      return true;
    }
  }
}
