/// The calendar kit's theme value: the colours and motions every part of
/// the kit draws with, [CalendarKitThemeData].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../calendar/calendar.dart';

/// The colours and motions the calendar kit's parts draw with.
///
/// Twelve colour roles carry the names [CalendarThemeData] gives them, and
/// eight more serve what the calendar's theme has no role for: a form
/// field's box ([fieldOutline], [fieldText], [fieldTextDisabled] and
/// [fieldLabel]), a notice of something refused ([errorNotice],
/// [errorNoticeOutline] and [onErrorNotice]) and the box naming a zone
/// beside a schedule's heading ([zoneBoxFill]).
///
/// Four motion families run the parts' animations: [quickMotion] for a
/// small control, [standardMotion] for what moves, resizes or fades inside
/// a surface, [surfaceMotion] for a sheet's route and [dialogMotion] for a
/// dialog's route.
///
/// Every field is set. [fromCalendarTheme] derives a whole value from a
/// [CalendarThemeData], and [builtIn] is the one the built-in calendar
/// theme gives. The kit's `CalendarKitTheme` hands a value down the tree,
/// and its `CalendarKitTheme.of` resolves the one a part draws with.
@immutable
final class CalendarKitThemeData with Diagnosticable {
  /// A theme of the given colours and motions, each style stored as
  /// given.
  ///
  /// Throws an [ArgumentError] named after the first style, in the order
  /// [quickMotion], [standardMotion], [surfaceMotion], [dialogMotion],
  /// whose `duration` or `reverseDuration` is negative, or, for
  /// [standardMotion], whose `duration` or `curve` is null. A null field
  /// of the other three styles is valid, leaving the Material site that
  /// takes the style its own default, and so is a zero duration of any
  /// style, which turns that motion off.
  CalendarKitThemeData({
    required this.primary,
    required this.onPrimary,
    required this.primaryTint,
    required this.surface,
    required this.outline,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.error,
    required this.notice,
    required this.noticeOutline,
    required this.onNotice,
    required this.fieldOutline,
    required this.fieldText,
    required this.fieldTextDisabled,
    required this.fieldLabel,
    required this.errorNotice,
    required this.errorNoticeOutline,
    required this.onErrorNotice,
    required this.zoneBoxFill,
    required this.quickMotion,
    required this.standardMotion,
    required this.surfaceMotion,
    required this.dialogMotion,
  }) {
    _checkStyle(quickMotion, "quickMotion");
    _checkStyle(standardMotion, "standardMotion");
    if (standardMotion.duration == null) {
      throw ArgumentError.value(
        standardMotion,
        "standardMotion",
        "has no duration",
      );
    }
    if (standardMotion.curve == null) {
      throw ArgumentError.value(
        standardMotion,
        "standardMotion",
        "has no curve",
      );
    }
    _checkStyle(surfaceMotion, "surfaceMotion");
    _checkStyle(dialogMotion, "dialogMotion");
  }

  /// The theme [calendar] gives: its twelve shared roles; [fieldOutline]
  /// its outline, [fieldText] its text, [fieldTextDisabled] its text at
  /// its `disabledOpacity`, [fieldLabel] its secondary text;
  /// [errorNotice] its error at 12% over its surface, [errorNoticeOutline]
  /// the same at 32%, [onErrorNotice] its error; [zoneBoxFill] its
  /// background. [standardMotion] is [standardMotionOf] `calendar`;
  /// [quickMotion] runs half its motion's duration each way on its curve,
  /// with no reverse curve, which a Material site fills with its own; and
  /// [surfaceMotion] and [dialogMotion] are empty styles, each route's own
  /// defaults.
  factory CalendarKitThemeData.fromCalendarTheme(CalendarThemeData calendar) {
    final half = calendar.motionDuration ~/ 2;
    return CalendarKitThemeData(
      primary: calendar.primary,
      onPrimary: calendar.onPrimary,
      primaryTint: calendar.primaryTint,
      surface: calendar.surface,
      outline: calendar.outline,
      text: calendar.text,
      textSecondary: calendar.textSecondary,
      textMuted: calendar.textMuted,
      error: calendar.error,
      notice: calendar.notice,
      noticeOutline: calendar.noticeOutline,
      onNotice: calendar.onNotice,
      fieldOutline: calendar.outline,
      fieldText: calendar.text,
      fieldTextDisabled: calendar.text.withValues(
        alpha: calendar.disabledOpacity,
      ),
      fieldLabel: calendar.textSecondary,
      errorNotice: Color.alphaBlend(
        calendar.error.withValues(alpha: 0.12),
        calendar.surface,
      ),
      errorNoticeOutline: Color.alphaBlend(
        calendar.error.withValues(alpha: 0.32),
        calendar.surface,
      ),
      onErrorNotice: calendar.error,
      zoneBoxFill: calendar.background,
      quickMotion: AnimationStyle(
        duration: half,
        reverseDuration: half,
        curve: calendar.motionCurve,
      ),
      standardMotion: standardMotionOf(calendar),
      surfaceMotion: const AnimationStyle(),
      dialogMotion: const AnimationStyle(),
    );
  }

