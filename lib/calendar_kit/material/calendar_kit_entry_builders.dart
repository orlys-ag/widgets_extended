/// The calendar kit's styled entries: [CalendarKitEntryBlock] for Week's
/// and Day's blocks, [CalendarKitEntryChip] for Month's bars and the
/// all-day strip's, and [CalendarKitEntryCard] for Agenda's cards, each
/// drawing an entry in the [CalendarKitEntryStyle] an app gives it, and
/// [CalendarKitEntryBuilders], the bundle of the builders a `CalendarView`
/// takes that build them.
library;

import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_kit_entry_style.dart';
import '../foundation/calendar_kit_localizations.dart';
import 'calendar_kit_theme.dart';

/// The key of the strip across the top of the card of the entry [id] that
/// states its start, [CalendarKitEntryCard.startsAt].
ValueKey<String> itemCardStartsAtKey(String id) {
  return ValueKey<String>("card-starts-$id");
}

/// The key of the strip across the bottom of the card of the entry [id]
/// that states its end, [CalendarKitEntryCard.endsAt].
ValueKey<String> itemCardEndsAtKey(String id) {
  return ValueKey<String>("card-ends-$id");
}

/// The builders of a `CalendarView` that draw each entry in the style
/// [styleOf] gives it: [block] for Week's and Day's blocks, [chip] for
/// Month's bars and the all-day strip's, [card] for Agenda's cards, and
/// [cardExtent], the height Agenda predicts a card it has not built by.
///
/// Each call of a builder asks [styleOf] once, for the one widget it
/// builds. A view builds an entry again where its builder is not `==` to
/// the last, and a method's tear-off is `==` to another only where their
/// bundles are the same object, so a host keeps one bundle, const or in a
/// field, and passes its tear-offs. Bundles of one [styleOf] compare equal.
@immutable
final class CalendarKitEntryBuilders<T> {
  /// The builders of the entries [styleOf] styles.
  const CalendarKitEntryBuilders({required this.styleOf});

  /// The style each entry is drawn in.
  final CalendarKitEntryStyleOf<T> styleOf;

  /// A [CalendarKitEntryBlock] of [entry] and [details], in the style
  /// [styleOf] gives the entry.
  Widget block(
    BuildContext context,
    CalendarShownEntry<T> entry,
    CalendarBlockDetails details,
  ) {
    return CalendarKitEntryBlock<T>(
      entry: entry,
      style: styleOf(entry.entry),
      details: details,
    );
  }

  /// A [CalendarKitEntryChip] of [entry] and [details], in the style
  /// [styleOf] gives the entry.
  Widget chip(
    BuildContext context,
    CalendarShownEntry<T> entry,
    CalendarChipDetails details,
  ) {
    return CalendarKitEntryChip<T>(
      entry: entry,
      style: styleOf(entry.entry),
      details: details,
    );
  }

  /// A [CalendarKitEntryCard] of [entry], in the style [styleOf] gives the
  /// entry, with the strips and the actions [details] hands it.
  Widget card(
    BuildContext context,
    CalendarShownEntry<T> entry,
    CalendarCardDetails details,
  ) {
    return CalendarKitEntryCard<T>(
      entry: entry,
      style: styleOf(entry.entry),
      onEdit: details.onEdit,
      onDelete: details.onDelete,
      startsAt: details.startsAt,
      endsAt: details.endsAt,
    );
  }

  /// The height of [card]'s card of [entry], its strips left out, by which
  /// Agenda predicts a card it has not built: [CalendarKitEntryCard.extentOf]
  /// of the style [styleOf] gives the entry.
  double cardExtent(CalendarShownEntry<T> entry) {
    return CalendarKitEntryCard.extentOf(styleOf(entry.entry));
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarKitEntryBuilders<T> && other.styleOf == styleOf;
  }

  @override
  int get hashCode {
    return styleOf.hashCode;
  }
}

/// The colour drawn behind an entry of [style]: its tint, or where it has
/// none its edge at [theme]'s [CalendarThemeData.entryTintOpacity] over its
/// surface.
Color _tintOf(CalendarKitEntryStyle style, CalendarThemeData theme) {
  return style.tint ??
      Color.alphaBlend(
        style.edge.withValues(alpha: theme.entryTintOpacity),
        theme.surface,
      );
}

