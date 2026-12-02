/// The demo's builders: what the calendar's views draw for its items and
/// the loading and failure states, and the bundle the composition hands
/// them to the views in. Its items draw as the kit's styled entries
/// ([CalendarKitEntryBuilders]) in the style [harborEntryStyleOf] gives
/// each, Harbor's type colours and icon and the schema's summaries, and a
/// failed read in Harbor's look.
library;

import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'calendar_api_source.dart';
import 'calendar_item.dart';
import 'calendar_schema.dart';
import 'harbor_theme.dart';

/// The builders the composition passes the views; a null one gives the
/// view's default.
@immutable
class ItemBuilders {
  const ItemBuilders({
    this.block,
    this.chip,
    this.card,
    this.cardExtent,
    this.loading,
    this.failure,
  });

  /// Week's and Day's blocks.
  final CalendarBlockBuilder<ItemPayload>? block;

  /// Month's bars, in their chip and card forms, and the bars of the
  /// all-day strip of Week and Day.
  final CalendarChipBuilder<ItemPayload>? chip;

  /// Agenda's cards.
  final CalendarCardBuilder<ItemPayload>? card;

  /// Agenda's estimate of the height of [card]'s card of an entry, its
  /// strips left out, by which Agenda predicts a card it has not built.
  final double Function(ShownItem entry)? cardExtent;

  /// What each view shows while its days are read.
  final CalendarLoadingBuilder? loading;

  /// What each view shows when the read of its days failed.
  final CalendarFailureBuilder? failure;
}

/// Harbor's builders, every field set.
const ItemBuilders harborItemBuilders = ItemBuilders(
  block: harborBlockBuilder,
  chip: harborChipBuilder,
  card: harborCardBuilder,
  cardExtent: harborCardExtent,
  loading: harborLoadingBuilder,
  failure: harborFailureBuilder,
);

/// The kit's styled entries in the style [harborEntryStyleOf] gives each
/// item, one bundle, so each builder function below calls the same one.
const CalendarKitEntryBuilders<ItemPayload> _harborEntries =
    CalendarKitEntryBuilders<ItemPayload>(styleOf: harborEntryStyleOf);

/// The style the calendar draws [entry] in: its type's edge, tint and icon
/// ([harborTypeStyleOf]), and the summaries its type's schema gives its
/// fields, in the schema's summary-key order.
CalendarKitEntryStyle harborEntryStyleOf(CalendarItem entry) {
  final style = harborTypeStyleOf(entry.type);
  final schema = schemaOf(entry.type);
  final summaries = <String>[];
  for (final key in schema.summaryKeys) {
    final summary = schema.fieldOf(key)?.summaryOf(entry.fields[key]);
    if (summary != null) {
      summaries.add(summary);
    }
  }
  return CalendarKitEntryStyle(
    edge: style.edge,
    icon: style.icon,
    tint: style.tint,
    summaries: summaries,
  );
}

/// Agenda's estimate of the height of Harbor's card of [entry], its strips
/// left out, by which Agenda predicts a card it has not built: 6 px above
/// the title's 40 px row, 8 below it, and 17 for the line of summaries
/// where [harborEntryStyleOf] gives the entry some. That is 4 px above
/// [CalendarKitEntryCard.extentOf] of the entry's style with no summaries,
/// and 1 above it with some.
double harborCardExtent(ShownItem entry) {
  final summaries = harborEntryStyleOf(entry.entry).summaries.isEmpty
      ? 0.0
      : 17.0;
  return 6.0 + 40.0 + summaries + 8.0;
}

/// A [CalendarKitEntryBlock] of [entry] and [details].
Widget harborBlockBuilder(
  BuildContext context,
  ShownItem entry,
  CalendarBlockDetails details,
) {
  return _harborEntries.block(context, entry, details);
}

/// A [CalendarKitEntryChip] of [entry] and [details].
Widget harborChipBuilder(
  BuildContext context,
  ShownItem entry,
  CalendarChipDetails details,
) {
  return _harborEntries.chip(context, entry, details);
}