  /// The theme the built-in calendar theme gives,
  /// [fromCalendarTheme] of [CalendarThemeData.builtIn].
  static final CalendarKitThemeData builtIn =
      CalendarKitThemeData.fromCalendarTheme(CalendarThemeData.builtIn);

  /// The standard motion [calendar]'s motion gives: its `motionDuration`
  /// on its `motionCurve`, with no reverse curve, so
  /// [standardReverseCurve] is the flip of `motionCurve`.
  static AnimationStyle standardMotionOf(CalendarThemeData calendar) {
    return AnimationStyle(
      duration: calendar.motionDuration,
      curve: calendar.motionCurve,
    );
  }

  /// The accent: a selected chip, a chosen segment, a schedule's length.
  final Color primary;

  /// Text and icons on [primary].
  final Color onPrimary;

  /// A light fill of the accent.
  final Color primaryTint;

  /// The fill of a sheet, a panel and a card.
  final Color surface;

  /// A hairline: a list's border, a band's rule.
  final Color outline;

  /// The main text.
  final Color text;

  /// Secondary text, such as a part's title.
  final Color textSecondary;

  /// Muted text, such as a note or an offset.
  final Color textMuted;

  /// An error's text and icon.
  final Color error;

  /// The fill of a notice, with [noticeOutline] for its rule and
  /// [onNotice] for its text and icon.
  final Color notice;

  /// The rule of a notice.
  final Color noticeOutline;

  /// The text and icon of a notice.
  final Color onNotice;

  /// The border of a form field's box.
  final Color fieldOutline;

  /// The icon and value of a form field.
  final Color fieldText;

  /// The icon and value of a form field that takes no input.
  final Color fieldTextDisabled;

  /// The label above a form field's box.
  final Color fieldLabel;

  /// The fill of a notice of something refused, with [errorNoticeOutline]
  /// for its rule and [onErrorNotice] for its text and icon.
  final Color errorNotice;

  /// The rule of a notice of something refused.
  final Color errorNoticeOutline;

  /// The text and icon of a notice of something refused.
  final Color onErrorNotice;

  /// The fill of the box naming a zone beside a schedule's heading.
  final Color zoneBoxFill;

  /// A small control's motion: a menu's and a chip's remove button's,
  /// passed whole to the Material parameter that takes it.
  final AnimationStyle quickMotion;

  /// The motion of what moves, resizes or fades inside a surface: a part
  /// runs it over its `duration` both ways, forward on its `curve` and,
  /// where it reverses on a curve, on [standardReverseCurve]. Its
  /// `duration` and `curve` are never null. No part reads its
  /// `reverseDuration`, since a scroll's `animateTo`, a
  /// [TweenAnimationBuilder] and a tree's uniform row motion each take one
  /// duration. A zero `duration` turns the motion off in every part.
  final AnimationStyle standardMotion;

  /// A sheet route's motion, passed whole to the route.
  final AnimationStyle surfaceMotion;

  /// A dialog route's motion, passed whole to the route.
  final AnimationStyle dialogMotion;

  /// The curve a standard motion reverses on: [standardMotion]'s
  /// `reverseCurve`, or the flip ([FlippedCurve]) of its `curve` where it
  /// has none.
  Curve get standardReverseCurve {
    return standardMotion.reverseCurve ?? FlippedCurve(standardMotion.curve!);
  }

