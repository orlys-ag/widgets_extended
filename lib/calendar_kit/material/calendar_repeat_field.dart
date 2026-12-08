/// The repeat field, [CalendarRepeatField]: how a series repeats, picked
/// from presets for its start date and refined in an inline panel.
library;

import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import '../foundation/calendar_repeat.dart';
import 'calendar_kit_theme.dart';
import 'calendar_labeled_form_field.dart';

/// The key of the repeat field's menu button.
const ValueKey<String> repeatMenuKey = ValueKey<String>("repeat-menu");

/// The key of the repeat field's day picker of an ending's date.
const ValueKey<String> repeatEndDateKey = ValueKey<String>("repeat-end-date");

/// A menu item's value: [repeat], null for no repeat, wrapped so a pick of
/// no repeat reaches `PopupMenuButton.onSelected`.
final class _RepeatChoice {
  const _RepeatChoice(this.repeat);

  final CalendarRepeat? repeat;
}

/// The kinds of ending the panel's segments offer.
enum _Ending { never, date, count }

/// The style of the panel's segments, as compact as the settings sheet's.
const ButtonStyle _compactButtons = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero),
);

/// How a series repeats, a controlled field: it shows [value] and reports
/// each change through [onChanged], where null means no repeat.
///
/// Under its label, [CalendarKitLocalizations.repeatLabel], a face shows
/// [value]'s summary ([calendarRecurrenceSummaryOf]), or
/// [CalendarKitLocalizations.doesNotRepeatLabel] for none, and opens a menu
/// on the kit theme's [CalendarKitThemeData.quickMotion]. The menu offers
/// "Does not repeat" where [offersNone], then the presets of [startDate] at
/// an interval of 1: daily, weekly on its weekday, monthly on its day of
/// the month, monthly on its weekday's place in its month, and on the last
/// such weekday where it is the month's last, and yearly on its date. A
/// pick keeps [value]'s ending. Under the face, for a value of the five
/// kinds the scheduling module gives, an inline panel holds the interval's
/// stepper, a weekly rule's weekday buttons, which keep [startDate]'s
/// weekday, and the ending's segments, Never, On date and After, with a day
/// picker of the date from [startDate] on, or a stepper of the count. The
/// panel shows and hides at once.
///
/// The field moves no value itself: its host moves [value] with its start
/// date through [CalendarRepeat.startingOn], as the entry form does.
///
/// A null [onChanged] shows the face alone and takes no input. Under
/// [locked], the face's menu and the panel stay laid out and take no input,
/// as the entry form's other controls stay laid out and disabled while it
/// saves. [firstColumn] is the weekday column a week starts on, and
/// [today] the day the day picker rings, the device's where it is null.
class CalendarRepeatField extends StatelessWidget {
  /// The field of [value] for a series first on [startDate].
  const CalendarRepeatField({
    super.key,
    required this.value,
    required this.startDate,
    required this.onChanged,
    this.locked = false,
    this.firstColumn = 0,
    this.offersNone = true,
    this.today,
  });

  /// How the series repeats; null for no repeat.
  final CalendarRepeat? value;

  /// The series' first date, whose presets the menu offers.
  final DateTime startDate;

  /// Reports each change; null shows the face alone and takes no input.
  final ValueChanged<CalendarRepeat?>? onChanged;

  /// Whether the field takes no input while keeping its face's menu and its
  /// panel laid out.
  final bool locked;

  /// The weekday column a week starts on, 0 for Monday to 6 for Sunday:
  /// the first of the weekday buttons and of the day picker's weeks, and the
  /// week start of the weekly preset. A weekday picked keeps the week start
  /// of [value]'s rule, which decides the weeks its interval counts.
  final int firstColumn;

  /// Whether the menu offers no repeat.
  final bool offersNone;

  /// The day the day picker rings as today; null for the device's.
  final DateTime? today;

