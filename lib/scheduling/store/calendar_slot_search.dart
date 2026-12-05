/// The slot search: [CalendarSlotSearch], the search for the first free
/// slots of a length, which a host answers itself or leaves to
/// [CalendarStoreSlotSearch], the default over a reader and the edit
/// rules; with what it is asked, [CalendarSlotQuery], and what it answers,
/// [CalendarSlot].
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import '../policy/availability_rules.dart';
import '../policy/booking.dart';
import '../policy/edit_policy.dart';
import '../policy/edit_rules.dart';
import 'calendar_store.dart';

/// A search for the first free slots of a length: [searchSlots] answers a
/// [CalendarSlotQuery] with the first [CalendarSlotQuery.count] slots it
/// finds, in the order of their starts, two that start together in the
/// order of the query's resources.
///
/// A slot is free where a create of its times booking its resource is
/// admitted, the calendar's hours and policy taking it and no booking rule
/// refusing it, and no entry the create is tested against shares its time:
/// a time the policy lets the create share with an entry
/// (`CalendarEditPolicy.mayOverlap`) is admitted but not free.
/// [CalendarStoreSlotSearch] is the default over a reader; a host's own,
/// such as one asking a server, extends this class in a `final` or `base`
/// class.
abstract base class CalendarSlotSearch {
  /// Const, so a subclass can be const.
  const CalendarSlotSearch();

  /// The first `query.count` free slots of `query.length` booking one of
  /// `query.resources`, or none where the query names none, on the days
  /// the query names, in the order of their starts, ties in the order of
  /// the query's resources; fewer where the days hold fewer.
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query);
}

/// What a slot search is asked: free slots of [length] booking one of
/// [resources], or none, on the civil days from [from] for [days] days,
/// the first [count] of them, starting on the grid of [slotMinutes].
///
/// Compared by every field, [resources] in order, and [from] as an
/// instant where it is a `TZDateTime`.
@immutable
final class CalendarSlotQuery {
  /// The query of [count] slots of [length] booking one of [resources],
  /// held as an unmodifiable copy in order, on the [days] days from
  /// [from], stepping by [slotMinutes] or, where that is null, by the
  /// search's own step.
  ///
  /// Throws an [ArgumentError], in every build, naming `length` for a
  /// [length] that is not a positive whole number of minutes, `resources`
  /// for [resources] that name a resource twice, `days` and `count` for
  /// one under 1, and `slotMinutes` for one that
  /// `CalendarDates.slotMinuteChoices` does not hold.
  CalendarSlotQuery({
    required this.length,
    required Iterable<CalendarResource> resources,
    required this.from,
    required this.days,
    this.count = 1,
    this.slotMinutes,
  }) : resources = List<CalendarResource>.unmodifiable(resources) {
    if (length <= Duration.zero ||
        length.inMicroseconds % Duration.microsecondsPerMinute != 0) {
      throw ArgumentError.value(
        length,
        "length",
        "A slot's length is a positive whole number of minutes",
      );
    }
    if (this.resources.toSet().length != this.resources.length) {
      throw ArgumentError.value(
        this.resources,
        "resources",
        "A query names each resource once",
      );
    }
    if (days < 1) {
      throw ArgumentError.value(days, "days", "A query searches a day or more");
    }
    if (count < 1) {
      throw ArgumentError.value(count, "count", "A query asks a slot or more");
    }
    final step = slotMinutes;
    if (step != null && !CalendarDates.slotMinuteChoices.contains(step)) {
      throw ArgumentError.value(
        step,
        "slotMinutes",
        "is not one of ${CalendarDates.slotMinuteChoices}",
      );
    }
  }

  /// The elapsed time each slot lasts.
  final Duration length;

  /// The resources a slot may book, one each, in the order ties are
  /// broken in; empty for slots booking none.
  final List<CalendarResource> resources;

  /// The first civil day searched, read by its year, month and day on the
  /// searched store's clock.
  final DateTime from;

  /// The days searched, from [from].
  final int days;

  /// The most slots answered.
  final int count;

  /// The minutes the search steps by, as `CalendarEditRules.slotMinutes`
  /// names them, or null for the search's own.
  final int? slotMinutes;

  @override
  bool operator ==(Object other) {
    return other is CalendarSlotQuery &&
        other.length == length &&
        listEquals(other.resources, resources) &&
        sameTime(other.from, from) &&
        other.days == days &&
        other.count == count &&
        other.slotMinutes == slotMinutes;
  }

