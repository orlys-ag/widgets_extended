/// The calendar's timed grid: consecutive days on the board, with a frozen
/// hour gutter and, where it shows one, a frozen day header, a frozen strip
/// of the days' all-day entries as bars, one row per slot, and the days'
/// timed entries as blocks, one per piece, the part of an entry on one
/// day, that in edit mode move, and once selected resize.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../board/board.dart';
import '../../scheduling/scheduling.dart';
import '../presentation/calendar_builders.dart';
import '../presentation/calendar_defaults.dart';
import '../presentation/calendar_localizations.dart';
import '../presentation/calendar_theme.dart';
import 'answer_builder.dart';
import 'create_details.dart';
import 'create_press.dart';
import 'day_cell.dart' show fittedLabel, labelSizeIn, numberBoxIn;
import 'entry_split.dart';
import 'move_request.dart';
import 'pinch_zoom.dart';
import 'stale_days_ask.dart';
import 'timed_grid_layout.dart';
import 'view_details.dart';

/// The least height of the day header, which a text too tall for it grows
/// ([_TimedGridState._measureHeader]).
const double _leastHeaderHeight = 40.0;

/// The size of the box holding a day header's number, which today's ring
/// draws around, at no text scaling; a larger text grows it, keeping the
/// room around the numbers ([numberBoxIn]).
const double _numberBoxWidth = 30.0;
const double _numberBoxHeight = 20.0;

/// The height of the rows above and below the slots that count the items
/// outside the hours.
const double _noticeHeight = 24.0;

/// The height of a bar of the all-day strip at no text scaling; a larger
/// text grows it, keeping the room around its line
/// ([_TimedGridState._measureStripRow]).
const double _leastBarHeight = 20.0;

/// The text one line of a style is measured with, the space
/// [TextPainter.preferredLineHeight] lays out, whose height is any line's
/// in the style's font.
const List<String> _lineSample = <String>[" "];

/// The room a bar of the all-day strip, and the chip counting the bars the
/// collapsed strip hides, keep inside their lane or cell: 1 px from either
/// side of the day, and 2 px above and below, so the bars of neighbouring
/// rows lie 4 px apart.
const EdgeInsets _barInset = EdgeInsets.symmetric(
  horizontal: 1.0,
  vertical: 2.0,
);

/// The height of the row above the all-day strip, which is the rule along
/// the strip's top edge and nothing else ([_StripTop]): the width of a
/// [BorderSide], which its cells draw that rule with.
const double _stripTopHeight = 1.0;

/// The share of the grid's height that the day header, the rule above the
/// all-day strip and the strip's frozen rows keep within where an expanded
/// strip's rows would take more ([_TimedGridState._frozenStripRows]). The
/// row counting the entries before the hours, frozen under a strip frozen
/// whole, is not counted.
const double _frozenStripShare = 0.5;

/// The time the grid opens scrolled to when it does not show the clock's
/// day, where its hours hold it.
const int _openingMinute = 8 * 60;

/// The minute the grid [tracks] lays out opens scrolled to: the hour
/// before [now]'s hour when it shows [now]'s day, [_openingMinute]
/// otherwise, or the nearer end of its hours when they do not hold that.
int _openingMinuteOf(GridTracks tracks, DateTime now) {
  final minute = tracks.columnOf(CalendarDates.dayNumber(now)) == null
      ? _openingMinute
      : math.max(0, (now.hour - 1) * 60);
  final hours = tracks.hours;
  return minute.clamp(hours.start, hours.end - tracks.slotMinutes);
}

/// The style the grid animates its blocks with under [theme]: every
/// family over its [CalendarThemeData.motionDuration] on its
/// [CalendarThemeData.motionCurve], and every family off at a zero
/// duration. The one site that declares the grid's motion.
BoardAnimationStyle timedGridAnimationStyleOf(CalendarThemeData theme) {
  return BoardAnimationStyle.uniform(
    BoardAnimationSpec(
      duration: theme.motionDuration,
      curve: theme.motionCurve,
    ),
  );
}

/// What a [TimedGrid] and the cells, blocks, labels and overlays it builds
/// draw and animate with, made from one [CalendarThemeData] by [forTheme]
/// and never changed.
@immutable
class _GridStyles {
  _GridStyles._(this.theme)
    : animation = timedGridAnimationStyleOf(theme),
      surfacePaint = Paint()..color = theme.surface,
      backgroundPaint = Paint()..color = theme.background,
      tintPaint = Paint()..color = theme.primaryTint,
      linePaint = Paint()
        ..color = theme.outline
        ..strokeWidth = 1.0,
      markEdgePaint = Paint()
        ..color = theme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
      nowPaint = Paint()
        ..color = theme.error
        ..strokeWidth = 2.0,
      surfaceBox = ColoredBox(color: theme.surface),
      hourLabel = theme.hourLabelStyle.copyWith(color: theme.textSecondary),
      headerWeekday = theme.dayHeaderWeekdayStyle.copyWith(
        color: theme.textSecondary,
      ),
      headerNumber = theme.dayHeaderNumberStyle.copyWith(color: theme.text),
      headerToday = theme.dayHeaderNumberStyle.copyWith(color: theme.primary),
      headerRing = BoxDecoration(
        border: Border.all(color: theme.todayRing, width: theme.todayRingWidth),
        borderRadius: BorderRadius.circular(_numberBoxHeight / 2.0),
      ),
      hiddenPill = BoxDecoration(
        color: theme.primaryTint,
        borderRadius: BorderRadius.circular(10.0),
      ),
      hiddenLabel = theme.badgeStyle.copyWith(color: theme.primary),
      moreLabel = theme.noticeStyle.copyWith(color: theme.onNotice),
      noticeAbove = Icon(
        theme.beforeHoursIcon,
        size: _NoticeCell._arrowSize,
        color: theme.onNotice,
      ),
      noticeBelow = Icon(
        theme.afterHoursIcon,
        size: _NoticeCell._arrowSize,
        color: theme.onNotice,
      ),
      _noticeCells = _noticeCellsOf(theme),
      _stripCells = _stripCellsOf(theme),
      stripShadows = <({BoxShadow shadow, Paint paint})>[
        for (final shadow in theme.allDayStripShadows)
          (shadow: shadow, paint: shadow.toPaint()),
      ],
      stripTop = BoxDecoration(
        color: theme.surface,
        border: Border(bottom: BorderSide(color: theme.outline)),
      ),
      stripMarked = BoxDecoration(
        color: theme.primaryTint,
        border: Border.all(color: theme.primary, width: 2.0),
      ),
      stripMore = BoxDecoration(
        color: theme.notice,
        borderRadius: BorderRadius.circular(4.0),
      ),
      stripMoreLabel = theme.monthMoreStyle.copyWith(color: theme.onNotice),
      landing = BoxDecoration(
        color: theme.primary,
        borderRadius: BorderRadius.circular(16.0),
      ),
      landingLabel = theme.landingLabelStyle.copyWith(color: theme.onPrimary),
      scrim = theme.background.withValues(alpha: 0.85),
      selectionOutline = Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.fromBorderSide(
                BorderSide(
                  color: theme.primary,
                  width: _BlockHandles.outlineWidth,
                ),
              ),
            ),
          ),
        ),
      ),
      grip = IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.primary,
            border: Border.fromBorderSide(
              BorderSide(color: theme.surface, width: 1.5),
            ),
            borderRadius: const BorderRadius.all(
              Radius.circular(_BlockHandles.gripThickness / 2),
            ),
            boxShadow: theme.gripShadows,
          ),
        ),
      );

  /// The styles of [theme]: those made for it before, or for a theme `==`
  /// to it last, so an equal theme makes none.
  static _GridStyles forTheme(CalendarThemeData theme) {
    final kept = _memo[theme];
    if (kept != null) {
      return kept;
    }
    final last = _last;
    final styles = last != null && last.theme == theme
        ? last
        : _GridStyles._(theme);
    _memo[theme] = styles;
    _last = styles;
    return styles;
  }

  /// The styles of the theme above [context], which [context] then depends
  /// on.
  static _GridStyles of(BuildContext context) {
    return forTheme(CalendarTheme.of(context));
  }

  static Expando<_GridStyles> _memo = Expando<_GridStyles>();
  static _GridStyles? _last;

  /// Drops the styles made so far, which keep the code that made them
  /// across a hot reload, so the next read makes them again.
  static void _reset() {
    _memo = Expando<_GridStyles>();
    _last = null;
  }

  /// A notice cell's fill and rules, above the slots or below them: the
  /// rule facing the slots, and the rule along the day's left edge, inside
  /// the cell as [_TimedGridPainter] draws the slots' day rules.
  static List<BoxDecoration> _noticeCellsOf(CalendarThemeData theme) {
    final edge = BorderSide(color: theme.noticeOutline);
    return <BoxDecoration>[
      for (final above in const <bool>[true, false])
        BoxDecoration(
          color: theme.notice,
          border: Border(
            left: edge,
            top: above ? BorderSide.none : edge,
            bottom: above ? edge : BorderSide.none,
          ),
        ),
    ];
  }

  /// A strip cell's fill and rules, for each [_DayFill], in a row ending
  /// the strip or the band ([_StripCell.last]) or another: the fill of the
  /// day's column below, the rule along the day's left edge, inside the
  /// cell as [_TimedGridPainter] draws the slots' day rules, and in a row
  /// ending the strip or the band the rule along its bottom.
  static List<BoxDecoration> _stripCellsOf(CalendarThemeData theme) {
    final edge = BorderSide(color: theme.outline);
    return <BoxDecoration>[
      for (final fill in _DayFill.values)
        for (final last in const <bool>[true, false])
          BoxDecoration(
            color: switch (fill) {
              _DayFill.surface => theme.surface,
              _DayFill.background => theme.background,
              _DayFill.tint => theme.primaryTint,
            },
            border: Border(left: edge, bottom: last ? edge : BorderSide.none),
          ),
    ];
  }

  final CalendarThemeData theme;

  /// [timedGridAnimationStyleOf] [theme].
  final BoardAnimationStyle animation;

  /// The background's body, weekends, today's column and marked slots, its
  /// lines, the marks' edge, and the foreground's current-time line.
  final Paint surfacePaint;
  final Paint backgroundPaint;
  final Paint tintPaint;
  final Paint linePaint;
  final Paint markEdgePaint;
  final Paint nowPaint;

  /// A gutter cell and the corner over it.
  final Widget surfaceBox;

  /// The hour labels' own style, which the grid merges over the inherited
  /// one.
  final TextStyle hourLabel;

  /// A day header's weekday and number, today's, and today's ring.
  final TextStyle headerWeekday;
  final TextStyle headerNumber;
  final TextStyle headerToday;
  final BoxDecoration headerRing;

  /// [headerRing] around a number box of [box], its ends round.
  BoxDecoration headerRingAround(Size box) {
    if (box.height == _numberBoxHeight) {
      return headerRing;
    }
    return headerRing.copyWith(
      borderRadius: BorderRadius.circular(box.height / 2.0),
    );
  }

  /// The pill counting the items on no shown day.
  final BoxDecoration hiddenPill;
  final TextStyle hiddenLabel;

  /// A cell of the rows counting the items outside the hours.
  final TextStyle moreLabel;
  final Widget noticeAbove;
  final Widget noticeBelow;
  final List<BoxDecoration> _noticeCells;

  /// A strip cell, the rule along the strip's top edge, and a strip cell
  /// marked as a drop's or a create's days.
  final List<BoxDecoration> _stripCells;
  final BoxDecoration stripTop;
  final BoxDecoration stripMarked;

  /// The shadows the all-day strip casts from its bottom edge, each with
  /// the paint it draws with ([CalendarThemeData.allDayStripShadows]).
  final List<({BoxShadow shadow, Paint paint})> stripShadows;

  /// The chip counting the bars the collapsed strip hides on a day, in
  /// the look of Month's.
  final BoxDecoration stripMore;
  final TextStyle stripMoreLabel;

  /// The pill naming where a drag lands.
  final BoxDecoration landing;
  final TextStyle landingLabel;

  /// The overlay while the days are not ready.
  final Color scrim;

  /// The selected block's outline, and its grips.
  final Widget selectionOutline;
  final Widget grip;

  /// The fill and rules of a notice cell [above] the slots or below them.
  BoxDecoration noticeCell({required bool above}) {
    return _noticeCells[above ? 0 : 1];
  }

  /// The fill and rules of a strip cell of a day column [fill] fills, in a
  /// row ending the strip or the band ([last]) or another.
  BoxDecoration stripCell({required _DayFill fill, required bool last}) {
    return _stripCells[fill.index * 2 + (last ? 0 : 1)];
  }
}

/// How a day column is filled, from the day header down: today's with the
/// theme's tint, a Saturday's and a Sunday's with its background, and every
/// other with its surface.
enum _DayFill { surface, background, tint }

/// The fill of [tracks]' day column [col] where [today] is today.
_DayFill _dayFillOf(GridTracks tracks, int col, DateTime today) {
  if (col == tracks.columnOf(CalendarDates.dayNumber(today))) {
    return _DayFill.tint;
  }
  if (CalendarDates.weekdayColumnOfDay(tracks.dayAt(col)) >= 5) {
    return _DayFill.background;
  }
  return _DayFill.surface;
}

/// The key of the day header cell showing [day].
ValueKey<String> dayHeaderKey(DateTime day) {
  return ValueKey<String>("grid-day-${CalendarDates.isoDate(day)}");
}

/// The key of the block showing the piece of the entry [id] on [day].
ValueKey<String> blockKey(String id, DateTime day) {
  return ValueKey<String>("block-$id@${CalendarDates.isoDate(day)}");
}

/// The key of the outline and the resize handles over the block, or the
/// bar of the all-day strip, of the entry [id] while it is selected.
ValueKey<String> blockHandlesKey(String id) {
  return ValueKey<String>("block-handles-$id");
}

/// The key of the grip of the selected block or bar of the entry [id] that
/// lies across its edge on [side]: [AxisDirection.up] or
/// [AxisDirection.down] for a block, [AxisDirection.left] or
/// [AxisDirection.right] for a bar of the all-day strip.
ValueKey<String> blockGripKey(String id, AxisDirection side) {
  return ValueKey<String>("block-grip-$id-${side.name}");
}

/// The key of the all-day strip's bar of the entry [id].
ValueKey<String> allDayBarKey(String id) {
  return ValueKey<String>("grid-all-day-bar-$id");
}

/// The key of [day]'s cell in the all-day strip's first row.
ValueKey<String> allDayCellKey(DateTime day) {
  return ValueKey<String>("grid-all-day-${CalendarDates.isoDate(day)}");
}

/// The key of the chip counting the bars the collapsed all-day strip hides
/// on [day], a tap on which, or on its cell, expands the strip.
ValueKey<String> allDayMoreKey(DateTime day) {
  return ValueKey<String>("grid-all-day-more-${CalendarDates.isoDate(day)}");
}

/// The key of the pill that collapses the expanded all-day strip.
const ValueKey<String> allDayLessKey = ValueKey<String>("grid-all-day-less");

/// The key of the pill counting the shown items on no day the grid has a
/// column for.
const ValueKey<String> hiddenCountKey = ValueKey<String>("grid-hidden-count");

/// The key of [day]'s cell in the row above the slots that counts the
/// shown items before the hours.
ValueKey<String> hiddenAboveKey(DateTime day) {
  return ValueKey<String>("grid-hidden-above-${CalendarDates.isoDate(day)}");
}

/// The key of [day]'s cell in the row below the slots that counts the
/// shown items after the hours.
ValueKey<String> hiddenBelowKey(DateTime day) {
  return ValueKey<String>("grid-hidden-below-${CalendarDates.isoDate(day)}");
}

/// Whether a grid lays out a row above its slots and one below them.
typedef _Notices = ({bool above, bool below});

/// The key of the label naming where a drag lands.
const ValueKey<String> landingLabelKey = ValueKey<String>("grid-landing-label");

/// The key of the shadow under the block a move carries.
const ValueKey<String> liftedBlockKey = ValueKey<String>("grid-lifted-block");

/// The key of a timed grid's board item: the entry [id] it shows, and for
/// a piece its day's offset from the entry's first day, so a one-day
/// entry's piece keeps its key on whatever day it moves to. Compared and
/// hashed by all three fields.
@immutable
class GridKey {
  /// The piece of the entry [id] [dayOffset] days after its first day.
  const GridKey.piece(this.id, this.dayOffset) : isBar = false;

  /// The bar of the all-day entry [id].
  const GridKey.bar(this.id) : isBar = true, dayOffset = 0;

  /// The entry the item shows.
  final String id;

  /// Whether the item is a bar rather than a piece.
  final bool isBar;

  /// The days from the entry's first day to the piece's; 0 for a bar.
  final int dayOffset;

  @override
  bool operator ==(Object other) {
    return other is GridKey &&
        other.id == id &&
        other.isBar == isBar &&
        other.dayOffset == dayOffset;
  }

  @override
  int get hashCode {
    return Object.hash(id, isBar, dayOffset);
  }

  @override
  String toString() {
    return isBar ? "GridKey.bar($id)" : "GridKey.piece($id, $dayOffset)";
  }
}

/// Where the piece from [start] to [end] minutes of the day [column] shows
/// sits on the grid [tracks] lays out, in track space: its minutes clipped
/// to the grid's hours, one row per step, a minute off the step grid lying
/// as far into its step's row as it lies into the step, so 09:10 to 09:50
/// at 15-minute steps runs from 10/15 into the 09:00 row to 50/15 past its
/// top. Null where no minute of it is left.
BoardSpan? pieceSpanOf(GridTracks tracks, int column, int start, int end) {
  final hours = tracks.hours;
  final from = math.max(start, hours.start);
  final to = math.min(end, hours.end);
  if (to <= from) {
    return null;
  }
  final step = tracks.snapMinutes;
  final into = from - hours.start;
  final length = to - from;
  return BoardSpan(
    rowStart: tracks.firstSlotRow + into ~/ step,
    rowFraction: (into % step) / step,
    rowSpan: length ~/ step,
    rowSpanFraction: (length % step) / step,
    colStart: column,
  );
}

/// The wall minute ([CalendarDates.wallMinuteOf]) the step of the body [cell]
/// starts at on the grid [tracks] lays out.
int stepWallMinuteOf(GridTracks tracks, ({int row, int col}) cell) {
  return tracks.dayAt(cell.col) * CalendarDates.minutesPerDay +
      tracks.minuteAt(cell.row);
}

/// What a create range let go on the body [cell] it began on creates: its
/// one step, or null where its start or its end is a time the clock skips.
/// On a day whose clock repeats a stretch, each end is the earlier instant of its time, or the
/// later where [occurrence] is a later instant on that day
/// ([CalendarDates.timeAtWallMinute]), as an earliest start in the stretch's
/// second pass is ([CalendarEditPolicy.earliestStartOn]).
CalendarCreateRange? createRangeAt(
  GridTracks tracks,
  ({int row, int col}) cell, {
  DateTime? occurrence,
}) {
  final start = stepWallMinuteOf(tracks, cell);
  return _createRangeOf(
    start,
    start + tracks.snapMinutes,
    occurrence,
    tracks.zone,
  );
}

/// What a drag from the body cell [anchor] to [focus] creates: one
/// continuous range from the start of the earlier cell's step, in
/// wall-minute order, to the end of the later one's, so Monday 10:00 to
/// Wednesday 12:00 gives, at 15-minute steps, Monday 10:00 to Wednesday
/// 12:15, over every day between, shown or not. Null where an end is a
/// time the clock skips; on a day whose clock repeats a stretch, each end
/// is the earlier instant of its time, or the later where [occurrence] is
/// a later instant on that day, as [createRangeAt] takes it.
CalendarCreateRange? createRangeOver(
  GridTracks tracks,
  ({int row, int col}) anchor,
  ({int row, int col}) focus, {
  DateTime? occurrence,
}) {
  final from = stepWallMinuteOf(tracks, anchor);
  final to = stepWallMinuteOf(tracks, focus);
  return _createRangeOf(
    math.min(from, to),
    math.max(from, to) + tracks.snapMinutes,
    occurrence,
    tracks.zone,
  );
}

/// The range from the wall minute [startWall] to [endWall] on [zone]'s
/// clock, the device's where it is null, in [occurrence]'s pass of a
/// stretch the clock repeats, as [createRangeOver] gives it.
CalendarCreateRange? _createRangeOf(
  int startWall,
  int endWall,
  DateTime? occurrence,
  Location? zone,
) {
  final start = CalendarDates.timeAtWallMinute(
    startWall,
    from: occurrence,
    zone: zone,
  );
  if (start == null) {
    return null;
  }
  final end = CalendarDates.rangeEndAtWallMinute(
    start,
    endWall,
    from: occurrence,
  );
  if (end == null || !end.isAfter(start)) {
    return null;
  }
  return CalendarCreateRange(start: start, end: end);
}

/// The days of the [dayCount] from [firstDay] whose weekday [weekdays]
/// holds, on the board, over its [hours], one row per step of
/// [snapMinutes] and a line across the days at the top of each slot of
/// [slotMinutes], showing what [store] shows for them once they are
/// ready. An entry shows as one block per piece, its
/// part on each shown day it covers, at its exact minutes, so an entry
/// from Monday 22:00 to Tuesday 02:00 shows one block at the end of
/// Monday and one at the start of Tuesday. Rows follow the wall clock: on
/// a day of 23 or 25 hours every column still has the same rows. A tap on
/// a block that is not pending reports [onEntryTap] with its stored entry; a
/// tap on a day header reports [onSelectDay]. Each block's content is what
/// [blockBuilder] draws, told on a grid of one day column that the block
/// is detailed, and which of its ends the hours cut or continue on
/// another day.
///
/// All-day entries ([CalendarEntry.isAllDay]) show as bars in a strip
/// frozen under the day header, or at the grid's top where it shows none,
/// above the hours: each bar across the columns of the shown days it
/// covers, and the bars sharing a day in rows of their own, each 24 px
/// tall, or where a line of the theme's [CalendarThemeData.chipTitleStyle],
/// [CalendarThemeData.monthMoreStyle] or [CalendarThemeData.badgeStyle]
/// at the text scale needs more, as much taller as holds it whole with
/// the room the row leaves around it at no scaling. Past four
/// rows the strip shows three and, in a fourth, a "+N more" chip in
/// Month's look on each day that has bars below the third, counting them,
/// a tap on which, or on its cell, shows every row; a
/// [CalendarLocalizations.showLess] pill in the strip's second row over the
/// gutter then collapses it again, and new days collapse it. With no
/// all-day entry on a shown day the strip has no rows, and one empty row
/// in edit mode. A rule runs across the days along the strip's top edge,
/// right under the day header, and another along the bottom of the
/// strip's last row, each the row's cells' own; neither crosses the
/// gutter. Beside the strip's first row the gutter reads
/// [CalendarLocalizations.allDay] in the hour labels' style, centred on
/// that row and against the gutter's right edge as they are, scaled down
/// where it does not fit the row or the gutter, which it never widens.
/// Each day's strip cells are filled as its column below them is: today's
/// with the theme's tint, a Saturday's and a Sunday's with its background,
/// with a rule along the day's left edge inside its column. The room above
/// the first slot that keeps the first hour label whole scrolls with the
/// hours and draws nothing but the grid's body, so no day's fill or rule
/// shows between the strip and the first slot's line, and once the hours
/// scroll they pass under the strip's bottom rule; the strip casts the
/// theme's [CalendarThemeData.allDayStripShadows] from that rule, none by
/// default. Each bar's content is what [chipBuilder]
/// draws, told which of its ends continue past the shown days. A tap on a
/// bar that is not pending reports [onEntryTap] with its stored entry, in
/// edit mode and out of it.
///
/// In edit mode, which [editable] turns on, a long press on any block of
/// an entry lifts the entry to move and selects its blocks; a tap anywhere
/// but on a selected block, its entry leaving the grid, or edit mode
/// ending clears the selection. A move lands the lifted block's top on the
/// step it is dropped on and moves the whole entry by the same elapsed
/// time, so it keeps its length; while it is lifted the entry's other
/// blocks leave the grid. Only the selected entry's blocks have resize
/// handles, over an outline: the top of the block holding its start drags
/// its start time, and the bottom of the block holding its end its end
/// time, each from a press on either side of the edge, where a pill lies
/// across it. A touch drag from another block's edge scrolls the grid as
/// one anywhere else does. A move, a resize or a create that lands on a
/// time the clock skips requests and reports nothing; one on a time it
/// repeats keeps the occurrence the gesture began in. Every other move or
/// resize that lands is a [CalendarMoveRequest], which [onMoveRequest]
/// receives, and which the grid shows at its requested times, pending,
/// until that function's future completes; the grid writes nothing. Out of edit
/// mode the grid is read-only and asks [editPolicy] nothing: no block moves or
/// resizes, and an empty step creates nothing. In it [editPolicy] limits the
/// gestures: a block or a bar whose entry it lets not move
/// ([CalendarEditPolicy.mayMove]) takes no drag, a long press selecting it
/// where it lets an edge of it resize, and a selected one has the handles of
/// the edges it lets resize ([CalendarEditPolicy.resizableEdges]); no move or
/// resize lands an entry on times it refuses ([CalendarEditPolicy.refusalsOf]);
/// and no create gesture starts or reaches before the earliest start it gives
/// the day the range starts on ([CalendarEditPolicy.earliestStartOn]). A block
/// dragged above the first slot or below the last stops there, and so does a
/// handle dragged past either. Where [editPolicy] allows overlaps
/// ([CalendarEditPolicy.allowsOverlaps]), a move, a resize and a create go over
/// other entries' times as over free ones, the blocks sharing a day's time laid
/// side by side, and a move or a resize another answer refuses goes back rather
/// than sliding to free time. Where it forbids them, a move, a resize and a
/// create go over the times only of the entries [CalendarEditPolicy.mayOverlap]
/// lets the change share. A move dropped where the policy refuses lands at the
/// nearest time that shows, on that day or the day before or after it, whose
/// sharing entries the policy all lets it share, or where the policy refuses
/// every overlap ([CalendarEditPolicy.refusesEveryOverlap]) that no other
/// entry's block covers, and goes back where there is none; a resize the policy
/// refuses stops its dragged edge at the first entry in its way that the policy
/// refuses; and a create's range stops short of the entry nearest the step it
/// started on that the policy does not let the range share, or keeps that step
/// alone where the entry shares its time. While a drag runs, a label over the
/// grid names the days and times a release would give, or that a move has
/// nowhere to land, and a move outlines the times it would land on.
///
/// In edit mode a bar takes a long press as a block does. On a grid of more
/// than one day column it moves by days, and once selected its left grip drags
/// its first day and its right grip its last, where it does not continue past
/// them; on one column it takes neither. Dropped with the pointer over a step,
/// or over the room above the first slot, a bar's entry becomes a timed one an
/// hour long from that step's start, the room standing for the first step, in
/// the occurrence of the earliest start
/// [editPolicy] gives the day where its clock repeats that time, marked by the
/// landing outline while the pointer is there; and a block dropped with the
/// pointer over a day's strip cell makes its entry all-day on that day, the
/// strip marking that day while the pointer is there. A drag across empty strip
/// cells creates an all-day range of their days, as a hold on one creates its
/// day. A line over the blocks marks the time [now] holds in its day's column,
/// and the grid opens scrolled to the hour before it when it shows that day, at
/// 08:00 otherwise, with that hour's label whole below the top edge. Each whole
/// hour, and the start and the end of the hours, has a label centred on its
/// line in the hour gutter, in [hourLabelFormat], which a room above the first
/// slot and below the last, or the gutter beside a row counting entries outside
/// the hours, keeps whole. A piece reaching past
/// the hours shows its part
/// inside them, and an entry whose start or end the hours do not hold
/// ([CalendarDayHours.holdsTimes]) takes no move or resize: only an edit
/// outside the grid changes it. A piece wholly outside them has no block. While
/// some are before the hours, a yellow row frozen against the first slot, in
/// place of the room above it, says [CalendarLocalizations.moreCount] in the
/// column of each day with N of them, and while some are after them, a row
/// frozen against the last slot does; the hour gutter runs on beside both. An
/// entry on no shown day has no block either, and a pill in the day header's
/// corner counts it. In edit mode empty body cells take a create gesture,
/// reported through [onCreateRange], which a press starts once held for the
/// long-press timeout ([kLongPressTimeout]), with the platform's long-press
/// feedback ([Feedback.forLongPress]), or, with a mouse, a stylus or a
/// trackpad, once moved more than 4 logical pixels, whichever comes first; a
/// touch that moves first scrolls the grid, and a press let go before either,
/// a tap or a click, creates nothing. The drag that follows picks one
/// continuous range from the earlier of its two steps to the later, across
/// days too, and one let go on the step it began on picks that step alone,
/// not the slot that holds it. Where [editPolicy] forbids overlaps, a step
/// that shares time with an entry [CalendarEditPolicy.mayOverlap] does not
/// let a create of the step share takes no create gesture, and a press on
/// a block starts none, whatever the policy answers about it. The range picked stays marked, as a
/// range being dragged is, until the create flow [onCreateRange] opens
/// closes.
///
/// The day columns and the slots stretch to fill the grid, never smaller
/// than [minDayWidth] and [minSlotHeight]; past those, it scrolls.
/// The day columns run left to right under any [Directionality], while the
/// text in a day's cell lies against the cell's start in the reading
/// direction: the default bar's title, a "+N more" chip of the strip, and
/// the count in a row of the entries outside the hours.
/// The hour gutter is 56 px wide where the labels fit it on one line, or on
/// two broken after a space where the closest labelled lines hold them at
/// the least slot height: [minSlotHeightLow] where a pinch zooms the grid,
/// and [minSlotHeight] where none does, so a pinch leaves the gutter as it
/// is. Otherwise it is as wide as the widest label and 6 px on each side,
/// up to 96 px, past which the labels shrink to fit it.
/// A pinch of two fingers zooms the grid around the point between them,
/// reporting through [onZoom] the least sizes it zooms to, from the sizes
/// the grid shows: a pinch up and down the slot height, from
/// [minSlotHeightLow] to [minSlotHeightHigh], and one across, on more than
/// one day column, the day width, from [minDayWidthLow] to
/// [minDayWidthHigh]. While two fingers are down the grid does not scroll,
/// and a finger that pinched clears no selection when it lifts off the
/// selected block. The grid runs one gesture at a time: while a block or a bar
/// moves or resizes, a create range runs or a pinch zooms, no pinch or create
/// range starts, and a block or a bar lifted meanwhile ends a
/// create range, which then creates nothing, or a pinch, which then zooms
/// nothing more. New days, which a new [firstDay], [dayCount] or [weekdays]
/// gives, cancel a move or a resize in flight, which then requests nothing, and
/// end a create range in flight, which then creates nothing. A new
/// [slotMinutes], [snapMinutes] or [hours] cancels a move or a resize in
/// flight, which then requests nothing, and ends a create range in flight
/// and clears the range a create flow marks. A new [editPolicy] cancels a
/// move or a resize in flight, which then requests nothing, and ends a
/// create range in flight, which then creates nothing; the range a create
/// flow marks stays. A store change that gives the all-day strip another
/// number of rows while a block is moved or resized leaves the strip its
/// rows until the drag requests its landing or ends, so no row of the
/// hours moves under the block and its drag runs on; a bar the change adds
/// past those rows shows then. A tap on a "+N more" chip
/// or on the Less pill meanwhile takes effect then too, the strip showing
/// its bars as the rows it keeps hold them, the collapsed strip's fourth
/// row still counting the bars below its third. While a bar is moved or
/// resized the strip takes its new rows at once, and the dragged bar keeps
/// its row, the other bars stacking around it, until the drag requests its
/// landing or ends.
///
/// The grid loads the days of [loadRange], or with none its own days: it
/// asks [store] for them after the frame that brings it those days, a new
/// store or a new zone of the store ([CalendarEntryReader.prefetch]),
/// unless their read failed, and they are ready while the store answers
/// them ready ([CalendarEntryReader.statusOf]). After the frame that the
/// store reports stale days of them
/// ([CalendarEntryReader.addStaleDaysListener]), it reads again each run of
/// them the store answers [CalendarEntryReader.isStale] for. A new [loadRange]
/// of other days clears the selection. While its days are not ready a cover
/// over the grid takes every press, centring what [loadingBuilder] draws while
/// they are read, and what [failureBuilder] draws when their read failed, with
/// the store's error for them ([CalendarEntryReader.loadErrorOf]) and a retry
/// of them ([CalendarEntryReader.retry]).
///
/// The grid draws in the [CalendarTheme] above it and animates on the
/// theme's motion; a block's content, the loading and the failure state
/// are what their builders draw, the module's defaults where they are
/// null.
class TimedGrid<T> extends StatefulWidget {
  const TimedGrid({
    super.key,
    required this.store,
    required this.firstDay,
    required this.dayCount,
    required this.selectedDay,
    required this.now,
    required this.onSelectDay,
    this.onEntryTap,
    required this.onCreateRange,
    this.onCreateRefused,
    required this.onMoveRequest,
    this.editable = false,
    this.editPolicy,
    this.createResources = const <CalendarResource>{},
    this.weekdays = CalendarWeekdaySet.all,
    this.hours = CalendarDayHours.allDay,
    this.slotMinutes = CalendarDates.defaultSlotMinutes,
    this.snapMinutes,
    this.hourLabelFormat = CalendarHourLabelFormat.twentyFourHour,
    this.minDayWidth = minDayWidthLow,
    this.minSlotHeight = defaultMinSlotHeight,
    this.onZoom,
    this.loadRange,
    this.showsDayHeader = true,
    this.blockBuilder,
    this.chipBuilder,
    this.loadingBuilder,
    this.failureBuilder,
    this.bottomPadding = 0.0,
  }) : assert(dayCount >= 1),
       assert(
         bottomPadding >= 0.0 && bottomPadding < double.infinity,
         "A TimedGrid's bottomPadding must be non-negative and finite.",
       ),
       assert(
         minDayWidth > 0.0 && minDayWidth < double.infinity,
         "A TimedGrid's minDayWidth must be positive and finite.",
       ),
       assert(
         minSlotHeight > 0.0 && minSlotHeight < double.infinity,
         "A TimedGrid's minSlotHeight must be positive and finite.",
       );

  final CalendarEntryReader<T> store;

  /// Whether row 0 is a frozen header naming each column's day, whose
  /// corner over the gutter holds the pill counting the items on no shown
  /// day. Fixed for the grid's life. The header is 40 logical pixels tall,
  /// or as tall as its names and numbers take at a larger text size, and a
  /// day too narrow for either scales it down, every day's alike.
  final bool showsDayHeader;

  /// The first day of the range the grid shows.
  final DateTime firstDay;

  /// How many days the range holds. With [weekdays] it decides whether the
  /// grid shows one day column or more than one, which is fixed for the
  /// grid's life: give a grid that changes between them its own key.
  final int dayCount;

  final DateTime selectedDay;

  /// The current time and the day marked as today, which its owner sets
  /// again at the start of each minute and where today changes. The grid
  /// follows it without a rebuild from above: the line marking the time,
  /// the column and the header marking today, and the answers it asks
  /// [editPolicy] at it.
  final ValueListenable<CalendarNow> now;

  final ValueChanged<DateTime> onSelectDay;

  /// Reports a tap on a block or a bar that is not pending: the entry as
  /// [store] stores it ([CalendarEntryReader.storedEntry]), and whether it
  /// is editable, [editable] and [editPolicy] letting it be edited
  /// ([CalendarEditPolicy.mayEdit]). The grid reports nothing where the
  /// store holds no stored entry of the id. Null for a grid whose taps on
  /// entries report nothing, which then asks [editPolicy] nothing at a
  /// tap.
  final ValueChanged<CalendarEntryTapDetails<T>>? onEntryTap;

  /// Opens the create flow for a create gesture on empty cells, and
  /// completes when it closes: the details give the range the gesture
  /// picked, whether the user chose its length, a range from one cell to
  /// another, and the rect, in global logical pixels, of the cells the
  /// grid marks for it in the column where the gesture ended, read from
  /// the board when the create is reported
  /// ([BoardController.globalRectOfCell]); where the board gives none,
  /// with no board laid out, as after a build of the grid threw while a
  /// create range ran, the empty rect at the pointer where the gesture was
  /// let go. A failure of the function, whether it throws within the call
  /// or its future fails, is not caught: a host that handles one passes a
  /// function that does.
  final Future<void> Function(CalendarCreateDetails details) onCreateRange;

  /// Reports a create the edit rules refuse, in place of the create: a
  /// create gesture let go on a range the policy refuses, as the range's
  /// mark shows while it runs, or the booking rules do, asked again when
  /// it is let go; and a press held, or a precise pointer's moved past
  /// [createPressSlop], on an empty step or strip cell the rules refuse,
  /// at the moment a create range would begin there. The refusal
  /// ([CalendarCreateRefusal]) gives the day of the range's start, the
  /// range, a step or a strip cell's all-day range for a press, and the
  /// problems the rules answer for it. Null reports nothing, and a press
  /// on a refused step or strip cell then claims nothing, its drag left to
  /// the scrollable.
  final ValueChanged<CalendarCreateRefusal>? onCreateRefused;

  /// Takes each move or resize a gesture lands, and completes once the
  /// owner has written it or let it go. Until then the grid shows the
  /// entry at its requested times and pending, as a pending write shows
  /// it: a tap on it opens nothing, and no drag lifts it. Then the grid
  /// shows the store's entry again. A failure of the function, whether it
  /// throws within the call or its future fails, is not caught: an owner
  /// that handles one passes a function that does.
  final Future<void> Function(CalendarMoveRequest<T> request) onMoveRequest;

  /// Whether the grid is in edit mode: its blocks move and resize, and its
  /// empty steps take a create gesture, as [editPolicy] lets them. Out of
  /// it the grid is read-only, and asks [editPolicy] nothing. Leaving it
  /// ends the gestures that edit: a move or a resize under way writes
  /// nothing, a create range under way reports nothing, and a press in it
  /// that has not yet started a create range starts none, a held finger
  /// scrolling the grid; a create flow already reported keeps its range
  /// marked until it closes.
  final bool editable;

  /// What the gestures may change in edit mode ([CalendarEditPolicy]);
  /// null for an [UnrestrictedEditPolicy].
  ///
  /// The grid takes it when first built, in a build that gives a policy
  /// not `==` to the one it holds, and at a hot reload, and reads its
  /// [CalendarEditPolicy.dayLimit] then: the most days, counting each day
  /// it has any part of, that a create drag across days, over the slots
  /// or across the all-day strip, a bar's day-edge resize and, on more
  /// than one day column, an end handle dragged into a later day may give
  /// a range. One dragged past them is held at the latest range they
  /// admit, which a release requests or reports. A move keeps the days an
  /// entry covers, except where it crosses a midnight, and no limit
  /// applies to it. It reads [CalendarEditPolicy.allowsOverlaps] then
  /// too: where it is false, no move or resize gives an entry times that
  /// share time with another timed entry the store shows on the days they
  /// cover, whether the grid shows those days or not, that
  /// [CalendarEditPolicy.mayOverlap] does not let the change share, and a
  /// create range stops short of the entries it does not let the range
  /// share, or keeps the step it started on alone where such an entry
  /// shares that step's time. Where [CalendarEditPolicy.allowsOverlaps] is
  /// false the grid reads [CalendarEditPolicy.refusesEveryOverlap] then as
  /// well, which decides whether a refused move or resize asks about the
  /// times other entries' blocks cover. A move or a resize asks about the
  /// times it would give, with the stored entry, a step press about the
  /// step's times, with no entry, and a create range about the range a
  /// release would report, with no entry, at each change of the cell under
  /// its pointer, at a store notify and at a new minute; a refusal holds
  /// the range short of the refused entry nearest the step it started on,
  /// or to that step alone where the entry shares its time, and the
  /// held range is asked about again. A new policy cancels a move or a
  /// resize in flight and ends a create range in flight.
  ///
  /// An answer that throws in a crossing's landing or an end handle's
  /// later day, which the grid asks inside its pointer handlers, is
  /// reported and refuses, as the board's drop gate does
  /// ([BoardDragConfig.canDropAt]); one that throws while a create range
  /// tests its range, at a pointer move, a store notify or a new minute,
  /// is reported and ends the range, which then creates nothing; and one
  /// that throws in a build or a press goes through.
  final CalendarEditPolicy<T>? editPolicy;

  /// The resources each create the grid reports books: its create drags
  /// and slot presses test their slots with a candidate of them
  /// ([CalendarOverlapCandidate.resources]) and report them as
  /// [CalendarCreateDetails.resources]. Read as given, so a host replaces
  /// the set rather than changing it; a set not equal to the last places a
  /// running create range again.
  final Set<CalendarResource> createResources;

  /// The weekdays whose days the grid shows. At least one day of the range
  /// must fall on a shown weekday. With [dayCount] it decides whether the
  /// grid shows one day column or more than one, which is fixed for the
  /// grid's life: give a grid that changes between them its own key.
  final CalendarWeekdaySet weekdays;

  /// The hours the grid shows and its gestures schedule in, one row per
  /// step; they start and end on the grid of [slotMinutes]
  /// ([CalendarDayHours.isOnSlotsOf]).
  final CalendarDayHours hours;

  /// The length of one slot, in minutes: the time from one line across the
  /// days to the next, whose height [minSlotHeight] and a pinch set. One
  /// of [CalendarDates.slotMinuteChoices], which the grid's state asserts.
  final int slotMinutes;

  /// The length of one step, one row, in minutes: the step a move's
  /// landing, a resize's edge and a create range snap to, and the length
  /// of the range a create let go where it began picks; null for
  /// [slotMinutes]. One of [CalendarDates.slotMinuteChoices] that divides
  /// [slotMinutes], which the grid's state asserts.
  final int? snapMinutes;

  /// The format the grid writes times of day in: the hour gutter's
  /// labels, the landing label, and the times its block and chip builders
  /// write ([CalendarBlockDetails.hourLabelFormat],
  /// [CalendarChipDetails.hourLabelFormat]).
  final CalendarHourLabelFormat hourLabelFormat;

  /// The least width of a day column, in logical pixels, positive and
  /// finite; the columns stretch past it to fill the grid. A pinch across
  /// reports through [onZoom] a width from [minDayWidthLow] to
  /// [minDayWidthHigh], so it moves a value outside them into them at its
  /// first report.
  final double minDayWidth;

  /// The least height of one slot, in logical pixels, positive and finite;
  /// the slots stretch past it to fill the grid. A pinch up and down
  /// reports through [onZoom] a height from [minSlotHeightLow] to
  /// [minSlotHeightHigh], so it moves a value outside them into them at
  /// its first report.
  final double minSlotHeight;

  /// Reports the least slot height and day width a pinch zooms to, which
  /// the grid shows once its owner builds it with them as [minSlotHeight]
  /// and [minDayWidth]; null for a grid no pinch zooms.
  final ValueChanged<CalendarGridZoomDetails>? onZoom;

  /// The days, both inclusive, that the grid asks [store] for and judges
  /// its loading and failure states by, which hold the grid's days; null
  /// for the grid's own days, from [firstDay] for [dayCount] days. A grid
  /// that shows some days of a range its owner shows takes that range, so
  /// its cover follows the whole range's read.
  final ({DateTime first, DateTime last})? loadRange;

  /// Draws each block's content inside the box the grid gives it; null
  /// for [defaultCalendarBlockBuilder]. A new one, not `==` to the last,
  /// draws every block again.
  final CalendarBlockBuilder<T>? blockBuilder;

  /// Draws each all-day bar's content inside the lane the strip gives it,
  /// in the chip form ([CalendarChipDetails.card] false); null for
  /// [defaultCalendarChipBuilder]. A new one, not `==` to the last, draws
  /// every bar again.
  final CalendarChipBuilder<T>? chipBuilder;

  /// Draws the cover's content while the grid's days are read; null for
  /// [defaultCalendarLoadingBuilder].
  final CalendarLoadingBuilder? loadingBuilder;

  /// Draws the cover's content when the read of the grid's days failed;
  /// null for [defaultCalendarFailureBuilder].
  final CalendarFailureBuilder? failureBuilder;

  /// The room under the hours' end, in logical pixels: the row below the
  /// slots grows by it, so the last slot scrolls that far up from the
  /// grid's bottom edge, or, where the slots stretch to fill the grid,
  /// ends that far higher. The row counting the entries after the hours
  /// stays frozen at its height above it, over the surface colour.
  final double bottomPadding;

  @override
  State<TimedGrid<T>> createState() {
    return _TimedGridState<T>();
  }
}

typedef _HeaderState = ({
  GridTracks tracks,
  DateTime selectedDay,
  DateTime today,
});

/// The boxes a day header's short name and number lie in, each day's
/// alike: the widest short name in [_GridStyles.headerWeekday]
/// ([labelSizeIn]), and the box of the numbers in
/// [_GridStyles.headerNumber] ([numberBoxIn]), which today's ring draws
/// around. Today's number differs from the rest only in colour.
({Size name, Size number}) _headerBoxesIn(
  BuildContext context,
  _GridStyles styles,
  CalendarLocalizations strings,
) {
  return (
    name: labelSizeIn(context, styles.headerWeekday, <String>[
      for (var day = DateTime.monday; day <= DateTime.sunday; day++)
        strings.weekdayShortName(day),
    ]),
    number: numberBoxIn(context, <TextStyle>[
      styles.headerNumber,
    ], const Size(_numberBoxWidth, _numberBoxHeight)),
  );
}

/// The gesture a grid runs, one at a time: none ([_Idle]), a pinch
/// ([_Pinching]), a create range ([_Ranging]), or the board's drag of a
/// block or a bar ([_Dragging]). A pinch and a create range start only
/// from [_Idle]; the board starts its drag on its own, which ends a pinch
/// or a create range running then. A mode ends at [_Idle], or at
/// [_Dragging] where the board's drag ends it.
sealed class _GridMode {
  const _GridMode();
}

/// No gesture runs.
final class _Idle extends _GridMode {
  const _Idle();
}

/// A pinch zooming from the slot height and the day width the grid showed
/// when it started.
final class _Pinching extends _GridMode {
  const _Pinching({required this.slot, required this.day});

  final double slot;
  final double day;
}

/// A create range being dragged, which the background paints: from the
/// press at [anchor] to the body cell under the pointer, or for a range
/// across the all-day strip, [strip], to the strip cell under it. Its
/// drag, a [_RangeDrag], hands the grid each move, the release and a
/// cancel.
///
/// The pointer, [point], is tracked in global coordinates, as the press
/// plus the sum of every update's delta: a multi-drag recognizer reports
/// the move that accepted it as a delta from the press, with the press's
/// own position. The grid refocuses the range
/// ([_TimedGridState._refocusRange]) on each scroll of its own
/// scrollables ([_TimedGridState._followScroll]), so the focus stays the
/// cell under the pointer while content scrolls beneath it; and it reads
/// that cell through the board's controller then
/// ([BoardController.cellAt]), so a board built anew under it is read.
/// Where the grid's policy forbids overlaps,
/// a range over the slots tests the range a release would report at each
/// change of the cell under the pointer, at a store notify and at a new
/// minute ([_TimedGridState._reach]).
final class _Ranging extends _GridMode {
  _Ranging({required this.anchor, required this.point, required this.strip})
    : focus = anchor,
      target = anchor,
      occurrences = List<DateTime?>.filled(anchor.col, null),
      firstFrom = List<int>.filled(anchor.col, 0),
      stripFrom = List<int>.filled(anchor.col, 0);

  /// The cell the range runs from: the pressed one, or one a refill moved
  /// it to ([_TimedGridState._placeRangeAnchor]).
  ({int row, int col}) anchor;

  /// Whether the range runs over the all-day strip's cells, picking whole
  /// days, rather than over the slots.
  final bool strip;

  /// The cell last under the pointer, as far as the range reaches: for a
  /// range over the slots a body cell, unchanged while the pointer is over
  /// the header, the gutter or past the lattice; for one across the strip
  /// the anchor's row in the column of the strip cell last under it.
  ({int row, int col}) focus;

  /// The cell the range was last tested toward, which [focus] stops short
  /// of where a limit or an entry holds the range: the cell under the
  /// pointer at its last change ([_TimedGridState._refocusRange]) or at the
  /// last placement ([_TimedGridState._placeRangeAnchor]), and [anchor] at
  /// the start.
  ({int row, int col}) target;

  /// Where the pointer is, in global coordinates.
  Offset point;

  /// Whether a refill left [anchor] on a day or a slot the range may not
  /// start on, or the booking rules refuse [anchor]'s slot, so the grid
  /// marks no range and the release creates nothing.
  bool refused = false;

  /// The last held focus whose range the booking rules admitted, on the
  /// focus's side of [anchor], where the range is held short of a range
  /// they refuse ([_TimedGridState._reach]); null where none is.
  ({int row, int col})? ruleAdmitted;

  /// By column, `[c - 1]` for column `c`, from the first to [anchor]'s:
  /// the earliest start the policy gives the column's day where it lies
  /// after the day's start, the occurrence a range starting on that day
  /// takes its times in, and null otherwise.
  final List<DateTime?> occurrences;

  /// By column as [occurrences]: the first wall minute a range starting on
  /// the column's day may start at, the earliest start's own, one more
  /// where it lies inside a minute, and the day's minute 0 for one at its
  /// start or before it; for a column before [anchor]'s whose day takes no
  /// start, the next column's value, read where it is a day's minute 0 as
  /// that day's start's own wall minute ([CalendarDates.wallMinuteOf]), at
  /// which a range reaching back into the column is held; and for [anchor]'s
  /// own where its day takes no start, the next day's minute 0.
  final List<int> firstFrom;

  /// By column as [occurrences]: the first column from it to [anchor]'s
  /// whose day takes a start at the day's start, which a range across the
  /// strip reaching earlier stops at, and [anchor]'s where none before it
  /// does.
  final List<int> stripFrom;

  /// The instants of [anchor]'s slot in its column's occurrence
  /// ([occurrences]), and where the slot ends with the first pass of a
  /// stretch the clock repeats, that stretch's second pass, which a range
  /// from an earlier start to the slot's end runs past, with the first-pass
  /// instant of the stretch's start; the range's overlap tests read them
  /// ([_TimedGridState._rangeBoundOf]). Null for a range across the strip,
  /// where the grid's policy allows overlaps, while [refused] holds, and
  /// where the clock skips the slot's start or end, so that no test runs
  /// ([_TimedGridState._readRangeSlot]).
  ({
    DateTime start,
    DateTime end,
    ({DateTime start, DateTime end, DateTime stretchStart})? secondPass,
  })?
  anchorSlot;
}

/// The drag the board runs on [key], from the board's report of its start
/// to the report of its end, and what the grid reads of it meanwhile: the
/// pointer that drives it, and for a crossing drag the cell under that
/// pointer and what a release there gives.
final class _Dragging extends _GridMode {
  _Dragging(this.key, this.kind);

  final GridKey key;

  /// Whether it moves, or resizes which edge.
  final BoardDragKind kind;

  /// Whether the board has reported a target yet.
  bool resolved = false;

  /// The placement a release would report, null where none is admitted.
  BoardSpan? target;

  /// The entry a move lifted, with the start and end it was lifted with,
  /// while it shows more than one piece: the placement step leaves out its
  /// pieces other than the dragged one while the shown entry keeps those
  /// times.
  ({String id, DateTime start, DateTime end})? lifted;

  /// The pointer of the press that started the drag, the first in
  /// `_pressKeys` naming [key]; null where none names it, and once the
  /// crossing is cleared ([clearCrossing]).
  int? pointer;

  /// Where [pointer] last moved during a crossing drag, in the board
  /// viewport's paint space; null from the lift to its first move.
  Offset? at;

  /// The cell a crossing drag's pointer is over, as the crossing reads it:
  /// a block's strip column, a bar's day column and slot row, an end
  /// handle's later day column and slot row; -1 for none.
  int column = -1;
  int row = -1;

  /// The day column of the piece whose end a crossing resize drags, read
  /// once at the drag's start so no pointer move looks the piece up; -1
  /// for any other drag.
  int resizedColumn = -1;

  /// What a release over [column] gives the entry: a block's all-day day,
  /// a bar's hour; null where the pointer is over no such cell or the
  /// landing is refused.
  ({DateTime start, DateTime end})? stripLanding;
  ({DateTime start, DateTime end})? barLanding;

  /// The end a release of an end handle over [column]'s later day gives
  /// the entry; null where the pointer is over no later day's slot or the
  /// end is refused.
  DateTime? laterDayEnd;

  /// The range a bar's day-edge resize past [CalendarEditRules.dayLimit] is
  /// held at ([CalendarEditRules.heldToLimit]), which its release writes
  /// where the policy still admits it then
  /// ([_TimedGridState._heldBarAdmitted]).
  ({DateTime start, DateTime end})? heldBar;

  /// Set once a crossing's release wrote or refused its landing, so the
  /// drop gate refuses the board's own report of that release.
  bool spent = false;

  /// Set once the drag requests its landing
  /// ([_TimedGridState._requestMove]). Until then a store change keeps the
  /// strip's rows under a block's drag and the row of a dragged bar; the
  /// request's own sync places the entry as any change does.
  bool requested = false;

  /// Whether the crossing names a cell, whose landing the label and the
  /// marks show in place of the board target's.
  bool get crosses {
    return column >= 1;
  }

  /// Forgets the crossing: the pointer, the cell, the landings and the
  /// held range. [spent] stays until the drag ends.
  void clearCrossing() {
    pointer = null;
    at = null;
    column = -1;
    row = -1;
    resizedColumn = -1;
    stripLanding = null;
    barLanding = null;
    laterDayEnd = null;
    heldBar = null;
  }
}

/// What the all-day strip's cells show: the days of [tracks], filled as
/// their columns are where [today] is today ([_dayFillOf]); whether the
/// strip is collapsed with a count row, [counted]; the bars each day column
/// hides below the third row, `below[c - 1]` for column `c`; and whether
/// the strip is expanded past four rows, so its second row's gutter cell
/// holds the pill collapsing it, [collapsible].
typedef _StripState = ({
  GridTracks tracks,
  DateTime today,
  bool counted,
  List<int> below,
  bool collapsible,
});

/// The shown day columns, from [first] to [last], whose all-day strip
/// cells are marked.
typedef _StripMark = ({int first, int last});

/// Where the line marking the current time sits: the column of its day
/// and its minute after midnight.
typedef _NowMark = ({int column, int minute});

/// The rows the grid hands its board, as [_TimedGridState._holdRows]
/// reads them: the [config], the height of its leading band, its first
/// slot row, how far under that band the hours' top lies, the hours and
/// the step length its rows step through, and the all-day strip's first
/// row and its row count.
typedef _HandedRows = ({
  BoardAxisConfig config,
  double band,
  int firstSlotRow,
  double top,
  CalendarDayHours hours,
  int snapMinutes,
  int stripStart,
  int stripRows,
});

/// What the blocks and bars ask in edit mode: [policy], at [now].
@immutable
class _EditLimits<T> {
  const _EditLimits(this.policy, this.now);

  final CalendarEditPolicy<T> policy;
  final CalendarNow now;

  @override
  bool operator ==(Object other) {
    return other is _EditLimits<T> &&
        other.policy == policy &&
        other.now == now;
  }

  @override
  int get hashCode {
    return Object.hash(policy, now);
  }
}

class _TimedGridState<T> extends State<TimedGrid<T>>
    with TickerProviderStateMixin {
  late final BoardController<GridKey, GridShape<T>> _board;

  late final PinchTracker _pinch = PinchTracker(
    onStart: _startPinch,
    onUpdate: _pinchTo,
    onEnd: _endPinch,
  );

  /// Where the fingers of the pinch that last reported a zoom met, in the
  /// board's coordinates ([_boardBox]), until the next fit of the axes
  /// holds the lattice there ([_holdPinchFocal]), or until the frame after
  /// the update that took it is done ([_forgetPinchFocalAfterFrame]).
  Offset? _pinchFocal;

  /// The vertical part of [_pinchFocal], from the fit of the axes that
  /// took it until the layout builder holds the rows there ([_holdRows]),
  /// or until the frame after the update that took it is done
  /// ([_forgetPinchFocalAfterFrame]).
  double? _rowFocal;

  /// How many focals the pinches have taken, so a frame callback forgets
  /// only the last ([_forgetPinchFocalAfterFrame]).
  int _pinchFocalCount = 0;

  /// The rows the layout builder last handed the board ([_holdRows]),
  /// which the board's next layout reads as the rows it laid out last;
  /// null before the builder's first run.
  _HandedRows? _handedRows;

  final ScrollHolder _scrollHold = ScrollHolder();

  /// The rows counting the entries outside the hours that the grid lays
  /// out above and below its slots.
  _Notices _notices = (above: false, below: false);

  /// The all-day strip's rows the grid lays out: the kept split's bar rows,
  /// three and a count row where those overflow the collapsed strip
  /// ([_overflows]) and the strip is not expanded, and with no bar none,
  /// or one empty row in edit mode. Kept while the days are not ready
  /// ([_sync]).
  late int _stripRows = widget.editable ? 1 : 0;

  /// Whether a "+N more" chip expanded the all-day strip to every bar row.
  /// New days collapse it.
  bool _stripExpanded = false;

  /// Where the widget's days and minutes sit on the board.
  late GridTracks _tracks = _tracksOf(widget, _stripRows, widget.store.zone);

  /// Held in fields because `Board` replaces its delegate, and so rebuilds
  /// every cell and item, whenever a builder it gets is not identical to
  /// the previous one. [didUpdateWidget] gives the board a new item
  /// builder for a new [TimedGrid.blockBuilder], so every block finds it.
  late final BoardCellBuilder<GridKey, GridShape<T>> _cellBuilder = _buildCell;
  late BoardItemBuilder<GridKey, GridShape<T>> _placementBuilder =
      _buildPlacement;

  /// [TimedGrid.blockBuilder], or the module's default where it is null.
  late CalendarBlockBuilder<T> _blockBuilder = _blockBuilderOf(widget);

  static CalendarBlockBuilder<T> _blockBuilderOf<T>(TimedGrid<T> widget) {
    return widget.blockBuilder ?? defaultCalendarBlockBuilder<T>;
  }

  /// [TimedGrid.chipBuilder], or the module's default where it is null.
  late CalendarChipBuilder<T> _chipBuilder = _chipBuilderOf(widget);

  static CalendarChipBuilder<T> _chipBuilderOf<T>(TimedGrid<T> widget) {
    return widget.chipBuilder ?? defaultCalendarChipBuilder<T>;
  }

  /// One instance in edit mode and one out of it, so a rebuild of this
  /// state hands the board the config it already has. Out of edit mode the
  /// config is disabled, so no handle starts a drag, and turning it off
  /// cancels a drag that runs. The board builds no handles of its own:
  /// each block carries the handle that moves it after a long press, and
  /// the selected block the resize handles the config's edges admit
  /// ([_Block], [_Bar]). No block resizes its column edges: a piece's days
  /// are its entry's. On more than one column a selected bar's grips resize
  /// its column edges, its days; on one it has none. Whether the grid has
  /// more than one column is fixed for its life, which [didUpdateWidget]
  /// asserts.
  ///
  /// A block's move and resize stay inside the slot rows ([_boundsOf]), so
  /// one dragged past the first or the last slot stops there. Where the
  /// policy forbids overlaps, a move [_canDropAt] refuses for meeting
  /// another entry the policy does not let it share slides to the placement
  /// nearest on screen, at any time that shows of the day it was dropped on
  /// or of the day before or after it, whose sharing entries
  /// the policy all lets it share; and a resize it refuses for meeting one
  /// stops its dragged edge at the first entry in its way the policy
  /// refuses. Where the policy does not refuse every overlap
  /// ([_offersOverlaps]), the board's fit and clamp ask the gate about
  /// every placement they try, meeting another item or not
  /// ([BoardDropFit.offersOverlaps]), nearest first, and the board
  /// keeps each answer through the drag until the board changes or it
  /// takes a new config, which a store notify, a new minute and a reload
  /// give it ([_askDragAgain]); where it does, they pass by every placement
  /// that meets another item before they ask, as the gate would refuse it.
  /// Either way each landing is one [_canDropAt] admits. The drag reports
  /// keep [_drag], which the landing label and
  /// outline show. A drag's start plays a haptic, and the block a move
  /// carries casts a shadow.
  /// [_applyTheme] makes the three again for a theme with another
  /// dragged-block opacity, which the board hands its live drag.
  ///
  /// [_fitlessConfig] is [_editConfig] with no drop fit, which the board
  /// holds while a bar drags, from [_handleDragStart] to [_handleDragEnd],
  /// so a target [_canDropAt] refuses, as every bar target over the slots
  /// is, costs one gate call and tries no candidate; and for every drag
  /// where the policy allows overlaps, so a move or a resize another
  /// answer refuses, such as the policy's or the hours', neither slides to
  /// free time nor stops at another entry.
  late BoardDragConfig<GridKey> _editConfig;
  late BoardDragConfig<GridKey> _fitlessConfig;
  late BoardDragConfig<GridKey> _viewConfig;

  /// The drop fit of the configs where [_offersOverlaps] is false, which
  /// asks the gate only about placements clear of every other item.
  static const BoardDropFit _clearFit = BoardDropFit(
    minFreeFraction: 0.0,
    rowRadius: double.infinity,
    colRadius: 1.0,
    clampResizes: true,
  );

  /// [_clearFit] asking the gate about the placements that meet other
  /// items too, the drop fit of the configs where [_offersOverlaps] is
  /// true.
  static const BoardDropFit _overlapFit = BoardDropFit(
    minFreeFraction: 0.0,
    rowRadius: double.infinity,
    colRadius: 1.0,
    clampResizes: true,
    offersOverlaps: true,
  );

  /// Whether [_editConfig]'s fit offers the gate the placements that meet
  /// other items ([BoardDropFit.offersOverlaps]): where [_policy] forbids
  /// overlaps and does not refuse every one
  /// ([CalendarEditPolicy.refusesEveryOverlap]), as [_takeOverlapFit] read
  /// it when the grid took the policy.
  bool _offersOverlaps = false;

  BoardDragConfig<GridKey> _dragConfigOf({
    required bool enabled,
    bool fits = true,
  }) {
    return BoardDragConfig<GridKey>(
      enabled: enabled,
      canDrag: _canDrag,
      canDropAt: _canDropAt,
      boundsOf: _boundsOf,
      dropFit: fits ? (_offersOverlaps ? _overlapFit : _clearFit) : null,
      onItemMoved: _commitMove,
      onItemResized: _commitResize,
      resizeEdges: _tracks.columnCount > 1
          ? BoardResizeEdges.both
          : BoardResizeEdges.none,
      primaryResizeEdges: BoardResizeEdges.both,
      buildDefaultDragHandles: false,
      draggedItemOpacity: _styles.theme.draggedBlockOpacity,
      dragProxyBuilder: _buildLiftedBlock,
      hapticsOnDrag: true,
      onDragStart: _handleDragStart,
      onDragTargetChanged: _handleDragTarget,
      onDragEnd: _handleDragEnd,
    );
  }

  /// The id of the entry whose block or bar a long press last lifted, whose
  /// blocks all show selected and whose first and last blocks, or whose
  /// bar, show its resize handles, or null. The blocks and bars listen to
  /// it, as the item builder runs only when the board rebuilds an item.
  final ValueNotifier<String?> _selectedBlock = ValueNotifier<String?>(null);

  /// The selected entry's handles, while they are built.
  final _HandlesSlot _handles = _HandlesSlot();

  /// Each move or resize the grid requested ([_requestMove]), by its
  /// entry's id, until the request's future completes, with the entry the
  /// grid's reads of the store show in place of the stored one, pending
  /// ([_shownBetween], [_isPending]): the requested entry, on the clock of
  /// the store's zone as the grid last took it ([_takeZone]).
  final Map<String, ({CalendarMoveRequest<T> request, CalendarEntry<T> shown})>
  _held =
      <String, ({CalendarMoveRequest<T> request, CalendarEntry<T> shown})>{};

  /// What the last placement ([_placeLayout]) read: the split, the tracks,
  /// the drag's [_Dragging.lifted] and the strip rows it placed bars in;
  /// null before the first.
  /// While they are the same the board holds that placement's items, so a
  /// sync places nothing ([_placementCurrent]).
  ({
    TimedGridLayout<T> layout,
    GridTracks tracks,
    ({String id, DateTime start, DateTime end})? lifted,
    int shownRows,
  })?
  _placed;

  /// The last split [TimedGridLayout.of] made, which [_placeLayout] places.
  late TimedGridLayout<T> _layout = TimedGridLayout<T>.empty(_tracks);

  /// The timed entries the store shows on the days outside the tracks'
  /// range, which the split does not read, as far as the overlap checks
  /// since it was last cleared have needed them ([_offRangeOver]); null
  /// before the first. Cleared by a store notify, a new store and new
  /// tracks' first day or day count, and kept across builds, layouts and
  /// drags.
  GridOverlapIndex<T>? _offRange;

  /// What the all-day strip's cells show. The cell builder runs only when
  /// the board rebuilds a cell, so the strip cells listen to this.
  late final ValueNotifier<_StripState> _strip = ValueNotifier<_StripState>(
    _stripStateOf(),
  );

  /// The day columns whose strip cells are marked ([_updateStripMark]), or
  /// null. The strip cells and the landing label listen to it.
  final ValueNotifier<_StripMark?> _stripMark = ValueNotifier<_StripMark?>(
    null,
  );

  /// The board's two scroll controllers, through which the grid reads the
  /// offsets of whichever positions the board's scrollables attach.
  final ScrollController _verticalScroll = ScrollController();
  final ScrollController _horizontalScroll = ScrollController();

  /// The policy the grid takes where [TimedGrid.editPolicy] is null.
  late final UnrestrictedEditPolicy<T> _unrestricted =
      UnrestrictedEditPolicy<T>();

  /// The rules of the policy the grid last took ([_takePolicy]), in the
  /// grid's hours and slots ([CalendarEditRules.updated]), which the gates
  /// ask. They read the policy's day limit and its answer on overlaps when
  /// the grid took it: no gesture asks the day limit, and a gesture reads
  /// the answer on overlaps again only inside a per-pair ask, as
  /// [CalendarEditPolicy.mayOverlap]'s default and
  /// [CalendarEditPolicy.all]'s do.
  late CalendarEditRules<T> _rules;

  /// The policy the grid last took, which the gates ask.
  CalendarEditPolicy<T> get _policy {
    return _rules.policy;
  }

  /// [_policy]'s [CalendarEditPolicy.allowsOverlaps], as the grid read it
  /// when it took the policy. Where it is true the grid runs none of its
  /// overlap tests and the board holds [_fitlessConfig] for every drag.
  bool get _allowsOverlaps {
    return _rules.allowsOverlaps;
  }

  /// Whether [_policy] holds booking rules beside the overlap rule
  /// ([CalendarEditRules.otherBookingRules]), which the grid asks at each
  /// timed gate, crossing, slot test, range test and report, on a branch of
  /// their own after any overlap test, with `withOverlapRule: false`: the
  /// grid's own overlap tests answer the overlap rule's question.
  bool get _hasRules {
    return _rules.otherBookingRules.isNotEmpty;
  }

  /// [_policy]'s [CalendarEditPolicy.refusesOverlapsByResource], as the
  /// grid read it when it took the policy: where true the overlap tests
  /// read the entries booked on the change's resources ([_visitOthers]) in
  /// place of the board walk.
  bool get _byResource {
    return _rules.refusesOverlapsByResource;
  }

  /// What the booking rules read: the store's entries with [_held]'s
  /// requests in place of their stored entries, over the days the store
  /// has read. Made once, in [initState].
  late final _GridBookingReader<T> _booked;

  /// The read [_visitOthers] runs, which [_visitOther] tests each entry
  /// by: the id it leaves out, the range's times and the visit it hands
  /// each entry sharing them. Set for the read and restored after it, so
  /// a read inside another leaves the outer one's as it was.
  String? _othersId;
  DateTime? _othersStart;
  DateTime? _othersEnd;
  bool Function(CalendarEntry<T> other)? _othersVisit;

  /// [_visitOther], torn off once, so [_visitOthers] builds no visitor per
  /// read.
  late final bool Function(CalendarEntry<T> other) _otherVisitor = _visitOther;

  /// The visit [_visitBooked] hands the store's entries that [_held] does
  /// not hold, while it reads the store with a request held, which
  /// [_visitUnheld] calls; set and restored as [_othersVisit] is.
  bool Function(CalendarEntry<T> entry)? _unheldVisit;

  /// [_visitUnheld], torn off once, so [_visitBooked] builds no visitor
  /// per read.
  late final bool Function(CalendarEntry<T> entry) _unheldVisitor =
      _visitUnheld;

  /// The last candidate [_candidateFor] built, which an ask of the same
  /// times, entry and resources shares; cleared where an overlap test
  /// begins ([_meetsOtherEntry], [_slotIsFree], [_rangeBoundOf]), so each
  /// such test builds its own candidate, at its first ask, as one with no
  /// booking rules does, and a rule ask after it shares that one.
  CalendarOverlapCandidate<T>? _candidate;

  /// The time the gates and the gestures ask [_policy] at: [TimedGrid.now]
  /// as the grid last took it, at its notify ([_handleNow]) or in a build
  /// that gives the grid another clock.
  late CalendarNow _calendarNow;

  /// [_policy] at [_calendarNow] in edit mode, and null out of it, where
  /// every answer reads as permissive and none is asked. Written only
  /// where one of the three changes. The blocks and bars listen to it, each
  /// asking again and building again only where its own answers change.
  late final ValueNotifier<_EditLimits<T>?> _limits;

  /// The cursor over the strips outside the selected block that resize it,
  /// [MouseCursor.defer] anywhere else.
  final ValueNotifier<MouseCursor> _besideCursor = ValueNotifier<MouseCursor>(
    MouseCursor.defer,
  );

  /// The presses that went down off the selected entry's blocks, by
  /// pointer: where each went down, the entry selected then, and whether it
  /// went down on another block or bar. One let go within its slop of
  /// there, with that entry still selected, is a tap elsewhere, which
  /// clears the selection. Off every block, a pointer a
  /// [_CreatePress.press] takes has [createPressSlop] as its slop, the
  /// move past which its press starts a create range, or reports one
  /// refused, instead.
  final Map<int, ({Offset at, String id, bool onBlock})> _pressesOff =
      <int, ({Offset at, String id, bool onBlock})>{};

  /// The gesture the grid runs: [_Idle] until a pinch ([_startPinch]), a
  /// create range ([_beginRange]) or the board's drag ([_handleDragStart])
  /// starts, and again once it ends.
  _GridMode _mode = const _Idle();

  /// The drag the board runs, or null.
  _Dragging? get _drag {
    final mode = _mode;
    return mode is _Dragging ? mode : null;
  }

  /// The range being dragged, which the background paints, or null.
  _Ranging? get _range {
    final mode = _mode;
    return mode is _Ranging ? mode : null;
  }

  /// The block or bar each pointer down on the grid pressed, or whose
  /// handles a press beside a selected block started a resize of, until
  /// that pointer's up or cancel.
  final Map<int, GridKey> _pressKeys = <int, GridKey>{};

  /// Whether a post-frame read of the crossing's cell is scheduled
  /// ([_scheduleCrossRead]).
  bool _crossReadPending = false;

  /// The all-day range whose create flow is open, which the strip marks on
  /// the columns of its days the tracks show ([_columnsOf]); null while
  /// none is.
  CalendarCreateRange? _stripCreating;

  /// The wall minutes ([CalendarDates.wallMinuteOf]) of the slots of the range
  /// whose create flow is open, which the background marks on its days the
  /// tracks show; null while none is. Times rather than cells, so new
  /// days, and strip rows that move the slot rows, leave the mark on its
  /// own slots.
  ({int start, int end})? _creating;

  /// The range whose create flow is open, of which [_creating] marks the
  /// slots, so a new zone ([_takeZone]) marks its instants on the new
  /// clock; null while [_creating] is.
  CalendarCreateRange? _creatingRange;

  /// Counts the create flows opened, so only the last one's close clears
  /// [_creating].
  int _creates = 0;

  /// Where the line marking [TimedGrid.now] sits, or null where the grid
  /// does not show it.
  late _NowMark? _nowMark = _nowMarkOf(widget.now.value.time);

  /// What the header cells show. The cell builder runs only when the board
  /// rebuilds a cell, so the header cells listen to this instead.
  late final ValueNotifier<_HeaderState> _header = ValueNotifier<_HeaderState>((
    tracks: _tracks,
    selectedDay: widget.selectedDay,
    today: widget.now.value.today,
  ));

  /// The day header's height as the last build measured it
  /// ([_measureHeader]), which [_rowsConfig] gives the rows it makes.
  double _headerHeight = _leastHeaderHeight;

  /// The height of a row of the all-day strip as the last build measured
  /// it ([_measureStripRow]), which [_rowsConfig] gives the rows it makes.
  double _stripRowHeight = _leastBarHeight + _barInset.vertical;

  /// The extents the axes were last given and the tracks they were given
  /// for. [_fitAxes] replaces an axis only when one of these changes.
  double _gutterWidth = _HourLabels.minGutter;
  late double _dayWidth = widget.minDayWidth;
  late double _slotHeight = widget.minSlotHeight;
  late int _columnCount = _tracks.columnCount;
  late CalendarDayHours _rowHours = _tracks.hours;
  late int _rowSlotMinutes = _tracks.slotMinutes;
  late int _rowSnapMinutes = _tracks.snapMinutes;

  /// The height of one row of the hours, one step, as the rows were last
  /// given it: [_slotHeight] over the steps in a slot
  /// ([GridTracks.rowsPerSlot]) as [_fitAxes] last fitted them.
  late double _rowHeight = _slotHeight / _tracks.rowsPerSlot;
  double _rowRoom = _initialLabelRoom;
  double _rowHeaderHeight = _leastHeaderHeight;
  double _rowStripRowHeight = _leastBarHeight + _barInset.vertical;
  late _Notices _rowNotices = _notices;
  late int _rowStripRows = _stripRows;
  late CalendarHourLabelFormat _rowFormat = widget.hourLabelFormat;
  late double _rowBottomPadding = widget.bottomPadding;

  /// The strip rows the rows the board has keep frozen
  /// ([_frozenStripRows]), which the readers of the band take, as they
  /// take [_rowRoom], because a build measures [_labelRoom] before
  /// [_fitAxes] decides again.
  late int _rowFrozenStripRows = _stripRows;

  /// The minute of the day at the hours' top before the expand that left
  /// part of the strip scrolling ([_expandStrip]), which the collapse that
  /// freezes it whole again lands back there ([_collapseStrip]); null once
  /// the rows freeze the strip whole for any other reason ([_replaceRows]).
  double? _minuteBeforeExpand;

  /// Whether the next fit of the rows lands the board at the top of the
  /// lattice: set by an expand that leaves part of the strip scrolling,
  /// so its rows past the band show under it ([_holdRows]).
  bool _revealStrip = false;

  /// The minute of the day the next fit of the rows lands at the hours'
  /// top in place of holding the one there ([_holdRows]): set by a
  /// collapse from [_minuteBeforeExpand].
  double? _landMinute;

  /// The room above the first slot and below the last: half the tallest
  /// hour label and the gap beside it, so the labels centred on the first
  /// and the last line show whole. Each build sets it from the labels'
  /// height.
  double _labelRoom = _initialLabelRoom;

  /// [_labelRoom] before the first build measures the labels, which the
  /// rows [initState] makes are laid out with.
  static const double _initialLabelRoom = 8.0;

  /// The size the board was last laid out at; null before the first
  /// layout.
  Size? _size;

  /// The shown entries with no block, as the last [_sync] counted them.
  /// The pill counting those on no shown day and the cells of the rows
  /// counting those outside the hours listen to it, as the cell builder
  /// runs only when the board rebuilds a cell.
  late final ValueNotifier<GridHiddenCounts> _hiddenCount =
      ValueNotifier<GridHiddenCounts>(GridHiddenCounts.none(_tracks));

  /// The hour labels the foreground paints, laid out for the style and
  /// text scale the last build found.
  final _HourLabels _hourLabels = _HourLabels();

  final GlobalKey _boardKey = GlobalKey();

  /// The create gestures. They live here rather than in the board, and are
  /// armed only for a press on an empty step or strip cell ([_pressOf]),
  /// so a press on a block leaves the arena to the block's own move and
  /// resize gestures: [_createPress] for one the rules admit, which begins
  /// a create range ([_beginRange]), and [_refusedPress] for one they
  /// refuse, armed only where [TimedGrid.onCreateRefused] takes the
  /// refusal ([_startRefusedPress]). Made anew on leaving edit mode
  /// ([_resetCreateGestures]).
  late _CreatePress _createPress;
  late _CreatePress _refusedPress;

  /// The pointer kinds whose presses a [_CreatePress]'s
  /// [_CreatePress.press] takes; its [_CreatePress.held] takes the
  /// others.
  static const Set<PointerDeviceKind> _pressKinds = <PointerDeviceKind>{
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
  };

  /// The device's gesture settings as [didChangeDependencies] last read
  /// them, which the create gestures take.
  DeviceGestureSettings? _gestureSettings;

  /// Set when the grid's scroll ends and cleared by the next microtask. A
  /// touch down on a flinging grid ends the fling before the listener
  /// above the board sees that down, in the same dispatch, so the press
  /// that stopped the grid finds this set.
  bool _scrollJustStopped = false;

  /// Whether the last [_sync] found its days ready.
  bool _syncedReady = false;

  /// The days the grid loads ([TimedGrid.loadRange], or with none the
  /// tracks' days), as dates and as day numbers ([_takeLoadRange]).
  late DateTime _loadFirst;
  late DateTime _loadLast;
  late int _loadFirstDay;
  late int _loadLastDay;

  /// What the store answers for the load range's status and, where it is
  /// failed, error, as [_noteLoad] last found them, which [_daysReady] and
  /// the cover read, so a layout reads fields rather than the store.
  CalendarLoadStatus _loadStatus = CalendarLoadStatus.loading;
  Object? _loadError;

  /// Whether an ask for the load range waits for the end of the frame
  /// ([_scheduleAsk]).
  bool _askPending = false;

  /// The store's zone at the last ask ([_askDays]), which the ask alone
  /// writes, so a zone the grid took earlier, at its clock's notify
  /// ([_handleNow]), still asks.
  Location? _askedZone;

  /// Reads again, after the frame, the days of the load range the store
  /// reports stale ([StaleDaysAsk]).
  late final StaleDaysAsk<T> _staleAsk;

  /// Whether a frame callback will put the styles' animation back.
  bool _restoreScheduled = false;

  /// What the grid draws and animates with; set by [_applyTheme].
  _GridStyles? _themed;

  _GridStyles get _styles {
    return _themed!;
  }

  /// The message of the asserts that a [TimedGrid.slotMinutes] of
  /// [slotMinutes] is one of [CalendarDates.slotMinuteChoices], which
  /// [initState] and [didUpdateWidget] make.
  static String _slotMinutesMessage(int slotMinutes) {
    return "A TimedGrid's slotMinutes, $slotMinutes, is not one of "
        "${CalendarDates.slotMinuteChoices}.";
  }

  /// Whether [TimedGrid.snapMinutes] of [grid] is null, or one of
  /// [CalendarDates.slotMinuteChoices] that divides its
  /// [TimedGrid.slotMinutes], which [initState] and [didUpdateWidget]
  /// assert.
  static bool _snapMinutesValid(TimedGrid<Object?> grid) {
    final snap = grid.snapMinutes;
    return snap == null ||
        (CalendarDates.slotMinuteChoices.contains(snap) &&
            grid.slotMinutes % snap == 0);
  }

  /// The message of the asserts of [_snapMinutesValid].
  static String _snapMinutesMessage(TimedGrid<Object?> grid) {
    return "A TimedGrid's snapMinutes, ${grid.snapMinutes}, is not one of "
        "${CalendarDates.slotMinuteChoices} that divides its slotMinutes, "
        "${grid.slotMinutes}.";
  }

  /// The length of one step of [TimedGrid.snapMinutes], or of
  /// [TimedGrid.slotMinutes] where it is null.
  int get _snapMinutes {
    return widget.snapMinutes ?? widget.slotMinutes;
  }

  @override
  void initState() {
    super.initState();
    assert(
      CalendarDates.slotMinuteChoices.contains(widget.slotMinutes),
      _slotMinutesMessage(widget.slotMinutes),
    );
    assert(_snapMinutesValid(widget), _snapMinutesMessage(widget));
    _takePolicy();
    _takeOverlapFit();
    _booked = _GridBookingReader<T>(this);
    _calendarNow = widget.now.value;
    _limits = ValueNotifier<_EditLimits<T>?>(_limitsOf());
    _pinch.holding.addListener(_handleHolding);
    _makeCreateGestures();
    _board = BoardController<GridKey, GridShape<T>>(
      vsync: this,
      rows: _rowsConfig(),
      columns: _columnsConfig(),
      keyOf: _keyOf,
      // The first sync disables it and schedules the theme's.
      animationStyle: BoardAnimationStyle.disabled,
    );
    widget.store.addListener(_handleStore);
    widget.now.addListener(_handleNow);
    _takeLoadRange();
    _staleAsk = StaleDaysAsk<T>(_loadDays)..listen(widget.store);
    _noteLoad();
    _sync();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _board.jumpToCell(
        _tracks.rowOf(_openingMinuteOf(_tracks, widget.now.value.time)),
        1,
      );
      // The jump put the opening line on the frozen rows' edge; the label
      // centred on it needs the room above it that the first line has,
      // which a frozen row counting the entries before the hours gives it,
      // as the labels reach into it ([_GridForegroundPainter._reachAboveOf]).
      final vertical = _positionOf(_verticalScroll);
      if (vertical != null && !_aboveFrozen) {
        vertical.jumpTo(
          math.max(vertical.minScrollExtent, vertical.pixels - _labelRoom),
        );
      }
    });
    _scheduleAsk();
  }

  @override
  void didUpdateWidget(TimedGrid<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      CalendarDates.slotMinuteChoices.contains(widget.slotMinutes),
      _slotMinutesMessage(widget.slotMinutes),
    );
    assert(_snapMinutesValid(widget), _snapMinutesMessage(widget));
    final slotsChanged =
        widget.slotMinutes != oldWidget.slotMinutes ||
        _snapMinutes != (oldWidget.snapMinutes ?? oldWidget.slotMinutes) ||
        widget.hours != oldWidget.hours;
    if (slotsChanged) {
      _cancelForNewSlots();
    }
    final policy = widget.editPolicy ?? _unrestricted;
    final policyChanged = policy != _policy;
    final leftEditMode = oldWidget.editable && !widget.editable;
    if (policyChanged || leftEditMode) {
      _cancelEdits();
    }
    if (leftEditMode) {
      _resetCreateGestures();
    }
    _rules = _rules.updated(
      policy: policy,
      hours: widget.hours,
      slotMinutes: _snapMinutes,
    );
    if (policyChanged) {
      _takeOverlapFit();
    }
    if (!setEquals(widget.createResources, oldWidget.createResources)) {
      _placeRangeAgain();
    }
    final blockBuilderChanged = widget.blockBuilder != oldWidget.blockBuilder;
    final chipBuilderChanged = widget.chipBuilder != oldWidget.chipBuilder;
    if (blockBuilderChanged) {
      _blockBuilder = _blockBuilderOf(widget);
    }
    if (chipBuilderChanged) {
      _chipBuilder = _chipBuilderOf(widget);
    }
    if (blockBuilderChanged || chipBuilderChanged) {
      _placementBuilder = (context, view) {
        return _buildPlacement(context, view);
      };
    }
    final storeChanged = widget.store != oldWidget.store;
    if (storeChanged) {
      oldWidget.store.removeListener(_handleStore);
      widget.store.addListener(_handleStore);
      _offRange = null;
    }
    _staleAsk.listen(widget.store);
    final nowChanged = widget.now != oldWidget.now;
    if (nowChanged) {
      oldWidget.now.removeListener(_handleNow);
      widget.now.addListener(_handleNow);
    }
    // The zone first, on the old widget's days, so a zone change alone
    // leaves the tracks' comparison below to the days, hours and weekdays.
    _takeZone(oldWidget);
    final tracks = _tracksOf(widget, _stripRows, widget.store.zone);
    final tracksChanged = tracks != _tracks;
    assert(
      (tracks.columnCount > 1) == (_tracks.columnCount > 1),
      "A TimedGrid keeps one day column or more than one; give a grid that "
      "changes between them its own key.",
    );
    assert(
      widget.showsDayHeader == oldWidget.showsDayHeader,
      "A TimedGrid keeps its day header or its lack of one; give a grid "
      "that changes it its own key.",
    );
    if (tracks.firstDay != _tracks.firstDay ||
        tracks.dayCount != _tracks.dayCount ||
        tracks.weekdays != _tracks.weekdays) {
      _stripExpanded = false;
      // The dragged key and its span can be the same on the new days, as a
      // bar's over both are, where no placement cancels its drag.
      _cancelDrag();
    }
    if (tracks.firstDay != _tracks.firstDay ||
        tracks.dayCount != _tracks.dayCount) {
      // Its runs of read days border the old range.
      _offRange = null;
    }
    // Equal tracks are kept, so the lists they build at their first read
    // are not built again.
    if (tracksChanged) {
      _tracks = tracks;
    }
    if (tracksChanged) {
      // A create range in flight detaches, as its cells are rows and
      // columns of the tracks it began on, and the strip marks an open
      // create flow's days on the new columns.
      _detachRange();
      _updateStripMark();
    }
    if (!widget.editable) {
      _selectedBlock.value = null;
    }
    final now = widget.now.value;
    final nowTaken = now != _calendarNow;
    if (nowTaken) {
      _calendarNow = now;
      _noteStripToday();
    }
    // Compared first, so a build that changes none of them, as each pinch
    // update's is, makes no limits.
    if (nowTaken || policyChanged || widget.editable != oldWidget.editable) {
      _limits.value = _limitsOf();
    }
    if (tracksChanged || nowChanged) {
      _nowMark = _nowMarkOf(now.time);
    }
    if (tracksChanged ||
        widget.selectedDay != oldWidget.selectedDay ||
        now.today != _header.value.today) {
      _header.value = (
        tracks: _tracks,
        selectedDay: widget.selectedDay,
        today: now.today,
      );
    }
    // The axes first, so the items the sync places fit the lattice they
    // land on.
    final size = _size;
    if (size != null &&
        (tracksChanged ||
            widget.editable != oldWidget.editable ||
            widget.weekdays != oldWidget.weekdays ||
            widget.hours != oldWidget.hours ||
            widget.hourLabelFormat != oldWidget.hourLabelFormat ||
            widget.minDayWidth != oldWidget.minDayWidth ||
            widget.minSlotHeight != oldWidget.minSlotHeight ||
            widget.bottomPadding != oldWidget.bottomPadding)) {
      _fitAxes(size);
    }
    final rangeChanged =
        widget.loadRange != oldWidget.loadRange ||
        (widget.loadRange == null && tracksChanged);
    var loadDaysChanged = false;
    if (rangeChanged) {
      final firstDay = _loadFirstDay;
      final lastDay = _loadLastDay;
      _takeLoadRange();
      loadDaysChanged = _loadFirstDay != firstDay || _loadLastDay != lastDay;
      if (loadDaysChanged && widget.loadRange != null) {
        _selectedBlock.value = null;
      }
    }
    if (storeChanged || rangeChanged) {
      _noteLoad();
    }
    if (storeChanged || loadDaysChanged || widget.store.zone != _askedZone) {
      _scheduleAsk();
    }
    if (storeChanged || tracksChanged || rangeChanged) {
      // New days are not ready yet, so they do not animate in either way;
      // new hours move every block at once.
      _sync(animate: !tracksChanged);
      // A new minute in the same update asks below, for every drag.
      if (storeChanged && !nowTaken) {
        _askDragAgain(overlapsOnly: true);
      }
    } else if (widget.editable != oldWidget.editable &&
        _syncedReady &&
        _applyStripRows(_stripRowsOf(_layout.barRows))) {
      // Edit mode gives an empty strip its row, or takes it away: the kept
      // split, placed again on the moved slot rows.
      _placeLayout(disable: true);
    }
    // After the sync, so the slot test of the range's anchor and the test
    // of its range read the pieces of the store this build gives.
    if (nowTaken) {
      _refillRange();
      // A new minute can change what the gate answers; the build after
      // this one hands the board the configs.
      _askDragAgain(overlapsOnly: false);
    } else if (storeChanged || rangeChanged) {
      _placeRangeAgain();
    }
  }

  /// Takes [TimedGrid.editPolicy], or [_unrestricted] where it is null, in
  /// the grid's hours and steps ([_snapMinutes]), the rules' slots, reading
  /// its day limit and whether it allows overlaps ([CalendarEditRules]).
  void _takePolicy() {
    _rules = CalendarEditRules<T>(
      policy: widget.editPolicy ?? _unrestricted,
      hours: widget.hours,
      slotMinutes: _snapMinutes,
    );
  }

  /// Reads [_offersOverlaps] of the policy the grid has just taken, asking
  /// [CalendarEditPolicy.refusesEveryOverlap] only where [_allowsOverlaps]
  /// is false; where that changes it after [_applyTheme] made the configs,
  /// makes [_editConfig] again, the one config whose fit runs. Runs
  /// wherever the grid takes a policy: in [initState], in
  /// [didUpdateWidget] for a new policy, and in [reassemble].
  void _takeOverlapFit() {
    final offers = !_allowsOverlaps && !_policy.refusesEveryOverlap;
    if (offers == _offersOverlaps) {
      return;
    }
    _offersOverlaps = offers;
    if (_themed != null) {
      _editConfig = _dragConfigOf(enabled: true);
    }
  }

  /// [_limits]' value as the widget and the fields stand.
  _EditLimits<T>? _limitsOf() {
    return widget.editable ? _EditLimits<T>(_policy, _calendarNow) : null;
  }

  /// Ends the gestures that new slots or hours leave on rows they no
  /// longer have, writing nothing: cancels the board's drag
  /// ([_cancelDrag]), and detaches a create range and clears the range a
  /// create flow marks. Runs before [_tracks] is replaced.
  void _cancelForNewSlots() {
    _cancelDrag();
    _detachRange();
    _creating = null;
    _creatingRange = null;
    _stripCreating = null;
    _updateStripMark();
  }

  /// Ends the gestures that edit, writing nothing, for a new policy, which
  /// would answer them otherwise, and on leaving edit mode: cancels the
  /// board's drag ([_cancelBoardDrag]), keeping its [_Dragging.lifted], so
  /// the [_handleDragEnd] the cancel queues puts a lifted entry's other
  /// pieces back, and detaches a create range. The range a create flow
  /// marks stays, as its range is reported already. Runs before [_tracks]
  /// is replaced, and before the strip's rows change, whose crossing read
  /// then finds no drag pointer.
  void _cancelEdits() {
    _cancelBoardDrag();
    _detachRange();
    _updateStripMark();
  }

  /// Makes the create gestures, with the device's gesture settings as
  /// [didChangeDependencies] last read them.
  void _makeCreateGestures() {
    // Each pointer kind goes to one range recognizer, and a press let go
    // before it starts a range creates nothing. A precise pointer starts
    // one once held or once it passes [createPressSlop], before the
    // scrollable's pan passes its own slop, and the pan never takes a
    // mouse. Touch starts one only after a hold: the delayed recognizer
    // rejects a pointer that moves first, leaving the drag to the
    // scrollable. A refused press begins at the same moments, so it
    // claims a pointer only where an admitted one would.
    _createPress = _CreatePress(
      debugOwner: this,
      onStart: _beginRange,
      gestureSettings: _gestureSettings,
    );
    _refusedPress = _CreatePress(
      debugOwner: this,
      onStart: _startRefusedPress,
      gestureSettings: _gestureSettings,
    );
  }

  /// Disposes the create gestures and makes them anew. A disposed
  /// recognizer rejects each pointer it holds in that pointer's arena
  /// ([MultiDragGestureRecognizer.dispose]), so a press in edit mode that
  /// has not started a create range starts none once edit mode ends, and
  /// a held finger is left to the scrollable; a range already begun is
  /// detached by [_cancelEdits]. Runs on leaving edit mode.
  void _resetCreateGestures() {
    _createPress.dispose();
    _refusedPress.dispose();
    _makeCreateGestures();
  }

  /// Detaches the create range in flight, which then reports nothing, and
  /// leaves [_Ranging]; the caller updates the strip's marks.
  void _detachRange() {
    if (_range != null) {
      _mode = const _Idle();
    }
  }

  /// Cancels the board's drag on tracks about to be replaced, writing
  /// nothing ([_cancelBoardDrag]), and forgets its [_Dragging.lifted], so
  /// the sync on the new tracks puts a lifted entry's pieces back. Runs
  /// before [_tracks] is replaced and so before any placement on the new
  /// tracks, which may drop the dragged key.
  void _cancelDrag() {
    _cancelBoardDrag();
    final drag = _drag;
    if (drag != null) {
      drag.lifted = null;
    }
  }

  /// Cancels the board's drag, requesting nothing: a span write of its key to
  /// the span it holds, whose mutation cancel runs before the write and
  /// queues [_handleDragEnd]; and forgets the drag's crossing state, so its
  /// release requests nothing.
  void _cancelBoardDrag() {
    final dragged = _drag?.key;
    if (dragged != null && _board.isDragging(dragged)) {
      final span = _board.spanOf(dragged);
      if (span != null) {
        _board.moveItem(dragged, span);
      }
    }
    _clearCross();
  }

  /// Takes the store's zone where it is not the one [_tracks] are on:
  /// ends the edits in flight, writing nothing ([_cancelDrag],
  /// [_detachRange]), puts [grid]'s days on the zone's clock, takes
  /// [TimedGrid.now] as the grid's clock, and moves what the grid holds of
  /// the old clock to the new one: the entries its held moves show
  /// ([_held]) and the slots an open create flow marks ([_creating]).
  /// Returns whether it took a zone.
  ///
  /// It syncs nothing and installs no animation: the store notify that
  /// brought the zone, or the build of a new store, syncs the refiled
  /// entries on the new tracks as any store change does. [grid] is the
  /// widget whose days, hours and weekdays the grid holds, the old one in
  /// [didUpdateWidget], so a zone change alone leaves no new tracks there.
  bool _takeZone(TimedGrid<T> grid) {
    final zone = widget.store.zone;
    if (zone == _tracks.zone) {
      return false;
    }
    _cancelDrag();
    _detachRange();
    _tracks = _tracksOf(grid, _stripRows, zone);
    _offRange = null;
    for (final MapEntry(key: id, value: held) in _held.entries.toList()) {
      _held[id] = (request: held.request, shown: _entryOnClock(held.shown));
    }
    final now = widget.now.value;
    _calendarNow = now;
    _nowMark = _nowMarkOf(now.time);
    _header.value = (
      tracks: _tracks,
      selectedDay: widget.selectedDay,
      today: now.today,
    );
    _noteStripToday();
    final creating = _creatingRange;
    if (creating != null) {
      _creating = CalendarDates.wallSpanOf(
        CalendarDates.inZone(creating.start, zone: zone),
        CalendarDates.inZone(creating.end, zone: zone),
      );
    }
    _updateStripMark();
    if (widget.editable) {
      _limits.value = _limitsOf();
    }
    return true;
  }

  /// [entry] on the clock of [_tracks]' zone: a timed entry at its
  /// instants, and an all-day one on its dates, as a store refiles them.
  CalendarEntry<T> _entryOnClock(CalendarEntry<T> entry) {
    final zone = _tracks.zone;
    DateTime onClock(DateTime time) {
      if (entry.isAllDay) {
        return CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(time),
          zone: zone,
        );
      }
      return CalendarDates.inZone(time, zone: zone);
    }

    return entry.copyWith(start: onClock(entry.start), end: onClock(entry.end));
  }

  /// The tracks [widget] lays out under [stripRows] all-day strip rows, on
  /// [zone]'s clock.
  static GridTracks _tracksOf<T>(
    TimedGrid<T> widget,
    int stripRows,
    Location? zone,
  ) {
    final tracks = GridTracks(
      firstDay: CalendarDates.dayNumber(widget.firstDay),
      dayCount: widget.dayCount,
      weekdays: widget.weekdays,
      hours: widget.hours,
      // The day header, the rule above the all-day strip and its rows
      // where it has some, then the room above the first slot or the row
      // counting the entries before the hours.
      firstSlotRow:
          (widget.showsDayHeader ? 1 : 0) +
          (stripRows > 0 ? 1 + stripRows : 0) +
          1,
      slotMinutes: widget.slotMinutes,
      snapMinutes: widget.snapMinutes,
      zone: zone,
    );
    assert(
      tracks.columnCount > 0,
      "No day of the range is on a shown weekday.",
    );
    return tracks;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    _gestureSettings = settings;
    _createPress.gestureSettings = settings;
    _refusedPress.gestureSettings = settings;
    _applyTheme();
  }

  @override
  void reassemble() {
    _GridStyles._reset();
    super.reassemble();
    _applyTheme();
    // A reload can change what a getter of the policy held answers, which
    // stays `==` to itself and so is not taken again by an update.
    _takePolicy();
    _takeOverlapFit();
    // And what its answers give the gate; the build the reload marks
    // hands the board the configs.
    _askDragAgain(overlapsOnly: false);
    // A create range in flight reads its limits and its anchor's slot
    // again by the answers the reload gives, and tests its range again.
    _refillRange();
  }

  /// Reads the styles of the theme above the grid; on new ones, makes both
  /// drag configs again where the dragged block's opacity changed, and
  /// gives the board their animation, unless a frame will put it back
  /// after a sync that disabled it, so that sync's motion stays off.
  void _applyTheme() {
    final styles = _GridStyles.of(context);
    final old = _themed;
    if (identical(styles, old)) {
      return;
    }
    _themed = styles;
    if (old == null ||
        old.theme.draggedBlockOpacity != styles.theme.draggedBlockOpacity) {
      _editConfig = _dragConfigOf(enabled: true);
      _fitlessConfig = _dragConfigOf(enabled: true, fits: false);
      _viewConfig = _dragConfigOf(enabled: false);
    }
    if (!_restoreScheduled) {
      _board.animationStyle = styles.animation;
    }
  }

  @override
  void dispose() {
    widget.now.removeListener(_handleNow);
    _pinch.dispose();
    _scrollHold.release();
    _createPress.dispose();
    _refusedPress.dispose();
    widget.store.removeListener(_handleStore);
    _staleAsk.dispose();
    _header.dispose();
    _hiddenCount.dispose();
    _strip.dispose();
    _stripMark.dispose();
    _selectedBlock.dispose();
    _limits.dispose();
    _besideCursor.dispose();
    _hourLabels.dispose();
    // The board has unmounted by now, so nothing still listens to the
    // controllers.
    _board.dispose();
    _verticalScroll.dispose();
    _horizontalScroll.dispose();
    super.dispose();
  }

  /// The board key of [shape]: a piece's is its entry's id and its day's
  /// offset from the entry's first day, and a bar's its entry's id.
  static GridKey _keyOf<T>(GridShape<T> shape) {
    switch (shape) {
      case GridPiece<T>(:final shown, :final day):
        return GridKey.piece(
          shown.id,
          day - CalendarDates.dayNumber(shown.entry.start),
        );
      case GridBar<T>(:final shown):
        return GridKey.bar(shown.id);
    }
  }

  /// The steps of the hours, [_rowHeight] each, under the frozen day
  /// header where the grid shows one and the all-day strip's
  /// [_stripRows], [_stripRowHeight] each, under the row of
  /// [_stripTopHeight] that is the rule along the strip's top edge
  /// ([_StripTop]) where it has some; that row and the strip's first
  /// [_rowFrozenStripRows] are frozen with the header. Above the slots a
  /// row of [_labelRoom], which scrolls with them, or the row counting the
  /// entries before the hours where [_notices] has one, frozen unless strip
  /// rows scroll above it ([_aboveFrozen]), and below them a row of
  /// [_labelRoom] or the frozen row counting those after.
  BoardAxisConfig _rowsConfig() {
    return BoardAxisConfig(
      axis: ExplicitAxis(<double>[
        if (widget.showsDayHeader) _headerHeight,
        if (_stripRows > 0) _stripTopHeight,
        ...List<double>.filled(_stripRows, _stripRowHeight),
        _edgeAbove,
        ...List<double>.filled(_tracks.rowCount, _rowHeight),
        _edgeBelow,
      ]),
      frozenStart: _stripStart + _rowFrozenStripRows + (_aboveFrozen ? 1 : 0),
      frozenEnd: _notices.below ? 1 : 0,
    );
  }

  /// The strip rows to freeze under the day header: each, where they and
  /// the rows above them fit [_frozenStripShare] of the grid's height, as
  /// they do before the grid knows its size; and otherwise the most that
  /// fit it, and never fewer than the collapsed strip's three and its
  /// count row, so a collapsed strip stays frozen whole. The rows past
  /// them scroll with the hours.
  int get _frozenStripRows {
    final size = _size;
    if (size == null || _stripRows <= collapsedStripRows + 1) {
      return _stripRows;
    }
    final fit =
        ((size.height * _frozenStripShare -
                    _measuredHeaderExtent -
                    _stripTopHeight) /
                _stripRowHeight)
            .floor();
    return math.min(_stripRows, math.max(collapsedStripRows + 1, fit));
  }

  /// Whether some of the strip's rows scroll with the hours, under the
  /// ones the band keeps ([_rowFrozenStripRows]).
  bool get _stripPartial {
    return _rowFrozenStripRows < _stripRows;
  }

  /// Whether the row above the first slot is frozen: the row counting the
  /// entries before the hours, where no strip row scrolls above it, a band
  /// being a run of rows from the top. The room above the first slot, in
  /// that row's place where there is none, scrolls with the hours.
  bool get _aboveFrozen {
    return _notices.above && !_stripPartial;
  }

  /// The all-day strip's first row: under the day header where the grid
  /// shows one, and under the rule above the strip where it has rows.
  int get _stripStart {
    return (widget.showsDayHeader ? 1 : 0) + (_stripRows > 0 ? 1 : 0);
  }

  /// Whether [row] is one of the all-day strip's rows.
  bool _isStripRow(int row) {
    return row >= _stripStart && row < _stripStart + _stripRows;
  }

  /// Whether [barRows] bar rows overflow the collapsed strip: more than
  /// its first [collapsedStripRows] and its count row hold, so that the
  /// count row takes less room than the rows it hides.
  static bool _overflows(int barRows) {
    return barRows > collapsedStripRows + 1;
  }

  /// Whether the strip shows the collapsed strip's count row, its fourth:
  /// where the bars overflow the collapsed strip and the strip has the
  /// collapsed strip's rows. It follows the rows the strip has, not
  /// [_stripExpanded], which a block's drag keeps them from following
  /// until it ends ([_applyStripRows]).
  bool get _stripCounted {
    return _overflows(_layout.barRows) && _stripRows == collapsedStripRows + 1;
  }

  /// Whether the strip shows every row of bars that overflow the
  /// collapsed strip, so its second row's gutter cell holds the pill
  /// collapsing it: where it has more rows than the collapsed strip, which
  /// it follows as [_stripCounted] does.
  bool get _stripCollapsible {
    return _overflows(_layout.barRows) && _stripRows > collapsedStripRows + 1;
  }

  /// The strip rows the placement puts bars in: a collapsed strip's first
  /// three, and otherwise every one.
  int get _shownStripRows {
    return _stripCounted ? collapsedStripRows : _stripRows;
  }

  /// Whether the board holds the placement of the kept split as it stands
  /// ([_placed]): the same split on the same tracks, with the same lift
  /// and the same strip rows.
  bool get _placementCurrent {
    final placed = _placed;
    return placed != null &&
        identical(placed.layout, _layout) &&
        placed.tracks == _tracks &&
        placed.lifted == _drag?.lifted &&
        placed.shownRows == _shownStripRows;
  }

  /// The strip rows [barRows] bar rows lay out: none with no bar, or one
  /// empty row in edit mode; three and a count row where they overflow
  /// the collapsed strip ([_overflows]) and the strip is not expanded; and
  /// otherwise each.
  int _stripRowsOf(int barRows) {
    if (barRows == 0) {
      return widget.editable ? 1 : 0;
    }
    if (_overflows(barRows) && !_stripExpanded) {
      return collapsedStripRows + 1;
    }
    return barRows;
  }

  /// Gives the strip cells [_calendarNow]'s today, and the rest of what
  /// they show as it is: new tracks reach them only with the sync that
  /// places items on those tracks.
  void _noteStripToday() {
    final state = _strip.value;
    if (state.today == _calendarNow.today) {
      return;
    }
    _strip.value = (
      tracks: state.tracks,
      today: _calendarNow.today,
      counted: state.counted,
      below: state.below,
      collapsible: state.collapsible,
    );
  }

  _StripState _stripStateOf() {
    return (
      tracks: _tracks,
      today: _calendarNow.today,
      counted: _stripCounted,
      below: _layout.below,
      collapsible: _stripCollapsible,
    );
  }

  /// Lays out [rows] strip rows in place of the ones the grid has, and
  /// returns whether they differ. A change moves every slot row by it: the
  /// tracks and the rows follow, a create range in flight, whose cells
  /// name rows it no longer has, detaches and reports nothing, an open
  /// create flow's marks, kept as times, stay on their slots, and a
  /// crossing drag reads its cell again once the board has laid the new
  /// rows out. The caller places the kept split on the new rows.
  ///
  /// While the board drags a block that has not requested its landing
  /// ([_Dragging.requested]) it keeps the rows the grid has and returns
  /// false: the block's span would move with the slot rows, which cancels
  /// its drag, so the rows wait for the drag's end ([_handleDragEnd]). A
  /// bar's span, in the strip, keeps its row ([_keptBar]).
  bool _applyStripRows(int rows) {
    final drag = _drag;
    final holds = drag != null && !drag.requested && !drag.key.isBar;
    if (rows == _stripRows || holds) {
      _strip.value = _stripStateOf();
      return false;
    }
    _stripRows = rows;
    _tracks = _tracksOf(widget, rows, widget.store.zone);
    if (_range != null) {
      _detachRange();
      _updateStripMark();
    }
    final size = _size;
    if (size != null) {
      _fitAxes(size);
    } else {
      _replaceRows();
    }
    _strip.value = _stripStateOf();
    _scheduleCrossRead();
    return true;
  }

  /// The height of the row above the slots.
  double get _edgeAbove {
    return _notices.above ? _noticeHeight : _labelRoom;
  }

  /// The height of the row below the slots: the row counting the entries
  /// after the hours, or the room, and [TimedGrid.bottomPadding] under it.
  double get _edgeBelow {
    return (_notices.below ? _noticeHeight : _labelRoom) + widget.bottomPadding;
  }

  /// Gives the board the rows [_rowsConfig] makes, and notes what they
  /// were made for. Rows that freeze the strip whole drop the minute an
  /// expand kept ([_minuteBeforeExpand]).
  void _replaceRows() {
    _rowHours = _tracks.hours;
    _rowSlotMinutes = _tracks.slotMinutes;
    _rowSnapMinutes = _tracks.snapMinutes;
    _rowRoom = _labelRoom;
    _rowHeaderHeight = _headerHeight;
    _rowStripRowHeight = _stripRowHeight;
    _rowNotices = _notices;
    _rowStripRows = _stripRows;
    _rowFormat = widget.hourLabelFormat;
    _rowBottomPadding = widget.bottomPadding;
    _rowFrozenStripRows = _frozenStripRows;
    if (!_stripPartial) {
      _minuteBeforeExpand = null;
    }
    _board.rows = _rowsConfig();
  }

  /// The day header's height in the rows the board has, or 0 where the
  /// grid shows none.
  double get _headerExtent {
    return widget.showsDayHeader ? _rowHeaderHeight : 0.0;
  }

  /// The day header's height as the last build measured it, or 0 where the
  /// grid shows none: the height of the rows [_fitAxes] fits.
  double get _measuredHeaderExtent {
    return widget.showsDayHeader ? _headerHeight : 0.0;
  }

  /// Measures [_headerHeight] in [context]: a day's short name over its
  /// number, each in its box ([_headerBoxesIn]), and never less than
  /// [_leastHeaderHeight].
  void _measureHeader(
    BuildContext context,
    _GridStyles styles,
    CalendarLocalizations strings,
  ) {
    final boxes = _headerBoxesIn(context, styles, strings);
    _headerHeight = math.max(
      _leastHeaderHeight,
      boxes.name.height + boxes.number.height,
    );
  }

  /// Measures [_stripRowHeight] in [context]: a bar [_leastBarHeight] tall
  /// at no text scaling, inside [_barInset], and at a larger text one line
  /// of each text a strip row holds, a bar's title in the default bar's
  /// style, the count chip's and the Less pill's, with the room the bar
  /// leaves around that line at no scaling, as [numberBoxIn] keeps the
  /// room around a number. The default bar's line is the theme's
  /// [CalendarThemeData.chipTitleStyle], which a [TimedGrid.chipBuilder]
  /// draws in too where its bars are to fit.
  void _measureStripRow(BuildContext context, _GridStyles styles) {
    var bar = _leastBarHeight;
    for (final style in <TextStyle>[
      styles.theme.chipTitleStyle,
      styles.stripMoreLabel,
      styles.hiddenLabel,
    ]) {
      final scaled = labelSizeIn(context, style, _lineSample).height;
      final unscaled = labelSizeIn(
        context,
        style,
        _lineSample,
        scaler: TextScaler.noScaling,
      ).height;
      bar = math.max(bar, scaled + math.max(0.0, _leastBarHeight - unscaled));
    }
    _stripRowHeight = bar + _barInset.vertical;
  }

  /// The all-day strip's height in the rows the board has.
  double get _stripExtent {
    return _stripRows * _rowStripRowHeight;
  }

  /// The height of the rule above the all-day strip as the board lays it
  /// out: [_stripTopHeight] where the strip has rows, and 0 otherwise.
  double get _stripTopExtent {
    return _stripRows > 0 ? _stripTopHeight : 0.0;
  }

  /// The height of the frozen rows above the slots: the day header, the
  /// rule above the all-day strip and the strip's frozen rows, and the
  /// row counting the entries before the hours, each where the grid shows
  /// it frozen.
  double get _leadingExtent {
    return _headerExtent +
        _stripTopExtent +
        _rowFrozenStripRows * _rowStripRowHeight +
        (_aboveFrozen ? _aboveRowExtent : 0.0);
  }

  /// The height of the row above the slots as the rows the board has lay
  /// it out: the row counting the entries before the hours, or the room.
  double get _aboveRowExtent {
    return _notices.above ? _noticeHeight : _rowRoom;
  }

  /// Where the strip's last row ends in the viewport's paint space: under
  /// the band where it keeps every strip row, and otherwise where the
  /// scrolled rows end at the vertical scroll offset, or the band's edge
  /// where they lie under it.
  double get _stripBottom {
    final whole = _headerExtent + _stripTopExtent + _stripExtent;
    if (!_stripPartial || !_verticalScroll.hasClients) {
      return whole;
    }
    return math.max(_leadingExtent, whole - _verticalScroll.position.pixels);
  }

  /// The row counting the entries before the hours, or null where
  /// [_notices] has none.
  int? get _rowAbove {
    return _notices.above ? _tracks.firstSlotRow - 1 : null;
  }

  /// The row counting the entries after the hours, or null where
  /// [_notices] has none.
  int? get _rowBelow {
    return _notices.below ? _tracks.lastSlotRow + 1 : null;
  }

  /// Column 0 is the frozen hour gutter; columns 1 onward are the days
  /// [_tracks] shows. The `laneExtent` makes the day axis the lane axis,
  /// so pieces sharing a day's time sit side by side: those of entries a
  /// policy allowing overlaps let share it, and those a failed move
  /// returns under another entry's pending move.
  BoardAxisConfig _columnsConfig() {
    return BoardAxisConfig(
      axis: ExplicitAxis(<double>[
        _gutterWidth,
        ...List<double>.filled(_tracks.columnCount, _dayWidth),
      ]),
      frozenStart: 1,
      laneExtent: _dayWidth,
    );
  }

  /// The hour gutter as wide as [_HourLabels.gutter], then the day columns
  /// across the rest of [size]'s width and the slots down its height, each
  /// [GridTracks.rowsPerSlot] rows of its steps, the columns and the slots
  /// stretched to fill it and never smaller than [TimedGrid.minDayWidth]
  /// and [TimedGrid.minSlotHeight]. Called from the layout callback, so the
  /// first frame lays the board out at its size, and from
  /// [didUpdateWidget] at the last size, so new tracks reach the board in
  /// the build that places items on them.
  ///
  /// An axis is replaced only when its extent or its tracks change. The
  /// rows are replaced for new hours or a new slot or step length even at
  /// the same count and height, for new [_notices] or strip rows, and for
  /// a new [_labelRoom] or hour format, which also rebuilds the gutter
  /// cells and so what they tell a screen reader, and the blocks and bars,
  /// whose details carry the format and whether a block covers three slots
  /// ([CalendarBlockDetails.tall]).
  void _fitAxes(Size size) {
    _size = size;
    final oldColumns = _board.columns;
    final gutter = _hourLabels.gutter;
    final dayWidth = math.max(
      widget.minDayWidth,
      _share(size.width - gutter, _tracks.columnCount),
    );
    final slotHeight = math.max(
      widget.minSlotHeight,
      _share(
        size.height -
            _measuredHeaderExtent -
            _stripTopExtent -
            _stripRows * _stripRowHeight -
            _edgeAbove -
            _edgeBelow,
        _tracks.slotCount,
      ),
    );
    final rowHeight = slotHeight / _tracks.rowsPerSlot;
    if (gutter != _gutterWidth ||
        dayWidth != _dayWidth ||
        _tracks.columnCount != _columnCount) {
      _gutterWidth = gutter;
      _dayWidth = dayWidth;
      _columnCount = _tracks.columnCount;
      _board.columns = _columnsConfig();
    }
    _slotHeight = slotHeight;
    if (rowHeight != _rowHeight ||
        _tracks.hours != _rowHours ||
        _tracks.slotMinutes != _rowSlotMinutes ||
        _tracks.snapMinutes != _rowSnapMinutes ||
        _labelRoom != _rowRoom ||
        _headerHeight != _rowHeaderHeight ||
        _stripRowHeight != _rowStripRowHeight ||
        _notices != _rowNotices ||
        _stripRows != _rowStripRows ||
        _frozenStripRows != _rowFrozenStripRows ||
        widget.hourLabelFormat != _rowFormat ||
        widget.bottomPadding != _rowBottomPadding) {
      _rowHeight = rowHeight;
      _replaceRows();
    }
    _holdPinchFocal(oldColumns);
  }

  /// The rows [_board] has, as [_holdRows] reads them. The hours' top lies
  /// at the band's edge where the row above the first slot is frozen, and
  /// that row's height under it where it scrolls with the slots: where the
  /// grid opens with its opening line ([initState]).
  _HandedRows _handedRowsNow() {
    return (
      config: _board.rows,
      band: _leadingExtent,
      firstSlotRow: _tracks.firstSlotRow,
      top: _aboveFrozen ? 0.0 : _aboveRowExtent,
      hours: _tracks.hours,
      snapMinutes: _tracks.snapMinutes,
      stripStart: _stripStart,
      stripRows: _stripRows,
    );
  }

  /// Keeps the time at the hours' top ([_handedRowsNow]), or for a pinch
  /// at its focal ([_rowFocal]), across rows the board has not laid out
  /// yet, and notes the rows it hands the board.
  ///
  /// The board keeps the fractional track at the scrolled region's top
  /// across a new rows axis ([RenderBoardViewport]), reading it against
  /// the rows it laid out last, so rows coming or going above the slots,
  /// the strip's or the rule above it, new hours or a new slot length
  /// would move the hours under it. This has the board's next layout put
  /// the track of the new rows that shows what the old track showed
  /// ([_rowAcross]) back there instead
  /// ([BoardController.landSwappedAxisAt]). It runs in the layout builder,
  /// after the frame's scroll activities have moved the offset and right
  /// before the board lays out, so it reads the offset the board will, and
  /// the rows it last handed over are the ones the board laid out last:
  /// every path that replaces the rows rebuilds the grid, which runs the
  /// builder again. Rows whose slots alone change their height outside a
  /// pinch, under a frozen row above the slots, keep the board's own
  /// anchor, which keeps the track at the scrolled region's top: for such
  /// rows, the time at the hours' top. Where the room above the first slot
  /// scrolls instead, the hours' top lies that room's height under the
  /// region's top, which the board's anchor would not keep. An expand that
  /// leaves strip rows scrolling lands at the lattice's top instead
  /// ([_revealStrip]), and the collapse after it at the minute the expand
  /// kept ([_landMinute]).
  void _holdRows() {
    final handed = _handedRows;
    final next = _handedRowsNow();
    _handedRows = next;
    final focal = _rowFocal;
    _rowFocal = null;
    final reveal = _revealStrip;
    _revealStrip = false;
    final minute = _landMinute;
    _landMinute = null;
    final position = _positionOf(_verticalScroll);
    if (handed == null ||
        identical(handed.config.axis, next.config.axis) ||
        position == null ||
        !position.hasPixels) {
      return;
    }
    if (reveal) {
      _board.landSwappedAxisAt(Axis.vertical, 0.0, at: 0.0);
      return;
    }
    if (minute != null) {
      final hours = next.hours;
      _board.landSwappedAxisAt(
        Axis.vertical,
        next.firstSlotRow +
            (minute.clamp(hours.start.toDouble(), hours.end.toDouble()) -
                    hours.start) /
                next.snapMinutes,
        at: next.band + next.top,
      );
      return;
    }
    if (focal == null &&
        next.top == 0.0 &&
        handed.firstSlotRow == next.firstSlotRow &&
        handed.band == next.band &&
        handed.top == next.top &&
        handed.hours == next.hours &&
        handed.snapMinutes == next.snapMinutes) {
      return;
    }
    final from = focal == null
        ? handed.band + handed.top
        : math.max(focal, handed.band);
    final to = focal == null
        ? next.band + next.top
        : math.max(focal, next.band);
    _board.landSwappedAxisAt(
      Axis.vertical,
      _rowAcross(
        handed,
        next,
        trackFractionAt(handed.config.axis, position.pixels + from),
      ),
      at: to,
    );
  }

  /// The track of [next]'s rows that shows what the fractional [track] of
  /// [handed]'s rows shows. A track on the slots, their end included, shows
  /// a minute of the day, which maps to the same minute clamped into
  /// [next]'s hours; a track on the all-day strip keeps its strip row,
  /// clamped into [next]'s strip, so strip rows that scroll stay where
  /// they show as rows come or go under them; any other track above the
  /// slots keeps its distance from the first slot, and one past them its
  /// distance from their end.
  static double _rowAcross(_HandedRows handed, _HandedRows next, double track) {
    final strip = handed.stripStart;
    if (track >= strip && track < strip + handed.stripRows) {
      return (track - strip + next.stripStart).clamp(
        next.stripStart.toDouble(),
        (next.stripStart + next.stripRows).toDouble(),
      );
    }
    final first = handed.firstSlotRow;
    final end = first + handed.hours.slotCountOf(handed.snapMinutes);
    if (track < first) {
      return track - first + next.firstSlotRow;
    }
    if (track > end) {
      return track -
          end +
          next.firstSlotRow +
          next.hours.slotCountOf(next.snapMinutes);
    }
    final minute = (handed.hours.start + (track - first) * handed.snapMinutes)
        .clamp(next.hours.start.toDouble(), next.hours.end.toDouble());
    return next.firstSlotRow + (minute - next.hours.start) / next.snapMinutes;
  }

  /// Keeps the lattice point under [_pinchFocal] there across the columns
  /// that replaced [oldColumns] ([holdFocalAcrossAxisSwap]), leaves its
  /// vertical part to [_holdRows] in [_rowFocal], and clears it.
  void _holdPinchFocal(BoardAxisConfig oldColumns) {
    final focal = _pinchFocal;
    if (focal == null) {
      return;
    }
    _pinchFocal = null;
    _rowFocal = focal.dy;
    final horizontal = _positionOf(_horizontalScroll);
    if (horizontal != null &&
        !identical(oldColumns.axis, _board.columns.axis)) {
      holdFocalAcrossAxisSwap(
        horizontal,
        old: oldColumns.axis,
        next: _board.columns.axis,
        band: _gutterWidth,
        focal: focal.dx,
      );
    }
  }

  /// Starts a pinch from the sizes the grid shows, unless another gesture
  /// runs: a block or a bar moving or resizing, a create range, or another
  /// pinch.
  bool _startPinch(PinchAxis axis, Offset focal) {
    if (_mode is! _Idle) {
      return false;
    }
    _mode = _Pinching(slot: _slotHeight, day: _dayWidth);
    return true;
  }

  /// Reports through [TimedGrid.onZoom] the least size the pinch zooms its
  /// axis to, its scale times the size shown at its start, from
  /// [minSlotHeightLow] to [minSlotHeightHigh] or from [minDayWidthLow] to
  /// [minDayWidthHigh], and notes where its fingers meet for the fit that
  /// follows. On one day column a pinch across zooms nothing, and nor does
  /// one a drag of the board ended.
  void _pinchTo(PinchUpdate update) {
    final from = _mode;
    final onZoom = widget.onZoom;
    final box = _boardBox();
    if (from is! _Pinching || onZoom == null || box == null) {
      return;
    }
    var slot = widget.minSlotHeight;
    var day = widget.minDayWidth;
    switch (update.axis) {
      case PinchAxis.vertical:
        slot = (from.slot * update.scale).clamp(
          minSlotHeightLow,
          minSlotHeightHigh,
        );
      case PinchAxis.horizontal:
        if (_tracks.columnCount == 1) {
          return;
        }
        day = (from.day * update.scale).clamp(minDayWidthLow, minDayWidthHigh);
    }
    if (slot == widget.minSlotHeight && day == widget.minDayWidth) {
      return;
    }
    _pinchFocal = box.globalToLocal(update.focal);
    _forgetPinchFocalAfterFrame();
    onZoom(CalendarGridZoomDetails(minSlotHeight: slot, minDayWidth: day));
  }

  /// Forgets [_pinchFocal] and [_rowFocal] once the next frame is done,
  /// unless a later update took a focal meanwhile. A host that takes the
  /// zoom rebuilds the grid in that frame, whose fit of the axes takes the
  /// focal ([_holdPinchFocal]) and whose layout holds the rows there
  /// ([_holdRows]). One that does not leaves the focal untaken, and the
  /// forget keeps it from the next change of the rows, which then holds
  /// the hours' top rather than where the fingers met. An update delivered
  /// among a frame's post-frame callbacks, as the pointer resampler
  /// delivers one ([GestureBinding.resamplingEnabled]), is taken in the
  /// frame after, and a callback it adds then runs after that frame
  /// ([SchedulerBinding.addPostFrameCallback]), so each update adds its
  /// own and only the last one's forgets.
  void _forgetPinchFocalAfterFrame() {
    final focal = ++_pinchFocalCount;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (focal == _pinchFocalCount) {
        _pinchFocal = null;
        _rowFocal = null;
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _endPinch() {
    if (_mode is _Pinching) {
      _mode = const _Idle();
    }
  }

  /// Holds the board's scrolling while two fingers are down, unless a
  /// block drag or a create range runs, which no pinch starts beside, and
  /// lets it go after.
  void _handleHolding() {
    if (_pinch.holding.value && (_mode is _Idle || _mode is _Pinching)) {
      _scrollHold.hold(<ScrollPosition?>[
        _positionOf(_verticalScroll),
        _positionOf(_horizontalScroll),
      ]);
    } else {
      _scrollHold.release();
    }
  }

  /// One of [count] equal shares of [extent], or 0 when it is unbounded.
  static double _share(double extent, int count) {
    if (!extent.isFinite) {
      return 0.0;
    }
    return extent / count;
  }

  /// Follows the store, taking a new zone first ([_takeZone]), so the sync
  /// lays the refiled entries on tracks of the new clock and animates as
  /// any store change does. It notes the load range's state again
  /// ([_noteLoad]), and where the store's zone is not the one the last ask
  /// asked on, asks for the load range after the frame ([_scheduleAsk]).
  /// The entries of the days outside the range are read again when a check
  /// next needs them ([_offRange]), a create range in flight places its
  /// anchor again on the entries the sync placed and tests the range a
  /// release there would report ([_placeRangeAgain]), and where the policy
  /// forbids overlaps or holds booking rules a drag the board runs asks
  /// its gates again ([_askDragAgain]). Where the policy holds booking
  /// rules and no drag runs, the drag configs are made anew all the same,
  /// so the board's item hosts ask the drop gate for their semantics move
  /// actions again, as a rule's range can reach days whose change places
  /// nothing.
  void _handleStore() {
    _takeZone(widget);
    _noteLoad();
    if (widget.store.zone != _askedZone) {
      _scheduleAsk();
    }
    _offRange = null;
    _sync();
    _placeRangeAgain();
    if (!_askDragAgain(overlapsOnly: true) && _hasRules && _themed != null) {
      _editConfig = _dragConfigOf(enabled: true);
      _fitlessConfig = _dragConfigOf(enabled: true, fits: false);
    }
    setState(() {});
  }

  /// Places the running create range again on the entries as they stand
  /// ([_placeRangeAnchor]), which tests its range where the policy forbids
  /// overlaps ([_reach]). A throw of the policy's answer is reported
  /// ([_reportPolicyThrow]) and the range is detached and cleared, so it
  /// creates nothing. Nothing where no create range runs.
  void _placeRangeAgain() {
    final range = _range;
    if (range == null) {
      return;
    }
    try {
      _placeRangeAnchor(range);
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      setState(_detachRange);
      _updateStripMark();
    }
  }

  /// Hands [request] to [TimedGrid.onMoveRequest], holding it in [_held]
  /// until the future completes, or fails, a throw within the call
  /// included. The hold syncs within the call ([_handleStore]), as a store
  /// write's notify does, a drag of the entry noted as requested first
  /// ([_Dragging.requested]). A failure of the function, either way, is
  /// left uncaught in the zone.
  void _requestMove(CalendarMoveRequest<T> request) {
    final id = request.entry.id!;
    final drag = _drag;
    if (drag != null && drag.key.id == id) {
      drag.requested = true;
    }
    _held[id] = (request: request, shown: request.requested);
    _handleStore();
    final onMoveRequest = widget.onMoveRequest;
    final moving = Future<void>.sync(() {
      return onMoveRequest(request);
    });
    moving.whenComplete(() {
      if (!identical(_held[id]?.request, request)) {
        return;
      }
      _held.remove(id);
      if (mounted) {
        _handleStore();
      }
    });
  }

  /// Whether a write on the entry [id] runs in the store, or a request of
  /// the grid's holds it ([_held]).
  bool _isPending(String id) {
    return _held.containsKey(id) || widget.store.isPending(id);
  }

  /// The entries the store shows on any day from [first] to [last], with
  /// each move [_held] holds in place of its stored entry: its requested
  /// entry, pending, where it covers one of those days and the store still
  /// holds the entry. In the store's order ([compareCalendarEntries]).
  List<CalendarShownEntry<T>> _shownBetween(DateTime first, DateTime last) {
    final shown = widget.store.entriesBetween(first, last);
    if (_held.isEmpty) {
      return shown;
    }
    shown.removeWhere((entry) {
      return _held.containsKey(entry.id);
    });
    final from = CalendarDates.dayNumber(first);
    final to = CalendarDates.dayNumber(last);
    for (final MapEntry(key: id, value: held) in _held.entries) {
      final entry = held.shown;
      if (widget.store.storedEntry(id) != null &&
          CalendarDates.dayNumber(entry.start) <= to &&
          CalendarDates.lastDayNumberOf(entry.start, entry.end) >= from) {
        shown.add(CalendarShownEntry<T>(entry, pending: true));
      }
    }
    shown.sort((a, b) {
      return compareCalendarEntries(a.entry, b.entry);
    });
    return shown;
  }

  /// Where the board's drag session runs, and where [overlapsOnly] the
  /// policy forbids overlaps or holds booking rules, whose ranges read
  /// entries too, makes [_editConfig] and [_fitlessConfig]
  /// again, which the next build hands the board, reads a crossing's cell
  /// again after the frame ([_scheduleCrossRead]), and returns true;
  /// elsewhere makes nothing and returns false. A store notify calls it
  /// [overlapsOnly]: of the gates' answers only the overlap tests read
  /// entries a store change may have changed, and a change only on days
  /// the grid does not show places nothing, so the board's structural
  /// channel does not ask the drop gate again. A new minute, from either
  /// [TimedGrid.now]'s notify ([_handleNow]) or a new clock
  /// ([didUpdateWidget]), and a reload ([reassemble]) call it for every
  /// drag, as the gates and a crossing's landing read [_calendarNow] and
  /// the policy's answers, which the board asks again only for a new
  /// placement, so a still pointer would keep a landing the release then
  /// refuses. A new config on a live session asks the gate again for the
  /// placement the pointer rests on and drops the answers the board kept
  /// ([BoardDragConfig.canDropAt]). The board tears its session down before
  /// it reports the drop, so a drop's own request makes no config.
  bool _askDragAgain({required bool overlapsOnly}) {
    final drag = _drag;
    if ((overlapsOnly && _allowsOverlaps && !_hasRules) ||
        drag == null ||
        !_board.isDragging(drag.key)) {
      return false;
    }
    _editConfig = _dragConfigOf(enabled: true);
    _fitlessConfig = _dragConfigOf(enabled: true, fits: false);
    _scheduleCrossRead();
    return true;
  }

  /// Takes the load range: [TimedGrid.loadRange], or with none the tracks'
  /// days, as local dates.
  void _takeLoadRange() {
    final range = widget.loadRange;
    if (range == null) {
      _loadFirst = CalendarDates.dateOfDayNumber(_tracks.firstDay);
      _loadLast = _lastDay;
    } else {
      _loadFirst = range.first;
      _loadLast = range.last;
    }
    _loadFirstDay = CalendarDates.dayNumber(_loadFirst);
    _loadLastDay = CalendarDates.dayNumber(_loadLast);
  }

  /// The load range's day numbers, the days whose stale days the grid
  /// reads again ([_staleAsk]).
  ({int first, int last}) _loadDays() {
    return (first: _loadFirstDay, last: _loadLastDay);
  }

  /// Notes the store's status of the load range, and its error where that
  /// is failed ([CalendarEntryReader.statusOf],
  /// [CalendarEntryReader.loadErrorOf]), which [_daysReady] and the cover
  /// read. Runs in [initState], in [didUpdateWidget] for a new store or a
  /// new load range, and at each store notify ([_handleStore]).
  void _noteLoad() {
    final store = widget.store;
    final status = store.statusOf(_loadFirst, _loadLast);
    _loadStatus = status;
    _loadError = status == CalendarLoadStatus.failed
        ? store.loadErrorOf(_loadFirst, _loadLast)
        : null;
  }

  /// Asks for the load range after the frame ([_askDays]), once however
  /// many new ranges, stores and zones a frame brings, and asks for that
  /// frame where none is under way, since a store's ask can notify and a
  /// build or a layout must not.
  void _scheduleAsk() {
    if (_askPending) {
      return;
    }
    _askPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _askPending = false;
      if (mounted) {
        _askDays();
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Reads the load range's unread days ([CalendarEntryReader.prefetch]),
  /// unless their read failed: a failed read leaves its days unread, and
  /// the cover's retry reads them again ([_retryLoad]). Takes the store's
  /// zone as the one asked on ([_askedZone]).
  void _askDays() {
    final store = widget.store;
    _askedZone = store.zone;
    if (store.statusOf(_loadFirst, _loadLast) != CalendarLoadStatus.failed) {
      store.prefetch(_loadFirst, _loadLast);
    }
  }

  /// The failure state's retry: a retry of the load range
  /// ([CalendarEntryReader.retry]).
  void _retryLoad() {
    widget.store.retry(_loadFirst, _loadLast);
  }

  DateTime get _lastDay {
    return CalendarDates.dateOfDayNumber(_tracks.lastDay);
  }

  /// Whether this grid's days are ready: whether the store answered the
  /// load range ready when [_noteLoad] last asked.
  bool get _daysReady {
    return _loadStatus == CalendarLoadStatus.ready;
  }

  /// Splits the days' shown entries when the days are ready, and none
  /// otherwise ([TimedGridLayout.of]), lays out the all-day strip's rows and
  /// the rows counting those outside the hours before the pieces, so they
  /// fit the lattice they land on, and places the split once
  /// ([_placeLayout]), whatever rows it changed, unless the board holds
  /// its placement already ([_placementCurrent]): a store notify that
  /// keeps the split on the same tracks places nothing. A sync animates only when
  /// [animate] holds, its days are ready, the last sync found its own days
  /// ready and the rows stay as they were; any other runs under
  /// [BoardAnimationStyle.disabled], and so does every sync until a frame
  /// callback restores the styles' animation. New days reach this grid
  /// through [didUpdateWidget], whose sync does not animate, and a sync
  /// that finds them not read yet leaves [_syncedReady] false, so the sync
  /// the read's completion runs does not animate either.
  void _sync({bool animate = true}) {
    final ready = _daysReady;
    final shown = ready
        ? _shownBetween(widget.firstDay, _lastDay)
        : <CalendarShownEntry<T>>[];
    final layout = TimedGridLayout<T>.of(
      shown,
      _tracks,
      previous: _layout,
      keptBar: _keptBar(),
    );
    _layout = layout;
    final hidden = layout.hidden;
    // While the days are not ready the strip keeps the rows it showed, so
    // no slot moves until they are.
    final restripped = ready
        ? _applyStripRows(_stripRowsOf(layout.barRows))
        : _applyStripRows(_stripRows);
    final relaid = _layOutNotices((
      above: hidden.rowAbove,
      below: hidden.rowBelow,
    ));
    if (!_placementCurrent) {
      _placeLayout(
        disable: !(animate && ready && _syncedReady && !relaid && !restripped),
      );
    }
    final selected = _selectedBlock.value;
    if (selected != null &&
        !layout.pieces.any((piece) {
          return piece.shown.id == selected;
        }) &&
        !layout.bars.any((bar) {
          return bar.shown.id == selected;
        })) {
      _selectedBlock.value = null;
    }
    _syncedReady = ready;
    _hiddenCount.value = hidden;
  }

  /// The strip row of the bar the board drags, which the split keeps it in
  /// ([TimedGridLayout.of]): another row would be a new span, which
  /// cancels the drag. Null where the board drags no bar, and once the
  /// drag requests its landing ([_Dragging.requested]).
  ({String id, int row})? _keptBar() {
    final drag = _drag;
    if (drag == null || drag.requested || !drag.key.isBar) {
      return null;
    }
    final key = drag.key;
    final span = _board.spanOf(key);
    if (span == null || span.rowStart < _stripStart) {
      return null;
    }
    return (id: key.id, row: span.rowStart - _stripStart);
  }

  /// Turns the kept split into the board's items on the current tracks:
  /// its pieces, leaving out, while the drag's [_Dragging.lifted] names an
  /// entry the split still shows with the times it was lifted with, that
  /// entry's pieces other than the dragged one, and its bars in the strip
  /// rows it shows. Under [BoardAnimationStyle.disabled] where [disable]
  /// holds and where the placements drop the key a drag holds, so that key
  /// leaves with no exit and what replaces it shows at once, until a frame
  /// callback restores the styles' animation; otherwise under the board's
  /// style as it stands, so a drop's glide runs on.
  void _placeLayout({required bool disable}) {
    noteEntryPlace();
    final lifted = _drag?.lifted;
    _placed = (
      layout: _layout,
      tracks: _tracks,
      lifted: lifted,
      shownRows: _shownStripRows,
    );
    final dragged = _drag?.key;
    final placements = <BoardPlacement<GridShape<T>>>[];
    var keepsDragged = false;
    for (final piece in _layout.pieces) {
      final column = _tracks.columnOf(piece.day);
      if (column == null) {
        continue;
      }
      final span = pieceSpanOf(_tracks, column, piece.start, piece.end);
      if (span == null) {
        continue;
      }
      final entry = piece.shown.entry;
      if (lifted != null &&
          piece.shown.id == lifted.id &&
          entry.start == lifted.start &&
          entry.end == lifted.end &&
          _keyOf(piece) != dragged) {
        continue;
      }
      if (dragged != null && !keepsDragged && _keyOf(piece) == dragged) {
        keepsDragged = true;
      }
      placements.add(BoardPlacement<GridShape<T>>(piece, span));
    }
    final shownRows = _shownStripRows;
    for (final bar in _layout.bars) {
      final first = _tracks.columnOf(bar.firstDay);
      final last = _tracks.columnOf(bar.lastDay);
      if (bar.row >= shownRows || first == null || last == null) {
        continue;
      }
      if (dragged != null && !keepsDragged && _keyOf(bar) == dragged) {
        keepsDragged = true;
      }
      placements.add(
        BoardPlacement<GridShape<T>>(
          bar,
          BoardSpan(
            rowStart: _stripStart + bar.row,
            colStart: first,
            colSpan: last - first + 1,
          ),
        ),
      );
    }
    final dropsDragged =
        dragged != null && !keepsDragged && _board.contains(dragged);
    final disabled = disable || dropsDragged;
    if (disabled) {
      _board.animationStyle = BoardAnimationStyle.disabled;
    }
    _board.setItems(placements);
    if (disabled) {
      _scheduleStyleRestore();
    }
  }

  /// Lays out the rows [notices] asks for, above and below the slots, in
  /// place of the ones the grid has, and returns whether they differ. Each
  /// takes the place of the room on its side, so no slot changes row, and
  /// the axes are fitted again at the last size, or replaced before the
  /// first layout. A row of another height moves the slots under a still
  /// pointer, so a crossing drag reads its cell again.
  bool _layOutNotices(_Notices notices) {
    if (notices == _notices) {
      return false;
    }
    _notices = notices;
    final size = _size;
    if (size != null) {
      _fitAxes(size);
    } else {
      _replaceRows();
    }
    _scheduleCrossRead();
    return true;
  }

  /// Puts the styles' animation back in a frame callback scheduled
  /// after the diff of the sync that first disabled it. The style setter
  /// stops slides at once but leaves an enter or exit in flight to its
  /// next tick, which reads the style then, and transient callbacks run in
  /// the order they were scheduled. A ticker running before that sync
  /// scheduled its tick already, and one its diff stopped and started
  /// again, which removing an item mid-enter does, scheduled its tick
  /// inside the diff, so each of those ticks runs before the restore and
  /// settles its enters and exits under the disabled style.
  void _scheduleStyleRestore() {
    if (_restoreScheduled) {
      return;
    }
    _restoreScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _restoreScheduled = false;
      if (mounted) {
        _board.animationStyle = _styles.animation;
      }
    });
  }

  /// Whether the board may lift [key]: not while its entry is pending
  /// ([_isPending]), and not when the hours do not hold the entry's start
  /// or end ([CalendarDayHours.holdsTimes]), as for an entry an hours change
  /// left outside them, whose cut-off minutes a drop would lose.
  bool _canDrag(GridKey key) {
    if (_isPending(key.id)) {
      return false;
    }
    final shape = _board.itemOf(key);
    if (shape == null) {
      return false;
    }
    final entry = shape.shown.entry;
    return _tracks.hours.holdsTimes(
      entry.start,
      entry.end,
      isAllDay: entry.isAllDay,
    );
  }

  /// The rows a drag stays inside ([BoardDragConfig.boundsOf]), which hold
  /// the span it starts from and so bind it. A block's are the slot rows
  /// of [_tracks]. A bar's start at the strip's first row, and end with
  /// the strip while its drag pointer lies over the strip or above it, so
  /// the board judges the move by its days whatever row the proxy's top
  /// rounds to, the rule above the strip included; they end with the
  /// lattice once the pointer lies under the strip, where the placement
  /// follows the proxy into rows [_canDropBar] refuses and the crossing's
  /// release decides ([_releaseCross]). The board asks for each pointer
  /// move after [_handlePointerMove] has noted it in [_Dragging.at].
  BoardDragBounds _boundsOf(GridKey key) {
    if (!key.isBar) {
      return BoardDragBounds(
        rows: (start: _tracks.firstSlotRow, end: _tracks.lastSlotRow + 1),
      );
    }
    final drag = _drag;
    final at = drag != null && drag.key == key ? drag.at : null;
    final under = at != null && at.dy >= _stripBottom;
    return BoardDragBounds(
      rows: (
        start: _stripStart,
        end: under ? _tracks.lastSlotRow + 2 : _stripStart + _stripRows,
      ),
    );
  }

  /// Whether the board may land [key] on [span]. No crossing between the
  /// strip and the slots is a board drop: a piece stays inside its day's
  /// rows and a bar inside the strip's, and the grid writes a crossing
  /// itself at its pointer's release ([_handlePointerUp]), after which
  /// every target is refused ([_Dragging.spent]). A piece's move needs
  /// [_policy]'s [CalendarEditPolicy.mayMove], and its resize the edge it
  /// changes in [CalendarEditPolicy.resizableEdges]; then [_rules] must
  /// admit the times ([CalendarEditRules.admitsTimes]): two asks of the
  /// policy at most besides [CalendarEditPolicy.mayOverlap]'s. Where its
  /// [CalendarEditPolicy.allowsOverlaps] is false the times must also share
  /// none with another entry the policy does not let the change share
  /// ([_meetsOtherEntry]), which asks [CalendarEditPolicy.mayOverlap] about
  /// the neighbouring entries that share the times, up to the first it
  /// refuses, with one candidate of the times and the entry. Where the
  /// policy holds booking rules ([_hasRules]), the rules must then admit
  /// the change ([CalendarEditRules.admitsBooking]), read through
  /// [_booked], with the same candidate.
  bool _canDropAt(GridKey key, BoardSpan span) {
    noteDropGate();
    if (_drag?.spent ?? false) {
      return false;
    }
    if (key.isBar) {
      return _canDropBar(key, span);
    }
    // A piece stays inside its day's rows.
    if (span.rowStart < _tracks.firstSlotRow ||
        span.endTrackOn(Axis.vertical) >
            _tracks.lastSlotRow + 1 + precisionErrorTolerance ||
        span.colStart < 1) {
      return false;
    }
    final from = _board.spanOf(key);
    final shape = _board.itemOf(key);
    if (from == null || shape is! GridPiece<T>) {
      return false;
    }
    // The span the drag started from: an unchanged drop is admitted even
    // where the entry already shares its time.
    if (from == span) {
      return true;
    }
    final entry = shape.shown.entry;
    final move = _isMove(key);
    final now = _calendarNow;
    final edges = move ? null : _policy.resizableEdges(entry, now);
    if (move
        ? !_policy.mayMove(entry, now)
        : edges == CalendarResizeEdges.none) {
      return false;
    }
    final times = _timesOf(shape, entry, from, span, move: move);
    if (times == null ||
        (edges != null &&
            !_edgesChange(edges, entry, times.start, times.end)) ||
        !_rules.admitsTimes(
          entry,
          times.start,
          times.end,
          now,
          isAllDay: false,
        )) {
      return false;
    }
    if (!_allowsOverlaps &&
        _meetsOtherEntry(key.id, entry, times.start, times.end)) {
      return false;
    }
    return !_hasRules || _admitsBooking(entry, times.start, times.end);
  }

  /// Whether the booking rules admit the change of [entry] to the timed
  /// range from [start] to [end], read through [_booked] at
  /// [_calendarNow], with the candidate the overlap test of the same times
  /// built ([_candidateFor]).
  bool _admitsBooking(CalendarEntry<T> entry, DateTime start, DateTime end) {
    return _rules.admitsBooking(
      _candidateFor(start, end, entry, null),
      _booked,
      _calendarNow,
      withOverlapRule: false,
    );
  }

  /// The candidate of the timed range from [start] to [end], the change of
  /// [entry] or with none a create, booking [resources] or with none the
  /// entry's: [_candidate] where its times, entry and resources are those,
  /// so a test's overlap asks and the rule ask after them share one, and
  /// otherwise a new one, which [_candidate] then holds.
  CalendarOverlapCandidate<T> _candidateFor(
    DateTime start,
    DateTime end,
    CalendarEntry<T>? entry,
    Set<CalendarResource>? resources,
  ) {
    final booked = resources ?? entry?.resources ?? const <CalendarResource>{};
    final last = _candidate;
    if (last != null &&
        identical(last.entry, entry) &&
        identical(last.resources, booked) &&
        last.start == start &&
        last.end == end) {
      return last;
    }
    return _candidate = CalendarOverlapCandidate<T>(
      start: start,
      end: end,
      entry: entry,
      resources: resources,
    );
  }

  /// Whether [edges] let [entry] take [start] and [end]: each of its times
  /// that changes on an edge they hold.
  static bool _edgesChange<T>(
    CalendarResizeEdges edges,
    CalendarEntry<T> entry,
    DateTime start,
    DateTime end,
  ) {
    return (start == entry.start || edges.hasStart) &&
        (end == entry.end || edges.hasEnd);
  }

  /// Whether the running drag of [key], or with none a semantics action's
  /// report, moves it rather than resizing it.
  bool _isMove(GridKey key) {
    final drag = _drag;
    if (drag == null || drag.key != key) {
      return true;
    }
    return drag.kind == BoardDragKind.move;
  }

  /// Whether the board may land the bar [key] on [span]: inside the
  /// strip's rows, not at its stored columns in another strip row, so a
  /// bar moves only by days, and to times [_policy] admits, a move where
  /// it lets the entry move and a day-edge resize where it lets that edge
  /// resize: two asks of it at most. A bar
  /// shares time with no entry ([NoOverlapsPolicy.rangeSharesTime]), so it
  /// lands over another bar's cells too. Over them a day-edge resize previews
  /// the resized bar's new extent across that bar, which keeps its rect: the
  /// two lie laned in one column by their stored spans and paint in the
  /// board's own item order, which the grid does not set, until the
  /// release stacks them in rows ([TimedGridLayout.bars]). A span of a running
  /// day-edge resize of the bar ([_barResizeOf]) past
  /// [CalendarEditRules.dayLimit]'s days is refused, and holds the drag's
  /// [_Dragging.heldBar] at the range the limit admits, which the release
  /// writes where it is still admitted then ([_heldBarAdmitted]), unless
  /// that range moves the dragged edge against the drag
  /// ([_holdsAgainstDrag]); every other span of that resize clears it.
  bool _canDropBar(GridKey key, BoardSpan span) {
    if (span.rowStart < _stripStart ||
        span.endTrackOn(Axis.vertical) >
            _stripStart + _stripRows + precisionErrorTolerance ||
        span.colStart < 1) {
      return false;
    }
    final from = _board.spanOf(key);
    final shape = _board.itemOf(key);
    if (from == null || shape is! GridBar<T>) {
      return false;
    }
    final edge = _barResizeOf(key, from, span);
    if (from == span) {
      if (edge != null) {
        _holdBar(null);
      }
      return true;
    }
    final entry = shape.shown.entry;
    final now = _calendarNow;
    final times = _barTimesOf(entry, from, span, move: edge == null);
    if (edge != null) {
      final edges = _policy.resizableEdges(entry, now);
      if (edge == BoardResizeEdges.leading ? !edges.hasStart : !edges.hasEnd) {
        _holdBar(null);
        return false;
      }
      if (times != null && !_rules.coversAtMost(times.start, times.end)) {
        final atEnd = edge == BoardResizeEdges.trailing;
        final held = _rules.heldToLimit(
          times.start,
          times.end,
          atEnd: atEnd,
          isAllDay: true,
        );
        _holdBar(
          held != null &&
                  (held.start != entry.start || held.end != entry.end) &&
                  !(atEnd
                      ? _holdsAgainstDrag(entry.end, times.end, held.end)
                      : _holdsAgainstDrag(
                          entry.start,
                          times.start,
                          held.start,
                        )) &&
                  _rules.admitsTimes(
                    entry,
                    held.start,
                    held.end,
                    now,
                    isAllDay: true,
                  )
              ? held
              : null,
        );
        return false;
      }
      _holdBar(null);
    } else if (span.colStart == from.colStart && span.colSpan == from.colSpan) {
      // Another strip row at the stored columns moves no day.
      return false;
    } else if (!_policy.mayMove(entry, now)) {
      return false;
    }
    return times != null &&
        _rules.admitsTimes(entry, times.start, times.end, now, isAllDay: true);
  }

  /// The edge a running day-edge resize of the bar [key] drags, where
  /// [span] is one it resolves: the stored span [from]'s rows, and the
  /// edge it does not drag where [from] has it; null for any other span,
  /// which is a move's.
  BoardResizeEdges? _barResizeOf(GridKey key, BoardSpan from, BoardSpan span) {
    final drag = _drag;
    if (drag == null ||
        drag.key != key ||
        span.rowStart != from.rowStart ||
        span.rowSpan != from.rowSpan) {
      return null;
    }
    switch (drag.kind) {
      case BoardDragKind.resizeColStart:
        return _columnEndOf(span) == _columnEndOf(from)
            ? BoardResizeEdges.leading
            : null;
      case BoardDragKind.resizeColEnd:
        return span.colStart == from.colStart
            ? BoardResizeEdges.trailing
            : null;
      case BoardDragKind.move:
      case BoardDragKind.resizeRowStart:
      case BoardDragKind.resizeRowEnd:
        return null;
    }
  }

  /// The last column [span] covers.
  static int _columnEndOf(BoardSpan span) {
    return (span.endTrackOn(Axis.horizontal) - precisionErrorTolerance).ceil() -
        1;
  }

  /// Sets the drag's [_Dragging.heldBar] and the strip's marks for it.
  void _holdBar(({DateTime start, DateTime end})? held) {
    final drag = _drag;
    if (drag == null || held == drag.heldBar) {
      return;
    }
    drag.heldBar = held;
    _updateStripMark();
  }

  /// The start and end a drag of the bar of [entry] from [from] to [to]
  /// gives the entry, or null where the end would not be after the start.
  /// A [move] moves both by the days between the two spans' first columns'
  /// days; a resize sets the start to its first column's day start where
  /// [to] moved that edge, and the end to the start of the day after its
  /// last column's where it moved that one.
  ({DateTime start, DateTime end})? _barTimesOf(
    CalendarEntry<T> entry,
    BoardSpan from,
    BoardSpan to, {
    required bool move,
  }) {
    if (move) {
      final shift = _tracks.dayAt(to.colStart) - _tracks.dayAt(from.colStart);
      return (
        start: CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(entry.start) + shift,
          zone: _tracks.zone,
        ),
        end: CalendarDates.dateOfDayNumber(
          CalendarDates.dayNumber(entry.end) + shift,
          zone: _tracks.zone,
        ),
      );
    }
    var start = entry.start;
    var end = entry.end;
    if (to.colStart != from.colStart) {
      start = _tracks.dateAt(to.colStart);
    }
    final last = _columnEndOf(to);
    if (last != _columnEndOf(from)) {
      end = CalendarDates.dateOfDayNumber(
        _tracks.dayAt(last) + 1,
        zone: _tracks.zone,
      );
    }
    if (!end.isAfter(start)) {
      return null;
    }
    return (start: start, end: end);
  }

  /// Whether the timed range from [start] to [end], the change of the
  /// entry [id], whose entry is [own], shares time with a timed entry
  /// other than [id] that the store shows on the days the range covers,
  /// shown or not ([NoOverlapsPolicy.rangeSharesTime]), and that [_policy]
  /// does not let it share ([CalendarEditPolicy.mayOverlap]), by
  /// [_visitSharing]'s walk, which visits an entry with a piece on several
  /// columns, or both a piece and an indexed time, once for each; or where
  /// [_byResource], by [_visitOthers]' read of the entries booked on
  /// [own]'s resources, each once. Asks the policy about each entry
  /// visited, up to the first it refuses, with one candidate of the times
  /// and [own] ([_candidateFor]), built at the first ask, so a range no
  /// entry shares builds none.
  bool _meetsOtherEntry(
    String id,
    CalendarEntry<T> own,
    DateTime start,
    DateTime end,
  ) {
    final policy = _policy;
    _candidate = null;
    bool refuses(CalendarEntry<T> other) {
      return !policy.mayOverlap(_candidateFor(start, end, own, null), other);
    }

    if (_byResource) {
      return _visitOthers(id, own.resources, start, end, refuses);
    }
    return _visitSharing(id, own, start, end, refuses);
  }

  /// Calls [visit] with each entry booked on one of [resources], or where
  /// [resources] is null each entry whatever its resources, that the store
  /// shows over the days from [start]'s to the last of [start] to [end]
  /// ([CalendarEntryReader.visitBooked], or with no [resources]
  /// [CalendarEntryReader.visitEntries]), the store's entry of each id
  /// [_held] holds left out, then each held request's entry, booked on one
  /// of [resources] where given, with a part in those days whose entry the
  /// store still holds, as [_shownBetween] shows them; up to the first for
  /// which [visit] returns true, and returns whether one did. No board
  /// query, no loose index search and no read of days off the tracks, and
  /// no visitor built: the store is handed [visit], or with a request held
  /// [_unheldVisitor].
  bool _visitBooked(
    Set<CalendarResource>? resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    if (resources != null && resources.isEmpty) {
      return false;
    }
    final held = _held;
    final store = widget.store;
    if (held.isEmpty) {
      return resources == null
          ? store.visitEntries(start, end, visit)
          : store.visitBooked(resources, start, end, visit);
    }
    final outer = _unheldVisit;
    _unheldVisit = visit;
    try {
      if (resources == null
          ? store.visitEntries(start, end, _unheldVisitor)
          : store.visitBooked(resources, start, end, _unheldVisitor)) {
        return true;
      }
    } finally {
      _unheldVisit = outer;
    }
    final first = CalendarDates.dayNumber(start);
    final last = CalendarDates.lastDayNumberOf(start, end);
    for (final hold in held.values) {
      final entry = hold.shown;
      if (store.storedEntry(hold.request.entry.id!) == null ||
          CalendarDates.dayNumber(entry.start) > last ||
          CalendarDates.lastDayNumberOf(entry.start, entry.end) < first ||
          (resources != null && !_booksAny(entry, resources))) {
        continue;
      }
      if (visit(entry)) {
        return true;
      }
    }
    return false;
  }

  /// [_visitBooked]'s visit of a store entry while a request is held:
  /// [_unheldVisit] of [entry] where [_held] does not hold its id.
  bool _visitUnheld(CalendarEntry<T> entry) {
    return !_held.containsKey(entry.id) && _unheldVisit!(entry);
  }

  /// Whether [entry] is booked on one of [resources].
  static bool _booksAny<T>(
    CalendarEntry<T> entry,
    Set<CalendarResource> resources,
  ) {
    for (final resource in entry.resources) {
      if (resources.contains(resource)) {
        return true;
      }
    }
    return false;
  }

  /// Calls [visit] with each entry [_visitBooked] gives for [resources]
  /// over the range from [start] to [end] that is not the entry [id] and
  /// shares the range's time ([NoOverlapsPolicy.rangeSharesTime]), up to
  /// the first for which [visit] returns true, and returns whether one
  /// did: the overlap read under [_byResource], each entry once. It hands
  /// [_visitBooked] [_otherVisitor], over the fields that hold the read,
  /// so it builds no visitor.
  bool _visitOthers(
    String? id,
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> other) visit,
  ) {
    final outerId = _othersId;
    final outerStart = _othersStart;
    final outerEnd = _othersEnd;
    final outerVisit = _othersVisit;
    _othersId = id;
    _othersStart = start;
    _othersEnd = end;
    _othersVisit = visit;
    try {
      return _visitBooked(resources, start, end, _otherVisitor);
    } finally {
      _othersId = outerId;
      _othersStart = outerStart;
      _othersEnd = outerEnd;
      _othersVisit = outerVisit;
    }
  }

  /// [_visitOthers]' visit of [other]: [_othersVisit] of it where it is
  /// not the entry [_othersId] and shares the time from [_othersStart] to
  /// [_othersEnd] ([NoOverlapsPolicy.rangeSharesTime]).
  bool _visitOther(CalendarEntry<T> other) {
    return other.id != _othersId &&
        NoOverlapsPolicy.rangeSharesTime(_othersStart!, _othersEnd!, other) &&
        _othersVisit!(other);
  }

  /// Calls [visit] with each timed entry other than [id], whose entry is
  /// [own], or with any where both are null, that the store shows on the
  /// days the range from [start] to [end] covers, shown or not, and that
  /// shares the range's time ([NoOverlapsPolicy.rangeSharesTime]), up to
  /// the first for which [visit] returns true, and returns whether one did.
  /// It reads, in this order, the board pieces in the rows the range covers
  /// on the shown columns of its days, one board query per column
  /// ([noteOverlapQuery]); the entries those rows can miss that the split
  /// indexes ([TimedGridLayout.loose]); and, for a range with a day outside
  /// the tracks' range, the ones the store shows there ([_offRangeOver]).
  /// An entry with a piece on several columns, or both a piece and an
  /// indexed time, is visited once for each, unless [once] holds: then a
  /// piece is visited only on the first column the walk reads or where it
  /// holds its entry's start ([GridPiece.first]), and not where the loose
  /// index holds its entry ([GridOverlapIndex.ids]), which visits it, so
  /// each entry is visited once. An entry the split leaves off that index
  /// has a piece on each shown day it covers, so its first piece in the
  /// walk lies on the first column read or holds its start. The walk, as
  /// many columns as the range covers, and at most two searches of
  /// O((m + 1) log n), m being the indexed entries sharing the times that
  /// each reaches ([GridOverlapIndex.visitSharing]); a store read only for
  /// days outside the range no check since the last clearing of
  /// [_offRange] covered.
  bool _visitSharing(
    String? id,
    CalendarEntry<T>? own,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> other) visit, {
    bool once = false,
  }) {
    final tracks = _tracks;
    final loose = _layout.loose;
    final firstDay = CalendarDates.dayNumber(start);
    final lastDay = CalendarDates.lastDayNumberOf(start, end);
    final first = tracks.firstColumnFrom(firstDay);
    final last = tracks.lastColumnUpTo(lastDay);
    final span = CalendarDates.wallSpanOf(start, end);
    var read = false;
    for (var column = first; column <= last; column++) {
      final piece = CalendarDates.pieceOn(span, tracks.dayAt(column));
      if (piece == null) {
        continue;
      }
      final shown = pieceSpanOf(tracks, column, piece.start, piece.end);
      if (shown == null) {
        continue;
      }
      noteOverlapQuery();
      final others = _board.itemsIn(
        shown.rowStart,
        (shown.endTrackOn(Axis.vertical) - precisionErrorTolerance).ceil(),
        column,
        column + 1,
      );
      final firstRead = !read;
      read = true;
      for (final other in others) {
        if (other.id == id) {
          continue;
        }
        final occupant = _board.itemOf(other);
        if (occupant == null ||
            (once &&
                !firstRead &&
                occupant is GridPiece<T> &&
                !occupant.first)) {
          continue;
        }
        final entry = occupant.shown.entry;
        if (!NoOverlapsPolicy.rangeSharesTime(start, end, entry) ||
            (once && (loose?.ids.contains(other.id) ?? false))) {
          continue;
        }
        if (visit(entry)) {
          return true;
        }
      }
    }
    if (loose?.visitSharing(id, own, start, end, visit) ?? false) {
      return true;
    }
    if (firstDay >= tracks.firstDay && lastDay <= tracks.lastDay) {
      return false;
    }
    return _offRangeOver(
      firstDay,
      lastDay,
    ).visitSharing(id, own, start, end, visit);
  }

  /// The index of the timed entries the store shows on the days outside
  /// the tracks' range that the [CalendarDates.dayNumber]s [firstDay] to
  /// [lastDay] cover, [_offRange], having read first the days among them
  /// it has not: one [CalendarEntryReader.entriesBetween] before the range
  /// and one after it at most, each wholly outside the range.
  GridOverlapIndex<T> _offRangeOver(int firstDay, int lastDay) {
    final tracks = _tracks;
    final index = _offRange ??= GridOverlapIndex<T>(
      readFrom: tracks.firstDay,
      readTo: tracks.lastDay,
    );
    if (firstDay < index.readFrom) {
      index.addAll(
        _shownBetween(
          CalendarDates.dateOfDayNumber(firstDay),
          CalendarDates.dateOfDayNumber(index.readFrom - 1),
        ),
      );
      index.readFrom = firstDay;
    }
    if (lastDay > index.readTo) {
      index.addAll(
        _shownBetween(
          CalendarDates.dateOfDayNumber(index.readTo + 1),
          CalendarDates.dateOfDayNumber(lastDay),
        ),
      );
      index.readTo = lastDay;
    }
    return index;
  }

  /// The start and end a drag of [piece] of [entry] from [from] to [to],
  /// both track space, gives the entry, or null where the drag lands on a
  /// time the clock skips or leaves the end not after the start.
  ///
  /// A [move] lands the piece's shown top, its anchor, on the slot [to]
  /// starts on: the anchor is the entry's start for a piece holding it and
  /// not cut by the hours, and otherwise the time the piece's top shows,
  /// its day's start or the hours' start. The landing is the time of
  /// [to]'s start on its column's day, the occurrence of the anchor's kept
  /// on a day whose clock repeats a stretch ([CalendarDates.timeAtWallMinute]),
  /// and the entry's start and end each move by the elapsed time from the
  /// anchor to the landing, so the entry keeps its length. A resize sets the
  /// start whose edge [to] moved off [from]'s to the time of that edge on the
  /// piece's day, the occurrence of the old start's kept likewise, and the
  /// end whose edge moved as [_endAtEdge] gives.
  ({DateTime start, DateTime end})? _timesOf(
    GridPiece<T> piece,
    CalendarEntry<T> entry,
    BoardSpan from,
    BoardSpan to, {
    required bool move,
  }) {
    final hours = _tracks.hours;
    int wallAt(int column, double track) {
      return _tracks.dayAt(column) * CalendarDates.minutesPerDay +
          hours.start +
          ((track - _tracks.firstSlotRow) * _tracks.snapMinutes).round();
    }

    if (move) {
      final cut = piece.start < hours.start;
      final top = math.max(piece.start, hours.start);
      // A top at minute 0 shows the day's start, which a piece continuing
      // from the day before begins at even where the clock skips 00:00.
      final anchor = piece.first && !cut
          ? entry.start
          : top == 0
          ? CalendarDates.dateOfDayNumber(piece.day, zone: _tracks.zone)
          : CalendarDates.timeAtWallMinute(
              piece.day * CalendarDates.minutesPerDay + top,
              zone: _tracks.zone,
            );
      if (anchor == null) {
        return null;
      }
      final landing = CalendarDates.timeAtWallMinute(
        wallAt(to.colStart, to.startTrackOn(Axis.vertical)),
        from: anchor,
        zone: _tracks.zone,
      );
      if (landing == null) {
        return null;
      }
      final shift = landing.difference(anchor);
      return (start: entry.start.add(shift), end: entry.end.add(shift));
    }
    var start = entry.start;
    var end = entry.end;
    final column = from.colStart;
    final top = to.startTrackOn(Axis.vertical);
    if ((top - from.startTrackOn(Axis.vertical)).abs() >
        precisionErrorTolerance) {
      final edge = CalendarDates.timeAtWallMinute(
        wallAt(column, top),
        from: entry.start,
        zone: _tracks.zone,
      );
      if (edge == null) {
        return null;
      }
      start = edge;
    }
    final bottom = to.endTrackOn(Axis.vertical);
    if ((bottom - from.endTrackOn(Axis.vertical)).abs() >
        precisionErrorTolerance) {
      final edge = _endAtEdge(entry, start, wallAt(column, bottom));
      if (edge == null) {
        return null;
      }
      end = edge;
    }
    if (!end.isAfter(start)) {
      return null;
    }
    return (start: start, end: end);
  }

  /// The end a range from [start] takes when the end edge of [entry]'s last
  /// piece moves to the wall minute [wall].
  ///
  /// Where that edge is drawn at the old end's own wall minute
  /// ([CalendarDates.endWallMinuteOf]), it is the end of a range from [start]
  /// at [wall], in the old end's occurrence where the clock reads it twice
  /// ([CalendarDates.rangeEndAtWallMinute]). Where [CalendarDates.wallSpanOf]
  /// draws the edge elsewhere, as for an end at the later 00:00 or one whose
  /// wall minute is not after the start's, the edge does not show the old end's
  /// occurrence: the end moves by the minutes the edge moved, wherever a
  /// range from [start] to that end is drawn to [wall], and is otherwise
  /// the end at [wall] in the earlier occurrence.
  DateTime? _endAtEdge(CalendarEntry<T> entry, DateTime start, int wall) {
    final drawn = CalendarDates.wallSpanOf(entry.start, entry.end).end;
    if (drawn == CalendarDates.endWallMinuteOf(entry.end)) {
      return CalendarDates.rangeEndAtWallMinute(start, wall, from: entry.end);
    }
    final moved = entry.end.add(Duration(minutes: wall - drawn));
    if (CalendarDates.wallSpanOf(start, moved).end == wall) {
      return moved;
    }
    return CalendarDates.rangeEndAtWallMinute(start, wall);
  }

  /// A move the board reports, from a drag or a semantics action.
  void _commitMove(GridKey key, BoardSpan to) {
    _commit(key, to, move: true);
  }

  /// A resize the board reports.
  void _commitResize(GridKey key, BoardSpan to) {
    _commit(key, to, move: false);
  }

  /// Requests the drop of [key] at [to] ([_requestMove]). Requests nothing
  /// for a pending entry, for one whose start or end the hours do not
  /// hold, for a drop [_timesOf] has no times for, and for one that keeps
  /// the entry's times. The board asks [_canDropAt], and so [_policy],
  /// before it reports a drop, a semantics move's at its activation too.
  ///
  /// A drop changes only the entry's times, so the times alone tell
  /// whether it changes the entry: a comparison of the entries would run
  /// the payload's `==`, the host's code, which may throw.
  void _commit(GridKey key, BoardSpan to, {required bool move}) {
    if (_isPending(key.id)) {
      return;
    }
    final from = _board.spanOf(key);
    final shape = _board.itemOf(key);
    final stored = widget.store.storedEntry(key.id);
    if (from == null ||
        shape == null ||
        stored == null ||
        !_tracks.hours.holdsTimes(
          stored.start,
          stored.end,
          isAllDay: stored.isAllDay,
        )) {
      return;
    }
    final times = switch (shape) {
      GridPiece<T>() => _timesOf(shape, stored, from, to, move: move),
      GridBar<T>() => _barTimesOf(stored, from, to, move: move),
    };
    if (times == null ||
        (times.start == stored.start && times.end == stored.end)) {
      return;
    }
    final request = _moveRequestOf(
      stored,
      stored.copyWith(start: times.start, end: times.end),
      move ? CalendarMoveKind.move : CalendarMoveKind.resize,
    );
    if (request != null) {
      _requestMove(request);
    }
  }

  /// The request of [kind] that gives [stored] the times and kind of
  /// [requested], carrying the warnings the booking rules answer for a
  /// timed [requested] ([CalendarEditRules.bookingAnswerOf]), read through
  /// [_booked]; null, so nothing is requested and the block goes back,
  /// where they refuse it, and where their answer throws, which is
  /// reported ([_reportPolicyThrow]). Asks no rule where the policy holds
  /// none, or of an all-day [requested].
  CalendarMoveRequest<T>? _moveRequestOf(
    CalendarEntry<T> stored,
    CalendarEntry<T> requested,
    CalendarMoveKind kind,
  ) {
    var warnings = const <CalendarScheduleWarning>[];
    if (_hasRules && !requested.isAllDay) {
      final CalendarBookingAnswer answer;
      try {
        answer = _rules.bookingAnswerOf(
          _candidateFor(requested.start, requested.end, stored, null),
          _booked,
          _calendarNow,
          withOverlapRule: false,
        );
      } catch (exception, stack) {
        _reportPolicyThrow(exception, stack);
        return null;
      }
      if (answer.refuses) {
        return null;
      }
      warnings = answer.warnings;
    }
    return CalendarMoveRequest<T>(
      entry: stored,
      requested: requested,
      kind: kind,
      warnings: warnings,
    );
  }

  /// Notes the board's new drag, which ends a pinch or a create range
  /// running then, the range reporting nothing: selects a move's entry,
  /// hands the board [_fitlessConfig] for a bar's drag, takes as the drag's
  /// [_Dragging.pointer] the first press of the grid on the dragged key,
  /// and for a crossing resize of an end handle ([_isCrossingDrag]) notes
  /// the column it starts in ([_Dragging.resizedColumn]). The lift of a
  /// move of an entry with more than one piece takes its other pieces off
  /// the board.
  void _handleDragStart(GridKey key, BoardDragKind kind) {
    if (!mounted) {
      return;
    }
    if (kind == BoardDragKind.move) {
      _selectedBlock.value = key.id;
    }
    final drag = _Dragging(key, kind);
    final ranging = _range != null;
    setState(() {
      _detachRange();
      _mode = drag;
    });
    if (ranging) {
      _updateStripMark();
    }
    for (final MapEntry(key: pointer, value: pressed) in _pressKeys.entries) {
      if (pressed == key) {
        drag.pointer = pointer;
        break;
      }
    }
    if (drag.pointer != null && _isCrossingDrag(drag)) {
      if (kind == BoardDragKind.resizeRowEnd) {
        drag.resizedColumn = _board.spanOf(key)?.colStart ?? -1;
      }
    }
    final shape = _board.itemOf(key);
    if (kind != BoardDragKind.move || shape == null) {
      return;
    }
    final id = key.id;
    final pieced = _layout.pieces.any((piece) {
      return piece.shown.id == id && _keyOf(piece) != key;
    });
    if (!pieced) {
      return;
    }
    // Off the board, the entry's other pieces are no occupant the
    // make-room preview or the drop fit reads, and they leave at once.
    final entry = shape.shown.entry;
    drag.lifted = (id: id, start: entry.start, end: entry.end);
    _placeLayout(disable: true);
  }

  void _handleDragTarget(GridKey key, BoardDropTarget? target) {
    final drag = _drag;
    if (!mounted || drag == null || drag.key != key) {
      return;
    }
    setState(() {
      drag.resolved = true;
      drag.target = target?.span;
    });
  }

  /// Delivered after the drop's report, and possibly after the board has
  /// left the tree. Syncs ([_sync]), so the strip takes the rows a block's
  /// drag kept ([_applyStripRows]), the bars stack with no row kept
  /// ([_keptBar]), and a lifted entry's pieces the drop's request did not
  /// put back come back, under the board's style as it stands where the
  /// rows stay, so a drop's glide runs on and they enter as added blocks
  /// do.
  void _handleDragEnd(GridKey key, bool committed) {
    final drag = _drag;
    if (!mounted || drag == null) {
      return;
    }
    setState(() {
      _mode = const _Idle();
      _clearCross();
    });
    _sync();
  }

  /// Whether [drag] reads the cell under its pointer as it moves, to cross
  /// where the board's own drag does not: a block's move, into the strip;
  /// a bar's, into the slots; and on more than one day column a piece's
  /// end-handle resize, into a later day.
  bool _isCrossingDrag(_Dragging? drag) {
    if (drag == null) {
      return false;
    }
    return drag.kind == BoardDragKind.move ||
        (drag.kind == BoardDragKind.resizeRowEnd && _tracks.columnCount > 1);
  }

  /// Forgets the drag's crossing ([_Dragging.clearCrossing]) and the marks
  /// it read. The drag's [_Dragging.spent] stays until the drag ends.
  void _clearCross() {
    _drag?.clearCrossing();
    _updateStripMark();
  }

  /// Reads the crossing's cell under the drag's [_Dragging.at], doing
  /// nothing before the drag pointer's first move. Counted as it begins
  /// ([noteCellRead]), so a read that finds no drag counts too.
  void _readCross() {
    noteCellRead();
    final drag = _drag;
    final at = drag?.at;
    if (drag == null || at == null || !mounted) {
      return;
    }
    _crossTo(drag, _rowAt(at.dy), _columnAt(at.dx));
  }

  /// Moves the crossing of [drag] to the cell at [row] and [col], -1 for
  /// none, writing state only where the cell it reads changes: for a
  /// block's move the strip column under it, and the all-day day a release
  /// there gives ([_stripLandingOf]); for a bar's the day column and slot
  /// row under it, the first slot's over the row above the slots, and the
  /// hour a release there gives ([_barLandingOf]); for an end handle's
  /// resize the step under it on a day later than the piece's, and the end
  /// a release there gives ([_laterDayEndOf]).
  void _crossTo(_Dragging drag, int row, int col) {
    if (drag.kind == BoardDragKind.resizeRowEnd) {
      final later = _isLaterDaySlot(drag, row, col);
      final column = later ? col : -1;
      final slotRow = later ? row : -1;
      if (column == drag.column && slotRow == drag.row) {
        return;
      }
      setState(() {
        drag.column = column;
        drag.row = slotRow;
        drag.laterDayEnd = column == -1
            ? null
            : _laterDayEndOf(drag.key, column, slotRow);
      });
      return;
    }
    if (drag.kind != BoardDragKind.move) {
      return;
    }
    if (!drag.key.isBar) {
      final column = col >= 1 && _isStripRow(row) ? col : -1;
      if (column == drag.column) {
        return;
      }
      setState(() {
        drag.column = column;
        drag.stripLanding = column == -1
            ? null
            : _stripLandingOf(drag.key, column);
      });
      _updateStripMark();
      return;
    }
    final slotRow = col >= 1 ? _barSlotRowOf(row) : -1;
    final column = slotRow == -1 ? -1 : col;
    if (column == drag.column && slotRow == drag.row) {
      return;
    }
    setState(() {
      drag.column = column;
      drag.row = slotRow;
      drag.barLanding = column == -1
          ? null
          : _barLandingOf(drag.key, column, slotRow);
    });
  }

  /// The row of the step a bar over the board row [row] lands on, or -1
  /// for none: a step's own, and over the row above the first slot, the
  /// first step.
  int _barSlotRowOf(int row) {
    if (row >= _tracks.firstSlotRow && row <= _tracks.lastSlotRow) {
      return row;
    }
    if (row != _tracks.firstSlotRow - 1) {
      return -1;
    }
    return _tracks.firstSlotRow;
  }

  /// Whether [row] and [col] name a slot in a day column later than the
  /// one of the piece whose end [drag], a crossing resize, drags
  /// ([_Dragging.resizedColumn]): the columns show their days in order, so
  /// a later column is a later day.
  bool _isLaterDaySlot(_Dragging drag, int row, int col) {
    return drag.resizedColumn >= 1 &&
        col > drag.resizedColumn &&
        row >= _tracks.firstSlotRow &&
        row <= _tracks.lastSlotRow;
  }

  /// The all-day day the block [key]'s entry takes when released over the
  /// strip cell of [column]: from that day's start to the next day's, or
  /// null where [_policy] does not let the entry move or refuses those
  /// times, or its answer throws ([_reportPolicyThrow]).
  ({DateTime start, DateTime end})? _stripLandingOf(GridKey key, int column) {
    noteDropGate();
    final shape = _board.itemOf(key);
    if (shape == null) {
      return null;
    }
    final entry = shape.shown.entry;
    final day = _tracks.dayAt(column);
    final start = CalendarDates.dateOfDayNumber(day, zone: _tracks.zone);
    final end = CalendarDates.dateOfDayNumber(day + 1, zone: _tracks.zone);
    final now = _calendarNow;
    try {
      if (!_policy.mayMove(entry, now) ||
          !_rules.admitsTimes(entry, start, end, now, isAllDay: true)) {
        return null;
      }
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      return null;
    }
    return (start: start, end: end);
  }

  /// The hour the bar [key]'s entry takes when released over the slot
  /// [row] of [column]: from that slot's start on that column's day to an
  /// hour after it. A start the day's clock repeats takes the occurrence of
  /// the earliest start [_policy] gives the day
  /// ([CalendarEarliestStart.occurrence]), as a create's times do
  /// ([CalendarDates.timeAtWallMinute]). Null where the start is a time the
  /// clock skips, where [_policy] does not let the entry move or [_rules]
  /// refuse the range, by the day limit or by the hours and the policy
  /// ([CalendarEditRules.admitsTimes]), or the policy's answer throws
  /// ([_reportPolicyThrow]), or where the policy's
  /// [CalendarEditPolicy.allowsOverlaps] is false and the range shares time
  /// with another timed entry the store shows that the policy does not let
  /// it share ([_meetsOtherEntry]), or where its booking rules refuse it
  /// ([_admitsBooking]). Three asks of the policy at most besides
  /// [CalendarEditPolicy.mayOverlap]'s and the rules', the day's date read
  /// from [_tracks], which holds it.
  ({DateTime start, DateTime end})? _barLandingOf(
    GridKey key,
    int column,
    int row,
  ) {
    noteDropGate();
    final shape = _board.itemOf(key);
    if (shape == null) {
      return null;
    }
    final entry = shape.shown.entry;
    final now = _calendarNow;
    final DateTime? start;
    try {
      if (!_policy.mayMove(entry, now)) {
        return null;
      }
      start = CalendarDates.timeAtWallMinute(
        _tracks.dayAt(column) * CalendarDates.minutesPerDay +
            _tracks.minuteAt(row),
        from: _rules.earliestStartOn(_tracks.dateAt(column), now).occurrence,
        zone: _tracks.zone,
      );
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      return null;
    }
    if (start == null) {
      return null;
    }
    final end = start.add(const Duration(hours: 1));
    if (!_rules.coversAtMost(start, end)) {
      return null;
    }
    try {
      if (!_rules.admitsTimes(entry, start, end, now, isAllDay: false)) {
        return null;
      }
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      return null;
    }
    if (!_allowsOverlaps) {
      try {
        if (_meetsOtherEntry(key.id, entry, start, end)) {
          return null;
        }
      } catch (exception, stack) {
        _reportPolicyThrow(exception, stack);
        return null;
      }
    }
    if (_hasRules) {
      try {
        if (!_admitsBooking(entry, start, end)) {
          return null;
        }
      } catch (exception, stack) {
        _reportPolicyThrow(exception, stack);
        return null;
      }
    }
    return (start: start, end: end);
  }

  /// The end the piece [key]'s entry takes when its end handle is let go
  /// over the slot [row] of [column], a later day than the piece's: that
  /// slot's end on that column's day, the earlier instant of a time the
  /// clock repeats, held at [CalendarEditRules.dayLimit]'s days
  /// ([CalendarEditRules.heldToLimit]); null where that end is a time the
  /// clock skips, where the hold would end the entry earlier than it ends,
  /// as for an entry already past the limit ([_holdsAgainstDrag]), where
  /// [_policy] does not let the entry's end resize, where [_rules] do not
  /// admit the range from the entry's start to it
  /// ([CalendarEditRules.admitsTimes], which tests the hours before it asks
  /// the policy), where the policy's answer throws
  /// ([_reportPolicyThrow]), or where the policy's
  /// [CalendarEditPolicy.allowsOverlaps] is false and it shares time with
  /// another timed entry the store shows that the policy does not let it
  /// share ([_meetsOtherEntry]), or where its booking rules refuse it
  /// ([_admitsBooking]).
  DateTime? _laterDayEndOf(GridKey key, int column, int row) {
    noteDropGate();
    final shape = _board.itemOf(key);
    var end = CalendarDates.endAtWallMinute(
      _tracks.dayAt(column) * CalendarDates.minutesPerDay +
          _tracks.minuteAt(row + 1),
      zone: _tracks.zone,
    );
    if (shape == null || end == null) {
      return null;
    }
    final entry = shape.shown.entry;
    final start = entry.start;
    if (!_rules.coversAtMost(start, end)) {
      final held = _rules.heldToLimit(start, end, atEnd: true, isAllDay: false);
      if (held == null || _holdsAgainstDrag(entry.end, end, held.end)) {
        return null;
      }
      end = held.end;
    }
    final now = _calendarNow;
    try {
      if (!_policy.resizableEdges(entry, now).hasEnd ||
          !_rules.admitsTimes(entry, start, end, now, isAllDay: false)) {
        return null;
      }
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      return null;
    }
    if (!_allowsOverlaps) {
      try {
        if (_meetsOtherEntry(key.id, entry, start, end)) {
          return null;
        }
      } catch (exception, stack) {
        _reportPolicyThrow(exception, stack);
        return null;
      }
    }
    if (_hasRules) {
      try {
        if (!_admitsBooking(entry, start, end)) {
          return null;
        }
      } catch (exception, stack) {
        _reportPolicyThrow(exception, stack);
        return null;
      }
    }
    return end;
  }

  /// The range [drag]'s day-edge resize of a bar is held at
  /// ([_Dragging.heldBar]) where the entry's edge the drag does not move
  /// is still the held range's, [_policy] still lets the dragged edge
  /// resize, and [_rules] still admit the range at [_calendarNow]; null
  /// where it holds none, where the other edge moved or either refuses,
  /// or where the policy's answer throws ([_reportPolicyThrow]). The drop
  /// gate holds the range under the clock of its last ask, and a new
  /// minute or a store change asks it again only after the frame
  /// ([_askDragAgain], the board's structural channel), so a new minute
  /// ([_handleNow]) and a release before that ask this, as a crossing's
  /// release reads its landing under the clock it is let go at. A store
  /// change that moves the other edge would otherwise have the release
  /// write that edge back.
  ({DateTime start, DateTime end})? _heldBarAdmitted(_Dragging drag) {
    final held = drag.heldBar;
    final shape = _board.itemOf(drag.key);
    if (held == null || shape == null) {
      return null;
    }
    final entry = shape.shown.entry;
    final atStart = drag.kind == BoardDragKind.resizeColStart;
    if (atStart
        ? !held.end.isAtSameMomentAs(entry.end)
        : !held.start.isAtSameMomentAs(entry.start)) {
      return null;
    }
    final now = _calendarNow;
    try {
      final edges = _policy.resizableEdges(entry, now);
      final edgeResizes = atStart ? edges.hasStart : edges.hasEnd;
      if (!edgeResizes ||
          !_rules.admitsTimes(
            entry,
            held.start,
            held.end,
            now,
            isAllDay: true,
          )) {
        return null;
      }
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      return null;
    }
    return held;
  }

  /// Whether [held], where [CalendarEditRules.heldToLimit] holds a resized
  /// edge, lies on the other side of [stored], the edge as stored, from
  /// [dragged], where the drag took it: a hold that moves the edge against
  /// the drag, as one of an entry already past the day limit does, which
  /// would shorten an entry its drag lengthens.
  static bool _holdsAgainstDrag(
    DateTime stored,
    DateTime dragged,
    DateTime held,
  ) {
    return held.compareTo(stored).sign * dragged.compareTo(stored).sign < 0;
  }

  /// Reports a throw of [_policy]'s answer in a gate the grid asks inside
  /// its pointer handlers, which then refuses, as the board answers a
  /// throw of its drop gate ([BoardDragConfig.canDropAt]).
  static void _reportPolicyThrow(Object exception, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: exception,
        stack: stack,
        library: "widgets_extended calendar",
        context: ErrorDescription("while asking a calendar's edit policy"),
      ),
    );
  }

  /// Calls [visit] with each timed entry other than [id], or with any
  /// where [id] is null, that the store shows on the days the range from
  /// [start] to [end] covers, shown columns or not, and that shares the
  /// range's time ([NoOverlapsPolicy.rangeSharesTime]), up to the first for
  /// which [visit] returns true, and returns whether one did.
  bool _sharesShownTime(
    String? id,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> other) visit,
  ) {
    final shown = _shownBetween(
      CalendarDates.dateOfDayNumber(CalendarDates.dayNumber(start)),
      CalendarDates.dateOfDayNumber(CalendarDates.lastDayNumberOf(start, end)),
    );
    for (final other in shown) {
      if (other.id != id &&
          NoOverlapsPolicy.rangeSharesTime(start, end, other.entry) &&
          visit(other.entry)) {
        return true;
      }
    }
    return false;
  }

  /// Reads the crossing's cell again once the board has laid out the rows
  /// a strip row change or a notice change gave, which move the slots
  /// under a still pointer, or after a store change, which can change
  /// what a release there gives ([_askDragAgain]): first as a move off
  /// every cell, then at the drag's [_Dragging.at]. At most one is
  /// pending, and it does nothing once the drag has no [_Dragging.pointer].
  void _scheduleCrossRead() {
    final drag = _drag;
    if (drag == null ||
        drag.pointer == null ||
        _crossReadPending ||
        !_isCrossingDrag(drag)) {
      return;
    }
    _crossReadPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _crossReadPending = false;
      final drag = _drag;
      if (!mounted || drag == null || drag.pointer == null) {
        return;
      }
      _crossTo(drag, -1, -1);
      _readCross();
    });
  }

  /// Marks the strip cells of the day columns that a block over the strip
  /// would land on, that a bar's day-edge resize past the limit is held
  /// at, or that a create range across the strip, being dragged and not
  /// refused, or with its create flow open, covers.
  void _updateStripMark() {
    _StripMark? mark;
    final drag = _drag;
    final held = drag?.heldBar;
    final range = _range;
    if (drag != null && drag.stripLanding != null && drag.column >= 1) {
      mark = (first: drag.column, last: drag.column);
    } else if (held != null) {
      mark = _columnsOf(held.start, held.end);
    } else if (range != null && range.strip && !range.refused) {
      mark = (
        first: math.min(range.anchor.col, range.focus.col),
        last: math.max(range.anchor.col, range.focus.col),
      );
    } else {
      final creating = _stripCreating;
      mark = creating == null ? null : _columnsOf(creating.start, creating.end);
    }
    _stripMark.value = mark;
  }

  /// The shown day columns the range from [start] to [end] covers, or null
  /// where it covers none.
  _StripMark? _columnsOf(DateTime start, DateTime end) {
    final first = _tracks.firstColumnFrom(CalendarDates.dayNumber(start));
    final last = _tracks.lastColumnUpTo(
      CalendarDates.lastDayNumberOf(start, end),
    );
    return last < first ? null : (first: first, last: last);
  }

  /// The row of the board under [y], a coordinate in the viewport's paint
  /// space, or -1 for none: outside the viewport, and where [y] plus the
  /// vertical scroll offset lies outside the scrolled rows, as an
  /// overscroll can leave it. The grid's own arithmetic over the tracks
  /// [_rowsConfig] builds, allocating nothing: in the leading frozen band
  /// its rows by their settled offsets, over a frozen after-hours row that
  /// row, and between them the scrolled row of [y] plus the offset.
  int _rowAt(double y) {
    final size = _size;
    if (size == null || y < 0.0 || y >= size.height) {
      return -1;
    }
    final int row;
    if (y < _leadingExtent) {
      var top = y;
      if (widget.showsDayHeader && top < _rowHeaderHeight) {
        row = 0;
      } else if (_stripRows > 0 && top < _headerExtent + _stripTopExtent) {
        row = _stripStart - 1;
      } else {
        top -= _headerExtent + _stripTopExtent;
        final strip = (top / _rowStripRowHeight).floor();
        row = strip < _rowFrozenStripRows
            ? _stripStart + strip
            : _tracks.firstSlotRow - 1;
      }
    } else if (_notices.below &&
        y >= size.height - _noticeHeight - _rowBottomPadding) {
      row = _tracks.lastSlotRow + 1;
    } else if (!_verticalScroll.hasClients) {
      return -1;
    } else {
      // From the first slot's top. A frozen row above it lies in
      // [_leadingExtent]; scrolled strip rows and a scrolled row above
      // the slots lie before it.
      final scrolledStrip =
          (_stripRows - _rowFrozenStripRows) * _rowStripRowHeight;
      final above = _aboveFrozen ? 0.0 : _aboveRowExtent;
      final content =
          y +
          _verticalScroll.position.pixels -
          _leadingExtent -
          scrolledStrip -
          above;
      if (content < -scrolledStrip - above) {
        row = -1;
      } else if (content < -above) {
        row =
            _stripStart +
            _rowFrozenStripRows +
            ((content + scrolledStrip + above) / _rowStripRowHeight).floor();
      } else if (content < 0.0) {
        row = _tracks.firstSlotRow - 1;
      } else {
        final step = (content / _rowHeight).floor();
        if (step < _tracks.rowCount) {
          row = _tracks.firstSlotRow + step;
        } else if (!_notices.below &&
            content - _tracks.rowCount * _rowHeight <
                _rowRoom + _rowBottomPadding) {
          row = _tracks.lastSlotRow + 1;
        } else {
          row = -1;
        }
      }
    }
    assert(_debugAgrees(row, y, vertical: true));
    return row;
  }

  /// The column of the board under [x], a coordinate in the viewport's
  /// paint space, or -1 for none: 0 over the gutter, and between it and the
  /// viewport's edge the day column of [x] plus the horizontal scroll
  /// offset, as [_columnsConfig] lays them out.
  int _columnAt(double x) {
    final size = _size;
    if (size == null || x < 0.0 || x >= size.width) {
      return -1;
    }
    final int col;
    if (x < _gutterWidth) {
      col = 0;
    } else if (!_horizontalScroll.hasClients) {
      return -1;
    } else {
      final day =
          1 +
          ((x - _gutterWidth + _horizontalScroll.position.pixels) / _dayWidth)
              .floor();
      col = day >= 1 && day <= _tracks.columnCount ? day : -1;
    }
    assert(_debugAgrees(col, x, vertical: false));
    return col;
  }

  /// Whether [answer], [_rowAt] or [_columnAt] of [at], agrees with the
  /// board's own [BoardController.cellAt] there, read in the gutter for a
  /// row and in the first row for a column, or a point a hair either side,
  /// where the two may round a track edge apart.
  bool _debugAgrees(int answer, double at, {required bool vertical}) {
    final box = _boardBox();
    if (box == null) {
      return true;
    }
    int probe(double value) {
      final cell = _board.cellAt(
        box.localToGlobal(vertical ? Offset(0.0, value) : Offset(value, 0.0)),
      );
      if (cell == null) {
        return -1;
      }
      return vertical ? cell.row : cell.col;
    }

    const hair = 1e-6;
    return answer == probe(at) ||
        answer == probe(at - hair) ||
        answer == probe(at + hair);
  }

  /// The block a move carries, [proxy], over the theme's
  /// [CalendarThemeData.liftedBlockShadows], which ease in from none over
  /// the theme's motion. The board calls this on every pointer move with a
  /// tree of the same shape, so the lift runs once a drag, from the frame
  /// the block lifts.
  Widget _buildLiftedBlock(BuildContext context, GridKey key, Widget proxy) {
    final theme = _styles.theme;
    final shadows = theme.liftedBlockShadows;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: theme.motionDuration,
      curve: theme.motionCurve,
      child: proxy,
      builder: (context, lift, child) {
        return DecoratedBox(
          key: liftedBlockKey,
          decoration: BoxDecoration(
            boxShadow: <BoxShadow>[
              for (final shadow in shadows)
                shadow.copyWith(
                  color: shadow.color.withValues(alpha: shadow.color.a * lift),
                ),
            ],
          ),
          child: child,
        );
      },
    );
  }

  /// The times a release of [_drag] would give its entry: a crossing's
  /// landing while it names a cell, the range a bar's day-edge resize is
  /// held at, and otherwise the board target's; null with no drag, before
  /// its first target, and with no target.
  ({DateTime start, DateTime end})? _landingTimes() {
    final drag = _drag;
    if (drag == null) {
      return null;
    }
    if (drag.crosses) {
      if (drag.kind == BoardDragKind.resizeRowEnd) {
        final end = drag.laterDayEnd;
        final shape = _board.itemOf(drag.key);
        if (end == null || shape == null) {
          return null;
        }
        return (start: shape.shown.entry.start, end: end);
      }
      return drag.key.isBar ? drag.barLanding : drag.stripLanding;
    }
    final held = drag.heldBar;
    if (held != null) {
      return held;
    }
    final target = drag.target;
    if (!drag.resolved || target == null) {
      return null;
    }
    final from = _board.spanOf(drag.key);
    final shape = _board.itemOf(drag.key);
    if (from == null || shape == null) {
      return null;
    }
    final move = drag.kind == BoardDragKind.move;
    return switch (shape) {
      GridPiece<T>() => _timesOf(
        shape,
        shape.shown.entry,
        from,
        target,
        move: move,
      ),
      GridBar<T>() => _barTimesOf(shape.shown.entry, from, target, move: move),
    };
  }

  /// Whether the times a release of [drag] gives are all-day: where
  /// [crossing], a block's move into the strip gives all-day times and a
  /// bar's move into the slots timed ones; any other drag keeps the kind of
  /// what it drags, a bar's all-day and a piece's timed.
  bool _landsAllDay(_Dragging drag, {required bool crossing}) {
    if (crossing && drag.kind == BoardDragKind.move) {
      return !drag.key.isBar;
    }
    return drag.key.isBar;
  }

  /// What the landing label says for [_drag] in [strings]: the days and
  /// times a release would give, the times in [TimedGrid.hourLabelFormat]
  /// ([CalendarLocalizations.landing]), or [CalendarLocalizations.noLanding]
  /// for a crossing whose landing is refused and for a move with no
  /// target. Null with no drag, before its first target, and for a resize
  /// with no target.
  String? _landingText(
    CalendarLocalizations strings,
    ({DateTime start, DateTime end})? times,
  ) {
    final drag = _drag;
    if (drag == null) {
      return null;
    }
    final crossing = drag.crosses;
    if (crossing || drag.heldBar != null) {
      return times == null
          ? strings.noLanding
          : strings.landing(
              times.start,
              times.end,
              _calendarNow.today,
              widget.hourLabelFormat,
              isAllDay: _landsAllDay(drag, crossing: crossing),
            );
    }
    if (!drag.resolved) {
      return null;
    }
    if (drag.target == null) {
      return drag.kind == BoardDragKind.move ? strings.noLanding : null;
    }
    if (times == null) {
      return null;
    }
    return strings.landing(
      times.start,
      times.end,
      _calendarNow.today,
      widget.hourLabelFormat,
      isAllDay: _landsAllDay(drag, crossing: crossing),
    );
  }

  /// The wall minutes the landing outline paints for [times], what
  /// [_landingTimes] gives: a block's move while it names no strip cell,
  /// and a bar's crossing into the slots; none for any other drag, such as
  /// a bar within the strip, whose days the strip shows.
  ({int start, int end})? _outlineOf(({DateTime start, DateTime end})? times) {
    final drag = _drag;
    if (drag == null || times == null || drag.kind != BoardDragKind.move) {
      return null;
    }
    if (drag.key.isBar != drag.crosses) {
      return null;
    }
    return CalendarDates.wallSpanOf(times.start, times.end);
  }

  /// The wall minutes the background marks for [times], what
  /// [_landingTimes] gives, while an end handle's resize names a later
  /// day's slot: the range from the entry's start to the end a release
  /// there gives, as a create range's slots are marked; null otherwise.
  ({int start, int end})? _laterDayRangeOf(
    ({DateTime start, DateTime end})? times,
  ) {
    final drag = _drag;
    if (drag == null ||
        times == null ||
        drag.kind != BoardDragKind.resizeRowEnd ||
        !drag.crosses) {
      return null;
    }
    return CalendarDates.wallSpanOf(times.start, times.end);
  }

  /// Where the line marking [now] sits: null when no column shows its day
  /// or the hours do not hold its minute.
  _NowMark? _nowMarkOf(DateTime now) {
    final column = _tracks.columnOf(CalendarDates.dayNumber(now));
    final minute = CalendarDates.minuteOfDay(now);
    final hours = _tracks.hours;
    if (column == null || minute < hours.start || minute > hours.end) {
      return null;
    }
    return (column: column, minute: minute);
  }

  /// Follows [TimedGrid.now], rebuilding only when the line marking the
  /// time moves, shows or goes, or today moves, or when it gives the board
  /// new drag configs; takes the new value as [_calendarNow], writing
  /// [_limits] in edit mode, refilling a create range's limits
  /// ([_refillRange]), dropping at once a bar's held range that the policy
  /// no longer admits ([_heldBarAdmitted]), with the strip's marks and the
  /// landing label that show it, and, for a drag the board runs, making the
  /// configs again ([_askDragAgain]), as any of the drop gate's answers may
  /// change with the time and the board asks it again only after the
  /// frame; and hands a new today to the header cells. A notify
  /// that comes with a new zone of the store, ahead of the store's own,
  /// takes the zone ([_takeZone]), which takes the new value, and leaves
  /// the rest to the store notify.
  void _handleNow() {
    if (_takeZone(widget)) {
      setState(() {});
      return;
    }
    final now = widget.now.value;
    final mark = _nowMarkOf(now.time);
    final todayMoved = now.today != _calendarNow.today;
    if (mark != _nowMark || todayMoved) {
      setState(() {
        _nowMark = mark;
      });
    }
    if (now == _calendarNow) {
      return;
    }
    _calendarNow = now;
    if (todayMoved) {
      _header.value = (
        tracks: _tracks,
        selectedDay: widget.selectedDay,
        today: now.today,
      );
      _noteStripToday();
    }
    if (widget.editable) {
      _limits.value = _limitsOf();
    }
    _refillRange();
    final drag = _drag;
    if (drag != null &&
        drag.heldBar != null &&
        _heldBarAdmitted(drag) == null) {
      _holdBar(null);
    }
    if (_askDragAgain(overlapsOnly: false)) {
      setState(() {});
    }
  }

  void _selectDay(DateTime day) {
    widget.onSelectDay(day);
  }

  /// The position [controller] drives, or null before the board's
  /// scrollable attaches it.
  static ScrollPosition? _positionOf(ScrollController controller) {
    return controller.hasClients ? controller.position : null;
  }

  /// The board's own box, or null before the board's first layout. The
  /// board's viewport fills it from its origin, so a point in it is a
  /// point in the viewport's paint space.
  RenderBox? _boardBox() {
    final box = _boardKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// The body cell painting under [global], or null over the header, the
  /// gutter or past the lattice.
  ({int row, int col})? _bodyCellAt(Offset global) {
    final cell = _board.cellAt(global);
    if (cell == null ||
        cell.row < _tracks.firstSlotRow ||
        cell.row > _tracks.lastSlotRow ||
        cell.col < 1) {
      return null;
    }
    return cell;
  }

  /// The all-day strip's cell painting under [global], in a row that holds
  /// bars, or null elsewhere, the collapsed strip's count row included.
  ({int row, int col})? _stripCellAt(Offset global) {
    final cell = _board.cellAt(global);
    if (cell == null ||
        !_isStripRow(cell.row) ||
        (_stripCounted && cell.row >= _stripStart + collapsedStripRows) ||
        cell.col < 1) {
      return null;
    }
    return cell;
  }

  /// What a press at [global] asks to create, and whether the rules admit
  /// it; null where it is no create press: a gesture runs (not [_Idle]),
  /// the grid is scrolling or this press just stopped it, or the press
  /// lies over a block or bar, off the steps and strip cells, or over a
  /// step whose start or end the clock does not read. Over a strip cell,
  /// the range is its day's all-day range ([_stripRangeOver]), admitted
  /// where [_policy] lets an entry start at the day's start. Over a body
  /// cell, the range is its step ([createRangeAt]), in the occurrence of
  /// the earliest start [_policy] gives its day
  /// ([CalendarEarliestStart.occurrence]), admitted where it starts no
  /// earlier than that start and is free ([_slotIsFree]). Asks the policy
  /// once for the pressed column's day.
  ({CalendarCreateRange range, bool admitted})? _pressOf(Offset global) {
    if (_scrollJustStopped || _mode is! _Idle) {
      return null;
    }
    final vertical = _positionOf(_verticalScroll);
    final horizontal = _positionOf(_horizontalScroll);
    if ((vertical?.isScrollingNotifier.value ?? false) ||
        (horizontal?.isScrollingNotifier.value ?? false)) {
      return null;
    }
    final strip = _stripCellAt(global);
    if (strip != null) {
      if (_board.itemAt(global) != null) {
        return null;
      }
      final day = _tracks.dateAt(strip.col);
      return (
        range: _stripRangeOver(strip.col, strip.col),
        admitted: _rules.earliestStartOn(day, _calendarNow).admitsDayStart,
      );
    }
    final cell = _bodyCellAt(global);
    // A press on a block asks the policy nothing.
    if (cell == null || _board.itemAt(global) != null) {
      return null;
    }
    final day = _tracks.dateAt(cell.col);
    final start = _rules.earliestStartOn(day, _calendarNow);
    final slot = createRangeAt(_tracks, cell, occurrence: start.occurrence);
    if (slot == null) {
      return null;
    }
    final earliest = start.earliest;
    return (
      range: slot,
      admitted:
          earliest != null &&
          !slot.start.isBefore(earliest) &&
          _slotIsFree(cell, slot),
    );
  }

  /// Whether a create range may start on [cell]'s step, the range [slot],
  /// by the entries the grid shows: any step where the policy's
  /// [CalendarEditPolicy.allowsOverlaps] is true, and otherwise one that no
  /// entry the policy does not let a create of the step share
  /// ([CalendarEditPolicy.mayOverlap]) shares time with: no board piece in
  /// [cell]'s row and column, as one from 09:10 does with the 09:00 step,
  /// and on a day whose clock reads a stretch twice, no entry the store
  /// shows, whose block may lie on other rows ([_sharesShownTime]). Asks
  /// the policy about each entry sharing the step's times, up to the first
  /// it refuses, with one candidate of those times and no entry, built at
  /// the first ask, so a step no entry shares builds none. Where
  /// [_byResource], the entries tested are those booked on
  /// [TimedGrid.createResources] ([_visitOthers]), and the candidate books
  /// them. Where the policy holds booking rules, they must then admit the
  /// step ([CalendarEditRules.admitsBooking]), with the same candidate,
  /// whether or not the policy allows overlaps. A press and a create
  /// range's anchor placement ([_placeRangeAnchor]) both test it.
  bool _slotIsFree(({int row, int col}) cell, CalendarCreateRange slot) {
    final start = slot.start;
    final end = slot.end;
    final resources = widget.createResources;
    _candidate = null;
    if (!_allowsOverlaps) {
      final policy = _policy;
      bool refuses(CalendarEntry<T> other) {
        return !policy.mayOverlap(
          _candidateFor(start, end, null, resources),
          other,
        );
      }

      final blocked = _byResource
          ? _visitOthers(null, resources, start, end, refuses)
          : _slotMeetsEntry(cell, start, end, refuses) ||
                // A block lies on the rows of its wall minutes
                // ([CalendarDates.wallSpanOf]), which order as its instants
                // do except where the clock reads a stretch twice; only
                // there can it hold the slot from other rows.
                (_tracks.repeatsStretchAt(cell.col) &&
                    _sharesShownTime(null, start, end, refuses));
      if (blocked) {
        return false;
      }
    }
    return !_hasRules ||
        _rules.admitsBooking(
          _candidateFor(start, end, null, resources),
          _booked,
          _calendarNow,
          withOverlapRule: false,
        );
  }

  /// Calls [visit] with the entry of each board piece in [cell]'s row and
  /// column that shares time with the range from [start] to [end], the
  /// cell's slot ([NoOverlapsPolicy.rangeSharesTime]), up to the first for
  /// which [visit] returns true, and returns whether one did.
  bool _slotMeetsEntry(
    ({int row, int col}) cell,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> other) visit,
  ) {
    final keys = _board.itemsIn(cell.row, cell.row + 1, cell.col, cell.col + 1);
    for (final key in keys) {
      final shape = _board.itemOf(key);
      if (shape != null &&
          NoOverlapsPolicy.rangeSharesTime(start, end, shape.shown.entry) &&
          visit(shape.shown.entry)) {
        return true;
      }
    }
    return false;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollEndNotification) {
      _scrollJustStopped = true;
      scheduleMicrotask(() {
        _scrollJustStopped = false;
      });
    } else if (notification is ScrollUpdateNotification &&
        notification.depth == 0) {
      _followScroll();
    }
    return false;
  }

  /// Reads the running gesture again as the board's scroll moves the cells
  /// under its pointer: a create range's focus ([_refocusRange]), and
  /// a crossing drag's cell ([_readCross]). The board reports both axes'
  /// scroll at depth 0; a scrollable inside a block reports deeper, under
  /// the board's viewport, and moves no cell.
  void _followScroll() {
    switch (_mode) {
      case _Ranging range:
        _refocusRange(range);
      case _Dragging drag:
        if (drag.pointer != null && _isCrossingDrag(drag)) {
          _readCross();
        }
      case _Idle():
      case _Pinching():
        break;
    }
  }

  /// Notes the block or bar a press lies over in [_pressKeys], starts a
  /// resize for a press beside the selected block, noting the piece whose
  /// handles took it, keeps any other press off the selection for
  /// [_handlePointerUp], and in edit mode arms the create gestures for a
  /// create press ([_pressOf]): [_createPress] where the rules admit it,
  /// and [_refusedPress] where they refuse it and
  /// [TimedGrid.onCreateRefused] takes the refusal. A listener's pointer
  /// down runs before the arena
  /// closes, so they join it beside the scrollable's pan; each recognizer
  /// ignores the pointer kinds it does not support.
  void _handlePointerDown(PointerDownEvent event) {
    _pinch.handleEvent(event);
    final under = _board.itemAt(event.position);
    if (under != null) {
      _pressKeys[event.pointer] = under;
    }
    final selected = _selectedBlock.value;
    if (selected != null) {
      if (under == null) {
        final beside = _startBeside(event);
        if (beside != null) {
          _pressKeys[event.pointer] = beside;
          return;
        }
      }
      if (under?.id != selected) {
        _pressesOff[event.pointer] = (
          at: event.position,
          id: selected,
          onBlock: under != null,
        );
      }
    }
    if (!widget.editable) {
      return;
    }
    final press = _pressOf(event.position);
    if (press == null) {
      return;
    }
    if (press.admitted) {
      _createPress.addPointer(event);
    } else if (widget.onCreateRefused != null) {
      _refusedPress.addPointer(event);
    }
  }

  /// Feeds the pinch, and for a crossing drag reads the cell under its
  /// pointer's move. The listener sees the move before the board's drag
  /// does: a render object handles a pointer event before the gesture
  /// binding routes it to the recognizers.
  void _handlePointerMove(PointerMoveEvent event) {
    if (!mounted) {
      return;
    }
    _pinch.handleEvent(event);
    final drag = _drag;
    if (drag == null ||
        event.pointer != drag.pointer ||
        !_isCrossingDrag(drag)) {
      return;
    }
    drag.at = event.localPosition;
    _readCross();
  }

  /// Writes a crossing or a held bar at its drag pointer's release
  /// ([_releaseCross]), and clears the selection for a tap off the
  /// selected entry's blocks, which a press lifting another block, and so
  /// selecting it, is not.
  void _handlePointerUp(PointerUpEvent event) {
    if (!mounted) {
      return;
    }
    _pinch.handleEvent(event);
    _pressKeys.remove(event.pointer);
    if (event.pointer == _drag?.pointer) {
      _releaseCross(event.localPosition);
    }
    final press = _pressesOff.remove(event.pointer);
    if (press == null ||
        _pinch.pinched.value ||
        _selectedBlock.value != press.id) {
      return;
    }
    final slop = !press.onBlock && _pressKinds.contains(event.kind)
        ? createPressSlop
        : computeHitSlop(
            event.kind,
            MediaQuery.maybeGestureSettingsOf(context),
          );
    if ((event.position - press.at).distance <= slop) {
      _selectedBlock.value = null;
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (!mounted) {
      return;
    }
    _pinch.handleEvent(event);
    _pressesOff.remove(event.pointer);
    _pressKeys.remove(event.pointer);
    if (event.pointer == _drag?.pointer) {
      setState(_clearCross);
    }
  }

  /// The release of the drag pointer at [local], in the viewport's paint
  /// space, before the board's drag hears it. A crossing drag writes from
  /// the cell under [local], so the pointer, not the proxy's centre,
  /// decides where the entry lands: a block over a strip cell becomes
  /// all-day on its day ([_stripLandingOf]), a bar over a slot or the row
  /// above the slots an hour from that slot ([_barLandingOf]), and an end
  /// handle over a later day's slot ends there ([_laterDayEndOf]), each
  /// through one request ([_requestMove]), or none where the landing is
  /// refused or keeps the entry's times and kind; either way
  /// [_Dragging.spent] then refuses the board's own report. A request
  /// carries the kind the release gives ([_landsAllDay]), so a block let go
  /// on its own day's strip cell requests the entry all-day at the same
  /// times. A bar's day-edge resize held at [CalendarEditRules.dayLimit]
  /// requests the range it is held at, where the policy still admits it at
  /// the release ([_heldBarAdmitted]). The request's hold syncs within the
  /// call ([_requestMove]). A release requests nothing once the board no
  /// longer drags the key: a placement that moves the dragged item, such
  /// as the sync of a store change, cancels the board's drag at once,
  /// while the board reports that end ([_handleDragEnd]) in a microtask,
  /// after a release dispatched in the same call stack as the change.
  void _releaseCross(Offset local) {
    final drag = _drag;
    if (drag == null || !_board.isDragging(drag.key)) {
      return;
    }
    ({DateTime start, DateTime end})? write;
    final crossing = _isCrossingDrag(drag);
    if (crossing) {
      noteCellRead();
      final row = _rowAt(local.dy);
      final col = _columnAt(local.dx);
      if (drag.kind == BoardDragKind.resizeRowEnd) {
        if (!_isLaterDaySlot(drag, row, col)) {
          return;
        }
        final end = _laterDayEndOf(drag.key, col, row);
        final shape = _board.itemOf(drag.key);
        write = end == null || shape == null
            ? null
            : (start: shape.shown.entry.start, end: end);
      } else if (!drag.key.isBar) {
        if (col < 1 || !_isStripRow(row)) {
          return;
        }
        write = _stripLandingOf(drag.key, col);
      } else {
        final slotRow = col >= 1 ? _barSlotRowOf(row) : -1;
        if (slotRow == -1) {
          return;
        }
        write = _barLandingOf(drag.key, col, slotRow);
      }
      drag.spent = true;
    } else {
      write = _heldBarAdmitted(drag);
    }
    if (write == null) {
      return;
    }
    final id = drag.key.id;
    final stored = widget.store.storedEntry(id);
    final allDay = _landsAllDay(drag, crossing: crossing);
    if (stored == null ||
        _isPending(id) ||
        (write.start == stored.start &&
            write.end == stored.end &&
            allDay == stored.isAllDay)) {
      return;
    }
    final request = _moveRequestOf(
      stored,
      stored.copyWith(start: write.start, end: write.end, isAllDay: allDay),
      drag.kind == BoardDragKind.move
          ? CalendarMoveKind.move
          : CalendarMoveKind.resize,
    );
    if (request != null) {
      _requestMove(request);
    }
  }

  /// Starts a resize of a selected block for a press over a body cell,
  /// and over no block, on a strip outside a selected block holding a
  /// handle beside one of its edges, which the board, hit-testing a block
  /// only within its bounds, gives no handle; returns the key of the piece
  /// whose handles took it, or null where none did.
  GridKey? _startBeside(PointerDownEvent event) {
    if (_handles.isEmpty || _bodyCellAt(event.position) == null) {
      return null;
    }
    return _handles.startOutside(event);
  }

  /// Shows the resize cursor over the strips [_startBeside] starts from.
  void _handleHover(PointerHoverEvent event) {
    var cursor = MouseCursor.defer;
    if (!_handles.isEmpty &&
        _selectedBlock.value != null &&
        _board.itemAt(event.position) == null &&
        _bodyCellAt(event.position) != null) {
      cursor = _handles.cursorOutside(event.position);
    }
    _besideCursor.value = cursor;
  }

  /// Reports [range] through [TimedGrid.onCreateRange], marking until the
  /// create flow closes the range from the slot of [anchor] to that of
  /// [focus], or for a range across the strip, [strip], the strip cells of
  /// its days, on whichever days the grid shows meanwhile. The report says
  /// the user chose the length where [focus] is not [anchor], and gives the
  /// rect of [_createRectOf], read before the mark, or where that is null
  /// the empty rect at [point], the pointer's global position at the
  /// release. The report books [TimedGrid.createResources] and carries
  /// [warnings], the booking rules' answer for the range. A throw within
  /// the call ends the mark as a failure of the future does, and is left
  /// uncaught in the zone as that failure is.
  void _create(
    ({int row, int col}) anchor,
    ({int row, int col}) focus,
    CalendarCreateRange range, {
    required Offset point,
    bool strip = false,
    List<CalendarScheduleWarning> warnings = const <CalendarScheduleWarning>[],
  }) {
    final details = CalendarCreateDetails(
      range: range,
      globalRect:
          _createRectOf(anchor, focus, strip: strip) ??
          Rect.fromLTWH(point.dx, point.dy, 0.0, 0.0),
      userChoseLength: focus != anchor,
      resources: widget.createResources,
      warnings: warnings,
    );
    final create = ++_creates;
    setState(() {
      if (strip) {
        _creating = null;
        _creatingRange = null;
        _stripCreating = range;
      } else {
        _creating = _wallSpanOfCells(anchor, focus);
        _creatingRange = range;
        _stripCreating = null;
      }
    });
    _updateStripMark();
    Future<void>.sync(() {
      return widget.onCreateRange(details);
    }).whenComplete(() {
      if (mounted && create == _creates) {
        setState(() {
          _creating = null;
          _creatingRange = null;
          _stripCreating = null;
        });
        _updateStripMark();
      }
    });
  }

  /// The global rect of the cells a create from [anchor] to [focus] marks
  /// in [focus]'s column, as the board paints them
  /// ([BoardController.globalRectOfCell]): for a range across the strip
  /// ([strip]), [focus]'s strip cell; for one over the slots, the slots of
  /// its piece on [focus]'s day ([_wallSpanOfCells]), held to the hours,
  /// from the first one's top to the last one's bottom. Null where the
  /// board gives no rect for them, as with no board laid out.
  Rect? _createRectOf(
    ({int row, int col}) anchor,
    ({int row, int col}) focus, {
    required bool strip,
  }) {
    if (strip) {
      return _board.globalRectOfCell(focus.row, focus.col);
    }
    final hours = _tracks.hours;
    // The span holds [focus]'s own slot, so its day holds a piece, whose
    // ends are slot edges.
    final piece = CalendarDates.pieceOn(
      _wallSpanOfCells(anchor, focus),
      _tracks.dayAt(focus.col),
    )!;
    final first = _board.globalRectOfCell(
      _tracks.rowOf(math.max(piece.start, hours.start)),
      focus.col,
    );
    final last = _board.globalRectOfCell(
      _tracks.rowOf(math.min(piece.end, hours.end)) - 1,
      focus.col,
    );
    if (first == null || last == null) {
      return null;
    }
    return first.expandToInclude(last);
  }

  /// The all-day range a create across the strip from the column [anchor]
  /// to [focus] picks: the earlier column's day start to the start of the
  /// day after the later one's, over every day between, shown or not.
  CalendarCreateRange _stripRangeOver(int anchor, int focus) {
    return CalendarCreateRange(
      start: _tracks.dateAt(math.min(anchor, focus)),
      end: CalendarDates.dateOfDayNumber(
        _tracks.dayAt(math.max(anchor, focus)) + 1,
        zone: _tracks.zone,
      ),
      isAllDay: true,
    );
  }

  /// Starts what a press the rules refused when it went down
  /// ([_refusedPress]) asks for, at the moment a create range would begin,
  /// judging it again at [position] ([_pressOf]): where the rules now
  /// admit it, as after a store write moved an entry off its step, the
  /// create range ([_beginRange]), [held] as that says; and otherwise
  /// nothing, reporting their refusal of the range where they still refuse
  /// it ([_refuseRange]).
  Drag? _startRefusedPress(Offset position, {required bool held}) {
    final press = _pressOf(position);
    if (press == null) {
      return null;
    }
    if (press.admitted) {
      return _beginRange(position, held: held);
    }
    _refuseRange(press.range);
    return null;
  }

  /// Begins a create range at [position], unless another gesture runs; for
  /// a press [held] still until it began, with the platform's long-press
  /// feedback ([Feedback.forLongPress]).
  Drag? _beginRange(Offset position, {required bool held}) {
    if (_mode is! _Idle) {
      return null;
    }
    final strip = _stripCellAt(position);
    final anchor = strip ?? _bodyCellAt(position);
    if (anchor == null) {
      return null;
    }
    final range = _Ranging(
      anchor: anchor,
      point: position,
      strip: strip != null,
    );
    _readRangeLimit(range);
    _readRangeSlot(range);
    setState(() {
      _mode = range;
    });
    _updateStripMark();
    if (held) {
      Feedback.forLongPress(context);
    }
    return _RangeDrag<T>(this, range);
  }

  /// Asks the grid's policy once for the earliest start on each column's
  /// day, from [range]'s anchor's back to the first, at [_calendarNow],
  /// and fills [range]'s [_Ranging.occurrences], [_Ranging.firstFrom] and
  /// [_Ranging.stripFrom] in place.
  void _readRangeLimit(_Ranging range) {
    final tracks = _tracks;
    final now = _calendarNow;
    final occurrences = range.occurrences;
    final firstFrom = range.firstFrom;
    final stripFrom = range.stripFrom;
    final anchor = range.anchor;
    for (var col = anchor.col; col >= 1; col--) {
      final index = col - 1;
      final last = col == anchor.col;
      final start = _rules.earliestStartOn(tracks.dateAt(col), now);
      occurrences[index] = start.occurrence;
      firstFrom[index] = start.closesDay && !last
          ? _closedColumnBoundOf(firstFrom[index + 1], _tracks.zone)
          : start.firstWallMinute;
      stripFrom[index] = start.admitsDayStart || last
          ? col
          : stripFrom[index + 1];
    }
  }

  /// The wall minute at which a create range reaching back into a column
  /// whose day takes no start is held, for the next column's bound [bound]
  /// ([_Ranging.firstFrom]): where [bound] is a day's minute 0, that day's
  /// start's own wall minute ([CalendarDates.wallMinuteOf]), which lies past it
  /// where the clock skips the day's midnight, so the range starts at the day's
  /// first time; and [bound] itself otherwise. The day's start is on
  /// [zone]'s clock, the device's where it is null.
  static int _closedColumnBoundOf(int bound, Location? zone) {
    if (bound % CalendarDates.minutesPerDay != 0) {
      return bound;
    }
    return CalendarDates.wallMinuteOf(
      CalendarDates.dateOfDayNumber(
        bound ~/ CalendarDates.minutesPerDay,
        zone: zone,
      ),
    );
  }

  /// Reads [range]'s anchor's slot into [_Ranging.anchorSlot], in the
  /// occurrence of its column's earliest start ([_Ranging.occurrences]): its
  /// start and end, and where its end, as a range from its start, is the
  /// instant the clock goes back, so the slot ends with the first pass of a
  /// stretch the clock repeats, that stretch's second pass and the
  /// first-pass instant of its start. Null for a range across the strip,
  /// where the grid's policy allows overlaps and holds no booking rules,
  /// while [range] is refused ([_Ranging.refused]), as it reports no
  /// range, and where the clock skips the slot's start or end. Reads no
  /// entry and asks the policy nothing: the press that began the range
  /// admitted the slot ([_slotIsFree]).
  void _readRangeSlot(_Ranging range) {
    range.anchorSlot = null;
    if (range.strip || range.refused || (_allowsOverlaps && !_hasRules)) {
      return;
    }
    final anchor = range.anchor;
    final occurrence = range.occurrences[anchor.col - 1];
    final wall = stepWallMinuteOf(_tracks, anchor);
    final start = CalendarDates.timeAtWallMinute(
      wall,
      from: occurrence,
      zone: _tracks.zone,
    );
    if (start == null) {
      return;
    }
    final endWall = wall + _tracks.snapMinutes;
    final end = CalendarDates.rangeEndAtWallMinute(
      start,
      endWall,
      from: occurrence,
    );
    if (end == null) {
      return;
    }
    final passEnd = CalendarDates.endAtWallMinute(
      endWall,
      from: occurrence,
      zone: _tracks.zone,
    );
    range.anchorSlot = (
      start: start,
      end: end,
      secondPass: passEnd != null && passEnd.isAfter(end)
          ? (
              start: end,
              end: passEnd,
              // The first pass ends at the instant the clock goes back,
              // which reads the stretch's start, a minute the clock reads
              // twice.
              stretchStart: CalendarDates.timeAtWallMinute(
                CalendarDates.wallMinuteOf(end),
                from: occurrence,
                zone: _tracks.zone,
              )!,
            )
          : null,
    );
  }

  /// Moves [range]'s pointer by [delta], and its focus after it
  /// ([_refocusRange]).
  void _dragRange(_Ranging range, Offset delta) {
    range.point += delta;
    _refocusRange(range);
  }

  /// Moves [range]'s focus toward the cell under its pointer, read at the
  /// grid's scroll offsets as they stand, as far as [_reach] takes it, or
  /// for a range across the strip [_reachStrip], where that cell is not the
  /// one it last moved toward ([_Ranging.target]): a pointer move inside
  /// that cell does nothing, so a range held short of it tests nothing
  /// again. A throw of the policy's answer while [_reach] tests the range
  /// is reported ([_reportPolicyThrow]) and the range is detached and
  /// cleared, so it creates nothing. Nothing where [range] is not the
  /// running range.
  void _refocusRange(_Ranging range) {
    if (!mounted || !identical(_range, range)) {
      return;
    }
    final ({int row, int col})? cell;
    if (range.strip) {
      final over = _stripCellAt(range.point);
      cell = over == null ? null : (row: range.anchor.row, col: over.col);
    } else {
      cell = _bodyCellAt(range.point);
    }
    if (cell == null || cell == range.target) {
      return;
    }
    range.target = cell;
    final ({int row, int col}) reached;
    try {
      reached = range.strip ? _reachStrip(range, cell) : _reach(range, cell);
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      setState(_detachRange);
      _updateStripMark();
      return;
    }
    if (reached == range.focus) {
      return;
    }
    setState(() {
      range.focus = reached;
    });
    _updateStripMark();
  }

  /// The focus a range across the strip from [range]'s anchor reaches
  /// toward [focus]'s column: held, toward earlier days, at the first
  /// column from it whose day [range]'s limits let an entry start at its
  /// start ([_Ranging.stripFrom]), and at [CalendarEditRules.dayLimit]'s
  /// days ([CalendarEditRules.heldToLimit]), however far past them [focus]
  /// lies. Constant work per call.
  ({int row, int col}) _reachStrip(_Ranging range, ({int row, int col}) focus) {
    final anchor = range.anchor;
    var col = focus.col;
    if (col < anchor.col) {
      col = range.stripFrom[col - 1];
    }
    final picked = _stripRangeOver(anchor.col, col);
    if (!_rules.coversAtMost(picked.start, picked.end)) {
      final held = _rules.heldToLimit(
        picked.start,
        picked.end,
        atEnd: col >= anchor.col,
        isAllDay: true,
      );
      if (held != null) {
        col = col >= anchor.col
            ? math.max(
                anchor.col,
                _tracks.lastColumnUpTo(
                  CalendarDates.lastDayNumberOf(held.start, held.end),
                ),
              )
            : math.min(
                anchor.col,
                _tracks.firstColumnFrom(CalendarDates.dayNumber(held.start)),
              );
      }
    }
    return (row: anchor.row, col: col);
  }

  /// The focus [range] reaches toward [cell], in wall-minute order of the
  /// cells' slots: held by its limits ([_reachLimits]), and then, where
  /// [range] tests its range ([_Ranging.anchorSlot]), short of the entries
  /// the grid's policy does not let the range a release there would report
  /// share. Each test ([_rangeBoundOf]) is of that range from the focus
  /// held so far ([_reportedRangeOf]); a bound it gives holds the focus at
  /// the last slot toward later slots that ends by it, or the first toward
  /// earlier ones that starts from it ([_lastCellEndingBy],
  /// [_firstCellStartingFrom]), the anchor where none lies past it, and the
  /// held range is tested again. Each held focus lies nearer the anchor, so
  /// it tests at most once per cell between the anchor and [cell]; a test
  /// that gives no bound, or one that does not move the focus, after which
  /// the range is tested once more asking about every entry it shares,
  /// ends it. So every entry sharing the range the focus marks has been
  /// asked about with that range's times. The overlap tests run only where
  /// the grid's policy forbids overlaps.
  ///
  /// Where the policy holds booking rules, then, where the held focus is
  /// not the anchor, the rules are asked once about the range a release
  /// there reports ([CalendarEditRules.admitsBooking]), with the candidate
  /// of that focus's exhaustive overlap pass ([_candidateFor]): where they
  /// admit it the focus is there and [_Ranging.ruleAdmitted] keeps it;
  /// where they refuse it the focus holds at [_Ranging.ruleAdmitted] where
  /// that lies between the anchor and the held focus, and otherwise at the
  /// anchor. Where [retest], as at a placement ([_placeRangeAnchor]), the
  /// kept focus is tested again before the range holds there, by an
  /// overlap pass asking about every entry its range shares up to the
  /// first refused ([_overlapRefusesAt]) and a rule ask sharing its
  /// candidate, and dropped where either refuses. So the marked range is always one a
  /// release reports, one rule ask per change of the cell under the
  /// pointer and two at a placement.
  ({int row, int col}) _reach(
    _Ranging range,
    ({int row, int col}) cell, {
    bool retest = false,
  }) {
    var focus = _reachLimits(range, cell);
    if (range.anchorSlot == null) {
      return focus;
    }
    final anchor = range.anchor;
    final later =
        stepWallMinuteOf(_tracks, focus) >= stepWallMinuteOf(_tracks, anchor);
    if (!_allowsOverlaps) {
      focus = _holdForOverlaps(range, focus, later: later);
    }
    if (!_hasRules) {
      return focus;
    }
    final kept = range.ruleAdmitted;
    if (kept != null &&
        (kept == anchor ||
            (stepWallMinuteOf(_tracks, kept) >
                    stepWallMinuteOf(_tracks, anchor)) !=
                later)) {
      range.ruleAdmitted = null;
    }
    if (focus == anchor) {
      return focus;
    }
    if (_admitsRangeAt(range, focus)) {
      range.ruleAdmitted = focus;
      return focus;
    }
    final admitted = range.ruleAdmitted;
    if (admitted == null || !_liesBetween(admitted, anchor, focus)) {
      return anchor;
    }
    if (retest &&
        (!_allowsOverlaps && _overlapRefusesAt(range, admitted, later) ||
            !_admitsRangeAt(range, admitted))) {
      range.ruleAdmitted = null;
      return anchor;
    }
    return admitted;
  }

  /// The focus [focus] of [range] held short of the entries the grid's
  /// policy does not let the range share, as [_reach] states: each test
  /// ([_rangeBoundOf]) is of the range from the focus held so far, ending
  /// with one more asking about every entry the held range shares.
  ({int row, int col}) _holdForOverlaps(
    _Ranging range,
    ({int row, int col}) focus, {
    required bool later,
  }) {
    final anchor = range.anchor;
    final step = _tracks.snapMinutes;
    var exhaustive = focus == anchor;
    while (true) {
      final tested = _reportedRangeOf(range, focus);
      if (tested == null) {
        return focus;
      }
      final bound = _rangeBoundOf(
        range,
        tested,
        later: later,
        exhaustive: exhaustive,
      );
      if (bound == null) {
        return focus;
      }
      final wall = stepWallMinuteOf(_tracks, focus);
      final ({int row, int col}) held;
      if (later) {
        held = wall + step > bound ? _lastCellEndingBy(bound, anchor) : focus;
      } else {
        held = wall < bound ? _firstCellStartingFrom(bound, anchor) : focus;
      }
      if (held == focus) {
        _rangeBoundOf(range, tested, later: later, exhaustive: true);
        return focus;
      }
      focus = held;
      exhaustive = focus == anchor;
    }
  }

  /// Whether the range a release of [range] at [focus] reports shares an
  /// entry the grid's policy refuses, by one pass of [_rangeBoundOf], which
  /// asks about every entry the range shares where it refuses none; true
  /// where that range has an end the clock skips.
  bool _overlapRefusesAt(
    _Ranging range,
    ({int row, int col}) focus,
    bool later,
  ) {
    final tested = _reportedRangeOf(range, focus);
    if (tested == null) {
      return true;
    }
    return _rangeBoundOf(range, tested, later: later, exhaustive: false) !=
        null;
  }

  /// Whether the booking rules admit the range a release of [range] at
  /// [focus] reports, a create booking [TimedGrid.createResources], read
  /// through [_booked] at [_calendarNow]; false where that range has an end
  /// the clock skips.
  bool _admitsRangeAt(_Ranging range, ({int row, int col}) focus) {
    final tested = _reportedRangeOf(range, focus);
    if (tested == null) {
      return false;
    }
    return _rules.admitsBooking(
      _candidateFor(tested.start, tested.end, null, widget.createResources),
      _booked,
      _calendarNow,
      withOverlapRule: false,
    );
  }

  /// Whether [cell] lies between [anchor] and [focus] by wall minute, [focus]
  /// excluded and [anchor] excluded.
  bool _liesBetween(
    ({int row, int col}) cell,
    ({int row, int col}) anchor,
    ({int row, int col}) focus,
  ) {
    final at = stepWallMinuteOf(_tracks, cell);
    final from = stepWallMinuteOf(_tracks, anchor);
    final to = stepWallMinuteOf(_tracks, focus);
    return from < to ? at > from && at < to : at < from && at > to;
  }

  /// The wall minute that holds [range], whose focus lies on [later] slots
  /// than its anchor's or earlier ones, short of the entries the grid's
  /// policy does not let [tested] share, [tested] being the range a release
  /// at that focus reports ([_reportedRangeOf]).
  ///
  /// It walks the entries sharing [tested]'s time, each once
  /// ([_visitSharing], or where [_byResource] [_visitOthers] of
  /// [TimedGrid.createResources]), and keys each by an instant it or the
  /// anchor's slot
  /// ([_Ranging.anchorSlot]) holds: toward later slots its start; toward
  /// earlier ones its end where it ends before the slot's end, else the
  /// slot's end where it starts before that, and so shares the slot, and
  /// else, as it then shares only the second pass of a stretch the clock
  /// repeats, the first-pass instant of the stretch's start. The nearest key
  /// is the earliest toward later slots and the latest toward earlier ones.
  /// It asks [CalendarEditPolicy.mayOverlap] about an entry whose key is
  /// nearer than that of the nearest one it has refused, with one candidate
  /// of [tested]'s times and no entry, built at the first ask, and passes
  /// by any other: an entry is asked about at most once, and nothing is
  /// allocated per entry. The candidate is [_candidateFor]'s, which the
  /// rule ask of the same range shares. A refused key that holds at the anchor, one before
  /// the slot's end toward later slots or after its start toward earlier
  /// ones, ends the walk, as no entry can hold the range nearer.
  ///
  /// Null where it refused none. Where the nearest refused key holds at the
  /// anchor, the anchor slot's own edge in the walk's direction, its end
  /// toward later slots and its start toward earlier ones, which holds the
  /// focus at the anchor. Otherwise that key's wall minute as a range's end
  /// from the slot's start or as a range's start, in the anchor column's
  /// occurrence ([CalendarDates.lastWallMinuteNotAfter],
  /// [CalendarDates.firstWallMinuteNotBefore]), worked out once per call
  /// ([noteRangeBound]): those minutes do not fall as their instants rise,
  /// so the nearest key gives the nearest bound. Where [exhaustive], it asks
  /// about every entry sharing [tested]'s time, a refusal holding nothing,
  /// and returns null.
  int? _rangeBoundOf(
    _Ranging range,
    CalendarCreateRange tested, {
    required bool later,
    required bool exhaustive,
  }) {
    final slot = range.anchorSlot!;
    final policy = _policy;
    final start = tested.start;
    final end = tested.end;
    final resources = widget.createResources;
    _candidate = null;
    DateTime? nearest;
    var atAnchor = false;
    bool visit(CalendarEntry<T> other) {
      final DateTime key;
      if (later) {
        key = other.start;
      } else if (other.end.isBefore(slot.end)) {
        key = other.end;
      } else if (other.start.isBefore(slot.end)) {
        key = slot.end;
      } else {
        key = slot.secondPass?.stretchStart ?? slot.end;
      }
      final known = nearest;
      if (!exhaustive &&
          known != null &&
          !(later ? key.isBefore(known) : key.isAfter(known))) {
        return false;
      }
      final asked = _candidateFor(start, end, null, resources);
      if (policy.mayOverlap(asked, other) || exhaustive) {
        return false;
      }
      nearest = key;
      atAnchor = later ? key.isBefore(slot.end) : key.isAfter(slot.start);
      return atAnchor;
    }

    if (_byResource) {
      _visitOthers(null, resources, start, end, visit);
    } else {
      _visitSharing(null, null, start, end, visit, once: true);
    }
    final key = nearest;
    if (key == null) {
      return null;
    }
    final anchorWall = stepWallMinuteOf(_tracks, range.anchor);
    if (atAnchor) {
      return later ? anchorWall + _tracks.snapMinutes : anchorWall;
    }
    noteRangeBound();
    final occurrence = range.occurrences[range.anchor.col - 1];
    return later
        ? CalendarDates.lastWallMinuteNotAfter(
            key,
            from: occurrence,
            start: slot.start,
          )
        : CalendarDates.firstWallMinuteNotBefore(key, from: occurrence);
  }

  /// The range a release of [range], a range over the slots, at [focus]
  /// reports: its anchor's slot where [focus] is the anchor, and otherwise
  /// the range between them ([createRangeOver]), each in the occurrence of
  /// the earliest start of the day it starts on ([_Ranging.occurrences]);
  /// null where that range has an end the clock skips.
  CalendarCreateRange? _reportedRangeOf(
    _Ranging range,
    ({int row, int col}) focus,
  ) {
    final anchor = range.anchor;
    if (focus == anchor) {
      return createRangeAt(
        _tracks,
        anchor,
        occurrence: range.occurrences[anchor.col - 1],
      );
    }
    final first =
        stepWallMinuteOf(_tracks, focus) < stepWallMinuteOf(_tracks, anchor)
        ? focus
        : anchor;
    return createRangeOver(
      _tracks,
      anchor,
      focus,
      occurrence: range.occurrences[first.col - 1],
    );
  }

  /// The focus [range] reaches toward [focus] by its limits, in wall-minute
  /// order of the cells' slots: held, for its start, at the earliest start
  /// its limits give the focus's column ([_Ranging.firstFrom]), and at
  /// [CalendarEditRules.dayLimit]'s days ([CalendarEditRules.heldToLimit]),
  /// however far past them [focus] lies. Constant work per call: the limits
  /// were read before.
  ({int row, int col}) _reachLimits(
    _Ranging range,
    ({int row, int col}) focus,
  ) {
    final anchor = range.anchor;
    final anchorWall = stepWallMinuteOf(_tracks, anchor);
    final focusWall = stepWallMinuteOf(_tracks, focus);
    if (focusWall >= anchorWall) {
      // A create's times keep the occurrence of the earliest start of the
      // day it starts on, as [createRangeOver] reads them.
      final occurrence = range.occurrences[anchor.col - 1];
      final start = CalendarDates.timeAtWallMinute(
        anchorWall,
        from: occurrence,
        zone: _tracks.zone,
      );
      final end = start == null
          ? null
          : CalendarDates.rangeEndAtWallMinute(
              start,
              stepWallMinuteOf(_tracks, focus) + _tracks.snapMinutes,
              from: occurrence,
            );
      if (start != null && end != null && !_rules.coversAtMost(start, end)) {
        final held = _rules.heldToLimit(
          start,
          end,
          atEnd: true,
          isAllDay: false,
        );
        if (held != null) {
          focus = _lastCellEndingBy(
            CalendarDates.endWallMinuteOf(held.end),
            anchor,
          );
        }
      }
      return focus;
    }
    final earliest = range.firstFrom[focus.col - 1];
    if (focusWall < earliest) {
      focus = _firstCellStartingFrom(earliest, anchor);
    }
    final occurrence = range.occurrences[focus.col - 1];
    final start = CalendarDates.timeAtWallMinute(
      stepWallMinuteOf(_tracks, focus),
      from: occurrence,
      zone: _tracks.zone,
    );
    final end = start == null
        ? null
        : CalendarDates.rangeEndAtWallMinute(
            start,
            anchorWall + _tracks.snapMinutes,
            from: occurrence,
          );
    if (start != null && end != null && !_rules.coversAtMost(start, end)) {
      final held = _rules.heldToLimit(
        start,
        end,
        atEnd: false,
        isAllDay: false,
      );
      if (held != null) {
        focus = _firstCellStartingFrom(
          CalendarDates.wallMinuteOf(held.start),
          anchor,
        );
      }
    }
    return focus;
  }

  /// The latest body cell, in wall-minute order, whose step ends at the
  /// wall minute [wall] or before it, and [anchor] where that is not after
  /// [anchor].
  ({int row, int col}) _lastCellEndingBy(
    int wall,
    ({int row, int col}) anchor,
  ) {
    final tracks = _tracks;
    final hours = tracks.hours;
    final into = wall % CalendarDates.minutesPerDay;
    final day = (wall - into) ~/ CalendarDates.minutesPerDay;
    var column = tracks.lastColumnUpTo(day);
    ({int row, int col})? cell;
    if (column >= 1) {
      if (tracks.dayAt(column) == day && into < hours.end) {
        final steps = (into - hours.start) ~/ tracks.snapMinutes;
        if (into >= hours.start && steps >= 1) {
          cell = (row: tracks.firstSlotRow + steps - 1, col: column);
        } else {
          column--;
        }
      }
      if (cell == null && column >= 1) {
        cell = (row: tracks.lastSlotRow, col: column);
      }
    }
    if (cell == null ||
        stepWallMinuteOf(tracks, cell) <= stepWallMinuteOf(tracks, anchor)) {
      return anchor;
    }
    return cell;
  }

  /// The earliest body cell, in wall-minute order, whose step starts at the
  /// wall minute [wall] or after it, and [anchor] where that is not before
  /// [anchor].
  ({int row, int col}) _firstCellStartingFrom(
    int wall,
    ({int row, int col}) anchor,
  ) {
    final tracks = _tracks;
    final hours = tracks.hours;
    final into = wall % CalendarDates.minutesPerDay;
    final day = (wall - into) ~/ CalendarDates.minutesPerDay;
    var column = tracks.firstColumnFrom(day);
    ({int row, int col})? cell;
    if (column <= tracks.columnCount) {
      if (tracks.dayAt(column) == day && into > hours.start) {
        final steps =
            (into - hours.start + tracks.snapMinutes - 1) ~/ tracks.snapMinutes;
        if (steps < tracks.rowCount) {
          cell = (row: tracks.firstSlotRow + steps, col: column);
        } else {
          column++;
        }
      }
      if (cell == null && column <= tracks.columnCount) {
        cell = (row: tracks.firstSlotRow, col: column);
      }
    }
    if (cell == null ||
        stepWallMinuteOf(tracks, cell) >= stepWallMinuteOf(tracks, anchor)) {
      return anchor;
    }
    return cell;
  }

  /// Reports the range [range] was let go at: its anchor's slot where its
  /// focus never left it, and otherwise the range to its focus, each in
  /// the occurrence of the earliest start of the day it starts on
  /// ([_Ranging.occurrences]); nothing where that range has an end the
  /// clock skips. A range across the strip reports the days of its columns
  /// ([_stripRangeOver]). Where [range] is refused, or the policy holds
  /// booking rules that refuse a range over the slots when asked again
  /// ([CalendarEditRules.bookingAnswerOf]) once the range is cleared, it
  /// reports the refusal ([_refuseRange]) in place of the create;
  /// otherwise a create carrying the rules' warnings. A throw of their
  /// answer goes through, as a press's does.
  void _endRange(_Ranging range) {
    if (!mounted || !identical(_range, range)) {
      return;
    }
    final anchor = range.anchor;
    final focus = range.focus;
    final created = range.strip
        ? _stripRangeOver(anchor.col, focus.col)
        : _reportedRangeOf(range, focus);
    _clearRange(range);
    if (created == null) {
      return;
    }
    if (range.refused) {
      _refuseRange(created);
      return;
    }
    var warnings = const <CalendarScheduleWarning>[];
    if (_hasRules && !range.strip) {
      final answer = _rules.bookingAnswerOf(
        _candidateFor(created.start, created.end, null, widget.createResources),
        _booked,
        _calendarNow,
        withOverlapRule: false,
      );
      if (answer.refuses) {
        _refuseRange(created);
        return;
      }
      warnings = answer.warnings;
    }
    _create(
      anchor,
      focus,
      created,
      point: range.point,
      strip: range.strip,
      warnings: warnings,
    );
  }

  /// Reports the rules' refusal of [created] through
  /// [TimedGrid.onCreateRefused] ([createRefusalOf]): on the day it starts
  /// on, booking [TimedGrid.createResources], testing the entries the
  /// store shows over its days and reading the grid's booking reader at
  /// [_calendarNow]. Nothing where no function takes it.
  void _refuseRange(CalendarCreateRange created) {
    final report = widget.onCreateRefused;
    if (report == null) {
      return;
    }
    final store = widget.store;
    final day = CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(created.start),
      zone: store.zone,
    );
    final last = CalendarDates.dateOfDayNumber(
      CalendarDates.lastDayNumberOf(created.start, created.end),
      zone: store.zone,
    );
    report(
      createRefusalOf(
        _rules,
        day,
        created,
        _calendarNow,
        resources: widget.createResources,
        booked: _booked,
        others: store.entriesBetween(day, last).map((shown) {
          return shown.entry;
        }),
      ),
    );
  }

  /// Refills the running create range's limits ([_readRangeLimit]) at
  /// [_calendarNow] and by the policy as they stand, at a new minute or a
  /// reload, and places its anchor by them ([_placeRangeAnchor]), which
  /// asks [CalendarEditPolicy.mayOverlap]. A throw of the policy in either
  /// is reported, and the range is detached and cleared, so it creates
  /// nothing and no release reads limits two minutes gave. At a new minute
  /// it runs after the now mark and [_limits] are written.
  void _refillRange() {
    final range = _range;
    if (range == null) {
      return;
    }
    try {
      _readRangeLimit(range);
      _placeRangeAnchor(range);
    } catch (exception, stack) {
      _reportPolicyThrow(exception, stack);
      setState(_detachRange);
      _updateStripMark();
    }
  }

  /// Places [range]'s anchor by its limits and the entries as they stand.
  /// It stays, admitted, where its column's earliest start is on its day
  /// and not after the anchor's slot, or for a range across the strip at
  /// the day's start. Otherwise a range over the slots takes the first
  /// slot of that column from that earliest start that a press there would
  /// start a range on ([_slotIsFree]); and where the column takes no
  /// start, where no slot of it from there is free, and for a range across
  /// the strip, the anchor stays and [_Ranging.refused] holds, so the
  /// grid marks no range and the release creates nothing, until a later
  /// placement admits it. A range over the slots then reads its anchor's
  /// slot again ([_readRangeSlot]), and the focus is held again from the
  /// cell under the pointer, or with none from the cell it last moved
  /// toward ([_Ranging.target]), testing the range a release there would
  /// report ([_reach]), so a release with no move after it reports the
  /// range held. Where the policy holds booking rules, an anchor kept on
  /// its slot is refused ([_Ranging.refused]) where the rules refuse that
  /// slot ([_rulesAdmitAnchor]), a moved anchor drops the range's
  /// [_Ranging.ruleAdmitted], and the focus held at a range the rules
  /// admitted is tested again ([_reach]). The grid builds again where the
  /// anchor, the focus or the refusal changed.
  void _placeRangeAnchor(_Ranging range) {
    final was = (
      anchor: range.anchor,
      focus: range.focus,
      refused: range.refused,
    );
    final col = range.anchor.col;
    final from = range.firstFrom[col - 1];
    final dayStart = _tracks.dayAt(col) * CalendarDates.minutesPerDay;
    if (range.strip) {
      range.refused = from != dayStart;
    } else if (from >= dayStart + CalendarDates.minutesPerDay) {
      // Its day takes no start.
      range.refused = true;
    } else if (from <= stepWallMinuteOf(_tracks, range.anchor)) {
      range.refused = _hasRules && !_rulesAdmitAnchor(range);
    } else {
      final free = _firstFreeSlotFrom(col, from, range.occurrences[col - 1]);
      range.refused = free == null;
      if (free != null) {
        range.anchor = free;
      }
    }
    _readRangeSlot(range);
    var target = range.target;
    if (range.strip) {
      final over = _stripCellAt(range.point);
      if (over != null) {
        target = (row: range.anchor.row, col: over.col);
      }
    } else {
      target = _bodyCellAt(range.point) ?? target;
    }
    range.target = target;
    if (range.anchor != was.anchor) {
      range.ruleAdmitted = null;
    }
    range.focus = range.strip
        ? _reachStrip(range, target)
        : _reach(range, target, retest: true);
    if (range.anchor != was.anchor ||
        range.focus != was.focus ||
        range.refused != was.refused) {
      setState(() {});
      _updateStripMark();
    }
  }

  /// Whether the booking rules admit [range]'s anchor's slot, in its
  /// column's occurrence ([_Ranging.occurrences]), a create booking
  /// [TimedGrid.createResources]; false where the clock skips the slot.
  bool _rulesAdmitAnchor(_Ranging range) {
    final anchor = range.anchor;
    final slot = createRangeAt(
      _tracks,
      anchor,
      occurrence: range.occurrences[anchor.col - 1],
    );
    if (slot == null) {
      return false;
    }
    return _rules.admitsBooking(
      _candidateFor(slot.start, slot.end, null, widget.createResources),
      _booked,
      _calendarNow,
      withOverlapRule: false,
    );
  }

  /// The first step of the day column [col], starting at the wall minute
  /// [from] or after it in [occurrence]'s occurrence, that a press there
  /// would start a create range on ([_slotIsFree]); null where none is.
  /// Tests at most the column's steps.
  ({int row, int col})? _firstFreeSlotFrom(
    int col,
    int from,
    DateTime? occurrence,
  ) {
    final tracks = _tracks;
    final into =
        from -
        tracks.dayAt(col) * CalendarDates.minutesPerDay -
        tracks.hours.start;
    final first =
        tracks.firstSlotRow +
        math.max<int>(0, (into + tracks.snapMinutes - 1) ~/ tracks.snapMinutes);
    for (var row = first; row <= tracks.lastSlotRow; row++) {
      final cell = (row: row, col: col);
      final slot = createRangeAt(tracks, cell, occurrence: occurrence);
      if (slot != null && _slotIsFree(cell, slot)) {
        return cell;
      }
    }
    return null;
  }

  void _clearRange(_Ranging range) {
    if (!mounted || !identical(_range, range)) {
      return;
    }
    setState(() {
      _mode = const _Idle();
    });
    _updateStripMark();
  }

  Widget? _buildCell(
    BuildContext context,
    BoardCellView<GridKey, GridShape<T>> cell,
  ) {
    if (widget.showsDayHeader && cell.row == 0) {
      if (cell.col == 0) {
        return _HiddenCount(count: _hiddenCount);
      }
      return _DayHeaderCell(
        header: _header,
        column: cell.col,
        onSelectDay: _selectDay,
      );
    }
    if (_stripRows > 0 && cell.row == _stripStart - 1) {
      if (cell.col == 0) {
        return const _GutterCell();
      }
      return const _StripTop();
    }
    if (_isStripRow(cell.row)) {
      final row = cell.row - _stripStart;
      // The strip's last row carries the rule along the strip's bottom
      // edge, and the band's last strip row the rule along the band's edge
      // where strip rows scroll under it, each across every day.
      final last =
          row == _stripRows - 1 ||
          (_stripPartial && row == _rowFrozenStripRows - 1);
      if (cell.col == 0) {
        return switch (row) {
          0 => const _StripLabel(),
          1 => _StripCollapse(strip: _strip, onCollapse: _collapseStrip),
          _ => const _GutterCell(),
        };
      }
      return _StripCell(
        strip: _strip,
        mark: _stripMark,
        column: cell.col,
        row: row,
        last: last,
        onExpand: _expandStrip,
      );
    }
    final above = cell.row == _rowAbove;
    if (above || cell.row == _rowBelow) {
      // The gutter runs on beside the rows, with no label.
      if (cell.col == 0) {
        return const _GutterCell();
      }
      return _NoticeCell(
        hidden: _hiddenCount,
        column: cell.col,
        above: above,
        format: widget.hourLabelFormat,
      );
    }
    if (cell.col == 0) {
      // Every gutter row is opaque so nothing scrolled beneath the band
      // shows through. The foreground paints the hour labels over it; a
      // row whose top or bottom line is labelled names it to a screen
      // reader.
      final minutes = _gutterMinutesOf(cell.row);
      if (minutes.isEmpty) {
        return const _GutterCell();
      }
      return _GutterLabel(minutes: minutes, format: widget.hourLabelFormat);
    }
    // Body cells build nothing: the background painter draws the grid.
    return null;
  }

  /// The minutes the foreground labels on the top and bottom lines of the
  /// gutter cell of [row], which a screen reader hears it name.
  List<int> _gutterMinutesOf(int row) {
    return <int>[
      if (_GridForegroundPainter.labelsRow(_tracks, row)) _tracks.minuteAt(row),
      if (row == _tracks.lastSlotRow) _tracks.hours.end,
    ];
  }

  Widget _buildPlacement(
    BuildContext context,
    BoardItemView<GridKey, GridShape<T>> view,
  ) {
    final shape = view.item;
    switch (shape) {
      case GridPiece<T>():
        return _buildPiece(shape, view.span);
      case GridBar<T>():
        return _buildBar(shape);
    }
  }

  /// A tap on the block or the bar of [id]: reports through
  /// [TimedGrid.onEntryTap] the stored entry and whether it is editable,
  /// asking [TimedGrid.editPolicy], or with none [_unrestricted], at
  /// [TimedGrid.now]; reports and asks nothing where there is no
  /// [TimedGrid.onEntryTap] or no stored entry of [id].
  void _openEntry(String id) {
    final onEntryTap = widget.onEntryTap;
    if (onEntryTap == null) {
      return;
    }
    final entry = widget.store.storedEntry(id);
    if (entry == null) {
      return;
    }
    final policy = widget.editPolicy ?? _unrestricted;
    onEntryTap(
      CalendarEntryTapDetails<T>(
        entry: entry,
        editable: widget.editable && policy.mayEdit(entry, widget.now.value),
      ),
    );
  }

  Widget _buildBar(GridBar<T> bar) {
    final entry = bar.shown;
    final days = _tracks.columnCount > 1;
    return _Bar<T>(
      key: allDayBarKey(entry.id),
      entry: entry,
      details: CalendarChipDetails(
        card: false,
        continuesBefore: bar.continuesBefore,
        continuesAfter: bar.continuesAfter,
        hourLabelFormat: widget.hourLabelFormat,
      ),
      builder: _chipBuilder,
      selection: _selectedBlock,
      limits: _limits,
      onSelect: () {
        _selectedBlock.value = entry.id;
      },
      startHandle: days && !bar.continuesBefore,
      endHandle: days && !bar.continuesAfter,
      onOpen: entry.pending
          ? null
          : () {
              _openEntry(entry.id);
            },
    );
  }

  /// Shows every bar row of the collapsed strip, from a tap on a "+N more"
  /// chip or its cell: the kept split, placed again on the moved slot rows
  /// with the bars of every row. Where the band keeps only some of those
  /// rows, the board lands at the top of the lattice, so the rest show
  /// under it, and the minute at the hours' top is kept for the collapse.
  void _expandStrip() {
    if (_stripExpanded) {
      return;
    }
    final minute = _minuteAtHoursTop();
    setState(() {
      _stripExpanded = true;
    });
    _applyStripRows(_stripRowsOf(_layout.barRows));
    if (!_placementCurrent) {
      _placeLayout(disable: true);
    }
    if (_stripPartial) {
      _minuteBeforeExpand = minute;
      _revealStrip = true;
    }
  }

  /// Collapses the expanded strip to three rows and its count row, from a
  /// tap on the "Less" pill: the kept split, placed again with the bars of
  /// those three rows. Where strip rows still scroll as the expand left
  /// them, the minute at the hours' top the expand kept lands there again
  /// ([_minuteBeforeExpand]).
  void _collapseStrip() {
    if (!_stripExpanded) {
      return;
    }
    final minute = _stripPartial ? _minuteBeforeExpand : null;
    setState(() {
      _stripExpanded = false;
    });
    _applyStripRows(_stripRowsOf(_layout.barRows));
    if (!_placementCurrent) {
      _placeLayout(disable: true);
    }
    _landMinute = minute;
  }

  /// The minute of the day at the hours' top of the rows the board laid
  /// out last ([_handedRows]) at the vertical scroll offset, or null where
  /// no slot lies there or the board has not laid out.
  double? _minuteAtHoursTop() {
    final handed = _handedRows;
    final position = _positionOf(_verticalScroll);
    if (handed == null || position == null || !position.hasPixels) {
      return null;
    }
    final steps =
        trackFractionAt(
          handed.config.axis,
          position.pixels + handed.band + handed.top,
        ) -
        handed.firstSlotRow;
    if (steps < 0.0 || steps > handed.hours.slotCountOf(handed.snapMinutes)) {
      return null;
    }
    return handed.hours.start + steps * handed.snapMinutes;
  }

  Widget _buildPiece(GridPiece<T> piece, BoardSpan span) {
    final entry = piece.shown;
    final hours = _tracks.hours;
    final cutAtStart = piece.start < hours.start;
    final cutAtEnd = piece.end > hours.end;
    return _Block<T>(
      key: blockKey(entry.id, CalendarDates.dateOfDayNumber(piece.day)),
      pieceKey: _keyOf(piece),
      entry: entry,
      details: CalendarBlockDetails(
        detailed: _tracks.columnCount == 1,
        tall:
            span.endTrackOn(Axis.vertical) - span.startTrackOn(Axis.vertical) >=
            3.0 * _tracks.rowsPerSlot - precisionErrorTolerance,
        cutAtStart: cutAtStart,
        cutAtEnd: cutAtEnd,
        continuesBefore: !piece.first,
        continuesAfter: piece.continuesAfter,
        hourLabelFormat: widget.hourLabelFormat,
      ),
      builder: _blockBuilder,
      selection: _selectedBlock,
      limits: _limits,
      onSelect: () {
        _selectedBlock.value = entry.id;
      },
      handles: _handles,
      startHandle: piece.first && !cutAtStart,
      endHandle: piece.last && !cutAtEnd,
      onOpen: entry.pending
          ? null
          : () {
              _openEntry(entry.id);
            },
    );
  }

  /// The wall minutes from the start of the earlier of [anchor] and
  /// [focus]'s steps to the end of the later one's.
  ({int start, int end}) _wallSpanOfCells(
    ({int row, int col}) anchor,
    ({int row, int col}) focus,
  ) {
    final from = stepWallMinuteOf(_tracks, anchor);
    final to = stepWallMinuteOf(_tracks, focus);
    return (
      start: math.min(from, to),
      end: math.max(from, to) + _tracks.snapMinutes,
    );
  }

  /// The cover's content: what the failure builder draws for the grid's
  /// days when the load range's read failed, with the store's error for
  /// it and a retry of it ([_retryLoad]), and what the loading builder
  /// draws otherwise.
  Widget _buildCover(BuildContext context) {
    final first = CalendarDates.dateOfDayNumber(
      _tracks.firstDay,
      zone: _tracks.zone,
    );
    final last = CalendarDates.dateOfDayNumber(
      _tracks.lastDay,
      zone: _tracks.zone,
    );
    if (_loadStatus == CalendarLoadStatus.failed) {
      final failure = widget.failureBuilder ?? defaultCalendarFailureBuilder;
      return failure(
        context,
        CalendarFailureState(
          site: CalendarStateSite.cover,
          first: first,
          last: last,
          error: _loadError,
          retry: _retryLoad,
        ),
      );
    }
    final loading = widget.loadingBuilder ?? defaultCalendarLoadingBuilder;
    return loading(
      context,
      CalendarLoadingState(
        site: CalendarStateSite.cover,
        first: first,
        last: last,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    final drag = _drag;
    final styles = _styles;
    var labelStyle = DefaultTextStyle.of(context).style.merge(styles.hourLabel);
    if (MediaQuery.boldTextOf(context)) {
      labelStyle = labelStyle.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    final strings = CalendarLocalizations.of(context);
    _hourLabels.update(
      labelStyle,
      MediaQuery.textScalerOf(context),
      widget.hourLabelFormat,
      strings,
      _tracks,
      widget.onZoom == null ? widget.minSlotHeight : minSlotHeightLow,
    );
    _labelRoom = _hourLabels.height / 2 + _HourLabels.gap;
    if (widget.showsDayHeader) {
      _measureHeader(context, styles, strings);
    }
    _measureStripRow(context, styles);
    final slotRange = range == null || range.strip || range.refused
        ? null
        : range;
    final landing = _landingTimes();
    // `GestureBinding` sends a pointer's moves, lift and cancel along the
    // path its down hit, which still holds this listener once the grid has
    // left the tree; their handlers ignore them once the grid is disposed.
    final listener = Listener(
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: Board<GridKey, GridShape<T>>(
          key: _boardKey,
          controller: _board,
          cellBuilder: _cellBuilder,
          itemBuilder: _placementBuilder,
          background: _TimedGridPainter(
            styles: styles,
            tracks: _tracks,
            today: _calendarNow.today,
            range:
                _laterDayRangeOf(landing) ??
                (slotRange == null
                    ? _creating
                    : _wallSpanOfCells(slotRange.anchor, slotRange.focus)),
            landing: _outlineOf(landing),
            ruledAbove: _aboveFrozen || _stripRows > 0,
          ),
          foreground: _GridForegroundPainter(
            styles: styles,
            tracks: _tracks,
            labels: _hourLabels,
            labelsVersion: _hourLabels.version,
            now: _nowMark,
            reachBelow: _notices.below ? _noticeHeight : 0.0,
            stripRows: _stripRows,
          ),
          drag: widget.editable
              ? ((drag?.key.isBar ?? false) || _allowsOverlaps
                    ? _fitlessConfig
                    : _editConfig)
              : _viewConfig,
          verticalDetails: ScrollableDetails.vertical(
            controller: _verticalScroll,
          ),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: _horizontalScroll,
          ),
          // The grid scrolls on its own, not with the screen's primary
          // scroll controller.
          primary: false,
        ),
      ),
    );
    final board = ValueListenableBuilder<MouseCursor>(
      valueListenable: _besideCursor,
      child: listener,
      builder: (context, cursor, child) {
        return MouseRegion(cursor: cursor, onHover: _handleHover, child: child);
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        _fitAxes(constraints.biggest);
        _holdRows();
        return Stack(
          children: <Widget>[
            Positioned.fill(child: board),
            if (drag != null)
              Positioned(
                top: _leadingExtent + 8.0,
                left: _gutterWidth + 8.0,
                right: 8.0,
                // The range a bar's day-edge resize is held at changes
                // with the strip's marks, which the drop gate writes.
                child: ValueListenableBuilder<_StripMark?>(
                  valueListenable: _stripMark,
                  builder: (context, mark, child) {
                    final text = _landingText(strings, _landingTimes());
                    if (text == null) {
                      return const SizedBox.shrink();
                    }
                    return _LandingLabel(text: text);
                  },
                ),
              ),
            if (!_daysReady)
              Positioned.fill(
                child: _LoadOverlay(
                  child: Builder(
                    builder: (context) {
                      return _buildCover(context);
                    },
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The two recognizers of one kind of create press, each taking the
/// pointers of its kinds and calling [onStart] with the press's down
/// position: [press], a precise pointer's, once held for the long-press
/// timeout or moved past [createPressSlop], [onStart]'s `held` saying
/// which; and [held], a touch's, once held still, `held` true.
final class _CreatePress {
  _CreatePress({
    required Object debugOwner,
    required Drag? Function(Offset position, {required bool held}) onStart,
    required DeviceGestureSettings? gestureSettings,
  }) {
    press =
        CreatePressGestureRecognizer(
            debugOwner: debugOwner,
            supportedDevices: _TimedGridState._pressKinds,
          )
          ..onStart = (position) {
            return onStart(position, held: press.startsHeld);
          }
          ..gestureSettings = gestureSettings;
    held =
        DelayedMultiDragGestureRecognizer(
            debugOwner: debugOwner,
            supportedDevices: const <PointerDeviceKind>{
              PointerDeviceKind.touch,
              PointerDeviceKind.unknown,
            },
          )
          ..onStart = (position) {
            return onStart(position, held: true);
          }
          ..gestureSettings = gestureSettings;
  }

  late final CreatePressGestureRecognizer press;
  late final DelayedMultiDragGestureRecognizer held;

  /// Hands [event]'s pointer to both recognizers, each of which ignores
  /// the kinds it does not support.
  void addPointer(PointerDownEvent event) {
    press.addPointer(event);
    held.addPointer(event);
  }

  set gestureSettings(DeviceGestureSettings? settings) {
    press.gestureSettings = settings;
    held.gestureSettings = settings;
  }

  void dispose() {
    press.dispose();
    held.dispose();
  }
}

/// The drag of a create range, which hands the grid each update's delta,
/// the release and a cancel; the range's data is the grid's mode, a
/// [_Ranging].
class _RangeDrag<T> extends Drag {
  _RangeDrag(this._grid, this._range);

  final _TimedGridState<T> _grid;
  final _Ranging _range;

  @override
  void update(DragUpdateDetails details) {
    _grid._dragRange(_range, details.delta);
  }

  @override
  void end(DragEndDetails details) {
    _grid._endRange(_range);
  }

  @override
  void cancel() {
    _grid._clearRange(_range);
  }
}

class _DayHeaderCell extends StatelessWidget {
  const _DayHeaderCell({
    required this.header,
    required this.column,
    required this.onSelectDay,
  });

  final ValueListenable<_HeaderState> header;

  /// The board column of the cell, which [GridTracks.dateAt] reads.
  final int column;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    final strings = CalendarLocalizations.of(context);
    final boxes = _headerBoxesIn(context, styles, strings);
    return ValueListenableBuilder<_HeaderState>(
      valueListenable: header,
      builder: (context, value, child) {
        // New tracks reach the header in the build that replaces the
        // columns, so the cell of a column they no longer have rebuilds
        // once before the board's next layout drops it.
        if (column > value.tracks.columnCount) {
          return const SizedBox.shrink();
        }
        final day = value.tracks.dateAt(column);
        final isToday = day == value.today;
        final isSelected = day == value.selectedDay;
        final numberStyle = isToday ? styles.headerToday : styles.headerNumber;
        return GestureDetector(
          key: dayHeaderKey(day),
          onTap: () {
            onSelectDay(day);
          },
          child: ColoredBox(
            color: isSelected ? styles.theme.primaryTint : styles.theme.surface,
            // The grid measures the header as tall as both boxes
            // ([_TimedGridState._measureHeader]), from the same text
            // style, scale and words as these; a day too narrow for a box
            // scales it down, each day's alike.
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  fittedLabel(
                    boxes.name,
                    Text(
                      strings.weekdayShortName(day.weekday),
                      maxLines: 1,
                      style: styles.headerWeekday,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      constraints: BoxConstraints(
                        minWidth: boxes.number.width,
                        minHeight: boxes.number.height,
                      ),
                      alignment: Alignment.center,
                      foregroundDecoration: isToday
                          ? styles.headerRingAround(boxes.number)
                          : null,
                      child: Text(
                        "${day.day}",
                        maxLines: 1,
                        style: numberStyle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One piece on the grid: the box the board places it in, inset 1 px,
/// which [_EntryContent] fills with what [builder] draws for [entry] and
/// [details]; the block draws nothing of the entry itself. A long press on
/// it moves its entry where the policy [limits] hold lets it move
/// ([_movesOf]), and otherwise reports [onSelect] where it lets an edge of
/// it resize, and while [selection] names its entry, an outline lies over
/// it, with the top resize handle where [startHandle] holds and the
/// policy lets the start's edge resize, and the bottom one where
/// [endHandle] holds and it lets the end's ([_BlockHandles]). Its tap,
/// long press and move take a press anywhere in the box, whatever the
/// builder paints there.
class _Block<T> extends StatelessWidget {
  const _Block({
    super.key,
    required this.pieceKey,
    required this.entry,
    required this.details,
    required this.builder,
    required this.selection,
    required this.limits,
    required this.onSelect,
    required this.handles,
    required this.startHandle,
    required this.endHandle,
    required this.onOpen,
  });

  /// The board key of the block's piece, which its handles report for a
  /// press outside it.
  final GridKey pieceKey;

  final CalendarShownEntry<T> entry;

  /// What the grid decides about the block's appearance, which [builder]
  /// draws from.
  final CalendarBlockDetails details;

  final CalendarBlockBuilder<T> builder;

  /// The id of the entry whose blocks are selected, or null.
  final ValueListenable<String?> selection;

  /// The policy and its time in edit mode, or null out of it.
  final ValueListenable<_EditLimits<T>?> limits;

  /// A long press on a block of an entry that does not move but resizes
  /// asks to select it.
  final VoidCallback onSelect;

  /// Where the handles register while this block is selected.
  final _HandlesSlot handles;

  /// Whether the block, selected, has a handle on its top edge where the
  /// policy lets the start resize: the piece holds the entry's start, and
  /// the hours do not cut it.
  final bool startHandle;

  /// Whether the block, selected, has a handle on its bottom edge where
  /// the policy lets the end resize: the piece holds the entry's end, and
  /// the hours do not cut it.
  final bool endHandle;

  /// Null while the entry is pending, so a tap opens nothing.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final content = _EntryContent<T, CalendarBlockDetails>(
      entry: entry,
      details: details,
      builder: builder,
    );
    // One shape selected or not, and limited or not, so neither change
    // drops the block's State.
    return _buildEditAnswers<T>(
      selection: selection,
      limits: limits,
      entry: entry,
      child: content,
      builder: (context, answers, child) {
        final (:selected, :moves, :edges) = answers;
        return Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            BoardDelayedDragHandle(
              enabled: moves,
              child: Padding(
                padding: const EdgeInsets.all(1.0),
                child: GestureDetector(
                  // Opaque, so the box takes a press wherever the builder
                  // paints nothing, and the drag handle deferring to it
                  // does too.
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpen,
                  onLongPress: !moves && edges != CalendarResizeEdges.none
                      ? onSelect
                      : null,
                  child: child,
                ),
              ),
            ),
            if (selected)
              Positioned.fill(
                child: _BlockHandles(
                  key: blockHandlesKey(entry.id),
                  id: entry.id,
                  pieceKey: pieceKey,
                  slot: handles,
                  resizesStart: startHandle && edges.hasStart,
                  resizesEnd: endHandle && edges.hasEnd,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What a block or a bar shows of the selection and the policy: whether
/// the selection names its entry, whether the entry moves, and the edges
/// that resize it.
typedef _EditAnswers = ({bool selected, bool moves, CalendarResizeEdges edges});

/// Builds [builder] from [entry]'s [_EditAnswers] under [selection] and
/// [limits], with [child], and builds it again only where they change.
/// The selection is compared first, so a new selection asks the policy
/// again only of the entries it selects or deselects, while a new value of
/// [limits], as at a new minute, asks it of every entry.
Widget _buildEditAnswers<T>({
  required ValueListenable<String?> selection,
  required ValueListenable<_EditLimits<T>?> limits,
  required CalendarShownEntry<T> entry,
  required Widget child,
  required Widget Function(
    BuildContext context,
    _EditAnswers answers,
    Widget? child,
  )
  builder,
}) {
  return AnswerBuilder<bool>(
    listenables: <Listenable>[selection],
    answer: () {
      return selection.value == entry.id;
    },
    child: child,
    builder: (context, selected, child) {
      return AnswerBuilder<_EditAnswers>(
        listenables: <Listenable>[limits],
        answer: () {
          return _editAnswersOf(limits, entry, selected: selected);
        },
        builder: builder,
        child: child,
      );
    },
  );
}

/// [entry]'s [_EditAnswers] under [limits], [selected] or not. The edges
/// are asked only of an entry that is selected or does not move, the only
/// ones whose block or bar shows them; any other shows both.
_EditAnswers _editAnswersOf<T>(
  ValueListenable<_EditLimits<T>?> limits,
  CalendarShownEntry<T> entry, {
  required bool selected,
}) {
  final limited = limits.value;
  final moves = _movesOf(limited, entry.entry);
  final edges = moves && !selected
      ? CalendarResizeEdges.both
      : _edgesOf(limited, entry.entry);
  return (selected: selected, moves: moves, edges: edges);
}

/// Whether [limits] let [entry] move ([CalendarEditPolicy.mayMove]); out
/// of edit mode, where [limits] is null, it asks nothing and answers true.
bool _movesOf<T>(_EditLimits<T>? limits, CalendarEntry<T> entry) {
  return limits == null || limits.policy.mayMove(entry, limits.now);
}

/// The edges [limits] let [entry] resize
/// ([CalendarEditPolicy.resizableEdges]); out of edit mode, where [limits]
/// is null, it asks nothing and answers both.
CalendarResizeEdges _edgesOf<T>(
  _EditLimits<T>? limits,
  CalendarEntry<T> entry,
) {
  return limits == null
      ? CalendarResizeEdges.both
      : limits.policy.resizableEdges(entry, limits.now);
}

/// One bar of the all-day strip: the lane the board places it in, inset by
/// [_barInset], which what [builder] draws for [entry] and [details] fills.
/// It takes presses across the whole lane, its inset included, in the ways
/// a [_Block] takes them: a tap reports [onOpen], which is null
/// while the entry is pending; a long press moves its entry where the
/// policy [limits] hold lets it move ([_movesOf]), and otherwise reports
/// [onSelect] where it lets an edge of it resize; and while [selection]
/// names its entry an outline lies over it, with the left grip where
/// [startHandle] holds and the policy lets the start's edge resize, and
/// the right one where [endHandle] holds and it lets the end's
/// ([_BarHandles]).
class _Bar<T> extends StatelessWidget {
  const _Bar({
    super.key,
    required this.entry,
    required this.details,
    required this.builder,
    required this.selection,
    required this.limits,
    required this.onSelect,
    required this.startHandle,
    required this.endHandle,
    required this.onOpen,
  });

  final CalendarShownEntry<T> entry;

  /// The bar's chip form and its continued ends, which [builder] draws
  /// from.
  final CalendarChipDetails details;

  final CalendarChipBuilder<T> builder;

  /// The id of the entry whose blocks or bar are selected, or null.
  final ValueListenable<String?> selection;

  /// The policy and its time in edit mode, or null out of it.
  final ValueListenable<_EditLimits<T>?> limits;

  /// A long press on the bar of an entry that does not move but resizes
  /// asks to select it.
  final VoidCallback onSelect;

  /// Whether the bar, selected, has a grip on its left edge where the
  /// policy lets the start resize, which drags its first day: on a grid of
  /// more than one day column, where the entry does not continue before
  /// the bar.
  final bool startHandle;

  /// Whether the bar, selected, has a grip on its right edge where the
  /// policy lets the end resize, which drags its last day: on a grid of
  /// more than one day column, where the entry does not continue after the
  /// bar.
  final bool endHandle;

  /// Null while the entry is pending, so a tap opens nothing.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final content = _EntryContent<T, CalendarChipDetails>(
      entry: entry,
      details: details,
      builder: builder,
    );
    // One shape selected or not, and limited or not, so neither change
    // drops the bar's State.
    return _buildEditAnswers<T>(
      selection: selection,
      limits: limits,
      entry: entry,
      child: content,
      builder: (context, answers, child) {
        final (:selected, :moves, :edges) = answers;
        return Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            BoardDelayedDragHandle(
              enabled: moves,
              child: GestureDetector(
                // Opaque and around the inset, so the lane takes a press
                // wherever the builder paints nothing, the inset included,
                // and the drag handle deferring to it does too.
                behavior: HitTestBehavior.opaque,
                onTap: onOpen,
                onLongPress: !moves && edges != CalendarResizeEdges.none
                    ? onSelect
                    : null,
                child: Padding(padding: _barInset, child: child),
              ),
            ),
            if (selected)
              Positioned.fill(
                child: _BarHandles(
                  key: blockHandlesKey(entry.id),
                  id: entry.id,
                  resizesStart: startHandle && edges.hasStart,
                  resizesEnd: endHandle && edges.hasEnd,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A selected bar's outline and day-edge handles, over the bar: each edge
/// that resizes, the left where [resizesStart] and the right where
/// [resizesEnd], has a pill-shaped grip lying across its middle on the
/// outline, and a strip inside the bar, [_BlockHandles.depth] wide and
/// never more than a third of the bar, that starts a resize of that edge
/// at once.
class _BarHandles extends StatelessWidget {
  const _BarHandles({
    super.key,
    required this.id,
    required this.resizesStart,
    required this.resizesEnd,
  });

  /// The bar's entry, which names the grips' keys.
  final String id;

  final bool resizesStart;
  final bool resizesEnd;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final columns = math.min(_BlockHandles.depth, width / 3);
        final across = math.min(_BlockHandles.gripLength, height * 0.6);
        // From the bar's edge to a grip's near side, which centres the grip
        // on the outline's middle.
        const lead =
            _BlockHandles.outlineWidth / 2 - _BlockHandles.gripThickness / 2;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            styles.selectionOutline,
            if (resizesStart)
              Positioned(
                top: 0.0,
                bottom: 0.0,
                left: 0.0,
                width: columns,
                child: const _ResizeHandle(
                  edge: BoardResizeEdges.leading,
                  axis: Axis.horizontal,
                ),
              ),
            if (resizesEnd)
              Positioned(
                top: 0.0,
                bottom: 0.0,
                right: 0.0,
                width: columns,
                child: const _ResizeHandle(
                  edge: BoardResizeEdges.trailing,
                  axis: Axis.horizontal,
                ),
              ),
            if (resizesStart)
              Positioned(
                left: lead,
                top: (height - across) / 2,
                width: _BlockHandles.gripThickness,
                height: across,
                child: _Grip(key: blockGripKey(id, AxisDirection.left)),
              ),
            if (resizesEnd)
              Positioned(
                right: lead,
                top: (height - across) / 2,
                width: _BlockHandles.gripThickness,
                height: across,
                child: _Grip(key: blockGripKey(id, AxisDirection.right)),
              ),
          ],
        );
      },
    );
  }
}

/// A block's or a bar's content: what [builder] last returned for [entry]
/// and [details], called again only once one of the three is not `==` to
/// the last, an inherited widget the builder read through this widget's
/// context notifies, or a hot reload reassembles it. The board rebuilds
/// every block and bar it has built on each pinch move and each write,
/// with the identical entry and an equal details value for one neither
/// changes, so such a rebuild calls no builder.
class _EntryContent<T, D extends Object> extends StatefulWidget {
  const _EntryContent({
    required this.entry,
    required this.details,
    required this.builder,
  });

  final CalendarShownEntry<T> entry;
  final D details;
  final Widget Function(
    BuildContext context,
    CalendarShownEntry<T> entry,
    D details,
  )
  builder;

  @override
  State<_EntryContent<T, D>> createState() {
    return _EntryContentState<T, D>();
  }
}

class _EntryContentState<T, D extends Object>
    extends State<_EntryContent<T, D>> {
  /// What the builder last returned, which the element under this one then
  /// neither updates nor rebuilds; null until the next build calls it.
  Widget? _built;

  @override
  void didUpdateWidget(_EntryContent<T, D> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Identity first: an unchanged block's entry is the board's stored
    // instance, and its builder the grid's one field, so the deep
    // comparison of the payload runs only for an entry that was replaced.
    if (!_same(widget.entry, oldWidget.entry) ||
        !_same(widget.details, oldWidget.details) ||
        !_same(widget.builder, oldWidget.builder)) {
      _built = null;
    }
  }

  static bool _same(Object a, Object b) {
    return identical(a, b) || a == b;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _built = null;
  }

  @override
  Widget build(BuildContext context) {
    return _built ??= widget.builder(context, widget.entry, widget.details);
  }
}

/// A gutter cell: the surface of the theme above it, so nothing scrolled
/// beneath the gutter shows through.
class _GutterCell extends StatelessWidget {
  const _GutterCell();

  @override
  Widget build(BuildContext context) {
    return _GridStyles.of(context).surfaceBox;
  }
}

/// A [_GutterCell] whose lines the foreground labels with [minutes], which
/// a screen reader hears it name in [format].
class _GutterLabel extends StatelessWidget {
  const _GutterLabel({required this.minutes, required this.format});

  final List<int> minutes;
  final CalendarHourLabelFormat format;

  @override
  Widget build(BuildContext context) {
    final strings = CalendarLocalizations.of(context);
    return Semantics(
      container: true,
      label: <String>[
        for (final minute in minutes) strings.formatTime(minute, format),
      ].join(", "),
      child: const _GutterCell(),
    );
  }
}

/// The day header's corner over the gutter, on the surface colour: nothing,
/// or a pill counting the shown entries on no day the grid has a column
/// for, which a screen reader hears with
/// [CalendarLocalizations.hiddenEntries] before the count.
class _HiddenCount extends StatelessWidget {
  const _HiddenCount({required this.count});

  final ValueListenable<GridHiddenCounts> count;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return ColoredBox(
      color: styles.theme.surface,
      child: Center(
        child: ValueListenableBuilder<GridHiddenCounts>(
          valueListenable: count,
          builder: (context, hidden, child) {
            final value = hidden.offDays;
            if (value == 0) {
              return const SizedBox.shrink();
            }
            return Semantics(
              label: CalendarLocalizations.of(context).hiddenEntries(value),
              child: DecoratedBox(
                key: hiddenCountKey,
                decoration: styles.hiddenPill,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 2.0,
                  ),
                  child: Text("+$value", style: styles.hiddenLabel),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A day column's cell in a row counting the shown pieces with no block:
/// those before the hours in the row above the slots, or those after them
/// in the row below when [above] is false. A soft yellow, with a rule on
/// the side facing the slots and one along the day's left edge, and while
/// the day has some, an arrow pointing their way and
/// [CalendarLocalizations.moreCount], or "+N" in a column too narrow for
/// that. Below the slots the notice takes the cell's top [_noticeHeight],
/// over the surface colour in the rest, which [TimedGrid.bottomPadding]
/// adds, so the cell needs no new build for a new padding.
class _NoticeCell extends StatelessWidget {
  const _NoticeCell({
    required this.hidden,
    required this.column,
    required this.above,
    required this.format,
  });

  final ValueListenable<GridHiddenCounts> hidden;

  /// The board column of the cell, which [GridTracks.dateAt] reads.
  final int column;

  final bool above;

  /// The format the cell names the hours in to a screen reader.
  final CalendarHourLabelFormat format;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    final notice = ValueListenableBuilder<GridHiddenCounts>(
      valueListenable: hidden,
      builder: (context, value, child) {
        // New tracks reach the counts in the sync that places items on
        // them, so the cell of a column they no longer have rebuilds once
        // before the board's next layout drops it.
        final tracks = value.tracks;
        if (column > tracks.columnCount) {
          return const SizedBox.shrink();
        }
        final day = tracks.dateAt(column);
        final count = (above ? value.above : value.below)[column - 1];
        final cell = DecoratedBox(
          key: above ? hiddenAboveKey(day) : hiddenBelowKey(day),
          decoration: styles.noticeCell(above: above),
          child: count == 0
              ? const SizedBox.expand()
              : _buildMore(count, styles),
        );
        if (count == 0) {
          return cell;
        }
        final hours = tracks.hours;
        final strings = CalendarLocalizations.of(context);
        return Semantics(
          container: true,
          label: strings.hiddenRow(
            day,
            count,
            strings.formatTime(above ? hours.start : hours.end, format),
            above: above,
          ),
          excludeSemantics: true,
          child: cell,
        );
      },
    );
    if (above) {
      return notice;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(height: _noticeHeight, child: notice),
        Expanded(child: styles.surfaceBox),
      ],
    );
  }

  static const double _arrowSize = 16.0;
  static const double _arrowGap = 2.0;

  /// The arrow and [CalendarLocalizations.moreCount], or "+N" in a cell too
  /// narrow for that at its own size, scaled down in one too narrow for
  /// that.
  Widget _buildMore(int count, _GridStyles styles) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final more = CalendarLocalizations.of(context).moreCount(count);
          final painter = TextPainter(
            text: TextSpan(
              text: more,
              style: DefaultTextStyle.of(context).style.merge(styles.moreLabel),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final fits =
              _arrowSize + _arrowGap + painter.width <= constraints.maxWidth;
          painter.dispose();
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  above ? styles.noticeAbove : styles.noticeBelow,
                  const SizedBox(width: _arrowGap),
                  Text(
                    fits ? more : "+$count",
                    maxLines: 1,
                    style: styles.moreLabel,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A day column's cell in a row of the all-day strip: filled as its column
/// is ([_dayFillOf]), with a rule along the day's left edge and one along
/// its bottom where [last], tinted and edged in the primary colour while
/// [mark] covers its column. The first
/// row's cell carries [allDayCellKey]. In the collapsed strip's count row,
/// while the day hides bars, a [_StripMore] chip counting them, which a
/// screen reader hears as [CalendarLocalizations.allDayMore] and a tap on
/// which, or on the cell, reports [onExpand].
class _StripCell extends StatelessWidget {
  const _StripCell({
    required this.strip,
    required this.mark,
    required this.column,
    required this.row,
    required this.last,
    required this.onExpand,
  });

  final ValueListenable<_StripState> strip;
  final ValueListenable<_StripMark?> mark;

  /// The board column of the cell, which [GridTracks.dateAt] reads.
  final int column;

  /// The cell's strip row, from 0.
  final int row;

  /// Whether the cell's row ends the strip, as its last row does, or ends
  /// the band, as the band's last strip row does where the strip's later
  /// rows scroll under the band.
  final bool last;

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[strip, mark]),
      builder: (context, child) {
        final state = strip.value;
        // New tracks reach the strip in the sync that places items on
        // them, so the cell of a column they no longer have rebuilds once
        // before the board's next layout drops it.
        final tracks = state.tracks;
        if (column > tracks.columnCount) {
          return const SizedBox.shrink();
        }
        final day = tracks.dateAt(column);
        final marked = mark.value;
        final decoration =
            marked != null && column >= marked.first && column <= marked.last
            ? styles.stripMarked
            : styles.stripCell(
                fill: _dayFillOf(tracks, column, state.today),
                last: last,
              );
        final count = state.counted && row == collapsedStripRows
            ? state.below[column - 1]
            : 0;
        if (count == 0) {
          return DecoratedBox(
            key: row == 0 ? allDayCellKey(day) : null,
            decoration: decoration,
            child: const SizedBox.expand(),
          );
        }
        final strings = CalendarLocalizations.of(context);
        return DecoratedBox(
          decoration: decoration,
          child: Semantics(
            container: true,
            button: true,
            label: strings.allDayMore(count),
            onTap: onExpand,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onExpand,
              child: _StripMore(
                key: allDayMoreKey(day),
                text: strings.moreCount(count),
                styles: styles,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A day column's cell in the row above the all-day strip, which is the
/// rule along the strip's top edge ([_stripTopHeight]). The day rules
/// start under it, as the strip's do.
class _StripTop extends StatelessWidget {
  const _StripTop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: _GridStyles.of(context).stripTop,
      child: const SizedBox.expand(),
    );
  }
}

/// The gutter's cell beside the all-day strip's first row: the surface,
/// and on it [CalendarLocalizations.allDay] in the hour labels' style,
/// centred on the row and [_HourLabels.inset] inside the gutter's right
/// edge as they are, on one line scaled down to fit where it is wider than
/// the gutter less [_HourLabels.inset] on each side or taller than the row.
/// A screen reader hears it as a node of its own, as it hears each hour
/// label ([_GutterLabel]), rather than as part of the grid's label.
class _StripLabel extends StatelessWidget {
  const _StripLabel();

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return ColoredBox(
      color: styles.theme.surface,
      child: Semantics(
        container: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _HourLabels.inset),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              CalendarLocalizations.of(context).allDay,
              maxLines: 1,
              style: styles.hourLabel,
            ),
          ),
        ),
      ),
    );
  }
}

/// The gutter's cell beside the all-day strip's second row: the surface,
/// holding while the strip is expanded past four rows a
/// [CalendarLocalizations.showLess] pill ([allDayLessKey]), which a screen
/// reader hears as [CalendarLocalizations.allDayLess] and a tap on which
/// reports [onCollapse].
class _StripCollapse extends StatelessWidget {
  const _StripCollapse({required this.strip, required this.onCollapse});

  final ValueListenable<_StripState> strip;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return ColoredBox(
      color: styles.theme.surface,
      child: ValueListenableBuilder<_StripState>(
        valueListenable: strip,
        builder: (context, state, child) {
          if (!state.collapsible) {
            return const SizedBox.expand();
          }
          final strings = CalendarLocalizations.of(context);
          return Semantics(
            container: true,
            button: true,
            label: strings.allDayLess,
            onTap: onCollapse,
            excludeSemantics: true,
            child: GestureDetector(
              key: allDayLessKey,
              behavior: HitTestBehavior.opaque,
              onTap: onCollapse,
              child: Center(
                child: _StripPill(text: strings.showLess, styles: styles),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A pill of the all-day strip, in the look of the one counting the
/// entries on no shown day.
class _StripPill extends StatelessWidget {
  const _StripPill({required this.text, required this.styles});

  final String text;
  final _GridStyles styles;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: styles.hiddenPill,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 1.0),
        child: Text(text, maxLines: 1, style: styles.hiddenLabel),
      ),
    );
  }
}

/// The chip counting the bars the collapsed all-day strip hides on a day:
/// [text] in the look of Month's "+N more", on the soft yellow of the rows
/// counting entries outside the hours, inset in its cell by [_barInset], as
/// a bar is in its lane, and rounded as the default bar is, its text
/// against the chip's start in the reading direction as their count is,
/// scaled down rather than cut off in a day too narrow for it.
class _StripMore extends StatelessWidget {
  const _StripMore({super.key, required this.text, required this.styles});

  final String text;
  final _GridStyles styles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _barInset,
      child: DecoratedBox(
        decoration: styles.stripMore,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(text, maxLines: 1, style: styles.stripMoreLabel),
          ),
        ),
      ),
    );
  }
}

/// The pill over the grid naming where a drag lands. It takes no press, so
/// the pointer under it keeps driving the drag.
class _LandingLabel extends StatelessWidget {
  const _LandingLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return IgnorePointer(
      child: Center(
        child: DecoratedBox(
          key: landingLabelKey,
          decoration: styles.landing,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12.0,
              vertical: 6.0,
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: styles.landingLabel,
            ),
          ),
        ),
      ),
    );
  }
}

/// Covers the grid while its days are not ready, taking every press,
/// whatever [child] paints: the scrim, with [child], the loading or the
/// failure builder's content, centred on it.
class _LoadOverlay extends StatelessWidget {
  const _LoadOverlay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    // A ColoredBox hit-tests as opaque, so no press reaches the board.
    return ColoredBox(
      color: styles.scrim,
      child: Center(child: child),
    );
  }
}

/// The grid behind the cells, drawn for the visible body tracks alone: the
/// body, and across the slots the weekend and today's columns; the create
/// range being dragged, or whose create flow is open, and the times a move
/// would land on, each filled like today's column and edged in the primary
/// colour so it shows over that column too, one rect per day column it
/// covers, its edges drawn over the lines; and a line at the top of each
/// slot row and under the last one, in the pixel row above that edge, and
/// along the left edge of each day column, inside it, across the slots,
/// but for a slot's top line reaching above the scrolled region's top edge
/// where [ruledAbove]. The room above and below the slots shows the body
/// alone.
/// Every paint it draws with is [styles]', made once per theme.
class _TimedGridPainter extends BoardBackgroundPainter {
  const _TimedGridPainter({
    required this.styles,
    required this.tracks,
    required this.today,
    required this.range,
    required this.landing,
    required this.ruledAbove,
  });

  final _GridStyles styles;
  final GridTracks tracks;
  final DateTime today;

  /// Whether a frozen row above the slots draws the rule along the
  /// scrolled region's top edge, so a slot's line reaching into it would
  /// thicken it.
  final bool ruledAbove;

  /// The wall minutes ([CalendarDates.wallMinuteOf]) of the create range, or of
  /// the range an end handle dragged into a later day gives, or null.
  final ({int start, int end})? range;

  /// The wall minutes a move would land on, or null.
  final ({int start, int end})? landing;

  @override
  void paint(Canvas canvas, BoardGeometryView geometry) {
    final firstRow = geometry.firstVisibleRow;
    final lastRow = geometry.lastVisibleRow;
    final firstCol = geometry.firstVisibleCol;
    final lastCol = geometry.lastVisibleCol;
    if (firstRow > lastRow || firstCol > lastCol) {
      return;
    }
    final region = geometry.scrolledRegion;
    canvas.save();
    canvas.clipRect(region);
    canvas.drawRect(region, styles.surfacePaint);
    final slotFirst = math.max(firstRow, tracks.firstSlotRow);
    final slotLast = math.min(lastRow, tracks.lastSlotRow);
    if (slotFirst > slotLast) {
      canvas.restore();
      return;
    }
    final first = geometry.visibleCellRect(slotFirst, firstCol);
    final last = geometry.visibleCellRect(slotLast, lastCol);
    for (var col = firstCol; col <= lastCol; col++) {
      final Paint fill;
      switch (_dayFillOf(tracks, col, today)) {
        case _DayFill.surface:
          continue;
        case _DayFill.background:
          fill = styles.backgroundPaint;
        case _DayFill.tint:
          fill = styles.tintPaint;
      }
      final rect = geometry.visibleCellRect(slotFirst, col);
      canvas.drawRect(
        Rect.fromLTRB(rect.left, first.top, rect.right, last.bottom),
        fill,
      );
    }
    final range = this.range;
    final landing = this.landing;
    final marked = <Rect>[
      if (range != null) ..._markedRects(geometry, range, slotFirst, slotLast),
      if (landing != null)
        ..._markedRects(geometry, landing, slotFirst, slotLast),
    ];
    for (final rect in marked) {
      canvas.drawRect(rect, styles.tintPaint);
    }
    // The top line of each slot that shows, on the row of its first step,
    // and the bottom line of the last slot where the room below it shows,
    // each in the pixel row above its row's top, as the frozen rows above
    // the slots draw their rules inside them; none whose stroke reaches
    // above the region's top where a frozen row's rule runs along it.
    final linePaint = styles.linePaint;
    final stroke = linePaint.strokeWidth;
    for (var row = slotFirst; row <= math.min(lastRow, slotLast + 1); row++) {
      if (!tracks.startsSlot(row)) {
        continue;
      }
      final top = geometry.visibleCellRect(row, firstCol).top;
      if (ruledAbove && top < region.top + stroke) {
        continue;
      }
      final y = top - stroke / 2;
      canvas.drawLine(Offset(first.left, y), Offset(last.right, y), linePaint);
    }
    // Inside each day column, as the strip's and the notice rows' cells
    // draw their day rules, so the rules run on straight across them.
    for (var col = firstCol; col <= lastCol; col++) {
      final x = geometry.visibleCellRect(slotFirst, col).left + stroke / 2;
      canvas.drawLine(Offset(x, first.top), Offset(x, last.bottom), linePaint);
    }
    // Over the lines, so a line on a range's end leaves its edge whole.
    for (final rect in marked) {
      canvas.drawRect(rect.deflate(1.0), styles.markEdgePaint);
    }
    canvas.restore();
  }

  /// The rect, in each visible day column, of the part of [marked], wall
  /// minutes, on that column's day that shows in the visible rows of the
  /// hours [slotFirst] to [slotLast], each minute as far into its step's
  /// row as it lies into the step.
  List<Rect> _markedRects(
    BoardGeometryView geometry,
    ({int start, int end}) marked,
    int slotFirst,
    int slotLast,
  ) {
    final hours = tracks.hours;
    final from = tracks.minuteAt(slotFirst);
    final to = tracks.minuteAt(slotLast + 1);
    double yOf(int minute, int col) {
      final into = minute - hours.start;
      var row = tracks.firstSlotRow + into ~/ tracks.snapMinutes;
      var fraction = (into % tracks.snapMinutes) / tracks.snapMinutes;
      if (row > slotLast) {
        row = slotLast;
        fraction = 1.0;
      }
      final rect = geometry.visibleCellRect(row, col);
      return rect.top + fraction * rect.height;
    }

    final rects = <Rect>[];
    for (
      var col = math.max(1, geometry.firstVisibleCol);
      col <= geometry.lastVisibleCol;
      col++
    ) {
      final piece = CalendarDates.pieceOn(marked, tracks.dayAt(col));
      if (piece == null) {
        continue;
      }
      final start = math.max(piece.start, from);
      final end = math.min(piece.end, to);
      if (end <= start) {
        continue;
      }
      final cell = geometry.visibleCellRect(slotFirst, col);
      rects.add(
        Rect.fromLTRB(cell.left, yOf(start, col), cell.right, yOf(end, col)),
      );
    }
    return rects;
  }

  @override
  bool shouldRepaint(covariant _TimedGridPainter old) {
    return !identical(old.styles, styles) ||
        old.tracks != tracks ||
        old.today != today ||
        old.range != range ||
        old.landing != landing ||
        old.ruledAbove != ruledAbove;
  }
}

/// What the grid paints over its cells and blocks: the hour labels in the
/// gutter, and the line marking the current time.
///
/// A label names the start of the hours, each whole hour after it, and
/// the end of the hours, centred on its line as drawn and right-aligned in
/// the gutter: the line in the pixel row above the slots' edge, as the
/// slots' lines and the frozen rows above them draw it, and for the end
/// beside a frozen row below the slots, that row's rule in the pixel row
/// under the edge. The grid's room above its first slot and below its
/// last holds the halves of the first and the last label past those
/// lines, or where a frozen row counting items outside the hours takes a
/// room's place, the gutter beside that row, which [_reachAboveOf] and
/// [reachBelow] measure:
/// a label shows whole there while its line shows, and sinks into the row's
/// edge as its line scrolls beneath the row. The labels are clipped to the
/// gutter below the day header, and a label taller than a slot still shows
/// whole, because no gutter cell paints over the foreground. The line
/// runs across [now]'s column at its minute, with a dot at its left end,
/// where that column and the row holding the minute show; the end of the
/// hours lies on the last row's bottom edge. It is clipped to the scrolled
/// region, so the frozen header and gutter cover it as they cover the
/// blocks.
///
/// Over both, the all-day strip casts its shadows from its bottom edge
/// ([_paintStripShadows]). The board lays a move's proxy above its
/// foreground ([BoardDragConfig.dragProxyBuilder]), so a block lifted
/// across that edge paints over them.
class _GridForegroundPainter extends BoardForegroundPainter {
  const _GridForegroundPainter({
    required this.styles,
    required this.tracks,
    required this.labels,
    required this.labelsVersion,
    required this.now,
    required this.reachBelow,
    required this.stripRows,
  });

  /// Holds the paint of the line marking the current time.
  final _GridStyles styles;

  /// Whether a label names the top line of the slot [row]: the first slot,
  /// and every slot starting a whole hour. False for a row that is no
  /// slot.
  static bool labelsRow(GridTracks tracks, int row) {
    if (row < tracks.firstSlotRow || row > tracks.lastSlotRow) {
      return false;
    }
    return row == tracks.firstSlotRow || tracks.minuteAt(row) % 60 == 0;
  }

  final GridTracks tracks;
  final _HourLabels labels;

  /// [_HourLabels.version] when this painter was made, so labels laid out
  /// anew repaint.
  final int labelsVersion;

  /// Where the line marking the current time sits, or null.
  final _NowMark? now;

  /// How far above the scrolled region the labels may paint at
  /// [geometry]: the height of the row above the first slot where the
  /// leading band holds it, beside which the gutter is free, or 0. Read
  /// from the rows the board paints, so a new size that freezes that row
  /// or lets it scroll ([_TimedGridState._stripPartial]), which no build
  /// follows, reaches it.
  double _reachAboveOf(BoardGeometryView geometry) {
    final row = tracks.firstSlotRow - 1;
    if (!geometry.frozenTracksOf(Axis.vertical).contains(row)) {
      return 0.0;
    }
    return geometry.visibleCellRect(row, 0).height;
  }

  /// How far below the scrolled region the labels may paint: the height
  /// of the frozen row there, beside which the gutter is free, or 0. Where
  /// it is not 0, that row draws the end's line inside it.
  final double reachBelow;

  /// The all-day strip's rows, which end in the row above the row above
  /// the first slot.
  final int stripRows;

  @override
  void paint(Canvas canvas, BoardGeometryView geometry) {
    _paintLabels(canvas, geometry);
    final now = this.now;
    if (now != null) {
      _paintNow(canvas, geometry, now);
    }
    _paintStripShadows(canvas, geometry);
  }

  /// The all-day strip's bottom edge as the board paints it: the bottom of
  /// its last row that the leading band holds, which is its last row where
  /// the band holds them all, or null where it has no rows. Read from the
  /// rows the board paints, as [_reachAboveOf] reads them.
  double? _stripEdgeOf(BoardGeometryView geometry) {
    if (stripRows == 0) {
      return null;
    }
    final last = tracks.firstSlotRow - 2;
    final first = last - stripRows + 1;
    var edge = -1;
    for (final row in geometry.frozenTracksOf(Axis.vertical)) {
      if (row >= first && row <= last && row > edge) {
        edge = row;
      }
    }
    if (edge < 0) {
      return null;
    }
    return geometry.visibleCellRect(edge, 0).bottom;
  }

  /// Paints [_GridStyles.stripShadows] under the all-day strip's edge
  /// ([_stripEdgeOf]) across the viewport, each as the shadow of a box whose
  /// bottom is that edge and whose top and sides lie past the viewport's by
  /// more than the shadow reaches, clipped to below the edge.
  void _paintStripShadows(Canvas canvas, BoardGeometryView geometry) {
    final shadows = styles.stripShadows;
    if (shadows.isEmpty) {
      return;
    }
    final edge = _stripEdgeOf(geometry);
    if (edge == null) {
      return;
    }
    final size = geometry.viewportDimension;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0.0, edge, size.width, size.height));
    for (final (:shadow, :paint) in shadows) {
      // A blur fades out within three of its sigmas.
      final reach =
          3.0 * shadow.blurSigma +
          shadow.spreadRadius.abs() +
          shadow.offset.distance;
      canvas.drawRect(
        Rect.fromLTRB(
          -reach,
          edge - size.height - reach,
          size.width + reach,
          edge,
        ).shift(shadow.offset).inflate(shadow.spreadRadius),
        paint,
      );
    }
    canvas.restore();
  }

  void _paintLabels(Canvas canvas, BoardGeometryView geometry) {
    final firstRow = math.max(geometry.firstVisibleRow, tracks.firstSlotRow);
    final lastRow = math.min(geometry.lastVisibleRow, tracks.lastSlotRow);
    if (firstRow > lastRow) {
      return;
    }
    final region = geometry.scrolledRegion;
    final first = geometry.visibleCellRect(firstRow, 0);
    // Every slot has the first visible one's height, so a line past the
    // visible slots sits a whole number of those from it.
    final slot = first.height;
    double lineOf(int row) {
      return first.top + (row - firstRow) * slot;
    }

    // A label is centred on its line as drawn, [offset] from the line's
    // edge, the half pixel [rule] either side of it.
    final rule = styles.linePaint.strokeWidth / 2;
    final half = labels.height / 2;
    final reachAbove = _reachAboveOf(geometry);
    // A label is clipped to the gutter of the scrolled region, and past
    // the region's top edge by half the label's height, plus the signed
    // distance its centre lies above its line's edge, less how far that
    // edge lies above the region's, if it does, clamped from 0 to
    // [reachAbove]; past the bottom edge likewise, the distances taken
    // below and the reach clamped from 0 to [reachBelow]. So it shows
    // whole beside a frozen row while its line shows, and sinks into the
    // row's edge as its line scrolls beneath the row.
    void paintOn(int minute, double line, double offset) {
      final label = labels.of(minute);
      final own = label.height / 2;
      final above = (own - offset - math.max(0.0, region.top - line)).clamp(
        0.0,
        reachAbove,
      );
      final below = (own + offset - math.max(0.0, line - region.bottom)).clamp(
        0.0,
        reachBelow,
      );
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(
          first.left,
          region.top - above,
          first.right,
          region.bottom + below,
        ),
      );
      _paintLabel(canvas, label, first.right, line + offset - own);
      canvas.restore();
    }

    // A line just past the visible slots still shows the half of its
    // label on this side of it, and the half pixel its centre lies off
    // the line's edge.
    final reach = slot > 0.0 ? ((half + rule) / slot).ceil() : 0;
    final from = math.max(tracks.firstSlotRow, firstRow - reach);
    final to = math.min(tracks.lastSlotRow, lastRow + reach);
    for (var row = from; row <= to; row++) {
      if (labelsRow(tracks, row)) {
        paintOn(tracks.minuteAt(row), lineOf(row), -rule);
      }
    }
    final end = lineOf(tracks.lastSlotRow + 1);
    if (end - half - rule < region.bottom && end + half + rule > region.top) {
      paintOn(tracks.hours.end, end, reachBelow > 0.0 ? rule : -rule);
    }
  }

  /// Paints [label] with its top at [top] and its right edge
  /// [_HourLabels.inset] inside [right].
  void _paintLabel(Canvas canvas, TextPainter label, double right, double top) {
    label.paint(canvas, Offset(right - _HourLabels.inset - label.width, top));
  }

  void _paintNow(Canvas canvas, BoardGeometryView geometry, _NowMark now) {
    final col = now.column;
    if (col < geometry.firstVisibleCol || col > geometry.lastVisibleCol) {
      return;
    }
    final intoHours = now.minute - tracks.hours.start;
    var row = tracks.firstSlotRow + intoHours ~/ tracks.snapMinutes;
    var fraction = (intoHours % tracks.snapMinutes) / tracks.snapMinutes;
    if (row > tracks.lastSlotRow) {
      row = tracks.lastSlotRow;
      fraction = 1.0;
    }
    if (row < geometry.firstVisibleRow || row > geometry.lastVisibleRow) {
      return;
    }
    final rect = geometry.visibleCellRect(row, col);
    final y = rect.top + fraction * rect.height;
    canvas.save();
    canvas.clipRect(geometry.scrolledRegion);
    final nowPaint = styles.nowPaint;
    canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), nowPaint);
    canvas.drawCircle(Offset(rect.left, y), 4.0, nowPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GridForegroundPainter old) {
    return !identical(old.styles, styles) ||
        old.tracks != tracks ||
        old.now != now ||
        !identical(old.labels, labels) ||
        old.labelsVersion != labelsVersion ||
        old.reachBelow != reachBelow ||
        old.stripRows != stripRows;
  }
}

/// The hour labels a [_GridForegroundPainter] paints and the width of the
/// hour gutter they fit, laid out once for one style, text scale,
/// [CalendarHourLabelFormat], [CalendarLocalizations], hours, slot length and
/// least slot height.
///
/// The labels take the first of these that fits them: one line each in a
/// gutter [minGutter] wide, [inset] inside its right edge; up to two lines
/// each in that room, broken only after a space, where the closest
/// labelled lines lie the tallest label apart at the least slot height;
/// one line each in a gutter as wide as the widest label and [inset] on
/// each side, up to [maxGutter]; and one line each in a gutter [maxGutter]
/// wide, at a smaller text scale at which the widest fits it.
class _HourLabels {
  /// The space between a label's half and the end of the grid's room for
  /// it.
  static const double gap = 2.0;

  /// The hour gutter's least width.
  static const double minGutter = 56.0;

  /// The hour gutter's greatest width.
  static const double maxGutter = 96.0;

  /// A space, after which a label's line may end.
  static final RegExp _space = RegExp(r"\s");

  /// The space between a label and the gutter's right edge, and in a
  /// gutter wider than [minGutter], between the widest label and its left
  /// edge.
  static const double inset = 6.0;

  TextStyle _style = const TextStyle();
  TextScaler _scaler = TextScaler.noScaling;
  CalendarHourLabelFormat _format = CalendarHourLabelFormat.twentyFourHour;
  CalendarLocalizations _strings = const DefaultCalendarLocalizations();
  CalendarDayHours? _hours;
  int _slotMinutes = CalendarDates.defaultSlotMinutes;
  double _leastSlot = 0.0;

  /// The minutes of the labelled lines, from the top: the first slot's,
  /// each whole hour's after it, and the end of the hours.
  List<int> _minutes = const <int>[];

  /// The text scaler [of] lays the labels out at.
  TextScaler _layoutScaler = TextScaler.noScaling;

  /// The width [of] lays the labels out on up to two lines in, or null
  /// for one line each.
  double? _wrapWidth;

  final Map<int, TextPainter> _labels = <int, TextPainter>{};

  /// The width of the hour gutter the labels fit.
  double gutter = minGutter;

  /// The height of the tallest label.
  double height = 0.0;

  /// Moves on each time [update] lays the labels out anew.
  int version = 0;

  /// Fits the labels anew when [style], [scaler], [format], [strings],
  /// [tracks]' hours or slot length, or [leastSlot], the least height a
  /// slot lays out at, differs from the last.
  void update(
    TextStyle style,
    TextScaler scaler,
    CalendarHourLabelFormat format,
    CalendarLocalizations strings,
    GridTracks tracks,
    double leastSlot,
  ) {
    if (style == _style &&
        scaler == _scaler &&
        format == _format &&
        strings == _strings &&
        tracks.hours == _hours &&
        tracks.slotMinutes == _slotMinutes &&
        leastSlot == _leastSlot) {
      return;
    }
    _style = style;
    _scaler = scaler;
    _format = format;
    _strings = strings;
    _hours = tracks.hours;
    _slotMinutes = tracks.slotMinutes;
    _leastSlot = leastSlot;
    _minutes = <int>[
      for (var row = tracks.firstSlotRow; row <= tracks.lastSlotRow; row++)
        if (_GridForegroundPainter.labelsRow(tracks, row)) tracks.minuteAt(row),
      tracks.hours.end,
    ];
    _fit();
    version++;
  }

  /// The label naming [minute], laid out.
  TextPainter of(int minute) {
    return _labels.putIfAbsent(minute, () {
      final wrapWidth = _wrapWidth;
      return TextPainter(
        text: TextSpan(
          text: _strings.formatTime(minute, _format),
          style: _style,
        ),
        textAlign: TextAlign.right,
        textDirection: TextDirection.ltr,
        textScaler: _layoutScaler,
        maxLines: wrapWidth == null ? 1 : 2,
        textWidthBasis: TextWidthBasis.longestLine,
      )..layout(maxWidth: wrapWidth ?? double.infinity);
    });
  }

  /// Lays the labels out the first way that fits them ([_HourLabels]),
  /// and sets [gutter] and [height] from them.
  void _fit() {
    _layOut(_scaler, null);
    gutter = minGutter;
    final widest = _widest();
    const room = minGutter - inset;
    if (widest > room) {
      _layOut(_scaler, room);
      if (!_wraps()) {
        _layOut(_scaler, null);
        if (widest + 2 * inset <= maxGutter) {
          gutter = widest + 2 * inset;
        } else {
          gutter = maxGutter;
          _shrink(maxGutter - 2 * inset, widest);
        }
      }
    }
    height = 0.0;
    for (final minute in _minutes) {
      height = math.max(height, of(minute).height);
    }
  }

  /// Drops the labels laid out, so [of] lays them out at [scaler], on up
  /// to two lines [wrapWidth] wide, or where it is null on one line each.
  void _layOut(TextScaler scaler, double? wrapWidth) {
    _clear();
    _layoutScaler = scaler;
    _wrapWidth = wrapWidth;
  }

  /// The width of the widest label.
  double _widest() {
    var widest = 0.0;
    for (final minute in _minutes) {
      widest = math.max(widest, of(minute).width);
    }
    return widest;
  }

  /// Whether the labels, laid out on up to two lines, fit them, each
  /// broken only after a space, and the closest labelled lines lie the
  /// tallest apart at the least slot height.
  bool _wraps() {
    var tallest = 0.0;
    for (final minute in _minutes) {
      final label = of(minute);
      if (label.didExceedMaxLines || !_breaksAfterSpace(label)) {
        return false;
      }
      tallest = math.max(tallest, label.height);
    }
    var closest = double.infinity;
    for (var i = 1; i < _minutes.length; i++) {
      closest = math.min(closest, (_minutes[i] - _minutes[i - 1]).toDouble());
    }
    return tallest <= closest * _leastSlot / _slotMinutes;
  }

  /// Whether [label]'s first line holds all its text or ends after a
  /// space. The line breaker ends it inside a word where the word is wider
  /// than the line, or where a no-break space joins it to the next.
  static bool _breaksAfterSpace(TextPainter label) {
    final text = label.plainText;
    final end = label.getLineBoundary(const TextPosition(offset: 0)).end;
    return end >= text.length || (end > 0 && _space.hasMatch(text[end - 1]));
  }

  /// Lays the labels out on one line each at a smaller text scale at which
  /// [widest], their width at the one they are laid out at, fits [room].
  void _shrink(double room, double widest) {
    final fontSize = _style.fontSize ?? kDefaultFontSize;
    var scaler = _scaler;
    // A label's width does not quite follow its font size, so a smaller
    // scaler aims half a pixel inside the room and is measured again,
    // until the widest fits.
    for (var tries = 0; tries < 4 && widest > room; tries++) {
      final size = scaler.scale(fontSize) * (room - 0.5) / widest;
      scaler = TextScaler.linear(math.max(0.0, size) / fontSize);
      _layOut(scaler, null);
      widest = _widest();
    }
  }

  void dispose() {
    _clear();
  }

  void _clear() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels.clear();
  }
}

/// Where the selected entry's [_BlockHandles] register while they are
/// built, up to two: its first block's and its last block's, so a press
/// outside a block reaches them from [TimedGrid]'s listener.
class _HandlesSlot {
  final List<_BlockHandlesState> _states = <_BlockHandlesState>[];

  bool get isEmpty {
    return _states.isEmpty;
  }

  void add(_BlockHandlesState state) {
    _states.add(state);
  }

  void remove(_BlockHandlesState state) {
    _states.remove(state);
  }

  /// Starts a resize for [event] on the first registered handles whose
  /// strip outside its block holds it, and returns the key of that block's
  /// piece, or null where none did.
  GridKey? startOutside(PointerDownEvent event) {
    for (final state in _states) {
      if (state.startOutside(event)) {
        return state.widget.pieceKey;
      }
    }
    return null;
  }

  /// The resize cursor of the strip outside a registered block that holds
  /// [global], or [MouseCursor.defer] off them.
  MouseCursor cursorOutside(Offset global) {
    for (final state in _states) {
      final cursor = state.cursorOutside(global);
      if (cursor != MouseCursor.defer) {
        return cursor;
      }
    }
    return MouseCursor.defer;
  }
}

/// The cursor of a resize on [axis].
MouseCursor _resizeCursorOf(Axis axis) {
  return axis == Axis.vertical
      ? SystemMouseCursors.resizeUpDown
      : SystemMouseCursors.resizeLeftRight;
}

/// A selected block's outline and resize handles, over the block. Each
/// edge that resizes, the top where [resizesStart] and the bottom where
/// [resizesEnd], has a pill-shaped grip lying across its middle on the
/// outline, half outside the block, and takes a press on either side of
/// it: inside
/// the block, a strip [depth] deep and never more than a third of the
/// block, so a short block keeps room to move by, takes the press
/// outright, the top and the bottom taking a corner, as the board's own
/// bands do; outside it, where the board hit-tests no part of the block,
/// [TimedGrid]'s listener hands a press up to [depth] away to
/// [_BlockHandlesState.startOutside] through [slot].
class _BlockHandles extends StatefulWidget {
  const _BlockHandles({
    super.key,
    required this.id,
    required this.pieceKey,
    required this.slot,
    required this.resizesStart,
    required this.resizesEnd,
  });

  /// How far a resize press reaches from an edge into the block at most,
  /// and out of it.
  static const double depth = 12.0;

  /// The outline's width, on whose middle the grips lie.
  static const double outlineWidth = 2.0;

  /// A grip's length along its edge, at most three fifths of the edge.
  static const double gripLength = 24.0;

  static const double gripThickness = 8.0;

  /// The block's entry, which names the grips' keys.
  final String id;

  /// The board key of the block's piece.
  final GridKey pieceKey;

  final _HandlesSlot slot;
  final bool resizesStart;
  final bool resizesEnd;

  @override
  State<_BlockHandles> createState() {
    return _BlockHandlesState();
  }
}

class _BlockHandlesState extends State<_BlockHandles> {
  @override
  void initState() {
    super.initState();
    widget.slot.add(this);
  }

  @override
  void dispose() {
    widget.slot.remove(this);
    super.dispose();
  }

  /// The edge, and its axis, whose strip outside the block, [depth] deep
  /// and as long as the edge, holds [global], or null.
  ({BoardResizeEdges edge, Axis axis})? _edgeOutsideAt(Offset global) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return null;
    }
    final local = box.globalToLocal(global);
    final size = box.size;
    const depth = _BlockHandles.depth;
    if (local.dx >= 0.0 && local.dx <= size.width) {
      if (widget.resizesStart && local.dy < 0.0 && local.dy >= -depth) {
        return (edge: BoardResizeEdges.leading, axis: Axis.vertical);
      }
      if (widget.resizesEnd &&
          local.dy >= size.height &&
          local.dy <= size.height + depth) {
        return (edge: BoardResizeEdges.trailing, axis: Axis.vertical);
      }
    }
    return null;
  }

  /// Starts a resize for [event] where it lies on a strip outside the
  /// block, and reports whether it did.
  bool startOutside(PointerDownEvent event) {
    final strip = _edgeOutsideAt(event.position);
    final scope = context.getInheritedWidgetOfExactType<BoardItemDragScope>();
    if (strip == null || scope == null || !scope.canDrag) {
      return false;
    }
    scope.startDrag(
      event,
      _PromptMultiDragGestureRecognizer()
        ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
      strip.edge,
      strip.axis,
    );
    return true;
  }

  /// The resize cursor of the strip outside the block that holds
  /// [global], or [MouseCursor.defer] off them.
  MouseCursor cursorOutside(Offset global) {
    final strip = _edgeOutsideAt(global);
    return strip == null ? MouseCursor.defer : _resizeCursorOf(strip.axis);
  }

  @override
  Widget build(BuildContext context) {
    final styles = _GridStyles.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final rows = math.min(_BlockHandles.depth, height / 3);
        final across = math.min(_BlockHandles.gripLength, width * 0.6);
        // From the block's edge to a grip's near side, which centres the
        // grip on the outline's middle.
        const lead =
            _BlockHandles.outlineWidth / 2 - _BlockHandles.gripThickness / 2;
        final id = widget.id;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            styles.selectionOutline,
            if (widget.resizesStart)
              Positioned(
                top: 0.0,
                left: 0.0,
                right: 0.0,
                height: rows,
                child: const _ResizeHandle(
                  edge: BoardResizeEdges.leading,
                  axis: Axis.vertical,
                ),
              ),
            if (widget.resizesEnd)
              Positioned(
                left: 0.0,
                right: 0.0,
                bottom: 0.0,
                height: rows,
                child: const _ResizeHandle(
                  edge: BoardResizeEdges.trailing,
                  axis: Axis.vertical,
                ),
              ),
            if (widget.resizesStart)
              Positioned(
                top: lead,
                left: (width - across) / 2,
                width: across,
                height: _BlockHandles.gripThickness,
                child: _Grip(key: blockGripKey(id, AxisDirection.up)),
              ),
            if (widget.resizesEnd)
              Positioned(
                bottom: lead,
                left: (width - across) / 2,
                width: across,
                height: _BlockHandles.gripThickness,
                child: _Grip(key: blockGripKey(id, AxisDirection.down)),
              ),
          ],
        );
      },
    );
  }
}

/// A strip over the selected block that starts a resize of its [edge] on
/// [axis] at once, under its axis's resize cursor.
class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({required this.edge, required this.axis});

  final BoardResizeEdges edge;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: _resizeCursorOf(axis),
      child: BoardDragHandle(
        edge: edge,
        axis: axis,
        behavior: HitTestBehavior.opaque,
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// A resize handle's grip: a pill filled with the primary colour, as the
/// outline it lies across is, ringed in the surface colour, which parts it
/// from the outline and the block's content, over a soft shadow. Takes no
/// press: the strip under it and the grid's listener take them.
class _Grip extends StatelessWidget {
  const _Grip({super.key});

  @override
  Widget build(BuildContext context) {
    return _GridStyles.of(context).grip;
  }
}

/// A multi-drag recognizer for a press on a strip outside the selected
/// block, which lies over no handle: it wins the press's arena when the
/// arena closes, before the scrollable's drag can reach its slop, and
/// starts the drag at the pointer's first move, so a tap starts none.
class _PromptMultiDragGestureRecognizer extends MultiDragGestureRecognizer {
  _PromptMultiDragGestureRecognizer() : super(debugOwner: null);

  /// The state [addAllowedPointer] has just created, which it accepts.
  _PromptPointerState? _created;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) {
    final state = _PromptPointerState(
      event.position,
      event.kind,
      gestureSettings,
    );
    _created = state;
    return state;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _created!.acceptNow();
    _created = null;
  }

  @override
  String get debugDescription {
    return "prompt multidrag";
  }
}

class _PromptPointerState extends MultiDragPointerState {
  _PromptPointerState(super.initialPosition, super.kind, super.gestureSettings);

  /// Starts the drag, once the arena has accepted the pointer; null until
  /// then and once the drag has started.
  GestureMultiDragStartCallback? _starter;

  /// Accepts the pointer while its arena is open, which makes this the
  /// arena's winner when it closes.
  void acceptNow() {
    resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    _starter = starter;
  }

  @override
  void checkForResolutionAfterMove() {
    final starter = _starter;
    if (starter != null && pendingDelta != Offset.zero) {
      _starter = null;
      starter(initialPosition);
    }
  }
}

/// What a timed grid's booking rules read ([_TimedGridState._booked]): the
/// store's entries with the grid's held move requests in place of their
/// stored entries ([_TimedGridState._visitBooked]), booked on a set of
/// resources or every one of them, over the days the store has read, and
/// the availability the store holds.
final class _GridBookingReader<T> extends CalendarBookingReader<T> {
  _GridBookingReader(this._grid);

  final _TimedGridState<T> _grid;

  @override
  bool visitBooked(
    Set<CalendarResource> resources,
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    return _grid._visitBooked(resources, start, end, visit);
  }

  @override
  bool visitEntries(
    DateTime start,
    DateTime end,
    bool Function(CalendarEntry<T> entry) visit,
  ) {
    return _grid._visitBooked(null, start, end, visit);
  }

  @override
  bool isRead(DateTime day) {
    return _grid.widget.store.isRead(day);
  }

  @override
  bool visitAvailability(
    DateTime start,
    DateTime end,
    bool Function(
      CalendarSourceAvailability? availability,
      DateTime from,
      DateTime to,
    )
    visit,
  ) {
    return _grid.widget.store.visitAvailability(start, end, visit);
  }
}
