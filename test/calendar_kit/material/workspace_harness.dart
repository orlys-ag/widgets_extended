/// What the workspace's widget tests share: their clock and settings, the
/// delegate of notes with no fields, the styled builders, the stores whose
/// writes fail or wait, the data source whose reads fail, the kit themes of
/// distinctive motions, and the host that pumps a workspace in an app's
/// scaffold, with the finders of what it shows.
library;

import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

/// 11:07 on Wednesday, April 22 2026.
DateTime workspaceClock() {
  return DateTime(2026, 4, 22, 11, 7);
}

/// Tuesday, April 21 2026, the day before [wednesday].
final DateTime tuesday = DateTime(2026, 4, 21);

/// The workspace's settings: hours from 8:00 to 18:00 of 30-minute slots
/// and 15-minute steps, on the 24-hour clock.
final CalendarSettings workspaceSettings = CalendarSettings(
  hours: CalendarDayHours(8 * 60, 18 * 60),
  hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
);

/// A note's fields: none, the payload the entry's.
final class NoteFields extends CalendarEntryFormFields<String> {
  NoteFields(super.session);

  @override
  String get payload {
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

/// A delegate of [NoteFields], whose failed moves [moveFailure] and failed
/// deletes [deleteFailure] word, each the default where null.
final class NoteDelegate extends CalendarEntryFormDelegate<String> {
  const NoteDelegate({this.moveFailure, this.deleteFailure});

  final String? Function(Object error)? moveFailure;
  final String? Function(Object error)? deleteFailure;

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return NoteFields(session);
  }

  @override
  String? moveFailureMessageOf(Object error) {
    final wording = moveFailure;
    if (wording == null) {
      return super.moveFailureMessageOf(error);
    }
    return wording(error);
  }

  @override
  String? deleteFailureMessageOf(Object error) {
    final wording = deleteFailure;
    if (wording == null) {
      return super.deleteFailureMessageOf(error);
    }
    return wording(error);
  }
}

/// The style of each note: its colour for its edge.
CalendarKitEntryStyle noteStyleOf(CalendarEntry<String> entry) {
  return CalendarKitEntryStyle(edge: entry.color);
}

/// The styled builders of every workspace test.
const CalendarKitEntryBuilders<String> noteBuilders =
    CalendarKitEntryBuilders<String>(styleOf: noteStyleOf);

/// The colour of a new note's draft.
const Color draftColor = Color(0xFF2E7D5B);

/// The payload of a new note's draft: "Draft".
String draftPayloadOf(CalendarCreateRange range) {
  return "Draft";
}

/// A store refusal of the tests'.
final class TestStoreException extends CalendarStoreException {
  const TestStoreException();
}

/// A store of notes whose moves and deletes fail with what [failure] gives.
final class ThrowingStore extends MemoryCalendarStore<String> {
  ThrowingStore(this.failure, {super.entries, super.hours, super.zone});

  final Object Function() failure;

  @override
  Future<CalendarEntry<String>> requestMove(
    CalendarEntry<String> requested,
  ) async {
    throw failure();
  }

  @override
  Future<void> requestDelete(String id) async {
    throw failure();
  }
}

/// A store of notes whose moves wait in [moves] and whose deletes wait in
/// [deletes] for the test to answer.
final class HeldStore extends MemoryCalendarStore<String> {
  HeldStore({super.entries});

  final List<Completer<CalendarEntry<String>>> moves =
      <Completer<CalendarEntry<String>>>[];

  final List<Completer<void>> deletes = <Completer<void>>[];

  @override
  Future<CalendarEntry<String>> requestMove(CalendarEntry<String> requested) {
    final move = Completer<CalendarEntry<String>>();
    moves.add(move);
    return move.future;
  }

  @override
  Future<void> requestDelete(String id) {
    final delete = Completer<void>();
    deletes.add(delete);
    return delete.future;
  }
}

/// A data source holding [entries], whose reads fail where [readsFail],
/// recording each create it stores in [created].
class NoteSource implements CalendarDataSource<String> {
  NoteSource({List<CalendarEntry<String>> entries = const [], this.readsFail})
    : _entries = <CalendarEntry<String>>[...entries];

