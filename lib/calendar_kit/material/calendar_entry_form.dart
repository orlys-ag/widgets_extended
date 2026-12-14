/// An entry's form, [CalendarEntryForm], which creates, edits or shows an
/// entry, the three openers that show it in a sheet,
/// [showCalendarEntryCreateForm], [showCalendarEntryEditForm] and
/// [showCalendarEntryDetails], and the delete confirmation,
/// [showCalendarEntryDeleteConfirmation].
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show clampDouble, listEquals;
import 'package:flutter/gestures.dart'
    show GestureRecognizer, VerticalDragGestureRecognizer;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_entry_form_delegate.dart';
import '../foundation/calendar_entry_kind.dart';
import '../foundation/calendar_kit_entry_style.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_series_writes.dart';
import '../foundation/calendar_kit_theme_data.dart';
import '../foundation/calendar_repeat.dart';
import 'calendar_edit_scope_choice.dart';
import 'calendar_kit_theme.dart';
import 'calendar_labeled_form_field.dart';
import 'calendar_repeat_field.dart';
import 'calendar_schedule_editor.dart';
import 'calendar_schedule_heading.dart';
import 'calendar_schedule_overlap_notice.dart';
import 'calendar_schedule_summary.dart';

/// The key of the form's scheduling part, which holds the
/// [CalendarScheduleEditor], with no card around it.
const ValueKey<String> formSchedulingCardKey = ValueKey<String>(
  "form-scheduling-card",
);

/// The key of the form's item part, which holds the entry's kind, title and
/// fields, with no card around them.
const ValueKey<String> formItemCardKey = ValueKey<String>("form-item-card");

/// The key of the form's repeat field, [CalendarRepeatField].
const ValueKey<String> formRepeatKey = ValueKey<String>("form-repeat");

/// The key of a create's kind picker, the page its sheet opens on where it
/// is given kinds.
const ValueKey<String> formKindPickerKey = ValueKey<String>("form-kind-picker");

/// The key of the kind picker's row of the kind at [index] in the kinds it
/// was given.
ValueKey<(String, int)> formKindKey(int index) {
  return ValueKey<(String, int)>(("form-kind", index));
}

/// Opens [CalendarEntryForm] on a draft over [range], with All day on for
/// an all-day range, of [payload] and [color], booked on [resources], its
/// fields made by [delegate]; completes with the entry the store holds once
/// Save created it, or null where the form closed without it. For a series
/// Save created, the entry is its first occurrence: as the store holds it,
/// else as the series the store holds makes it, on the store's clock, else
/// as Save sent it. The form checks the draft's schedule as booking
/// [resources], and Save creates it booked on them.
///
/// Where [kinds] is not empty, the sheet opens on a picker of them in
/// place of the form: under the [CalendarKitLocalizations.newEntryHeading]
/// and the range's days and times on [hourLabelFormat]'s clock, a row for
/// each kind in their order, of its icon in a badge of its colour, its
/// label and its description, and Cancel, which closes the sheet. A tap on
/// a row opens the form in the same sheet on a draft of that kind's
/// payload and colour, in place of [payload] and [color]: over the kit
/// theme's [CalendarKitThemeData.standardMotion] the sheet grows from the
/// picker's height to the form's as the picker fades out over the first
/// 35% of it and the form fades in over the rest, taking no tap until it
/// is in; where that motion's duration is zero the form shows at once. The
/// picker takes no second pick. The form's action beside Save is Back
/// ([CalendarEntryForm.onBack]), which drops the form and shows the picker
/// again in the same sheet, on the same motion run back: the form fades
/// out over its first 65%, on the theme's
/// [CalendarKitThemeData.standardReverseCurve], and the picker fades in
/// over the rest as the sheet shrinks to the picker's height, or at once
/// where the motion's duration is zero. The picker then shows the times
/// the form held, which the next pick's draft takes, with an empty title,
/// or the times it showed before where the form's times are not ones the
/// store's clock reads with an end after the start.
///
/// The form shows in a modal bottom sheet that its barrier does not close,
/// whose route comes in and leaves on the [CalendarKitThemeData.surfaceMotion]
/// of [theme] after the platform's animation setting, or where [theme] is
/// null of [CalendarKitTheme.of] at [context], read as the route opens. A
/// given [theme] is installed above the form in a [CalendarKitTheme]; the
/// sheet captures the themes above [context] otherwise. [policy], [now],
/// [minuteStep], [firstColumn], [hourLabelFormat], [entryStyleOf],
/// [offersRepeat] and [seriesHorizonDays] go to the form, as
/// [CalendarEntryForm] takes them.
Future<CalendarEntry<T>?> showCalendarEntryCreateForm<T>(
  BuildContext context, {
  required CalendarStore<T> store,
  required CalendarCreateRange range,
  required T payload,
  required Color color,
  required CalendarEntryFormDelegate<T> delegate,
  required CalendarHourLabelFormat hourLabelFormat,
  CalendarEditPolicy<T>? policy,
  ValueGetter<CalendarNow>? now,
  int minuteStep = CalendarDates.defaultSlotMinutes,
  int firstColumn = 0,
  CalendarKitEntryStyleOf<T>? entryStyleOf,
  CalendarKitThemeData? theme,
  Set<CalendarResource> resources = const <CalendarResource>{},
  List<CalendarEntryKind<T>> kinds = const <Never>[],
  bool offersRepeat = false,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
}) {
  CalendarEntry<T> draftOf(T payload, Color color, CalendarCreateRange range) {
    return CalendarEntry<T>(
      start: range.start,
      end: range.end,
      title: "",
      color: color,
      payload: payload,
      isAllDay: range.isAllDay,
      resources: resources,
    );
  }

  return _showForm<T>(
    context,
    store: store,
    entry: draftOf(payload, color, range),
    delegate: delegate,
    hourLabelFormat: hourLabelFormat,
    policy: policy,
    now: now,
    minuteStep: minuteStep,
    firstColumn: firstColumn,
    entryStyleOf: entryStyleOf,
    theme: theme,
    offersRepeat: offersRepeat,
    seriesHorizonDays: seriesHorizonDays,
    kindPicker: kinds.isEmpty
        ? null
        : (
            kinds: List<CalendarEntryKind<T>>.unmodifiable(kinds),
            range: range,
            draftOf: (kind, range) {
              return draftOf(kind.payload, kind.color, range);
            },
          ),
  );
}

/// Opens [CalendarEntryForm] on the stored entry [id], as
/// [showCalendarEntryCreateForm] opens it; completes with the entry the
/// store holds once Save updated it, or null where the form closed
/// without it. After a Save of an occurrence, the entry is the edited
/// occurrence: as the store holds it after the write, else as a series the
/// store holds makes it, on the store's clock, else as Save sent it. The
/// form offers Delete only where [policy] lets the entry be
/// deleted when the form opens. Does nothing and completes with null where
/// [store] does not hold [id] ([CalendarEntryReader.storedEntry]).
Future<CalendarEntry<T>?> showCalendarEntryEditForm<T>(
  BuildContext context, {
  required CalendarStore<T> store,
  required String id,
  required CalendarEntryFormDelegate<T> delegate,
  required CalendarHourLabelFormat hourLabelFormat,
  CalendarEditPolicy<T>? policy,
  ValueGetter<CalendarNow>? now,
  int minuteStep = CalendarDates.defaultSlotMinutes,
  int firstColumn = 0,
  CalendarKitEntryStyleOf<T>? entryStyleOf,
  CalendarKitThemeData? theme,
  bool offersRepeat = false,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
}) async {
  final entry = store.storedEntry(id);
  if (entry == null) {
    return null;
  }
  return _showForm<T>(
    context,
    store: store,
    entry: entry,
    delegate: delegate,
    hourLabelFormat: hourLabelFormat,
    policy: policy,
    now: now,
    minuteStep: minuteStep,
    firstColumn: firstColumn,
    entryStyleOf: entryStyleOf,
    theme: theme,
    offersRepeat: offersRepeat,
    seriesHorizonDays: seriesHorizonDays,
  );
}

/// Opens [CalendarEntryForm] read-only on the stored entry [id], as
/// [showCalendarEntryCreateForm] opens it: it shows the entry's schedule,
/// its times on [hourLabelFormat]'s clock, and its fields, takes no input
/// and has Close for its one action. Completes with null as it closes. Does
/// nothing and completes with null where [store] does not hold [id].
Future<CalendarEntry<T>?> showCalendarEntryDetails<T>(
  BuildContext context, {
  required CalendarStore<T> store,
  required String id,
  required CalendarEntryFormDelegate<T> delegate,
  required CalendarHourLabelFormat hourLabelFormat,
  ValueGetter<CalendarNow>? now,
  CalendarKitEntryStyleOf<T>? entryStyleOf,
  CalendarKitThemeData? theme,
}) async {
  final entry = store.storedEntry(id);
  if (entry == null) {
    return null;
  }
  return _showForm<T>(
    context,
    store: store,
    entry: entry,
    delegate: delegate,
    hourLabelFormat: hourLabelFormat,
    readOnly: true,
    now: now,
    entryStyleOf: entryStyleOf,
    theme: theme,
  );
}

/// Asks whether to delete an entry, in a dialog of the kit strings'
/// [CalendarKitLocalizations.deleteConfirmationTitle], Cancel and Delete,
/// whose route comes in and leaves on the [CalendarKitThemeData.dialogMotion]
/// of [theme] after the platform's animation setting, or where [theme] is
/// null of [CalendarKitTheme.of] at [context], read as the dialog opens.
/// Completes with true where Delete was pressed, false otherwise.
Future<bool> showCalendarEntryDeleteConfirmation(
  BuildContext context, {
  CalendarKitThemeData? theme,
}) {
  final resolved = theme == null
      ? CalendarKitTheme.of(context)
      : calendarKitThemeOnPlatform(context, theme);
  return _showDeleteConfirmation(context, resolved.dialogMotion);
}

/// The delete confirmation over [context], coming in and leaving on
/// [motion]; its words read in the dialog's build.
Future<bool> _showDeleteConfirmation(
  BuildContext context,
  AnimationStyle motion,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    animationStyle: motion,
    builder: (context) {
      final strings = CalendarKitLocalizations.of(context);
      return AlertDialog(
        title: Text(strings.deleteConfirmationTitle),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: Text(strings.cancelLabel),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop(true);
            },
            child: Text(strings.deleteLabel),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

/// The form's own refusal of [error] in [strings]: the hours' message at
/// the start or the end the hours refuse, the pending message for a write
/// in flight, for a refused series write that names a refused occurrence
/// [CalendarKitLocalizations.seriesRefusedMessage] of the first refused
/// occurrence's start as [materialStrings]' `formatFullDate` writes it,
/// its first problem as [CalendarEntryForm.scheduleProblemMessage] words
/// it in [strings] and [calendarStrings], or
/// [CalendarKitLocalizations.scheduleOtherProblemMessage] where it lists
/// none, and the count of the others, the refused-change message for any
/// other store exception, and null for any other error.
CalendarEntryFormRefusal? calendarKitRefusalOf(
  Object error,
  CalendarKitLocalizations strings, {
  CalendarLocalizations calendarStrings = const DefaultCalendarLocalizations(),
  MaterialLocalizations materialStrings = const DefaultMaterialLocalizations(),
}) {
  switch (error) {
    case CalendarHoursException():
      return CalendarEntryFormRefusal(
        startMessage: error.startOutside
            ? strings.scheduleOutsideHoursMessage
            : null,
        endMessage: error.endOutside
            ? strings.scheduleOutsideHoursMessage
            : null,
      );
    case CalendarWritePendingException():
      return CalendarEntryFormRefusal(message: strings.entryPendingMessage);
    case CalendarSeriesRefusedException(refused: [final first, ...]):
      final problems = first.problems;
      return CalendarEntryFormRefusal(
        message: strings.seriesRefusedMessage(
          materialStrings.formatFullDate(first.start),
          problems.isEmpty
              ? strings.scheduleOtherProblemMessage
              : CalendarEntryForm.scheduleProblemMessage(
                  problems.first,
                  strings: strings,
                  calendarStrings: calendarStrings,
                ),
          error.refused.length - 1,
        ),
      );
    case CalendarStoreException():
      return CalendarEntryFormRefusal(
        message: strings.entryWriteRefusedMessage,
      );
    default:
      return null;
  }
}

/// Hides [messenger]'s current snack bar and shows [message] in a
/// [SnackBar] that comes in and leaves on [theme]'s
/// [CalendarKitThemeData.surfaceMotion], or on the snack bar's own motion
/// where that motion has no duration.
void showCalendarKitSnackBar(
  ScaffoldMessengerState messenger,
  String message,
  CalendarKitThemeData theme,
) {
  final surface = theme.surfaceMotion;
  // ScaffoldMessengerState.showSnackBar replaces the animation controller
  // it holds, which always has a duration, when given a style of another
  // duration, and the replacement strands the snack bar that
  // hideCurrentSnackBar is hiding. A style of no duration stands for the
  // snack bar's own motion, so none is passed for it.
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message)),
      snackBarAnimationStyle: surface.duration == null ? null : surface,
    );
}

