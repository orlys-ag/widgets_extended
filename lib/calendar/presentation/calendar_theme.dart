/// The calendar's theme: every colour, shadow, text style, motion and icon
/// its views draw, and the inherited widget that hands it down.
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The colours, shadows, text styles, motion and icons the calendar's views
/// draw.
///
/// Every field is set: a parameter left out takes its built-in value, a
/// neutral light palette with the shadows, typography, motion and icons
/// the views are designed around, so `CalendarThemeData()` is a whole
/// theme, equal to [builtIn].
///
/// The text styles are partial (`inherit: true`): a view merges each over
/// the ambient [DefaultTextStyle], as [Text] does, so the host's font and
/// the bold-text setting still apply. A text style's colour is not used:
/// the view draws the text in the colour field each style's doc names.
///
/// [entryTintOpacity], [pendingEntryOpacity] and [actionLabelStyle] are
/// read by the module's default builders: the tint they fill an entry's
/// box with, the opacity they draw a pending entry at, and the Retry of a
/// failed read. [disabledOpacity], [timePickerRowStyle] and
/// [timePickerHeaderStyle] are read by the time picker,
/// `CalendarTimePicker`, which draws its Clear in [actionLabelStyle];
/// [disabledOpacity] also by the day picker, `CalendarDayPicker`, for the
/// number of a day it refuses and the name of a month its month picker
/// takes no tap on, and by the built-in header for its previous chevron
/// while that steps back no further.
///
/// [CalendarTheme] hands a theme down the tree, and [CalendarTheme.of]
/// reads it.
@immutable
final class CalendarThemeData with Diagnosticable {
  /// Creates a theme; each parameter left out takes its built-in value.
  ///
  /// Throws an [ArgumentError], in every build, naming the first field, in
  /// the order the fields are declared, outside its domain: a
  /// [todayRingWidth] under 0 or NaN; a [draggedBlockOpacity],
  /// [entryTintOpacity], [pendingEntryOpacity] or [disabledOpacity] outside
  /// 0 to 1 or NaN; a negative [motionDuration]; and a text style with
  /// `inherit: false`.
  CalendarThemeData({
    this.primary = _primary,
    this.onPrimary = _onPrimary,
    this.primaryTint = _primaryTint,
    this.background = _background,
    this.surface = _surface,
    this.outline = _outline,
    this.text = _text,
    this.textSecondary = _textSecondary,
    this.textMuted = _textMuted,
    this.error = _error,
    this.notice = _notice,
    this.noticeOutline = _noticeOutline,
    this.onNotice = _onNotice,
    this.todayRing = _todayRing,
    this.todayRingWidth = _todayRingWidth,
    this.draggedBlockOpacity = _draggedBlockOpacity,
    this.entryTintOpacity = _entryTintOpacity,
    this.pendingEntryOpacity = _pendingEntryOpacity,
    this.disabledOpacity = _disabledOpacity,
    this.gripShadows = _gripShadows,
    this.liftedBlockShadows = _liftedBlockShadows,
    this.allDayStripShadows = _allDayStripShadows,
    this.motionDuration = _motionDuration,
    this.motionCurve = _motionCurve,
    this.beforeHoursIcon = _beforeHoursIcon,
    this.afterHoursIcon = _afterHoursIcon,
    this.durationIcon = _durationIcon,
    this.entryMenuIcon = _entryMenuIcon,
    this.addEntryIcon = _addEntryIcon,
    this.repeatIcon = _repeatIcon,
    this.hourLabelStyle = _hourLabelStyle,
    this.dayHeaderWeekdayStyle = _dayHeaderWeekdayStyle,
    this.dayHeaderNumberStyle = _dayHeaderNumberStyle,
    this.blockTitleStyle = _blockTitleStyle,
    this.blockSummaryStyle = _blockSummaryStyle,
    this.detailedBlockTitleStyle = _detailedBlockTitleStyle,
    this.detailedBlockDetailStyle = _detailedBlockDetailStyle,
    this.landingLabelStyle = _landingLabelStyle,
    this.badgeStyle = _badgeStyle,
    this.noticeStyle = _noticeStyle,
    this.messageStyle = _messageStyle,
    this.monthDayNumberStyle = _monthDayNumberStyle,
    this.monthDayNumberMarkedStyle = _monthDayNumberMarkedStyle,
    this.monthMoreStyle = _monthMoreStyle,
    this.chipTitleStyle = _chipTitleStyle,
    this.monthCardTitleStyle = _monthCardTitleStyle,
    this.monthCardTimeStyle = _monthCardTimeStyle,
    this.agendaHeaderTitleStyle = _agendaHeaderTitleStyle,
    this.agendaHeaderEmptyTitleStyle = _agendaHeaderEmptyTitleStyle,
    this.agendaHeaderCountStyle = _agendaHeaderCountStyle,
    this.agendaHeaderEmptyCountStyle = _agendaHeaderEmptyCountStyle,
    this.agendaTimeStyle = _agendaTimeStyle,
    this.entryCardTitleStyle = _entryCardTitleStyle,
    this.entryCardSummaryStyle = _entryCardSummaryStyle,
    this.dayNumberStyle = _dayNumberStyle,
    this.dayNumberMarkedStyle = _dayNumberMarkedStyle,
    this.stripWeekdayStyle = _stripWeekdayStyle,
    this.weekdayHeaderStyle = _weekdayHeaderStyle,
    this.weekdayLetterStyle = _weekdayLetterStyle,
    this.monthNameStyle = _monthNameStyle,
    this.monthNameMarkedStyle = _monthNameMarkedStyle,
    this.actionLabelStyle = _actionLabelStyle,
    this.timePickerRowStyle = _timePickerRowStyle,
    this.timePickerHeaderStyle = _timePickerHeaderStyle,
  }) {
    // Each test asks for the domain, so a NaN, which fails every
    // comparison, lies outside it.
    if (!(todayRingWidth >= 0.0)) {
      throw ArgumentError.value(
        todayRingWidth,
        "todayRingWidth",
        "is under 0 or NaN",
      );
    }
    _checkOpacity(draggedBlockOpacity, "draggedBlockOpacity");
    _checkOpacity(entryTintOpacity, "entryTintOpacity");
    _checkOpacity(pendingEntryOpacity, "pendingEntryOpacity");
    _checkOpacity(disabledOpacity, "disabledOpacity");
    if (motionDuration.isNegative) {
      throw ArgumentError.value(
        motionDuration,
        "motionDuration",
        "is negative",
      );
    }
    _checkStyle(hourLabelStyle, "hourLabelStyle");
    _checkStyle(dayHeaderWeekdayStyle, "dayHeaderWeekdayStyle");
    _checkStyle(dayHeaderNumberStyle, "dayHeaderNumberStyle");
    _checkStyle(blockTitleStyle, "blockTitleStyle");
    _checkStyle(blockSummaryStyle, "blockSummaryStyle");
    _checkStyle(detailedBlockTitleStyle, "detailedBlockTitleStyle");
    _checkStyle(detailedBlockDetailStyle, "detailedBlockDetailStyle");
    _checkStyle(landingLabelStyle, "landingLabelStyle");
    _checkStyle(badgeStyle, "badgeStyle");
    _checkStyle(noticeStyle, "noticeStyle");
    _checkStyle(messageStyle, "messageStyle");
    _checkStyle(monthDayNumberStyle, "monthDayNumberStyle");
    _checkStyle(monthDayNumberMarkedStyle, "monthDayNumberMarkedStyle");
    _checkStyle(monthMoreStyle, "monthMoreStyle");
    _checkStyle(chipTitleStyle, "chipTitleStyle");
    _checkStyle(monthCardTitleStyle, "monthCardTitleStyle");
    _checkStyle(monthCardTimeStyle, "monthCardTimeStyle");
    _checkStyle(agendaHeaderTitleStyle, "agendaHeaderTitleStyle");
    _checkStyle(agendaHeaderEmptyTitleStyle, "agendaHeaderEmptyTitleStyle");
    _checkStyle(agendaHeaderCountStyle, "agendaHeaderCountStyle");
    _checkStyle(agendaHeaderEmptyCountStyle, "agendaHeaderEmptyCountStyle");
    _checkStyle(agendaTimeStyle, "agendaTimeStyle");
    _checkStyle(entryCardTitleStyle, "entryCardTitleStyle");
    _checkStyle(entryCardSummaryStyle, "entryCardSummaryStyle");
    _checkStyle(dayNumberStyle, "dayNumberStyle");
    _checkStyle(dayNumberMarkedStyle, "dayNumberMarkedStyle");
    _checkStyle(stripWeekdayStyle, "stripWeekdayStyle");
    _checkStyle(weekdayHeaderStyle, "weekdayHeaderStyle");
    _checkStyle(weekdayLetterStyle, "weekdayLetterStyle");
    _checkStyle(monthNameStyle, "monthNameStyle");
    _checkStyle(monthNameMarkedStyle, "monthNameMarkedStyle");
    _checkStyle(actionLabelStyle, "actionLabelStyle");
    _checkStyle(timePickerRowStyle, "timePickerRowStyle");
    _checkStyle(timePickerHeaderStyle, "timePickerHeaderStyle");
  }

