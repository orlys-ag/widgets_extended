/// An entry's form: its three openers and what they complete with, Save,
/// Delete and the read-only form, its words, a refused write, a blank
/// title and a refused overlap, its routes' and its snack bar's motions,
/// the reveal of the first message, the schedule's summary, its checks
/// again at each minute and at a change of the store, a change of the
/// entry's kind, the life of its fields, a widget rebuilt with another
/// entry or store, and its fields' rebuilds.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/views/time_picker.dart'
    show timePickerHourRowKey;
import 'package:widgets_extended/calendar/views/week_strip.dart'
    show weekStripDayKey;
import 'package:widgets_extended/calendar_kit/foundation/calendar_entry_form_delegate.dart'
    show entryFormScrollPadding;
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show formKindKey, formKindPickerKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show
        scheduleEndErrorKey,
        scheduleEndKey,
        scheduleStartErrorKey,
        scheduleStartKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_heading.dart'
    show scheduleZoneKey;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_overlap_notice.dart'
    show scheduleOverlapCardKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_driver.dart';
import 'schedule_harness.dart';

const Color placeColor = Color(0xFF225588);

final DateTime thursday = DateTime(2026, 4, 23);

/// One field, Place, whose text is the payload and which refuses
/// "Nowhere"; its edits report to the session.
final class PlaceFields extends CalendarEntryFormFields<String> {
  PlaceFields(super.session)
    : place = TextEditingController(text: session.entry.payload) {
    var text = place.text;
    place.addListener(() {
      if (place.text == text) {
        return;
      }
      text = place.text;
      onEdit();
    });
  }

  final TextEditingController place;
  final FocusNode focus = FocusNode(debugLabel: "Place");

  /// What an edit of the place does: reports it to the session.
  void onEdit() {
    session.fieldEdited("place");
  }

  @override
  String get payload {
    return place.text;
  }

  @override
  Map<Object, String> validate() {
    if (place.text.trim() == "Nowhere") {
      return const <Object, String>{"place": "Pick a real place."};
    }
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return <Widget>[
      session.field(
        "place",
        focusNode: focus,
        child: ListenableBuilder(
          listenable: place,
          builder: (context, child) {
            return TextField(
              controller: place,
              focusNode: focus,
              scrollPadding: session.scrollPadding,
              enabled: !session.locked,
              decoration: InputDecoration(
                labelText: "Place",
                errorText: session.messageOf("place"),
              ),
            );
          },
        ),
      ),
    ];
  }

  @override
  void dispose() {
    place.dispose();
    focus.dispose();
    super.dispose();
  }
}

/// A delegate of [fields], whose refused writes [refusal] words and whose
/// failed deletes [deleteFailure] words, each the default where null.
final class TestDelegate extends CalendarEntryFormDelegate<String> {
  TestDelegate({
    this.fields = PlaceFields.new,
    this.refusal,
    this.deleteFailure,
  });

  final CalendarEntryFormFields<String> Function(
    CalendarEntryFormSession<String> session,
  )
  fields;
  final CalendarEntryFormRefusal? Function(Object error)? refusal;
  final String? Function(Object error)? deleteFailure;

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return fields(session);
  }

  @override
  CalendarEntryFormRefusal? refusalOf(Object error) {
    final refusal = this.refusal;
    return refusal == null ? super.refusalOf(error) : refusal(error);
  }

  @override
  String? deleteFailureMessageOf(Object error) {
    final deleteFailure = this.deleteFailure;
    return deleteFailure == null
        ? super.deleteFailureMessageOf(error)
        : deleteFailure(error);
  }
}

/// A store exception of no kind the store names.
final class TestStoreException extends CalendarStoreException {
  const TestStoreException();
}

/// A store whose writes fail with what [failure] makes at each call, in
/// the zone the call runs in.
final class FailingStore extends MemoryCalendarStore<String> {
  FailingStore(this.failure, {super.entries, super.hours});

  final Object Function() failure;

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) async {
    throw failure();
  }

  @override
  Future<CalendarEntry<String>> update(CalendarEntry<String> entry) async {
    throw failure();
  }

  @override
  Future<void> requestDelete(String id) async {
    throw failure();
  }
}

/// The kit's English strings with Save, the delete confirmation's title and
/// the hours' message of their own.
final class KeepWords extends DefaultCalendarKitLocalizations {
  const KeepWords();

  @override
  String get saveLabel {
    return "Keep";
  }

  @override
  String get deleteConfirmationTitle {
    return "Remove note?";
  }

  @override
  String get scheduleOutsideHoursMessage {
    return "Off hours.";
  }
}

class WordsDelegate extends LocalizationsDelegate<CalendarKitLocalizations> {
  const WordsDelegate(this.words);

  final CalendarKitLocalizations words;

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(words);
  }

  @override
  bool shouldReload(WordsDelegate old) {
    return words != old.words;
  }
}

/// What the last tap on Open answered.
late Future<Object?> opened;

const Color meetingColor = Color(0xFF1188AA);
const Color callColor = Color(0xFFAA3311);

/// The kinds the picker tests offer: a Meeting in Room A, described, and a
/// Call on the phone, not.
const List<CalendarEntryKind<String>> pickerKinds = <CalendarEntryKind<String>>[
  CalendarEntryKind<String>(
    label: "Meeting",
    payload: "Room A",
    color: meetingColor,
    icon: Icons.groups,
    description: "Talk it through.",
  ),
  CalendarEntryKind<String>(
    label: "Call",
    payload: "Phone",
    color: callColor,
    icon: Icons.call,
  ),
];

/// Place fields that name their kind after their payload: a Meeting in
/// Room A and a Call on the phone, as [pickerKinds] give them.
final class NamedKindFields extends PlaceFields {
  NamedKindFields(super.session);

  @override
  String? get kindLabel {
    return switch (session.entry.payload) {
      "Room A" => "Meeting",
      "Phone" => "Call",
      _ => null,
    };
  }
}

/// The create form over [store] from Wednesday's 9:00 to 10:00 that opens
/// on a picker of [kinds], its fields made by [delegate] or else a
/// [TestDelegate]'s, drawn and moving as [theme] says.
Future<Object?> Function(BuildContext context) createPicking(
  CalendarStore<String> store, {
  List<CalendarEntryKind<String>> kinds = pickerKinds,
  CalendarEntryFormDelegate<String>? delegate,
  CalendarKitThemeData? theme,
}) {
  return (context) {
    return showCalendarEntryCreateForm<String>(
      context,
      store: store,
      range: CalendarCreateRange(start: at(9), end: at(10)),
      payload: "Unpicked",
      color: placeColor,
      delegate: delegate ?? TestDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      now: wednesdayStart,
      theme: theme,
      kinds: kinds,
    );
  };
}

/// The opacity of the nearest fade around [finder]'s widget now.
double fadeAround(WidgetTester tester, Finder finder) {
  return tester
      .widget<FadeTransition>(
        find.ancestor(of: finder, matching: find.byType(FadeTransition)).first,
      )
      .opacity
      .value;
}

/// The box around [finder]'s widget that runs a size motion, if any.
Finder sizeMotionAround(Finder finder) {
  return find.ancestor(of: finder, matching: find.byType(AnimatedSize));
}

/// An app of one Open button, which runs [open] at its context, under the
/// kit strings [words] where given.
Widget openerApp(
  Future<Object?> Function(BuildContext context) open, {
  CalendarKitLocalizations? words,
}) {
  return MaterialApp(
    theme: ThemeData(splashFactory: NoSplash.splashFactory),
    localizationsDelegates: <LocalizationsDelegate<Object?>>[
      DefaultMaterialLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
      if (words != null) WordsDelegate(words),
    ],
    home: Scaffold(
      body: Builder(
        builder: (context) {
          return Center(
            child: TextButton(
              onPressed: () {
                opened = open(context);
              },
              child: const Text("Open"),
            ),
          );
        },
      ),
    ),
  );
}

/// Lays the test out at [size] and opens what [open] shows from the Open
/// button, letting it settle.
Future<void> pumpOpener(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) open, {
  CalendarKitLocalizations? words,
  Size size = const Size(800.0, 1400.0),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(openerApp(open, words: words));
  await tester.tap(find.text("Open"));
  await tester.pumpAndSettle();
}

/// The create form over [store] from [start] to [end], Wednesday's 9:00 to
/// 10:00 where not given, of [delegate] or else a [TestDelegate].
Future<Object?> Function(BuildContext context) createOver(
  CalendarStore<String> store, {
  DateTime? start,
  DateTime? end,
  CalendarEntryFormDelegate<String>? delegate,
  CalendarEditPolicy<String>? policy,
  CalendarKitThemeData? theme,
  ValueGetter<CalendarNow> now = wednesdayStart,
}) {
  return (context) {
    return showCalendarEntryCreateForm<String>(
      context,
      store: store,
      range: CalendarCreateRange(start: start ?? at(9), end: end ?? at(10)),
      payload: "",
      color: placeColor,
      delegate: delegate ?? TestDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      policy: policy,
      now: now,
      theme: theme,
    );
  };
}

