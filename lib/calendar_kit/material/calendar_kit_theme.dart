/// The calendar kit's theme in the tree: the inherited [CalendarKitTheme],
/// whose [CalendarKitTheme.of] resolves the theme a kit part draws with,
/// the cache a widget that builds often reads it through,
/// [CalendarKitThemeCache], and the Material [ThemeExtension] that carries
/// one app-wide, [CalendarKitThemeExtension].
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_theme_data.dart';

/// Hands [data] down to the calendar kit's parts under it.
///
/// An [InheritedTheme], so a route a part opens through
/// [InheritedTheme.capture], as a modal bottom sheet does, sees the same
/// theme.
class CalendarKitTheme extends InheritedTheme {
  /// Creates a theme that the kit's parts under [child] draw with.
  const CalendarKitTheme({super.key, required this.data, required super.child});

  /// The theme the kit's parts under this widget draw with.
  final CalendarKitThemeData data;

  /// The theme a kit part under [context] draws with:
  ///
  /// 1. the [data] of the nearest [CalendarKitTheme];
  /// 2. else, where a [Theme] is above, its [ThemeData]'s
  ///    [CalendarKitThemeExtension];
  /// 3. else, where a [Theme] is above, the theme
  ///    [CalendarKitThemeExtension.fromColorScheme] gives its [ColorScheme]
  ///    over the calendar theme a `CalendarView` there draws with
  ///    ([CalendarThemeExtension.themeOf]);
  /// 4. else [CalendarKitThemeData.fromCalendarTheme] of that calendar
  ///    theme.
  ///
  /// Where the platform asks for no animations
  /// ([MediaQuery.maybeDisableAnimationsOf]), the theme comes back with
  /// its quick, surface and dialog motions [AnimationStyle.noAnimation] and
  /// its standard motion of zero duration, its curves kept, whatever it
  /// gave: a standard motion of zero duration is off in every part.
  ///
  /// Makes [context] depend on each source it reads, so it rebuilds when
  /// the theme it draws with changes. Never null.
  static CalendarKitThemeData of(BuildContext context) {
    return calendarKitThemeOnPlatform(context, _resolve(context, null));
  }

  /// The theme [of] gives before it applies the platform's animation
  /// setting, the one it derives from a [ColorScheme] and a calendar theme,
  /// or from a calendar theme alone, kept in [cache] where given.
  static CalendarKitThemeData _resolve(
    BuildContext context,
    CalendarKitThemeCache? cache,
  ) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<CalendarKitTheme>();
    if (inherited != null) {
      return inherited.data;
    }
    if (context.findAncestorWidgetOfExactType<Theme>() != null) {
      final theme = Theme.of(context);
      final extension = theme.extension<CalendarKitThemeExtension>();
      if (extension != null) {
        return extension.data;
      }
      final calendar = _calendarThemeOf(context, underTheme: true);
      return cache?._derivedFrom(theme.colorScheme, calendar) ??
          _derive(theme.colorScheme, calendar);
    }
    final calendar = _calendarThemeOf(context, underTheme: false);
    return cache?._derivedFrom(null, calendar) ?? _derive(null, calendar);
  }

  /// The calendar theme a `CalendarView` under [context] draws with, and
  /// the dependencies of [CalendarThemeExtension.themeOf], whose answer it
  /// is: the nearest [CalendarTheme]'s data; with none,
  /// [CalendarThemeData.builtIn] where no [Theme] is above, [underTheme]
  /// false; and only under a [Theme], [CalendarThemeExtension.themeOf]
  /// itself, which reads that [Theme].
  static CalendarThemeData _calendarThemeOf(
    BuildContext context, {
    required bool underTheme,
  }) {
    final ambient = context.dependOnInheritedWidgetOfExactType<CalendarTheme>();
    if (ambient != null) {
      return ambient.data;
    }
    if (!underTheme) {
      return CalendarThemeData.builtIn;
    }
    return CalendarThemeExtension.themeOf(context);
  }

  /// The theme [CalendarKitThemeExtension.fromColorScheme] gives [scheme]
  /// over [calendar], or where [scheme] is null the theme
  /// [CalendarKitThemeData.fromCalendarTheme] gives [calendar].
  static CalendarKitThemeData _derive(
    ColorScheme? scheme,
    CalendarThemeData calendar,
  ) {
    if (scheme == null) {
      return CalendarKitThemeData.fromCalendarTheme(calendar);
    }
    return CalendarKitThemeExtension.fromColorScheme(
      scheme,
      calendar: calendar,
    ).data;
  }

  /// [data] with its quick, surface and dialog motions
  /// [AnimationStyle.noAnimation] and its standard motion of zero duration,
  /// its curves kept.
  static CalendarKitThemeData _withoutMotion(CalendarKitThemeData data) {
    return data.copyWith(
      quickMotion: AnimationStyle.noAnimation,
      standardMotion: data.standardMotion.copyWith(duration: Duration.zero),
      surfaceMotion: AnimationStyle.noAnimation,
      dialogMotion: AnimationStyle.noAnimation,
    );
  }

  @override
  Widget wrap(BuildContext context, Widget child) {
    return CalendarKitTheme(data: data, child: child);
  }

  @override
  bool updateShouldNotify(CalendarKitTheme oldWidget) {
    return data != oldWidget.data;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    data.debugFillProperties(properties);
  }
}

