/// A kind a new entry may start as, [CalendarEntryKind]: what a create's
/// kind picker offers, and the draft a pick of it opens the form on.
library;

import 'package:flutter/widgets.dart';

/// One kind a new entry may start as, which a create's kind picker offers
/// as a row of its [label], [description], [icon] and [color]: a pick of it
/// opens the entry's form on a draft of its [payload] and [color].
@immutable
final class CalendarEntryKind<T> {
  /// A kind named [label], whose draft holds [payload] and [color].
  const CalendarEntryKind({
    required this.label,
    required this.payload,
    required this.color,
    this.icon,
    this.description,
  });

  /// The kind's name, the picker row's title.
  final String label;

  /// The payload of a draft of this kind.
  final T payload;

  /// The colour of a draft of this kind, which the picker row's icon and
  /// the badge behind it draw in.
  final Color color;

  /// The icon the picker row shows at its start, in a badge of [color];
  /// null shows the badge without one.
  final IconData? icon;

  /// A line under [label] in the picker row saying what the kind is for;
  /// null shows none.
  final String? description;
}
