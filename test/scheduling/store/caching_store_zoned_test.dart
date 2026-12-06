/// The caching store over a zoned data source: the read it asks, stated on
/// its zone's clock, the entries and writes it passes in `TZDateTime`s, the
/// zoned changes any store maps by their instants and dates, the zone it
/// never leaves for the device's, the availability it reads in the same
/// read, the plain times it refuses, the sources of both clocks it refuses,
/// and the read lifecycle it shares with a device source.
library;

import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import '../zones.dart';
import 'availability_source_doubles.dart';
import 'zoned_source_doubles.dart';

/// The error a test fails a source call with.
final class ZonedFailure implements Exception {
  const ZonedFailure(this.message);

  final String message;

  @override
  String toString() {
    return message;
  }
}

/// America/New_York, the zone "such a store" reads.
tz.Location get newYork {
  return tz.getLocation("America/New_York");
}

/// America/Los_Angeles, the zone the tests move a store to.
tz.Location get losAngeles {
  return tz.getLocation("America/Los_Angeles");
}

/// [zone]'s [hour]:[minute] of 2026-[month]-[day], a `TZDateTime`.
tz.TZDateTime at(
  tz.Location zone,
  int month,
  int day, [
  int hour = 0,
  int minute = 0,
]) {
  return tz.TZDateTime(zone, 2026, month, day, hour, minute);
}

/// A timed entry [id] from [start] to [end], booked on [resources].
CalendarEntry<String> timed(
  String? id,
  DateTime start,
  DateTime end, {
  Set<CalendarResource> resources = const <CalendarResource>{},
}) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id ?? "draft",
    color: const Color(0xFF3366CC),
    payload: id ?? "draft",
    resources: resources,
  );
}

/// An all-day entry [id] from [start] to [end], an exclusive end.
CalendarEntry<String> allDay(String? id, DateTime start, DateTime end) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id ?? "draft",
    color: const Color(0xFF3366CC),
    payload: id ?? "draft",
    isAllDay: true,
  );
}

/// A `CachingCalendarStore<String>.zoned` over [source], on [zone], "such a
/// store" by default, on a stream of changes, counting how often it
/// notifies.
final class ZonedRig {
  ZonedRig({HeldZonedSource? source, tz.Location? zone, int readAhead = 0})
    : source = source ?? HeldZonedSource() {
    store = CachingCalendarStore<String>.zoned(
      dataSource: this.source,
      zone: zone ?? newYork,
      changes: changes.stream,
      readAhead: readAhead,
    );
    store.addListener(() {
      notifications++;
    });
  }

  final HeldZonedSource source;

  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>(sync: true);

  late final CachingCalendarStore<String> store;

  int notifications = 0;

  bool _disposed = false;

  /// Announces [change] on the store's stream.
  void announce(CalendarSourceChange<String> change) {
    changes.add(change);
  }

  /// Disposes the store, once.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    store.dispose();
    unawaited(changes.close());
  }
}

/// A rig over [source], disposed after the test.
ZonedRig rigOf({
  HeldZonedSource? source,
  tz.Location? zone,
  int readAhead = 0,
}) {
  final rig = ZonedRig(source: source, zone: zone, readAhead: readAhead);
  addTearDown(rig.dispose);
  return rig;
}

/// Lets the futures the held calls' answers resolve run.
Future<void> settle() {
  return pumpEventQueue();
}

/// Answers every read call of [source] not answered yet: its entries call
/// with [entries], and where it answers availability its availability call
/// with [availability]. Then settles.
Future<void> answerPending(
  HeldZonedSource source, {
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
  CalendarSourceAvailability? availability,
}) async {
  for (final call in source.reads) {
    if (!call.completer.isCompleted) {
      call.answer(entries);
    }
  }
  if (source is HeldZonedAvailabilitySource) {
    for (final call in source.availabilityReads) {
      if (!call.completer.isCompleted) {
        call.answer(availability ?? salonAvailability());
      }
    }
  }
  await settle();
}

/// The read of [zone]'s days from [first] to [last].
CalendarZonedRead readOf(tz.Location zone, DateTime first, DateTime last) {
  return CalendarZonedRead(zone: zone, first: first, last: last);
}

