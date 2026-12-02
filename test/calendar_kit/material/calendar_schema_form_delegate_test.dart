/// The schema delegate: the control of each kind of field, the required
/// and link messages, the payload its values make, the values an entry's
/// payload gives, the specs it refuses, and the read-only form.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_driver.dart';
import 'schedule_harness.dart';

/// The payload of the entries these tests store: a schema delegate's values
/// as they are.
typedef Values = Map<String, Object?>;

const DefaultCalendarKitLocalizations strings =
    DefaultCalendarKitLocalizations();

/// A field of each kind: Status, a required choice of no default, Owner,
/// Notes, Guests, Link and Private.
const List<CalendarFormFieldSpec> sixKinds = <CalendarFormFieldSpec>[
  CalendarFormFieldSpec.choice(
    key: "status",
    label: "Status",
    required: true,
    choices: <CalendarFormChoice>[
      CalendarFormChoice("active", "Active"),
      CalendarFormChoice("done", "Done"),
    ],
  ),
  CalendarFormFieldSpec.text(key: "owner", label: "Owner"),
  CalendarFormFieldSpec.longText(key: "notes", label: "Notes"),
  CalendarFormFieldSpec.textList(key: "guests", label: "Guests"),
  CalendarFormFieldSpec.url(key: "link", label: "Link"),
  CalendarFormFieldSpec.boolean(key: "private", label: "Private"),
];

/// The schema delegate of [fields], whose payload is its values, reading an
/// entry's values with [valuesOf].
CalendarSchemaFormDelegate<Values> schemaOf({
  List<CalendarFormFieldSpec> fields = sixKinds,
  Values Function(Values payload)? valuesOf,
}) {
  return CalendarSchemaFormDelegate<Values>(
    fields: fields,
    payloadOf: (values) {
      return values;
    },
    valuesOf: valuesOf,
  );
}

/// An entry [id] titled [title] from 9:00 to 10:00 on Wednesday, of
/// [payload].
CalendarEntry<Values> stored(String id, String title, Values payload) {
  return CalendarEntry<Values>(
    id: id,
    start: at(9),
    end: at(10),
    title: title,
    color: noteColor,
    payload: payload,
  );
}

/// Lays the test out tall enough for the whole form and opens what [open]
/// shows from the Show button, letting it settle.
Future<void> pumpOpener(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) open,
) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800.0, 2400.0);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return Center(
              child: TextButton(
                onPressed: () {
                  open(context);
                },
                child: const Text("Show"),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text("Show"));
  await tester.pumpAndSettle();
}

/// The create form over [store] from [hour] to an hour later on
/// Wednesday, of [delegate].
Future<Object?> Function(BuildContext context) createOver(
  CalendarStore<Values> store,
  CalendarEntryFormDelegate<Values> delegate, {
  int hour = 9,
}) {
  return (context) {
    return showCalendarEntryCreateForm<Values>(
      context,
      store: store,
      range: CalendarCreateRange(start: at(hour), end: at(hour + 1)),
      payload: const <String, Object?>{},
      color: noteColor,
      delegate: delegate,
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      now: wednesdayStart,
    );
  };
}

Finder dropdownFinder() {
  return find.byType(DropdownButtonFormField<Object>);
}

Finder saveFinder() {
  return find.widgetWithText(FilledButton, "Save");
}

/// The text field labelled [label]'s message [message].
Finder messageUnder(String label, String message) {
  return find.descendant(of: fieldFinder(label), matching: find.text(message));
}

