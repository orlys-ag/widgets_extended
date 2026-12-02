/// The kit's theme in the tree: the order `CalendarKitTheme.of` reads its
/// sources in, the platform's animation setting over every motion, a sheet
/// route's capture of the theme, when a new theme notifies, the cache that
/// keeps what `of` derives, and the calendar theme `of` derives from, as
/// the calendar's own resolver reads it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_kit_theme.dart'
    show CalendarKitThemeCache;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart' show testKitTheme;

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

  testWidgets("TH5 two reads of one cache from two widgets under the same "
      "sources give one theme, the one of gives there", (tester) async {
    final cache = CalendarKitThemeCache();
    final read = <CalendarKitThemeData>[];
    final expected = <CalendarKitThemeData>[];
    Widget twoReaders() {
      return Column(
        children: <Widget>[
          for (var i = 0; i < 2; i++)
            Builder(
              builder: (context) {
                read.add(cache.of(context));
                if (i == 0) {
                  expected.add(CalendarKitTheme.of(context));
                }
                return const SizedBox.shrink();
              },
            ),
        ],
      );
    }

    final setups = <String, Widget>{
      "a Theme with no extension": MaterialApp(
        theme: materialTheme(scheme: seeded),
        home: twoReaders(),
      ),
      "no Theme": WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, child) {
          return twoReaders();
        },
      ),
      "no animations": MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: CalendarKitTheme(
          data: testKitTheme,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: twoReaders(),
          ),
        ),
      ),
    };
    for (final MapEntry(key: setup, value: app) in setups.entries) {
      read.clear();
      expected.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app);
      // Setup sanity: both widgets read, as of read once.
      expect(read, hasLength(2), reason: setup);
      expect(identical(read[0], read[1]), isTrue, reason: setup);
      expect(read[0], expected.single, reason: setup);
    }

    read.clear();
    await tester.pumpWidget(
      CalendarKitTheme(
        data: testKitTheme,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: twoReaders(),
        ),
      ),
    );
    expect(read, hasLength(2));
    expect(read[0], same(testKitTheme));
    expect(read[1], same(testKitTheme));
  });

  testWidgets("TH6 with no kit theme above, of derives from the calendar "
      "theme the calendar's resolver gives there: a CalendarTheme's, the "
      "scheme's under a Theme with none, and the built-in one under "
      "neither", (tester) async {
    late CalendarThemeData resolved;
    final resolving = Builder(
      builder: (context) {
        seen = CalendarKitTheme.of(context);
        resolved = CalendarThemeExtension.themeOf(context);
        return const SizedBox.shrink();
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(scheme: seeded),
        home: CalendarTheme(data: calendarTheme, child: resolving),
      ),
    );
    expect(resolved, same(calendarTheme));
    expect(
      seen,
      CalendarKitThemeExtension.fromColorScheme(
        seeded,
        calendar: resolved,
      ).data,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: materialTheme(scheme: seeded),
        home: resolving,
      ),
    );
    expect(
      seen,
      CalendarKitThemeExtension.fromColorScheme(
        seeded,
        calendar: resolved,
      ).data,
    );
    expect(
      seen,
      CalendarKitThemeExtension.fromColorScheme(
        seeded,
        calendar: CalendarThemeExtension.fromColorScheme(seeded).data,
      ).data,
    );

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, child) {
          return resolving;
        },
      ),
    );
    expect(seen, CalendarKitThemeData.fromCalendarTheme(resolved));
    expect(
      seen,
      CalendarKitThemeData.fromCalendarTheme(CalendarThemeData.builtIn),
    );
  });
}
