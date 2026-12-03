/// The summary band of a schedule's form, [CalendarScheduleSummary], which
/// writes the schedule's days and times over the form's page once the page
/// has scrolled its rows away.
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import 'calendar_kit_theme.dart';

/// The key of the text of the schedule's summary ([CalendarScheduleSummary]).
const ValueKey<String> scheduleSummaryKey = ValueKey<String>(
  "schedule-summary",
);

/// [schedule] as a [CalendarScheduleSummary] band writes it, in [kit]'s
/// words, its days in [dates]' medium date and its times in [strings]'
/// times on [format]'s clock.
String calendarScheduleSummaryOf(
  CalendarSchedule schedule,
  MaterialLocalizations dates,
  CalendarLocalizations strings,
  CalendarKitLocalizations kit,
  CalendarHourLabelFormat format,
) {
  String unbroken(String text) {
    return text.replaceAll(" ", "\u00A0");
  }

  final start = dates.formatMediumDate(schedule.startDay);
  final end = dates.formatMediumDate(schedule.endDay);
  final oneDay =
      CalendarDates.dayNumber(schedule.startDay) ==
      CalendarDates.dayNumber(schedule.endDay);
  if (schedule.isAllDay) {
    return oneDay
        ? unbroken(start)
        : kit.summaryRange(unbroken(start), unbroken(end));
  }
  if (oneDay) {
    final times = strings.formatTimeRange(
      schedule.startMinute,
      schedule.endMinute,
      format,
    );
    return unbroken(kit.summaryDayTime(start, times));
  }
  final from = strings.formatTime(schedule.startMinute, format);
  final to = strings.formatTime(schedule.endMinute, format);
  return kit.summaryRange(
    unbroken(kit.summaryDayTime(start, from)),
    unbroken(kit.summaryDayTime(end, to)),
  );
}

/// A schedule form's page, [child], under a band that writes [check]'s
/// schedule where [shown]: its first day as the editor's rows write it
/// ([MaterialLocalizations.formatMediumDate]) and, for a timed schedule,
/// its times on [hourLabelFormat]'s clock, as "Wed, Apr 22, 09:00-10:00"
/// ([CalendarKitLocalizations.summaryDayTime]), or each day's across days,
/// as "Wed, Apr 22, 22:00 - Thu, Apr 23, 02:00"
/// ([CalendarKitLocalizations.summaryRange]), an end at a day's 24:00
/// written as the editor's End row writes it ([CalendarSchedule.endMinute]);
/// for an all-day schedule its first day, and its last after " - " where it
/// has more, as "Wed, Apr 22 - Fri, Apr 24". The spaces within a day and a
/// time do not break, so a summary too long for its line breaks after
/// " - " alone.
///
/// The band paints the kit theme's [CalendarKitThemeData.surface], with a
/// hairline of its [CalendarKitThemeData.outline] along its bottom, writes
/// in its [CalendarKitThemeData.textMuted], and starts its text where the
/// heading's title starts. As [shown] turns true the band grows from no
/// height to its own over the kit theme's
/// [CalendarKitThemeData.standardMotion], sliding down from its top edge as
/// it fades in, and the page's view starts under it; as [shown] turns false
/// it shrinks back over that motion, fading out and taking no pointer; each
/// at once where that motion's duration is zero, as [CalendarKitTheme.of]
/// gives it where the platform asks for no animations. A band built
/// [shown] shows at once.
///
/// As the band's height changes, the offset of [controller]'s position
/// changes by as much, so what the page shows stays where it lies, the band
/// covering or uncovering the top of it; where that would take the offset
/// below its least, the offset stops there and the page moves with its
/// view. An animated scroll of the page sets its offset whole on each
/// frame ([ScrollPosition.animateTo]), so the page moves with the band
/// while one runs.
class CalendarScheduleSummary<T> extends StatefulWidget {
  /// Creates the summary of [check]'s schedule over [child], shown where
  /// [shown], moving [controller]'s offset with its height.
  const CalendarScheduleSummary({
    super.key,
    required this.check,
    required this.hourLabelFormat,
    required this.shown,
    required this.controller,
    required this.child,
  });

  /// The check whose schedule the band writes.
  final CalendarScheduleCheck<T> check;

