/// The in-memory store holding series: its reads answering each occurrence
/// as an entry beside its entries, its writes of one occurrence, its
/// refusal of an entry of an occurrence's id, the cost of its reads, the
/// clock of the series it holds, its reports and its notifies.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_recurrence.dart'
    show debugRecurrencePeriodCount;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart'
    show debugSeriesBlockFileCount, debugSeriesLookupCount;

import '../policy/booking_doubles.dart';
import '../zones.dart';

const Color blue = Color(0xFF2050A0);

/// Mondays, weeks starting on Monday.
final CalendarWeeklyRecurrence mondays = CalendarWeeklyRecurrence(
  weekdays: CalendarWeekdaySet.of(const <int>[0]),
);

/// The ids of [shown], in order.
List<String> idsOf(Iterable<CalendarShownEntry<Object?>> shown) {
  return <String>[for (final entry in shown) entry.id];
}

/// Whether a [MemoryCalendarStore.visitBooked] of [store] calls its visit
/// with an entry of [id] over [start] to [end] on [resources].
List<String> bookedIds(
  CalendarStore<String> store,
  Set<CalendarResource> resources,
  DateTime start,
  DateTime end,
) {
  final visited = <String>[];
  store.visitBooked(resources, start, end, (entry) {
    visited.add(entry.id!);
    return false;
  });
  return visited..sort();
}

/// Each occurrence [refusal] names, as its original date and the types of
/// the problems refusing it.
List<String> refusedOf(CalendarSeriesRefusedException refusal) {
  return <String>[
    for (final check in refusal.refused)
      "${CalendarDates.isoDate(check.key.date)} "
          "${check.problems.map((problem) {
            return problem.runtimeType;
          }).join(", ")}",
  ];
}