/// The edit form of [id] over [store], of [delegate] or else a
/// [TestDelegate].
Future<Object?> Function(BuildContext context) editOf(
  CalendarStore<String> store,
  String id, {
  CalendarEntryFormDelegate<String>? delegate,
  CalendarEditPolicy<String>? policy,
  CalendarKitThemeData? theme,
  ValueGetter<CalendarNow> now = wednesdayStart,
}) {
  return (context) {
    return showCalendarEntryEditForm<String>(
      context,
      store: store,
      id: id,
      delegate: delegate ?? TestDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      policy: policy,
      now: now,
      theme: theme,
    );
  };
}

Finder formFinder() {
  return find.byType(CalendarEntryForm<String>);
}

Finder saveFinder() {
  return find.widgetWithText(FilledButton, "Save");
}

Finder formButton(String label) {
  return find.descendant(
    of: formFinder(),
    matching: find.widgetWithText(TextButton, label),
  );
}

Finder dialogButton(String label) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, label),
  );
}

/// The text field labelled [label]'s message [message].
Finder messageUnder(String label, String message) {
  return find.descendant(of: fieldFinder(label), matching: find.text(message));
}

/// The text of the message under the Start row, or null for none.
String? startMessage(WidgetTester tester) {
  final found = find.byKey(scheduleStartErrorKey);
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The text of the message under the End row, or null for none.
String? endMessage(WidgetTester tester) {
  final found = find.byKey(scheduleEndErrorKey);
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The position of the form's page.
ScrollPosition pageOf(WidgetTester tester) {
  return tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
}

/// The route [finder]'s widget lies on.
ModalRoute<Object?> routeOf(WidgetTester tester, Finder finder) {
  return ModalRoute.of(tester.element(finder))!;
}

/// Taps Save inside a zone that collects what the press leaves uncaught,
/// lets the form settle, and answers the collected errors.
Future<List<Object>> saveCollecting(WidgetTester tester) async {
  final uncaught = <Object>[];
  await runZonedGuarded(
    () async {
      await tester.tap(saveFinder());
    },
    (error, stackTrace) {
      uncaught.add(error);
    },
  );
  await tester.pumpAndSettle();
  return uncaught;
}

/// What [future] has completed with by the end of one pump: `(true, value)`
/// for a value, `(true, error)` for an error, and `(false, null)` where it
/// has not completed.
Future<(bool, Object?)> completionOf(
  WidgetTester tester,
  Future<Object?> future,
) async {
  (bool, Object?) completion = (false, null);
  unawaited(
    future.then<void>(
      (value) {
        completion = (true, value);
      },
      onError: (Object error) {
        completion = (true, error);
      },
    ),
  );
  await tester.pump();
  return completion;
}

/// The text of the first line of the schedule heading's zone box: the
/// zone's city, or the device's zone's name.
String zoneName(WidgetTester tester) {
  return tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(scheduleZoneKey),
          matching: find.byType(Text),
        ),
      )
      .first
      .data!;
}

/// How far down the page's view starts under the top of the schedule's
/// summary: the height of the summary's band that shows.
double summaryBand(WidgetTester tester) {
  return tester.getRect(find.byType(SingleChildScrollView)).top -
      tester.getRect(find.byType(CalendarScheduleSummary<String>)).top;
}

/// Counts the [CalendarEntryFormFields.dispose] calls of the fields it
/// makes.
final class Disposals {
  int count = 0;

  CalendarEntryFormFields<String> fieldsOf(
    CalendarEntryFormSession<String> session,
  ) {
    return CountedFields(session, this);
  }
}

final class CountedFields extends PlaceFields {
  CountedFields(super.session, this.disposals);

  final Disposals disposals;

  @override
  void dispose() {
    disposals.count++;
    super.dispose();
  }
}

