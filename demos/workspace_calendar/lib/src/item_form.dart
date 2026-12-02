/// The calendar's create flow, its item form, which also shows an item
/// read-only, over the kit's entry form ([CalendarEntryForm]).
///
/// The kit's form opens in a modal bottom sheet: a heading over a scrolling
/// page of the schedule editor, the overlap notice while the schedule
/// overlaps other entries, and the item's type, title and fields, with the
/// schedule's summary growing in under the heading once the page has
/// scrolled the Start row out of view. The demo gives it the parts an item
/// decides, through a form delegate: the type, chosen in a new item's form
/// and shown in any other, the type's fields, generated from its schema
/// through the kit's schema delegate ([CalendarSchemaFormDelegate]), the
/// type's colour and schedule options, the start's and the end's messages
/// of the validator the API runs and of the calendar's hours, and the words
/// of a write the store or the API refused. It also gives the form Harbor's
/// kit theme, moving over the motion of the [CalendarTheme] the form opens
/// under ([itemFormThemeOf]), the slot length its times step by, and the
/// style of the notice's cards. A write that fails with an error neither
/// the store nor the API names leaves the form open, saying the item was
/// not saved, and taking input again.
///
/// The demo's screen hands the kit's workspace the same parts: the form
/// delegate ([itemFormDelegate]), which also words a failed move and a
/// failed delete, a new item's payload and colour ([newItemPayload] and
/// [newItemColor]), and the form's theme.
library;

import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'calendar_api.dart';
import 'calendar_api_source.dart';
import 'calendar_item.dart';
import 'calendar_settings.dart';
import 'calendar_schema.dart';
import 'harbor_theme.dart';
import 'item_builders.dart';

/// Opens the form for a new item over the range [range] picked, with All
/// day on for an all-day range, its type chosen in the form, Task first;
/// its Save [policy] checks at the time [now] reads then, its times step
/// by [slotMinutes], and it writes them on [hourLabelFormat]'s clock. Its
/// rows' day pickers start their weeks on the weekday column
/// [firstColumn], 0 for Monday to 6 for Sunday. Completes when the form
/// closes, whether or not an item was created.
Future<void> showCreateFlow(
  BuildContext context, {
  required CalendarStore<ItemPayload> store,
  required CalendarCreateRange range,
  required CalendarEditPolicy<ItemPayload> policy,
  required ValueGetter<CalendarNow> now,
  required CalendarHourLabelFormat hourLabelFormat,
  int slotMinutes = CalendarDates.defaultSlotMinutes,
  int firstColumn = 0,
}) {
  return showCalendarEntryCreateForm<ItemPayload>(
    context,
    store: store,
    range: range,
    payload: newItemPayload(range),
    color: newItemColor,
    delegate: itemFormDelegate,
    hourLabelFormat: hourLabelFormat,
    policy: policy,
    now: now,
    minuteStep: slotMinutes,
    firstColumn: firstColumn,
    entryStyleOf: harborEntryStyleOf,
    theme: _formTheme(context),
  );
}

/// Opens the form for the stored item [id], whose Save [policy] checks at
/// the time [now] reads then, whose times step by [slotMinutes], and which
/// writes them on [hourLabelFormat]'s clock. Of an item [policy], when the
/// form opens, lets neither move nor resize its start, the Start row and
/// All day take no input; and the form offers Delete only where [policy]
/// then lets the item be deleted. Its rows' day pickers start their weeks
/// on [firstColumn], as [showCreateFlow]'s do. Does nothing when the store
/// does not hold it.
Future<void> showEditForm(
  BuildContext context, {
  required CalendarStore<ItemPayload> store,
  required String id,
  required CalendarEditPolicy<ItemPayload> policy,
  required ValueGetter<CalendarNow> now,
  required CalendarHourLabelFormat hourLabelFormat,
  int slotMinutes = CalendarDates.defaultSlotMinutes,
  int firstColumn = 0,
}) async {
  await showCalendarEntryEditForm<ItemPayload>(
    context,
    store: store,
    id: id,
    delegate: itemFormDelegate,
    hourLabelFormat: hourLabelFormat,
    policy: policy,
    now: now,
    minuteStep: slotMinutes,
    firstColumn: firstColumn,
    entryStyleOf: harborEntryStyleOf,
    theme: _formTheme(context),
  );
}

/// Opens the form for the stored item [id] read-only: it shows the item's
/// schedule, its times on [hourLabelFormat]'s clock, and its fields, takes
/// no input and has Close for its one action. Does nothing when the store
/// does not hold it.
Future<void> showItemDetails(
  BuildContext context, {
  required CalendarStore<ItemPayload> store,
  required String id,
  required CalendarHourLabelFormat hourLabelFormat,
}) async {
  await showCalendarEntryDetails<ItemPayload>(
    context,
    store: store,
    id: id,
    delegate: itemFormDelegate,
    hourLabelFormat: hourLabelFormat,
    entryStyleOf: harborEntryStyleOf,
    theme: _formTheme(context),
  );
}