  @override
  int get hashCode {
    return Object.hash(
      length,
      Object.hashAll(resources),
      from.microsecondsSinceEpoch,
      days,
      count,
      slotMinutes,
    );
  }

  @override
  String toString() {
    return "CalendarSlotQuery($length, $resources, from "
        "${CalendarDates.isoDate(from)} for $days days, count $count"
        "${slotMinutes == null ? "" : ", $slotMinutes-minute steps"})";
  }
}

/// A free slot a search found: from [start] to [end], on the searched
/// store's clock, booking [resource], or none where it is null.
///
/// Compared by both times, each as an instant where either is a
/// `TZDateTime`, and by [resource].
@immutable
final class CalendarSlot {
  /// The slot from [start] to [end] booking [resource].
  const CalendarSlot({required this.start, required this.end, this.resource});

  /// Where the slot starts.
  final DateTime start;

  /// Where the slot ends, an exclusive end.
  final DateTime end;

  /// The resource the slot books, or null for none.
  final CalendarResource? resource;

  @override
  bool operator ==(Object other) {
    return other is CalendarSlot &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        other.resource == resource;
  }

  @override
  int get hashCode {
    return Object.hash(
      start.microsecondsSinceEpoch,
      end.microsecondsSinceEpoch,
      resource,
    );
  }

  @override
  String toString() {
    return "CalendarSlot(${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} to "
        "${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}"
        "${resource == null ? "" : ", $resource"})";
  }
}

/// The slot search over [reader] and [rules]: the slots a create on each
/// searched day takes, as `CalendarEditRules.firstSlot` finds them, read
/// on [reader]'s clock at the time [now] gives.
///
/// It searches the days from the later of the query's first day and
/// today to its last, in order. On each day, each of the query's resources
/// is a lane, or one lane booking none where the query names none; a
/// lane's slots lie within the instants every `CalendarAvailabilityRule`
/// among [rules]' booking rules admits for a create booking it, start no
/// sooner than the notice and on no day past the horizon each
/// `CalendarBookingWindowRule` gives its resource, and start no earlier
/// than the day's earliest create start, the current time on today. The
/// lanes' slots merge by start. A day the policy closes gives none. Within
/// one of a lane's windows, each slot is the first after the lane's
/// previous slot that `CalendarEditRules.firstSlot`'s walk finds no entry
/// sharing, the kind of slot a create on the day looks for first, and the
/// walks test each start once. It steps by [rules]' slot minutes, or by
/// the query's, which must lie on the grid of [rules]' hours.
///
/// It reads what it needs through [reader]: the unread days it searches,
/// and those the booking rules' ranges hold, it reads with
/// `CalendarEntryReader.prefetch` and waits on, failing with the error of
/// a read that fails; the stale ones it reads again and answers over the
/// entries [reader] holds meanwhile. A day it needs whose read failed
/// (`CalendarEntryReader.readFailed`), whether [reader] read it before or
/// not, fails the search at once with that read's error
/// (`CalendarEntryReader.loadErrorOf`, or a [StateError] where it holds
/// none), and sends no read, until `CalendarEntryReader.retry` reads it
/// again. A search changes no mark, so a caller may search from a build or
/// at each notify of [reader].
///
/// Each call holds nothing past its future. [reader] stays undisposed until
/// the future completes: a reader disposed while the search waits on a
/// read leaves the future uncompleted.
final class CalendarStoreSlotSearch<T> extends CalendarSlotSearch {
  /// The search over [reader] and [rules], at the time [now] gives.
  CalendarStoreSlotSearch({
    required this.reader,
    required this.rules,
    this.now,
  });

  /// The reader whose entries, days and reads the search reads.
  final CalendarEntryReader<T> reader;

  /// The rules a create on a searched day is tested under.
  final CalendarEditRules<T> rules;

  /// The time the search asks at, read at each round of reads; null for
  /// the device's clock on [reader]'s zone.
  final ValueGetter<CalendarNow>? now;

