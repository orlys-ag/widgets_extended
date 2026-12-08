/// The caching store's series writes over a series source: the one source
/// write each sends, on the store's clock, the lock on the series and the
/// one pending mark it holds meanwhile, the source's refusal in the store's
/// form, the answers it refuses, and the answer it keeps or applies as the
/// reads and changes since its send decide.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/policy/booking.dart'
    show debugBookedEntryVisitCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';
import 'zoned_source_doubles.dart';

/// The error a test fails a source call with.
final class WriteFailure implements Exception {
  const WriteFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// The entries [store] shows on [day].
List<CalendarEntry<String>> shownOn(
  CalendarStore<String> store,
  DateTime day,
) {
  return <CalendarEntry<String>>[
    for (final shown in store.entriesOn(day)) shown.entry,
  ];
}

/// Every other Monday.
CalendarWeeklyRecurrence get everyOtherMonday {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(<int>[0]),
    interval: 2,
  );
}

/// Every Wednesday.
CalendarWeeklyRecurrence get wednesdays {
  return CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[2]));
}

/// [entry] moved to [start] for an hour.
CalendarEntry<String> movedTo(CalendarEntry<String> entry, tz.TZDateTime start) {
  return entry.copyWith(start: start, end: start.add(const Duration(hours: 1)));
}

/// An own change of [start] to [start] plus an hour.
CalendarOccurrenceChange<String> ownTimes(tz.TZDateTime start) {
  return CalendarOccurrenceChange<String>(
    times: (
      start: start,
      end: start.add(const Duration(hours: 1)),
      isAllDay: false,
    ),
  );
}