  /// The clock the band writes times on.
  final CalendarHourLabelFormat hourLabelFormat;

  /// Whether the band shows, or comes in.
  final bool shown;

  /// The controller of the page's scroll view, whose offset follows the
  /// band's height.
  final ScrollController controller;

  /// The page, under the band.
  final Widget child;

  @override
  State<CalendarScheduleSummary<T>> createState() {
    return _CalendarScheduleSummaryState<T>();
  }
}

class _CalendarScheduleSummaryState<T> extends State<CalendarScheduleSummary<T>>
    with SingleTickerProviderStateMixin {
  /// How far in the band is, from 0, gone, to 1, shown.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.shown ? 1.0 : 0.0,
  );

  /// [_controller] on the standard motion's curve, which the band's height
  /// and opacity read.
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: Curves.linear,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = CalendarKitTheme.of(context);
    final standard = theme.standardMotion;
    // A reverse reads its curve from 1 down to 0, so the reverse curve,
    // the flip of the curve where the theme gives none, eases a going as
    // the curve eases a coming.
    _curved
      ..curve = standard.curve!
      ..reverseCurve = theme.standardReverseCurve;
    retimeCalendarKitMotion(_controller, standard.duration!);
  }

  @override
  void didUpdateWidget(CalendarScheduleSummary<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown != oldWidget.shown) {
      if (widget.shown) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final summary = calendarScheduleSummaryOf(
      widget.check.schedule,
      MaterialLocalizations.of(context),
      CalendarLocalizations.of(context),
      CalendarKitLocalizations.of(context),
      widget.hourLabelFormat,
    );
    return _SummaryInset(
      reveal: _curved,
      controller: widget.controller,
      band: IgnorePointer(
        ignoring: !widget.shown,
        child: FadeTransition(
          opacity: _curved,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surface,
              border: Border(bottom: BorderSide(color: theme.outline)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 8.0),
              child: Text(
                summary,
                key: scheduleSummaryKey,
                style: TextStyle(
                  fontSize: 14.0,
                  fontWeight: FontWeight.w500,
                  color: theme.textMuted,
                ),
              ),
            ),
          ),
        ),
      ),
      page: widget.child,
    );
  }
}

/// [band] over [page]: the band's own height times [reveal] of it shows,
/// its bottom edge there, and the page lies under it, the change of that
/// share moving [controller]'s offset by as much
/// ([CalendarScheduleSummary.controller]).
class _SummaryInset extends MultiChildRenderObjectWidget {
  _SummaryInset({
    required this.reveal,
    required this.controller,
    required Widget band,
    required Widget page,
  }) : super(children: <Widget>[band, page]);

  final Animation<double> reveal;

  final ScrollController controller;

  @override
  _RenderSummaryInset createRenderObject(BuildContext context) {
    return _RenderSummaryInset(reveal: reveal, controller: controller);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSummaryInset renderObject,
  ) {
    renderObject
      ..reveal = reveal
      ..controller = controller;
  }
}

class _SummaryInsetParentData extends ContainerBoxParentData<RenderBox> {}

/// Lays out [_SummaryInset]'s band, then its page under the share of the
/// band that shows, and moves the page's offset by the change of that
/// share before the page lays out, as a viewport corrects its own offset
/// ([ScrollPosition.correctBy]): a drag and a fling go on from the moved
/// offset, and an idle page keeps it.
class _RenderSummaryInset extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SummaryInsetParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SummaryInsetParentData> {
  _RenderSummaryInset({
    required Animation<double> reveal,
    required this.controller,
  }) : _reveal = reveal;

  /// The share of the band that shows, from 0 to 1.
  Animation<double> get reveal {
    return _reveal;
  }

  Animation<double> _reveal;

  set reveal(Animation<double> value) {
    if (identical(value, _reveal)) {
      return;
    }
    if (attached) {
      _reveal.removeListener(markNeedsLayout);
      value.addListener(markNeedsLayout);
    }
    _reveal = value;
    markNeedsLayout();
  }

  /// The controller of the page's scroll view, read as the band's share
  /// changes.
  ScrollController controller;

  /// The height of the band that showed at the last layout, by which the
  /// page's offset has moved; null before the first.
  double? _inset;

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();

