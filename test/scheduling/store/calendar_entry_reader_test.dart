/// The read model's own answers: the load state of a range of days walked
/// from what a reader answers of each day, no load error, the stale days
/// it reports to its listeners, every day it is asked about stale, the
/// stale days' range check, and the entries booked on resources read from
/// the entries it shows.
library;

import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

import '../policy/booking_doubles.dart';

/// A reader that answers [isRead] and [readFailed] from the day numbers
/// [read] and [failed], and nothing of entries: it shows none, asks for
/// nothing and notifies no listener, so its [statusOf], [loadErrorOf],
/// stale-days listeners and [isStale] are the reader's own.
final class SetReader extends CalendarEntryReader<String> {
  SetReader({this.read = const <int>{}, this.failed = const <int>{}});

  final Set<int> read;

  final Set<int> failed;

  /// Reports [days] to the stale-days listeners.
  void report(CalendarStaleDays days) {
    notifyStaleDays(days);
  }

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Location? get zone {
    return null;
  }

  @override
  List<CalendarShownEntry<String>> entriesOn(DateTime day) {
    return <CalendarShownEntry<String>>[];
  }

  @override
  List<CalendarShownEntry<String>> entriesBetween(
    DateTime first,
    DateTime last,
  ) {
    return <CalendarShownEntry<String>>[];
  }

  @override
  bool dayHasShownEntries(DateTime day) {
    return false;
  }

  @override
  bool isPending(String id) {
    return false;
  }

  @override
  CalendarEntry<String>? storedEntry(String id) {
    return null;
  }

  @override
  bool isRead(DateTime day) {
    return read.contains(CalendarDates.dayNumber(day));
  }

  @override
  bool readFailed(DateTime day) {
    return failed.contains(CalendarDates.dayNumber(day));
  }

  @override
  void prefetch(DateTime first, DateTime last) {}

  @override
  void retry([DateTime? first, DateTime? last]) {}
}

/// A reader that shows [entries], answering [entriesBetween] from them and
/// recording each range it is asked for in [asked], and overrides nothing
/// that has a body, so its [visitBooked] is the reader's own.
final class ListReader extends CalendarEntryReader<String> {
  ListReader(this.entries);

  final List<CalendarEntry<String>> entries;

  final List<(int, int)> asked = <(int, int)>[];

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Location? get zone {
    return null;
  }

  @override
  List<CalendarShownEntry<String>> entriesOn(DateTime day) {
    return entriesBetween(day, day);
  }

  @override
  List<CalendarShownEntry<String>> entriesBetween(
    DateTime first,
    DateTime last,
  ) {
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    asked.add((from, to));
    return <CalendarShownEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= to &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
          CalendarShownEntry<String>(entry, pending: false),
    ];
  }

  @override
  bool dayHasShownEntries(DateTime day) {
    return entriesOn(day).isNotEmpty;
  }

  @override
  bool isPending(String id) {
    return false;
  }

  @override
  CalendarEntry<String>? storedEntry(String id) {
    return null;
  }

  @override
  bool isRead(DateTime day) {
    return true;
  }

  @override
  bool readFailed(DateTime day) {
    return false;
  }

  @override
  void prefetch(DateTime first, DateTime last) {}

  @override
  void retry([DateTime? first, DateTime? last]) {}
}

/// April [day] 2026.
DateTime april(int day) {
  return DateTime(2026, 4, day);
}

/// The day number of April [day] 2026.
int aprilDay(int day) {
  return CalendarDates.dayNumber(april(day));
}