/// A store answering reads within the call from [series], showing
/// [first] to [last], 2026-12-07 to 2026-12-20 by default.
({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) shown({
  List<CalendarSeries<String>>? series,
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  DateTime? first,
  DateTime? last,
  Stream<CalendarSourceChange<String>>? changes,
}) {
  final held = series ?? <CalendarSeries<String>>[standup];
  final source = HeldZonedSeriesSource()
    ..answersNow = true
    ..seriesOf = (read) {
      return held;
    }
    ..entriesOf = (read) {
      return entries;
    };
  final store = seriesStoreOf(source, changes: changes);
  store.show(first ?? date(2026, 12, 7), last ?? date(2026, 12, 20));
  return (source: source, store: store);
}

/// The occurrence of `standup` [store] shows on 2026-12-[day].
CalendarEntry<String> occurrenceOn(CalendarStore<String> store, int day) {
  return shownOn(store, date(2026, 12, day)).single;
}

/// Whether [time] is a `TZDateTime` of New York.
bool onNewYork(DateTime time) {
  return time is tz.TZDateTime && time.location == newYork;
}

/// A matcher of a time at the instant of [time].
Matcher at(DateTime time) {
  return predicate<DateTime>((value) {
    return value.isAtSameMomentAs(time);
  }, "at $time");
}

/// A matcher of a [CalendarOccurrenceMissingException] of [id].
Matcher missing(String id) {
  return isA<CalendarOccurrenceMissingException>().having((error) {
    return error.id;
  }, "id", id);
}

/// The draft of the occurrence of the series [seriesId] on 2026-12-[day],
/// 09:00 to 10:00 New York, under its id, with the fields [weekly] gives
/// that series.
CalendarEntry<String> draftOf(String seriesId, int day) {
  return CalendarEntry<String>(
    id: "$seriesId@2026-12-${day.toString().padLeft(2, "0")}",
    start: ny(2026, 12, day, 9),
    end: ny(2026, 12, day, 10),
    title: seriesId,
    color: seriesBlue,
    payload: seriesId,
    resources: <CalendarResource>{stylistA},
  );
}

/// A store over a source whose reads are held, with week 1 shown and a
/// prefetch of 2026-12-14 to 2026-12-20 read, each answered with
/// [series], and the entry it shows on each 2026-12-[days] taken; then,
/// after [beforeDrop], a prefetch of 2026-12-21 to 2026-12-27 answered
/// with no series drops the series' record, the series making an
/// occurrence on a day that prefetch opens.
Future<
  ({
    HeldZonedSeriesSource source,
    CachingCalendarStore<String> store,
    Map<int, CalendarEntry<String>> taken,
  })
>
droppedSeriesStore(
  CalendarSeries<String> series, {
  List<int> days = const <int>[7, 14],
  void Function(CachingCalendarStore<String> store)? beforeDrop,
}) async {
  final source = HeldZonedSeriesSource();
  final store = seriesStoreOf(source);
  showWeek1(store);
  lastRead(source).answer(series: <CalendarSeries<String>>[series]);
  await settle();
  store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
  lastRead(source).answer(series: <CalendarSeries<String>>[series]);
  await settle();
  final taken = <int, CalendarEntry<String>>{
    for (final day in days) day: shownOn(store, date(2026, 12, day)).single,
  };
  beforeDrop?.call(store);
  store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
  lastRead(source).answer();
  await settle();
  expect(store.storedSeries(series.id!), isNull);
  return (source: source, store: store, taken: taken);
}

/// The days of each read [source] sent after its first [count], as day
/// numbers.
List<(int, int)> readDaysAfter(HeldSeriesCalls source, int count) {
  return <(int, int)>[
    for (final read in heldReadsOf(source).skip(count)) (read.first, read.last),
  ];
}

void main() {
  ensureZones();

  group("CSW1 createSeries over a series source", () {
    test("sends one write and stores its answer", () async {
      final (:source, :store) = shown(series: const <CalendarSeries<String>>[]);
      expect(store.allowsSeries, isTrue);
      final reads = source.readsNow.length;
      final write = store.createSeries(weekly(id: null), unrestricted);
      expect(source.readsNow, hasLength(reads));
      final sent = source.seriesWrites.single;
      expect(sent.series.single.id, isNull);
      expect(sent.series.single.zone, newYork);
      expect(sent.removed, isEmpty);
      expect(sent.detached, isEmpty);
      final result = await write;
      expect(result.series.single.id, "s1");
      expect(shownOn(store, date(2026, 12, 7)).single.id, "s1@2026-12-07");
      expect(store.storedSeries("s1"), result.series.single);
    });

    test("over no series source is unsupported", () async {
      final source = HeldZonedSource()..answersNow = true;
      final store = seriesStoreOf(source);
      expect(store.allowsSeries, isFalse);
      await expectLater(
        store.createSeries(weekly(id: null), unrestricted),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });

  group("CSW2 updateOccurrences of each scope sends one write", () {
    test("thisOccurrence", () async {
      final (:source, :store) = shown();
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.thisOccurrence,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      final series = sent.series.single;
      expect(series.id, "standup");
      final change = series.changes[date(2026, 12, 7)]!;
      expect(change.times!.start.isAtSameMomentAs(ny(2026, 12, 7, 10)), isTrue);
      expect(onNewYork(change.times!.start), isTrue);
      expect(onNewYork(change.times!.end), isTrue);
      expect(series.changes, hasLength(1));
      expect((await write).series, sent.series);
    });

    test("thisAndFollowing", () async {
      final (:source, :store) = shown();
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 14), ny(2026, 12, 14, 10)),
          scope: CalendarEditScope.thisAndFollowing,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      expect(sent.series, hasLength(2));
      expect(sent.series.first.id, "standup");
      expect(
        sent.series.first.ending,
        CalendarRecurrenceEnd.onDate(date(2026, 12, 13)),
      );
      expect(sent.series.last.id, isNull);
      expect(sent.series.last.firstDate, date(2026, 12, 14));
      expect(sent.series.last.startMinute, 600);
      final result = await write;
      expect(result.series.first, sent.series.first);
      expect(result.series.last.id, "s1");
    });

    test("all", () async {
      final (:source, :store) = shown();
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      final series = source.seriesWrites.single.series.single;
      expect(series.id, "standup");
      expect(series.startMinute, 600);
      expect(series.firstDate, date(2026, 12, 7));
      expect((await write).series.single, series);
    });

    test("all with another rule detaches an own change it no longer "
        "makes", () async {
      final (:source, :store) = shown(
        series: <CalendarSeries<String>>[
          weekly(
            changes: <DateTime, CalendarOccurrenceChange<String>>{
              date(2026, 12, 28): ownTimes(ny(2026, 12, 28, 14)),
            },
          ),
        ],
      );
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: occurrenceOn(store, 14),
          scope: CalendarEditScope.all,
          rule: everyOtherMonday,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      expect(sent.series.single.id, "standup");
      expect(sent.series.single.rule, everyOtherMonday);
      final detached = sent.detached.single;
      expect(detached.id, isNull);
      expect(detached.start.isAtSameMomentAs(ny(2026, 12, 28, 14)), isTrue);
      expect(onNewYork(detached.start), isTrue);
      expect(onNewYork(detached.end), isTrue);
      expect((await write).series.single, sent.series.single);
    });
  });

  group("CSW3 deleteOccurrences of each scope sends one write", () {
    test("thisOccurrence", () async {
      final (:source, :store) = shown();
      final write = store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-14",
          scope: CalendarEditScope.thisOccurrence,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      expect(sent.series.single.cancelled, <DateTime>{date(2026, 12, 14)});
      expect(sent.removed, isEmpty);
      expect((await write).series.single, sent.series.single);
    });

    test("thisAndFollowing", () async {
      final (:source, :store) = shown();
      final write = store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-14",
          scope: CalendarEditScope.thisAndFollowing,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      expect(
        sent.series.single.ending,
        CalendarRecurrenceEnd.onDate(date(2026, 12, 13)),
      );
      expect((await write).series.single, sent.series.single);
    });

    test("all", () async {
      final (:source, :store) = shown();
      final write = store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-07",
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      final sent = source.seriesWrites.single;
      expect(sent.series, isEmpty);
      expect(sent.removed.single.id, "standup");
      final result = await write;
      expect(result.series, isEmpty);
      expect(result.removed.single, standup);
      expect(store.storedSeries("standup"), isNull);
      expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    });
  });

  group("CSW4 and CSW5 a series write in flight", () {
    late HeldZonedSeriesSource source;
    late CachingCalendarStore<String> store;
    late int notified;
    late List<bool> pendingAtNotify;
    late Future<CalendarSeriesWrite<String>> write;

    setUp(() {
      (:source, :store) = shown();
      source.holdsSeriesWrites = true;
      notified = 0;
      pendingAtNotify = <bool>[];
      store.addListener(() {
        notified++;
        pendingAtNotify.add(store.isPending("standup@2026-12-07"));
      });
    });

    void send() {
      write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
    }

    int bookedVisits() {
      final before = debugBookedEntryVisitCount;
      store.visitBooked(
        <CalendarResource>{stylistA},
        date(2026, 12, 7),
        date(2026, 12, 21),
        (entry) {
          return false;
        },
      );
      return debugBookedEntryVisitCount - before;
    }

    test("CSW4 locks the series and marks the one occurrence it names "
        "pending", () async {
      expect(bookedVisits(), 2);
      final stored = occurrenceOn(store, 7);
      send();
      expect(notified, 1);
      expect(store.storedSeries("standup"), standup);
      expect(store.isPending("standup@2026-12-07"), isTrue);
      expect(store.isPending("standup@2026-12-14"), isFalse);
      final on7 = store.entriesOn(date(2026, 12, 7)).single;
      expect(on7.pending, isTrue);
      expect(on7.entry, stored);
      expect(store.entriesOn(date(2026, 12, 14)).single.pending, isFalse);
      expect(bookedVisits(), 3);
      final calls = source.calls;
      await expectLater(
        store.requestMove(movedTo(occurrenceOn(store, 14), ny(2026, 12, 14, 11))),
        throwsA(
          isA<CalendarWritePendingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-12-07"),
        ),
      );
      expect(source.calls, calls);
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      expect(store.isPending("standup@2026-12-07"), isFalse);
      expect(store.isPending("standup@2026-12-14"), isFalse);
    });

    test("CSW5 failed by its source ends in that later call, leaving the "
        "store as it was", () async {
      final series = store.storedSeries("standup");
      final entries = store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20));
      final status = store.status;
      send();
      expect(notified, 1);
      const failure = WriteFailure("E");
      source.heldSeriesWrites.single.completeError(failure);
      await expectLater(write, throwsA(same(failure)));
      expect(notified, 2);
      expect(pendingAtNotify, <bool>[true, false]);
      expect(store.storedSeries("standup"), series);
      expect(
        store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20)),
        entries,
      );
      expect(store.status, status);
    });
  });

  group("CSW6 a source's refusal in the store's form", () {
    CalendarOccurrenceCheck refusedAt(String id, tz.TZDateTime start) {
      return CalendarOccurrenceCheck(
        key: occurrenceKeyOf(id),
        start: start,
        end: start.add(const Duration(hours: 1)),
        problems: <CalendarScheduleProblem>[
          CalendarScheduleOverlapRefused<String>(
            timedEntry("blocker", start, start.add(const Duration(hours: 1))),
          ),
        ],
      );
    }

    tz.TZDateTime utc(int year, int month, int day, int hour) {
      return tz.TZDateTime.utc(year, month, day, hour);
    }

    test("of an update, its times on the store's clock", () async {
      final (:source, :store) = shown();
      final series = store.storedSeries("standup");
      final entries = store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20));
      source.writeError = CalendarSeriesRefusedException(
        <CalendarOccurrenceCheck>[
          refusedAt("standup@2028-01-03", utc(2028, 1, 3, 14)),
          refusedAt("standup@2028-01-10", utc(2028, 1, 10, 14)),
        ],
      );
      Object? caught;
      try {
        await store.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
            scope: CalendarEditScope.all,
          ),
          unrestricted,
        );
      } on CalendarSeriesRefusedException catch (error) {
        caught = error;
      }
      final refused = (caught! as CalendarSeriesRefusedException).refused;
      expect(
        <String>[
          for (final check in refused) check.key.entryId,
        ],
        <String>["standup@2028-01-03", "standup@2028-01-10"],
      );
      for (final check in refused) {
        expect(onNewYork(check.start), isTrue);
        expect(check.problems.single, isA<CalendarScheduleOverlapRefused<String>>());
      }
      expect(refused.first.start.isAtSameMomentAs(utc(2028, 1, 3, 14)), isTrue);
      expect(store.storedSeries("standup"), series);
      expect(
        store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20)),
        entries,
      );
      expect(store.status, CalendarLoadStatus.ready);
    });

    test("of a create, keyed by the series' provisional id", () async {
      final (:source, :store) = shown(series: const <CalendarSeries<String>>[]);
      source.writeError = CalendarSeriesRefusedException(
        <CalendarOccurrenceCheck>[
          refusedAt("new@2028-01-03", utc(2028, 1, 3, 14)),
        ],
      );
      await expectLater(
        store.createSeries(weekly(id: null), unrestricted),
        throwsA(
          isA<CalendarSeriesRefusedException>().having((error) {
            return error.refused.single.key.entryId;
          }, "key", "series-1@2028-01-03"),
        ),
      );
    });

    test("of a create, keyed by an id picked as the refusal arrives, past a "
        "series a read recorded during the source call", () async {
      final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer();
      await settle();
      final write = store.createSeries(weekly(id: null), unrestricted);
      expect(source.heldSeriesWrites, hasLength(1));
      expect(source.seriesWrites.single.series.single.id, isNull);
      store.prefetch(date(2027, 1, 4), date(2027, 1, 10));
      lastRead(source).answer(
        series: <CalendarSeries<String>>[
          weekly(id: "series-1", first: date(2027, 1, 4)),
        ],
      );
      await settle();
      expect(store.storedSeries("series-1"), isNotNull);
      source.heldSeriesWrites.single.completeError(
        CalendarSeriesRefusedException(<CalendarOccurrenceCheck>[
          refusedAt("new@2028-01-03", utc(2028, 1, 3, 14)),
        ]),
      );
      await expectLater(
        write,
        throwsA(
          isA<CalendarSeriesRefusedException>().having((error) {
            return error.refused.single.key.entryId;
          }, "key", "series-2@2028-01-03"),
        ),
      );
    });

    test("refuses a check at a plain time", () async {
      final (:source, :store) = shown(series: const <CalendarSeries<String>>[]);
      source.writeError = CalendarSeriesRefusedException(
        <CalendarOccurrenceCheck>[
          CalendarOccurrenceCheck(
            key: occurrenceKeyOf("new@2028-01-03"),
            start: DateTime(2028, 1, 3, 9),
            end: DateTime(2028, 1, 3, 10),
          ),
        ],
      );
      await expectLater(
        store.createSeries(weekly(id: null), unrestricted),
        throwsA(
          isA<ArgumentError>().having((error) {
            return error.name;
          }, "name", "start"),
        ),
      );
    });
  });

  group("CSW7 an answer the store refuses fails the write", () {
    Future<void> expectRefused(
      CalendarZonedSeriesSourceWrite<String> Function(
        CalendarZonedSeriesSourceWrite<String> write,
      )
      answerOf,
      Matcher error, {
      bool delete = false,
    }) async {
      final (:source, :store) = shown();
      source.answerOf = answerOf;
      final series = store.storedSeries("standup");
      final entries = store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20));
      final write = delete
          ? store.deleteOccurrences(
              CalendarOccurrenceDelete(
                id: "standup@2026-12-07",
                scope: CalendarEditScope.all,
              ),
              unrestricted,
            )
          : store.updateOccurrences(
              CalendarOccurrenceEdit<String>(
                entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
                scope: CalendarEditScope.all,
              ),
              unrestricted,
            );
      await expectLater(write, throwsA(error));
      expect(store.storedSeries("standup"), series);
      expect(
        store.entriesBetween(date(2026, 12, 7), date(2026, 12, 20)),
        entries,
      );
    }

    test("a series fewer", () async {
      await expectRefused((write) {
        return CalendarZonedSeriesSourceWrite<String>();
      }, isA<StateError>());
    });

    test("another id for a sent id", () async {
      await expectRefused((write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            write.series.single.copyWith(id: "other"),
          ],
        );
      }, isA<StateError>());
    });

    test("another removed series than sent", () async {
      await expectRefused(
        (write) {
          return CalendarZonedSeriesSourceWrite<String>(
            removed: <CalendarSeries<String>>[weekly(id: "other")],
          );
        },
        isA<StateError>(),
        delete: true,
      );
    });

    test("a series whose expansion throws", () async {
      await expectRefused((write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            weekly(rule: const BackwardRule()),
          ],
        );
      }, isA<StateError>());
    });

    test("a series naming no zone", () async {
      await expectRefused((write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            CalendarSeries<String>(
              id: "standup",
              start: DateTime(2026, 12, 7, 10),
              end: DateTime(2026, 12, 7, 11),
              rule: mondays,
              title: "standup",
              color: seriesBlue,
              payload: "standup",
            ),
          ],
        );
      }, isA<ArgumentError>());
    });
  });

  group("CSW8 an answer a change announced since its send contradicts", () {
    test("keeps the put's value and reads its days again", () async {
      final changes = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      addTearDown(changes.close);
      final (:source, :store) = shown(changes: changes.stream);
      source.holdsSeriesWrites = true;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      changes.add(CalendarSeriesPut<String>(weekly(hour: 11)));
      source.answersNow = false;
      final reads = heldReadsOf(source).length;
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      final shownStart = occurrenceOn(store, 7).start;
      expect(shownStart.isAtSameMomentAs(ny(2026, 12, 7, 11)), isTrue);
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(sent.last.first, lessThanOrEqualTo(dayNumberOf(7)));
      expect(sent.last.last, greaterThanOrEqualTo(dayNumberOf(7)));
    });

    test("of another day keeps the put's and reads both values' "
        "days", () async {
      final changes = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      addTearDown(changes.close);
      final (:source, :store) = shown(changes: changes.stream);
      source.holdsSeriesWrites = true;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 8, 9)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      expect(source.seriesWrites.single.series.single.rule, mondays.shiftedBy(1));
      final put = weekly(first: date(2026, 12, 9), rule: wednesdays);
      changes.add(CalendarSeriesPut<String>(put));
      source.answersNow = false;
      final reads = heldReadsOf(source).length;
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      expect(shownOn(store, date(2026, 12, 9)).single.id, "standup@2026-12-09");
      expect(shownOn(store, date(2026, 12, 8)), isEmpty);
      expect(store.storedSeries("standup"), put);
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(sent.last.first, lessThanOrEqualTo(dayNumberOf(8)));
      expect(sent.last.last, greaterThanOrEqualTo(dayNumberOf(9)));
    });
  });

  group("CSW9 a move of one occurrence's entry over a series source", () {
    test("sends one write of its series with the occurrence's own "
        "times", () async {
      final (:source, :store) = shown();
      source.holdsSeriesWrites = true;
      final move = store.requestMove(
        movedTo(occurrenceOn(store, 14), ny(2026, 12, 14, 11)),
      );
      expect(source.replaced, isEmpty);
      final sent = source.seriesWrites.single;
      expect(sent.removed, isEmpty);
      expect(sent.detached, isEmpty);
      final series = sent.series.single;
      expect(series.id, "standup");
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      final times = series.changes[date(2026, 12, 14)]!.times!;
      expect(times.start, at(ny(2026, 12, 14, 11)));
      expect(times.end, at(ny(2026, 12, 14, 12)));
      expect(series.copyWith(changes: const <DateTime, Never>{}), standup);
      final pending = store.entriesOn(date(2026, 12, 14)).single;
      expect(pending.pending, isTrue);
      expect(pending.entry.start, at(ny(2026, 12, 14, 11)));
      source.heldSeriesWrites.single.complete(source.storedWrite(sent));
      final moved = await move;
      expect(moved.start, at(ny(2026, 12, 14, 11)));
      expect(moved.occurrenceKey, occurrenceKeyOf("standup@2026-12-14"));
      expect(store.isPending("standup@2026-12-14"), isFalse);
    });

    test("to a day its series does not make keeps the key's date", () async {
      final (:source, :store) = shown();
      final move = store.requestMove(
        movedTo(occurrenceOn(store, 7), ny(2026, 12, 8, 9)),
      );
      final series = source.seriesWrites.single.series.single;
      expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
      final times = series.changes[date(2026, 12, 7)]!.times!;
      expect(times.start, at(ny(2026, 12, 8, 9)));
      expect(times.end, at(ny(2026, 12, 8, 10)));
      final moved = await move;
      expect(moved.occurrenceKey, occurrenceKeyOf("standup@2026-12-07"));
      expect(moved.start, at(ny(2026, 12, 8, 9)));
      expect(onNewYork(moved.start), isTrue);
    });
  });

  group("CSW10 a write of one occurrence's entry over a series source", () {
    test("an update of the title sends one write of its series with the "
        "change", () async {
      final (:source, :store) = shown();
      final updated = await store.update(
        occurrenceOn(store, 7).copyWith(title: "Retro"),
      );
      expect(source.replaced, isEmpty);
      final series = source.seriesWrites.single.series.single;
      expect(series.id, "standup");
      expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
      expect(series.changes[date(2026, 12, 7)]!.title, "Retro");
      expect(updated.title, "Retro");
      expect(updated.occurrenceKey, occurrenceKeyOf("standup@2026-12-07"));
    });

    test("an update completes with the occurrence of the key in the answered "
        "series", () async {
      final (:source, :store) = shown();
      source.answerOf = (write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            weekly(
              changes: <DateTime, CalendarOccurrenceChange<String>>{
                date(2026, 12, 7): CalendarOccurrenceChange<String>(
                  title: "Source",
                ),
              },
            ),
          ],
        );
      };
      final updated = await store.update(
        occurrenceOn(store, 7).copyWith(title: "Retro"),
      );
      expect(updated.title, "Source");
      expect(updated.occurrenceKey, occurrenceKeyOf("standup@2026-12-07"));
      expect(occurrenceOn(store, 7).title, "Source");
    });

    test("a delete sends one write of its series cancelling it", () async {
      final (:source, :store) = shown();
      await store.requestDelete("standup@2026-12-07");
      expect(source.deleted, isEmpty);
      final series = source.seriesWrites.single.series.single;
      expect(series.cancelled, <DateTime>{date(2026, 12, 7)});
      expect(series.changes, isEmpty);
      expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    });

    test("a create of a cancelled occurrence's id restores it", () async {
      final (:source, :store) = shown(
        series: <CalendarSeries<String>>[
          weekly(cancelled: <DateTime>[date(2026, 12, 7)]),
        ],
      );
      expect(shownOn(store, date(2026, 12, 7)), isEmpty);
      final created = await store.create(draftOf("standup", 7));
      expect(source.created, isEmpty);
      final series = source.seriesWrites.single.series.single;
      expect(series.cancelled, isEmpty);
      expect(series.changes, isEmpty);
      expect(created.occurrenceKey, occurrenceKeyOf("standup@2026-12-07"));
      expect(shownOn(store, date(2026, 12, 7)).single.id, "standup@2026-12-07");
    });

    test("a create of a live occurrence's id fails", () async {
      final (:source, :store) = shown();
      await expectLater(
        store.create(draftOf("standup", 7)),
        throwsA(
          isA<ArgumentError>().having((error) {
            return error.name;
          }, "name", "draft"),
        ),
      );
      expect(source.seriesWrites, isEmpty);
      expect(source.created, isEmpty);
    });

    test("an answer making no live occurrence of the key fails the "
        "update", () async {
      final (:source, :store) = shown();
      source.answerOf = (write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            weekly(cancelled: <DateTime>[date(2026, 12, 7)]),
          ],
        );
      };
      await expectLater(
        store.update(occurrenceOn(store, 7).copyWith(title: "Retro")),
        throwsA(isA<StateError>()),
      );
      expect(source.seriesWrites, hasLength(1));
      expect(store.isPending("standup@2026-12-07"), isFalse);
    });

    test("a plain entry whose id names a series of no record goes to the "
        "entries source, and once forgotten is refused", () async {
      final other = timedEntry(
        "other@2026-12-14",
        ny(2026, 12, 14, 11),
        ny(2026, 12, 14, 12),
      );
      final entries = <CalendarEntry<String>>[other];
      final (:source, :store) = shown(entries: entries);
      expect(store.storedEntry("other@2026-12-14"), isNotNull);
      source.holdsWrites = true;
      final keyed = movedTo(
        other,
        ny(2026, 12, 14, 13),
      ).copyWith(occurrenceKey: occurrenceKeyOf("other@2026-12-14"));
      final move = store.requestMove(keyed);
      expect(source.replaced.single.id, "other@2026-12-14");
      expect(source.replaced.single.occurrenceKey, isNull);
      expect(source.seriesWrites, isEmpty);
      source.heldWrites.single.complete(keyed);
      final moved = await move;
      expect(moved.start, at(ny(2026, 12, 14, 13)));
      expect(moved.occurrenceKey, isNull);
      expect(store.storedEntry("other@2026-12-14")!.occurrenceKey, isNull);
      source.holdsWrites = false;
      entries.clear();
      store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      expect(store.storedEntry("other@2026-12-14"), isNull);
      final calls = source.calls;
      await expectLater(
        store.requestMove(movedTo(other, ny(2026, 12, 14, 13))),
        throwsA(missing("other@2026-12-14")),
      );
      await expectLater(
        store.create(draftOf("booking", 7)),
        throwsA(missing("booking@2026-12-07")),
      );
      expect(source.calls, calls);
    });

    test("an update of an occurrence on a day no read has reached keeping "
        "its times passes the hours", () async {
      final (:source, :store) = shown(last: date(2026, 12, 13));
      store.hours = CalendarDayHours(600, 1080);
      final entry = standup.occurrenceOn(date(2026, 12, 21))!;
      final calls = source.calls;
      final updated = await store.update(entry.copyWith(title: "Retro"));
      expect(source.calls, calls + 1);
      final series = source.seriesWrites.single.series.single;
      expect(series.changes.keys, <DateTime>[date(2026, 12, 21)]);
      expect(series.changes[date(2026, 12, 21)]!.title, "Retro");
      expect(updated.title, "Retro");
      expect(updated.occurrenceKey, occurrenceKeyOf("standup@2026-12-21"));
    });

    test("a write whose key's date is unread reads that day alone, and "
        "writes once it brings the series back", () async {
      final later = weekly(first: date(2026, 12, 14));
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer();
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final reads = heldReadsOf(source).length;
      final update = store.update(
        later.occurrenceOn(date(2026, 12, 14))!.copyWith(title: "Retro"),
      );
      expect(readDaysAfter(source, reads), <(int, int)>[
        (dayNumberOf(14), dayNumberOf(14)),
      ]);
      expect(lastRead(source).series, isNotNull);
      await settle();
      expect(source.seriesWrites, isEmpty);
      lastRead(source).answer(series: <CalendarSeries<String>>[later]);
      await settle();
      final series = source.seriesWrites.single.series.single;
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      expect(series.changes[date(2026, 12, 14)]!.title, "Retro");
      expect((await update).title, "Retro");
      expect(readDaysAfter(source, reads), hasLength(1));
    });

    test("a write whose emptied days around its date make two runs reads "
        "each with a read of its own", () async {
      final twice = weekly(
        id: "twice",
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(<int>[0, 2]),
        ),
      );
      final (:source, :store, :taken) = await droppedSeriesStore(
        twice,
        days: const <int>[14],
      );
      final reads = heldReadsOf(source).length;
      final move = store.requestMove(
        movedTo(taken[14]!, ny(2026, 12, 14, 11)),
      );
      expect(readDaysAfter(source, reads), <(int, int)>[
        (dayNumberOf(14), dayNumberOf(14)),
        (dayNumberOf(16), dayNumberOf(16)),
      ]);
      final own = heldReadsOf(source).skip(reads).toList();
      expect(
        own.every((read) {
          return read.series != null;
        }),
        isTrue,
      );
      own.first.answer(series: <CalendarSeries<String>>[twice]);
      await settle();
      expect(source.seriesWrites, isEmpty);
      own.last.answer(series: <CalendarSeries<String>>[twice]);
      await settle();
      final series = source.seriesWrites.single.series.single;
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      expect((await move).start, at(ny(2026, 12, 14, 11)));
    });

    test("a write's run that a read in flight covers in part is read by a "
        "read of the whole run", () async {
      final daily = weekly(
        id: "daily",
        first: date(2026, 12, 1),
        rule: CalendarDailyRecurrence(),
      );
      final (:source, :store, :taken) = await droppedSeriesStore(
        daily,
        days: const <int>[14],
      );
      final storeRead = lastRead(source);
      expect(daysOf(storeRead.read), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 13),
      ));
      final reads = heldReadsOf(source).length;
      final update = store.update(taken[14]!.copyWith(title: "Retro"));
      expect(readDaysAfter(source, reads), <(int, int)>[
        (dayNumberOf(12), dayNumberOf(16)),
      ]);
      final own = lastRead(source);
      storeRead.answer(series: <CalendarSeries<String>>[daily]);
      await settle();
      expect(store.storedSeries("daily"), daily);
      expect(source.seriesWrites, isEmpty);
      own.answer(series: <CalendarSeries<String>>[daily]);
      await settle();
      final series = source.seriesWrites.single.series.single;
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      expect((await update).title, "Retro");
    });

    group("whose series a drop removed", () {
      /// A move of `standup@2026-12-07` to 11:00, made once the drop of
      /// [droppedSeriesStore] has sent the store's read of 2026-12-07,
      /// which the move waits on.
      Future<
        ({
          HeldZonedSeriesSource source,
          CachingCalendarStore<String> store,
          HeldRead storeRead,
          Future<CalendarEntry<String>> move,
        })
      >
      movingOn7() async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        final storeRead = lastRead(source);
        expect(daysOf(storeRead.read), (
          first: date(2026, 12, 7),
          last: date(2026, 12, 7),
        ));
        final reads = heldReadsOf(source).length;
        final move = store.requestMove(
          movedTo(taken[7]!, ny(2026, 12, 7, 11)),
        );
        await settle();
        expect(heldReadsOf(source), hasLength(reads));
        expect(source.seriesWrites, isEmpty);
        expect(store.isPending("standup@2026-12-07"), isTrue);
        return (source: source, store: store, storeRead: storeRead, move: move);
      }

      /// Expects that [store] sent no series write and holds no pending
      /// mark of `standup@2026-12-07`.
      void expectReleased(
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
      ) {
        expect(source.seriesWrites, isEmpty);
        expect(store.isPending("standup@2026-12-07"), isFalse);
        expect(
          store.entriesOn(date(2026, 12, 7)).where((shown) {
            return shown.pending;
          }),
          isEmpty,
        );
      }

      test("a move waits on the store's read of the key's date, showing the "
          "requested entry, and writes once it brings the series "
          "back", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        final pending = store.entriesOn(date(2026, 12, 7)).single;
        expect(pending.pending, isTrue);
        expect(pending.entry.start, at(ny(2026, 12, 7, 11)));
        storeRead.answer(series: <CalendarSeries<String>>[standup]);
        await settle();
        final series = source.seriesWrites.single.series.single;
        expect(series.id, "standup");
        expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
        expect(
          series.changes[date(2026, 12, 7)]!.times!.start,
          at(ny(2026, 12, 7, 11)),
        );
        expect((await move).start, at(ny(2026, 12, 7, 11)));
      });

      test("a move of a day no read in flight covers sends a read of its "
          "own", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        final reads = heldReadsOf(source).length;
        final move = store.requestMove(
          movedTo(taken[14]!, ny(2026, 12, 14, 11)),
        );
        expect(readDaysAfter(source, reads), <(int, int)>[
          (dayNumberOf(14), dayNumberOf(14)),
        ]);
        final own = lastRead(source);
        expect(own.series, isNotNull);
        await settle();
        expect(source.seriesWrites, isEmpty);
        own.answer(series: <CalendarSeries<String>>[standup]);
        await settle();
        final series = source.seriesWrites.single.series.single;
        expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
        expect(
          series.changes[date(2026, 12, 14)]!.times!.start,
          at(ny(2026, 12, 14, 11)),
        );
        expect((await move).start, at(ny(2026, 12, 14, 11)));
      });

      test("a move whose read leaves the series out is refused", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        storeRead.answer();
        await expectLater(move, throwsA(missing("standup@2026-12-07")));
        expectReleased(source, store);
      });

      test("a move whose read fails fails with its error", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        const failure = WriteFailure("E");
        storeRead.fail(failure);
        await expectLater(move, throwsA(same(failure)));
        expectReleased(source, store);
      });

      test("a move fails at a zone change", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        store.zone = losAngeles;
        await expectLater(move, throwsA(isA<StateError>()));
        expectReleased(source, store);
      });

      test("a move fails at dispose", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        disposeStore(store);
        await expectLater(move, throwsA(isA<StateError>()));
        expect(source.seriesWrites, isEmpty);
        expect(store.isPending("standup@2026-12-07"), isFalse);
      });

      test("a move fails where a listener sets the zone as its read "
          "answers", () async {
        final (:source, :store, :storeRead, :move) = await movingOn7();
        var set = false;
        store.addListener(() {
          if (!set) {
            set = true;
            store.zone = losAngeles;
          }
        });
        storeRead.answer(series: <CalendarSeries<String>>[standup]);
        await expectLater(move, throwsA(isA<StateError>()));
        expect(set, isTrue);
        expectReleased(source, store);
      });

      test("while a move waits, an update of another occurrence of its "
          "series is refused", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        unawaited(
          store
              .requestMove(movedTo(taken[7]!, ny(2026, 12, 7, 11)))
              .then((_) {}, onError: (Object error) {}),
        );
        final calls = source.calls;
        await expectLater(
          store.update(taken[14]!.copyWith(title: "Retro")),
          throwsA(
            isA<CalendarWritePendingException>().having((error) {
              return error.id;
            }, "id", "standup@2026-12-07"),
          ),
        );
        expect(source.calls, calls);
      });

      test("a move takes the store's read sent again where a read sent "
          "later withholds the value its read brought", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        final storeRead = lastRead(source);
        final move = store.requestMove(
          movedTo(taken[7]!, ny(2026, 12, 7, 11)),
        );
        store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
        lastRead(source).answer();
        await settle();
        final reads = heldReadsOf(source).length;
        storeRead.answer(series: <CalendarSeries<String>>[standup]);
        await settle();
        expect(store.storedSeries("standup"), isNull);
        expect(readDaysAfter(source, reads), <(int, int)>[
          (dayNumberOf(7), dayNumberOf(7)),
        ]);
        expect(source.seriesWrites, isEmpty);
        final ending = CalendarRecurrenceEnd.onDate(date(2026, 12, 27));
        lastRead(source).answer(
          series: <CalendarSeries<String>>[weekly(ending: ending)],
        );
        await settle();
        final series = source.seriesWrites.single.series.single;
        expect(series.ending, ending);
        expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
        expect(
          series.changes[date(2026, 12, 7)]!.times!.start,
          at(ny(2026, 12, 7, 11)),
        );
        expect((await move).start, at(ny(2026, 12, 7, 11)));
        expect(readDaysAfter(source, reads), hasLength(1));
      });

      test("a move's own read answered within the call writes", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        source
          ..answersNow = true
          ..seriesOf = (read) {
            return <CalendarSeries<String>>[standup];
          };
        final move = store.requestMove(
          movedTo(taken[14]!, ny(2026, 12, 14, 11)),
        );
        expect(source.seriesReadsNow, hasLength(1));
        expect((await move).start, at(ny(2026, 12, 14, 11)));
        expect(
          source.seriesWrites.single.series.single.changes.keys,
          <DateTime>[date(2026, 12, 14)],
        );
      });

      test("a move's own read failing within the call fails it", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(standup);
        const failure = WriteFailure("E");
        source
          ..answersNow = true
          ..readErrorOf = (read) {
            return failure;
          };
        final move = store.requestMove(
          movedTo(taken[14]!, ny(2026, 12, 14, 11)),
        );
        await expectLater(move, throwsA(same(failure)));
        expect(source.seriesWrites, isEmpty);
        expect(store.isPending("standup@2026-12-14"), isFalse);
      });

      test("a move sends a read of its own past a read in flight sent before "
          "the drop", () async {
        final (:source, :store, :taken) = await droppedSeriesStore(
          standup,
          beforeDrop: (store) {
            store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
          },
        );
        expect(
          heldReadsOf(source).where((read) {
            return !read.entries.completer.isCompleted &&
                read.first <= dayNumberOf(7) &&
                read.last >= dayNumberOf(7);
          }),
          hasLength(1),
        );
        final reads = heldReadsOf(source).length;
        final move = store.requestMove(
          movedTo(taken[7]!, ny(2026, 12, 7, 11)),
        );
        expect(readDaysAfter(source, reads), <(int, int)>[
          (dayNumberOf(7), dayNumberOf(7)),
        ]);
        lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
        await settle();
        expect(source.seriesWrites, hasLength(1));
        expect((await move).start, at(ny(2026, 12, 7, 11)));
      });

      test("a move of an occurrence an own change moved past the days "
          "around its date is refused at once", () async {
        final moved = weekly(
          changes: <DateTime, CalendarOccurrenceChange<String>>{
            date(2026, 12, 7): ownTimes(ny(2026, 12, 10, 9)),
          },
        );
        final (:source, :store, :taken) = await droppedSeriesStore(
          moved,
          days: const <int>[10],
        );
        expect(taken[10]!.id, "standup@2026-12-07");
        final calls = source.calls;
        await expectLater(
          store.requestMove(movedTo(taken[10]!, ny(2026, 12, 10, 11))),
          throwsA(missing("standup@2026-12-07")),
        );
        expect(source.calls, calls);
      });

      test("a move of an occurrence on another clock reads the day it lies "
          "on", () async {
        final tokyo = weekly(
          id: "tokyo",
          first: date(2026, 12, 14),
          zone: tz.getLocation("Asia/Tokyo"),
        );
        final (:source, :store, :taken) = await droppedSeriesStore(
          tokyo,
          days: const <int>[13],
        );
        expect(taken[13]!.id, "tokyo@2026-12-14");
        final storeRead = lastRead(source);
        expect(daysOf(storeRead.read), (
          first: date(2026, 12, 13),
          last: date(2026, 12, 13),
        ));
        final reads = heldReadsOf(source).length;
        final move = store.requestMove(
          taken[13]!.copyWith(
            start: ny(2026, 12, 13, 20),
            end: ny(2026, 12, 13, 21),
          ),
        );
        await settle();
        expect(heldReadsOf(source), hasLength(reads));
        expect(source.seriesWrites, isEmpty);
        storeRead.answer(series: <CalendarSeries<String>>[tokyo]);
        await settle();
        final series = source.seriesWrites.single.series.single;
        expect(series.id, "tokyo");
        expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
        expect((await move).start, at(ny(2026, 12, 13, 20)));
      });

      group("of a daily series", () {
        final daily = weekly(
          id: "daily",
          first: date(2026, 12, 1),
          rule: CalendarDailyRecurrence(),
        );

        test("a move reads the days around the key's date emptied "
            "again", () async {
          final (:source, :store, :taken) = await droppedSeriesStore(
            daily,
            days: const <int>[7],
          );
          final week1 = lastRead(source);
          expect(daysOf(week1.read), (
            first: date(2026, 12, 7),
            last: date(2026, 12, 13),
          ));
          var reads = heldReadsOf(source).length;
          final move = store.requestMove(
            movedTo(taken[7]!, ny(2026, 12, 7, 11)),
          );
          expect(heldReadsOf(source), hasLength(reads));
          store.prefetch(date(2026, 12, 1), date(2026, 12, 6));
          lastRead(source).answer(series: <CalendarSeries<String>>[daily]);
          await settle();
          expect(store.storedSeries("daily"), daily);
          store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
          lastRead(source).answer();
          await settle();
          expect(store.storedSeries("daily"), isNull);
          expect(source.seriesWrites, isEmpty);
          reads = heldReadsOf(source).length;
          week1.answer();
          await settle();
          final own = heldReadsOf(source).skip(reads).where((read) {
            return read.first == dayNumberOf(5) && read.last == dayNumberOf(9);
          }).toList();
          expect(own, hasLength(1));
          expect(own.single.series, isNotNull);
          expect(source.seriesWrites, isEmpty);
          own.single.answer(series: <CalendarSeries<String>>[daily]);
          await settle();
          final series = source.seriesWrites.single.series.single;
          expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
          expect(
            series.changes[date(2026, 12, 7)]!.times!.start,
            at(ny(2026, 12, 7, 11)),
          );
          expect((await move).start, at(ny(2026, 12, 7, 11)));
        });

        test("a create of a live occurrence's id is refused once the read "
            "brings the series back", () async {
          final (:source, :store, :taken) = await droppedSeriesStore(
            daily,
            days: const <int>[7],
          );
          final week1 = lastRead(source);
          final reads = heldReadsOf(source).length;
          final create = store.create(draftOf("daily", 8));
          expect(heldReadsOf(source), hasLength(reads));
          week1.answer(series: <CalendarSeries<String>>[daily]);
          await expectLater(
            create,
            throwsA(
              isA<ArgumentError>().having((error) {
                return error.name;
              }, "name", "draft"),
            ),
          );
          expect(source.seriesWrites, isEmpty);
          expect(source.created, isEmpty);
        });

        test("a create of a cancelled occurrence's id restores it once the "
            "read brings the series back", () async {
          final (:source, :store, :taken) = await droppedSeriesStore(
            daily,
            days: const <int>[7],
          );
          final week1 = lastRead(source);
          final create = store.create(draftOf("daily", 8));
          week1.answer(
            series: <CalendarSeries<String>>[
              daily.copyWith(cancelled: <DateTime>[date(2026, 12, 8)]),
            ],
          );
          await settle();
          final series = source.seriesWrites.single.series.single;
          expect(series.id, "daily");
          expect(series.cancelled, isEmpty);
          expect(
            (await create).occurrenceKey,
            occurrenceKeyOf("daily@2026-12-08"),
          );
        });

        test("an update keeping its times passes the hours once the read "
            "brings the series back", () async {
          final (:source, :store, :taken) = await droppedSeriesStore(
            daily,
            days: const <int>[7],
            beforeDrop: (store) {
              store.hours = CalendarDayHours(600, 1080);
            },
          );
          final week1 = lastRead(source);
          final update = store.update(taken[7]!.copyWith(title: "Retro"));
          week1.answer(series: <CalendarSeries<String>>[daily]);
          await settle();
          final series = source.seriesWrites.single.series.single;
          expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
          expect(series.changes[date(2026, 12, 7)]!.title, "Retro");
          expect((await update).title, "Retro");
        });
      });
    });
  });

  group("CSW11 a series write held", () {
    test("across dispose completes with the answer", () async {
      final (:source, :store) = shown();
      source.holdsSeriesWrites = true;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      disposeStore(store);
      final answer = source.storedWrite(source.seriesWrites.single);
      source.heldSeriesWrites.single.complete(answer);
      final result = await write;
      expect(result.series, answer.series);
    });

    test("across a zone change is applied on the new zone's clock", () async {
      final (:source, :store) = shown(first: date(2026, 12, 7), last: date(2026, 12, 13));
      source.holdsSeriesWrites = true;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      source.answersNow = false;
      store.zone = losAngeles;
      expect(source.reads, isNotEmpty);
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      final occurrence = occurrenceOn(store, 7);
      expect(occurrence.start.isAtSameMomentAs(ny(2026, 12, 7, 10)), isTrue);
      expect((occurrence.start as tz.TZDateTime).location, losAngeles);
      expect(store.isPending("standup@2026-12-07"), isFalse);
      expect(store.isPending("standup@2026-12-14"), isFalse);
    });
  });

  test("CSW12 a store over no series source visits and reads as it did", () {
    final source = HeldZonedSource()
      ..answersNow = true
      ..entriesOf = (read) {
        return <CalendarEntry<String>>[
          for (final day in <int>[7, 8, 9])
            timedEntry("a$day", ny(2026, 12, day, 9), ny(2026, 12, day, 10)),
          timedEntry(
            "b",
            ny(2026, 12, 10, 9),
            ny(2026, 12, 10, 10),
            resources: <CalendarResource>{stylistB},
          ),
        ];
      };
    final store = seriesStoreOf(source);
    showWeek1(store);
    final before = debugBookedEntryVisitCount;
    store.visitBooked(
      <CalendarResource>{stylistA},
      date(2026, 12, 7),
      date(2026, 12, 14),
      (entry) {
        return false;
      },
    );
    expect(debugBookedEntryVisitCount - before, 3);
    expect(source.readsNow, hasLength(1));
    expect(source.calls, 1);
  });

  test("CSW13 an answer a read sent since its send left out on a day it "
      "makes is kept out", () async {
    final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    final write = store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
        scope: CalendarEditScope.all,
      ),
      unrestricted,
    );
    expect(source.seriesWrites, hasLength(1));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer();
    await settle();
    expect(store.storedSeries("standup"), isNull);
    final answer = source.storedWrite(source.seriesWrites.single);
    source.heldSeriesWrites.single.complete(answer);
    final result = await write;
    expect(result.series, answer.series);
    expect(store.storedSeries("standup"), isNull);
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    expect(shownOn(store, date(2026, 12, 14)), isEmpty);
    expect(store.isPending("standup@2026-12-07"), isFalse);
    expect(store.isStale(date(2026, 12, 14)), isTrue);
  });

  group("CSW14 an answer and a read sent since that leaves the series out", () {
    Future<
      ({
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
        Future<CalendarSeriesWrite<String>> write,
      })
    >
    sent() async {
      final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      return (source: source, store: store, write: write);
    }

    Future<void> expectReadAgain(
      HeldZonedSeriesSource source,
      CachingCalendarStore<String> store,
      int reads,
    ) async {
      final again = heldReadsOf(source);
      expect(again, hasLength(reads + 1));
      expect(daysOf(again.last.read), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 7),
      ));
      expect(again.last.series, isNotNull);
      final moved = weekly(hour: 10);
      again.last.answer(series: <CalendarSeries<String>>[moved]);
      await settle();
      expect(
        occurrenceOn(store, 7).start.isAtSameMomentAs(ny(2026, 12, 7, 10)),
        isTrue,
      );
      expect(store.storedSeries("standup"), moved);
    }

    test("read answered first", () async {
      final (:source, :store, :write) = await sent();
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final read = lastRead(source);
      read.answer();
      await settle();
      final reads = heldReadsOf(source).length;
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      await expectReadAgain(source, store, reads);
    });

    test("write answered first", () async {
      final (:source, :store, :write) = await sent();
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final read = lastRead(source);
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      final reads = heldReadsOf(source).length;
      read.answer();
      await settle();
      await expectReadAgain(source, store, reads);
    });

    test("prefetch of days it opens answered after the write", () async {
      final (:source, :store, :write) = await sent();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final read = lastRead(source);
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await write;
      final reads = heldReadsOf(source).length;
      read.answer();
      await settle();
      final on14 = occurrenceOn(store, 14);
      expect(on14.start.isAtSameMomentAs(ny(2026, 12, 14, 10)), isTrue);
      expect(store.isStale(date(2026, 12, 14)), isTrue);
      final again = heldReadsOf(source);
      expect(again, hasLength(reads + 1));
      expect(daysOf(again.last.read), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 7),
      ));
    });
  });

  test("CSW15 the shown range's changed days are read once after the whole "
      "answer", () async {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    var held = weekly(
      changes: <DateTime, CalendarOccurrenceChange<String>>{
        date(2026, 12, 14): ownTimes(ny(2026, 12, 14, 11)),
        date(2026, 12, 28): ownTimes(ny(2026, 12, 28, 11)),
      },
    );
    final source = HeldZonedSeriesSource()
      ..answersNow = true
      ..holdsSeriesWrites = true
      ..seriesOf = (read) {
        return <CalendarSeries<String>>[held];
      };
    final store = seriesStoreOf(source, changes: changes.stream);
    store.show(date(2026, 12, 7), date(2027, 1, 3));
    final write = store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: occurrenceOn(store, 7),
        scope: CalendarEditScope.all,
        rule: everyOtherMonday,
      ),
      unrestricted,
    );
    final sent = source.seriesWrites.single;
    expect(sent.detached, hasLength(2));
    expect(
      sent.detached.every((entry) {
        return entry.id == null;
      }),
      isTrue,
    );
    changes.add(
      CalendarEntryPut<String>(
        timedEntry("d1", ny(2026, 12, 14, 15), ny(2026, 12, 14, 16)),
      ),
    );
    changes.add(
      CalendarEntryPut<String>(
        timedEntry("d2", ny(2026, 12, 28, 15), ny(2026, 12, 28, 16)),
      ),
    );
    held = sent.series.single;
    final reads = source.readsNow.length;
    final answer = source.storedWrite(sent);
    expect(answer.detached.map((entry) {
      return entry.id;
    }), <String>["d1", "d2"]);
    source.heldSeriesWrites.single.complete(answer);
    final result = await write;
    expect(result.series, answer.series);
    expect(source.readsNow, hasLength(reads + 1));
    expect(daysOf(source.readsNow.last), (
      first: date(2026, 12, 14),
      last: date(2026, 12, 28),
    ));
  });

  test("CSW16 a kept answer keeps its record's clock, which a read sent "
      "before the write then drops", () async {
    final ended = weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));
    final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[ended]);
    await settle();
    store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
    final invalidated = lastRead(source);
    final write = store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 8, 9)),
        scope: CalendarEditScope.all,
        ending: const CalendarRecurrenceEnd.never(),
      ),
      unrestricted,
    );
    final sent = source.seriesWrites.single;
    expect(sent.series.single.rule, mondays.shiftedBy(1));
    expect(sent.series.single.ending, const CalendarRecurrenceEnd.never());
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer();
    await settle();
    expect(store.isRead(date(2026, 12, 15)), isTrue);
    final answer = source.storedWrite(sent);
    source.heldSeriesWrites.single.complete(answer);
    final result = await write;
    expect(result.series, answer.series);
    expect(store.storedSeries("standup"), ended);
    invalidated.answer();
    await settle();
    expect(store.storedSeries("standup"), isNull);
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
  });

  group("CSW17 a series write whose series a drop removed", () {
    test("reads the key's date's emptied day and writes once it brings the "
        "series back", () async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      final entry = occurrenceOn(store, 14);
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final storeRead = lastRead(source);
      expect(daysOf(storeRead.read), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 7),
      ));
      final reads = heldReadsOf(source).length;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: entry.copyWith(title: "Retro"),
          scope: CalendarEditScope.thisOccurrence,
        ),
        unrestricted,
      );
      final own = heldReadsOf(source);
      expect(own, hasLength(reads + 1));
      expect(daysOf(own.last.read), (
        first: date(2026, 12, 14),
        last: date(2026, 12, 14),
      ));
      expect(own.last.series, isNotNull);
      await settle();
      expect(source.seriesWrites, isEmpty);
      own.last.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      final series = source.seriesWrites.single.series.single;
      expect(series.id, "standup");
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      expect(series.changes[date(2026, 12, 14)]!.title, "Retro");
      expect((await write).series.single, series);
    });

    group("of a daily series dropped twice", () {
      final daily = weekly(
        id: "daily",
        first: date(2026, 12, 1),
        rule: CalendarDailyRecurrence(),
      );

      /// The store with `daily`'s record dropped twice while the write
      /// waits on week 1's read, which then answers with no series.
      Future<
        ({
          HeldZonedSeriesSource source,
          CachingCalendarStore<String> store,
          Future<CalendarSeriesWrite<String>> write,
          HeldRead own,
        })
      >
      droppedTwice() async {
        final source = HeldZonedSeriesSource();
        final store = seriesStoreOf(source);
        showWeek1(store);
        lastRead(source).answer(series: <CalendarSeries<String>>[daily]);
        await settle();
        store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
        lastRead(source).answer(series: <CalendarSeries<String>>[daily]);
        await settle();
        final entry = occurrenceOn(store, 7);
        store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
        lastRead(source).answer();
        await settle();
        final week1 = lastRead(source);
        expect(daysOf(week1.read), (
          first: date(2026, 12, 7),
          last: date(2026, 12, 13),
        ));
        var reads = heldReadsOf(source).length;
        final write = store.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: entry.copyWith(title: "Retro"),
            scope: CalendarEditScope.thisOccurrence,
          ),
          unrestricted,
        );
        expect(heldReadsOf(source), hasLength(reads));
        store.prefetch(date(2026, 12, 1), date(2026, 12, 6));
        lastRead(source).answer(series: <CalendarSeries<String>>[daily]);
        await settle();
        expect(store.storedSeries("daily"), daily);
        store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
        lastRead(source).answer();
        await settle();
        expect(store.storedSeries("daily"), isNull);
        expect(source.seriesWrites, isEmpty);
        reads = heldReadsOf(source).length;
        week1.answer();
        await settle();
        final own = heldReadsOf(source).where((read) {
          return read.first == dayNumberOf(5) && read.last == dayNumberOf(9);
        }).toList();
        expect(own, hasLength(1));
        expect(own.single.series, isNotNull);
        expect(source.seriesWrites, isEmpty);
        return (source: source, store: store, write: write, own: own.single);
      }

      test("reads the days around the key's date emptied again", () async {
        final (:source, :store, :write, :own) = await droppedTwice();
        own.answer(series: <CalendarSeries<String>>[daily]);
        await settle();
        final reads = heldReadsOf(source).length;
        final series = source.seriesWrites.single.series.single;
        expect(series.id, "daily");
        expect(series.changes.keys, <DateTime>[date(2026, 12, 7)]);
        expect(series.changes[date(2026, 12, 7)]!.title, "Retro");
        expect((await write).series.single, series);
        expect(heldReadsOf(source), hasLength(reads));
      });

      test("fails with that read's error", () async {
        final (:source, :store, :write, :own) = await droppedTwice();
        const failure = WriteFailure("E");
        own.fail(failure);
        await expectLater(write, throwsA(same(failure)));
        expect(source.seriesWrites, isEmpty);
        expect(store.isPending("daily@2026-12-07"), isFalse);
      });
    });
  });

  group("CSW18 a write of a series locks it from its call to its end", () {
    test("a series write waiting on a create refuses every other write on "
        "its series' occurrences", () async {
      final (:source, :store) = shown();
      source.holdsSeriesWrites = true;
      final create = store.createSeries(weekly(id: null), unrestricted);
      expect(source.seriesWrites, hasLength(1));
      final updated = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: movedTo(occurrenceOn(store, 7), ny(2026, 12, 7, 10)),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      await settle();
      expect(source.seriesWrites, hasLength(1));
      expect(store.isPending("standup@2026-12-07"), isTrue);
      final calls = source.calls;
      final on14 = occurrenceOn(store, 14);
      await expectLater(
        store.updateOccurrences(
          CalendarOccurrenceEdit<String>(
            entry: on14.copyWith(title: "Retro"),
            scope: CalendarEditScope.thisOccurrence,
          ),
          unrestricted,
        ),
        throwsA(pendingOf("standup@2026-12-07")),
      );
      await expectLater(
        store.deleteOccurrences(
          CalendarOccurrenceDelete(
            id: on14.id!,
            scope: CalendarEditScope.thisOccurrence,
          ),
          unrestricted,
        ),
        throwsA(pendingOf("standup@2026-12-07")),
      );
      await expectLater(
        store.requestMove(movedTo(on14, ny(2026, 12, 14, 11))),
        throwsA(pendingOf("standup@2026-12-07")),
      );
      expect(source.calls, calls);
      source.heldSeriesWrites.first.complete(
        source.storedWrite(source.seriesWrites.first),
      );
      await create;
      await settle();
      expect(source.seriesWrites, hasLength(2));
      final sent = source.seriesWrites.last.series.single;
      expect(sent.id, "standup");
      expect(sent.startMinute, 600);
      source.heldSeriesWrites.last.complete(
        source.storedWrite(source.seriesWrites.last),
      );
      expect((await updated).series.single, sent);
    });

    test("a create under the id of a series whose write of an occurrence "
        "reads is refused before that read answers", () async {
      final (:source, :store, :taken) = await droppedSeriesStore(standup);
      final reads = heldReadsOf(source).length;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: taken[14]!.copyWith(title: "Retro"),
          scope: CalendarEditScope.thisOccurrence,
        ),
        unrestricted,
      );
      expect(heldReadsOf(source), hasLength(reads + 1));
      final calls = source.calls;
      await expectLater(
        store.createSeries(standup, unrestricted),
        throwsA(pendingOf("standup@2026-12-14")),
      );
      expect(source.calls, calls);
      heldReadsOf(source).last.answer(
        series: <CalendarSeries<String>>[standup],
      );
      await settle();
      expect(source.seriesWrites, hasLength(1));
      await write;
    });

    test("a create of a series under its id locks that id", () async {
      final (:source, :store) = shown();
      source.holdsSeriesWrites = true;
      final gym = gymSeries;
      final create = store.createSeries(gym, unrestricted);
      expect(source.seriesWrites, hasLength(1));
      final calls = source.calls;
      final retitle = CalendarOccurrenceEdit<String>(
        entry: gym.occurrenceOn(date(2026, 12, 29))!.copyWith(title: "Spin"),
        scope: CalendarEditScope.thisOccurrence,
      );
      await expectLater(
        store.createSeries(gym, unrestricted),
        throwsA(pendingOf("gym")),
      );
      await expectLater(
        store.updateOccurrences(retitle, unrestricted),
        throwsA(pendingOf("gym")),
      );
      expect(source.calls, calls);
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      await create;
      final updated = store.updateOccurrences(retitle, unrestricted);
      await settle();
      expect(source.calls, calls + 1);
      expect(source.seriesWrites, hasLength(2));
      final sent = source.seriesWrites.last.series.single;
      expect(sent.id, "gym");
      expect(sent.changes.keys, <DateTime>[date(2026, 12, 29)]);
      expect(sent.changes[date(2026, 12, 29)]!.title, "Spin");
      source.heldSeriesWrites.last.complete(
        source.storedWrite(source.seriesWrites.last),
      );
      expect((await updated).series.single, sent);
    });
  });
}

/// A matcher of a [CalendarWritePendingException] of [id].
Matcher pendingOf(String id) {
  return isA<CalendarWritePendingException>().having((error) {
    return error.id;
  }, "id", id);
}

/// `gym`, a weekly series of that id on [stylistB] on Tuesdays 09:00 to
/// 10:00 New York from 2026-12-29, never ending, naming New York.
CalendarSeries<String> get gymSeries {
  return weekly(
    id: "gym",
    first: date(2026, 12, 29),
    rule: CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[1])),
    resources: <CalendarResource>{stylistB},
  );
}

/// The day number of 2026-12-[day].
int dayNumberOf(int day) {
  return CalendarDates.dayNumber(date(2026, 12, day));
}

/// The key `id` names.
CalendarOccurrenceKey occurrenceKeyOf(String id) {
  final at = id.lastIndexOf("@");
  final day = DateTime.parse(id.substring(at + 1));
  return CalendarOccurrenceKey(
    seriesId: id.substring(0, at),
    date: date(day.year, day.month, day.day),
  );
}
