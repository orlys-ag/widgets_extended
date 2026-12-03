/// An entry form's fields made from a schema: [CalendarSchemaFormDelegate],
/// which builds one control for each [CalendarFormFieldSpec] it is given, a
/// choice's options being [CalendarFormChoice]s, and converts their values
/// to and from the entry's payload.
library;

import 'package:material_ui/material_ui.dart';

import '../../scheduling/scheduling.dart';
import '../foundation/calendar_entry_form_delegate.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_labeled_form_field.dart';

/// An option of a choice field ([CalendarFormFieldSpec.choice]): the
/// [value] the field's values hold and the [label] its dropdown shows.
@immutable
final class CalendarFormChoice {
  /// The option of [value], shown as [label].
  const CalendarFormChoice(this.value, this.label);

  /// The value the field's values hold where this option is chosen.
  final Object value;

  /// The words the field's dropdown shows for this option.
  final String label;

  @override
  bool operator ==(Object other) {
    return other is CalendarFormChoice &&
        other.value == value &&
        other.label == label;
  }

  @override
  int get hashCode {
    return Object.hash(value, label);
  }
}

/// The kinds of field a [CalendarFormFieldSpec] describes, one for each of
/// its constructors.
enum _CalendarFormFieldKind { choice, text, longText, textList, url, boolean }

/// One field of a [CalendarSchemaFormDelegate]'s form: the [key] its value
/// lies under in the values the delegate converts to and from the payload,
/// its [label], whether it is [required], and the [defaultValue] a new
/// entry's field starts at. Each constructor makes one kind of field.
@immutable
final class CalendarFormFieldSpec {
  /// A dropdown of [choices], whose value is the chosen
  /// [CalendarFormChoice.value], or null where none is chosen.
  /// [defaultValue] is the value of one of [choices], or null for none.
  const CalendarFormFieldSpec.choice({
    required this.key,
    required this.label,
    required this.choices,
    this.required = false,
    this.defaultValue,
  }) : _kind = _CalendarFormFieldKind.choice;

  /// A one-line text field, whose value is its text where it is not empty.
  const CalendarFormFieldSpec.text({
    required this.key,
    required this.label,
    this.required = false,
    String? this.defaultValue,
  }) : choices = const <CalendarFormChoice>[],
       _kind = _CalendarFormFieldKind.text;

  /// A text field of two to four lines, whose value is its text where it
  /// is not empty.
  const CalendarFormFieldSpec.longText({
    required this.key,
    required this.label,
    this.required = false,
    String? this.defaultValue,
  }) : choices = const <CalendarFormChoice>[],
       _kind = _CalendarFormFieldKind.longText;

  /// A one-line text field of a link, whose value is its text where it is
  /// not empty, and which refuses a text that is not an `http` or `https`
  /// link with a host.
  const CalendarFormFieldSpec.url({
    required this.key,
    required this.label,
    this.required = false,
    String? this.defaultValue,
  }) : choices = const <CalendarFormChoice>[],
       _kind = _CalendarFormFieldKind.url;

  /// A one-line text field of names separated by commas, whose value is
  /// the list of its names, each trimmed, where it holds one;
  /// [defaultValue]'s names show joined by ", ".
  const CalendarFormFieldSpec.textList({
    required this.key,
    required this.label,
    this.required = false,
    List<String>? this.defaultValue,
  }) : choices = const <CalendarFormChoice>[],
       _kind = _CalendarFormFieldKind.textList;

  /// A switch, whose value is whether it is on, or null where it was never
  /// set and has no [defaultValue].
  const CalendarFormFieldSpec.boolean({
    required this.key,
    required this.label,
    this.required = false,
    bool? this.defaultValue,
  }) : choices = const <CalendarFormChoice>[],
       _kind = _CalendarFormFieldKind.boolean;

  /// The key of the field's value in the values the delegate converts, and
  /// the id the form knows the field by.
  final String key;

  /// The words the field shows as its label.
  final String label;

  /// Whether Save needs a value that is not blank: not null, not a text of
  /// whitespace alone and not an empty list.
  final bool required;

  /// The options of a choice field, in the order its dropdown shows them;
  /// empty for any other kind.
  final List<CalendarFormChoice> choices;

  /// The value the field starts at where the payload gives it none, or null
  /// for none.
  final Object? defaultValue;

  final _CalendarFormFieldKind _kind;
}

