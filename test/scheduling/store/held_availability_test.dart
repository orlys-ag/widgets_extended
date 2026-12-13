/// The availability a caching store holds over instants: each hold's
/// replacement of what it meets, the join of `identical` neighbours, the
/// change a hold reports, and the visit of what is held with the marked
/// days unknown, on a zone's clock and on the device's.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/held_availability.dart';

import '../zones.dart';
import 'availability_source_doubles.dart';
import 'caching_store_availability_test.dart' show ThrowingDated;

/// The day number of 2026-04-20, a Monday, the first day the tests hold.
final int d0 = CalendarDates.dayNumber(DateTime(2026, 4, 20));

late tz.Location tokyo;

/// The instant, in microseconds since the epoch, of [hour] o'clock on the
/// day [offset] days after 2026-04-20 on Tokyo's clock.
int at(int offset, [int hour = 0]) {
  return tz.TZDateTime(
    tokyo,
    2026,
    4,
    20 + offset,
    hour,
  ).microsecondsSinceEpoch;
}

/// Answers the tests hold, told apart by identity in [visitsOf].
final CalendarSourceAvailability a = CalendarSourceAvailability(
  calendar: salonCalendarHours(),
);
final CalendarSourceAvailability b = CalendarSourceAvailability();
final CalendarSourceAvailability c = salonAvailability();

/// An answer `==` to [a] and not `identical` to it.
final CalendarSourceAvailability equalToA = CalendarSourceAvailability(
  calendar: a.calendar,
);

/// The name of [availability] among the tests' answers, by identity.
String nameOf(CalendarSourceAvailability? availability) {
  if (availability == null) {
    return "unknown";
  }
  for (final (name, answer) in <(String, CalendarSourceAvailability)>[
    ("a", a),
    ("b", b),
    ("c", c),
    ("equalToA", equalToA),
  ]) {
    if (identical(answer, availability)) {
      return name;
    }
  }
  return "other";
}

/// What [held] visits from [start] to [end], each stretch as its answer's
/// name and its bounds' instants, the days of [marked] taken as marked.
List<(String, int, int)> visitsOf(
  HeldAvailability held,
  DateTime start,
  DateTime end, {
  required tz.Location? zone,
  Set<int> marked = const <int>{},
}) {
  final visits = <(String, int, int)>[];
  held.visit(
    start,
    end,
    (availability, from, to) {
      visits.add((
        nameOf(availability),
        from.microsecondsSinceEpoch,
        to.microsecondsSinceEpoch,
      ));
      return false;
    },
    zone: zone,
    marked: marked.isEmpty ? null : marked.contains,
  );
  return visits;
}

/// What [held] visits over the instants from [first] to [last], two of
/// [at]'s offsets on Tokyo's clock.
List<(String, int, int)> tokyoVisits(
  HeldAvailability held,
  int first,
  int last, {
  Set<int> marked = const <int>{},
}) {
  return visitsOf(
    held,
    tz.TZDateTime.fromMicrosecondsSinceEpoch(tokyo, at(first)),
    tz.TZDateTime.fromMicrosecondsSinceEpoch(tokyo, at(last)),
    zone: tokyo,
    marked: marked,
  );
}

