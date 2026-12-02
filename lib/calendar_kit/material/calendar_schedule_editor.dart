/// The editor of a schedule, [CalendarScheduleEditor]: an All day switch
/// and a Start and an End row, each opening a date-time picker in a panel
/// under it, which edit a [CalendarSchedule] under its
/// [CalendarScheduleCheck].
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// The key of the [Focus] around the Start row, a button that shows the
/// schedule's start and opens the Start row's picker.
const ValueKey<String> scheduleStartKey = ValueKey<String>("schedule-start");

/// The key of the [Focus] around the End row, a button that shows the
/// schedule's end and opens the End row's picker.
const ValueKey<String> scheduleEndKey = ValueKey<String>("schedule-end");

/// The key of the Start row's time, which a timed schedule's row shows
/// after its day.
const ValueKey<String> scheduleStartTimeKey = ValueKey<String>(
  "schedule-start-time",
);

/// The key of the End row's time, which a timed schedule's row shows after
/// its day.
const ValueKey<String> scheduleEndTimeKey = ValueKey<String>(
  "schedule-end-time",
);

/// The key of the message under the Start row, the form's message keyed
/// `start` ([CalendarScheduleEditor.errors]).
const ValueKey<String> scheduleStartErrorKey = ValueKey<String>(
  "schedule-start-error",
);

/// The key of the message under the End row, the form's message keyed
/// `end` ([CalendarScheduleEditor.errors]).
const ValueKey<String> scheduleEndErrorKey = ValueKey<String>(
  "schedule-end-error",
);

/// The key of the All day switch.
const ValueKey<String> scheduleAllDayKey = ValueKey<String>("schedule-all-day");

/// The key of the panel under the Start row that holds its date-time
/// picker.
const ValueKey<String> scheduleStartPanelKey = ValueKey<String>(
  "schedule-start-panel",
);

/// The key of the panel under the End row that holds its date-time picker.
const ValueKey<String> scheduleEndPanelKey = ValueKey<String>(
  "schedule-end-panel",
);

/// The editor of [check]'s schedule: an All day switch, where the kind
/// takes all-day or the schedule is all-day, which turned off restores the
/// times the schedule keeps; then a Start row above an End row. Each row is
/// its label, [CalendarKitLocalizations.startLabel] or
/// [CalendarKitLocalizations.endLabel], above a field that shows a clock
/// icon, then the row's day with its weekday and, for a timed schedule, its
/// time. A field's tap opens a panel under the row holding the row's
/// [CalendarDateTimePicker], one of the two open at a time, the field
/// outlined in the kit theme's [CalendarKitThemeData.primary] while it is
/// and keeping the focus. The switch's label is
/// [CalendarLocalizations.allDay].
///
/// A row's label is in the theme's small label style in a bold weight, in
/// the kit theme's [CalendarKitThemeData.fieldLabel]; its field writes in
/// its [CalendarKitThemeData.fieldText] on its
/// [CalendarKitThemeData.surface] inside a border of its
/// [CalendarKitThemeData.fieldOutline], or, where the row takes no input,
/// in its [CalendarKitThemeData.fieldTextDisabled] with no fill and no
/// border; a row with a message outlines its field, colours its label and
/// writes the message in its [CalendarKitThemeData.error].
///
/// The picker's day picker lies on the week or month of the row's day,
/// that day selected and the [CalendarNow.today] of [now] ringed, its weeks
/// starting on the weekday column [firstColumn], the circles of its first
/// and last columns on the row's sides
/// ([CalendarDayPicker.daysToEdges]). Its chevrons, swipes and month picks
/// only browse, End's to no week, month or year before the start day's
/// ([CalendarDayPicker.browsesBeforeFirstDay]). It draws disabled, and
/// takes no tap on, the days its check's day answers rule out: Start's
/// those before [CalendarScheduleCheck.firstStartDay], End's those outside
/// [CalendarScheduleCheck.endDays]; the editor reads them of each check
/// once, as a picker first builds under it. For a timed schedule the
/// picker's view control turns it between its day picker and its time
/// picker, whose haptic feedback is on. Each opening of a row shows the
/// picker either row's control last turned to
/// ([CalendarDateTimePicker.onShowsTimeChanged]), its day picker at first,
/// and the day picker on the view either picker last turned to
/// ([CalendarDateTimePicker.onViewChanged]), folded into its week row at
/// first.
///
/// A tap on a day moves the row's day to it, Start's moving the end by as
/// many days, and keeps the row's time where the time picker offers it on
/// the new day, or moves it to the nearest time it offers there; a pick of
/// a time moves the row's time; and an all-day schedule's picker picks days
/// alone. Times are written on [hourLabelFormat]'s clock.
/// [CalendarScheduleHeading] shows the schedule's length and zone, and
/// [CalendarScheduleOverlapNotice] its overlaps.
///
/// A panel grows and fades in as its row's tap opens it, and shrinks and
/// fades out as that row's tap closes it, or the other row's opens its
/// own, over the kit theme's [CalendarKitThemeData.standardMotion], or at
/// once where that motion's duration is zero, as [CalendarKitTheme.of]
/// gives it where the platform asks for no animations; it then scrolls into
/// view, over that motion or, where its duration is zero, at once, and
/// again where its picker grows once it rests, as a day picker unfolds into
/// its month or the picker turns to a taller view. A field's border moves
/// to and from the primary colour over the same motion. A picker whose row
/// is not the open one takes no pick.
///
/// A time picker refuses a time only for a problem some other time of it
/// avoids: of the check of the schedule with each of the picker's times on
/// its day ([CalendarScheduleCheck.withSchedule]), it takes as witnesses
/// those whose times are checked ([CalendarScheduleCheck.timesChecked]),
/// or every time where none is, and refuses a time whose check names a
/// problem that not every witness's check names. The start's picker offers
/// the hours' starts, the end's its ends, on the start day only those after
/// the start.
///
/// The editor pads its controls by nothing. Its rows reach its sides; at
/// its top lies the All day row, the switch's touch target whole, or with
/// no switch the Start row; and at its bottom the End row, or its panel
/// while open.
///
/// Every edit goes to [onChanged] as a new schedule. A [locked] editor
/// takes no input; a [CalendarScheduleCheck.startFixed] one takes none at
/// its start or kind; and an all-day schedule's End row takes none where
/// the options refuse spanning days ([CalendarScheduleOptions.spansDays])
/// and the schedule ends on its start day. An open picker stays open as its
/// row locks, taking no pick, until its row's tap closes it. The All day
/// switch leaves an open row open, its picker turning to its day picker
/// and hiding its view control as the switch turns on, and turning back to
/// the picker it showed as it turns off, and turned on takes the focus from
/// the open picker; a row opened while the switch is on shows its day
/// picker alone, and as the switch turns off, the picker either row's
/// control last turned to. [errors] holds the
/// form's messages keyed `start` and `end`, which show under the Start and
/// End fields, outline those fields in the error colour and colour their
/// labels with it.
///
/// Its state, [CalendarScheduleEditorState], gives the context of the row
/// a message shows on ([CalendarScheduleEditorState.errorFieldOf]) and of
/// the Start row ([CalendarScheduleEditorState.startRowContext]), which a
/// host reaches through a [GlobalKey].
class CalendarScheduleEditor<T> extends StatefulWidget {
  /// Creates the editor of [check]'s schedule.
  const CalendarScheduleEditor({
    super.key,
    required this.check,
    required this.hours,
    required this.hourLabelFormat,
    required this.now,
    required this.onChanged,
    required this.store,
    this.minuteStep = CalendarDates.defaultSlotMinutes,
    this.firstColumn = 0,
    this.locked = false,
    this.errors = const <String, String>{},
  });