/// The kit theme the form draws in where it opens under [context]
/// ([itemFormThemeOf] of the [CalendarTheme] above it), whose themes the
/// form's sheet captures.
CalendarKitThemeData _formTheme(BuildContext context) {
  return itemFormThemeOf(CalendarTheme.of(context));
}

/// The kit theme the item form draws in under the calendar theme
/// [calendar]: [harborKitTheme], its standard motion [calendar]'s
/// ([CalendarKitThemeData.standardMotionOf]).
CalendarKitThemeData itemFormThemeOf(CalendarThemeData calendar) {
  return harborKitTheme.copyWith(
    standardMotion: CalendarKitThemeData.standardMotionOf(calendar),
  );
}

/// The payload of a new item over [range]: a Task, its type chosen first in
/// the form, with its fields at their defaults.
ItemPayload newItemPayload(CalendarCreateRange range) {
  const type = CalendarItemType.task;
  return ItemPayload(type, withFieldDefaults(type, const <String, Object?>{}));
}

/// The colour of a new item's draft: a Task's edge ([harborTypeStyleOf]).
final Color newItemColor = harborTypeStyleOf(CalendarItemType.task).edge;

/// The demo's form delegate, which the item form's openers and the
/// workspace's forms take.
const CalendarEntryFormDelegate<ItemPayload> itemFormDelegate =
    _HarborFormDelegate();

/// The kit's field spec of [field], of its kind, key, label, whether it is
/// required, its choices and its default.
CalendarFormFieldSpec _specOf(FieldSpec field) {
  final value = field.defaultValue;
  switch (field.kind) {
    case FieldKind.choice:
      return CalendarFormFieldSpec.choice(
        key: field.key,
        label: field.label,
        required: field.required,
        choices: <CalendarFormChoice>[
          for (final choice in field.choices)
            CalendarFormChoice(choice.value, choice.label),
        ],
        defaultValue: value,
      );
    case FieldKind.text:
      return CalendarFormFieldSpec.text(
        key: field.key,
        label: field.label,
        required: field.required,
        defaultValue: value is String ? value : null,
      );
    case FieldKind.longText:
      return CalendarFormFieldSpec.longText(
        key: field.key,
        label: field.label,
        required: field.required,
        defaultValue: value is String ? value : null,
      );
    case FieldKind.textList:
      return CalendarFormFieldSpec.textList(
        key: field.key,
        label: field.label,
        required: field.required,
        defaultValue: value is List<String> ? value : null,
      );
    case FieldKind.url:
      return CalendarFormFieldSpec.url(
        key: field.key,
        label: field.label,
        required: field.required,
        defaultValue: value is String ? value : null,
      );
    case FieldKind.boolean:
      return CalendarFormFieldSpec.boolean(
        key: field.key,
        label: field.label,
        required: field.required,
        defaultValue: value is bool ? value : null,
      );
  }
}

/// The fields of each type, from its schema: their values make an item's
/// payload of that type, and an item of that type gives them its fields.
final Map<CalendarItemType, CalendarSchemaFormDelegate<ItemPayload>>
_typeFields = <CalendarItemType, CalendarSchemaFormDelegate<ItemPayload>>{
  for (final type in CalendarItemType.values)
    type: CalendarSchemaFormDelegate<ItemPayload>(
      fields: <CalendarFormFieldSpec>[
        for (final field in schemaOf(type).fields) _specOf(field),
      ],
      payloadOf: (values) {
        return ItemPayload(type, values);
      },
      valuesOf: (payload) {
        return payload.type == type
            ? payload.fields
            : const <String, Object?>{};
      },
      scheduleOptions: scheduleOptionsOf(type),
      kindLabel: type.label,
    ),
};

/// The demo's form delegate: an item's type and the type's fields, and the
/// words of a write the store or the API refused.
final class _HarborFormDelegate extends CalendarEntryFormDelegate<ItemPayload> {
  const _HarborFormDelegate();

  @override
  CalendarEntryFormFields<ItemPayload> createFields(
    CalendarEntryFormSession<ItemPayload> session,
  ) {
    return _HarborFormFields(session);
  }

  /// The messages of [error]: the field errors [writeFieldErrors] gives,
  /// at the title, the start, the end and each of the type's fields, or
  /// else, for a store or an API exception, [writeFailureMessage] under
  /// the form; null for any other error, which the form says was not
  /// saved.
  @override
  CalendarEntryFormRefusal? refusalOf(Object error) {
    final fieldErrors = writeFieldErrors(error);
    if (fieldErrors != null) {
      final prefix = fieldErrorKey("");
      return CalendarEntryFormRefusal(
        titleMessage: fieldErrors["title"],
        startMessage: fieldErrors["start"],
        endMessage: fieldErrors["end"],
        fieldMessages: <Object, String>{
          for (final MapEntry(:key, :value) in fieldErrors.entries)
            if (key.startsWith(prefix)) key.substring(prefix.length): value,
        },
      );
    }
    if (error is CalendarStoreException || error is CalendarApiException) {
      return CalendarEntryFormRefusal(message: writeFailureMessage(error));
    }
    return null;
  }