/// The delegate of an entry form whose fields [fields] describe: one
/// control for each spec, in their order, under the title. The form saves
/// the payload [payloadOf] makes of the fields' values, and an entry's
/// fields start at the values [valuesOf] reads of its payload over each
/// spec's [CalendarFormFieldSpec.defaultValue].
///
/// The values [payloadOf] takes hold, by each spec's key, a choice's or a
/// switch's value where it is not null, a text's or a link's text where it
/// is not empty, and a list's names, its text split at commas, each
/// trimmed, the blank ones dropped, where any remains. The values a field
/// starts at are its spec's default value, unless [valuesOf] gives its key,
/// whose value then replaces the default, null included; a value of
/// another type than its field's kind takes, or a choice's value that none
/// of its options holds, is dropped, so that field starts empty. Where
/// [valuesOf] is null, the fields start at their defaults alone.
///
/// A choice is a dropdown of its options' labels; a text and a link a
/// one-line text field, a link's taking a URL keyboard; a long text a text
/// field of two to four lines; a list a one-line text field with the kit
/// strings' [CalendarKitLocalizations.textListHelper] under it; and a
/// boolean a switch, its message under its label in the kit theme's error
/// colour. A dropdown and a text field show under their labels as the
/// schedule editor's rows do ([CalendarLabeledFormField]), their text in
/// [CalendarLabeledFormField.inputStyleOf] the kit theme; a switch's label
/// lies beside it in a box of the kit theme's surface colour and field
/// outline, or its error colour while it shows a message, with the corners
/// of the others' boxes. No control takes input while the form is locked
/// ([CalendarEntryFormSession.locked]). After a failed Save a required
/// field whose value is blank shows
/// [CalendarKitLocalizations.fieldRequiredMessage] of its label, and a link
/// whose text is not an `http` or `https` link with a host
/// [CalendarKitLocalizations.urlInvalidMessage]; a text field's message
/// follows each keystroke.
///
/// The form checks the entry's schedule under [scheduleOptions], its
/// heading names the entry's kind [kindLabel], and a write its store
/// refuses shows the messages [refusalOf] gives, or the form's own where it
/// is null or answers null.
final class CalendarSchemaFormDelegate<T> extends CalendarEntryFormDelegate<T> {
  /// The delegate of the fields [fields] describe.
  ///
  /// Throws an [ArgumentError] naming `fields` where two specs share a key,
  /// a choice spec has no options, whose dropdown would take no input, or
  /// two options of one choice spec share a value, which its dropdown could
  /// not tell apart.
  CalendarSchemaFormDelegate({
    required List<CalendarFormFieldSpec> fields,
    required T Function(Map<String, Object?> values) payloadOf,
    Map<String, Object?> Function(T payload)? valuesOf,
    CalendarScheduleOptions scheduleOptions = CalendarScheduleOptions.standard,
    String? kindLabel,
    CalendarEntryFormRefusal? Function(Object error)? refusalOf,
  }) : _fields = _checkedFields(fields),
       _payloadOf = payloadOf,
       _valuesOf = valuesOf,
       _scheduleOptions = scheduleOptions,
       _kindLabel = kindLabel,
       _refusalOf = refusalOf;

  final List<CalendarFormFieldSpec> _fields;
  final T Function(Map<String, Object?> values) _payloadOf;
  final Map<String, Object?> Function(T payload)? _valuesOf;
  final CalendarScheduleOptions _scheduleOptions;
  final String? _kindLabel;
  final CalendarEntryFormRefusal? Function(Object error)? _refusalOf;

  /// [fields], unmodifiable, where no two share a key and each choice spec
  /// has options of distinct values; throws an [ArgumentError] otherwise.
  static List<CalendarFormFieldSpec> _checkedFields(
    List<CalendarFormFieldSpec> fields,
  ) {
    final keys = <String>{};
    for (final spec in fields) {
      if (!keys.add(spec.key)) {
        throw ArgumentError.value(
          fields,
          "fields",
          "Two specs share the key \"${spec.key}\".",
        );
      }
      if (spec._kind != _CalendarFormFieldKind.choice) {
        continue;
      }
      if (spec.choices.isEmpty) {
        throw ArgumentError.value(
          fields,
          "fields",
          "The choice spec \"${spec.key}\" has no options.",
        );
      }
      final values = <Object>{};
      for (final choice in spec.choices) {
        if (!values.add(choice.value)) {
          throw ArgumentError.value(
            fields,
            "fields",
            "Two options of the choice spec \"${spec.key}\" share the value "
                "${choice.value}.",
          );
        }
      }
    }
    return List<CalendarFormFieldSpec>.unmodifiable(fields);
  }

  @override
  CalendarEntryFormFields<T> createFields(CalendarEntryFormSession<T> session) {
    return _CalendarSchemaFormFields<T>(session, this);
  }

  @override
  CalendarEntryFormRefusal? refusalOf(Object error) {
    final refusalOf = _refusalOf;
    return refusalOf == null ? super.refusalOf(error) : refusalOf(error);
  }
}

