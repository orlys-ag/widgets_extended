/// The overlap notice of a schedule's form,
/// [CalendarScheduleOverlapNotice]: a card of each entry the schedule
/// overlaps, as its [CalendarScheduleCheck] answers while the user edits.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../../sliver_tree/sliver_tree.dart';
import '../foundation/calendar_kit_entry_style.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// The key of the overlap notice.
const ValueKey<String> scheduleOverlapKey = ValueKey<String>(
  "schedule-overlap",
);

/// The key of the overlap notice's card of the overlapped entry [id].
ValueKey<String> scheduleOverlapCardKey(String id) {
  return ValueKey<String>("schedule-overlap-card-$id");
}

/// The key of the bar of the overlap notice's card of the entry [id]: its
/// axis and the axis's times.
ValueKey<String> scheduleOverlapBarKey(String id) {
  return ValueKey<String>("schedule-overlap-bar-$id");
}

/// The key of the axis of the bar of the overlap notice's card of the entry
/// [id], whose width stands for the time from the axis's start to its end.
ValueKey<String> scheduleOverlapAxisKey(String id) {
  return ValueKey<String>("schedule-overlap-axis-$id");
}

/// The key of the striped part of the shared time on the axis of the
/// overlap notice's card of the entry [id].
ValueKey<String> scheduleOverlapShareKey(String id) {
  return ValueKey<String>("schedule-overlap-share-$id");
}

/// The key of the part of the axis of the overlap notice's card of the entry
/// [id] that lies before the shared time, where the axis starts before it.
ValueKey<String> scheduleOverlapBeforeKey(String id) {
  return ValueKey<String>("schedule-overlap-before-$id");
}

/// The key of the part of the axis of the overlap notice's card of the entry
/// [id] that lies after the shared time, where the axis ends after it.
ValueKey<String> scheduleOverlapAfterKey(String id) {
  return ValueKey<String>("schedule-overlap-after-$id");
}

/// The notice of the entries [check]'s schedule overlaps
/// ([CalendarScheduleCheck.overlaps]), which shows while there are any.
///
/// Its heading, after a warning icon level with its top, counts them, and
/// those whose overlap the rules refuse ([CalendarScheduleOverlapRefused]),
/// as [CalendarKitLocalizations.overlapHeading] words it: "Overlaps 2
/// items", "Overlaps 2 items, 1 not allowed", or "Can't overlap 2 items"
/// where they refuse each. Beside it a "Next free time" button sends
/// [CalendarScheduleCheck.nextFree] to [onChanged], and "Next free:" under
/// the heading writes that schedule's times; both show where it is another
/// schedule, unless the notice is [locked] or the check's start is fixed.
///
/// Under them lies a card per overlapped entry, in the order of their
/// starts and then their ends. A card of the kit theme's
/// [CalendarKitThemeData.surface] with no outline, the edge colour of the
/// entry's style down its leading side, holds the style's icon and the
/// entry's title across the card, its times under the title, the time it
/// shares with the schedule, or "Covers all of this item" where that is all
/// of it, in a chip, and a bar zoomed on the shared time; where the rules
/// refuse its overlap, its chip and the tint under its bar's stripes are
/// the theme's [CalendarKitThemeData.errorNotice] rather than its
/// [CalendarKitThemeData.notice]. An entry's style is what [entryStyleOf]
/// gives for it, or where that is null its own colour as the edge and no
/// icon. The bar's axis reaches the shared time's length past each of its
/// ends, within the two entries' times, so the shared time fills a third of
/// it or more. One track fills the axis: the shared time striped in the
/// entry's colour, and the time before and after it in the entry's colour
/// where it is the entry's and in the theme's
/// [CalendarKitThemeData.textSecondary] where it is the schedule's; the
/// axis's first and last times lie under its ends. Times are written on
/// [hourLabelFormat]'s clock, an end at a day's start as the 24:00 of the
/// day before, and a range that runs past the schedule's start day with
/// the weekday of each end. The notice shows its first [shownCards] cards
/// and a button that shows the rest, which then shows fewer again.
///
/// The cards are the rows of a [SyncedSliverTree]: a card that comes, as
/// the button shows it or the schedule comes to overlap its entry, grows
/// in; one that goes shrinks out still showing what it showed; and one
/// whose place changes slides to it; each over the kit theme's
/// [CalendarKitThemeData.standardMotion], or at once where that motion's
/// duration is zero, as [CalendarKitTheme.of] gives it where the platform
/// asks for no animations.
///
/// As [check] comes to name overlaps, the notice, with [padding] around it,
/// grows from no height over the standard motion: its box, the fill and the
/// outline, fades in over the motion's first half, and what the box holds
/// from a fifth of the motion to seven tenths, so the box comes first. As
/// it stops, the notice shrinks out over the motion, what the box holds
/// fading out from three tenths of the motion to four fifths and the box
/// over its last half, still showing the overlaps it last named, and takes
/// no pointer. Overlaps that come back while it shrinks turn it back from
/// where it is, its cards as they were. A notice built over overlaps shows
/// at once, as all of it does where the standard motion's duration is
/// zero.
///
/// The notice fills with the theme's [CalendarKitThemeData.notice] inside
/// its [CalendarKitThemeData.noticeOutline] and writes in its
/// [CalendarKitThemeData.onNotice], or where the rules refuse an overlap
/// with its [CalendarKitThemeData.errorNotice],
/// [CalendarKitThemeData.errorNoticeOutline] and
/// [CalendarKitThemeData.onErrorNotice].
class CalendarScheduleOverlapNotice<T> extends StatefulWidget {
  /// Creates the notice of [check]'s overlaps, its times on [zone]'s clock.
  const CalendarScheduleOverlapNotice({
    super.key,
    required this.check,
    required this.hourLabelFormat,
    required this.onChanged,
    this.zone,
    this.locked = false,
    this.padding = EdgeInsets.zero,
    this.entryStyleOf,
  });

