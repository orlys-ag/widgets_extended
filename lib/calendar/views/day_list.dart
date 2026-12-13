/// Agenda's list: the shown days one after another, each a header that
/// sticks at the list's top while its block scrolls under it: the day's
/// items beside their start times and lengths, a yellow banner counting
/// those wholly before the calendar's hours and one counting those wholly
/// after them, where the list asks for them a dashed row for each gap in
/// the hours that no item covers, with a button that adds an item there,
/// and on the clock's day a marker of the current time.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../scheduling/scheduling.dart';
import '../../sliver_tree/sliver_tree.dart';
import '../presentation/calendar_builders.dart';
import '../presentation/calendar_defaults.dart';
import '../presentation/calendar_localizations.dart';
import '../presentation/calendar_theme.dart';
import 'answer_builder.dart';
import 'create_details.dart';
import 'day_cell.dart' show labelSizeIn;
import 'stale_days_ask.dart';
import 'view_details.dart';

/// The style the day list animates its rows with under [theme]: every
/// family over its [CalendarThemeData.motionDuration] on its
/// [CalendarThemeData.motionCurve], and every family off at a zero
/// duration. The one site that declares the day list's motion.
TreeAnimationStyle dayListAnimationStyleOf(CalendarThemeData theme) {
  return TreeAnimationStyle.uniform(
    duration: theme.motionDuration,
    curve: theme.motionCurve,
  );
}

/// What [DayList] and the rows it builds draw and run with, made from one
/// [CalendarThemeData] by [forTheme] and never changed.
@immutable
class _ListStyles {
  _ListStyles._(this.theme)
    : treeStyle = dayListAnimationStyleOf(theme),
      time = theme.agendaTimeStyle.copyWith(color: theme.textSecondary),
      gapTime = theme.agendaTimeStyle.copyWith(color: theme.textMuted),
      title = theme.agendaHeaderTitleStyle.copyWith(color: theme.text),
      emptyTitle = theme.agendaHeaderEmptyTitleStyle.copyWith(
        color: theme.textMuted,
      ),
      count = theme.agendaHeaderCountStyle.copyWith(color: theme.textSecondary),
      emptyCount = theme.agendaHeaderEmptyCountStyle.copyWith(
        color: theme.textMuted,
      ),
      durationLabel = theme.badgeStyle.copyWith(color: theme.primary),
      durationChip = BoxDecoration(
        color: theme.primaryTint,
        borderRadius: BorderRadius.circular(10.0),
      ),
      durationIcon = Icon(theme.durationIcon, size: 12.0, color: theme.primary),
      banner = BoxDecoration(
        color: theme.notice,
        border: Border.all(color: theme.noticeOutline),
        borderRadius: BorderRadius.circular(8.0),
      ),
      bannerLabel = theme.noticeStyle.copyWith(color: theme.onNotice),
      beforeIcon = Icon(
        theme.beforeHoursIcon,
        size: 16.0,
        color: theme.onNotice,
      ),
      afterIcon = Icon(theme.afterHoursIcon, size: 16.0, color: theme.onNotice),
      dashedLine = Expanded(
        child: CustomPaint(
          painter: _DashedLinePainter(
            Paint()
              ..color = theme.outline
              ..strokeWidth = 1.0,
          ),
          child: const SizedBox.expand(),
        ),
      ),
      nowPill = BoxDecoration(
        color: theme.error,
        borderRadius: BorderRadius.circular(8.0),
      ),
      nowLabel = theme.badgeStyle.copyWith(color: theme.onPrimary),
      createMark = BoxDecoration(
        color: theme.primaryTint,
        border: Border.all(color: theme.primary, width: 2.0),
      ),
      _nowLines = _nowLinesOf(theme.error);

  /// The styles of [theme]: those made for it before, or for a theme `==`
  /// to it last, so an equal theme makes none.
  static _ListStyles forTheme(CalendarThemeData theme) {
    final kept = _memo[theme];
    if (kept != null) {
      return kept;
    }
    final last = _last;
    final styles = last != null && last.theme == theme
        ? last
        : _ListStyles._(theme);
    _memo[theme] = styles;
    _last = styles;
    return styles;
  }

  /// The styles of the theme above [context], which [context] then depends
  /// on.
  static _ListStyles of(BuildContext context) {
    return forTheme(CalendarTheme.of(context));
  }

  static Expando<_ListStyles> _memo = Expando<_ListStyles>();
  static _ListStyles? _last;

  /// Drops the styles made so far, which keep the code that made them
  /// across a hot reload, so the next read makes them again.
  static void _reset() {
    _memo = Expando<_ListStyles>();
    _last = null;
  }

  final CalendarThemeData theme;

  /// [dayListAnimationStyleOf] [theme].
  final TreeAnimationStyle treeStyle;

  /// An item's start, and a gap's.
  final TextStyle time;
  final TextStyle gapTime;

  /// A header's title and count, and an empty day's.
  final TextStyle title;
  final TextStyle emptyTitle;
  final TextStyle count;
  final TextStyle emptyCount;

  /// The chip of an item's length.
  final TextStyle durationLabel;
  final BoxDecoration durationChip;
  final Widget durationIcon;

  /// A banner of the items outside the hours.
  final BoxDecoration banner;
  final TextStyle bannerLabel;
  final Widget beforeIcon;
  final Widget afterIcon;

  /// The dashed line of a gap row.
  final Widget dashedLine;

  /// The marker of the current time.
  final BoxDecoration nowPill;
  final TextStyle nowLabel;

  /// The lines of [nowLineIn], by [TextDirection.index].
  final List<Widget> _nowLines;

  /// The line of the marker of the current time, with its dot at its start,
  /// for a row running in [direction].
  Widget nowLineIn(TextDirection direction) {
    return _nowLines[direction.index];
  }

  /// The lines of [nowLineIn] for each [TextDirection], in one paint of
  /// [colour].
  static List<Widget> _nowLinesOf(Color colour) {
    final paint = Paint()
      ..color = colour
      ..strokeWidth = 2.0;
    return <Widget>[
      for (final direction in TextDirection.values)
        Expanded(
          child: SizedBox(
            height: 2.0 * _NowLinePainter.dotRadius,
            child: CustomPaint(painter: _NowLinePainter(paint, direction)),
          ),
        ),
    ];
  }

  /// A gap row whose create is open, drawn as the timed grid draws a
  /// strip cell it marks.
  final BoxDecoration createMark;
}

/// The room between the list's sides and its rows' content.
const double dayListGutter = 16.0;

/// The least width of the column of times before the cards and the dashed
/// lines, at a row's start in the ambient [Directionality], whose times end
/// [dayListTimeGap] short of them. The column is as wide as the widest time
/// it shows at the text size, and at most half of a row's content where
/// that is wider, within which a time scales down.
const double dayListTimeWidth = 64.0;

/// The room between the end of the times, which the time column aligns to
/// its end, the side the cards lie on, and the cards or the dashed lines.
const double dayListTimeGap = 8.0;

/// The width and height of the square a gap row gives its add button.
const double dayListAddButtonSize = 24.0;

/// The key of the slot that holds the card of the item [id].
ValueKey<String> entryCardKey(String id) {
  return ValueKey<String>("card-$id");
}

/// The days the list holds on either side of the day it was built or last
/// centred on.
const int dayListWindowDays = 180;

/// How near the top day may come to either end of the list's days before
/// the list grows, or re-centres, there.
const int _edgeDays = 30;

/// The key of the start time and length beside the card of the item [id].
ValueKey<String> dayListTimeKey(String id) {
  return ValueKey<String>("day-list-time-$id");
}

/// The key of the header of [day].
ValueKey<String> dayListHeaderKey(DateTime day) {
  return ValueKey<String>("day-list-header-${CalendarDates.isoDate(day)}");
}

/// The key of [day]'s dashed row of the gap that starts where its clock
/// reads [start] minutes after midnight, at the later of the two instants
/// that read it where [later] ([DayListGap.later]).
ValueKey<String> dayListGapKey(DateTime day, int start, {bool later = false}) {
  final pass = later ? "-later" : "";
  return ValueKey<String>(
    "day-list-gap-$start$pass@${CalendarDates.isoDate(day)}",
  );
}

/// The key of the chip naming the length of the item [id], under its
/// start time.
ValueKey<String> dayListDurationKey(String id) {
  return ValueKey<String>("day-list-duration-$id");
}

/// The key of [day]'s banner counting its items wholly before the hours,
/// or wholly after them when [above] is false.
ValueKey<String> dayListHiddenKey(DateTime day, {required bool above}) {
  final side = above ? "above" : "below";
  return ValueKey<String>(
    "day-list-hidden-$side-${CalendarDates.isoDate(day)}",
  );
}

/// The key of the marker of the current time.
const ValueKey<String> dayListNowKey = ValueKey<String>("day-list-now");

/// The key of the row showing [day] is being read.
ValueKey<String> dayListLoadingKey(DateTime day) {
  return ValueKey<String>("day-list-loading-${CalendarDates.isoDate(day)}");
}

/// The key of the row saying [day] could not be read.
ValueKey<String> dayListFailedKey(DateTime day) {
  return ValueKey<String>("day-list-failed-${CalendarDates.isoDate(day)}");
}

/// How the times of [day] order. An unfolded minute of the day is the
/// minute its clock reads up to the instant the second pass of the stretch
/// it reads twice starts, [fold], and from that instant on the minute its
/// clock reads plus the length of that stretch, [repeated], so unfolded
/// minutes rise with time. On a day whose clock repeats no stretch, an
/// unfolded minute is the minute the clock reads.
///
/// Where the clock goes back across midnight, [day]'s times are not one
/// run of instants: where [day] is the earlier of the two days, its clock
/// reads the next day's first minutes before going back to [day]'s end,
/// and where it is the later, it goes back from [day]'s first minutes to
/// the day before's end. An instant before [fold] that reads another day
/// than [day] lies at [foldMinute], where [day]'s first pass ends, and
/// [day]'s times end where its second pass does, after the next day's
/// start.
@immutable
final class DayListClock {
  const DayListClock._(this.day, this._end, this.fold, this.repeated);

  /// The clock of [day], a day start, whose second pass starts at
  /// [CalendarDates.clockGoesBackOn].
  factory DayListClock.of(DateTime day) {
    final fold = CalendarDates.clockGoesBackOn(day);
    final repeated = fold == null
        ? 0
        : CalendarDates.repeatedStretchOf(day).inMinutes;
    final next = CalendarDates.addDays(day, 1);
    final secondPassEnd = fold?.add(Duration(minutes: repeated));
    return DayListClock._(
      day,
      secondPassEnd != null && secondPassEnd.isAfter(next)
          ? secondPassEnd
          : next,
      fold,
      repeated,
    );
  }

  final DateTime day;

  /// The instant after [day]'s last time: the next day's start, or the end
  /// of [day]'s second pass where that is later.
  final DateTime _end;

  /// The instant the second pass of the stretch the clock reads twice
  /// starts; null where the clock does not go back.
  final DateTime? fold;

  /// The minutes of the stretch the clock reads twice, 0 where none.
  final int repeated;

  /// The unfolded minute of [fold], where the first pass ends; meaningless
  /// where [fold] is null.
  int get foldMinute {
    final fold = this.fold;
    return fold == null ? 0 : CalendarDates.minuteOfDay(fold) + repeated;
  }

  /// The unfolded minute the day ends at.
  int get endMinute {
    return CalendarDates.minutesPerDay + repeated;
  }

  /// The unfolded minute of [time], a time on [day], or an instant between
  /// [day]'s passes that reads another day, which lies at [foldMinute].
  int minuteOf(DateTime time) {
    final fold = this.fold;
    if (fold == null) {
      return CalendarDates.minuteOfDay(time);
    }
    if (!time.isBefore(fold)) {
      return CalendarDates.minuteOfDay(time) + repeated;
    }
    return CalendarDates.dayNumber(time) == CalendarDates.dayNumber(day)
        ? CalendarDates.minuteOfDay(time)
        : foldMinute;
  }

  /// The unfolded minute a part on [day] of a range from [start] starts
  /// at, as the gap rows read it: 0 for a [start] before [day], which
  /// leaves no gap above the part, even where [day]'s clock starts past
  /// 00:00.
  int startOf(DateTime start) {
    return start.isBefore(day) ? 0 : minuteOf(start);
  }

  /// The unfolded minute a part on [day] of a range to [end] ends at:
  /// [endMinute] for an [end] at or after the instant after [day]'s last
  /// time, the next day's start or, where the clock goes back across
  /// midnight to [day], the end of [day]'s second pass.
  int endOf(DateTime end) {
    return end.isBefore(_end) ? minuteOf(end) : endMinute;
  }

  /// The minute the clock reads at the unfolded minute [unfolded] as a
  /// start: the second pass's, from [foldMinute] on.
  int clockMinuteOf(int unfolded) {
    return fold == null || unfolded < foldMinute
        ? unfolded
        : unfolded - repeated;
  }

