/// The entry form's repeat field: where it shows, the series a draft's
/// Save creates and what its opener completes with, a repeat changed from
/// an occurrence and written for the following ones, where an occurrence's
/// field takes no input, and the field held in place while a write is in
/// flight.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/foundation/calendar_kit_series_writes.dart'
    show calendarKitSeriesRulesOf;
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show formRepeatKey;
import 'package:widgets_extended/calendar_kit/material/calendar_repeat_field.dart'
    show repeatMenuKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/store/series_source_doubles.dart' as doubles;
import '../../scheduling/zones.dart';
import 'series_harness.dart';
import 'workspace_harness.dart';

/// An opener of the create form over [store] on [start] to [end], booked
/// on [resources], with [offersRepeat].
Future<CalendarEntry<String>?> Function(BuildContext context) createFormOf(
  CalendarStore<String> store,
  DateTime start,
  DateTime end, {
  bool offersRepeat = true,
  int seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  CalendarEditPolicy<String>? policy,
  Set<CalendarResource> resources = const <CalendarResource>{},
  ValueGetter<CalendarNow> now = wednesdayNoon,
}) {
  return (context) {
    return showCalendarEntryCreateForm<String>(
      context,
      store: store,
      range: CalendarCreateRange(start: start, end: end),
      payload: "Note",
      color: standupColor,
      delegate: const NoteDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      offersRepeat: offersRepeat,
      seriesHorizonDays: seriesHorizonDays,
      policy: policy,
      resources: resources,
      now: now,
    );
  };
}

/// An opener of the edit form of [id] over [store], with [offersRepeat].
Future<CalendarEntry<String>?> Function(BuildContext context) repeatEditOf(
  CalendarStore<String> store,
  String id, {
  bool offersRepeat = true,
  CalendarEditPolicy<String>? policy,
  ValueGetter<CalendarNow> now = wednesdayNoon,
}) {
  return (context) {
    return showCalendarEntryEditForm<String>(
      context,
      store: store,
      id: id,
      delegate: const NoteDelegate(),
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      offersRepeat: offersRepeat,
      policy: policy,
      now: now,
    );
  };
}

/// The repeat field's menu item worded [label].
Finder menuItem(String label) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is PopupMenuItem;
    }),
    matching: find.text(label),
  );
}

/// Opens the repeat field's menu and picks the item worded [label].
Future<void> pickRepeat(WidgetTester tester, String label) async {
  await tapAndSettle(tester, find.byKey(repeatMenuKey));
  await tapAndSettle(tester, menuItem(label));
}

/// The repeat field's weekday segment worded [abbreviation].
Finder weekdaySegment(String abbreviation) {
  return find.descendant(
    of: find.byWidgetPredicate((widget) {
      return widget is SegmentedButton<int>;
    }),
    matching: find.text(abbreviation),
  );
}

CalendarWeeklyRecurrence weeklyOn(List<int> columns, {int interval = 1}) {
  return CalendarWeeklyRecurrence(
    weekdays: CalendarWeekdaySet.of(columns),
    interval: interval,
  );
}

/// Expects [rule] weekly on the weekday [columns] every [interval] weeks,
/// whichever weekday its week starts on.
void expectWeekly(
  CalendarRecurrenceRule rule,
  List<int> columns, {
  int interval = 1,
}) {
  expect(rule, isA<CalendarWeeklyRecurrence>());
  final weekly = rule as CalendarWeeklyRecurrence;
  expect(weekly.weekdays.columns.toSet(), columns.toSet());
  expect(weekly.interval, interval);
}

/// The series [store] holds other than `standup`.
CalendarSeries<String> newSeriesIn(MemoryCalendarStore<String> store) {
  return store.series.singleWhere((series) {
    return series.id != "standup";
  });
}

/// A store whose `createSeries` waits on [held] before it writes.
final class _HeldSeriesStore extends MemoryCalendarStore<String> {
  final Completer<void> held = Completer<void>();

  @override
  Future<CalendarSeriesWrite<String>> createSeries(
    CalendarSeries<String> series,
    CalendarSeriesRules<String> rules,
  ) async {
    await held.future;
    return super.createSeries(series, rules);
  }
}

/// A store holding `standup` whose `updateOccurrences` writes through the
/// store, which notifies within the call, and then waits on [held].
final class _HeldUpdateStore extends RecordingSeriesStore {
  _HeldUpdateStore() : super(series: <CalendarSeries<String>>[standup]);

