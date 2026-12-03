/// An app's calendar screen built from the package barrel alone: its own
/// scaffold, app bar and add button around the kit's workspace, over a
/// caching store of its own data source, payload, delegate and styled
/// builders.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

/// This file, from the package root, where `flutter test` runs.
const String thisFile =
    "test/calendar_kit/material/calendar_workspace_app_test.dart";

/// An app's payload: the room of a visit.
@immutable
final class Visit {
  const Visit(this.room);

  final String room;

  @override
  bool operator ==(Object other) {
    return other is Visit && other.room == room;
  }

  @override
  int get hashCode {
    return room.hashCode;
  }
}

/// The app's clock: 11:07 on Wednesday, April 22 2026.
DateTime visitClock() {
  return DateTime(2026, 4, 22, 11, 7);
}

final DateTime visitToday = DateTime(2026, 4, 22);
final DateTime visitTuesday = DateTime(2026, 4, 21);

const Color visitColor = Color(0xFF1B5E8C);
const Color draftVisitColor = Color(0xFF8C1B5E);

/// The draft of a new visit: in the lobby.
Visit draftVisitOf(CalendarCreateRange range) {
  return const Visit("Lobby");
}

/// The style of each visit: its colour for its edge.
CalendarKitEntryStyle visitStyleOf(CalendarEntry<Visit> entry) {
  return CalendarKitEntryStyle(edge: entry.color);
}

const CalendarKitEntryBuilders<Visit> visitBuilders =
    CalendarKitEntryBuilders<Visit>(styleOf: visitStyleOf);

/// A visit's fields: none, its payload the entry's.
final class VisitFields extends CalendarEntryFormFields<Visit> {
  VisitFields(super.session);

  @override
  Visit get payload {
    return session.entry.payload;
  }

  @override
  Map<Object, String> validate() {
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return const <Widget>[];
  }
}

final class VisitDelegate extends CalendarEntryFormDelegate<Visit> {
  const VisitDelegate();

  @override
  CalendarEntryFormFields<Visit> createFields(
    CalendarEntryFormSession<Visit> session,
  ) {
    return VisitFields(session);
  }
}

/// The app's data source, holding [visits] and recording each create.
class VisitSource implements CalendarDataSource<Visit> {
  VisitSource(List<CalendarEntry<Visit>> visits)
    : _visits = <CalendarEntry<Visit>>[...visits];

  final List<CalendarEntry<Visit>> _visits;
  final List<CalendarEntry<Visit>> created = <CalendarEntry<Visit>>[];

  @override
  Future<List<CalendarEntry<Visit>>> read(DateTime first, DateTime last) {
    final end = DateTime(last.year, last.month, last.day + 1);
    return Future<List<CalendarEntry<Visit>>>.value(<CalendarEntry<Visit>>[
      for (final visit in _visits)
        if (visit.start.isBefore(end) && visit.end.isAfter(first)) visit,
    ]);
  }

  @override
  Future<CalendarEntry<Visit>> create(CalendarEntry<Visit> draft) {
    final stored = draft.copyWith(id: "visit-${created.length}");
    created.add(stored);
    _visits.add(stored);
    return Future<CalendarEntry<Visit>>.value(stored);
  }

  @override
  Future<CalendarEntry<Visit>> replace(CalendarEntry<Visit> entry) {
    _visits
      ..removeWhere((visit) {
        return visit.id == entry.id;
      })
      ..add(entry);
    return Future<CalendarEntry<Visit>>.value(entry);
  }

  @override
  Future<void> delete(String id) {
    _visits.removeWhere((visit) {
      return visit.id == id;
    });
    return Future<void>.value();
  }
}

/// The app's calendar screen: its scaffold, app bar and add button around
/// the workspace, whose controller it makes and disposes.
class VisitScreen extends StatefulWidget {
  const VisitScreen({
    super.key,
    required this.source,
    required this.settings,
    required this.selectedDay,
  });

  final VisitSource source;
  final CalendarSettings settings;
  final DateTime selectedDay;

  @override
  State<VisitScreen> createState() {
    return VisitScreenState();
  }
}

class VisitScreenState extends State<VisitScreen> {
  late final CalendarWorkspaceController<Visit> controller =
      CalendarWorkspaceController<Visit>.caching(
        dataSource: widget.source,
        settings: widget.settings,
        view: CalendarViewKind.day,
        selectedDay: widget.selectedDay,
      );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Visits")),
      floatingActionButton: FloatingActionButton(
        tooltip: "Add visit",
        onPressed: () {
          controller.createOnSelectedDay();
        },
        child: const Icon(Icons.add),
      ),
      body: CalendarWorkspace<Visit>(
        controller: controller,
        delegate: const VisitDelegate(),
        draftPayloadOf: draftVisitOf,
        draftColor: draftVisitColor,
        entryStyleOf: visitStyleOf,
        blockBuilder: visitBuilders.block,
        chipBuilder: visitBuilders.chip,
        cardBuilder: visitBuilders.card,
        cardExtentOf: visitBuilders.cardExtent,
        clock: visitClock,
        bottomPadding: 80.0,
      ),
    );
  }
}

