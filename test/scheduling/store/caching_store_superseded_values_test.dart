/// The values a caching store's reads replace over a series source: a read
/// costs the same expansion whatever is in flight, a superseding change
/// works out none of the value it ends, and a read or a write sent before a
/// replacement still finds what the replaced values set on the ids it
/// compares.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugSupersededReplayCount;

import '../zones.dart';
import 'series_source_doubles.dart';

/// CSL9's daily series `d`, titled [title], cancelling [cancelled], naming
/// [zone] where given, and on [rule] from [first] where given, from
/// `weekly`'s first date otherwise.
CalendarSeries<String> d({
  String title = "d",
  Iterable<DateTime> cancelled = const <DateTime>[],
  tz.Location? zone,
  CalendarRecurrenceRule? rule,
  DateTime? first,
}) {
  return weekly(
    id: "d",
    title: title,
    rule: rule ?? CalendarDailyRecurrence(),
    cancelled: cancelled,
    zone: zone,
    first: first,
  );
}

/// CSL9's plain entry under the id of `d`'s occurrence of 2026-12-08, on
/// 2026-12-22.
final CalendarEntry<String> plain = timedEntry(
  "d@2026-12-08",
  ny(2026, 12, 22, 10),
  ny(2026, 12, 22, 11),
);

/// A rule making every seventh day from the first, as [ThrowsPastRule]
/// does, whose `firstDayFrom` throws a [StateError] asked from the day
/// numbered [day] and from no other.
final class ThrowsOnDayRule extends CalendarRecurrenceRule {
  const ThrowsOnDayRule(this.day);

  final int day;

  @override
  int? firstDayFrom(int first, int from) {
    if (from == day) {
      throw StateError("ThrowsOnDayRule asked from its day");
    }
    final asked = from < first ? first : from;
    final offset = (asked - first) % 7;
    return offset == 0 ? asked : asked + 7 - offset;
  }
}

/// Asia/Tokyo.
tz.Location get tokyo {
  return tz.getLocation("Asia/Tokyo");
}

/// The ids [store] shows on [day].
List<String> idsOn(CachingCalendarStore<String> store, DateTime day) {
  return <String>[for (final shown in store.entriesOn(day)) shown.id];
}

/// The ids and titles [store] shows on [day].
List<String> titledOn(CachingCalendarStore<String> store, DateTime day) {
  return <String>[
    for (final shown in store.entriesOn(day))
      "${shown.id} ${shown.entry.title}",
  ];
}

/// A store in [zone], New York by default, over a source the test answers
/// by hand.
({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) byHand({
  tz.Location? zone,
}) {
  final source = HeldZonedSeriesSource();
  return (source: source, store: seriesStoreOf(source, zone: zone));
}

/// The reads of [source] still held, in the order they were sent.
List<HeldRead> openReadsOf(HeldZonedSeriesSource source) {
  return <HeldRead>[
    for (final read in heldReadsOf(source))
      if (!read.entries.completer.isCompleted) read,
  ];
}

/// Sends a prefetch of [first] to [last] and answers it with [series] and
/// [entries], then lets the answer run.
Future<void> readOf(
  ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
  DateTime first,
  DateTime last, {
  List<CalendarSeries<String>> series = const <CalendarSeries<String>>[],
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
}) async {
  final sent = heldReadsOf(one.source).length;
  one.store.prefetch(first, last);
  expect(heldReadsOf(one.source), hasLength(sent + 1));
  lastRead(one.source).answer(series: series, entries: entries);
  await settle();
}

/// Changes [one]'s store to [zone] with its re-reads failing within the
/// call.
void zoneOffline(
  ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
  tz.Location zone,
) {
  one.source.readErrorOf = (read) {
    return StateError("offline");
  };
  one.store.zone = zone;
  one.source.readErrorOf = (read) {
    return null;
  };
}

/// R3 (g)'s series `x`, naming New York, weekly from 2026-12-12 at 23:30
/// for 90 minutes, titled [title], on [ThrowsPastRule] of [lastDay].
CalendarSeries<String> xOf(
  String title,
  DateTime lastDay, {
  Iterable<DateTime> cancelled = const <DateTime>[],
}) {
  return weekly(
    id: "x",
    first: date(2026, 12, 12),
    hour: 23,
    minute: 30,
    lengthMinutes: 90,
    title: title,
    rule: ThrowsPastRule(CalendarDates.dayNumber(lastDay)),
    cancelled: cancelled,
  );
}

/// R3 (g)'s store in Los Angeles, holding `x` titled "A" read on
/// 2026-12-12 to 2026-12-19, then changed to New York with its re-reads
/// failing, so 2026-12-12 and 2026-12-20, New York, are open and unread.
Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
storeOfX() async {
  final one = byHand(zone: losAngeles);
  await readOf(
    one,
    date(2026, 12, 12),
    date(2026, 12, 19),
    series: <CalendarSeries<String>>[xOf("A", date(2030, 1, 1))],
  );
  zoneOffline(one, newYork);
  expect(one.store.isRead(date(2026, 12, 12)), isFalse);
  expect(one.store.isRead(date(2026, 12, 13)), isTrue);
  return one;
}

/// R10's store: [storeOfX]'s, then a read of 2026-11-01 to 2026-11-07
/// answering `x` titled "G" on [ThrowsPastRule] of 2026-12-13, owed over
/// blocks 649 and 650, then changed to Los Angeles with nothing in flight,
/// its re-reads held, or failing within the call where [offline].
Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
storeCarryingG({bool offline = false}) async {
  final one = await storeOfX();
  await readOf(
    one,
    date(2026, 11, 1),
    date(2026, 11, 7),
    series: <CalendarSeries<String>>[xOf("G", date(2026, 12, 13))],
  );
  expect(openReadsOf(one.source), isEmpty);
  if (offline) {
    zoneOffline(one, losAngeles);
  } else {
    one.store.zone = losAngeles;
    expect(openReadsOf(one.source), isNotEmpty);
  }
  return one;
}

/// The rules of [UnrestrictedEditPolicy] in all-day hours on a slot of 15
/// minutes, at 2026-12-20 12:00 New York, today 2026-12-20, over a horizon
/// of one day.
CalendarSeriesRules<String> get rulesOfDecember20 {
  return CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: const UnrestrictedEditPolicy<String>(),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: CalendarNow(time: ny(2026, 12, 20, 12), today: date(2026, 12, 20)),
    horizonDays: 1,
  );
}