/// [title], the title of [entry] in [style], as the styled entries draw it: for
/// an occurrence, an entry with a `CalendarEntry.occurrenceKey`, one paragraph
/// of [title]'s text, laid out as [title] lays it out, after [theme]'s
/// [CalendarThemeData.repeatIcon] as tall as [style]'s font size, or 12 where
/// it gives none, and 2 apart, so a box too narrow for the mark clips the
/// paragraph as it clips any title; a screen reader hears it as
/// [CalendarLocalizations.repeatingEntryLabel] of the title. The label is no
/// semantics boundary, so it merges into the node around the entry, as the
/// title's own text does; [title] alone for any other entry.
///
/// It reads the calendar's strings from [context], the entry's build
/// context, only for an occurrence, so a plain entry's title adds no
/// lookup of them and no dependency on them.
Widget _titleOf(
  CalendarEntry<Object?> entry,
  Text title,
  TextStyle style,
  CalendarThemeData theme,
  BuildContext context,
) {
  if (entry.occurrenceKey == null) {
    return title;
  }
  return Semantics(
    label: CalendarLocalizations.of(context).repeatingEntryLabel(entry.title),
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        children: <InlineSpan>[
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 2.0),
              child: Icon(
                theme.repeatIcon,
                size: style.fontSize ?? 12.0,
                color: theme.textSecondary,
              ),
            ),
          ),
          TextSpan(text: title.data),
        ],
      ),
      style: title.style,
      strutStyle: title.strutStyle,
      textAlign: title.textAlign,
      textDirection: title.textDirection,
      locale: title.locale,
      softWrap: title.softWrap,
      overflow: title.overflow,
      textScaler: title.textScaler,
      maxLines: title.maxLines,
      textWidthBasis: title.textWidthBasis,
      textHeightBehavior: title.textHeightBehavior,
      hyphens: title.hyphens,
      selectionColor: title.selectionColor,
    ),
  );
}

/// What the styled entries draw with, made from one [CalendarThemeData] by
/// [forTheme]: their text styles, the arrows at the ends the hours cut, the
/// card's strips, and the card's menu icon of the last label it was asked
/// for.
class _EntryStyles {
  _EntryStyles._(this.theme)
    : blockTitle = theme.blockTitleStyle.copyWith(color: theme.text),
      blockSummary = theme.blockSummaryStyle.copyWith(
        color: theme.textSecondary,
      ),
      detailedTitle = theme.detailedBlockTitleStyle.copyWith(color: theme.text),
      detail = theme.detailedBlockDetailStyle.copyWith(
        color: theme.textSecondary,
      ),
      cutStart = Positioned(
        top: 0.0,
        right: 0.0,
        child: Icon(
          theme.beforeHoursIcon,
          size: 14.0,
          color: theme.textSecondary,
        ),
      ),
      cutEnd = Positioned(
        bottom: 0.0,
        right: 0.0,
        child: Icon(
          theme.afterHoursIcon,
          size: 14.0,
          color: theme.textSecondary,
        ),
      ),
      chipTitle = theme.chipTitleStyle.copyWith(color: theme.text),
      cardTitle = theme.monthCardTitleStyle.copyWith(color: theme.text),
      cardTime = theme.monthCardTimeStyle.copyWith(color: theme.textSecondary),
      cardTitleText = theme.entryCardTitleStyle.copyWith(color: theme.text),
      cardSummary = theme.entryCardSummaryStyle.copyWith(
        color: theme.textSecondary,
      ),
      stripLabel = theme.noticeStyle.copyWith(color: theme.onNotice),
      topStrip = BoxDecoration(
        color: theme.notice,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(CalendarKitEntryCard._radius),
        ),
      ),
      bottomStrip = BoxDecoration(
        color: theme.notice,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(CalendarKitEntryCard._radius),
        ),
      );

  /// The styles of [theme]: those made for it before, or for a theme `==`
  /// to it last, so an equal theme makes none.
  static _EntryStyles forTheme(CalendarThemeData theme) {
    final kept = _memo[theme];
    if (kept != null) {
      return kept;
    }
    final last = _last;
    final styles = last != null && last.theme == theme
        ? last
        : _EntryStyles._(theme);
    _memo[theme] = styles;
    _last = styles;
    return styles;
  }

  /// The styles of the calendar theme above [context], which [context]
  /// then depends on.
  static _EntryStyles of(BuildContext context) {
    return forTheme(CalendarTheme.of(context));
  }

  static Expando<_EntryStyles> _memo = Expando<_EntryStyles>();
  static _EntryStyles? _last;

  /// The kit theme the card's menu runs its motion on, kept while its
  /// sources stay as they were.
  static CalendarKitThemeCache _kitThemes = CalendarKitThemeCache();

  /// Drops the styles and the kit theme kept so far, which keep the code
  /// that made them across a hot reload, so the next read makes them again.
  static void _reset() {
    _memo = Expando<_EntryStyles>();
    _last = null;
    _kitThemes = CalendarKitThemeCache();
  }

  final CalendarThemeData theme;

  /// A block's text, on a grid of several days and on a grid of one, and
  /// the arrows at the ends the hours cut.
  final TextStyle blockTitle;
  final TextStyle blockSummary;
  final TextStyle detailedTitle;
  final TextStyle detail;
  final Widget cutStart;
  final Widget cutEnd;

  /// A Month chip's title, and a Month card's title and times.
  final TextStyle chipTitle;
  final TextStyle cardTitle;
  final TextStyle cardTime;

  /// A [CalendarKitEntryCard]'s title, summaries and strips.
  final TextStyle cardTitleText;
  final TextStyle cardSummary;
  final TextStyle stripLabel;
  final BoxDecoration topStrip;
  final BoxDecoration bottomStrip;

  String? _menuLabel;
  Widget? _menuIcon;

  /// The card's menu icon, which a screen reader hears as [label]: the one
  /// made for the last label asked for where [label] is that one.
  Widget menuIconFor(String label) {
    final kept = _menuIcon;
    if (kept != null && label == _menuLabel) {
      return kept;
    }
    final icon = Icon(
      theme.entryMenuIcon,
      color: theme.textMuted,
      semanticLabel: label,
    );
    _menuLabel = label;
    _menuIcon = icon;
    return icon;
  }
}