  /// The presets of [startDate] at an interval of 1.
  List<CalendarRecurrenceRule> _presets() {
    final column = CalendarDates.weekdayColumn(startDate);
    return <CalendarRecurrenceRule>[
      CalendarDailyRecurrence(),
      CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(<int>[
          column,
        ], firstColumn: firstColumn),
      ),
      CalendarMonthlyRecurrence(day: startDate.day),
      CalendarMonthlyWeekdayRecurrence(
        weekday: column,
        ordinal: (startDate.day - 1) ~/ DateTime.daysPerWeek + 1,
      ),
      if (CalendarDates.addDays(startDate, DateTime.daysPerWeek).month !=
          startDate.month)
        CalendarMonthlyWeekdayRecurrence(weekday: column, ordinal: -1),
      CalendarYearlyRecurrence(month: startDate.month, day: startDate.day),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final strings = CalendarKitLocalizations.of(context);
    final calendarStrings = CalendarLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final value = this.value;
    final onChanged = this.onChanged;
    final inputStyle = CalendarLabeledFormField.inputStyleOf(
      theme,
      textTheme,
      enabled: onChanged == null || !locked,
    );
    String summaryOf(CalendarRepeat repeat) {
      return calendarRecurrenceSummaryOf(
        repeat,
        strings: strings,
        calendarStrings: calendarStrings,
      );
    }

    final faceText = Text(
      value == null ? strings.doesNotRepeatLabel : summaryOf(value),
      style: inputStyle,
    );
    Widget face = InputDecorator(
      decoration: const InputDecoration().applyDefaults(
        CalendarLabeledFormField.decorationThemeOf(theme),
      ),
      child: onChanged == null
          ? faceText
          : Row(
              children: <Widget>[
                Expanded(child: faceText),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 20.0,
                  color: inputStyle.color,
                ),
              ],
            ),
    );
    if (onChanged == null) {
      return CalendarLabeledFormField(label: strings.repeatLabel, child: face);
    }
    final ending = value?.ending ?? const CalendarRecurrenceEnd.never();
    face = PopupMenuButton<_RepeatChoice>(
      key: repeatMenuKey,
      tooltip: strings.repeatLabel,
      enabled: !locked,
      popUpAnimationStyle: theme.quickMotion,
      color: theme.surface,
      onSelected: (choice) {
        onChanged(choice.repeat);
      },
      itemBuilder: (context) {
        return <PopupMenuEntry<_RepeatChoice>>[
          if (offersNone)
            PopupMenuItem<_RepeatChoice>(
              value: const _RepeatChoice(null),
              child: Text(strings.doesNotRepeatLabel),
            ),
          for (final rule in _presets())
            PopupMenuItem<_RepeatChoice>(
              value: _RepeatChoice(CalendarRepeat(rule: rule, ending: ending)),
              child: Text(summaryOf(CalendarRepeat(rule: rule))),
            ),
        ];
      },
      child: face,
    );
    final children = <Widget>[
      CalendarLabeledFormField(label: strings.repeatLabel, child: face),
      if (value != null && _intervalOf(value.rule) != null)
        ..._panel(value, onChanged, strings, calendarStrings),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var index = 0; index < children.length; index++) ...<Widget>[
          if (index > 0) const SizedBox(height: 12.0),
          children[index],
        ],
      ],
    );
  }

  /// The panel's controls for [value], a repeat of one of the five kinds.
  List<Widget> _panel(
    CalendarRepeat value,
    ValueChanged<CalendarRepeat?> onChanged,
    CalendarKitLocalizations strings,
    CalendarLocalizations calendarStrings,
  ) {
    final rule = value.rule;
    final interval = _intervalOf(rule)!;
    final ending = value.ending;
    final takes = !locked;
    void report(CalendarRepeat repeat) {
      onChanged(repeat);
    }

    final String intervalText;
    switch (rule) {
      case CalendarDailyRecurrence():
        intervalText = strings.repeatIntervalDays(interval);
      case CalendarWeeklyRecurrence():
        intervalText = strings.repeatIntervalWeeks(interval);
      case CalendarMonthlyRecurrence():
      case CalendarMonthlyWeekdayRecurrence():
        intervalText = strings.repeatIntervalMonths(interval);
      default:
        intervalText = strings.repeatIntervalYears(interval);
    }
    final count = ending.count;
    final date = ending.date;
    final kind = count != null
        ? _Ending.count
        : date != null
        ? _Ending.date
        : _Ending.never;
    return <Widget>[
      CalendarLabeledFormField(
        label: strings.repeatIntervalLabel,
        child: Row(
          children: <Widget>[
            IconButton(
              icon: const Icon(Icons.remove),
              tooltip: strings.repeatIntervalDecreaseTooltip,
              onPressed: takes && interval > 1
                  ? () {
                      report(
                        value.copyWith(rule: _withInterval(rule, interval - 1)),
                      );
                    }
                  : null,
            ),
            Expanded(child: Text(intervalText, textAlign: TextAlign.center)),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: strings.repeatIntervalIncreaseTooltip,
              onPressed: takes
                  ? () {
                      report(
                        value.copyWith(rule: _withInterval(rule, interval + 1)),
                      );
                    }
                  : null,
            ),
          ],
        ),
      ),
      if (rule is CalendarWeeklyRecurrence)
        CalendarLabeledFormField(
          label: strings.repeatWeekdaysLabel,
          child: SegmentedButton<int>(
            expandedInsets: EdgeInsets.zero,
            multiSelectionEnabled: true,
            showSelectedIcon: false,
            style: _compactButtons,
            segments: <ButtonSegment<int>>[
              for (var offset = 0; offset < DateTime.daysPerWeek; offset++)
                ButtonSegment<int>(
                  value: (firstColumn + offset) % DateTime.daysPerWeek,
                  label: Text(
                    calendarStrings.weekdayAbbreviation(
                      (firstColumn + offset) % DateTime.daysPerWeek + 1,
                    ),
                    style: const TextStyle(fontSize: 13.0),
                  ),
                ),
            ],
            selected: rule.weekdays.columns.toSet(),
            onSelectionChanged: takes
                ? (selected) {
                    report(
                      value.copyWith(
                        rule: CalendarWeeklyRecurrence(
                          weekdays: CalendarWeekdaySet.of(<int>{
                            ...selected,
                            CalendarDates.weekdayColumn(startDate),
                          }, firstColumn: rule.weekdays.firstColumn),
                          interval: interval,
                        ),
                      ),
                    );
                  }
                : null,
          ),
        ),
      CalendarLabeledFormField(
        label: strings.repeatEndsLabel,
        child: SegmentedButton<_Ending>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: _compactButtons,
          segments: <ButtonSegment<_Ending>>[
            ButtonSegment<_Ending>(
              value: _Ending.never,
              label: Text(strings.repeatEndsNeverLabel),
            ),
            ButtonSegment<_Ending>(
              value: _Ending.date,
              label: Text(strings.repeatEndsOnDateLabel),
            ),
            ButtonSegment<_Ending>(
              value: _Ending.count,
              label: Text(strings.repeatEndsAfterCountLabel),
            ),
          ],
          selected: <_Ending>{kind},
          onSelectionChanged: takes
              ? (selected) {
                  final CalendarRecurrenceEnd picked;
                  switch (selected.single) {
                    case _Ending.never:
                      picked = const CalendarRecurrenceEnd.never();
                    case _Ending.date:
                      picked = CalendarRecurrenceEnd.onDate(
                        CalendarDates.addMonths(startDate, 3),
                      );
                    case _Ending.count:
                      picked = CalendarRecurrenceEnd.afterCount(10);
                  }
                  report(value.copyWith(ending: picked));
                }
              : null,
        ),
      ),
      if (date != null)
        CalendarDayPicker<Object?>(
          key: repeatEndDateKey,
          value: date,
          firstDay: startDate,
          today: today,
          firstColumn: firstColumn,
          onChanged: takes
              ? (day) {
                  report(
                    value.copyWith(ending: CalendarRecurrenceEnd.onDate(day)),
                  );
                }
              : null,
        ),
      if (count != null)
        Row(
          children: <Widget>[
            IconButton(
              icon: const Icon(Icons.remove),
              tooltip: strings.repeatCountDecreaseTooltip,
              onPressed: takes && count > 1
                  ? () {
                      report(
                        value.copyWith(
                          ending: CalendarRecurrenceEnd.afterCount(count - 1),
                        ),
                      );
                    }
                  : null,
            ),
            Expanded(
              child: Text(
                strings.repeatCount(count),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: strings.repeatCountIncreaseTooltip,
              onPressed: takes
                  ? () {
                      report(
                        value.copyWith(
                          ending: CalendarRecurrenceEnd.afterCount(count + 1),
                        ),
                      );
                    }
                  : null,
            ),
          ],
        ),
    ];
  }

  /// The interval of [rule], one of the five kinds; null for a rule of a
  /// host's kind, which the panel does not edit.
  static int? _intervalOf(CalendarRecurrenceRule rule) {
    switch (rule) {
      case CalendarDailyRecurrence(:final interval):
      case CalendarWeeklyRecurrence(:final interval):
      case CalendarMonthlyRecurrence(:final interval):
      case CalendarMonthlyWeekdayRecurrence(:final interval):
      case CalendarYearlyRecurrence(:final interval):
        return interval;
      default:
        return null;
    }
  }

  /// [rule], one of the five kinds, with its options at [interval].
  static CalendarRecurrenceRule _withInterval(
    CalendarRecurrenceRule rule,
    int interval,
  ) {
    switch (rule) {
      case CalendarDailyRecurrence():
        return CalendarDailyRecurrence(interval: interval);
      case CalendarWeeklyRecurrence(:final weekdays):
        return CalendarWeeklyRecurrence(weekdays: weekdays, interval: interval);
      case CalendarMonthlyRecurrence(:final day):
        return CalendarMonthlyRecurrence(day: day, interval: interval);
      case CalendarMonthlyWeekdayRecurrence(:final weekday, :final ordinal):
        return CalendarMonthlyWeekdayRecurrence(
          weekday: weekday,
          ordinal: ordinal,
          interval: interval,
        );
      case CalendarYearlyRecurrence(:final month, :final day):
        return CalendarYearlyRecurrence(
          month: month,
          day: day,
          interval: interval,
        );
      default:
        return rule;
    }
  }
}