  /// The first `query.count` free slots, as this class states. The work
  /// starts in a microtask, so the call reads, notifies and throws nothing
  /// within it. The future fails with the [ArgumentError] of
  /// `CalendarEditRules.updated` where the query's `slotMinutes` does not
  /// lie on the grid of [rules]' hours, with the error of a read the
  /// search needs that fails or has failed, and with a throw of [rules]'
  /// answers.
  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    return Future<List<CalendarSlot>>.microtask(() {
      return _search(query);
    });
  }

  /// The time a round asks at, its clock [zone], the reader's.
  CalendarNow _nowOn(Location? zone) {
    final clock = now;
    if (clock != null) {
      return clock();
    }
    final time = CalendarDates.inZone(DateTime.now(), zone: zone);
    return CalendarNow(time: time, today: time);
  }

  /// The error a search fails with for [day], whose read failed.
  Object _failureOf(DateTime day) {
    return reader.loadErrorOf(day, day) ??
        StateError(
          "The read of ${CalendarDates.isoDate(day)} failed, and the reader "
          "holds no error for it",
        );
  }

  /// The search in rounds: each reads the reader's zone and the time, and
  /// tests the days it searches; reads and waits on the unread ones, reads
  /// the stale ones again, and otherwise runs a pass, which records the
  /// days the rules' ranges hold that are unread or failed; a round after
  /// each wait.
  Future<List<CalendarSlot>> _search(CalendarSlotQuery query) async {
    final step = query.slotMinutes;
    final rules = step == null
        ? this.rules
        : this.rules.updated(
            policy: this.rules.policy,
            hours: this.rules.hours,
            slotMinutes: step,
          );
    final recorder = _SearchReader<T>(reader);
    final firstAsked = CalendarDates.dayNumber(query.from);
    final lastAsked = firstAsked + query.days - 1;
    while (true) {
      final zone = reader.zone;
      final now = _nowOn(zone);
      DateTime dayOf(int number) {
        return CalendarDates.dateOfDayNumber(number, zone: zone);
      }

      final first = math.max(firstAsked, CalendarDates.dayNumber(now.today));
      if (first > lastAsked) {
        return const <CalendarSlot>[];
      }
      int? firstUnread;
      int? lastUnread;
      int? firstToRead;
      int? lastToRead;
      for (var number = first; number <= lastAsked; number++) {
        final day = dayOf(number);
        if (reader.readFailed(day)) {
          throw _failureOf(day);
        }
        final unread = !reader.isRead(day);
        if (unread) {
          firstUnread ??= number;
          lastUnread = number;
        }
        if (unread || reader.isStale(day)) {
          firstToRead ??= number;
          lastToRead = number;
        }
      }
      if (firstToRead != null) {
        final readFirst = dayOf(firstToRead);
        final readLast = dayOf(lastToRead!);
        void ask() {
          reader.prefetch(readFirst, readLast);
        }

        if (firstUnread != null) {
          await _wait(firstUnread, lastUnread!, zone, ask);
          continue;
        }
        ask();
        // A read the source fails within the call marks the days it reads.
        for (var number = first; number <= lastAsked; number++) {
          final day = dayOf(number);
          if (reader.readFailed(day)) {
            throw _failureOf(day);
          }
        }
      }
      recorder.clear();
      final slots = _pass(query, rules, now, zone, first, lastAsked, recorder);
      if (recorder.failed.isNotEmpty) {
        throw _failureOf(dayOf(recorder.failed.reduce(math.min)));
      }
      if (recorder.unread.isNotEmpty) {
        final unreadFirst = recorder.unread.reduce(math.min);
        final unreadLast = recorder.unread.reduce(math.max);
        await _wait(unreadFirst, unreadLast, zone, () {
          reader.prefetch(dayOf(unreadFirst), dayOf(unreadLast));
        });
        continue;
      }
      return slots;
    }
  }

  /// Waits on the days numbered [first] to [last] on [zone]'s clock, whose
  /// read [ask] asks for: completes once the reader's zone is not [zone]
  /// or every day is read, and fails with the error of the first unread
  /// day whose read failed. One listener on the reader, added before [ask]
  /// and removed as the wait ends, checks at once after [ask] and at each
  /// notify; the completer ends the wait once, and its future runs the
  /// next round after the notify that ended it returns.
  Future<void> _wait(int first, int last, Location? zone, void Function() ask) {
    final done = Completer<void>();
    void check() {
      if (done.isCompleted) {
        return;
      }
      if (reader.zone != zone) {
        reader.removeListener(check);
        done.complete();
        return;
      }
      var waiting = false;
      for (var number = first; number <= last; number++) {
        final day = CalendarDates.dateOfDayNumber(number, zone: zone);
        if (reader.isRead(day)) {
          continue;
        }
        if (reader.readFailed(day)) {
          reader.removeListener(check);
          done.completeError(_failureOf(day));
          return;
        }
        waiting = true;
      }
      if (!waiting) {
        reader.removeListener(check);
        done.complete();
      }
    }

    reader.addListener(check);
    try {
      ask();
      check();
    } on Object {
      if (!done.isCompleted) {
        reader.removeListener(check);
      }
      rethrow;
    }
    return done.future;
  }

  /// One pass over the days numbered [first] to [last] on [zone]'s clock
  /// at [now]: each day's lanes' slots, merged by start, up to the query's
  /// count, asking the rules through [booked].
  List<CalendarSlot> _pass(
    CalendarSlotQuery query,
    CalendarEditRules<T> rules,
    CalendarNow now,
    Location? zone,
    int first,
    int last,
    _SearchReader<T> booked,
  ) {
    final availabilityRules = <CalendarAvailabilityRule<T>>[];
    final windowRules = <CalendarBookingWindowRule<T>>[];
    for (final rule in rules.bookingRules) {
      if (rule is CalendarAvailabilityRule<T>) {
        availabilityRules.add(rule);
      } else if (rule is CalendarBookingWindowRule<T>) {
        windowRules.add(rule);
      }
    }
    final lanes = <_Lane>[
      if (query.resources.isEmpty)
        _Lane(null, null, null)
      else
        for (final resource in query.resources)
          _laneOf(resource, windowRules, now),
    ];
    final length = query.length;
    final minutes = length.inMinutes;
    final slots = <CalendarSlot>[];
    for (
      var number = first;
      number <= last && slots.length < query.count;
      number++
    ) {
      final day = CalendarDates.dateOfDayNumber(number, zone: zone);
      final create = earliestCreateStartOn(rules, day, now);
      // A day the policy closes holds no slot, whatever the lanes' other
      // starts.
      if (create.closesDay) {
        continue;
      }
      final createFrom = create.earliest!;
      final dayEnd = CalendarDates.addDays(day, 1);
      final clearOf = rules.refusesOverlapsByResource
          ? const <Never>[]
          : <CalendarEntry<T>>[
              for (final shown in reader.entriesOn(day)) shown.entry,
            ];

      ({DateTime start, DateTime end})? nextOf(_Lane lane) {
        final windows = lane.windows;
        while (lane.window < windows.length) {
          final window = windows[lane.window];
          var from = createFrom;
          for (final start in <DateTime?>[
            window.start,
            lane.noticeFloor,
            lane.cursor,
          ]) {
            if (start != null && start.isAfter(from)) {
              from = start;
            }
          }
          var lastStart = window.end.subtract(length);
          final horizon = lane.lastHorizonStart;
          if (horizon != null && horizon.isBefore(lastStart)) {
            lastStart = horizon;
          }
          final start = CalendarEarliestStart(day, from);
          if (start.closesDay) {
            lane.window = windows.length;
            return null;
          }
          if (!from.isAfter(lastStart)) {
            final slot = firstSlotStartingBy<T>(
              rules,
              start,
              lastStart: lastStart,
              clearOf: clearOf,
              elapsedMinutes: minutes,
              throughSecondPass: true,
              resources: lane.booking,
              booked: booked,
              now: now,
            );
            if (slot != null) {
              return slot;
            }
          }
          lane.window++;
        }
        return null;
      }

      for (final lane in lanes) {
        lane.windows = _windowsOf(
          lane.resource,
          availabilityRules,
          day,
          dayEnd,
        );
        lane.window = 0;
        lane.cursor = null;
        lane.head = nextOf(lane);
      }
      while (slots.length < query.count) {
        _Lane? earliest;
        for (final lane in lanes) {
          final head = lane.head;
          if (head != null &&
              (earliest == null || head.start.isBefore(earliest.head!.start))) {
            earliest = lane;
          }
        }
        if (earliest == null) {
          break;
        }
        final head = earliest.head!;
        slots.add(
          CalendarSlot(
            start: head.start,
            end: head.end,
            resource: earliest.resource,
          ),
        );
        earliest.cursor = head.start.add(const Duration(microseconds: 1));
        earliest.head = nextOf(earliest);
      }
    }
    return slots;
  }

  /// The lane of [resource] at [now]: its notice's floor, the latest that
  /// [windowRules] give it, and the last start its horizon admits, the
  /// earliest they give it.
  _Lane _laneOf(
    CalendarResource resource,
    List<CalendarBookingWindowRule<T>> windowRules,
    CalendarNow now,
  ) {
    DateTime? noticeFloor;
    DateTime? lastHorizonStart;
    for (final rule in windowRules) {
      final window = rule.resources[resource];
      if (window == null) {
        continue;
      }
      final floor = now.time.add(window.notice);
      if (noticeFloor == null || floor.isAfter(noticeFloor)) {
        noticeFloor = floor;
      }
      final horizon = window.horizonDays;
      if (horizon != null) {
        final lastStart = CalendarDates.addDays(
          now.today,
          horizon + 1,
        ).subtract(const Duration(microseconds: 1));
        if (lastHorizonStart == null || lastStart.isBefore(lastHorizonStart)) {
          lastHorizonStart = lastStart;
        }
      }
    }
    return _Lane(resource, noticeFloor, lastHorizonStart);
  }
}