  /// A copy with each given field replaced.
  CalendarKitThemeData copyWith({
    Color? primary,
    Color? onPrimary,
    Color? primaryTint,
    Color? surface,
    Color? outline,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? error,
    Color? notice,
    Color? noticeOutline,
    Color? onNotice,
    Color? fieldOutline,
    Color? fieldText,
    Color? fieldTextDisabled,
    Color? fieldLabel,
    Color? errorNotice,
    Color? errorNoticeOutline,
    Color? onErrorNotice,
    Color? zoneBoxFill,
    AnimationStyle? quickMotion,
    AnimationStyle? standardMotion,
    AnimationStyle? surfaceMotion,
    AnimationStyle? dialogMotion,
  }) {
    return CalendarKitThemeData(
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryTint: primaryTint ?? this.primaryTint,
      surface: surface ?? this.surface,
      outline: outline ?? this.outline,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      error: error ?? this.error,
      notice: notice ?? this.notice,
      noticeOutline: noticeOutline ?? this.noticeOutline,
      onNotice: onNotice ?? this.onNotice,
      fieldOutline: fieldOutline ?? this.fieldOutline,
      fieldText: fieldText ?? this.fieldText,
      fieldTextDisabled: fieldTextDisabled ?? this.fieldTextDisabled,
      fieldLabel: fieldLabel ?? this.fieldLabel,
      errorNotice: errorNotice ?? this.errorNotice,
      errorNoticeOutline: errorNoticeOutline ?? this.errorNoticeOutline,
      onErrorNotice: onErrorNotice ?? this.onErrorNotice,
      zoneBoxFill: zoneBoxFill ?? this.zoneBoxFill,
      quickMotion: quickMotion ?? this.quickMotion,
      standardMotion: standardMotion ?? this.standardMotion,
      surfaceMotion: surfaceMotion ?? this.surfaceMotion,
      dialogMotion: dialogMotion ?? this.dialogMotion,
    );
  }

  /// The theme [t] of the way from [a] to [b]: each colour by
  /// [Color.lerp] and each style by [AnimationStyle.lerp], whose durations
  /// extrapolate linearly, reading a null one as zero.
  ///
  /// A [t] outside 0 to 1, as an overshooting curve gives, may take a
  /// duration or reverse duration below zero, so each is raised to
  /// [Duration.zero]; the standard motion's duration and curve, non-null at
  /// both ends, lerp to non-null values, so for a finite [t] it throws none
  /// of the constructor's errors.
  static CalendarKitThemeData lerp(
    CalendarKitThemeData a,
    CalendarKitThemeData b,
    double t,
  ) {
    return CalendarKitThemeData(
      primary: Color.lerp(a.primary, b.primary, t)!,
      onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
      primaryTint: Color.lerp(a.primaryTint, b.primaryTint, t)!,
      surface: Color.lerp(a.surface, b.surface, t)!,
      outline: Color.lerp(a.outline, b.outline, t)!,
      text: Color.lerp(a.text, b.text, t)!,
      textSecondary: Color.lerp(a.textSecondary, b.textSecondary, t)!,
      textMuted: Color.lerp(a.textMuted, b.textMuted, t)!,
      error: Color.lerp(a.error, b.error, t)!,
      notice: Color.lerp(a.notice, b.notice, t)!,
      noticeOutline: Color.lerp(a.noticeOutline, b.noticeOutline, t)!,
      onNotice: Color.lerp(a.onNotice, b.onNotice, t)!,
      fieldOutline: Color.lerp(a.fieldOutline, b.fieldOutline, t)!,
      fieldText: Color.lerp(a.fieldText, b.fieldText, t)!,
      fieldTextDisabled: Color.lerp(
        a.fieldTextDisabled,
        b.fieldTextDisabled,
        t,
      )!,
      fieldLabel: Color.lerp(a.fieldLabel, b.fieldLabel, t)!,
      errorNotice: Color.lerp(a.errorNotice, b.errorNotice, t)!,
      errorNoticeOutline: Color.lerp(
        a.errorNoticeOutline,
        b.errorNoticeOutline,
        t,
      )!,
      onErrorNotice: Color.lerp(a.onErrorNotice, b.onErrorNotice, t)!,
      zoneBoxFill: Color.lerp(a.zoneBoxFill, b.zoneBoxFill, t)!,
      quickMotion: _lerpStyle(a.quickMotion, b.quickMotion, t),
      standardMotion: _lerpStyle(a.standardMotion, b.standardMotion, t),
      surfaceMotion: _lerpStyle(a.surfaceMotion, b.surfaceMotion, t),
      dialogMotion: _lerpStyle(a.dialogMotion, b.dialogMotion, t),
    );
  }

