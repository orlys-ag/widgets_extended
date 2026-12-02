/// How a kit part draws one entry: [CalendarKitEntryStyle], and the
/// function of an entry an app gives a part to style each,
/// [CalendarKitEntryStyleOf].
library;

import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';

/// How a kit part draws one entry: the colour of its leading [edge], and
/// the [icon] that marks it, drawn in [edge], or none.
@immutable
final class CalendarKitEntryStyle {
  /// A style of [edge] and, where given, [icon].
  const CalendarKitEntryStyle({required this.edge, this.icon});

  /// The colour of the entry's leading edge, and of its [icon].
  final Color edge;

  /// The icon that marks the entry, or none.
  final IconData? icon;

  @override
  bool operator ==(Object other) {
    return other is CalendarKitEntryStyle &&
        other.edge == edge &&
        other.icon == icon;
  }

  @override
  int get hashCode {
    return Object.hash(edge, icon);
  }
}

/// The style a kit part draws [entry] in, which an app derives from the
/// entry's payload.
typedef CalendarKitEntryStyleOf<T> =
    CalendarKitEntryStyle Function(CalendarEntry<T> entry);