  /// [builtIn]: each field at the value the public constructor defaults it
  /// to.
  const CalendarThemeData._builtIn()
    : primary = _primary,
      onPrimary = _onPrimary,
      primaryTint = _primaryTint,
      background = _background,
      surface = _surface,
      outline = _outline,
      text = _text,
      textSecondary = _textSecondary,
      textMuted = _textMuted,
      error = _error,
      notice = _notice,
      noticeOutline = _noticeOutline,
      onNotice = _onNotice,
      todayRing = _todayRing,
      todayRingWidth = _todayRingWidth,
      draggedBlockOpacity = _draggedBlockOpacity,
      entryTintOpacity = _entryTintOpacity,
      pendingEntryOpacity = _pendingEntryOpacity,
      disabledOpacity = _disabledOpacity,
      gripShadows = _gripShadows,
      liftedBlockShadows = _liftedBlockShadows,
      allDayStripShadows = _allDayStripShadows,
      motionDuration = _motionDuration,
      motionCurve = _motionCurve,
      beforeHoursIcon = _beforeHoursIcon,
      afterHoursIcon = _afterHoursIcon,
      durationIcon = _durationIcon,
      entryMenuIcon = _entryMenuIcon,
      addEntryIcon = _addEntryIcon,
      repeatIcon = _repeatIcon,
      hourLabelStyle = _hourLabelStyle,
      dayHeaderWeekdayStyle = _dayHeaderWeekdayStyle,
      dayHeaderNumberStyle = _dayHeaderNumberStyle,
      blockTitleStyle = _blockTitleStyle,
      blockSummaryStyle = _blockSummaryStyle,
      detailedBlockTitleStyle = _detailedBlockTitleStyle,
      detailedBlockDetailStyle = _detailedBlockDetailStyle,
      landingLabelStyle = _landingLabelStyle,
      badgeStyle = _badgeStyle,
      noticeStyle = _noticeStyle,
      messageStyle = _messageStyle,
      monthDayNumberStyle = _monthDayNumberStyle,
      monthDayNumberMarkedStyle = _monthDayNumberMarkedStyle,
      monthMoreStyle = _monthMoreStyle,
      chipTitleStyle = _chipTitleStyle,
      monthCardTitleStyle = _monthCardTitleStyle,
      monthCardTimeStyle = _monthCardTimeStyle,
      agendaHeaderTitleStyle = _agendaHeaderTitleStyle,
      agendaHeaderEmptyTitleStyle = _agendaHeaderEmptyTitleStyle,
      agendaHeaderCountStyle = _agendaHeaderCountStyle,
      agendaHeaderEmptyCountStyle = _agendaHeaderEmptyCountStyle,
      agendaTimeStyle = _agendaTimeStyle,
      entryCardTitleStyle = _entryCardTitleStyle,
      entryCardSummaryStyle = _entryCardSummaryStyle,
      dayNumberStyle = _dayNumberStyle,
      dayNumberMarkedStyle = _dayNumberMarkedStyle,
      stripWeekdayStyle = _stripWeekdayStyle,
      weekdayHeaderStyle = _weekdayHeaderStyle,
      weekdayLetterStyle = _weekdayLetterStyle,
      monthNameStyle = _monthNameStyle,
      monthNameMarkedStyle = _monthNameMarkedStyle,
      actionLabelStyle = _actionLabelStyle,
      timePickerRowStyle = _timePickerRowStyle,
      timePickerHeaderStyle = _timePickerHeaderStyle;

  /// The built-in theme, a const value equal to `CalendarThemeData()`.
  static const CalendarThemeData builtIn = CalendarThemeData._builtIn();

  /// Throws an [ArgumentError] named [name] for an opacity [value] outside
  /// 0 to 1 or NaN.
  static void _checkOpacity(double value, String name) {
    if (!(value >= 0.0 && value <= 1.0)) {
      throw ArgumentError.value(value, name, "is outside 0 to 1 or NaN");
    }
  }

  /// Throws an [ArgumentError] named [name] for a text [style] with
  /// `inherit: false`.
  static void _checkStyle(TextStyle style, String name) {
    if (!style.inherit) {
      throw ArgumentError.value(
        style,
        name,
        "has inherit: false; a calendar text style merges over the ambient "
        "DefaultTextStyle and interpolates",
      );
    }
  }

  static const Color _primary = Color(0xFF3D4B5C);
  static const Color _onPrimary = Color(0xFFFEFEFE);
  static const Color _primaryTint = Color(0xFFE8EBEF);
  static const Color _background = Color(0xFFF3F4F6);
  static const Color _surface = Color(0xFFFCFCFC);
  static const Color _outline = Color(0xFFD3D7DD);
  static const Color _text = Color(0xFF1D2125);
  static const Color _textSecondary = Color(0xFF454B53);
  static const Color _textMuted = Color(0xFF5A6069);
  static const Color _error = Color(0xFFB42318);
  static const Color _notice = Color(0xFFFFF5D1);
  static const Color _noticeOutline = Color(0xFFE9D68C);
  static const Color _onNotice = Color(0xFF574400);
  static const Color _todayRing = Color(0xFF7A8899);
  static const double _todayRingWidth = 2.0;
  static const double _draggedBlockOpacity = 0.66;
  static const double _entryTintOpacity = 0.14;
  static const double _pendingEntryOpacity = 0.5;
  static const double _disabledOpacity = 0.38;
  static const List<BoxShadow> _gripShadows = <BoxShadow>[
    BoxShadow(
      color: Color(0x33000000),
      blurRadius: 2.0,
      offset: Offset(0.0, 1.0),
    ),
  ];
  static const List<BoxShadow> _liftedBlockShadows = <BoxShadow>[
    BoxShadow(
      color: Color(0x33000000),
      offset: Offset(0.0, 4.0),
      blurRadius: 8.0,
      spreadRadius: -1.0,
    ),
    BoxShadow(
      color: Color(0x1F000000),
      offset: Offset(0.0, 1.0),
      blurRadius: 3.0,
      spreadRadius: -1.0,
    ),
  ];
  static const List<BoxShadow> _allDayStripShadows = <BoxShadow>[];
  static const Duration _motionDuration = Duration(milliseconds: 300);
  static const Curve _motionCurve = Curves.fastOutSlowIn;