/// Whether [time] is a `TZDateTime` of [zone] at the instant of [instant].
Matcher atInstantOn(DateTime instant, tz.Location? zone) {
  return predicate<DateTime>((time) {
    final onClock = zone == null
        ? time is! tz.TZDateTime
        : time is tz.TZDateTime && time.location == zone;
    return onClock && time.isAtSameMomentAs(instant);
  }, "the instant of $instant on ${zone?.name ?? "the device's clock"}");
}

/// A host's rule making every seventh day from a series' first, which
/// throws a [RuleFailure] from [firstDayFrom] once [throwsNext] is set,
/// clearing it.
final class FlakyWeekly extends CalendarRecurrenceRule {
  const FlakyWeekly();

  /// Whether the next [firstDayFrom] throws.
  static bool throwsNext = false;

  @override
  int? firstDayFrom(int first, int day) {
    if (throwsNext) {
      throwsNext = false;
      throw const RuleFailure();
    }
    return first + (day - first + 6) ~/ 7 * 7;
  }
}

/// A host's rule making [mondays]' dates through its members, recording
/// each `countBefore` call: the day asked, and the difference of
/// `debugRecurrencePeriodCount` around the delegated count.
final class CountingMondays extends CalendarRecurrenceRule {
  CountingMondays();

  final List<({int day, int periods})> counts = <({int day, int periods})>[];

  @override
  int? firstDayFrom(int first, int day) {
    return mondays.firstDayFrom(first, day);
  }

  @override
  int countBefore(int first, int day) {
    final before = debugRecurrencePeriodCount;
    final count = mondays.countBefore(first, day);
    counts.add((day: day, periods: debugRecurrencePeriodCount - before));
    return count;
  }
}

/// A payload whose `==` throws, as a host's may.
@immutable
final class Touchy {
  const Touchy(this.name);

  final String name;

  @override
  bool operator ==(Object other) {
    throw StateError("Touchy == $name");
  }

  @override
  int get hashCode {
    return name.hashCode;
  }
}

void main() {
  setUpAll(ensureZones);

  late tz.Location newYork;
  late tz.Location tokyo;
  setUp(() {
    newYork = tz.getLocation("America/New_York");
    tokyo = tz.getLocation("Asia/Tokyo");
  });

  /// [hour]:[minute] on [year]-[month]-[day] in New York.
  DateTime ny(int year, int month, int day, [int hour = 0, int minute = 0]) {
    return tz.TZDateTime(newYork, year, month, day, hour, minute);
  }

  /// `standup`: Mondays 09:00 to 10:00 New York from 2026-12-07, booked
  /// on stylist A, naming [zone].
  CalendarSeries<String> standup({
    tz.Location? zone,
    bool named = true,
    String title = "Standup",
  }) {
    return CalendarSeries<String>(
      id: "standup",
      start: named ? ny(2026, 12, 7, 9) : DateTime(2026, 12, 7, 9),
      end: named ? ny(2026, 12, 7, 10) : DateTime(2026, 12, 7, 10),
      rule: mondays,
      zone: named ? zone ?? newYork : null,
      title: title,
      color: blue,
      payload: "standup",
      resources: <CalendarResource>{stylistA},
    );
  }

  /// A plain entry [id] from [start] to [end] booked on [resources].
  CalendarEntry<String> plain(
    String id,
    DateTime start,
    DateTime end, {
    Set<CalendarResource>? resources,
  }) {
    return CalendarEntry<String>(
      id: id,
      start: start,
      end: end,
      title: id,
      color: blue,
      payload: id,
      resources: resources ?? <CalendarResource>{stylistA},
    );
  }

  /// Such a store: New York, holding `standup` and [entries].
  MemoryCalendarStore<String> suchAStore({
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
    CalendarEntryChanged<String>? onChanged,
    CalendarSeriesChanged<String>? onSeriesChanged,
  }) {
    return MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[standup()],
      entries: entries,
      onChanged: onChanged,
      onSeriesChanged: onSeriesChanged,
    );
  }

  /// The rules of [policy] in all-day hours on a slot of 15 minutes, at
  /// [now], by default 2026-12-06 12:00 New York.
  CalendarSeriesRules<String> rulesOf(
    CalendarEditPolicy<String> policy, {
    CalendarNow? now,
    int horizonDays = CalendarSeriesRules.defaultHorizonDays,
  }) {
    return CalendarSeriesRules<String>(
      editRules: CalendarEditRules<String>(
        policy: policy,
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      ),
      now:
          now ??
          CalendarNow(time: ny(2026, 12, 6, 12), today: DateTime(2026, 12, 6)),
      horizonDays: horizonDays,
    );
  }

  /// The unrestricted rules at 2026-12-06 12:00 New York.
  CalendarSeriesRules<String> free() {
    return rulesOf(const UnrestrictedEditPolicy<String>());
  }

  /// [store]'s occurrence of `standup` on 2026-[month]-[day], or of
  /// 2027 where [month] is 1.
  CalendarEntry<String>? standupOn(
    CalendarStore<String> store,
    int month,
    int day, {
    String series = "standup",
  }) {
    final year = month == 1 ? 2027 : 2026;
    return store.storedEntry(
      CalendarOccurrenceKey(
        seriesId: series,
        date: DateTime(year, month, day),
      ).entryId,
    );
  }

  /// Gives [store]'s `standup` MSS2's own changes: Dec 21 moved to 11:00,
  /// Dec 28 titled "Retro" alone, and Jan 4 deleted.
  Future<void> ownChanges(MemoryCalendarStore<String> store) async {
    final monday = standupOn(store, 12, 21)!;
    await store.requestMove(
      monday.copyWith(start: ny(2026, 12, 21, 11), end: ny(2026, 12, 21, 12)),
    );
    await store.update(standupOn(store, 12, 28)!.copyWith(title: "Retro"));
    await store.requestDelete("standup@2027-01-04");
  }

  test("MSS1 each read answers each occurrence of a held series, keyed by "
      "the series and its date, under an id no entry holds, beside a plain "
      "entry; entries answers the plain entry alone", () {
    final lunch = plain("lunch", ny(2026, 12, 14, 12), ny(2026, 12, 14, 13));
    final store = suchAStore(entries: <CalendarEntry<String>>[lunch]);

    final monday = store.entriesOn(ny(2026, 12, 14));
    expect(idsOf(monday), <String>["standup@2026-12-14", "lunch"]);
    final occurrence = monday.first.entry;
    expect(
      occurrence.occurrenceKey,
      CalendarOccurrenceKey(seriesId: "standup", date: DateTime(2026, 12, 14)),
    );
    expect(occurrence.start, atInstantOn(ny(2026, 12, 14, 9), newYork));
    expect(occurrence.end, atInstantOn(ny(2026, 12, 14, 10), newYork));
    expect(occurrence.resources, <CalendarResource>{stylistA});

    expect(
      idsOf(store.entriesBetween(ny(2026, 12, 7), ny(2026, 12, 28))),
      <String>[
        "standup@2026-12-07",
        "standup@2026-12-14",
        "lunch",
        "standup@2026-12-21",
        "standup@2026-12-28",
      ],
    );
    expect(store.dayHasShownEntries(ny(2026, 12, 21)), isTrue);
    expect(store.dayHasShownEntries(ny(2026, 12, 22)), isFalse);
    expect(
      bookedIds(
        store,
        <CalendarResource>{stylistA},
        ny(2026, 12, 21),
        ny(2026, 12, 22),
      ),
      <String>["standup@2026-12-21"],
    );
    expect(
      bookedIds(
        store,
        <CalendarResource>{stylistB},
        ny(2026, 12, 21),
        ny(2026, 12, 22),
      ),
      isEmpty,
    );
    // An occurrence of a block no read has filed.
    final far = store.storedEntry("standup@2027-06-28");
    expect(far?.occurrenceKey?.date, DateTime(2027, 6, 28));
    expect(far?.start, atInstantOn(ny(2027, 6, 28, 9), newYork));
    expect(store.storedEntry("standup@2026-12-14"), occurrence);
    expect(store.storedEntry("standup@2026-12-15"), isNull);
    expect(store.storedEntry("lunch"), lunch);
    expect(store.entries, <CalendarEntry<String>>[lunch]);
  });

  test("MSS3 a move, a delete and a create of an occurrence's entry act on "
      "that occurrence alone", () async {
    final store = suchAStore();
    final shown = store.storedEntry("standup@2026-12-14")!;
    final moved = await store.requestMove(
      shown.copyWith(start: ny(2026, 12, 14, 11), end: ny(2026, 12, 14, 12)),
    );
    expect(moved.id, "standup@2026-12-14");
    expect(moved.occurrenceKey, shown.occurrenceKey);
    expect(moved.start, atInstantOn(ny(2026, 12, 14, 11), newYork));
    final monday = store.entriesOn(ny(2026, 12, 14)).single.entry;
    expect(monday.start, atInstantOn(ny(2026, 12, 14, 11), newYork));
    expect(monday.occurrenceKey, shown.occurrenceKey);
    expect(
      store.entriesOn(ny(2026, 12, 21)).single.entry.start,
      atInstantOn(ny(2026, 12, 21, 9), newYork),
    );

    final deleted = store.storedEntry("standup@2026-12-21")!;
    await store.requestDelete("standup@2026-12-21");
    expect(store.entriesOn(ny(2026, 12, 21)), isEmpty);
    expect(store.storedEntry("standup@2026-12-21"), isNull);
    expect(
      idsOf(store.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 28))),
      <String>["standup@2026-12-14", "standup@2026-12-28"],
    );
    expect(store.storedSeries("standup")!.cancelled, <DateTime>{
      DateTime(2026, 12, 21),
    });

    final restored = await store.create(deleted);
    expect(restored, deleted);
    expect(store.entriesOn(ny(2026, 12, 21)).single.entry, deleted);
    expect(store.storedSeries("standup")!.cancelled, isEmpty);
    expect(store.storedSeries("standup")!.changes.keys, <DateTime>[
      DateTime(2026, 12, 14),
    ]);
    await expectLater(store.create(shown), throwsArgumentError);
    expect(store.entries, isEmpty);
  });

  test("MSS9 an entry whose id names an occurrence of a held series is "
      "refused by the constructor, the entries setter, create and the series "
      "setter", () async {
    final squatter = plain(
      "standup@2026-12-14",
      ny(2026, 12, 15, 9),
      ny(2026, 12, 15, 10),
    );
    expect(
      () {
        suchAStore(entries: <CalendarEntry<String>>[squatter]);
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "entries",
        ),
      ),
    );
    final store = suchAStore();
    expect(
      () {
        store.entries = <CalendarEntry<String>>[squatter];
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "entries",
        ),
      ),
    );
    await expectLater(store.create(squatter), throwsArgumentError);
    expect(store.entries, isEmpty);
    expect(
      store.storedEntry("standup@2026-12-14")!.start,
      atInstantOn(ny(2026, 12, 14, 9), newYork),
    );

    final holder = MemoryCalendarStore<String>(
      zone: newYork,
      entries: <CalendarEntry<String>>[squatter],
    );
    expect(
      () {
        holder.series = <CalendarSeries<String>>[standup()];
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "entries",
        ),
      ),
    );
    expect(holder.series, isEmpty);
    expect(holder.storedEntry("standup@2026-12-14"), squatter);
    // A plain id of another series' form is the store's to hold.
    holder.series = <CalendarSeries<String>>[];
    expect(holder.entries, <CalendarEntry<String>>[squatter]);
  });

  test("MSS10 a store holding no series files no block and looks for no "
      "occurrence on any read; a store holding one builds its block's dates "
      "once, and over a filed week visitBooked and storedEntry build none "
      "and visitBooked examines only the entries booked on its "
      "resources", () {
    final lunch = plain("lunch", ny(2026, 12, 15, 12), ny(2026, 12, 15, 13));
    final coffee = plain(
      "coffee",
      ny(2026, 12, 16, 12),
      ny(2026, 12, 16, 13),
      resources: <CalendarResource>{stylistB},
    );
    final bare = MemoryCalendarStore<String>(
      zone: newYork,
      entries: <CalendarEntry<String>>[lunch, coffee],
    );
    final blocks = debugSeriesBlockFileCount;
    final lookups = debugSeriesLookupCount;
    expect(bare.entriesOn(ny(2026, 12, 15)), hasLength(1));
    expect(debugSeriesBlockFileCount, blocks);
    expect(
      bare.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 20)),
      hasLength(2),
    );
    expect(debugSeriesBlockFileCount, blocks);
    expect(bare.dayHasShownEntries(ny(2026, 12, 15)), isTrue);
    expect(debugSeriesBlockFileCount, blocks);
    expect(
      bookedIds(
        bare,
        <CalendarResource>{stylistA},
        ny(2026, 12, 14),
        ny(2026, 12, 21),
      ),
      <String>["lunch"],
    );
    expect(debugSeriesBlockFileCount, blocks);
    expect(bare.storedEntry("standup@2026-12-14"), isNull);
    expect(debugSeriesLookupCount, lookups);

    final store = suchAStore(entries: <CalendarEntry<String>>[lunch, coffee]);
    final builds = debugOccurrenceBuildCount;
    expect(
      store.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 20)),
      hasLength(3),
    );
    // The block of 2026-12-13 to 2027-01-13 holds five Mondays.
    expect(debugOccurrenceBuildCount - builds, 5);
    expect(debugSeriesBlockFileCount - blocks, 1);
    expect(
      store.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 20)),
      hasLength(3),
    );
    expect(debugOccurrenceBuildCount - builds, 5);
    expect(debugSeriesBlockFileCount - blocks, 1);

    final visits = debugBookedEntryVisitCount;
    expect(
      bookedIds(
        store,
        <CalendarResource>{stylistA},
        ny(2026, 12, 14),
        ny(2026, 12, 21),
      ),
      <String>["lunch", "standup@2026-12-14"],
    );
    // The occurrence and lunch, never coffee on stylist B.
    expect(debugBookedEntryVisitCount - visits, 2);
    final storeLookups = debugSeriesLookupCount;
    expect(store.storedEntry("standup@2026-12-14"), isNotNull);
    expect(debugSeriesLookupCount - storeLookups, 1);
    expect(debugOccurrenceBuildCount - builds, 5);
    expect(debugSeriesBlockFileCount - blocks, 1);
  });

  test("MSS11 a held series keeps its clock: its instants across the "
      "store's zone change, answered on the store's clock; one naming no "
      "zone is held naming a zoned store's, and repeats on a device-clock "
      "store's clock across that store's zone change, as does a series a "
      "split cuts from it", () async {
    final store = suchAStore();
    store.zone = tokyo;
    final day = store.entriesOn(tz.TZDateTime(tokyo, 2026, 12, 14));
    expect(idsOf(day), <String>["standup@2026-12-14"]);
    expect(day.single.entry.start, atInstantOn(ny(2026, 12, 14, 9), tokyo));
    expect(day.single.entry.end, atInstantOn(ny(2026, 12, 14, 10), tokyo));
    expect(store.storedSeries("standup")!.zone, newYork);

    final zoned = MemoryCalendarStore<String>(zone: newYork);
    zoned.series = <CalendarSeries<String>>[standup(named: false)];
    expect(zoned.storedSeries("standup")!.zone, newYork);
    zoned.zone = tokyo;
    expect(
      zoned.storedEntry("standup@2026-12-14")!.start,
      atInstantOn(ny(2026, 12, 14, 9), tokyo),
    );

    final device = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[standup(named: false)],
    );
    expect(device.storedSeries("standup")!.zone, isNull);
    expect(
      device.entriesOn(DateTime(2026, 12, 14)).single.entry.start,
      atInstantOn(DateTime(2026, 12, 14, 9), null),
    );
    device.zone = tokyo;
    expect(device.storedSeries("standup")!.zone, isNull);
    final occurrence = device.storedEntry("standup@2026-12-14")!;
    expect(occurrence.start, atInstantOn(DateTime(2026, 12, 14, 9), tokyo));
    expect(
      idsOf(device.entriesBetween(occurrence.start, occurrence.end)),
      <String>["standup@2026-12-14"],
    );
    await device.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: device
            .storedEntry("standup@2027-01-11")!
            .copyWith(title: "Sync"),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      rulesOf(
        const UnrestrictedEditPolicy<String>(),
        now: CalendarNow(
          time: tz.TZDateTime(tokyo, 2026, 12, 6, 12),
          today: DateTime(2026, 12, 6),
        ),
      ),
    );
    final cut = device.storedSeries("series-1")!;
    expect(cut.zone, isNull);
    expect(cut.firstDate, DateTime(2027, 1, 11));
    final following = device.storedEntry("series-1@2027-01-18")!;
    expect(following.title, "Sync");
    expect(following.start, atInstantOn(DateTime(2027, 1, 18, 9), tokyo));
  });

  test("MSS12 onChanged reports each plain write; an occurrence's move is "
      "reported once through onSeriesChanged, after the listeners, and never "
      "through onChanged; a throw from either fails nothing; and what they "
      "reported rebuilds the store", () async {
    final events = <String>[];
    final entryChanges = <(CalendarEntry<String>?, CalendarEntry<String>?)>[];
    final seriesChanges =
        <(CalendarSeries<String>?, CalendarSeries<String>?)>[];
    var throwing = false;
    final store = suchAStore(
      onChanged: (old, entry) {
        events.add("entry");
        entryChanges.add((old, entry));
        if (throwing) {
          throw StateError("onChanged");
        }
      },
      onSeriesChanged: (old, series) {
        events.add("series");
        seriesChanges.add((old, series));
        if (throwing) {
          throw StateError("onSeriesChanged");
        }
      },
    );
    store.addListener(() {
      events.add("notify");
    });
    final heldEntries = <String, CalendarEntry<String>>{};
    final heldSeries = <String, CalendarSeries<String>>{
      "standup": store.storedSeries("standup")!,
    };

    final lunch = plain("lunch", ny(2026, 12, 15, 12), ny(2026, 12, 15, 13));
    final created = await store.create(lunch);
    final updated = await store.update(created.copyWith(title: "Lunch"));
    final moved = await store.requestMove(
      updated.copyWith(start: ny(2026, 12, 15, 13), end: ny(2026, 12, 15, 14)),
    );
    final brunch = await store.create(
      plain("brunch", ny(2026, 12, 20, 11), ny(2026, 12, 20, 12)),
    );
    await store.requestDelete("brunch");
    expect(entryChanges, <(CalendarEntry<String>?, CalendarEntry<String>?)>[
      (null, created),
      (created, updated),
      (updated, moved),
      (null, brunch),
      (brunch, null),
    ]);
    expect(seriesChanges, isEmpty);
    expect(events, <String>[
      for (var i = 0; i < 5; i++) ...<String>["notify", "entry"],
    ]);

    events.clear();
    final before = store.storedSeries("standup")!;
    final occurrence = store.storedEntry("standup@2026-12-14")!;
    await store.requestMove(
      occurrence.copyWith(
        start: ny(2026, 12, 14, 11),
        end: ny(2026, 12, 14, 12),
      ),
    );
    expect(events, <String>["notify", "series"]);
    expect(entryChanges, hasLength(5));
    final after = store.storedSeries("standup")!;
    expect(seriesChanges, <(CalendarSeries<String>?, CalendarSeries<String>?)>[
      (before, after),
    ]);
    expect(
      after.changes[DateTime(2026, 12, 14)]!.times!.start,
      atInstantOn(ny(2026, 12, 14, 11), newYork),
    );

    final errors = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      throwing = true;
      await store.requestDelete("standup@2026-12-21");
      await store.update(moved.copyWith(title: "Late lunch"));
    } finally {
      FlutterError.onError = onError;
      throwing = false;
    }
    expect(
      <Object>[for (final error in errors) error.exception],
      <Matcher>[
        isA<StateError>().having(
          (error) {
            return error.message;
          },
          "message",
          "onSeriesChanged",
        ),
        isA<StateError>().having(
          (error) {
            return error.message;
          },
          "message",
          "onChanged",
        ),
      ],
    );
    expect(store.storedEntry("standup@2026-12-21"), isNull);
    expect(store.storedEntry("lunch")!.title, "Late lunch");

    for (final (_, series) in seriesChanges) {
      heldSeries[series!.id!] = series;
    }
    for (final (old, entry) in entryChanges) {
      if (entry == null) {
        heldEntries.remove(old!.id);
      } else {
        heldEntries[entry.id!] = entry;
      }
    }
    final rebuilt = MemoryCalendarStore<String>(
      zone: newYork,
      series: heldSeries.values,
      entries: heldEntries.values,
    );
    expect(
      rebuilt.entriesBetween(ny(2026, 12, 1), ny(2026, 12, 31)),
      store.entriesBetween(ny(2026, 12, 1), ny(2026, 12, 31)),
    );
  });

  test("MSS15 a listener reading within the notify of a zone change, a "
      "series set and an occurrence's move finds the occurrence as the "
      "change leaves it; reads notify nothing; a rule's throw while a read "
      "files leaves the block unfiled; and a payload's throwing == fails an "
      "update, changing nothing", () async {
    final store = suchAStore();
    final read = <CalendarEntry<String>>[];
    DateTime readDay = ny(2026, 12, 14);
    var notifies = 0;
    store.addListener(() {
      notifies++;
      read.addAll(<CalendarEntry<String>>[
        for (final shown in store.entriesOn(readDay)) shown.entry,
      ]);
    });
    expect(store.entriesOn(ny(2026, 12, 14)), hasLength(1));

    readDay = tz.TZDateTime(tokyo, 2026, 12, 14);
    store.zone = tokyo;
    expect(read.single.start, atInstantOn(ny(2026, 12, 14, 9), tokyo));

    read.clear();
    store.zone = newYork;
    readDay = ny(2026, 12, 14);
    read.clear();
    store.series = <CalendarSeries<String>>[standup(title: "Retro")];
    expect(read.single.title, "Retro");

    read.clear();
    final shown = store.storedEntry("standup@2026-12-14")!;
    await store.requestMove(
      shown.copyWith(start: ny(2026, 12, 14, 11), end: ny(2026, 12, 14, 12)),
    );
    expect(read.single.start, atInstantOn(ny(2026, 12, 14, 11), newYork));

    notifies = 0;
    store.entriesBetween(ny(2027, 3, 1), ny(2027, 6, 30));
    store.entriesOn(ny(2028, 1, 3));
    store.dayHasShownEntries(ny(2029, 1, 1));
    store.visitBooked(
      <CalendarResource>{stylistA},
      ny(2030, 1, 7),
      ny(2030, 1, 8),
      (entry) {
        return false;
      },
    );
    expect(notifies, 0);

    final flaky = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[
        CalendarSeries<String>(
          id: "flaky",
          start: ny(2026, 12, 7, 9),
          end: ny(2026, 12, 7, 10),
          rule: const FlakyWeekly(),
          zone: newYork,
          title: "Flaky",
          color: blue,
          payload: "flaky",
        ),
      ],
    );
    FlakyWeekly.throwsNext = true;
    expect(() {
      flaky.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 20));
    }, throwsA(isA<RuleFailure>()));
    expect(FlakyWeekly.throwsNext, isFalse);
    expect(
      idsOf(flaky.entriesBetween(ny(2026, 12, 13), ny(2027, 1, 13))),
      <String>[
        "flaky@2026-12-14",
        "flaky@2026-12-21",
        "flaky@2026-12-28",
        "flaky@2027-01-04",
        "flaky@2027-01-11",
      ],
    );

    final touchy = MemoryCalendarStore<Touchy>(
      zone: newYork,
      series: <CalendarSeries<Touchy>>[
        CalendarSeries<Touchy>(
          id: "touchy",
          start: ny(2026, 12, 7, 9),
          end: ny(2026, 12, 7, 10),
          rule: mondays,
          zone: newYork,
          title: "Touchy",
          color: blue,
          payload: const Touchy("a"),
        ),
      ],
    );
    final held = touchy.storedSeries("touchy")!;
    final filed = touchy.entriesOn(ny(2026, 12, 14)).single.entry;
    await expectLater(
      touchy.update(filed.copyWith(payload: const Touchy("b"))),
      throwsA(isA<StateError>()),
    );
    expect(identical(touchy.storedSeries("touchy"), held), isTrue);
    expect(
      identical(touchy.entriesOn(ny(2026, 12, 14)).single.entry, filed),
      isTrue,
    );
  });

  test("MSS2 an all-scoped edit reaches every occurrence but the fields "
      "changed on one alone; an update of an occurrence with a fresh entry of "
      "its values records no own change", () async {
    final fresh = suchAStore();
    final shown = standupOn(fresh, 12, 14)!;
    final copy = CalendarEntry<String>(
      id: shown.id,
      start: DateTime.fromMicrosecondsSinceEpoch(
        shown.start.microsecondsSinceEpoch,
      ),
      end: DateTime.fromMicrosecondsSinceEpoch(
        shown.end.microsecondsSinceEpoch,
      ),
      title: shown.title,
      color: shown.color,
      payload: String.fromCharCodes(shown.payload.codeUnits),
      resources: <CalendarResource>{...shown.resources},
    );
    // Setup sanity: the copy is another instance of each value.
    expect(identical(copy.payload, shown.payload), isFalse);
    expect(copy.start is tz.TZDateTime, isFalse);
    await fresh.update(copy);
    expect(fresh.storedSeries("standup")!.changes, isEmpty);

    final store = suchAStore();
    await ownChanges(store);
    final write = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          store,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 14, 10), end: ny(2026, 12, 14, 11)),
        scope: CalendarEditScope.all,
      ),
      free(),
    );
    expect(write.series, <CalendarSeries<String>>[
      store.storedSeries("standup")!,
    ]);
    expect(
      standupOn(store, 12, 7)!.start,
      atInstantOn(ny(2026, 12, 7, 10), newYork),
    );
    expect(
      standupOn(store, 12, 14)!.start,
      atInstantOn(ny(2026, 12, 14, 10), newYork),
    );
    final moved = standupOn(store, 12, 21)!;
    expect(moved.start, atInstantOn(ny(2026, 12, 21, 11), newYork));
    expect(moved.occurrenceKey?.date, DateTime(2026, 12, 21));
    final retro = standupOn(store, 12, 28)!;
    expect(retro.start, atInstantOn(ny(2026, 12, 28, 10), newYork));
    expect(retro.title, "Retro");
    expect(retro.occurrenceKey?.date, DateTime(2026, 12, 28));
    expect(standupOn(store, 1, 4), isNull);
    expect(
      idsOf(store.entriesBetween(ny(2026, 12, 21), ny(2027, 1, 11))),
      <String>[
        "standup@2026-12-21",
        "standup@2026-12-28",
        "standup@2027-01-11",
      ],
    );
  });

  test("MSS4 a this-and-following edit ends the series before the edited "
      "date and stores a new series from it carrying the edit", () async {
    final store = suchAStore();
    await ownChanges(store);
    final write = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 1, 11)!.copyWith(
          start: ny(2027, 1, 11, 9, 30),
          end: ny(2027, 1, 11, 10, 30),
        ),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      free(),
    );
    final standup = store.storedSeries("standup")!;
    final next = store.storedSeries("series-1")!;
    expect(write.series, <CalendarSeries<String>>[standup, next]);
    expect(standup.ending, CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 10)));
    expect(next.firstDate, DateTime(2027, 1, 11));
    expect(next.startMinute, 9 * 60 + 30);
    expect(next.rule, standup.rule);
    expect(
      standupOn(store, 12, 21)!.start,
      atInstantOn(ny(2026, 12, 21, 11), newYork),
    );
    expect(standupOn(store, 12, 28)!.title, "Retro");
    expect(standupOn(store, 1, 11), isNull);
    expect(
      standupOn(store, 1, 18, series: "series-1")!.start,
      atInstantOn(ny(2027, 1, 18, 9, 30), newYork),
    );
  });

  test("MSS5 an all-scoped title change leaves an occurrence's own "
      "title", () async {
    final store = suchAStore();
    await ownChanges(store);
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 12, 14)!.copyWith(title: "Sync"),
        scope: CalendarEditScope.all,
      ),
      free(),
    );
    expect(store.storedSeries("standup")!.title, "Sync");
    expect(standupOn(store, 12, 14)!.title, "Sync");
    expect(standupOn(store, 12, 21)!.title, "Sync");
    expect(standupOn(store, 12, 28)!.title, "Retro");
  });

  test("MSS6 the history lock bounds a scoped write: an all-scoped edit "
      "keeps the past and the occurrence in progress under the series' id, an "
      "all-scoped delete ends the series after it, and a delete of a past "
      "occurrence is refused", () async {
    MemoryCalendarStore<String> locked() {
      return MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[
          CalendarSeries<String>(
            id: "standup",
            start: ny(2026, 11, 2, 9),
            end: ny(2026, 11, 2, 10),
            rule: mondays,
            zone: newYork,
            title: "Standup",
            color: blue,
            payload: "standup",
            resources: <CalendarResource>{stylistA},
          ),
        ],
      );
    }

    final rules = rulesOf(
      const HistoryLockPolicy<String>(lockEarlierToday: true),
      now: CalendarNow(
        time: ny(2026, 12, 7, 9, 30),
        today: DateTime(2026, 12, 7),
      ),
    );
    final store = locked();
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          store,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 14, 10), end: ny(2026, 12, 14, 11)),
        scope: CalendarEditScope.all,
      ),
      rules,
    );
    for (final day in <int>[2, 9, 16, 23, 30]) {
      expect(
        standupOn(store, 11, day)!.start,
        atInstantOn(ny(2026, 11, day, 9), newYork),
      );
    }
    expect(
      standupOn(store, 12, 7)!.start,
      atInstantOn(ny(2026, 12, 7, 9), newYork),
    );
    expect(
      store.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
    );
    final next = store.storedSeries("series-1")!;
    expect(next.firstDate, DateTime(2026, 12, 14));
    expect(
      standupOn(store, 12, 14, series: "series-1")!.start,
      atInstantOn(ny(2026, 12, 14, 10), newYork),
    );

    final deleting = locked();
    await deleting.deleteOccurrences(
      CalendarOccurrenceDelete(
        id: "standup@2026-12-14",
        scope: CalendarEditScope.all,
      ),
      rules,
    );
    expect(
      deleting.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
    );
    expect(
      idsOf(deleting.entriesBetween(ny(2026, 11, 30), ny(2027, 1, 31))),
      <String>["standup@2026-11-30", "standup@2026-12-07"],
    );

    final refusing = locked();
    final held = refusing.storedSeries("standup");
    var notified = 0;
    refusing.addListener(() {
      notified++;
    });
    await expectLater(
      refusing.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-11-30",
          scope: CalendarEditScope.thisOccurrence,
        ),
        rules,
      ),
      throwsA(
        isA<CalendarSeriesRefusedException>().having(
          refusedOf,
          "refused",
          <String>["2026-11-30 CalendarScheduleLocked"],
        ),
      ),
    );
    expect(identical(refusing.storedSeries("standup"), held), isTrue);
    expect(notified, 0);
  });

  test("MSS7 own changes follow the series' days, own times staying the "
      "instants agreed, and one with times on a date the series no longer "
      "makes is detached as a plain entry", () async {
    final store = suchAStore();
    await ownChanges(store);
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          store,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 15, 9), end: ny(2026, 12, 15, 10)),
        scope: CalendarEditScope.all,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1]),
        ),
      ),
      free(),
    );
    final standup = store.storedSeries("standup")!;
    expect(standup.firstDate, DateTime(2026, 12, 8));
    expect(standup.changes.keys.toSet(), <DateTime>{
      DateTime(2026, 12, 22),
      DateTime(2026, 12, 29),
    });
    expect(standup.cancelled, <DateTime>{DateTime(2027, 1, 5)});
    final moved = standupOn(store, 12, 22)!;
    expect(moved.start, atInstantOn(ny(2026, 12, 21, 11), newYork));
    expect(standupOn(store, 12, 29)!.title, "Retro");
    expect(standupOn(store, 1, 5), isNull);

    final detaching = suchAStore();
    await ownChanges(detaching);
    await detaching.requestMove(
      standupOn(
        detaching,
        12,
        28,
      )!.copyWith(start: ny(2026, 12, 28, 11), end: ny(2026, 12, 28, 12)),
    );
    final changes = <(CalendarEntry<String>?, CalendarEntry<String>?)>[];
    final reporting = MemoryCalendarStore<String>(
      zone: newYork,
      series: detaching.series,
      onChanged: (old, entry) {
        changes.add((old, entry));
      },
    );
    await reporting.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(reporting, 12, 14)!,
        scope: CalendarEditScope.all,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0]),
          interval: 2,
        ),
      ),
      free(),
    );
    expect(
      standupOn(reporting, 12, 21)!.start,
      atInstantOn(ny(2026, 12, 21, 11), newYork),
    );
    expect(standupOn(reporting, 1, 4), isNull);
    expect(reporting.storedSeries("standup")!.cancelled, <DateTime>{
      DateTime(2027, 1, 4),
    });
    expect(standupOn(reporting, 12, 28), isNull);
    final detached = reporting.storedEntry("entry-1")!;
    expect(detached.start, atInstantOn(ny(2026, 12, 28, 11), newYork));
    expect(detached.title, "Retro");
    expect(detached.occurrenceKey, isNull);
    expect(changes, <(CalendarEntry<String>?, CalendarEntry<String>?)>[
      (null, detached),
    ]);
  });

  test("MSS8 a this-and-following edit of a counted series stores a new "
      "series of the count less the dates made before it", () async {
    final store = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[
        standup().copyWith(ending: CalendarRecurrenceEnd.afterCount(10)),
      ],
    );
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 12, 28)!.copyWith(title: "Retro"),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      free(),
    );
    expect(
      store.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 27)),
    );
    final next = store.storedSeries("series-1")!;
    expect(next.ending, CalendarRecurrenceEnd.afterCount(7));
    expect(next.title, "Retro");
    expect(
      store.entriesBetween(ny(2026, 12, 1), ny(2027, 6, 30)),
      hasLength(10),
    );
  });

  test("MSS13 a caching store may hold no series, and its series writes fail "
      "as unsupported, while an in-memory store holding none may", () async {
    expect(MemoryCalendarStore<String>().allowsSeries, isTrue);
    final store = CachingCalendarStore<String>(dataSource: _EmptySource());
    expect(store.allowsSeries, isFalse);
    expect(store.storedSeries("standup"), isNull);
    final rules = free();
    await expectLater(
      store.createSeries(standup(), rules),
      throwsA(isA<UnsupportedError>()),
    );
    await expectLater(
      store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: plain(
            "standup@2026-12-14",
            ny(2026, 12, 14, 9),
            ny(2026, 12, 14, 10),
          ),
          scope: CalendarEditScope.all,
        ),
        rules,
      ),
      throwsA(isA<UnsupportedError>()),
    );
    await expectLater(
      store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-14",
          scope: CalendarEditScope.all,
        ),
        rules,
      ),
      throwsA(isA<UnsupportedError>()),
    );
    store.dispose();
  });

  test("MSS14 an all-scoped day move with no rule given moves the rule "
      "through its shiftedBy, own changes following, and a kept ending on a "
      "date moves with it only where no rule is given; a rule that cannot "
      "move fails naming rule, changing nothing", () async {
    final store = suchAStore();
    await ownChanges(store);
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          store,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 15, 9), end: ny(2026, 12, 15, 10)),
        scope: CalendarEditScope.all,
      ),
      free(),
    );
    final shifted = store.storedSeries("standup")!;
    expect(shifted.firstDate, DateTime(2026, 12, 8));
    expect(shifted.rule, mondays.shiftedBy(1));
    expect(
      standupOn(store, 12, 22)!.start,
      atInstantOn(ny(2026, 12, 21, 11), newYork),
    );
    expect(standupOn(store, 12, 29)!.title, "Retro");
    expect(shifted.cancelled, <DateTime>{DateTime(2027, 1, 5)});
    expect(
      standupOn(store, 12, 15)!.start,
      atInstantOn(ny(2026, 12, 15, 9), newYork),
    );

    CalendarSeries<String> ending() {
      return standup().copyWith(
        ending: CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)),
      );
    }

    final kept = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[ending()],
    );
    await kept.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          kept,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 15, 9), end: ny(2026, 12, 15, 10)),
        scope: CalendarEditScope.all,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[1]),
        ),
      ),
      free(),
    );
    expect(
      kept.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 28)),
    );
    expect(standupOn(kept, 12, 22), isNotNull);
    expect(standupOn(kept, 12, 29), isNull);
    final moving = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[ending()],
    );
    await moving.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(
          moving,
          12,
          14,
        )!.copyWith(start: ny(2026, 12, 15, 9), end: ny(2026, 12, 15, 10)),
        scope: CalendarEditScope.all,
      ),
      free(),
    );
    expect(
      moving.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 29)),
    );
    expect(standupOn(moving, 12, 29), isNotNull);

    final monthly = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[
        CalendarSeries<String>(
          id: "rent",
          start: ny(2027, 1, 31, 9),
          end: ny(2027, 1, 31, 10),
          rule: CalendarMonthlyRecurrence(day: 31),
          zone: newYork,
          title: "Rent",
          color: blue,
          payload: "rent",
        ),
      ],
    );
    final held = monthly.storedSeries("rent");
    final first = monthly.storedEntry("rent@2027-01-31")!;
    await expectLater(
      monthly.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: first.copyWith(
            start: ny(2027, 2, 1, 9),
            end: ny(2027, 2, 1, 10),
          ),
          scope: CalendarEditScope.all,
        ),
        free(),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "rule",
        ),
      ),
    );
    expect(identical(monthly.storedSeries("rent"), held), isTrue);
  });

  test("MSS16 createSeries refuses a held series' id and one whose "
      "occurrences' ids a held entry has, changing nothing", () async {
    final store = suchAStore();
    var notified = 0;
    store.addListener(() {
      notified++;
    });
    await expectLater(
      store.createSeries(standup(title: "Again"), free()),
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "series",
        ),
      ),
    );
    expect(store.storedSeries("standup")!.title, "Standup");
    final squatter = plain(
      "retro@2026-12-15",
      ny(2026, 12, 15, 9),
      ny(2026, 12, 15, 10),
    );
    final holder = MemoryCalendarStore<String>(
      zone: newYork,
      entries: <CalendarEntry<String>>[squatter],
    );
    holder.addListener(() {
      notified++;
    });
    await expectLater(
      holder.createSeries(
        CalendarSeries<String>(
          id: "retro",
          start: ny(2026, 12, 8, 9),
          end: ny(2026, 12, 8, 10),
          rule: CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(const <int>[1]),
          ),
          zone: newYork,
          title: "Retro",
          color: blue,
          payload: "retro",
        ),
        free(),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "series",
        ),
      ),
    );
    expect(holder.series, isEmpty);
    expect(holder.storedEntry("retro@2026-12-15"), squatter);
    expect(notified, 0);
  });

  test("MSS17 a detaching edit notifies once, then reports the series, then "
      "the detached entry, and what was reported rebuilds the "
      "store", () async {
    final seed = suchAStore();
    await ownChanges(seed);
    await seed.requestMove(
      standupOn(
        seed,
        12,
        28,
      )!.copyWith(start: ny(2026, 12, 28, 11), end: ny(2026, 12, 28, 12)),
    );
    final events = <String>[];
    final seriesChanges =
        <(CalendarSeries<String>?, CalendarSeries<String>?)>[];
    final entryChanges = <(CalendarEntry<String>?, CalendarEntry<String>?)>[];
    final store = MemoryCalendarStore<String>(
      zone: newYork,
      series: seed.series,
      onChanged: (old, entry) {
        events.add("entry");
        entryChanges.add((old, entry));
      },
      onSeriesChanged: (old, series) {
        events.add("series");
        seriesChanges.add((old, series));
      },
    );
    store.addListener(() {
      events.add("notify");
    });
    final before = store.storedSeries("standup")!;
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 12, 14)!,
        scope: CalendarEditScope.all,
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0]),
          interval: 2,
        ),
      ),
      free(),
    );
    expect(events, <String>["notify", "series", "entry"]);
    expect(seriesChanges, <(CalendarSeries<String>?, CalendarSeries<String>?)>[
      (before, store.storedSeries("standup")),
    ]);
    expect(entryChanges, <(CalendarEntry<String>?, CalendarEntry<String>?)>[
      (null, store.storedEntry("entry-1")),
    ]);
    final rebuilt = MemoryCalendarStore<String>(
      zone: newYork,
      series: <CalendarSeries<String>>[
        for (final (_, series) in seriesChanges) series!,
      ],
      entries: <CalendarEntry<String>>[
        for (final (_, entry) in entryChanges) entry!,
      ],
    );
    expect(
      rebuilt.entriesBetween(ny(2026, 12, 1), ny(2026, 12, 31)),
      store.entriesBetween(ny(2026, 12, 1), ny(2026, 12, 31)),
    );
  });

  test("MSS18 a write that changes no occurrence of a never-ending series, "
      "and one that changes a single occurrence's own field under a booking "
      "window, end their checks", () async {
    final store = suchAStore();
    final refusing = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const UnrestrictedEditPolicy<String>(),
        _RefusesBooking(),
      ]),
    );
    final before = store.storedSeries("standup")!;
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 12, 14)!,
        scope: CalendarEditScope.all,
      ),
      refusing,
    );
    expect(store.storedSeries("standup"), before);
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 1, 11)!,
        scope: CalendarEditScope.thisAndFollowing,
      ),
      refusing,
    );
    expect(
      store.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2027, 1, 10)),
    );
    expect(store.storedSeries("series-1")!.firstDate, DateTime(2027, 1, 11));

    final windowed = suchAStore();
    await windowed.update(
      standupOn(windowed, 12, 28)!.copyWith(title: "Retro"),
    );
    final window = rulesOf(
      CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
        const UnrestrictedEditPolicy<String>(),
        CalendarBookingWindowRule<String>(
          resources: <CalendarResource, CalendarBookingWindow>{
            stylistA: CalendarBookingWindow(horizonDays: 30),
          },
        ),
      ]),
    );
    await windowed.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(windowed, 12, 28)!.copyWith(title: "Standup"),
        scope: CalendarEditScope.all,
      ),
      window,
    );
    expect(windowed.storedSeries("standup")!.changes, isEmpty);
    expect(standupOn(windowed, 12, 28)!.title, "Standup");
  });

  test("MSS19 a split names its new series past every id a held entry names "
      "as an occurrence's, as createSeries does, so each id names one entry "
      "and what the store holds rebuilds it", () async {
    final squatter = plain(
      "series-1@2027-01-11",
      ny(2027, 1, 11, 13),
      ny(2027, 1, 11, 14),
    );
    final store = suchAStore(entries: <CalendarEntry<String>>[squatter]);
    final write = await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: standupOn(store, 1, 11)!.copyWith(
          start: ny(2027, 1, 11, 9, 30),
          end: ny(2027, 1, 11, 10, 30),
        ),
        scope: CalendarEditScope.thisAndFollowing,
      ),
      free(),
    );
    expect(
      <String?>[for (final series in write.series) series.id],
      <String>["standup", "series-2"],
    );
    expect(
      store.storedEntry("series-2@2027-01-11")!.start,
      atInstantOn(ny(2027, 1, 11, 9, 30), newYork),
    );
    final ids = idsOf(store.entriesBetween(ny(2027, 1, 11), ny(2027, 1, 12)));
    expect(ids.toSet(), hasLength(ids.length));
    expect(
      ids,
      unorderedEquals(<String>["series-2@2027-01-11", "series-1@2027-01-11"]),
    );
    final rebuilt = MemoryCalendarStore<String>(
      zone: newYork,
      series: store.series,
      entries: store.entries,
    );
    expect(
      rebuilt.entriesBetween(ny(2027, 1, 1), ny(2027, 1, 31)),
      store.entriesBetween(ny(2027, 1, 1), ny(2027, 1, 31)),
    );
  });

  test("MSS20 a delete's write reports a series it removes whole in removed, "
      "as held before, and one it ends in series; a delete names its id, "
      "refusing an empty one, and the store names the delete for an id of "
      "no occurrence", () async {
    final store = suchAStore();
    final held = store.storedSeries("standup")!;
    final removing = await store.deleteOccurrences(
      CalendarOccurrenceDelete(
        id: "standup@2026-12-07",
        scope: CalendarEditScope.all,
      ),
      free(),
    );
    expect(removing.removed, <CalendarSeries<String>>[held]);
    expect(removing.series, isEmpty);

    final ending = suchAStore();
    final ended = await ending.deleteOccurrences(
      CalendarOccurrenceDelete(
        id: "standup@2026-12-21",
        scope: CalendarEditScope.thisAndFollowing,
      ),
      free(),
    );
    expect(ended.series, <CalendarSeries<String>>[
      ending.storedSeries("standup")!,
    ]);
    expect(ended.removed, isEmpty);

    Matcher naming(String name) {
      return throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          name,
        ),
      );
    }

    await expectLater(
      ending.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "retro@2026-12-21",
          scope: CalendarEditScope.all,
        ),
        free(),
      ),
      naming("delete"),
    );
    expect(() {
      CalendarOccurrenceDelete(id: "", scope: CalendarEditScope.all);
    }, naming("id"));
    expect(
      CalendarOccurrenceDelete(
        id: "standup@2026-12-21",
        scope: CalendarEditScope.thisAndFollowing,
      ).toString(),
      "CalendarOccurrenceDelete(standup@2026-12-21, thisAndFollowing)",
    );
  });

  test("MSS21 a this-and-following edit of a counted series counts the dates "
      "before the edited one through its rule's count, once, examining as "
      "many periods at its 500th occurrence as at its 4th", () async {
    final periods = <int>[];
    for (final (:occurrence, :left) in const <({int occurrence, int left})>[
      (occurrence: 4, left: 997),
      (occurrence: 500, left: 501),
    ]) {
      final rule = CountingMondays();
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[
          standup().copyWith(
            rule: rule,
            ending: CalendarRecurrenceEnd.afterCount(1000),
          ),
        ],
      );
      final date = DateTime(2026, 12, 7 + 7 * (occurrence - 1));
      final shown = store.storedEntry(
        CalendarOccurrenceKey(seriesId: "standup", date: date).entryId,
      )!;
      await store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: shown.copyWith(title: "Retro"),
          scope: CalendarEditScope.thisAndFollowing,
        ),
        free(),
      );
      expect(rule.counts, hasLength(1), reason: "$occurrence");
      expect(
        rule.counts.single.day,
        CalendarDates.dayNumber(date),
        reason: "$occurrence",
      );
      periods.add(rule.counts.single.periods);
      expect(
        store.storedSeries("series-1")!.ending,
        CalendarRecurrenceEnd.afterCount(left),
      );
    }
    expect(periods, <int>[2, 2]);
  });

  group("MSS22 a booked read files, over its days' blocks, only the series "
      "an occurrence of which may book one of its resources", () {
    /// A weekly series [id] on Mondays 09:00 New York from 2026-12-07,
    /// booked on [resources], with [changes].
    CalendarSeries<String> mondaysOn(
      String id,
      Set<CalendarResource> resources, {
      Map<DateTime, CalendarOccurrenceChange<String>>? changes,
    }) {
      return standup().copyWith(
        id: id,
        title: id,
        payload: id,
        resources: resources,
        changes: changes,
      );
    }

    /// "s1" on A, "s2" on B, "s3" on A and B, and "s4" on A, whose own
    /// change books its 2026-12-14 occurrence on room c.
    List<CalendarSeries<String>> fourSeries() {
      return <CalendarSeries<String>>[
        mondaysOn("s1", <CalendarResource>{stylistA}),
        mondaysOn("s2", <CalendarResource>{stylistB}),
        mondaysOn("s3", <CalendarResource>{stylistA, stylistB}),
        mondaysOn(
          "s4",
          <CalendarResource>{stylistA},
          changes: <DateTime, CalendarOccurrenceChange<String>>{
            DateTime(2026, 12, 14): CalendarOccurrenceChange<String>(
              resources: <CalendarResource>{Room("c")},
            ),
          },
        ),
      ];
    }

    /// The booked ids of [store] on [resources] over 2026-12-14 to
    /// 2026-12-21 New York, days 20801 to 20807 of block 650, and the rise
    /// of `debugOccurrenceBuildCount` the read makes.
    (List<String>, int) readOf(
      CalendarStore<String> store,
      Set<CalendarResource> resources,
    ) {
      final builds = debugOccurrenceBuildCount;
      final ids = bookedIds(
        store,
        resources,
        ny(2026, 12, 14),
        ny(2026, 12, 21),
      );
      return (ids, debugOccurrenceBuildCount - builds);
    }

    /// The rise of a read of [resources] of a fresh store holding [series]
    /// alone.
    int referenceBuilds(
      List<CalendarSeries<String>> series,
      Set<CalendarResource> resources,
    ) {
      return readOf(
        MemoryCalendarStore<String>(zone: newYork, series: series),
        resources,
      ).$2;
    }

    test("each read expands the series of its resources' sets, an own "
        "change's resource included, and a write keeps them", () async {
      final [s1, s2, s3, s4] = fourSeries();
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[s1, s2, s3, s4],
      );

      final room = <CalendarResource>{const Room("c")};
      final blocks = debugSeriesBlockFileCount;
      var (ids, builds) = readOf(store, room);
      expect(ids, <String>["s4@2026-12-14"]);
      expect(debugSeriesBlockFileCount - blocks, 1);
      final roomBuilds = referenceBuilds(<CalendarSeries<String>>[s4], room);
      // Setup sanity: a reference read builds the occurrences it files.
      expect(roomBuilds, greaterThan(0));
      expect(builds, roomBuilds);

      final onA = <CalendarResource>{stylistA};
      final onB = <CalendarResource>{stylistB};
      (ids, builds) = readOf(store, onA);
      expect(ids, <String>["s1@2026-12-14", "s3@2026-12-14"]);
      expect(
        builds,
        referenceBuilds(<CalendarSeries<String>>[s1, s3, s4], onA),
      );
      (ids, builds) = readOf(store, onB);
      expect(ids, <String>["s2@2026-12-14", "s3@2026-12-14"]);
      expect(builds, referenceBuilds(<CalendarSeries<String>>[s2, s3], onB));

      await store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: store
              .storedEntry("s2@2026-12-14")!
              .copyWith(resources: <CalendarResource>{stylistA}),
          scope: CalendarEditScope.all,
        ),
        free(),
      );
      // Setup sanity: the write changes s2 in place under its id.
      expect(store.storedSeries("s2")!.resources, <CalendarResource>{stylistA});
      (ids, builds) = readOf(store, onA);
      expect(ids, <String>["s1@2026-12-14", "s2@2026-12-14", "s3@2026-12-14"]);
      expect(builds, 0);
      (ids, builds) = readOf(store, onB);
      expect(ids, <String>["s3@2026-12-14"]);

      final fresh = MemoryCalendarStore<String>(
        zone: newYork,
        series: store.series,
      );
      expect(
        store.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 21)),
        fresh.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 21)),
      );
    });

    test("a zone change and a series set drop the booked filings, so the "
        "same read answers as a fresh store's", () {
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: fourSeries(),
      );
      final onA = <CalendarResource>{stylistA};
      expect(readOf(store, onA).$1, <String>["s1@2026-12-14", "s3@2026-12-14"]);

      store.zone = tokyo;
      final inTokyo = MemoryCalendarStore<String>(
        zone: tokyo,
        series: fourSeries(),
      );
      final tokyoIds = readOf(inTokyo, onA).$1;
      // Setup sanity: the read answers occurrences on the new clock.
      expect(tokyoIds, isNotEmpty);
      expect(readOf(store, onA).$1, tokyoIds);

      store.series = <CalendarSeries<String>>[
        mondaysOn("s5", <CalendarResource>{stylistA}),
        ...fourSeries(),
      ];
      final replaced = MemoryCalendarStore<String>(
        zone: tokyo,
        series: store.series,
      );
      final replacedIds = readOf(replaced, onA).$1;
      expect(replacedIds, contains("s5@2026-12-14"));
      expect(readOf(store, onA).$1, replacedIds);
    });

    test("a rule's throw while a booked read files leaves its blocks "
        "unfiled, and the read again files them", () {
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[
          mondaysOn("flaky", <CalendarResource>{
            stylistA,
          }).copyWith(rule: const FlakyWeekly()),
        ],
      );
      final blocks = debugSeriesBlockFileCount;
      FlakyWeekly.throwsNext = true;
      expect(() {
        readOf(store, <CalendarResource>{stylistA});
      }, throwsA(isA<RuleFailure>()));
      expect(debugSeriesBlockFileCount, blocks);
      expect(readOf(store, <CalendarResource>{stylistA}).$1, <String>[
        "flaky@2026-12-14",
      ]);
      expect(debugSeriesBlockFileCount - blocks, 1);
    });

    test("a booked read whose visit reads another resource over the same "
        "days visits what a fresh store's does", () {
      /// The ids a booked read of A visits in [store], in order, the first
      /// visit's callback calling [nested].
      List<String> visitedOnA(
        MemoryCalendarStore<String> store, [
        void Function()? nested,
      ]) {
        final visited = <String>[];
        store.visitBooked(
          <CalendarResource>{stylistA},
          ny(2026, 12, 14),
          ny(2026, 12, 21),
          (entry) {
            if (visited.isEmpty) {
              nested?.call();
            }
            visited.add(entry.id!);
            return false;
          },
        );
        return visited;
      }

      // "s3", on A and B, comes first, so the nested read of B reaches the
      // occurrence the outer read visits first.
      List<CalendarSeries<String>> held() {
        final [s1, s2, s3, s4] = fourSeries();
        return <CalendarSeries<String>>[s3, s1, s4, s2];
      }

      final store = MemoryCalendarStore<String>(zone: newYork, series: held());
      List<String>? inner;
      final outer = visitedOnA(store, () {
        inner = bookedIds(
          store,
          <CalendarResource>{stylistB},
          ny(2026, 12, 14),
          ny(2026, 12, 21),
        );
      });
      final fresh = visitedOnA(
        MemoryCalendarStore<String>(zone: newYork, series: held()),
      );
      expect(fresh, <String>["s3@2026-12-14", "s1@2026-12-14"]);
      expect(outer, fresh);
      expect(inner, <String>["s2@2026-12-14", "s3@2026-12-14"]);
    });

    test("a booked read neither expands nor throws for a series booking "
        "none of its resources, while a range read still throws", () {
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[
          mondaysOn("s1", <CalendarResource>{stylistA}),
          mondaysOn("flaky", <CalendarResource>{
            stylistB,
          }).copyWith(rule: const FlakyWeekly()),
        ],
      );
      FlakyWeekly.throwsNext = true;
      expect(readOf(store, <CalendarResource>{stylistA}).$1, <String>[
        "s1@2026-12-14",
      ]);
      expect(() {
        store.entriesBetween(ny(2026, 12, 14), ny(2026, 12, 21));
      }, throwsA(isA<RuleFailure>()));
    });

    test("a read of two resources expands a series booking both once", () {
      final both = mondaysOn("s3", <CalendarResource>{stylistA, stylistB});
      final store = MemoryCalendarStore<String>(
        zone: newYork,
        series: <CalendarSeries<String>>[both],
      );
      final (ids, builds) = readOf(store, <CalendarResource>{
        stylistA,
        stylistB,
      });
      // Setup sanity: the read finds the series' occurrence in its days.
      expect(ids, <String>["s3@2026-12-14"]);
      expect(
        builds,
        referenceBuilds(<CalendarSeries<String>>[
          both,
        ], <CalendarResource>{stylistA}),
      );
    });
  });
}

/// A data source with no entry, which takes no write.
final class _EmptySource implements CalendarDataSource<String> {
  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    return SynchronousFuture<List<CalendarEntry<String>>>(
      <CalendarEntry<String>>[],
    );
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError();
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError();
  }
}

/// A booking rule refusing every timed change it is asked of, over the
/// change's own times.
final class _RefusesBooking extends CalendarBookingRule<String> {
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<String> ask) {
    return CalendarBookingRange(
      start: ask.candidate.start,
      end: ask.candidate.end,
    );
  }

  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<String> ask,
    CalendarBookedEntries<String> booked,
  ) {
    return const CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[CalendarScheduleLocked()],
    );
  }
}