  final List<CalendarEntry<String>> _entries;

  /// Whether a read of [first] to [last] fails; null for none.
  final bool Function(DateTime first, DateTime last)? readsFail;

  final List<CalendarEntry<String>> created = <CalendarEntry<String>>[];
  final List<(DateTime, DateTime)> reads = <(DateTime, DateTime)>[];
  var _ids = 0;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    reads.add((first, last));
    if (readsFail?.call(first, last) ?? false) {
      return Future<List<CalendarEntry<String>>>.error(
        StateError("The read failed."),
      );
    }
    final end = DateTime(last.year, last.month, last.day + 1);
    return Future<List<CalendarEntry<String>>>.value(<CalendarEntry<String>>[
      for (final entry in _entries)
        if (entry.start.isBefore(end) && entry.end.isAfter(first)) entry,
    ]);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    final stored = draft.copyWith(id: "made-${_ids++}");
    created.add(stored);
    _entries.add(stored);
    return Future<CalendarEntry<String>>.value(stored);
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    _entries
      ..removeWhere((stored) {
        return stored.id == entry.id;
      })
      ..add(entry);
    return Future<CalendarEntry<String>>.value(entry);
  }

  @override
  Future<void> delete(String id) {
    _entries.removeWhere((stored) {
      return stored.id == id;
    });
    return Future<void>.value();
  }
}

/// A surface motion of its own durations.
const AnimationStyle kitSurface = AnimationStyle(
  duration: Duration(milliseconds: 345),
  reverseDuration: Duration(milliseconds: 123),
  curve: Curves.easeIn,
);

/// A dialog motion of its own duration.
const AnimationStyle kitDialog = AnimationStyle(
  duration: Duration(milliseconds: 234),
  curve: Curves.easeInOut,
  reverseCurve: Curves.easeOut,
);

/// A surface motion of durations apart from [kitSurface]'s.
const AnimationStyle formSurface = AnimationStyle(
  duration: Duration(milliseconds: 456),
  reverseDuration: Duration(milliseconds: 178),
  curve: Curves.easeOut,
);

/// [testKitTheme] with the surface motion [kitSurface] and the dialog
/// motion [kitDialog].
final CalendarKitThemeData motionKitTheme = testKitTheme.copyWith(
  surfaceMotion: kitSurface,
  dialogMotion: kitDialog,
);

/// [motionKitTheme] with the surface motion [formSurface], a forms' theme
/// apart from it.
final CalendarKitThemeData formKitTheme = motionKitTheme.copyWith(
  surfaceMotion: formSurface,
);