  final Completer<void> held = Completer<void>();

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) async {
    final write = await super.updateOccurrences(edit, rules);
    await held.future;
    return write;
  }
}

void main() {
  setUpAll(ensureZones);

  testWidgets("OF1 the create form shows the repeat field only where it "
      "offers one over a store that allows series, and a plain entry's "
      "form shows none", (tester) async {
    final store = suchAStore(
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
    addTearDown(store.dispose);
    final start = DateTime(2026, 12, 7, 9);
    final end = DateTime(2026, 12, 7, 10);
    await pumpFormOpener(
      tester,
      createFormOf(store, start, end, offersRepeat: false),
    );
    expect(formFinder(), findsOneWidget);
    expect(find.byKey(formRepeatKey), findsNothing);

    final caching = CachingCalendarStore<String>(dataSource: NoteSource());
    addTearDown(caching.dispose);
    expect(caching.allowsSeries, isFalse);
    await pumpFormOpener(tester, createFormOf(caching, start, end));
    expect(formFinder(), findsOneWidget);
    expect(find.byKey(formRepeatKey), findsNothing);

    await pumpFormOpener(tester, createFormOf(store, start, end));
    expect(find.byKey(formRepeatKey), findsOneWidget);
    expect(find.text("Does not repeat"), findsOneWidget);

    await pumpFormOpener(tester, repeatEditOf(store, "cut"));
    expect(formFinder(), findsOneWidget);
    expect(find.byKey(formRepeatKey), findsNothing);
  });

  testWidgets("OF2 a draft given a repeat creates the series, and its opener "
      "completes with the first occurrence as the store holds it", (
    tester,
  ) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpFormOpener(
      tester,
      createFormOf(store, DateTime(2026, 12, 7, 9), DateTime(2026, 12, 7, 10)),
    );
    await pickRepeat(tester, "Weekly on Monday");
    await enterTitle(tester, "Standup");
    await tapAndSettle(tester, saveButton());
    expect(formFinder(), findsNothing);
    final opened = (await formOpened)!;
    final key = opened.occurrenceKey!;
    expect(key.date, DateTime(2026, 12, 7));
    expect(opened.start, DateTime(2026, 12, 7, 9));
    expect(store.storedSeries(key.seriesId)!.rule, weeklyOn(<int>[0]));
    expect(opened, store.storedEntry(opened.id!));

    final london = tz.getLocation("Europe/London");
    final source = doubles.HeldZonedSeriesSource()..answersNow = true;
    CalendarSeries<String>? written;
    source
      ..seriesOf = (read) {
        return <CalendarSeries<String>>[?written];
      }
      ..answerOf = (write) {
        written = doubles.weekly(id: "s1");
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[written!],
          removed: write.removed,
          detached: write.detached,
        );
      };
    final caching = doubles.seriesStoreOf(source, zone: london);
    caching.show(DateTime(2026, 12, 7), DateTime(2026, 12, 13));
    await tester.pump();
    await pumpFormOpener(
      tester,
      createFormOf(
        caching,
        tz.TZDateTime(london, 2026, 12, 7, 14),
        tz.TZDateTime(london, 2026, 12, 7, 15),
        seriesHorizonDays: 1,
      ),
    );
    await pickRepeat(tester, "Weekly on Monday");
    await enterTitle(tester, "Standup");
    await tapAndSettle(tester, saveButton());
    expect(formFinder(), findsNothing);
    final answer = (await formOpened)!;
    expect(answer.id, "s1@2026-12-07");
    expect(answer.start, isA<tz.TZDateTime>());
    expect((answer.start as tz.TZDateTime).location, london);
    expect(answer.start.hour, 14);
    expect(answer, caching.storedEntry("s1@2026-12-07"));
    expect(answer.title, "s1");
  });

  testWidgets("OF3 a draft's repeat follows its start day, and Save stores "
      "the moved rule", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    await pumpFormOpener(
      tester,
      createFormOf(store, DateTime(2026, 12, 8, 9), DateTime(2026, 12, 8, 10)),
    );
    await pickRepeat(tester, "Weekly on Tuesday");
    await moveStartDay(tester, DateTime(2026, 12, 9));
    expect(find.text("Weekly on Wednesday"), findsOneWidget);
    await enterTitle(tester, "Review");
    await tapAndSettle(tester, saveButton());
    final opened = (await formOpened)!;
    expectWeekly(
      store.storedSeries(opened.occurrenceKey!.seriesId)!.rule,
      <int>[2],
    );
    expect(opened.occurrenceKey!.date, DateTime(2026, 12, 9));
  });

  testWidgets("OF6 a weekday added from an occurrence offers This and "
      "following items and All items, and the first ends the series and "
      "starts a new one on the new days", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
    await tapAndSettle(tester, weekdaySegment("Wed"));
    await tapAndSettle(tester, saveButton());
    expect(dialogButton("This and following items"), findsOneWidget);
    expect(dialogButton("This item"), findsNothing);
    expect(dialogButton("All items"), findsOneWidget);
    await tapAndSettle(tester, dialogButton("This and following items"));
    expect(
      store.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
    );
    final next = newSeriesIn(store);
    expect(next.firstDate, DateTime(2026, 12, 14));
    expect(next.rule, weeklyOn(<int>[0, 2]));
  });

  /// Saves a weekly draft on [stylistA] at 09:00 to 10:00 on Monday
  /// 2026-12-07, checked over [horizon] days under
  /// `NoResourceOverlapsPolicy`, over a store holding "Cut" on [stylistA]
  /// at the same hours on 2026-12-21; answers the store.
  Future<MemoryCalendarStore<String>> saveWeeklyBesideCut(
    WidgetTester tester,
    int horizon,
  ) async {
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "cut",
          start: DateTime(2026, 12, 21, 9),
          end: DateTime(2026, 12, 21, 10),
          title: "Cut",
          color: standupColor,
          payload: "Cut",
          resources: <CalendarResource>{stylistA},
        ),
      ],
    );
    addTearDown(store.dispose);
    await pumpFormOpener(
      tester,
      createFormOf(
        store,
        DateTime(2026, 12, 7, 9),
        DateTime(2026, 12, 7, 10),
        policy: const NoResourceOverlapsPolicy<String, CalendarResource>(),
        resources: <CalendarResource>{stylistA},
        seriesHorizonDays: horizon,
      ),
    );
    await pickRepeat(tester, "Weekly on Monday");
    await enterTitle(tester, "Standup");
    await tapAndSettle(tester, saveButton());
    return store;
  }

  testWidgets("OF8 a draft's series refused at an occurrence keeps the form "
      "open with the refusal's words and stores nothing", (tester) async {
    final store = await saveWeeklyBesideCut(
      tester,
      CalendarSeriesRules.defaultHorizonDays,
    );
    expect(formFinder(), findsOneWidget);
    expect(
      find.text("On Monday, December 21, 2026: Overlaps Cut."),
      findsOneWidget,
    );
    expect(store.series, isEmpty);
  });

  testWidgets("OF9 the same series checked over seven days, which end "
      "before the refused date, is stored", (tester) async {
    final store = await saveWeeklyBesideCut(tester, 7);
    expect(formFinder(), findsNothing);
    expect(store.series, hasLength(1));
  });

  testWidgets("OF11 an occurrence's repeat follows its start day, and an "
      "interval changed there is written from it on, the opener completing "
      "with the occurrence of the new series", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    await moveStartDay(tester, DateTime(2026, 12, 15));
    expect(find.text("Weekly on Tuesday"), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip("Increase interval"));
    await tapAndSettle(tester, saveButton());
    expect(dialogButton("This and following items"), findsOneWidget);
    expect(dialogButton("This item"), findsNothing);
    expect(dialogButton("All items"), findsNothing);
    await tapAndSettle(tester, dialogButton("This and following items"));
    expect(
      store.storedSeries("standup")!.ending,
      CalendarRecurrenceEnd.onDate(DateTime(2026, 12, 13)),
    );
    final next = newSeriesIn(store);
    expect(next.firstDate, DateTime(2026, 12, 15));
    expectWeekly(next.rule, <int>[1], interval: 2);
    final opened = (await formOpened)!;
    expect(opened.occurrenceKey!.seriesId, next.id);
    expect(opened.occurrenceKey!.date, DateTime(2026, 12, 15));
    expect(opened, store.storedEntry(opened.id!));
  });

  testWidgets("OF12 and OF13 an occurrence moved on its own to another date, "
      "or of a series on another clock than the store's whose dates differ "
      "there, shows its repeat with no menu and no panel", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    final shown = store.storedEntry("standup@2026-12-14")!;
    await store.updateOccurrences(
      CalendarOccurrenceEdit<String>(
        entry: shown.copyWith(
          start: DateTime(2026, 12, 15, 9),
          end: DateTime(2026, 12, 15, 10),
        ),
        scope: CalendarEditScope.thisOccurrence,
      ),
      calendarKitSeriesRulesOf(
        store,
        editRules: CalendarEditRules<String>(
          policy: UnrestrictedEditPolicy<String>(),
          hours: store.hours,
          slotMinutes: CalendarDates.defaultSlotMinutes,
        ),
        now: wednesdayNoon(),
        horizonDays: CalendarSeriesRules.defaultHorizonDays,
      ),
    );
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    expect(find.byKey(repeatMenuKey), findsNothing);
    expect(find.byTooltip("Increase interval"), findsNothing);

    final zoned = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[standup],
      zone: tz.getLocation("Pacific/Auckland"),
    );
    addTearDown(zoned.dispose);
    zoned.zone = tz.getLocation("Europe/London");
    // Setup sanity: the series keeps Auckland's clock, on which the
    // occurrence of Monday 2026-12-14 starts on Sunday on London's.
    expect(zoned.storedSeries("standup")!.zone!.name, "Pacific/Auckland");
    expect(zoned.storedEntry("standup@2026-12-14")!.start.day, 13);
    await pumpFormOpener(tester, repeatEditOf(zoned, "standup@2026-12-14"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    expect(find.byKey(repeatMenuKey), findsNothing);
    expect(find.byTooltip("Increase interval"), findsNothing);
  });

  testWidgets("OF14 a repeat picked before the history lock's boundary "
      "passes the occurrence is not written once it has", (tester) async {
    var time = DateTime(2026, 12, 14, 8, 58);
    CalendarNow now() {
      return CalendarNow(time: time, today: DateTime(2026, 12, 14));
    }

    for (final choiceOpen in <bool>[false, true]) {
      time = DateTime(2026, 12, 14, 8, 58);
      final store = suchAStore();
      addTearDown(store.dispose);
      final before = store.storedSeries("standup");
      await pumpFormOpener(
        tester,
        repeatEditOf(
          store,
          "standup@2026-12-14",
          policy: const HistoryLockPolicy<String>(lockEarlierToday: true),
          now: now,
        ),
      );
      await tapAndSettle(tester, weekdaySegment("Wed"));
      if (choiceOpen) {
        await tapAndSettle(tester, saveButton());
        expect(dialogButton("This and following items"), findsOneWidget);
        expect(dialogButton("All items"), findsOneWidget);
      }
      time = DateTime(2026, 12, 14, 9, 1);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      if (choiceOpen) {
        await tapAndSettle(tester, dialogButton("This and following items"));
      } else {
        expect(find.byKey(repeatMenuKey), findsNothing);
        await tapAndSettle(tester, saveButton());
        expect(find.byType(AlertDialog), findsNothing);
      }
      expect(store.calls, isEmpty, reason: "$choiceOpen");
      expect(
        find.text("The repeat can no longer change from this item."),
        findsOneWidget,
        reason: "$choiceOpen",
      );
      expect(store.storedSeries("standup"), before);
      expect(find.text("Weekly on Monday"), findsOneWidget);
    }
  });

  testWidgets("OF15 while a draft's series write is in flight the field "
      "keeps its place and its panel, taking no press", (tester) async {
    final store = _HeldSeriesStore();
    addTearDown(store.dispose);
    await pumpFormOpener(
      tester,
      createFormOf(store, DateTime(2026, 12, 7, 9), DateTime(2026, 12, 7, 10)),
    );
    await pickRepeat(tester, "Weekly on Monday");
    await enterTitle(tester, "Standup");
    final field = tester.getRect(find.byKey(formRepeatKey));
    final stepper = tester.getRect(find.byTooltip("Increase interval"));
    await tester.tap(saveButton());
    await tester.pump();
    expect(tester.getRect(find.byKey(formRepeatKey)), field);
    expect(tester.getRect(find.byTooltip("Increase interval")), stepper);
    for (final tooltip in <String>["Increase interval", "Decrease interval"]) {
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip(tooltip),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
        reason: tooltip,
      );
    }
    store.held.complete();
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
  });

  testWidgets("OF17 an occurrence whose series no longer makes it reads the "
      "series' own repeat with no menu, and a Save after the series is "
      "gone sends nothing", (tester) async {
    final store = suchAStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-21"));
    expect(find.text("Weekly on Monday"), findsOneWidget);
    expect(find.byKey(repeatMenuKey), findsOneWidget);
    store.series = <CalendarSeries<String>>[
      standup.copyWith(ending: CalendarRecurrenceEnd.afterCount(2)),
    ];
    await tester.pumpAndSettle();
    expect(find.text("Weekly on Monday, 2 times"), findsOneWidget);
    expect(find.byKey(repeatMenuKey), findsNothing);
    expect(tester.takeException(), isNull);

    final dropped = suchAStore();
    addTearDown(dropped.dispose);
    await pumpFormOpener(tester, repeatEditOf(dropped, "standup@2026-12-21"));
    await tapAndSettle(tester, weekdaySegment("Wed"));
    dropped.series = const <CalendarSeries<String>>[];
    await tester.pumpAndSettle();
    await tapAndSettle(tester, saveButton());
    expect(find.byType(AlertDialog), findsNothing);
    expect(dropped.calls, isEmpty);
    expect(find.text("The item couldn't be saved."), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("OF18 while an occurrence's write is in flight its field "
      "keeps its face and its menu's place, taking no tap", (tester) async {
    final store = _HeldUpdateStore();
    addTearDown(store.dispose);
    await pumpFormOpener(tester, repeatEditOf(store, "standup@2026-12-14"));
    await enterTitle(tester, "Retro");
    final menu = tester.getRect(find.byKey(repeatMenuKey));
    await tapAndSettle(tester, saveButton());
    await tester.tap(find.text("This and following items"));
    await tester.pump();
    await tester.pump();
    expect(store.calls, contains("updateOccurrences"));
    expect(store.storedEntry("standup@2026-12-14"), isNull);
    expect(tester.getRect(find.byKey(repeatMenuKey)), menu);
    expect(find.text("Weekly on Monday"), findsOneWidget);
    await tester.tap(find.byKey(repeatMenuKey), warnIfMissed: false);
    await tester.pump();
    expect(menuItem("Daily"), findsNothing);
    store.held.complete();
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
  });

  testWidgets("OF19 an occurrence moved to a start the clock skips reads "
      "its repeat moved to that day", (tester) async {
    final havana = tz.getLocation("America/Havana");
    final saturdays = CalendarSeries<String>(
      id: "late",
      start: tz.TZDateTime(havana, 2026, 2, 28, 0, 30),
      end: tz.TZDateTime(havana, 2026, 2, 28, 1, 30),
      rule: weeklyOn(<int>[5]),
      zone: havana,
      title: "Late",
      color: standupColor,
      payload: "Late",
    );
    final store = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[saturdays],
      zone: havana,
    );
    addTearDown(store.dispose);
    await pumpFormOpener(
      tester,
      repeatEditOf(
        store,
        "late@2026-03-07",
        now: () {
          return CalendarNow(
            time: tz.TZDateTime(havana, 2026, 3, 1, 12),
            today: DateTime(2026, 3, 1),
          );
        },
      ),
    );
    expect(find.text("Weekly on Saturday"), findsOneWidget);
    await moveStartDay(tester, DateTime(2026, 3, 8));
    expect(find.text("Weekly on Sunday"), findsOneWidget);
  });

  testWidgets("OF21 a build of a form that shows no repeat field reads no "
      "time now, and a build of one that shows it reads it", (tester) async {
    final store = suchAStore(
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
    addTearDown(store.dispose);
    var reads = 0;
    CalendarNow counted() {
      reads++;
      return wednesdayNoon();
    }

    Future<int> readsOfABuild() async {
      reads = 0;
      tester.element(formFinder()).markNeedsBuild();
      await tester.pump();
      return reads;
    }

    final start = DateTime(2026, 12, 7, 9);
    final end = DateTime(2026, 12, 7, 10);
    await pumpFormOpener(
      tester,
      createFormOf(store, start, end, offersRepeat: false, now: counted),
    );
    expect(await readsOfABuild(), 0);

    await pumpFormOpener(tester, repeatEditOf(store, "cut", now: counted));
    expect(await readsOfABuild(), 0);

    await pumpFormOpener(tester, createFormOf(store, start, end, now: counted));
    expect(find.byKey(formRepeatKey), findsOneWidget);
    expect(await readsOfABuild(), greaterThan(0));
  });
}
