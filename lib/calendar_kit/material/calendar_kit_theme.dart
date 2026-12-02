/// The calendar kit's theme in the tree: the inherited [CalendarKitTheme],
/// whose [CalendarKitTheme.of] resolves the theme a kit part draws with,
/// and the Material [ThemeExtension] that carries one app-wide,
/// [CalendarKitThemeExtension].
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
    final data = _resolve(context);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return data.copyWith(
        quickMotion: AnimationStyle.noAnimation,
        standardMotion: data.standardMotion.copyWith(duration: Duration.zero),
        surfaceMotion: AnimationStyle.noAnimation,
        dialogMotion: AnimationStyle.noAnimation,
      );
    }
    return data;
  }

  /// The theme [of] gives before it applies the platform's animation
  /// setting.
  static CalendarKitThemeData _resolve(BuildContext context) {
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
      return CalendarKitThemeExtension.fromColorScheme(
        theme.colorScheme,
        calendar: CalendarThemeExtension.themeOf(context),
      ).data;
    }
    return CalendarKitThemeData.fromCalendarTheme(
      CalendarThemeExtension.themeOf(context),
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