/// The ids and start instants [store] shows on each day of 2026-[month]
/// from [first] to [last].
List<List<(String?, DateTime)>> shownOf(
  CalendarStore<String> store,
  int month,
  int first,
  int last,
) {
  return <List<(String?, DateTime)>>[
    for (var day = first; day <= last; day++)
      <(String?, DateTime)>[
        for (final shown in store.entriesOn(DateTime(2026, month, day)))
          (shown.entry.id, shown.entry.start),
      ],
  ];
}

/// A matcher of an [ArgumentError] naming [name].
Matcher throwsArgumentNaming(String name) {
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

/// What the schedule check under [salonRules] finds in the change of
/// [entry] to [start] to [end], reading through [booked], at [now].
List<CalendarScheduleProblem> problemsOf(
  CalendarBookingReader<String> booked,
  CalendarEntry<String> entry,
  DateTime start,
  DateTime end,
  CalendarNow now,
) {
  return CalendarScheduleCheck<String>(
    schedule: CalendarSchedule.of(start, end, isAllDay: false),
    rules: salonRules(),
    now: now,
    entry: entry,
    booked: booked,
  ).problems;
}

/// The days of 2026-[month] from [first] to [last] that [reader] reports
/// stale, as ISO dates.
List<String> staleOf(
  CalendarEntryReader<String> reader,
  int month,
  int first,
  int last,
) {
  return <String>[
    for (var day = first; day <= last; day++)
      if (reader.isStale(DateTime(2026, month, day)))
        CalendarDates.isoDate(DateTime(2026, month, day)),
  ];
}

/// A zoned source that is also an availability source of the device's
/// clock.
final class ZonedWithDeviceAvailability extends HeldZonedSource
    implements CalendarAvailabilitySource {
  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
    throw UnimplementedError("A refused source is never read.");
  }
}

/// A device-clock source that is also a zoned availability source.
final class DeviceWithZonedAvailability
    implements CalendarDataSource<String>, CalendarZonedAvailabilitySource {
  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    throw UnimplementedError("A refused source is never read.");
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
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
}

/// A store over a zoned source whose [allowsDeviceZone] answers true, as a
/// subclass may make it despite the annotation.
final class DeviceZoneAllowed extends CachingCalendarStore<String> {
  DeviceZoneAllowed(HeldZonedSource source)
    : super.zoned(dataSource: source, zone: newYork);

  @override
  // ignore: invalid_override_of_non_virtual_member
  bool get allowsDeviceZone {
    return true;
  }
}