  /// The minute the clock reads at the unfolded minute [unfolded] as an
  /// end: the first pass's up to [foldMinute], where it ends at the end of
  /// the stretch, as a range from the first pass ending there reads
  /// ([CalendarDates.rangeEndAtWallMinute]).
  int clockEndMinuteOf(int unfolded) {
    return fold == null || unfolded <= foldMinute
        ? unfolded
        : unfolded - repeated;
  }

  /// Whether the unfolded minute [unfolded] lies in the second pass of the
  /// stretch the clock reads twice, so its time is the later of two.
  bool readsLater(int unfolded) {
    return fold != null &&
        unfolded >= foldMinute &&
        unfolded < foldMinute + repeated;
  }

  /// The runs of unfolded minutes, in order, whose times the clock reads
  /// inside [hours]: one, or two where an end of [hours] falls inside the
  /// stretch the clock reads twice, which leaves a part of one pass out.
  List<({int start, int end})> hoursRunsOf(CalendarDayHours hours) {
    if (fold == null) {
      return <({int start, int end})>[(start: hours.start, end: hours.end)];
    }
    final first = (start: hours.start, end: math.min(hours.end, foldMinute));
    final second = (
      start: math.max(hours.start + repeated, foldMinute),
      end: hours.end + repeated,
    );
    if (first.start >= first.end) {
      return <({int start, int end})>[second];
    }
    if (second.start >= second.end) {
      return <({int start, int end})>[first];
    }
    if (first.end == second.start) {
      return <({int start, int end})>[(start: first.start, end: second.end)];
    }
    return <({int start, int end})>[first, second];
  }

  @override
  bool operator ==(Object other) {
    return other is DayListClock &&
        other.day == day &&
        other.fold == fold &&
        other.repeated == repeated;
  }

  @override
  int get hashCode {
    return Object.hash(day, fold, repeated);
  }

  @override
  String toString() {
    return "DayListClock(${CalendarDates.isoDate(day)}, fold: $fold, "
        "repeated: $repeated)";
  }
}

/// One row of the day list, under or as the header of its [day].
@immutable
sealed class DayListRow {
  const DayListRow(this.day);

  final DateTime day;

  /// The row's key in the list, unique across its days.
  String get key;
}

/// The header of [day]: a root of the list, whose one child is the day's
/// [DayListBody]. Neither holds what its row shows, which the row reads
/// from the store as it builds and again at each change the store
/// notifies, so a write leaves the tree's items as they are.
final class DayListHeader extends DayListRow {
  const DayListHeader(super.day);

  @override
  String get key {
    return headerKeyOf(day);
  }

  /// The [key] of [day]'s header.
  static String headerKeyOf(DateTime day) {
    return "day-${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListHeader && other.day == day;
  }

  @override
  int get hashCode {
    return day.hashCode;
  }

  @override
  String toString() {
    return "DayListHeader(${CalendarDates.isoDate(day)})";
  }
}

/// The block under [day]'s header, which shows the day's rows:
/// [dayListRowsOf] its items, or one [DayListLoading] or [DayListFailed].
/// One row per day, so a change to the day changes this row's height and
/// nothing of the tree's structure, and the tree keeps a row above its
/// viewport that changes height from moving the rows it shows.
final class DayListBody extends DayListRow {
  const DayListBody(super.day);

  @override
  String get key {
    return "body-${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListBody && other.day == day;
  }

  @override
  int get hashCode {
    return day.hashCode;
  }

  @override
  String toString() {
    return "DayListBody(${CalendarDates.isoDate(day)})";
  }
}

/// The row of the entry [entry] on [day]: its piece there, from [start]
/// to [end] minutes after the day's midnight ([CalendarDates.pieceOn]), and
/// whether the entry is all-day, [allDay].
final class DayListEntry<T> extends DayListRow {
  const DayListEntry(super.day, this.entry, this.start, this.end, this.allDay);

  final CalendarShownEntry<T> entry;

  /// Minutes after [day]'s midnight, on the wall clock.
  final int start;

  /// Minutes after [day]'s midnight, on the wall clock, after [start].
  final int end;

  /// Whether the entry is all-day ([CalendarEntry.isAllDay]).
  final bool allDay;

  /// Whether the piece holds the entry's start.
  bool get first {
    return CalendarDates.dayNumber(entry.entry.start) ==
        CalendarDates.dayNumber(day);
  }

  /// Whether the piece holds the entry's end.
  bool get last {
    return CalendarDates.lastDayNumberOf(entry.entry.start, entry.entry.end) ==
        CalendarDates.dayNumber(day);
  }

  @override
  String get key {
    return "item-${entry.id}@${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListEntry<T> &&
        other.day == day &&
        other.entry == entry &&
        other.start == start &&
        other.end == end &&
        other.allDay == allDay;
  }

  @override
  int get hashCode {
    return Object.hash(day, entry, start, end, allDay);
  }

  @override
  String toString() {
    return "DayListEntry(${CalendarDates.isoDate(day)}, $entry)";
  }
}

/// [day]'s dashed row of a gap: the unfolded minutes ([DayListClock]) from
/// [unfoldedStart] to [unfoldedEnd], whose times the clock reads inside the
/// calendar's hours, that no timed entry covers.
final class DayListGap extends DayListRow {
  const DayListGap(super.day, this.clock, this.unfoldedStart, this.unfoldedEnd);

  /// [day]'s clock.
  final DayListClock clock;

  final int unfoldedStart;

  /// Where the gap ends: the next timed entry's start, the instant the
  /// clock goes back where the hours leave the start of its second pass
  /// out, or the hours' end.
  final int unfoldedEnd;

  /// The minute the clock reads where the gap starts
  /// ([DayListClock.clockMinuteOf]).
  int get start {
    return clock.clockMinuteOf(unfoldedStart);
  }

  /// The minute the clock reads where the gap ends
  /// ([DayListClock.clockEndMinuteOf]).
  int get end {
    return clock.clockEndMinuteOf(unfoldedEnd);
  }

  /// Whether the gap starts at the later of two instants its clock reads
  /// [start] at ([DayListClock.readsLater]).
  bool get later {
    return clock.readsLater(unfoldedStart);
  }

  @override
  String get key {
    final pass = later ? "-later" : "";
    return "gap-$start$pass@${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListGap &&
        other.day == day &&
        other.clock == clock &&
        other.unfoldedStart == unfoldedStart &&
        other.unfoldedEnd == unfoldedEnd;
  }

  @override
  int get hashCode {
    return Object.hash(day, clock, unfoldedStart, unfoldedEnd);
  }

  @override
  String toString() {
    return "DayListGap(${CalendarDates.isoDate(day)}, "
        "${CalendarDates.isoTime(start)}-${CalendarDates.isoTime(end)})";
  }
}

/// [day]'s banner counting the [count] pieces that lie wholly before the
/// calendar's hours, or wholly after them when [above] is false.
final class DayListHidden extends DayListRow {
  const DayListHidden(super.day, this.count, {required this.above});

  final int count;
  final bool above;

  @override
  String get key {
    return "hidden-${above ? "above" : "below"}@${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListHidden &&
        other.day == day &&
        other.count == count &&
        other.above == above;
  }

  @override
  int get hashCode {
    return Object.hash(day, count, above);
  }

  @override
  String toString() {
    return "DayListHidden(${CalendarDates.isoDate(day)}, $count, "
        "above: $above)";
  }
}

/// The row of a [day] being read.
final class DayListLoading extends DayListRow {
  const DayListLoading(super.day);

  @override
  String get key {
    return "loading-${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListLoading && other.day == day;
  }

  @override
  int get hashCode {
    return day.hashCode;
  }
}

/// The row of a [day] whose read failed.
final class DayListFailed extends DayListRow {
  const DayListFailed(super.day);

  @override
  String get key {
    return "failed-${CalendarDates.isoDate(day)}";
  }

  @override
  bool operator ==(Object other) {
    return other is DayListFailed && other.day == day;
  }

  @override
  int get hashCode {
    return day.hashCode;
  }
}

/// The rows of [day]'s block for [entries], the entries the store answers
/// on [day], sorted as [CalendarEntryReader.entriesOn] sorts them, each row
/// holding the entry's piece on [day] ([CalendarDates.pieceOn]), a timed
/// one's from no earlier than the minute [day]'s clock starts at, so on a
/// day whose clock skips its midnight a piece carried from the day before
/// starts where that clock does. The all-day
/// entries come first, in that order. A timed entry whose piece has no minute
/// inside [hours] has no row: a [DayListHidden] after the all-day rows counts
/// those before the hours, and one last those after them, as the timed
/// grid counts the pieces it has no block for. Each other timed entry has
/// its row, and where [gaps], one gap row for each run of time whose
/// clock reads inside [hours] that no timed entry covers, an entry covering
/// the time from its start to before its end, before the row that ends the
/// run or after the last one. So entries that touch have no gap between
/// them, and a day with no timed entry inside the hours has one gap row
/// across them. The runs are of unfolded minutes ([DayListClock]), which
/// rise with time where the clock goes back: a run can cross the instant
/// it goes back, and the part of a pass the hours leave out splits one.
List<DayListRow> dayListRowsOf<T>(
  DateTime day,
  List<CalendarShownEntry<T>> entries,
  CalendarDayHours hours, {
  required bool gaps,
}) {
  final allDay = <DayListRow>[];
  final rows = <DayListRow>[];
  final number = CalendarDates.dayNumber(day);
  final clock = DayListClock.of(day);
  final runs = clock.hoursRunsOf(hours);
  final dayStart = CalendarDates.minuteOfDay(day);
  var before = 0;
  var after = 0;
  // The latest unfolded end among the timed entries so far, or the hours'
  // first unfolded minute.
  var covered = runs.first.start;
  void addGapsTo(int end) {
    for (final run in runs) {
      final start = math.max(covered, run.start);
      final until = math.min(end, run.end);
      if (start < until) {
        rows.add(DayListGap(day, clock, start, until));
      }
    }
  }

  for (final entry in entries) {
    final calendarEntry = entry.entry;
    final whole = CalendarDates.pieceOn(
      CalendarDates.wallSpanOf(calendarEntry.start, calendarEntry.end),
      number,
    );
    if (whole == null) {
      continue;
    }
    if (calendarEntry.isAllDay) {
      allDay.add(DayListEntry<T>(day, entry, whole.start, whole.end, true));
      continue;
    }
    if (whole.end <= dayStart) {
      continue;
    }
    final piece = (start: math.max(whole.start, dayStart), end: whole.end);
    // An entry with no row still covers its time, which a run of the
    // hours holds where the clock reads part of it twice.
    final start = clock.startOf(calendarEntry.start);
    if (gaps && start > covered) {
      addGapsTo(start);
    }
    covered = math.max(covered, clock.endOf(calendarEntry.end));
    if (math.min(piece.end, hours.end) <= math.max(piece.start, hours.start)) {
      if (piece.start < hours.start) {
        before++;
      } else {
        after++;
      }
      continue;
    }
    rows.add(DayListEntry<T>(day, entry, piece.start, piece.end, false));
  }
  if (gaps) {
    addGapsTo(runs.last.end);
  }
  return <DayListRow>[
    ...allDay,
    if (before > 0) DayListHidden(day, before, above: true),
    ...rows,
    if (after > 0) DayListHidden(day, after, above: false),
  ];
}