/// The element of each styled entry, which drops the styles and the kit
/// theme kept so far on a hot reload, before its widget builds again.
class _EntryElement extends StatelessElement {
  _EntryElement(super.widget);

  @override
  void reassemble() {
    _EntryStyles._reset();
    super.reassemble();
  }
}

/// The corner radius of a [CalendarKitEntryBlock] and a
/// [CalendarKitEntryChip] at an end where the entry starts or ends.
const Radius _entryRadius = Radius.circular(4.0);

/// The width of the edge down the leading side of a [CalendarKitEntryBlock]
/// and a [CalendarKitEntryChip].
const double _entryEdgeWidth = 4.0;

/// The gap between that edge and the text of a [CalendarKitEntryBlock] and
/// a [CalendarKitEntryChip].
const double _entryTextGap = 4.0;

/// One entry's block in Week's or Day's timed grid: its [style]'s tint,
/// or where the style has none its edge at the calendar theme's
/// [CalendarThemeData.entryTintOpacity] over its surface, with a 4 px edge
/// in the style's edge colour down its leading side, its text, and an
/// arrow at each end the grid's hours cut. Rounded as a
/// [CalendarKitEntryChip] is, at an end where the entry starts or ends,
/// and square at an end it continues past or the hours cut. Drawn at the
/// calendar theme's [CalendarThemeData.pendingEntryOpacity] with a
/// progress indicator while [CalendarShownEntry.pending]. It draws no
/// icon but an occurrence's repeat mark.
///
/// An occurrence, an entry with a `CalendarEntry.occurrenceKey`, has the
/// calendar theme's [CalendarThemeData.repeatIcon] before its title, which
/// a screen reader hears as `CalendarLocalizations.repeatingEntryLabel`
/// words it.
///
/// A [CalendarBlockDetails.detailed] block, which a grid of one day column
/// shows, has its title and its times on its first line, the times
/// wrapping under a title too long for both, and a line for each of the
/// style's summaries under them; it shows the lines that fit whole below
/// the first. Any other block shows its title, and the style's first
/// summary when [CalendarBlockDetails.tall].
///
/// Its text and arrows draw in the [CalendarTheme] above it, as the view
/// around it does.
class CalendarKitEntryBlock<T> extends StatelessWidget {
  /// The block of [entry] in [style], as [details] decides it.
  const CalendarKitEntryBlock({
    super.key,
    required this.entry,
    required this.style,
    required this.details,
  });