/// Shows on [messenger], through [showCalendarKitSnackBar] on [theme], why
/// a write failed with [error]: [wordingOf]'s text, else the message of the
/// form's own refusal of [error] in [strings], [calendarStrings] and
/// [materialStrings] ([calendarKitRefusalOf]), else [fallback]. Where
/// [wordingOf] throws, it shows [fallback] and lets that throw go on.
void showCalendarKitWriteFailure(
  ScaffoldMessengerState messenger, {
  required Object error,
  required String? Function(Object error) wordingOf,
  required CalendarKitLocalizations strings,
  required String fallback,
  required CalendarKitThemeData theme,
  CalendarLocalizations calendarStrings = const DefaultCalendarLocalizations(),
  MaterialLocalizations materialStrings = const DefaultMaterialLocalizations(),
}) {
  String? text;
  try {
    text =
        wordingOf(error) ??
        calendarKitRefusalOf(
          error,
          strings,
          calendarStrings: calendarStrings,
          materialStrings: materialStrings,
        )?.message;
  } finally {
    showCalendarKitSnackBar(messenger, text ?? fallback, theme);
  }
}

/// What a create's sheet opens on before its form: the [kinds] its picker
/// offers over [range], and the draft of a kind over a range that a pick
/// opens the form on, [draftOf].
typedef _KindPicker<T> = ({
  List<CalendarEntryKind<T>> kinds,
  CalendarCreateRange range,
  CalendarEntry<T> Function(
    CalendarEntryKind<T> kind,
    CalendarCreateRange range,
  )
  draftOf,
});

/// Shows the form on [entry] in a modal bottom sheet, as
/// [showCalendarEntryCreateForm] gives it, or where [kindPicker] is given
/// its picker first, whose pick gives the form its entry in place of
/// [entry].
Future<CalendarEntry<T>?> _showForm<T>(
  BuildContext context, {
  required CalendarStore<T> store,
  required CalendarEntry<T> entry,
  required CalendarEntryFormDelegate<T> delegate,
  required CalendarHourLabelFormat hourLabelFormat,
  bool readOnly = false,
  CalendarEditPolicy<T>? policy,
  ValueGetter<CalendarNow>? now,
  int minuteStep = CalendarDates.defaultSlotMinutes,
  int firstColumn = 0,
  CalendarKitEntryStyleOf<T>? entryStyleOf,
  CalendarKitThemeData? theme,
  bool offersRepeat = false,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  _KindPicker<T>? kindPicker,
}) {
  final resolved = theme == null
      ? CalendarKitTheme.of(context)
      : calendarKitThemeOnPlatform(context, theme);
  // The barrier does not close the sheet. Cancel, Save, Delete, a drag down
  // and the back gesture do, the last through the form's PopScope; a drag
  // closes it through the sheet's onClosing, which no PopScope stops, so
  // the form claims vertical drags while a save is in flight.
  return showModalBottomSheet<CalendarEntry<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    sheetAnimationStyle: resolved.surfaceMotion,
    builder: (context) {
      Widget formOf(
        CalendarEntry<T> entry, {
        Key? key,
        ValueChanged<CalendarSchedule>? onBack,
      }) {
        return CalendarEntryForm<T>(
          key: key,
          store: store,
          entry: entry,
          delegate: delegate,
          hourLabelFormat: hourLabelFormat,
          readOnly: readOnly,
          policy: policy,
          now: now,
          minuteStep: minuteStep,
          firstColumn: firstColumn,
          entryStyleOf: entryStyleOf,
          onBack: onBack,
          offersRepeat: offersRepeat,
          seriesHorizonDays: seriesHorizonDays,
        );
      }

      final Widget sheet = kindPicker == null
          ? formOf(entry)
          : _CreateFlow<T>(
              store: store,
              kinds: kindPicker.kinds,
              range: kindPicker.range,
              hourLabelFormat: hourLabelFormat,
              formOf: (kind, range, onBack) {
                return formOf(
                  kindPicker.draftOf(kind, range),
                  key: ObjectKey(kind),
                  onBack: onBack,
                );
              },
            );
      if (theme == null) {
        return sheet;
      }
      return CalendarKitTheme(data: theme, child: sheet);
    },
  );
}

/// A create's sheet that opens on a picker of [kinds] over [range], and on
/// a pick of one shows the form [formOf] gives for it over the picker's
/// times, whose Back calls the callback it is given, as
/// [showCalendarEntryCreateForm] gives them; the form's schedule is read on
/// [store]'s clock.
class _CreateFlow<T> extends StatefulWidget {
  const _CreateFlow({
    required this.store,
    required this.kinds,
    required this.range,
    required this.hourLabelFormat,
    required this.formOf,
  });

  final CalendarStore<T> store;
  final List<CalendarEntryKind<T>> kinds;
  final CalendarCreateRange range;
  final CalendarHourLabelFormat hourLabelFormat;
  final Widget Function(
    CalendarEntryKind<T> kind,
    CalendarCreateRange range,
    ValueChanged<CalendarSchedule> onBack,
  )
  formOf;

  @override
  State<_CreateFlow<T>> createState() {
    return _CreateFlowState<T>();
  }
}

