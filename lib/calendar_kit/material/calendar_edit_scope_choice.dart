/// The choice of which occurrences of a series a change or a delete
/// reaches, [showCalendarEditScopeChoice].
library;

import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// The key of the choice's button of [scope].
ValueKey<String> editScopeKey(CalendarEditScope scope) {
  return ValueKey<String>("edit-scope-${scope.name}");
}

/// Asks which occurrences of a series a change reaches, or with [deletes]
/// a delete, in an [AlertDialog] titled
/// [CalendarKitLocalizations.editScopeTitle], or
/// [CalendarKitLocalizations.deleteScopeTitle] for a delete: a full-width
/// [TextButton] for each of [scopes] in [CalendarEditScope]'s order, worded
/// [CalendarKitLocalizations.thisOccurrenceLabel],
/// [CalendarKitLocalizations.thisAndFollowingLabel] and
/// [CalendarKitLocalizations.allOccurrencesLabel], and Cancel among its
/// actions. Completes with the scope tapped, or null on Cancel or a
/// dismissal.
///
/// The dialog's route comes in and leaves on the
/// [CalendarKitThemeData.dialogMotion] of [theme] after the platform's
/// animation setting, or where [theme] is null of [CalendarKitTheme.of] at
/// [context], read as the dialog opens; its words are read in the dialog's
/// build.
///
/// Throws an [ArgumentError], in every build, naming `scopes` for an empty
/// [scopes].
Future<CalendarEditScope?> showCalendarEditScopeChoice(
  BuildContext context, {
  required Set<CalendarEditScope> scopes,
  bool deletes = false,
  CalendarKitThemeData? theme,
}) {
  _checkScopes(scopes);
  final resolved = theme == null
      ? CalendarKitTheme.of(context)
      : calendarKitThemeOnPlatform(context, theme);
  return showCalendarKitEditScopeChoice(
    context,
    motion: resolved.dialogMotion,
    scopes: scopes,
    deletes: deletes,
  );
}

/// [showCalendarEditScopeChoice]'s dialog over [context], coming in and
/// leaving on [motion], which its caller resolved; its words are read in
/// the dialog's build.
///
/// Throws an [ArgumentError], in every build, naming `scopes` for an empty
/// [scopes].
Future<CalendarEditScope?> showCalendarKitEditScopeChoice(
  BuildContext context, {
  required AnimationStyle motion,
  required Set<CalendarEditScope> scopes,
  bool deletes = false,
}) {
  _checkScopes(scopes);
  return showDialog<CalendarEditScope>(
    context: context,
    animationStyle: motion,
    builder: (context) {
      final strings = CalendarKitLocalizations.of(context);
      String labelOf(CalendarEditScope scope) {
        switch (scope) {
          case CalendarEditScope.thisOccurrence:
            return strings.thisOccurrenceLabel;
          case CalendarEditScope.thisAndFollowing:
            return strings.thisAndFollowingLabel;
          case CalendarEditScope.all:
            return strings.allOccurrencesLabel;
        }
      }

      return AlertDialog(
        title: Text(
          deletes ? strings.deleteScopeTitle : strings.editScopeTitle,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final scope in CalendarEditScope.values)
              if (scopes.contains(scope))
                TextButton(
                  key: editScopeKey(scope),
                  onPressed: () {
                    Navigator.of(context).pop(scope);
                  },
                  child: Text(labelOf(scope)),
                ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: Text(strings.cancelLabel),
          ),
        ],
      );
    },
  );
}

void _checkScopes(Set<CalendarEditScope> scopes) {
  if (scopes.isEmpty) {
    throw ArgumentError.value(scopes, "scopes", "The choice offers a scope");
  }
}