  /// The entry the block shows, and whether it is pending.
  final CalendarShownEntry<T> entry;

  /// How the block draws its entry.
  final CalendarKitEntryStyle style;

  /// What the grid decides about the block's appearance.
  final CalendarBlockDetails details;

  @override
  StatelessElement createElement() {
    return _EntryElement(this);
  }

  @override
  Widget build(BuildContext context) {
    final styles = _EntryStyles.of(context);
    final item = entry.entry;
    // A Border, unlike a Padding, does not inset the box's child, so each
    // form's padding starts past the edge.
    Widget content = ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: details.continuesBefore || details.cutAtStart
            ? Radius.zero
            : _entryRadius,
        bottom: details.continuesAfter || details.cutAtEnd
            ? Radius.zero
            : _entryRadius,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _tintOf(style, styles.theme),
          border: Border(
            left: BorderSide(color: style.edge, width: _entryEdgeWidth),
          ),
        ),
        child: details.detailed
            ? _buildLines(
                context,
                item,
                styles,
                CalendarLocalizations.of(context),
              )
            : _buildCompact(context, item, styles),
      ),
    );
    if (details.cutAtStart || details.cutAtEnd) {
      content = Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          content,
          if (details.cutAtStart) styles.cutStart,
          if (details.cutAtEnd) styles.cutEnd,
        ],
      );
    }
    if (entry.pending) {
      content = Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          Opacity(opacity: styles.theme.pendingEntryOpacity, child: content),
          const Positioned(
            top: 2.0,
            right: 2.0,
            child: CalendarActivityIndicator(size: 12.0, strokeWidth: 2.0),
          ),
        ],
      );
    }
    return content;
  }

  /// The title and, when [CalendarBlockDetails.tall], the style's first
  /// summary, laid out at their natural height and clipped to the block,
  /// so a block shorter than its text does not overflow.
  Widget _buildCompact(
    BuildContext context,
    CalendarEntry<T> item,
    _EntryStyles styles,
  ) {
    final summaries = style.summaries;
    final summary = details.tall && summaries.isNotEmpty
        ? summaries.first
        : null;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minHeight: 0.0,
        maxHeight: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            _entryEdgeWidth + _entryTextGap,
            2.0,
            4.0,
            2.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _titleOf(
                item,
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: styles.blockTitle,
                ),
                styles.blockTitle,
                styles.theme,
                context,
              ),
              if (summary != null)
                Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: styles.blockSummary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The title and the times, then each of the style's summaries, one per
  /// line, as [_BlockLinesDelegate] paints them.
  Widget _buildLines(
    BuildContext context,
    CalendarEntry<T> item,
    _EntryStyles styles,
    CalendarLocalizations strings,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _entryEdgeWidth + _entryTextGap,
        3.0,
        6.0,
        3.0,
      ),
      child: Flow(
        delegate: const _BlockLinesDelegate(),
        children: <Widget>[
          Wrap(
            spacing: 8.0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _titleOf(
                item,
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: styles.detailedTitle,
                ),
                styles.detailedTitle,
                styles.theme,
                context,
              ),
              Text(
                strings.entryTimes(
                  item.start,
                  item.end,
                  details.hourLabelFormat,
                  isAllDay: item.isAllDay,
                ),
                maxLines: 1,
                style: styles.detail,
              ),
            ],
          ),
          for (final summary in style.summaries)
            Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.detail,
            ),
        ],
      ),
    );
  }
}

/// Lays a detailed block's lines out down its width, each at its natural
/// height, and paints the first line, clipped to the block when it is
/// taller, and each line after it while the lines down to its bottom fit,
/// so no line shows cut in half. The lines are laid out with the block,
/// so a block resized on each animation frame keeps the lines that fit
/// without a rebuild.
class _BlockLinesDelegate extends FlowDelegate {
  const _BlockLinesDelegate();

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    return BoxConstraints(maxWidth: constraints.maxWidth);
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    var top = 0.0;
    for (var i = 0; i < context.childCount; i++) {
      final height = context.getChildSize(i)!.height;
      if (i > 0 && top + height > context.size.height) {
        return;
      }
      context.paintChild(
        i,
        transform: Matrix4.translationValues(0.0, top, 0.0),
      );
      top += height;
    }
  }

  @override
  bool shouldRepaint(_BlockLinesDelegate oldDelegate) {
    return false;
  }
}

