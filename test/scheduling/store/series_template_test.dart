/// The series template a store runs its series writes through: a host's
/// own store on it writing as the in-memory store does.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';

const Color blue = Color(0xFF2050A0);

/// Mondays, weeks starting on Monday.
final CalendarWeeklyRecurrence mondays = CalendarWeeklyRecurrence(
  weekdays: CalendarWeekdaySet.of(const <int>[0]),
);

/// A host's store of its own, built on no store of the module: it holds
/// its entries in a list and its series in a map, and answers its reads
/// through an in-memory store it gives them to.
final class HostStore extends CalendarStore<String> {
  HostStore({List<CalendarEntry<String>> entries = const <Never>[]})
    : _entries = List<CalendarEntry<String>>.of(entries) {
    _reads.entries = _entries;
  }

  final List<CalendarEntry<String>> _entries;
  final Map<String, CalendarSeries<String>> _series =
      <String, CalendarSeries<String>>{};

  /// The store the reads go to, given the entries and series held.
  final MemoryCalendarStore<String> _reads = MemoryCalendarStore<String>();

  @override
  void dispose() {
    _reads.dispose();
    super.dispose();
  }

  @override
  bool get allowsSeries {
    return true;
  }

  @override
  CalendarSeries<String>? storedSeries(String id) {
    return _series[id];
  }

  @override
  CalendarLoadStatus get status {
    return CalendarLoadStatus.ready;
  }

  @override
  Object? get loadError {
    return null;
  }

  @override
  void show(DateTime first, DateTime last) {}

  @override
  void prefetch(DateTime first, DateTime last) {}

  @override
  void retry([DateTime? first, DateTime? last]) {}

  @override
  void invalidate(DateTime first, DateTime last) {}

  @override
  Future<void> refresh() {
    return Future<void>.value();
  }

  @override
  bool isShown(DateTime first, DateTime last) {
    return true;
  }

  @override
  bool isWithinShown(DateTime first, DateTime last) {
    return true;
  }

  @override
  bool readFailed(DateTime day) {
    return false;
  }

  @override
  bool isRead(DateTime day) {
    return _reads.isRead(day);
  }

  @override
  bool isPending(String id) {
    return false;
  }

  @override
  CalendarEntry<String>? storedEntry(String id) {
    return _reads.storedEntry(id);
  }

  @override
  List<CalendarShownEntry<String>> entriesOn(DateTime day) {
    return _reads.entriesOn(day);
  }

  @override
  List<CalendarShownEntry<String>> entriesBetween(
    DateTime first,
    DateTime last,
  ) {
    return _reads.entriesBetween(first, last);
  }

  @override
  bool dayHasShownEntries(DateTime day) {
    return _reads.dayHasShownEntries(day);
  }

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return _reads.visitBooked(resources, start, end, visit);
  }

  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<String> entry) visit,
  ) {
    return _reads.visitEntries(start, end, visit);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnsupportedError("This host store writes series alone");
  }

  @override
  Future<CalendarEntry<String>> update(CalendarEntry<String> entry) {
    throw UnsupportedError("This host store writes series alone");
  }

  @override
  Future<CalendarEntry<String>> requestMove(CalendarEntry<String> requested) {
    throw UnsupportedError("This host store writes series alone");
  }

  @override
  Future<void> requestDelete(String id) {
    throw UnsupportedError("This host store writes series alone");
  }
}

/// The rules of [policy] in all-day hours on a slot of 15 minutes at
/// 12:00 on Wednesday 2026-12-16.
CalendarSeriesRules<String> rulesOf(CalendarEditPolicy<String> policy) {
  return CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: policy,
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: CalendarNow(
      time: DateTime(2026, 12, 16, 12),
      today: DateTime(2026, 12, 16),
    ),
  );
}

/// The unrestricted rules at 12:00 on Wednesday 2026-12-16.
CalendarSeriesRules<String> free() {
  return rulesOf(const UnrestrictedEditPolicy<String>());
}

/// What [write] ends with, compared field by field: a completed write's
/// series, removed series and its warnings' words, or a failure's type and
/// words.
Future<List<Object?>> outcomeOf(
  Future<CalendarSeriesWrite<String>> Function() write,
) async {
  try {
    final written = await write();
    return <Object?>[
      "completed",
      written.series,
      written.removed,
      <String>[for (final check in written.warnings) check.toString()],
    ];
  } on Object catch (error) {
    return <Object?>["failed", error.runtimeType.toString(), error.toString()];
  }
}

