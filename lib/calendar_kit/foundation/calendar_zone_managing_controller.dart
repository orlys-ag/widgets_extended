/// The mode of a settings sheet's time zone section, which a host may
/// hold: [CalendarZoneManagingController].
library;

import 'package:flutter/foundation.dart';

/// Whether a time zone section of the kit's settings sheet manages its
/// zones, [isManaging], which [open] and [close] change.
///
/// The section listens to it: a host that holds one opens and closes the
/// manage mode after mount and reads the mode the section's own Manage chip
/// sets. A section given none makes its own.
final class CalendarZoneManagingController extends ChangeNotifier {
  /// A controller whose mode starts as [isManaging].
  CalendarZoneManagingController({bool isManaging = false})
    : _isManaging = isManaging;

  bool _isManaging;

  /// Whether the section manages its zones.
  bool get isManaging {
    return _isManaging;
  }

  /// Opens the manage mode, notifying the listeners once, where it is
  /// closed; does nothing where it is open. Not to be called during a
  /// build, since the section rebuilds as it hears it.
  void open() {
    if (_isManaging) {
      return;
    }
    _isManaging = true;
    notifyListeners();
  }

  /// Closes the manage mode, notifying the listeners once, where it is
  /// open; does nothing where it is closed. Not to be called during a
  /// build, since the section rebuilds as it hears it.
  void close() {
    if (!_isManaging) {
      return;
    }
    _isManaging = false;
    notifyListeners();
  }
}