void main() {
  ensureZones();

  group("R1 CSV1 a call in flight adds nothing to a read's cost", () {
    for (final held in <String>["read", "create", "series write"]) {
      test("with a $held held", () async {
        final late = TenSeries(freshRules: true);
        final reference = TenSeries(freshRules: true);
        final lateStore = late.held();
        final referenceStore = reference.held();
        final n = timedEntry("n", ny(2027, 1, 13, 10), ny(2027, 1, 13, 11));
        final x = weekly(
          id: "x",
          first: date(2027, 1, 14),
          rule: CalendarDailyRecurrence(),
          ending: CalendarRecurrenceEnd.afterCount(1),
        );
        Future<Object?>? write;
        switch (held) {
          case "read":
            late.source.answersNow = false;
            lateStore.prefetch(date(2028, 1, 3), date(2028, 1, 3));
            late.source.answersNow = true;
          case "create":
            late.source.holdsWrites = true;
            write = lateStore.create(
              timedEntry(null, ny(2027, 1, 13, 10), ny(2027, 1, 13, 11)),
            );
          default:
            late.source.holdsSeriesWrites = true;
            write = lateStore.createSeries(
              x,
              rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
            );
        }
        await settle();
        switch (held) {
          case "read":
            expect(<int>[
              for (final read in heldReadsOf(late.source)) read.first,
            ], <int>[CalendarDates.dayNumber(date(2028, 1, 3))]);
          case "create":
            expect(late.source.heldWrites, hasLength(1));
          default:
            expect(late.source.heldSeriesWrites, hasLength(1));
        }
        final lateRises = <int>[];
        final referenceRises = <int>[];
        for (var i = 0; i < 300; i++) {
          final day = dayOf(block651 + 1 + i);
          var before = debugOccurrenceBuildCount;
          lateStore.prefetch(day, day);
          lateRises.add(debugOccurrenceBuildCount - before);
          before = debugOccurrenceBuildCount;
          referenceStore.prefetch(day, day);
          referenceRises.add(debugOccurrenceBuildCount - before);
        }
        switch (held) {
          case "read":
            heldReadsOf(late.source).single.answer(series: late.answered);
          case "create":
            late.source.heldWrites.single.complete(n);
          default:
            late.source.heldSeriesWrites.single.complete(
              late.source.seriesWrites.single,
            );
        }
        await settle();
        await write;
        for (var i = 0; i < 10; i++) {
          expect(lateStore.storedSeries("s$i"), late.answered[i]);
        }
        expect(
          lateStore.storedEntry("s0@2027-01-15"),
          late.answered[0].occurrenceOn(date(2027, 1, 15))!.onClockOf(newYork),
        );
        switch (held) {
          case "create":
            expect(lateStore.storedEntry("n"), n);
          case "series write":
            expect(
              lateStore.storedSeries("x"),
              late.source.seriesWrites.single.series.single,
            );
        }
        for (final day in <int>[
          for (var day = block651 - 60; day <= block651 + 300; day++) day,
          if (held == "read") CalendarDates.dayNumber(date(2028, 1, 3)),
        ]) {
          final iso = CalendarDates.isoDate(dayOf(day));
          expect(
            <String>{
              for (final shown in lateStore.entriesOn(dayOf(day)))
                "${shown.id} ${shown.entry.title} ${shown.entry.payload}",
            },
            <String>{
              for (var i = 0; i < 10; i++) "s$i@$iso s$i 0",
              if (held == "create" && iso == "2027-01-13") "n n n",
              if (held == "series write" && iso == "2027-01-14")
                "x@2027-01-14 x x",
            },
            reason: iso,
          );
        }
        final reads = <int>[
          for (var i = 0; i < 10; i++) i,
          for (var i = 100; i < 110; i++) i,
          for (var i = 290; i < 300; i++) i,
        ];
        expect(
          <int>[for (final i in reads) lateRises[i]],
          <int>[for (final i in reads) referenceRises[i]],
        );
      }, skip: true);
    }
  });

  group("R2 CSV2 a superseding change works out nothing with nothing in "
      "flight", () {
    /// The rise of [debugOccurrenceBuildCount] across [change].
    int riseOf(void Function() change) {
      final before = debugOccurrenceBuildCount;
      change();
      return debugOccurrenceBuildCount - before;
    }

    /// The ids and payloads [store] shows on each of the [n] days before
    /// block 651 and on block 651's first day, and the titles of those of
    /// the series `s0` where [s0Only], or of every one.
    List<String> shownOver(
      CachingCalendarStore<String> store,
      int n, {
      bool titles = false,
      bool s0Only = true,
    }) {
      return <String>[
        for (var day = block651 - n; day <= block651; day++)
          for (final shown in store.entriesOn(dayOf(day)))
            "${shown.id} ${shown.entry.payload}"
                "${titles && (!s0Only || shown.id.startsWith("s0@")) ? " ${shown.entry.title}" : ""}",
      ];
    }

    for (final change in <String>["removal", "put", "answer", "zone"]) {
      test("a $change", () async {
        final extras = <int>[];
        for (final n in <int>[60, 600, 1800]) {
          final owingChanges =
              StreamController<CalendarSourceChange<String>>.broadcast(
                sync: true,
              );
          final otherChanges =
              StreamController<CalendarSourceChange<String>>.broadcast(
                sync: true,
              );
          addTearDown(owingChanges.close);
          addTearDown(otherChanges.close);
          final owing = change == "zone"
              ? TenSeries(freshRules: true)
              : TenSeries(freshRules: true, keptFrom: 3);
          final other = TenSeries(freshRules: true, keptFrom: 2);
          final owingStore = owing.held(n, owingChanges.stream);
          final otherStore = other.held(n, otherChanges.stream);
          int across(
            TenSeries ten,
            CachingCalendarStore<String> store,
            StreamController<CalendarSourceChange<String>> changes,
          ) {
            switch (change) {
              case "removal":
                return riseOf(() {
                  changes.add(const CalendarSeriesRemoved<String>("s0"));
                });
              case "put":
                return riseOf(() {
                  changes.add(
                    CalendarSeriesPut<String>(
                      weekly(
                        id: "s0",
                        first: date(2020, 1, 1),
                        title: "P",
                        // ignore: prefer_const_constructors
                        rule: OpaqueDaily(),
                      ).copyWith(payload: "0"),
                    ),
                  );
                });
              case "answer":
                final stored = store.storedEntry("s0@2027-01-14")!;
                return riseOf(() {
                  unawaited(
                    store.updateOccurrences(
                      CalendarOccurrenceEdit<String>(
                        entry: stored.copyWith(title: "W"),
                        scope: CalendarEditScope.all,
                      ),
                      rulesOfDecember20,
                    ),
                  );
                });
              default:
                if (identical(ten, owing)) {
                  ten.title = "Z";
                }
                return riseOf(() {
                  store.zone = losAngeles;
                });
            }
          }

          final owingRise = across(owing, owingStore, owingChanges);
          final otherRise = across(other, otherStore, otherChanges);
          await settle();
          extras.add(owingRise - otherRise);
          if (change == "zone") {
            final shown = <String>[
              for (var day = block651 - n - 1; day <= block651; day++)
                for (final one in owingStore.entriesOn(dayOf(day)))
                  one.entry.title,
            ];
            expect(shown, isNotEmpty, reason: "$n");
            expect(shown, everyElement("Z"), reason: "$n");
            expect(
              <String>[
                for (var day = block651 - n - 1; day <= block651; day++)
                  for (final one in owingStore.entriesOn(dayOf(day)))
                    "${one.id} ${one.entry.payload}",
              ],
              <String>[
                for (var day = block651 - n - 1; day <= block651; day++)
                  for (final one in otherStore.entriesOn(dayOf(day)))
                    "${one.id} ${one.entry.payload}",
              ],
              reason: "$n",
            );
            continue;
          }
          expect(
            shownOver(owingStore, n, titles: true),
            shownOver(otherStore, n, titles: true),
            reason: "$n",
          );
          final titles = <String>{
            for (var day = block651 - n; day <= block651; day++)
              for (final one in owingStore.entriesOn(dayOf(day)))
                if (one.id.startsWith("s0@")) one.entry.title,
          };
          switch (change) {
            case "removal":
              expect(titles, isEmpty, reason: "$n");
            case "put":
              expect(titles, <String>{"P"}, reason: "$n");
            default:
              expect(titles, <String>{"W"}, reason: "$n");
          }
        }
        expect(extras, <int>[extras.first, extras.first, extras.first]);
      }, skip: true);
    }
  });

  test("R5 a replaced value reports no throw while an earlier call is in "
      "flight", () async {
    final errors = recordReportedErrors();
    var series = standup;
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source)
      ..show(date(2027, 1, 18), date(2027, 1, 24))
      ..prefetch(date(2027, 1, 25), date(2027, 1, 31))
      ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
    await settle();
    source.answersNow = false;
    store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
    source.answersNow = true;
    expect(heldReadsOf(source), hasLength(1));
    series = weekly(
      title: "V1",
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2027, 1, 1))),
    );
    var reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 16), date(2026, 11, 22));
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
    series = weekly(title: "V2");
    reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
    expect(titledOn(store, date(2027, 1, 18)), <String>[
      "standup@2027-01-18 V2",
    ]);
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
  }, skip: true);

  group("R6 a plain entry under a replaced value's id stays shown", () {
    for (final held in <String>["a read", "an update"]) {
      test("with $held held", () async {
        final source = HeldZonedSeriesSource();
        final store = seriesStoreOf(source);
        final p = timedEntry(
          "d@2026-12-08",
          ny(2026, 12, 9, 10),
          ny(2026, 12, 9, 11),
        );
        store.prefetch(date(2026, 12, 7), date(2026, 12, 13));
        lastRead(source).answer(
          entries: <CalendarEntry<String>>[p],
          series: <CalendarSeries<String>>[
            d(cancelled: <DateTime>[date(2026, 12, 8)]),
          ],
        );
        await settle();
        Future<CalendarEntry<String>>? update;
        if (held == "a read") {
          store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
        } else {
          source.holdsWrites = true;
          update = store.update(p.copyWith(title: "P2"));
        }
        await settle();
        store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
        lastRead(source).answer(series: <CalendarSeries<String>>[d()]);
        await settle();
        store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
        lastRead(source).answer(
          series: <CalendarSeries<String>>[
            d(title: "B", cancelled: <DateTime>[date(2026, 12, 8)]),
          ],
        );
        await settle();
        if (held == "a read") {
          expect(<int>[
            for (final read in openReadsOf(source)) read.first,
          ], <int>[CalendarDates.dayNumber(date(2027, 3, 1))]);
        } else {
          expect(source.heldWrites, hasLength(1));
          expect(source.heldWrites.single.isCompleted, isFalse);
        }
        final shown = store.entriesOn(date(2026, 12, 9));
        expect(store.storedEntry("d@2026-12-08"), p);
        expect(<CalendarEntry<String>>[
          for (final one in shown)
            if (one.id == "d@2026-12-08") one.entry,
        ], <CalendarEntry<String>>[p]);
        if (update != null) {
          source.heldWrites.single.complete(source.replaced.single);
          await settle();
          await update;
          expect(store.storedEntry("d@2026-12-08")?.title, "P2");
          expect(store.storedEntry("d@2026-12-08"), source.replaced.single);
        }
      }, skip: true);
    }
  });

  group("R8 a put the store refuses, or a series write's answer that fails "
      "its validation, leaves the owed value to the first read of its "
      "block", () {
    for (final change in <String>["refused put", "failed answer"]) {
      test("a $change", () async {
        var answer = <CalendarSeries<String>>[standup];
        final one = Watched(() {
          return answer;
        });
        one.store
          ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
          ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
        answer = <CalendarSeries<String>>[
          weekly(
            title: "B",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
          ),
        ];
        one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
        final errors = recordReportedErrors();
        if (change == "refused put") {
          one.changes.add(
            CalendarSeriesPut<String>(
              weekly(title: "P", rule: const BackwardRule()),
            ),
          );
        } else {
          one.source.answerOf = (write) {
            return CalendarZonedSeriesSourceWrite<String>(
              series: <CalendarSeries<String>>[
                weekly(title: "W", rule: const BackwardRule()),
              ],
              removed: write.removed,
              detached: write.detached,
            );
          };
          await expectLater(
            one.store.updateOccurrences(
              CalendarOccurrenceEdit<String>(
                entry: timedEntry(
                  "standup@2026-12-07",
                  ny(2026, 12, 7, 9),
                  ny(2026, 12, 7, 10),
                ).copyWith(title: "W"),
                scope: CalendarEditScope.all,
                rule: mondays,
              ),
              rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
            ),
            throwsA(isA<StateError>()),
          );
        }
        expect(errors, isEmpty);
        final shown = idsOn(one.store, date(2026, 12, 21));
        expect(errors.whereType<StateError>(), hasLength(1));
        expect(errors, hasLength(1));
        expect(
          shown.where((id) {
            return id.startsWith("standup@");
          }),
          isEmpty,
        );
      }, skip: true);
    }
  });

  test("R9 a zone change past a date skipped far from the held days carries "
      "the owed value", () async {
    final apia = tz.getLocation("Pacific/Apia");
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    store.prefetch(date(2011, 6, 1), date(2011, 6, 7));
    lastRead(source).answer();
    await settle();
    store.prefetch(date(2026, 12, 7), date(2026, 12, 12));
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer(
      series: <CalendarSeries<String>>[weekly(title: "B")],
    );
    await settle();
    for (final instant in <tz.TZDateTime>[
      ny(2011, 6, 1),
      ny(2011, 6, 8),
      ny(2026, 12, 7),
      ny(2026, 12, 21),
    ]) {
      expect(
        apia.timeZone(instant.millisecondsSinceEpoch).offset.inMilliseconds %
            Duration.millisecondsPerMinute,
        0,
        reason: "$instant",
      );
    }
    final builds = debugOccurrenceBuildCount;
    store.zone = apia;
    expect(debugOccurrenceBuildCount - builds, 0);
    expect(titledOn(store, date(2026, 12, 8)), <String>[
      "standup@2026-12-07 B",
    ]);
  }, skip: true);

  test("R11 an owed value's throw over a block that only an earlier value's "
      "edge occurrence reaches is reported at the first read of that "
      "block", () async {
    CalendarSeries<String> night(
      String title, {
      int hour = 22,
      int lengthMinutes = 240,
      CalendarRecurrenceRule? rule,
      Iterable<DateTime> cancelled = const <DateTime>[],
    }) {
      return weekly(
        id: "night",
        first: date(2026, 12, 2),
        hour: hour,
        lengthMinutes: lengthMinutes,
        title: title,
        rule:
            rule ?? ThrowsPastRule(CalendarDates.dayNumber(date(2030, 1, 1))),
        cancelled: cancelled,
      );
    }

    final errors = recordReportedErrors();
    var series = night("A", cancelled: <DateTime>[date(2027, 1, 13)]);
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source)
      ..prefetch(date(2027, 1, 14), date(2027, 1, 31));
    await settle();
    source.answersNow = false;
    store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
    source.answersNow = true;
    await settle();
    expect(heldReadsOf(source), hasLength(1));
    series = night("E");
    store.prefetch(date(2026, 11, 2), date(2026, 11, 8));
    await settle();
    series = night(
      "O",
      hour: 9,
      lengthMinutes: 60,
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2027, 1, 20))),
    );
    store.prefetch(date(2026, 11, 16), date(2026, 11, 22));
    await settle();
    store.prefetch(date(2027, 1, 7), date(2027, 1, 13));
    await settle();
    expect(errors, isEmpty);
    store.entriesOn(date(2027, 1, 25));
    expect(errors.whereType<StateError>(), hasLength(1));
  }, skip: true);

  group("R3 CSV3 comparisons against replaced values", () {
    final week1 = d(cancelled: <DateTime>[date(2026, 12, 8)]);
    final making = <CalendarSeries<String>>[
      d(title: "V1"),
      d(title: "V2", cancelled: <DateTime>[date(2026, 12, 8)]),
      d(title: "V3"),
      d(title: "V4", cancelled: <DateTime>[date(2026, 12, 8)]),
    ];

    /// The owing reads of block 650, each answering one of [values].
    Future<void> owe(
      ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
      List<CalendarSeries<String>> values,
    ) async {
      final weeks = <(DateTime, DateTime)>[
        (date(2026, 12, 14), date(2026, 12, 20)),
        (date(2026, 12, 28), date(2027, 1, 3)),
        (date(2027, 1, 4), date(2027, 1, 10)),
        (date(2027, 1, 11), date(2027, 1, 13)),
      ];
      for (var i = 0; i < values.length; i++) {
        await readOf(
          one,
          weeks[i].$1,
          weeks[i].$2,
          series: <CalendarSeries<String>>[values[i]],
        );
      }
    }

    /// Week 1 read with [week1], then the read of 2026-12-21 to 2026-12-27
    /// sent and held.
    Future<
      ({
        ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
        one,
        HeldRead held,
      })
    >
    heldRead() async {
      final one = byHand();
      await readOf(
        one,
        date(2026, 12, 7),
        date(2026, 12, 13),
        series: <CalendarSeries<String>>[week1],
      );
      one.store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      return (one: one, held: lastRead(one.source));
    }

    /// Week 1 and 2026-12-21 to 2026-12-27 read with [week1], the second
    /// with [plain], then an update of [plain] held, and a read of
    /// 2026-12-21 to 2026-12-27 sent after it that leaves [plain] out.
    Future<
      ({
        ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
        one,
        Future<CalendarEntry<String>> update,
      })
    >
    heldUpdate() async {
      final one = byHand();
      await readOf(
        one,
        date(2026, 12, 7),
        date(2026, 12, 13),
        series: <CalendarSeries<String>>[week1],
      );
      await readOf(
        one,
        date(2026, 12, 21),
        date(2026, 12, 27),
        series: <CalendarSeries<String>>[week1],
        entries: <CalendarEntry<String>>[plain],
      );
      one.source.holdsWrites = true;
      final update = one.store.update(plain.copyWith(title: "P2"));
      unawaited(update.then((_) {}, onError: (Object error) {}));
      await settle();
      expect(one.source.heldWrites, hasLength(1));
      one.store.invalidate(date(2026, 12, 21), date(2026, 12, 27));
      await readOf(
        one,
        date(2026, 12, 21),
        date(2026, 12, 27),
        series: <CalendarSeries<String>>[week1],
      );
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      return (one: one, update: update);
    }

    /// Expects [store] to hold no entry of `d@2026-12-08`, as the base
    /// commit holds none: no value's occurrence of 2026-12-08, and not
    /// [plain] on 2026-12-22.
    void expectRefused(CachingCalendarStore<String> store) {
      expect(store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(store, date(2026, 12, 8)), isEmpty);
      expect(idsOn(store, date(2026, 12, 22)), <String>["d@2026-12-22"]);
    }

    test("(a) four values owed in turn", () async {
      final (:one, :held) = await heldRead();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(b) an update held", () async {
      final (:one, :update) = await heldUpdate();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      one.source.heldWrites.single.complete(one.source.replaced.single);
      await settle();
      await update;
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(c) a later value worked out whole", () async {
      final (:one, :held) = await heldRead();
      await owe(one, making.sublist(0, 2));
      one.store.entriesBetween(date(2026, 12, 7), date(2027, 1, 3));
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(d) four values, each replaced while block 650 is pending for "
        "it", () async {
      final (:one, :held) = await heldRead();
      await readOf(
        one,
        date(2026, 12, 14),
        date(2026, 12, 20),
        series: <CalendarSeries<String>>[making[0]],
      );
      one.store.entriesBetween(date(2026, 12, 7), date(2026, 12, 12));
      await readOf(
        one,
        date(2027, 1, 14),
        date(2027, 1, 20),
        series: <CalendarSeries<String>>[making[1]],
      );
      one.store.entriesBetween(date(2026, 12, 7), date(2026, 12, 12));
      await readOf(
        one,
        date(2027, 2, 15),
        date(2027, 2, 21),
        series: <CalendarSeries<String>>[making[2]],
      );
      await readOf(
        one,
        date(2027, 3, 22),
        date(2027, 3, 28),
        series: <CalendarSeries<String>>[making[3]],
      );
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(e) a zone change with the update held", () async {
      final (:one, :update) = await heldUpdate();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      one.store.zone = losAngeles;
      final rise = debugSupersededReplayCount - replays;
      one.source.heldWrites.single.complete(one.source.replaced.single);
      await settle();
      await update;
      expectRefused(one.store);
      expect(rise, greaterThan(0));
    }, skip: true);

    test("(f) a throwing block", () async {
      final (:one, :held) = await heldRead();
      await readOf(
        one,
        date(2026, 11, 30),
        date(2026, 12, 6),
        series: <CalendarSeries<String>>[
          d(
            title: "V",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 8))),
            first: date(2026, 12, 1),
          ),
        ],
      );
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[
          d(title: "B", cancelled: <DateTime>[date(2026, 12, 8)]),
        ],
      );
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), plain);
      expect(idsOn(one.store, date(2026, 12, 8)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 22)), <String>[
        "d@2026-12-22",
        "d@2026-12-08",
      ]);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(g) the ascending order", () async {
      final errors = recordReportedErrors();
      final one = await storeOfX();
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[xOf("V", date(2026, 12, 13))],
      );
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[
          xOf(
            "W",
            date(2030, 1, 1),
            cancelled: <DateTime>[date(2026, 12, 12)],
          ),
        ],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry("x@2026-12-12", ny(2027, 3, 1, 10), ny(2027, 3, 1, 11)),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    }, skip: true);
  });

  group("R7 a carried value replaced while an earlier call is held", () {
    /// A store in New York answered by hand, read on 2026-12-07 to
    /// 2026-12-13 with `d` naming Tokyo and cancelling [early], and on
    /// 2026-12-21 to 2026-12-27 with `d` cancelling [late], in [order],
    /// then changed to Los Angeles with nothing in flight and its re-reads
    /// held.
    Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
    carried({
      required List<DateTime> early,
      required List<DateTime> late,
      bool lateFirst = false,
    }) async {
      final one = byHand();
      final reads = <(DateTime, DateTime, List<DateTime>)>[
        (date(2026, 12, 7), date(2026, 12, 13), early),
        (date(2026, 12, 21), date(2026, 12, 27), late),
      ];
      for (final (first, last, cancelled)
          in lateFirst ? reads.reversed : reads) {
        await readOf(
          one,
          first,
          last,
          series: <CalendarSeries<String>>[
            d(zone: tokyo, cancelled: cancelled),
          ],
        );
      }
      expect(openReadsOf(one.source), isEmpty);
      one.store.zone = losAngeles;
      return one;
    }

    /// `d` naming Tokyo, titled "B", cancelling [date].
    CalendarSeries<String> b(DateTime cancelled) {
      return d(zone: tokyo, title: "B", cancelled: <DateTime>[cancelled]);
    }

    /// A plain entry [id] from 10:00 to 11:00 on 2026-12-09, Los Angeles.
    CalendarEntry<String> plainOn9th(String id) {
      return timedEntry(
        id,
        tz.TZDateTime(losAngeles, 2026, 12, 9, 10),
        tz.TZDateTime(losAngeles, 2026, 12, 9, 11),
      );
    }

    test("(a) two re-reads", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 8)],
        late: const <DateTime>[],
      );
      final open = openReadsOf(one.source);
      expect(<(DateTime, DateTime)>[
        for (final read in open) (dayOf(read.first), dayOf(read.last)),
      ], <(DateTime, DateTime)>[
        (date(2026, 12, 6), date(2026, 12, 13)),
        (date(2026, 12, 20), date(2026, 12, 27)),
      ]);
      open.last.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
      );
      await settle();
      final replays = debugSupersededReplayCount;
      open.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-08")],
      );
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(one.store, date(2026, 12, 7)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 9)), <String>["d@2026-12-10"]);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(b) one read covering every open day", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 8)],
        late: const <DateTime>[],
      );
      final rereads = openReadsOf(one.source);
      one.store.show(date(2026, 12, 6), date(2026, 12, 27));
      final open = openReadsOf(one.source);
      expect(open, hasLength(rereads.length + 1));
      final covering = open.last;
      expect(
        (dayOf(covering.first), dayOf(covering.last)),
        (date(2026, 12, 6), date(2026, 12, 27)),
      );
      expect(rereads, hasLength(2));
      covering.answer(series: <CalendarSeries<String>>[b(date(2026, 12, 8))]);
      await settle();
      final replays = debugSupersededReplayCount;
      rereads.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-08")],
      );
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(one.store, date(2026, 12, 7)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 9)), <String>["d@2026-12-10"]);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(c) a forget record", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 22)],
        late: const <DateTime>[],
        lateFirst: true,
      );
      final open = openReadsOf(one.source);
      expect(open, hasLength(2));
      open.last.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 22))],
      );
      await settle();
      final replays = debugSupersededReplayCount;
      open.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 22))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-22")],
      );
      await settle();
      expect(
        one.store.storedEntry("d@2026-12-22"),
        plainOn9th("d@2026-12-22"),
      );
      expect(idsOn(one.store, date(2026, 12, 9)), <String>[
        "d@2026-12-22",
        "d@2026-12-10",
      ]);
      expect(idsOn(one.store, date(2026, 12, 21)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(d) the old blocks' order", () async {
      final errors = recordReportedErrors();
      final one = await storeCarryingG(offline: true);
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[
          xOf(
            "W",
            date(2030, 1, 1),
            cancelled: <DateTime>[date(2026, 12, 12)],
          ),
        ],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry(
            "x@2026-12-12",
            tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
            tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
          ),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    }, skip: true);

    /// (e)'s value `a` of `x`, naming New York, weekly from 2026-12-05 at
    /// 23:30 for 90 minutes on [ThrowsPastRule] of 2030-01-01, cancelling
    /// 2026-12-26, titled "A".
    final a = weekly(
      id: "x",
      first: date(2026, 12, 5),
      hour: 23,
      minute: 30,
      lengthMinutes: 90,
      title: "A",
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2030, 1, 1))),
      cancelled: <DateTime>[date(2026, 12, 26)],
    );

    /// (e)'s store up to its zone change to Los Angeles, which carries "G"
    /// with old block 650 before old block 649.
    Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
    outOfOrder() async {
      final one = byHand(zone: losAngeles);
      await readOf(
        one,
        date(2026, 12, 13),
        date(2026, 12, 26),
        series: <CalendarSeries<String>>[a],
      );
      zoneOffline(one, newYork);
      expect(one.store.isRead(date(2026, 12, 13)), isFalse);
      expect(one.store.isRead(date(2026, 12, 14)), isTrue);
      await readOf(
        one,
        date(2026, 12, 6),
        date(2026, 12, 12),
        series: <CalendarSeries<String>>[a],
      );
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[
          a.copyWith(
            title: "G",
            rule: ThrowsOnDayRule(CalendarDates.dayNumber(date(2026, 12, 6))),
            cancelled: const <DateTime>[],
          ),
        ],
      );
      zoneOffline(one, losAngeles);
      return one;
    }

    /// `a` titled "W", cancelling 2026-12-12 and 2026-12-26.
    CalendarSeries<String> w() {
      return a.copyWith(
        title: "W",
        cancelled: <DateTime>[date(2026, 12, 12), date(2026, 12, 26)],
      );
    }

    test("(e) old blocks out of ascending order", () async {
      final errors = recordReportedErrors();
      final one = await outOfOrder();
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[w()],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry(
            "x@2026-12-12",
            tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
            tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
          ),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    }, skip: true);

    test("(f) a carried value materialized", () async {
      final errors = recordReportedErrors();
      final one = await outOfOrder();
      one.source.holdsWrites = true;
      final create = one.store.create(
        timedEntry(
          null,
          tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
          tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
        ),
      );
      await settle();
      expect(one.source.heldWrites, hasLength(1));
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[w()],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      zoneOffline(one, newYork);
      final rise = debugSupersededReplayCount - replays;
      final grown = errors.length - reported;
      final sent = one.source.created.single;
      one.source.heldWrites.single.complete(
        timedEntry("x@2026-12-26", sent.start, sent.end),
      );
      await create;
      await settle();
      expect(one.store.storedEntry("x@2026-12-26"), isNull);
      expect(rise, greaterThan(0));
      expect(grown, 0);
    }, skip: true);
  });

  test("R10 a carried value's old blocks decided in the order calls reach "
      "them", () async {
    recordReportedErrors();
    final first = await storeCarryingG();
    final second = await storeCarryingG();
    first.store.entriesOn(date(2026, 12, 13));
    final firstShown = titledOn(first.store, date(2026, 12, 12));
    final secondShown = titledOn(second.store, date(2026, 12, 12));
    expect(
      firstShown.where((shown) {
        return shown.startsWith("x@");
      }),
      isEmpty,
    );
    expect(first.store.storedEntry("x@2026-12-12"), isNull);
    expect(secondShown, contains("x@2026-12-12 G"));
  }, skip: true);
}