  RenderBox get _band {
    return firstChild!;
  }

  RenderBox get _page {
    return lastChild!;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SummaryInsetParentData) {
      child.parentData = _SummaryInsetParentData();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _reveal.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _reveal.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  /// The band's constraints: the width of [constraints], where it has one,
  /// and any height.
  static BoxConstraints _bandConstraints(BoxConstraints constraints) {
    return BoxConstraints(
      minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0.0,
      maxWidth: constraints.maxWidth,
    );
  }

  /// The page's constraints under [inset] of the band.
  static BoxConstraints _pageConstraints(
    BoxConstraints constraints,
    double inset,
  ) {
    return BoxConstraints(
      minWidth: constraints.minWidth,
      maxWidth: constraints.maxWidth,
      minHeight: math.max(0.0, constraints.minHeight - inset),
      maxHeight: math.max(0.0, constraints.maxHeight - inset),
    );
  }

  /// The share of a band [height] tall that shows, no taller than
  /// [maxHeight].
  double _insetOf(double height, double maxHeight) {
    return math.min(height * _reveal.value, maxHeight);
  }

  @override
  void performLayout() {
    final band = _band;
    final page = _page;
    band.layout(_bandConstraints(constraints), parentUsesSize: true);
    final inset = _insetOf(band.size.height, constraints.maxHeight);
    final last = _inset;
    _inset = inset;
    if (last != null && inset != last) {
      _movePage(inset - last);
    }
    page.layout(_pageConstraints(constraints, inset), parentUsesSize: true);
    (band.parentData! as _SummaryInsetParentData).offset = Offset(
      0.0,
      inset - band.size.height,
    );
    (page.parentData! as _SummaryInsetParentData).offset = Offset(0.0, inset);
    size = constraints.constrain(
      Size(page.size.width, inset + page.size.height),
    );
  }

  /// Moves the page's offset by [change], the change of the band's share,
  /// so what the page shows stays where it lies; no further down than the
  /// offset's least.
  void _movePage(double change) {
    if (!controller.hasClients) {
      return;
    }
    final position = controller.position;
    if (!position.hasPixels || !position.hasContentDimensions) {
      return;
    }
    var correction = change;
    if (correction < 0.0) {
      correction = math.min(
        0.0,
        math.max(correction, position.minScrollExtent - position.pixels),
      );
    }
    if (correction != 0.0) {
      position.correctBy(correction);
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final band = _band.getDryLayout(_bandConstraints(constraints));
    final inset = _insetOf(band.height, constraints.maxHeight);
    final page = _page.getDryLayout(_pageConstraints(constraints, inset));
    return constraints.constrain(Size(page.width, inset + page.height));
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    return math.max(
      _band.getMinIntrinsicWidth(double.infinity),
      _page.getMinIntrinsicWidth(height),
    );
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    return math.max(
      _band.getMaxIntrinsicWidth(double.infinity),
      _page.getMaxIntrinsicWidth(height),
    );
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    return _band.getMinIntrinsicHeight(width) * _reveal.value +
        _page.getMinIntrinsicHeight(width);
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    return _band.getMaxIntrinsicHeight(width) * _reveal.value +
        _page.getMaxIntrinsicHeight(width);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final page = _page;
    context.paintChild(
      page,
      offset + (page.parentData! as _SummaryInsetParentData).offset,
    );
    final inset = _inset ?? 0.0;
    if (inset <= 0.0) {
      _clip.layer = null;
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & Size(size.width, inset),
      _paintBand,
      oldLayer: _clip.layer,
    );
  }

  void _paintBand(PaintingContext context, Offset offset) {
    final band = _band;
    context.paintChild(
      band,
      offset + (band.parentData! as _SummaryInsetParentData).offset,
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) {
    if (identical(child, _band)) {
      return Offset.zero & Size(size.width, _inset ?? 0.0);
    }
    return null;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = position.dy < (_inset ?? 0.0) ? _band : _page;
    return result.addWithPaintOffset(
      offset: (child.parentData! as _SummaryInsetParentData).offset,
      position: position,
      hitTest: (result, transformed) {
        return child.hitTest(result, position: transformed);
      },
    );
  }
}
