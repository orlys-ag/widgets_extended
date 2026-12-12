/// The entry form over a store holding a series: a refused series write's
/// words, and the form opened on an occurrence, which shows its series'
/// summary, asks which occurrences a Save or a Delete reaches and writes
/// that scope through the store's series writes.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show calendarKitRefusalOf;
import 'package:widgets_extended/widgets_extended.dart';

import 'series_harness.dart';
import 'workspace_harness.dart';

void main() {
  /// "Cut", on [stylistA] at 09:00 to 10:00 on 2026-12-21.
  final cut = CalendarEntry<String>(
    id: "cut",
    start: DateTime(2026, 12, 21, 9),
    end: DateTime(2026, 12, 21, 10),
    title: "Cut",
    color: standupColor,
    payload: "Cut",
    resources: <CalendarResource>{stylistA},
  );

  /// The check of `standup`'s occurrence of [date], 09:00 to 10:00,
  /// refused for overlapping [cut].
  CalendarOccurrenceCheck refusedOn(DateTime date) {
    return CalendarOccurrenceCheck(
      key: CalendarOccurrenceKey(seriesId: "standup", date: date),
      start: DateTime(date.year, date.month, date.day, 9),
      end: DateTime(date.year, date.month, date.day, 10),
      problems: <CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(cut),
      ],
    );
  }

  test("XR1 a refused series write is worded by its first refused "
      "occurrence's date with its year and its first problem, and the "
      "count of the others", () {
    const strings = DefaultCalendarKitLocalizations();
    String? messageOf(List<CalendarOccurrenceCheck> refused) {
      return calendarKitRefusalOf(
        CalendarSeriesRefusedException(refused),
        strings,
      )!.message;
    }

    expect(
      messageOf(<CalendarOccurrenceCheck>[refusedOn(DateTime(2026, 12, 21))]),
      "On Monday, December 21, 2026: Overlaps Cut.",
    );
    expect(
      messageOf(<CalendarOccurrenceCheck>[
        refusedOn(DateTime(2026, 12, 21)),
        refusedOn(DateTime(2026, 12, 28)),
        refusedOn(DateTime(2027, 1, 4)),
      ]),
      "On Monday, December 21, 2026: Overlaps Cut. 2 other dates are "
      "refused too.",
    );
    expect(
      messageOf(<CalendarOccurrenceCheck>[
        refusedOn(DateTime(2026, 12, 21)),
        refusedOn(DateTime(2026, 12, 28)),
      ]),
      "On Monday, December 21, 2026: Overlaps Cut. 1 other date is refused "
      "too.",
    );
    expect(
      messageOf(const <CalendarOccurrenceCheck>[]),
      strings.entryWriteRefusedMessage,
    );
  });

  testWidgets("OF4 the form on an occurrence shows its series' summary, "
      "read-only and editable, in the host's words, and counts the dates "
      "left from the occurrence on", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, (context) {
      return showCalendarEntryDetails<String>(
        context,
        store: store,
        id: "standup@2026-12-14",
        delegate: const NoteDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        now: wednesdayNoon,
      );
    });
    expect(find.text("Weekly on Monday"), findsOneWidget);
    await tapAndSettle(tester, formButton("Close"));

    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    await tapAndSettle(tester, formButton("Cancel"));

    await pumpFormOpener(
      tester,
      editFormOf(store, "standup@2026-12-14"),
      delegates: const <LocalizationsDelegate<Object?>>[
        _WeeklyWordsDelegate(),
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
    );
    expect(find.text("Mondays, every 1 week"), findsOneWidget);
    expect(find.text("Weekly on Monday"), findsNothing);
    await tapAndSettle(tester, formButton("Cancel"));

    final counted = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[
        standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(10)),
      ],
    );
    addTearDown(counted.dispose);
    await pumpFormOpener(tester, editFormOf(counted, "standup@2026-12-21"));
    expect(find.text("Weekly on Monday, 8 times"), findsOneWidget);
  });

  testWidgets("OF5 a Save of an occurrence asks which occurrences it "
      "reaches: This item changes it alone, All items every other but one "
      "changed on its own, and Cancel sends nothing", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    await enterTitle(tester, "Retro");
    await tapAndSettle(tester, saveButton());
    expect(dialogButton("This item"), findsOneWidget);
    expect(dialogButton("This and following items"), findsOneWidget);
    expect(dialogButton("All items"), findsOneWidget);
    await tapAndSettle(tester, dialogButton("This item"));
    expect(formFinder(), findsNothing);
    expect(store.storedEntry("standup@2026-12-14")!.title, "Retro");
    expect(store.storedEntry("standup@2026-12-21")!.title, "Standup");
    expect(store.storedEntry("standup@2026-12-07")!.title, "Standup");

    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-21"));
    await enterTitle(tester, "Sync");
    await tapAndSettle(tester, saveButton());
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.storedEntry("standup@2026-12-07")!.title, "Sync");
    expect(store.storedEntry("standup@2026-12-14")!.title, "Retro");
    expect(store.storedEntry("standup@2026-12-21")!.title, "Sync");
    expect(store.storedEntry("standup@2026-12-28")!.title, "Sync");

    final calls = store.calls.length;
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-28"));
    await enterTitle(tester, "Other");
    await tapAndSettle(tester, saveButton());
    await tapAndSettle(tester, dialogButton("Cancel"));
    expect(store.calls, hasLength(calls));
    expect(formFinder(), findsOneWidget);
    expect(store.storedEntry("standup@2026-12-28")!.title, "Sync");
  });

  testWidgets("OF7 an occurrence's Delete asks which occurrences it "
      "reaches in place of the confirmation, deletes those, and deletes "
      "nothing where the series is gone once one is picked", (tester) async {
    Future<RecordingSeriesStore> deleteWith(String label) async {
      final store = suchAStore();
      addTearDown(store.dispose);
      await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
      await tapAndSettle(tester, formButton("Delete"));
      expect(find.text("Delete repeating item"), findsOneWidget);
      expect(find.text("Delete item?"), findsNothing);
      await tapAndSettle(tester, dialogButton(label));
      return store;
    }

    var store = await deleteWith("This item");
    expect(
      store.storedSeries("standup")!.cancelled,
      contains(DateTime(2026, 12, 14)),
    );
    expect(store.storedEntry("standup@2026-12-21"), isNotNull);

    store = await deleteWith("This and following items");
    expect(store.storedEntry("standup@2026-12-07"), isNotNull);
    expect(store.storedEntry("standup@2026-12-14"), isNull);
    expect(store.storedEntry("standup@2026-12-21"), isNull);

    store = await deleteWith("All items");
    expect(store.storedSeries("standup"), isNull);

    store = await deleteWith("Cancel");
    expect(store.calls, isEmpty);
    expect(formFinder(), findsOneWidget);

    store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    await tapAndSettle(tester, formButton("Delete"));
    store.series = const <CalendarSeries<String>>[];
    await tester.pumpAndSettle();
    await tapAndSettle(tester, dialogButton("This item"));
    expect(store.calls, isNot(contains("deleteOccurrences")));
    expect(formFinder(), findsOneWidget);
    expect(find.text("The item couldn't be deleted."), findsOneWidget);

    final plain = suchAStore(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 15, 9),
          end: DateTime(2026, 12, 15, 10),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
        ),
      ],
    );
    addTearDown(plain.dispose);
    await pumpFormOpener(tester, editFormOf(plain, "cut"));
    await tapAndSettle(tester, formButton("Delete"));
    expect(find.text("Delete item?"), findsOneWidget);
    expect(find.text("Delete repeating item"), findsNothing);
  });

  testWidgets("OF10 a form taken out of the tree while its choice is open "
      "writes nothing when a scope is then tapped", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    await enterTitle(tester, "Retro");
    await tapAndSettle(tester, saveButton());
    final sheet = ModalRoute.of(tester.element(formFinder()))!;
    final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
    navigator.removeRoute(sheet);
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.calls, isEmpty);
    expect(store.storedEntry("standup@2026-12-14")!.title, "Standup");
  });

  testWidgets("OF16 a scope the store no longer writes as asked once it is "
      "picked sends nothing and says the item was not saved", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    await moveStartDay(tester, DateTime(2026, 12, 15));
    await tapAndSettle(tester, saveButton());
    expect(dialogButton("This item"), findsOneWidget);
    expect(dialogButton("This and following items"), findsOneWidget);
    expect(dialogButton("All items"), findsOneWidget);
    final monthly = CalendarSeries<String>(
      id: "standup",
      start: DateTime(2026, 12, 14, 9),
      end: DateTime(2026, 12, 14, 10),
      rule: CalendarMonthlyWeekdayRecurrence(weekday: 0, ordinal: 2),
      title: "Standup",
      color: standupColor,
      payload: "Note",
      resources: <CalendarResource>{stylistA},
    );
    store.series = <CalendarSeries<String>>[monthly];
    await tester.pump();
    await tapAndSettle(tester, dialogButton("All items"));
    expect(store.calls, isNot(contains("updateOccurrences")));
    expect(formFinder(), findsOneWidget);
    expect(find.text("The item couldn't be saved."), findsOneWidget);
    expect(store.storedSeries("standup"), monthly);
  });

  testWidgets("OF20 an occurrence's Save keeps what the store took of the "
      "fields the form left as they were while its choice was open: the "
      "resources, the colour, the title and the payload", (tester) async {
    const teal = Color(0xFF00897B);
    for (final (taken, title) in <(CalendarSeries<String>, String?)>[
      (standup.copyWith(resources: <CalendarResource>{stylistB}), "Retro"),
      (standup.copyWith(color: teal), "Retro"),
      (standup.copyWith(title: "Daily standup"), null),
      (standup.copyWith(payload: "Agenda"), null),
    ]) {
      final store = suchAStore();
      addTearDown(store.dispose);
      await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
      if (title != null) {
        await enterTitle(tester, title);
      }
      await tapAndSettle(tester, saveButton());
      store.series = <CalendarSeries<String>>[taken];
      await tester.pump();
      await tapAndSettle(tester, dialogButton("All items"));
      expect(formFinder(), findsNothing);
      for (final date in <String>["2026-12-07", "2026-12-14", "2026-12-21"]) {
        final entry = store.storedEntry("standup@$date")!;
        final reason = "$date ${taken.title} ${taken.payload}";
        expect(entry.title, title ?? taken.title, reason: reason);
        expect(entry.resources, taken.resources, reason: reason);
        expect(entry.color, taken.color, reason: reason);
        expect(entry.payload, taken.payload, reason: reason);
      }
    }
  });

  testWidgets("an occurrence's form follows its series as the store "
      "changes it and as the form is given another store, and its check "
      "books the resources the store shows", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    store.series = <CalendarSeries<String>>[
      standup.copyWith(
        rule: CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
        ),
      ),
    ];
    await tester.pumpAndSettle();
    expect(find.text("Weekly on Monday and Wednesday"), findsOneWidget);

    final other = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[
        standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(5)),
      ],
    );
    addTearDown(other.dispose);
    Widget formOver(CalendarStore<String> store) {
      return MaterialApp(
        key: const ValueKey<String>("swap"),
        home: Scaffold(
          body: CalendarEntryForm<String>(
            store: store,
            entry: store.storedEntry("standup@2026-12-14")!,
            delegate: const NoteDelegate(),
            hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
            now: wednesdayNoon,
          ),
        ),
      );
    }

    await tester.pumpWidget(formOver(store));
    expect(find.text("Weekly on Monday and Wednesday"), findsOneWidget);
    await tester.pumpWidget(formOver(other));
    expect(find.text("Weekly on Monday, 4 times"), findsOneWidget);

    final booked = suchAStore(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 14, 9),
          end: DateTime(2026, 12, 14, 10),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
          resources: <CalendarResource>{stylistA},
        ),
      ],
    );
    addTearDown(booked.dispose);
    await pumpFormOpener(
      tester,
      editFormOf(
        booked,
        "standup@2026-12-14",
        policy: const NoResourceOverlapsPolicy<String, Stylist>(),
      ),
    );
    await tapAndSettle(tester, saveButton());
    expect(find.byType(AlertDialog), findsNothing);
    booked.series = <CalendarSeries<String>>[
      standup.copyWith(resources: <CalendarResource>{stylistB}),
    ];
    await tester.pumpAndSettle();
    await tapAndSettle(tester, saveButton());
    expect(dialogButton("This item"), findsOneWidget);
  });

  testWidgets("a send that fails takes the series the store took while it "
      "was in flight", (tester) async {
    final renamed = standup.copyWith(
      ending: CalendarRecurrenceEnd.afterCount(20),
    );
    for (final error in <Object>[TestStoreException(), StateError("lost")]) {
      final store = _FailingSeriesStore(error, renamed);
      addTearDown(store.dispose);
      await pumpFormOpener(tester, editFormOf(store, "standup@2026-12-14"));
      await enterTitle(tester, "Retro");
      // The send continues in the zone Save was tapped in.
      final uncaught = await tapCollecting(tester, saveButton());
      await tapAndSettle(tester, dialogButton("All items"));
      expect(uncaught, <Object>[if (error is StateError) error]);
      expect(tester.takeException(), isNull);
      expect(formFinder(), findsOneWidget, reason: "$error");
      expect(
        find.text("Weekly on Monday, 19 times"),
        findsOneWidget,
        reason: "$error",
      );
    }
  });

  testWidgets("the form's scope choices run the kit theme's dialog motion, "
      "at once where the platform asks for no animations", (tester) async {
    const dialog = AnimationStyle(
      duration: Duration(milliseconds: 900),
      curve: Curves.linear,
    );
    final theme = CalendarKitThemeData.builtIn.copyWith(dialogMotion: dialog);
    for (final still in <bool>[false, true]) {
      if (still) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      for (final deletes in <bool>[false, true]) {
        final store = suchAStore();
        addTearDown(store.dispose);
        await pumpFormOpener(
          tester,
          editFormOf(store, "standup@2026-12-14", theme: theme),
        );
        if (deletes) {
          await tester.tap(formButton("Delete"));
        } else {
          await enterTitle(tester, "Retro");
          await tester.tap(saveButton());
        }
        await tester.pump();
        final route = ModalRoute.of(tester.element(find.byType(AlertDialog)))!;
        expect(
          route.transitionDuration,
          still ? Duration.zero : dialog.duration,
          reason: "$still $deletes",
        );
        await tester.pump(const Duration(milliseconds: 450));
        if (still) {
          expect(route.animation!.value, 1.0);
        } else {
          expect(route.animation!.value, greaterThan(0.0));
          expect(route.animation!.value, lessThan(1.0));
        }
        await tester.pumpAndSettle();
        await tapAndSettle(tester, dialogButton("Cancel"));
      }
    }
  });

  testWidgets("a Save of an occurrence whose fields throw once its scope is "
      "picked says the entry was not saved, the form taking input again and "
      "that error going on", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    final delegate = _BreakingDelegate();
    await pumpFormOpener(
      tester,
      editFormOf(store, "standup@2026-12-14", delegate: delegate),
    );
    await enterTitle(tester, "Retro");
    // The send continues in the zone Save was tapped in.
    final uncaught = await tapCollecting(tester, saveButton());
    // Setup sanity: the scope choice opened, so the fields made the entry
    // Save offers it for.
    expect(dialogButton("This item"), findsOneWidget);
    delegate.broken = true;
    await tapAndSettle(tester, dialogButton("This item"));
    expect(uncaught, <Matcher>[same(_BreakingFields.broken)]);
    expect(find.text("The item couldn't be saved."), findsOneWidget);
    expect(tester.widget<FilledButton>(saveButton()).onPressed, isNotNull);
    await tapAndSettle(tester, formButton("Cancel"));
    expect(formFinder(), findsNothing);
  });
}

