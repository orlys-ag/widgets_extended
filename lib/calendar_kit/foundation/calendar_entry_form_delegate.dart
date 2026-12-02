/// What an entry's form takes from its host: [CalendarEntryFormDelegate],
/// which makes the [CalendarEntryFormFields] of one form, those fields'
/// side of the form, [CalendarEntryFormSession], and the messages a refused
/// write shows, [CalendarEntryFormRefusal].
library;

import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';
import 'calendar_kit_localizations.dart';
import 'calendar_kit_theme_data.dart';

/// The room an entry's form keeps around a field it scrolls into view, and
/// around the caret of a text field that takes the focus
/// ([TextField.scrollPadding]), so the field's own reveal of its caret has
/// nothing more to scroll.
const EdgeInsets entryFormScrollPadding = EdgeInsets.all(20.0);

/// The parts of an entry's form that its payload decides: the fields that
/// edit the payload, which [createFields] makes for each form, and how the
/// form words a write its store refuses, and a workspace a move or a
/// delete its store refuses.
///
/// A delegate is configuration, kept const and shared by the forms it
/// opens; what one form holds, such as its controllers and values, lives in
/// the [CalendarEntryFormFields] that [createFields] makes for that form.
abstract base class CalendarEntryFormDelegate<T> {
  /// Lets a subclass have a const constructor.
  const CalendarEntryFormDelegate();

  /// The fields of the form [session] belongs to, which the form asks for
  /// once, as it opens, and disposes once ([CalendarEntryFormFields.dispose])
  /// as it closes. [session] gives the form's strings and theme from this
  /// call on.
  CalendarEntryFormFields<T> createFields(CalendarEntryFormSession<T> session);

  /// The messages the form shows for [error], a write of the form's entry
  /// that its store refused, or null for the form's own: where null, the
  /// form words a `CalendarStoreException` itself and, for any other
  /// error, says the entry was not saved and lets [error] go on to the zone
  /// the Save ran in. Null by default.
  CalendarEntryFormRefusal? refusalOf(Object error) {
    return null;
  }

  /// The message a snack bar shows where deleting an entry failed with
  /// [error], from the form's Delete or from a workspace's Delete of an
  /// Agenda card, or null for the kit's own words for both. By default the
  /// [CalendarEntryFormRefusal.message] of [refusalOf] for [error].
  String? deleteFailureMessageOf(Object error) {
    return refusalOf(error)?.message;
  }

  /// The message a workspace shows in a snack bar where a move or a resize
  /// of an entry failed with [error], or null for the workspace's own
  /// words. By default the [CalendarEntryFormRefusal.message] of
  /// [refusalOf] for [error].
  String? moveFailureMessageOf(Object error) {
    return refusalOf(error)?.message;
  }
}