/// A controller over [store] in [settings], or else [workspaceSettings],
/// showing [view] on [selectedDay], or else Wednesday, disposed as the test
/// ends.
CalendarWorkspaceController<String> controllerOf(
  CalendarStore<String> store, {
  CalendarSettings? settings,
  CalendarViewKind view = CalendarViewKind.week,
  DateTime? selectedDay,
  CalendarEditPolicy<String> Function(CalendarSettings settings)? editPolicyOf,
}) {
  final controller = CalendarWorkspaceController<String>(
    store: store,
    settings: settings ?? workspaceSettings,
    editPolicyOf: editPolicyOf,
    view: view,
    selectedDay: selectedDay ?? wednesday,
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Pumps a workspace showing [controller], or with [shown] false the same
/// app with no workspace, in a `MaterialApp`'s `Scaffold`, its forms' fields
/// made by [delegate], its entries drawn by [noteBuilders] where
/// [builders], its loading and failure states by [loadingBuilder] and
/// [failureBuilder], its chips' kinds named by [entryKindOf], its clock
/// [clock], its today [today] and its bottom room [bottomPadding], its
/// forms' theme [formTheme], its drafts' payloads [payloadOf], its
/// settings sheet's barrier [settingsBarrierColor], its creates' resources
/// [createResources], its calendar's slot search [slotSearch], its moves'
/// warnings' callback [onMoveWarnings] and its drafts' kinds [kindsOf],
/// its Agenda headers drawn by [agendaHeaderBuilder] at the heights
/// [agendaHeaderExtentOf] gives, [agendaHeaderGap] over each day's rows,
/// and its views laid out by [layoutBuilder].
/// Under [kitTheme], where given, it lies under that [CalendarKitTheme];
/// [localizationsDelegates] go to the app, and [modalBarrierColor] to its
/// theme's bottom sheet theme.
Future<void> pumpWorkspace(
  WidgetTester tester,
  CalendarWorkspaceController<String> controller, {
  CalendarEntryFormDelegate<String> delegate = const NoteDelegate(),
  bool shown = true,
  bool builders = true,
  DateTime Function()? clock = workspaceClock,
  DateTime? today,
  CalendarKitThemeData? kitTheme,
  CalendarKitThemeData? formTheme,
  Color? settingsBarrierColor,
  bool settingsOffersOverlapSection = true,
  ValueChanged<CalendarEntryTapDetails<String>>? onEntryTap,
  bool dayCreatesAllDay = false,
  CalendarLoadingBuilder? loadingBuilder,
  CalendarFailureBuilder? failureBuilder,
  String? Function(CalendarEntry<String> entry)? entryKindOf,
  double bottomPadding = 0.0,
  List<LocalizationsDelegate<Object?>> localizationsDelegates =
      const <LocalizationsDelegate<Object?>>[],
  Color? modalBarrierColor,
  String Function(CalendarCreateRange range) payloadOf = draftPayloadOf,
  Set<CalendarResource> createResources = const <CalendarResource>{},
  CalendarSlotSearch? slotSearch,
  ValueChanged<CalendarMoveRequest<String>>? onMoveWarnings,
  List<CalendarEntryKind<String>> Function(CalendarCreateRange range)? kindsOf,
  bool offersRepeat = false,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  CalendarThemeData? calendarTheme,
  CalendarAgendaHeaderBuilder? agendaHeaderBuilder,
  double Function(CalendarAgendaHeaderDetails details)? agendaHeaderExtentOf,
  double agendaHeaderGap = 0.0,
  CalendarLayoutBuilder? layoutBuilder,
}) async {
  Widget body = shown
      ? CalendarWorkspace<String>(
          controller: controller,
          delegate: delegate,
          draftPayloadOf: payloadOf,
          draftColor: draftColor,
          draftKindsOf: kindsOf,
          entryStyleOf: builders ? noteStyleOf : null,
          formTheme: formTheme,
          blockBuilder: builders ? noteBuilders.block : null,
          chipBuilder: builders ? noteBuilders.chip : null,
          cardBuilder: builders ? noteBuilders.card : null,
          cardExtentOf: builders ? noteBuilders.cardExtent : null,
          agendaHeaderBuilder: agendaHeaderBuilder,
          agendaHeaderExtentOf: agendaHeaderExtentOf,
          agendaHeaderGap: agendaHeaderGap,
          layoutBuilder: layoutBuilder,
          loadingBuilder: loadingBuilder,
          failureBuilder: failureBuilder,
          entryKindOf: entryKindOf,
          clock: clock,
          today: today,
          bottomPadding: bottomPadding,
          settingsBarrierColor: settingsBarrierColor,
          settingsOffersOverlapSection: settingsOffersOverlapSection,
          onEntryTap: onEntryTap,
          dayCreatesAllDay: dayCreatesAllDay,
          createResources: createResources,
          slotSearch: slotSearch,
          onMoveWarnings: onMoveWarnings,
          offersRepeat: offersRepeat,
          seriesHorizonDays: seriesHorizonDays,
        )
      : const SizedBox.shrink();
  if (kitTheme != null) {
    body = CalendarKitTheme(data: kitTheme, child: body);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: <ThemeExtension<Object?>>[
          if (calendarTheme != null)
            CalendarThemeExtension(data: calendarTheme),
        ],
        splashFactory: NoSplash.splashFactory,
        bottomSheetTheme: BottomSheetThemeData(
          modalBarrierColor: modalBarrierColor,
        ),
      ),
      localizationsDelegates: localizationsDelegates,
      home: Scaffold(body: body),
    ),
  );
  await tester.pumpAndSettle();
}

