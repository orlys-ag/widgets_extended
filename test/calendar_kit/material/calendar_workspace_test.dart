/// The kit's workspace: its settings sheet, its moves and deletes and the
/// words of their failures, its refused and failed creates, its words, its
/// header, its builds, its forms, its routes' and snack bars' motions, a
/// new controller, and the calendar it builds.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar/composition/calendar_header.dart'
    show calendarViewButtonKey;
import 'package:widgets_extended/calendar/views/timed_grid.dart' show TimedGrid;
import 'package:widgets_extended/calendar/views/day_cell.dart' show dayCellKey;
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show formKindKey, formKindPickerKey;
import 'package:widgets_extended/calendar_kit/material/calendar_settings_sheet.dart'
    show hoursSliderKey, slotLengthKey, zoneChipKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_harness.dart';
import 'workspace_harness.dart';

/// Thursday, April 23 2026, the day after the clock's.
final DateTime thursday = DateTime(2026, 4, 23);

DateTime thursdayAt(int hour, [int minute = 0]) {
  return DateTime(2026, 4, 23, hour, minute);
}

/// The calendar's timed grid.
TimedGrid<String> gridOf(WidgetTester tester) {
  return tester.widget<TimedGrid<String>>(find.byType(TimedGrid<String>));
}

/// The open settings sheet.
CalendarSettingsSheet sheetOf(WidgetTester tester) {
  return tester.widget<CalendarSettingsSheet>(
    find.byType(CalendarSettingsSheet),
  );
}

/// The settings the open sheet's slot section shows.
CalendarSettings shownSettings(WidgetTester tester) {
  return tester
      .widget<CalendarSettingsSlotSection>(
        find.byType(CalendarSettingsSlotSection),
      )
      .settings;
}