  /// The check of the schedule the editor edits, which its pickers ask
  /// which days and times they offer.
  final CalendarScheduleCheck<T> check;

  /// The hours the pickers offer times in.
  final CalendarDayHours hours;

  /// The step of the pickers' times, in minutes
  /// ([CalendarDateTimePicker.minuteStep]).
  final int minuteStep;

  /// The clock the time fields and the pickers write times on.
  final CalendarHourLabelFormat hourLabelFormat;

  /// The current time, whose [CalendarNow.today] the day pickers ring.
  final ValueGetter<CalendarNow> now;

  /// Takes each edit, as a schedule other than [check]'s.
  final ValueChanged<CalendarSchedule> onChanged;

  /// The store the day pickers ask to read the days they show, and on the
  /// clock of whose zone, or of the device where it has none, the editor
  /// reads its days and times.
  final CalendarEntryReader<T> store;

  /// The weekday column the day pickers' weeks start on, 0 for Monday to 6
  /// for Sunday.
  final int firstColumn;

  /// Whether the editor takes no input.
  final bool locked;

  /// The messages to show under the Start and End rows, keyed `start` and
  /// `end`.
  final Map<String, String> errors;

  @override
  CalendarScheduleEditorState<T> createState() {
    return CalendarScheduleEditorState<T>();
  }
}

/// A row of the editor, Start or End, each of which opens its own picker.
enum _Row { start, end }

/// The All day switch's size, as a share of a [Switch]'s.
const double _allDaySwitchScale = 0.75;