void main() {
  testWidgets("EF1 the create form saves a new entry of the title and the "
      "fields' payload over the range, closes, and answers the stored "
      "entry", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store));
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.enterText(fieldFinder("Place"), "Harbour room");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    expect(formFinder(), findsNothing);
    final stored = store.entriesOn(wednesday).single.entry;
    expect(await opened, same(stored));
    expect(stored.title, "Review");
    expect(stored.start, at(9));
    expect(stored.end, at(10));
    expect(stored.payload, "Harbour room");
    expect(stored.color, placeColor);
  });

  testWidgets("EF2 a field the delegate refuses keeps Save from writing and "
      "shows its message under it", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store));
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.enterText(fieldFinder("Place"), "Nowhere");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();

    expect(store.entriesOn(wednesday), isEmpty);
    expect(formFinder(), findsOneWidget);
    expect(messageUnder("Place", "Pick a real place."), findsOneWidget);
  });

  testWidgets("EF3 the edit form saves an end moved through the schedule "
      "editor to another day and another time of day", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(tester, editOf(store, "a"));

    await openDayPicker(tester, "End date");
    final cell = find.descendant(
      of: dayPickerFinder("End date"),
      matching: find.byKey(weekStripDayKey(thursday)),
    );
    await revealForTap(tester, cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();

    await openTimePicker(tester, "End time");
    final hour = inPicker("End time", find.byKey(timePickerHourRowKey(11)));
    await revealForTap(tester, hour);
    await tester.tap(hour);
    await tester.pumpAndSettle();
    expect(timeFieldShows("End time", "11:00"), findsOneWidget);

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    final stored = store.storedEntry("a")!;
    expect(await opened, same(stored));
    expect(stored.start, at(9));
    expect(stored.end, DateTime(2026, 4, 23, 11));
  });

  testWidgets("EF4 the edit form offers Delete only where the policy lets "
      "the entry be deleted when it opens", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    CalendarNow noon() {
      return CalendarNow(time: at(12), today: at(12));
    }

    await pumpOpener(
      tester,
      editOf(
        store,
        "a",
        policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
        now: noon,
      ),
    );
    expect(formFinder(), findsOneWidget);
    expect(formButton("Delete"), findsNothing);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    await pumpOpener(
      tester,
      editOf(
        store,
        "a",
        policy: const UnrestrictedEditPolicy<String>(),
        now: noon,
      ),
    );
    expect(formButton("Delete"), findsOneWidget);
  });

  testWidgets("EF5 a confirmed Delete removes the entry and closes the form; "
      "a cancelled one keeps both", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(tester, editOf(store, "a"));

    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Cancel"));
    await tester.pumpAndSettle();
    expect(store.storedEntry("a"), isNotNull);
    expect(formFinder(), findsOneWidget);

    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(store.storedEntry("a"), isNull);
    expect(formFinder(), findsNothing);
  });

  testWidgets("EF6 the details form shows the entry, its schedule's days and "
      "times among it, and takes no input, its one action Close", (
    tester,
  ) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(tester, (context) {
      return showCalendarEntryDetails<String>(
        context,
        store: store,
        id: "a",
        delegate: TestDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayStart,
      );
    });

    expect(fieldText(tester, "Title"), "Review");
    expect(fieldText(tester, "Place"), "Review");
    expect(
      find.descendant(
        of: find.byType(CalendarScheduleHeading<String>),
        matching: find.text("Item"),
      ),
      findsOneWidget,
    );
    expect(formDateShows("Start date", "2026-04-22"), findsOneWidget);
    expect(timeFieldShows("Start time", "09:00"), findsOneWidget);
    expect(formDateShows("End date", "2026-04-22"), findsOneWidget);
    expect(timeFieldShows("End time", "10:00"), findsOneWidget);
    expect(summaryText(tester), unbroken("Wed, Apr 22, 09:00-10:00"));
    final summary = summaryText(tester);
    final allDay = formAllDayOn();
    for (final textField in tester.widgetList<TextField>(
      find.byType(TextField),
    )) {
      expect(textField.enabled, isFalse);
    }
    for (final control in <Finder>[
      find.byKey(scheduleStartKey),
      find.byKey(scheduleEndKey),
      allDaySwitch(),
    ]) {
      await tester.tap(control, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        find.byType(CalendarDateTimePicker<String>),
        findsNothing,
        reason: "$control",
      );
      expect(summaryText(tester), summary, reason: "$control");
      expect(formAllDayOn(), allDay, reason: "$control");
    }
    await tester.enterText(fieldFinder("Place"), "Elsewhere");
    await tester.pump();
    expect(fieldText(tester, "Place"), "Review");
    expect(
      find.descendant(of: formFinder(), matching: find.byType(TextButton)),
      findsOneWidget,
    );
    expect(formButton("Close"), findsOneWidget);
    expect(saveFinder(), findsNothing);
  });

  testWidgets("EF7 the form says the kit strings' words: Save, the hours' "
      "message and the delete confirmation's title", (tester) async {
    final hours = CalendarDayHours(9 * 60, 17 * 60);
    final store = MemoryCalendarStore<String>(hours: hours);
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(store, start: at(8), end: at(9)),
      words: const KeepWords(),
    );
    expect(find.widgetWithText(FilledButton, "Keep"), findsOneWidget);
    expect(startMessage(tester), "Off hours.");
    expect(find.text("Save"), findsNothing);
    expect(find.text("Outside the calendar's hours."), findsNothing);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    final stored = MemoryCalendarStore<String>(
      hours: hours,
      entries: <CalendarEntry<String>>[note("a", "Review", at(9), at(10))],
    );
    addTearDown(stored.dispose);
    await pumpOpener(tester, editOf(stored, "a"), words: const KeepWords());
    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    expect(find.text("Remove note?"), findsOneWidget);
    expect(find.text("Delete item?"), findsNothing);
  });

  testWidgets("EF8 a refused write shows the delegate's messages or the "
      "form's own; one that shows nothing, or an error no refusal names, "
      "says the entry was not saved, the form taking input again and that "
      "error going on", (tester) async {
    // A store exception the delegate words.
    var store = FailingStore(() {
      return const TestStoreException();
    });
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(
          refusal: (error) {
            return const CalendarEntryFormRefusal(
              message: "Try later.",
              fieldMessages: <Object, String>{"place": "Taken."},
            );
          },
        ),
      ),
    );
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(find.text("Try later."), findsOneWidget);
    expect(messageUnder("Place", "Taken."), findsOneWidget);
    expect(formFinder(), findsOneWidget);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // A store exception with no refusal of the delegate's.
    await pumpOpener(tester, createOver(store));
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(find.text("The calendar refused this change."), findsOneWidget);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // A refusal whose one message is of a field the form did not build.
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(
          refusal: (error) {
            return const CalendarEntryFormRefusal(
              fieldMessages: <Object, String>{"elsewhere": "Not here."},
            );
          },
        ),
      ),
    );
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(find.text("The item couldn't be saved."), findsOneWidget);
    expect(find.text("Not here."), findsNothing);
    expect(isEnabled(tester, saveFinder()), isTrue);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // An error of no store, with a delegate that answers null for it and
    // with one whose refusalOf throws.
    final failure = StateError("the source broke");
    final broken = StateError("refusalOf broke");
    store = FailingStore(() {
      return failure;
    });
    addTearDown(store.dispose);
    for (final (delegate, expected) in <(TestDelegate, Object)>[
      (
        TestDelegate(
          refusal: (error) {
            return null;
          },
        ),
        failure,
      ),
      (
        TestDelegate(
          refusal: (error) {
            throw broken;
          },
        ),
        broken,
      ),
    ]) {
      await pumpOpener(tester, createOver(store, delegate: delegate));
      await tester.enterText(fieldFinder("Title"), "Review");
      final uncaught = await saveCollecting(tester);
      expect(uncaught, <Matcher>[same(expected)]);
      expect(tester.takeException(), isNull);
      expect(formFinder(), findsOneWidget);
      expect(find.text("The item couldn't be saved."), findsOneWidget);
      expect(tester.widget<TextField>(fieldFinder("Title")).enabled, isTrue);
      expect(tester.widget<TextField>(fieldFinder("Place")).enabled, isTrue);
      expect(isEnabled(tester, saveFinder()), isTrue);
      expect(isEnabled(tester, formButton("Cancel")), isTrue);
      await tester.tap(formButton("Cancel"));
      await tester.pumpAndSettle();
      expect(formFinder(), findsNothing);
    }
  });

  testWidgets("EF9 a failed delete closes the form and says why in a snack "
      "bar: the form's words for a pending write, the delegate's where it "
      "gives some, and where its lookup throws the form's own, that throw "
      "going on", (tester) async {
    final store = FailingStore(() {
      return const CalendarWritePendingException("a");
    }, entries: <CalendarEntry<String>>[note("a", "Review", at(9), at(10))]);
    addTearDown(store.dispose);

    Future<void> deleteConfirmed() async {
      await tester.tap(formButton("Delete"));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton("Delete"));
      await tester.pumpAndSettle();
    }

    await pumpOpener(tester, editOf(store, "a"));
    await deleteConfirmed();
    expect(formFinder(), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text("This item has a change in progress."),
      ),
      findsOneWidget,
    );

    await pumpOpener(
      tester,
      editOf(
        store,
        "a",
        delegate: TestDelegate(
          deleteFailure: (error) {
            return "Kept for now.";
          },
        ),
      ),
    );
    await deleteConfirmed();
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text("Kept for now."),
      ),
      findsOneWidget,
    );

    final broken = StateError("deleteFailureMessageOf broke");
    await pumpOpener(
      tester,
      editOf(
        store,
        "a",
        delegate: TestDelegate(
          deleteFailure: (error) {
            throw broken;
          },
        ),
      ),
    );
    final uncaught = <Object>[];
    // The form's Delete starts the delete, in the zone it runs in.
    await runZonedGuarded(
      () async {
        await tester.tap(formButton("Delete"));
      },
      (error, stackTrace) {
        uncaught.add(error);
      },
    );
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(uncaught, <Matcher>[same(broken)]);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text("The item couldn't be deleted."),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets("EF10 the form's route runs the theme's surface motion and "
      "its delete confirmation the dialog motion, as a direct call of the "
      "confirmation does, each off where the platform asks for no "
      "animations", (tester) async {
    const surface = AnimationStyle(
      duration: Duration(milliseconds: 345),
      reverseDuration: Duration(milliseconds: 123),
      curve: Curves.easeIn,
    );
    const dialog = AnimationStyle(
      duration: Duration(milliseconds: 234),
      curve: Curves.easeInOut,
      reverseCurve: Curves.easeOut,
    );
    final theme = testKitTheme.copyWith(
      surfaceMotion: surface,
      dialogMotion: dialog,
    );
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);

    /// The curve the confirmation's route fades in on.
    Curve dialogCurve() {
      return tester
          .widgetList<FadeTransition>(
            find.ancestor(
              of: find.byType(AlertDialog),
              matching: find.byType(FadeTransition),
            ),
          )
          .map((fade) {
            return fade.opacity;
          })
          .whereType<CurvedAnimation>()
          .single
          .curve;
    }

    for (final still in <bool>[false, true]) {
      if (still) {
        disableAnimations(tester);
      }
      final expectedSurface = still ? AnimationStyle.noAnimation : surface;
      final expectedDialog = still ? AnimationStyle.noAnimation : dialog;
      await pumpOpener(tester, editOf(store, "a", theme: theme));
      final sheet =
          routeOf(tester, find.byType(BottomSheet))
              as ModalBottomSheetRoute<Object?>;
      expect(sheet.sheetAnimationStyle, expectedSurface, reason: "$still");

      await tester.tap(formButton("Delete"));
      await tester.pumpAndSettle();
      expect(
        routeOf(tester, find.byType(AlertDialog)).transitionDuration,
        expectedDialog.duration,
        reason: "$still",
      );
      if (!still) {
        expect(dialogCurve(), dialog.curve);
      }
      await tester.tap(dialogButton("Cancel"));
      await tester.pumpAndSettle();
      await tester.tap(formButton("Cancel"));
      await tester.pumpAndSettle();

      await pumpOpener(tester, (context) {
        return showCalendarEntryDeleteConfirmation(context, theme: theme);
      });
      expect(
        routeOf(tester, find.byType(AlertDialog)).transitionDuration,
        expectedDialog.duration,
        reason: "$still",
      );
      if (!still) {
        expect(dialogCurve(), dialog.curve);
      }
      await tester.tap(dialogButton("Cancel"));
      await tester.pumpAndSettle();
      expect(await opened, isFalse);
    }
  });

  testWidgets("EF11 a Save that refuses a field below the fold scrolls it "
      "into view over the theme's standard motion and gives it the focus, "
      "at once where that motion is off", (tester) async {
    for (final duration in <Duration>[
      const Duration(milliseconds: 400),
      Duration.zero,
    ]) {
      final store = MemoryCalendarStore<String>();
      addTearDown(store.dispose);
      late ThreeFields fields;
      await pumpOpener(
        tester,
        createOver(
          store,
          delegate: TestDelegate(
            fields: (session) {
              return fields = ThreeFields(session);
            },
          ),
          theme: testKitTheme.copyWith(
            standardMotion: AnimationStyle(
              duration: duration,
              curve: Curves.linear,
            ),
          ),
        ),
        size: const Size(800.0, 600.0),
      );
      await tester.enterText(fieldFinder("Title"), "Review");
      final page = pageOf(tester);
      page.jumpTo(0.0);
      await tester.pump();
      final lastBox = tester.getRect(fieldFinder("Last"));
      final view = tester.getRect(find.byType(SingleChildScrollView));
      // Setup sanity: the last field lies below the page's view.
      expect(lastBox.top, greaterThan(view.bottom), reason: "$duration");

      // The frame of the Save's messages, after which the reveal starts.
      await tester.tap(saveFinder());
      await tester.pump();
      if (duration != Duration.zero) {
        // The scroll's first tick, then half its motion, then the rest.
        await tester.pump();
        await tester.pump(duration ~/ 2);
        final halfway = page.pixels;
        await tester.pump(duration ~/ 2);
        expect(halfway, closeTo(page.pixels / 2.0, 1.0));
      }
      final shown = tester.getRect(fieldFinder("Last"));
      expect(shown.bottom, lessThanOrEqualTo(view.bottom), reason: "$duration");
      await tester.pumpAndSettle();
      expect(fields.last.hasFocus, isTrue, reason: "$duration");
      await tester.tap(formButton("Cancel"));
      await tester.pumpAndSettle();
    }
  });

  testWidgets("EF12 a change of the entry's kind checks the schedule under "
      "the new options and drops the fields' refused messages", (tester) async {
    final store = FailingStore(
      () {
        return const TestStoreException();
      },
      entries: <CalendarEntry<String>>[
        note("a", "Late", at(22), DateTime(2026, 4, 23, 1)),
      ],
    );
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      editOf(
        store,
        "a",
        delegate: TestDelegate(
          fields: KindFields.new,
          refusal: (error) {
            return const CalendarEntryFormRefusal(
              fieldMessages: <Object, String>{"place": "Taken."},
            );
          },
        ),
      ),
    );
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    // Setup sanity: the refused message shows, and the schedule spanning
    // two days has no message under the options the form opened with.
    expect(messageUnder("Place", "Taken."), findsOneWidget);
    expect(endMessage(tester), isNull);

    await tester.tap(find.widgetWithText(TextButton, "Same day"));
    await tester.pumpAndSettle();
    expect(endMessage(tester), "This item ends on the day it starts.");
    expect(find.text("Taken."), findsNothing);
  });

  testWidgets("EF13 the fields read the form's strings and theme as they "
      "are made, call field only from buildFields, and are disposed once, "
      "a failed opening leaving no listener or timer behind", (tester) async {
    // Strings and theme in the fields' constructor.
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: ReadingFields.new)),
    );
    expect(tester.takeException(), isNull);
    expect(find.text("Read Title"), findsOneWidget);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // field called from a builder below buildFields.
    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: BuilderFields.new)),
    );
    final misplaced = tester.takeException();
    expect(misplaced, isA<AssertionError>());
    expect("$misplaced", contains("buildFields"));
    await tester.pumpWidget(const SizedBox());

    // createFields throws.
    final noFields = StateError("no fields");
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(
          fields: (session) {
            throw noFields;
          },
        ),
      ),
    );
    expect(tester.takeException(), same(noFields));
    await store.create(note("x", "Other", at(9), at(10)));
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());

    // Disposed once after Cancel, and after a Save.
    var disposals = Disposals();
    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: disposals.fieldsOf)),
    );
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();
    expect(disposals.count, 1);
    disposals = Disposals();
    await pumpOpener(
      tester,
      createOver(
        store,
        start: at(13),
        end: at(14),
        delegate: TestDelegate(fields: disposals.fieldsOf),
      ),
    );
    await tester.enterText(fieldFinder("Title"), "Saved");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    // Setup sanity: Save stored the entry and closed the form.
    expect(formFinder(), findsNothing);
    expect(
      store.entriesOn(wednesday).map((shown) {
        return shown.entry.title;
      }),
      contains("Saved"),
    );
    expect(disposals.count, 1);

    // A clock that throws.
    final noClock = StateError("no clock");
    disposals = Disposals();
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(fields: disposals.fieldsOf),
        now: () {
          throw noClock;
        },
      ),
    );
    expect(tester.takeException(), same(noClock));
    expect(disposals.count, 1);
    await store.create(note("y", "Another", at(15), at(16)));
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());

    // A store disposed before the form opens.
    final disposed = MemoryCalendarStore<String>()..dispose();
    disposals = Disposals();
    await pumpOpener(
      tester,
      createOver(disposed, delegate: TestDelegate(fields: disposals.fieldsOf)),
    );
    expect(tester.takeException(), isA<FlutterError>());
    expect(disposals.count, 1);
    // No minute timer is left: the test binding fails a test that ends with
    // a timer pending.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("EF14 a form rebuilt with another entry keeps the one it "
      "opened on, and one rebuilt with another store checks against it", (
    tester,
  ) async {
    final b = note("b", "Bravo", at(11), at(12));
    final first = storeOf(<CalendarEntry<String>>[
      note("a", "Alpha", at(9), at(10)),
      b,
    ]);
    addTearDown(first.dispose);
    final second = storeOf(<CalendarEntry<String>>[
      note("c", "Charlie", at(9), at(10)),
    ]);
    addTearDown(second.dispose);
    final page = GlobalKey<SwitchingFormState>();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 1400.0);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      openerApp((context) {
        return Navigator.of(context).push<Object?>(
          MaterialPageRoute<Object?>(
            builder: (context) {
              return SwitchingForm(
                key: page,
                store: first,
                entry: first.storedEntry("a")!,
              );
            },
          ),
        );
      }),
    );

    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    page.currentState!.show(entry: b);
    await tester.pump();
    expect(fieldText(tester, "Title"), "Alpha");
    await tester.enterText(fieldFinder("Title"), "Alpha again");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(first.storedEntry("a")!.title, "Alpha again");
    expect(first.storedEntry("b"), b);
    expect(formFinder(), findsNothing);

    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    // Setup sanity: nothing overlaps a in the first store.
    expect(find.byKey(scheduleOverlapCardKey("c")), findsNothing);
    page.currentState!.show(store: second);
    await tester.pump();
    expect(find.byKey(scheduleOverlapCardKey("c")), findsOneWidget);
  });

  testWidgets("EF15 a change of the kit strings shows the schedule's "
      "messages in the new words one pump later", (tester) async {
    final store = MemoryCalendarStore<String>(
      hours: CalendarDayHours(9 * 60, 17 * 60),
    );
    addTearDown(store.dispose);
    final open = createOver(store, start: at(8), end: at(9));
    await pumpOpener(tester, open);
    expect(startMessage(tester), "Outside the calendar's hours.");

    await tester.pumpWidget(openerApp(open, words: const KeepWords()));
    expect(startMessage(tester), "Off hours.");
  });

  testWidgets("EF16 a field's edit rebuilds none of the fields, a change "
      "rebuilds them once, and the fields' schedule messages follow a "
      "change they report", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    late CountingFields counting;
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(
          fields: (session) {
            return counting = CountingFields(session);
          },
        ),
      ),
    );
    final builds = counting.builds;
    await tester.enterText(fieldFinder("Place"), "Harbour");
    await tester.pump();
    expect(counting.builds, builds);
    counting.session.changed();
    await tester.pump();
    expect(counting.builds, builds + 1);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: LateFields.new)),
    );
    // Setup sanity: no start message before "late".
    expect(startMessage(tester), isNull);
    await tester.enterText(fieldFinder("Place"), "late");
    await tester.pump();
    expect(startMessage(tester), "Too late.");
  });

  testWidgets("EF17 each opener completes with null where its form closes "
      "without a save, by its Cancel or Close or a confirmed Delete, and the "
      "edit and details openers at once, opening nothing, for an id the "
      "store does not hold", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    Future<Object?> Function(BuildContext context) detailsOf(String id) {
      return (context) {
        return showCalendarEntryDetails<String>(
          context,
          store: store,
          id: id,
          delegate: TestDelegate(),
          hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
          now: wednesdayStart,
        );
      };
    }

    for (final (label, open, action)
        in <(String, Future<Object?> Function(BuildContext context), String)>[
          ("create", createOver(store), "Cancel"),
          ("edit", editOf(store, "a"), "Cancel"),
          ("details", detailsOf("a"), "Close"),
        ]) {
      await pumpOpener(tester, open);
      // Setup sanity: the form is open and its opener has not completed.
      expect(formFinder(), findsOneWidget, reason: label);
      expect(await completionOf(tester, opened), (false, null), reason: label);
      await tester.tap(formButton(action));
      await tester.pumpAndSettle();
      expect(formFinder(), findsNothing, reason: label);
      expect(await completionOf(tester, opened), (true, null), reason: label);
    }

    for (final (label, open)
        in <(String, Future<Object?> Function(BuildContext context))>[
          ("edit", editOf(store, "gone")),
          ("details", detailsOf("gone")),
        ]) {
      await pumpOpener(tester, open);
      expect(formFinder(), findsNothing, reason: label);
      expect(await completionOf(tester, opened), (true, null), reason: label);
    }

    await pumpOpener(tester, editOf(store, "a"));
    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(await completionOf(tester, opened), (true, null));
  });

  testWidgets("EF18 Save refuses a blank title: it writes nothing, shows the "
      "title's message, which follows the edits, and scrolls the title into "
      "view, giving it the focus", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: ThreeFields.new)),
      size: const Size(800.0, 600.0),
    );
    const strings = DefaultCalendarKitLocalizations();
    final title = fieldFinder("Title");
    FocusNode titleFocus() {
      return tester.widget<TextField>(title).focusNode!;
    }

    await tester.enterText(title, "   ");
    await tester.enterText(fieldFinder("Last"), "Harbour");
    await tester.pumpAndSettle();
    final page = pageOf(tester);
    page.jumpTo(page.maxScrollExtent);
    await tester.pumpAndSettle();
    // Setup sanity: the title lies above the page's view, without the focus.
    expect(
      tester.getRect(title).bottom,
      lessThan(tester.getRect(find.byType(SingleChildScrollView)).top),
    );
    expect(titleFocus().hasFocus, isFalse);

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(store.entries, isEmpty);
    expect(formFinder(), findsOneWidget);
    expect(messageUnder("Title", strings.titleRequiredMessage), findsOneWidget);
    // The least scroll that shows the title from above lays its top that
    // padding under the view's top.
    expect(
      tester.getRect(title).top,
      moreOrLessEquals(
        tester.getRect(find.byType(SingleChildScrollView)).top +
            entryFormScrollPadding.top,
      ),
    );
    expect(titleFocus().hasFocus, isTrue);

    await tester.enterText(title, "Review");
    await tester.pump();
    expect(find.text(strings.titleRequiredMessage), findsNothing);
    await tester.enterText(title, " ");
    await tester.pump();
    expect(messageUnder("Title", strings.titleRequiredMessage), findsOneWidget);
  });

  testWidgets("EF19 an overlap the policy refuses shows in the notice, and a "
      "Save writes nothing and scrolls the notice into view", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("b", "Bravo", at(9, 30), at(10, 30)),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(
        store,
        delegate: TestDelegate(fields: ThreeFields.new),
        policy: const NoOverlapsPolicy<String>(),
      ),
      size: const Size(800.0, 600.0),
    );
    final notice = find.byType(CalendarScheduleOverlapNotice<String>);
    expect(
      find.descendant(
        of: notice,
        matching: find.text(
          const DefaultCalendarKitLocalizations().overlapHeading(1, 1),
        ),
      ),
      findsOneWidget,
    );
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.enterText(fieldFinder("Last"), "Harbour");
    await tester.pumpAndSettle();
    final page = pageOf(tester);
    page.jumpTo(page.maxScrollExtent);
    await tester.pumpAndSettle();
    // Setup sanity: the notice lies above the page's view.
    expect(
      tester.getRect(notice).bottom,
      lessThan(tester.getRect(find.byType(SingleChildScrollView)).top),
    );

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(
      store.entries.map((entry) {
        return entry.id;
      }),
      <String>["b"],
    );
    expect(formFinder(), findsOneWidget);
    // The least scroll that shows the notice from above lays its top that
    // padding under the view's top.
    expect(
      tester.getRect(notice).top,
      moreOrLessEquals(
        tester.getRect(find.byType(SingleChildScrollView)).top +
            entryFormScrollPadding.top,
      ),
    );
  });

  testWidgets("EF20 the schedule's summary grows in once the page has "
      "scrolled the Start row wholly out of view, and goes once any of the "
      "row shows again", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(store, delegate: TestDelegate(fields: ThreeFields.new)),
      size: const Size(800.0, 600.0),
    );
    final page = pageOf(tester);
    // The page's offset at which the Start row's bottom meets the view's
    // top.
    final rowGone =
        page.pixels +
        tester.getRect(find.byKey(scheduleStartKey)).bottom -
        tester.getRect(find.byType(SingleChildScrollView)).top;

    page.jumpTo(rowGone - 0.5);
    await tester.pumpAndSettle();
    expect(summaryBand(tester), 0.0);

    page.jumpTo(rowGone + 0.5);
    await tester.pumpAndSettle();
    expect(summaryBand(tester), greaterThan(0.0));

    page.jumpTo(rowGone - 0.5);
    await tester.pumpAndSettle();
    expect(summaryBand(tester), 0.0);
  });

  testWidgets("EF21 a failed delete's snack bar comes in and leaves on the "
      "theme's surface motion, at once where the platform asks for no "
      "animations, and on its own where that motion gives no duration", (
    tester,
  ) async {
    const surface = AnimationStyle(
      duration: Duration(milliseconds: 345),
      reverseDuration: Duration(milliseconds: 123),
    );
    final store = FailingStore(() {
      return const CalendarWritePendingException("a");
    }, entries: <CalendarEntry<String>>[note("a", "Review", at(9), at(10))]);
    addTearDown(store.dispose);

    /// The controller of the motion of the snack bar that says [words],
    /// after a confirmed delete in the edit form under [theme], of a
    /// delegate whose failed deletes [words] words.
    Future<AnimationController> deleteFailed(
      CalendarKitThemeData theme,
      String words,
    ) async {
      await pumpOpener(
        tester,
        editOf(
          store,
          "a",
          theme: theme,
          delegate: TestDelegate(
            deleteFailure: (error) {
              return words;
            },
          ),
        ),
      );
      await tester.tap(formButton("Delete"));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton("Delete"));
      await tester.pumpAndSettle();
      final snackBar = find.widgetWithText(SnackBar, words);
      expect(snackBar, findsOneWidget, reason: words);
      return tester.widget<SnackBar>(snackBar).animation!
          as AnimationController;
    }

    var motion = await deleteFailed(
      testKitTheme.copyWith(surfaceMotion: surface),
      "Kept.",
    );
    expect(motion.duration, surface.duration);
    expect(motion.reverseDuration, surface.reverseDuration);
    await tester.pumpWidget(const SizedBox());

    // Two in a row, the second hiding the first, each on the snack bar's
    // own motion.
    final own = SnackBar.createAnimationController(vsync: tester);
    addTearDown(own.dispose);
    final unset = testKitTheme.copyWith(surfaceMotion: const AnimationStyle());
    for (final words in <String>["Kept.", "Kept again."]) {
      motion = await deleteFailed(unset, words);
      expect(motion.duration, own.duration, reason: words);
      expect(motion.reverseDuration, own.reverseDuration, reason: words);
    }
    await tester.pumpWidget(const SizedBox());

    disableAnimations(tester);
    motion = await deleteFailed(
      testKitTheme.copyWith(surfaceMotion: surface),
      "Kept.",
    );
    expect(motion.duration, AnimationStyle.noAnimation.duration);
    expect(motion.reverseDuration, AnimationStyle.noAnimation.reverseDuration);
  });

  testWidgets("EF22 the form checks the schedule again at the start of each "
      "minute, and not before it", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    var time = DateTime(2026, 4, 22, 8, 59, 30);
    await pumpOpener(
      tester,
      createOver(
        store,
        policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
        now: () {
          return CalendarNow(time: time, today: wednesday);
        },
      ),
    );
    // Setup sanity: the draft's 9:00 start lies at the lock's boundary, not
    // before it.
    expect(startMessage(tester), isNull);

    // The first minute starts at 9:00, the boundary the start lies on;
    // then the clock reads 9:01, which puts the start before the boundary.
    time = DateTime(2026, 4, 22, 9);
    await tester.pump(const Duration(seconds: 30));
    time = DateTime(2026, 4, 22, 9, 1);
    await tester.pump(const Duration(seconds: 59));
    expect(startMessage(tester), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(
      startMessage(tester),
      const DefaultCalendarKitLocalizations().scheduleBeforeEarliestMessage,
    );
  });

  testWidgets("EF23 the form checks the schedule again at a change of the "
      "store that moves the entries over its days, its hours or its zone", (
    tester,
  ) async {
    ensureZones();
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store));
    final card = find.byKey(scheduleOverlapCardKey("b"));
    await store.create(note("b", "Bravo", at(9, 30), at(10, 30)));
    await tester.pump();
    expect(card, findsOneWidget);
    await store.update(note("b", "Bravo", at(13), at(14)));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // A store of no entries, so a change of its hours or its zone moves no
    // entry.
    final empty = MemoryCalendarStore<String>();
    addTearDown(empty.dispose);
    await pumpOpener(tester, createOver(empty));
    await openTimePicker(tester, "Start time");
    // Setup sanity: the start's picker offers times from the day's start,
    // and the heading names the device's zone.
    expect(offeredTimes(tester, "Start time").first, 0);
    expect(
      zoneName(tester),
      const DefaultCalendarLocalizations().deviceZoneName,
    );
    empty.hours = CalendarDayHours(9 * 60, 17 * 60);
    await tester.pump();
    expect(offeredTimes(tester, "Start time").first, 9 * 60);
    empty.zone = tz.getLocation("America/New_York");
    await tester.pump();
    expect(zoneName(tester), "New York");
  });

  testWidgets("EF24 Save refuses a schedule its check names a problem of: it "
      "writes nothing and scrolls the row of the first message, the Start "
      "row or else the End row, into view", (tester) async {
    final store = MemoryCalendarStore<String>(
      hours: CalendarDayHours(9 * 60, 17 * 60),
    );
    addTearDown(store.dispose);
    final view = find.byType(SingleChildScrollView);
    Future<void> fillAndScrollDown() async {
      await tester.enterText(fieldFinder("Title"), "Review");
      await tester.enterText(fieldFinder("Last"), "Harbour");
      await tester.pumpAndSettle();
      final page = pageOf(tester);
      page.jumpTo(page.maxScrollExtent);
      await tester.pumpAndSettle();
    }

    bool inView(Finder row) {
      final rect = tester.getRect(row);
      final shown = tester.getRect(view);
      return rect.top >= shown.top && rect.bottom <= shown.bottom;
    }

    // Tuesday's times lie before the history lock's start of today.
    await pumpOpener(
      tester,
      createOver(
        store,
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 21, 10),
        delegate: TestDelegate(fields: ThreeFields.new),
        policy: const HistoryLockPolicy<String>(),
      ),
      size: const Size(800.0, 600.0),
    );
    await fillAndScrollDown();
    final start = find.byKey(scheduleStartKey);
    // Setup sanity: the check names the start, whose row lies above the
    // page's view.
    expect(startMessage(tester), isNotNull);
    expect(tester.getRect(start).bottom, lessThan(tester.getRect(view).top));

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(store.entries, isEmpty);
    expect(formFinder(), findsOneWidget);
    expect(inView(start), isTrue);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    // 16:00 to 18:00 ends past the hours' 17:00, and starts within them.
    await pumpOpener(
      tester,
      createOver(
        store,
        start: at(16),
        end: at(18),
        delegate: TestDelegate(fields: ThreeFields.new),
      ),
      size: const Size(800.0, 600.0),
    );
    await fillAndScrollDown();
    final end = find.byKey(scheduleEndKey);
    // Setup sanity: the check names the end alone, whose row lies above
    // the page's view.
    expect(startMessage(tester), isNull);
    expect(endMessage(tester), isNotNull);
    expect(tester.getRect(end).bottom, lessThan(tester.getRect(view).top));

    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(inView(end), isTrue);
  });

  testWidgets("EF25 the create form opens with All day on over an all-day "
      "range and saves an all-day entry, and with All day off over a timed "
      "range", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, (context) {
      return showCalendarEntryCreateForm<String>(
        context,
        store: store,
        range: CalendarCreateRange(
          start: wednesday,
          end: DateTime(2026, 4, 23),
          isAllDay: true,
        ),
        payload: "",
        color: placeColor,
        delegate: TestDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayStart,
      );
    });
    expect(formAllDayOn(), isTrue);
    await tester.enterText(fieldFinder("Title"), "Offsite");
    await tester.enterText(fieldFinder("Place"), "Harbour room");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    final saved = store.entries.single;
    expect(saved.isAllDay, isTrue);
    expect(saved.start, wednesday);
    expect(saved.end, DateTime(2026, 4, 23));

    await pumpOpener(tester, createOver(store));
    expect(formAllDayOn(), isFalse);
  });

  testWidgets("EF26 a tap on the barrier above the sheet leaves the form "
      "open", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store));
    const above = Offset(400.0, 4.0);
    // Setup sanity: the point lies above the sheet.
    expect(tester.getRect(formFinder()).top, greaterThan(above.dy));

    await tester.tapAt(above);
    await tester.pumpAndSettle();
    expect(formFinder(), findsOneWidget);
  });

  testWidgets("EF27 a create given kinds opens on a picker of them: the new "
      "entry's heading over the range's day and times, a row for each kind "
      "in order of its icon in its colour, its label and its description, "
      "and Cancel, which closes the sheet with nothing stored", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store));
    final picker = find.byKey(formKindPickerKey);
    expect(picker, findsOneWidget);
    expect(formFinder(), findsNothing);
    expect(
      find.descendant(of: picker, matching: find.text("New item")),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: picker,
        matching: find.text("Wed,\u00A0Apr\u00A022,\u00A009:00-10:00"),
      ),
      findsOneWidget,
    );
    final meeting = find.byKey(formKindKey(0));
    final call = find.byKey(formKindKey(1));
    expect(
      find.descendant(of: meeting, matching: find.text("Meeting")),
      findsOneWidget,
    );
    expect(
      find.descendant(of: meeting, matching: find.text("Talk it through.")),
      findsOneWidget,
    );
    expect(
      find.descendant(of: call, matching: find.text("Call")),
      findsOneWidget,
    );
    expect(
      find.descendant(of: call, matching: find.byType(Text)),
      findsOneWidget,
    );
    expect(tester.getRect(meeting).bottom, lessThan(tester.getRect(call).top));
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: meeting, matching: find.byIcon(Icons.groups)),
          )
          .color,
      meetingColor,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: call, matching: find.byIcon(Icons.call)),
          )
          .color,
      callColor,
    );

    await tester.tap(
      find.descendant(of: picker, matching: find.text("Cancel")),
    );
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(await completionOf(tester, opened), (true, null));
    expect(store.entries, isEmpty);
  });

  testWidgets("EF28 a tap on a kind opens the form in the same sheet on a "
      "draft of that kind's payload and colour, which Save stores", (
    tester,
  ) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store));
    final route = routeOf(tester, find.byKey(formKindPickerKey));
    await tester.tap(find.byKey(formKindKey(1)));
    await tester.pumpAndSettle();
    expect(find.byKey(formKindPickerKey), findsNothing);
    expect(identical(routeOf(tester, formFinder()), route), isTrue);
    final draft = tester.widget<CalendarEntryForm<String>>(formFinder()).entry;
    expect(draft.id, isNull);
    expect(draft.payload, "Phone");
    expect(draft.color, callColor);
    expect(draft.start, at(9));
    expect(draft.end, at(10));

    await tester.enterText(fieldFinder("Title"), "Catch up");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    final stored = store.entries.single;
    expect(await opened, same(stored));
    expect(stored.payload, "Phone");
    expect(stored.color, callColor);
  });

  testWidgets("EF29 the switch from the picker to the form runs the kit "
      "theme's standard motion: the sheet grows from the picker's height to "
      "the form's as the picker fades out over its first 35% and the form "
      "fades in over the rest on its curve, and once it ends no size motion "
      "lies around the form", (tester) async {
    const standard = AnimationStyle(
      duration: Duration(milliseconds: 400),
      curve: Curves.easeIn,
    );
    final theme = testKitTheme.copyWith(standardMotion: standard);
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store, theme: theme));
    final sheet = find.byType(BottomSheet);
    final pickerHeight = tester.getSize(sheet).height;
    final picker = find.byKey(formKindPickerKey);

    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pump();
    final motion = tester.widget<AnimatedSize>(sizeMotionAround(formFinder()));
    expect(motion.duration, standard.duration);
    expect(motion.curve, standard.curve);
    expect(fadeAround(tester, picker), 1.0);
    expect(fadeAround(tester, formFinder()), 0.0);
    expect(tester.getSize(sheet).height, pickerHeight);

    await tester.pump(const Duration(milliseconds: 100));
    expect(fadeAround(tester, picker), closeTo(1.0 - 0.25 / 0.35, 1e-9));
    expect(fadeAround(tester, formFinder()), 0.0);
    final growing = tester.getSize(sheet).height;
    expect(growing, greaterThan(pickerHeight));

    await tester.pump(const Duration(milliseconds: 100));
    expect(fadeAround(tester, picker), 0.0);
    expect(
      fadeAround(tester, formFinder()),
      closeTo(Curves.easeIn.transform(0.15 / 0.65), 1e-9),
    );
    expect(tester.getSize(sheet).height, greaterThan(growing));

    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(sizeMotionAround(formFinder()), findsNothing);
    expect(
      tester.getSize(sheet).height,
      tester.getSize(find.byType(CalendarEntryForm<String>)).height,
    );
  });

  testWidgets("EF30 with a standard motion of zero duration, or where the "
      "platform asks for no animations, the picker has no size motion "
      "around it, and a pick shows the form at once, with none around it", (
    tester,
  ) async {
    final still = testKitTheme.copyWith(
      standardMotion: const AnimationStyle(
        duration: Duration.zero,
        curve: Curves.easeIn,
      ),
    );
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    for (final platform in const <bool>[false, true]) {
      if (platform) {
        disableAnimations(tester);
      }
      await pumpOpener(
        tester,
        createPicking(store, theme: platform ? testKitTheme : still),
      );
      expect(
        sizeMotionAround(find.byKey(formKindPickerKey)),
        findsNothing,
        reason: "platform $platform",
      );
      await tester.tap(find.byKey(formKindKey(0)));
      await tester.pump();
      expect(formFinder(), findsOneWidget, reason: "platform $platform");
      expect(
        find.byKey(formKindPickerKey),
        findsNothing,
        reason: "platform $platform",
      );
      expect(
        sizeMotionAround(formFinder()),
        findsNothing,
        reason: "platform $platform",
      );
      await tester.tap(formButton("Back"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Cancel"));
      await tester.pumpAndSettle();
    }
  });

  testWidgets("EF31 the picker takes no second pick: a second tap before "
      "the sheet builds again leaves the form on the first kind", (
    tester,
  ) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store));
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.tap(find.byKey(formKindKey(1)));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CalendarEntryForm<String>>(formFinder()).entry.payload,
      "Room A",
    );
  });

  testWidgets("EF32 the form takes no tap while it fades in, and keeps its "
      "state as the switch ends", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store));
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    // Setup sanity: the switch runs, and the Start row lies inside the
    // sheet, where a tap would reach it.
    expect(sizeMotionAround(formFinder()), findsOneWidget);
    final start = tester.getCenter(find.byKey(scheduleStartKey));
    expect(tester.getRect(find.byType(BottomSheet)).contains(start), isTrue);
    await tester.tapAt(start);
    final state = tester.state(formFinder());
    tester.widget<TextField>(fieldFinder("Title")).controller!.text = "Kept";

    await tester.pumpAndSettle();
    expect(sizeMotionAround(formFinder()), findsNothing);
    expect(find.byType(CalendarDateTimePicker<String>), findsNothing);
    expect(tester.state(formFinder()), same(state));
    expect(fieldText(tester, "Title"), "Kept");

    await tester.tap(find.byKey(scheduleStartKey));
    await tester.pumpAndSettle();
    // Setup sanity: once in, the form takes the tap the switch refused.
    expect(find.byType(CalendarDateTimePicker<String>), findsOneWidget);
  });

  testWidgets("EF33 a draft's form is headed New and the kind its fields "
      "name, and New item where they name none", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createPicking(store, delegate: TestDelegate(fields: NamedKindFields.new)),
    );
    await tester.tap(find.byKey(formKindKey(1)));
    await tester.pumpAndSettle();
    expect(find.text("New Call"), findsOneWidget);
    expect(find.text("New item"), findsNothing);
    await tester.tap(formButton("Back"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    await pumpOpener(tester, createOver(store));
    expect(find.text("New item"), findsOneWidget);
  });

  testWidgets("EF34 a form a pick opened offers Back beside Save in place "
      "of Cancel, which shows the picker again in the same sheet, headed "
      "New item, over the times the form held; a pick then opens its form "
      "on those times with an empty title, and nothing is stored", (
    tester,
  ) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store));
    final picker = find.byKey(formKindPickerKey);
    final route = routeOf(tester, picker);
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pumpAndSettle();
    expect(formButton("Back"), findsOneWidget);
    expect(formButton("Cancel"), findsNothing);
    await openTimePicker(tester, "End time");
    final hour = inPicker("End time", find.byKey(timePickerHourRowKey(11)));
    await revealForTap(tester, hour);
    await tester.tap(hour);
    await tester.pumpAndSettle();
    await tester.enterText(fieldFinder("Title"), "Plan");
    // Setup sanity: the form holds the new end.
    expect(timeFieldShows("End time", "11:00"), findsOneWidget);

    await tester.tap(formButton("Back"));
    await tester.pumpAndSettle();
    expect(await completionOf(tester, opened), (false, null));
    expect(formFinder(), findsNothing);
    expect(picker, findsOneWidget);
    expect(identical(routeOf(tester, picker), route), isTrue);
    expect(
      find.descendant(of: picker, matching: find.text("New item")),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: picker,
        matching: find.text("Wed,\u00A0Apr\u00A022,\u00A009:00-11:00"),
      ),
      findsOneWidget,
    );
    expect(store.entries, isEmpty);

    await tester.tap(find.byKey(formKindKey(1)));
    await tester.pumpAndSettle();
    final draft = tester.widget<CalendarEntryForm<String>>(formFinder()).entry;
    expect(draft.payload, "Phone");
    expect(draft.color, callColor);
    expect(draft.start, at(9));
    expect(draft.end, at(11));
    expect(draft.title, "");
    expect(fieldText(tester, "Title"), "");
  });

  testWidgets("EF35 Back runs the switch back on the kit theme's standard "
      "motion: the sheet shrinks from the form's height to the picker's as "
      "the form fades out over its first 65% on the reverse curve and the "
      "picker fades in over the rest, and then takes a pick", (tester) async {
    const standard = AnimationStyle(
      duration: Duration(milliseconds: 400),
      curve: Curves.easeIn,
    );
    final theme = testKitTheme.copyWith(standardMotion: standard);
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createPicking(store, theme: theme));
    final sheet = find.byType(BottomSheet);
    final pickerHeight = tester.getSize(sheet).height;
    final picker = find.byKey(formKindPickerKey);
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pumpAndSettle();
    final formHeight = tester.getSize(sheet).height;
    // Setup sanity: the form is taller than the picker.
    expect(formHeight, greaterThan(pickerHeight));

    await tester.tap(formButton("Back"));
    await tester.pump();
    await tester.pump();
    expect(fadeAround(tester, formFinder()), 1.0);
    expect(fadeAround(tester, picker), 0.0);
    expect(tester.getSize(sheet).height, formHeight);

    await tester.pump(const Duration(milliseconds: 100));
    expect(
      fadeAround(tester, formFinder()),
      closeTo(theme.standardReverseCurve.transform(0.40 / 0.65), 1e-9),
    );
    expect(fadeAround(tester, picker), 0.0);
    final shrinking = tester.getSize(sheet).height;
    expect(shrinking, lessThan(formHeight));

    await tester.pump(const Duration(milliseconds: 200));
    expect(fadeAround(tester, formFinder()), 0.0);
    expect(fadeAround(tester, picker), closeTo(1.0 - 0.25 / 0.35, 1e-9));
    expect(tester.getSize(sheet).height, lessThan(shrinking));

    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
    expect(tester.getSize(sheet).height, pickerHeight);
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CalendarEntryForm<String>>(formFinder()).entry.payload,
      "Room A",
    );
  });

  testWidgets("EF36 with a standard motion of zero duration, or where the "
      "platform asks for no animations, Back shows the picker at once", (
    tester,
  ) async {
    final still = testKitTheme.copyWith(
      standardMotion: const AnimationStyle(
        duration: Duration.zero,
        curve: Curves.easeIn,
      ),
    );
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    for (final platform in const <bool>[false, true]) {
      if (platform) {
        disableAnimations(tester);
      }
      await pumpOpener(
        tester,
        createPicking(store, theme: platform ? testKitTheme : still),
      );
      await tester.tap(find.byKey(formKindKey(0)));
      await tester.pump();
      await tester.tap(formButton("Back"));
      await tester.pump();
      expect(formFinder(), findsNothing, reason: "platform $platform");
      expect(
        find.byKey(formKindPickerKey),
        findsOneWidget,
        reason: "platform $platform",
      );
      await tester.tap(find.text("Cancel"));
      await tester.pumpAndSettle();
    }
  });

  testWidgets("EF37 Back from a form whose start its store's clock skips "
      "shows the picker over the times it showed before, which the next "
      "pick's draft takes", (tester) async {
    ensureZones();
    final store = MemoryCalendarStore<String>(zone: tz.UTC);
    addTearDown(store.dispose);
    final start = tz.TZDateTime(tz.UTC, 2026, 3, 8, 2, 30);
    final end = tz.TZDateTime(tz.UTC, 2026, 3, 8, 3, 30);
    await pumpOpener(tester, (context) {
      return showCalendarEntryCreateForm<String>(
        context,
        store: store,
        range: CalendarCreateRange(start: start, end: end),
        payload: "Unpicked",
        color: placeColor,
        delegate: TestDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        // The check judges a skipped time on the clock of the time now
        // gives, so now follows the store's zone.
        now: () {
          final time = tz.TZDateTime(store.zone!, 2026, 4, 22);
          return CalendarNow(time: time, today: time);
        },
        kinds: pickerKinds,
      );
    });
    final picker = find.byKey(formKindPickerKey);
    const shown = "Sun,\u00A0Mar\u00A08,\u00A002:30-03:30";
    // Setup sanity: the picker shows the range on the store's clock.
    expect(find.descendant(of: picker, matching: find.text(shown)), findsOne);
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pumpAndSettle();
    // New York's clock skips 02:00 to 03:00 on 2026-03-08, so the form's
    // 02:30 start is a time the store's clock no longer reads.
    store.zone = tz.getLocation("America/New_York");
    await tester.pumpAndSettle();
    // Setup sanity: the form still holds that start, and says its clock
    // skips it.
    expect(timeFieldShows("Start time", "02:30"), findsOneWidget);
    expect(find.byKey(scheduleStartErrorKey), findsOneWidget);

    await tester.tap(formButton("Back"));
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text(shown)), findsOne);
    await tester.tap(find.byKey(formKindKey(1)));
    await tester.pumpAndSettle();
    final draft = tester.widget<CalendarEntryForm<String>>(formFinder()).entry;
    expect(draft.start, start);
    expect(draft.end, end);
  });

  testWidgets("EF38 a form given onBack offers Back in place of Cancel, "
      "whose tap calls it with the form's schedule and leaves the route "
      "open; a read-only form offers Close alone", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(9), at(10)),
    ]);
    addTearDown(store.dispose);
    final backs = <CalendarSchedule>[];
    Future<Object?> Function(BuildContext context) push(
      CalendarEntry<String> entry, {
      bool readOnly = false,
    }) {
      return (context) {
        return Navigator.of(context).push<Object?>(
          MaterialPageRoute<Object?>(
            builder: (context) {
              return Scaffold(
                body: CalendarEntryForm<String>(
                  store: store,
                  entry: entry,
                  delegate: TestDelegate(),
                  hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                  now: wednesdayStart,
                  readOnly: readOnly,
                  onBack: backs.add,
                ),
              );
            },
          ),
        );
      };
    }

    final draft = CalendarEntry<String>(
      start: at(11),
      end: at(12, 30),
      title: "",
      color: placeColor,
      payload: "",
    );
    await pumpOpener(tester, push(draft));
    expect(formButton("Back"), findsOneWidget);
    expect(formButton("Cancel"), findsNothing);
    await tester.tap(formButton("Back"));
    await tester.pumpAndSettle();
    expect(backs, <CalendarSchedule>[
      CalendarSchedule.of(at(11), at(12, 30), isAllDay: false),
    ]);
    expect(formFinder(), findsOneWidget);
    expect(await completionOf(tester, opened), (false, null));

    await tester.pumpWidget(const SizedBox());
    await pumpOpener(tester, push(store.storedEntry("a")!, readOnly: true));
    expect(formButton("Back"), findsNothing);
    expect(formButton("Close"), findsOneWidget);
  });

  testWidgets("EF39 a Save whose fields throw while it makes the entry it "
      "sends says the entry was not saved, the form taking input again and "
      "that error going on", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", at(13), at(14)),
    ]);
    addTearDown(store.dispose);
    final delegate = TestDelegate(fields: BrokenPayloadFields.new);
    for (final open in <Future<Object?> Function(BuildContext context)>[
      createOver(store, delegate: delegate),
      editOf(store, "a", delegate: delegate),
    ]) {
      await pumpOpener(tester, open);
      await tester.enterText(fieldFinder("Title"), "Planning");
      final uncaught = await saveCollecting(tester);
      expect(uncaught, <Matcher>[same(BrokenPayloadFields.broken)]);
      expect(find.text("The item couldn't be saved."), findsOneWidget);
      expect(tester.widget<TextField>(fieldFinder("Title")).enabled, isTrue);
      expect(isEnabled(tester, saveFinder()), isTrue);
      await tester.tap(formButton("Cancel"));
      await tester.pumpAndSettle();
      expect(formFinder(), findsNothing);
    }
  });

  testWidgets("EF40 a change of the store's hours checks the schedule under "
      "the new hours: hours that leave its times out refuse it, and hours "
      "that take them in admit it, so Save stores it", (tester) async {
    const outside = DefaultCalendarKitLocalizations();
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpOpener(tester, createOver(store));
    store.hours = CalendarDayHours(12 * 60, 17 * 60);
    await tester.pump();
    expect(startMessage(tester), outside.scheduleOutsideHoursMessage);
    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();

    final narrow = MemoryCalendarStore<String>(
      hours: CalendarDayHours(12 * 60, 17 * 60),
    );
    addTearDown(narrow.dispose);
    await pumpOpener(tester, createOver(narrow));
    // Setup sanity: the hours the form opens under refuse 9:00.
    expect(startMessage(tester), outside.scheduleOutsideHoursMessage);
    narrow.hours = CalendarDayHours(8 * 60, 17 * 60);
    await tester.pump();
    expect(startMessage(tester), isNull);
    await tester.enterText(fieldFinder("Title"), "Review");
    await tester.tap(saveFinder());
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
    expect(
      narrow.entriesOn(wednesday).map((shown) {
        return shown.entry.title;
      }),
      <String>["Review"],
    );
  });
}