/// Picks the option labelled [label] of the form's dropdown.
Future<void> choose(WidgetTester tester, String label) async {
  await tester.tap(dropdownFinder());
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// Fills the six kinds' form: the title, Status [status], Owner [owner],
/// Notes, Guests, Link [link], and Private turned on.
Future<void> fill(
  WidgetTester tester, {
  String status = "Active",
  String owner = "",
  String link = "https://example.org",
}) async {
  await tester.enterText(fieldFinder("Title"), "Review");
  await choose(tester, status);
  await tester.enterText(fieldFinder("Owner"), owner);
  await tester.enterText(fieldFinder("Notes"), "Bring slides");
  await tester.enterText(fieldFinder("Guests"), "Ann, , Bo ,");
  await tester.enterText(fieldFinder("Link"), link);
  await tester.tap(find.widgetWithText(SwitchListTile, "Private"));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("SD1 each kind of field shows its control: a dropdown of its "
      "options, a one-line text, a text of two to four lines, a one-line "
      "list with its helper, a link field of a URL keyboard, and a "
      "switch", (tester) async {
    final store = MemoryCalendarStore<Values>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store, schemaOf()));

    expect(dropdownFinder(), findsOneWidget);
    final dropdown = tester.widget<DropdownButton<Object>>(
      find.descendant(
        of: dropdownFinder(),
        matching: find.byType(DropdownButton<Object>),
      ),
    );
    expect(
      <String?>[for (final item in dropdown.items!) (item.child as Text).data],
      <String>["Active", "Done"],
    );
    expect(
      find.descendant(of: dropdownFinder(), matching: find.text("Status")),
      findsOneWidget,
    );

    final owner = tester.widget<TextField>(fieldFinder("Owner"));
    expect(owner.minLines, isNull);
    expect(owner.maxLines, 1);
    expect(owner.keyboardType, TextInputType.text);

    final notes = tester.widget<TextField>(fieldFinder("Notes"));
    expect(notes.minLines, 2);
    expect(notes.maxLines, 4);

    final guests = tester.widget<TextField>(fieldFinder("Guests"));
    expect(guests.maxLines, 1);
    expect(guests.decoration!.helperText, strings.textListHelper);
    expect(owner.decoration!.helperText, isNull);

    final link = tester.widget<TextField>(fieldFinder("Link"));
    expect(link.maxLines, 1);
    expect(link.keyboardType, TextInputType.url);

    expect(find.widgetWithText(SwitchListTile, "Private"), findsOneWidget);
  });

  testWidgets("SD2 Save with a required choice blank shows its message "
      "under its dropdown and writes nothing", (tester) async {
    final store = MemoryCalendarStore<Values>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store, schemaOf()));
    await tester.enterText(fieldFinder("Title"), "Review");
    expect(
      find.descendant(
        of: dropdownFinder(),
        matching: find.text("Status is required."),
      ),
      findsNothing,
    );

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    expect(store.entriesOn(wednesday), isEmpty);
    expect(find.byType(CalendarEntryForm<Values>), findsOneWidget);
    expect(
      find.descendant(
        of: dropdownFinder(),
        matching: find.text("Status is required."),
      ),
      findsOneWidget,
    );
  });

  testWidgets("SD3 the payload holds a choice's and a switch's value, each "
      "text that is not empty, and a list's trimmed names, and leaves an "
      "empty text out", (tester) async {
    final store = MemoryCalendarStore<Values>();
    addTearDown(store.dispose);
    var hour = 9;
    await pumpOpener(tester, (context) {
      return createOver(store, schemaOf(), hour: hour)(context);
    });
    await fill(tester);
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    expect(find.byType(CalendarEntryForm<Values>), findsNothing);
    expect(store.entriesOn(wednesday).single.entry.payload, <String, Object?>{
      "status": "active",
      "notes": "Bring slides",
      "guests": <String>["Ann", "Bo"],
      "link": "https://example.org",
      "private": true,
    });

    hour = 11;
    await tester.tap(find.text("Show"));
    await tester.pumpAndSettle();
    await fill(tester, owner: "Kim");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    final second = store.entriesOn(wednesday).singleWhere((shown) {
      return shown.entry.start == at(11);
    });
    expect(second.entry.payload, <String, Object?>{
      "status": "active",
      "owner": "Kim",
      "notes": "Bring slides",
      "guests": <String>["Ann", "Bo"],
      "link": "https://example.org",
      "private": true,
    });
  });

  testWidgets("SD4 a link that is not http or https shows its message after "
      "Save and writes nothing", (tester) async {
    final store = MemoryCalendarStore<Values>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store, schemaOf()));
    await fill(tester, link: "ftp://example.org");
    expect(messageUnder("Link", strings.urlInvalidMessage), findsNothing);

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    expect(store.entriesOn(wednesday), isEmpty);
    expect(find.byType(CalendarEntryForm<Values>), findsOneWidget);
    expect(messageUnder("Link", strings.urlInvalidMessage), findsOneWidget);
  });

  testWidgets("SD5 the payload's values replace the defaults, a choice none "
      "of whose options it holds shows no selection and leaves the payload, "
      "and a value of another type is dropped", (tester) async {
    const fields = <CalendarFormFieldSpec>[
      CalendarFormFieldSpec.choice(
        key: "status",
        label: "Status",
        choices: <CalendarFormChoice>[
          CalendarFormChoice("active", "Active"),
          CalendarFormChoice("done", "Done"),
        ],
        defaultValue: "active",
      ),
      CalendarFormFieldSpec.text(
        key: "owner",
        label: "Owner",
        defaultValue: "Ann",
      ),
      CalendarFormFieldSpec.text(
        key: "place",
        label: "Place",
        defaultValue: "Hall",
      ),
      CalendarFormFieldSpec.text(key: "room", label: "Room"),
      CalendarFormFieldSpec.textList(
        key: "guests",
        label: "Guests",
        defaultValue: <String>["Kim"],
      ),
      CalendarFormFieldSpec.boolean(
        key: "private",
        label: "Private",
        defaultValue: false,
      ),
    ];
    final store = MemoryCalendarStore<Values>(
      entries: <CalendarEntry<Values>>[
        stored("a", "Review", <String, Object?>{
          "status": "archived",
          "owner": "Bo",
          "room": 7,
          "guests": <Object?>["Lu", "Max"],
        }),
      ],
    );
    addTearDown(store.dispose);
    var delegate = schemaOf(
      fields: fields,
      valuesOf: (payload) {
        return payload;
      },
    );
    await pumpOpener(tester, (context) {
      return showCalendarEntryEditForm<Values>(
        context,
        store: store,
        id: "a",
        delegate: delegate,
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayStart,
      );
    });

    expect(fieldText(tester, "Owner"), "Bo");
    expect(fieldText(tester, "Place"), "Hall");
    expect(fieldText(tester, "Room"), "");
    expect(fieldText(tester, "Guests"), "Lu, Max");
    expect(
      tester.state<FormFieldState<Object>>(dropdownFinder()).value,
      isNull,
    );

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(store.storedEntry("a")!.payload, <String, Object?>{
      "owner": "Bo",
      "place": "Hall",
      "guests": <String>["Lu", "Max"],
      "private": false,
    });

    // With no function of the payload, the fields start at their defaults.
    delegate = schemaOf(fields: fields);
    await tester.tap(find.text("Show"));
    await tester.pumpAndSettle();
    expect(fieldText(tester, "Owner"), "Ann");
    expect(fieldText(tester, "Guests"), "Kim");
  });

  test("SD6 two specs of one key, a choice of no options and a choice of two "
      "options of one value each throw an ArgumentError naming fields", () {
    final namesFields = isA<ArgumentError>().having(
      (error) {
        return error.name;
      },
      "name",
      "fields",
    );
    expect(() {
      schemaOf(
        fields: const <CalendarFormFieldSpec>[
          CalendarFormFieldSpec.text(key: "owner", label: "Owner"),
          CalendarFormFieldSpec.url(key: "owner", label: "Link"),
        ],
      );
    }, throwsA(namesFields));
    expect(() {
      schemaOf(
        fields: const <CalendarFormFieldSpec>[
          CalendarFormFieldSpec.choice(
            key: "status",
            label: "Status",
            choices: <CalendarFormChoice>[],
          ),
        ],
      );
    }, throwsA(namesFields));
    expect(() {
      schemaOf(
        fields: const <CalendarFormFieldSpec>[
          CalendarFormFieldSpec.choice(
            key: "status",
            label: "Status",
            choices: <CalendarFormChoice>[
              CalendarFormChoice("active", "Active"),
              CalendarFormChoice("active", "Busy"),
            ],
          ),
        ],
      );
    }, throwsA(namesFields));
    expect(schemaOf, returnsNormally);
  });

  testWidgets("SD7 in the read-only form no control takes input", (
    tester,
  ) async {
    final store = MemoryCalendarStore<Values>(
      entries: <CalendarEntry<Values>>[
        stored("a", "Review", <String, Object?>{
          "status": "done",
          "owner": "Bo",
          "private": true,
        }),
      ],
    );
    addTearDown(store.dispose);
    await pumpOpener(tester, (context) {
      return showCalendarEntryDetails<Values>(
        context,
        store: store,
        id: "a",
        delegate: schemaOf(
          valuesOf: (payload) {
            return payload;
          },
        ),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayStart,
      );
    });

    expect(
      tester
          .widget<DropdownButtonFormField<Object>>(dropdownFinder())
          .onChanged,
      isNull,
    );
    final texts = tester.widgetList<TextField>(find.byType(TextField));
    expect(texts, hasLength(5));
    expect(
      <bool?>[for (final text in texts) text.enabled],
      <bool>[false, false, false, false, false],
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, "Private"),
          )
          .onChanged,
      isNull,
    );
  });
}
