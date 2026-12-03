/// A field of an entry's form under its label, [CalendarLabeledFormField],
/// drawn as the schedule editor's Start and End rows are: the label small
/// and bold above a rounded box of one outline.
library;

import 'package:material_ui/material_ui.dart';

import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// [child], a field of an entry's form, under [label], as the schedule
/// editor ([CalendarScheduleEditor]) draws its Start and End rows: the
/// label in the theme's small label style, bold, in the kit theme's field
/// label colour, or its error colour where [error], 4 logical pixels in at
/// its start and 2 above the field. A screen reader hears the label and the
/// field as one node.
///
/// The entry form draws the boxes of the text fields and dropdowns of its
/// item part in [decorationThemeOf] its kit theme, and their text in
/// [inputStyleOf] it, so a field under this label matches the rows above.
class CalendarLabeledFormField extends StatelessWidget {
  /// [child] under [label], in the error colour where [error].
  const CalendarLabeledFormField({
    super.key,
    required this.label,
    this.error = false,
    required this.child,
  });

  /// The field's name, above it.
  final String label;

  /// Whether the field shows a message of a problem, which colours the
  /// label in the kit theme's error colour.
  final bool error;

  /// The field.
  final Widget child;

  /// The corners of a field's box, those of the schedule editor's rows.
  static const BorderRadius _corners = BorderRadius.all(Radius.circular(8.0));

  /// The input decoration theme of a field's box in [theme]: filled with
  /// its surface colour, corners rounded by 8, a 1-pixel border of its
  /// field outline colour, its primary colour while the field has the
  /// focus, and its error colour while it shows a message, with its content
  /// 9 logical pixels in at its sides and 11 at its top and bottom, so a
  /// one-line field of [inputStyleOf]'s text stands as tall as the schedule
  /// editor's rows. Its message is 12 pixels high in the error colour, its
  /// helper text in the field label colour, and its hint in the disabled
  /// field text colour.
  static InputDecorationThemeData decorationThemeOf(
    CalendarKitThemeData theme,
  ) {
    OutlineInputBorder edge(Color color) {
      return OutlineInputBorder(
        borderRadius: _corners,
        borderSide: BorderSide(color: color),
      );
    }

    return InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor: theme.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 9.0,
        vertical: 11.0,
      ),
      border: edge(theme.fieldOutline),
      enabledBorder: edge(theme.fieldOutline),
      disabledBorder: edge(theme.fieldOutline),
      focusedBorder: edge(theme.primary),
      errorBorder: edge(theme.error),
      focusedErrorBorder: edge(theme.error),
      hintStyle: TextStyle(color: theme.fieldTextDisabled),
      helperStyle: TextStyle(color: theme.fieldLabel, fontSize: 12.0),
      helperMaxLines: 3,
      errorStyle: TextStyle(color: theme.error, fontSize: 12.0),
      errorMaxLines: 3,
    );
  }

  /// The content padding of a dropdown's box in [decorationThemeOf]: 9
  /// logical pixels in at each side, since a dense dropdown's button
  /// ([DropdownButton.isDense]) is 24 pixels high at the least, so the box
  /// stands as tall as a one-line text field's.
  static const EdgeInsets dropdownContentPadding = EdgeInsets.all(9.0);

  /// The text of a field's box in [theme]: [textTheme]'s medium body style,
  /// as the schedule editor's rows write their days and times, in the field
  /// text colour, or its disabled colour where the field is not [enabled].
  static TextStyle inputStyleOf(
    CalendarKitThemeData theme,
    TextTheme textTheme, {
    bool enabled = true,
  }) {
    return (textTheme.bodyMedium ?? const TextStyle()).copyWith(
      color: enabled ? theme.fieldText : theme.fieldTextDisabled,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4.0, bottom: 2.0),
            child: Text(
              label,
              style: (textTheme.labelSmall ?? const TextStyle()).copyWith(
                color: error ? theme.error : theme.fieldLabel,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