/// [PlaceFields] whose payload throws [broken].
final class BrokenPayloadFields extends PlaceFields {
  BrokenPayloadFields(super.session);

  static final StateError broken = StateError("the payload broke");

  @override
  String get payload {
    throw broken;
  }
}

/// Three fields, the last below a tall gap, refused while it is empty.
final class ThreeFields extends CalendarEntryFormFields<String> {
  ThreeFields(super.session);

  final TextEditingController first = TextEditingController();
  final TextEditingController second = TextEditingController();
  final TextEditingController lastText = TextEditingController();
  final FocusNode last = FocusNode(debugLabel: "Last");

  @override
  String get payload {
    return lastText.text;
  }

  @override
  Map<Object, String> validate() {
    if (lastText.text.isEmpty) {
      return const <Object, String>{"last": "Fill in the last."};
    }
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return <Widget>[
      session.field(
        "first",
        child: TextField(
          controller: first,
          decoration: const InputDecoration(labelText: "First"),
        ),
      ),
      session.field(
        "second",
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: second,
              decoration: const InputDecoration(labelText: "Second"),
            ),
            const SizedBox(height: 900.0),
          ],
        ),
      ),
      session.field(
        "last",
        focusNode: last,
        child: TextField(
          controller: lastText,
          focusNode: last,
          scrollPadding: session.scrollPadding,
          decoration: InputDecoration(
            labelText: "Last",
            errorText: session.messageOf("last"),
          ),
        ),
      ),
    ];
  }

  @override
  void dispose() {
    first.dispose();
    second.dispose();
    lastText.dispose();
    last.dispose();
    super.dispose();
  }
}

