/// The Material and Cupertino localizations a `material_ui` [MaterialApp]
/// gives by default, put in above the composition's own Material widgets
/// where the app gives none.
library;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/calendar_localizations.dart';

/// Puts the US English [DefaultMaterialLocalizations] and
/// [DefaultCupertinoLocalizations] above [child] where the [Localizations]
/// above hold no [MaterialLocalizations] or no [CupertinoLocalizations]
/// respectively, whatever their locale, as an app with no `material_ui`
/// [MaterialApp] above does: one on `package:flutter/material.dart`, whose
/// localizations are types apart, a `WidgetsApp` or a `CupertinoApp`.
/// Where the app gives both, it builds [child] alone, so the app's own
/// words stand.
///
/// The [Localizations] it puts in holds the locale of the one above and,
/// besides the defaults it adds, only the [WidgetsLocalizations], the
/// [CalendarLocalizations] and the Material or Cupertino localizations the
/// one above has already loaded, each handed on as loaded, so it loads
/// nothing of the app's again and builds [child] in the frame it is built;
/// it reloads one of them only where the one above holds another. It keeps
/// the [Directionality] above, which a [Localizations] would otherwise set
/// from its locale. With no [Localizations] above, its locale is US English
/// and it holds [DefaultWidgetsLocalizations].
///
/// So it goes around the composition's own Material widgets alone, which
/// read no localizations of other types: a host's builder below it would
/// find none of the app's own.
class MaterialAppLocalizationsFallback extends StatelessWidget {
  /// The localizations [child]'s Material widgets need.
  const MaterialAppLocalizationsFallback({super.key, required this.child});

  /// The widget below this widget in the tree.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final material = Localizations.of<MaterialLocalizations>(
      context,
      MaterialLocalizations,
    );
    final cupertino = Localizations.of<CupertinoLocalizations>(
      context,
      CupertinoLocalizations,
    );
    if (material != null && cupertino != null) {
      return child;
    }
    final widgets = Localizations.of<WidgetsLocalizations>(
      context,
      WidgetsLocalizations,
    );
    final calendar = Localizations.of<CalendarLocalizations>(
      context,
      CalendarLocalizations,
    );
    final direction = Directionality.maybeOf(context);
    return Localizations(
      locale: Localizations.maybeLocaleOf(context) ?? const Locale("en", "US"),
      delegates: <LocalizationsDelegate<Object?>>[
        if (material == null)
          const _AnyLocaleMaterialDelegate()
        else
          _LoadedDelegate<MaterialLocalizations>(material),
        if (cupertino == null)
          const _AnyLocaleCupertinoDelegate()
        else
          _LoadedDelegate<CupertinoLocalizations>(cupertino),
        if (widgets == null)
          DefaultWidgetsLocalizations.delegate
        else
          _LoadedDelegate<WidgetsLocalizations>(widgets),
        if (calendar != null) _LoadedDelegate<CalendarLocalizations>(calendar),
      ],
      child: direction == null
          ? child
          : Directionality(textDirection: direction, child: child),
    );
  }
}

/// The localizations [loaded] of type [T], already loaded above, handed on
/// for every locale, at once; reloaded only for another instance.
final class _LoadedDelegate<T> extends LocalizationsDelegate<T> {
  const _LoadedDelegate(this.loaded);

  final T loaded;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<T> load(Locale locale) {
    return SynchronousFuture<T>(loaded);
  }

  @override
  bool shouldReload(_LoadedDelegate<T> old) {
    return !identical(old.loaded, loaded);
  }
}

/// [DefaultMaterialLocalizations.delegate] for every locale, which loads
/// only for English.
final class _AnyLocaleMaterialDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _AnyLocaleMaterialDelegate();

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    return SynchronousFuture<MaterialLocalizations>(
      const DefaultMaterialLocalizations(),
    );
  }

  @override
  bool shouldReload(_AnyLocaleMaterialDelegate old) {
    return false;
  }
}

/// [DefaultCupertinoLocalizations.delegate] for every locale, which loads
/// only for English.
final class _AnyLocaleCupertinoDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AnyLocaleCupertinoDelegate();

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    return SynchronousFuture<CupertinoLocalizations>(
      const DefaultCupertinoLocalizations(),
    );
  }

  @override
  bool shouldReload(_AnyLocaleCupertinoDelegate old) {
    return false;
  }
}
