/// The caching store's series write checks over a series source: the
/// writes in flight at the call they wait for, the days they read through
/// the store, one read per run and no day twice, the changed days they
/// take as the store holds them, and the refusal of a write the store's
/// reads show to conflict.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';

/// The error a test fails a source call with.
final class CheckFailure implements Exception {
  const CheckFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// What a check test's source holds: its entries and its series, each
/// answered by the reads whose instants it has a part in.
final class Held {
  Held({List<CalendarEntry<String>>? entries, List<CalendarSeries<String>>? series})
    : entries = entries ?? <CalendarEntry<String>>[blocker],
      series = series ?? <CalendarSeries<String>>[];

  List<CalendarEntry<String>> entries;
  List<CalendarSeries<String>> series;

  /// The entries with a part in [read]'s instants.
  List<CalendarEntry<String>> entriesOf(CalendarZonedRead read) {
    return <CalendarEntry<String>>[
      for (final entry in entries)
        if (entry.start.isBefore(read.end) && entry.end.isAfter(read.first))
          entry,
    ];
  }

  /// The series with a live occurrence with a part in [read]'s instants.
  List<CalendarSeries<String>> seriesOf(CalendarZonedRead read) {
    final first = CalendarDates.dayNumber(read.first);
    final last = CalendarDates.dayNumber(read.last);
    return <CalendarSeries<String>>[
      for (final one in series)
        if (one
            .occurrencesBetween(
              CalendarDates.dateOfDayNumber(first - 1),
              CalendarDates.dateOfDayNumber(last + 1),
            )
            .any((occurrence) {
              return occurrence.start.isBefore(read.end) &&
                  occurrence.end.isAfter(read.first);
            }))
          one,
    ];
  }
}

/// `blocker`, an entry on [stylistA] on 2027-06-28 09:00 to 10:00 New
/// York.
CalendarEntry<String> get blocker {
  return timedEntry("blocker", ny(2027, 6, 28, 9), ny(2027, 6, 28, 10));
}

/// A source holding [held], answering within the call where [answersNow].
HeldZonedSeriesSource sourceOf(Held held, {bool answersNow = true}) {
  return _wired(HeldZonedSeriesSource(), held, answersNow);
}

/// An availability source holding [held] that limits no one.
HeldAvailabilitySeriesSource availabilitySourceOf(
  Held held, {
  bool answersNow = true,
}) {
  final source = _wired(HeldAvailabilitySeriesSource(), held, answersNow);
  source.availabilityOf = (read) {
    return CalendarSourceAvailability();
  };
  return source;
}

S _wired<S extends HeldSeriesCalls>(S source, Held held, bool answersNow) {
  source
    ..answersNow = answersNow
    ..entriesOf = held.entriesOf
    ..seriesOf = held.seriesOf;
  return source;
}

/// Answers every held entries call of [source] from [held] and every held
/// series call likewise, then settles.
Future<void> answerAll(HeldSeriesCalls source, Held held) async {
  for (final read in heldReadsOf(source)) {
    if (!read.entries.completer.isCompleted) {
      read.answer(entries: held.entriesOf(read.read), series: held.seriesOf(read.read));
    }
  }
  if (source is HeldAvailabilitySeriesSource) {
    for (final call in source.availabilityReads) {
      if (!call.completer.isCompleted) {
        call.answer(CalendarSourceAvailability());
      }
    }
  }
  await settle();
}

/// The day number of [day].
int dayOf(DateTime day) {
  return CalendarDates.dayNumber(day);
}

/// The days of [read] as day numbers.
({int first, int last}) numbersOf(CalendarZonedRead read) {
  return (
    first: CalendarDates.dayNumber(read.first),
    last: CalendarDates.dayNumber(read.last),
  );
}

/// The one-day read of [day] as day numbers.
({int first, int last}) oneDay(DateTime day) {
  return (first: dayOf(day), last: dayOf(day));
}

/// The occurrence of a series [store] shows on [day].
CalendarEntry<String> occurrenceOn(CalendarStore<String> store, DateTime day) {
  return store.entriesOn(day).single.entry;
}

/// An edit of `all` on `standup@2026-12-07` as [store] shows it, moved to
/// 10:00.
CalendarOccurrenceEdit<String> moveAllTo10(CalendarStore<String> store) {
  final shown = occurrenceOn(store, date(2026, 12, 7));
  return CalendarOccurrenceEdit<String>(
    entry: shown.copyWith(start: ny(2026, 12, 7, 10), end: ny(2026, 12, 7, 11)),
    scope: CalendarEditScope.all,
  );
}

/// A matcher of a [CalendarSeriesRefusedException] naming [id] alone with
/// one problem matching [problem].
Matcher refusedNaming(String id, Matcher problem) {
  return isA<CalendarSeriesRefusedException>().having(
    (error) {
      return error.refused;
    },
    "refused",
    allOf(
      hasLength(1),
      contains(
        isA<CalendarOccurrenceCheck>()
            .having((check) {
              return check.key.entryId;
            }, "key", id)
            .having((check) {
              return check.problems;
            }, "problems", contains(problem)),
      ),
    ),
  );
}

/// A matcher of a [CalendarScheduleOverlapRefused] of the entry [id].
Matcher overlapOf(String id) {
  return isA<CalendarScheduleOverlapRefused<String>>().having((problem) {
    return problem.other.id;
  }, "other", id);
}

/// Whether [future] has completed, as noted by a callback.
final class Completion<T> {
  Completion(Future<T> future) {
    unawaited(
      future.then(
        (_) {
          done = true;
        },
        onError: (Object error) {
          done = true;
          this.error = error;
        },
      ),
    );
  }