void main() {
  setUpAll(() {
    ensureZones();
    tokyo = tz.getLocation("Asia/Tokyo");
  });

  test("HA1 a hold reports a change where an instant held nothing or a "
      "replaced answer differs, and none for an identical or equal one", () {
    final held = HeldAvailability();
    expect(held.hold(d0, d0 + 1, a, zone: tokyo), isTrue);
    expect(held.hold(d0, d0 + 1, a, zone: tokyo), isFalse);
    expect(held.hold(d0, d0 + 1, equalToA, zone: tokyo), isFalse);
    expect(held.hold(d0, d0 + 1, b, zone: tokyo), isTrue);
    expect(held.hold(d0, d0 + 2, b, zone: tokyo), isTrue);
  });

  test("HA2 a hold replaces what it meets, splitting a stretch reaching "
      "past both its ends and trimming one reaching past one", () {
    final held = HeldAvailability();
    held
      ..hold(d0, d0 + 4, a, zone: tokyo)
      ..hold(d0 + 1, d0 + 2, b, zone: tokyo)
      ..hold(d0 + 4, d0 + 5, c, zone: tokyo);
    expect(tokyoVisits(held, 0, 6), <(String, int, int)>[
      ("a", at(0), at(1)),
      ("b", at(1), at(3)),
      ("a", at(3), at(4)),
      ("c", at(4), at(6)),
    ]);
  });

  test("HA3 neighbours holding an identical answer join, and neighbours "
      "holding equal ones do not", () {
    final held = HeldAvailability();
    held
      ..hold(d0, d0, a, zone: tokyo)
      ..hold(d0 + 1, d0 + 1, a, zone: tokyo);
    expect(tokyoVisits(held, 0, 3), <(String, int, int)>[("a", at(0), at(2))]);
    held.hold(d0 + 2, d0 + 2, equalToA, zone: tokyo);
    expect(tokyoVisits(held, 0, 3), <(String, int, int)>[
      ("a", at(0), at(2)),
      ("equalToA", at(2), at(3)),
    ]);
  });

  test("HA4 a visit gives each run of marked days an unknown availability, "
      "held or not, and visits nothing over the rest of what holds none", () {
    final held = HeldAvailability()..hold(d0, d0 + 3, a, zone: tokyo);
    expect(
      tokyoVisits(held, -1, 5, marked: <int>{d0 + 1, d0 + 2, d0 + 4}),
      <(String, int, int)>[
        ("a", at(0), at(1)),
        ("unknown", at(1), at(3)),
        ("a", at(3), at(4)),
        ("unknown", at(4), at(5)),
      ],
    );
  });

  test("HA5 a visit within one stretch passes the range's own times, and "
      "a visit stops at the first visitor call answering true", () {
    final held = HeldAvailability()
      ..hold(d0, d0 + 1, a, zone: tokyo)
      ..hold(d0 + 2, d0 + 2, b, zone: tokyo);
    final start = tz.TZDateTime(tokyo, 2026, 4, 20, 10);
    final end = tz.TZDateTime(tokyo, 2026, 4, 21, 10);
    final passed = <(DateTime, DateTime)>[];
    held.visit(start, end, (availability, from, to) {
      passed.add((from, to));
      return false;
    }, zone: tokyo);
    expect(passed, hasLength(1));
    expect(identical(passed.single.$1, start), isTrue);
    expect(identical(passed.single.$2, end), isTrue);
    var calls = 0;
    final stopped = held.visit(start, tz.TZDateTime(tokyo, 2026, 4, 23), (
      availability,
      from,
      to,
    ) {
      calls++;
      return true;
    }, zone: tokyo);
    expect((stopped, calls), (true, 1));
  });

  test("HA6 a hold whose comparison throws reports the throw and counts as "
      "a change", () {
    final held = HeldAvailability()
      ..hold(
        d0,
        d0,
        salonAvailability(dated: <CalendarDatedHours>[ThrowingDated(sunday)]),
        zone: tokyo,
      );
    final reported = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = reported.add;
    final bool changed;
    try {
      changed = held.hold(
        d0,
        d0,
        salonAvailability(dated: <CalendarDatedHours>[ThrowingDated(sunday)]),
        zone: tokyo,
      );
    } finally {
      FlutterError.onError = onError;
    }
    expect(changed, isTrue);
    expect(reported.single.exception, isA<StateError>());
  });

  test("HA7 a hold and a visit given no zone run on the device's clock, and "
      "a visit builds the bounds it gives on the clock it is given", () {
    final held = HeldAvailability()..hold(d0, d0, a, zone: null);
    final device = <(DateTime, DateTime)>[];
    held.visit(DateTime(2026, 4, 19), DateTime(2026, 4, 22), (
      availability,
      from,
      to,
    ) {
      device.add((from, to));
      return false;
    }, zone: null);
    expect(device, <(DateTime, DateTime)>[
      (DateTime(2026, 4, 20), DateTime(2026, 4, 21)),
    ]);
    final zoned = HeldAvailability()..hold(d0, d0, a, zone: tokyo);
    final onTokyo = <DateTime>[];
    zoned.visit(
      tz.TZDateTime(tokyo, 2026, 4, 19),
      tz.TZDateTime(tokyo, 2026, 4, 22),
      (availability, from, to) {
        onTokyo.addAll(<DateTime>[from, to]);
        return false;
      },
      zone: tokyo,
    );
    expect(
      <String>[
        for (final time in onTokyo) (time as tz.TZDateTime).location.name,
      ],
      <String>["Asia/Tokyo", "Asia/Tokyo"],
    );
  });
}
