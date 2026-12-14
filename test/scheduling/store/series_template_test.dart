/// The series template a store runs its series writes through, and the
/// pipeline every store shares: a host's own store on it writing as the
/// in-memory store does, the caching store's refusals in the shared order,
/// and the ids the stores give what a write adds.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart' as doubles;

const Color blue = Color(0xFF2050A0);

/// Mondays, weeks starting on Monday.
final CalendarWeeklyRecurrence mondays = CalendarWeeklyRecurrence(
  weekdays: CalendarWeekdaySet.of(const <int>[0]),
);

/// A host's store of its own, built on no store of the module: it holds
/// its entries in a list and its series in a map, and answers its reads
/// through an in-memory store it gives them to after each commit, which
/// it records in [commits]. It reads every day but those of [unreadDays].
final class HostStore extends CalendarStore<String>
    with CalendarSeriesTemplate<String> {
  HostStore({List<CalendarEntry<String>> entries = const <Never>[]})
    : _entries = List<CalendarEntry<String>>.of(entries) {
    _reads.entries = _entries;
  }

  final List<CalendarEntry<String>> _entries;
  final Map<String, CalendarSeries<String>> _series =
      <String, CalendarSeries<String>>{};

  /// The store the reads go to, given the entries and series held.
  final MemoryCalendarStore<String> _reads = MemoryCalendarStore<String>();

  /// Each edit committed, in order.
  final List<CalendarSeriesEdit<String>> commits =
      <CalendarSeriesEdit<String>>[];

  /// The days, as plain local dates, the store answers it has not read.
  final Set<DateTime> unreadDays = <DateTime>{};

  @override
  void commitSeriesEdit(CalendarSeriesEdit<String> edit) {
    commits.add(edit);
    for (final series in edit.series) {
      _series[series.id!] = series;
    }
    for (final series in edit.removed) {
      _series.remove(series.id);
    }
    _entries.addAll(edit.detached);
    _reads
      ..series = _series.values
      ..entries = _entries;
    notifyListeners();
  }

  @override
  Set<String> seriesIdsNamedByEntries() {
    return <String>{
      for (final entry in _entries)
        if (RegExp(r"^(.+)@\d{4}-\d{2}-\d{2}$").firstMatch(entry.id!)
            case final match?)
          match.group(1)!,
    };
  }

  /// The next `entry-<n>` the store's writes have not taken, as a host's
  /// create of a draft with no id takes one.
  String reserveEntryId() {
    return takeEntryId();
  }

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
    return !unreadDays.contains(DateTime(day.year, day.month, day.day)) &&
        _reads.isRead(day);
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
  });

  /// The weekly series of Mondays 09:00 to 10:00 from 2026-12-07 on
  /// stylist A, of no id.
  CalendarSeries<String> mondaysAtNine() {
    return CalendarSeries<String>(
      start: DateTime(2026, 12, 7, 9),
      end: DateTime(2026, 12, 7, 10),
      rule: mondays,
      title: "Standup",
      color: blue,
      payload: "Note",
      resources: <CalendarResource>{stylistA},
    );
  }

  group("ST2 a host store's commit", () {
    test("receives the series a split stores, changes or ends, those a "
        "delete removes, and the entries it detaches", () async {
      final host = HostStore();
      addTearDown(host.dispose);
      await host.createSeries(mondaysAtNine(), free());
      final shown = host.storedEntry("series-1@2026-12-21")!;
      await host.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown.copyWith(
            start: DateTime(2026, 12, 22, 11),
            end: DateTime(2026, 12, 22, 12),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        free(),
      );
      await host.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: host.storedEntry("series-1@2026-12-14")!,
          scope: CalendarEditScope.thisAndFollowing,
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0]),
            interval: 2,
          ),
        ),
        free(),
      );
      final split = host.commits.last;
      expect(<String?>[
        for (final series in split.series) series.id,
      ], <String>["series-1", "series-2"]);
      expect(
        split.series.first.ending,
        CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
      );
      expect(split.series.last.firstDate, DateTime(2026, 12, 14));
      expect(split.removed, isEmpty);
      expect(split.detached.single.id, "entry-1");
      expect(split.detached.single.start, DateTime(2026, 12, 22, 11));
      expect(host.storedEntry("entry-1"), split.detached.single);
      await host.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "series-2@2026-12-14",
          scope: CalendarEditScope.all,
        ),
        free(),
      );
      final removal = host.commits.last;
      expect(removal.series, isEmpty);
      expect(<String?>[
        for (final series in removal.removed) series.id,
      ], <String>["series-2"]);
      expect(host.storedSeries("series-2"), isNull);
    });

    test("is not called for a write the check refuses, which takes no "
        "number", () async {
      final host = HostStore(
        entries: <CalendarEntry<String>>[
          CalendarEntry<String>(
            id: "cut",
            start: DateTime(2026, 12, 21, 9),
            end: DateTime(2026, 12, 21, 10),
            title: "Cut",
            color: blue,
            payload: "Cut",
            resources: <CalendarResource>{stylistA},
          ),
        ],
      );
      addTearDown(host.dispose);
      await expectLater(
        host.createSeries(
          mondaysAtNine(),
          rulesOf(const NoResourceOverlapsPolicy<String, CalendarResource>()),
        ),
        throwsA(isA<CalendarSeriesRefusedException>()),
      );
      expect(host.commits, isEmpty);
      final written = await host.createSeries(mondaysAtNine(), free());
      expect(written.series.single.id, "series-1");
      expect(host.commits, hasLength(1));
    });

    test("stores a create within its call, so a second create called before "
        "the first is awaited takes the next id", () async {
      final host = HostStore();
      addTearDown(host.dispose);
      final first = host.createSeries(mondaysAtNine(), free());
      expect(host.storedSeries("series-1"), isNotNull);
      expect(host.storedSeries("series-1")!.firstDate, DateTime(2026, 12, 7));
      final second = host.createSeries(mondaysAtNine(), free());
      expect((await first).series.single.id, "series-1");
      expect((await second).series.single.id, "series-2");
    });

    test("counts up past an id a listener takes while the commit notifies",
        () async {
      final host = HostStore();
      addTearDown(host.dispose);
      await host.createSeries(mondaysAtNine(), free());
      await host.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: host.storedEntry("series-1@2026-12-21")!.copyWith(
            start: DateTime(2026, 12, 22, 11),
            end: DateTime(2026, 12, 22, 12),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        free(),
      );
      final reserved = <String>[];
      void reserve() {
        reserved.add(host.reserveEntryId());
      }

      host.addListener(reserve);
      await host.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: host.storedEntry("series-1@2026-12-14")!,
          scope: CalendarEditScope.thisAndFollowing,
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[0]),
            interval: 2,
          ),
        ),
        free(),
      );
      host.removeListener(reserve);
      // Setup sanity: the write detached entry-1, and the listener took the
      // next id while the commit notified.
      expect(host.commits.last.detached.single.id, "entry-1");
      expect(reserved, <String>["entry-2"]);
      expect(host.reserveEntryId(), "entry-3");
    });
  });

  group("ST4 an id that names no live occurrence", () {
    test("fails a host store's write with the in-memory store's "
        "ArgumentError naming the edit or the delete", () async {
      final host = HostStore();
      addTearDown(host.dispose);
      await host.createSeries(mondaysAtNine(), free());
      final shown = host.storedEntry("series-1@2026-12-14")!;
      Matcher noEntry(String name) {
        return isA<ArgumentError>()
            .having((error) {
              return error.name;
            }, "name", name)
            .having((error) {
              return error.message;
            }, "message", "No entry.");
      }

      await expectLater(
        host.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: shown.copyWith(id: "series-1@2026-12-15"),
            scope: CalendarEditScope.all,
          ),
          free(),
        ),
        throwsA(noEntry("edit")),
      );
      await expectLater(
        host.deleteOccurrences(
          CalendarOccurrenceDelete(
            id: "series-9@2026-12-14",
            scope: CalendarEditScope.thisOccurrence,
          ),
          free(),
        ),
        throwsA(noEntry("delete")),
      );
      expect(host.commits, hasLength(1));
    });

    test("fails the caching store's write with a "
        "CalendarOccurrenceMissingException once its reads answer", () async {
      final source = doubles.HeldZonedSeriesSource()..answersNow = true;
      final store = doubles.seriesStoreOf(source);
      doubles.showWeek1(store);
      await doubles.settle();
      final reads = source.seriesReadsNow.length;
      await expectLater(
        store.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: doubles.timedEntry(
              "standup@2026-12-21",
              doubles.ny(2026, 12, 21, 9),
              doubles.ny(2026, 12, 21, 10),
            ),
            scope: CalendarEditScope.all,
          ),
          doubles.unrestricted,
        ),
        throwsA(
          isA<CalendarOccurrenceMissingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-12-21"),
        ),
      );
      // Setup sanity: the store read the days around the key's date first.
      expect(source.seriesReadsNow.length, greaterThan(reads));
    });
  });

  group("ST5 a host store's default check, over its own reads", () {
    /// A host store holding the weekly series series-1 and [entries].
    Future<HostStore> holding(List<CalendarEntry<String>> entries) async {
      final host = HostStore(entries: entries);
      addTearDown(host.dispose);
      await host.createSeries(mondaysAtNine(), free());
      return host;
    }

    /// The write of every occurrence of series-1 30 minutes later, under
    /// `NoOverlapsPolicy`.
    Future<CalendarSeriesWrite<String>> moveAll(HostStore host) {
      final shown = host.storedEntry("series-1@2026-12-14")!;
      return host.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown.copyWith(
            start: DateTime(2026, 12, 14, 9, 30),
            end: DateTime(2026, 12, 14, 10, 30),
          ),
          scope: CalendarEditScope.all,
        ),
        rulesOf(const NoOverlapsPolicy<String>()),
      );
    }

    test("leaves out the occurrences the write replaces", () async {
      final host = await holding(const <CalendarEntry<String>>[]);
      final written = await moveAll(host);
      expect(written.series.single.startMinute, 9 * 60 + 30);
      expect(
        host.storedEntry("series-1@2026-12-14")!.start,
        DateTime(2026, 12, 14, 9, 30),
      );
    });

    test("refuses a plain entry at the new time", () async {
      final late = CalendarEntry<String>(
        id: "late",
        start: DateTime(2027, 1, 4, 10, 15),
        end: DateTime(2027, 1, 4, 10, 45),
        title: "Late",
        color: blue,
        payload: "Late",
      );
      final host = await holding(<CalendarEntry<String>>[late]);
      Object? caught;
      try {
        await moveAll(host);
      } on CalendarSeriesRefusedException catch (error) {
        caught = error;
      }
      final refused = (caught! as CalendarSeriesRefusedException).refused;
      expect(refused.single.key.entryId, "series-1@2027-01-04");
      expect(
        refused.single.problems.single,
        isA<CalendarScheduleOverlapRefused<String>>().having((problem) {
          return problem.other.id;
        }, "other", "late"),
      );
    });

    test("leaves out the occurrences a split replaces, whatever reads them",
        () async {
      for (final policy in <CalendarEditPolicy<String>>[
        const NoOverlapsPolicy<String>(),
        EveryEntryRule(),
      ]) {
        final host = HostStore();
        addTearDown(host.dispose);
        await host.createSeries(
          CalendarSeries<String>(
            start: DateTime(2026, 12, 7, 9),
            end: DateTime(2026, 12, 7, 10),
            rule: CalendarDailyRecurrence(),
            title: "Daily",
            color: blue,
            payload: "Daily",
          ),
          free(),
        );
        // A day later and 30 minutes later, so each new occurrence meets
        // the one the series held on its own date, which it replaces.
        final written = await host.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: host
                .storedEntry("series-1@2026-12-14")!
                .copyWith(
                  start: DateTime(2026, 12, 15, 9, 30),
                  end: DateTime(2026, 12, 15, 10, 30),
                ),
            scope: CalendarEditScope.thisAndFollowing,
          ),
          rulesOf(policy),
        );
        expect(<String?>[
          for (final series in written.series) series.id,
        ], <String>["series-1", "series-2"], reason: "$policy");
        expect(
          host.storedEntry("series-2@2026-12-15")!.start,
          DateTime(2026, 12, 15, 9, 30),
          reason: "$policy",
        );
      }
    });

    test("refuses a plain entry at the new time for a rule visiting every "
        "entry", () async {
      final late = CalendarEntry<String>(
        id: "late",
        start: DateTime(2027, 1, 4, 10, 15),
        end: DateTime(2027, 1, 4, 10, 45),
        title: "Late",
        color: blue,
        payload: "Late",
      );
      final host = await holding(<CalendarEntry<String>>[late]);
      final rule = EveryEntryRule();
      Object? caught;
      try {
        await host.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: host
                .storedEntry("series-1@2026-12-14")!
                .copyWith(
                  start: DateTime(2026, 12, 14, 9, 30),
                  end: DateTime(2026, 12, 14, 10, 30),
                ),
            scope: CalendarEditScope.all,
          ),
          rulesOf(rule),
        );
      } on CalendarSeriesRefusedException catch (error) {
        caught = error;
      }
      final refused = (caught! as CalendarSeriesRefusedException).refused;
      expect(refused.single.key.entryId, "series-1@2027-01-04");
      expect(refused.single.problems.single, isA<CalendarScheduleRefused>());
      expect(rule.visited, contains("late"));
    });

    test("refuses an occurrence on a day the store has not read", () async {
      final host = await holding(const <CalendarEntry<String>>[]);
      host.unreadDays.add(DateTime(2027, 1, 4));
      Object? caught;
      try {
        await moveAll(host);
      } on CalendarSeriesRefusedException catch (error) {
        caught = error;
      }
      final refused = (caught! as CalendarSeriesRefusedException).refused;
      expect(refused.single.key.entryId, "series-1@2027-01-04");
      expect(
        refused.single.problems.single,
        isA<CalendarScheduleUnreadDays>(),
      );
    });
  });

  group("ST3 the caching store refuses a series write in the shared order", () {
    test("a disposed store refuses a write with rules on another clock with "
        "its StateError", () async {
      final source = doubles.HeldZonedSeriesSource()..answersNow = true;
      final store = doubles.seriesStoreOf(source);
      doubles.disposeStore(store);
      final offClock = CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: const UnrestrictedEditPolicy<String>(),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: CalendarNow(
          time: DateTime(2026, 12, 6, 12),
          today: DateTime(2026, 12, 6),
        ),
      );
      // Setup sanity: a store not disposed refuses the rules' clock.
      final live = doubles.seriesStoreOf(source);
      await expectLater(
        live.createSeries(doubles.weekly(id: null), offClock),
        throwsA(
          isA<ArgumentError>().having((error) {
            return error.name;
          }, "name", "rules"),
        ),
      );
      await expectLater(
        store.createSeries(doubles.weekly(id: null), offClock),
        throwsA(isA<StateError>()),
      );
      expect(source.seriesWrites, isEmpty);
    });

    test("a write past one occurrence on a series a write in flight locks, "
        "which the history lock also closes whole, fails as pending", () async {
      final past = doubles.weekly(
        first: doubles.date(2026, 11, 23),
        ending: CalendarRecurrenceEnd.afterCount(2),
      );
      final source = doubles.HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[past];
        };
      final store = doubles.seriesStoreOf(source);
      store.show(doubles.date(2026, 11, 23), doubles.date(2026, 12, 6));
      await doubles.settle();
      source.holdsSeriesWrites = true;
      final first = store.storedEntry("standup@2026-11-30")!;
      final inFlight = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: first.copyWith(title: "Sync"),
          scope: CalendarEditScope.thisOccurrence,
        ),
        doubles.unrestricted,
      );
      await doubles.settle();
      // Setup sanity: the first write is in flight at the source, and the
      // history lock closes the series whole for the second, which writes
      // no locked series under unrestricted rules.
      expect(source.heldSeriesWrites, hasLength(1));
      final locked = doubles.rulesOf(const HistoryLockPolicy<String>());
      final shown = store.storedEntry("standup@2026-11-23")!;
      final memory = MemoryCalendarStore<String>(
        series: <CalendarSeries<String>>[past],
        zone: doubles.newYork,
      );
      addTearDown(memory.dispose);
      await expectLater(
        memory.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: memory
                .storedEntry("standup@2026-11-23")!
                .copyWith(title: "Retro"),
            scope: CalendarEditScope.thisAndFollowing,
          ),
          locked,
        ),
        throwsA(isA<CalendarSeriesRefusedException>()),
      );
      await expectLater(
        store.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: shown.copyWith(title: "Retro"),
            scope: CalendarEditScope.thisAndFollowing,
          ),
          locked,
        ),
        throwsA(
          isA<CalendarWritePendingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-11-30"),
        ),
      );
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await inFlight;
    });
  });

  group("ST6 the ids a series write gives what it adds", () {
    test("the in-memory store's created series skip a held series' id and "
        "an id a plain entry names, and count up across writes", () async {
      final store = MemoryCalendarStore<String>(
        entries: <CalendarEntry<String>>[
          CalendarEntry<String>(
            id: "series-2@2026-12-07",
            start: DateTime(2026, 12, 7, 14),
            end: DateTime(2026, 12, 7, 15),
            title: "Named",
            color: blue,
            payload: "Named",
          ),
        ],
        series: <CalendarSeries<String>>[
          CalendarSeries<String>(
            id: "series-1",
            start: DateTime(2026, 12, 7, 9),
            end: DateTime(2026, 12, 7, 10),
            rule: mondays,
            title: "Held",
            color: blue,
            payload: "Held",
          ),
        ],
      );
      addTearDown(store.dispose);

      /// The id of the series a create of a weekly series stores.
      Future<String?> created() async {
        final written = await store.createSeries(
          CalendarSeries<String>(
            start: DateTime(2026, 12, 8, 9),
            end: DateTime(2026, 12, 8, 10),
            rule: CalendarWeeklyRecurrence(
              weekdays: CalendarWeekdaySet.of(const <int>[1]),
            ),
            title: "Added",
            color: blue,
            payload: "Added",
          ),
          free(),
        );
        return written.series.single.id;
      }

      expect(await created(), "series-3");
      expect(await created(), "series-4");
      await store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "series-3@2026-12-08",
          scope: CalendarEditScope.all,
        ),
        free(),
      );
      // Setup sanity: series-3 is free again.
      expect(store.storedSeries("series-3"), isNull);
      expect(await created(), "series-5");
    });

    test("the caching store's provisional id is picked anew after its "
        "check's reads, past an entry they brought whose id names it", () async {
      final named = doubles.timedEntry(
        "series-1@2027-01-04",
        doubles.ny(2027, 1, 4, 9),
        doubles.ny(2027, 1, 4, 10),
      );
      final source = doubles.HeldZonedSeriesSource()
        ..answersNow = true
        ..entriesOf = (read) {
          return <CalendarEntry<String>>[
            if (named.start.isBefore(read.end) && named.end.isAfter(read.first))
              named,
          ];
        };
      final store = doubles.seriesStoreOf(source);
      doubles.showWeek1(store);
      await doubles.settle();
      // Setup sanity: the store has not read the entry's day.
      expect(store.storedEntry("series-1@2027-01-04"), isNull);
      Object? caught;
      try {
        await store.createSeries(
          doubles.weekly(id: null, first: doubles.date(2027, 1, 4)),
          doubles.noOverlaps(),
        );
      } on CalendarSeriesRefusedException catch (error) {
        caught = error;
      }
      expect(store.storedEntry("series-1@2027-01-04"), named);
      expect(source.seriesWrites, isEmpty);
      final refused = (caught! as CalendarSeriesRefusedException).refused;
      expect(
        <String>[for (final check in refused) check.key.entryId],
        <String>["series-2@2027-01-04"],
      );
      expect(
        refused.single.problems,
        contains(
          isA<CalendarScheduleOverlapRefused<String>>().having((problem) {
            return problem.other.id;
          }, "other", "series-1@2027-01-04"),
        ),
      );
    });
  });
}
