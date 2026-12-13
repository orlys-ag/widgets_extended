/// An app's own localizations delegate that counts its loads, for the
/// composition tests of the Material localizations the calendar puts in.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// An app's own strings, which the calendar never reads.
final class AppStrings {
  const AppStrings();
}

/// The app's delegate of [AppStrings], counting its loads: each takes
/// [delay], or answers within the call where it is null, and it asks a
/// reload at every rebuild of a [Localizations] where [reloads].
final class CountingAppDelegate extends LocalizationsDelegate<AppStrings> {
  CountingAppDelegate({this.delay, this.reloads = false});

  final Duration? delay;

  final bool reloads;

  int loads = 0;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<AppStrings> load(Locale locale) {
    loads++;
    final delay = this.delay;
    if (delay == null) {
      return SynchronousFuture<AppStrings>(const AppStrings());
    }
    return Future<AppStrings>.delayed(delay, () {
      return const AppStrings();
    });
  }

  @override
  bool shouldReload(CountingAppDelegate old) {
    return reloads;
  }
}