class _CreateFlowState<T> extends State<_CreateFlow<T>>
    with SingleTickerProviderStateMixin {
  /// The switch from the picker to the form, over the kit theme's standard
  /// motion, and back: 0 shows the picker, 1 the form.
  late final AnimationController _switch = AnimationController(vsync: this)
    ..addStatusListener(_switchEnded);

  /// The picker fades out over the switch's first part and the form fades
  /// in over the rest, so the two never show over each other at once; run
  /// back, the form fades out first.
  late final CurvedAnimation _pickerFade = CurvedAnimation(
    parent: _switch,
    curve: const Interval(0.0, _fadeOutEnd),
  );
  late final Animation<double> _pickerOpacity = ReverseAnimation(_pickerFade);
  late final CurvedAnimation _formOpacity = CurvedAnimation(
    parent: _switch,
    curve: const Interval(_fadeOutEnd, 1.0),
  );

  /// The part of the switch the picker fades out over.
  static const double _fadeOutEnd = 0.35;

  /// The form of the kind picked, made once at the pick; null while the
  /// picker shows.
  Widget? _form;

  /// The times the picker shows and the next pick's draft takes: the
  /// range's, then those of each form Back left.
  late CalendarCreateRange _range = widget.range;

  /// Whether the form is leaving for the picker, from Back until the
  /// switch has run back.
  bool _backing = false;

  /// Whether the leaving form no longer sets the box's height, which then
  /// shrinks to the picker's; false for the frame after Back, in which the
  /// box first takes the form's height.
  bool _formLeaves = false;

  /// The form's height as Back was tapped, which it keeps as it leaves.
  double _leavingHeight = 0.0;

  /// Keeps the form's state as the sheet drops the switch's widgets around
  /// it once the switch ends.
  final GlobalKey _formKey = GlobalKey(debugLabel: "create form");

  /// The size motion's duration and curve, resolved in
  /// [didChangeDependencies].
  late Duration _duration;
  late Curve _curve;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = CalendarKitTheme.of(context);
    final standard = theme.standardMotion;
    _duration = standard.duration!;
    _curve = standard.curve!;
    _formOpacity
      ..curve = Interval(_fadeOutEnd, 1.0, curve: _curve)
      ..reverseCurve = Interval(
        _fadeOutEnd,
        1.0,
        curve: theme.standardReverseCurve,
      );
    retimeCalendarKitMotion(_switch, _duration);
  }

  @override
  void dispose() {
    _pickerFade.dispose();
    _formOpacity.dispose();
    _switch.dispose();
    super.dispose();
  }

  void _pick(CalendarEntryKind<T> kind) {
    if (_form != null) {
      return;
    }
    setState(() {
      _form = widget.formOf(kind, _range, _back);
    });
    _switch.forward();
  }

  /// Drops the form for the picker, which then shows [schedule]'s times
  /// where the store's clock reads them with an end after the start.
  void _back(CalendarSchedule schedule) {
    if (_form == null || _backing) {
      return;
    }
    final times = schedule.timesOn(widget.store.zone);
    final range = times != null && times.end.isAfter(times.start)
        ? CalendarCreateRange(
            start: times.start,
            end: times.end,
            isAllDay: schedule.isAllDay,
          )
        : _range;
    FocusScope.of(context).unfocus();
    if (_duration == Duration.zero) {
      _switch.value = 0.0;
      setState(() {
        _range = range;
        _form = null;
      });
      return;
    }
    _leavingHeight = _formKey.currentContext!.size!.height;
    setState(() {
      _range = range;
      _backing = true;
    });
    // An AnimatedSize takes its first size at once, so the box first lays
    // out around the form for a frame; the form stops setting its height
    // after it, and the box then shrinks to the picker's on its motion.
    SchedulerBinding.instance.addPostFrameCallback((timeStamp) {
      if (!mounted || !_backing) {
        return;
      }
      setState(() {
        _formLeaves = true;
      });
      _switch.reverse();
    });
  }

  void _switchEnded(AnimationStatus status) {
    if (!mounted) {
      return;
    }
    if (status.isCompleted) {
      setState(() {});
    } else if (status.isDismissed && _backing) {
      setState(() {
        _form = null;
        _backing = false;
        _formLeaves = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final made = _form;
    final form = made == null ? null : KeyedSubtree(key: _formKey, child: made);
    final picker = _KindPickerPage<T>(
      key: formKindPickerKey,
      kinds: widget.kinds,
      range: _range,
      hourLabelFormat: widget.hourLabelFormat,
      onPicked: _pick,
    );
    if (_duration == Duration.zero) {
      return form ?? picker;
    }
    if (form != null && _switch.isCompleted && !_backing) {
      return form;
    }
    // The sheet lies along the screen's bottom, so both pages align to its
    // top and the box, laid out around the picker from the start, grows
    // upward from the picker's height to the form's as the picker fades
    // out and then the form fades in. Once the switch ends the sheet builds
    // the form alone, which its key moves out of the box, so no later
    // change of the form's height runs the box's motion. A leaving form
    // keeps its height over the picker's, unclipped by the stack, and the
    // box clips it as it shrinks.
    final leaves = _formLeaves;
    return AnimatedSize(
      duration: _duration,
      curve: _curve,
      alignment: Alignment.topCenter,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: <Widget>[
          IgnorePointer(
            ignoring: form != null,
            child: FadeTransition(opacity: _pickerOpacity, child: picker),
          ),
          // The form takes no tap while it comes in or leaves, so no tap
          // lands on it while it cannot be wholly seen.
          if (form != null)
            Positioned(
              top: leaves ? 0.0 : null,
              left: leaves ? 0.0 : null,
              right: leaves ? 0.0 : null,
              height: leaves ? _leavingHeight : null,
              child: IgnorePointer(
                child: FadeTransition(opacity: _formOpacity, child: form),
              ),
            ),
        ],
      ),
    );
  }
}

/// A create's kind picker: the [CalendarKitLocalizations.newEntryHeading]
/// over [range]'s days and times on [hourLabelFormat]'s clock, a row for
/// each of [kinds], whose tap calls [onPicked] with it, and Cancel.
class _KindPickerPage<T> extends StatelessWidget {
  const _KindPickerPage({
    super.key,
    required this.kinds,
    required this.range,
    required this.hourLabelFormat,
    required this.onPicked,
  });

  final List<CalendarEntryKind<T>> kinds;
  final CalendarCreateRange range;
  final CalendarHourLabelFormat hourLabelFormat;
  final ValueChanged<CalendarEntryKind<T>> onPicked;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final strings = CalendarKitLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final when = calendarScheduleSummaryOf(
      CalendarSchedule.of(range.start, range.end, isAllDay: range.isAllDay),
      MaterialLocalizations.of(context),
      CalendarLocalizations.of(context),
      strings,
      hourLabelFormat,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 20.0, bottom: 12.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Text(
              strings.newEntryHeading,
              style: TextStyle(
                fontSize: 20.0,
                fontWeight: FontWeight.w600,
                color: theme.text,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24.0, 4.0, 24.0, 0.0),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.access_time_rounded,
                  size: 16.0,
                  color: theme.textSecondary,
                ),
                const SizedBox(width: 6.0),
                Expanded(
                  child: Text(
                    when,
                    style: (textTheme.bodyMedium ?? const TextStyle()).copyWith(
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24.0, 16.0, 24.0, 8.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final (index, kind) in kinds.indexed) ...<Widget>[
                    if (index > 0) const SizedBox(height: 8.0),
                    _KindRow(
                      key: formKindKey(index),
                      kind: kind,
                      theme: theme,
                      textTheme: textTheme,
                      onTap: () {
                        onPicked(kind);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: Text(strings.cancelLabel),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The kind picker's row of [kind]: a rounded box of [theme]'s surface
/// colour and field outline, holding the kind's icon in a badge of its
/// colour, its label over its description, and a chevron, which a screen
/// reader hears as one button.
class _KindRow<T> extends StatelessWidget {
  const _KindRow({
    super.key,
    required this.kind,
    required this.theme,
    required this.textTheme,
    required this.onTap,
  });

  final CalendarEntryKind<T> kind;
  final CalendarKitThemeData theme;
  final TextTheme textTheme;
  final VoidCallback onTap;

  static const BorderRadius _corners = BorderRadius.all(Radius.circular(12.0));

  /// The opacity of the kind's colour in the badge behind its icon.
  static const double _badgeOpacity = 0.14;

  @override
  Widget build(BuildContext context) {
    final description = kind.description;
    final icon = kind.icon;
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: theme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: _corners,
          side: BorderSide(color: theme.fieldOutline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12.0,
              vertical: 12.0,
            ),
            child: Row(
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: kind.color.withValues(
                      alpha: kind.color.a * _badgeOpacity,
                    ),
                    borderRadius: const BorderRadius.all(Radius.circular(10.0)),
                  ),
                  child: SizedBox.square(
                    dimension: 40.0,
                    child: icon == null
                        ? null
                        : Icon(icon, size: 22.0, color: kind.color),
                  ),
                ),
                const SizedBox(width: 14.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        kind.label,
                        style: (textTheme.titleSmall ?? const TextStyle())
                            .copyWith(
                              color: theme.text,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      if (description != null) ...<Widget>[
                        const SizedBox(height: 2.0),
                        Text(
                          description,
                          style: (textTheme.bodySmall ?? const TextStyle())
                              .copyWith(color: theme.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8.0),
                Icon(Icons.chevron_right, color: theme.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The length of the times an all-day entry takes when All day is turned
/// off: an hour.
const int _timedLengthMinutes = 60;

/// The device's clock, read once: its one time both the time and the day
/// of a [CalendarNow].
CalendarNow _clockNow() {
  final time = DateTime.now();
  return CalendarNow(time: time, today: time);
}

/// An entry's form, for a route that bounds its height, as a modal bottom
/// sheet does: a heading ([CalendarScheduleHeading]) over a scrolling page
/// of the schedule editor ([CalendarScheduleEditor]), the overlap notice
/// ([CalendarScheduleOverlapNotice]) while the schedule overlaps other
/// entries, and the entry's kind, title and fields, which [delegate]'s
/// [CalendarEntryFormFields] give; once the page has scrolled the Start row
/// wholly out of view, a summary of the schedule
/// ([CalendarScheduleSummary]) grows in under the heading. The heading
/// names the kind of [CalendarEntryFormFields.kindLabel]: a draft's
/// [CalendarKitLocalizations.newEntryHeadingOf] it, a stored entry's
/// [CalendarKitLocalizations.editEntryHeading] and, where the form only
/// shows the entry, [CalendarKitLocalizations.entryDetailsHeading]. The
/// title shows under its label as the editor's rows do
/// ([CalendarLabeledFormField]),
/// and the text fields and dropdowns of the kind, title and fields draw
/// their boxes as those rows do
/// ([CalendarLabeledFormField.decorationThemeOf] of the kit theme).
///
/// [entry] is a draft where its id is null, which Save creates, and a
/// stored entry otherwise, which Save updates and Delete deletes, or which
/// the form only shows where [readOnly]. The form checks the schedule
/// ([CalendarScheduleCheck]) under rules of [policy], a null one
/// [UnrestrictedEditPolicy], and [minuteStep], each as they are when it
/// opens, and of the store's hours as they are at each check, at the time
/// [now] reads, a null one the device's clock
/// read once per call, booking the resources ([CalendarEntry.resources])
/// of [entry] as the store holds it, or of [entry] itself for a draft or
/// one the store holds no longer, and reading the entries booked on them
/// through the store; it checks again at each edit, at each change of the
/// store that moves the entries over the schedule's days, the store's zone,
/// its hours or whether a day the last check named unread is read or its
/// read failed, or at every change of the store where the policy holds
/// booking rules beside the overlap rule
/// ([CalendarEditRules.otherBookingRules]), at the start of each minute,
/// after a refused write and at a change of the entry's kind. The
/// start's and the end's messages follow
/// the check from the opening ([scheduleMessagesOf], then
/// [CalendarEntryFormFields.scheduleMessagesOf]), but for the days it
/// names unread ([CalendarScheduleUnreadDays]); a refused overlap shows
/// in the notice. After a frame whose check names days the store has not
/// read, the form reads them (`CalendarEntryReader.prefetch`), and none
/// whose read failed. Save sends nothing while the title is blank, the
/// fields' [CalendarEntryFormFields.validate] names a problem, or a check
/// made then names one other than days unread; after a failed Save the
/// title's and the fields' messages show too, following the edits, and the
/// page scrolls the first field with a message, or the notice of a refused
/// overlap, into view over the kit theme's
/// [CalendarKitThemeData.standardMotion], which gives its focus node the
/// focus. Where the check names days unread that the store is still to
/// read, Save reads them and waits for them, busy, its controls locked,
/// then checks again, over the store and its zone as they then are; where
/// a read of one of them failed, or the store has read each, it sends
/// nothing and says [CalendarKitLocalizations.scheduleUncheckedMessage],
/// with a Retry ([CalendarLocalizations.retry]) that reads them again
/// (`CalendarEntryReader.retry`). The form asks the store to read only
/// after a frame, in a Save and in the Retry, never in a build.
///
/// A Save writes `CalendarStore.create` for a draft,
/// `CalendarStore.createSeries` for a draft given a repeat, and
/// `CalendarStore.update` for an entry that is no occurrence; for an
/// occurrence it asks which occurrences the change reaches
/// ([showCalendarEditScopeChoice]'s choice), offering the scopes the
/// store's options query (`CalendarStore.occurrenceEditOptions`) answers
/// for the entry it would send, and writes
/// `CalendarStore.updateOccurrences`. It pops the form's route with the
/// entry the store answers: for a series it created, its first occurrence,
/// and after an occurrence's Save, the edited occurrence; each as the store
/// holds it after the write, else as a series the store holds makes it, on
/// the store's clock, else as Save sent it. Fields the form left as they
/// were when it opened, and the resources, which it never edits, a Save of
/// a stored entry takes from the entry as the store then holds it, an
/// occurrence's from the occurrence the store then shows. A
/// write the store refuses shows [delegate]'s
/// [CalendarEntryFormDelegate.refusalOf] messages, or the form's own for a
/// `CalendarStoreException`; for any other error the form says the entry
/// was not saved ([CalendarKitLocalizations.saveFailedMessage]), takes
/// input again, and lets the error go on to the zone the Save ran in.
/// Delete asks first ([showCalendarEntryDeleteConfirmation]'s dialog, on the
/// kit theme's [CalendarKitThemeData.dialogMotion]), then pops the route
/// and deletes; an occurrence's Delete asks the same choice in place of the
/// confirmation, offering the scopes the store's options query
/// (`CalendarStore.occurrenceDeleteOptions`) answers, and deletes through
/// `CalendarStore.deleteOccurrences` from the store the form holds when
/// Delete is pressed. A
/// failed delete says so in a snack bar on the kit theme's
/// [CalendarKitThemeData.surfaceMotion].
///
/// A draft's form over a store that allows series
/// (`CalendarStore.allowsSeries`) shows a [CalendarRepeatField] where
/// [offersRepeat], and Save creates a series where it is given a repeat.
/// An occurrence's form shows in the field, while the store holds the
/// series, the repeat the store's options query
/// (`CalendarStore.occurrenceEditOptions`) answers from the occurrence on
/// for the schedule, or the series' own where it answers none, read-only
/// unless [offersRepeat]; the field takes input where the form offers a
/// repeat, is not read-only, the store holds the series and shows the
/// occurrence, and the answer lets the rule change
/// (`CalendarOccurrenceEditOptions.mayChangeRule`). The form asks again
/// only where the answer may have changed: at a change of the store, of
/// the schedule or of the minute, or where it takes another store or a
/// clock reading another minute. A repeat changed there is written from
/// this occurrence on under the scope the Save picks.
///
/// The form reads [entry], [readOnly], [delegate] and [policy] once, as it
/// opens, as a `FormField` reads its initial value, and the store, [now]
/// and the rest at each use; it checks again against a new store, so a host
/// gives the form a new key to open another entry. Its words come from
/// [CalendarKitLocalizations] and [CalendarLocalizations], and its colours
/// and motions from [CalendarKitTheme.of].
class CalendarEntryForm<T> extends StatefulWidget {
  /// The form of [entry] over [store], its fields made by [delegate].
  const CalendarEntryForm({
    super.key,
    required this.store,
    required this.entry,
    required this.delegate,
    required this.hourLabelFormat,
    this.readOnly = false,
    this.policy,
    this.now,
    this.minuteStep = CalendarDates.defaultSlotMinutes,
    this.firstColumn = 0,
    this.entryStyleOf,
    this.onBack,
    this.offersRepeat = false,
    this.seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  }) : assert(seriesHorizonDays >= 1);

  /// The store the form checks the schedule against and writes to.
  final CalendarStore<T> store;

  /// The entry the form opens on: a draft where its id is null.
  final CalendarEntry<T> entry;

  /// What makes the form's fields and words its refused writes.
  final CalendarEntryFormDelegate<T> delegate;

  /// The clock the schedule's heading, summary and editor write times on.
  final CalendarHourLabelFormat hourLabelFormat;

  /// Whether every control takes no input and Close is the one action.
  final bool readOnly;

  /// The edit policy the schedule's check asks, and which decides whether
  /// the form offers Delete; null for [UnrestrictedEditPolicy].
  final CalendarEditPolicy<T>? policy;

  /// The time the policy is asked at, read at each ask; null for the
  /// device's clock.
  final ValueGetter<CalendarNow>? now;

  /// The step of the time pickers' times, and the slot length of the
  /// schedule's rules.
  final int minuteStep;

  /// The weekday column the day pickers' weeks start on, 0 for Monday to 6
  /// for Sunday.
  final int firstColumn;

  /// The style of each card of the overlap notice; null for the notice's
  /// own.
  final CalendarKitEntryStyleOf<T>? entryStyleOf;

  /// Where non-null, the action beside Save reads
  /// [CalendarKitLocalizations.backLabel] in place of Cancel, and a tap on
  /// it calls this with the schedule the form holds, which may name a time
  /// its store's clock skips or an end not after its start, and leaves the
  /// route open; unused where the form is [readOnly]. Null by default.
  final ValueChanged<CalendarSchedule>? onBack;

  /// Whether a draft's form over a store that allows series shows the
  /// repeat field, and whether an occurrence's field may take input. False
  /// by default.
  final bool offersRepeat;

  /// The days the series writes are checked over, at least 1; by default
  /// [CalendarSeriesRules.defaultHorizonDays]. In a release build, a
  /// smaller value fails the series write with the [ArgumentError] that
  /// [CalendarSeriesRules] throws.
  final int seriesHorizonDays;

  /// The form's message for [problem], in [strings] and, for the All day
  /// word, [calendarStrings]: each problem the scheduling module names has
  /// its member of [CalendarKitLocalizations], a skipped start or end
  /// [CalendarKitLocalizations.scheduleSkippedMessage], a refused overlap
  /// [CalendarKitLocalizations.scheduleOverlapRefusedMessage] of the other
  /// entry's title, too many days
  /// [CalendarKitLocalizations.scheduleTooManyDaysMessage] of [dayLimit],
  /// a booking rule's buffer
  /// [CalendarKitLocalizations.scheduleBufferRefusedMessage] of the other
  /// entry's title, a booking rule's capacity
  /// [CalendarKitLocalizations.scheduleCapacityRefusedMessage] of that
  /// capacity, a booking rule's range over days the store has not read or
  /// whose availability it does not know
  /// [CalendarKitLocalizations.scheduleUnreadDaysMessage], an unavailable
  /// resource [CalendarKitLocalizations.scheduleUnavailableMessage], a
  /// closed calendar [CalendarKitLocalizations.scheduleClosedMessage], a
  /// start inside a booking window's notice
  /// [CalendarKitLocalizations.scheduleTooSoonMessage] of the notice's
  /// minutes, a start past its horizon
  /// [CalendarKitLocalizations.scheduleTooFarMessage] of the horizon's
  /// days, and any other problem
  /// [CalendarKitLocalizations.scheduleOtherProblemMessage].
  static String scheduleProblemMessage(
    CalendarScheduleProblem problem, {
    CalendarKitLocalizations strings = const DefaultCalendarKitLocalizations(),
    CalendarLocalizations calendarStrings =
        const DefaultCalendarLocalizations(),
    int? dayLimit,
  }) {
    switch (problem) {
      case CalendarScheduleEndNotAfterStart():
        return strings.scheduleEndNotAfterStartMessage;
      case CalendarScheduleTooManyDays():
        return strings.scheduleTooManyDaysMessage(dayLimit);
      case CalendarScheduleSpansDays():
        return strings.scheduleSpansDaysMessage;
      case CalendarScheduleAllDayNotAllowed():
        return strings.scheduleAllDayNotAllowedMessage;
      case CalendarScheduleStartSkipped():
      case CalendarScheduleEndSkipped():
        return strings.scheduleSkippedMessage;
      case CalendarScheduleOutsideHours():
        return strings.scheduleOutsideHoursMessage;
      case CalendarSchedulePastDay():
        return strings.schedulePastDayMessage;
      case CalendarScheduleBeforeEarliest():
        return strings.scheduleBeforeEarliestMessage;
      case CalendarScheduleLocked():
        return strings.scheduleLockedMessage;
      case CalendarScheduleStartKept():
        return strings.scheduleStartKeptMessage;
      case CalendarScheduleKindKept():
        return strings.scheduleKindKeptMessage(calendarStrings.allDay);
      case CalendarScheduleEndInPast():
        return strings.scheduleEndInPastMessage;
      case CalendarScheduleOverlapRefused(:final other):
        return strings.scheduleOverlapRefusedMessage(other.title);
      case CalendarScheduleRefused():
        return strings.scheduleRefusedMessage;
      case CalendarScheduleBufferRefused(:final other):
        return strings.scheduleBufferRefusedMessage(other.title);
      case CalendarScheduleCapacityRefused(:final capacity):
        return strings.scheduleCapacityRefusedMessage(capacity);
      case CalendarScheduleUnreadDays():
        return strings.scheduleUnreadDaysMessage;
      case CalendarScheduleUnavailable():
        return strings.scheduleUnavailableMessage;
      case CalendarScheduleClosed():
        return strings.scheduleClosedMessage;
      case CalendarScheduleTooSoon(:final notice):
        return strings.scheduleTooSoonMessage(notice.inMinutes);
      case CalendarScheduleTooFar(:final horizonDays):
        return strings.scheduleTooFarMessage(horizonDays);
      default:
        return strings.scheduleOtherProblemMessage;
    }
  }

  /// The form's messages for [problems], keyed `start` or `end` as the
  /// schedule editor's errors are ([CalendarScheduleProblem.atEnd]), the
  /// first problem of each key giving its message
  /// ([scheduleProblemMessage], of [strings], [calendarStrings] and
  /// [dayLimit]). A refused overlap ([CalendarScheduleOverlapRefused]) gives
  /// none: the overlap notice states it.
  static Map<String, String> scheduleMessagesOf(
    Iterable<CalendarScheduleProblem> problems, {
    CalendarKitLocalizations strings = const DefaultCalendarKitLocalizations(),
    CalendarLocalizations calendarStrings =
        const DefaultCalendarLocalizations(),
    int? dayLimit,
  }) {
    final messages = <String, String>{};
    for (final problem in problems) {
      if (problem is CalendarScheduleOverlapRefused) {
        continue;
      }
      messages.putIfAbsent(problem.atEnd ? "end" : "start", () {
        return scheduleProblemMessage(
          problem,
          strings: strings,
          calendarStrings: calendarStrings,
          dayLimit: dayLimit,
        );
      });
    }
    return messages;
  }

  @override
  State<CalendarEntryForm<T>> createState() {
    return _CalendarEntryFormState<T>();
  }
}

class _CalendarEntryFormState<T> extends State<CalendarEntryForm<T>> {
  /// What the form read of its widget as it opened.
  late final CalendarEntry<T> _entry;
  late final bool _readOnly;
  late final CalendarEntryFormDelegate<T> _delegate;
  late final CalendarEditPolicy<T> _policy;

  late final CalendarEntryFormSession<T> _session;

  /// The fields [_delegate] made, in the first [didChangeDependencies].
  CalendarEntryFormFields<T>? _madeFields;

  CalendarEntryFormFields<T> get _fields {
    return _madeFields!;
  }

  /// The kit theme, the kit strings and the calendar's strings, resolved in
  /// each [didChangeDependencies].
  late CalendarKitThemeData _theme;
  late CalendarKitLocalizations _strings;
  late CalendarLocalizations _calendarStrings;
  late MaterialLocalizations _materialStrings;

  late final TextEditingController _title;

  /// The series of the occurrence the form opened on, as the store holds
  /// it; null for an entry that is no occurrence, or where the store holds
  /// the series no longer. Set with [_shown] by [_takeSeries].
  CalendarSeries<T>? _series;

  /// The occurrence as the store shows it, read with [_series].
  CalendarEntry<T>? _shown;

  /// The entry as the store holds it now: an occurrence's as read with its
  /// series ([_shown]), and any other stored entry's as the store answers
  /// it ([CalendarEntryReader.storedEntry]); null for a draft, and where
  /// the store holds the entry no longer.
  CalendarEntry<T>? _held() {
    if (_isDraft) {
      return null;
    }
    if (_entry.occurrenceKey != null) {
      return _shown;
    }
    return widget.store.storedEntry(_entry.id!);
  }

  /// The answer of the store's options query
  /// (`CalendarStore.occurrenceEditOptions`) that an occurrence's build
  /// asked for the schedule ([_heldOptions]), null included, with the time
  /// it was asked at; null where the form holds none. Dropped wherever an
  /// input of the answer may change: at each store notification
  /// ([_storeChanged]), a store taken or a clock reading another minute or
  /// today ([didUpdateWidget]), a schedule change ([_scheduleChanged]) and
  /// the minute's turn ([_minuteTurned]); the next build that shows the
  /// field asks again, unless a send is in flight. So a build that changes
  /// none of them asks nothing.
  ({CalendarOccurrenceEditOptions? answer, CalendarNow at})? _options;

  /// The answer the last build of an occurrence's field showed, which a
  /// build while a send is in flight shows again in place of asking: the
  /// send's own write notifies before it completes, and the field keeps
  /// its face until the send ends, as the series it shows does
  /// ([_storeChanged]).
  CalendarOccurrenceEditOptions? _shownAnswer;

  /// The repeat the user picked: on a draft, null for none; on an
  /// occurrence, null while untouched.
  CalendarRepeat? _repeat;

  /// The start day [_repeat] was made for.
  late DateTime _repeatAnchor;

  late CalendarSchedule _schedule = _openingSchedule();

  /// The entry's schedule. An all-day entry has no times of its own for
  /// [CalendarSchedule.withAllDay] off to restore, so it keeps, as its
  /// timed ones, the first hour of the store's hours on its start day that
  /// no shown entry shares, or the first hour where each is shared, as
  /// [CalendarEditRules.firstSlot] finds them in the order of their
  /// instants, the second pass of a stretch the day's clock repeats after
  /// the first ([CalendarEditRules.firstSlot]'s `throughSecondPass`); and
  /// its first day's 00:00 to its last day's 24:00 where the start day
  /// leaves no hour. The first search books the entry's resources, reads
  /// the entries booked on them through the store and passes over an hour
  /// the policy's booking rules refuse; the search for the first hour where
  /// each is shared asks nothing of them.
  CalendarSchedule _openingSchedule() {
    final entry = _entry;
    final schedule = CalendarSchedule.of(
      entry.start,
      entry.end,
      isAllDay: entry.isAllDay,
    );
    if (!entry.isAllDay) {
      return schedule;
    }
    final day = schedule.startDay;
    final now = _now();
    final start = _rules.earliestStartOn(day, now);
    final shown = widget.store.entriesOn(day).map((shown) {
      return shown.entry;
    });
    final slot =
        _rules.firstSlot(
          start,
          clearOf: shown,
          lengthMinutes: _timedLengthMinutes,
          throughSecondPass: true,
          resources: (_held() ?? entry).resources,
          booked: widget.store,
          now: now,
        ) ??
        _rules.firstSlot(
          start,
          lengthMinutes: _timedLengthMinutes,
          throughSecondPass: true,
        );
    if (slot == null) {
      return schedule;
    }
    return CalendarSchedule.of(
      slot.start,
      slot.end,
      isAllDay: false,
    ).withEndDay(schedule.endDay).withAllDay(true);
  }

  /// The rules the schedule is checked under: the policy and the slot
  /// length the form opened with, and the store's hours as they are now,
  /// the hours the schedule editor shows and the store's writes are held
  /// to; made again only where the store's hours differ from the last
  /// rules'.
  CalendarEditRules<T> get _rules {
    final hours = widget.store.hours;
    final made = _madeRules;
    if (made != null && made.hours == hours) {
      return made;
    }
    return _madeRules = CalendarEditRules<T>(
      policy: _policy,
      hours: hours,
      slotMinutes: made?.slotMinutes ?? widget.minuteStep,
    );
  }

  CalendarEditRules<T>? _madeRules;

  /// Whether the form offers Delete: of a stored entry the policy, when the
  /// form opened, let be deleted, where the form is not read-only.
  late final bool _deletable =
      !_isDraft && !_readOnly && _policy.mayDelete(_entry, _now());

  /// The keys of the fields [CalendarEntryFormSession.field] wrapped, by
  /// id, which [_revealFirstError] scrolls into view; dropped at a change
  /// of the entry's kind.
  final Map<Object, GlobalKey> _fieldKeys = <Object, GlobalKey>{};

  /// The ids [CalendarEntryFormSession.field] wrapped in this build, in
  /// their order, and the focus node each was given.
  final List<Object> _fieldOrder = <Object>[];
  final Map<Object, FocusNode?> _fieldFocus = <Object, FocusNode?>{};

  /// Whether the build runs [CalendarEntryFormFields.buildFields], the one
  /// call inside which [CalendarEntryFormSession.field] may be called.
  bool _buildingFields = false;

  final GlobalKey<CalendarScheduleEditorState<T>> _sectionKey =
      GlobalKey<CalendarScheduleEditorState<T>>();

  /// Whether the schedule's summary shows under the heading: once the
  /// Start row has scrolled wholly out of the page's view.
  bool _summaryShown = false;

  /// Whether a [_placeSummary] waits for the end of a frame.
  bool _summaryQueued = false;

  /// The controller of the page's scroll view, whose offset the summary
  /// moves as it comes and goes.
  final ScrollController _page = ScrollController();
  final GlobalKey _noticeKey = GlobalKey(debugLabel: "Overlap notice");
  final GlobalKey _titleKey = GlobalKey(debugLabel: "Title");
  final FocusNode _titleFocus = FocusNode(debugLabel: "Title");

  /// The schedule's check, which the summary and the editor read: made in
  /// the first [didChangeDependencies] and again by [_recheck] only.
  late CalendarScheduleCheck<T> _scheduleCheck;

  /// What [_checkNow] read of the store for its last check: the entries it
  /// gave the check as its others, and the store's zone and hours, which
  /// the form's build reads.
  List<CalendarEntry<T>> _checkedOthers = const [];
  Location? _checkedZone;
  CalendarDayHours? _checkedHours;

  /// The runs of days the last check named unread ([_runsOf]), each with
  /// its status in the store as [_checkNow] read it; replaced at each
  /// check, never changed in place.
  List<({DateTime first, DateTime last, CalendarLoadStatus status})>
  _checkedRuns =
      const <({DateTime first, DateTime last, CalendarLoadStatus status})>[];

  /// Whether a read of the loading runs after the frame is queued
  /// ([_queueReads]).
  bool _readsQueued = false;

  /// A Save's wait on the reads of its check's runs, every one loading as
  /// it began, on the store's zone of then; completed and cleared by
  /// [_endReadWait].
  ({
    Completer<void> done,
    Location? zone,
    List<({DateTime first, DateTime last})> runs,
  })?
  _readWait;

  /// The runs a Save found failed or read, which the Retry after
  /// [CalendarKitLocalizations.scheduleUncheckedMessage] reads again; null
  /// while that message does not show.
  List<({DateTime first, DateTime last})>? _retryRuns;

  /// The schedule's messages of [_scheduleCheck], made at the first read
  /// after each [_recheck], [CalendarEntryFormSession.changed] and
  /// [didChangeDependencies].
  Map<String, String>? _liveMessages;

  /// Whether a Save failed, by a failed validation or a refused send, so
  /// that the title's and the fields' messages show, following the edits.
  bool _saveFailed = false;

  /// A refused send's messages of the title, the start, the end and each
  /// field by its id, each shown until an edit changes what it reads.
  /// [_fieldRefusals] is replaced, never changed in place.
  String? _titleRefusal;
  String? _startRefusal;
  String? _endRefusal;
  Map<Object, String> _fieldRefusals = const <Object, String>{};

  /// A failure that names no field: an overlap, the network, a lock.
  String? _message;

  bool _saving = false;

  /// Fires at the start of the next minute, for [_minuteTurned].
  Timer? _minuteTimer;

  /// Whether the controls take no input: while the form saves, and always
  /// when it is read-only.
  bool get _locked {
    return _saving || _readOnly;
  }

  bool get _isDraft {
    return _entry.id == null;
  }

  CalendarNow _now() {
    return (widget.now ?? _clockNow)();
  }

  @override
  void initState() {
    super.initState();
    _entry = widget.entry;
    _readOnly = widget.readOnly;
    _delegate = widget.delegate;
    _policy = widget.policy ?? UnrestrictedEditPolicy<T>();
    _title = TextEditingController(text: _entry.title);
    _dropTitleRefusalOnEdit();
    _takeSeries(_seriesNow());
    _session = calendarEntryFormSessionOf<T>(
      store: () {
        return widget.store;
      },
      entry: _entry,
      readOnly: _readOnly,
      locked: () {
        return _locked;
      },
      strings: () {
        return _strings;
      },
      theme: () {
        return _theme;
      },
      messageOf: _fieldMessage,
      field: _keyField,
      fieldEdited: _fieldEdited,
      changed: _changed,
      kindChanged: _kindChanged,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = CalendarKitTheme.of(context);
    _strings = CalendarKitLocalizations.of(context);
    _calendarStrings = CalendarLocalizations.of(context);
    _materialStrings = MaterialLocalizations.of(context);
    _liveMessages = null;
    if (_madeFields == null) {
      _open();
    }
  }

  /// Makes the fields, then listens to the store, checks the schedule and
  /// starts the minute's timer, in that order. A throw from any of the last
  /// three leaves the element failed, whose State is never disposed, so
  /// this removes the listener and disposes the fields before it lets the
  /// throw go on; the timer, started last, reads [_now] before it is made.
  void _open() {
    final fields = _delegate.createFields(_session);
    _madeFields = fields;
    try {
      widget.store.addListener(_storeChanged);
      _scheduleCheck = _checkNow();
      _scheduleMinute();
    } on Object {
      widget.store.removeListener(_storeChanged);
      fields.dispose();
      rethrow;
    }
  }

  @override
  void didUpdateWidget(CalendarEntryForm<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store)) {
      _options = null;
      oldWidget.store.removeListener(_storeChanged);
      widget.store.addListener(_storeChanged);
      // A Save waiting on the old store's reads checks again over this one.
      _endReadWait();
      _takeSeries(_seriesNow());
      // The build that follows shows the check; no setState is needed.
      if (!_saving && _storeAsksAgain()) {
        _recheck();
      }
    }
    if (oldWidget.now != widget.now && _readsAnotherMinute()) {
      _options = null;
    }
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    widget.store.removeListener(_storeChanged);
    // The Save waiting finds the form unmounted, and sends nothing.
    _endReadWait();
    _madeFields?.dispose();
    _title.dispose();
    _titleFocus.dispose();
    _page.dispose();
    super.dispose();
  }

  /// Whether the time now lies in another minute, or has another today,
  /// than the time [_options] was asked at, so that a clock the host gives
  /// anew, such as a closure its build makes, keeps the answer while it
  /// reads the same minute; false where the form holds no answer.
  bool _readsAnotherMinute() {
    final held = _options;
    if (held == null) {
      return false;
    }
    final now = _now();
    return now.today != held.at.today ||
        now.time.microsecondsSinceEpoch ~/ Duration.microsecondsPerMinute !=
            held.at.time.microsecondsSinceEpoch ~/
                Duration.microsecondsPerMinute;
  }

  /// Whether the store now answers other entries from the schedule's first
  /// day to the day after its last, compared by `==`, another zone or
  /// other hours than the last check read, or another status of a run of
  /// days it named unread ([_checkedRuns]), so that a read or a failed read
  /// of a named day checks again.
  bool _storeMoved() {
    final store = widget.store;
    return store.zone != _checkedZone ||
        store.hours != _checkedHours ||
        _runsMoved() ||
        !listEquals(_othersNow(), _checkedOthers);
  }

  /// Whether a run of [_checkedRuns] now has another status in the store.
  bool _runsMoved() {
    for (final run in _checkedRuns) {
      if (_statusOf(run.first, run.last) != run.status) {
        return true;
      }
    }
    return false;
  }

  /// Whether a change of the store may move the check's answers: where the
  /// policy holds booking rules beside the overlap rule
  /// ([CalendarEditRules.otherBookingRules]), whose ranges reach past the
  /// schedule's days, always; otherwise where it moves what the check or
  /// the build reads of the store ([_storeMoved]).
  bool _storeAsksAgain() {
    return _rules.otherBookingRules.isNotEmpty || _storeMoved();
  }

  /// Checks the schedule again where the change may move its answers
  /// ([_storeAsksAgain]). So an entry another write puts over or off the
  /// entry's days, or anywhere in a booking rule's range, shows while the
  /// form is open, and with no booking rules a read of other days, as a
  /// day picker browses, checks nothing. Takes the occurrence's series as
  /// the store now holds it where it is another, and then checks again, so
  /// the repeat field and the check follow it. Not while a send is in
  /// flight, whose own write notifies before it completes, and which a
  /// draft's check would count as an overlap of its own; a send's failure
  /// reads the series again. While a Save is busy it only ends the Save's
  /// wait on reads where that wait is over ([_readWaitOver]). It drops the
  /// held options answer ([_options]) first, busy or not, since the
  /// store's series, entries, zone and hours each notify.
  void _storeChanged() {
    _options = null;
    if (_saving) {
      final wait = _readWait;
      if (wait != null && _readWaitOver(wait)) {
        _endReadWait();
      }
      return;
    }
    final series = _seriesNow();
    final seriesMoved = !identical(series, _series);
    if (!seriesMoved && !_storeAsksAgain()) {
      return;
    }
    setState(() {
      if (seriesMoved) {
        _takeSeries(series);
      }
      _recheck();
    });
  }

  /// The series of the occurrence the form opened on, as the store holds
  /// it now; null for an entry that is no occurrence.
  CalendarSeries<T>? _seriesNow() {
    final key = _entry.occurrenceKey;
    if (key == null) {
      return null;
    }
    return widget.store.storedSeries(key.seriesId);
  }

  /// Takes [series] as [_series] where it is another, with the occurrence
  /// the store shows.
  void _takeSeries(CalendarSeries<T>? series) {
    if (identical(series, _series)) {
      return;
    }
    _series = series;
    _shown = series == null ? null : widget.store.storedEntry(_entry.id!);
  }

  /// The entry an occurrence's build asks the store's options of: the
  /// occurrence as the store shows it, or the form's entry where it shows
  /// it no longer, with the schedule's times on the store's clock and its
  /// kind. Where those make no entry, the `CalendarEntry` constructor
  /// refusing them, it is a stand-in that changes the times as the
  /// schedule does and starts on the schedule's start day, so the answer's
  /// `movedDays` counts the days from the occurrence's date to that day:
  /// where the clock skips a time of the schedule
  /// ([CalendarSchedule.timesOn] answering null), timed from the first
  /// instant of the start day on the series' clock; where the end is not
  /// after the start, from the start, of the schedule's kind. A stand-in
  /// ends a minute after a timed start, or at the day start after an
  /// all-day start's date on the store's clock, and a minute or a day
  /// later still where that end gives the occurrence's start, end and kind
  /// as the store shows it, which the store would take as no change of the
  /// times.
  CalendarEntry<T> _askedEntry() {
    final zone = widget.store.zone;
    final shown = _shown;
    final held = shown ?? _entry;
    final times = _schedule.timesOn(zone);
    if (times != null && times.end.isAfter(times.start)) {
      return held.copyWith(
        start: times.start,
        end: times.end,
        isAllDay: _schedule.isAllDay,
      );
    }
    final DateTime start;
    final bool isAllDay;
    if (times == null) {
      start = CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(_schedule.startDay),
        zone: _series?.zone,
      );
      isAllDay = false;
    } else {
      start = times.start;
      isAllDay = _schedule.isAllDay;
    }
    DateTime endAfter(int steps) {
      if (isAllDay) {
        return CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(start) + steps,
          zone: zone,
        );
      }
      return start.add(Duration(minutes: steps));
    }

    var end = endAfter(1);
    if (shown != null &&
        shown.isAllDay == isAllDay &&
        start.isAtSameMomentAs(shown.start) &&
        end.isAtSameMomentAs(shown.end)) {
      end = endAfter(2);
    }
    return held.copyWith(start: start, end: end, isAllDay: isAllDay);
  }

  /// The store's options of an edit of the occurrence to the schedule
  /// ([_askedEntry]), giving no rule: the answer [_options] holds; where it
  /// holds none while a send is in flight, the one the last build showed
  /// ([_shownAnswer]); and otherwise the one the store answers at [now],
  /// which it then holds. The ask reads no horizon, so it is asked over
  /// [CalendarSeriesRules.defaultHorizonDays], and no
  /// [CalendarEntryForm.seriesHorizonDays] makes the build throw. Read only
  /// where [_series] is held.
  CalendarOccurrenceEditOptions? _heldOptions(CalendarNow now) {
    final held = _options;
    if (held != null) {
      return _shownAnswer = held.answer;
    }
    if (_saving) {
      return _shownAnswer;
    }
    final store = widget.store;
    final answer = store.occurrenceEditOptions(
      CalendarOccurrenceEdit<T>(
        entry: _askedEntry(),
        scope: CalendarEditScope.all,
      ),
      _seriesRules(
        store,
        now,
        horizonDays: CalendarSeriesRules.defaultHorizonDays,
      ),
    );
    _options = (answer: answer, at: now);
    return _shownAnswer = answer;
  }

  /// The repeat an occurrence's field shows until one is picked: the
  /// series' repeat from the occurrence on as [answer] gives it, or where
  /// it is null, as for an occurrence the series makes no longer, the
  /// series' own rule and ending. Read only where [_series] is held.
  CalendarRepeat _shownRepeat(CalendarOccurrenceEditOptions? answer) {
    if (answer != null) {
      return CalendarRepeat(rule: answer.rule, ending: answer.ending);
    }
    final series = _series!;
    return CalendarRepeat(rule: series.rule, ending: series.ending);
  }

  /// Whether the form shows the repeat field: on a draft, where it offers a
  /// repeat over a store that allows series; on an occurrence, where the
  /// store holds the series.
  bool get _showsRepeat {
    if (_isDraft) {
      return widget.offersRepeat && widget.store.allowsSeries;
    }
    return _series != null;
  }

  /// Whether an occurrence's repeat field takes input: where the form
  /// offers a repeat, is not read-only, the store holds the series and
  /// shows the occurrence, and [answer], the store's options of the
  /// schedule ([_heldOptions]), lets the rule change
  /// ([CalendarOccurrenceEditOptions.mayChangeRule]).
  bool _occurrenceRepeatTakesInput(CalendarOccurrenceEditOptions? answer) {
    return widget.offersRepeat &&
        !_readOnly &&
        _series != null &&
        _shown != null &&
        answer != null &&
        answer.mayChangeRule;
  }

  void _repeatChanged(CalendarRepeat? repeat) {
    setState(() {
      _repeat = repeat;
      _repeatAnchor = _schedule.startDay;
    });
  }

  /// Sets [_minuteTimer] for the start of the minute after the time now.
  void _scheduleMinute() {
    final time = _now().time;
    final intoMinute = Duration(
      seconds: time.second,
      milliseconds: time.millisecond,
      microseconds: time.microsecond,
    );
    _minuteTimer = Timer(const Duration(minutes: 1) - intoMinute, () {
      _minuteTurned();
    });
  }

  /// Checks the schedule again as a minute starts, since the check's
  /// answers move with the minute now
  /// ([CalendarEarliestStart.firstWallMinute]), so the summary, the pickers
  /// and the start's and the end's messages answer as Save's own check
  /// does; but not while a send is in flight, which [_storeChanged] skips
  /// too. It drops the held options answer ([_options]) either way, whose
  /// history lock moves with the minute too.
  void _minuteTurned() {
    _options = null;
    if (!_saving) {
      setState(_recheck);
    }
    _scheduleMinute();
  }

  /// Has the title drop its refused message at each change of its text,
  /// and not at a change of its selection alone; the title's
  /// [ListenableBuilder] shows it, rebuilding nothing else.
  void _dropTitleRefusalOnEdit() {
    var text = _title.text;
    _title.addListener(() {
      if (_title.text == text) {
        return;
      }
      text = _title.text;
      _titleRefusal = null;
    });
  }

  /// Makes [_scheduleCheck] anew at the time now, and drops the live
  /// messages of the last one.
  void _recheck() {
    _scheduleCheck = _checkNow();
    _liveMessages = null;
  }

  /// Takes [schedule], an edit of the editor or the notice: drops the
  /// refused start message where it moves the start, and the end message
  /// where it moves either time, and the held options answer ([_options]),
  /// and checks again.
  void _scheduleChanged(CalendarSchedule schedule) {
    final old = _schedule;
    final startMoved =
        schedule.startDay != old.startDay ||
        schedule.startMinute != old.startMinute ||
        schedule.isAllDay != old.isAllDay;
    final endMoved =
        startMoved ||
        schedule.endDay != old.endDay ||
        schedule.endMinute != old.endMinute;
    setState(() {
      _schedule = schedule;
      _options = null;
      final repeat = _repeat;
      if (repeat != null) {
        _repeat = repeat.startingOn(schedule.startDay, from: _repeatAnchor);
        _repeatAnchor = schedule.startDay;
      }
      if (startMoved) {
        _startRefusal = null;
      }
      if (endMoved) {
        _endRefusal = null;
      }
      _recheck();
    });
  }

  /// The entries the store shows from the schedule's first day to the day
  /// after its last, so that the checks the schedule editor makes of its
  /// pickers' times, an end moved onto the next day among them, see that
  /// day's entries too.
  List<CalendarEntry<T>> _othersNow() {
    return widget.store
        .entriesBetween(
          _schedule.startDay,
          CalendarDates.addDays(_schedule.endDay, 1),
        )
        .map((shown) {
          return shown.entry;
        })
        .toList();
  }

  /// The check of the schedule now, against [_othersNow], under the fields'
  /// [CalendarEntryFormFields.scheduleOptions], booking the resources of the
  /// entry as the store holds it ([_held]), or else the form's entry's, and
  /// reading the entries
  /// booked on them through the store; keeps what it read of the store as
  /// [_checkedOthers], [_checkedZone], [_checkedHours] and, of the runs of
  /// days it names unread, [_checkedRuns], and queues a read of them after
  /// the frame where one is loading ([_queueReads]).
  CalendarScheduleCheck<T> _checkNow() {
    final store = widget.store;
    final others = _othersNow();
    _checkedOthers = others;
    _checkedZone = store.zone;
    _checkedHours = store.hours;
    final check = CalendarScheduleCheck<T>(
      schedule: _schedule,
      rules: _rules,
      now: _now(),
      others: others,
      entry: _isDraft ? null : _entry,
      options: _fields.scheduleOptions,
      resources: (_held() ?? _entry).resources,
      booked: store,
    );
    final runs = _runsOf(check);
    _checkedRuns = runs;
    for (final run in runs) {
      if (run.status == CalendarLoadStatus.loading) {
        _queueReads();
        break;
      }
    }
    return check;
  }

  /// The runs of days [check] names unread: the days from `first` to
  /// `last` of each [CalendarScheduleUnreadDays] among its problems, joined
  /// where their day numbers ([CalendarDates.dayNumber]) overlap or touch,
  /// in order, each with its status in the store ([_statusOf]).
  List<({DateTime first, DateTime last, CalendarLoadStatus status})> _runsOf(
    CalendarScheduleCheck<T> check,
  ) {
    List<CalendarScheduleUnreadDays>? named;
    for (final problem in check.problems) {
      if (problem is CalendarScheduleUnreadDays) {
        (named ??= <CalendarScheduleUnreadDays>[]).add(problem);
      }
    }
    if (named == null) {
      return const <
        ({DateTime first, DateTime last, CalendarLoadStatus status})
      >[];
    }
    named.sort((a, b) {
      return CalendarDates.dayNumber(
        a.first,
      ).compareTo(CalendarDates.dayNumber(b.first));
    });
    final runs =
        <({DateTime first, DateTime last, CalendarLoadStatus status})>[];
    var first = named.first.first;
    var last = named.first.last;
    for (var index = 1; index < named.length; index++) {
      final next = named[index];
      if (CalendarDates.dayNumber(next.first) >
          CalendarDates.dayNumber(last) + 1) {
        runs.add((first: first, last: last, status: _statusOf(first, last)));
        first = next.first;
        last = next.last;
      } else if (CalendarDates.dayNumber(next.last) >
          CalendarDates.dayNumber(last)) {
        last = next.last;
      }
    }
    runs.add((first: first, last: last, status: _statusOf(first, last)));
    return runs;
  }

  /// The status of the days from [first] to [last] in the store, stepped
  /// as civil days ([CalendarDates.addDays]): failed where one of them is
  /// `readFailed`, loading where one is not `isRead`, and ready otherwise.
  CalendarLoadStatus _statusOf(DateTime first, DateTime last) {
    final store = widget.store;
    final lastNumber = CalendarDates.dayNumber(last);
    var loading = false;
    for (
      var day = first;
      CalendarDates.dayNumber(day) <= lastNumber;
      day = CalendarDates.addDays(day, 1)
    ) {
      if (store.readFailed(day)) {
        return CalendarLoadStatus.failed;
      }
      if (!loading && !store.isRead(day)) {
        loading = true;
      }
    }
    return loading ? CalendarLoadStatus.loading : CalendarLoadStatus.ready;
  }

  /// Queues one read after the frame of the loading runs of the check the
  /// form then shows ([_readLoadingRuns]), unless one is queued: a read the
  /// source answers within the call notifies the store's listeners at
  /// once, and a check may run in a build, where no listener's `setState`
  /// may run.
  void _queueReads() {
    if (_readsQueued) {
      return;
    }
    _readsQueued = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((timeStamp) {
        _readsQueued = false;
        _readLoadingRuns();
      })
      ..ensureVisualUpdate();
  }

  /// Reads each loading run of [_scheduleCheck]
  /// (`CalendarEntryReader.prefetch`), unless a Save is in flight, which
  /// reads its own, or the form is unmounted.
  void _readLoadingRuns() {
    if (!mounted || _saving) {
      return;
    }
    final store = widget.store;
    for (final run in _runsOf(_scheduleCheck)) {
      if (run.status == CalendarLoadStatus.loading) {
        store.prefetch(run.first, run.last);
      }
    }
  }

  /// Whether a Save's [wait] is over: none of its runs is loading in the
  /// store, or the store's zone is another than the one it began on.
  bool _readWaitOver(
    ({
      Completer<void> done,
      Location? zone,
      List<({DateTime first, DateTime last})> runs,
    })
    wait,
  ) {
    if (widget.store.zone != wait.zone) {
      return true;
    }
    for (final run in wait.runs) {
      if (_statusOf(run.first, run.last) == CalendarLoadStatus.loading) {
        return false;
      }
    }
    return true;
  }

  /// Ends the wait of a Save waiting on reads, where one waits: the Save
  /// then checks again, or answers null where the form is unmounted.
  void _endReadWait() {
    final wait = _readWait;
    if (wait == null) {
      return;
    }
    _readWait = null;
    wait.done.complete();
  }

  /// Reads the runs a Save found failed or read again
  /// (`CalendarEntryReader.retry`), and drops the message that named them.
  void _retry() {
    final runs = _retryRuns;
    if (runs == null) {
      return;
    }
    setState(() {
      _message = null;
      _retryRuns = null;
    });
    final store = widget.store;
    for (final run in runs) {
      store.retry(run.first, run.last);
    }
  }

  /// The schedule's messages of [check]: the form's of its problems but the
  /// days it names unread ([CalendarScheduleUnreadDays]), which the form
  /// reads, in the strings resolved last, the too-many-days message of its
  /// rules' day limit, then the fields'
  /// ([CalendarEntryFormFields.scheduleMessagesOf]).
  Map<String, String> _scheduleMessagesFor(CalendarScheduleCheck<T> check) {
    return _fields.scheduleMessagesOf(
      check,
      CalendarEntryForm.scheduleMessagesOf(
        check.problems.where((problem) {
          return problem is! CalendarScheduleUnreadDays;
        }),
        strings: _strings,
        calendarStrings: _calendarStrings,
        dayLimit: check.rules.dayLimit,
      ),
    );
  }

  /// The title's message: the refused one, or after a failed Save
  /// [CalendarKitLocalizations.titleRequiredMessage] where the title is
  /// blank.
  String? _titleMessage() {
    return _titleRefusal ??
        (_saveFailed && _title.text.trim().isEmpty
            ? _strings.titleRequiredMessage
            : null);
  }

  /// The start's and the end's messages, each the refused one, or that of
  /// the live messages of [_scheduleCheck].
  Map<String, String> _scheduleMessages() {
    final live = _liveMessages ??= _scheduleMessagesFor(_scheduleCheck);
    final start = _startRefusal ?? live["start"];
    final end = _endRefusal ?? live["end"];
    return <String, String>{"start": ?start, "end": ?end};
  }

  /// The message of the field [field]: the refused one, or after a failed
  /// Save the fields' [CalendarEntryFormFields.validateField].
  String? _fieldMessage(Object field) {
    return _fieldRefusals[field] ??
        (_saveFailed ? _fields.validateField(field) : null);
  }

  /// [child] under the key of the field [id], which the reveal finds; see
  /// [CalendarEntryFormSession.field].
  Widget _keyField(Object id, FocusNode? focusNode, Widget child) {
    assert(
      _buildingFields,
      "CalendarEntryFormSession.field($id) was called outside "
      "CalendarEntryFormFields.buildFields: call it from buildFields "
      "itself, not from a builder below it.",
    );
    assert(
      !_fieldOrder.contains(id),
      "The field $id was wrapped twice in one buildFields.",
    );
    _fieldOrder.add(id);
    _fieldFocus[id] = focusNode;
    return KeyedSubtree(
      key: _fieldKeys.putIfAbsent(id, GlobalKey.new),
      child: child,
    );
  }

  /// Drops the refused message of the field [field], rebuilding nothing.
  void _fieldEdited(Object field) {
    if (_fieldRefusals.containsKey(field)) {
      _fieldRefusals = <Object, String>{
        for (final entry in _fieldRefusals.entries)
          if (entry.key != field) entry.key: entry.value,
      };
    }
  }

  void _changed() {
    setState(() {
      _liveMessages = null;
    });
  }

  void _kindChanged() {
    setState(() {
      _fieldRefusals = const <Object, String>{};
      _fieldKeys.clear();
      _recheck();
    });
  }

  /// Drops every refused message and the message that names no field,
  /// with its Retry.
  void _dropRefusals() {
    _titleRefusal = null;
    _startRefusal = null;
    _endRefusal = null;
    _fieldRefusals = const <Object, String>{};
    _message = null;
    _retryRuns = null;
  }

  /// Checks at the time now, validates and sends. Nothing is sent while the
  /// title is blank, a field breaks a rule, or the schedule's check names a
  /// problem other than days unread, or days unread whose read failed or
  /// which the store has read; a check naming days being read waits for
  /// them first ([_validated]). The form stays open, with every control
  /// disabled, until the store answers, and closes with the stored entry on
  /// success. A failed validation, or a refused send that names a field,
  /// reveals the first field with a message. A draft given a repeat creates
  /// a series; an occurrence's Save asks its scope first ([_saveOccurrence]).
  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final key = _entry.occurrenceKey;
    if (key != null) {
      return _saveOccurrence(key);
    }
    final valid = await _validated(saving: true);
    if (valid == null) {
      return;
    }
    return _sendWhileSaving(() async {
      final (:check, :times) = valid;
      final now = _now();
      final repeat = _isDraft && _showsRepeat ? _repeat : null;
      final draft = _draftOver(check, times, _held() ?? _entry);
      if (repeat == null) {
        return _isDraft
            ? widget.store.create(draft)
            : widget.store.update(draft);
      }
      final series = CalendarSeries<T>(
        start: times.start,
        end: times.end,
        isAllDay: check.schedule.isAllDay,
        rule: repeat.rule,
        ending: repeat.ending,
        zone: widget.store.zone,
        title: _title.text,
        color: _fields.color,
        payload: _fields.payload,
        resources: _entry.resources,
      );
      final write = await widget.store.createSeries(
        series,
        _seriesRules(widget.store, now, horizonDays: widget.seriesHorizonDays),
      );
      return calendarKitWrittenOccurrence(
            widget.store,
            write: write,
            date: series.firstDate,
            created: series,
          ) ??
          draft;
    });
  }

  /// Runs [send], the rest of a Save once [_validated] set [_saving]: closes
  /// the form with the entry it answers, and leaves the form as [send] left
  /// it where it answers null, having sent nothing. Whatever throws in it,
  /// the store or the host's code, goes through [_sendFailed], so no throw
  /// leaves [_saving] set.
  Future<void> _sendWhileSaving(
    Future<CalendarEntry<T>?> Function() send,
  ) async {
    final CalendarEntry<T>? stored;
    try {
      stored = await send();
    } on Object catch (error, stackTrace) {
      _sendFailed(error, stackTrace);
      return;
    }
    if (stored != null && mounted) {
      Navigator.of(context).pop(stored);
    }
  }

  /// Checks at the time now and validates, as [_save] does, in passes.
  /// Where a pass's check names a problem other than days unread
  /// ([CalendarScheduleUnreadDays]), the title is blank, a field names a
  /// problem or the times are null, it clears [_saving], shows the failure,
  /// reveals the first field with a message, and answers null. Where the
  /// check names runs of days unread ([_runsOf]) and one is failed or read,
  /// it clears [_saving], shows [CalendarKitLocalizations.scheduleUncheckedMessage]
  /// with a Retry of those runs ([_retryRuns]), and answers null. Where
  /// each run is loading, it sets [_saving], reads them and waits until
  /// none is loading, the store's zone changes, the widget's store is
  /// another or the form is disposed ([_readWait]); then it answers null
  /// where the form is unmounted, and otherwise takes the occurrence's
  /// series as the store now holds it and runs another pass, over the
  /// widget's store and zone as they then are. Where the check names no
  /// run, it shows the check, drops the refused messages, sets [_saving] to
  /// [saving], and answers the check and its times on the store's clock.
  /// A throw of a pass, the host's rules and fields among what it runs, or
  /// of a read clears [_saving] before it goes on.
  Future<
    ({CalendarScheduleCheck<T> check, ({DateTime start, DateTime end}) times})?
  >
  _validated({required bool saving}) async {
    while (true) {
      final ({
        Completer<void> done,
        Location? zone,
        List<({DateTime first, DateTime last})> runs,
      })
      wait;
      try {
        final check = _checkNow();
        final runs = _checkedRuns;
        final store = widget.store;
        final times = check.schedule.timesOn(store.zone);
        // A refused overlap has no field's message, so the check's own
        // problems stop the send too.
        if (_title.text.trim().isEmpty ||
            _fields.validate().isNotEmpty ||
            _scheduleMessagesFor(check).isNotEmpty ||
            _namesOtherThanUnreadDays(check) ||
            times == null) {
          setState(() {
            _scheduleCheck = check;
            _liveMessages = null;
            _saving = false;
            _saveFailed = true;
            _dropRefusals();
          });
          _revealFirstErrorAfterFrame();
          return null;
        }
        if (runs.isEmpty) {
          setState(() {
            _scheduleCheck = check;
            _liveMessages = null;
            _saving = saving;
            _dropRefusals();
          });
          return (check: check, times: (start: times.start, end: times.end));
        }
        final unchecked = <({DateTime first, DateTime last})>[
          for (final run in runs)
            if (run.status != CalendarLoadStatus.loading)
              (first: run.first, last: run.last),
        ];
        if (unchecked.isNotEmpty) {
          setState(() {
            _scheduleCheck = check;
            _liveMessages = null;
            _saving = false;
            _dropRefusals();
            _message = _strings.scheduleUncheckedMessage;
            _retryRuns = unchecked;
          });
          return null;
        }
        wait = (
          done: Completer<void>(),
          zone: store.zone,
          runs: <({DateTime first, DateTime last})>[
            for (final run in runs) (first: run.first, last: run.last),
          ],
        );
        setState(() {
          _scheduleCheck = check;
          _liveMessages = null;
          _saving = true;
          _dropRefusals();
        });
        _readWait = wait;
        for (final run in wait.runs) {
          store.prefetch(run.first, run.last);
        }
        // A read answered within its prefetch may have ended the wait.
        if (identical(_readWait, wait) && _readWaitOver(wait)) {
          _endReadWait();
        }
      } on Object {
        // A pass after a wait, or a prefetch, runs host code while
        // [_saving] is set: no throw of it leaves the form busy.
        _readWait = null;
        if (_saving && mounted) {
          setState(() {
            _saving = false;
          });
        }
        rethrow;
      }
      await wait.done.future;
      if (!mounted) {
        return null;
      }
      _takeSeries(_seriesNow());
    }
  }

  /// Whether [check] names a problem other than days unread.
  static bool _namesOtherThanUnreadDays<T>(CalendarScheduleCheck<T> check) {
    for (final problem in check.problems) {
      if (problem is! CalendarScheduleUnreadDays) {
        return true;
      }
    }
    return false;
  }

  /// The rules a series write to [store], or an options ask of it, is
  /// checked under at [now], over [horizonDays] days: the form's policy and
  /// slot length in [store]'s hours, [_rules] where those are its hours,
  /// and [now] on [store]'s clock. Each caller builds them over the store
  /// its call goes to, in the same run as the call, so the time is on that
  /// store's clock. A write passes [CalendarEntryForm.seriesHorizonDays];
  /// an ask, which reads no horizon, passes
  /// [CalendarSeriesRules.defaultHorizonDays], so no ask throws for a
  /// horizon under 1.
  CalendarSeriesRules<T> _seriesRules(
    CalendarStore<T> store,
    CalendarNow now, {
    required int horizonDays,
  }) {
    final rules = _rules;
    return calendarKitSeriesRulesOf(
      store,
      editRules: rules.hours == store.hours
          ? rules
          : CalendarEditRules<T>(
              policy: _policy,
              hours: store.hours,
              slotMinutes: rules.slotMinutes,
            ),
      now: now,
      horizonDays: horizonDays,
    );
  }

  /// The entry a Save sends over [shown], the entry as the store holds it
  /// ([_held]), or the draft itself: the schedule's times and kind, and
  /// each other field the form edits as it holds it where the form changed
  /// it since it opened, and as [shown] holds it otherwise; the resources,
  /// which the form never edits, always [shown]'s. So a change of them the
  /// store took while the form was open is kept, and for an occurrence
  /// reaches no other occurrence as the old value.
  CalendarEntry<T> _draftOver(
    CalendarScheduleCheck<T> check,
    ({DateTime start, DateTime end}) times,
    CalendarEntry<T> shown,
  ) {
    final color = _fields.color;
    final payload = _fields.payload;
    return CalendarEntry<T>(
      id: _entry.id,
      start: times.start,
      end: times.end,
      title: _title.text == _entry.title ? shown.title : _title.text,
      color: color == _entry.color ? shown.color : color,
      payload: payload == _entry.payload ? shown.payload : payload,
      isAllDay: check.schedule.isAllDay,
      resources: shown.resources,
    );
  }

  /// What a Save phase reads of [store] at [now] for [draft], the entry it
  /// would send: the store's options of the draft with no rule, and whether
  /// [repeat], the picked one, is [changed], differing from the repeat they
  /// give from the occurrence on. A changed repeat is [closed] where the
  /// form offers no repeat or those options no longer let the rule change;
  /// otherwise the phase asks again with the draft stating [repeat] from
  /// the occurrence on ([CalendarOccurrenceEdit.repeatFromOccurrence]).
  /// [offered] holds the scopes of the last ask, null where that ask
  /// answered null or a closed repeat asked nothing more. Null where the
  /// store holds no live occurrence of the draft's id. Each ask reads no
  /// horizon, so it is asked over [CalendarSeriesRules.defaultHorizonDays].
  ({bool changed, bool closed, Set<CalendarEditScope>? offered})? _savePhase(
    CalendarStore<T> store,
    CalendarEntry<T> draft,
    CalendarRepeat? repeat,
    CalendarNow now,
  ) {
    final rules = _seriesRules(
      store,
      now,
      horizonDays: CalendarSeriesRules.defaultHorizonDays,
    );
    final options = store.occurrenceEditOptions(
      CalendarOccurrenceEdit<T>(entry: draft, scope: CalendarEditScope.all),
      rules,
    );
    if (options == null) {
      return null;
    }
    if (repeat == null ||
        repeat == CalendarRepeat(rule: options.rule, ending: options.ending)) {
      return (changed: false, closed: false, offered: options.scopes);
    }
    if (!widget.offersRepeat || !options.mayChangeRule) {
      return (changed: true, closed: true, offered: null);
    }
    final stated = store.occurrenceEditOptions(
      CalendarOccurrenceEdit<T>(
        entry: draft,
        scope: CalendarEditScope.all,
        rule: repeat.rule,
        ending: repeat.ending,
        repeatFromOccurrence: true,
      ),
      rules,
    );
    return (changed: true, closed: false, offered: stated?.scopes);
  }

  /// Sends nothing and says why: clears [_saving], takes the series the
  /// store now holds, and shows [message]; where [dropRepeat], drops the
  /// picked repeat too.
  void _sendNothing(String message, {bool dropRepeat = false}) {
    setState(() {
      _saving = false;
      _takeSeries(_seriesNow());
      if (dropRepeat) {
        _repeat = null;
      }
      _message = message;
      _recheck();
    });
  }

  /// An occurrence's Save: validates without [_saving], so the form follows
  /// the store and the minute while the scope choice is open; asks which
  /// occurrences the change reaches, among the scopes the store's options
  /// query answers for the entry it would send ([_savePhase]); then
  /// validates again, reads the occurrence again, asks the store afresh and
  /// sends through [calendarKitWriteOccurrence] where the picked scope is
  /// still answered. Each validation may wait on reads ([_validated]), so
  /// each phase reads, asks and writes the store the widget holds as the
  /// validation before it answered. A picked repeat that differs from the
  /// one the store answers from the occurrence on is sent as the rule and
  /// ending stated from this occurrence on. Sends nothing, saying why,
  /// where the store shows the occurrence no longer, answers null or no
  /// scope, no longer answers the picked scope, or no longer lets the
  /// picked repeat change the rule.
  Future<void> _saveOccurrence(CalendarOccurrenceKey key) async {
    final id = _entry.id!;
    final first = await _validated(saving: false);
    if (first == null || !mounted) {
      return;
    }
    // A validation that waited on reads checked the store the widget holds
    // as it answered, which may be another than the one Save began on.
    final store = widget.store;
    final shown = store.storedEntry(id);
    if (shown == null) {
      _sendNothing(_strings.saveFailedMessage);
      return;
    }
    final repeat = _repeat;
    final asked = _savePhase(
      store,
      _draftOver(first.check, first.times, shown),
      repeat,
      _now(),
    );
    if (asked != null && asked.closed) {
      _sendNothing(_strings.repeatLockedMessage, dropRepeat: true);
      return;
    }
    final scopes = asked?.offered;
    if (scopes == null || scopes.isEmpty) {
      _sendNothing(_strings.saveFailedMessage);
      return;
    }
    final scope = await showCalendarKitEditScopeChoice(
      context,
      motion: _theme.dialogMotion,
      scopes: scopes,
    );
    if (scope == null || !mounted || _saving) {
      return;
    }
    final valid = await _validated(saving: true);
    if (valid == null) {
      return;
    }
    final checked = widget.store;
    return _sendWhileSaving(() async {
      final now = _now();
      final heldShown = checked.storedEntry(id);
      if (heldShown == null) {
        _sendNothing(_strings.saveFailedMessage);
        return null;
      }
      final draft = _draftOver(valid.check, valid.times, heldShown);
      final held = _savePhase(checked, draft, repeat, now);
      if (held != null && held.closed) {
        _sendNothing(_strings.repeatLockedMessage, dropRepeat: true);
        return null;
      }
      if (held == null || !(held.offered?.contains(scope) ?? false)) {
        _sendNothing(_strings.saveFailedMessage);
        return null;
      }
      final stated = held.changed ? repeat : null;
      return calendarKitWriteOccurrence(
        checked,
        shown: heldShown,
        edited: draft,
        scope: scope,
        rules: _seriesRules(
          checked,
          now,
          horizonDays: widget.seriesHorizonDays,
        ),
        rule: stated?.rule,
        ending: stated?.ending,
      );
    });
  }

  /// Takes a send's failure with [error]: shows the delegate's refusal, or
  /// the form's own ([calendarKitRefusalOf]); where neither answers, or the
  /// host's refusalOf throws, says the entry was not saved and takes input
  /// again, then lets the error go on with [stackTrace].
  void _sendFailed(Object error, StackTrace stackTrace) {
    CalendarEntryFormRefusal? refusal;
    try {
      refusal =
          _delegate.refusalOf(error) ??
          calendarKitRefusalOf(
            error,
            _strings,
            calendarStrings: _calendarStrings,
            materialStrings: _materialStrings,
          );
    } finally {
      // No refusal came back, or the host's refusalOf threw: the form
      // says the entry was not saved and takes input again before the
      // error goes on.
      if (refusal == null && mounted) {
        setState(() {
          _saving = false;
          _message = _strings.saveFailedMessage;
          // The store may have changed while the send was in flight.
          _takeSeries(_seriesNow());
          _recheck();
        });
      }
    }
    if (refusal == null) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (mounted) {
      _refused(refusal);
    }
  }

  /// Shows [refusal]'s messages as the form's refused ones, or the form's
  /// own that the entry was not saved where none of them shows, and checks
  /// again; reveals the first field with a message where [refusal] names
  /// one.
  void _refused(CalendarEntryFormRefusal refusal) {
    final names =
        refusal.titleMessage != null ||
        refusal.startMessage != null ||
        refusal.endMessage != null ||
        refusal.fieldMessages.isNotEmpty;
    setState(() {
      _saving = false;
      _saveFailed = true;
      _titleRefusal = refusal.titleMessage;
      _startRefusal = refusal.startMessage;
      _endRefusal = refusal.endMessage;
      _fieldRefusals = Map<Object, String>.unmodifiable(refusal.fieldMessages);
      final shown =
          refusal.message != null ||
          _titleRefusal != null ||
          _startRefusal != null ||
          _endRefusal != null ||
          _fieldRefusals.keys.any(_fieldOrder.contains);
      _message = shown ? refusal.message : _strings.saveFailedMessage;
      // The store may have changed while the send was in flight.
      _takeSeries(_seriesNow());
      _recheck();
    });
    if (names) {
      _revealFirstErrorAfterFrame();
    }
  }

  /// Asks first; a confirmed delete closes the form and then deletes, and
  /// the messenger the form showed under says why where it fails, in a
  /// snack bar on the kit theme's surface motion. The words and motions are
  /// taken before the form closes; where the delegate's
  /// [CalendarEntryFormDelegate.deleteFailureMessageOf] throws, the snack
  /// bar says the entry was not deleted and that throw goes on. An
  /// occurrence's Delete asks which occurrences it reaches in place of the
  /// confirmation, among the scopes the store's options query
  /// (`CalendarStore.occurrenceDeleteOptions`) answers, This item alone
  /// where it answers null; deletes nothing and stays open, saying so,
  /// where the store answers no scope, or then holds its series or the
  /// occurrence no longer; and deletes through
  /// [calendarKitDeleteOccurrence]. It asks, builds its rules over and
  /// deletes from the store the form holds when Delete is pressed, a store
  /// it takes while the choice is open playing no part.
  Future<void> _delete() async {
    final key = _entry.occurrenceKey;
    final store = widget.store;
    final id = _entry.id!;
    CalendarEditScope? scope;
    if (key == null) {
      final confirmed = await _showDeleteConfirmation(
        context,
        _theme.dialogMotion,
      );
      if (!confirmed || !mounted) {
        return;
      }
    } else {
      final scopes =
          store
              .occurrenceDeleteOptions(
                CalendarOccurrenceDelete(id: id, scope: CalendarEditScope.all),
                _seriesRules(
                  store,
                  _now(),
                  horizonDays: CalendarSeriesRules.defaultHorizonDays,
                ),
              )
              ?.scopes ??
          const <CalendarEditScope>{CalendarEditScope.thisOccurrence};
      if (scopes.isEmpty) {
        setState(() {
          _takeSeries(_seriesNow());
          _message = _strings.deleteFailedMessage;
          _retryRuns = null;
        });
        return;
      }
      scope = await showCalendarKitEditScopeChoice(
        context,
        motion: _theme.dialogMotion,
        scopes: scopes,
        deletes: true,
      );
      if (scope == null || !mounted) {
        return;
      }
      if (store.storedSeries(key.seriesId) == null ||
          store.storedEntry(id) == null) {
        setState(() {
          _takeSeries(_seriesNow());
          _message = _strings.deleteFailedMessage;
          _retryRuns = null;
        });
        return;
      }
    }
    final messenger = ScaffoldMessenger.of(context);
    final strings = _strings;
    final calendarStrings = _calendarStrings;
    final materialStrings = _materialStrings;
    final theme = _theme;
    final delegate = _delegate;
    final rules = scope == null
        ? null
        : _seriesRules(store, _now(), horizonDays: widget.seriesHorizonDays);
    Navigator.of(context).pop();
    try {
      if (scope == null || rules == null) {
        await store.requestDelete(id);
      } else {
        await calendarKitDeleteOccurrence(
          store,
          id: id,
          scope: scope,
          rules: rules,
        );
      }
    } on Object catch (error) {
      showCalendarKitWriteFailure(
        messenger,
        error: error,
        wordingOf: delegate.deleteFailureMessageOf,
        strings: strings,
        fallback: strings.deleteFailedMessage,
        theme: theme,
        calendarStrings: calendarStrings,
        materialStrings: materialStrings,
      );
    }
  }

  /// Places the schedule's summary after a frame in which the page
  /// scrolled or its extent or view changed; a scroll inside the page, as
  /// of a picker's strip, moves nothing the summary reads.
  bool _pageNotified(Notification notification) {
    if (notification is ViewportNotificationMixin &&
        notification.depth == 0 &&
        (notification is ScrollNotification ||
            notification is ScrollMetricsNotification) &&
        !_summaryQueued) {
      _summaryQueued = true;
      SchedulerBinding.instance
        ..addPostFrameCallback((timeStamp) {
          _summaryQueued = false;
          _placeSummary();
        })
        ..ensureVisualUpdate();
    }
    return false;
  }

  /// Shows the schedule's summary where the Start row lies wholly above
  /// the page's view, and hides it where any of the row shows; while the
  /// page scrolls by no drag, as a reveal animates it, places nothing until
  /// that scroll ends, as an animated scroll would undo the summary's move
  /// of the offset ([CalendarScheduleSummary]).
  void _placeSummary() {
    if (!mounted) {
      return;
    }
    if (_page.hasClients) {
      final position = _page.position;
      if (position.isScrollingNotifier.value &&
          position.userScrollDirection == ScrollDirection.idle) {
        return;
      }
    }
    final field = _sectionKey.currentState?.startRowContext?.findRenderObject();
    if (field is! RenderBox || !field.attached || !field.hasSize) {
      return;
    }
    final view = RenderAbstractViewport.maybeOf(field);
    if (view == null) {
      return;
    }
    final bottom = field
        .localToGlobal(Offset(0.0, field.size.height), ancestor: view)
        .dy;
    final shown = bottom <= 0.0;
    if (shown != _summaryShown) {
      setState(() {
        _summaryShown = shown;
      });
    }
  }

  /// The field the first message shows on, in the page's order, the start's
  /// or the end's field, the overlap notice where it names an overlap the
  /// rules refuse, the title, then the fields in the order the last build
  /// wrapped them, and the node that takes the focus there; null where none
  /// shows or its field is not built.
  ({BuildContext field, FocusNode? focus})? _firstError() {
    final scheduleMessages = _scheduleMessages();
    for (final key in const <String>["start", "end"]) {
      if (scheduleMessages.containsKey(key)) {
        final field = _sectionKey.currentState?.errorFieldOf(key);
        return field == null ? null : (field: field, focus: null);
      }
    }
    if (_scheduleCheck.problems.any((problem) {
      return problem is CalendarScheduleOverlapRefused;
    })) {
      final notice = _noticeKey.currentContext;
      return notice == null ? null : (field: notice, focus: null);
    }
    if (_titleMessage() != null) {
      final field = _titleKey.currentContext;
      return field == null ? null : (field: field, focus: _titleFocus);
    }
    for (final id in _fieldOrder) {
      if (_fieldMessage(id) != null) {
        final field = _fieldKeys[id]?.currentContext;
        return field == null ? null : (field: field, focus: _fieldFocus[id]);
      }
    }
    return null;
  }

  /// Runs [_revealFirstError] after the frame, once the messages that the
  /// frame shows have their room.
  void _revealFirstErrorAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _revealFirstError();
      }
    });
  }

  /// Scrolls the page the least that shows the field of [_firstError],
  /// with [entryFormScrollPadding] around it, or its leading edge where the
  /// view cannot hold it, over the kit theme's standard motion, or at once
  /// where that motion's duration is zero; and then gives the field's focus
  /// node the focus.
  Future<void> _revealFirstError() async {
    final first = _firstError();
    final box = first?.field.findRenderObject();
    if (first == null || box == null) {
      return;
    }
    final position = Scrollable.of(first.field).position;
    final viewport = RenderAbstractViewport.of(box);
    final rect = entryFormScrollPadding.inflateRect(box.paintBounds);
    final leading = viewport.getOffsetToReveal(box, 0.0, rect: rect).offset;
    final trailing = viewport.getOffsetToReveal(box, 1.0, rect: rect).offset;
    final pixels = position.pixels;
    var target = pixels;
    if (pixels > leading || trailing > leading) {
      target = leading;
    } else if (pixels < trailing) {
      target = trailing;
    }
    target = clampDouble(
      target,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != pixels) {
      final motion = _theme.standardMotion;
      final duration = motion.duration!;
      if (duration == Duration.zero) {
        position.jumpTo(target);
      } else {
        await position.animateTo(
          target,
          duration: duration,
          curve: motion.curve!,
        );
      }
    }
    if (first.field.mounted) {
      first.focus?.requestFocus();
    }
  }

  /// The fields' widgets of this build, with the ids they wrap recorded.
  List<Widget> _buildFields(BuildContext context) {
    _fieldOrder.clear();
    _fieldFocus.clear();
    _buildingFields = true;
    try {
      return _fields.buildFields(context);
    } finally {
      _buildingFields = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = _theme;
    final message = _message;
    final retryRuns = _retryRuns;
    final kindLabel = _fields.kindLabel;
    final String heading;
    if (_readOnly) {
      heading = strings.entryDetailsHeading(kindLabel);
    } else if (_isDraft) {
      heading = strings.newEntryHeadingOf(kindLabel);
    } else {
      heading = strings.editEntryHeading(kindLabel);
    }
    final kind = _fields.buildKind(context);
    final titleStyle = CalendarLabeledFormField.inputStyleOf(
      theme,
      Theme.of(context).textTheme,
      enabled: !_locked,
    );
    final itemFields = <Widget>[
      ?kind,
      // A keystroke rebuilds the title alone, whose message follows it.
      ListenableBuilder(
        listenable: _title,
        builder: (context, child) {
          final titleMessage = _titleMessage();
          return CalendarLabeledFormField(
            label: strings.titleLabel,
            error: titleMessage != null,
            child: TextField(
              key: _titleKey,
              controller: _title,
              focusNode: _titleFocus,
              scrollPadding: entryFormScrollPadding,
              enabled: !_locked,
              style: titleStyle,
              decoration: InputDecoration(errorText: titleMessage),
            ),
          );
        },
      ),
      ..._buildFields(context),
    ];
    Widget? repeatField;
    // Only the repeat field reads the time now, so a form without it adds no
    // call of the host's clock to its build.
    if (_showsRepeat) {
      final now = _now();
      final CalendarRepeat? repeat;
      final bool repeatTakesInput;
      if (_isDraft) {
        repeat = _repeat;
        repeatTakesInput = true;
      } else {
        final answer = _heldOptions(now);
        repeat = _repeat ?? _shownRepeat(answer);
        repeatTakesInput = _occurrenceRepeatTakesInput(answer);
      }
      repeatField = CalendarRepeatField(
        key: formRepeatKey,
        value: repeat,
        startDate: _schedule.startDay,
        firstColumn: widget.firstColumn,
        today: now.today,
        offersNone: _isDraft,
        locked: _locked,
        onChanged: repeatTakesInput ? _repeatChanged : null,
      );
    }
    final schedulingCard = KeyedSubtree(
      key: formSchedulingCardKey,
      child: CalendarScheduleEditor<T>(
        key: _sectionKey,
        check: _scheduleCheck,
        hours: widget.store.hours,
        minuteStep: widget.minuteStep,
        hourLabelFormat: widget.hourLabelFormat,
        now: _now,
        store: widget.store,
        firstColumn: widget.firstColumn,
        locked: _locked,
        errors: _scheduleMessages(),
        onChanged: _scheduleChanged,
      ),
    );
    // The item part's text fields and dropdowns draw their boxes as the
    // schedule editor's rows above them do.
    final itemCard = KeyedSubtree(
      key: formItemCardKey,
      child: InputDecorationTheme(
        data: CalendarLabeledFormField.decorationThemeOf(theme),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var index = 0; index < itemFields.length; index++) ...<Widget>[
              if (index > 0) const SizedBox(height: 12.0),
              itemFields[index],
            ],
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !_saving,
      // While a save is in flight the form claims each vertical drag on it,
      // so the sheet's own drag, which would close the sheet and drop the
      // save's outcome, never starts. Its recognizer is of the sheet's kind,
      // with the same default slop, and lies deeper, so it hears each move
      // first and wins the gesture arena.
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory<GestureRecognizer>>{
          if (_saving)
            VerticalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  VerticalDragGestureRecognizer
                >(
                  () {
                    return VerticalDragGestureRecognizer(debugOwner: this);
                  },
                  (VerticalDragGestureRecognizer recognizer) {
                    recognizer.onStart = (details) {};
                  },
                ),
        },
        child: _KeyboardInset(
          child: Padding(
            padding: const EdgeInsets.only(top: 20.0, bottom: 12.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: CalendarScheduleHeading<T>(
                    title: heading,
                    check: _scheduleCheck,
                    zone: widget.store.zone,
                  ),
                ),
                // The page's padding lies inside its scroll view, so a drag
                // anywhere across the sheet's width scrolls it. The view is
                // no taller than its page, so the sheet is no taller than
                // its contents.
                Flexible(
                  child: CalendarScheduleSummary<T>(
                    check: _scheduleCheck,
                    hourLabelFormat: widget.hourLabelFormat,
                    shown: _summaryShown,
                    controller: _page,
                    child: NotificationListener<Notification>(
                      onNotification: _pageNotified,
                      child: SingleChildScrollView(
                        controller: _page,
                        padding: const EdgeInsets.fromLTRB(
                          24.0,
                          12.0,
                          24.0,
                          12.0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            schedulingCard,
                            CalendarScheduleOverlapNotice<T>(
                              key: _noticeKey,
                              check: _scheduleCheck,
                              hourLabelFormat: widget.hourLabelFormat,
                              zone: widget.store.zone,
                              locked: _locked,
                              padding: const EdgeInsets.only(top: 12.0),
                              onChanged: _scheduleChanged,
                              entryStyleOf: widget.entryStyleOf,
                            ),
                            if (repeatField != null) ...<Widget>[
                              const SizedBox(height: 12.0),
                              repeatField,
                            ],
                            const SizedBox(height: 12.0),
                            itemCard,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 8.0),
                    child: retryRuns == null
                        ? Text(message, style: TextStyle(color: theme.error))
                        : Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  message,
                                  style: TextStyle(color: theme.error),
                                ),
                              ),
                              TextButton(
                                onPressed: _retry,
                                child: Text(_calendarStrings.retry),
                              ),
                            ],
                          ),
                  ),
                // Delete lies at the row's start, the other actions at its
                // end. Where a narrow screen cannot fit them in a row, Delete
                // stacks above Cancel and Save, which stack in turn where
                // they alone do not fit.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: OverflowBar(
                    alignment: _deletable
                        ? MainAxisAlignment.spaceBetween
                        : MainAxisAlignment.end,
                    spacing: 8.0,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: <Widget>[
                      if (_deletable)
                        TextButton(
                          onPressed: _saving ? null : _delete,
                          child: Text(strings.deleteLabel),
                        ),
                      if (_readOnly)
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                          },
                          child: Text(strings.closeLabel),
                        )
                      else
                        OverflowBar(
                          spacing: 8.0,
                          overflowAlignment: OverflowBarAlignment.end,
                          children: <Widget>[
                            if (widget.onBack case final onBack?)
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () {
                                        onBack(_schedule);
                                      },
                                child: Text(strings.backLabel),
                              )
                            else
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () {
                                        Navigator.of(context).pop();
                                      },
                                child: Text(strings.cancelLabel),
                              ),
                            FilledButton(
                              onPressed: _saving ? null : _save,
                              child: _saving
                                  ? const CalendarActivityIndicator(
                                      size: 16.0,
                                      strokeWidth: 2.0,
                                    )
                                  : Text(strings.saveLabel),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] padded by the keyboard's bottom inset. It alone reads the inset,
/// so a keyboard that slides in or out rebuilds it and not the form, whose
/// open time picker asks its `isEnabled` of every time again as it is
/// rebuilt.
class _KeyboardInset extends StatelessWidget {
  const _KeyboardInset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: child,
    );
  }
}