void main() {
  setUpAll(ensureZones);

  test("ST1 a host store of its own, through the series template, stores, "
      "completes and refuses each series write as the in-memory store "
      "does", () async {
    final cut = CalendarEntry<String>(
      id: "cut",
      start: DateTime(2026, 12, 22, 14),
      end: DateTime(2026, 12, 22, 15),
      title: "Cut",
      color: blue,
      payload: "Cut",
      resources: <CalendarResource>{stylistA},
    );
    final memory = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[cut],
    );
    addTearDown(memory.dispose);
    final host = HostStore(entries: <CalendarEntry<String>>[cut]);
    addTearDown(host.dispose);
    final ids = <String>{};

    /// Runs [write] on the in-memory store, then on the host's, expects
    /// the two to end alike and to hold the same series and entries after,
    /// and answers the in-memory store's outcome.
    Future<List<Object?>> expectAlike(
      String step,
      Future<CalendarSeriesWrite<String>> Function(CalendarStore<String> store)
      write,
    ) async {
      final expected = await outcomeOf(() {
        return write(memory);
      });
      final actual = await outcomeOf(() {
        return write(host);
      });
      expect(actual, expected, reason: step);
      if (expected.first == "completed") {
        for (final series in <CalendarSeries<String>>[
          ...expected[1]! as List<CalendarSeries<String>>,
          ...expected[2]! as List<CalendarSeries<String>>,
        ]) {
          ids.add(series.id!);
        }
      }
      for (final id in ids) {
        expect(
          host.storedSeries(id),
          memory.storedSeries(id),
          reason: "$step, $id",
        );
      }
      List<CalendarEntry<String>> shownBy(CalendarStore<String> store) {
        return <CalendarEntry<String>>[
          for (final shown in store.entriesBetween(
            DateTime(2026, 11, 30),
            DateTime(2027, 1, 31),
          ))
            shown.entry,
        ];
      }

      expect(shownBy(host), shownBy(memory), reason: step);
      return expected;
    }

    /// The occurrence [id] as [store] shows it.
    CalendarEntry<String> shown(CalendarStore<String> store, String id) {
      return store.storedEntry(id)!;
    }

    final created = await expectAlike("create", (store) {
      return store.createSeries(
        CalendarSeries<String>(
          start: DateTime(2026, 12, 7, 9),
          end: DateTime(2026, 12, 7, 10),
          rule: mondays,
          title: "Standup",
          color: blue,
          payload: "Note",
          resources: <CalendarResource>{stylistA},
        ),
        free(),
      );
    });
    // Setup sanity: the in-memory store stores the series as series-1.
    expect(created.first, "completed");
    expect(
      (created[1]! as List<CalendarSeries<String>>).single.id,
      "series-1",
    );

    await expectAlike("this occurrence", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-1@2026-12-21").copyWith(
            start: DateTime(2026, 12, 21, 11),
            end: DateTime(2026, 12, 21, 12),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        free(),
      );
    });

    final moved = await expectAlike("this and following, a day move", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-1@2026-12-28").copyWith(
            start: DateTime(2026, 12, 29, 9),
            end: DateTime(2026, 12, 29, 10),
          ),
          scope: CalendarEditScope.thisAndFollowing,
        ),
        free(),
      );
    });
    // Setup sanity: the move splits the series, adding series-2.
    expect(moved.first, "completed");
    expect(
      <String?>[
        for (final series in moved[1]! as List<CalendarSeries<String>>)
          series.id,
      ],
      <String>["series-1", "series-2"],
    );

    await expectAlike("all, a time change", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-1@2026-12-14").copyWith(
            start: DateTime(2026, 12, 14, 10),
            end: DateTime(2026, 12, 14, 11),
          ),
          scope: CalendarEditScope.all,
        ),
        free(),
      );
    });

    await expectAlike("this and following, a rule", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-1@2026-12-21").copyWith(title: "Sync"),
          scope: CalendarEditScope.thisAndFollowing,
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
          ),
        ),
        free(),
      );
    });

    final locked = await expectAlike("a past occurrence locked", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-1@2026-12-07").copyWith(
            start: DateTime(2026, 12, 7, 8),
            end: DateTime(2026, 12, 7, 9),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        rulesOf(const HistoryLockPolicy<String>()),
      );
    });
    // Setup sanity: the in-memory store's check refuses it as locked.
    expect(locked.first, "failed");
    expect(locked[1], "CalendarSeriesRefusedException");
    expect(locked[2], contains("CalendarScheduleLocked"));

    final overlapping = await expectAlike("a move onto cut", (store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown(store, "series-3@2026-12-23").copyWith(
            start: DateTime(2026, 12, 22, 14),
            end: DateTime(2026, 12, 22, 15),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        rulesOf(const NoResourceOverlapsPolicy<String, CalendarResource>()),
      );
    });
    // Setup sanity: the in-memory store's check refuses it for cut alone.
    expect(overlapping.first, "failed");
    expect(overlapping[1], "CalendarSeriesRefusedException");
    expect(
      RegExp("CalendarScheduleOverlapRefused").allMatches(
        overlapping[2]! as String,
      ),
      hasLength(1),
    );
    expect(overlapping[2], contains("cut"));

    await expectAlike("delete this occurrence", (store) {
      return store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "series-2@2027-01-05",
          scope: CalendarEditScope.thisOccurrence,
        ),
        free(),
      );
    });

    await expectAlike("delete this and following", (store) {
      return store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "series-2@2027-01-12",
          scope: CalendarEditScope.thisAndFollowing,
        ),
        free(),
      );
    });

    final removed = await expectAlike("delete all", (store) {
      return store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "series-3@2026-12-23",
          scope: CalendarEditScope.all,
        ),
        free(),
      );
    });
    // Setup sanity: the delete removes series-3 whole.
    expect(removed.first, "completed");
    expect(
      (removed[2]! as List<CalendarSeries<String>>).single.id,
      "series-3",
    );
    expect(memory.storedSeries("series-3"), isNull);
  }, skip: true);
}