/// The fields of one form of a [CalendarSchemaFormDelegate]: a value for
/// each choice and boolean spec, and a text controller and focus node for
/// each text, long text, list and link spec, made with the fields and
/// disposed with them.
final class _CalendarSchemaFormFields<T> extends CalendarEntryFormFields<T> {
  _CalendarSchemaFormFields(super.session, this._delegate) {
    final given =
        _delegate._valuesOf?.call(session.entry.payload) ??
        const <String, Object?>{};
    for (final spec in _delegate._fields) {
      final value = given.containsKey(spec.key)
          ? given[spec.key]
          : spec.defaultValue;
      switch (spec._kind) {
        case _CalendarFormFieldKind.choice:
          final chosen = spec.choices.any((choice) {
            return choice.value == value;
          });
          _values[spec.key] = chosen ? value : null;
        case _CalendarFormFieldKind.boolean:
          _values[spec.key] = value is bool ? value : null;
        case _CalendarFormFieldKind.text:
        case _CalendarFormFieldKind.longText:
        case _CalendarFormFieldKind.url:
          _addText(spec, value is String ? value : "");
        case _CalendarFormFieldKind.textList:
          final names =
              value is List &&
              value.every((name) {
                return name is String;
              });
          _addText(spec, names ? value.join(", ") : "");
      }
    }
  }

  final CalendarSchemaFormDelegate<T> _delegate;

  /// The values of the choice and boolean specs, by key.
  final Map<String, Object?> _values = <String, Object?>{};

  /// The text controllers of the text, long text, list and link specs, by
  /// key, and their focus nodes.
  final Map<String, TextEditingController> _texts =
      <String, TextEditingController>{};
  final Map<String, FocusNode> _focus = <String, FocusNode>{};

  /// [spec]'s text controller, holding [text], whose edits of its text, not
  /// of its selection alone, report to the session, and its focus node.
  void _addText(CalendarFormFieldSpec spec, String text) {
    final controller = TextEditingController(text: text);
    var last = text;
    controller.addListener(() {
      if (controller.text == last) {
        return;
      }
      last = controller.text;
      session.fieldEdited(spec.key);
    });
    _texts[spec.key] = controller;
    _focus[spec.key] = FocusNode(debugLabel: spec.label);
  }

  /// [spec]'s value now, as the values [payload] converts hold it: null
  /// where they leave it out.
  Object? _valueOf(CalendarFormFieldSpec spec) {
    switch (spec._kind) {
      case _CalendarFormFieldKind.choice:
      case _CalendarFormFieldKind.boolean:
        return _values[spec.key];
      case _CalendarFormFieldKind.text:
      case _CalendarFormFieldKind.longText:
      case _CalendarFormFieldKind.url:
        final text = _texts[spec.key]!.text;
        return text.isEmpty ? null : text;
      case _CalendarFormFieldKind.textList:
        final names = <String>[
          for (final part in _texts[spec.key]!.text.split(","))
            if (part.trim().isNotEmpty) part.trim(),
        ];
        return names.isEmpty ? null : names;
    }
  }

  /// [spec]'s message by its value now, or null: the required message
  /// where it is required and its value blank, and the link message where
  /// it is a link whose text is not an `http` or `https` link with a host.
  String? _messageOf(CalendarFormFieldSpec spec) {
    final value = _valueOf(spec);
    if (spec.required && _isBlank(value)) {
      return session.strings.fieldRequiredMessage(spec.label);
    }
    if (spec._kind == _CalendarFormFieldKind.url &&
        value is String &&
        !_isWebUrl(value)) {
      return session.strings.urlInvalidMessage;
    }
    return null;
  }

  /// Whether [value] is absent, a text of whitespace alone, or an empty
  /// list.
  static bool _isBlank(Object? value) {
    if (value == null) {
      return true;
    }
    if (value is String) {
      return value.trim().isEmpty;
    }
    if (value is List) {
      return value.isEmpty;
    }
    return false;
  }

  /// Whether [text] parses as an `http` or `https` link with a host.
  static bool _isWebUrl(String text) {
    final uri = Uri.tryParse(text);
    if (uri == null) {
      return false;
    }
    return (uri.scheme == "http" || uri.scheme == "https") &&
        uri.host.isNotEmpty;
  }

  @override
  T get payload {
    return _delegate._payloadOf(<String, Object?>{
      for (final spec in _delegate._fields) spec.key: ?_valueOf(spec),
    });
  }

  @override
  String? get kindLabel {
    return _delegate._kindLabel;
  }

  @override
  CalendarScheduleOptions get scheduleOptions {
    return _delegate._scheduleOptions;
  }