/// One entry's bar in one week of Month, or across its shown days in the
/// all-day strip of Week and Day: its [style]'s tint, or where the style
/// has none its edge at the calendar theme's
/// [CalendarThemeData.entryTintOpacity] over its surface, with a 4 px bar
/// in the style's edge colour along its leading side, rounded at an
/// end where the entry starts or ends and square where it continues. A
/// chip holds the title on one line; a [CalendarChipDetails.card] holds
/// the title over the style's icon, in its edge colour, and the entry's
/// times, the times alone where the style has no icon. It draws none of
/// the style's summaries. Drawn at the calendar theme's
/// [CalendarThemeData.pendingEntryOpacity] while pending.
///
/// An occurrence, an entry with a `CalendarEntry.occurrenceKey`, has the
/// calendar theme's [CalendarThemeData.repeatIcon] before its title, which
/// a screen reader hears as `CalendarLocalizations.repeatingEntryLabel`
/// words it.
///
/// Its text draws in the [CalendarTheme] above it, as the view around it
/// does.
class CalendarKitEntryChip<T> extends StatelessWidget {
  /// The bar of [entry] in [style], as [details] decides it.
  const CalendarKitEntryChip({
    super.key,
    required this.entry,
    required this.style,
    required this.details,
  });

  /// The entry the bar shows, and whether it is pending.
  final CalendarShownEntry<T> entry;

  /// How the bar draws its entry.
  final CalendarKitEntryStyle style;

  /// What the board or the strip decides about the bar's appearance.
  final CalendarChipDetails details;

  @override
  StatelessElement createElement() {
    return _EntryElement(this);
  }