  /// The check whose overlaps the notice shows.
  final CalendarScheduleCheck<T> check;

  /// The clock the notice writes times on.
  final CalendarHourLabelFormat hourLabelFormat;

  /// The zone on whose clock the schedule's times are read
  /// ([CalendarSchedule.timesOn]), the device's where it is null: the clock
  /// [check] reads them on. A card whose schedule's times the clock skips
  /// shows no shared time and no bar.
  final Location? zone;

  /// Takes the schedule "Next free time" moves to.
  final ValueChanged<CalendarSchedule> onChanged;

  /// Whether the form takes no input, under which "Next free time" does
  /// not show.
  final bool locked;

  /// The room around the notice, which grows in and shrinks out with it.
  final EdgeInsetsGeometry padding;

  /// The style of each overlapped entry's card: its leading edge's colour
  /// and its icon. Where null, a card's edge is its entry's
  /// [CalendarEntry.color] and it shows no icon.
  final CalendarKitEntryStyleOf<T>? entryStyleOf;

  /// How many cards show before the button that shows the rest.
  static const int shownCards = 2;

  @override
  State<CalendarScheduleOverlapNotice<T>> createState() {
    return _CalendarScheduleOverlapNoticeState<T>();
  }
}

class _CalendarScheduleOverlapNoticeState<T>
    extends State<CalendarScheduleOverlapNotice<T>>
    with SingleTickerProviderStateMixin {
  /// Whether every card shows, past
  /// [CalendarScheduleOverlapNotice.shownCards].
  bool _expanded = false;

  /// The check whose overlaps show: the widget's while it names any, the
  /// last that did while the notice shrinks out, and null once it has.
  CalendarScheduleCheck<T>? _shown;

  /// How far in the notice is, from 0, gone, to 1, shown.
  late final AnimationController _controller = AnimationController(vsync: this);

  /// [_controller] on the standard motion's curve, which the notice's
  /// height reads.
  late final CurvedAnimation _size = CurvedAnimation(
    parent: _controller,
    curve: Curves.linear,
  );

  /// The share of [_controller] by which the box has faded in.
  static const double _boxFadeEnd = 0.5;

  /// The share of [_controller] at which what the box holds starts to fade
  /// in, after its box.
  static const double _contentFadeStart = 0.2;

  /// The share of [_controller] by which what the box holds has faded in.
  static const double _contentFadeEnd = 0.7;

  /// [_controller] up to [_boxFadeEnd] on the standard motion's curve,
  /// which the alphas of the box's fill and outline read.
  late final CurvedAnimation _boxFade = CurvedAnimation(
    parent: _controller,
    curve: Curves.linear,
  );

  /// [_controller] from [_contentFadeStart] to [_contentFadeEnd] on the
  /// standard motion's curve, which the opacity of what the box holds
  /// reads.
  late final CurvedAnimation _contentFade = CurvedAnimation(
    parent: _controller,
    curve: Curves.linear,
  );

  @override
  void initState() {
    super.initState();
    if (widget.check.overlaps.isNotEmpty) {
      _shown = widget.check;
      _controller.value = 1.0;
    }
    _controller.addStatusListener(_statusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = CalendarKitTheme.of(context);
    final standard = theme.standardMotion;
    final curve = standard.curve!;
    // A reverse reads its curve from 1 down to 0, so the reverse curve,
    // the flip of the curve where the theme gives none, eases a closing as
    // the curve eases an opening.
    final reverse = theme.standardReverseCurve;
    _size
      ..curve = curve
      ..reverseCurve = reverse;
    _boxFade
      ..curve = Interval(0.0, _boxFadeEnd, curve: curve)
      ..reverseCurve = Interval(0.0, _boxFadeEnd, curve: reverse);
    _contentFade
      ..curve = Interval(_contentFadeStart, _contentFadeEnd, curve: curve)
      ..reverseCurve = Interval(
        _contentFadeStart,
        _contentFadeEnd,
        curve: reverse,
      );
    retimeCalendarKitMotion(_controller, standard.duration!);
  }

  @override
  void didUpdateWidget(CalendarScheduleOverlapNotice<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.check.overlaps.isNotEmpty) {
      _shown = widget.check;
      _controller.forward();
    } else if (_shown != null) {
      _controller.reverse();
    }
  }

  /// Drops the shown check once the notice has shrunk out, so a notice
  /// that comes again starts with its cards folded.
  void _statusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      setState(() {
        _shown = null;
        _expanded = false;
      });
    }
  }

  @override
  void dispose() {
    _size.dispose();
    _boxFade.dispose();
    _contentFade.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final check = _shown;
    if (check == null) {
      return const SizedBox.shrink();
    }
    final theme = CalendarKitTheme.of(context);
    final strings = CalendarLocalizations.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final format = widget.hourLabelFormat;
    final refused = <CalendarEntry<T>>{
      for (final problem in check.problems)
        if (problem is CalendarScheduleOverlapRefused<T>) problem.other,
    };
    final overlaps = check.overlaps.toList()..sort(_byTimes);
    final refusedCount = overlaps.where(refused.contains).length;
    final alert = refusedCount > 0;
    final ink = alert ? theme.onErrorNotice : theme.onNotice;
    final next = check.nextFree;
    final offered =
        next != null &&
            next != check.schedule &&
            !(widget.locked || check.startFixed)
        ? next
        : null;
    const shownCards = CalendarScheduleOverlapNotice.shownCards;
    final folds = overlaps.length > shownCards;
    final shown = folds && !_expanded
        ? overlaps.sublist(0, shownCards)
        : overlaps;
    final times = check.schedule.timesOn(widget.zone);
    final day = CalendarDates.dayNumber(check.schedule.startDay);
    final rows = <_OverlapRow<T>>[
      for (final entry in shown)
        (
          entry: entry,
          times: times,
          day: day,
          refused: refused.contains(entry),
        ),
    ];
    final standard = theme.standardMotion;
    final motion = standard.duration == Duration.zero
        ? TreeAnimationStyle.disabled
        : TreeAnimationStyle.uniform(
            duration: standard.duration!,
            curve: standard.curve!,
          );
    final fill = alert ? theme.errorNotice : theme.notice;
    final edge = alert ? theme.errorNoticeOutline : theme.noticeOutline;
    final entryStyleOf = widget.entryStyleOf;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 8.0, 12.0, 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              // The icon lies at the heading's top, beside its first
              // line; the two together centre on the button.
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.warning_amber, size: 18.0, color: ink),
                    const SizedBox(width: 8.0),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            kit.overlapHeading(overlaps.length, refusedCount),
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (offered != null)
                            Text(
                              kit.nextFreeTimes(
                                strings.formatTimeRange(
                                  offered.startMinute,
                                  offered.endMinute,
                                  format,
                                ),
                              ),
                              style: TextStyle(color: ink, fontSize: 13.0),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (offered != null)
                TextButton(
                  onPressed: () {
                    widget.onChanged(offered);
                  },
                  child: Text(kit.nextFreeTimeButton),
                ),
            ],
          ),
          CustomScrollView(
            shrinkWrap: true,
            // The form's scroll view, not this one, takes the route's
            // PrimaryScrollController.
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            slivers: <Widget>[
              SyncedSliverTree<Object, _OverlapRow<T>>.flat(
                items: rows,
                keyOf: (row) {
                  return row.entry.id ?? row.entry;
                },
                parentOf: (row) {
                  return null;
                },
                animationStyle: motion,
                itemBuilder: (context, node) {
                  final row = node.item;
                  // The gap lies inside the row, so it grows and shrinks
                  // with its card.
                  return Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: _OverlapCard<T>(
                      entry: row.entry,
                      times: row.times,
                      day: row.day,
                      refused: row.refused,
                      hourLabelFormat: format,
                      entryStyleOf: entryStyleOf,
                    ),
                  );
                },
              ),
            ],
          ),
          if (folds)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _expanded = !_expanded;
                  });
                },
                child: Text(
                  _expanded
                      ? kit.showFewerCards
                      : kit.showMoreCards(overlaps.length - shownCards),
                ),
              ),
            ),
        ],
      ),
    );
    // The box fades through the alphas of its colours rather than under an
    // opacity of its own, which would fade what it holds with it.
    final notice = AnimatedBuilder(
      animation: _boxFade,
      builder: (context, child) {
        final alpha = _boxFade.value;
        return DecoratedBox(
          key: scheduleOverlapKey,
          decoration: BoxDecoration(
            color: fill.withValues(alpha: fill.a * alpha),
            border: Border.all(color: edge.withValues(alpha: edge.a * alpha)),
            borderRadius: BorderRadius.circular(12.0),
          ),
          child: child,
        );
      },
      child: FadeTransition(opacity: _contentFade, child: content),
    );
    return IgnorePointer(
      ignoring: widget.check.overlaps.isEmpty,
      child: SizeTransition(
        sizeFactor: _size,
        alignment: AlignmentDirectional.topStart,
        child: Padding(padding: widget.padding, child: notice),
      ),
    );
  }
}