/// The days [weekdays] shows, from [dayListWindowDays] days before
/// [selectedDay] to as many after, on a [SyncedSliverTree] whose roots are
/// the days' headers, which stick at the list's top and count all the
/// day's items, each over one block ([DayListBody]) holding the day's rows
/// ([dayListRowsOf]): each card, which [cardBuilder] draws, after its
/// start time over a chip of its length, both aligned to the time column's
/// end, [dayListTimeGap] short of the card; for the items
/// wholly before [hours], a soft yellow banner above the cards that counts
/// them with an arrow pointing up, and for those wholly after, one below
/// the cards pointing down; and a dashed row for each gap in [hours] that
/// no item covers, an empty day's across the hours, with a button, which
/// [addButtonBuilder] draws and a screen reader hears as adding an item at
/// its time, that reports [onCreateRange]; what [loadingBuilder] draws while
/// the day is unread; and while a failed read leaves the day
/// [CalendarEntryReader.readFailed], unread or read and changed since, what
/// [failureBuilder] draws in place of its rows, with a retry that reads the
/// shown days again. Times read in [hourLabelFormat].
/// Unless [editable] and [showsGapRows], the list has no dashed rows, so a
/// day without items shows its header alone. Unless [editable], it hands
/// the card builder no Edit or Delete, and asks [editPolicy] nothing.
/// Where [editable] a card is handed
/// Edit only where [editPolicy] lets its item be edited
/// ([CalendarEditPolicy.mayEdit]), and Delete only where it lets it be
/// deleted ([CalendarEditPolicy.mayDelete]), and a dashed row's button
/// adds one slot of [slotMinutes] from the first time in its gap the
/// policy's earliest start on its day leaves free
/// ([CalendarEditPolicy.earliestStartOn]), and is gone where that slot
/// does not fit in the gap. A row that comes or
/// goes in a block grows in and fades in, or fades out and shrinks away,
/// so the block grows or shrinks smoothly; a block above the list's top
/// that changes height moves nothing the list shows.
///
/// A row runs in the ambient [Directionality]: its time column at its start
/// and its card or dashed line after it, so under right to left the times
/// lie at the list's right and the cards to their left.
///
/// While [now] lies inside [hours], the block of its day marks it over its
/// rows, which keep their places: the time in a red pill as wide as it,
/// from 8 px in from the list's start edge, and a red line from the pill's
/// end to the list's end edge, with a dot at its start. It crosses
/// an item that started by [now] and has not ended at the share of the
/// card, between its strips, [calendarCardStripExtent] tall, that share of
/// the item has run, and otherwise lies in the gap
/// under the last row that starts by [now], or above the first row where
/// none does. A banner of the items before the hours starts before any
/// minute, and one of those after them after every minute.
///
/// The list opens with [selectedDay]'s header at its top, and a new
/// [selectedDay] scrolls there, animating, unless it is the day a scroll
/// of the list reported; one too far from the list's days re-centres the
/// list on it at once. While a drag or a fling scrolls it, the list
/// reports through [onTopDay] each new day under its top, and reads the
/// weeks of the days it holds built once it rests, as it does from a new
/// [store], after the frame that gives it. After the frame that the store
/// reports stale days of those weeks
/// ([CalendarEntryReader.addStaleDaysListener]), it reads again each run of
/// them the store answers [CalendarEntryReader.isStale] for. A top day
/// near the end of the list's days adds as many again after them, and one
/// near their start re-centres the list on it.
///
/// Every state stays inside one always-scrollable scroll view, so a drag
/// on it reports the scroll an ancestor's listener reads.
///
/// A reveal predicts a row it scrolls past without building it: a card
/// as [cardExtentOf] answers, and a loading or a failed row at the
/// heights the list gives their builders.
///
/// The list draws and animates in the [CalendarTheme] above it; a card,
/// an add button, the loading and the failure state are what their
/// builders draw, the module's defaults where they are null.
class DayList<T> extends StatefulWidget {
  const DayList({
    super.key,
    required this.store,
    required this.weekdays,
    required this.hourLabelFormat,
    required this.hours,
    this.slotMinutes = CalendarDates.defaultSlotMinutes,
    required this.editable,
    this.showsGapRows = false,
    this.editPolicy,
    this.createResources = const <CalendarResource>{},
    required this.selectedDay,
    required this.now,
    required this.onTopDay,
    required this.onCreateRange,
    this.onCreateRefused,
    required this.onEditRequest,
    required this.onDeleteRequest,
    this.cardBuilder,
    this.cardExtentOf,
    this.addButtonBuilder,
    this.loadingBuilder,
    this.failureBuilder,
  });

  final CalendarEntryReader<T> store;

  /// The days the list shows.
  final CalendarWeekdaySet weekdays;

  /// How the times beside the cards and on the gap rows read, as
  /// [CalendarLocalizations.formatTime] writes them.
  final CalendarHourLabelFormat hourLabelFormat;

  /// The calendar's hours, which the gap rows cover; an item wholly
  /// outside them shows only in a banner's count.
  final CalendarDayHours hours;

  /// The length of the slot a gap row's add button creates, in minutes,
  /// one of [CalendarDates.slotMinuteChoices], which the list's state asserts;
  /// an earliest start of the policy is rounded up to the grid of it from
  /// midnight ([CalendarEarliestStart.firstSlotMinute]).
  final int slotMinutes;

  /// Whether the calendar takes edits, where the list hands each card the
  /// Edit and Delete [editPolicy] allows, and has its dashed rows where
  /// [showsGapRows] too.
  final bool editable;

  /// Whether an [editable] list marks each gap in [hours] that no item
  /// covers with a dashed row whose add button reports [onCreateRange].
  final bool showsGapRows;

  /// What the cards and the gap rows may offer where [editable]
  /// ([CalendarEditPolicy]); null for an [UnrestrictedEditPolicy]. The
  /// rows read it as they build.
  final CalendarEditPolicy<T>? editPolicy;

  /// The resources each gap row's add books: the rows' slot searches test
  /// their slots with a candidate of them
  /// ([CalendarOverlapCandidate.resources]), and an add reports them as
  /// [CalendarCreateDetails.resources]. Read as given, so a host replaces
  /// the set rather than changing it; a set not equal to the last has the
  /// rows ask again.
  final Set<CalendarResource> createResources;

  /// The day the list brings to its top; a shown day, which the list reads
  /// by its date on the store's clock ([CalendarEntryReader.zone]), so a plain
  /// day and the store's day of the same date select the same day.
  final DateTime selectedDay;

  /// The current time, whose day's block marks it, and the day the
  /// headers name as today, which its owner sets again at the start of
  /// each minute and where today changes. The list asks [editPolicy] at
  /// it: a new minute on the day of the minute it last took, with the
  /// same today, has the rows that show an answer ask again, and any
  /// other value builds the rows again.
  final ValueListenable<CalendarNow> now;

  /// A drag or a fling brought a new day under the list's top.
  final ValueChanged<DateTime> onTopDay;

  /// The add button of a gap was pressed: an item of one slot of
  /// [slotMinutes] from the gap's first time the policy's earliest start
  /// on its day leaves free, or the first slot after it whose times the
  /// clock reads that [CalendarEditRules.firstSlot] gives over the day's
  /// shown entries: the first no entry shares, or where none is and
  /// [CalendarEditPolicy.allowsOverlaps] is false, the first sharing time
  /// only with entries [CalendarEditPolicy.mayOverlap] allows, so it starts
  /// at the earliest start or after. The slot lies inside the gap, in the
  /// pass of the gap's time where the day's clock reads it twice: a gap
  /// across the instant the clock goes back takes the first such slot
  /// before that instant, or where none is, the first after it.
  /// The details give that slot as their range, the gap's row, in global
  /// logical pixels when the button was pressed, as their rect, and false
  /// for whether the user chose the length. The list marks that row until
  /// the function's future completes, whether it fails or the function
  /// throws within the call, while no later add has moved the mark to its
  /// own row; a failure is left uncaught in the zone the press ran in.
  final Future<void> Function(CalendarCreateDetails details) onCreateRange;

  /// Reports a press of a gap's add button whose slot the policy's booking
  /// rules refuse when asked again, in place of the create: the refusal
  /// ([CalendarCreateRefusal]) gives the gap's day, the slot and the
  /// problems the rules answer for it; null reports nothing.
  final ValueChanged<CalendarCreateRefusal>? onCreateRefused;

  /// A card's Edit was pressed ([CalendarCardDetails.onEdit]): the
  /// details give its entry as [store] stores it
  /// ([CalendarEntryReader.storedEntry]). Nothing is reported where the
  /// store holds no stored entry of the card's id.
  final ValueChanged<CalendarEditRequestDetails<T>> onEditRequest;

  /// A card's Delete was pressed ([CalendarCardDetails.onDelete]): the
  /// details give its entry as [store] stores it
  /// ([CalendarEntryReader.storedEntry]). Nothing is reported where the
  /// store holds no stored entry of the card's id.
  final ValueChanged<CalendarDeleteRequestDetails<T>> onDeleteRequest;

  /// Draws each card inside the slot the list gives it, keyed
  /// [entryCardKey]; null for [defaultCalendarCardBuilder].
  final CalendarCardBuilder<T>? cardBuilder;

  /// The height of [cardBuilder]'s card of an entry, its strips left out,
  /// which a reveal predicts a card it does not build by; null for the
  /// default card's, [defaultCalendarCardExtent].
  final double Function(CalendarShownEntry<T> entry)? cardExtentOf;

  /// Draws a gap row's add button inside the [dayListAddButtonSize] square
  /// the list gives it; null for [defaultCalendarAddButtonBuilder].
  final CalendarAddButtonBuilder? addButtonBuilder;

  /// Draws an unread day's row, 24 tall; null for
  /// [defaultCalendarLoadingBuilder].
  final CalendarLoadingBuilder? loadingBuilder;

  /// Draws a failed day's row, at least 48 tall; null for
  /// [defaultCalendarFailureBuilder].
  final CalendarFailureBuilder? failureBuilder;

  @override
  State<DayList<T>> createState() {
    return _DayListState<T>();
  }
}

/// The time a [DayList]'s rows ask its policy at. A time [askAgain] takes,
/// at a new minute or with a new policy, notifies the rows that listen,
/// which ask again. A time [take] takes in a build of the list that makes
/// a new tree notifies nothing: that build hands the list's sliver a new
/// item builder, which queues every row it holds to build again
/// (`SliverTreeElement.update`), and each row reads [value] as it builds.
class _RowsNow extends ChangeNotifier {
  _RowsNow(this._value);

  CalendarNow _value;

  CalendarNow get value {
    return _value;
  }

  void take(CalendarNow value) {
    _value = value;
  }

  void askAgain(CalendarNow value) {
    _value = value;
    notifyListeners();
  }
}

class _DayListState<T> extends State<DayList<T>> {
  /// How far below the list's top a row must reach to make its day the
  /// top day.
  static const double _probe = 1.0;

  /// What the rows draw with, the tree animates with and a reveal runs on.
  late _ListStyles _styles;

  /// The text the rows read, as [_styles] their look.
  late CalendarLocalizations _strings;

  /// The box the widest label of the time column takes ([_measureTimes]).
  Size _timeLabel = Size.zero;

  /// The labels [_measureTimes] lays out, made for the localizations and
  /// the clock [_timeLabelsFor] holds.
  ({
    List<String> hours,
    List<String> minutes,
    List<String> base,
    List<String> allDay,
  })?
  _timeLabels;
  (CalendarLocalizations, CalendarHourLabelFormat)? _timeLabelsFor;

  /// Set where the fonts changed since [_measureTimes] last measured, so the
  /// next build measures again ([_handleFonts]).
  bool _fontsChanged = false;

  /// The [CalendarDates.dayNumber]s of the first and the last day the list
  /// holds.
  late int _first;
  late int _last;

  /// The store's zone as the list last took it ([_takeZone]), on whose
  /// clock the rows' days start; null for the device's.
  Location? _zone;

  /// Counts the list's re-centrings, each of which builds a new scroll
  /// view and a new tree.
  int _generation = 0;

  late ScrollController _scroll;

  /// The tree's controller, once the tree of [_generation] made it.
  TreeController<String, DayListRow>? _tree;

  /// A header and a body for each day the list holds.
  late List<DayListRow> _rows;

  /// [_rows] by key.
  Map<String, DayListRow> _rowsByKey = <String, DayListRow>{};

  /// The tree the last build made, which a build hands on as it is while
  /// [_treeStands], so the rows build again only where they change.
  Widget? _treeWidget;

  /// The widget, the rows, [_nowDay] and [_today] [_treeWidget] was made
  /// with, or none once a change of the dependencies or a reassemble drops
  /// it.
  DayList<T>? _treeMadeFor;
  List<DayListRow>? _treeRows;
  DateTime? _treeNowDay;
  DateTime? _treeToday;

  /// A time on another day or with another today ([_handleNow]), or of
  /// another clock ([didUpdateWidget]), which the next build hands the
  /// rows ([_askRowsAgain]).
  CalendarNow? _pendingNow;

  /// Whether a build of the widget took a policy not `==` to the last, or
  /// create resources not equal to the last, which the build has the rows
  /// ask again ([_askRowsAgain]).
  bool _policyChanged = false;

  /// Whether a frame will read the weeks of the days the list holds built.
  bool _prefetchScheduled = false;

  /// Reads again, after the frame, the days of [_mountedWeeks] the store
  /// reports stale ([StaleDaysAsk]).
  late final StaleDaysAsk<T> _staleAsk;

  /// The day at the list's top as last reported or revealed, a day of the
  /// rows ([_listDayOf]).
  late DateTime _topDay;

  /// Whether the scroll under way began with a drag, a fling after it
  /// included: only such a scroll reports top days. A reveal clears it,
  /// its scroll taking over without an end of the drag's ([_reveal]).
  bool _dragScrolling = false;

  /// Whether a frame will look for a new top day.
  bool _topDayCheckScheduled = false;

  /// Counts the reveals started and the selections that will start one, so
  /// a top day check, or a reveal's landing, scheduled before either does
  /// nothing.
  int _reveals = 0;

  /// The [CalendarDates.dayNumber] and the unfolded start
  /// ([DayListGap.unfoldedStart]) of the gap row whose add button reported
  /// the latest create, while that create's future runs;
  /// each gap row listens and draws the mark while it names the row.
  final ValueNotifier<({int day, int start})?> _createMark =
      ValueNotifier<({int day, int start})?>(null);