/// The fields of one entry's form, which edit its payload: made by
/// [CalendarEntryFormDelegate.createFields] as the form opens, as a
/// `StatefulWidget`'s `createState` makes its state, holding the form's
/// controllers and values until the form calls [dispose], once, as it
/// closes.
///
/// The fields answer the payload, colour and kind label of the entry the
/// form saves, the options its schedule is checked under, their own
/// messages and widgets, and may add to or replace the schedule's
/// messages. They reach the form through [session]: an edit of a field
/// calls [CalendarEntryFormSession.fieldEdited], a change the form shows
/// [CalendarEntryFormSession.changed], and a change of the entry's kind
/// [CalendarEntryFormSession.kindChanged].
abstract base class CalendarEntryFormFields<T> {
  /// The fields of the form [session] belongs to.
  CalendarEntryFormFields(this.session);

  /// The form these fields belong to.
  final CalendarEntryFormSession<T> session;

  /// The payload the form saves with its entry, from the fields' values
  /// now.
  T get payload;

  /// The colour the form saves with its entry: by default that of the entry
  /// the form opened on.
  Color get color {
    return session.entry.color;
  }

  /// The name of the entry's kind, which the form's heading reads, or null
  /// for none. Null by default.
  String? get kindLabel {
    return null;
  }

  /// The options the form checks the entry's schedule under, read at each
  /// check: by default [CalendarScheduleOptions.standard].
  CalendarScheduleOptions get scheduleOptions {
    return CalendarScheduleOptions.standard;
  }

  /// Each field's message by its id, for the fields whose values now break
  /// a rule; empty where none does. Save sends nothing while it is not
  /// empty.
  Map<Object, String> validate();

  /// The message of the field [field] by its value now, or null: by default
  /// [validate]'s entry for it. The form shows it after a failed Save.
  String? validateField(Object field) {
    return validate()[field];
  }

  /// The schedule's messages the form shows and Save checks, keyed `start`
  /// and `end`, given [check] and the form's own [messages] of its
  /// problems: by default [messages]. The form asks again after each check,
  /// each [CalendarEntryFormSession.changed] and each change of its strings
  /// or theme, so an override may read the fields' values where their edits
  /// call [CalendarEntryFormSession.changed].
  Map<String, String> scheduleMessagesOf(
    CalendarScheduleCheck<T> check,
    Map<String, String> messages,
  ) {
    return messages;
  }

  /// The control of the entry's kind, which the form shows above the
  /// title, or null for none. Null by default.
  Widget? buildKind(BuildContext context) {
    return null;
  }

  /// The fields' widgets, in the form's order under the title, each built
  /// inside [CalendarEntryFormSession.field], which the form scrolls into
  /// view where its message is the first one the form shows.
  List<Widget> buildFields(BuildContext context);

  /// Releases what the fields hold, such as their controllers and focus
  /// nodes. The form calls it once, as it closes; an override calls
  /// `super.dispose()`.
  @mustCallSuper
  void dispose() {}
}

/// The form's side of an entry's form, which its
/// [CalendarEntryFormFields] read and notify: the store it writes to, the
/// entry it opened on, whether it takes input, its strings and theme, each
/// field's message, the wrapper that keys a field for the form's reveal,
/// and three notifications.
///
/// The form makes one session as it opens; nothing else makes one.
final class CalendarEntryFormSession<T> {
  CalendarEntryFormSession._({
    required ValueGetter<CalendarStore<T>> store,
    required this.entry,
    required this.readOnly,
    required ValueGetter<bool> locked,
    required ValueGetter<CalendarKitLocalizations> strings,
    required ValueGetter<CalendarKitThemeData> theme,
    required String? Function(Object field) messageOf,
    required Widget Function(Object field, FocusNode? focusNode, Widget child)
    field,
    required ValueSetter<Object> fieldEdited,
    required VoidCallback changed,
    required VoidCallback kindChanged,
  }) : _store = store,
       _locked = locked,
       _strings = strings,
       _theme = theme,
       _messageOf = messageOf,
       _field = field,
       _fieldEdited = fieldEdited,
       _changed = changed,
       _kindChanged = kindChanged;

  final ValueGetter<CalendarStore<T>> _store;
  final ValueGetter<bool> _locked;
  final ValueGetter<CalendarKitLocalizations> _strings;
  final ValueGetter<CalendarKitThemeData> _theme;
  final String? Function(Object field) _messageOf;
  final Widget Function(Object field, FocusNode? focusNode, Widget child)
  _field;
  final ValueSetter<Object> _fieldEdited;
  final VoidCallback _changed;
  final VoidCallback _kindChanged;

  /// The store the form now writes to.
  CalendarStore<T> get store {
    return _store();
  }

  /// The entry the form opened on: a draft where its id is null.
  final CalendarEntry<T> entry;

  /// Whether the form opened read-only, taking no input and offering Close
  /// alone.
  final bool readOnly;

  /// Whether [entry] is a draft, which Save creates.
  bool get isDraft {
    return entry.id == null;
  }

  /// Whether the controls take no input: while the form saves, and always
  /// where it is read-only. A field's control takes no input while it is
  /// true.
  bool get locked {
    return _locked();
  }

  /// The words the form shows, which it resolved from its context, readable
  /// from [CalendarEntryFormDelegate.createFields] on.
  CalendarKitLocalizations get strings {
    return _strings();
  }

