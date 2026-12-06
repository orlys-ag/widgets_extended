/// The caching store's reading of a data source's availability: one read
/// of two calls, the availability it holds over the instants of the days a
/// read fills, the null availability it visits over its marked days, the
/// two change kinds, and the cost of a visit.
library;

import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugHeldAvailabilityLookupCount;

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'availability_source_doubles.dart';
import 'caching_calendar_store_test.dart' show FakeDataSource;

/// One stretch a visit gave: its availability and its bounds.
typedef Visit = ({
  CalendarSourceAvailability? availability,
  DateTime from,
  DateTime to,
});

/// The error a test fails a source call with.
final class AvailabilityFailure implements Exception {
  const AvailabilityFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// A dated exception of the tests' own whose `==` throws, as a host's can.
final class ThrowingDated extends CalendarDatedHours {
  // Not const: two instances are never identical.
  // ignore: prefer_const_constructors_in_immutables
  ThrowingDated(super.date);

  @override
  List<CalendarDayHours> applyTo(List<CalendarDayHours> hours) {
    return hours;
  }

  @override
  bool operator ==(Object other) {
    throw StateError("A dated exception that cannot be compared.");
  }

  @override
  int get hashCode {
    return 0;
  }
}

/// A store over a [HeldAvailabilitySource], or another [source], on a
/// stream of changes, counting how often it notifies.
final class Rig {
  Rig({
    int readAhead = 0,
    tz.Location? zone,
    CalendarDataSource<String>? source,
  }) : held = source is HeldAvailabilitySource
           ? source
           : source == null
           ? HeldAvailabilitySource()
           : null {
    store = CachingCalendarStore<String>(
      dataSource: source ?? held!,
      changes: changes.stream,
      readAhead: readAhead,
      zone: zone,
    );
    store.addListener(() {
      notifications++;
    });
  }

  /// The source where it is a [HeldAvailabilitySource].
  final HeldAvailabilitySource? held;

  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>(sync: true);

  late final CachingCalendarStore<String> store;

  int notifications = 0;

  HeldAvailabilitySource get source {
    return held!;
  }

  /// Announces [change] on the store's stream.
  void announce(CalendarSourceChange<String> change) {
    changes.add(change);
  }

  /// Answers the read numbered [index] with [entries] and [availability],
  /// its entries call first, then settles.
  Future<void> answer(
    int index,
    CalendarSourceAvailability availability, {
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  }) async {
    source.reads[index].answer(entries);
    source.availabilityReads[index].answer(availability);
    await settle();
  }

  /// Answers the last read sent, as [answer] does.
  Future<void> answerLast(
    CalendarSourceAvailability availability, {
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  }) {
    expect(source.reads, hasLength(source.availabilityReads.length));
    return answer(source.reads.length - 1, availability, entries: entries);
  }

