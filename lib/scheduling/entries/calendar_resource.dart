/// What an entry is booked on, [CalendarResource]: a kind a host declares,
/// such as a stylist or a room, and its id.
library;

import 'package:flutter/foundation.dart';

/// A resource an entry is booked on (`CalendarEntry.resources`), such as an
/// employee, a room or a chair.
///
/// A host declares each kind of resource as its own subclass, in a class
/// it declares `final` or `base`, and may give it more fields, such as a
/// name. Two resources are equal where they are of the same runtime type,
/// their kind, and have the same [id], so two kinds may share an id, and a
/// resource whose other fields differ is still the same resource. [==] and
/// [hashCode] are not overridden: the analyzer reports an override as
/// `invalid_override_of_non_virtual_member`, and the module's sets and its
/// index compare resources by these two.
@immutable
abstract base class CalendarResource {
  /// The resource of this kind named [id].
  const CalendarResource(this.id);

  /// The id naming this resource among those of its kind.
  final String id;

  @override
  @nonVirtual
  bool operator ==(Object other) {
    return other is CalendarResource &&
        other.runtimeType == runtimeType &&
        other.id == id;
  }

  @override
  @nonVirtual
  int get hashCode {
    return Object.hash(runtimeType, id);
  }

  @override
  String toString() {
    return "$runtimeType($id)";
  }
}