/// Taps the open sheet's slot length button of [minutes].
Future<void> chooseSlotLength(WidgetTester tester, int minutes) async {
  final button = find.descendant(
    of: find.byKey(slotLengthKey),
    matching: find.text("$minutes"),
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// Taps the open sheet's chip of the zone [name].
Future<void> chooseZone(WidgetTester tester, String name) async {
  final chip = find.byKey(zoneChipKey(name));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

/// Drags the open sheet's hours slider's thumb at the hour [from] to the
/// hour [to]. The slider's track runs half a thumb, 10 logical pixels, in
/// from each edge, and its 24 divisions snap the thumb to the nearest hour.
Future<void> dragHoursThumb(
  WidgetTester tester, {
  required int from,
  required int to,
}) async {
  final slider = find.byKey(hoursSliderKey);
  await tester.ensureVisible(slider);
  await tester.pumpAndSettle();
  final rect = tester.getRect(slider);
  const inset = 10.0;
  Offset at(int hour) {
    return Offset(
      rect.left + inset + (rect.width - 2 * inset) * hour / 24,
      rect.center.dy,
    );
  }

  await tester.dragFrom(at(from), at(to) - at(from));
  await tester.pumpAndSettle();
}

/// Closes the open sheet or dialog by a tap on its barrier.
Future<void> closeRoute(WidgetTester tester) async {
  await tester.tapAt(const Offset(10.0, 10.0));
  await tester.pumpAndSettle();
}

/// The kit's English words with the workspace's three of their own.
final class WorkspaceWords extends DefaultCalendarKitLocalizations {
  const WorkspaceWords();

  @override
  String get settingsTooltip {
    return "Options";
  }

  @override
  String get createRefusedMessage {
    return "That day is closed.";
  }

  @override
  String get createReadFailedMessage {
    return "That day did not load.";
  }
}

/// A delegate that loads [words] for every locale.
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
    return false;
  }
}

/// A store's reads of days from May on fail.
bool failsFromMay(DateTime first, DateTime last) {
  return last.isAfter(DateTime(2026, 5));
}

/// Asks a create on Tuesday under the history lock, which refuses it, over
/// [controller] shown by a workspace.
Future<void> createOnLockedTuesday(
  WidgetTester tester,
  CalendarWorkspaceController<String> controller,
) async {
  controller.calendar.selectedDay = tuesday;
  await tester.pumpAndSettle();
  controller.createOnSelectedDay();
  await tester.pumpAndSettle();
}

/// Asks a create on a day three weeks on, whose read fails, over
/// [controller] shown by a workspace.
Future<void> createOnUnreadDay(
  WidgetTester tester,
  CalendarWorkspaceController<String> controller,
) async {
  controller.calendar.selectedDay = DateTime(2026, 5, 13);
  await tester.pumpAndSettle();
  controller.createOnSelectedDay();
  await tester.pumpAndSettle();
}

/// A controller over [NoteSource]'s caching store whose reads from May on
/// fail, disposed as the test ends.
CalendarWorkspaceController<String> failingReadsController({
  CalendarSettings? settings,
}) {
  final controller = CalendarWorkspaceController<String>.caching(
    dataSource: NoteSource(readsFail: failsFromMay),
    settings: settings ?? workspaceSettings,
    view: CalendarViewKind.week,
    selectedDay: wednesday,
  );
  addTearDown(controller.dispose);
  return controller;
}

/// The nearest [CalendarKitTheme] above the open form.
CalendarKitThemeData formKitThemeData(WidgetTester tester) {
  return tester
      .widget<CalendarKitTheme>(
        find
            .ancestor(of: formFinder(), matching: find.byType(CalendarKitTheme))
            .first,
      )
      .data;
}

/// The loading state of the tests' calendars.
Widget loadingOf(BuildContext context, CalendarLoadingState state) {
  return const SizedBox.shrink();
}

/// The failure state of the tests' calendars.
Widget failureOf(BuildContext context, CalendarFailureState state) {
  return const SizedBox.shrink();
}

/// Every note's kind: "Note".
String? noteKindOf(CalendarEntry<String> entry) {
  return "Note";
}

/// Removes the snack bar showing at once, so the next one may run another
/// motion.
Future<void> removeSnackBar(WidgetTester tester) async {
  ScaffoldMessenger.of(
    tester.element(find.byType(Scaffold).first),
  ).removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

/// The route of the widget [finder] finds.
ModalRoute<Object?> routeOf(WidgetTester tester, Finder finder) {
  return ModalRoute.of(tester.element(finder))!;
}

/// Closes the open form by its Cancel or Close.
Future<void> closeForm(WidgetTester tester) async {
  final cancel = formButton("Cancel");
  await tester.tap(cancel.evaluate().isEmpty ? formButton("Close") : cancel);
  await tester.pumpAndSettle();
}

/// The durations of the snack bar showing.
(Duration?, Duration?) snackBarDurations(WidgetTester tester) {
  final controller = snackBarController(tester);
  return (controller.duration, controller.reverseDuration);
}

/// The durations [style] gives a snack bar.
(Duration?, Duration?) durationsOf(AnimationStyle style) {
  return (style.duration, style.reverseDuration);
}

void main() {
  setUpAll(ensureZones);

  testWidgets("WK1 the header's settings button opens the settings sheet, "
      "whose slot length, hours and zone set the controller's settings, "
      "the calendar's and the store's, and which follows a change of the "
      "settings or the zone the app makes while it is open, and shows the "
      "controller's again where a change it reported did not "
      "take", (tester) async {
    final lima = tz.getLocation("America/Lima");
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final controller = controllerOf(
      store,
      settings: workspaceSettings.copyWith(
        slotMinutes: 15,
        hours: CalendarDayHours(9 * 60 + 15, 17 * 60 + 45),
      ),
    );
    controller.zones.add(lima);
    await pumpWorkspace(tester, controller);
    // Setup sanity: the grid shows the settings' slots and hours.
    expect(gridOf(tester).slotMinutes, 15);
    expect(gridOf(tester).hours, CalendarDayHours(9 * 60 + 15, 17 * 60 + 45));

    await tester.tap(find.byTooltip("Calendar settings"));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarSettingsSheet), findsOneWidget);
    expect(identical(sheetOf(tester).clock, workspaceClock), isTrue);

    await chooseSlotLength(tester, 60);
    expect(controller.settings.slotMinutes, 60);
    expect(gridOf(tester).slotMinutes, 60);
    expect(store.hours, CalendarDayHours(9 * 60, 18 * 60));

    await dragHoursThumb(tester, from: 9, to: 10);
    await dragHoursThumb(tester, from: 18, to: 16);
    expect(store.hours, CalendarDayHours(10 * 60, 16 * 60));
    expect(gridOf(tester).hours, CalendarDayHours(10 * 60, 16 * 60));

    await chooseZone(tester, "America/Lima");
    expect(store.zone, same(lima));

    // With the sheet open, the app's change of the settings and of the
    // zone show in it, and its next change builds on them.
    controller.settings = controller.settings.copyWith(
      weekdays: CalendarWeekdaySet.workweek,
    );
    await tester.pumpAndSettle();
    expect(sheetOf(tester).settings, controller.settings);
    expect(shownSettings(tester).weekdays, CalendarWeekdaySet.workweek);
    await chooseSlotLength(tester, 30);
    expect(controller.settings.weekdays, CalendarWeekdaySet.workweek);
    expect(controller.settings.slotMinutes, 30);

    final tokyo = tz.getLocation("Asia/Tokyo");
    store.zone = tokyo;
    await tester.pumpAndSettle();
    expect(sheetOf(tester).zone, same(tokyo));

    final shown = sheetOf(tester);
    await store.create(
      CalendarEntry<String>(
        start: thursday,
        end: DateTime(2026, 4, 24),
        title: "Holiday",
        color: noteColor,
        payload: "Holiday",
        isAllDay: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(identical(sheetOf(tester), shown), isTrue);

    // A host listener that sets a change back: the sheet shows the
    // controller's settings again.
    final kept = controller.settings;
    void setBack() {
      if (controller.settings.slotMinutes == 60) {
        controller.settings = kept;
      }
    }

    controller.addListener(setBack);
    await chooseSlotLength(tester, 60);
    controller.removeListener(setBack);
    expect(controller.settings, kept);
    expect(shownSettings(tester), kept);
    await closeRoute(tester);

    // An edit policy that throws for a change: the change goes on to the
    // gesture, and the sheet shows the controller's settings again.
    final broken = StateError("editPolicyOf broke");
    final throwing = controllerOf(
      storeOf(const <CalendarEntry<String>>[]),
      editPolicyOf: (settings) {
        if (settings.slotMinutes == 5) {
          throw broken;
        }
        return settings.editPolicyFor<String>();
      },
    );
    addTearDown(throwing.store.dispose);
    await pumpWorkspace(tester, throwing);
    await openSettings(tester);
    await chooseSlotLength(tester, 5);
    expect(tester.takeException(), same(broken));
    expect(throwing.settings, workspaceSettings);
    expect(shownSettings(tester), workspaceSettings);
    await closeRoute(tester);

    // A workspace given no clock gives the sheet the device's.
    await pumpWorkspace(tester, controller, clock: null);
    await openSettings(tester);
    expect(sheetOf(tester).clock, DateTime.now);
  });

  testWidgets("WK2 a block moved one block height down in Week holds the "
      "next hour in the store", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    await pumpWorkspace(tester, controllerOf(store));
    await moveBlockDown(tester, blockOf("a"));
    expect(store.storedEntry("a")!.start, thursdayAt(10));
    expect(store.storedEntry("a")!.end, thursdayAt(11));
  });

  testWidgets("WK3 a failed move says why in a snack bar: the kit's words "
      "for a store's refusal or a pending write, that the item was not "
      "saved for any other error, the delegate's where it gives some, and "
      "where its lookup throws that the item was not saved, that throw "
      "going on to the drag's release; and nothing after the workspace "
      "left the tree", (tester) async {
    Object failure = const TestStoreException();
    final store = ThrowingStore(
      () {
        return failure;
      },
      entries: <CalendarEntry<String>>[
        note("a", "Review", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    const strings = DefaultCalendarKitLocalizations();
    await pumpWorkspace(tester, controller);

    await moveBlockDown(tester, blockOf("a"));
    expect(snackBarText(strings.entryWriteRefusedMessage), findsOneWidget);
    expect(store.storedEntry("a")!.start, thursdayAt(9));

    failure = const CalendarWritePendingException("a");
    await moveBlockDown(tester, blockOf("a"));
    expect(snackBarText(strings.entryPendingMessage), findsOneWidget);

    failure = StateError("The network is down.");
    await moveBlockDown(tester, blockOf("a"));
    expect(snackBarText(strings.saveFailedMessage), findsOneWidget);

    failure = const TestStoreException();
    await pumpWorkspace(
      tester,
      controller,
      delegate: NoteDelegate(
        moveFailure: (error) {
          return "Room taken.";
        },
      ),
    );
    await moveBlockDown(tester, blockOf("a"));
    expect(snackBarText("Room taken."), findsOneWidget);

    final broken = StateError("moveFailureMessageOf broke");
    await pumpWorkspace(
      tester,
      controller,
      delegate: NoteDelegate(
        moveFailure: (error) {
          throw broken;
        },
      ),
    );
    final uncaught = <Object>[];
    await moveBlockDown(
      tester,
      blockOf("a"),
      releaseZone: (release) async {
        await runZonedGuarded(release, (error, stackTrace) {
          uncaught.add(error);
        });
      },
    );
    expect(uncaught, <Matcher>[same(broken)]);
    expect(snackBarText(strings.saveFailedMessage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("WK3 a move whose write fails after the workspace left the "
      "tree shows nothing and lets nothing go on", (tester) async {
    final store = HeldStore(
      entries: <CalendarEntry<String>>[
        note("a", "Review", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    await pumpWorkspace(tester, controller);
    await moveBlockDown(tester, blockOf("a"), settle: false);
    // Setup sanity: the move waits on the store.
    expect(store.moves, hasLength(1));

    await pumpWorkspace(tester, controller, shown: false);
    store.moves.single.completeError(const TestStoreException());
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets("WK4 an Agenda card's Delete asks first and deletes where "
      "Delete was pressed; a failed delete says why in the kit's words or "
      "the delegate's, and where its lookup throws that the item was not "
      "deleted, that throw going on to the tap that opened the card's "
      "menu; and a confirmation answered after the workspace took another "
      "controller deletes nothing", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    await pumpWorkspace(
      tester,
      controllerOf(store, view: CalendarViewKind.agenda),
    );
    await deleteFromCard(tester, "a");
    await tester.tap(dialogButton("Cancel"));
    await tester.pumpAndSettle();
    expect(store.storedEntry("a"), isNotNull);
    await deleteFromCard(tester, "a");
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(store.storedEntry("a"), isNull);

    final failing = ThrowingStore(
      () {
        return const TestStoreException();
      },
      entries: <CalendarEntry<String>>[
        note("b", "Plan", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(failing.dispose);
    final controller = controllerOf(failing, view: CalendarViewKind.agenda);
    await pumpWorkspace(tester, controller);
    await deleteFromCard(tester, "b");
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(snackBarText(strings.entryWriteRefusedMessage), findsOneWidget);

    await pumpWorkspace(
      tester,
      controller,
      delegate: NoteDelegate(
        deleteFailure: (error) {
          return "Kept.";
        },
      ),
    );
    await deleteFromCard(tester, "b");
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(snackBarText("Kept."), findsOneWidget);

    final broken = StateError("deleteFailureMessageOf broke");
    await pumpWorkspace(
      tester,
      controller,
      delegate: NoteDelegate(
        deleteFailure: (error) {
          throw broken;
        },
      ),
    );
    final uncaught = <Object>[];
    await deleteFromCard(
      tester,
      "b",
      menuZone: (tap) async {
        await runZonedGuarded(tap, (error, stackTrace) {
          uncaught.add(error);
        });
      },
    );
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(uncaught, <Matcher>[same(broken)]);
    expect(snackBarText(strings.deleteFailedMessage), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The confirmation answered after the workspace took another
    // controller deletes from neither store.
    final first = storeOf(<CalendarEntry<String>>[
      note("c", "Sync", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(first.dispose);
    final second = storeOf(<CalendarEntry<String>>[
      note("c", "Sync", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(second.dispose);
    final firstController = controllerOf(first, view: CalendarViewKind.agenda);
    await pumpWorkspace(tester, firstController);
    await deleteFromCard(tester, "c");
    await pumpWorkspace(
      tester,
      controllerOf(second, view: CalendarViewKind.agenda),
    );
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(first.storedEntry("c"), isNotNull);
    expect(second.storedEntry("c"), isNotNull);
  });

  testWidgets("WK4 a confirmation answered after the workspace left the "
      "tree and its controller was disposed deletes nothing, and a delete "
      "that fails after the workspace left the tree shows nothing; neither "
      "lets anything go on", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    final disposed = CalendarWorkspaceController<String>(
      store: store,
      settings: workspaceSettings,
      view: CalendarViewKind.agenda,
      selectedDay: wednesday,
    );
    await pumpWorkspace(tester, disposed);
    await deleteFromCard(tester, "a");
    await pumpWorkspace(tester, disposed, shown: false);
    disposed.dispose();
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(store.storedEntry("a"), isNotNull);

    final held = HeldStore(
      entries: <CalendarEntry<String>>[
        note("b", "Plan", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(held.dispose);
    final controller = controllerOf(held, view: CalendarViewKind.agenda);
    await pumpWorkspace(tester, controller);
    await deleteFromCard(tester, "b");
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    // Setup sanity: the delete waits on the store.
    expect(held.deletes, hasLength(1));

    await pumpWorkspace(tester, controller, shown: false);
    held.deletes.single.completeError(const TestStoreException());
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
  testWidgets("WK5 a create asked on a day with no time left says no new "
      "item can start on it, and one on a day whose read fails that its "
      "items could not be read, each opening no form", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final locked = controllerOf(
      store,
      settings: workspaceSettings.copyWith(lockPast: true),
    );
    await pumpWorkspace(tester, locked);
    await createOnLockedTuesday(tester, locked);
    expect(snackBarText(strings.createRefusedMessage), findsOneWidget);
    expect(formFinder(), findsNothing);

    final unread = failingReadsController();
    await pumpWorkspace(tester, unread);
    await createOnUnreadDay(tester, unread);
    expect(snackBarText(strings.createReadFailedMessage), findsOneWidget);
    expect(formFinder(), findsNothing);
  });

  testWidgets("WK6 under kit strings of the app's own, the settings button "
      "and the create messages say its words and neither English "
      "default", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    const words = WorkspaceWords();
    const delegates = <LocalizationsDelegate<Object?>>[WordsDelegate(words)];
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final locked = controllerOf(
      store,
      settings: workspaceSettings.copyWith(lockPast: true),
    );
    await pumpWorkspace(tester, locked, localizationsDelegates: delegates);
    expect(settingsButton(words.settingsTooltip), findsOneWidget);
    expect(find.byTooltip(strings.settingsTooltip), findsNothing);
    await createOnLockedTuesday(tester, locked);
    expect(snackBarText(words.createRefusedMessage), findsOneWidget);
    expect(find.text(strings.createRefusedMessage), findsNothing);

    final unread = failingReadsController();
    await pumpWorkspace(tester, unread, localizationsDelegates: delegates);
    await createOnUnreadDay(tester, unread);
    expect(snackBarText(words.createReadFailedMessage), findsOneWidget);
    expect(find.text(strings.createReadFailedMessage), findsNothing);
  });

  testWidgets("WK7 the header is the built-in one, then the settings "
      "button, the row's last, 4 px after the view button, centred on its "
      "row and drawn in its colour, circle and icon size", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    await pumpWorkspace(tester, controllerOf(store));
    final settings = settingsButton();
    final view = find.byKey(calendarViewButtonKey);
    expect(settings, findsOneWidget);
    expect(view, findsOneWidget);
    expect(
      find.descendant(of: settings, matching: find.byIcon(Icons.tune)),
      findsOneWidget,
    );
    // The button's tap target, as the view button's rect is.
    final button = find.ancestor(
      of: find.descendant(of: settings, matching: find.byIcon(Icons.tune)),
      matching: find.byType(IconButton),
    );
    final rect = tester.getRect(button);
    expect(rect.left - tester.getRect(view).right, 4.0);
    expect(rect.center.dy, tester.getRect(view).center.dy);

    Color? glyph(Finder finder) {
      return tester
          .widget<RichText>(
            find.descendant(
              of: find.descendant(of: finder, matching: find.byType(Icon)),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style!
          .color;
    }

    expect(glyph(settings), glyph(view));

    Finder inkOf(Finder finder) {
      return find.descendant(of: finder, matching: find.byType(Material)).first;
    }

    Finder iconOf(Finder finder) {
      return find.descendant(of: finder, matching: find.byType(Icon));
    }

    expect(tester.getSize(inkOf(button)), tester.getSize(inkOf(view)));
    expect(
      tester.widget<Material>(inkOf(button)).shape,
      tester.widget<Material>(inkOf(view)).shape,
    );
    expect(tester.getSize(iconOf(button)), tester.getSize(iconOf(view)));
  });

  testWidgets("WK8 a zoom, a scroll, a selection and a store notify build "
      "no workspace; a settings change builds a calendar of the new "
      "settings; and a parent's build that changes nothing hands the "
      "calendar equal callbacks and header builder and the same "
      "policy", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    await pumpWorkspace(tester, controller);
    final built = calendarOf(tester);

    controller.calendar.setZoom(minDayWidth: 90.0);
    await tester.pumpAndSettle();
    // Setup sanity: the zoom notified.
    expect(controller.calendar.minDayWidth, 90.0);
    expect(identical(calendarOf(tester), built), isTrue);

    final scrolled = gridOf(tester);
    await tester.drag(find.byType(TimedGrid<String>), const Offset(0.0, -80.0));
    await tester.pumpAndSettle();
    expect(identical(calendarOf(tester), built), isTrue);
    expect(identical(gridOf(tester), scrolled), isTrue);

    controller.calendar.view = CalendarViewKind.day;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(dayCellKey(thursday)));
    await tester.pumpAndSettle();
    // Setup sanity: the tap selected the day.
    expect(controller.calendar.selectedDay, thursday);
    expect(identical(calendarOf(tester), built), isTrue);

    await store.create(
      CalendarEntry<String>(
        start: thursdayAt(14),
        end: thursdayAt(15),
        title: "Lunch",
        color: noteColor,
        payload: "Lunch",
      ),
    );
    await tester.pumpAndSettle();
    expect(identical(calendarOf(tester), built), isTrue);

    final changed = workspaceSettings.copyWith(
      weekdays: CalendarWeekdaySet.workweek,
      slotMinutes: 60,
      snapMinutes: 30,
      hourLabelFormat: CalendarHourLabelFormat.twelveHour,
      monthLayout: CalendarMonthLayout.values.firstWhere((layout) {
        return layout != workspaceSettings.monthLayout;
      }),
    );
    controller.settings = changed;
    await tester.pumpAndSettle();
    final rebuilt = calendarOf(tester);
    expect(identical(rebuilt, built), isFalse);
    expect(rebuilt.weekdays, changed.weekdays);
    expect(rebuilt.slotMinutes, changed.slotMinutes);
    expect(rebuilt.snapMinutes, changed.snapMinutes);
    expect(rebuilt.hourLabelFormat, changed.hourLabelFormat);
    expect(rebuilt.monthLayout, changed.monthLayout);
    expect(identical(rebuilt.editPolicy, controller.editPolicy), isTrue);

    await pumpWorkspace(tester, controller);
    final again = calendarOf(tester);
    // Setup sanity: the parent's build built the calendar anew.
    expect(identical(again, rebuilt), isFalse);
    expect(again.onEntryTap, rebuilt.onEntryTap);
    expect(again.onCreateRange, rebuilt.onCreateRange);
    expect(again.onMoveRequest, rebuilt.onMoveRequest);
    expect(again.onEditRequest, rebuilt.onEditRequest);
    expect(again.onDeleteRequest, rebuilt.onDeleteRequest);
    expect(again.onCreateRefused, rebuilt.onCreateRefused);
    expect(again.onCreateReadFailed, rebuilt.onCreateReadFailed);
    expect(again.headerBuilder, rebuilt.headerBuilder);
    expect(identical(again.editPolicy, rebuilt.editPolicy), isTrue);
  });

  testWidgets("WK9 a tap on an entry opens the edit form, or the read-only "
      "form for an entry the policy locks; a create opens the create form "
      "on the app's draft; a card's Edit opens the edit form; and each "
      "takes the controller's policy, the settings' step, first weekday "
      "and hour labels, the app's style and delegate, and the time now on "
      "the store's zone's clock", (tester) async {
    final lima = tz.getLocation("America/Lima");
    DateTime limaAt(DateTime day, int hour) {
      return tz.TZDateTime(lima, day.year, day.month, day.day, hour);
    }

    final store = MemoryCalendarStore<String>(
      zone: lima,
      entries: <CalendarEntry<String>>[
        note("a", "Review", limaAt(thursday, 9), limaAt(thursday, 10)),
        note("t", "Retro", limaAt(tuesday, 9), limaAt(tuesday, 10)),
        note(
          "f",
          "Sync",
          limaAt(DateTime(2026, 4, 24), 11),
          limaAt(DateTime(2026, 4, 24), 12),
        ),
      ],
    );
    addTearDown(store.dispose);
    const delegate = NoteDelegate();
    final settings = workspaceSettings.copyWith(
      snapMinutes: 10,
      weekdays: CalendarWeekdaySet.of(const <int>[
        0,
        1,
        2,
        3,
        4,
        5,
        6,
      ], firstColumn: 6),
    );
    final controller = controllerOf(store, settings: settings);
    final expectedTime = CalendarDates.inZone(workspaceClock(), zone: lima);
    final nows = <CalendarNow>[];
    final picked = <CalendarCreateRange>[];
    String recordedPayloadOf(CalendarCreateRange range) {
      picked.add(range);
      return draftPayloadOf(range);
    }

    void expectForm({required bool readOnly}) {
      final form = openForm(tester);
      expect(form.readOnly, readOnly);
      expect(form.hourLabelFormat, settings.hourLabelFormat);
      expect(form.entryStyleOf, same(noteStyleOf));
      expect(form.delegate, same(delegate));
      if (!readOnly) {
        expect(identical(form.policy, controller.editPolicy), isTrue);
        expect(form.minuteStep, 10);
        expect(form.firstColumn, 6);
      }
      nows.add(form.now!());
    }

    Future<void> close() async {
      final cancel = formButton("Cancel");
      await tester.tap(
        cancel.evaluate().isEmpty ? formButton("Close") : cancel,
      );
      await tester.pumpAndSettle();
    }

    await pumpWorkspace(
      tester,
      controller,
      delegate: delegate,
      payloadOf: recordedPayloadOf,
    );
    await tester.tap(blockOf("a"));
    await tester.pumpAndSettle();
    expectForm(readOnly: false);
    expect(openForm(tester).entry.id, "a");
    expect(picked, isEmpty);
    await close();

    // A hold on the empty 14:00 step creates there, over one step: an
    // hour is half the height from 9:00's block to 11:00's.
    final block = tester.getRect(blockOf("a"));
    final hour = (tester.getRect(blockOf("f")).top - block.top) / 2.0;
    await tester.longPressAt(
      Offset(block.center.dx, block.top + 5.0 * hour + hour / 12.0),
    );
    await tester.pumpAndSettle();
    expectForm(readOnly: false);
    final draft = openForm(tester).entry;
    expect(draft.id, isNull);
    expect(draft.start, limaAt(thursday, 14));
    expect(draft.end, limaAt(thursday, 14).add(const Duration(minutes: 10)));
    expect(draft.payload, "Draft");
    expect(draft.color, draftColor);
    expect(picked, hasLength(1));
    expect(picked.single.start, draft.start);
    expect(picked.single.end, draft.end);
    expect(picked.single.isAllDay, isFalse);
    await close();

    controller.calendar.view = CalendarViewKind.agenda;
    await tester.pumpAndSettle();
    await tester.tap(cardMenuOf("a"));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byWidgetPredicate((widget) {
          return widget is PopupMenuItem;
        }),
        matching: find.text("Edit"),
      ),
    );
    await tester.pumpAndSettle();
    expectForm(readOnly: false);
    expect(openForm(tester).entry.id, "a");
    await close();

    controller.settings = settings.copyWith(lockPast: true);
    controller.calendar.view = CalendarViewKind.week;
    await tester.pumpAndSettle();
    await tester.tap(blockOf("t"));
    await tester.pumpAndSettle();
    expectForm(readOnly: true);
    await close();

    expect(nows, hasLength(4));
    for (final now in nows) {
      expect(now.time, isA<tz.TZDateTime>());
      expect((now.time as tz.TZDateTime).location, same(lima));
      expect(now.time, expectedTime);
      expect(
        now.today,
        CalendarNow(time: expectedTime, today: expectedTime).today,
      );
    }

    await pumpWorkspace(
      tester,
      controller,
      delegate: delegate,
      today: thursday,
    );
    await tester.tap(blockOf("a"));
    await tester.pumpAndSettle();
    final given = openForm(tester).now!();
    expect(given.time, expectedTime);
    expect(given.today, CalendarNow(time: expectedTime, today: thursday).today);
    // Setup sanity: the two todays differ.
    expect(given.today, isNot(nows.first.today));
  });
  testWidgets("WK10 the forms draw in the kit theme above, or the form "
      "theme given; the settings route runs the kit theme's surface motion "
      "over the barrier given, or the theme's modal barrier; the delete "
      "confirmation runs its dialog motion; every snack bar runs the forms' "
      "theme's surface motion; and all are off where the platform asks for "
      "no animations", (tester) async {
    const themeBarrier = Color(0x33102030);
    const givenBarrier = Color(0x22405060);
    final store = ThrowingStore(
      () {
        return const TestStoreException();
      },
      entries: <CalendarEntry<String>>[
        note("a", "Review", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(store.dispose);
    final controller = controllerOf(
      store,
      settings: workspaceSettings.copyWith(lockPast: true),
    );

    for (final still in <bool>[false, true]) {
      if (still) {
        disableAnimations(tester);
      }
      AnimationStyle on(AnimationStyle style) {
        return still ? AnimationStyle.noAnimation : style;
      }

      final reason = "still: $still";
      controller.calendar.view = CalendarViewKind.week;
      await pumpWorkspace(
        tester,
        controller,
        kitTheme: motionKitTheme,
        modalBarrierColor: themeBarrier,
      );
      await tester.tap(blockOf("a"));
      await tester.pumpAndSettle();
      expect(formKitThemeData(tester), motionKitTheme, reason: reason);
      expect(
        CalendarKitTheme.of(tester.element(formFinder())).surfaceMotion,
        on(kitSurface),
        reason: reason,
      );
      expect(
        (routeOf(tester, formFinder()) as ModalBottomSheetRoute<Object?>)
            .sheetAnimationStyle,
        on(kitSurface),
        reason: reason,
      );
      await closeForm(tester);

      await openSettings(tester);
      final settingsRoute =
          routeOf(tester, find.byType(CalendarSettingsSheet))
              as ModalBottomSheetRoute<Object?>;
      expect(settingsRoute.sheetAnimationStyle, on(kitSurface), reason: reason);
      expect(settingsRoute.barrierColor, themeBarrier, reason: reason);
      await closeRoute(tester);
      await pumpWorkspace(
        tester,
        controller,
        kitTheme: motionKitTheme,
        modalBarrierColor: themeBarrier,
        settingsBarrierColor: givenBarrier,
      );
      await openSettings(tester);
      expect(
        routeOf(tester, find.byType(CalendarSettingsSheet)).barrierColor,
        givenBarrier,
        reason: reason,
      );
      await closeRoute(tester);

      await moveBlockDown(tester, blockOf("a"));
      expect(
        snackBarDurations(tester),
        durationsOf(on(kitSurface)),
        reason: reason,
      );
      await removeSnackBar(tester);

      controller.calendar.view = CalendarViewKind.agenda;
      await tester.pumpAndSettle();
      await deleteFromCard(tester, "a");
      expect(
        routeOf(tester, find.byType(AlertDialog)).transitionDuration,
        on(kitDialog).duration,
        reason: reason,
      );
      await tester.tap(dialogButton("Cancel"));
      await tester.pumpAndSettle();

      // A form theme apart: the forms draw in it and every snack bar runs
      // its surface motion, a refused create's and a failed read's too.
      controller.calendar.view = CalendarViewKind.week;
      await pumpWorkspace(
        tester,
        controller,
        kitTheme: motionKitTheme,
        formTheme: formKitTheme,
      );
      await tester.tap(blockOf("a"));
      await tester.pumpAndSettle();
      expect(formKitThemeData(tester), formKitTheme, reason: reason);
      expect(
        CalendarKitTheme.of(tester.element(formFinder())).surfaceMotion,
        on(formSurface),
        reason: reason,
      );
      await closeForm(tester);
      await moveBlockDown(tester, blockOf("a"));
      expect(
        snackBarDurations(tester),
        durationsOf(on(formSurface)),
        reason: reason,
      );
      await removeSnackBar(tester);
      await createOnLockedTuesday(tester, controller);
      expect(
        snackBarDurations(tester),
        durationsOf(on(formSurface)),
        reason: reason,
      );
      await removeSnackBar(tester);
      controller.calendar.selectedDay = wednesday;
      await tester.pumpAndSettle();

      final unread = failingReadsController();
      await pumpWorkspace(
        tester,
        unread,
        kitTheme: motionKitTheme,
        formTheme: formKitTheme,
      );
      await createOnUnreadDay(tester, unread);
      expect(
        snackBarDurations(tester),
        durationsOf(on(formSurface)),
        reason: reason,
      );
      await removeSnackBar(tester);
    }
  });

  testWidgets("WK10 a form opened while the platform asks for no "
      "animations runs the forms' theme's surface motion again once the "
      "setting turns back on, as the workspace's own snack bars then "
      "do", (tester) async {
    final store = ThrowingStore(
      () {
        return const TestStoreException();
      },
      entries: <CalendarEntry<String>>[
        note("a", "Review", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    disableAnimations(tester);
    await pumpWorkspace(
      tester,
      controller,
      kitTheme: motionKitTheme,
      formTheme: formKitTheme,
    );
    await tester.tap(blockOf("a"));
    await tester.pumpAndSettle();
    // Setup sanity: the form opened with every motion off.
    expect(
      CalendarKitTheme.of(tester.element(formFinder())).surfaceMotion,
      AnimationStyle.noAnimation,
    );
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpAndSettle();
    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Delete"));
    await tester.pumpAndSettle();
    expect(
      snackBarText(
        const DefaultCalendarKitLocalizations().entryWriteRefusedMessage,
      ),
      findsOneWidget,
    );
    expect(snackBarDurations(tester), durationsOf(formSurface));
  });

  testWidgets("WK11 a workspace given another controller shows it and "
      "leaves the first: the first's settings build nothing and its create "
      "asks nothing; a settings sheet opened for the first sets neither "
      "controller after the swap; and one left open over a removed "
      "workspace and a disposed controller throws nothing", (tester) async {
    final lima = tz.getLocation("America/Lima");
    final firstStore = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(firstStore.dispose);
    final secondStore = storeOf(<CalendarEntry<String>>[
      note("b", "Plan", thursdayAt(11), thursdayAt(12)),
    ]);
    addTearDown(secondStore.dispose);
    final first = controllerOf(firstStore);
    final second = controllerOf(
      secondStore,
      settings: workspaceSettings.copyWith(slotMinutes: 60),
    );
    first.zones.add(lima);

    await pumpWorkspace(tester, first);
    await pumpWorkspace(tester, second);
    final built = calendarOf(tester);
    expect(built.store, same(secondStore));
    expect(built.controller, same(second.calendar));
    expect(built.slotMinutes, 60);

    first.settings = first.settings.copyWith(snapMinutes: 5);
    await tester.pumpAndSettle();
    expect(identical(calendarOf(tester), built), isTrue);
    expect(first.createOnSelectedDay(), isNull);
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
    expect(second.createOnSelectedDay(), isNotNull);
    await tester.pumpAndSettle();
    expect(formFinder(), findsOneWidget);
    expect(openForm(tester).store, same(secondStore));
    await closeForm(tester);

    await pumpWorkspace(tester, first);
    await openSettings(tester);
    await pumpWorkspace(tester, second);
    final firstSettings = first.settings;
    final secondSettings = second.settings;
    await chooseSlotLength(tester, 60);
    expect(first.settings, firstSettings);
    expect(second.settings, secondSettings);
    await chooseZone(tester, "America/Lima");
    expect(firstStore.zone, isNull);
    expect(secondStore.zone, isNull);
    await closeRoute(tester);

    final thirdStore = storeOf(const <CalendarEntry<String>>[]);
    addTearDown(thirdStore.dispose);
    final disposed = CalendarWorkspaceController<String>(
      store: thirdStore,
      settings: workspaceSettings,
      view: CalendarViewKind.week,
      selectedDay: wednesday,
    );
    await pumpWorkspace(tester, disposed);
    await openSettings(tester);
    await pumpWorkspace(tester, disposed, shown: false);
    disposed.dispose();
    await chooseSlotLength(tester, 60);
    expect(tester.takeException(), isNull);
    expect(thirdStore.hours, workspaceSettings.hours);
    await closeRoute(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets("WK18 the calendar takes the Agenda header builder, header "
      "extent and header gap, and the layout builder, given, each null one "
      "null and the gap 0 by default", (tester) async {
    final store = storeOf(const <CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    Widget header(BuildContext context, CalendarAgendaHeaderDetails details) {
      return const SizedBox(height: 30.0);
    }

    double headerExtent(CalendarAgendaHeaderDetails details) {
      return 30.0;
    }

    Widget layout(BuildContext context, CalendarLayoutDetails details) {
      return defaultCalendarLayoutBuilder(context, details);
    }

    await pumpWorkspace(
      tester,
      controller,
      agendaHeaderBuilder: header,
      agendaHeaderExtentOf: headerExtent,
      agendaHeaderGap: 12.0,
      layoutBuilder: layout,
    );
    var view = calendarOf(tester);
    expect(view.agendaHeaderBuilder, same(header));
    expect(view.agendaHeaderExtentOf, same(headerExtent));
    expect(view.agendaHeaderGap, 12.0);
    expect(view.layoutBuilder, same(layout));

    await pumpWorkspace(tester, controller);
    view = calendarOf(tester);
    expect(view.agendaHeaderBuilder, isNull);
    expect(view.agendaHeaderExtentOf, isNull);
    expect(view.agendaHeaderGap, 0.0);
    expect(view.layoutBuilder, isNull);
  });

  testWidgets("WK12 the calendar takes the controller's store and "
      "calendar, is editable, and takes the builders, card extent, kind "
      "names, clock, today and bottom room given, each null one "
      "null", (tester) async {
    final store = storeOf(const <CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    await pumpWorkspace(
      tester,
      controller,
      loadingBuilder: loadingOf,
      failureBuilder: failureOf,
      entryKindOf: noteKindOf,
      today: thursday,
      bottomPadding: 72.0,
    );
    var view = calendarOf(tester);
    expect(view.store, same(store));
    expect(view.controller, same(controller.calendar));
    expect(view.editable, isTrue);
    expect(view.blockBuilder, noteBuilders.block);
    expect(view.chipBuilder, noteBuilders.chip);
    expect(view.cardBuilder, noteBuilders.card);
    expect(view.cardExtentOf, noteBuilders.cardExtent);
    expect(view.loadingBuilder, same(loadingOf));
    expect(view.failureBuilder, same(failureOf));
    expect(view.entryKindOf, same(noteKindOf));
    expect(view.clock, same(workspaceClock));
    expect(view.today, thursday);
    expect(view.bottomPadding, 72.0);

    await pumpWorkspace(tester, controller, builders: false, clock: null);
    view = calendarOf(tester);
    expect(view.blockBuilder, isNull);
    expect(view.chipBuilder, isNull);
    expect(view.cardBuilder, isNull);
    expect(view.cardExtentOf, isNull);
    expect(view.loadingBuilder, isNull);
    expect(view.failureBuilder, isNull);
    expect(view.entryKindOf, isNull);
    expect(view.clock, isNull);
    expect(view.today, isNull);
    expect(view.bottomPadding, 0.0);
  });

  testWidgets("WK13 a card's failed delete and the edit form's say why "
      "alike, in the kit's words or the delegate's, under a form theme "
      "apart from the kit theme; and a failed move while the form's "
      "message shows replaces it", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    final store = ThrowingStore(
      () {
        return const TestStoreException();
      },
      entries: <CalendarEntry<String>>[
        note("a", "Review", thursdayAt(9), thursdayAt(10)),
      ],
    );
    addTearDown(store.dispose);
    final controller = controllerOf(store, view: CalendarViewKind.agenda);

    Future<void> deleteFromForm() async {
      await tester.tap(cardMenuOf("a"));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate((widget) {
            return widget is PopupMenuItem;
          }),
          matching: find.text("Edit"),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(formButton("Delete"));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton("Delete"));
      await tester.pumpAndSettle();
    }

    for (final kept in <bool>[false, true]) {
      final text = kept ? "Kept." : strings.entryWriteRefusedMessage;
      await pumpWorkspace(
        tester,
        controller,
        kitTheme: motionKitTheme,
        formTheme: formKitTheme,
        delegate: kept
            ? NoteDelegate(
                deleteFailure: (error) {
                  return "Kept.";
                },
              )
            : const NoteDelegate(),
      );
      await deleteFromCard(tester, "a");
      await tester.tap(dialogButton("Delete"));
      await tester.pumpAndSettle();
      expect(snackBarText(text), findsOneWidget, reason: "kept: $kept");
      await removeSnackBar(tester);
      await deleteFromForm();
      expect(snackBarText(text), findsOneWidget, reason: "kept: $kept");
      await removeSnackBar(tester);
    }

    controller.calendar.view = CalendarViewKind.week;
    await pumpWorkspace(
      tester,
      controller,
      kitTheme: motionKitTheme,
      formTheme: formKitTheme,
      delegate: NoteDelegate(
        moveFailure: (error) {
          return "Moved back.";
        },
        deleteFailure: (error) {
          return "Kept.";
        },
      ),
    );
    await tester.tap(blockOf("a"));
    await tester.pumpAndSettle();
    await tester.tap(formButton("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton("Delete"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(snackBarText("Kept."), findsOneWidget);
    await moveBlockDown(tester, blockOf("a"));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(snackBarText("Moved back."), findsOneWidget);
  });

  testWidgets("WK14 a create where draftKindsOf gives kinds for its range "
      "opens the sheet on a picker of them, whose pick opens the form on a "
      "draft of the picked kind's payload and colour; where it gives none, "
      "the form opens at once on the app's draft", (tester) async {
    const kindColor = Color(0xFF7A3E9D);
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    final asked = <CalendarCreateRange>[];
    var kinds = const <CalendarEntryKind<String>>[
      CalendarEntryKind<String>(
        label: "Visit",
        payload: "Lobby",
        color: kindColor,
      ),
      CalendarEntryKind<String>(
        label: "Call",
        payload: "Phone",
        color: draftColor,
      ),
    ];
    await pumpWorkspace(
      tester,
      controller,
      kindsOf: (range) {
        asked.add(range);
        return kinds;
      },
    );
    controller.createOnSelectedDay();
    await tester.pumpAndSettle();
    expect(find.byKey(formKindPickerKey), findsOneWidget);
    expect(formFinder(), findsNothing);
    expect(asked, hasLength(1));
    await tester.tap(find.byKey(formKindKey(0)));
    await tester.pumpAndSettle();
    final draft = openForm(tester).entry;
    expect(draft.payload, "Lobby");
    expect(draft.color, kindColor);
    expect(draft.start, asked.single.start);
    expect(draft.end, asked.single.end);
    await tester.tap(formButton("Back"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Cancel"));
    await tester.pumpAndSettle();

    kinds = const <CalendarEntryKind<String>>[];
    controller.createOnSelectedDay();
    await tester.pumpAndSettle();
    expect(asked, hasLength(2));
    expect(find.byKey(formKindPickerKey), findsNothing);
    expect(openForm(tester).entry.payload, "Draft");
    expect(openForm(tester).entry.color, draftColor);
  });

  testWidgets("WK15 a workspace given onEntryTap reports each tap on an "
      "entry to it and opens no form, and one that offers no overlap "
      "section opens a settings sheet without it", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    final taps = <CalendarEntryTapDetails<String>>[];
    await pumpWorkspace(
      tester,
      controller,
      onEntryTap: taps.add,
      settingsOffersOverlapSection: false,
    );
    await tester.tap(blockOf("a"));
    await tester.pumpAndSettle();
    expect(taps, hasLength(1));
    expect(taps.single.entry.id, "a");
    expect(find.byType(CalendarEntryForm<String>), findsNothing);

    await openSettings(tester);
    expect(find.byType(CalendarSettingsSheet), findsOneWidget);
    expect(find.byType(CalendarSettingsHoursSection), findsOneWidget);
    expect(find.byType(CalendarSettingsOverlapSection), findsNothing);
  });

  testWidgets("WK16 a workspace that creates all-day on a day hands the "
      "calendar dayCreatesAllDay, and createOnSelectedDay opens the create "
      "form on an all-day draft over the selected day", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      note("a", "Review", thursdayAt(9), thursdayAt(10)),
    ]);
    addTearDown(store.dispose);
    final controller = controllerOf(store, selectedDay: thursday);
    await pumpWorkspace(tester, controller);
    expect(calendarOf(tester).dayCreatesAllDay, isFalse);
    await pumpWorkspace(tester, controller, dayCreatesAllDay: true);
    expect(calendarOf(tester).dayCreatesAllDay, isTrue);

    controller.createOnSelectedDay();
    await tester.pumpAndSettle();
    final draft = openForm(tester).entry;
    expect(draft.isAllDay, isTrue);
    expect(draft.start, thursday);
    expect(draft.end, DateTime(2026, 4, 24));
  });

  testWidgets("WK17 a create the calendar reports refused says the message "
      "of the first problem the rules answered, as the entry form words "
      "it, past a refused overlap, which its notice states, and with none "
      "that no new item can start on the day", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    await pumpWorkspace(tester, controller);
    final refused = tester
        .widget<CalendarView<String>>(find.byType(CalendarView<String>))
        .onCreateRefused!;
    final thursday = DateTime(2026, 4, 23);
    refused(
      CalendarCreateRefusal(
        day: thursday,
        range: CalendarCreateRange(
          start: DateTime(2026, 4, 23, 10),
          end: DateTime(2026, 4, 23, 11),
        ),
        problems: const <CalendarScheduleProblem>[
          CalendarScheduleRefused(),
          CalendarScheduleClosed(atEnd: false),
        ],
      ),
    );
    await tester.pump();
    final message = CalendarEntryForm.scheduleProblemMessage(
      const CalendarScheduleRefused(),
    );
    // Setup sanity: the two messages differ.
    expect(message, isNot(strings.createRefusedMessage));
    expect(snackBarText(message), findsOneWidget);
    expect(formFinder(), findsNothing);

    // The kit hides the message shown before it shows the next.
    refused(CalendarCreateRefusal(day: thursday));
    await tester.pumpAndSettle();
    expect(snackBarText(strings.createRefusedMessage), findsOneWidget);

    final other = CalendarEntry<String>(
      id: "other",
      start: DateTime(2026, 4, 23, 9),
      end: DateTime(2026, 4, 23, 12),
      title: "Other",
      color: const Color(0xFF336699),
      payload: "other",
    );
    refused(
      CalendarCreateRefusal(
        day: thursday,
        range: CalendarCreateRange(
          start: DateTime(2026, 4, 23, 10),
          end: DateTime(2026, 4, 23, 11),
        ),
        problems: <CalendarScheduleProblem>[
          CalendarScheduleOverlapRefused(other),
          CalendarScheduleUnreadDays(thursday, thursday),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(snackBarText(strings.scheduleUnreadDaysMessage), findsOneWidget);
  });
}