  void dispose() {
    store.dispose();
    unawaited(changes.close());
  }
}

/// Lets the futures the held calls' answers resolve run.
Future<void> settle() {
  return pumpEventQueue();
}

/// The day of 2026 of [month] and [day], a local midnight.
DateTime dayOf(int month, int day) {
  return DateTime(2026, month, day);
}

/// [day]'s [hour] o'clock, on the device's clock.
DateTime hourOf(DateTime day, int hour) {
  return DateTime(day.year, day.month, day.day, hour);
}

/// An entry [id] booked on [resources] on [day] from [start] to [end]
/// minutes after its midnight.
CalendarEntry<String> booked(
  String id,
  Set<CalendarResource> resources,
  DateTime day,
  int start,
  int end,
) {
  return CalendarEntry<String>(
    id: id,
    start: day.add(Duration(minutes: start)),
    end: day.add(Duration(minutes: end)),
    title: id,
    color: const Color(0xFF3366CC),
    payload: id,
    resources: resources,
  );
}

/// The three entries "such a store" holds: A's, B's and one booked on no
/// resource, each on Sunday 2026-04-26 from 10:00 to 11:00.
List<CalendarEntry<String>> salonEntries() {
  return <CalendarEntry<String>>[
    booked("a1", <CalendarResource>{stylistA}, sunday, 600, 660),
    booked("b1", <CalendarResource>{stylistB}, sunday, 600, 660),
    booked("n1", <CalendarResource>{}, sunday, 600, 660),
  ];
}

/// What [reader]'s visit from [start] to [end] gives, every stretch.
List<Visit> visitsOf(
  CalendarBookingReader<String> reader,
  DateTime start,
  DateTime end,
) {
  final visits = <Visit>[];
  reader.visitAvailability(start, end, (availability, from, to) {
    visits.add((availability: availability, from: from, to: to));
    return false;
  });
  return visits;
}

/// The availabilities [visits] gave, in order.
List<CalendarSourceAvailability?> answersOf(List<Visit> visits) {
  return <CalendarSourceAvailability?>[
    for (final visit in visits) visit.availability,
  ];
}

/// A's hours every day from [from] to [to] o'clock on [zone]'s clock.
CalendarSourceAvailability everyDayOfA(int from, int to, {tz.Location? zone}) {
  return CalendarSourceAvailability(
    resources: <CalendarResource, CalendarAvailability>{
      stylistA: CalendarAvailability(
        weekly: CalendarWeeklyHours.on(
          CalendarWeekdaySet.all,
          <CalendarDayHours>[CalendarDayHours(from * 60, to * 60)],
        ),
        zone: zone,
      ),
    },
  );
}

/// A's hours with time off on [day] from 09:00 to 13:00, beside the rest
/// of [salonAvailability].
CalendarSourceAvailability withTimeOff(DateTime day) {
  return salonAvailability(
    dated: <CalendarDatedHours>[
      CalendarTimeOff(
        day,
        hours: <CalendarDayHours>[CalendarDayHours(9 * 60, 13 * 60)],
      ),
    ],
  );
}

/// Whether [a] and [b] are the same instant.
Matcher atInstant(DateTime time) {
  return predicate<DateTime>((value) {
    return value.isAtSameMomentAs(time);
  }, "at the instant of $time");
}

void main() {
  setUpAll(ensureZones);

  final thursday = dayOf(4, 23);
  final tuesday = dayOf(4, 21);

  test("AS1 a show reads availability in one call over the entries read's "
      "device days, a day is read once both calls answered, and the store "
      "then answers A's availability on each day", () async {
    final rig = Rig(readAhead: 2);
    addTearDown(rig.dispose);
    final source = rig.source;
    rig.store.show(monday, sunday);
    expect(source.reads, hasLength(1));
    expect(source.availabilityReads, hasLength(1));
    expect(source.reads.single.first, dayOf(4, 18));
    expect(source.reads.single.last, dayOf(4, 28));
    expect(source.availabilityReads.single.first, source.reads.single.first);
    expect(source.availabilityReads.single.last, source.reads.single.last);

    source.reads.single.answer(salonEntries());
    await settle();
    expect(rig.store.isRead(wednesday), isFalse);
    expect(rig.store.status, CalendarLoadStatus.loading);
    final answered = salonAvailability();
    final answeredA = answered.resources[stylistA];
    source.availabilityReads.single.answer(answered);
    await settle();
    expect(rig.store.isRead(wednesday), isTrue);
    expect(rig.store.status, CalendarLoadStatus.ready);

    final other = Rig(readAhead: 2);
    addTearDown(other.dispose);
    other.store.show(monday, sunday);
    other.source.availabilityReads.single.answer(salonAvailability());
    await settle();
    expect(other.store.isRead(wednesday), isFalse);
    expect(other.store.status, CalendarLoadStatus.loading);
    other.source.reads.single.answer(salonEntries());
    await settle();
    expect(other.store.isRead(wednesday), isTrue);
    expect(other.store.status, CalendarLoadStatus.ready);

    for (var offset = 0; offset < 7; offset++) {
      final start = CalendarDates.addDays(monday, offset);
      final end = CalendarDates.addDays(monday, offset + 1);
      final visits = visitsOf(rig.store, start, end);
      expect(visits, hasLength(1), reason: "$start");
      final visit = visits.single;
      expect(
        identical(visit.availability?.resources[stylistA], answeredA),
        isTrue,
        reason: "$start",
      );
      expect(identical(visit.from, start), isTrue, reason: "$start");
      expect(identical(visit.to, end), isTrue, reason: "$start");
    }
    expect(source.availabilityReads, hasLength(1));
  });

  test("AS7 a store over a source answering no availability sends no "
      "availability call, visits nothing, its marked days included, and "
      "ignores both kinds; an in-memory store visits nothing", () async {
    final source = FakeDataSource();
    final changes = StreamController<CalendarSourceChange<String>>(sync: true);
    addTearDown(changes.close);
    final store = CachingCalendarStore<String>(
      dataSource: source,
      changes: changes.stream,
    );
    addTearDown(store.dispose);
    var notifications = 0;
    store.addListener(() {
      notifications++;
    });
    final stale = <CalendarStaleDays>[];
    store.addStaleDaysListener(stale.add);
    final weekEnd = CalendarDates.addDays(sunday, 1);

    store.show(monday, sunday);
    expect(source.calls, hasLength(1));
    source.calls.single.fail();
    await settle();
    expect(store.isRead(wednesday), isFalse);
    expect(store.readFailed(wednesday), isTrue);
    expect(visitsOf(store, monday, weekEnd), isEmpty);

    store.retry();
    expect(source.calls, hasLength(2));
    source.calls.last.succeed(salonEntries());
    await settle();
    expect(store.isRead(wednesday), isTrue);
    expect(visitsOf(store, monday, weekEnd), isEmpty);

    final notifiedBefore = notifications;
    final staleBefore = stale.length;
    changes.add(CalendarAvailabilityDaysChanged<String>(wednesday, thursday));
    changes.add(const CalendarAvailabilityChanged<String>());
    await settle();
    expect(source.calls, hasLength(2));
    expect(notifications, notifiedBefore);
    expect(stale, hasLength(staleBefore));
    // Setup sanity: the stream reaches the store, whose change of days reads
    // the shown day again.
    changes.add(CalendarDaysChanged<String>(thursday, thursday));
    expect(source.calls, hasLength(3));
    source.calls.last.succeed(salonEntries());
    await settle();
    expect(store.readFailed(thursday), isFalse);

    store.invalidate(thursday, thursday);
    expect(source.calls, hasLength(4));
    source.calls.last.fail();
    await settle();
    expect(store.isRead(thursday), isTrue);
    expect(store.readFailed(thursday), isTrue);
    expect(visitsOf(store, monday, weekEnd), isEmpty);

    final memory = MemoryCalendarStore<String>(entries: salonEntries());
    addTearDown(memory.dispose);
    expect(visitsOf(memory, monday, weekEnd), isEmpty);
  });

  group("AS8 the edges of a read of two calls", () {
    test("a show whose availability call throws within the call fails at "
        "once, and the entries' later answer is dropped", () async {
      final rig = Rig();
      addTearDown(rig.dispose);
      const thrown = AvailabilityFailure("Availability offline.");
      rig.source.availabilityThrown = thrown;
      rig.store.show(monday, sunday);
      expect(rig.store.readFailed(wednesday), isTrue);
      expect(rig.store.isRead(wednesday), isFalse);
      expect(rig.store.status, CalendarLoadStatus.failed);
      expect(rig.store.loadError, same(thrown));
      final notified = rig.notifications;
      rig.source.reads.single.answer(salonEntries());
      await settle();
      expect(rig.notifications, notified);
      expect(rig.store.isRead(wednesday), isFalse);
      expect(rig.store.entriesOn(sunday), isEmpty);
    });

    test("a show answered within the call is ready within it and notifies "
        "once", () {
      final rig = Rig();
      addTearDown(rig.dispose);
      rig.source.answersNow = true;
      rig.store.show(monday, sunday);
      expect(rig.store.status, CalendarLoadStatus.ready);
      expect(rig.store.isRead(wednesday), isTrue);
      expect(rig.notifications, 1);
      expect(rig.source.readsNow, hasLength(1));
      expect(rig.source.availabilityReadsNow, hasLength(1));
    });

    test("an entries call failing after the availability answered marks the "
        "days with its error, and the visit over them is null", () async {
      final rig = Rig();
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      rig.source.availabilityReads.single.answer(salonAvailability());
      await settle();
      const failure = AvailabilityFailure("Entries offline.");
      rig.source.reads.single.fail(failure);
      await settle();
      expect(rig.store.readFailed(wednesday), isTrue);
      expect(rig.store.loadError, same(failure));
      final weekEnd = CalendarDates.addDays(sunday, 1);
      final visits = visitsOf(rig.store, monday, weekEnd);
      expect(visits, hasLength(1));
      expect(visits.single.availability, isNull);
      expect(visits.single.from, monday);
      expect(visits.single.to, weekEnd);
    });

    test("a store disposed with both calls in flight completes the refresh "
        "waiting, and their answers notify and report nothing", () async {
      final rig = Rig();
      rig.store.show(monday, sunday);
      await rig.answer(0, salonAvailability());
      final refreshed = rig.store.refresh();
      expect(rig.source.reads, hasLength(2));
      expect(rig.source.availabilityReads, hasLength(2));
      var completed = false;
      unawaited(
        refreshed.then((_) {
          completed = true;
        }),
      );
      final notified = rig.notifications;
      rig.dispose();
      await settle();
      expect(completed, isTrue);
      final reported = <FlutterErrorDetails>[];
      final onError = FlutterError.onError;
      FlutterError.onError = reported.add;
      try {
        await rig.answer(1, withTimeOff(thursday));
      } finally {
        FlutterError.onError = onError;
      }
      expect(rig.notifications, notified);
      expect(reported, isEmpty);
    });

    test("a source whose entries call disposes the store is asked for no "
        "availability", () {
      final rig = Rig();
      rig.source.onRead = rig.store.dispose;
      rig.store.show(monday, sunday);
      expect(rig.source.reads, hasLength(1));
      expect(rig.source.availabilityReads, isEmpty);
      unawaited(rig.changes.close());
    });

    test("a source whose first entries call sets the store's zone is asked "
        "for availability beside each later read alone", () {
      final rig = Rig();
      addTearDown(rig.dispose);
      var first = true;
      rig.source.onRead = () {
        if (first) {
          first = false;
          rig.store.zone = tz.getLocation("America/New_York");
        }
      };
      rig.store.show(monday, sunday);
      final reads = rig.source.reads;
      final availability = rig.source.availabilityReads;
      expect(reads.length, greaterThan(1));
      expect(availability, hasLength(reads.length - 1));
      for (var index = 1; index < reads.length; index++) {
        expect(availability[index - 1].first, reads[index].first);
        expect(availability[index - 1].last, reads[index].last);
      }
    });
  });

  test("AS9 a read's availability is held over the instants of the days it "
      "fills, across reads and a zone change", () async {
    final newYork = tz.getLocation("America/New_York");
    final losAngeles = tz.getLocation("America/Los_Angeles");
    final rig = Rig(zone: newYork);
    addTearDown(rig.dispose);
    final allDay = everyDayOfA(0, 24, zone: newYork);
    final noon = everyDayOfA(12, 13, zone: newYork);
    rig.store.show(dayOf(4, 13), dayOf(4, 19));
    await rig.answerLast(allDay);
    rig.store.show(monday, sunday);
    await rig.answerLast(noon);

    final split = tz.TZDateTime(newYork, 2026, 4, 20);
    final visits = visitsOf(
      rig.store,
      tz.TZDateTime(newYork, 2026, 4, 19, 12),
      tz.TZDateTime(newYork, 2026, 4, 20, 12),
    );
    expect(answersOf(visits), <CalendarSourceAvailability?>[allDay, noon]);
    expect(identical(visits.first.availability, allDay), isTrue);
    expect(identical(visits.last.availability, noon), isTrue);
    expect(visits.first.to, atInstant(split));
    expect(visits.last.from, atInstant(split));

    final sent = rig.source.reads.length;
    rig.store.zone = losAngeles;
    expect(rig.source.reads.length, greaterThan(sent));
    final laSunday = tz.TZDateTime(losAngeles, 2026, 4, 19);
    final laMonday = tz.TZDateTime(losAngeles, 2026, 4, 20);
    expect(rig.store.isRead(laSunday), isTrue);
    final kept = visitsOf(rig.store, laSunday, laMonday);
    expect(answersOf(kept), <CalendarSourceAvailability?>[allDay, noon]);
    expect(
      kept.first.to,
      atInstant(tz.TZDateTime(losAngeles, 2026, 4, 19, 21)),
    );

    final early = everyDayOfA(8, 9, zone: newYork);
    for (var index = sent; index < rig.source.reads.length; index++) {
      await rig.answer(index, early);
    }
    final refilled = visitsOf(rig.store, laSunday, laMonday);
    expect(refilled, hasLength(1));
    expect(identical(refilled.single.availability, early), isTrue);
  });

  test("AS10 a fill notifies only where it changes the availability held, "
      "and a comparison that throws is reported and counts as a "
      "change", () async {
    final rig = Rig();
    addTearDown(rig.dispose);
    rig.store.show(monday, sunday);
    await rig.answerLast(salonAvailability());
    final notified = rig.notifications;
    rig.store.invalidate(monday, sunday);
    await rig.answerLast(salonAvailability());
    expect(rig.notifications, notified);

    rig.store.invalidate(monday, sunday);
    await rig.answerLast(withTimeOff(thursday));
    expect(rig.notifications, notified + 1);

    final throwing = Rig();
    addTearDown(throwing.dispose);
    CalendarSourceAvailability brittle() {
      return salonAvailability(
        dated: <CalendarDatedHours>[ThrowingDated(thursday)],
      );
    }

    throwing.store.show(monday, sunday);
    await throwing.answerLast(brittle());
    final before = throwing.notifications;
    throwing.store.invalidate(monday, sunday);
    final reported = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = reported.add;
    try {
      await throwing.answerLast(brittle());
    } finally {
      FlutterError.onError = onError;
    }
    expect(reported, hasLength(1));
    expect(reported.single.exception, isA<StateError>());
    expect(throwing.notifications, before + 1);
  });

  group("AS13 the marks of a store reading availability", () {
    test("a failed read of a changed day marks it, and the visit over it is "
        "null until a retry ends the mark", () async {
      final rig = Rig();
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      final x = salonAvailability();
      await rig.answerLast(x);

      final notified = rig.notifications;
      rig.announce(CalendarAvailabilityDaysChanged<String>(thursday, thursday));
      expect(rig.source.reads, hasLength(2));
      const e = AvailabilityFailure("e");
      rig.source.reads.last.fail(e);
      await settle();
      expect(rig.notifications, notified + 1);
      expect(rig.store.readFailed(thursday), isTrue);
      expect(rig.store.isRead(thursday), isTrue);
      expect(rig.store.status, CalendarLoadStatus.failed);
      final friday = dayOf(4, 24);
      final thursdayVisits = visitsOf(rig.store, thursday, friday);
      expect(thursdayVisits, hasLength(1));
      expect(thursdayVisits.single.availability, isNull);
      expect(thursdayVisits.single.from, thursday);
      expect(thursdayVisits.single.to, friday);
      final around = visitsOf(rig.store, wednesday, dayOf(4, 25));
      expect(answersOf(around), <CalendarSourceAvailability?>[x, null, x]);
      expect(around[0].to, thursday);
      expect(around[1].from, thursday);
      expect(around[1].to, friday);
      expect(around[2].from, friday);

      final beforeInvalidate = rig.notifications;
      rig.store.invalidate(thursday, thursday);
      expect(rig.source.reads, hasLength(3));
      rig.source.reads.last.fail(const AvailabilityFailure("g"));
      await settle();
      expect(rig.notifications, beforeInvalidate);
      expect(rig.store.readFailed(thursday), isTrue);
      expect(rig.store.loadErrorOf(thursday, thursday), same(e));
      expect(answersOf(visitsOf(rig.store, thursday, friday)), <Object?>[null]);

      rig.store.retry();
      expect(rig.store.readFailed(thursday), isFalse);
      final retried = visitsOf(rig.store, thursday, friday);
      expect(retried, hasLength(1));
      expect(identical(retried.single.availability, x), isTrue);
      final beforeAnswer = rig.notifications;
      final y = withTimeOff(thursday);
      await rig.answerLast(y);
      expect(rig.notifications, beforeAnswer + 1);
      expect(
        identical(visitsOf(rig.store, thursday, friday).single.availability, y),
        isTrue,
      );

      final weekEnd = CalendarDates.addDays(sunday, 1);
      final beforeRefresh = visitsOf(rig.store, monday, weekEnd);
      expect(answersOf(beforeRefresh), <CalendarSourceAvailability?>[x, y, x]);
      final notifiedBeforeRefresh = rig.notifications;
      const f = AvailabilityFailure("f");
      Object? refreshError;
      unawaited(
        rig.store.refresh().catchError((Object error) {
          refreshError = error;
        }),
      );
      rig.source.reads.last.fail(f);
      await settle();
      expect(refreshError, same(f));
      expect(rig.notifications, notifiedBeforeRefresh);
      for (var offset = 0; offset < 7; offset++) {
        expect(
          rig.store.readFailed(CalendarDates.addDays(monday, offset)),
          isFalse,
        );
      }
      expect(rig.store.status, CalendarLoadStatus.ready);
      final afterRefresh = visitsOf(rig.store, monday, weekEnd);
      expect(answersOf(afterRefresh), answersOf(beforeRefresh));
      for (var index = 0; index < afterRefresh.length; index++) {
        expect(
          identical(
            afterRefresh[index].availability,
            beforeRefresh[index].availability,
          ),
          isTrue,
        );
      }

      rig.source.availabilityThrown = f;
      Object? thrownError;
      await rig.store.refresh().catchError((Object error) {
        thrownError = error;
      });
      expect(thrownError, same(f));
      expect(rig.notifications, notifiedBeforeRefresh);
    });

    test("a background read's failure that a refresh's read keeps from "
        "marking leaves the held availability answering", () async {
      final rig = Rig();
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      final x = salonAvailability();
      await rig.answerLast(x);
      rig.announce(CalendarAvailabilityDaysChanged<String>(tuesday, tuesday));
      expect(rig.source.reads, hasLength(2));
      final b = rig.source.reads.last;
      unawaited(rig.store.refresh());
      expect(rig.source.reads, hasLength(3));
      final notified = rig.notifications;
      b.fail(const AvailabilityFailure("h"));
      await settle();
      expect(rig.store.readFailed(tuesday), isFalse);
      expect(rig.notifications, notified);
      final tuesdayVisits = visitsOf(rig.store, tuesday, wednesday);
      expect(tuesdayVisits, hasLength(1));
      expect(identical(tuesdayVisits.single.availability, x), isTrue);
      final r = withTimeOff(tuesday);
      await rig.answer(2, r);
      expect(rig.notifications, notified + 1);
      expect(
        identical(
          visitsOf(rig.store, tuesday, wednesday).single.availability,
          r,
        ),
        isTrue,
      );
    });

    test("a zone change ends every mark, and a kept day answers what is "
        "held until the zone change's reads answer", () async {
      final newYork = tz.getLocation("America/New_York");
      final chicago = tz.getLocation("America/Chicago");
      final rig = Rig(zone: newYork);
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      final x = salonAvailability();
      await rig.answerLast(x);
      final nyThursday = tz.TZDateTime(newYork, 2026, 4, 23);
      rig.store.invalidate(nyThursday, nyThursday);
      rig.source.reads.last.fail(const AvailabilityFailure("e"));
      await settle();
      expect(rig.store.readFailed(nyThursday), isTrue);
      expect(
        answersOf(
          visitsOf(rig.store, nyThursday, tz.TZDateTime(newYork, 2026, 4, 24)),
        ),
        <Object?>[null],
      );

      final sent = rig.source.reads.length;
      rig.store.zone = chicago;
      final chThursday = tz.TZDateTime(chicago, 2026, 4, 23);
      final chFriday = tz.TZDateTime(chicago, 2026, 4, 24);
      for (var offset = 0; offset < 7; offset++) {
        expect(
          rig.store.readFailed(tz.TZDateTime(chicago, 2026, 4, 20 + offset)),
          isFalse,
        );
      }
      expect(rig.store.isRead(chThursday), isTrue);
      final kept = visitsOf(rig.store, chThursday, chFriday);
      expect(kept, hasLength(1));
      expect(identical(kept.single.availability, x), isTrue);

      // The zone change reads the shown range first.
      expect(rig.source.reads.length, greaterThan(sent));
      expect(rig.source.reads[sent].first, monday);
      expect(rig.source.reads[sent].last.isBefore(sunday), isFalse);
      final changed = withTimeOff(thursday);
      await rig.answer(sent, changed);
      final read = visitsOf(rig.store, chThursday, chFriday);
      expect(read, hasLength(1));
      expect(identical(read.single.availability, changed), isTrue);
    });
  });

  group("AS15 a read's two calls and off the shown range", () {
    test("an availability change off the shown range leaves its days stale "
        "for a prefetch, and a change of every day reads the shown "
        "week", () async {
      final rig = Rig(readAhead: 2);
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      await rig.answerLast(salonAvailability());
      final reports = <CalendarStaleDays>[];
      rig.store.addStaleDaysListener(reports.add);
      final last = dayOf(4, 28);

      rig.announce(CalendarAvailabilityDaysChanged<String>(last, last));
      expect(rig.source.reads, hasLength(1));
      expect(rig.source.availabilityReads, hasLength(1));
      expect(reports, hasLength(1));
      expect(reports.single.first, last);
      expect(reports.single.last, last);
      expect(rig.store.isStale(last), isTrue);
      for (var offset = 0; offset < 7; offset++) {
        expect(
          rig.store.isStale(CalendarDates.addDays(monday, offset)),
          isFalse,
        );
      }

      rig.store.prefetch(last, last);
      expect(rig.source.reads, hasLength(2));
      expect(rig.source.availabilityReads, hasLength(2));
      expect(rig.source.reads.last.first, last);
      expect(rig.source.reads.last.last, last);
      expect(rig.source.availabilityReads.last.first, last);
      expect(rig.source.availabilityReads.last.last, last);
      final changed = withTimeOff(last);
      await rig.answerLast(changed);
      expect(rig.store.isStale(last), isFalse);
      final visits = visitsOf(rig.store, last, dayOf(4, 29));
      expect(visits, hasLength(1));
      expect(identical(visits.single.availability, changed), isTrue);

      reports.clear();
      rig.announce(const CalendarAvailabilityChanged<String>());
      expect(reports, hasLength(1));
      expect(reports.single.first, isNull);
      expect(reports.single.last, isNull);
      for (final day in <DateTime>[
        dayOf(4, 18),
        dayOf(4, 19),
        dayOf(4, 27),
        last,
      ]) {
        expect(rig.store.isStale(day), isTrue, reason: "$day");
      }
      for (var offset = 0; offset < 7; offset++) {
        expect(
          rig.store.isStale(CalendarDates.addDays(monday, offset)),
          isFalse,
        );
      }
      expect(rig.source.reads, hasLength(3));
      expect(rig.source.availabilityReads, hasLength(3));
      expect(rig.source.reads.last.first, monday);
      expect(rig.source.reads.last.last, sunday);
      expect(rig.source.availabilityReads.last.first, monday);
      expect(rig.source.availabilityReads.last.last, sunday);
    });

    for (final availabilityFirst in <bool>[false, true]) {
      test("a change announced while one call is answered reads the day "
          "again once the read finishes, its ${availabilityFirst ? "availability" : "entries"} "
          "answered first", () async {
        final rig = Rig();
        addTearDown(rig.dispose);
        rig.store.show(monday, sunday);
        final x = salonAvailability();
        if (availabilityFirst) {
          rig.source.availabilityReads.single.answer(x);
        } else {
          rig.source.reads.single.answer(salonEntries());
        }
        await settle();
        rig.announce(
          CalendarAvailabilityDaysChanged<String>(wednesday, wednesday),
        );
        expect(rig.source.reads, hasLength(1));
        expect(rig.source.availabilityReads, hasLength(1));
        if (availabilityFirst) {
          rig.source.reads.single.answer(salonEntries());
        } else {
          rig.source.availabilityReads.single.answer(x);
        }
        await settle();
        expect(rig.store.isRead(wednesday), isTrue);
        expect(rig.source.reads, hasLength(2));
        expect(rig.source.availabilityReads, hasLength(2));
        expect(rig.source.reads.last.first, wednesday);
        expect(rig.source.reads.last.last, wednesday);
        expect(rig.source.availabilityReads.last.first, wednesday);
        expect(rig.source.availabilityReads.last.last, wednesday);
        final y = withTimeOff(wednesday);
        await rig.answerLast(y, entries: salonEntries());
        expect(
          identical(
            visitsOf(rig.store, wednesday, thursday).single.availability,
            y,
          ),
          isTrue,
        );
        expect(
          identical(
            visitsOf(rig.store, tuesday, wednesday).single.availability,
            x,
          ),
          isTrue,
        );
      });
    }

    test("a write confirmed between a read's two answers stands over the "
        "read's older entry", () async {
      final rig = Rig();
      addTearDown(rig.dispose);
      rig.store.show(monday, sunday);
      final entries = salonEntries();
      await rig.answerLast(salonAvailability(), entries: entries);
      rig.store.invalidate(sunday, sunday);
      expect(rig.source.reads, hasLength(2));
      rig.source.reads.last.answer(entries);
      await settle();
      final a1 = entries.first;
      final moved = booked(
        "a1",
        <CalendarResource>{stylistA},
        sunday,
        840,
        900,
      );
      final answer = await rig.store.requestMove(moved);
      expect(answer, moved);
      rig.source.availabilityReads.last.answer(salonAvailability());
      await settle();
      expect(rig.store.storedEntry(a1.id!), moved);
      expect(rig.source.reads, hasLength(2));
      expect(rig.source.availabilityReads, hasLength(2));
    });

    for (final heldCall in <String>["availability", "entries"]) {
      test("a zone change with the show's $heldCall call held drops that "
          "call's later answer", () async {
        final rig = Rig();
        addTearDown(rig.dispose);
        rig.store.show(monday, sunday);
        final entries = <CalendarEntry<String>>[
          booked("a1", <CalendarResource>{stylistA}, wednesday, 600, 660),
        ];
        final show = 0;
        if (heldCall == "availability") {
          rig.source.reads[show].answer(entries);
        } else {
          rig.source.availabilityReads[show].answer(salonAvailability());
        }
        await settle();
        final newYork = tz.getLocation("America/New_York");
        rig.store.zone = newYork;
        final nyWednesday = tz.TZDateTime(newYork, 2026, 4, 22);
        expect(rig.store.isRead(nyWednesday), isFalse);
        expect(rig.source.reads.length, greaterThan(1));
        expect(
          rig.source.availabilityReads,
          hasLength(rig.source.reads.length),
        );
        for (var index = 1; index < rig.source.reads.length; index++) {
          expect(
            rig.source.availabilityReads[index].first,
            rig.source.reads[index].first,
          );
          expect(
            rig.source.availabilityReads[index].last,
            rig.source.reads[index].last,
          );
        }
        final sent = rig.source.reads.length;
        final notified = rig.notifications;
        if (heldCall == "availability") {
          rig.source.availabilityReads[show].answer(salonAvailability());
        } else {
          rig.source.reads[show].answer(entries);
        }
        await settle();
        expect(rig.notifications, notified);
        expect(rig.source.reads, hasLength(sent));
        expect(rig.store.isRead(nyWednesday), isFalse);
        expect(rig.store.storedEntry("a1"), isNull);

        final y = everyDayOfA(9, 17);
        for (var index = 1; index < sent; index++) {
          await rig.answer(index, y);
        }
        expect(rig.store.isRead(nyWednesday), isTrue);
        expect(rig.store.storedEntry("a1"), isNull);
        final visits = visitsOf(
          rig.store,
          nyWednesday,
          tz.TZDateTime(newYork, 2026, 4, 23),
        );
        expect(visits, hasLength(1));
        expect(identical(visits.single.availability, y), isTrue);
      });

      test("a zone change with the show's $heldCall call held, which then "
          "fails, notifies and marks nothing", () async {
        final rig = Rig();
        addTearDown(rig.dispose);
        rig.store.show(monday, sunday);
        if (heldCall == "availability") {
          rig.source.reads.single.answer(salonEntries());
        } else {
          rig.source.availabilityReads.single.answer(salonAvailability());
        }
        await settle();
        final newYork = tz.getLocation("America/New_York");
        rig.store.zone = newYork;
        final notified = rig.notifications;
        const e = AvailabilityFailure("e");
        if (heldCall == "availability") {
          rig.source.availabilityReads.first.fail(e);
        } else {
          rig.source.reads.first.fail(e);
        }
        await settle();
        expect(rig.notifications, notified);
        for (var offset = 0; offset < 7; offset++) {
          expect(
            rig.store.readFailed(tz.TZDateTime(newYork, 2026, 4, 20 + offset)),
            isFalse,
          );
        }
      });
    }
  });

  test("AS16 a visit reads the held stretches by a binary search and a "
      "walk, and looks up one mark per day while a day is marked", () {
    ({CachingCalendarStore<String> store, HeldAvailabilitySource source})
    storeOf(int days) {
      final source = HeldAvailabilitySource()
        ..answersNow = true
        ..availabilityOf = (first, last) {
          return CalendarSourceAvailability(
            resources: <CalendarResource, CalendarAvailability>{
              stylistA: salonHoursOfA(),
            },
          );
        };
      final store = CachingCalendarStore<String>(dataSource: source);
      for (var offset = 0; offset < days; offset++) {
        final day = CalendarDates.addDays(monday, offset);
        store.prefetch(day, day);
      }
      // Setup sanity: each day was read alone, with an answer of its own.
      expect(source.availabilityReadsNow, hasLength(days));
      return (store: store, source: source);
    }

    ({int visits, int lookups}) costOf(
      CachingCalendarStore<String> store,
      DateTime start,
      DateTime end,
    ) {
      var visits = 0;
      final before = debugHeldAvailabilityLookupCount;
      store.visitAvailability(start, end, (availability, from, to) {
        visits++;
        return false;
      });
      return (
        visits: visits,
        lookups: debugHeldAvailabilityLookupCount - before,
      );
    }

    final small = storeOf(64);
    addTearDown(small.store.dispose);
    final large = storeOf(1024);
    addTearDown(large.store.dispose);
    final may1 = dayOf(5, 1);
    final hourStart = hourOf(may1, 10);
    final hourEnd = hourOf(may1, 11);
    final daysEnd = hourOf(dayOf(5, 4), 10);

    // floor(log2(n + 1)) + m to ceil(log2(n + 1)) + m + 1, for n held
    // stretches of which the range meets m.
    final hourSmall = costOf(small.store, hourStart, hourEnd);
    expect(hourSmall.visits, 1);
    expect(hourSmall.lookups, inInclusiveRange(7, 9));
    final hourLarge = costOf(large.store, hourStart, hourEnd);
    expect(hourLarge.visits, 1);
    expect(hourLarge.lookups, inInclusiveRange(11, 13));
    final daysSmall = costOf(small.store, hourStart, daysEnd);
    expect(daysSmall.visits, 4);
    expect(daysSmall.lookups, inInclusiveRange(10, 12));

    final dayAfter = CalendarDates.addDays(monday, 64);
    small.source.availabilityThrown = const AvailabilityFailure("Offline.");
    small.store.prefetch(dayAfter, dayAfter);
    expect(small.store.readFailed(dayAfter), isTrue);
    final hourMarked = costOf(small.store, hourStart, hourEnd);
    expect(hourMarked.visits, hourSmall.visits);
    expect(hourMarked.lookups, hourSmall.lookups + 1);
    final daysMarked = costOf(small.store, hourStart, daysEnd);
    expect(daysMarked.visits, daysSmall.visits);
    expect(daysMarked.lookups, daysSmall.lookups + 4);
  });
}