  @override
  Map<Object, String> validate() {
    final messages = <Object, String>{};
    for (final spec in _delegate._fields) {
      final message = _messageOf(spec);
      if (message != null) {
        messages[spec.key] = message;
      }
    }
    return messages;
  }

  @override
  String? validateField(Object field) {
    for (final spec in _delegate._fields) {
      if (spec.key == field) {
        return _messageOf(spec);
      }
    }
    return null;
  }

  /// Sets the value of [spec], a choice's or a switch's, to [value], and
  /// reports the edit and the change to the session.
  void _setValue(CalendarFormFieldSpec spec, Object? value) {
    _values[spec.key] = value;
    session
      ..fieldEdited(spec.key)
      ..changed();
  }

  /// The message of [spec], a switch's, in [theme]'s error colour, or null
  /// where it has none.
  Widget? _subtitleOf(CalendarFormFieldSpec spec, CalendarKitThemeData theme) {
    final message = session.messageOf(spec.key);
    if (message == null) {
      return null;
    }
    return Text(message, style: TextStyle(color: theme.error, fontSize: 12.0));
  }

  /// The corners of a switch's box and of a dropdown's menu, those of the
  /// other fields' boxes.
  static const BorderRadius _corners = BorderRadius.all(Radius.circular(8.0));

  @override
  List<Widget> buildFields(BuildContext context) {
    final locked = session.locked;
    final strings = session.strings;
    final theme = session.theme;
    final scrollPadding = session.scrollPadding;
    final inputStyle = CalendarLabeledFormField.inputStyleOf(
      theme,
      Theme.of(context).textTheme,
      enabled: !locked,
    );
    return <Widget>[
      for (final spec in _delegate._fields)
        switch (spec._kind) {
          _CalendarFormFieldKind.choice => session.field(
            spec.key,
            child: CalendarLabeledFormField(
              label: spec.label,
              error: session.messageOf(spec.key) != null,
              child: DropdownButtonFormField<Object>(
                initialValue: _values[spec.key],
                style: inputStyle,
                borderRadius: _corners,
                decoration: InputDecoration(
                  contentPadding:
                      CalendarLabeledFormField.dropdownContentPadding,
                  errorText: session.messageOf(spec.key),
                ),
                items: <DropdownMenuItem<Object>>[
                  for (final choice in spec.choices)
                    DropdownMenuItem<Object>(
                      value: choice.value,
                      child: Text(choice.label),
                    ),
                ],
                onChanged: locked
                    ? null
                    : (value) {
                        _setValue(spec, value);
                      },
              ),
            ),
          ),
          // A switch's label lies in its box, beside it, as the schedule
          // editor's All day label lies beside its switch.
          _CalendarFormFieldKind.boolean => session.field(
            spec.key,
            // A ListTile inks the nearest Material, so the box is one.
            child: Material(
              color: theme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: _corners,
                side: BorderSide(
                  color: session.messageOf(spec.key) == null
                      ? theme.fieldOutline
                      : theme.error,
                ),
              ),
              child: SwitchListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsetsDirectional.only(
                  start: 9.0,
                  end: 4.0,
                ),
                shape: const RoundedRectangleBorder(borderRadius: _corners),
                title: Text(spec.label, style: inputStyle),
                subtitle: _subtitleOf(spec, theme),
                value: _values[spec.key] == true,
                onChanged: locked
                    ? null
                    : (on) {
                        _setValue(spec, on);
                      },
              ),
            ),
          ),
          _CalendarFormFieldKind.text ||
          _CalendarFormFieldKind.longText ||
          _CalendarFormFieldKind.url ||
          _CalendarFormFieldKind.textList => session.field(
            spec.key,
            focusNode: _focus[spec.key],
            // A keystroke rebuilds this field alone, whose message follows
            // it.
            child: ListenableBuilder(
              listenable: _texts[spec.key]!,
              builder: (context, child) {
                final long = spec._kind == _CalendarFormFieldKind.longText;
                final message = session.messageOf(spec.key);
                return CalendarLabeledFormField(
                  label: spec.label,
                  error: message != null,
                  child: TextField(
                    controller: _texts[spec.key],
                    focusNode: _focus[spec.key],
                    scrollPadding: scrollPadding,
                    enabled: !locked,
                    style: inputStyle,
                    minLines: long ? 2 : null,
                    maxLines: long ? 4 : 1,
                    keyboardType: spec._kind == _CalendarFormFieldKind.url
                        ? TextInputType.url
                        : null,
                    decoration: InputDecoration(
                      helperText: spec._kind == _CalendarFormFieldKind.textList
                          ? strings.textListHelper
                          : null,
                      errorText: message,
                    ),
                  ),
                );
              },
            ),
          ),
        },
    ];
  }

  @override
  void dispose() {
    for (final controller in _texts.values) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }
}