  /// The kit theme the form draws with, which it resolved from its context,
  /// readable from [CalendarEntryFormDelegate.createFields] on.
  CalendarKitThemeData get theme {
    return _theme();
  }

  /// The room a field keeps around its caret as it takes the focus
  /// ([TextField.scrollPadding]), which the form keeps around a field it
  /// scrolls into view: [entryFormScrollPadding].
  EdgeInsets get scrollPadding {
    return entryFormScrollPadding;
  }

  /// The message the field [field] shows now: the message a refused write
  /// gave it until [fieldEdited] reports its edit, or else after a failed
  /// Save [CalendarEntryFormFields.validateField]'s; null for none.
  String? messageOf(Object field) {
    return _messageOf(field);
  }

  /// [child], the widget of the field [id], keyed so that the form scrolls
  /// it into view, and gives [focusNode] the focus, where its message is
  /// the first the form shows. Called only from
  /// [CalendarEntryFormFields.buildFields] itself, once for each field of
  /// one build, never from a builder below it, which builds again without
  /// the form; an assert fails otherwise.
  Widget field(Object id, {FocusNode? focusNode, required Widget child}) {
    return _field(id, focusNode, child);
  }

  /// Reports that the value of the field [field] changed, which drops the
  /// message a refused write gave it. Rebuilds nothing: the field rebuilds
  /// itself where it shows its message.
  void fieldEdited(Object field) {
    _fieldEdited(field);
  }

  /// Reports a change the form shows, such as a value its fields' messages
  /// or [CalendarEntryFormFields.scheduleMessagesOf] read: the form asks
  /// for the schedule's messages again and builds again.
  void changed() {
    _changed();
  }

  /// Reports that the entry's kind changed, so that its fields are others:
  /// the form drops every field's refused message and key, checks the
  /// schedule again under [CalendarEntryFormFields.scheduleOptions], and
  /// builds again.
  void kindChanged() {
    _kindChanged();
  }
}

/// The messages an entry's form shows for a write its store refused: one
/// that names no field, [message], under the form, and those of the title,
/// the schedule's start and end, and each field, by its id, at their
/// fields. A field's message shows only where the form built that field
/// ([CalendarEntryFormSession.field]); where none of them shows, the form
/// shows its own message that the entry was not saved.
@immutable
final class CalendarEntryFormRefusal {
  /// A refusal of the messages given.
  const CalendarEntryFormRefusal({
    this.message,
    this.titleMessage,
    this.startMessage,
    this.endMessage,
    this.fieldMessages = const <Object, String>{},
  });

  /// The message that names no field, shown under the form; null for none.
  final String? message;

  /// The title's message; null for none.
  final String? titleMessage;

  /// The schedule's start's message; null for none.
  final String? startMessage;

  /// The schedule's end's message; null for none.
  final String? endMessage;

  /// Each field's message, by the id it is built under; empty for none.
  final Map<Object, String> fieldMessages;
}

/// A session of an entry's form over the form's own reads and handlers:
/// the form's way to make its [CalendarEntryFormSession].
CalendarEntryFormSession<T> calendarEntryFormSessionOf<T>({
  required ValueGetter<CalendarStore<T>> store,
  required CalendarEntry<T> entry,
  required bool readOnly,
  required ValueGetter<bool> locked,
  required ValueGetter<CalendarKitLocalizations> strings,
  required ValueGetter<CalendarKitThemeData> theme,
  required String? Function(Object field) messageOf,
  required Widget Function(Object field, FocusNode? focusNode, Widget child)
  field,
  required ValueSetter<Object> fieldEdited,
  required VoidCallback changed,
  required VoidCallback kindChanged,
}) {
  return CalendarEntryFormSession<T>._(
    store: store,
    entry: entry,
    readOnly: readOnly,
    locked: locked,
    strings: strings,
    theme: theme,
    messageOf: messageOf,
    field: field,
    fieldEdited: fieldEdited,
    changed: changed,
    kindChanged: kindChanged,
  );
}