/// [PlaceFields] with a Same day button, which switches the schedule's
/// options to no span of days and reports a change of kind.
final class KindFields extends PlaceFields {
  KindFields(super.session);

  bool spansDays = true;

  @override
  CalendarScheduleOptions get scheduleOptions {
    return CalendarScheduleOptions(spansDays: spansDays);
  }

  @override
  Widget? buildKind(BuildContext context) {
    return TextButton(
      onPressed: () {
        spansDays = false;
        session.kindChanged();
      },
      child: const Text("Same day"),
    );
  }
}

/// [PlaceFields] that read the form's strings and theme as they are made,
/// and show the title's label they read.
final class ReadingFields extends PlaceFields {
  ReadingFields(super.session)
    : label = session.strings.titleLabel,
      error = session.theme.error;

  final String label;
  final Color error;

  @override
  List<Widget> buildFields(BuildContext context) {
    return <Widget>[
      ...super.buildFields(context),
      Text("Read $label", style: TextStyle(color: error)),
    ];
  }
}

/// [PlaceFields] that call [CalendarEntryFormSession.field] from a builder
/// below their own build.
final class BuilderFields extends PlaceFields {
  BuilderFields(super.session);

  @override
  List<Widget> buildFields(BuildContext context) {
    return <Widget>[
      Builder(
        builder: (context) {
          return session.field("late", child: const SizedBox());
        },
      ),
    ];
  }
}

