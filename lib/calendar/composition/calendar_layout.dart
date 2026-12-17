/// How a calendar lays out each view from its parts, the card at the
/// view's top and the view's body, and the layout built in.
library;

import 'package:flutter/widgets.dart';

import '../presentation/calendar_theme.dart';
import 'calendar_header.dart';

/// Lays out a view of a calendar from the parts [details] holds: the card
/// at the view's top and the view's body.
///
/// The calendar calls it on each of its builds, with a context under the
/// [CalendarTheme] the calendar draws with. The builder places
/// [CalendarLayoutDetails.body] once, in a box of bounded height such as
/// an [Expanded] child of a [Column], and [CalendarLayoutDetails.card],
/// where it is not null, once, as tall as it asks to be. A part keeps its
/// state across builds only while the builder places it in the same place
/// of the tree it returns.
typedef CalendarLayoutBuilder =
    Widget Function(BuildContext context, CalendarLayoutDetails details);

/// The parts of a view of a calendar, which a [CalendarLayoutBuilder] lays
/// out.
@immutable
final class CalendarLayoutDetails {
  /// The parts of [view]: its [card], where it shows one, and its [body].
  const CalendarLayoutDetails({
    required this.view,
    required this.card,
    required this.body,
  });

  /// The view the calendar shows.
  final CalendarViewKind view;

  /// The card at the view's top, with no room around it and no background
  /// of its own: in Agenda and Day the calendar card, whose month folds into
  /// the week strip, under the header; in Week and Month the header card,
  /// the header with the month picker coming in under it. Null in Week and
  /// Month where the calendar shows no header (`CalendarView.showsHeader`).
  final Widget? card;

  /// The view under the card: Agenda's day list, Week's and Day's timed
  /// grid, or Month's board.
  final Widget body;
}

/// The built-in layout: the card on a panel of the theme's
/// [CalendarThemeData.surface] with corners of 16, inset 16 from the sides
/// and 12 from the top, and, but in Agenda, whose day list starts at the
/// panel's bottom, 8 above the body, which fills the rest of the height.
Widget defaultCalendarLayoutBuilder(
  BuildContext context,
  CalendarLayoutDetails details,
) {
  final card = details.card;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (card != null)
        Padding(
          padding: EdgeInsets.fromLTRB(
            16.0,
            12.0,
            16.0,
            details.view == CalendarViewKind.agenda ? 0.0 : 8.0,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: CalendarTheme.of(context).surface,
              borderRadius: BorderRadius.circular(16.0),
            ),
            child: card,
          ),
        ),
      Expanded(child: details.body),
    ],
  );
}