/// Orders entries by their starts, then their ends, then their titles and
/// ids, so that the cards' order does not rest on the sort's stability.
int _byTimes<T>(CalendarEntry<T> a, CalendarEntry<T> b) {
  final start = a.start.compareTo(b.start);
  if (start != 0) {
    return start;
  }
  final end = a.end.compareTo(b.end);
  if (end != 0) {
    return end;
  }
  final title = a.title.compareTo(b.title);
  if (title != 0) {
    return title;
  }
  return (a.id ?? "").compareTo(b.id ?? "");
}

/// The times from [start] to [end] in [format]: as
/// [CalendarLocalizations.entryTimes] writes them where the range starts
/// and ends on the day numbered [day], its last day
/// ([CalendarDates.lastDayNumberOf]) counted as the day it ends on, and
/// otherwise each time after its day's weekday, as "Tue 22:00-Wed 09:30"
/// ([CalendarKitLocalizations.crossDayRange]).
String _overlapTimes(
  DateTime start,
  DateTime end,
  int day,
  CalendarLocalizations strings,
  CalendarKitLocalizations kit,
  CalendarHourLabelFormat format,
) {
  final firstDay = CalendarDates.dayNumber(start);
  final lastDay = CalendarDates.lastDayNumberOf(start, end);
  if (firstDay == day && lastDay == day) {
    return strings.entryTimes(start, end, format, isAllDay: false);
  }
  final from = CalendarDates.minuteOfDay(start);
  final to = CalendarDates.endMinuteOfDay(end);
  return kit.crossDayRange(
    _weekdayTime(firstDay, from, strings, kit, format),
    _weekdayTime(lastDay, to, strings, kit, format),
  );
}