/// [PlaceFields] that count their builds.
final class CountingFields extends PlaceFields {
  CountingFields(super.session);

  int builds = 0;

  @override
  List<Widget> buildFields(BuildContext context) {
    builds++;
    return super.buildFields(context);
  }
}

/// [PlaceFields] whose schedule messages add a start message while the
/// place reads "late", reporting each edit as a change.
final class LateFields extends PlaceFields {
  LateFields(super.session);

  @override
  void onEdit() {
    super.onEdit();
    session.changed();
  }

  @override
  Map<String, String> scheduleMessagesOf(
    CalendarScheduleCheck<String> check,
    Map<String, String> messages,
  ) {
    if (place.text == "late") {
      return <String, String>{...messages, "start": "Too late."};
    }
    return messages;
  }
}

/// A page holding a [CalendarEntryForm] with no key, which [show] rebuilds
/// with another store or entry.
class SwitchingForm extends StatefulWidget {
  const SwitchingForm({super.key, required this.store, required this.entry});

  final CalendarStore<String> store;
  final CalendarEntry<String> entry;

  @override
  State<SwitchingForm> createState() {
    return SwitchingFormState();
  }
}

class SwitchingFormState extends State<SwitchingForm> {
  late CalendarStore<String> _store = widget.store;
  late CalendarEntry<String> _entry = widget.entry;

  void show({CalendarStore<String>? store, CalendarEntry<String>? entry}) {
    setState(() {
      _store = store ?? _store;
      _entry = entry ?? _entry;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CalendarEntryForm<String>(
        store: _store,
        entry: _entry,
        delegate: TestDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayStart,
      ),
    );
  }
}