/// The instant ranges of [day], to [dayEnd], that every rule of
/// [availabilityRules] admits for a create booking [resource], or none
/// where it is null: its calendar's availability and [resource]'s,
/// intersected; the whole day where none applies.
List<({DateTime start, DateTime end})> _windowsOf<T>(
  CalendarResource? resource,
  List<CalendarAvailabilityRule<T>> availabilityRules,
  DateTime day,
  DateTime dayEnd,
) {
  var windows = <({DateTime start, DateTime end})>[(start: day, end: dayEnd)];
  for (final rule in availabilityRules) {
    final calendar = rule.calendar;
    if (calendar != null) {
      windows = _intersected(windows, calendar.rangesOn(day));
    }
    final own = resource == null ? null : rule.resources[resource];
    if (own != null) {
      windows = _intersected(windows, own.rangesOn(day));
    }
  }
  return windows;
}

/// The instants both [a] and [b] hold, each a list of ranges in order and
/// disjoint, as such a list.
List<({DateTime start, DateTime end})> _intersected(
  List<({DateTime start, DateTime end})> a,
  List<({DateTime start, DateTime end})> b,
) {
  final both = <({DateTime start, DateTime end})>[];
  var inA = 0;
  var inB = 0;
  while (inA < a.length && inB < b.length) {
    final one = a[inA];
    final other = b[inB];
    final start = one.start.isAfter(other.start) ? one.start : other.start;
    final end = one.end.isBefore(other.end) ? one.end : other.end;
    if (start.isBefore(end)) {
      both.add((start: start, end: end));
    }
    if (one.end.isBefore(other.end)) {
      inA++;
    } else {
      inB++;
    }
  }
  return both;
}