  // Code points of the MaterialIcons font, as the Material library's
  // `Icons` declares them, so the presentation layer needs no Material
  // import: keyboard_arrow_up, keyboard_arrow_down, hourglass_empty,
  // more_horiz, add and repeat.
  static const IconData _beforeHoursIcon = IconData(
    0xe356,
    fontFamily: "MaterialIcons",
  );
  static const IconData _afterHoursIcon = IconData(
    0xe353,
    fontFamily: "MaterialIcons",
  );
  static const IconData _durationIcon = IconData(
    0xe325,
    fontFamily: "MaterialIcons",
  );
  static const IconData _entryMenuIcon = IconData(
    0xe402,
    fontFamily: "MaterialIcons",
  );
  static const IconData _addEntryIcon = IconData(
    0xe047,
    fontFamily: "MaterialIcons",
  );
  static const IconData _repeatIcon = IconData(
    0xe51f,
    fontFamily: "MaterialIcons",
  );

  static const TextStyle _hourLabelStyle = TextStyle(
    fontSize: 11.0,
    height: 1.0,
  );
  static const TextStyle _dayHeaderWeekdayStyle = TextStyle(fontSize: 11.0);
  static const TextStyle _dayHeaderNumberStyle = TextStyle(
    fontSize: 14.0,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle _blockTitleStyle = TextStyle(
    fontSize: 11.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _blockSummaryStyle = TextStyle(fontSize: 10.0);
  static const TextStyle _detailedBlockTitleStyle = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _detailedBlockDetailStyle = TextStyle(fontSize: 12.0);
  static const TextStyle _landingLabelStyle = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _badgeStyle = TextStyle(
    fontSize: 11.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _noticeStyle = TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _messageStyle = TextStyle();
  static const TextStyle _monthDayNumberStyle = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle _monthDayNumberMarkedStyle = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _monthMoreStyle = TextStyle(
    fontSize: 11.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _chipTitleStyle = TextStyle(
    fontSize: 11.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _monthCardTitleStyle = TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _monthCardTimeStyle = TextStyle(fontSize: 11.0);
  static const TextStyle _agendaHeaderTitleStyle = TextStyle(
    fontSize: 16.0,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle _agendaHeaderEmptyTitleStyle = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle _agendaHeaderCountStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _agendaHeaderEmptyCountStyle = TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _agendaTimeStyle = TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _entryCardTitleStyle = TextStyle(
    fontSize: 14.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _entryCardSummaryStyle = TextStyle(fontSize: 14.0);
  static const TextStyle _dayNumberStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle _dayNumberMarkedStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _stripWeekdayStyle = TextStyle(
    fontSize: 12.0,
    height: 1.2,
  );
  static const TextStyle _weekdayHeaderStyle = TextStyle(fontSize: 12.0);
  static const TextStyle _weekdayLetterStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _monthNameStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle _monthNameMarkedStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _actionLabelStyle = TextStyle(
    fontSize: 14.0,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle _timePickerRowStyle = TextStyle(
    fontSize: 16.0,
    fontWeight: FontWeight.w500,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );
  static const TextStyle _timePickerHeaderStyle = TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w600,
  );

  /// The accent: a selected day's fill, Month's selected pill, the month
  /// picker's selected pill, today's number and current month, the
  /// landing pill, the edge of the move and create marks, the selection
  /// outline and grips, the text and icon of the hidden-days pill and the
  /// duration chip, the add icon and the default add button's icon, the
  /// activity indicator, and the Retry label.
  final Color primary;

  /// Text drawn on [primary] and on [error].
  final Color onPrimary;

  /// A light form of [primary]: a selected day header, today's column and
  /// the marked steps, the hidden-days pill, the duration chip, the add
  /// button and the time picker's selection pills.
  final Color primaryTint;

  /// Weekend columns, Month's days of other months, a day's circle, the
  /// month picker's pills, Agenda's header band, and the loading scrim,
  /// drawn at an alpha of 0.85.
  final Color background;

  /// The timed grid's body, header and gutter cells, the ring of a grip,
  /// the entry card's menu, and the surface the time picker's
  /// columns fade their top and bottom rows into; the default entries'
  /// tints blend into it.
  final Color surface;

  /// The grid lines of Week, Day and Month, and Agenda's dashed gaps.
  final Color outline;

  /// Titles, the numbers of the shown month, and weekday letters.
  final Color text;

  /// Hour labels, the weekday of a day header, summaries and details,
  /// Agenda's start times and counts, and the arrows of a cut block.
  final Color textSecondary;

  /// Weekday names over the strip and over Agenda's month, the numbers of
  /// other months, an empty day's header, gap times, and the entry card's
  /// menu icon.
  final Color textMuted;

  /// The current-time line and pill, and a failed read's message.
  final Color error;

  /// The fill of the rows, banners and strips that count entries outside
  /// the hours, and of the "+N more" of Month and of Week's and Day's
  /// all-day strip.
  final Color notice;

  /// The edges of those rows and banners.
  final Color noticeOutline;

  /// The text and arrows on [notice].
  final Color onNotice;

  /// The ring around today's number and around the current month.
  final Color todayRing;

  /// The width of the ring around today's number and the current month, in
  /// logical pixels of the ringed box's own space; zero or more.
  final double todayRingWidth;

  /// The opacity of the block a move leaves behind on the timed grid, from
  /// 0 to 1: the board's `BoardDragConfig.draggedItemOpacity`.
  final double draggedBlockOpacity;

  /// The opacity of an entry's colour in the tint the default builders
  /// fill its box with, blended over [surface]; from 0 to 1.
  final double entryTintOpacity;

  /// The opacity the default builders draw a pending entry at; from 0 to
  /// 1.
  final double pendingEntryOpacity;

  /// The opacity of what the time picker, the day picker and the built-in
  /// header draw disabled, from 0 to 1: the [text] of a time picker's row,
  /// in any of its columns, no time of which may be picked, and Clear while
  /// it takes no tap; the number of a day `CalendarDayPicker` refuses, one
  /// before its `firstDay` or after its `lastDay` or one its `isEnabled`
  /// refuses, unless the day is selected; the name of a month its month
  /// picker takes no tap on, one before the month it browses back to
  /// under `browsesBeforeFirstDay` false, unless the month is selected;
  /// and the built-in header's previous chevron while
  /// `CalendarHeaderDetails.canStepBack` is false, as in that day picker at
  /// the week, month or year it browses back to.
  final double disabledOpacity;

  /// The shadows under each grip of the selected block on the timed grid,
  /// their offsets and radii in logical pixels of the grip's own space.
  final List<BoxShadow> gripShadows;

  /// The shadows under the block a move carries on the timed grid, which
  /// ease in from none over [motionDuration] as it lifts, their offsets
  /// and radii in logical pixels of the block's own space. The built-in
  /// ones spread in by the 1 px margin the grid leaves round each block,
  /// so they fall from its painted edge.
  final List<BoxShadow> liftedBlockShadows;

  /// The shadows Week's and Day's all-day strip casts from its bottom edge,
  /// across the hour gutter and every day, onto the hours and the strip rows
  /// scrolling under it, as a box whose bottom is that edge casts them;
  /// their offsets and radii in logical pixels. Only what falls below the
  /// edge paints, and none paints where the list is empty, as the built-in
  /// one is.
  final List<BoxShadow> allDayStripShadows;

  /// How long each animation the views run takes; zero or more. Zero turns
  /// the views' motion off: every change shows at once, and the activity
  /// indicator stands still.
  final Duration motionDuration;

  /// The curve each animation the views run eases on.
  final Curve motionCurve;

  /// The arrow marking the top of a block cut by the start of the hours, a
  /// row or banner of entries before the hours.
  final IconData beforeHoursIcon;

  /// The arrow marking the bottom of a block cut by the end of the hours, a
  /// row or banner of entries after the hours.
  final IconData afterHoursIcon;

  /// The icon before an entry's length on Agenda's duration chip.
  final IconData durationIcon;

  /// The icon of an entry card's menu.
  final IconData entryMenuIcon;

  /// The icon of the button that adds an entry in a gap.
  final IconData addEntryIcon;

  /// The mark the default entry builders draw before an occurrence's
  /// title, an entry with a `CalendarEntry.occurrenceKey`.
  final IconData repeatIcon;

  /// The hour labels in Week's and Day's gutter, and the label of their
  /// all-day strip in that gutter. Its colour is not used: they draw in
  /// [textSecondary].
  final TextStyle hourLabelStyle;

  /// A day header's weekday. Its colour is not used: it draws in
  /// [textSecondary].
  final TextStyle dayHeaderWeekdayStyle;

  /// A day header's number. Its colour is not used: it draws in [primary]
  /// on today, and in [text] otherwise.
  final TextStyle dayHeaderNumberStyle;

  /// A block's title on a timed grid of several days. Its colour is not
  /// used: it draws in [text].
  final TextStyle blockTitleStyle;

  /// The first summary of a block on a timed grid of several days. Its
  /// colour is not used: it draws in [textSecondary].
  final TextStyle blockSummaryStyle;

  /// A block's title on a timed grid of one day. Its colour is not used: it
  /// draws in [text].
  final TextStyle detailedBlockTitleStyle;

  /// The times and summaries of a block on a timed grid of one day. Its
  /// colour is not used: they draw in [textSecondary].
  final TextStyle detailedBlockDetailStyle;

  /// The label naming where a drag lands. Its colour is not used: it draws
  /// in [onPrimary].
  final TextStyle landingLabelStyle;

  /// The text of a small pill: the hidden-days pill, the Less pill of
  /// Week's and Day's all-day strip and Agenda's duration chip, drawn in
  /// [primary], and the current-time pill, drawn in [onPrimary]. Its colour
  /// is not used. A line of it at the text scale is one the all-day strip's
  /// rows grow to hold, as [chipTitleStyle]'s is.
  final TextStyle badgeStyle;

  /// The text counting entries outside the hours: Week's and Day's "+N
  /// more" rows, Agenda's banners and an entry card's strips. Its colour is
  /// not used: it draws in [onNotice].
  final TextStyle noticeStyle;

  /// A failed read's message. Its colour is not used: it draws in [error].
  final TextStyle messageStyle;

  /// Month's day number. Its colour is not used: it draws in [text], and in
  /// [textMuted] for a day of another month.
  final TextStyle monthDayNumberStyle;

  /// Month's selected or today's day number. Its colour is not used: it
  /// draws in [onPrimary] when selected, and in [primary] on today.
  final TextStyle monthDayNumberMarkedStyle;

  /// The "+N more" of Month and of Week's and Day's all-day strip. Its
  /// colour is not used: it draws in [onNotice]. A line of it at the text
  /// scale is one Month's chip lanes and the all-day strip's rows grow to
  /// hold, as [chipTitleStyle]'s is.
  final TextStyle monthMoreStyle;

  /// A chip's title, in Month and in Week's and Day's all-day strip. Its
  /// colour is not used: it draws in [text]. Month's chip lanes, 18 px, and
  /// the all-day strip's rows, 24 px, at no text scaling, grow at a larger
  /// text to hold a line of it whole, keeping the room they leave around
  /// it at no scaling, so a chip builder that draws its title in it fits.
  final TextStyle chipTitleStyle;

  /// A Month card's title. Its colour is not used: it draws in [text].
  /// Month's card lanes, 36 px at no text scaling, grow at a larger text to
  /// hold a line of it over one of [monthCardTimeStyle], keeping the room
  /// they leave around them at no scaling.
  final TextStyle monthCardTitleStyle;

  /// A Month card's times. Its colour is not used: they draw in
  /// [textSecondary]. A line of it under one of [monthCardTitleStyle] at
  /// the text scale is what Month's card lanes grow to hold.
  final TextStyle monthCardTimeStyle;

  /// Agenda's day title, and the height an empty day's title keeps. Its
  /// colour is not used: it draws in [text].
  final TextStyle agendaHeaderTitleStyle;

  /// An empty day's title in Agenda. Its colour is not used: it draws in
  /// [textMuted].
  final TextStyle agendaHeaderEmptyTitleStyle;

  /// The count of a day's entries in Agenda. Its colour is not used: it
  /// draws in [textSecondary].
  final TextStyle agendaHeaderCountStyle;

  /// An empty day's count in Agenda. Its colour is not used: it draws in
  /// [textMuted].
  final TextStyle agendaHeaderEmptyCountStyle;

  /// Agenda's times: an entry's start, drawn in [textSecondary], and a
  /// gap's time, drawn in [textMuted]. Its colour is not used.
  final TextStyle agendaTimeStyle;

  /// An entry card's title. Its colour is not used: it draws in [text].
  final TextStyle entryCardTitleStyle;

  /// An entry card's summaries. Its colour is not used: they draw in
  /// [textSecondary].
  final TextStyle entryCardSummaryStyle;

  /// A day's number in Agenda's month while unmarked. Its colour is not
  /// used: it draws in [text], and for a day of another month in
  /// [textMuted] moving to [text] as the month folds into its week.
  final TextStyle dayNumberStyle;

  /// A selected or today's day number in Agenda's month, and every number
  /// in the week strip, which the other numbers move to as the month folds.
  /// Its colour is not used: it draws in [onPrimary] when selected, in
  /// [primary] on today, and otherwise as [dayNumberStyle] does.
  final TextStyle dayNumberMarkedStyle;

  /// A strip day's weekday name, whose line sets the strip's height. Its
  /// colour is not used: it draws in [textMuted].
  final TextStyle stripWeekdayStyle;

  /// The weekday names over Agenda's month. Its colour is not used: they
  /// draw in [textMuted].
  final TextStyle weekdayHeaderStyle;

  /// The weekday letters over Month. Its colour is not used: they draw in
  /// [text].
  final TextStyle weekdayLetterStyle;

  /// A month's name in the month picker, but for the selected and the
  /// current month's ([monthNameMarkedStyle]). The picker draws every name
  /// at one text scale: the context's, or a smaller one where the widest
  /// name in this style or in [monthNameMarkedStyle] would not fit its cell
  /// at it. Its colour is not used: it draws in [text].
  final TextStyle monthNameStyle;

  /// The selected and the current month's name in the month picker, which
  /// the picker measures beside [monthNameStyle] to scale every name alike.
  /// Its colour is not used: it draws in [onPrimary] when selected, and in
  /// [primary] for the current month.
  final TextStyle monthNameMarkedStyle;

  /// The Retry of the default failure builder, and the time picker's
  /// Clear. Its colour is not used: it draws in [primary].
  final TextStyle actionLabelStyle;

  /// The rows of the time picker's columns, the height of "00" in it
  /// setting a row's height. Its colour is not used: the rows draw in
  /// [text].
  final TextStyle timePickerRowStyle;

  /// The headers over the time picker's columns. Its colour is not used:
  /// they draw in [textSecondary].
  final TextStyle timePickerHeaderStyle;

  /// The 34 text styles, in the order the fields are declared.
  List<TextStyle> get _textStyles {
    return <TextStyle>[
      hourLabelStyle,
      dayHeaderWeekdayStyle,
      dayHeaderNumberStyle,
      blockTitleStyle,
      blockSummaryStyle,
      detailedBlockTitleStyle,
      detailedBlockDetailStyle,
      landingLabelStyle,
      badgeStyle,
      noticeStyle,
      messageStyle,
      monthDayNumberStyle,
      monthDayNumberMarkedStyle,
      monthMoreStyle,
      chipTitleStyle,
      monthCardTitleStyle,
      monthCardTimeStyle,
      agendaHeaderTitleStyle,
      agendaHeaderEmptyTitleStyle,
      agendaHeaderCountStyle,
      agendaHeaderEmptyCountStyle,
      agendaTimeStyle,
      entryCardTitleStyle,
      entryCardSummaryStyle,
      dayNumberStyle,
      dayNumberMarkedStyle,
      stripWeekdayStyle,
      weekdayHeaderStyle,
      weekdayLetterStyle,
      monthNameStyle,
      monthNameMarkedStyle,
      actionLabelStyle,
      timePickerRowStyle,
      timePickerHeaderStyle,
    ];
  }

  /// A copy with each given field replaced and the others kept. It
  /// constructs the copy, so it throws the constructor's [ArgumentError],
  /// in every build, for a field given outside its domain.
  CalendarThemeData copyWith({
    Color? primary,
    Color? onPrimary,
    Color? primaryTint,
    Color? background,
    Color? surface,
    Color? outline,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? error,
    Color? notice,
    Color? noticeOutline,
    Color? onNotice,
    Color? todayRing,
    double? todayRingWidth,
    double? draggedBlockOpacity,
    double? entryTintOpacity,
    double? pendingEntryOpacity,
    double? disabledOpacity,
    List<BoxShadow>? gripShadows,
    List<BoxShadow>? liftedBlockShadows,
    List<BoxShadow>? allDayStripShadows,
    Duration? motionDuration,
    Curve? motionCurve,
    IconData? beforeHoursIcon,
    IconData? afterHoursIcon,
    IconData? durationIcon,
    IconData? entryMenuIcon,
    IconData? addEntryIcon,
    IconData? repeatIcon,
    TextStyle? hourLabelStyle,
    TextStyle? dayHeaderWeekdayStyle,
    TextStyle? dayHeaderNumberStyle,
    TextStyle? blockTitleStyle,
    TextStyle? blockSummaryStyle,
    TextStyle? detailedBlockTitleStyle,
    TextStyle? detailedBlockDetailStyle,
    TextStyle? landingLabelStyle,
    TextStyle? badgeStyle,
    TextStyle? noticeStyle,
    TextStyle? messageStyle,
    TextStyle? monthDayNumberStyle,
    TextStyle? monthDayNumberMarkedStyle,
    TextStyle? monthMoreStyle,
    TextStyle? chipTitleStyle,
    TextStyle? monthCardTitleStyle,
    TextStyle? monthCardTimeStyle,
    TextStyle? agendaHeaderTitleStyle,
    TextStyle? agendaHeaderEmptyTitleStyle,
    TextStyle? agendaHeaderCountStyle,
    TextStyle? agendaHeaderEmptyCountStyle,
    TextStyle? agendaTimeStyle,
    TextStyle? entryCardTitleStyle,
    TextStyle? entryCardSummaryStyle,
    TextStyle? dayNumberStyle,
    TextStyle? dayNumberMarkedStyle,
    TextStyle? stripWeekdayStyle,
    TextStyle? weekdayHeaderStyle,
    TextStyle? weekdayLetterStyle,
    TextStyle? monthNameStyle,
    TextStyle? monthNameMarkedStyle,
    TextStyle? actionLabelStyle,
    TextStyle? timePickerRowStyle,
    TextStyle? timePickerHeaderStyle,
  }) {
    return CalendarThemeData(
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryTint: primaryTint ?? this.primaryTint,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      outline: outline ?? this.outline,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      error: error ?? this.error,
      notice: notice ?? this.notice,
      noticeOutline: noticeOutline ?? this.noticeOutline,
      onNotice: onNotice ?? this.onNotice,
      todayRing: todayRing ?? this.todayRing,
      todayRingWidth: todayRingWidth ?? this.todayRingWidth,
      draggedBlockOpacity: draggedBlockOpacity ?? this.draggedBlockOpacity,
      entryTintOpacity: entryTintOpacity ?? this.entryTintOpacity,
      pendingEntryOpacity: pendingEntryOpacity ?? this.pendingEntryOpacity,
      disabledOpacity: disabledOpacity ?? this.disabledOpacity,
      gripShadows: gripShadows ?? this.gripShadows,
      liftedBlockShadows: liftedBlockShadows ?? this.liftedBlockShadows,
      allDayStripShadows: allDayStripShadows ?? this.allDayStripShadows,
      motionDuration: motionDuration ?? this.motionDuration,
      motionCurve: motionCurve ?? this.motionCurve,
      beforeHoursIcon: beforeHoursIcon ?? this.beforeHoursIcon,
      afterHoursIcon: afterHoursIcon ?? this.afterHoursIcon,
      durationIcon: durationIcon ?? this.durationIcon,
      entryMenuIcon: entryMenuIcon ?? this.entryMenuIcon,
      addEntryIcon: addEntryIcon ?? this.addEntryIcon,
      repeatIcon: repeatIcon ?? this.repeatIcon,
      hourLabelStyle: hourLabelStyle ?? this.hourLabelStyle,
      dayHeaderWeekdayStyle:
          dayHeaderWeekdayStyle ?? this.dayHeaderWeekdayStyle,
      dayHeaderNumberStyle: dayHeaderNumberStyle ?? this.dayHeaderNumberStyle,
      blockTitleStyle: blockTitleStyle ?? this.blockTitleStyle,
      blockSummaryStyle: blockSummaryStyle ?? this.blockSummaryStyle,
      detailedBlockTitleStyle:
          detailedBlockTitleStyle ?? this.detailedBlockTitleStyle,
      detailedBlockDetailStyle:
          detailedBlockDetailStyle ?? this.detailedBlockDetailStyle,
      landingLabelStyle: landingLabelStyle ?? this.landingLabelStyle,
      badgeStyle: badgeStyle ?? this.badgeStyle,
      noticeStyle: noticeStyle ?? this.noticeStyle,
      messageStyle: messageStyle ?? this.messageStyle,
      monthDayNumberStyle: monthDayNumberStyle ?? this.monthDayNumberStyle,
      monthDayNumberMarkedStyle:
          monthDayNumberMarkedStyle ?? this.monthDayNumberMarkedStyle,
      monthMoreStyle: monthMoreStyle ?? this.monthMoreStyle,
      chipTitleStyle: chipTitleStyle ?? this.chipTitleStyle,
      monthCardTitleStyle: monthCardTitleStyle ?? this.monthCardTitleStyle,
      monthCardTimeStyle: monthCardTimeStyle ?? this.monthCardTimeStyle,
      agendaHeaderTitleStyle:
          agendaHeaderTitleStyle ?? this.agendaHeaderTitleStyle,
      agendaHeaderEmptyTitleStyle:
          agendaHeaderEmptyTitleStyle ?? this.agendaHeaderEmptyTitleStyle,
      agendaHeaderCountStyle:
          agendaHeaderCountStyle ?? this.agendaHeaderCountStyle,
      agendaHeaderEmptyCountStyle:
          agendaHeaderEmptyCountStyle ?? this.agendaHeaderEmptyCountStyle,
      agendaTimeStyle: agendaTimeStyle ?? this.agendaTimeStyle,
      entryCardTitleStyle: entryCardTitleStyle ?? this.entryCardTitleStyle,
      entryCardSummaryStyle:
          entryCardSummaryStyle ?? this.entryCardSummaryStyle,
      dayNumberStyle: dayNumberStyle ?? this.dayNumberStyle,
      dayNumberMarkedStyle: dayNumberMarkedStyle ?? this.dayNumberMarkedStyle,
      stripWeekdayStyle: stripWeekdayStyle ?? this.stripWeekdayStyle,
      weekdayHeaderStyle: weekdayHeaderStyle ?? this.weekdayHeaderStyle,
      weekdayLetterStyle: weekdayLetterStyle ?? this.weekdayLetterStyle,
      monthNameStyle: monthNameStyle ?? this.monthNameStyle,
      monthNameMarkedStyle: monthNameMarkedStyle ?? this.monthNameMarkedStyle,
      actionLabelStyle: actionLabelStyle ?? this.actionLabelStyle,
      timePickerRowStyle: timePickerRowStyle ?? this.timePickerRowStyle,
      timePickerHeaderStyle:
          timePickerHeaderStyle ?? this.timePickerHeaderStyle,
    );
  }

  /// The theme [t] of the way from [a] to [b]: [a] itself where [a] and
  /// [b] are the same instance or [t] is 0, and [b] itself where [t] is 1,
  /// as [BoxDecoration.lerp] gives its ends, since [BoxShadow.lerpList]
  /// keeps a shadow the other list lacks, scaled to nothing, at either end.
  ///
  /// Colours interpolate with [Color.lerp], text styles with
  /// [TextStyle.lerp], the shadows with [BoxShadow.lerpList], the duration
  /// with [lerpDuration] and the five doubles with [lerpDouble]; the icons
  /// and the curve are [a]'s below 0.5 and [b]'s from it. A [t] outside 0
  /// to 1, as an overshooting curve gives, may take the duration,
  /// [todayRingWidth], [draggedBlockOpacity], [entryTintOpacity],
  /// [pendingEntryOpacity] or [disabledOpacity] out of its domain, so each
  /// is clamped into it;
  /// and [TextStyle.lerp] of two styles that inherit inherits, so for a
  /// finite [t] it throws none of the constructor's errors.
  static CalendarThemeData lerp(
    CalendarThemeData a,
    CalendarThemeData b,
    double t,
  ) {
    if (identical(a, b) || t == 0.0) {
      return a;
    }
    if (t == 1.0) {
      return b;
    }
    final duration = lerpDuration(a.motionDuration, b.motionDuration, t);
    final switched = t < 0.5 ? a : b;
    return CalendarThemeData(
      primary: Color.lerp(a.primary, b.primary, t)!,
      onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
      primaryTint: Color.lerp(a.primaryTint, b.primaryTint, t)!,
      background: Color.lerp(a.background, b.background, t)!,
      surface: Color.lerp(a.surface, b.surface, t)!,
      outline: Color.lerp(a.outline, b.outline, t)!,
      text: Color.lerp(a.text, b.text, t)!,
      textSecondary: Color.lerp(a.textSecondary, b.textSecondary, t)!,
      textMuted: Color.lerp(a.textMuted, b.textMuted, t)!,
      error: Color.lerp(a.error, b.error, t)!,
      notice: Color.lerp(a.notice, b.notice, t)!,
      noticeOutline: Color.lerp(a.noticeOutline, b.noticeOutline, t)!,
      onNotice: Color.lerp(a.onNotice, b.onNotice, t)!,
      todayRing: Color.lerp(a.todayRing, b.todayRing, t)!,
      todayRingWidth: clampDouble(
        lerpDouble(a.todayRingWidth, b.todayRingWidth, t)!,
        0.0,
        double.infinity,
      ),
      draggedBlockOpacity: clampDouble(
        lerpDouble(a.draggedBlockOpacity, b.draggedBlockOpacity, t)!,
        0.0,
        1.0,
      ),
      entryTintOpacity: clampDouble(
        lerpDouble(a.entryTintOpacity, b.entryTintOpacity, t)!,
        0.0,
        1.0,
      ),
      pendingEntryOpacity: clampDouble(
        lerpDouble(a.pendingEntryOpacity, b.pendingEntryOpacity, t)!,
        0.0,
        1.0,
      ),
      disabledOpacity: clampDouble(
        lerpDouble(a.disabledOpacity, b.disabledOpacity, t)!,
        0.0,
        1.0,
      ),
      gripShadows: BoxShadow.lerpList(a.gripShadows, b.gripShadows, t)!,
      liftedBlockShadows: BoxShadow.lerpList(
        a.liftedBlockShadows,
        b.liftedBlockShadows,
        t,
      )!,
      allDayStripShadows: BoxShadow.lerpList(
        a.allDayStripShadows,
        b.allDayStripShadows,
        t,
      )!,
      motionDuration: duration.isNegative ? Duration.zero : duration,
      motionCurve: switched.motionCurve,
      beforeHoursIcon: switched.beforeHoursIcon,
      afterHoursIcon: switched.afterHoursIcon,
      durationIcon: switched.durationIcon,
      entryMenuIcon: switched.entryMenuIcon,
      addEntryIcon: switched.addEntryIcon,
      repeatIcon: switched.repeatIcon,
      hourLabelStyle: TextStyle.lerp(a.hourLabelStyle, b.hourLabelStyle, t)!,
      dayHeaderWeekdayStyle: TextStyle.lerp(
        a.dayHeaderWeekdayStyle,
        b.dayHeaderWeekdayStyle,
        t,
      )!,
      dayHeaderNumberStyle: TextStyle.lerp(
        a.dayHeaderNumberStyle,
        b.dayHeaderNumberStyle,
        t,
      )!,
      blockTitleStyle: TextStyle.lerp(a.blockTitleStyle, b.blockTitleStyle, t)!,
      blockSummaryStyle: TextStyle.lerp(
        a.blockSummaryStyle,
        b.blockSummaryStyle,
        t,
      )!,
      detailedBlockTitleStyle: TextStyle.lerp(
        a.detailedBlockTitleStyle,
        b.detailedBlockTitleStyle,
        t,
      )!,
      detailedBlockDetailStyle: TextStyle.lerp(
        a.detailedBlockDetailStyle,
        b.detailedBlockDetailStyle,
        t,
      )!,
      landingLabelStyle: TextStyle.lerp(
        a.landingLabelStyle,
        b.landingLabelStyle,
        t,
      )!,
      badgeStyle: TextStyle.lerp(a.badgeStyle, b.badgeStyle, t)!,
      noticeStyle: TextStyle.lerp(a.noticeStyle, b.noticeStyle, t)!,
      messageStyle: TextStyle.lerp(a.messageStyle, b.messageStyle, t)!,
      monthDayNumberStyle: TextStyle.lerp(
        a.monthDayNumberStyle,
        b.monthDayNumberStyle,
        t,
      )!,
      monthDayNumberMarkedStyle: TextStyle.lerp(
        a.monthDayNumberMarkedStyle,
        b.monthDayNumberMarkedStyle,
        t,
      )!,
      monthMoreStyle: TextStyle.lerp(a.monthMoreStyle, b.monthMoreStyle, t)!,
      chipTitleStyle: TextStyle.lerp(a.chipTitleStyle, b.chipTitleStyle, t)!,
      monthCardTitleStyle: TextStyle.lerp(
        a.monthCardTitleStyle,
        b.monthCardTitleStyle,
        t,
      )!,
      monthCardTimeStyle: TextStyle.lerp(
        a.monthCardTimeStyle,
        b.monthCardTimeStyle,
        t,
      )!,
      agendaHeaderTitleStyle: TextStyle.lerp(
        a.agendaHeaderTitleStyle,
        b.agendaHeaderTitleStyle,
        t,
      )!,
      agendaHeaderEmptyTitleStyle: TextStyle.lerp(
        a.agendaHeaderEmptyTitleStyle,
        b.agendaHeaderEmptyTitleStyle,
        t,
      )!,
      agendaHeaderCountStyle: TextStyle.lerp(
        a.agendaHeaderCountStyle,
        b.agendaHeaderCountStyle,
        t,
      )!,
      agendaHeaderEmptyCountStyle: TextStyle.lerp(
        a.agendaHeaderEmptyCountStyle,
        b.agendaHeaderEmptyCountStyle,
        t,
      )!,
      agendaTimeStyle: TextStyle.lerp(a.agendaTimeStyle, b.agendaTimeStyle, t)!,
      entryCardTitleStyle: TextStyle.lerp(
        a.entryCardTitleStyle,
        b.entryCardTitleStyle,
        t,
      )!,
      entryCardSummaryStyle: TextStyle.lerp(
        a.entryCardSummaryStyle,
        b.entryCardSummaryStyle,
        t,
      )!,
      dayNumberStyle: TextStyle.lerp(a.dayNumberStyle, b.dayNumberStyle, t)!,
      dayNumberMarkedStyle: TextStyle.lerp(
        a.dayNumberMarkedStyle,
        b.dayNumberMarkedStyle,
        t,
      )!,
      stripWeekdayStyle: TextStyle.lerp(
        a.stripWeekdayStyle,
        b.stripWeekdayStyle,
        t,
      )!,
      weekdayHeaderStyle: TextStyle.lerp(
        a.weekdayHeaderStyle,
        b.weekdayHeaderStyle,
        t,
      )!,
      weekdayLetterStyle: TextStyle.lerp(
        a.weekdayLetterStyle,
        b.weekdayLetterStyle,
        t,
      )!,
      monthNameStyle: TextStyle.lerp(a.monthNameStyle, b.monthNameStyle, t)!,
      monthNameMarkedStyle: TextStyle.lerp(
        a.monthNameMarkedStyle,
        b.monthNameMarkedStyle,
        t,
      )!,
      actionLabelStyle: TextStyle.lerp(
        a.actionLabelStyle,
        b.actionLabelStyle,
        t,
      )!,
      timePickerRowStyle: TextStyle.lerp(
        a.timePickerRowStyle,
        b.timePickerRowStyle,
        t,
      )!,
      timePickerHeaderStyle: TextStyle.lerp(
        a.timePickerHeaderStyle,
        b.timePickerHeaderStyle,
        t,
      )!,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is CalendarThemeData &&
        other.primary == primary &&
        other.onPrimary == onPrimary &&
        other.primaryTint == primaryTint &&
        other.background == background &&
        other.surface == surface &&
        other.outline == outline &&
        other.text == text &&
        other.textSecondary == textSecondary &&
        other.textMuted == textMuted &&
        other.error == error &&
        other.notice == notice &&
        other.noticeOutline == noticeOutline &&
        other.onNotice == onNotice &&
        other.todayRing == todayRing &&
        other.todayRingWidth == todayRingWidth &&
        other.draggedBlockOpacity == draggedBlockOpacity &&
        other.entryTintOpacity == entryTintOpacity &&
        other.pendingEntryOpacity == pendingEntryOpacity &&
        other.disabledOpacity == disabledOpacity &&
        listEquals(other.gripShadows, gripShadows) &&
        listEquals(other.liftedBlockShadows, liftedBlockShadows) &&
        listEquals(other.allDayStripShadows, allDayStripShadows) &&
        other.motionDuration == motionDuration &&
        other.motionCurve == motionCurve &&
        other.beforeHoursIcon == beforeHoursIcon &&
        other.afterHoursIcon == afterHoursIcon &&
        other.durationIcon == durationIcon &&
        other.entryMenuIcon == entryMenuIcon &&
        other.addEntryIcon == addEntryIcon &&
        other.repeatIcon == repeatIcon &&
        other.hourLabelStyle == hourLabelStyle &&
        other.dayHeaderWeekdayStyle == dayHeaderWeekdayStyle &&
        other.dayHeaderNumberStyle == dayHeaderNumberStyle &&
        other.blockTitleStyle == blockTitleStyle &&
        other.blockSummaryStyle == blockSummaryStyle &&
        other.detailedBlockTitleStyle == detailedBlockTitleStyle &&
        other.detailedBlockDetailStyle == detailedBlockDetailStyle &&
        other.landingLabelStyle == landingLabelStyle &&
        other.badgeStyle == badgeStyle &&
        other.noticeStyle == noticeStyle &&
        other.messageStyle == messageStyle &&
        other.monthDayNumberStyle == monthDayNumberStyle &&
        other.monthDayNumberMarkedStyle == monthDayNumberMarkedStyle &&
        other.monthMoreStyle == monthMoreStyle &&
        other.chipTitleStyle == chipTitleStyle &&
        other.monthCardTitleStyle == monthCardTitleStyle &&
        other.monthCardTimeStyle == monthCardTimeStyle &&
        other.agendaHeaderTitleStyle == agendaHeaderTitleStyle &&
        other.agendaHeaderEmptyTitleStyle == agendaHeaderEmptyTitleStyle &&
        other.agendaHeaderCountStyle == agendaHeaderCountStyle &&
        other.agendaHeaderEmptyCountStyle == agendaHeaderEmptyCountStyle &&
        other.agendaTimeStyle == agendaTimeStyle &&
        other.entryCardTitleStyle == entryCardTitleStyle &&
        other.entryCardSummaryStyle == entryCardSummaryStyle &&
        other.dayNumberStyle == dayNumberStyle &&
        other.dayNumberMarkedStyle == dayNumberMarkedStyle &&
        other.stripWeekdayStyle == stripWeekdayStyle &&
        other.weekdayHeaderStyle == weekdayHeaderStyle &&
        other.weekdayLetterStyle == weekdayLetterStyle &&
        other.monthNameStyle == monthNameStyle &&
        other.monthNameMarkedStyle == monthNameMarkedStyle &&
        other.actionLabelStyle == actionLabelStyle &&
        other.timePickerRowStyle == timePickerRowStyle &&
        other.timePickerHeaderStyle == timePickerHeaderStyle;
  }

  @override
  int get hashCode {
    return Object.hashAll(<Object>[
      primary,
      onPrimary,
      primaryTint,
      background,
      surface,
      outline,
      text,
      textSecondary,
      textMuted,
      error,
      notice,
      noticeOutline,
      onNotice,
      todayRing,
      todayRingWidth,
      draggedBlockOpacity,
      entryTintOpacity,
      pendingEntryOpacity,
      disabledOpacity,
      Object.hashAll(gripShadows),
      Object.hashAll(liftedBlockShadows),
      Object.hashAll(allDayStripShadows),
      motionDuration,
      motionCurve,
      beforeHoursIcon,
      afterHoursIcon,
      durationIcon,
      entryMenuIcon,
      addEntryIcon,
      repeatIcon,
      ..._textStyles,
    ]);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ColorProperty("primary", primary, defaultValue: _primary))
      ..add(ColorProperty("onPrimary", onPrimary, defaultValue: _onPrimary))
      ..add(
        ColorProperty("primaryTint", primaryTint, defaultValue: _primaryTint),
      )
      ..add(ColorProperty("background", background, defaultValue: _background))
      ..add(ColorProperty("surface", surface, defaultValue: _surface))
      ..add(ColorProperty("outline", outline, defaultValue: _outline))
      ..add(ColorProperty("text", text, defaultValue: _text))
      ..add(
        ColorProperty(
          "textSecondary",
          textSecondary,
          defaultValue: _textSecondary,
        ),
      )
      ..add(ColorProperty("textMuted", textMuted, defaultValue: _textMuted))
      ..add(ColorProperty("error", error, defaultValue: _error))
      ..add(ColorProperty("notice", notice, defaultValue: _notice))
      ..add(
        ColorProperty(
          "noticeOutline",
          noticeOutline,
          defaultValue: _noticeOutline,
        ),
      )
      ..add(ColorProperty("onNotice", onNotice, defaultValue: _onNotice))
      ..add(ColorProperty("todayRing", todayRing, defaultValue: _todayRing))
      ..add(
        DoubleProperty(
          "todayRingWidth",
          todayRingWidth,
          defaultValue: _todayRingWidth,
        ),
      )
      ..add(
        DoubleProperty(
          "draggedBlockOpacity",
          draggedBlockOpacity,
          defaultValue: _draggedBlockOpacity,
        ),
      )
      ..add(
        DoubleProperty(
          "entryTintOpacity",
          entryTintOpacity,
          defaultValue: _entryTintOpacity,
        ),
      )
      ..add(
        DoubleProperty(
          "pendingEntryOpacity",
          pendingEntryOpacity,
          defaultValue: _pendingEntryOpacity,
        ),
      )
      ..add(
        DoubleProperty(
          "disabledOpacity",
          disabledOpacity,
          defaultValue: _disabledOpacity,
        ),
      )
      ..add(
        IterableProperty<BoxShadow>(
          "gripShadows",
          gripShadows,
          defaultValue: _gripShadows,
        ),
      )
      ..add(
        IterableProperty<BoxShadow>(
          "liftedBlockShadows",
          liftedBlockShadows,
          defaultValue: _liftedBlockShadows,
        ),
      )
      ..add(
        IterableProperty<BoxShadow>(
          "allDayStripShadows",
          allDayStripShadows,
          defaultValue: _allDayStripShadows,
        ),
      )
      ..add(
        DiagnosticsProperty<Duration>(
          "motionDuration",
          motionDuration,
          defaultValue: _motionDuration,
        ),
      )
      ..add(
        DiagnosticsProperty<Curve>(
          "motionCurve",
          motionCurve,
          defaultValue: _motionCurve,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "beforeHoursIcon",
          beforeHoursIcon,
          defaultValue: _beforeHoursIcon,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "afterHoursIcon",
          afterHoursIcon,
          defaultValue: _afterHoursIcon,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "durationIcon",
          durationIcon,
          defaultValue: _durationIcon,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "entryMenuIcon",
          entryMenuIcon,
          defaultValue: _entryMenuIcon,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "addEntryIcon",
          addEntryIcon,
          defaultValue: _addEntryIcon,
        ),
      )
      ..add(
        DiagnosticsProperty<IconData>(
          "repeatIcon",
          repeatIcon,
          defaultValue: _repeatIcon,
        ),
      );
    void addStyle(String name, TextStyle value, TextStyle builtIn) {
      properties.add(
        DiagnosticsProperty<TextStyle>(name, value, defaultValue: builtIn),
      );
    }

    addStyle("hourLabelStyle", hourLabelStyle, _hourLabelStyle);
    addStyle(
      "dayHeaderWeekdayStyle",
      dayHeaderWeekdayStyle,
      _dayHeaderWeekdayStyle,
    );
    addStyle(
      "dayHeaderNumberStyle",
      dayHeaderNumberStyle,
      _dayHeaderNumberStyle,
    );
    addStyle("blockTitleStyle", blockTitleStyle, _blockTitleStyle);
    addStyle("blockSummaryStyle", blockSummaryStyle, _blockSummaryStyle);
    addStyle(
      "detailedBlockTitleStyle",
      detailedBlockTitleStyle,
      _detailedBlockTitleStyle,
    );
    addStyle(
      "detailedBlockDetailStyle",
      detailedBlockDetailStyle,
      _detailedBlockDetailStyle,
    );
    addStyle("landingLabelStyle", landingLabelStyle, _landingLabelStyle);
    addStyle("badgeStyle", badgeStyle, _badgeStyle);
    addStyle("noticeStyle", noticeStyle, _noticeStyle);
    addStyle("messageStyle", messageStyle, _messageStyle);
    addStyle("monthDayNumberStyle", monthDayNumberStyle, _monthDayNumberStyle);
    addStyle(
      "monthDayNumberMarkedStyle",
      monthDayNumberMarkedStyle,
      _monthDayNumberMarkedStyle,
    );
    addStyle("monthMoreStyle", monthMoreStyle, _monthMoreStyle);
    addStyle("chipTitleStyle", chipTitleStyle, _chipTitleStyle);
    addStyle("monthCardTitleStyle", monthCardTitleStyle, _monthCardTitleStyle);
    addStyle("monthCardTimeStyle", monthCardTimeStyle, _monthCardTimeStyle);
    addStyle(
      "agendaHeaderTitleStyle",
      agendaHeaderTitleStyle,
      _agendaHeaderTitleStyle,
    );
    addStyle(
      "agendaHeaderEmptyTitleStyle",
      agendaHeaderEmptyTitleStyle,
      _agendaHeaderEmptyTitleStyle,
    );
    addStyle(
      "agendaHeaderCountStyle",
      agendaHeaderCountStyle,
      _agendaHeaderCountStyle,
    );
    addStyle(
      "agendaHeaderEmptyCountStyle",
      agendaHeaderEmptyCountStyle,
      _agendaHeaderEmptyCountStyle,
    );
    addStyle("agendaTimeStyle", agendaTimeStyle, _agendaTimeStyle);
    addStyle("entryCardTitleStyle", entryCardTitleStyle, _entryCardTitleStyle);
    addStyle(
      "entryCardSummaryStyle",
      entryCardSummaryStyle,
      _entryCardSummaryStyle,
    );
    addStyle("dayNumberStyle", dayNumberStyle, _dayNumberStyle);
    addStyle(
      "dayNumberMarkedStyle",
      dayNumberMarkedStyle,
      _dayNumberMarkedStyle,
    );
    addStyle("stripWeekdayStyle", stripWeekdayStyle, _stripWeekdayStyle);
    addStyle("weekdayHeaderStyle", weekdayHeaderStyle, _weekdayHeaderStyle);
    addStyle("weekdayLetterStyle", weekdayLetterStyle, _weekdayLetterStyle);
    addStyle("monthNameStyle", monthNameStyle, _monthNameStyle);
    addStyle(
      "monthNameMarkedStyle",
      monthNameMarkedStyle,
      _monthNameMarkedStyle,
    );
    addStyle("actionLabelStyle", actionLabelStyle, _actionLabelStyle);
    addStyle("timePickerRowStyle", timePickerRowStyle, _timePickerRowStyle);
    addStyle(
      "timePickerHeaderStyle",
      timePickerHeaderStyle,
      _timePickerHeaderStyle,
    );
  }
}

/// Hands [data] down to the calendar views under it.
///
/// An [InheritedTheme], so a route a view opens through
/// [InheritedTheme.capture], as a popup menu does, sees the same theme.
class CalendarTheme extends InheritedTheme {
  /// Creates a theme that the calendar views under [child] draw with.
  const CalendarTheme({super.key, required this.data, required super.child});

  /// The theme the views under this widget draw with.
  final CalendarThemeData data;

  /// The [data] of the nearest [CalendarTheme] above [context], or the
  /// built-in theme, [CalendarThemeData.builtIn], where there is none.
  /// Never null. Makes [context] depend on that theme, so it rebuilds when
  /// a theme that is not `==` replaces it.
  static CalendarThemeData of(BuildContext context) {
    final theme = context.dependOnInheritedWidgetOfExactType<CalendarTheme>();
    return theme?.data ?? CalendarThemeData.builtIn;
  }

  @override
  Widget wrap(BuildContext context, Widget child) {
    return CalendarTheme(data: data, child: child);
  }

  @override
  bool updateShouldNotify(CalendarTheme oldWidget) {
    return data != oldWidget.data;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    data.debugFillProperties(properties);
  }
}