  bool done = false;
  Object? error;
}

void main() {
  ensureZones();

  test("CSC1 a series write's check reads each unread day it needs once, "
      "and refuses a conflict those reads bring", () async {
    final held = Held();
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    final reads = source.readsNow.length;
    await expectLater(
      store.createSeries(standup, noOverlaps()),
      throwsA(refusedNaming("standup@2027-06-28", overlapOf("blocker"))),
    );
    expect(source.seriesWrites, isEmpty);
    final sent = source.readsNow.sublist(reads);
    expect(sent, hasLength(52));
    expect(source.seriesReadsNow.sublist(reads), hasLength(52));
    final days = <int>{};
    for (final read in sent) {
      final (:first, :last) = numbersOf(read);
      expect(first, last);
      expect(days.add(first), isTrue);
    }
    expect(days.first, dayOf(date(2026, 12, 14)));
    expect(days.last, dayOf(date(2027, 12, 6)));
    for (final day in days) {
      expect(CalendarDates.dateOfDayNumber(day).weekday, DateTime.monday);
    }
  });

  test("CSC2 a check's read that fails fails the write with its error", () async {
    final held = Held();
    final source = sourceOf(held);
    const failure = CheckFailure("E");
    source.readErrorOf = (read) {
      return CalendarDates.dayNumber(read.first) == dayOf(date(2027, 1, 4))
          ? failure
          : null;
    };
    final store = seriesStoreOf(source);
    showWeek1(store);
    await expectLater(
      store.createSeries(standup, noOverlaps()),
      throwsA(same(failure)),
    );
    expect(source.seriesWrites, isEmpty);
  });

  test("CSC3 the check takes a read in flight that fills the day it "
      "needs", () async {
    final held = Held();
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    final reads = source.reads.length;
    final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
    expect(source.reads, hasLength(reads));
    await settle();
    expect(source.seriesWrites, isEmpty);
    lastRead(source).answer();
    expect((await write).series.single.id, "standup");
    expect(source.seriesWrites, hasLength(1));
  });

  group("CSC4 a check waiting on a read", () {
    test("fails at a zone change", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      final write = store.createSeries(standup, noOverlaps());
      store.zone = losAngeles;
      await expectLater(write, throwsA(isA<StateError>()));
      expect(source.seriesWrites, isEmpty);
    });

    test("fails at dispose", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      final write = store.createSeries(standup, noOverlaps());
      disposeStore(store);
      await expectLater(write, throwsA(isA<StateError>()));
      expect(source.seriesWrites, isEmpty);
    });
  });

  test("CSC5 a needed day a failed read marked while unread is read", () async {
    final held = Held();
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    store.prefetch(date(2026, 12, 14), date(2026, 12, 14));
    lastRead(source).fail(const CheckFailure("E"));
    await settle();
    expect(store.readFailed(date(2026, 12, 14)), isTrue);
    final reads = source.reads.length;
    final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
    expect(source.reads, hasLength(reads + 1));
    expect(numbersOf(source.reads.last.read), oneDay(date(2026, 12, 14)));
    lastRead(source).answer();
    expect((await write).series.single.id, "standup");
    expect(source.seriesWrites, hasLength(1));
  });

  test("CSC6 one read reads a run of unread days", () async {
    final held = Held();
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    final reads = source.readsNow.length;
    await expectLater(
      store.createSeries(
        weekly(id: "daily", rule: CalendarDailyRecurrence()),
        noOverlaps(),
      ),
      throwsA(refusedNaming("daily@2027-06-28", overlapOf("blocker"))),
    );
    final sent = source.readsNow.sublist(reads);
    expect(sent, hasLength(1));
    expect(source.seriesReadsNow.sublist(reads), hasLength(1));
    expect(numbersOf(sent.single), (
      first: dayOf(date(2026, 12, 14)),
      last: dayOf(date(2027, 12, 6)),
    ));
  });

  test("CSC7 an edit is computed again from a record a put changed while "
      "the check waited", () async {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final held = Held(series: <CalendarSeries<String>>[standup]);
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source, changes: changes.stream);
    showWeek1(store);
    await answerAll(source, held);
    final write = store.updateOccurrences(
      moveAllTo10(store),
      noOverlaps(horizonDays: 14),
    );
    expect(numbersOf(lastRead(source).read), oneDay(date(2026, 12, 14)));
    changes.add(CalendarSeriesPut<String>(weekly(title: "Retro")));
    lastRead(source).answer();
    await write;
    final sent = source.seriesWrites.single.series.single;
    expect(sent.startMinute, 600);
    expect(sent.title, "Retro");
  });

  test("CSC8 a write whose check reads within the call stores its answer "
      "and reads nothing after", () async {
    final held = Held(series: <CalendarSeries<String>>[standup]);
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    final reads = source.readsNow.length;
    final write = store.updateOccurrences(
      moveAllTo10(store),
      noOverlaps(horizonDays: 14),
    );
    expect(source.readsNow, hasLength(reads + 1));
    expect(numbersOf(source.readsNow.last), oneDay(date(2026, 12, 14)));
    final result = await write;
    for (final day in <int>[7, 14]) {
      final shown = occurrenceOn(store, date(2026, 12, day));
      expect(shown.start.isAtSameMomentAs(ny(2026, 12, day, 10)), isTrue);
    }
    expect(store.storedSeries("standup"), result.series.single);
    expect(source.readsNow, hasLength(reads + 1));
  });

  test("CSC9 a series booked on no resource reads nothing", () async {
    final held = Held();
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    final reads = source.readsNow.length;
    await store.createSeries(
      weekly(resources: const <CalendarResource>{}),
      noOverlaps(),
    );
    expect(source.readsNow, hasLength(reads));
    expect(store.isRead(date(2026, 12, 14)), isFalse);
    expect(store.isRead(date(2027, 6, 28)), isFalse);
    expect(source.seriesWrites, hasLength(1));
  });

  test("CSC10 an edit is computed again from a record the check's read "
      "changed", () async {
    final held = Held(series: <CalendarSeries<String>>[standup]);
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    final write = store.updateOccurrences(
      moveAllTo10(store),
      noOverlaps(horizonDays: 14),
    );
    final read = lastRead(source);
    expect(numbersOf(read.read), oneDay(date(2026, 12, 14)));
    read.answer(series: <CalendarSeries<String>>[weekly(title: "Retro")]);
    await write;
    final sent = source.seriesWrites.single.series.single;
    expect(sent.startMinute, 600);
    expect(sent.title, "Retro");
  });

  group("CSC11 a series write waits for a series write in flight at its "
      "call", () {
    final retro = weekly(id: null, hour: 9, minute: 30, title: "retro");

    test("and is checked against its answer", () async {
      final held = Held();
      final source = sourceOf(held)..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final first = store.createSeries(weekly(id: null), noOverlaps(horizonDays: 7));
      final reads = source.readsNow.length;
      final second = store.createSeries(retro, noOverlaps(horizonDays: 7));
      await settle();
      expect(source.readsNow, hasLength(reads));
      expect(source.seriesWrites, hasLength(1));
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
      expect((await first).series.single.id, "s1");
      await expectLater(
        second,
        throwsA(refusedNaming("series-1@2026-12-07", overlapOf("s1@2026-12-07"))),
      );
      expect(source.seriesWrites, hasLength(1));
    });

    test("that fails, and is then sent", () async {
      final held = Held();
      final source = sourceOf(held)..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final first = store.createSeries(weekly(id: null), noOverlaps(horizonDays: 7));
      final second = store.createSeries(retro, noOverlaps(horizonDays: 7));
      source.holdsSeriesWrites = false;
      const failure = CheckFailure("E");
      source.heldSeriesWrites.single.completeError(failure);
      await expectLater(first, throwsA(same(failure)));
      final result = await second;
      expect(result.series.single.title, "retro");
      expect(source.seriesWrites, hasLength(2));
    });

    test("and fails at a zone change", () async {
      final held = Held();
      final source = sourceOf(held)..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      unawaited(
        store
            .createSeries(weekly(id: null), noOverlaps(horizonDays: 7))
            .then((_) {}, onError: (Object error) {}),
      );
      final second = store.createSeries(retro, noOverlaps(horizonDays: 7));
      store.zone = losAngeles;
      await expectLater(second, throwsA(isA<StateError>()));
      expect(source.seriesWrites, hasLength(1));
    });

    test("and fails at dispose", () async {
      final held = Held();
      final source = sourceOf(held)..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      unawaited(
        store
            .createSeries(weekly(id: null), noOverlaps(horizonDays: 7))
            .then((_) {}, onError: (Object error) {}),
      );
      final second = store.createSeries(retro, noOverlaps(horizonDays: 7));
      disposeStore(store);
      await expectLater(second, throwsA(isA<StateError>()));
      expect(source.seriesWrites, hasLength(1));
    });
  });

  test("CSC12 a series write waits for a create in flight at its call", () async {
    final held = Held();
    final source = sourceOf(held)..holdsWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    final draft = timedEntry(null, ny(2026, 12, 7, 9), ny(2026, 12, 7, 10));
    final create = store.create(draft);
    final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
    await settle();
    expect(source.seriesWrites, isEmpty);
    source.heldWrites.single.complete(draft.copyWith(id: "c1"));
    await create;
    await expectLater(
      write,
      throwsA(refusedNaming("standup@2026-12-07", overlapOf("c1"))),
    );
    expect(source.seriesWrites, isEmpty);
  });

  group("CSC13 a series write waits for a move in flight at its call", () {
    final chair = timedEntry("chair", ny(2026, 12, 7, 11), ny(2026, 12, 7, 12));
    final moved = timedEntry("chair", ny(2026, 12, 7, 9), ny(2026, 12, 7, 10));

    test("that its source fails, and is then sent", () async {
      final held = Held(entries: <CalendarEntry<String>>[blocker, chair]);
      final source = sourceOf(held)..holdsWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final move = store.requestMove(moved);
      final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
      await settle();
      expect(source.seriesWrites, isEmpty);
      const failure = CheckFailure("E");
      source.heldWrites.single.completeError(failure);
      await expectLater(move, throwsA(same(failure)));
      expect((await write).series.single.id, "standup");
      expect(source.seriesWrites, hasLength(1));
    });

    test("that its source answers, and is refused against it", () async {
      final held = Held(entries: <CalendarEntry<String>>[blocker, chair]);
      final source = sourceOf(held)..holdsWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final move = store.requestMove(moved);
      final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
      source.heldWrites.single.complete(moved);
      await move;
      await expectLater(
        write,
        throwsA(refusedNaming("standup@2026-12-07", overlapOf("chair"))),
      );
      expect(source.seriesWrites, isEmpty);
    });
  });

  test("CSC14 a series write waits for a write of one occurrence's entry in "
      "flight at its call", () async {
    final other = weekly(id: "other", hour: 11);
    final held = Held(series: <CalendarSeries<String>>[other]);
    final source = sourceOf(held)..holdsSeriesWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    final shownOther = occurrenceOn(store, date(2026, 12, 7));
    expect(shownOther.id, "other@2026-12-07");
    final move = store.requestMove(
      shownOther.copyWith(start: ny(2026, 12, 7, 9), end: ny(2026, 12, 7, 10)),
    );
    expect(source.heldSeriesWrites, hasLength(1));
    final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
    await settle();
    expect(source.seriesWrites, hasLength(1));
    source.heldSeriesWrites.single.complete(
      source.storedWrite(source.seriesWrites.single),
    );
    await move;
    await expectLater(
      write,
      throwsA(refusedNaming("standup@2026-12-07", overlapOf("other@2026-12-07"))),
    );
    expect(source.seriesWrites, hasLength(1));
  });

  test("CSC15 a write sent after a series write's call is not waited "
      "for", () async {
    final held = Held();
    final source = sourceOf(held, answersNow: false)..holdsWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
    final read = lastRead(source);
    expect(numbersOf(read.read), oneDay(date(2026, 12, 14)));
    final create = Completion<CalendarEntry<String>>(
      store.create(
        timedEntry(
          null,
          ny(2026, 12, 8, 9),
          ny(2026, 12, 8, 10),
          resources: <CalendarResource>{stylistB},
        ),
      ),
    );
    read.answer();
    expect((await write).series.single.id, "standup");
    expect(source.seriesWrites, hasLength(1));
    expect(create.done, isFalse);
  });

  group("CSC16 the call's refusals run again after a wait", () {
    test("a create's id a read brought", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      final write = store.createSeries(
        weekly(id: "retro", hour: 13),
        noOverlaps(horizonDays: 14),
      );
      final read = lastRead(source);
      expect(numbersOf(read.read), oneDay(date(2026, 12, 14)));
      read.answer(series: <CalendarSeries<String>>[weekly(id: "retro", hour: 15)]);
      await expectLater(
        write,
        throwsA(
          isA<ArgumentError>().having((error) {
            return error.name;
          }, "name", "series"),
        ),
      );
      expect(source.seriesWrites, isEmpty);
    });

    test("an occurrence a put cancelled", () async {
      final changes = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      addTearDown(changes.close);
      final held = Held(series: <CalendarSeries<String>>[standup]);
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source, changes: changes.stream);
      showWeek1(store);
      await answerAll(source, held);
      final pending = <bool>[];
      store.addListener(() {
        pending.add(store.isPending("standup@2026-12-07"));
      });
      final write = store.updateOccurrences(
        moveAllTo10(store),
        noOverlaps(horizonDays: 14),
      );
      changes.add(
        CalendarSeriesPut<String>(
          weekly(cancelled: <DateTime>[date(2026, 12, 7)]),
        ),
      );
      final calls = pending.length;
      lastRead(source).answer();
      await expectLater(
        write,
        throwsA(
          isA<CalendarOccurrenceMissingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-12-07"),
        ),
      );
      expect(source.seriesWrites, isEmpty);
      expect(pending.length, greaterThan(calls));
      expect(pending.last, isFalse);
    });

    test("a history lock a put closed the series to, naming the occurrence "
        "at the times the store then shows", () async {
      final changes = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      addTearDown(changes.close);
      final held = Held(series: <CalendarSeries<String>>[standup]);
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source, changes: changes.stream);
      showWeek1(store);
      await answerAll(source, held);
      final rules = CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            const HistoryLockPolicy<String>(lockEarlierToday: true),
            const NoResourceOverlapsPolicy<String, Stylist>(),
          ]),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: CalendarNow(
          time: ny(2026, 12, 7, 9, 30),
          today: date(2026, 12, 7),
        ),
        horizonDays: 14,
      );
      final write = store.updateOccurrences(moveAllTo10(store), rules);
      // Setup sanity: the write waits on its check's read of days past the
      // shown week.
      expect(
        numbersOf(lastRead(source).read).first,
        greaterThan(dayOf(date(2026, 12, 13))),
      );
      final put = weekly(
        hour: 8,
        ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 7)),
      );
      held.series = <CalendarSeries<String>>[put];
      changes.add(CalendarSeriesPut<String>(put));
      final refused = expectLater(
        write,
        throwsA(
          isA<CalendarSeriesRefusedException>().having(
            (error) {
              return error.refused;
            },
            "refused",
            <Matcher>[
              isA<CalendarOccurrenceCheck>()
                  .having(
                    (check) {
                      return check.key.entryId;
                    },
                    "key",
                    "standup@2026-12-07",
                  )
                  .having(
                    (check) {
                      return check.start;
                    },
                    "start",
                    ny(2026, 12, 7, 8),
                  )
                  .having(
                    (check) {
                      return check.end;
                    },
                    "end",
                    ny(2026, 12, 7, 9),
                  )
                  .having(
                    (check) {
                      return check.problems;
                    },
                    "problems",
                    <Matcher>[isA<CalendarScheduleLocked>()],
                  ),
            ],
          ),
        ),
      );
      await answerAll(source, held);
      await refused;
    });
  });

  group("CSC17 a dispose or a zone change in the same run as the write's "
      "end, before the check resumes", () {
    final chair = timedEntry("chair", ny(2026, 12, 7, 11), ny(2026, 12, 7, 12));

    Future<void> run(void Function(CachingCalendarStore<String> store) act) async {
      final held = Held(entries: <CalendarEntry<String>>[blocker, chair]);
      final source = sourceOf(held)..holdsWritesSync = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final update = store.update(chair.copyWith(title: "Chair 2"));
      final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
      source.syncHeldWrites.single.complete(chair.copyWith(title: "Chair 2"));
      act(store);
      await update;
      await expectLater(write, throwsA(isA<StateError>()));
      expect(source.seriesWrites, isEmpty);
    }

    test("dispose", () async {
      await run(disposeStore);
    });

    test("zone change", () async {
      await run((store) {
        store.zone = losAngeles;
      });
    });
  });

  test("CSC18 a day its own read's drop emptied is read in a later round", () async {
    final other = weekly(id: "other", first: date(2026, 12, 14));
    final held = Held(series: <CalendarSeries<String>>[other]);
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(occurrenceOn(store, date(2026, 12, 14)).id, "other@2026-12-14");
    held.series = <CalendarSeries<String>>[
      weekly(
        id: "other",
        first: date(2026, 12, 14),
        ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 20)),
      ),
    ];
    final reads = source.readsNow.length;
    await expectLater(
      store.createSeries(standup, noOverlaps(horizonDays: 15)),
      throwsA(refusedNaming("standup@2026-12-14", overlapOf("other@2026-12-14"))),
    );
    final sent = source.readsNow.sublist(reads);
    expect(<({int first, int last})>[for (final read in sent) numbersOf(read)], <
      ({int first, int last})
    >[oneDay(date(2026, 12, 21)), oneDay(date(2026, 12, 14))]);
    expect(source.seriesReadsNow.sublist(reads), hasLength(2));
    expect(source.seriesWrites, isEmpty);
  });

  group("CSC19 a changed day is checked as the store holds it", () {
    final early = timedEntry("early", ny(2026, 12, 7, 9), ny(2026, 12, 7, 10));

    test("with the store's read of it held", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      held.entries = <CalendarEntry<String>>[blocker, early];
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final reads = source.reads.length;
      final write = store.createSeries(standup, noOverlaps(horizonDays: 7));
      expect(source.reads, hasLength(reads));
      expect((await write).series.single.id, "standup");
      expect(source.seriesWrites, hasLength(1));
      expect(lastRead(source).entries.completer.isCompleted, isFalse);
    });

    test("once its own read of another day answers", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
      final read = lastRead(source);
      expect(numbersOf(read.read), oneDay(date(2026, 12, 14)));
      held.entries = <CalendarEntry<String>>[blocker, early];
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final week1 = lastRead(source);
      read.answer();
      expect((await write).series.single.id, "standup");
      expect(source.seriesWrites, hasLength(1));
      expect(week1.entries.completer.isCompleted, isFalse);
    });
  });

  test("CSC20 an error on the stream of changes reads no needed day "
      "again", () async {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final held = Held();
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source, changes: changes.stream);
    showWeek1(store);
    await answerAll(source, held);
    final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
    final read = lastRead(source);
    expect(numbersOf(read.read), oneDay(date(2026, 12, 14)));
    changes.addError(const CheckFailure("lost"));
    final week1 = lastRead(source);
    expect(numbersOf(week1.read), (
      first: dayOf(date(2026, 12, 7)),
      last: dayOf(date(2026, 12, 13)),
    ));
    final reads = source.reads.length;
    read.answer();
    expect((await write).series.single.id, "standup");
    expect(source.seriesWrites, hasLength(1));
    expect(week1.entries.completer.isCompleted, isFalse);
    expect(source.reads, hasLength(reads));
  });

  test("CSC21 a day a read the check took covers past the run it took it "
      "for is read once a later drop empties it", () async {
    final other = weekly(id: "other", first: date(2026, 12, 21));
    final otherEnded = weekly(
      id: "other",
      first: date(2026, 12, 21),
      ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 27)),
    );
    final held = Held();
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
    lastRead(source).answer(series: <CalendarSeries<String>>[other]);
    await settle();
    expect(occurrenceOn(store, date(2026, 12, 21)).id, "other@2026-12-21");
    store.invalidate(date(2026, 12, 21), date(2026, 12, 27));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 27));
    final taken = lastRead(source);
    expect(numbersOf(taken.read), (
      first: dayOf(date(2026, 12, 14)),
      last: dayOf(date(2026, 12, 27)),
    ));
    var reads = heldReadsOf(source).length;
    final write = Completion<CalendarSeriesWrite<String>>(
      store.createSeries(standup, noOverlaps(horizonDays: 15)),
    );
    expect(heldReadsOf(source), hasLength(reads));
    store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
    lastRead(source).answer();
    await settle();
    expect(store.storedSeries("other"), isNull);
    reads = heldReadsOf(source).length;
    taken.answer(series: <CalendarSeries<String>>[other]);
    await settle();
    final sent = heldReadsOf(source);
    expect(sent, hasLength(reads + 1));
    expect(numbersOf(sent.last.read), oneDay(date(2026, 12, 21)));
    expect(source.seriesWrites, isEmpty);
    sent.last.answer(series: <CalendarSeries<String>>[otherEnded]);
    await settle();
    expect(write.done, isTrue);
    expect(
      write.error,
      refusedNaming("standup@2026-12-21", overlapOf("other@2026-12-21")),
    );
    expect(source.seriesWrites, isEmpty);
  });

  test("CSC21 a day its own read covered is not read again after a later "
      "drop empties it", () async {
    final other = weekly(id: "other", first: date(2026, 12, 14));
    final held = Held();
    final source = sourceOf(held, answersNow: false);
    final store = seriesStoreOf(source);
    showWeek1(store);
    await answerAll(source, held);
    final write = store.createSeries(standup, noOverlaps(horizonDays: 15));
    final reads = heldReadsOf(source);
    final own = reads.sublist(reads.length - 2);
    expect(<({int first, int last})>[for (final read in own) numbersOf(read.read)], <
      ({int first, int last})
    >[oneDay(date(2026, 12, 14)), oneDay(date(2026, 12, 21))]);
    own.first.answer(series: <CalendarSeries<String>>[other]);
    await settle();
    own.last.answer();
    expect((await write).series.single.id, "standup");
    expect(heldReadsOf(source), hasLength(reads.length));
    expect(source.seriesWrites, hasLength(1));
  });

  group("CSC22 a day a drop emptied", () {
    final other = weekly(id: "other", first: date(2026, 12, 14));
    final otherEnded = weekly(
      id: "other",
      first: date(2026, 12, 14),
      ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 20)),
    );

    test("is read by a read of its own past one sent before the drop", () async {
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      lastRead(source).answer(series: <CalendarSeries<String>>[other]);
      await settle();
      store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final before = lastRead(source);
      expect(numbersOf(before.read), (
        first: dayOf(date(2026, 12, 14)),
        last: dayOf(date(2026, 12, 20)),
      ));
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      expect(store.storedSeries("other"), isNull);
      final reads = heldReadsOf(source).length;
      final write = store.createSeries(standup, noOverlaps(horizonDays: 14));
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(numbersOf(sent.last.read), oneDay(date(2026, 12, 14)));
      sent.last.answer(series: <CalendarSeries<String>>[otherEnded]);
      await expectLater(
        write,
        throwsA(
          refusedNaming("standup@2026-12-14", overlapOf("other@2026-12-14")),
        ),
      );
      expect(source.seriesWrites, isEmpty);
    });

    test("keeps its mark across a zone change", () async {
      final chicago = tz.getLocation("America/Chicago");
      final held = Held();
      final source = sourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      lastRead(source).answer(series: <CalendarSeries<String>>[other]);
      await settle();
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      expect(store.storedSeries("other"), isNull);
      final reads = heldReadsOf(source).length;
      store.zone = chicago;
      final zoneReads = heldReadsOf(source).sublist(reads);
      expect(zoneReads, isNotEmpty);
      final write = Completion<CalendarSeriesWrite<String>>(
        store.createSeries(
          standup,
          CalendarSeriesRules<String>(
            editRules: CalendarEditRules<String>(
              policy: const NoResourceOverlapsPolicy<String, Stylist>(),
              hours: CalendarDayHours.allDay,
              slotMinutes: 15,
            ),
            now: CalendarNow(
              time: tz.TZDateTime(chicago, 2026, 12, 6, 11),
              today: date(2026, 12, 6),
            ),
            horizonDays: 14,
          ),
        ),
      );
      await settle();
      expect(heldReadsOf(source), hasLength(reads + zoneReads.length));
      expect(source.seriesWrites, isEmpty);
      expect(write.done, isFalse);
      for (final read in zoneReads) {
        final covers = read.first <= dayOf(date(2026, 12, 14)) &&
            read.last >= dayOf(date(2026, 12, 14));
        read.answer(
          series: covers ? <CalendarSeries<String>>[otherEnded] : const [],
        );
      }
      await settle();
      expect(write.done, isTrue);
      expect(
        write.error,
        refusedNaming("standup@2026-12-14", overlapOf("other@2026-12-14")),
      );
      expect(source.seriesWrites, isEmpty);
    });
  });

  group("CSC23 a needed day marked failed", () {
    CalendarSeriesRules<String> availabilityRules() {
      return CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            const NoResourceOverlapsPolicy<String, Stylist>(),
            CalendarAvailabilityRule<String>(fromReader: true),
          ]),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: CalendarNow(time: ny(2026, 12, 6, 12), today: date(2026, 12, 6)),
        horizonDays: 14,
      );
    }

    /// A store over [source] whose 2026-12-14 is read, changed and marked
    /// failed.
    CachingCalendarStore<String> marked(HeldSeriesCalls source) {
      final store = seriesStoreOf(source);
      showWeek1(store);
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return const CheckFailure("E");
      };
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return null;
      };
      expect(store.isRead(date(2026, 12, 14)), isTrue);
      expect(store.readFailed(date(2026, 12, 14)), isTrue);
      return store;
    }

    test("is read where the check visits the store's availability over "
        "it", () async {
      final source = availabilitySourceOf(Held());
      final store = marked(source);
      final reads = source.readsNow.length;
      final availabilityReads = source.availabilityReadsNow.length;
      final seriesReads = source.seriesReadsNow.length;
      final result = await store.createSeries(standup, availabilityRules());
      expect(result.series.single.id, "standup");
      expect(source.readsNow, hasLength(reads + 1));
      expect(numbersOf(source.readsNow.last), oneDay(date(2026, 12, 14)));
      expect(source.availabilityReadsNow, hasLength(availabilityReads + 1));
      expect(source.seriesReadsNow, hasLength(seriesReads + 1));
      expect(source.seriesWrites, hasLength(1));
    });

    test("is checked over the store's copy where the check visits no "
        "availability", () async {
      final source = availabilitySourceOf(Held());
      final store = marked(source);
      final reads = source.readsNow.length;
      await store.createSeries(standup, noOverlaps(horizonDays: 14));
      expect(source.readsNow, hasLength(reads));
      expect(source.seriesWrites, hasLength(1));
    });

    test("is checked over the store's copy over a source answering no "
        "availability", () async {
      for (final rules in <CalendarSeriesRules<String>>[
        availabilityRules(),
        noOverlaps(horizonDays: 14),
      ]) {
        final source = sourceOf(Held());
        final store = marked(source);
        final reads = source.readsNow.length;
        await store.createSeries(standup, rules);
        expect(source.readsNow, hasLength(reads));
        expect(source.seriesWrites, hasLength(1));
      }
    });
  });

  group("CSC24 a day marked failed", () {
    CalendarSeriesRules<String> availabilityRules(int horizonDays) {
      return CalendarSeriesRules<String>(
        editRules: CalendarEditRules<String>(
          policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
            const NoResourceOverlapsPolicy<String, Stylist>(),
            CalendarAvailabilityRule<String>(fromReader: true),
          ]),
          hours: CalendarDayHours.allDay,
          slotMinutes: 15,
        ),
        now: CalendarNow(time: ny(2026, 12, 6, 12), today: date(2026, 12, 6)),
        horizonDays: horizonDays,
      );
    }

    test("past a read in flight sent before its last fill is read by a read "
        "of its own", () async {
      final held = Held();
      final source = availabilitySourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      store.prefetch(date(2026, 12, 14), date(2026, 12, 21));
      await answerAll(source, held);
      store.invalidate(date(2026, 12, 14), date(2026, 12, 21));
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final x = lastRead(source);
      expect(numbersOf(x.read), (
        first: dayOf(date(2026, 12, 14)),
        last: dayOf(date(2026, 12, 20)),
      ));
      store.prefetch(date(2026, 12, 14), date(2026, 12, 21));
      final filling = lastRead(source);
      expect(numbersOf(filling.read), (
        first: dayOf(date(2026, 12, 14)),
        last: dayOf(date(2026, 12, 21)),
      ));
      filling.answer();
      source.availabilityReads.last.answer(CalendarSourceAvailability());
      await settle();
      store.invalidate(date(2026, 12, 14), date(2026, 12, 21));
      source.readErrorOf = (read) {
        return const CheckFailure("E");
      };
      store.prefetch(date(2026, 12, 14), date(2026, 12, 21));
      source.readErrorOf = (read) {
        return null;
      };
      expect(store.readFailed(date(2026, 12, 14)), isTrue);
      final reads = source.reads.length;
      final write = store.createSeries(standup, availabilityRules(14));
      expect(source.reads, hasLength(reads + 1));
      final own = lastRead(source);
      expect(numbersOf(own.read), oneDay(date(2026, 12, 14)));
      expect(x.entries.completer.isCompleted, isFalse);
      own.answer();
      source.availabilityReads.last.answer(CalendarSourceAvailability());
      expect((await write).series.single.id, "standup");
      expect(source.seriesWrites, hasLength(1));
    });

    test("again after its own read filled it is refused as unread", () async {
      final held = Held();
      final source = availabilitySourceOf(held, answersNow: false);
      final store = seriesStoreOf(source);
      showWeek1(store);
      await answerAll(source, held);
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      await answerAll(source, held);
      store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return const CheckFailure("E");
      };
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return null;
      };
      expect(store.readFailed(date(2026, 12, 14)), isTrue);
      final reads = heldReadsOf(source).length;
      final write = store.createSeries(standup, availabilityRules(15));
      final sent = heldReadsOf(source).sublist(reads);
      expect(<({int first, int last})>[for (final read in sent) numbersOf(read.read)], <
        ({int first, int last})
      >[oneDay(date(2026, 12, 14)), oneDay(date(2026, 12, 21))]);
      sent.first.answer();
      for (final call in source.availabilityReads) {
        if (identical(call.read, sent.first.read)) {
          call.answer(CalendarSourceAvailability());
        }
      }
      await settle();
      store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return const CheckFailure("E");
      };
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      source.readErrorOf = (read) {
        return null;
      };
      expect(store.readFailed(date(2026, 12, 14)), isTrue);
      sent.last.answer();
      for (final call in source.availabilityReads) {
        if (identical(call.read, sent.last.read)) {
          call.answer(CalendarSourceAvailability());
        }
      }
      await expectLater(
        write,
        throwsA(
          refusedNaming(
            "standup@2026-12-14",
            isA<CalendarScheduleUnreadDays>(),
          ),
        ),
      );
      expect(heldReadsOf(source), hasLength(reads + 2));
      expect(source.seriesWrites, isEmpty);
    });
  });

  group("CSC25 a series write whose own check's read dropped its series", () {
    final ended = weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));

    /// The store whose write's check read 2026-12-14 dropped `standup`,
    /// with the store's read of 2026-12-07 held.
    Future<
      ({
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
        Future<CalendarSeriesWrite<String>> write,
        HeldRead read,
      })
    >
    dropped() async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      final write = store.updateOccurrences(
        moveAllTo10(store),
        noOverlaps(horizonDays: 14),
      );
      final check = lastRead(source);
      expect(numbersOf(check.read), oneDay(date(2026, 12, 14)));
      check.answer();
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final read = lastRead(source);
      expect(numbersOf(read.read), oneDay(date(2026, 12, 7)));
      expect(source.seriesWrites, isEmpty);
      expect(store.isPending("standup@2026-12-07"), isTrue);
      return (source: source, store: store, write: write, read: read);
    }

    test("waits on the store's read of the key's date and writes once it "
        "brings the series back", () async {
      final (:source, :store, :write, :read) = await dropped();
      final reads = heldReadsOf(source).length;
      await settle();
      expect(heldReadsOf(source), hasLength(reads));
      read.answer(series: <CalendarSeries<String>>[ended]);
      await write;
      final sent = source.seriesWrites.single.series.single;
      expect(sent.startMinute, 600);
      expect(sent.ending, CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));
    });

    test("is refused once that read leaves the series out", () async {
      final (:source, :store, :write, :read) = await dropped();
      read.answer();
      await expectLater(
        write,
        throwsA(
          isA<CalendarOccurrenceMissingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-12-07"),
        ),
      );
      expect(source.seriesWrites, isEmpty);
      expect(store.isPending("standup@2026-12-07"), isFalse);
    });

    test("fails with that read's error", () async {
      final (:source, :store, :write, :read) = await dropped();
      const failure = CheckFailure("E");
      read.fail(failure);
      await expectLater(write, throwsA(same(failure)));
      expect(source.seriesWrites, isEmpty);
    });

    test("fails at a zone change", () async {
      final (:source, :store, :write, :read) = await dropped();
      store.zone = losAngeles;
      await expectLater(write, throwsA(isA<StateError>()));
      expect(source.seriesWrites, isEmpty);
    });

    test("fails at dispose", () async {
      final (:source, :store, :write, :read) = await dropped();
      disposeStore(store);
      await expectLater(write, throwsA(isA<StateError>()));
      expect(source.seriesWrites, isEmpty);
    });

    test("takes the store's read sent again where a read sent later "
        "withholds the value", () async {
      final (:source, :store, :write, :read) = await dropped();
      store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
      lastRead(source).answer();
      await settle();
      read.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final again = lastRead(source);
      expect(numbersOf(again.read), oneDay(date(2026, 12, 7)));
      final reads = heldReadsOf(source).length;
      await settle();
      expect(heldReadsOf(source), hasLength(reads));
      expect(source.seriesWrites, isEmpty);
      again.answer(series: <CalendarSeries<String>>[ended]);
      await write;
      final sent = source.seriesWrites.single.series.single;
      expect(sent.startMinute, 600);
      expect(sent.ending, CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));
    });
  });

  group("CSC26 the reads around a named occurrence's date and the check's", () {
    test("read again a day the check's read covered that a withheld value "
        "marked", () async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      final occurrence = standup.occurrenceOn(date(2026, 12, 14))!;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: occurrence.copyWith(title: "Retro"),
          scope: CalendarEditScope.thisOccurrence,
        ),
        noOverlaps(),
      );
      final check = lastRead(source);
      expect(numbersOf(check.read), oneDay(date(2026, 12, 14)));
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final reads = heldReadsOf(source).length;
      check.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(numbersOf(sent.last.read), oneDay(date(2026, 12, 14)));
      expect(sent.last.series, isNotNull);
      expect(source.seriesWrites, isEmpty);
      sent.last.answer(
        series: <CalendarSeries<String>>[
          weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 20))),
        ],
      );
      await write;
      final series = source.seriesWrites.single.series.single;
      expect(series.ending, CalendarRecurrenceEnd.onDate(date(2026, 12, 20)));
      expect(series.changes.keys, <DateTime>[date(2026, 12, 14)]);
      expect(series.changes[date(2026, 12, 14)]!.title, "Retro");
    });

    test("leave a needed day a later drop emptied to the check's own "
        "read", () async {
      final review = weekly(id: "review", hour: 10);
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(
        series: <CalendarSeries<String>>[standup, review],
      );
      await settle();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      lastRead(source).answer(
        series: <CalendarSeries<String>>[standup, review],
      );
      await settle();
      final entry = store
          .entriesOn(date(2026, 12, 14))
          .map((shown) {
            return shown.entry;
          })
          .singleWhere((shown) {
            return shown.id == "standup@2026-12-14";
          });
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer(series: <CalendarSeries<String>>[review]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      expect(numbersOf(lastRead(source).read), oneDay(date(2026, 12, 7)));
      var reads = heldReadsOf(source).length;
      final write = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: entry.copyWith(
            start: ny(2026, 12, 14, 10),
            end: ny(2026, 12, 14, 11),
          ),
          scope: CalendarEditScope.thisOccurrence,
        ),
        noOverlaps(),
      );
      var sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      final around = sent.last;
      expect(numbersOf(around.read), oneDay(date(2026, 12, 14)));
      store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedSeries("review"), isNull);
      reads = heldReadsOf(source).length;
      around.answer(series: <CalendarSeries<String>>[standup, review]);
      await settle();
      expect(store.storedSeries("standup"), standup);
      expect(store.storedSeries("review"), isNull);
      sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(numbersOf(sent.last.read), oneDay(date(2026, 12, 14)));
      expect(sent.last.series, isNotNull);
      sent.last.answer(
        series: <CalendarSeries<String>>[
          standup,
          weekly(
            id: "review",
            hour: 10,
            ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 27)),
          ),
        ],
      );
      await expectLater(
        write,
        throwsA(
          refusedNaming("standup@2026-12-14", overlapOf("review@2026-12-14")),
        ),
      );
      expect(source.seriesWrites, isEmpty);
    });
  });

  test("CSC27 a create's provisional id is picked anew after its check's "
      "reads, past a series they recorded", () async {
    final held = Held(
      series: <CalendarSeries<String>>[
        weekly(id: "series-1", first: date(2027, 1, 4)),
      ],
    );
    final source = sourceOf(held);
    final store = seriesStoreOf(source);
    showWeek1(store);
    Object? caught;
    try {
      await store.createSeries(weekly(id: null), noOverlaps());
    } on CalendarSeriesRefusedException catch (error) {
      caught = error;
    }
    expect(store.storedSeries("series-1"), isNotNull);
    expect(source.seriesWrites, isEmpty);
    final refused = (caught! as CalendarSeriesRefusedException).refused;
    expect(<String>[for (final check in refused) check.key.entryId], <String>[
      for (
        var day = dayOf(date(2027, 1, 4));
        day <= dayOf(date(2027, 12, 6));
        day += 7
      )
        CalendarOccurrenceKey(
          seriesId: "series-2",
          date: CalendarDates.dateOfDayNumber(day),
        ).entryId,
    ]);
    expect(refused.first.problems, contains(overlapOf("series-1@2027-01-04")));
  });

  group("CSC28 a zone change fails each series write waiting at it within "
      "the call that sets the zone", () {
    /// A store showing week 1 of `standup` and `other`, with a move of
    /// `other@2026-12-07` in flight, held, and a delete of
    /// `standup@2026-12-07` waiting on it, which marks that occurrence
    /// pending and locks `standup`.
    Future<
      ({
        CachingCalendarStore<String> store,
        Future<CalendarSeriesWrite<String>> delete,
      })
    >
    waiting() async {
      final held = Held(
        series: <CalendarSeries<String>>[
          standup,
          weekly(id: "other", hour: 11),
        ],
      );
      final source = sourceOf(held)..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      final other = store.storedEntry("other@2026-12-07")!;
      unawaited(
        store
            .requestMove(
              other.copyWith(
                start: ny(2026, 12, 7, 13),
                end: ny(2026, 12, 7, 14),
              ),
            )
            .then((_) {}, onError: (Object error) {}),
      );
      final delete = store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-07",
          scope: CalendarEditScope.thisOccurrence,
        ),
        unrestricted,
      );
      await settle();
      expect(source.seriesWrites, hasLength(1));
      expect(store.isPending("standup@2026-12-07"), isTrue);
      return (store: store, delete: delete);
    }

    test("ending its mark, and notifying once", () async {
      final (:store, :delete) = await waiting();
      var notified = 0;
      store.addListener(() {
        notified++;
      });
      store.zone = losAngeles;
      expect(store.isPending("standup@2026-12-07"), isFalse);
      await expectLater(delete, throwsA(isA<StateError>()));
      expect(notified, 1);
    });

    test("releasing its series' lock", () async {
      final (:store, :delete) = await waiting();
      unawaited(delete.then((_) {}, onError: (Object error) {}));
      store.zone = losAngeles;
      // The rules of [unrestricted], their current time on the store's
      // clock as it now is.
      final rules = CalendarSeriesRules<String>(
        editRules: unrestricted.editRules,
        now: CalendarNow(
          time: tz.TZDateTime(losAngeles, 2026, 12, 6, 9),
          today: date(2026, 12, 6),
        ),
      );
      final again = Completion<CalendarSeriesWrite<String>>(
        store.deleteOccurrences(
          CalendarOccurrenceDelete(
            id: "standup@2026-12-07",
            scope: CalendarEditScope.thisOccurrence,
          ),
          rules,
        ),
      );
      await settle();
      expect(again.error, isNot(isA<CalendarWritePendingException>()));
    });
  });
}