  /// The start of the range the create [_createMark] marks reported, so a
  /// new zone ([_takeZone]) marks the gap holding that instant on the new
  /// clock; null while [_createMark] is.
  DateTime? _createAt;

  /// Counts the creates the add buttons reported, so only the latest one's
  /// completion clears [_createMark].
  int _createCount = 0;

  /// Whether the list waits to land on the day it opened or re-centred on.
  /// It lays out first at an offset that takes each row before that day
  /// as [TreeController.defaultExtent] tall, which the rows it measures
  /// above the top make wrong, and stays invisible until [_land] scrolls
  /// to the day by the tree's own measure.
  bool _landing = true;

  /// The rows mounted, which [_dayAtTop], [_prefetchShown] and [_staleAsk]
  /// read.
  final Set<_DayMarkerState> _markers = <_DayMarkerState>{};

  /// The day of the time [DayList.now] reads, whose block marks the
  /// current time.
  late DateTime _nowDay = CalendarDates.dateOnly(widget.now.value.time);

  /// The day [DayList.now] marks as today, which the headers name.
  late DateTime _today = widget.now.value.today;

  /// The policy the list reads where [DayList.editPolicy] is null.
  late final UnrestrictedEditPolicy<T> _unrestricted =
      UnrestrictedEditPolicy<T>();

  CalendarEditPolicy<T> get _policy {
    return widget.editPolicy ?? _unrestricted;
  }

  /// The rules [_rules] last gave, made at its first ask.
  CalendarEditRules<T>? _madeRules;

  /// The rules the gaps' add buttons ask: [_policy] in [DayList.hours] and
  /// slots of [DayList.slotMinutes], made again only for a policy not `==`
  /// to the last ([CalendarEditRules.updated]).
  CalendarEditRules<T> get _rules {
    final made = _madeRules;
    return _madeRules = made == null
        ? CalendarEditRules<T>(
            policy: _policy,
            hours: widget.hours,
            slotMinutes: widget.slotMinutes,
          )
        : made.updated(
            policy: _policy,
            hours: widget.hours,
            slotMinutes: widget.slotMinutes,
          );
  }

  /// The time the rows ask [_policy] at: [DayList.now] as the list last
  /// took it, at a minute of the day it holds ([_handleNow]) or in the
  /// build that follows another day, another today or another clock
  /// ([_askRowsAgain]).
  /// The rows that show an answer listen to it, each asking again, at a
  /// new time or a new policy, and building again only where its own
  /// answer changes.
  late final _RowsNow _calendarNow = _RowsNow(widget.now.value);

  /// The message of the asserts that a [DayList.slotMinutes] of
  /// [slotMinutes] is one of [CalendarDates.slotMinuteChoices], which
  /// [initState] and [didUpdateWidget] make.
  static String _slotMinutesMessage(int slotMinutes) {
    return "A DayList's slotMinutes, $slotMinutes, is not one of "
        "${CalendarDates.slotMinuteChoices}.";
  }

  @override
  void initState() {
    super.initState();
    assert(
      CalendarDates.slotMinuteChoices.contains(widget.slotMinutes),
      _slotMinutesMessage(widget.slotMinutes),
    );
    _zone = widget.store.zone;
    _centreOn(_listDayOf(widget.selectedDay));
    _scroll = ScrollController(initialScrollOffset: _offsetOf(_topDay));
    PaintingBinding.instance.systemFonts.addListener(_handleFonts);
    widget.store.addListener(_handleStore);
    widget.now.addListener(_handleNow);
    _staleAsk = StaleDaysAsk<T>(_mountedWeeks)..listen(widget.store);
    _scheduleLanding();
  }

