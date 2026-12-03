/// The resources an entry is booked on: a resource's identity by its kind
/// and id, and the entry's resources in its value semantics and copy.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';

import '../policy/booking_doubles.dart';

/// A stylist that carries a name, which takes no part in its identity.
final class NamedStylist extends CalendarResource {
  const NamedStylist(super.id, this.name);

  final String name;
}

/// An entry on 21 April 2026 from 10:00 to 11:00, booked on [resources].
CalendarEntry<String> booking(
  Set<CalendarResource> resources, {
  String id = "booking",
}) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(2026, 4, 21, 10),
    end: DateTime(2026, 4, 21, 11),
    title: "Cut",
    color: const Color(0xFF3060C0),
    payload: "cut",
    resources: resources,
  );
}

void main() {
  test("RE1 a resource equals another of its kind and id, a resource of "
      "another kind and the same id differs, its hash follows, and its "
      "toString names its kind and id", () {
    expect(const Stylist("7"), const Stylist("7"));
    expect(Stylist("7".toString()), const Stylist("7"));
    expect(const Stylist("7"), isNot(const Stylist("8")));
    expect(const Stylist("7"), isNot(const Room("7")));
    expect(const Room("7"), isNot(const Stylist("7")));
    expect(const Stylist("7").hashCode, Stylist("7".toString()).hashCode);
    expect(<CalendarResource>{
      const Stylist("7"),
      const Room("7"),
    }, hasLength(2));
    // Fields of a host's own beside the id take no part in its identity.
    expect(const NamedStylist("7", "Ana"), const NamedStylist("7", "Bea"));
    expect(
      const NamedStylist("7", "Ana").hashCode,
      const NamedStylist("7", "Bea").hashCode,
    );
    expect(const NamedStylist("7", "Ana"), isNot(const Stylist("7")));
    expect(const Stylist("7").toString(), "Stylist(7)");
    expect(const Room("a").toString(), "Room(a)");
  });

  test("RE2 an entry carries the resources it is booked on, compared as a "
      "set, kept by copyWith, held as an unmodifiable copy and named by "
      "toString only where it has some", () {
    final two = booking(<CalendarResource>{stylistA, const Room("1")});
    final one = booking(<CalendarResource>{stylistA});
    final none = booking(<CalendarResource>{});
    expect(two.resources, <CalendarResource>{stylistA, const Room("1")});
    expect(one.resources, <CalendarResource>{stylistA});
    expect(none.resources, isEmpty);
    expect(
      CalendarEntry<String>(
        id: "default",
        start: DateTime(2026, 4, 21, 10),
        end: DateTime(2026, 4, 21, 11),
        title: "Cut",
        color: const Color(0xFF3060C0),
        payload: "cut",
      ).resources,
      isEmpty,
    );

    // Equal by the set, whatever its order; unequal where only the
    // resources differ.
    expect(booking(<CalendarResource>{const Room("1"), stylistA}), two);
    expect(
      booking(<CalendarResource>{const Room("1"), stylistA}).hashCode,
      two.hashCode,
    );
    expect(two, isNot(one));
    expect(one, isNot(none));
    expect(none, isNot(one));
    expect(one, isNot(booking(<CalendarResource>{stylistB})));

    // copyWith keeps them unless given others.
    expect(one.copyWith(title: "Colour").resources, <CalendarResource>{
      stylistA,
    });
    expect(
      one.copyWith(resources: <CalendarResource>{stylistB}).resources,
      <CalendarResource>{stylistB},
    );
    expect(one.copyWith(resources: <CalendarResource>{}).resources, isEmpty);

    // A copy, which the entry cannot change.
    final given = <CalendarResource>{stylistA};
    final copied = booking(given);
    given.add(stylistB);
    expect(copied.resources, <CalendarResource>{stylistA});
    expect(() {
      copied.resources.add(stylistB);
    }, throwsUnsupportedError);
    expect(() {
      none.resources.add(stylistB);
    }, throwsUnsupportedError);

    // toString names non-empty resources, and is unchanged otherwise.
    expect(
      one.toString(),
      "CalendarEntry(booking, 2026-04-21 10:00 to 2026-04-21 11:00, "
      "\"Cut\", cut, booked on {Stylist(a)})",
    );
    expect(
      none.toString(),
      "CalendarEntry(booking, 2026-04-21 10:00 to 2026-04-21 11:00, "
      "\"Cut\", cut)",
    );
  });
}
