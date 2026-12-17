/// How a calendar lays out its card and its view: the built-in layout's
/// inset rounded panel, and a host's layout builder, which takes each
/// view's card unpadded and unpainted beside the view's body.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/composition/calendar_card.dart';
import 'package:widgets_extended/calendar/composition/calendar_header.dart';
import 'package:widgets_extended/calendar/composition/calendar_layout.dart';
import 'package:widgets_extended/calendar/composition/calendar_view.dart';
import 'package:widgets_extended/calendar/presentation/calendar_theme.dart';
import 'package:widgets_extended/calendar/views/day_list.dart';
import 'package:widgets_extended/calendar/views/month_board.dart';
import 'package:widgets_extended/calendar/views/timed_grid.dart';
import 'package:widgets_extended/scheduling/store/memory_calendar_store.dart';

/// 11:07 on Tuesday April 21 2026.
DateTime fixedClock() {
  return DateTime(2026, 4, 21, 11, 7);
}

/// A calendar of an empty store on [controller], 800 by 600, with
/// [layoutBuilder] and [showsHeader].
Future<void> pumpCalendar(
  WidgetTester tester,
  CalendarController controller, {
  CalendarLayoutBuilder? layoutBuilder,
  bool showsHeader = true,
}) async {
  final store = MemoryCalendarStore<String>();
  addTearDown(store.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: CalendarView<String>(
        store: store,
        controller: controller,
        clock: fixedClock,
        showsHeader: showsHeader,
        layoutBuilder: layoutBuilder,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A controller on [view], disposed when the test ends.
CalendarController controllerOn(WidgetTester tester, CalendarViewKind view) {
  final controller = CalendarController(view: view);
  addTearDown(controller.dispose);
  return controller;
}

/// The panels the calendar paints: boxes of the surface colour of the
/// theme the calendar draws with, which it inserts under itself, with
/// corners of 16.
Finder panels(WidgetTester tester) {
  final surface = CalendarTheme.of(
    tester.element(find.byType(CalendarHeader).first),
  ).surface;
  return find.byWidgetPredicate((widget) {
    if (widget is! DecoratedBox) {
      return false;
    }
    final decoration = widget.decoration;
    return decoration is BoxDecoration &&
        decoration.color == surface &&
        decoration.borderRadius == BorderRadius.circular(16.0);
  });
}

/// A layout of the card, where there is one, over the body, with no room
/// around either.
Widget flush(BuildContext context, CalendarLayoutDetails details) {
  final card = details.card;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      ?card,
      Expanded(child: details.body),
    ],
  );
}

void main() {
  testWidgets("LO1 the built-in layout insets each view's card on a rounded "
      "panel over the view's body", (tester) async {
    final controller = controllerOn(tester, CalendarViewKind.agenda);
    await pumpCalendar(tester, controller);
    expect(panels(tester), findsOneWidget);
    var panel = tester.getRect(panels(tester));
    expect(panel.left, 16.0);
    expect(panel.top, 12.0);
    expect(panel.right, 800.0 - 16.0);
    expect(
      tester.getRect(find.byType(CalendarCard<String>)),
      panel,
      reason: "the card fills its panel",
    );
    expect(tester.getRect(find.byType(DayList<String>)).top, panel.bottom);

    controller.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    panel = tester.getRect(panels(tester));
    expect(panel.left, 16.0);
    expect(panel.top, 12.0);
    expect(
      tester.getRect(find.byType(TimedGrid<String>)).top,
      panel.bottom + 8.0,
    );

    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    panel = tester.getRect(panels(tester));
    expect(panel.left, 16.0);
    expect(panel.top, 12.0);
    expect(tester.getRect(find.byType(CalendarHeaderCard)), panel);
    expect(
      tester.getRect(find.byType(TimedGrid<String>)).top,
      panel.bottom + 8.0,
    );

    controller.view = CalendarViewKind.month;
    await tester.pumpAndSettle();
    panel = tester.getRect(panels(tester));
    expect(panel.left, 16.0);
    expect(panel.top, 12.0);
    expect(
      tester.getRect(find.byType(MonthBoard<String>)).top,
      panel.bottom + 8.0,
    );
  });

  testWidgets("LO2 a layout builder takes each view's kind, its card and "
      "its body, and no card in Week and Month where the calendar shows no "
      "header", (tester) async {
    final controller = controllerOn(tester, CalendarViewKind.agenda);
    final taken = <CalendarLayoutDetails>[];
    Widget record(BuildContext context, CalendarLayoutDetails details) {
      taken.add(details);
      return flush(context, details);
    }

    await pumpCalendar(tester, controller, layoutBuilder: record);
    expect(taken.last.view, CalendarViewKind.agenda);
    expect(taken.last.card, isNotNull);
    for (final view in <CalendarViewKind>[
      CalendarViewKind.day,
      CalendarViewKind.week,
      CalendarViewKind.month,
    ]) {
      controller.view = view;
      await tester.pumpAndSettle();
      expect(taken.last.view, view);
      expect(taken.last.card, isNotNull, reason: "$view shows a card");
    }

    await pumpCalendar(
      tester,
      controller,
      layoutBuilder: record,
      showsHeader: false,
    );
    expect(taken.last.view, CalendarViewKind.month);
    expect(taken.last.card, isNull);
    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    expect(taken.last.view, CalendarViewKind.week);
    expect(taken.last.card, isNull);
    controller.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    expect(
      taken.last.card,
      isNotNull,
      reason: "Agenda keeps its calendar card without a header",
    );
  });

  testWidgets("LO3 a layout builder's card is unpadded and unpainted, so a "
      "host lays it edge to edge", (tester) async {
    final controller = controllerOn(tester, CalendarViewKind.agenda);
    await pumpCalendar(tester, controller, layoutBuilder: flush);
    var card = tester.getRect(find.byType(CalendarCard<String>));
    expect(card.topLeft, Offset.zero);
    expect(card.width, 800.0);
    expect(panels(tester), findsNothing);
    expect(tester.getRect(find.byType(DayList<String>)).top, card.bottom);

    controller.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    card = tester.getRect(find.byType(CalendarHeaderCard));
    expect(card.topLeft, Offset.zero);
    expect(card.width, 800.0);
    expect(panels(tester), findsNothing);
    expect(tester.getRect(find.byType(TimedGrid<String>)).top, card.bottom);
  });

  testWidgets("LO4 an Agenda header gap that is negative or not finite "
      "throws an ArgumentError naming agendaHeaderGap, after a bottom "
      "padding's", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    Widget calendar({double bottomPadding = 0.0, double gap = 0.0}) {
      return MaterialApp(
        home: CalendarView<String>(
          store: store,
          clock: fixedClock,
          bottomPadding: bottomPadding,
          agendaHeaderGap: gap,
        ),
      );
    }

    for (final gap in <double>[-1.0, double.nan, double.infinity]) {
      await tester.pumpWidget(calendar(gap: gap));
      final error = tester.takeException();
      expect(error, isA<ArgumentError>(), reason: "$gap");
      expect((error as ArgumentError).name, "agendaHeaderGap");
    }
    await tester.pumpWidget(calendar(bottomPadding: -1.0, gap: -1.0));
    final error = tester.takeException();
    expect(error, isA<ArgumentError>());
    expect((error as ArgumentError).name, "bottomPadding");
  });
}