/// A Start or End row of the editor: [label] above a field whose tap,
/// [onTap], opens or closes the row's picker. The label lies 4 pixels in
/// from the field's start and 2 above it, in the theme's small label style
/// in a bold weight, in the kit theme's field label colour, or where [error] in
/// its error colour. The field shows a 20-pixel clock icon, then 10 pixels
/// after it [day] and, where not null, [time] 12 pixels after the day under
/// [timeKey], in the theme's medium body style, all in
/// the kit theme's field text colour. A box of its surface colour with corners
/// rounded by 8 and a 1-pixel border holds them, 8 pixels in at its sides
/// and 6 at its top and bottom inside the border, its content at least
/// [_contentHeight] high. Its border is its field outline colour, or
/// where [error] its error colour, and while [open] its primary colour, to
/// which it moves over its standard motion, at once where that motion's
/// duration is zero. A row with no [onTap], which takes no input, shows
/// its icon, day and time in its disabled field text colour
/// with no fill, and no border unless [error] outlines it, 2 pixels in at
/// its top and bottom, as text rather than a field. The day and the time
/// keep to one line, and shrink together to fit a field too narrow for
/// them, as a 12-hour time in a narrow form or under a large text scale,
/// rather than lose their end. A screen reader hears the label, the day and
/// the time as one button, expanded while [open]. A tap anywhere on the
/// field reaches [onTap], and [focusNode] is its [InkWell]'s.
class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.label,
    required this.day,
    required this.time,
    required this.timeKey,
    required this.open,
    required this.error,
    required this.focusNode,
    required this.onTap,
  });

  final String label;
  final String day;
  final String? time;
  final Key timeKey;
  final bool open;
  final bool error;
  final FocusNode focusNode;
  final VoidCallback? onTap;

  static const BorderRadius _corners = BorderRadius.all(Radius.circular(8.0));

  /// The least height of the field's content: its icon and its text.
  static const double _contentHeight = 28.0;

  /// The width of the field's border, which the content lies inside.
  static const double _borderWidth = 1.0;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final takesInput = onTap != null;
    final outlined = takesInput || error;
    final restEdge = error ? theme.error : theme.fieldOutline;
    final ink = takesInput ? theme.fieldText : theme.fieldTextDisabled;
    final valueStyle = (textTheme.bodyMedium ?? const TextStyle()).copyWith(
      color: ink,
    );
    final edge = outlined ? _borderWidth : 0.0;
    final time = this.time;
    return Semantics(
      container: true,
      button: true,
      enabled: takesInput,
      expanded: takesInput ? open : null,
      child: Column(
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
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: open ? 1.0 : 0.0),
            duration: theme.standardMotion.duration!,
            curve: theme.standardMotion.curve!,
            builder: (context, opening, child) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: takesInput ? theme.surface : null,
                  borderRadius: _corners,
                  border: outlined
                      ? Border.all(
                          color: takesInput
                              ? Color.lerp(restEdge, theme.primary, opening)!
                              : restEdge,
                          width: _borderWidth,
                        )
                      : null,
                ),
                child: child,
              );
            },
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                focusNode: focusNode,
                onTap: onTap,
                customBorder: const RoundedRectangleBorder(
                  borderRadius: _corners,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 8.0 + edge,
                    vertical: (takesInput ? 6.0 : 2.0) + edge,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: _contentHeight,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.access_time_rounded, size: 20.0, color: ink),
                        const SizedBox(width: 10.0),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(day, maxLines: 1, style: valueStyle),
                                if (time != null) ...<Widget>[
                                  const SizedBox(width: 12.0),
                                  KeyedSubtree(
                                    key: timeKey,
                                    child: Text(
                                      time,
                                      maxLines: 1,
                                      style: valueStyle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lookups the open picker has made of its [_TimeTable], in debug
/// builds; the release build counts none.
int debugSchedulePickerAsks = 0;

/// The reads the editor has made of its check's day ranges,
/// [CalendarScheduleCheck.firstStartDay] and
/// [CalendarScheduleCheck.endDays], in debug builds; the release build
/// counts none.
int debugScheduleDayRangeAsks = 0;

/// Which times of [row]'s time picker, from [min] to [max], the picker
/// offers under [check], whose schedule lies on the day the picker shows:
/// each time's check is [CalendarScheduleCheck.withSchedule] of the
/// schedule with that time, or [check] itself at the row's own time; the
/// witnesses are the times on the [slot] grid whose check has
/// [CalendarScheduleCheck.timesChecked], or every time on it where none
/// has; and a time is offered where each of its problems is a problem of
/// every witness. A time outside [min] to [max] is not offered. The grid's
/// times are computed at the first lookup, and a time off it, as a stored
/// item's own, at each.
class _TimeTable<T> {
  _TimeTable({
    required this.check,
    required this.row,
    required this.min,
    required this.max,
    required this.slot,
  });

  final CalendarScheduleCheck<T> check;
  final _Row row;
  final int min;
  final int max;
  final int slot;

  List<bool>? _offered;

  /// The problems every witness's check names; null before the first
  /// lookup.
  Set<CalendarScheduleProblem>? _shared;

  /// The first time on the grid at or after [min].
  int get _first {
    return (min + slot - 1) ~/ slot * slot;
  }

  /// The check of the schedule with the row's time at [time].
  CalendarScheduleCheck<T> _checkAt(int time) {
    final schedule = check.schedule;
    final start = row == _Row.start;
    if (time == (start ? schedule.startMinute : schedule.endMinute)) {
      return check;
    }
    return check.withSchedule(
      start ? schedule.withStartMinute(time) : schedule.withEndMinute(time),
    );
  }

  /// Whether the picker offers [minute].
  bool offers(int minute) {
    assert(() {
      debugSchedulePickerAsks++;
      return true;
    }());
    if (minute < min || minute > max) {
      return false;
    }
    final offered = _offered ??= _compute();
    final first = _first;
    if (minute >= first && (minute - first) % slot == 0) {
      return offered[(minute - first) ~/ slot];
    }
    return _checkAt(minute).problems.every(_shared!.contains);
  }

  List<bool> _compute() {
    final checks = <CalendarScheduleCheck<T>>[
      for (var time = _first; time <= max; time += slot) _checkAt(time),
    ];
    var witnesses = checks.where((each) {
      return each.timesChecked;
    });
    if (witnesses.isEmpty) {
      witnesses = checks;
    }
    Set<CalendarScheduleProblem>? shared;
    for (final witness in witnesses) {
      final problems = witness.problems.toSet();
      shared = shared == null ? problems : shared.intersection(problems);
    }
    final every = _shared = shared ?? <CalendarScheduleProblem>{};
    return <bool>[
      for (final each in checks) each.problems.every(every.contains),
    ];
  }
}

/// The times [row]'s time picker offers on a day under [check], in [hours]
/// on the [slot] grid: the first and last of them ([boundsOn]), and which
/// it offers ([offers]), as a [_TimeTable] of the schedule with the row's
/// day on that day answers. Keeps the table of the row's own day, and of
/// the last other day asked of, as a tap on a day asks of the day it picks.
/// The editor keeps one while its check, hours and slot stay, so [offers]
/// keeps one identity, by which the picker keeps the answers it has.
class _RowTimes<T> {
  _RowTimes({
    required this.check,
    required this.row,
    required this.hours,
    required this.slot,
    required this.zone,
  });

  final CalendarScheduleCheck<T> check;
  final _Row row;
  final CalendarDayHours hours;
  final int slot;

  /// The zone the schedule's times are on; none for the device's.
  final Location? zone;

  /// The table of the row's own day; null before its first lookup.
  _TimeTable<T>? _own;

  /// The table of the last other day asked of, by its day number.
  ({int day, _TimeTable<T> table})? _other;

  /// Whether these are the times for these parameters.
  bool holds(
    CalendarScheduleCheck<T> check,
    _Row row,
    CalendarDayHours hours,
    int slot,
    Location? zone,
  ) {
    return identical(this.check, check) &&
        this.row == row &&
        this.hours == hours &&
        this.slot == slot &&
        this.zone == zone;
  }

  /// The schedule with the row's day moved to [day]; the start's end moves
  /// by as many days.
  CalendarSchedule _scheduleOn(DateTime day) {
    final schedule = check.schedule;
    return row == _Row.start
        ? schedule.withStartDay(day)
        : schedule.withEndDay(day);
  }

  /// The first and last time the picker offers on [day]: the start's the
  /// hours' starts; the end's the hours' ends, on the start's day only
  /// those whose instant is after the start's, or where the start leaves no
  /// such end in the hours its own time alone.
  ({int min, int max}) boundsOn(DateTime day) {
    return _boundsOf(_scheduleOn(day));
  }

  ({int min, int max}) _boundsOf(CalendarSchedule schedule) {
    if (row == _Row.start) {
      return (min: hours.start, max: math.max(hours.start, hours.end - slot));
    }
    var min = hours.start + slot;
    var max = hours.end;
    if (!schedule.spansDays) {
      min = math.max(min, _firstEndAfterStart(schedule, min));
    }
    if (min > max) {
      min = schedule.endMinute;
      max = schedule.endMinute;
    }
    return (min: min, max: max);
  }

  /// The least end minute from [from] to [schedule]'s start minute plus one
  /// whose end, in the pass [CalendarSchedule.withEndMinute] keeps, lies
  /// after the start as instants on [zone]'s clock, for a timed [schedule]
  /// that ends on its start day; the start minute plus one where none
  /// does. A later-pass end can read a wall minute before the start's only
  /// where the start day's clock repeats a stretch
  /// ([CalendarDates.repeatedStretchOf]), so only there is the clock read,
  /// by bisection over the minutes, as the ends rise with the minute in
  /// one pass; elsewhere, and where the clock skips an edge, the start
  /// minute plus one.
  int _firstEndAfterStart(CalendarSchedule schedule, int from) {
    final after = schedule.startMinute + 1;
    if (schedule.isAllDay ||
        CalendarDates.repeatedStretchOf(
              CalendarDates.dateOfDayNumber(
                CalendarDates.dayNumber(schedule.startDay),
                zone: zone,
              ),
            ) ==
            Duration.zero ||
        schedule.timesOn(zone) == null) {
      return after;
    }
    var low = from;
    var high = after;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final times = schedule.withEndMinute(middle).timesOn(zone);
      if (times != null && times.end.isAfter(times.start)) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }

  /// Whether the picker offers [minute] on [day].
  bool offers(DateTime day, int minute) {
    final number = CalendarDates.dayNumber(day);
    final schedule = check.schedule;
    final own = row == _Row.start ? schedule.startDay : schedule.endDay;
    if (number == CalendarDates.dayNumber(own)) {
      return (_own ??= _tableOf(check)).offers(minute);
    }
    var other = _other;
    if (other == null || other.day != number) {
      other = (
        day: number,
        table: _tableOf(check.withSchedule(_scheduleOn(day))),
      );
      _other = other;
    }
    return other.table.offers(minute);
  }

  _TimeTable<T> _tableOf(CalendarScheduleCheck<T> check) {
    final bounds = _boundsOf(check.schedule);
    return _TimeTable<T>(
      check: check,
      row: row,
      min: bounds.min,
      max: bounds.max,
      slot: slot,
    );
  }
}

/// The state of a [CalendarScheduleEditor], which finds the row a message of
/// [CalendarScheduleEditor.errors] shows on.
final class CalendarScheduleEditorState<T>
    extends State<CalendarScheduleEditor<T>> {
  /// The row whose picker is open; none where null.
  _Row? _open;

  /// How many times each row has opened its picker, which keys the row's
  /// picker, so that each opening builds a new one, on [_showsTime] and
  /// [_dayPickerView].
  int _startOpenings = 0;
  int _endOpenings = 0;

  /// Whether either picker's view control last turned it to its time
  /// picker, which the next one opens on; read only as a picker is made, so
  /// a change needs no build.
  bool _showsTime = false;

  /// The view either day picker last turned to, which the next one opens
  /// on; read only as a picker is made, so a change needs no build.
  CalendarDayPickerView _dayPickerView = const CalendarDayPickerView();

  /// Each row's picker's times, kept across builds while they hold.
  final Map<_Row, _RowTimes<T>> _times = <_Row, _RowTimes<T>>{};

  /// The check [_startRange] and [_endRange] were read of; none before a
  /// picker first builds.
  CalendarScheduleCheck<T>? _rangedCheck;

  /// The first and last day the Start row's and the End row's day pickers
  /// take, null for none.
  ({DateTime? first, DateTime? last}) _startRange = (first: null, last: null);
  ({DateTime? first, DateTime? last}) _endRange = (first: null, last: null);

  final FocusNode _startNode = FocusNode(debugLabel: "Start");
  final FocusNode _endNode = FocusNode(debugLabel: "End");

  /// The nodes of the [Focus] around each row, which take the focus back
  /// as a row that takes no input closes its picker: an [InkWell] with no
  /// tap takes none.
  final FocusNode _startRestNode = FocusNode(
    debugLabel: "Start rest",
    skipTraversal: true,
  );
  final FocusNode _endRestNode = FocusNode(
    debugLabel: "End rest",
    skipTraversal: true,
  );

  /// The nodes of the [Focus] around each row's picker, which have the
  /// focus while a control of the picker does.
  final FocusNode _startPanelNode = FocusNode(
    debugLabel: "Start picker",
    canRequestFocus: false,
    skipTraversal: true,
  );
  final FocusNode _endPanelNode = FocusNode(
    debugLabel: "End picker",
    canRequestFocus: false,
    skipTraversal: true,
  );

  final FocusNode _allDayNode = FocusNode(debugLabel: "All day");

  @override
  void dispose() {
    _startNode.dispose();
    _endNode.dispose();
    _startRestNode.dispose();
    _endRestNode.dispose();
    _startPanelNode.dispose();
    _endPanelNode.dispose();
    _allDayNode.dispose();
    super.dispose();
  }

  CalendarSchedule get _schedule {
    return widget.check.schedule;
  }

  CalendarScheduleOptions get _options {
    return widget.check.options;
  }

  bool get _startLocked {
    return widget.locked || widget.check.startFixed;
  }

  void _change(CalendarSchedule schedule) {
    if (schedule != _schedule) {
      widget.onChanged(schedule);
    }
  }

  /// Whether [row] takes input: Start where neither the editor is locked
  /// nor the start fixed; End where the editor is not locked and the
  /// schedule is timed, or the options take spanning days, or the schedule
  /// spans them.
  bool _takesInput(_Row row) {
    if (row == _Row.start) {
      return !_startLocked;
    }
    final schedule = _schedule;
    return !widget.locked &&
        (!schedule.isAllDay || _options.spansDays || schedule.spansDays);
  }

  /// The node of [row]'s [InkWell].
  FocusNode _nodeOf(_Row row) {
    return row == _Row.start ? _startNode : _endNode;
  }

  /// The node of the [Focus] around [row].
  FocusNode _restNodeOf(_Row row) {
    return row == _Row.start ? _startRestNode : _endRestNode;
  }

  /// The node of the [Focus] around [row]'s picker.
  FocusNode _panelNodeOf(_Row row) {
    return row == _Row.start ? _startPanelNode : _endPanelNode;
  }

  /// The context of the row that shows the message of
  /// [CalendarScheduleEditor.errors] keyed [key], `start` or `end`, built in every
  /// build; null before the editor first builds.
  BuildContext? errorFieldOf(String key) {
    return _restNodeOf(key == "start" ? _Row.start : _Row.end).context;
  }

  /// The context of the Start row, whose box tells where it lies; null
  /// before the editor builds.
  BuildContext? get startRowContext {
    return _startRestNode.context;
  }

  /// Opens [row]'s picker, closing the open one, or closes [row]'s where it
  /// is open, the row taking the focus. A spin of a time picker's columns
  /// that the tap cuts off reports nothing: a picker whose row is not the
  /// open one has a null `onChanged`.
  void _tapRow(_Row row) {
    if (_open == row) {
      setState(() {
        _open = null;
      });
      // Made before the next frame, so a control of the closing picker no
      // longer holds the focus as the panel shrinks and leaves the tree.
      if (_takesInput(row)) {
        _nodeOf(row).requestFocus();
      } else {
        _restNodeOf(row).requestFocus();
      }
      return;
    }
    setState(() {
      _open = row;
      if (row == _Row.start) {
        _startOpenings++;
      } else {
        _endOpenings++;
      }
    });
    _nodeOf(row).requestFocus();
  }

  /// The label and field of [row], the label [kit]'s, the field showing the
  /// row's day with its weekday ([MaterialLocalizations.formatMediumDate])
  /// and, for a timed schedule, its time, both outlined and labelled in the
  /// error colour where [error]; the field's tap opens or closes the row's
  /// picker.
  Widget _rowButton(
    _Row row, {
    required bool error,
    required CalendarKitLocalizations kit,
  }) {
    final schedule = _schedule;
    final start = row == _Row.start;
    final open = _open == row;
    return Focus(
      key: start ? scheduleStartKey : scheduleEndKey,
      focusNode: _restNodeOf(row),
      child: _RowButton(
        label: start ? kit.startLabel : kit.endLabel,
        day: MaterialLocalizations.of(
          context,
        ).formatMediumDate(start ? schedule.startDay : schedule.endDay),
        time: schedule.isAllDay
            ? null
            : CalendarLocalizations.of(context).formatTime(
                start ? schedule.startMinute : schedule.endMinute,
                widget.hourLabelFormat,
              ),
        timeKey: start ? scheduleStartTimeKey : scheduleEndTimeKey,
        open: open,
        error: error,
        focusNode: _nodeOf(row),
        onTap: open || _takesInput(row)
            ? () {
                _tapRow(row);
              }
            : null,
      ),
    );
  }

  /// The times of [row]'s picker: the kept ones where they hold for the
  /// editor's check, hours and slot, and new ones otherwise.
  _RowTimes<T> _timesOf(_Row row) {
    final check = widget.check;
    final hours = widget.hours;
    final slot = widget.minuteStep;
    final zone = widget.store.zone;
    final times = _times[row];
    if (times != null && times.holds(check, row, hours, slot, zone)) {
      return times;
    }
    return _times[row] = _RowTimes<T>(
      check: check,
      row: row,
      hours: hours,
      slot: slot,
      zone: zone,
    );
  }

  /// Moves [row]'s day to [day], and its time to [minute] where not null.
  void _pick(_Row row, DateTime day, int? minute) {
    final date = CalendarDates.dateOnly(day);
    final schedule = _schedule;
    if (row == _Row.start) {
      final moved = schedule.withStartDay(date);
      _change(
        minute == null || moved.isAllDay
            ? moved
            : moved.withStartMinute(minute),
      );
    } else {
      final moved = schedule.withEndDay(date);
      _change(
        minute == null || moved.isAllDay ? moved : moved.withEndMinute(minute),
      );
    }
  }

  /// The All day switch, at [_allDaySwitchScale] of a [Switch]'s size, 8
  /// pixels after its label, [CalendarLocalizations.allDay] of [strings],
  /// which takes no tap.
  Widget _allDayRow(
    CalendarSchedule schedule,
    bool startLocked,
    CalendarLocalizations strings,
  ) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: <Widget>[
          Text(
            strings.allDay,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: startLocked
                  ? theme.disabledColor
                  : theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 8.0),
          // A FittedBox scales the switch, its layout and its touch target
          // included, to the box's height.
          SizedBox(
            height: kMinInteractiveDimension * _allDaySwitchScale,
            child: FittedBox(
              child: Switch(
                key: scheduleAllDayKey,
                value: schedule.isAllDay,
                focusNode: _allDayNode,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onChanged: startLocked
                    ? null
                    : (on) {
                        // The open picker's time view and view control go
                        // away; the focus a control of the picker held
                        // moves to the switch, not to the scope's last
                        // focused node.
                        final open = _open;
                        if (on && open != null && _panelNodeOf(open).hasFocus) {
                          _allDayNode.requestFocus();
                        }
                        _change(schedule.withAllDay(on));
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The first and last day [row]'s day picker takes: Start's from the
  /// check's [CalendarScheduleCheck.firstStartDay] with no last day, End's
  /// the check's [CalendarScheduleCheck.endDays]. Both rows' are read anew
  /// only under a check other than the one they were read of.
  ({DateTime? first, DateTime? last}) _dayRangeOf(_Row row) {
    final check = widget.check;
    if (!identical(check, _rangedCheck)) {
      assert(() {
        debugScheduleDayRangeAsks++;
        return true;
      }());
      _rangedCheck = check;
      _startRange = (first: check.firstStartDay, last: null);
      final ends = check.endDays;
      _endRange = (first: ends.first, last: ends.last);
    }
    return row == _Row.start ? _startRange : _endRange;
  }

  /// [row]'s picker, whose row's key is its
  /// [CalendarDateTimePicker.subject]: its day picker on the week or month
  /// of the row's day, that day selected and [CalendarScheduleEditor.now]'s today
  /// ringed, taking the days of [_dayRangeOf], End's browsing back no
  /// further than the first of them; and for a timed schedule its time
  /// picker on the row's time, offering the times of [_timesOf]. Keyed by
  /// the row's openings, so each opening builds a new one, on the picker
  /// either row's control last turned to, [_showsTime], and its day picker
  /// on the view either picker last turned to, [_dayPickerView]. It takes
  /// no pick while its panel closes or where the row takes no input.
  Widget _picker(_Row row) {
    final schedule = _schedule;
    final start = row == _Row.start;
    final range = _dayRangeOf(row);
    final times = _timesOf(row);
    return CalendarDateTimePicker<T>(
      key: ValueKey<int>(start ? _startOpenings : _endOpenings),
      day: start ? schedule.startDay : schedule.endDay,
      minute: schedule.isAllDay
          ? null
          : start
          ? schedule.startMinute
          : schedule.endMinute,
      onChanged: _open != row || !_takesInput(row)
          ? null
          : (day, minute) {
              _pick(row, day, minute);
            },
      store: widget.store,
      today: widget.now().today,
      firstDay: range.first,
      lastDay: range.last,
      firstColumn: widget.firstColumn,
      daysToEdges: true,
      browsesBeforeFirstDay: start,
      initialView: _dayPickerView,
      onViewChanged: (view) {
        _dayPickerView = view;
      },
      hourLabelFormat: widget.hourLabelFormat,
      minuteStep: widget.minuteStep,
      timeBoundsOf: times.boundsOn,
      isTimeEnabled: times.offers,
      hapticFeedback: true,
      subject: start ? scheduleStartKey : scheduleEndKey,
      initialShowsTime: _showsTime,
      onShowsTimeChanged: (shows) {
        _showsTime = shows;
      },
    );
  }

  /// The Start or End row of [row], above the panel that holds its picker:
  /// [error] shows under the row's field, in [theme]'s error colour, and
  /// outlines it and colours its label in that colour; the label is
  /// [kit]'s. The button and the panel keep their places in the tree
  /// whichever way All day turns, and with them the panel's state and the
  /// button's focus: a [Focus] that leaves the tree drops its focus. So
  /// does each row as the All day switch above it comes or goes: a row's
  /// outermost widget is a [Column], and the switch's row a
  /// [MergeSemantics], which the editor's [Column] does not match to it.
  Widget _row(
    _Row row,
    String? error,
    CalendarKitThemeData theme,
    CalendarKitLocalizations kit,
  ) {
    final start = row == _Row.start;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _rowButton(row, error: error != null, kit: kit),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6.0),
            child: Text(
              error,
              key: start ? scheduleStartErrorKey : scheduleEndErrorKey,
              style: TextStyle(color: theme.error, fontSize: 12.0),
            ),
          ),
        _PickerPanel(
          key: start ? scheduleStartPanelKey : scheduleEndPanelKey,
          open: _open == row,
          field: _restNodeOf(row),
          builder: (context) {
            return Focus(focusNode: _panelNodeOf(row), child: _picker(row));
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final schedule = _schedule;
    final errors = widget.errors;
    final allDayShows = _options.allowsAllDay || schedule.isAllDay;
    final children = <Widget>[
      if (allDayShows)
        _allDayRow(schedule, _startLocked, CalendarLocalizations.of(context)),
      _row(_Row.start, errors["start"], theme, kit),
      _row(_Row.end, errors["end"], theme, kit),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var index = 0; index < children.length; index++) ...<Widget>[
          if (index > 0) const SizedBox(height: 12.0),
          children[index],
        ],
      ],
    );
  }
}

/// How far past its sides the picker panel shows what its pickers paint;
/// the sheet's page keeps a wider margin around the editor.
const double _panelOverhang = 16.0;

/// Clips to its box's height, and [_panelOverhang] past each of its sides.
class _OverhangClipper extends CustomClipper<Rect> {
  const _OverhangClipper();

  @override
  Rect getClip(Size size) {
    return Rect.fromLTRB(
      -_panelOverhang,
      0.0,
      size.width + _panelOverhang,
      size.height,
    );
  }

  /// The clip itself, which reaches past the box, rather than the box
  /// [CustomClipper.getApproximateClipRect] takes by default.
  @override
  Rect getApproximateClipRect(Size size) {
    return getClip(size);
  }

  @override
  bool shouldReclip(_OverhangClipper oldClipper) {
    return false;
  }
}

/// The panel under a Start or End row that holds the row's picker, which
/// [builder] builds only while the panel shows. The panel and its picker
/// span the editor, as the row does, and the panel clips [_panelOverhang]
/// past its sides, so what the picker paints a little past them shows.
/// As [open] turns true the panel grows from no height to the picker's
/// over the kit theme's [CalendarKitThemeData.standardMotion], the picker
/// fading in over the motion's first half, and as it turns false it
/// shrinks over the motion, the picker fading out over its last half. Each
/// eases on the motion's curve whichever way it runs, its reverse curve
/// ([CalendarKitThemeData.standardReverseCurve]) on the way back, so a
/// closing eases as an opening does. All of it happens at once where the
/// motion's duration is zero, as [CalendarKitTheme.of] gives it where the
/// platform asks for no animations, a motion under way included; the panel
/// shows nothing once closed.
///
/// Once it has opened, and where its picker grows once it rests, as a day
/// picker unfolds into its month or the picker turns to a taller view, it
/// scrolls into view:
/// the row, whose [Focus] has [field] for its node, where the row lies
/// before the visible part of the form, then the panel where it lies past
/// it, the panel winning where both do not fit, in one scroll over the
/// standard motion, or at once where its duration is zero. A picker that grows over a motion or under a pointer is
/// revealed once that motion has ended and the pointer has lifted.
class _PickerPanel extends StatefulWidget {
  const _PickerPanel({
    super.key,
    required this.open,
    required this.field,
    required this.builder,
  });

  final bool open;
  final FocusNode field;
  final WidgetBuilder builder;

  @override
  State<_PickerPanel> createState() {
    return _PickerPanelState();
  }
}

class _PickerPanelState extends State<_PickerPanel>
    with SingleTickerProviderStateMixin {
  /// The share of the motion, from the panel's closed end, over which the
  /// picker fades.
  static const double _fadeShare = 0.5;

  late final AnimationController _controller;

  /// [_controller] on the standard motion's curve, which the panel's
  /// height reads.
  late final CurvedAnimation _curved;

  /// The first [_fadeShare] of [_controller] on the standard motion's
  /// curve, which the picker's opacity reads. [CurvedAnimation] keeps the curve of the
  /// direction a motion started in until the motion ends, so a reversal
  /// mid-motion keeps the opacity continuous.
  late final CurvedAnimation _fade;

  /// Whether the picker grew, while the panel was open with no motion of
  /// its own under way, and has not been revealed since.
  bool _grown = false;

  /// Whether the picker grew since [_revealGrowth] last looked.
  bool _growing = false;

  /// Whether [_revealGrowth] waits among the post-frame callbacks.
  bool _growthQueued = false;

  /// The pointers down on the panel's picker.
  int _pointers = 0;

  /// [_revealGrowth], torn off once.
  late final void Function(Duration) _revealGrowthCallback = _revealGrowth;

  /// The kit theme's standard motion, as [didChangeDependencies] last
  /// resolved it, which [_reveal] scrolls over.
  late AnimationStyle _standard;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.open ? 1.0 : 0.0,
    )..addStatusListener(_statusChanged);
    // The standard motion's curves replace these in didChangeDependencies,
    // which runs before the first build.
    _curved = CurvedAnimation(parent: _controller, curve: Curves.linear);
    _fade = CurvedAnimation(parent: _controller, curve: Curves.linear);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = CalendarKitTheme.of(context);
    final standard = _standard = theme.standardMotion;
    final curve = standard.curve!;
    // A reverse reads its curve from 1 down to 0, so the reverse curve,
    // the flip of the curve where the theme gives none, eases a closing as
    // the curve eases an opening.
    final reverse = theme.standardReverseCurve;
    _curved
      ..curve = curve
      ..reverseCurve = reverse;
    _fade
      ..curve = Interval(0.0, _fadeShare, curve: curve)
      ..reverseCurve = Interval(0.0, _fadeShare, curve: reverse);
    _retime(_controller, standard.duration!);
  }

  /// Gives [controller] [duration]. A running motion keeps the duration it
  /// started with, so it starts again from where it is, toward the same
  /// end, under the new one.
  static void _retime(AnimationController controller, Duration duration) {
    if (duration == controller.duration) {
      return;
    }
    controller.duration = duration;
    if (controller.isAnimating) {
      if (controller.status == AnimationStatus.forward) {
        controller.forward();
      } else {
        controller.reverse();
      }
    }
  }

  @override
  void didUpdateWidget(_PickerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open != oldWidget.open) {
      if (widget.open) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Drops the picker once the panel has closed, and reveals the panel once
  /// it has opened. Under a zero duration both come inside
  /// [didUpdateWidget] or [didChangeDependencies], during a build.
  void _statusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      setState(() {});
    } else if (status == AnimationStatus.completed && widget.open) {
      _revealAfterFrame();
    }
  }

  /// Scrolls the row and then the panel into view after the frame, once
  /// the panel has its height. The row can lie before the view where a
  /// panel above it has closed as this one opened.
  void _revealAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _reveal();
      }
    });
  }

  /// Scrolls the form the least that shows the row's leading edge, and
  /// then the panel's trailing edge, which wins where both do not fit: over
  /// [_standard], or at once where its duration is zero, as
  /// [ScrollPosition.animateTo] takes only a positive duration.
  void _reveal() {
    final position = Scrollable.maybeOf(context)?.position;
    final panel = context.findRenderObject();
    if (position == null || panel == null) {
      return;
    }
    var target = position.pixels;
    final field = widget.field.context?.findRenderObject();
    if (field != null) {
      final viewport = RenderAbstractViewport.of(field);
      target = math.min(target, viewport.getOffsetToReveal(field, 0.0).offset);
    }
    final viewport = RenderAbstractViewport.of(panel);
    target = math.max(target, viewport.getOffsetToReveal(panel, 1.0).offset);
    target = clampDouble(
      target,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) {
      return;
    }
    final duration = _standard.duration!;
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      position.animateTo(target, duration: duration, curve: _standard.curve!);
    }
  }

  /// [_GrowthBox] laid the picker out taller than before. A growth while
  /// the panel opens needs nothing: its opening reveals it.
  void _grew() {
    if (!widget.open || !_controller.isCompleted) {
      return;
    }
    _grown = true;
    _growing = true;
    _queueGrowthReveal();
  }

  void _queueGrowthReveal() {
    if (_growthQueued) {
      return;
    }
    _growthQueued = true;
    WidgetsBinding.instance.addPostFrameCallback(_revealGrowthCallback);
  }

  /// Reveals a grown picker once its height holds: after a frame in which
  /// it grew, as each frame of a day picker's unfold or of its time's
  /// showing does, this asks again after the next frame, which it
  /// schedules, since no motion may be left to; a pointer down on the
  /// picker asks again as it lifts. So a growth over many frames is
  /// revealed once, a frame after it ends, whatever other motion runs.
  void _revealGrowth(Duration timeStamp) {
    _growthQueued = false;
    if (!mounted || !_grown || _pointers > 0) {
      return;
    }
    if (_growing) {
      _growing = false;
      _queueGrowthReveal();
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    _grown = false;
    if (widget.open && _controller.isCompleted) {
      _reveal();
    }
  }

  void _pointerDown(PointerDownEvent event) {
    _pointers++;
  }

  void _pointerUp(PointerEvent event) {
    _pointers--;
    if (_pointers == 0 && _grown && mounted) {
      _queueGrowthReveal();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    return FadeTransition(
      opacity: _fade,
      // A SizeTransition of the panel's height, but for its clip, which
      // reaches past the panel's sides as the one inside it does.
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, child) {
          return ClipRect(
            clipper: const _OverhangClipper(),
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: math.max(_curved.value, 0.0),
              child: child,
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.only(top: 12.0),
          child: ClipRect(
            clipper: const _OverhangClipper(),
            child: Listener(
              onPointerDown: _pointerDown,
              onPointerUp: _pointerUp,
              onPointerCancel: _pointerUp,
              child: _GrowthBox(onGrow: _grew, child: widget.builder(context)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays [child] out as it is, and tells [onGrow] where it lays it out
/// taller than it last did.
class _GrowthBox extends SingleChildRenderObjectWidget {
  const _GrowthBox({required this.onGrow, required super.child});

  final VoidCallback onGrow;

  @override
  _RenderGrowthBox createRenderObject(BuildContext context) {
    return _RenderGrowthBox(onGrow: onGrow);
  }

  @override
  void updateRenderObject(BuildContext context, _RenderGrowthBox renderObject) {
    renderObject.onGrow = onGrow;
  }
}

class _RenderGrowthBox extends RenderProxyBox {
  _RenderGrowthBox({required this.onGrow});

  VoidCallback onGrow;

  /// The height of the last layout; null before the first.
  double? _laidOutHeight;

  @override
  void performLayout() {
    super.performLayout();
    final last = _laidOutHeight;
    _laidOutHeight = size.height;
    if (last != null && size.height > last) {
      onGrow();
    }
  }
}
