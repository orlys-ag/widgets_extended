/// How a kit part draws one entry: [CalendarKitEntryStyle], and the
/// function of an entry an app gives a part to style each,
/// [CalendarKitEntryStyleOf].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';

/// How a kit part draws one entry: the colour of its leading [edge], the
/// [icon] that marks it, drawn in [edge], or none, the [tint] behind it,
/// and its [summaries], the lines that sum up its payload.
@immutable
final class CalendarKitEntryStyle {
  /// A style of [edge] and, where given, [icon], [tint] and [summaries].
  const CalendarKitEntryStyle({
    required this.edge,
    this.icon,
    this.tint,
    this.summaries = const <String>[],
  });

  /// The colour of the entry's leading edge, and of its [icon].
  final Color edge;

  /// The icon that marks the entry, or none.
  final IconData? icon;

  /// The colour drawn behind the entry, or null for the default of the
  /// part that draws it.
  final Color? tint;

  /// The lines that sum up the entry's payload, in the order a part shows
  /// them, or none.
  final List<String> summaries;

  @override
  bool operator ==(Object other) {
    return other is CalendarKitEntryStyle &&
        other.edge == edge &&
        other.icon == icon &&
        other.tint == tint &&
        listEquals(other.summaries, summaries);
  }

  @override
  int get hashCode {
    return Object.hash(edge, icon, tint, Object.hashAll(summaries));
  }
}

/// The style a kit part draws [entry] in, which an app derives from the
/// entry's payload.
typedef CalendarKitEntryStyleOf<T> =
    CalendarKitEntryStyle Function(CalendarEntry<T> entry);