/// [time] in [format], after its day's weekday where that is not the day
/// numbered [day]; where [end], a day's start reads as the 24:00 of the
/// day before ([CalendarDates.endMinuteOfDay]).
String _overlapTime(
  DateTime time,
  int day,
  CalendarLocalizations strings,
  CalendarKitLocalizations kit,
  CalendarHourLabelFormat format, {
  required bool end,
}) {
  final endsDay = end && CalendarDates.isDayStart(time);
  final number = CalendarDates.dayNumber(time) - (endsDay ? 1 : 0);
  final minute = endsDay
      ? CalendarDates.minutesPerDay
      : CalendarDates.minuteOfDay(time);
  if (number == day) {
    return strings.formatTime(minute, format);
  }
  return _weekdayTime(number, minute, strings, kit, format);
}

/// The [minute] of the day numbered [number] in [format], after the day's
/// weekday, as "Tue 22:00" ([CalendarKitLocalizations.weekdayTime]).
String _weekdayTime(
  int number,
  int minute,
  CalendarLocalizations strings,
  CalendarKitLocalizations kit,
  CalendarHourLabelFormat format,
) {
  final weekday = CalendarDates.dateOfDayNumber(number).weekday;
  return kit.weekdayTime(
    strings.weekdayAbbreviation(weekday),
    strings.formatTime(minute, format),
  );
}

