/// The choice of which occurrences of a series a change reaches: its
/// title, its buttons in scope order and what each completes with, its
/// refusal of no scope, its route's motion, and its words in a host's
/// strings.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_edit_scope_choice.dart'
    show editScopeKey;
import 'package:widgets_extended/widgets_extended.dart';

/// The English kit strings with the choice's title and labels of their
/// own.
final class _Renamed extends DefaultCalendarKitLocalizations {
  const _Renamed();

  @override
  String get editScopeTitle {
    return "Which ones?";
  }

  @override
  String get thisOccurrenceLabel {
    return "Just this";
  }

  @override
  String get allOccurrencesLabel {
    return "Every one";
  }
}

class _RenamedDelegate extends LocalizationsDelegate<CalendarKitLocalizations> {
  const _RenamedDelegate();

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(const _Renamed());
  }

  @override
  bool shouldReload(_RenamedDelegate old) {
    return false;
  }
}

const Set<CalendarEditScope> everyScope = <CalendarEditScope>{
  CalendarEditScope.thisOccurrence,
  CalendarEditScope.thisAndFollowing,
  CalendarEditScope.all,
};

/// What the last choice opened completes with.
late Future<CalendarEditScope?> chosen;

/// Pumps an app whose button "open" opens the choice of [scopes], for a
/// delete where [deletes], on [theme], and taps it, then settles, or pumps
/// a frame where not [settle]. Under [stillMotion], the app's media query
/// asks for no animations; [delegates] go to the app.
Future<void> openChoice(
  WidgetTester tester, {
  Set<CalendarEditScope> scopes = everyScope,
  bool deletes = false,
  CalendarKitThemeData? theme,
  bool stillMotion = false,
  bool settle = true,
  List<LocalizationsDelegate<Object?>> delegates =
      const <LocalizationsDelegate<Object?>>[],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: delegates,
      builder: (context, child) {
        if (!stillMotion) {
          return child!;
        }
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        );
      },
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                chosen = showCalendarEditScopeChoice(
                  context,
                  scopes: scopes,
                  deletes: deletes,
                  theme: theme,
                );
              },
              child: const Text("open"),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text("open"));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// The texts of the dialog's buttons, from its top.
List<String> buttonTexts(WidgetTester tester) {
  final buttons = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextButton),
  );
  final texts =
      <({double top, String text})>[
        for (final element in buttons.evaluate())
          (
            top: tester
                .getTopLeft(
                  find.byElementPredicate((candidate) {
                    return candidate == element;
                  }),
                )
                .dy,
            text:
                tester
                    .widget<Text>(
                      find.descendant(
                        of: find.byElementPredicate((candidate) {
                          return candidate == element;
                        }),
                        matching: find.byType(Text),
                      ),
                    )
                    .data ??
                "",
          ),
      ]..sort((a, b) {
        return a.top.compareTo(b.top);
      });
  return <String>[for (final text in texts) text.text];
}

/// The dialog's route.
ModalRoute<Object?> dialogRoute(WidgetTester tester) {
  return ModalRoute.of(tester.element(find.byType(AlertDialog)))!;
}

void main() {
  testWidgets("EC1 the choice shows its title, then a button per scope in "
      "scope order, then Cancel, each completing with its scope and Cancel "
      "with null", (tester) async {
    await openChoice(tester);
    expect(find.text("Change repeating item"), findsOneWidget);
    expect(buttonTexts(tester), <String>[
      "This item",
      "This and following items",
      "All items",
      "Cancel",
    ]);
    final title = tester.getTopLeft(find.text("Change repeating item")).dy;
    expect(tester.getTopLeft(find.text("This item")).dy, greaterThan(title));
    final dialogWidth = tester.getSize(find.byType(AlertDialog)).width;
    for (final scope in everyScope) {
      expect(
        tester.getSize(find.byKey(editScopeKey(scope))).width,
        greaterThan(dialogWidth / 2),
      );
    }
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    for (final scope in everyScope) {
      await openChoice(tester);
      await tester.tap(find.byKey(editScopeKey(scope)));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(await chosen, scope);
    }

    await openChoice(tester);
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();
    expect(await chosen, isNull);

    await openChoice(tester, deletes: true);
    expect(find.text("Delete repeating item"), findsOneWidget);
    expect(find.text("Change repeating item"), findsNothing);
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    await openChoice(
      tester,
      scopes: <CalendarEditScope>{CalendarEditScope.thisOccurrence},
    );
    expect(buttonTexts(tester), <String>["This item", "Cancel"]);
  });

  testWidgets("EC2 the choice refuses no scope, and its route runs the "
      "given theme's dialog motion, at once where the platform asks for no "
      "animations", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final context = tester.element(find.byType(SizedBox));
    expect(
      () {
        return showCalendarEditScopeChoice(
          context,
          scopes: const <CalendarEditScope>{},
        );
      },
      throwsA(
        isA<ArgumentError>().having((error) => error.name, "name", "scopes"),
      ),
    );

    final theme = CalendarKitThemeData.builtIn.copyWith(
      dialogMotion: const AnimationStyle(
        duration: Duration(milliseconds: 900),
        curve: Curves.linear,
      ),
    );
    await openChoice(tester, theme: theme, settle: false);
    expect(
      dialogRoute(tester).transitionDuration,
      const Duration(milliseconds: 900),
    );
    await tester.pump(const Duration(milliseconds: 450));
    final half = dialogRoute(tester).animation!.value;
    expect(half, greaterThan(0.0));
    expect(half, lessThan(1.0));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    await openChoice(tester, theme: theme, stillMotion: true, settle: false);
    await tester.pump();
    expect(dialogRoute(tester).transitionDuration, Duration.zero);
    expect(dialogRoute(tester).animation!.value, 1.0);
  });

  testWidgets("EC3 a host's kit strings word the choice's title and "
      "buttons", (tester) async {
    await openChoice(
      tester,
      delegates: const <LocalizationsDelegate<Object?>>[
        _RenamedDelegate(),
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
    );
    expect(find.text("Which ones?"), findsOneWidget);
    expect(buttonTexts(tester), <String>[
      "Just this",
      "This and following items",
      "Every one",
      "Cancel",
    ]);
  });
}