  @override
  String? deleteFailureMessageOf(Object error) {
    return writeFailureMessage(error);
  }

  /// The words of a failed move or resize, as of a failed delete
  /// ([writeFailureMessage]).
  @override
  String? moveFailureMessageOf(Object error) {
    return writeFailureMessage(error);
  }
}

/// The fields of one form: the item's type, and that type's fields
/// ([_typeFields]), which a new type replaces.
final class _HarborFormFields extends CalendarEntryFormFields<ItemPayload> {
  _HarborFormFields(super.session) : _type = session.entry.payload.type {
    _fields = _typeFields[_type]!.createFields(session);
  }

  CalendarItemType _type;
  late CalendarEntryFormFields<ItemPayload> _fields;

  @override
  ItemPayload get payload {
    return _fields.payload;
  }

  /// The type's edge colour ([harborTypeStyleOf]).
  @override
  Color get color {
    return harborTypeStyleOf(_type).edge;
  }

  @override
  String? get kindLabel {
    return _fields.kindLabel;
  }

  @override
  CalendarScheduleOptions get scheduleOptions {
    return _fields.scheduleOptions;
  }

  @override
  Map<Object, String> validate() {
    return _fields.validate();
  }

  @override
  String? validateField(Object field) {
    return _fields.validateField(field);
  }

  /// The validator's start and end messages of [check]'s times
  /// ([validateItemJson]), then the kit's [messages] over them, then, where
  /// the hours refuse the times, their own words over those
  /// ([hoursErrorsOf]), as the store's refusal of them reads.
  @override
  Map<String, String> scheduleMessagesOf(
    CalendarScheduleCheck<ItemPayload> check,
    Map<String, String> messages,
  ) {
    final store = session.store;
    final schedule = check.schedule;
    final times = schedule.timesOn(store.zone);
    final validator = validateItemJson(_timesOf(schedule, times));
    return <String, String>{
      "start": ?validator["start"],
      "end": ?validator["end"],
      ...messages,
      if (times != null &&
          check.problems.any((problem) {
            return problem is CalendarScheduleOutsideHours;
          }))
        ...hoursErrorsOf(times.start, times.end, store.hours),
    };
  }

  /// The start and the end of an envelope at [schedule]'s [times] on the
  /// store's clock, as [itemTimeText] writes them; a time the clock skips
  /// as its own local text, which the validator then reports.
  static Map<String, Object?> _timesOf(
    CalendarSchedule schedule,
    ({DateTime start, DateTime end})? times,
  ) {
    final allDay = schedule.isAllDay;
    String textOf(DateTime? time, DateTime day, int minute) {
      if (time != null) {
        return itemTimeText(time, allDay: allDay);
      }
      return "${isoDate(day)}T${isoTime(minute)}";
    }

    return <String, Object?>{
      "start": textOf(times?.start, schedule.startDay, schedule.startMinute),
      "end": textOf(times?.end, schedule.endDay, schedule.endMinute),
    };
  }

  /// A new item's type: the type's fields at their defaults, the title and
  /// the schedule kept.
  void _selectType(CalendarItemType type) {
    if (type == _type) {
      return;
    }
    _fields.dispose();
    _type = type;
    _fields = _typeFields[type]!.createFields(session);
    session.kindChanged();
  }

  /// The type selector of a new item's form that takes input, and the
  /// type's row in any other.
  @override
  Widget buildKind(BuildContext context) {
    if (session.isDraft && !session.readOnly) {
      return SegmentedButton<CalendarItemType>(
        showSelectedIcon: false,
        segments: <ButtonSegment<CalendarItemType>>[
          for (final type in CalendarItemType.values)
            ButtonSegment<CalendarItemType>(
              value: type,
              icon: Icon(harborTypeStyleOf(type).icon),
              label: Text(type.label),
            ),
        ],
        selected: <CalendarItemType>{_type},
        onSelectionChanged: session.locked
            ? null
            : (selected) {
                _selectType(selected.single);
              },
      );
    }
    final style = harborTypeStyleOf(_type);
    return Row(
      children: <Widget>[
        Icon(style.icon, color: style.edge),
        const SizedBox(width: 8.0),
        Text(
          _type.label,
          style: const TextStyle(fontSize: 15.0, color: HarborColors.text),
        ),
      ],
    );
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return _fields.buildFields(context);
  }

  @override
  void dispose() {
    _fields.dispose();
    super.dispose();
  }
}
