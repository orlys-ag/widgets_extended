/// The caching store's reads over a series source: the series call of each
/// read, the series it holds against its read days, the values it applies
/// over the other read days, the series a later answer shows out of date,
/// the series changes a source announces, and the answers it refuses.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'series_source_doubles.dart';
import 'zoned_source_doubles.dart';

/// The error a test fails a source call with.
final class SeriesFailure implements Exception {
  const SeriesFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// A device-clock source that is also a series source, which a store
/// refuses.
final class DeviceWithSeries
    implements CalendarDataSource<String>, CalendarZonedSeriesSource<String> {
  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    throw UnimplementedError("A refused source is never read.");
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  Future<List<CalendarSeries<String>>> readSeries(CalendarZonedRead read) {
    throw UnimplementedError("A refused source is never read.");
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  int? get rollingHorizonDays {
    return null;
  }
}

/// A host's own change kind, which a store takes as every entry changed.
final class HostChange extends CalendarSourceChange<String> {
  const HostChange();
}

/// A host's rule making every seventh day from the first, with a
/// constructor that is not const and no `==` of its own, so each instance
/// equals only itself.
final class OpaqueMondays extends CalendarRecurrenceRule {
  // ignore: prefer_const_constructors_in_immutables
  OpaqueMondays();

  @override
  int? firstDayFrom(int first, int day) {
    final asked = day < first ? first : day;
    final offset = (asked - first) % 7;
    return offset == 0 ? asked : asked + 7 - offset;
  }
}

/// A payload whose `==` throws a [StateError].
final class ThrowingEquals {
  @override
  bool operator ==(Object other) {
    throw StateError("ThrowingEquals compared");
  }

  @override
  int get hashCode {
    return 0;
  }
}

/// A zoned source of `Object` payloads answering within the call, on every
/// read, no entry and one series [seriesOf] builds anew, the last of which
/// it keeps in [lastAnswered]; it writes nothing.
final class FreshSeriesSource
    implements
        CalendarZonedDataSource<Object>,
        CalendarZonedSeriesSource<Object> {
  FreshSeriesSource(this.seriesOf);

  final CalendarSeries<Object> Function() seriesOf;

  /// The series the last read answered.
  CalendarSeries<Object>? lastAnswered;

  /// The entries calls, one per read the store sends.
  int reads = 0;

  /// The series calls.
  int seriesReads = 0;

  @override
  Future<List<CalendarEntry<Object>>> read(CalendarZonedRead read) {
    reads++;
    return SynchronousFuture<List<CalendarEntry<Object>>>(
      <CalendarEntry<Object>>[],
    );
  }

  @override
  Future<List<CalendarSeries<Object>>> readSeries(CalendarZonedRead read) {
    seriesReads++;
    final series = seriesOf();
    lastAnswered = series;
    return SynchronousFuture<List<CalendarSeries<Object>>>(
      <CalendarSeries<Object>>[series],
    );
  }

  @override
  Future<CalendarEntry<Object>> create(CalendarEntry<Object> draft) {
    throw UnimplementedError("The tests write nothing.");
  }

  @override
  Future<CalendarEntry<Object>> replace(CalendarEntry<Object> entry) {
    throw UnimplementedError("The tests write nothing.");
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError("The tests write nothing.");
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<Object>> writeSeries(
    CalendarZonedSeriesSourceWrite<Object> write,
  ) {
    throw UnimplementedError("The tests write nothing.");
  }

  @override
  int? get rollingHorizonDays {
    return null;
  }
}

/// `standup`'s fields on Mondays from 2026-12-07 at 09:00 New York, of
/// `Object` payload [payload] and rule [rule].
CalendarSeries<Object> objectStandup(
  Object payload,
  CalendarRecurrenceRule rule,
) {
  return CalendarSeries<Object>(
    id: "standup",
    start: ny(2026, 12, 7, 9),
    end: ny(2026, 12, 7, 10),
    rule: rule,
    zone: newYork,
    title: "standup",
    color: seriesBlue,
    payload: payload,
    resources: <CalendarResource>{stylistA},
  );
}

/// The entries [store] shows on [day].
List<CalendarEntry<T>> shownOn<T>(CalendarStore<T> store, DateTime day) {
  return <CalendarEntry<T>>[for (final shown in store.entriesOn(day)) shown.entry];
}

/// The day number of [day].
int dayOf(DateTime day) {
  return CalendarDates.dayNumber(day);
}

/// A source answering within the call, its series from [seriesOf].
HeldZonedSeriesSource answeringSource(
  List<CalendarSeries<String>> Function(CalendarZonedRead read) seriesOf,
) {
  return HeldZonedSeriesSource()
    ..answersNow = true
    ..seriesOf = seriesOf;
}

void main() {
  ensureZones();

  test("CSR1 a show reads the series in the same read and answers each "
      "occurrence as an entry on the store's clock", () {
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[standup];
    });
    final store = seriesStoreOf(source);
    showWeek1(store);
    expect(source.readsNow, hasLength(1));
    expect(source.seriesReadsNow, hasLength(1));
    expect(identical(source.readsNow.single, source.seriesReadsNow.single), isTrue);
    expect(source.calls, 2);
    final shown = shownOn(store, date(2026, 12, 7));
    expect(shown, hasLength(1));
    final occurrence = shown.single;
    expect(occurrence.id, "standup@2026-12-07");
    expect(
      occurrence.occurrenceKey,
      CalendarOccurrenceKey(seriesId: "standup", date: date(2026, 12, 7)),
    );
    expect(occurrence.start, isA<tz.TZDateTime>());
    expect((occurrence.start as tz.TZDateTime).location.name, "America/New_York");
    expect(occurrence.start.isAtSameMomentAs(ny(2026, 12, 7, 9)), isTrue);
    for (var day = 8; day <= 13; day++) {
      expect(shownOn(store, date(2026, 12, day)), isEmpty);
    }
  });

  test("CSR2 a read builds a daily series' dates of its own days alone", () {
    final daily = weekly(
      id: "daily",
      first: date(2016, 12, 7),
      rule: CalendarDailyRecurrence(),
    );
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[daily];
    });
    final store = seriesStoreOf(source);
    final before = debugOccurrenceBuildCount;
    showWeek1(store);
    expect(debugOccurrenceBuildCount - before, 7);
    for (var day = 7; day <= 13; day++) {
      expect(shownOn(store, date(2026, 12, day)), hasLength(1));
    }
  });

  test("CSR3 a failed series call fails the read, and a retry reads both "
      "calls again on one read", () async {
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    final first = lastRead(source);
    const failure = SeriesFailure("E");
    first.entries.answer(const <CalendarEntry<String>>[]);
    first.series!.fail(failure);
    await settle();
    for (var day = 7; day <= 13; day++) {
      expect(store.readFailed(date(2026, 12, day)), isTrue);
    }
    expect(store.status, CalendarLoadStatus.failed);
    expect(store.loadError, same(failure));
    store.retry();
    final reads = heldReadsOf(source);
    expect(reads, hasLength(2));
    expect(source.seriesReads, hasLength(2));
    final retried = reads.last;
    expect(retried.series, isNotNull);
    expect(identical(retried.series!.read, retried.entries.read), isTrue);
    retried.answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    expect(store.status, CalendarLoadStatus.ready);
    expect(shownOn(store, date(2026, 12, 7)).single.id, "standup@2026-12-07");
  });

  test("CSR4 an invalidate re-reads the series and forgets the occurrence "
      "the source no longer holds", () {
    var series = <CalendarSeries<String>>[standup];
    final source = answeringSource((read) {
      return series;
    });
    final store = seriesStoreOf(source);
    showWeek1(store);
    expect(shownOn(store, date(2026, 12, 7)), hasLength(1));
    series = <CalendarSeries<String>>[];
    store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
    expect(source.readsNow, hasLength(2));
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
  });

  test("CSR5 a zone change reads the series again on the new zone's "
      "clock", () async {
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[standup];
    });
    final store = seriesStoreOf(source);
    showWeek1(store);
    source.answersNow = false;
    store.zone = losAngeles;
    final reads = heldReadsOf(source);
    expect(reads, isNotEmpty);
    expect(source.seriesReads, hasLength(reads.length));
    for (final read in reads) {
      expect(read.series, isNotNull);
      expect(identical(read.series!.read, read.entries.read), isTrue);
      expect(read.read.zone, losAngeles);
    }
    expect(
      reads.any((read) {
        return read.first <= dayOf(date(2026, 12, 7)) &&
            read.last >= dayOf(date(2026, 12, 13));
      }),
      isTrue,
    );
    for (final read in reads) {
      read.answer(series: <CalendarSeries<String>>[standup]);
    }
    await settle();
    final occurrence = shownOn(store, date(2026, 12, 7)).single;
    expect(occurrence.start.isAtSameMomentAs(ny(2026, 12, 7, 9)), isTrue);
    expect(occurrence.start, isA<tz.TZDateTime>());
    expect((occurrence.start as tz.TZDateTime).location, losAngeles);
  });

  group("CSR6 an answer the store refuses fails the read", () {
    void expectRefused(
      HeldZonedSeriesSource source,
      Matcher error,
    ) {
      final store = seriesStoreOf(source);
      showWeek1(store);
      for (var day = 7; day <= 13; day++) {
        expect(store.readFailed(date(2026, 12, day)), isTrue);
      }
      expect(store.loadError, error);
      expect(store.statusOf(date(2026, 12, 7), date(2026, 12, 13)),
          CalendarLoadStatus.failed);
    }

    test("a series with no id", () {
      expectRefused(
        answeringSource((read) {
          return <CalendarSeries<String>>[weekly(id: null)];
        }),
        isA<StateError>(),
      );
    });

    test("two series of one id", () {
      expectRefused(
        answeringSource((read) {
          return <CalendarSeries<String>>[standup, standup];
        }),
        isA<StateError>(),
      );
    });

    test("an entry under an occurrence's id an answered series makes", () {
      final source = answeringSource((read) {
        return <CalendarSeries<String>>[standup];
      })
        ..entriesOf = (read) {
          return <CalendarEntry<String>>[
            timedEntry(
              "standup@2026-12-07",
              ny(2026, 12, 7, 15),
              ny(2026, 12, 7, 16),
            ),
          ];
        };
      expectRefused(source, isA<StateError>());
    });

    test("an entry carrying an occurrence key", () {
      final source = answeringSource((read) {
        return <CalendarSeries<String>>[];
      })
        ..entriesOf = (read) {
          return <CalendarEntry<String>>[
            timedEntry(
              "other@2026-12-08",
              ny(2026, 12, 8, 15),
              ny(2026, 12, 8, 16),
            ).copyWith(
              occurrenceKey: CalendarOccurrenceKey(
                seriesId: "other",
                date: date(2026, 12, 8),
              ),
            ),
          ];
        };
      expectRefused(source, isA<StateError>());
    });

    test("a series naming no zone", () {
      final unzoned = CalendarSeries<String>(
        id: "standup",
        start: DateTime(2026, 12, 7, 9),
        end: DateTime(2026, 12, 7, 10),
        rule: mondays,
        title: "standup",
        color: seriesBlue,
        payload: "standup",
      );
      expectRefused(
        answeringSource((read) {
          return <CalendarSeries<String>>[unzoned];
        }),
        isA<ArgumentError>().having((error) {
          return error.name;
        }, "name", "zone"),
      );
    });

    test("a series with a plain own time", () {
      final plain = weekly(
        changes: <DateTime, CalendarOccurrenceChange<String>>{
          date(2026, 12, 14): CalendarOccurrenceChange<String>(
            times: (
              start: DateTime(2026, 12, 14, 11),
              end: DateTime(2026, 12, 14, 12),
              isAllDay: false,
            ),
          ),
        },
      );
      expectRefused(
        answeringSource((read) {
          return <CalendarSeries<String>>[plain];
        }),
        isA<ArgumentError>().having((error) {
          return error.name;
        }, "name", "times"),
      );
    });
  });

  test("CSR7 a value other than the record's builds its read's own dates, "
      "and shows on the other read days from the read's call on", () {
    final again = weekly();
    final retro = weekly(title: "Retro");
    final tuesdays = weekly(
      first: date(2026, 12, 8),
      rule: CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[1])),
    );
    var series = standup;
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source);
    showWeek1(store);
    expect(again, standup);
    expect(identical(again, series), isFalse);

    series = again;
    var reads = source.readsNow.length;
    var calls = source.calls;
    var before = debugOccurrenceBuildCount;
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(source.readsNow.length - reads, 1);
    expect(source.calls - calls, 2);
    expect(debugOccurrenceBuildCount - before, 1);

    series = retro;
    reads = source.readsNow.length;
    calls = source.calls;
    before = debugOccurrenceBuildCount;
    store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
    expect(source.readsNow.length - reads, 1);
    expect(source.calls - calls, 2);
    expect(debugOccurrenceBuildCount - before, 1);
    expect(shownOn(store, date(2026, 12, 7)).single.title, "Retro");
    expect(shownOn(store, date(2026, 12, 14)).single.title, "Retro");
    expect(store.isStale(date(2026, 12, 14)), isFalse);

    series = tuesdays;
    reads = source.readsNow.length;
    calls = source.calls;
    before = debugOccurrenceBuildCount;
    store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
    expect(source.readsNow.length - reads, 1);
    expect(source.calls - calls, 2);
    expect(debugOccurrenceBuildCount - before, 1);
    for (final day in <int>[7, 14, 21]) {
      expect(shownOn(store, date(2026, 12, day)), isEmpty);
    }
    for (final day in <int>[8, 15, 22]) {
      expect(
        shownOn(store, date(2026, 12, day)).single.id,
        "standup@2026-12-${day.toString().padLeft(2, "0")}",
      );
    }
    expect(store.isStale(date(2026, 12, 14)), isFalse);
  });

  test("CSR8 a read that leaves out a series whose occurrence it fills drops "
      "the series with every occurrence", () {
    var series = <CalendarSeries<String>>[standup];
    final source = answeringSource((read) {
      return series;
    });
    final store = seriesStoreOf(source);
    showWeek1(store);
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(shownOn(store, date(2026, 12, 14)), hasLength(1));
    series = <CalendarSeries<String>>[];
    store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    expect(shownOn(store, date(2026, 12, 14)), isEmpty);
    expect(store.storedSeries("standup"), isNull);
    expect(store.isStale(date(2026, 12, 14)), isTrue);
  });

  test("CSR9 the device constructor refuses a series source", () {
    expect(
      () {
        return CachingCalendarStore<String>(dataSource: DeviceWithSeries());
      },
      throwsA(
        isA<ArgumentError>().having((error) {
          return error.name;
        }, "name", "dataSource"),
      ),
    );
  });

  test("CSR10 announced series changes apply without a read, and a host's "
      "own change reads both calls", () {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[standup];
    });
    final store = seriesStoreOf(source, changes: changes.stream);
    showWeek1(store);
    final calls = source.calls;
    changes.add(CalendarSeriesPut<String>(weekly(hour: 10)));
    final moved = shownOn(store, date(2026, 12, 7)).single;
    expect(moved.start.isAtSameMomentAs(ny(2026, 12, 7, 10)), isTrue);
    expect(source.calls, calls);
    changes.add(const CalendarSeriesRemoved<String>("standup"));
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    expect(source.calls, calls);
    changes.add(const HostChange());
    expect(source.readsNow, hasLength(2));
    expect(source.seriesReadsNow, hasLength(2));
    expect(source.calls, calls + 2);
    expect(daysOf(source.readsNow.last), (
      first: date(2026, 12, 7),
      last: date(2026, 12, 13),
    ));
  });

  test("CSR11 a put announced while a read is in flight supersedes that "
      "read's value", () async {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source, changes: changes.stream);
    showWeek1(store);
    changes.add(CalendarSeriesPut<String>(weekly(hour: 10)));
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    final shown = shownOn(store, date(2026, 12, 7)).single;
    expect(shown.start.isAtSameMomentAs(ny(2026, 12, 7, 10)), isTrue);
  });

  test("CSR12 a put naming no zone reads again, and a store over no series "
      "source ignores the series kinds", () {
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[standup];
    });
    final store = seriesStoreOf(source, changes: changes.stream);
    showWeek1(store);
    final unzoned = CalendarSeries<String>(
      id: "standup",
      start: DateTime(2026, 12, 7, 10),
      end: DateTime(2026, 12, 7, 11),
      rule: mondays,
      title: "standup",
      color: seriesBlue,
      payload: "standup",
    );
    changes.add(CalendarSeriesPut<String>(unzoned));
    expect(source.readsNow, hasLength(2));
    expect(daysOf(source.readsNow.last), (
      first: date(2026, 12, 7),
      last: date(2026, 12, 13),
    ));

    final plainChanges = StreamController<CalendarSourceChange<String>>(
      sync: true,
    );
    addTearDown(plainChanges.close);
    final plain = HeldZonedSource()
      ..answersNow = true
      ..entriesOf = (read) {
        return <CalendarEntry<String>>[
          timedEntry("chair", ny(2026, 12, 8, 9), ny(2026, 12, 8, 10)),
        ];
      };
    final plainStore = seriesStoreOf(plain, changes: plainChanges.stream);
    showWeek1(plainStore);
    var notified = 0;
    plainStore.addListener(() {
      notified++;
    });
    final calls = plain.calls;
    final shown = plainStore.entriesBetween(
      date(2026, 12, 7),
      date(2026, 12, 13),
    );
    plainChanges.add(CalendarSeriesPut<String>(standup));
    plainChanges.add(const CalendarSeriesRemoved<String>("chair"));
    expect(plain.calls, calls);
    expect(notified, 0);
    expect(
      plainStore.entriesBetween(date(2026, 12, 7), date(2026, 12, 13)),
      shown,
    );
    expect(plainStore.storedSeries("standup"), isNull);
  });

  test("CSR13 a series whose values compare by identity alone builds each "
      "read's own dates, at one read per prefetch", () {
    final source = FreshSeriesSource(() {
      return objectStandup(Object(), OpaqueMondays());
    });
    final store = CachingCalendarStore<Object>.zoned(
      dataSource: source,
      zone: newYork,
    );
    addTearDown(store.dispose);
    store.show(date(2026, 12, 7), date(2026, 12, 13));
    expect(source.reads, 1);
    final before = debugOccurrenceBuildCount;
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(source.reads, 2);
    expect(debugOccurrenceBuildCount - before, 1);
    expect(source.seriesReads, 2);
    expect(store.isStale(date(2026, 12, 14)), isFalse);
    expect(
      identical(
        shownOn(store, date(2026, 12, 7)).single.payload,
        source.lastAnswered!.payload,
      ),
      isTrue,
    );
    store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
    expect(source.reads, 3);
    expect(source.seriesReads, 3);
  });

  group("CSR14 a series whose expansion throws", () {
    final backward = weekly(rule: const BackwardRule());

    test("fails the read that answers it", () {
      final source = answeringSource((read) {
        return <CalendarSeries<String>>[backward];
      });
      final store = seriesStoreOf(source);
      showWeek1(store);
      for (var day = 7; day <= 13; day++) {
        expect(store.readFailed(date(2026, 12, day)), isTrue);
      }
      expect(store.loadError, isA<StateError>());
      expect(store.status, CalendarLoadStatus.failed);
      expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    });

    test("in a put is taken as every entry changed", () {
      final changes = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      addTearDown(changes.close);
      final source = answeringSource((read) {
        return <CalendarSeries<String>>[standup];
      });
      final store = seriesStoreOf(source, changes: changes.stream);
      showWeek1(store);
      final shown = store.entriesOn(date(2026, 12, 7));
      changes.add(CalendarSeriesPut<String>(backward));
      expect(source.readsNow, hasLength(2));
      expect(source.seriesReadsNow, hasLength(2));
      expect(daysOf(source.readsNow.last), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 13),
      ));
      expect(store.entriesOn(date(2026, 12, 7)), shown);
    });
  });

  group("CSR15 an older read's value a later read shows out of date", () {
    final ended = weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 20)));
    final noon = weekly(id: null, hour: 12);

    test("is withheld and drops the record", () async {
      final retro = weekly(title: "Retro");
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[ended]);
      await settle();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final earlier = lastRead(source);
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      final later = lastRead(source);
      later.answer();
      await settle();
      final reads = heldReadsOf(source).length;
      final before = debugOccurrenceBuildCount;
      earlier.answer(series: <CalendarSeries<String>>[retro]);
      await settle();
      expect(debugOccurrenceBuildCount - before, 2);
      expect(store.storedSeries("standup"), isNull);
      for (final day in <int>[7, 14, 21]) {
        expect(shownOn(store, date(2026, 12, day)), isEmpty);
      }
      expect(store.isStale(date(2026, 12, 14)), isTrue);
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(daysOf(sent.last.read), (
        first: date(2026, 12, 7),
        last: date(2026, 12, 7),
      ));

      unawaited(
        store.createSeries(noon, noOverlaps(horizonDays: 14)).then(
          (_) {},
          onError: (Object error) {},
        ),
      );
      final afterCall = heldReadsOf(source);
      expect(afterCall, hasLength(reads + 2));
      expect(daysOf(afterCall.last.read), (
        first: date(2026, 12, 14),
        last: date(2026, 12, 14),
      ));
      expect(afterCall.last.series, isNotNull);
      expect(source.seriesWrites, isEmpty);
      afterCall[reads].answer();
      await settle();
      expect(source.seriesWrites, isEmpty);
      afterCall.last.answer();
      await settle();
      expect(source.seriesWrites, hasLength(1));
    });

    test("marks the days it withholds on with no record held", () async {
      final retro = weekly(title: "Retro");
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer();
      await settle();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final earlier = lastRead(source);
      store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      lastRead(source).answer();
      await settle();
      earlier.answer(series: <CalendarSeries<String>>[retro]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      expect(shownOn(store, date(2026, 12, 14)), isEmpty);
      final reads = heldReadsOf(source).length;
      unawaited(
        store.createSeries(noon, noOverlaps(horizonDays: 14)).then(
          (_) {},
          onError: (Object error) {},
        ),
      );
      final sent = heldReadsOf(source);
      expect(sent, hasLength(reads + 1));
      expect(daysOf(sent.last.read), (
        first: date(2026, 12, 14),
        last: date(2026, 12, 14),
      ));
      sent.last.answer();
      await settle();
      expect(source.seriesWrites, hasLength(1));
    });
  });

  test("CSR16 a read whose series compares by a throwing == finishes, "
      "reporting the throw", () {
    final errors = recordReportedErrors();
    final source = FreshSeriesSource(() {
      return objectStandup(ThrowingEquals(), mondays);
    });
    final store = CachingCalendarStore<Object>.zoned(
      dataSource: source,
      zone: newYork,
    );
    addTearDown(store.dispose);
    store.show(date(2026, 12, 7), date(2026, 12, 13));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    expect(store.isRead(date(2026, 12, 14)), isTrue);
    expect(
      identical(
        shownOn(store, date(2026, 12, 7)).single.payload,
        source.lastAnswered!.payload,
      ),
      isTrue,
    );
    expect(errors, contains(isA<StateError>()));
  });

  group("CSR17 a series write naming an occurrence a drop forgot", () {
    final ended = weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));
    final chair = timedEntry(
      "chair",
      ny(2026, 12, 8, 9),
      ny(2026, 12, 8, 10),
      resources: <CalendarResource>{stylistB},
    );

    /// A store whose week 1 read answered `standup`, never ending, and
    /// [entries], whose prefetch of 2026-12-14 to 2026-12-20 then dropped
    /// it, and which has sent its read of 2026-12-07, held; with the entry
    /// of `standup@2026-12-07` moved to 10:00.
    Future<
      ({
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
        HeldRead read,
        CalendarEntry<String> moved,
        int builds,
      })
    >
    dropped({List<CalendarEntry<String>> entries = const []}) async {
      final source = HeldZonedSeriesSource();
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(
        entries: entries,
        series: <CalendarSeries<String>>[standup],
      );
      await settle();
      final entry = shownOn(store, date(2026, 12, 7)).single;
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final prefetch = lastRead(source);
      final before = debugOccurrenceBuildCount;
      prefetch.answer();
      await settle();
      final builds = debugOccurrenceBuildCount - before;
      return (
        source: source,
        store: store,
        read: lastRead(source),
        moved: entry.copyWith(start: ny(2026, 12, 7, 10), end: ny(2026, 12, 7, 11)),
        builds: builds,
      );
    }

    test("waits on the store's read of the key's date and writes once it "
        "brings the series back", () async {
      final (:source, :store, :read, :moved, :builds) = await dropped();
      expect(builds, 1);
      expect(store.storedSeries("standup"), isNull);
      expect(shownOn(store, date(2026, 12, 7)), isEmpty);
      expect(daysOf(read.read), (first: date(2026, 12, 7), last: date(2026, 12, 7)));
      expect(read.series, isNotNull);
      final reads = heldReadsOf(source).length;
      var completed = false;
      final update = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: moved,
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      unawaited(
        update.then((_) {
          completed = true;
        }),
      );
      await settle();
      expect(heldReadsOf(source), hasLength(reads));
      expect(source.seriesWrites, isEmpty);
      expect(completed, isFalse);
      expect(store.isPending("standup@2026-12-07"), isTrue);
      ({
        CalendarSeries<String>? stored,
        List<CalendarShownEntry<String>> on7,
        List<CalendarShownEntry<String>> on14,
        int writes,
      })?
      atAnswer;
      store.addListener(() {
        atAnswer ??= (
          stored: store.storedSeries("standup"),
          on7: store.entriesOn(date(2026, 12, 7)),
          on14: store.entriesOn(date(2026, 12, 14)),
          writes: source.seriesWrites.length,
        );
      });
      read.answer(series: <CalendarSeries<String>>[ended]);
      await settle();
      expect(atAnswer, isNotNull);
      expect(atAnswer!.writes, 0);
      expect(atAnswer!.stored, ended);
      expect(atAnswer!.on7.single.id, "standup@2026-12-07");
      expect(atAnswer!.on7.single.pending, isTrue);
      expect(atAnswer!.on14, isEmpty);
      expect(source.seriesWrites, hasLength(1));
      final written = source.seriesWrites.single.series.single;
      expect(written.id, "standup");
      expect(written.startMinute, 600);
      expect(written.ending, CalendarRecurrenceEnd.onDate(date(2026, 12, 13)));
      final result = await update;
      expect(result.series.single, written);
    });

    test("is refused once that read leaves the series out", () async {
      final (:source, :store, :read, :moved, builds: _) = await dropped();
      final update = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: moved,
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      read.answer();
      await expectLater(
        update,
        throwsA(
          isA<CalendarOccurrenceMissingException>().having((error) {
            return error.id;
          }, "id", "standup@2026-12-07"),
        ),
      );
      expect(source.seriesWrites, isEmpty);
      expect(store.isPending("standup@2026-12-07"), isFalse);
    });

    test("waits on the writes in flight at the call and the read as one "
        "wait, the write answered first", () async {
      final (:source, :store, :read, :moved, builds: _) = await dropped(
        entries: <CalendarEntry<String>>[chair],
      );
      source.holdsWrites = true;
      unawaited(store.update(chair.copyWith(title: "Chair 2")));
      var completed = false;
      final update = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: moved,
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      unawaited(
        update.then((_) {
          completed = true;
        }),
      );
      source.heldWrites.single.complete(chair.copyWith(title: "Chair 2"));
      await settle();
      expect(source.seriesWrites, isEmpty);
      expect(completed, isFalse);
      expect(store.isPending("standup@2026-12-07"), isTrue);
      read.answer(series: <CalendarSeries<String>>[ended]);
      await settle();
      expect(source.seriesWrites, hasLength(1));
      expect(completed, isTrue);
    });

    test("waits on the writes in flight at the call and the read as one "
        "wait, the read answered first", () async {
      final (:source, :store, :read, :moved, builds: _) = await dropped(
        entries: <CalendarEntry<String>>[chair],
      );
      source.holdsWrites = true;
      unawaited(store.update(chair.copyWith(title: "Chair 2")));
      var completed = false;
      final update = store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: moved,
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
      unawaited(
        update.then((_) {
          completed = true;
        }),
      );
      read.answer(series: <CalendarSeries<String>>[ended]);
      await settle();
      expect(source.seriesWrites, isEmpty);
      expect(completed, isFalse);
      source.heldWrites.single.complete(chair.copyWith(title: "Chair 2"));
      await settle();
      expect(source.seriesWrites, hasLength(1));
      expect(completed, isTrue);
    });
  });

  test("CSR18 a later read that drops an older read's value ends as the "
      "other order does", () async {
    final ended = weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 20)));
    final retro = weekly(title: "Retro");
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[ended]);
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    final earlier = lastRead(source);
    store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
    final later = lastRead(source);
    earlier.answer(series: <CalendarSeries<String>>[retro]);
    await settle();
    expect(store.storedSeries("standup"), retro);
    final reads = heldReadsOf(source).length;
    final before = debugOccurrenceBuildCount;
    later.answer();
    await settle();
    expect(debugOccurrenceBuildCount - before, 2);
    expect(store.storedSeries("standup"), isNull);
    for (final day in <int>[7, 14, 21]) {
      expect(shownOn(store, date(2026, 12, day)), isEmpty);
    }
    expect(store.isStale(date(2026, 12, 14)), isTrue);
    final sent = heldReadsOf(source);
    expect(sent, hasLength(reads + 1));
    expect(daysOf(sent.last.read), (
      first: date(2026, 12, 7),
      last: date(2026, 12, 7),
    ));
    unawaited(
      store.createSeries(weekly(id: null, hour: 12), noOverlaps(horizonDays: 14))
          .then((_) {}, onError: (Object error) {}),
    );
    final afterCall = heldReadsOf(source);
    expect(afterCall, hasLength(reads + 2));
    expect(daysOf(afterCall.last.read), (
      first: date(2026, 12, 14),
      last: date(2026, 12, 14),
    ));
  });

  test("CSR19 a record whose expansion throws over the days a read opens "
      "is dropped, and a value whose expansion throws outside the read "
      "marks that run", () async {
    final errors = recordReportedErrors();
    final throwing = weekly(rule: ThrowsPastRule(dayOf(date(2026, 12, 13))));
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[throwing]);
    await settle();
    expect(shownOn(store, date(2026, 12, 7)), hasLength(1));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    var reads = heldReadsOf(source).length;
    lastRead(source).answer();
    await settle();
    expect(store.isRead(date(2026, 12, 14)), isTrue);
    expect(store.readFailed(date(2026, 12, 14)), isFalse);
    expect(errors.whereType<StateError>(), hasLength(1));
    expect(store.storedSeries("standup"), isNull);
    expect(shownOn(store, date(2026, 12, 7)), isEmpty);
    var sent = heldReadsOf(source);
    expect(sent, hasLength(reads + 1));
    expect(daysOf(sent.last.read), (
      first: date(2026, 12, 7),
      last: date(2026, 12, 7),
    ));
    reads = sent.length;
    sent.last.answer(series: <CalendarSeries<String>>[throwing]);
    await settle();
    expect(store.readFailed(date(2026, 12, 7)), isFalse);
    expect(shownOn(store, date(2026, 12, 7)).single.id, "standup@2026-12-07");
    expect(store.storedSeries("standup"), throwing);
    expect(errors.whereType<StateError>(), hasLength(1));
    expect(store.isStale(date(2026, 12, 14)), isFalse);
    expect(heldReadsOf(source), hasLength(reads));
    expect(shownOn(store, date(2026, 12, 14)), isEmpty);
    expect(errors.whereType<StateError>(), hasLength(2));
    await settle();
    expect(store.isStale(date(2026, 12, 14)), isTrue);
    sent = heldReadsOf(source);
    expect(sent, hasLength(reads + 1));
    expect(daysOf(sent.last.read), (
      first: date(2026, 12, 13),
      last: date(2026, 12, 13),
    ));
  });

  test("CSR25 a value whose expansion throws on one block of the read days "
      "outside its read shows its occurrences on another", () async {
    final errors = recordReportedErrors();
    var series = weekly(first: date(2026, 11, 23));
    final source = answeringSource((read) {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source);
    store.show(date(2026, 11, 30), date(2026, 12, 20));
    expect(shownOn(store, date(2026, 12, 7)).single.title, "standup");
    series = weekly(
      first: date(2026, 11, 23),
      title: "Retitled",
      rule: ThrowsPastRule(dayOf(date(2026, 12, 12))),
    );
    store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
    expect(errors.whereType<StateError>(), isEmpty);
    expect(shownOn(store, date(2026, 12, 7)).single.title, "Retitled");
    expect(shownOn(store, date(2026, 12, 14)), isEmpty);
    expect(errors.whereType<StateError>(), hasLength(1));
    await settle();
    expect(daysOf(source.seriesReadsNow.last), (
      first: date(2026, 12, 13),
      last: date(2026, 12, 20),
    ));
    expect(shownOn(store, date(2026, 11, 30)).single.title, "Retitled");
    expect(shownOn(store, date(2026, 12, 7)).single.title, "Retitled");
  });

  test("CSR20 a drop outside the read's days notifies though the read "
      "changes nothing on them", () async {
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(
      series: <CalendarSeries<String>>[
        weekly(ending: CalendarRecurrenceEnd.onDate(date(2026, 12, 7))),
      ],
    );
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer();
    await settle();
    store.invalidate(date(2026, 12, 14), date(2026, 12, 20));
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    final held = lastRead(source);
    expect(daysOf(held.read), (
      first: date(2026, 12, 14),
      last: date(2026, 12, 20),
    ));
    store.show(date(2026, 12, 14), date(2026, 12, 27));
    final shown = lastRead(source);
    expect(daysOf(shown.read), (
      first: date(2026, 12, 14),
      last: date(2026, 12, 27),
    ));
    shown.answer();
    await settle();
    var notified = 0;
    store.addListener(() {
      notified++;
    });
    held.answer(series: <CalendarSeries<String>>[weekly(title: "Retro")]);
    await settle();
    expect(notified, 1);
    expect(store.storedSeries("standup"), isNull);
    expect(store.entriesOn(date(2026, 12, 7)), isEmpty);
    expect(store.isStale(date(2026, 12, 7)), isTrue);
  });

  test("CSR21 a read older than a joined value's clock gives way to it", () async {
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
    final invalidated = lastRead(source);
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    final prefetched = lastRead(source);
    unawaited(store.refresh());
    final refreshed = lastRead(source);
    expect(heldReadsOf(source), hasLength(4));
    final moved = weekly(hour: 10);
    refreshed.answer(series: <CalendarSeries<String>>[moved]);
    await settle();
    invalidated.answer();
    await settle();
    prefetched.answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    expect(store.storedSeries("standup"), moved);
    final shown = shownOn(store, date(2026, 12, 14)).single;
    expect(shown.start.isAtSameMomentAs(ny(2026, 12, 14, 10)), isTrue);
  });

  test("CSR22 a series a later read dropped stays dropped when an older "
      "read, sent before a write's answer set it, answers after", () async {
    final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    final occurrence = store.storedEntry("standup@2026-12-07")!;
    final write = store.update(occurrence.copyWith(title: "Retitled"));
    expect(source.seriesWrites, hasLength(1));
    store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
    final older = lastRead(source);
    source.heldSeriesWrites.single.complete(
      source.storedWrite(source.seriesWrites.single),
    );
    await write;
    expect(store.storedSeries("standup")!.changes, hasLength(1));
    unawaited(store.refresh());
    final later = lastRead(source);
    later.answer();
    await settle();
    expect(store.storedSeries("standup"), isNull);
    older.answer();
    await settle();
    expect(store.storedSeries("standup"), isNull);
  });

  test("CSR23 an older read applies a later value's occurrence that a "
      "write's answer moved onto days the read opens", () async {
    final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
    final store = seriesStoreOf(source);
    showWeek1(store);
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    final older = lastRead(source);
    final occurrence = store.storedEntry("standup@2026-12-07")!;
    final write = store.update(
      occurrence.copyWith(
        start: ny(2026, 12, 15, 9),
        end: ny(2026, 12, 15, 10),
      ),
    );
    source.heldSeriesWrites.single.complete(
      source.storedWrite(source.seriesWrites.single),
    );
    await write;
    expect(store.storedEntry("standup@2026-12-07"), isNull);
    expect(store.storedSeries("standup")!.changes, hasLength(1));
    older.answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    expect(
      <(String?, int)>[
        for (final shown in shownOn(store, date(2026, 12, 15)))
          (shown.id, shown.start.microsecondsSinceEpoch),
      ],
      <(String?, int)>[
        ("standup@2026-12-07", ny(2026, 12, 15, 9).microsecondsSinceEpoch),
      ],
    );
  });

  group("CSR24 a write's answer and a read at odds over a series leave "
      "changed the days an older read in flight fills with it", () {
    // Shows the first week, holding standup, and prefetches the second,
    // whose read, sent before any write, is answered last.
    Future<
      ({
        HeldZonedSeriesSource source,
        CachingCalendarStore<String> store,
        HeldRead older,
      })
    >
    begin({bool readSecondWeek = false}) async {
      final source = HeldZonedSeriesSource()..holdsSeriesWrites = true;
      final store = seriesStoreOf(source);
      showWeek1(store);
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
      final older = lastRead(source);
      if (readSecondWeek) {
        older.answer(series: <CalendarSeries<String>>[standup]);
        await settle();
      }
      return (source: source, store: store, older: older);
    }

    Future<void> renamed(CachingCalendarStore<String> store) {
      return store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: store
              .storedEntry("standup@2026-12-07")!
              .copyWith(title: "sync"),
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
    }

    Future<void> deleted(CachingCalendarStore<String> store) {
      return store.deleteOccurrences(
        CalendarOccurrenceDelete(
          id: "standup@2026-12-07",
          scope: CalendarEditScope.all,
        ),
        unrestricted,
      );
    }

    void answerWrite(HeldZonedSeriesSource source) {
      source.heldSeriesWrites.single.complete(
        source.storedWrite(source.seriesWrites.single),
      );
    }

    test("where a read sent since the write set the series before the "
        "write's removal answers", () async {
      final (:source, :store, :older) = await begin();
      final delete = deleted(store);
      await settle();
      expect(source.seriesWrites.single.removed, hasLength(1));
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      answerWrite(source);
      await delete;
      expect(store.storedSeries("standup"), standup);
      older.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedEntry("standup@2026-12-14"), isNotNull);
      expect(store.isStale(date(2026, 12, 14)), isTrue);
    });

    test("where a read sent since the write answers the series otherwise "
        "after the write's answer", () async {
      final (:source, :store, :older) = await begin();
      final update = renamed(store);
      await settle();
      expect(source.seriesWrites, hasLength(1));
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final later = lastRead(source);
      answerWrite(source);
      await update;
      later.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedSeries("standup")!.title, "sync");
      older.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedEntry("standup@2026-12-14")!.title, "sync");
      expect(store.isStale(date(2026, 12, 14)), isTrue);
    });

    test("where a read sent since the write answers the series the write's "
        "answer removed", () async {
      final (:source, :store, older: _) = await begin(readSecondWeek: true);
      final delete = deleted(store);
      await settle();
      expect(source.seriesWrites.single.removed, hasLength(1));
      final reads = heldReadsOf(source).length;
      store
        ..invalidate(date(2026, 12, 14), date(2026, 12, 20))
        ..prefetch(date(2026, 12, 14), date(2026, 12, 20));
      expect(heldReadsOf(source), hasLength(reads + 1));
      final later = lastRead(source);
      expect(later.first, CalendarDates.dayNumber(date(2026, 12, 14)));
      answerWrite(source);
      await delete;
      later.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedSeries("standup"), isNull);
      expect(store.isStale(date(2026, 12, 14)), isTrue);
    });

    test("where a read sent since the write leaves out the series the "
        "write's answer makes on its days", () async {
      final (:source, :store, :older) = await begin();
      final update = renamed(store);
      await settle();
      expect(source.seriesWrites, hasLength(1));
      store.invalidate(date(2026, 12, 7), date(2026, 12, 13));
      final later = lastRead(source);
      answerWrite(source);
      await update;
      later.answer();
      await settle();
      expect(store.storedSeries("standup")!.title, "sync");
      older.answer(series: <CalendarSeries<String>>[standup]);
      await settle();
      expect(store.storedEntry("standup@2026-12-14")!.title, "sync");
      expect(store.isStale(date(2026, 12, 14)), isTrue);
    });
  });
}
