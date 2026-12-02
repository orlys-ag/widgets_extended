/// The kit's theme in the tree: the order `CalendarKitTheme.of` reads its
/// sources in, the platform's animation setting over every motion, a sheet
/// route's capture of the theme, and when a new theme notifies.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// A seeded scheme whose roles differ from the default scheme's.
final ColorScheme seeded = ColorScheme.fromSeed(
  seedColor: const Color(0xFF00897B),
);

/// A calendar theme of its own colours and motion.
final CalendarThemeData calendarTheme = CalendarThemeData(
  primary: const Color(0xFF112233),
  outline: const Color(0xFF223344),
  background: const Color(0xFF334455),
  motionDuration: const Duration(milliseconds: 480),
);

/// A kit theme no default gives.
final CalendarKitThemeData inheritedTheme = CalendarKitThemeData.builtIn
    .copyWith(
      primary: const Color(0xFF445566),
      quickMotion: const AnimationStyle(
        duration: Duration(milliseconds: 111),
        reverseDuration: Duration(milliseconds: 112),
        curve: Curves.easeIn,
        reverseCurve: Curves.easeOut,
      ),
      standardMotion: const AnimationStyle(
        duration: Duration(milliseconds: 222),
        reverseDuration: Duration(milliseconds: 223),
        curve: Curves.easeInOut,
        reverseCurve: Curves.bounceIn,
      ),
      surfaceMotion: const AnimationStyle(
        duration: Duration(milliseconds: 333),
        reverseDuration: Duration(milliseconds: 334),
      ),
      dialogMotion: const AnimationStyle(
        duration: Duration(milliseconds: 444),
        reverseDuration: Duration(milliseconds: 445),
      ),
    );

/// A kit theme of other values, for the Material theme's extension.
final CalendarKitThemeData extensionTheme = CalendarKitThemeData.builtIn
    .copyWith(primary: const Color(0xFF556677));

/// A Material theme of [scheme] and [extensions], with no ink splash.
ThemeData materialTheme({
  ColorScheme? scheme,
  List<ThemeExtension<dynamic>>? extensions,
}) {
  return ThemeData(
    colorScheme: scheme,
    extensions: extensions,
    splashFactory: NoSplash.splashFactory,
  );
}

void main() {
  late CalendarKitThemeData seen;
  late int builds;

  setUp(() {
    builds = 0;
  });

  final probe = Builder(
    builder: (context) {
      builds++;
      seen = CalendarKitTheme.of(context);
      return const SizedBox.shrink();
    },
  );

  testWidgets("TH1 of reads the nearest CalendarKitTheme, else the Material "
      "theme's extension, else the theme its scheme gives over the calendar "
      "theme there, else the theme that calendar theme gives", (tester) async {
    final extension = CalendarKitThemeExtension(data: extensionTheme);
    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(
          scheme: seeded,
          extensions: <ThemeExtension<dynamic>>[extension],
        ),
        home: CalendarTheme(
          data: calendarTheme,
          child: CalendarKitTheme(data: inheritedTheme, child: probe),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(seen, same(inheritedTheme));

    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(
          scheme: seeded,
          extensions: <ThemeExtension<dynamic>>[extension],
        ),
        home: CalendarTheme(data: calendarTheme, child: probe),
      ),
    );
    await tester.pumpAndSettle();
    expect(seen, same(extensionTheme));

    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(scheme: seeded),
        home: CalendarTheme(data: calendarTheme, child: probe),
      ),
    );
    await tester.pumpAndSettle();
    final derived = CalendarKitThemeExtension.fromColorScheme(
      seeded,
      calendar: calendarTheme,
    ).data;
    expect(seen, derived);
    expect(seen.primary, calendarTheme.primary);
    expect(seen.fieldOutline, seeded.outlineVariant);
    expect(seen.zoneBoxFill, seeded.surfaceContainerHighest);

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, child) {
          return CalendarTheme(data: calendarTheme, child: probe);
        },
      ),
    );
    expect(seen, CalendarKitThemeData.fromCalendarTheme(calendarTheme));
    expect(seen.zoneBoxFill, calendarTheme.background);
  });

  testWidgets("TH2 under disabled animations every motion is off whatever "
      "the theme gives, the standard motion keeping its curves", (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: CalendarKitTheme(data: inheritedTheme, child: probe),
      ),
    );
    expect(seen.quickMotion, AnimationStyle.noAnimation);
    expect(seen.surfaceMotion, AnimationStyle.noAnimation);
    expect(seen.dialogMotion, AnimationStyle.noAnimation);
    expect(seen.standardMotion.duration, Duration.zero);
    expect(seen.standardMotion.curve, same(Curves.easeInOut));
    expect(seen.standardMotion.reverseCurve, same(Curves.bounceIn));
    expect(seen.primary, inheritedTheme.primary);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: CalendarKitTheme(data: inheritedTheme, child: probe),
      ),
    );
    expect(seen, same(inheritedTheme));
  });

  testWidgets("TH3 a bottom sheet opened from under a CalendarKitTheme reads "
      "it", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(),
        home: Scaffold(
          body: CalendarKitTheme(
            data: inheritedTheme,
            child: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      builder: (context) {
                        return probe;
                      },
                    );
                  },
                  child: const Text("Open"),
                );
              },
            ),
          ),
        ),
      ),
    );
    builds = 0;
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(builds, greaterThan(0));
    expect(seen, same(inheritedTheme));
  });

  testWidgets("TH4 a CalendarKitTheme of an equal value notifies no "
      "dependent; equal extensions compare equal, and the extension lerps "
      "to itself for no other", (tester) async {
    Widget themed(CalendarKitThemeData data) {
      return CalendarKitTheme(data: data, child: probe);
    }

    await tester.pumpWidget(
      themed(CalendarKitThemeData.fromCalendarTheme(calendarTheme)),
    );
    expect(builds, 1);
    await tester.pumpWidget(
      themed(CalendarKitThemeData.fromCalendarTheme(calendarTheme)),
    );
    expect(builds, 1);
    await tester.pumpWidget(
      themed(
        CalendarKitThemeData.fromCalendarTheme(
          calendarTheme,
        ).copyWith(primary: const Color(0xFF000001)),
      ),
    );
    expect(builds, 2);

    final first = CalendarKitThemeExtension(
      data: CalendarKitThemeData.fromCalendarTheme(calendarTheme),
    );
    final second = CalendarKitThemeExtension(
      data: CalendarKitThemeData.fromCalendarTheme(calendarTheme),
    );
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(first, isNot(CalendarKitThemeExtension(data: extensionTheme)));
    expect(first.lerp(null, 0.5), same(first));
    expect(
      first.lerp(second.copyWith(data: extensionTheme), 1.0).data,
      extensionTheme,
    );
  });
}