/// A [CalendarKitEntryCard] of [entry] with its strips and the actions
/// [details] hands it.
Widget harborCardBuilder(
  BuildContext context,
  ShownItem entry,
  CalendarCardDetails details,
) {
  return _harborEntries.card(context, entry, details);
}

/// The label of [entry]'s type, which names its kind to a screen reader on
/// Month's bars.
String? harborEntryKind(CalendarEntry<ItemPayload> entry) {
  return entry.type.label;
}

/// The calendar's progress indicator, [CalendarActivityIndicator]: centred
/// on the cover, and 16 square at the start of a day row.
Widget harborLoadingBuilder(BuildContext context, CalendarLoadingState state) {
  switch (state.site) {
    case CalendarStateSite.cover:
      return const CalendarActivityIndicator();
    case CalendarStateSite.dayRow:
      return const Align(
        alignment: Alignment.centerLeft,
        child: CalendarActivityIndicator(size: 16.0, strokeWidth: 2.0),
      );
  }
}

/// A [_HarborFailure] of [state]: the sentence [readFailureMessage] gives
/// for its error and a Retry.
Widget harborFailureBuilder(BuildContext context, CalendarFailureState state) {
  return _HarborFailure(state: state);
}

/// What a failed read draws its sentence with, made from one
/// [CalendarThemeData] by [forTheme] and never changed.
@immutable
class _HarborStyles {
  _HarborStyles._(this.theme)
    : message = theme.messageStyle.copyWith(color: theme.error);

  /// The styles of [theme]: those made for it before, or for a theme `==`
  /// to it last, so an equal theme makes none.
  static _HarborStyles forTheme(CalendarThemeData theme) {
    final kept = _memo[theme];
    if (kept != null) {
      return kept;
    }
    final last = _last;
    final styles = last != null && last.theme == theme
        ? last
        : _HarborStyles._(theme);
    _memo[theme] = styles;
    _last = styles;
    return styles;
  }

  /// The styles of the theme above [context], which [context] then depends
  /// on.
  static _HarborStyles of(BuildContext context) {
    return forTheme(CalendarTheme.of(context));
  }

  static Expando<_HarborStyles> _memo = Expando<_HarborStyles>();
  static _HarborStyles? _last;

  /// Drops the styles made so far, which keep the code that made them
  /// across a hot reload, so the next read makes them again.
  static void _reset() {
    _memo = Expando<_HarborStyles>();
    _last = null;
  }

  final CalendarThemeData theme;

  /// A failed read's sentence.
  final TextStyle message;
}

/// The element of [_HarborFailure], which drops the styles made so far on
/// a hot reload, before its widget builds again.
class _HarborElement extends StatelessElement {
  _HarborElement(super.widget);

  @override
  void reassemble() {
    _HarborStyles._reset();
    super.reassemble();
  }
}

/// A failed read's sentence, [readFailureMessage] of the state's error, in
/// the theme's message style and error colour, and a Retry that reads the
/// days again: a column centred on the cover, a row in a day row.
class _HarborFailure extends StatelessWidget {
  const _HarborFailure({required this.state});

  final CalendarFailureState state;

  @override
  StatelessElement createElement() {
    return _HarborElement(this);
  }

  @override
  Widget build(BuildContext context) {
    final styles = _HarborStyles.of(context);
    final message = readFailureMessage(state.error);
    final retry = TextButton(
      onPressed: state.retry,
      child: const Text("Retry"),
    );
    switch (state.site) {
      case CalendarStateSite.cover:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: styles.message,
              ),
            ),
            const SizedBox(height: 12.0),
            retry,
          ],
        );
      case CalendarStateSite.dayRow:
        return Row(
          children: <Widget>[
            Expanded(child: Text(message, style: styles.message)),
            retry,
          ],
        );
    }
  }
}
