/// The kit's theme value: the theme a calendar theme gives, the
/// constructor's checks of the motions, the standard reverse curve,
/// copyWith, lerp and equality.
library;

import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// A calendar theme whose colour roles are all distinct, of a motion that
/// is not the built-in one.
final CalendarThemeData distinctCalendar = CalendarThemeData(
  primary: const Color(0xFF010101),
  onPrimary: const Color(0xFF020202),
  primaryTint: const Color(0xFF030303),
  background: const Color(0xFF040404),
  surface: const Color(0xFF050505),
  outline: const Color(0xFF060606),
  text: const Color(0xFF070707),
  textSecondary: const Color(0xFF080808),
  textMuted: const Color(0xFF090909),
  error: const Color(0xFF0A0A0A),
  notice: const Color(0xFF0B0B0B),
  noticeOutline: const Color(0xFF0C0C0C),
  onNotice: const Color(0xFF0D0D0D),
  todayRing: const Color(0xFF0E0E0E),
  disabledOpacity: 0.25,
  motionDuration: const Duration(milliseconds: 480),
  motionCurve: Curves.easeInOutCubic,
);

/// The built-in kit theme with its motions replaced.
CalendarKitThemeData withMotions({
  AnimationStyle? quick,
  AnimationStyle? standard,
  AnimationStyle? surface,
  AnimationStyle? dialog,
}) {
  return CalendarKitThemeData.builtIn.copyWith(
    quickMotion: quick,
    standardMotion: standard,
    surfaceMotion: surface,
    dialogMotion: dialog,
  );
}