  @override
  Widget build(BuildContext context) {
    final styles = _EntryStyles.of(context);
    final item = entry.entry;
    const radius = _entryRadius;
    final titleStyle = details.card ? styles.cardTitle : styles.chipTitle;
    final title = _titleOf(
      item,
      Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: titleStyle,
      ),
      titleStyle,
      styles.theme,
      context,
    );
    Widget bar = ClipRRect(
      borderRadius: BorderRadius.horizontal(
        left: details.continuesBefore ? Radius.zero : radius,
        right: details.continuesAfter ? Radius.zero : radius,
      ),
      child: ColoredBox(
        color: _tintOf(style, styles.theme),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              width: _entryEdgeWidth,
              child: ColoredBox(color: style.edge),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _entryTextGap),
                child: details.card
                    ? _buildCardLines(
                        title,
                        item,
                        styles,
                        CalendarLocalizations.of(context),
                      )
                    : Align(alignment: Alignment.centerLeft, child: title),
              ),
            ),
          ],
        ),
      ),
    );
    if (entry.pending) {
      bar = Opacity(opacity: styles.theme.pendingEntryOpacity, child: bar);
    }
    return bar;
  }

  /// A card's [title] over the style's icon and [item]'s times, as
  /// [CalendarLocalizations.entryTimes] writes them in the details' hour
  /// format, each line cut short where the day is too narrow for it.
  Widget _buildCardLines(
    Widget title,
    CalendarEntry<T> item,
    _EntryStyles styles,
    CalendarLocalizations strings,
  ) {
    final icon = style.icon;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        title,
        Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 11.0, color: style.edge),
              const SizedBox(width: 3.0),
            ],
            Flexible(
              child: Text(
                strings.entryTimes(
                  item.start,
                  item.end,
                  details.hourLabelFormat,
                  isAllDay: item.isAllDay,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: styles.cardTime,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

enum _CardAction { edit, delete }

/// One entry's card in Agenda's day list: a rounded box in its [style]'s
/// tint, or where the style has none its edge at the calendar theme's
/// [CalendarThemeData.entryTintOpacity] over its surface, holding the
/// style's icon in its edge colour and the
/// title, beside them a compact menu of Edit, for [onEdit], and Delete, for
/// [onDelete], holding those of the two given, and the style's summaries
/// joined by ", " on a line under them. Where the style has no icon, the
/// title keeps the icon's indent. It draws no edge.
///
/// With neither [onEdit] nor [onDelete] given the card has no menu, and the
/// title's row keeps the menu button's height, so the card's height stays
/// the same. The menu button shows no tooltip; a screen reader hears it as
/// [CalendarKitLocalizations.entryActionsLabel], and its items read
/// [CalendarKitLocalizations.editLabel] and
/// [CalendarKitLocalizations.deleteLabel]. The menu comes in and leaves on
/// the kit theme's [CalendarKitThemeData.quickMotion]. While
/// [CalendarShownEntry.pending] the card is drawn at the calendar theme's
/// [CalendarThemeData.pendingEntryOpacity] with a progress indicator, and
/// its menu is disabled. A strip [stripHeight] tall across
/// the card's top states [startsAt], and one across its bottom [endsAt],
/// where given, in the calendar's words (`CalendarLocalizations.startsAt`
/// and `CalendarLocalizations.endsAt`).
///
/// Its text, strips and menu draw in the [CalendarTheme] above it, as the
/// view around it does.
///
/// An occurrence, an entry with a `CalendarEntry.occurrenceKey`, has the
/// calendar theme's [CalendarThemeData.repeatIcon] before its title, which
/// a screen reader hears as `CalendarLocalizations.repeatingEntryLabel`
/// words it.
class CalendarKitEntryCard<T> extends StatelessWidget {
  /// The card of [entry] in [style], with the actions and the strips of
  /// those given.
  const CalendarKitEntryCard({
    super.key,
    required this.entry,
    required this.style,
    this.onEdit,
    this.onDelete,
    this.startsAt,
    this.endsAt,
  });

  /// The entry the card shows, and whether it is pending.
  final CalendarShownEntry<T> entry;

  /// How the card draws its entry.
  final CalendarKitEntryStyle style;

  /// What the menu's Edit does; null for no Edit.
  final VoidCallback? onEdit;

  /// What the menu's Delete does; null for no Delete.
  final VoidCallback? onDelete;

  /// The time the entry starts at, for one that starts before the hours
  /// its list shows; null for one that starts inside them.
  final String? startsAt;

  /// The time the entry ends at, for one that ends after the hours its
  /// list shows; null for one that ends inside them.
  final String? endsAt;

  /// The height of the strip stating [startsAt] or [endsAt]: the
  /// [calendarCardStripExtent] the day list places its current-time marker
  /// between and predicts a card by, a line of its text at the default
  /// text size and 4 px above and below it.
  static const double stripHeight = calendarCardStripExtent;

  /// The radius of the card's corners.
  static const double _radius = 16.0;

  /// The width of the icon column and the gap after it, which the title,
  /// where the style has no icon, and the line under it are indented by.
  static const double _iconIndent = 26.0;

  /// The size of the style's icon.
  static const double _iconSize = 18.0;

  /// The space around the title's row and the line of summaries.
  static const EdgeInsets _padding = EdgeInsets.fromLTRB(8.0, 2.0, 8.0, 8.0);

  /// The height of the title's row: the menu button's, at its compact
  /// size, which holds a title of one line or two at a text scale of 1.
  static const double _titleRowHeight = 40.0;

  /// The height a paragraph lays the line of summaries out at, at a text
  /// scale of 1 under Material 3's body text: the built-in calendar
  /// theme's [CalendarThemeData.entryCardSummaryStyle] font size times the
  /// height of [Typography.englishLike2021]'s body text, rounded to a whole
  /// pixel, as a paragraph rounds the ascent plus descent of its line.
  static final double _summaryLineHeight =
      (CalendarThemeData.builtIn.entryCardSummaryStyle.fontSize! *
              Typography.englishLike2021.bodyMedium!.height!)
          .roundToDouble();

  /// The height of a card in [style], its strips left out, at a text scale
  /// of 1 under Material 3's body text and the built-in calendar theme's
  /// card styles: its padding, the row of its title and menu button, and,
  /// where the style has summaries, their line laid out as one line. Agenda
  /// predicts a card it has not built by it.
  ///
  /// The card lays out at another height under another text scale, with
  /// summaries that wrap onto a second line, or under another body text
  /// height or card font size, since its title and summaries draw in the
  /// text style around it and the calendar theme's card styles.
  static double extentOf(CalendarKitEntryStyle style) {
    final summaries = style.summaries.isEmpty ? 0.0 : _summaryLineHeight;
    return _padding.vertical + _titleRowHeight + summaries;
  }

  @override
  StatelessElement createElement() {
    return _EntryElement(this);
  }

  @override
  Widget build(BuildContext context) {
    final styles = _EntryStyles.of(context);
    final strings = CalendarKitLocalizations.of(context);
    final item = entry.entry;
    final icon = style.icon;
    final summaries = style.summaries;
    final pending = entry.pending;
    final onEdit = this.onEdit;
    final onDelete = this.onDelete;
    final startsAt = this.startsAt;
    final endsAt = this.endsAt;
    final Widget menu;
    if (onEdit == null && onDelete == null) {
      menu = const SizedBox(height: _titleRowHeight);
    } else {
      final editLabel = strings.editLabel;
      final deleteLabel = strings.deleteLabel;
      menu = PopupMenuButton<_CardAction>(
        // No tooltip: its icon's label names the button.
        tooltip: "",
        enabled: !pending,
        popUpAnimationStyle: _EntryStyles._kitThemes.of(context).quickMotion,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        icon: styles.menuIconFor(strings.entryActionsLabel),
        color: styles.theme.surface,
        onSelected: (action) {
          switch (action) {
            case _CardAction.edit:
              onEdit?.call();
            case _CardAction.delete:
              onDelete?.call();
          }
        },
        itemBuilder: (context) {
          return <PopupMenuEntry<_CardAction>>[
            if (onEdit != null)
              PopupMenuItem<_CardAction>(
                value: _CardAction.edit,
                child: Text(editLabel),
              ),
            if (onDelete != null)
              PopupMenuItem<_CardAction>(
                value: _CardAction.delete,
                child: Text(deleteLabel),
              ),
          ];
        },
      );
    }
    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        color: _tintOf(style, styles.theme),
        borderRadius: BorderRadius.circular(_radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (startsAt != null)
            _strip(
              itemCardStartsAtKey(entry.id),
              CalendarLocalizations.of(context).startsAt(startsAt),
              styles,
              top: true,
            ),
          Padding(
            padding: _padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Icon(icon, size: _iconSize, color: style.edge),
                      const SizedBox(width: _iconIndent - _iconSize),
                    ] else
                      const SizedBox(width: _iconIndent),
                    Expanded(
                      child: _titleOf(
                        item,
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: styles.cardTitleText,
                        ),
                        styles.cardTitleText,
                        styles.theme,
                        context,
                      ),
                    ),
                    menu,
                  ],
                ),
                if (summaries.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      _iconIndent,
                      0.0,
                      8.0,
                      0.0,
                    ),
                    child: Text(
                      summaries.join(", "),
                      style: styles.cardSummary,
                    ),
                  ),
              ],
            ),
          ),
          if (endsAt != null)
            _strip(
              itemCardEndsAtKey(entry.id),
              CalendarLocalizations.of(context).endsAt(endsAt),
              styles,
              top: false,
            ),
        ],
      ),
    );
    if (pending) {
      card = Stack(
        children: <Widget>[
          Opacity(opacity: styles.theme.pendingEntryOpacity, child: card),
          Positioned(
            top: startsAt == null ? 8.0 : 8.0 + stripHeight,
            right: 48.0,
            child: const CalendarActivityIndicator(
              size: 12.0,
              strokeWidth: 2.0,
            ),
          ),
        ],
      );
    }
    return card;
  }

  /// A strip in the calendar theme's notice colour across the card's top,
  /// or its bottom where not [top], rounded as the card's corners there,
  /// holding [label] in its middle, [stripHeight] tall at any text size.
  static Widget _strip(
    Key key,
    String label,
    _EntryStyles styles, {
    required bool top,
  }) {
    return DecoratedBox(
      key: key,
      decoration: top ? styles.topStrip : styles.bottomStrip,
      child: SizedBox(
        height: stripHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Align(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.stripLabel,
            ),
          ),
        ),
      ),
    );
  }
}
