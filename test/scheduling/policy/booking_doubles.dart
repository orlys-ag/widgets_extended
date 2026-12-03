/// The resource kinds the booking tests book entries on: [Stylist]s, the
/// tests' A and B, and [Room]s.
library;

import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';

/// A stylist, a kind of resource whose bookings a per-resource policy of
/// its kind keeps apart.
final class Stylist extends CalendarResource {
  const Stylist(super.id);
}

/// A room, a second kind of resource, which may share an id with a
/// stylist.
final class Room extends CalendarResource {
  const Room(super.id);
}

/// The tests' stylist A.
const Stylist stylistA = Stylist("a");

/// The tests' stylist B.
const Stylist stylistB = Stylist("b");