  /// [AnimationStyle.lerp] of [a] and [b] at [t], a negative duration or
  /// reverse duration raised to [Duration.zero].
  static AnimationStyle _lerpStyle(
    AnimationStyle a,
    AnimationStyle b,
    double t,
  ) {
    final style = AnimationStyle.lerp(a, b, t)!;
    final duration = style.duration;
    final reverseDuration = style.reverseDuration;
    if (!(duration?.isNegative ?? false) &&
        !(reverseDuration?.isNegative ?? false)) {
      return style;
    }
    return AnimationStyle(
      curve: style.curve,
      duration: duration != null && duration.isNegative
          ? Duration.zero
          : duration,
      reverseCurve: style.reverseCurve,
      reverseDuration: reverseDuration != null && reverseDuration.isNegative
          ? Duration.zero
          : reverseDuration,
    );
  }

  /// Throws an [ArgumentError] named [name] where [style]'s duration or
  /// reverse duration is negative.
  static void _checkStyle(AnimationStyle style, String name) {
    if ((style.duration?.isNegative ?? false) ||
        (style.reverseDuration?.isNegative ?? false)) {
      throw ArgumentError.value(style, name, "has a negative duration");
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is CalendarKitThemeData &&
        other.primary == primary &&
        other.onPrimary == onPrimary &&
        other.primaryTint == primaryTint &&
        other.surface == surface &&
        other.outline == outline &&
        other.text == text &&
        other.textSecondary == textSecondary &&
        other.textMuted == textMuted &&
        other.error == error &&
        other.notice == notice &&
        other.noticeOutline == noticeOutline &&
        other.onNotice == onNotice &&
        other.fieldOutline == fieldOutline &&
        other.fieldText == fieldText &&
        other.fieldTextDisabled == fieldTextDisabled &&
        other.fieldLabel == fieldLabel &&
        other.errorNotice == errorNotice &&
        other.errorNoticeOutline == errorNoticeOutline &&
        other.onErrorNotice == onErrorNotice &&
        other.zoneBoxFill == zoneBoxFill &&
        other.quickMotion == quickMotion &&
        other.standardMotion == standardMotion &&
        other.surfaceMotion == surfaceMotion &&
        other.dialogMotion == dialogMotion;
  }

  @override
  int get hashCode {
    return Object.hashAll(<Object>[
      primary,
      onPrimary,
      primaryTint,
      surface,
      outline,
      text,
      textSecondary,
      textMuted,
      error,
      notice,
      noticeOutline,
      onNotice,
      fieldOutline,
      fieldText,
      fieldTextDisabled,
      fieldLabel,
      errorNotice,
      errorNoticeOutline,
      onErrorNotice,
      zoneBoxFill,
      quickMotion,
      standardMotion,
      surfaceMotion,
      dialogMotion,
    ]);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ColorProperty("primary", primary))
      ..add(ColorProperty("onPrimary", onPrimary))
      ..add(ColorProperty("primaryTint", primaryTint))
      ..add(ColorProperty("surface", surface))
      ..add(ColorProperty("outline", outline))
      ..add(ColorProperty("text", text))
      ..add(ColorProperty("textSecondary", textSecondary))
      ..add(ColorProperty("textMuted", textMuted))
      ..add(ColorProperty("error", error))
      ..add(ColorProperty("notice", notice))
      ..add(ColorProperty("noticeOutline", noticeOutline))
      ..add(ColorProperty("onNotice", onNotice))
      ..add(ColorProperty("fieldOutline", fieldOutline))
      ..add(ColorProperty("fieldText", fieldText))
      ..add(ColorProperty("fieldTextDisabled", fieldTextDisabled))
      ..add(ColorProperty("fieldLabel", fieldLabel))
      ..add(ColorProperty("errorNotice", errorNotice))
      ..add(ColorProperty("errorNoticeOutline", errorNoticeOutline))
      ..add(ColorProperty("onErrorNotice", onErrorNotice))
      ..add(ColorProperty("zoneBoxFill", zoneBoxFill))
      ..add(DiagnosticsProperty<AnimationStyle>("quickMotion", quickMotion))
      ..add(
        DiagnosticsProperty<AnimationStyle>("standardMotion", standardMotion),
      )
      ..add(DiagnosticsProperty<AnimationStyle>("surfaceMotion", surfaceMotion))
      ..add(DiagnosticsProperty<AnimationStyle>("dialogMotion", dialogMotion));
  }
}