void main() {
  test("RR1 a reader's load state of a range is failed where a day of it "
      "failed, loading where one is unread, and ready otherwise, also for "
      "a range of no day", () {
    final every = <int>{aprilDay(20), aprilDay(21), aprilDay(22)};
    expect(
      SetReader(read: every).statusOf(april(20), april(22)),
      CalendarLoadStatus.ready,
    );
    expect(
      SetReader(
        read: <int>{aprilDay(20), aprilDay(22)},
      ).statusOf(april(20), april(22)),
      CalendarLoadStatus.loading,
    );
    // April 22 is unread, and April 21 failed.
    expect(
      SetReader(
        read: <int>{aprilDay(20)},
        failed: <int>{aprilDay(21)},
      ).statusOf(april(20), april(22)),
      CalendarLoadStatus.failed,
    );
    expect(
      SetReader().statusOf(april(22), april(20)),
      CalendarLoadStatus.ready,
    );
  });

  test("RR2 a reader holds no load error by default", () {
    final reader = SetReader(failed: <int>{aprilDay(21)});
    // Setup sanity: the range is failed.
    expect(reader.statusOf(april(20), april(22)), CalendarLoadStatus.failed);
    expect(reader.loadErrorOf(april(20), april(22)), isNull);
  });

  test("RR3 a reader reports stale days to each listener once per "
      "registration, in order, past one that throws, to none removed before "
      "its turn, and takes every day it is asked about to be stale", () {
    final reader = SetReader();
    final calls = <(String, CalendarStaleDays)>[];
    ValueChanged<CalendarStaleDays> recording(String name) {
      return (days) {
        calls.add((name, days));
      };
    }

    final a = recording("a");
    final b = recording("b");
    reader.addStaleDaysListener(a);
    reader.addStaleDaysListener(b);
    reader.addStaleDaysListener(a);
    final days = CalendarStaleDays(april(20), april(22));
    reader.report(days);
    expect(
      <String>[for (final (name, _) in calls) name],
      <String>["a", "b", "a"],
    );
    for (final (_, given) in calls) {
      expect(given, same(days));
    }

    calls.clear();
    reader.removeStaleDaysListener(b);
    reader.removeStaleDaysListener(a);
    reader.report(days);
    expect(<String>[for (final (name, _) in calls) name], <String>["a"]);

    calls.clear();
    reader.removeStaleDaysListener(a);
    final errors = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      reader.addStaleDaysListener((days) {
        throw StateError("The listener failed.");
      });
      reader.addStaleDaysListener(recording("after the throw"));
      reader.report(days);
    } finally {
      FlutterError.onError = onError;
    }
    expect(errors, hasLength(1));
    expect(errors.single.exception, isStateError);
    expect(
      <String>[for (final (name, _) in calls) name],
      <String>["after the throw"],
    );

    final second = SetReader();
    calls.clear();
    final removed = recording("removed");
    second.addStaleDaysListener((days) {
      calls.add(("remover", days));
      second.removeStaleDaysListener(removed);
    });
    second.addStaleDaysListener(removed);
    second.report(days);
    expect(<String>[for (final (name, _) in calls) name], <String>["remover"]);

    expect(reader.isStale(april(21)), isTrue);
  });

  test("RR5 a reader that overrides nothing answers visitBooked from "
      "entriesBetween of the days the range covers, each entry booked on one "
      "of the resources once, examining every entry of those days", () {
    CalendarEntry<String> on(
      String id,
      int day,
      int startHour,
      int endHour,
      Set<CalendarResource> resources,
    ) {
      return CalendarEntry<String>(
        id: id,
        start: DateTime(2026, 4, day, startHour),
        end: DateTime(2026, 4, day, endHour),
        title: id,
        color: const Color(0xFF3060C0),
        payload: id,
        resources: resources,
      );
    }

    final reader = ListReader(<CalendarEntry<String>>[
      on("a-21", 21, 9, 10, <CalendarResource>{stylistA}),
      on("ab-22", 22, 9, 10, <CalendarResource>{stylistA, stylistB}),
      on("b-22", 22, 11, 12, <CalendarResource>{stylistB}),
      on("room-22", 22, 13, 14, <CalendarResource>{const Room("a")}),
      on("a-24", 24, 9, 10, <CalendarResource>{stylistA}),
    ]);
    final visited = <String>[];
    final before = debugBookedEntryVisitCount;
    // From 21 April 10:00 to 23 April 00:00, an end at a day start: the
    // range covers the 21st and the 22nd.
    final found = reader.visitBooked(
      <CalendarResource>{stylistA, stylistB},
      DateTime(2026, 4, 21, 10),
      DateTime(2026, 4, 23),
      (entry) {
        visited.add(entry.id!);
        return false;
      },
    );
    expect(found, isFalse);
    expect(reader.asked, <(int, int)>[(aprilDay(21), aprilDay(22))]);
    expect(visited..sort(), <String>["a-21", "ab-22", "b-22"]);
    expect(debugBookedEntryVisitCount - before, 4);

    var calls = 0;
    expect(
      reader.visitBooked(<CalendarResource>{stylistB}, april(21), april(23), (
        entry,
      ) {
        calls++;
        return true;
      }),
      isTrue,
    );
    expect(calls, 1);
    expect(
      reader.visitBooked(<CalendarResource>{}, april(21), april(25), (entry) {
        fail("An empty set visited $entry");
      }),
      isFalse,
    );
  });

  test("RR4 stale days hold one day or more, compared by their day "
      "numbers, and every day holds none", () {
    expect(() {
      return CalendarStaleDays(april(21), april(20));
    }, throwsA(isArgumentError.having((error) => error.name, "name", "last")));
    final oneDay = CalendarStaleDays(
      DateTime(2026, 4, 21, 10),
      DateTime(2026, 4, 21, 9),
    );
    expect(oneDay.first, DateTime(2026, 4, 21, 10));
    expect(oneDay.last, DateTime(2026, 4, 21, 9));
    const every = CalendarStaleDays.all();
    expect(every.first, isNull);
    expect(every.last, isNull);
  });

  test("RR6 a reader that overrides nothing answers visitEntries from "
      "entriesBetween of the days the range covers, every entry once "
      "whatever its resources, one on no resource included", () {
    final reader = ListReader(<CalendarEntry<String>>[
      entryOf("a-21", april(21), 9, <CalendarResource>{stylistA}),
      entryOf("room-22", april(22), 13, <CalendarResource>{const Room("a")}),
      entryOf("none-22", april(22), 15, const <CalendarResource>{}),
      entryOf("a-24", april(24), 9, <CalendarResource>{stylistA}),
    ]);
    final visited = <String>[];
    final before = debugBookedEntryVisitCount;
    final found = reader.visitEntries(DateTime(2026, 4, 21, 10), april(23), (
      entry,
    ) {
      visited.add(entry.id!);
      return false;
    });
    expect(found, isFalse);
    expect(reader.asked, <(int, int)>[(aprilDay(21), aprilDay(22))]);
    expect(visited..sort(), <String>["a-21", "none-22", "room-22"]);
    expect(debugBookedEntryVisitCount - before, 3);

    var calls = 0;
    expect(
      reader.visitEntries(april(21), april(23), (entry) {
        calls++;
        return true;
      }),
      isTrue,
    );
    expect(calls, 1);
  });

  test("EV1 the in-memory store holding a series visits each entry and "
      "occurrence shown over the range once, whatever its resources, "
      "counting each it examines", () {
    final daily = CalendarSeries<String>(
      id: "daily",
      start: DateTime(2026, 4, 20, 8),
      end: DateTime(2026, 4, 20, 9),
      rule: CalendarDailyRecurrence(),
      title: "daily",
      color: const Color(0xFF3060C0),
      payload: "daily",
    );
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        // From 22:00 on the 21st to 02:00 on the 23rd.
        CalendarEntry<String>(
          id: "long",
          start: DateTime(2026, 4, 21, 22),
          end: DateTime(2026, 4, 23, 2),
          title: "long",
          color: const Color(0xFF3060C0),
          payload: "long",
          resources: <CalendarResource>{stylistA},
        ),
        entryOf("none-22", april(22), 15, const <CalendarResource>{}),
        entryOf("b-24", april(24), 9, <CalendarResource>{stylistB}),
      ],
      series: <CalendarSeries<String>>[daily],
    );
    addTearDown(store.dispose);
    final visited = <String>[];
    // From the 21st's start to the 24th's, the range covers the 21st to
    // the 23rd.
    final found = store.visitEntries(april(21), april(24), (entry) {
      visited.add(entry.id!);
      return false;
    });
    expect(found, isFalse);
    expect(
      visited..sort(),
      <String>[
        for (final shown in store.entriesBetween(april(21), april(23)))
          shown.id,
      ]..sort(),
    );
    // Setup sanity: the days hold an entry over three days, one on no
    // resource and an occurrence of each day.
    expect(
      visited,
      containsAll(<String>["long", "none-22", "daily@2026-04-22"]),
    );
    expect(visited, hasLength(5));

    final before = debugBookedEntryVisitCount;
    store.visitEntries(april(21), april(24), (entry) {
      return false;
    });
    // "long" filed under three days; "none-22"; and the three occurrences.
    expect(debugBookedEntryVisitCount - before, 7);
  });

  test(
    "EV2 the caching store visits a pending move's requested entry once "
    "in place of its stored one, and counts each entry it examines",
    () async {
      final stored = entryOf("moved", april(21), 9, <CalendarResource>{
        stylistA,
      });
      final source = _HeldWrites(<CalendarEntry<String>>[
        stored,
        entryOf("other", april(22), 9, const <CalendarResource>{}),
      ]);
      final store = CachingCalendarStore<String>(dataSource: source);
      addTearDown(store.dispose);
      store.show(april(20), april(26));
      await pumpEventQueue();
      // Setup sanity: the read answered.
      expect(store.isRead(april(21)), isTrue);
      final requested = stored.copyWith(
        start: DateTime(2026, 4, 22, 11),
        end: DateTime(2026, 4, 22, 12),
      );
      final move = store.requestMove(requested);
      expect(store.isPending("moved"), isTrue);

      final visited = <CalendarEntry<String>>[];
      final before = debugBookedEntryVisitCount;
      store.visitEntries(april(21), april(23), (entry) {
        visited.add(entry);
        return false;
      });
      expect(<String>[for (final entry in visited) entry.id!]..sort(), <String>[
        "moved",
        "other",
      ]);
      expect(
        visited.singleWhere((entry) {
          return entry.id == "moved";
        }),
        requested,
      );
      // "other" filed under its day, the stored "moved" passed over under
      // its own, and the pending list's requested entry.
      expect(debugBookedEntryVisitCount - before, 3);

      await pumpEventQueue();
      source.write!.complete(requested);
      await move;
    },
  );

  test("EV3 a visitBooked of one resource and a visitEntries over every day "
      "of a 90-day entry examine it once each, in the in-memory store and in "
      "a caching store that has read those days, visiting the entries they "
      "visit at base", () async {
    // From 2 March to 30 May, 90 civil days, Havana's skipped midnight of
    // 8 March and Santiago's repeated hour of 4 April among them.
    final entries = <CalendarEntry<String>>[
      CalendarEntry<String>(
        id: "leave",
        start: DateTime(2026, 3, 2, 9),
        end: DateTime(2026, 5, 30, 17),
        title: "leave",
        color: const Color(0xFF3060C0),
        payload: "leave",
        resources: <CalendarResource>{stylistA},
      ),
      entryOf("cut", DateTime(2026, 3, 12), 10, <CalendarResource>{stylistA}),
      entryOf("other", DateTime(2026, 3, 22), 10, <CalendarResource>{stylistB}),
    ];
    final memory = MemoryCalendarStore<String>(entries: entries);
    addTearDown(memory.dispose);
    final caching = CachingCalendarStore<String>(
      dataSource: _HeldWrites(entries),
    );
    addTearDown(caching.dispose);
    caching.show(DateTime(2026, 3, 2), DateTime(2026, 5, 30));
    await pumpEventQueue();
    // Setup sanity: the caching store has read both ends.
    expect(caching.isRead(DateTime(2026, 3, 2)), isTrue);
    expect(caching.isRead(DateTime(2026, 5, 30)), isTrue);

    final start = DateTime(2026, 3, 2);
    final end = DateTime(2026, 5, 31);
    for (final (name, store) in <(String, CalendarStore<String>)>[
      ("in memory", memory),
      ("caching", caching),
    ]) {
      final booked = <String>{};
      final beforeBooked = debugBookedEntryVisitCount;
      store.visitBooked(<CalendarResource>{stylistA}, start, end, (entry) {
        booked.add(entry.id!);
        return false;
      });
      final bookedExamined = debugBookedEntryVisitCount - beforeBooked;
      final every = <String>{};
      final beforeEvery = debugBookedEntryVisitCount;
      store.visitEntries(start, end, (entry) {
        every.add(entry.id!);
        return false;
      });
      final everyExamined = debugBookedEntryVisitCount - beforeEvery;
      expect(booked, <String>{"cut", "leave"}, reason: name);
      expect(every, <String>{"cut", "leave", "other"}, reason: name);
      expect(bookedExamined, 2, reason: name);
      expect(everyExamined, 3, reason: name);
    }
  }, skip: true);
}

/// An entry [id] from [hour] for an hour on [day], booked on [resources].
CalendarEntry<String> entryOf(
  String id,
  DateTime day,
  int hour,
  Set<CalendarResource> resources,
) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(day.year, day.month, day.day, hour),
    end: DateTime(day.year, day.month, day.day, hour + 1),
    title: id,
    color: const Color(0xFF3060C0),
    payload: id,
    resources: resources,
  );
}

/// A data source that answers each read at once with [entries] covering
/// its days, and holds a replace in [write] until the test completes it.
final class _HeldWrites implements CalendarDataSource<String> {
  _HeldWrites(this.entries);

  final List<CalendarEntry<String>> entries;

  Completer<CalendarEntry<String>>? write;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    return Future<List<CalendarEntry<String>>>.value(<CalendarEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= to &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from)
          entry,
    ]);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return (write = Completer<CalendarEntry<String>>()).future;
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError();
  }
}