/// The earlier of [a] and [b], [a] where they are the same instant.
DateTime _earlier(DateTime a, DateTime b) {
  return b.isBefore(a) ? b : a;
}

/// The later of [a] and [b], [a] where they are the same instant.
DateTime _later(DateTime a, DateTime b) {
  return b.isAfter(a) ? b : a;
}

/// A row of the [CalendarScheduleOverlapNotice]'s cards: the overlapped
/// [entry], the schedule's [times] and the number of its start [day], which
/// its card reads [entry] against, and whether the rules have [refused] the
/// overlap. A row holds all its card shows, so a card that leaves shows,
/// while it shrinks, what it showed before the schedule changed.
typedef _OverlapRow<T> = ({
  CalendarEntry<T> entry,
  _Range? times,
  int day,
  bool refused,
});

/// An overlapped [entry]'s card in the [CalendarScheduleOverlapNotice],
/// styled by [entryStyleOf].
class _OverlapCard<T> extends StatelessWidget {
  const _OverlapCard({
    required this.entry,
    required this.times,
    required this.day,
    required this.refused,
    required this.hourLabelFormat,
    required this.entryStyleOf,
  });

  final CalendarEntry<T> entry;

  /// The schedule's times, or null where the clock skips one, under which
  /// the card shows no shared time and no bar.
  final _Range? times;

  /// The day number of the schedule's start day.
  final int day;

  /// Whether the rules refuse the entry's overlap.
  final bool refused;

  final CalendarHourLabelFormat hourLabelFormat;

  /// The entry's style; where null, the entry's colour as its edge and no
  /// icon.
  final CalendarKitEntryStyleOf<T>? entryStyleOf;

  /// The width of the style's edge colour down the card's leading side.
  static const double _edgeWidth = 4.0;

  static const double _radius = 8.0;

  /// The width of the icon's column and the gap after it, which the lines
  /// under the title are indented by.
  static const double _indent = 22.0;

