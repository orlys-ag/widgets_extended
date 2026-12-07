/// The in-memory store holding series: its reads answering each occurrence
/// as an entry beside its entries, its writes of one occurrence, its
/// refusal of an entry of an occurrence's id, the cost of its reads, the
/// clock of the series it holds, its reports and its notifies.
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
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
      "store's clock across that store's zone change", () {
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
}