/// [data] with the platform's animation setting at [context] applied, as
/// [CalendarKitTheme.of] applies it to the theme it resolves: where the
/// platform asks for no animations ([MediaQuery.maybeDisableAnimationsOf]),
/// [data] with its quick, surface and dialog motions
/// [AnimationStyle.noAnimation] and its standard motion of zero duration,
/// its curves kept; else [data] itself. Makes [context] depend on that
/// setting.
CalendarKitThemeData calendarKitThemeOnPlatform(
  BuildContext context,
  CalendarKitThemeData data,
) {
  if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
    return CalendarKitTheme._withoutMotion(data);
  }
  return data;
}

/// The theme [CalendarKitTheme.of] gives at [context] before it applies the
/// platform's animation setting, so that a part handed it applies that
/// setting where it draws, as it changes. Makes [context] depend on each
/// source it reads, as [CalendarKitTheme.of] does, except the setting.
CalendarKitThemeData calendarKitThemeBeforePlatform(BuildContext context) {
  return CalendarKitTheme._resolve(context, null);
}

/// Reads the theme [CalendarKitTheme.of] gives, keeping what that read
/// would make again at each call while its sources stay as they were: a
/// widget that builds often, as an entry of a view does, reads its kit
/// theme through one cache.
///
/// [of] answers what [CalendarKitTheme.of] answers at the same context,
/// with the same dependencies, through the same reads. It keeps the theme
/// it derives from a [ColorScheme] and a calendar theme, or from a
/// calendar theme alone, with them, and answers it again where the next
/// read's are `==` to them; and it keeps the copy with every motion off
/// that it makes where the platform asks for no animations, with the theme
/// it copied, and answers it again for an identical theme. It keeps one of
/// each.
final class CalendarKitThemeCache {
  /// A cache that keeps nothing yet.
  CalendarKitThemeCache();

  ColorScheme? _scheme;
  CalendarThemeData? _calendar;
  CalendarKitThemeData? _derived;
  CalendarKitThemeData? _moving;
  CalendarKitThemeData? _still;