  static const double _iconSize = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final strings = CalendarLocalizations.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final entry = this.entry;
    final style =
        entryStyleOf?.call(entry) ?? CalendarKitEntryStyle(edge: entry.color);
    final id = entry.id;
    String? shares;
    Widget? bar;
    final times = this.times;
    if (times != null) {
      final shared = (
        start: _later(entry.start, times.start),
        end: _earlier(entry.end, times.end),
      );
      if (shared.end.isAfter(shared.start)) {
        if (!entry.start.isAfter(times.start) &&
            !entry.end.isBefore(times.end)) {
          shares = kit.coversWholeEntry;
        } else {
          final range = _overlapTimes(
            shared.start,
            shared.end,
            day,
            strings,
            kit,
            hourLabelFormat,
          );
          final minutes = shared.end.difference(shared.start).inMinutes;
          shares = kit.sharedTime(range, strings.duration(minutes));
        }
        // The axis reaches the shared time's length past each of its ends,
        // and no further than the two entries' times, so the shared time
        // fills a third of it or more.
        final length = shared.end.difference(shared.start);
        final axis = (
          start: _later(
            shared.start.subtract(length),
            _earlier(entry.start, times.start),
          ),
          end: _earlier(shared.end.add(length), _later(entry.end, times.end)),
        );
        bar = _OverlapBar(
          id: id,
          axis: axis,
          mine: times,
          theirs: (start: entry.start, end: entry.end),
          shared: shared,
          color: entry.color,
          refused: refused,
          startLabel: _overlapTime(
            axis.start,
            day,
            strings,
            kit,
            hourLabelFormat,
            end: false,
          ),
          endLabel: _overlapTime(
            axis.end,
            day,
            strings,
            kit,
            hourLabelFormat,
            end: true,
          ),
        );
      }
    }
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(_edgeWidth + 10.0, 8.0, 10.0, 10.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(style.icon, size: _iconSize, color: style.edge),
              const SizedBox(width: _indent - _iconSize),
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: _indent, top: 2.0),
            child: Text(
              _overlapTimes(
                entry.start,
                entry.end,
                day,
                strings,
                kit,
                hourLabelFormat,
              ),
              style: TextStyle(color: theme.textSecondary, fontSize: 13.0),
            ),
          ),
          if (shares != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: _indent,
                top: 8.0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: refused ? theme.errorNotice : theme.notice,
                    shape: const StadiumBorder(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.0,
                      vertical: 2.0,
                    ),
                    child: Text(
                      shares,
                      style: TextStyle(
                        color: refused ? theme.onErrorNotice : theme.onNotice,
                        fontSize: 12.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (bar != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: _indent,
                top: 10.0,
              ),
              child: bar,
            ),
        ],
      ),
    );
    return DecoratedBox(
      key: id == null ? null : scheduleOverlapCardKey(id),
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: BorderRadius.circular(_radius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: Stack(
          children: <Widget>[
            content,
            PositionedDirectional(
              start: 0.0,
              top: 0.0,
              bottom: 0.0,
              width: _edgeWidth,
              child: ColoredBox(color: style.edge),
            ),
          ],
        ),
      ),
    );
  }
}

/// A range of time, its end exclusive.
typedef _Range = ({DateTime start, DateTime end});

/// A card's bar for the overlapped entry [id]: an axis of time from
/// [axis]'s start to its end, which one track rounded at both ends fills.
/// On it the [shared] time is striped in [color], the entry's, over a tint,
/// the kit theme's error notice colour where [refused] and its notice
/// colour otherwise ([_StripesPainter]), rounded at both ends and parted
/// from the rest of the track by a gap of the card's colour. The time
/// before and after it is in [color] where it is the entry's ([theirs]) and
/// in the theme's secondary text colour where it is the schedule's
/// ([mine]). Under the axis's ends [startLabel] and [endLabel] write its
/// times. A screen reader skips the bar, as the card's shared time states
/// the same.
class _OverlapBar extends StatelessWidget {
  const _OverlapBar({
    required this.id,
    required this.axis,
    required this.mine,
    required this.theirs,
    required this.shared,
    required this.color,
    required this.refused,
    required this.startLabel,
    required this.endLabel,
  });

  final String? id;
  final _Range axis;
  final _Range mine;
  final _Range theirs;
  final _Range shared;
  final Color color;
  final bool refused;
  final String startLabel;
  final String endLabel;

  static const double _height = 10.0;

  /// The width of the gap of the card's colour around the striped part.
  static const double _gap = 1.5;