/// The one calendar the workspace builds.
CalendarView<String> calendarOf(WidgetTester tester) {
  return tester.widget<CalendarView<String>>(find.byType(CalendarView<String>));
}

/// The one widget of type [W] whose entry is [id].
Finder entryWidget<W extends Widget>(
  String id,
  CalendarShownEntry<String> Function(W widget) entryOf,
) {
  return find.byWidgetPredicate((widget) {
    return widget is W && entryOf(widget).id == id;
  }, description: "$W of $id");
}

Finder blockOf(String id) {
  return entryWidget<CalendarKitEntryBlock<String>>(id, (widget) {
    return widget.entry;
  });
}

Finder cardOf(String id) {
  return entryWidget<CalendarKitEntryCard<String>>(id, (widget) {
    return widget.entry;
  });
}

/// The menu button of the card of [id].
Finder cardMenuOf(String id) {
  return find.descendant(
    of: cardOf(id),
    matching: find.byWidgetPredicate((widget) {
      return widget is PopupMenuButton;
    }),
  );
}

/// The open form.
Finder formFinder() {
  return find.byType(CalendarEntryForm<String>);
}

CalendarEntryForm<String> openForm(WidgetTester tester) {
  return tester.widget<CalendarEntryForm<String>>(formFinder());
}

/// The text button reading [label] in the open form.
Finder formButton(String label) {
  return find.descendant(
    of: formFinder(),
    matching: find.widgetWithText(TextButton, label),
  );
}

/// The text button reading [label] in the open dialog.
Finder dialogButton(String label) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, label),
  );
}

/// The snack bar showing [text].
Finder snackBarText(String text) {
  return find.descendant(of: find.byType(SnackBar), matching: find.text(text));
}

/// The animation controller of the one snack bar showing.
AnimationController snackBarController(WidgetTester tester) {
  return tester.widget<SnackBar>(find.byType(SnackBar)).animation!
      as AnimationController;
}

/// The header's settings button.
Finder settingsButton([String tooltip = "Calendar settings"]) {
  return find.descendant(
    of: find.byType(CalendarView<String>),
    matching: find.byTooltip(tooltip),
  );
}

/// Opens the settings sheet from the header's settings button.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(settingsButton());
  await tester.pumpAndSettle();
  // Setup sanity: the sheet is open.
  expect(find.byType(CalendarSettingsSheet), findsOneWidget);
}

/// Long-presses [block] and drops it one block height lower, then settles,
/// or where [settle] is false pumps a second. Runs the release in
/// [releaseZone] where given.
Future<void> moveBlockDown(
  WidgetTester tester,
  Finder block, {
  Future<void> Function(Future<void> Function() release)? releaseZone,
  bool settle = true,
}) async {
  final rect = tester.getRect(block);
  final gesture = await tester.startGesture(rect.center);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await gesture.moveBy(Offset(0.0, rect.height));
  await tester.pump();
  if (releaseZone == null) {
    await gesture.up();
  } else {
    await releaseZone(gesture.up);
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// Opens the menu of the card of [id] in Agenda and picks Delete, which
/// opens the delete confirmation. Runs the tap that opens the menu in
/// [menuZone] where given: the card's menu reports its pick in that tap's
/// zone.
Future<void> deleteFromCard(
  WidgetTester tester,
  String id, {
  Future<void> Function(Future<void> Function() tap)? menuZone,
}) async {
  Future<void> openMenu() {
    return tester.tap(cardMenuOf(id));
  }

  if (menuZone == null) {
    await openMenu();
  } else {
    await menuZone(openMenu);
  }
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byWidgetPredicate((widget) {
        return widget is PopupMenuItem;
      }),
      matching: find.text("Delete"),
    ),
  );
  await tester.pumpAndSettle();
  // Setup sanity: the confirmation is open.
  expect(find.byType(AlertDialog), findsOneWidget);
}