void main() {
  test("TD1 fromCalendarTheme takes the twelve shared roles from the "
      "calendar theme, derives the eight kit roles from it and its motions "
      "from its motion", () {
    final calendar = distinctCalendar;
    final theme = CalendarKitThemeData.fromCalendarTheme(calendar);
    final roles = <String, (Color, Color)>{
      "primary": (theme.primary, calendar.primary),
      "onPrimary": (theme.onPrimary, calendar.onPrimary),
      "primaryTint": (theme.primaryTint, calendar.primaryTint),
      "surface": (theme.surface, calendar.surface),
      "outline": (theme.outline, calendar.outline),
      "text": (theme.text, calendar.text),
      "textSecondary": (theme.textSecondary, calendar.textSecondary),
      "textMuted": (theme.textMuted, calendar.textMuted),
      "error": (theme.error, calendar.error),
      "notice": (theme.notice, calendar.notice),
      "noticeOutline": (theme.noticeOutline, calendar.noticeOutline),
      "onNotice": (theme.onNotice, calendar.onNotice),
      "fieldOutline": (theme.fieldOutline, calendar.outline),
      "fieldText": (theme.fieldText, calendar.text),
      "fieldTextDisabled": (
        theme.fieldTextDisabled,
        calendar.text.withValues(alpha: 0.25),
      ),
      "fieldLabel": (theme.fieldLabel, calendar.textSecondary),
      "errorNotice": (
        theme.errorNotice,
        Color.alphaBlend(
          calendar.error.withValues(alpha: 0.12),
          calendar.surface,
        ),
      ),
      "errorNoticeOutline": (
        theme.errorNoticeOutline,
        Color.alphaBlend(
          calendar.error.withValues(alpha: 0.32),
          calendar.surface,
        ),
      ),
      "onErrorNotice": (theme.onErrorNotice, calendar.error),
      "zoneBoxFill": (theme.zoneBoxFill, calendar.background),
    };
    for (final MapEntry(key: name, value: (actual, expected))
        in roles.entries) {
      expect(actual, expected, reason: name);
    }
    expect(
      theme.standardMotion,
      const AnimationStyle(
        duration: Duration(milliseconds: 480),
        curve: Curves.easeInOutCubic,
      ),
    );
    expect(
      theme.standardMotion,
      CalendarKitThemeData.standardMotionOf(calendar),
    );
    expect(
      theme.quickMotion,
      const AnimationStyle(
        duration: Duration(milliseconds: 240),
        reverseDuration: Duration(milliseconds: 240),
        curve: Curves.easeInOutCubic,
      ),
    );
    expect(theme.surfaceMotion, const AnimationStyle());
    expect(theme.dialogMotion, const AnimationStyle());
    expect(
      theme.standardReverseCurve,
      isA<FlippedCurve>().having(
        (curve) {
          return curve.curve;
        },
        "curve",
        same(Curves.easeInOutCubic),
      ),
    );
  });

  group("TD2 the constructor", () {
    const negative = Duration(milliseconds: -1);
    const valid = AnimationStyle(
      duration: Duration(milliseconds: 200),
      curve: Curves.easeIn,
    );

    test("throws an ArgumentError named after the style for a negative "
        "duration or reverse duration of each style", () {
      final builds = <String, CalendarKitThemeData Function(AnimationStyle)>{
        "quickMotion": (style) {
          return withMotions(quick: style);
        },
        "standardMotion": (style) {
          return withMotions(standard: style);
        },
        "surfaceMotion": (style) {
          return withMotions(surface: style);
        },
        "dialogMotion": (style) {
          return withMotions(dialog: style);
        },
      };
      String? nameOf(ArgumentError error) {
        return error.name;
      }

      for (final MapEntry(key: name, value: build) in builds.entries) {
        expect(
          () {
            build(valid.copyWith(duration: negative));
          },
          throwsA(isA<ArgumentError>().having(nameOf, "name", name)),
          reason: "$name duration",
        );
        expect(
          () {
            build(valid.copyWith(reverseDuration: negative));
          },
          throwsA(isA<ArgumentError>().having(nameOf, "name", name)),
          reason: "$name reverseDuration",
        );
      }
    });

    test("throws an ArgumentError named standardMotion for a standard "
        "motion with no duration or no curve", () {
      String? nameOf(ArgumentError error) {
        return error.name;
      }

      expect(
        () {
          withMotions(standard: const AnimationStyle(curve: Curves.easeIn));
        },
        throwsA(isA<ArgumentError>().having(nameOf, "name", "standardMotion")),
      );
      expect(
        () {
          withMotions(
            standard: const AnimationStyle(duration: Duration(seconds: 1)),
          );
        },
        throwsA(isA<ArgumentError>().having(nameOf, "name", "standardMotion")),
      );
    });

    test("takes null and zero fields of the quick, surface and dialog "
        "motions and a zero standard duration, and stores each style as "
        "given", () {
      const empty = AnimationStyle();
      const zero = AnimationStyle.noAnimation;
      const zeroStandard = AnimationStyle(
        duration: Duration.zero,
        curve: Curves.easeIn,
      );
      final nulls = withMotions(
        quick: empty,
        standard: zeroStandard,
        surface: empty,
        dialog: empty,
      );
      expect(nulls.quickMotion, same(empty));
      expect(nulls.standardMotion, same(zeroStandard));
      expect(nulls.surfaceMotion, same(empty));
      expect(nulls.dialogMotion, same(empty));
      final zeros = withMotions(quick: zero, surface: zero, dialog: zero);
      expect(zeros.quickMotion, same(zero));
      expect(zeros.surfaceMotion, same(zero));
      expect(zeros.dialogMotion, same(zero));
    });

    test("standardReverseCurve is the given reverse curve, and otherwise "
        "the flip of the forward curve", () {
      expect(
        withMotions(
          standard: valid.copyWith(reverseCurve: Curves.bounceOut),
        ).standardReverseCurve,
        same(Curves.bounceOut),
      );
      expect(
        withMotions(standard: valid).standardReverseCurve,
        isA<FlippedCurve>().having(
          (curve) {
            return curve.curve;
          },
          "curve",
          same(Curves.easeIn),
        ),
      );
    });
  });

  group("TD3 copyWith, lerp and equality", () {
    test("copyWith replaces each given field and keeps the rest", () {
      final theme = CalendarKitThemeData.builtIn;
      const colour = Color(0xFF123456);
      const style = AnimationStyle(
        duration: Duration(milliseconds: 90),
        curve: Curves.linear,
      );
      final copy = theme.copyWith(zoneBoxFill: colour, standardMotion: style);
      expect(copy.zoneBoxFill, colour);
      expect(copy.standardMotion, same(style));
      expect(
        copy,
        theme.copyWith(
          zoneBoxFill: copy.zoneBoxFill,
          standardMotion: copy.standardMotion,
        ),
      );
      expect(copy, isNot(theme));
      expect(theme.copyWith(), theme);
    });

    test("lerp gives each end at 0 and 1 and each colour and duration "
        "between them at 0.5", () {
      final a = CalendarKitThemeData.builtIn;
      final b = a.copyWith(
        primary: const Color(0xFF000000),
        standardMotion: a.standardMotion.copyWith(
          duration: a.standardMotion.duration! * 3,
        ),
      );
      expect(CalendarKitThemeData.lerp(a, b, 0.0), a);
      expect(CalendarKitThemeData.lerp(a, b, 1.0), b);
      final half = CalendarKitThemeData.lerp(a, b, 0.5);
      expect(half.primary, Color.lerp(a.primary, b.primary, 0.5));
      expect(half.standardMotion.duration, a.standardMotion.duration! * 2);
      expect(half.standardMotion.curve, same(a.standardMotion.curve));
      expect(half.outline, a.outline);
    });

    test("lerp outside 0 to 1 raises a duration it takes below zero to "
        "zero and throws nothing", () {
      const curve = Curves.easeOut;
      final from = withMotions(
        quick: const AnimationStyle(curve: curve),
        standard: const AnimationStyle(
          duration: Duration(milliseconds: 300),
          reverseDuration: Duration(milliseconds: 300),
          curve: curve,
        ),
      );
      final to = withMotions(
        quick: const AnimationStyle(
          duration: Duration(milliseconds: 300),
          reverseDuration: Duration(milliseconds: 300),
          curve: curve,
        ),
        standard: const AnimationStyle(
          duration: Duration.zero,
          reverseDuration: Duration.zero,
          curve: curve,
        ),
      );
      final before = CalendarKitThemeData.lerp(from, to, -0.5);
      expect(before.quickMotion.duration, Duration.zero);
      expect(before.quickMotion.reverseDuration, Duration.zero);
      expect(before.quickMotion.reverseCurve, isNull);
      expect(before.standardMotion.duration, isNotNull);
      expect(before.standardMotion.curve, isNotNull);
      final after = CalendarKitThemeData.lerp(from, to, 1.5);
      expect(after.standardMotion.duration, Duration.zero);
      expect(after.standardMotion.reverseDuration, Duration.zero);
      expect(after.standardMotion.curve, isNotNull);
      expect(after.standardMotion.reverseCurve, isNull);
    });

    test("equal fields give equal values and hash codes, so two themes "
        "one calendar theme gives are equal", () {
      final theme = CalendarKitThemeData.builtIn;
      final copy = theme.copyWith(primary: const Color(0xFF000001));
      expect(copy, theme.copyWith(primary: const Color(0xFF000001)));
      expect(
        copy.hashCode,
        theme.copyWith(primary: const Color(0xFF000001)).hashCode,
      );
      expect(copy == theme, isFalse);
      final first = CalendarKitThemeData.fromCalendarTheme(distinctCalendar);
      final second = CalendarKitThemeData.fromCalendarTheme(distinctCalendar);
      expect(first, isNot(same(second)));
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      final again = CalendarKitThemeData.fromCalendarTheme(
        CalendarThemeData.builtIn,
      );
      expect(CalendarKitThemeData.builtIn, again);
      expect(CalendarKitThemeData.builtIn.hashCode, again.hashCode);
    });
  });
}