  static const BorderRadius _track = BorderRadius.all(
    Radius.circular(_height / 2.0),
  );

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final labelStyle = TextStyle(color: theme.textMuted, fontSize: 11.0);
    final id = this.id;
    final total = axis.end.difference(axis.start).inMicroseconds;
    double fractionOf(DateTime time) {
      final fraction = time.difference(axis.start).inMicroseconds / total;
      return clampDouble(fraction, 0.0, 1.0);
    }

    final before = theirs.start.isBefore(mine.start)
        ? color
        : theme.textSecondary;
    final after = theirs.end.isAfter(mine.end) ? color : theme.textSecondary;
    final surface = theme.surface;
    final stripes = _StripesPainter(
      tint: refused ? theme.errorNotice : theme.notice,
      stripe: color,
      textDirection: Directionality.of(context),
    );
    return ExcludeSemantics(
      child: Column(
        key: id == null ? null : scheduleOverlapBarKey(id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            key: id == null ? null : scheduleOverlapAxisKey(id),
            height: _height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final from = width * fractionOf(shared.start);
                final to = width * fractionOf(shared.end);
                // The parts before and after the shared time meet under its
                // middle, so each fills the corners its rounded ends leave.
                final middle = (from + to) / 2.0;
                final radius = math.min(to - from, _height) / 2.0;
                return ClipRRect(
                  borderRadius: _track,
                  child: Stack(
                    children: <Widget>[
                      if (from > 0.0)
                        PositionedDirectional(
                          start: 0.0,
                          top: 0.0,
                          bottom: 0.0,
                          width: middle,
                          child: ColoredBox(
                            key: id == null
                                ? null
                                : scheduleOverlapBeforeKey(id),
                            color: before,
                          ),
                        ),
                      if (to < width)
                        PositionedDirectional(
                          start: middle,
                          end: 0.0,
                          top: 0.0,
                          bottom: 0.0,
                          child: ColoredBox(
                            key: id == null
                                ? null
                                : scheduleOverlapAfterKey(id),
                            color: after,
                          ),
                        ),
                      PositionedDirectional(
                        start: from - _gap,
                        top: -_gap,
                        bottom: -_gap,
                        width: to - from + 2.0 * _gap,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.all(
                              Radius.circular(radius + _gap),
                            ),
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: from,
                        top: 0.0,
                        bottom: 0.0,
                        width: to - from,
                        child: CustomPaint(
                          key: id == null ? null : scheduleOverlapShareKey(id),
                          painter: stripes,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: Row(
              children: <Widget>[
                Text(startLabel, style: labelStyle),
                const Spacer(),
                Text(endLabel, style: labelStyle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints the striped part of an [_OverlapBar]: its box, its ends rounded
/// by half its height, or by half its width where it is narrower, filled
/// with [tint] and striped with [stripe], each stripe rising at 45 degrees
/// from the box's bottom edge toward the end of a line of [textDirection].
class _StripesPainter extends CustomPainter {
  const _StripesPainter({
    required this.tint,
    required this.stripe,
    required this.textDirection,
  });

  final Color tint;
  final Color stripe;
  final TextDirection textDirection;

  /// The width of a stripe along the box's width, and of the tint between
  /// two stripes.
  static const double _stripeWidth = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final radius = math.min(size.width, size.height) / 2.0;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(box, Radius.circular(radius)))
      ..drawRect(box, Paint()..color = tint);
    Offset at(double x, double y) {
      return Offset(textDirection == TextDirection.ltr ? x : size.width - x, y);
    }

    final stripes = Path();
    // The first stripe's foot lies a height before the box, so its top
    // fills the box's first corner.
    for (
      var foot = -size.height;
      foot < size.width;
      foot += 2.0 * _stripeWidth
    ) {
      stripes.addPolygon(<Offset>[
        at(foot, size.height),
        at(foot + _stripeWidth, size.height),
        at(foot + _stripeWidth + size.height, 0.0),
        at(foot + size.height, 0.0),
      ], true);
    }
    canvas
      ..drawPath(stripes, Paint()..color = stripe)
      ..restore();
  }

  @override
  bool shouldRepaint(_StripesPainter oldDelegate) {
    return tint != oldDelegate.tint ||
        stripe != oldDelegate.stripe ||
        textDirection != oldDelegate.textDirection;
  }
}