  /// The theme [CalendarKitTheme.of] gives at [context], the derived theme
  /// and the copy with every motion off answered again from this cache
  /// where their sources are as they were. Makes [context] depend on each
  /// source it reads, as [CalendarKitTheme.of] does.
  CalendarKitThemeData of(BuildContext context) {
    final data = CalendarKitTheme._resolve(context, this);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      final kept = _still;
      if (kept != null && identical(_moving, data)) {
        return kept;
      }
      final still = CalendarKitTheme._withoutMotion(data);
      _moving = data;
      _still = still;
      return still;
    }
    return data;
  }

  /// The theme [CalendarKitTheme._derive] gives [scheme] and [calendar]:
  /// the one kept where both are `==` to those it was derived from.
  CalendarKitThemeData _derivedFrom(
    ColorScheme? scheme,
    CalendarThemeData calendar,
  ) {
    final kept = _derived;
    if (kept != null && scheme == _scheme && calendar == _calendar) {
      return kept;
    }
    final derived = CalendarKitTheme._derive(scheme, calendar);
    _scheme = scheme;
    _calendar = calendar;
    _derived = derived;
    return derived;
  }
}

/// A [CalendarKitThemeData] carried in a [ThemeData]'s extensions, which
/// the kit's parts draw with where no [CalendarKitTheme] is above them.
///
/// [ThemeData.lerp] interpolates it as [CalendarKitThemeData.lerp] does,
/// so an animated theme change animates the kit's parts too.
@immutable
final class CalendarKitThemeExtension
    extends ThemeExtension<CalendarKitThemeExtension> {
  /// The extension of [data].
  const CalendarKitThemeExtension({required this.data});

  /// The extension of the theme [scheme] gives over [calendar], or over
  /// the calendar theme [CalendarThemeExtension.fromColorScheme] gives
  /// [scheme] where [calendar] is null: [CalendarKitThemeData.fromCalendarTheme]
  /// of it, with the field box's outline from `outlineVariant`, its text
  /// from `onSurface`, at 38% where it takes no input, and its label from
  /// `onSurfaceVariant`; the refused notice from `errorContainer`,
  /// `outlineVariant` and `onErrorContainer`; and the zone box's fill from
  /// `surfaceContainerHighest`.
  factory CalendarKitThemeExtension.fromColorScheme(
    ColorScheme scheme, {
    CalendarThemeData? calendar,
  }) {
    final base = CalendarKitThemeData.fromCalendarTheme(
      calendar ?? CalendarThemeExtension.fromColorScheme(scheme).data,
    );
    return CalendarKitThemeExtension(
      data: base.copyWith(
        fieldOutline: scheme.outlineVariant,
        fieldText: scheme.onSurface,
        fieldTextDisabled: scheme.onSurface.withValues(alpha: 0.38),
        fieldLabel: scheme.onSurfaceVariant,
        errorNotice: scheme.errorContainer,
        errorNoticeOutline: scheme.outlineVariant,
        onErrorNotice: scheme.onErrorContainer,
        zoneBoxFill: scheme.surfaceContainerHighest,
      ),
    );
  }

  /// The theme the kit's parts draw with.
  final CalendarKitThemeData data;

  /// This extension, or one of [data] where it is given.
  @override
  CalendarKitThemeExtension copyWith({CalendarKitThemeData? data}) {
    return CalendarKitThemeExtension(data: data ?? this.data);
  }

  /// This extension for a null [other], as [ThemeData.lerp] passes where
  /// the other theme carries none, and otherwise the extension of
  /// [CalendarKitThemeData.lerp] of the two themes at [t].
  @override
  CalendarKitThemeExtension lerp(
    covariant CalendarKitThemeExtension? other,
    double t,
  ) {
    if (other == null) {
      return this;
    }
    return CalendarKitThemeExtension(
      data: CalendarKitThemeData.lerp(data, other.data, t),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarKitThemeExtension && other.data == data;
  }

  @override
  int get hashCode {
    return data.hashCode;
  }
}

/// Gives [controller] [duration], a duration a kit theme's motion gave.
/// A running motion keeps the duration it started with, so it starts again
/// from where it is, toward the same end, under the new one: one of zero
/// duration ends at once, as where the platform comes to ask for no
/// animations ([CalendarKitTheme.of]).
void retimeCalendarKitMotion(
  AnimationController controller,
  Duration duration,
) {
  if (duration == controller.duration) {
    return;
  }
  controller.duration = duration;
  if (controller.isAnimating) {
    if (controller.status == AnimationStatus.forward) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }
}