/// One lane of a pass: the slots booking [resource], or none, with the
/// starts its booking windows admit, and on the day searched its
/// [windows], the one it searches, its [cursor] past the last slot it
/// gave and its next slot, [head].
final class _Lane {
  _Lane(this.resource, this.noticeFloor, this.lastHorizonStart)
    : booking = resource == null
          ? null
          : Set<CalendarResource>.unmodifiable(<CalendarResource>{resource});

  final CalendarResource? resource;

  /// The resources a slot of the lane books.
  final Set<CalendarResource>? booking;

  /// The earliest start the booking windows' notices admit, or null.
  final DateTime? noticeFloor;

  /// The last start the booking windows' horizons admit, or null.
  final DateTime? lastHorizonStart;

  List<({DateTime start, DateTime end})> windows =
      const <({DateTime start, DateTime end})>[];

  int window = 0;

  DateTime? cursor;

  ({DateTime start, DateTime end})? head;
}

/// The booking reader a pass asks the rules through: it forwards
/// [visitBooked] to the reader, and answers [isRead] as the reader does,
/// recording each day it is asked of that the reader has not read, in
/// [unread], and each whose read failed, in [failed], by day number.
final class _SearchReader<T> extends CalendarBookingReader<T> {
  _SearchReader(this._reader);

  final CalendarEntryReader<T> _reader;

  final Set<int> unread = <int>{};

  final Set<int> failed = <int>{};

  void clear() {
    unread.clear();
    failed.clear();
  }

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    return _reader.visitBooked(resources, start, end, visit);
  }

  @override
  bool isRead(DateTime day) {
    final read = _reader.isRead(day);
    if (!read) {
      unread.add(CalendarDates.dayNumber(day));
    }
    if (_reader.readFailed(day)) {
      failed.add(CalendarDates.dayNumber(day));
    }
    return read;
  }
}