  /// Drops [_treeWidget], as every row may read what changed.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _styles = _ListStyles.of(context);
    _strings = CalendarLocalizations.of(context);
    _measureTimes();
    _treeMadeFor = null;
  }

  @override
  void reassemble() {
    _ListStyles._reset();
    super.reassemble();
    _styles = _ListStyles.of(context);
    _strings = CalendarLocalizations.of(context);
    _measureTimes();
    _treeMadeFor = null;
  }

  /// The hour whose minutes [_measureTimes] lays out.
  static const int _measuredHour = 10;

  /// Measures [_timeLabel] ([labelSizeIn]) in the time style on
  /// [DayList.hourLabelFormat]'s clock: as wide as the widest hour at minute 0,
  /// widened by as much as the widest minute of [_measuredHour] outgrows
  /// that hour's minute 0, which is the widest time where a time lays out
  /// its hour and its minute side by side, and as the all-day label where
  /// that is wider; as tall as the tallest of them. Lays out 86 labels where
  /// it keeps no size of them. Makes the list depend on the text size and
  /// the locale, which [didChangeDependencies] then measures again; a change
  /// of the fonts measures again at the next build ([_handleFonts]).
  void _measureTimes() {
    final strings = _strings;
    final format = widget.hourLabelFormat;
    var labels = _timeLabels;
    final madeFor = _timeLabelsFor;
    if (labels == null ||
        madeFor == null ||
        !identical(madeFor.$1, strings) ||
        madeFor.$2 != format) {
      labels = _timeLabels = (
        hours: <String>[
          for (var hour = 0; hour < 24; hour++)
            strings.formatTime(hour * 60, format),
        ],
        minutes: <String>[
          for (var minute = 0; minute < 60; minute++)
            strings.formatTime(_measuredHour * 60 + minute, format),
        ],
        base: <String>[strings.formatTime(_measuredHour * 60, format)],
        allDay: <String>[strings.allDay],
      );
      _timeLabelsFor = (strings, format);
    }
    final style = _styles.time;
    final hours = labelSizeIn(context, style, labels.hours);
    final minutes = labelSizeIn(context, style, labels.minutes);
    final base = labelSizeIn(context, style, labels.base);
    final allDay = labelSizeIn(context, style, labels.allDay);
    _timeLabel = Size(
      math.max(hours.width + minutes.width - base.width, allDay.width),
      math.max(math.max(hours.height, minutes.height), allDay.height),
    );
  }

  /// Measures the times again at the next build where a font loaded at run
  /// time changes how they lay out, as [labelSizeIn] forgets its sizes on
  /// the same notify.
  void _handleFonts() {
    if (mounted) {
      setState(() {
        _fontsChanged = true;
      });
    }
  }

  /// The width of the time column in a list [listWidth] wide: the widest
  /// label ([_timeLabel]) and [dayListTimeGap] after it, at least
  /// [dayListTimeWidth], and at most half of a row's content where that is
  /// wider than [dayListTimeWidth], within which a label scales down.
  double _timeColumnWidthIn(double listWidth) {
    final wanted = math.max(
      dayListTimeWidth,
      _timeLabel.width.ceilToDouble() + dayListTimeGap,
    );
    if (!listWidth.isFinite) {
      return wanted;
    }
    final half = (listWidth - 2.0 * dayListGutter) / 2.0;
    return math.max(dayListTimeWidth, math.min(wanted, half));
  }

  /// The height of a gap row: [_lineRowExtent], or the height of the time
  /// it shows where that is taller.
  double get _gapRowExtent {
    return math.max(_lineRowExtent, _timeLabel.height.ceilToDouble());
  }

  @override
  void didUpdateWidget(DayList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      CalendarDates.slotMinuteChoices.contains(widget.slotMinutes),
      _slotMinutesMessage(widget.slotMinutes),
    );
    if (widget.store != oldWidget.store) {
      oldWidget.store.removeListener(_handleStore);
      widget.store.addListener(_handleStore);
      // A new store mounts no row where the rows keep their heights, so no
      // mount need ask it.
      _schedulePrefetch();
    }
    _staleAsk.listen(widget.store);
    if (widget.store.zone != _zone) {
      _takeZone();
    }
    if (widget.now != oldWidget.now) {
      oldWidget.now.removeListener(_handleNow);
      widget.now.addListener(_handleNow);
      final now = widget.now.value;
      _nowDay = CalendarDates.dateOnly(now.time);
      _today = now.today;
      if (now != _calendarNow.value) {
        _pendingNow = now;
      }
    }
    if (widget.editPolicy != oldWidget.editPolicy ||
        !setEquals(widget.createResources, oldWidget.createResources)) {
      _policyChanged = true;
    }
    if (widget.hourLabelFormat != oldWidget.hourLabelFormat) {
      _measureTimes();
    }
    if (widget.weekdays != oldWidget.weekdays) {
      _rebuildOn(_listDayOf(widget.selectedDay));
      return;
    }
    final number = CalendarDates.dayNumber(widget.selectedDay);
    if (number != CalendarDates.dayNumber(oldWidget.selectedDay) &&
        number != CalendarDates.dayNumber(_topDay)) {
      // A top day check scheduled before this build, as the tick of a
      // fling under way in this frame schedules one, runs before the
      // reveal's callback below, and would report the day the scroll
      // shows over the one selected.
      _reveals++;
      // After the frame, once the tree has laid out what this build gives
      // it.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && CalendarDates.dayNumber(widget.selectedDay) == number) {
          _reveal(_listDayOf(widget.selectedDay));
        }
      });
    }
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_handleFonts);
    widget.store.removeListener(_handleStore);
    _staleAsk.dispose();
    widget.now.removeListener(_handleNow);
    _calendarNow.dispose();
    _scroll.dispose();
    _createMark.dispose();
    super.dispose();
  }

  /// Follows [DayList.now]. A time on another day, or another today,
  /// builds the list again, which moves the marker of the current time to
  /// its day's block, names the new today and hands the rows the new value
  /// ([_askRowsAgain]); the markers follow the minutes themselves. Any
  /// other new value becomes [_calendarNow] at once, at which the rows
  /// that show an answer ask [_policy] again.
  void _handleNow() {
    if (widget.store.zone != _zone) {
      setState(_takeZone);
      return;
    }
    final now = widget.now.value;
    final day = CalendarDates.dateOnly(now.time);
    if (day != _nowDay || now.today != _today) {
      setState(() {
        _nowDay = day;
        _today = now.today;
        _pendingNow = now;
      });
      return;
    }
    if (now != _calendarNow.value) {
      _calendarNow.askAgain(now);
    }
  }

  /// Follows the store for its zone, and under booking rules for their
  /// answers: the rows read the store through their own listeners. A new
  /// zone builds the list again on the zone's clock ([_takeZone]). Where
  /// the policy holds booking rules beside the overlap rule
  /// ([CalendarEditRules.otherBookingRules]), the rows that show an answer
  /// ask again through [_calendarNow], as a rule's range can pass a gap's
  /// day, which a row's own reads of its day do not follow.
  void _handleStore() {
    if (widget.store.zone != _zone) {
      setState(_takeZone);
      return;
    }
    if (_rules.otherBookingRules.isNotEmpty) {
      _calendarNow.askAgain(_calendarNow.value);
    }
  }

  /// Takes the store's zone: makes the rows again on its clock, with the
  /// keys they had, so the tree moves each day's rows to the refiled
  /// entries as it does at any change of them; puts the top day on its
  /// date's start on the new clock, reporting nothing, so the selected day
  /// stays; takes [DayList.now] as the list's time; and marks the gap that
  /// holds an open create's start on the new clock ([_createAt]).
  void _takeZone() {
    _zone = widget.store.zone;
    _rows = _rowsOf();
    _topDay = _listDayOf(_topDay);
    final now = widget.now.value;
    _nowDay = CalendarDates.dateOnly(now.time);
    _today = now.today;
    _pendingNow = now;
    final createAt = _createAt;
    if (createAt != null) {
      _createMark.value = _gapMarkHolding(createAt);
    }
  }

  /// The mark of the gap row holding [time] on the clock of [_zone], or
  /// null where no gap of its day holds it.
  ({int day, int start})? _gapMarkHolding(DateTime time) {
    final zoned = CalendarDates.inZone(time, zone: _zone);
    final number = CalendarDates.dayNumber(zoned);
    final day = CalendarDates.dateOfDayNumber(number, zone: _zone);
    final rows = dayListRowsOf(
      day,
      widget.store.entriesOn(day),
      widget.hours,
      gaps: _showsGaps,
    );
    for (final row in rows) {
      if (row is DayListGap) {
        final minute = row.clock.minuteOf(zoned);
        if (row.unfoldedStart <= minute && minute < row.unfoldedEnd) {
          return (day: number, start: row.unfoldedStart);
        }
      }
    }
    return null;
  }

  /// The day of the rows that [day]'s date names: that date's start on the
  /// clock of [_zone], on which the rows' days start ([_rowsOf]), so a day
  /// on another clock, as a plain day over a zoned store is, names its
  /// date's row.
  DateTime _listDayOf(DateTime day) {
    return CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(day),
      zone: _zone,
    );
  }

  /// Holds the days around [day], a day of the rows ([_listDayOf]), and
  /// makes their rows.
  void _centreOn(DateTime day) {
    final number = CalendarDates.dayNumber(day);
    _first = number - dayListWindowDays;
    _last = number + dayListWindowDays;
    _rows = _rowsOf();
    _topDay = day;
  }

  /// Centres the list on [day] in a new scroll view and a new tree, which
  /// open with [day]'s header at the top. Mutates the state only, for the
  /// caller's build or setState.
  void _rebuildOn(DateTime day) {
    _centreOn(day);
    _generation++;
    _tree = null;
    final old = _scroll;
    _scroll = ScrollController(initialScrollOffset: _offsetOf(day));
    // The old scroll view lets go of it in the build that replaces it.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      old.dispose();
    });
    _landing = true;
    _scheduleLanding();
  }

  /// Lands on [_topDay] after the next frame, which lays the list out. Not
  /// at that frame's start: a callback scheduled for it can run before any
  /// layout, as the first frame's does, which runs the callbacks the first
  /// build scheduled before it lays anything out. A post-frame callback
  /// schedules no frame, so this asks for one, which [_land]'s wait for a
  /// layout needs.
  void _scheduleLanding() {
    final generation = _generation;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        _land(generation);
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Jumps [_topDay]'s header to the list's top, by the tree's own measure
  /// of the rows before it, in which a row it has not laid out takes
  /// [TreeController.defaultExtent] as it does in the tree's layout; shows
  /// the list; and after the frame that lays the jump out, reads the weeks
  /// of the days it holds built. While the list is not laid out yet, it
  /// waits for a frame that lays it out.
  void _land(int generation) {
    final tree = _tree;
    if (tree == null ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions) {
      _scheduleLanding();
      return;
    }
    final offset = tree.scrollOffsetOf(DayListHeader.headerKeyOf(_topDay));
    if (offset != null) {
      final position = _scroll.position;
      _scroll.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
    setState(() {
      _landing = false;
    });
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        _prefetchShown();
      }
    });
  }

  /// The scroll offset of [day]'s header in a tree that has measured no
  /// row, where each row before it takes [TreeController.defaultExtent].
  double _offsetOf(DateTime day) {
    final index = _rows.indexWhere((row) {
      return row is DayListHeader && row.day == day;
    });
    return math.max(index, 0) * TreeController.defaultExtent;
  }

  /// A header and a body for each day from [_first] to [_last] that
  /// [DayList.weekdays] shows, each day starting on the clock of [_zone];
  /// writes [_rowsByKey]. A day that clock skips whole has no rows: its
  /// start is an instant of the next day, whose rows they would repeat.
  List<DayListRow> _rowsOf() {
    final rows = <DayListRow>[];
    final zone = _zone;
    for (var number = _first; number <= _last; number++) {
      if (!widget.weekdays.containsDay(number)) {
        continue;
      }
      final day = CalendarDates.dateOfDayNumber(number, zone: zone);
      if (zone != null && CalendarDates.dayNumber(day) != number) {
        continue;
      }
      rows.add(DayListHeader(day));
      rows.add(DayListBody(day));
    }
    _rowsByKey = <String, DayListRow>{for (final row in rows) row.key: row};
    return rows;
  }

  /// How many items [day]'s header counts as the store holds the day, or
  /// null while the day is not read or its read failed.
  int? _countOf(DateTime day) {
    final store = widget.store;
    return store.isRead(day) && !store.readFailed(day)
        ? store.entriesOn(day).length
        : null;
  }

  /// The rows of [day]'s block as the store holds the day: a failed row
  /// while its read failed ([CalendarEntryReader.readFailed]), also a read
  /// day's whose read again after a change failed, so the list shows no
  /// item the source may no longer hold as current; otherwise its items'
  /// rows ([dayListRowsOf]) once it is read, and until then a loading row.
  List<DayListRow> _blockRowsOf(DateTime day) {
    final store = widget.store;
    if (store.readFailed(day)) {
      return <DayListRow>[DayListFailed(day)];
    }
    if (!store.isRead(day)) {
      return <DayListRow>[DayListLoading(day)];
    }
    return dayListRowsOf(
      day,
      store.entriesOn(day),
      widget.hours,
      gaps: _showsGaps,
    );
  }

  /// Whether the days' rows hold the dashed gap rows.
  bool get _showsGaps {
    return widget.editable && widget.showsGapRows;
  }

  /// Scrolls [day]'s header to the list's top, animating over the theme's
  /// motion, or at once where its duration is zero, or re-centres the list
  /// on it when it is too near or past either end of the days.
  Future<void> _reveal(DateTime day) async {
    // A reveal's scroll that takes over a drag's, or its fling, replaces
    // that scroll's activity with no end or start between them
    // ([ScrollPosition.beginActivity]), so it is no longer a drag's; and a
    // top day check scheduled before it reports nothing.
    _dragScrolling = false;
    final reveals = ++_reveals;
    final number = CalendarDates.dayNumber(day);
    final tree = _tree;
    if (tree == null ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions ||
        number < _first + _edgeDays ||
        number > _last - _edgeDays) {
      setState(() {
        _rebuildOn(day);
      });
      return;
    }
    final from = CalendarDates.dayNumber(_topDay);
    _topDay = day;
    final key = DayListHeader.headerKeyOf(day);
    final theme = _styles.theme;
    final landed = await tree.animateScrollToKey(
      key,
      scrollController: _scroll,
      duration: theme.motionDuration,
      curve: theme.motionCurve,
      extentEstimator: (key) {
        return _estimatedExtentOf(key, from);
      },
    );
    if (!landed || !mounted) {
      return;
    }
    // The tree's own landing re-derives the target from the estimates,
    // which differ from the layout for a row the scroll passed without
    // building. After that landing's post-frame callback, which the call
    // above schedules before it returns, this lands by the layout's own
    // measure, unless a drag or another reveal took over.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || reveals != _reveals || !_scroll.hasClients) {
        return;
      }
      final position = _scroll.position;
      final offset = tree.scrollOffsetOf(key);
      if (offset == null ||
          !position.hasContentDimensions ||
          position.userScrollDirection != ScrollDirection.idle) {
        return;
      }
      final target = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() > 0.5) {
        position.jumpTo(target);
      }
    });
  }

  /// The height the row [key] names will take once laid out, for a reveal
  /// from the day [from], a [CalendarDates.dayNumber], whose target the tree
  /// sums from the rows' heights. A row the tree has not laid out it takes as
  /// this. The tree lays out a row before [from], above the list's top, at
  /// [TreeController.defaultExtent] until it builds it, so that stays its
  /// height here; a row from [from] on the reveal scrolls through, and the
  /// tree lays it out at its own height, which this predicts from what the
  /// row shows.
  double _estimatedExtentOf(String key, int from) {
    final row = _rowsByKey[key];
    if (row == null || CalendarDates.dayNumber(row.day) < from) {
      return TreeController.defaultExtent;
    }
    switch (row) {
      case DayListHeader():
        return _headerExtent;
      case DayListBody(:final day):
        var extent = 0.0;
        for (final shown in _blockRowsOf(day)) {
          extent += _blockRowExtent(shown);
        }
        return extent;
      default:
        return TreeController.defaultExtent;
    }
  }

  /// The height of a header: its padding and one line of its title.
  static const double _headerExtent = 16.0 + 19.0 + 12.0;

  /// The predicted height of [row] in a day's block, its padding included:
  /// for an item, the taller of its card (as [DayList.cardExtentOf]
  /// answers, or [defaultCalendarCardExtent] where it is null, and a strip
  /// [calendarCardStripExtent] tall for each end it has outside the
  /// hours) and its time column (a line and the duration chip); a banner's
  /// padding and arrow; a failed row, 48 tall, the least the list gives
  /// its builder; or a dashed or loading row, 24 tall.
  double _blockRowExtent(DayListRow row) {
    const padding = _rowGap;
    final hours = widget.hours;
    switch (row) {
      case DayListEntry<T>(
        :final entry,
        :final start,
        :final end,
        :final allDay,
      ):
        final cardExtentOf = widget.cardExtentOf;
        final strips = allDay
            ? 0.0
            : (start < hours.start ? calendarCardStripExtent : 0.0) +
                  (end > hours.end ? calendarCardStripExtent : 0.0);
        final card =
            (cardExtentOf == null
                ? defaultCalendarCardExtent(_styles.theme)
                : cardExtentOf(entry)) +
            strips;
        const times = 16.0 + 6.0 + 17.0;
        return math.max(card, times) + padding;
      case DayListHidden():
        return 5.0 + 16.0 + 5.0 + padding;
      case DayListFailed():
        return _failedRowExtent + padding;
      case DayListGap():
        return _gapRowExtent + padding;
      default:
        return _lineRowExtent + padding;
    }
  }

  /// The height of a loading row and of a dashed row.
  static const double _lineRowExtent = 24.0;

  /// The least height of a failed row, which its builder may fill.
  static const double _failedRowExtent = 48.0;

  /// Reports a new top day while a drag, or the fling after it, scrolls
  /// the list, and reads the days near those it shows once it rests, after
  /// the frame ([_schedulePrefetch]). A scroll that reveals a day reports
  /// none.
  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0) {
      return false;
    }
    if (notification is ScrollStartNotification) {
      _dragScrolling = notification.dragDetails != null;
    } else if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails != null) {
        _dragScrolling = true;
      }
      if (_dragScrolling) {
        _scheduleTopDayCheck();
      }
    } else if (notification is ScrollEndNotification) {
      if (_dragScrolling) {
        _scheduleTopDayCheck();
      }
      _dragScrolling = false;
      _schedulePrefetch();
    }
    return false;
  }

  /// Looks for a new top day after the frame that lays the rows out at
  /// the scroll's new offset, unless a reveal starts first, and reports
  /// one it finds.
  void _scheduleTopDayCheck() {
    if (_topDayCheckScheduled) {
      return;
    }
    _topDayCheckScheduled = true;
    final reveals = _reveals;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _topDayCheckScheduled = false;
      if (!mounted || reveals != _reveals) {
        return;
      }
      final day = _dayAtTop();
      if (day == null || day == _topDay) {
        return;
      }
      _topDay = day;
      _reportTopDay(day);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Reports [day] as the new top day, and grows or re-centres the list
  /// when it lies near either end of the list's days.
  void _reportTopDay(DateTime day) {
    widget.onTopDay(day);
    final number = CalendarDates.dayNumber(day);
    if (number > _last - _edgeDays) {
      setState(() {
        _last += dayListWindowDays;
        _rows = _rowsOf();
      });
    } else if (number < _first + _edgeDays) {
      setState(() {
        _rebuildOn(day);
      });
    }
  }

  /// The day of the row that reaches [_probe] below the list's top, or
  /// null when no mounted row does.
  DateTime? _dayAtTop() {
    final list = context.findRenderObject();
    if (list is! RenderBox || !list.hasSize) {
      return null;
    }
    for (final marker in _markers) {
      final box = marker.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) {
        continue;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: list).dy;
      if (top <= _probe && top + box.size.height > _probe) {
        return marker.widget.day;
      }
    }
    return null;
  }

  /// After the frame, reads the weeks of the days the list holds built,
  /// once however many rows mount, scrolls end and stores are given in it,
  /// and asks for that frame where none is under way. A row can mount with
  /// no scroll to end, as when the tree corrects its offset for a height it
  /// measured, and a scroll can end during layout, as
  /// [BallisticScrollActivity.applyNewDimensions] ends one where the
  /// physics gives it no new simulation, when the store must not notify.
  void _schedulePrefetch() {
    if (_prefetchScheduled) {
      return;
    }
    _prefetchScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _prefetchScheduled = false;
      if (mounted) {
        _prefetchShown();
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// The weeks of the mounted rows' days, from the first day of the
  /// earliest to the last day of the latest, as [CalendarDates.dayNumber]s;
  /// null while no row is mounted.
  ({int first, int last})? _mountedWeeks() {
    int? first;
    int? last;
    for (final marker in _markers) {
      final number = CalendarDates.dayNumber(marker.widget.day);
      first = first == null ? number : math.min(first, number);
      last = last == null ? number : math.max(last, number);
    }
    if (first == null || last == null) {
      return null;
    }
    final weekdays = widget.weekdays;
    return (
      first: weekdays.weekStartOfDay(first),
      last: weekdays.weekStartOfDay(last) + DateTime.daysPerWeek - 1,
    );
  }

  /// Reads the unread days of [_mountedWeeks], as the week strip reads the
  /// weeks of the days it shows.
  void _prefetchShown() {
    final weeks = _mountedWeeks();
    if (weeks == null) {
      return;
    }
    widget.store.prefetch(
      CalendarDates.dateOfDayNumber(weeks.first),
      CalendarDates.dateOfDayNumber(weeks.last),
    );
  }

  /// A failed row's retry: one [CalendarEntryReader.retry] of
  /// [_mountedWeeks], and of the range the reader shows where it shows
  /// one, as a store does, which ends their days' failed marks, so the
  /// rows of those days show loading at once, and reads their unread days;
  /// with no row mounted, of the range the reader shows alone.
  void _retry() {
    final weeks = _mountedWeeks();
    if (weeks == null) {
      widget.store.retry();
      return;
    }
    widget.store.retry(
      CalendarDates.dateOfDayNumber(weeks.first),
      CalendarDates.dateOfDayNumber(weeks.last),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_fontsChanged) {
      _fontsChanged = false;
      _measureTimes();
      _treeMadeFor = null;
    }
    var tree = _treeWidget;
    final fresh = tree == null || !_treeStands();
    if (fresh) {
      tree = _treeWidget = _buildTree();
      _treeMadeFor = widget;
      _treeRows = _rows;
      _treeNowDay = _nowDay;
      _treeToday = _today;
    }
    _askRowsAgain(fresh: fresh);
    final Widget list = NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: CustomScrollView(
        key: ValueKey<int>(_generation),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[tree],
      ),
    );
    return Opacity(
      opacity: _landing ? 0.0 : 1.0,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return _TimeColumn(
            width: _timeColumnWidthIn(constraints.maxWidth),
            child: list,
          );
        },
      ),
    );
  }

  /// Whether [_treeWidget] still stands: whether nothing its rows read,
  /// past their day in the store, the policy and the time, which reach
  /// them through their own listeners, has changed since a build made it.
  /// The store, the clock and the builders compare by identity, since a
  /// builder `==` to the last, as a tear-off of the same method is, can
  /// read what changed; the rest by `==`.
  bool _treeStands() {
    final made = _treeMadeFor;
    if (made == null) {
      return false;
    }
    final current = widget;
    return identical(_treeRows, _rows) &&
        _treeNowDay == _nowDay &&
        _treeToday == _today &&
        identical(made.store, current.store) &&
        identical(made.now, current.now) &&
        identical(made.cardBuilder, current.cardBuilder) &&
        identical(made.addButtonBuilder, current.addButtonBuilder) &&
        identical(made.loadingBuilder, current.loadingBuilder) &&
        identical(made.failureBuilder, current.failureBuilder) &&
        made.hourLabelFormat == current.hourLabelFormat &&
        made.hours == current.hours &&
        made.slotMinutes == current.slotMinutes &&
        made.editable == current.editable &&
        made.showsGapRows == current.showsGapRows;
  }

  /// Hands the rows the time and the policy a build took: silently where
  /// the build made a new tree, whose rows each read them as they build
  /// again, and otherwise through [_calendarNow], whose rows ask again.
  void _askRowsAgain({required bool fresh}) {
    final pending = _pendingNow;
    if (pending == null && !_policyChanged) {
      return;
    }
    _pendingNow = null;
    _policyChanged = false;
    final now = pending ?? _calendarNow.value;
    if (fresh) {
      _calendarNow.take(now);
    } else {
      _calendarNow.askAgain(now);
    }
  }

  /// The tree of the days' headers and bodies.
  Widget _buildTree() {
    // Each row takes the list's whole width and keeps its content
    // [dayListGutter] in from either side, so a header's background and
    // the marker of the current time reach the list's edges.
    return SyncedSliverTree<String, DayListRow>.flat(
      items: _rows,
      keyOf: (row) {
        return row.key;
      },
      parentOf: (row) {
        return row is DayListHeader ? null : DayListHeader.headerKeyOf(row.day);
      },
      maxStickyDepth: 1,
      animationStyle: _styles.treeStyle,
      onControllerCreated: (controller) {
        _tree = controller;
      },
      itemBuilder: (context, node) {
        final row = node.item;
        return _DayMarker(
          day: row.day,
          markers: _markers,
          onMount: _schedulePrefetch,
          child: _buildRow(row),
        );
      },
    );
  }

  /// The row of [row], a header or a body, which reads its day from the
  /// store as it builds and builds again where a change the store notifies
  /// changes what it shows of the day.
  Widget _buildRow(DayListRow row) {
    switch (row) {
      case DayListHeader(:final day):
        return AnswerBuilder<int?>(
          listenables: <Listenable>[widget.store],
          answer: () {
            return _countOf(day);
          },
          builder: (context, count, child) {
            return _buildHeader(day, count);
          },
        );
      case DayListBody(:final day):
        final zone = _zone;
        return AnswerBuilder<List<DayListRow>>(
          listenables: <Listenable>[widget.store],
          answer: () {
            return _blockRowsOf(_dayOnClock(day, zone));
          },
          equals: listEquals,
          builder: (context, rows, child) {
            return _buildBody(_dayOnClock(day, zone), rows);
          },
        );
      default:
        throw ArgumentError.value(row, "row", "not a row of the tree");
    }
  }

  /// [day], the start of a row's date on the clock of [zone], on the clock
  /// the list holds: [day] itself while the list holds [zone], and the
  /// start of the same date on the list's clock once it took another
  /// ([_takeZone]). A store notify that brings a new zone runs each body's
  /// answer before the tree hands the body its row of the new clock, and
  /// the store's entries are then on the new clock.
  DateTime _dayOnClock(DateTime day, Location? zone) {
    if (identical(zone, _zone)) {
      return day;
    }
    return CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(day),
      zone: _zone,
    );
  }

  /// The block of [day]'s [rows], over which, on the day [DayList.now]
  /// reads, lies the marker of the current time.
  Widget _buildBody(DateTime day, List<DayListRow> rows) {
    if (day != _nowDay) {
      return _AnimatedRows(rows: rows, builder: _buildDayRow);
    }
    final clock = DayListClock.of(day);
    final spans = _NowSpan.spansOf(rows, widget.hours, clock);
    return _AnimatedRows(
      rows: rows,
      builder: _buildDayRow,
      overlayOf: (row) {
        final span = spans[row.key];
        if (span == null) {
          return null;
        }
        return _NowMarker(
          now: widget.now,
          span: span,
          clock: clock,
          hours: widget.hours,
          format: widget.hourLabelFormat,
        );
      },
    );
  }

  /// The slot the add of [gap] takes: the first free one in it from the
  /// policy's earliest start on its day, or null where none is. A free slot
  /// whose times the clock reads must fit the gap, so a gap shorter than a
  /// slot, as entries off the slot grid can leave, or one the clock skips,
  /// offers no add. [CalendarEditRules.firstSlot] reads the clock's minutes
  /// in one pass, so a gap across the instant the second pass starts
  /// ([DayListClock.fold]) asks it about the part before that instant, and
  /// where that part has none, about the part after it. Each search books
  /// [DayList.createResources] and reads the store as `booked` at
  /// [_calendarNow], so under [CalendarEditPolicy.refusesOverlapsByResource]
  /// only entries booked on those resources hold a slot, and the policy's
  /// booking rules are asked of each slot it would take.
  ({DateTime start, DateTime end})? _gapAddOf(DayListGap gap) {
    final rules = _rules;
    final day = gap.day;
    final now = _calendarNow.value;
    final resources = widget.createResources;
    final store = widget.store;
    final earliest = rules.earliestStartOn(day, now);
    final shown = widget.store.entriesOn(day).map((shown) {
      return shown.entry;
    });
    final clock = gap.clock;
    final fold = clock.fold;
    if (fold == null) {
      return rules.firstSlot(
        earliest,
        clearOf: shown,
        from: gap.unfoldedStart,
        until: gap.unfoldedEnd,
        resources: resources,
        booked: store,
        now: now,
      );
    }
    final first = earliest.earliest;
    if (gap.unfoldedStart < clock.foldMinute &&
        (first == null || first.isBefore(fold))) {
      final slot = rules.firstSlot(
        earliest,
        clearOf: shown,
        from: gap.unfoldedStart,
        until: math.min(gap.unfoldedEnd, clock.foldMinute),
        resources: resources,
        booked: store,
        now: now,
      );
      if (slot != null) {
        return slot;
      }
    }
    if (gap.unfoldedEnd <= clock.foldMinute) {
      return null;
    }
    // An occurrence at the fold or after it reads the stretch's times in
    // their second pass ([CalendarEarliestStart.occurrence]).
    return rules.firstSlot(
      CalendarEarliestStart(
        day,
        first == null || !first.isBefore(fold) ? first : fold,
      ),
      clearOf: shown,
      from: math.max(gap.unfoldedStart, clock.foldMinute) - clock.repeated,
      until: gap.unfoldedEnd - clock.repeated,
      resources: resources,
      booked: store,
      now: now,
    );
  }

  /// The dashed row of [gap], whose add takes [add]. Where the policy
  /// holds booking rules, a press asks them about [add] again
  /// ([CalendarEditRules.bookingAnswerOf]), booking
  /// [DayList.createResources] and reading the store: where they refuse it
  /// it reports their refusal through [DayList.onCreateRefused]
  /// ([createRefusalOf]), testing the entries the store shows on the day,
  /// and otherwise reports the create with their warnings. A throw of
  /// their answer goes through, as a build's does.
  Widget _buildGap(DayListGap gap, ({DateTime start, DateTime end})? add) {
    final day = gap.day;
    final start = gap.start;
    final addMinute = add == null
        ? start
        : CalendarDates.wallMinuteOf(add.start) -
              CalendarDates.dayNumber(day) * CalendarDates.minutesPerDay;
    final mark = (day: CalendarDates.dayNumber(day), start: gap.unfoldedStart);
    return _buildDashed(
      key: dayListGapKey(day, start, later: gap.later),
      mark: mark,
      label: _strings.formatTime(start, widget.hourLabelFormat),
      day: day,
      addMinute: addMinute,
      addLabel: _strings.addEntryAt(
        _strings.formatTime(addMinute, widget.hourLabelFormat),
      ),
      onAdd: add == null
          ? null
          : (globalRect) {
              final resources = widget.createResources;
              final rules = _rules;
              var warnings = const <CalendarScheduleWarning>[];
              if (rules.otherBookingRules.isNotEmpty) {
                final answer = rules.bookingAnswerOf(
                  CalendarOverlapCandidate<T>(
                    start: add.start,
                    end: add.end,
                    resources: resources,
                  ),
                  widget.store,
                  _calendarNow.value,
                  withOverlapRule: false,
                );
                if (answer.refuses) {
                  widget.onCreateRefused?.call(
                    createRefusalOf(
                      rules,
                      day,
                      CalendarCreateRange(start: add.start, end: add.end),
                      _calendarNow.value,
                      resources: resources,
                      booked: widget.store,
                      others: widget.store.entriesOn(day).map((shown) {
                        return shown.entry;
                      }),
                    ),
                  );
                  return;
                }
                warnings = answer.warnings;
              }
              final create = ++_createCount;
              _createMark.value = mark;
              _createAt = add.start;
              Future<void>.sync(() {
                return widget.onCreateRange(
                  CalendarCreateDetails(
                    range: CalendarCreateRange(start: add.start, end: add.end),
                    globalRect: globalRect,
                    userChoseLength: false,
                    resources: resources,
                    warnings: warnings,
                  ),
                );
              }).whenComplete(() {
                // After dispose the notifier takes no write.
                if (mounted && create == _createCount) {
                  _createMark.value = null;
                  _createAt = null;
                }
              });
            },
    );
  }

  /// One row of a day's block.
  Widget _buildDayRow(DayListRow row) {
    switch (row) {
      case DayListHeader():
      case DayListBody():
        throw ArgumentError.value(row, "row", "not a row of a block");
      case DayListEntry<T>():
        return _padded(_buildEntryRow(row));
      case DayListEntry():
        throw ArgumentError.value(row, "row", "an item of another payload");
      case DayListGap():
        // Built again at a new minute only where the slot its add takes
        // moves.
        return _padded(
          AnswerBuilder<({DateTime start, DateTime end})?>(
            listenables: <Listenable>[_calendarNow],
            answer: () {
              return _gapAddOf(row);
            },
            builder: (context, add, child) {
              return _buildGap(row, add);
            },
          ),
        );
      case DayListHidden(:final day, :final count, :final above):
        return _padded(_buildHidden(day, count, above: above));
      case DayListLoading(:final day):
        final loading = widget.loadingBuilder ?? defaultCalendarLoadingBuilder;
        return _padded(
          SizedBox(
            key: dayListLoadingKey(day),
            height: _lineRowExtent,
            child: Builder(
              builder: (context) {
                return loading(
                  context,
                  CalendarLoadingState(
                    site: CalendarStateSite.dayRow,
                    first: day,
                    last: day,
                  ),
                );
              },
            ),
          ),
        );
      case DayListFailed(:final day):
        final failure = widget.failureBuilder ?? defaultCalendarFailureBuilder;
        return _padded(
          ConstrainedBox(
            key: dayListFailedKey(day),
            constraints: const BoxConstraints(minHeight: _failedRowExtent),
            // Built again where the store's error for the day changes, which
            // the day's body does not hold.
            child: AnswerBuilder<Object?>(
              listenables: <Listenable>[widget.store],
              answer: () {
                return widget.store.loadErrorOf(day, day);
              },
              builder: (context, error, child) {
                return failure(
                  context,
                  CalendarFailureState(
                    site: CalendarStateSite.dayRow,
                    first: day,
                    last: day,
                    error: error,
                    retry: _retry,
                  ),
                );
              },
            ),
          ),
        );
    }
  }

  Widget _padded(Widget child) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        dayListGutter,
        0.0,
        dayListGutter,
        _rowGap,
      ),
      child: child,
    );
  }

  /// [day]'s title and the [count] of items it shows, none while the day
  /// is not read, on the background colour, so the rows scrolling under it
  /// while it sticks stay hidden. A day read to hold no items has both in
  /// their own styles, muted, on a line as tall as a busy day's title
  /// takes, so its header is as tall.
  Widget _buildHeader(DateTime day, int? count) {
    final empty = count == 0;
    final styles = _styles;
    return ColoredBox(
      key: dayListHeaderKey(day),
      color: styles.theme.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          dayListGutter,
          16.0,
          dayListGutter,
          12.0,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _strings.dayTitle(day, _today),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                strutStyle: empty
                    ? StrutStyle.fromTextStyle(
                        DefaultTextStyle.of(context).style.merge(styles.title),
                        forceStrutHeight: true,
                      )
                    : null,
                style: empty ? styles.emptyTitle : styles.title,
              ),
            ),
            if (count != null)
              Text(
                _strings.entryCount(count),
                style: empty ? styles.emptyCount : styles.count,
              ),
          ],
        ),
      ),
    );
  }

  /// A card's Edit of [id]: reports the stored entry through
  /// [DayList.onEditRequest], or nothing where there is none.
  void _requestEdit(String id) {
    final entry = widget.store.storedEntry(id);
    if (entry != null) {
      widget.onEditRequest(CalendarEditRequestDetails<T>(entry: entry));
    }
  }

  /// A card's Delete of [id]: reports the stored entry through
  /// [DayList.onDeleteRequest], or nothing where there is none.
  void _requestDelete(String id) {
    final entry = widget.store.storedEntry(id);
    if (entry != null) {
      widget.onDeleteRequest(CalendarDeleteRequestDetails<T>(entry: entry));
    }
  }

  /// The time column and the card's slot of [row]'s piece of its entry.
  /// For an entry wholly on the row's day the column shows the later of
  /// its start and the hours', and for a piece of an entry over more than
  /// one day the piece's range, its two ends joined by "-" and scaled down
  /// to fit the column, so a middle day reads 00:00-24:00; under either,
  /// the piece's length, from the entry's start or the day's to its end or
  /// the next day's start, on a chip behind an hourglass, scaled down where
  /// the chip would not fit. An all-day row shows
  /// [CalendarLocalizations.allDay] and no chip. The card of a piece that
  /// starts before the hours is handed the piece's start, for a strip
  /// across its top, and that of one that ends after them its end, for a
  /// strip across its bottom. A row leaving for a banner, whose piece has
  /// no minute inside the hours, shows the piece's own start and is handed
  /// neither.
  Widget _buildEntryRow(DayListEntry<T> row) {
    final entry = row.entry;
    final calendarEntry = entry.entry;
    final hours = widget.hours;
    final allDay = row.allDay;
    var start = math.max(row.start, hours.start);
    final inside = !allDay && math.min(row.end, hours.end) > start;
    if (!inside) {
      start = row.start;
    }
    final String time;
    if (allDay) {
      time = _strings.allDay;
    } else if (row.first && row.last) {
      time = _strings.formatTime(start, widget.hourLabelFormat);
    } else {
      time = _strings.formatTimeRange(
        row.start,
        row.end,
        widget.hourLabelFormat,
      );
    }
    final pieceStart = row.first ? calendarEntry.start : row.day;
    final pieceEnd = row.last
        ? calendarEntry.end
        : CalendarDates.addDays(row.day, 1);
    final editable = widget.editable;
    final styles = _styles;
    return Row(
      children: <Widget>[
        _TimeCell(
          key: dayListTimeKey(entry.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(time, maxLines: 1, style: styles.time),
              ),
              if (!allDay) ...<Widget>[
                const SizedBox(height: 6.0),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DecoratedBox(
                    key: dayListDurationKey(entry.id),
                    decoration: styles.durationChip,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7.0,
                        vertical: 2.0,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          styles.durationIcon,
                          const SizedBox(width: 2.0),
                          Text(
                            _strings.duration(
                              pieceEnd.difference(pieceStart).inMinutes,
                            ),
                            style: styles.durationLabel,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          // Built again at a new minute only where the card gains or loses
          // its Edit or its Delete; where not editable it asks nothing.
          child: AnswerBuilder<({bool edits, bool deletes})>(
            listenables: editable
                ? <Listenable>[_calendarNow]
                : const <Listenable>[],
            answer: () {
              if (!editable) {
                return (edits: false, deletes: false);
              }
              final now = _calendarNow.value;
              return (
                edits: _policy.mayEdit(calendarEntry, now),
                deletes: _policy.mayDelete(calendarEntry, now),
              );
            },
            builder: (context, answers, child) {
              return _CardSlot<T>(
                key: entryCardKey(entry.id),
                entry: entry,
                builder: widget.cardBuilder ?? defaultCalendarCardBuilder<T>,
                startsAt: inside && row.start < hours.start
                    ? _strings.formatTime(row.start, widget.hourLabelFormat)
                    : null,
                endsAt: inside && row.end > hours.end
                    ? _strings.formatTime(row.end, widget.hourLabelFormat)
                    : null,
                onEdit: answers.edits
                    ? () {
                        _requestEdit(entry.id);
                      }
                    : null,
                onDelete: answers.deletes
                    ? () {
                        _requestDelete(entry.id);
                      }
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }

  /// A soft yellow banner across the row's width that counts the [count]
  /// items of [day] wholly before the hours, under an arrow pointing up,
  /// or wholly after them when [above] is false, under one pointing down,
  /// in the timed grid's style for its rows outside the hours.
  Widget _buildHidden(DateTime day, int count, {required bool above}) {
    final minute = above ? widget.hours.start : widget.hours.end;
    final time = _strings.formatTime(minute, widget.hourLabelFormat);
    final styles = _styles;
    return Semantics(
      container: true,
      label: _strings.hiddenRow(day, count, time, above: above),
      excludeSemantics: true,
      child: Row(
        key: dayListHiddenKey(day, above: above),
        children: <Widget>[
          Expanded(
            child: DecoratedBox(
              decoration: styles.banner,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8.0,
                  vertical: 5.0,
                ),
                child: Row(
                  children: <Widget>[
                    above ? styles.beforeIcon : styles.afterIcon,
                    const SizedBox(width: 4.0),
                    Expanded(
                      child: Text(
                        above
                            ? _strings.moreEntriesBefore(count, time)
                            : _strings.moreEntriesAfter(count, time),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: styles.bannerLabel,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// [label] at the end of the time column, a dashed line across the
  /// cards' width, and at its end a [dayListAddButtonSize] square, which a
  /// screen reader hears as [addLabel], holding what the add button builder
  /// draws for a press that adds an item at [addMinute] on [day] through
  /// [onAdd], given the row's rect in global logical pixels at the press,
  /// or the square's room where [onAdd] is null. The row draws the create
  /// mark while [_createMark] holds [mark], and only that answer builds it
  /// again.
  Widget _buildDashed({
    required Key key,
    required ({int day, int start}) mark,
    required String label,
    required DateTime day,
    required int addMinute,
    required String addLabel,
    required ValueChanged<Rect>? onAdd,
  }) {
    return Builder(
      builder: (rowContext) {
        return SizedBox(
          key: key,
          height: _gapRowExtent,
          child: AnswerBuilder<bool>(
            listenables: <Listenable>[_createMark],
            answer: () {
              return _createMark.value == mark;
            },
            builder: (context, marked, row) {
              return DecoratedBox(
                decoration: marked ? _styles.createMark : const BoxDecoration(),
                child: row,
              );
            },
            child: Row(
              children: <Widget>[
                _TimeCell(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: _styles.gapTime),
                  ),
                ),
                _styles.dashedLine,
                const SizedBox(width: 8.0),
                if (onAdd == null)
                  const SizedBox(width: dayListAddButtonSize)
                else
                  Semantics(
                    container: true,
                    label: addLabel,
                    child: SizedBox.square(
                      dimension: dayListAddButtonSize,
                      child: Builder(
                        builder: (context) {
                          final add =
                              widget.addButtonBuilder ??
                              defaultCalendarAddButtonBuilder;
                          return add(
                            context,
                            CalendarAddButtonDetails(
                              day: day,
                              startMinute: addMinute,
                              onPressed: () {
                                // The builder's render object is the keyed
                                // row's box, its first descendant's.
                                final box =
                                    rowContext.findRenderObject()! as RenderBox;
                                onAdd(
                                  globalRectOf(box, Offset.zero & box.size),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// [rows] one under another, each built by [builder]: a row the first
/// build holds shows at once, and a row a later build adds grows in and
/// fades in, while one it drops fades out and shrinks away where it was,
/// each over the [CalendarTheme]'s motion as it is when the row starts to
/// move, or at once where its duration is zero. A row a later build moves
/// does both: it leaves where it was and comes in where it goes. The rows that stay in place are the most that keep their order,
/// so a move of one row moves that row alone. Where [overlayOf] is given,
/// what it builds for a row that is not leaving lies over the row, at its
/// size and free to paint past it.
class _AnimatedRows extends StatefulWidget {
  const _AnimatedRows({
    required this.rows,
    required this.builder,
    this.overlayOf,
  });

  final List<DayListRow> rows;
  final Widget Function(DayListRow row) builder;
  final Widget? Function(DayListRow row)? overlayOf;

  @override
  State<_AnimatedRows> createState() {
    return _AnimatedRowsState();
  }
}

/// A row [_AnimatedRows] shows, and the animation that grows it in or
/// shrinks it away.
class _Shown {
  _Shown(this.row, this.controller, Curve motion)
    : curve = CurvedAnimation(parent: controller, curve: motion);

  DayListRow row;
  final AnimationController controller;
  final CurvedAnimation curve;

  /// Whether the row is leaving, shrinking to nothing.
  bool leaving = false;

  void dispose() {
    curve.dispose();
    controller.dispose();
  }
}

class _AnimatedRowsState extends State<_AnimatedRows>
    with TickerProviderStateMixin {
  /// The rows shown, leaving ones included, in the order they show.
  final List<_Shown> _shown = <_Shown>[];

  /// What a row's motion is read from when it starts.
  late _ListStyles _styles;

  /// Whether the first rows are made, which [_styles] must be read for
  /// first.
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _styles = _ListStyles.of(context);
    if (!_started) {
      _started = true;
      for (final row in widget.rows) {
        _shown.add(_shownOf(row, from: 1.0));
      }
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _styles = _ListStyles.of(context);
  }

  @override
  void didUpdateWidget(_AnimatedRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A frame that brings a new theme with new rows calls this before the
    // rebuild that calls didChangeDependencies, so the rows started below
    // read the theme here.
    _styles = _ListStyles.of(context);
    if (identical(widget.rows, oldWidget.rows)) {
      return;
    }
    // Where each row not leaving shows now, by key.
    final present = <String, int>{};
    for (var i = 0; i < _shown.length; i++) {
      if (!_shown[i].leaving) {
        present[_shown[i].row.key] = i;
      }
    }
    final staying = _longestIncreasing(<int>[
      for (final row in widget.rows) ?present[row.key],
    ]);
    final next = <_Shown>[];
    final kept = <_Shown>{};
    for (final row in widget.rows) {
      final index = present[row.key];
      if (index != null && staying.contains(index)) {
        final shown = _shown[index]..row = row;
        kept.add(shown);
        next.add(shown);
      } else {
        final shown = _shownOf(row, from: 0.0);
        _run(shown, forward: true);
        next.add(shown);
      }
    }
    // Every other row leaves where it was, after the row it followed, or
    // first.
    for (var i = 0; i < _shown.length; i++) {
      final shown = _shown[i];
      if (kept.contains(shown)) {
        continue;
      }
      if (!shown.leaving) {
        shown.leaving = true;
        _run(shown, forward: false).whenComplete(() {
          _dropLeft(shown);
        });
      }
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final index = next.indexOf(_shown[j]);
        if (index >= 0) {
          at = index + 1;
          break;
        }
      }
      next.insert(at, shown);
    }
    _shown
      ..clear()
      ..addAll(next);
  }

  /// The values of the longest run of [values], in their order, that
  /// rises throughout.
  static Set<int> _longestIncreasing(List<int> values) {
    if (values.isEmpty) {
      return <int>{};
    }
    final length = List<int>.filled(values.length, 1);
    final previous = List<int>.filled(values.length, -1);
    var best = 0;
    for (var i = 0; i < values.length; i++) {
      for (var j = 0; j < i; j++) {
        if (values[j] < values[i] && length[j] + 1 > length[i]) {
          length[i] = length[j] + 1;
          previous[i] = j;
        }
      }
      if (length[i] > length[best]) {
        best = i;
      }
    }
    final run = <int>{};
    for (var i = best; i >= 0; i = previous[i]) {
      run.add(values[i]);
    }
    return run;
  }

  _Shown _shownOf(DayListRow row, {required double from}) {
    final theme = _styles.theme;
    return _Shown(
      row,
      AnimationController(
        vsync: this,
        duration: theme.motionDuration,
        value: from,
      ),
      theme.motionCurve,
    );
  }

  /// Grows [shown] in, or shrinks it away where not [forward], on the
  /// theme's motion as it is now.
  TickerFuture _run(_Shown shown, {required bool forward}) {
    final theme = _styles.theme;
    shown.controller.duration = theme.motionDuration;
    shown.curve.curve = theme.motionCurve;
    return forward ? shown.controller.forward() : shown.controller.reverse();
  }

  /// Drops [shown] once it has shrunk away.
  void _dropLeft(_Shown shown) {
    if (!mounted || !_shown.contains(shown)) {
      return;
    }
    setState(() {
      _shown.remove(shown);
    });
    shown.dispose();
  }

  @override
  void dispose() {
    for (final shown in _shown) {
      shown.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overlayOf = widget.overlayOf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final shown in _shown)
          if (overlayOf == null)
            _buildShown(shown)
          else
            // Over every row alike, an overlay or none, so a row the
            // overlay moves to or from keeps its subtree.
            Stack(
              key: ObjectKey(shown),
              clipBehavior: Clip.none,
              children: <Widget>[
                _buildShown(shown),
                if (!shown.leaving)
                  if (overlayOf(shown.row) case final overlay?)
                    Positioned.fill(child: overlay),
              ],
            ),
      ],
    );
  }

  Widget _buildShown(_Shown shown) {
    return SizeTransition(
      // By instance: a row that moves shows twice while it leaves one
      // place and comes in at the other.
      key: ObjectKey(shown),
      sizeFactor: shown.curve,
      alignment: Alignment.topLeft,
      child: FadeTransition(
        opacity: shown.curve,
        child: widget.builder(shown.row),
      ),
    );
  }
}

/// The space under each row of a day's block, in whose middle the marker
/// of the current time lies between two rows.
const double _rowGap = 12.0;

/// Where on its row the marker of the current time lies.
enum _NowSide {
  /// Across the row's content, which is an item running at the time.
  across,

  /// In the gap under the row.
  below,

  /// In the gap above the row, the block's first.
  above,
}

/// The unfolded minutes ([DayListClock]), from [from] up to [until], for
/// which a row of a day's block holds the marker of the current time, the
/// [piece]'s unfolded minutes inside the hours where the row is one, with
/// whether it runs on [before] or [after] them, and whether the row is the
/// block's [first], which also holds the marker for the minutes before
/// [from].
@immutable
class _NowSpan {
  const _NowSpan({
    required this.from,
    required this.until,
    required this.first,
    required this.piece,
  });

  final int from;
  final int until;
  final bool first;
  final ({int start, int end, bool before, bool after})? piece;

  /// The span of each of a day's [rows] in [hours] by key, in the unfolded
  /// minutes of the day's [clock]: each row holds the marker from its start
  /// to the next row's, the last one on past the end of the day. A banner
  /// of the pieces before the hours starts before any minute, and one of
  /// those after them after every minute. Only rows with a start take part,
  /// which an all-day row has not.
  static Map<String, _NowSpan> spansOf(
    List<DayListRow> rows,
    CalendarDayHours hours,
    DayListClock clock,
  ) {
    final runs = clock.hoursRunsOf(hours);
    final hoursStart = runs.first.start;
    final hoursEnd = runs.last.end;
    final past = clock.endMinute + 1;
    final starts = <(DayListRow, int)>[];
    for (final row in rows) {
      final start = switch (row) {
        DayListHidden(above: true) => -1,
        DayListHidden(above: false) => past,
        DayListEntry(allDay: true) => null,
        DayListEntry(:final entry) => clock.startOf(entry.entry.start),
        DayListGap(:final unfoldedStart) => unfoldedStart,
        _ => null,
      };
      if (start != null) {
        starts.add((row, start));
      }
    }
    return <String, _NowSpan>{
      for (var i = 0; i < starts.length; i++)
        starts[i].$1.key: _NowSpan(
          from: starts[i].$2,
          until: i + 1 < starts.length ? starts[i + 1].$2 : past,
          first: i == 0,
          piece: switch (starts[i].$1) {
            DayListEntry(:final entry, :final start, :final end) => (
              start: math.max(starts[i].$2, hoursStart),
              end: math.min(clock.endOf(entry.entry.end), hoursEnd),
              before: start < hours.start,
              after: end > hours.end,
            ),
            _ => null,
          },
        ),
    };
  }

  /// Where on its row the marker of [minute] lies, and for [_NowSide.across]
  /// the share of the item's minutes inside the hours that has run, all of
  /// it at their end for an item that runs on after them; null where
  /// another row holds it.
  ({_NowSide side, double fraction})? placeOf(int minute) {
    if (minute < from) {
      return first ? (side: _NowSide.above, fraction: 0.0) : null;
    }
    if (minute >= until) {
      return null;
    }
    final piece = this.piece;
    if (piece != null &&
        (minute < piece.end || (piece.after && minute == piece.end))) {
      return (
        side: _NowSide.across,
        fraction: (minute - piece.start) / (piece.end - piece.start),
      );
    }
    return (side: _NowSide.below, fraction: 0.0);
  }

  @override
  bool operator ==(Object other) {
    return other is _NowSpan &&
        other.from == from &&
        other.until == until &&
        other.first == first &&
        other.piece == piece;
  }

  @override
  int get hashCode {
    return Object.hash(from, until, first, piece);
  }
}

/// The marker of [now] over a row of its day's block, where the row's
/// [span] holds its unfolded minute on the day's [clock] and the [hours]
/// hold the minute its clock reads, the end of the hours included as the
/// timed grid includes it; nothing otherwise. It follows [now] itself,
/// takes no pointer and is not heard.
class _NowMarker extends StatelessWidget {
  const _NowMarker({
    required this.now,
    required this.span,
    required this.clock,
    required this.hours,
    required this.format,
  });

  final ValueListenable<CalendarNow> now;
  final _NowSpan span;
  final DayListClock clock;
  final CalendarDayHours hours;
  final CalendarHourLabelFormat format;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CalendarNow>(
      valueListenable: now,
      builder: (context, now, child) {
        final time = now.time;
        final minute = time.hour * 60 + time.minute;
        if (minute < hours.start || minute > hours.end) {
          return const SizedBox.shrink();
        }
        final place = span.placeOf(clock.minuteOf(time));
        if (place == null) {
          return const SizedBox.shrink();
        }
        final piece = span.piece;
        return IgnorePointer(
          child: ExcludeSemantics(
            child: CustomSingleChildLayout(
              delegate: _NowLayout(
                place.side,
                place.fraction,
                top: piece != null && piece.before
                    ? calendarCardStripExtent
                    : 0.0,
                bottom: piece != null && piece.after
                    ? calendarCardStripExtent
                    : 0.0,
              ),
              child: _NowLine(
                label: CalendarLocalizations.of(
                  context,
                ).formatTime(minute, format),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lays the marker of the current time out across its row's width, its
/// middle on the line: for [_NowSide.across] [fraction] of the way down
/// the row's content between its [top] and [bottom] strips, or in the
/// middle of the gap under or above the row.
class _NowLayout extends SingleChildLayoutDelegate {
  const _NowLayout(
    this.side,
    this.fraction, {
    required this.top,
    required this.bottom,
  });

  final _NowSide side;
  final double fraction;
  final double top;
  final double bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.tightFor(width: constraints.maxWidth);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final content = size.height - _rowGap;
    final line = switch (side) {
      _NowSide.across => top + (content - top - bottom) * fraction,
      _NowSide.below => content + _rowGap / 2.0,
      _NowSide.above => -_rowGap / 2.0,
    };
    return Offset(0.0, line - childSize.height / 2.0);
  }

  @override
  bool shouldRelayout(_NowLayout oldDelegate) {
    return oldDelegate.side != side ||
        oldDelegate.fraction != fraction ||
        oldDelegate.top != top ||
        oldDelegate.bottom != bottom;
  }
}

/// The width of the list's time column, which the list gives its rows from
/// its own width ([_DayListState._timeColumnWidthIn]).
class _TimeColumn extends InheritedWidget {
  const _TimeColumn({required this.width, required super.child});

  final double width;

  /// The width of the time column above [context], which [context] then
  /// depends on; [dayListTimeWidth] where there is none.
  static double widthOf(BuildContext context) {
    final column = context.dependOnInheritedWidgetOfExactType<_TimeColumn>();
    return column?.width ?? dayListTimeWidth;
  }

  @override
  bool updateShouldNotify(_TimeColumn oldWidget) {
    return width != oldWidget.width;
  }
}

/// A row's cell of the time column: [child], at [alignment], as wide as the
/// column ([_TimeColumn]) less [dayListTimeGap] at its end, the side the
/// cards lie on in the ambient [Directionality].
class _TimeCell extends StatelessWidget {
  const _TimeCell({super.key, this.alignment, required this.child});

  final AlignmentGeometry? alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _TimeColumn.widthOf(context),
      padding: const EdgeInsetsDirectional.only(end: dayListTimeGap),
      alignment: alignment,
      child: child,
    );
  }
}

/// The current time, [label], in a pill as wide as it, 8 px in from the
/// row's start edge, and a line from the pill's end to the row's end edge
/// with a dot at its start, in the theme's error colour. The row runs in
/// the ambient [Directionality], as the list's rows do.
class _NowLine extends StatelessWidget {
  const _NowLine({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final styles = _ListStyles.of(context);
    return Row(
      key: dayListNowKey,
      children: <Widget>[
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8.0),
          child: DecoratedBox(
            decoration: styles.nowPill,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 6.0,
                vertical: 2.0,
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                style: styles.nowLabel,
              ),
            ),
          ),
        ),
        styles.nowLineIn(Directionality.of(context)),
      ],
    );
  }
}

/// A line across the middle of its box in [_paint], with a dot at its
/// start edge in [_direction].
class _NowLinePainter extends CustomPainter {
  const _NowLinePainter(this._paint, this._direction);

  static const double dotRadius = 4.0;

  final Paint _paint;
  final TextDirection _direction;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2.0;
    final start = _direction == TextDirection.ltr ? 0.0 : size.width;
    canvas.drawLine(Offset(0.0, y), Offset(size.width, y), _paint);
    canvas.drawCircle(Offset(start, y), dotRadius, _paint);
  }

  @override
  bool shouldRepaint(_NowLinePainter oldDelegate) {
    return !identical(oldDelegate._paint, _paint) ||
        oldDelegate._direction != _direction;
  }
}

/// The slot of an entry's card in its row, keyed [entryCardKey]: what
/// [builder] draws for [entry] and the details this slot makes of
/// [startsAt], [endsAt], [onEdit] and [onDelete] on each of its builds,
/// called below the row, so a builder that throws loses its own output
/// alone.
class _CardSlot<T> extends StatelessWidget {
  const _CardSlot({
    super.key,
    required this.entry,
    required this.builder,
    required this.startsAt,
    required this.endsAt,
    required this.onEdit,
    required this.onDelete,
  });

  final CalendarShownEntry<T> entry;
  final CalendarCardBuilder<T> builder;
  final String? startsAt;
  final String? endsAt;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return builder(
      context,
      entry,
      CalendarCardDetails(
        startsAt: startsAt,
        endsAt: endsAt,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }
}

/// Registers its [day]'s row in [markers] while mounted, and reports
/// through [onMount] that it mounted.
class _DayMarker extends StatefulWidget {
  const _DayMarker({
    required this.day,
    required this.markers,
    required this.onMount,
    required this.child,
  });

  final DateTime day;
  final Set<_DayMarkerState> markers;
  final VoidCallback onMount;
  final Widget child;

  @override
  State<_DayMarker> createState() {
    return _DayMarkerState();
  }
}

class _DayMarkerState extends State<_DayMarker> {
  @override
  void initState() {
    super.initState();
    widget.markers.add(this);
    widget.onMount();
  }

  @override
  void didUpdateWidget(_DayMarker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.markers, oldWidget.markers)) {
      oldWidget.markers.remove(this);
      widget.markers.add(this);
    }
  }

  @override
  void dispose() {
    widget.markers.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// A dashed line in [_paint] across the middle of its box.
class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter(this._paint);

  static const double _dash = 4.0;
  static const double _gap = 4.0;

  final Paint _paint;

  @override
  void paint(Canvas canvas, Size size) {
    final y = (size.height / 2.0).floorToDouble() + 0.5;
    for (var x = 0.0; x < size.width; x += _dash + _gap) {
      final end = x + _dash < size.width ? x + _dash : size.width;
      canvas.drawLine(Offset(x, y), Offset(end, y), _paint);
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter oldDelegate) {
    return !identical(oldDelegate._paint, _paint);
  }
}