/// A visit [id] titled [title] from [start] to [end].
CalendarEntry<Visit> visit(
  String id,
  String title,
  DateTime start,
  DateTime end,
) {
  return CalendarEntry<Visit>(
    id: id,
    start: start,
    end: end,
    title: title,
    color: visitColor,
    payload: const Visit("Room 2"),
  );
}

/// Pumps the app's screen over [source] in [settings], on [selectedDay].
Future<VisitScreenState> pumpScreen(
  WidgetTester tester,
  VisitSource source, {
  CalendarSettings settings = const CalendarSettings(
    hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
  ),
  DateTime? selectedDay,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: VisitScreen(
        source: source,
        settings: settings,
        selectedDay: selectedDay ?? visitToday,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.state<VisitScreenState>(find.byType(VisitScreen));
}

/// The text button reading [label] in the open form.
Finder formButton(String label) {
  return find.descendant(
    of: find.byType(CalendarEntryForm<Visit>),
    matching: find.widgetWithText(TextButton, label),
  );
}

/// The open form's Save button.
Finder saveButton() {
  return find.descendant(
    of: find.byType(CalendarEntryForm<Visit>),
    matching: find.widgetWithText(FilledButton, "Save"),
  );
}

/// The calendar's block of the entry titled [title].
Finder entryTitled(String title) {
  return find.byWidgetPredicate((widget) {
    return widget is CalendarKitEntryBlock<Visit> &&
        widget.entry.entry.title == title;
  }, description: "the block of $title");
}

void main() {
  testWidgets("WA1 an app's add button asks the workspace's controller for "
      "a create on the selected day, whose form saves through the app's "
      "data source the draft of its payload and colour, which a tap on it "
      "in Day then edits", (tester) async {
    final source = VisitSource(<CalendarEntry<Visit>>[
      visit(
        "v",
        "Inspection",
        DateTime(2026, 4, 22, 10),
        DateTime(2026, 4, 22, 13),
      ),
    ]);
    final screen = await pumpScreen(tester, source);
    expect(find.byType(AppBar), findsOneWidget);
    expect(entryTitled("Inspection"), findsOneWidget);

    await tester.tap(find.byTooltip("Add visit"));
    await tester.pumpAndSettle();
    expect(find.text("New item"), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(CalendarEntryForm<Visit>),
        matching: find.descendant(
          of: find.widgetWithText(CalendarLabeledFormField, "Title"),
          matching: find.byType(TextField),
        ),
      ),
      "Delivery",
    );
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
    expect(find.byType(CalendarEntryForm<Visit>), findsNothing);
    final created = source.created.single;
    expect(created.start, DateTime(2026, 4, 22, 13));
    expect(created.end, DateTime(2026, 4, 22, 13, 15));
    expect(created.title, "Delivery");
    expect(created.payload, const Visit("Lobby"));
    expect(created.color, draftVisitColor);
    expect(screen.controller.store.storedEntry(created.id!), isNotNull);

    expect(screen.controller.calendar.view, CalendarViewKind.day);
    await tester.tap(entryTitled("Delivery"));
    await tester.pumpAndSettle();
    expect(find.text("Edit item"), findsOneWidget);
    expect(saveButton(), findsOneWidget);
  });

  testWidgets("WA2 under the history lock, a tap on a past visit in Day "
      "opens the read-only form, with Close and no Save", (tester) async {
    final source = VisitSource(<CalendarEntry<Visit>>[
      visit(
        "t",
        "Survey",
        DateTime(2026, 4, 21, 10),
        DateTime(2026, 4, 21, 11),
      ),
    ]);
    await pumpScreen(
      tester,
      source,
      settings: const CalendarSettings(
        lockPast: true,
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      ),
      selectedDay: visitTuesday,
    );
    await tester.tap(entryTitled("Survey"));
    await tester.pumpAndSettle();
    expect(find.text("Item"), findsOneWidget);
    expect(formButton("Close"), findsOneWidget);
    expect(saveButton(), findsNothing);
  });

  test("WA3 this file imports of this package only its barrel, beside "
      "Dart's, Flutter's, the test framework's and Material's own "
      "libraries, and no file by a relative path", () {
    final directives = <String>[
      for (final match in RegExp(
        r"^(?:import|export)\s+'([^']+)'",
        multiLine: true,
      ).allMatches(File(thisFile).readAsStringSync()))
        match.group(1)!,
    ];
    expect(
      directives,
      contains("package:widgets_extended/widgets_extended.dart"),
    );
    expect(<String>[
      for (final uri in directives)
        if (!uri.startsWith("dart:") &&
            !uri.startsWith("package:flutter/") &&
            !uri.startsWith("package:flutter_test/") &&
            !uri.startsWith("package:material_ui/") &&
            uri != "package:widgets_extended/widgets_extended.dart")
          uri,
    ], isEmpty);
  });
}