void main() {
  setUpAll(ensureZones);

  test("ZS1 a show asks one read of the store's days exactly, on New York's "
      "clock, and makes no other source call", () {
    final rig = rigOf();
    rig.store.show(DateTime(2026, 3, 7), DateTime(2026, 3, 9));
    expect(rig.source.reads, hasLength(1));
    final read = rig.source.reads.single.read;
    expect(read.zone, newYork);
    expect(read.first, at(newYork, 3, 7));
    expect(read.last, at(newYork, 3, 9));
    expect(read.end, at(newYork, 3, 10));
    expect(rig.source.calls, 1);
  });

  test("ZS2 the entries a zoned source answers show at their instants, an "
      "all-day one on its dates, in TZDateTimes of New York", () async {
    final rig = rigOf();
    rig.store.show(DateTime(2026, 3, 7), DateTime(2026, 3, 9));
    // 01:30 EST to 03:30 EDT, across the hour New York's clock skips.
    final night = timed(
      "night",
      at(newYork, 3, 8, 1, 30),
      at(newYork, 3, 8, 3, 30),
    );
    final day = allDay("day", at(newYork, 3, 8), at(newYork, 3, 9));
    rig.source.reads.single.answer(<CalendarEntry<String>>[night, day]);
    await settle();
    final shown = <String, CalendarEntry<String>>{
      for (final entry in rig.store.entriesOn(DateTime(2026, 3, 8)))
        entry.entry.id!: entry.entry,
    };
    expect(shown.keys.toSet(), <String>{"night", "day"});
    expect(shown["night"]!.start, at(newYork, 3, 8, 1, 30));
    expect(shown["night"]!.end, at(newYork, 3, 8, 3, 30));
    expect(shown["day"]!.start, at(newYork, 3, 8));
    expect(shown["day"]!.end, at(newYork, 3, 9));
  });

  test("ZS3 every write sends the store's form, TZDateTimes of New York, "
      "and the store holds each answer in that form", () async {
    final rig = rigOf();
    final store = rig.store;
    final source = rig.source;
    store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    source.reads.single.answer(const <CalendarEntry<String>>[]);
    await settle();

    final opening = await store.create(
      timed(null, at(newYork, 3, 10, 9), at(newYork, 3, 10, 10)),
    );
    expect(source.created.single.start, at(newYork, 3, 10, 9));
    expect(source.created.single.end, at(newYork, 3, 10, 10));
    expect(store.storedEntry("c1")!.start, at(newYork, 3, 10, 9));
    expect(opening.id, "c1");

    // A move requested on Los Angeles's clock is sent on New York's.
    await store.requestMove(
      opening.copyWith(
        start: at(losAngeles, 3, 10, 8),
        end: at(losAngeles, 3, 10, 9),
      ),
    );
    expect(source.replaced.last.start, at(newYork, 3, 10, 11));
    expect(source.replaced.last.end, at(newYork, 3, 10, 12));
    expect(store.storedEntry("c1")!.start, at(newYork, 3, 10, 11));

    await store.requestMove(
      store.storedEntry("c1")!.copyWith(end: at(losAngeles, 3, 10, 10)),
    );
    expect(source.replaced.last.start, at(newYork, 3, 10, 11));
    expect(source.replaced.last.end, at(newYork, 3, 10, 13));
    expect(store.storedEntry("c1")!.end, at(newYork, 3, 10, 13));

    await store.update(store.storedEntry("c1")!.copyWith(title: "Renamed"));
    expect(source.replaced.last.title, "Renamed");
    expect(source.replaced.last.start, at(newYork, 3, 10, 11));
    expect(source.replaced.last.end, at(newYork, 3, 10, 13));
    expect(store.storedEntry("c1")!.title, "Renamed");
    expect(store.storedEntry("c1")!.start, at(newYork, 3, 10, 11));

    // An all-day draft of Los Angeles's day starts is sent at New York's.
    await store.create(
      allDay(null, at(losAngeles, 3, 11), at(losAngeles, 3, 12)),
    );
    expect(source.created.last.start, at(newYork, 3, 11));
    expect(source.created.last.end, at(newYork, 3, 12));
    expect(store.storedEntry("c2")!.start, at(newYork, 3, 11));
    expect(store.storedEntry("c2")!.end, at(newYork, 3, 12));

    await store.requestDelete("c1");
    expect(source.deleted, <String>["c1"]);
    expect(store.storedEntry("c1"), isNull);

    expect(<DateTime>[
      for (final entry in <CalendarEntry<String>>[
        ...source.created,
        ...source.replaced,
      ]) ...<DateTime>[entry.start, entry.end],
    ], everyElement(isA<tz.TZDateTime>()));
  });

  test("ZS4 a zoned change of days reads the store's days its instants touch "
      "on the store's clock, before and after a zone change; a put is held "
      "on the store's clock; an availability change of days reads as the "
      "change of days, and one of every day the shown range", () async {
    final source = HeldZonedAvailabilitySource();
    final rig = rigOf(source: source);
    final store = rig.store;
    store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    await answerPending(source);

    final change = CalendarZonedDaysChanged<String>(
      at(newYork, 3, 10),
      at(newYork, 3, 10),
      zone: newYork,
    );
    rig.announce(change);
    expect(source.reads, hasLength(2));
    expect(source.availabilityReads, hasLength(2));
    expect(
      source.reads.last.read,
      readOf(newYork, at(newYork, 3, 10), at(newYork, 3, 10)),
    );
    expect(source.availabilityReads.last.read, same(source.reads.last.read));
    await answerPending(source);

    store.zone = losAngeles;
    await answerPending(source);
    var sent = source.reads.length;
    rig.announce(change);
    expect(source.reads, hasLength(sent + 1));
    expect(source.availabilityReads, hasLength(sent + 1));
    expect(
      source.reads.last.read,
      readOf(losAngeles, at(losAngeles, 3, 9), at(losAngeles, 3, 10)),
    );
    await answerPending(source);

    rig.announce(
      CalendarEntryPut<String>(
        timed("put", at(newYork, 3, 11, 10), at(newYork, 3, 11, 11)),
      ),
    );
    expect(store.storedEntry("put")!.start, at(losAngeles, 3, 11, 7));
    expect(store.storedEntry("put")!.end, at(losAngeles, 3, 11, 8));

    sent = source.reads.length;
    rig.announce(
      CalendarZonedAvailabilityDaysChanged<String>(
        at(newYork, 3, 10),
        at(newYork, 3, 10),
        zone: newYork,
      ),
    );
    expect(source.reads, hasLength(sent + 1));
    expect(source.availabilityReads, hasLength(sent + 1));
    expect(
      source.availabilityReads.last.read,
      readOf(losAngeles, at(losAngeles, 3, 9), at(losAngeles, 3, 10)),
    );
    await answerPending(source);

    sent = source.reads.length;
    rig.announce(const CalendarAvailabilityChanged<String>());
    expect(source.reads, hasLength(sent + 1));
    expect(
      source.availabilityReads.last.read,
      readOf(losAngeles, at(losAngeles, 3, 9), at(losAngeles, 3, 15)),
    );
  });

  test("ZS5 a zone change re-reads the shown range on the new zone's clock "
      "and holds the entries there; a null zone is refused, changing "
      "nothing, also where a subclass answers that it allows one", () async {
    final rig = rigOf();
    final store = rig.store;
    final source = rig.source;
    store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    final entry = timed("t", at(newYork, 3, 10, 9), at(newYork, 3, 10, 10));
    source.reads.single.answer(<CalendarEntry<String>>[entry]);
    await settle();

    store.zone = losAngeles;
    expect(
      source.reads[1].read,
      readOf(losAngeles, at(losAngeles, 3, 9), at(losAngeles, 3, 15)),
    );
    expect(store.storedEntry("t")!.start, at(losAngeles, 3, 10, 6));
    expect(
      store.entriesOn(DateTime(2026, 3, 10)).single.entry.start,
      at(losAngeles, 3, 10, 6),
    );
    await answerPending(source, entries: <CalendarEntry<String>>[entry]);

    final shown = shownOf(store, 3, 9, 15);
    final status = store.status;
    final heard = rig.notifications;
    expect(() {
      store.zone = null;
    }, throwsArgumentNaming("zone"));
    expect(store.zone, losAngeles);
    expect(shownOf(store, 3, 9, 15), shown);
    expect(store.status, status);
    expect(rig.notifications, heard);

    expect(store.allowsDeviceZone, isFalse);
    final memory = MemoryCalendarStore<String>();
    addTearDown(memory.dispose);
    expect(memory.allowsDeviceZone, isTrue);
    final device = CachingCalendarStore<String>(
      dataSource: HeldAvailabilitySource(),
    );
    addTearDown(device.dispose);
    expect(device.allowsDeviceZone, isTrue);

    final subclassSource = HeldZonedSource();
    final subclass = DeviceZoneAllowed(subclassSource);
    addTearDown(subclass.dispose);
    // Setup sanity: the subclass answers that it allows the device's zone.
    expect(subclass.allowsDeviceZone, isTrue);
    subclass.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    subclassSource.reads.single.answer(<CalendarEntry<String>>[entry]);
    await settle();
    final subclassShown = shownOf(subclass, 3, 9, 15);
    final subclassStatus = subclass.status;
    final sent = subclassSource.reads.length;
    expect(() {
      subclass.zone = null;
    }, throwsArgumentNaming("zone"));
    expect(subclass.zone, newYork);
    expect(shownOf(subclass, 3, 9, 15), subclassShown);
    expect(subclass.status, subclassStatus);
    expect(subclassSource.reads, hasLength(sent));
  });

  test("ZS6 availability is read in the same read, given the same zoned "
      "read, and limits a booking on the store's clock; its failure marks "
      "the week until a retry reads it", () async {
    final source = HeldZonedAvailabilitySource()
      ..answersNow = true
      ..availabilityOf = (read) {
        return CalendarSourceAvailability(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: salonHoursOfA(),
          },
        );
      };
    final rig = rigOf(source: source);
    final store = rig.store;
    store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    expect(source.readsNow, hasLength(1));
    expect(source.availabilityReadsNow, hasLength(1));
    expect(source.availabilityReadsNow.single, same(source.readsNow.single));
    expect(source.calls, 2);

    final now = CalendarNow(time: at(newYork, 3, 1), today: at(newYork, 3, 1));
    final booking = timed(
      "a1",
      at(newYork, 3, 13, 9),
      at(newYork, 3, 13, 10),
      resources: <CalendarResource>{stylistA},
    );
    expect(
      problemsOf(
        store,
        booking,
        at(newYork, 3, 9, 9),
        at(newYork, 3, 9, 10),
        now,
      ),
      isEmpty,
    );
    expect(
      problemsOf(
        store,
        booking,
        at(newYork, 3, 9, 8, 30),
        at(newYork, 3, 9, 9, 30),
        now,
      ),
      const <CalendarScheduleProblem>[
        CalendarScheduleUnavailable(stylistA, atEnd: false),
      ],
    );

    final failing = HeldZonedAvailabilitySource();
    final failingRig = rigOf(source: failing);
    final second = failingRig.store;
    second.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    failing.reads.single.answer(const <CalendarEntry<String>>[]);
    const error = ZonedFailure("availability");
    failing.availabilityReads.single.fail(error);
    await settle();
    for (var day = 9; day <= 15; day++) {
      expect(second.readFailed(DateTime(2026, 3, day)), isTrue, reason: "$day");
    }
    expect(second.status, CalendarLoadStatus.failed);
    expect(second.loadError, same(error));
    expect(
      problemsOf(
        second,
        booking,
        at(newYork, 3, 9, 9),
        at(newYork, 3, 9, 10),
        now,
      ),
      <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(at(newYork, 3, 9), at(newYork, 3, 9)),
      ],
    );

    second.retry();
    await answerPending(
      failing,
      availability: CalendarSourceAvailability(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: salonHoursOfA(),
        },
      ),
    );
    expect(
      problemsOf(
        second,
        booking,
        at(newYork, 3, 9, 9),
        at(newYork, 3, 9, 10),
        now,
      ),
      isEmpty,
    );
  });

  test("ZS7 a plain time from a zoned source fails the read, the write or "
      "the put it comes in, and a TZDateTime of another zone is held at its "
      "instant, an all-day entry on its dates, though its instants miss the "
      "read's", () async {
    final plain = timed(
      "plain",
      DateTime(2026, 3, 10, 9),
      DateTime(2026, 3, 10, 10),
    );

    final reading = rigOf();
    reading.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    reading.source.reads.single.answer(<CalendarEntry<String>>[plain]);
    await settle();
    for (var day = 9; day <= 15; day++) {
      expect(
        reading.store.readFailed(DateTime(2026, 3, day)),
        isTrue,
        reason: "$day",
      );
    }
    expect(reading.store.loadError, isA<ArgumentError>());

    final writing = rigOf();
    writing.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    writing.source.reads.single.answer(const <CalendarEntry<String>>[]);
    await settle();
    writing.source.holdsWrites = true;
    final created = writing.store.create(
      timed(null, at(newYork, 3, 10, 9), at(newYork, 3, 10, 10)),
    );
    writing.source.heldWrites.single.complete(plain.copyWith(id: "c1"));
    await expectLater(created, throwsArgumentError);
    expect(writing.store.storedEntry("c1"), isNull);
    expect(writing.store.entriesOn(DateTime(2026, 3, 10)), isEmpty);

    final sent = writing.source.reads.length;
    writing.announce(CalendarEntryPut<String>(plain));
    expect(writing.store.storedEntry("plain"), isNull);
    expect(writing.source.reads, hasLength(sent + 1));
    expect(
      writing.source.reads.last.read,
      readOf(newYork, at(newYork, 3, 9), at(newYork, 3, 15)),
    );

    final other = rigOf();
    other.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
    other.source.reads.single.answer(<CalendarEntry<String>>[
      timed("la", at(losAngeles, 3, 10, 6), at(losAngeles, 3, 10, 7)),
      allDay("laDay", at(losAngeles, 3, 11), at(losAngeles, 3, 12)),
    ]);
    await settle();
    expect(other.store.storedEntry("la")!.start, at(newYork, 3, 10, 9));
    expect(other.store.storedEntry("la")!.end, at(newYork, 3, 10, 10));
    expect(other.store.storedEntry("laDay")!.start, at(newYork, 3, 11));
    expect(other.store.storedEntry("laDay")!.end, at(newYork, 3, 12));

    final kiritimati = tz.getLocation("Pacific/Kiritimati");
    final pagoPago = tz.getLocation("Pacific/Pago_Pago");
    final far = rigOf(zone: kiritimati);
    far.store.show(DateTime(2026, 3, 10), DateTime(2026, 3, 10));
    final read = far.source.reads.single.read;
    final farDay = allDay("far", at(pagoPago, 3, 10), at(pagoPago, 3, 11));
    // Setup sanity: the entry's instants lie after the read's.
    expect(farDay.start.isBefore(read.end), isFalse);
    far.source.reads.single.answer(<CalendarEntry<String>>[farDay]);
    await settle();
    expect(
      <String?>[
        for (final shown in far.store.entriesOn(DateTime(2026, 3, 10)))
          shown.entry.id,
      ],
      <String>["far"],
    );
    expect(far.store.storedEntry("far")!.start, at(kiritimati, 3, 10));
  });

  test("ZS8 a source of both clocks is refused before any store body runs, "
      "by either constructor", () {
    final zonedChanges = StreamController<CalendarSourceChange<String>>();
    addTearDown(() {
      unawaited(zonedChanges.close());
    });
    expect(() {
      CachingCalendarStore<String>.zoned(
        dataSource: ZonedWithDeviceAvailability(),
        zone: newYork,
        changes: zonedChanges.stream,
      );
    }, throwsArgumentNaming("dataSource"));
    expect(zonedChanges.hasListener, isFalse);

    final deviceChanges = StreamController<CalendarSourceChange<String>>();
    addTearDown(() {
      unawaited(deviceChanges.close());
    });
    expect(() {
      CachingCalendarStore<String>(
        dataSource: DeviceWithZonedAvailability(),
        changes: deviceChanges.stream,
      );
    }, throwsArgumentNaming("dataSource"));
    expect(deviceChanges.hasListener, isFalse);
  });

  group("ZS9 the read lifecycle over a zoned source", () {
    test(
      "a failed read marks its New York days with the source's error, and "
      "a retry ends the marks with a read of its own stating New York",
      () async {
        final rig = rigOf();
        final store = rig.store;
        store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
        const error = ZonedFailure("read");
        rig.source.reads.single.fail(error);
        await settle();
        for (var day = 9; day <= 11; day++) {
          expect(
            store.readFailed(DateTime(2026, 3, day)),
            isTrue,
            reason: "$day",
          );
        }
        expect(store.loadError, same(error));

        store.retry();
        expect(rig.source.reads, hasLength(2));
        expect(
          rig.source.reads.last.read,
          readOf(newYork, at(newYork, 3, 9), at(newYork, 3, 11)),
        );
        for (var day = 9; day <= 11; day++) {
          expect(
            store.readFailed(DateTime(2026, 3, day)),
            isFalse,
            reason: "$day",
          );
        }
      },
    );

    test("a refresh completes when its read answers, and when the store is "
        "disposed with it in flight", () async {
      final rig = rigOf();
      rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      await answerPending(rig.source);
      var done = false;
      unawaited(
        rig.store.refresh().then((_) {
          done = true;
        }),
      );
      expect(rig.source.reads, hasLength(2));
      await settle();
      expect(done, isFalse);
      await answerPending(rig.source);
      expect(done, isTrue);

      final disposing = rigOf();
      disposing.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      await answerPending(disposing.source);
      var disposedDone = false;
      unawaited(
        disposing.store.refresh().then((_) {
          disposedDone = true;
        }),
      );
      await settle();
      expect(disposedDone, isFalse);
      disposing.dispose();
      await settle();
      expect(disposedDone, isTrue);
    });

    test("a source answering within the call leaves a show ready within it, "
        "notifying once", () {
      final source = HeldZonedSource()..answersNow = true;
      final rig = rigOf(source: source);
      rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      expect(rig.store.status, CalendarLoadStatus.ready);
      expect(rig.notifications, 1);
      expect(
        source.readsNow.single,
        readOf(newYork, at(newYork, 3, 9), at(newYork, 3, 11)),
      );
    });

    test("a read that throws within the call marks its days with the thrown "
        "error within the call", () {
      const error = ZonedFailure("thrown");
      final source = HeldZonedSource()..readThrown = error;
      final rig = rigOf(source: source);
      rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      for (var day = 9; day <= 11; day++) {
        expect(
          rig.store.readFailed(DateTime(2026, 3, day)),
          isTrue,
          reason: "$day",
        );
      }
      expect(rig.store.loadError, same(error));
    });

    test(
      "a show whose unread days a prefetch's read covers in flight sends "
      "no second read, and that read's failure marks the shown days",
      () async {
        final rig = rigOf();
        rig.store.prefetch(DateTime(2026, 3, 8), DateTime(2026, 3, 12));
        expect(rig.source.reads, hasLength(1));
        rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
        expect(rig.source.reads, hasLength(1));
        const error = ZonedFailure("prefetch");
        rig.source.reads.single.fail(error);
        await settle();
        for (var day = 9; day <= 11; day++) {
          expect(
            rig.store.readFailed(DateTime(2026, 3, day)),
            isTrue,
            reason: "$day",
          );
        }
        expect(rig.store.status, CalendarLoadStatus.failed);
      },
    );

    test(
      "an invalidate of a read day off the shown range reports it stale "
      "in TZDateTimes of New York, and a prefetch reads that day alone",
      () async {
        final rig = rigOf();
        final store = rig.store;
        store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
        await answerPending(rig.source);
        store.show(DateTime(2026, 3, 16), DateTime(2026, 3, 22));
        await answerPending(rig.source);
        final reported = <CalendarStaleDays>[];
        store.addStaleDaysListener(reported.add);
        store.invalidate(DateTime(2026, 3, 12), DateTime(2026, 3, 12));
        expect(reported, hasLength(1));
        expect(reported.single.first, at(newYork, 3, 12));
        expect(reported.single.last, at(newYork, 3, 12));

        final sent = rig.source.reads.length;
        store.prefetch(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
        expect(rig.source.reads, hasLength(sent + 1));
        expect(
          rig.source.reads.last.read,
          readOf(newYork, at(newYork, 3, 12), at(newYork, 3, 12)),
        );
      },
    );

    test("a read-ahead of 2 asks the shown range and two New York days on "
        "each side in one read", () {
      final rig = rigOf(readAhead: 2);
      rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      expect(rig.source.reads, hasLength(1));
      expect(
        rig.source.reads.single.read,
        readOf(newYork, at(newYork, 3, 7), at(newYork, 3, 13)),
      );
    });

    test("a zone change with a read in flight drops that read's late answer, "
        "and a refresh waiting on it completes on the read stating Los "
        "Angeles", () async {
      final rig = rigOf();
      final store = rig.store;
      final source = rig.source;
      store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 11));
      await answerPending(source);
      var done = false;
      unawaited(
        store.refresh().then((_) {
          done = true;
        }),
      );
      final inFlight = source.reads.last;
      expect(inFlight.read.zone, newYork);

      store.zone = losAngeles;
      final reread = source.reads[2];
      expect(
        reread.read,
        readOf(losAngeles, at(losAngeles, 3, 9), at(losAngeles, 3, 11)),
      );
      inFlight.answer(<CalendarEntry<String>>[
        timed("late", at(newYork, 3, 10, 9), at(newYork, 3, 10, 10)),
      ]);
      await settle();
      expect(store.storedEntry("late"), isNull);
      expect(done, isFalse);
      reread.answer(const <CalendarEntry<String>>[]);
      await settle();
      expect(done, isTrue);
    });

    test("a zone change with a write in flight holds its answer, sent on "
        "New York's clock, in TZDateTimes of Los Angeles", () async {
      final rig = rigOf();
      final store = rig.store;
      final source = rig.source;
      store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
      final entry = timed("t", at(newYork, 3, 10, 9), at(newYork, 3, 10, 10));
      source.reads.single.answer(<CalendarEntry<String>>[entry]);
      await settle();
      source.holdsWrites = true;
      final moved = store.requestMove(
        entry.copyWith(
          start: at(newYork, 3, 10, 11),
          end: at(newYork, 3, 10, 12),
        ),
      );
      expect(source.replaced.single.start, at(newYork, 3, 10, 11));

      store.zone = losAngeles;
      source.heldWrites.single.complete(source.replaced.single);
      final answer = await moved;
      expect(answer.start, at(losAngeles, 3, 10, 8));
      expect(store.storedEntry("t")!.start, at(losAngeles, 3, 10, 8));
      expect(store.storedEntry("t")!.end, at(losAngeles, 3, 10, 9));
    });
  });

  test(
    "ZS10 a device change of days reads a zoned store's whole shown "
    "range; a zoned change of days leaves stale the store's days its "
    "instants touch, widened to its dates, over either kind of source",
    () async {
      final rig = rigOf();
      rig.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
      await answerPending(rig.source);
      rig.announce(
        CalendarDaysChanged<String>(
          DateTime(2026, 3, 10),
          DateTime(2026, 3, 10),
        ),
      );
      expect(rig.source.reads, hasLength(2));
      expect(
        rig.source.reads.last.read,
        readOf(newYork, at(newYork, 3, 9), at(newYork, 3, 15)),
      );

      final tokyo = tz.getLocation("Asia/Tokyo");
      final zonedSource = HeldZonedSource()..answersNow = true;
      final zoned = rigOf(source: zonedSource, zone: tokyo);
      final deviceSource = HeldAvailabilitySource()..answersNow = true;
      final deviceChanges = StreamController<CalendarSourceChange<String>>(
        sync: true,
      );
      final device = CachingCalendarStore<String>(
        dataSource: deviceSource,
        zone: tokyo,
        changes: deviceChanges.stream,
      );
      addTearDown(() {
        device.dispose();
        unawaited(deviceChanges.close());
      });
      final losAngelesChange = CalendarZonedDaysChanged<String>(
        at(losAngeles, 3, 10),
        at(losAngeles, 3, 10),
        zone: losAngeles,
      );
      final stores =
          <
            String,
            (
              CachingCalendarStore<String>,
              void Function(CalendarSourceChange<String>),
            )
          >{
            "zoned": (zoned.store, zoned.announce),
            "device": (device, deviceChanges.add),
          };
      for (final MapEntry(key: name, value: (store, announce))
          in stores.entries) {
        store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
        store.show(DateTime(2026, 4, 6), DateTime(2026, 4, 12));
        // Setup sanity: the earlier week is read and off the shown range.
        expect(store.isRead(DateTime(2026, 3, 10)), isTrue, reason: name);
        expect(staleOf(store, 3, 7, 17), isEmpty, reason: name);
        announce(losAngelesChange);
        expect(staleOf(store, 3, 7, 17), <String>[
          "2026-03-10",
          "2026-03-11",
        ], reason: name);
      }

      final kiritimati = tz.getLocation("Pacific/Kiritimati");
      final farSource = HeldZonedSource()..answersNow = true;
      final far = rigOf(source: farSource, zone: kiritimati);
      far.store.show(DateTime(2026, 3, 9), DateTime(2026, 3, 15));
      far.store.show(DateTime(2026, 4, 6), DateTime(2026, 4, 12));
      final gmtMinus12 = tz.getLocation("Etc/GMT+12");
      far.announce(
        CalendarZonedDaysChanged<String>(
          at(gmtMinus12, 3, 10),
          at(gmtMinus12, 3, 10),
          zone: gmtMinus12,
        ),
      );
      expect(staleOf(far.store, 3, 7, 17), <String>[
        "2026-03-10",
        "2026-03-11",
        "2026-03-12",
      ]);
    },
  );
}