/// A delegate of [_BreakingFields], whose payload throws once [broken] is
/// set.
final class _BreakingDelegate extends CalendarEntryFormDelegate<String> {
  bool broken = false;

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return _BreakingFields(session, this);
  }
}

/// No fields, whose payload is the entry's until their delegate is broken,
/// and then throws [broken].
final class _BreakingFields extends CalendarEntryFormFields<String> {
  _BreakingFields(super.session, this.delegate);

  static final StateError broken = StateError("the payload broke");

  final _BreakingDelegate delegate;

  @override
  String get payload {
    if (delegate.broken) {
      throw broken;
    }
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

/// The English kit strings with a weekly summary of their own.
final class _WeeklyWords extends DefaultCalendarKitLocalizations {
  const _WeeklyWords();

  @override
  String weeklyRecurrenceSummary(int interval, List<String> weekdays) {
    return "${weekdays.join(", ")}s, every $interval week";
  }
}

class _WeeklyWordsDelegate
    extends LocalizationsDelegate<CalendarKitLocalizations> {
  const _WeeklyWordsDelegate();

  @override
  bool isSupported(Locale locale) {
    return true;
  }

  @override
  Future<CalendarKitLocalizations> load(Locale locale) {
    return SynchronousFuture<CalendarKitLocalizations>(const _WeeklyWords());
  }

  @override
  bool shouldReload(_WeeklyWordsDelegate old) {
    return false;
  }
}

/// A store whose `updateOccurrences` puts [taken] in place of its series
/// while the write is in flight, then fails with [error].
final class _FailingSeriesStore extends RecordingSeriesStore {
  _FailingSeriesStore(this.error, this.taken)
    : super(series: <CalendarSeries<String>>[standup]);

  final Object error;

  final CalendarSeries<String> taken;

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) async {
    calls.add("updateOccurrences");
    series = <CalendarSeries<String>>[taken];
    await Future<void>.delayed(Duration.zero);
    throw error;
  }
}
