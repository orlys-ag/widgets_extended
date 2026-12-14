/// The kit's series writes: the rules on the store's clock, the seam's
/// store calls and the occurrence it answers, and the store's options of a
/// write the seam sends across days whose clocks skip or repeat an hour.
library;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/foundation/calendar_kit_series_writes.dart';
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/store/series_source_doubles.dart' as doubles;
import '../../scheduling/zones.dart';

/// An in-memory store that records the name of each write member called
/// on it, and each edit and delete its series writes receive.
base class _RecordingStore extends MemoryCalendarStore<String> {
  _RecordingStore({super.series, super.zone});

  final List<String> calls = <String>[];
  final List<CalendarOccurrenceEdit<String>> edits =
      <CalendarOccurrenceEdit<String>>[];
  final List<CalendarOccurrenceDelete> deletes = <CalendarOccurrenceDelete>[];

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    calls.add("create");
    return super.create(draft);
  }

  @override
  Future<CalendarEntry<String>> update(CalendarEntry<String> entry) {
    calls.add("update");
    return super.update(entry);
  }

  @override
  Future<CalendarEntry<String>> requestMove(CalendarEntry<String> requested) {
    calls.add("requestMove");
    return super.requestMove(requested);
  }

  @override
  Future<void> requestDelete(String id) {
    calls.add("requestDelete");
    return super.requestDelete(id);
  }

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) {
    calls.add("updateOccurrences");
    edits.add(edit);
    return super.updateOccurrences(edit, rules);
  }

  @override
  Future<CalendarSeriesWrite<String>> deleteOccurrences(
    CalendarOccurrenceDelete delete,
    CalendarSeriesRules<String> rules,
  ) {
    calls.add("deleteOccurrences");
    deletes.add(delete);
    return super.deleteOccurrences(delete, rules);
  }
}

/// An in-memory store whose series writes store nothing and answer a write
/// of a series it does not hold.
base class _ForgettingStore extends MemoryCalendarStore<String> {
  _ForgettingStore({super.series});

  @override
  Future<CalendarSeriesWrite<String>> updateOccurrences(
    CalendarOccurrenceEdit<String> edit,
    CalendarSeriesRules<String> rules,
  ) async {
    return CalendarSeriesWrite<String>(
      series: <CalendarSeries<String>>[seriesOf(id: "gone")],
    );
  }
}

const Color blue = Color(0xFF3F6FB5);

/// A weekly series [id] on Mondays from 2026-12-07, 09:00 to 10:00 on
/// [zone]'s clock, the device's where it is null, under [rule] where
/// given and ending as [ending].
CalendarSeries<String> seriesOf({
  String? id = "standup",
  CalendarRecurrenceRule? rule,
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
  DateTime? first,
  tz.Location? zone,
  bool isAllDay = false,
}) {
  final day = first ?? DateTime(2026, 12, 7);
  final DateTime start;
  final DateTime end;
  if (isAllDay) {
    start = day;
    end = DateTime(day.year, day.month, day.day + 1);
  } else if (zone == null) {
    start = DateTime(day.year, day.month, day.day, 9);
    end = DateTime(day.year, day.month, day.day, 10);
  } else {
    start = tz.TZDateTime(zone, day.year, day.month, day.day, 9);
    end = tz.TZDateTime(zone, day.year, day.month, day.day, 10);
  }
  return CalendarSeries<String>(
    id: id,
    start: start,
    end: end,
    isAllDay: isAllDay,
    rule:
        rule ??
        CalendarWeeklyRecurrence(
          weekdays: CalendarWeekdaySet.of(const <int>[0]),
        ),
    ending: ending,
    zone: zone,
    title: "Standup",
    color: blue,
    payload: "Note",
  );
}

/// The time at 12:00 on Wednesday 2026-12-02.
final CalendarNow wednesdayNoon = CalendarNow(
  time: DateTime(2026, 12, 2, 12),
  today: DateTime(2026, 12, 2),
);

/// [policy]'s edit rules in [store]'s hours on 15-minute slots.
CalendarEditRules<String> editRulesOf(
  CalendarStore<String> store, [
  CalendarEditPolicy<String> policy = const UnrestrictedEditPolicy<String>(),
]) {
  return CalendarEditRules<String>(
    policy: policy,
    hours: store.hours,
    slotMinutes: 15,
  );
}

/// The kit's rules of [policy] on [store] at [now], over a year.
CalendarSeriesRules<String> rulesOf(
  CalendarStore<String> store, {
  CalendarEditPolicy<String> policy = const UnrestrictedEditPolicy<String>(),
  CalendarNow? now,
  int horizonDays = CalendarSeriesRules.defaultHorizonDays,
}) {
  return calendarKitSeriesRulesOf(
    store,
    editRules: editRulesOf(store, policy),
    now: now ?? wednesdayNoon,
    horizonDays: horizonDays,
  );
}

/// [entry] moved to start at [start], keeping its length.
CalendarEntry<String> movedTo(CalendarEntry<String> entry, DateTime start) {
  return entry.copyWith(
    start: start,
    end: start.add(entry.end.difference(entry.start)),
  );
}

const Set<CalendarEditScope> everyScope = <CalendarEditScope>{
  CalendarEditScope.thisOccurrence,
  CalendarEditScope.thisAndFollowing,
  CalendarEditScope.all,
};

void main() {
  setUpAll(ensureZones);

  late tz.Location newYork;
  late tz.Location london;
  setUp(() {
    newYork = tz.getLocation("America/New_York");
    london = tz.getLocation("Europe/London");
  });

  test("KW1 the kit's series rules take a plain now to the store's clock, "
      "keeping today and the horizon, and pass a series write's clock "
      "check", () async {
    final zoned = MemoryCalendarStore<String>(zone: newYork);
    final rules = rulesOf(zoned, horizonDays: 30);
    final time = rules.now.time;
    expect(time, isA<tz.TZDateTime>());
    expect((time as tz.TZDateTime).location, newYork);
    expect(time.isAtSameMomentAs(DateTime(2026, 12, 2, 12)), isTrue);
    // Today is that date's day start on the store's clock, whichever
    // clock the device keeps.
    expect(rules.now.today, tz.TZDateTime(newYork, 2026, 12, 2));
    expect(rules.horizonDays, 30);
    final write = await zoned.createSeries(seriesOf(id: null), rules);
    expect(write.series, hasLength(1));

    final plain = rulesOf(MemoryCalendarStore<String>());
    expect(plain.now.time, isNot(isA<tz.TZDateTime>()));
    expect(plain.now.time, DateTime(2026, 12, 2, 12));
  });

  group("KW3", () {
    test("the seam writes each scope through the series writes alone and "
        "answers the occurrence the store holds on its date after the "
        "write", () async {
      final rule = CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[0, 2]),
      );
      final ending = CalendarRecurrenceEnd.afterCount(5);
      for (final scope in everyScope) {
        final store = _RecordingStore(
          series: <CalendarSeries<String>>[seriesOf()],
        );
        final shown = store.storedEntry("standup@2026-12-14")!;
        final ruled = scope != CalendarEditScope.thisOccurrence;
        final answer = await calendarKitWriteOccurrence(
          store,
          shown: shown,
          edited: shown.copyWith(title: "Daily"),
          scope: scope,
          rules: rulesOf(store),
          rule: ruled ? rule : null,
          ending: ruled ? ending : null,
        );
        expect(store.calls, <String>["updateOccurrences"], reason: "$scope");
        expect(store.edits.single.scope, scope);
        expect(store.edits.single.rule, ruled ? rule : isNull);
        expect(store.edits.single.ending, ruled ? ending : isNull);
        expect(answer, store.storedEntry(answer.id!), reason: "$scope");
        expect(answer.title, "Daily");

        final deleting = _RecordingStore(
          series: <CalendarSeries<String>>[seriesOf()],
        );
        await calendarKitDeleteOccurrence(
          deleting,
          id: "standup@2026-12-14",
          scope: scope,
          rules: rulesOf(deleting),
        );
        expect(deleting.calls, <String>["deleteOccurrences"]);
        expect(deleting.deletes.single.scope, scope);
        expect(deleting.deletes.single.id, "standup@2026-12-14");
      }

      final allStore = _RecordingStore(
        series: <CalendarSeries<String>>[seriesOf()],
      );
      final allShown = allStore.storedEntry("standup@2026-12-14")!;
      final moved = await calendarKitWriteOccurrence(
        allStore,
        shown: allShown,
        edited: movedTo(allShown, DateTime(2026, 12, 15, 9)),
        scope: CalendarEditScope.all,
        rules: rulesOf(allStore),
      );
      expect(moved.occurrenceKey!.date, DateTime(2026, 12, 15));
      expect(moved, allStore.storedEntry(moved.id!));

      final oneStore = _RecordingStore(
        series: <CalendarSeries<String>>[seriesOf()],
      );
      final oneShown = oneStore.storedEntry("standup@2026-12-14")!;
      final kept = await calendarKitWriteOccurrence(
        oneStore,
        shown: oneShown,
        edited: movedTo(oneShown, DateTime(2026, 12, 14, 10)),
        scope: CalendarEditScope.thisOccurrence,
        rules: rulesOf(oneStore),
      );
      expect(kept.occurrenceKey!.date, DateTime(2026, 12, 14));
      expect(kept.start, DateTime(2026, 12, 14, 10));
      expect(kept, oneStore.storedEntry(kept.id!));
    });

    test("after a store's zone changes, the answer is on the store's clock, "
        "not the series' own", () async {
      final store = _RecordingStore(
        series: <CalendarSeries<String>>[seriesOf()],
        zone: newYork,
      );
      store.zone = london;
      // Setup sanity: the series keeps New York's clock.
      expect(store.storedSeries("standup")!.zone, newYork);
      final shown = store.storedEntry("standup@2026-12-14")!;
      final answer = await calendarKitWriteOccurrence(
        store,
        shown: shown,
        edited: movedTo(shown, tz.TZDateTime(london, 2026, 12, 15, 14)),
        scope: CalendarEditScope.all,
        rules: rulesOf(store),
      );
      expect(answer.occurrenceKey!.date, DateTime(2026, 12, 15));
      expect(answer.start, isA<tz.TZDateTime>());
      expect((answer.start as tz.TZDateTime).location, london);
      expect(answer.start.hour, 14);
    });

    test("over a caching store, an occurrence moved to a day it has not "
        "read is answered from the series it holds, on its clock, under its "
        "new key", () async {
      final source = doubles.HeldZonedSeriesSource()
        ..answersNow = true
        ..seriesOf = (read) {
          return <CalendarSeries<String>>[doubles.weekly()];
        };
      final store = doubles.seriesStoreOf(source, zone: london);
      store.show(DateTime(2026, 12, 14), DateTime(2026, 12, 20));
      final shown = store.storedEntry("standup@2026-12-14")!;
      final answer = await calendarKitWriteOccurrence(
        store,
        shown: shown,
        edited: movedTo(shown, tz.TZDateTime(london, 2026, 12, 21, 14)),
        scope: CalendarEditScope.all,
        rules: calendarKitSeriesRulesOf(
          store,
          editRules: editRulesOf(store),
          now: wednesdayNoon,
          horizonDays: 1,
        ),
      );
      // Setup sanity: the store has not read the moved-to day.
      expect(store.storedEntry("standup@2026-12-21"), isNull);
      expect(answer.id, "standup@2026-12-21");
      expect(
        answer.occurrenceKey,
        CalendarOccurrenceKey(
          seriesId: "standup",
          date: DateTime(2026, 12, 21),
        ),
      );
      expect(answer.start, isA<tz.TZDateTime>());
      expect((answer.start as tz.TZDateTime).location, london);
      expect(answer.start.hour, 14);
      expect(answer.start.day, 21);
    });

    test("where the store holds nothing of the write, the seam answers the "
        "entry sent with the occurrence's key", () async {
      final store = _ForgettingStore(
        series: <CalendarSeries<String>>[seriesOf()],
      );
      final shown = store.storedEntry("standup@2026-12-14")!;
      final sent = CalendarEntry<String>(
        id: shown.id,
        start: shown.start,
        end: shown.end,
        title: "Daily",
        color: shown.color,
        payload: shown.payload,
      );
      final answer = await calendarKitWriteOccurrence(
        store,
        shown: shown,
        edited: sent,
        scope: CalendarEditScope.all,
        rules: rulesOf(store),
      );
      expect(answer.title, "Daily");
      expect(answer.id, "standup@2026-12-14");
      expect(answer.occurrenceKey, shown.occurrenceKey);
    });

    test("the written occurrence of a store that holds no series of the "
        "write is the created series' on the store's clock, or null", () {
      final store = MemoryCalendarStore<String>(zone: london);
      final write = CalendarSeriesWrite<String>(
        series: <CalendarSeries<String>>[doubles.weekly(id: "s1")],
      );
      expect(
        calendarKitWrittenOccurrence(
          store,
          write: write,
          date: DateTime(2026, 12, 7),
        ),
        isNull,
      );
      final created = calendarKitWrittenOccurrence(
        store,
        write: write,
        date: DateTime(2026, 12, 7),
        created: doubles.weekly(id: null),
      )!;
      expect(created.id, "s1@2026-12-07");
      expect(created.start, isA<tz.TZDateTime>());
      expect((created.start as tz.TZDateTime).location, london);
      expect(created.start.hour, 14);

      final allDay = calendarKitWrittenOccurrence(
        store,
        write: write,
        date: DateTime(2026, 12, 7),
        created: seriesOf(id: null, zone: newYork, isAllDay: true),
      )!;
      expect(allDay.isAllDay, isTrue);
      expect(allDay.start, isA<tz.TZDateTime>());
      expect((allDay.start as tz.TZDateTime).location, london);
      expect(allDay.start, tz.TZDateTime(london, 2026, 12, 7));
    });
  });

  test("KW6 across the days whose clocks skip or repeat an hour in "
      "America/Havana and America/Santiago, the store's move of a series' "
      "dates and its count are civil days", () async {
    final havana = tz.getLocation("America/Havana");
    // Havana's clock skips 00:00 to 01:00 on Sunday 2026-03-08.
    final saturdays = CalendarSeries<String>(
      id: "late",
      start: tz.TZDateTime(havana, 2026, 2, 28, 0, 30),
      end: tz.TZDateTime(havana, 2026, 2, 28, 1, 30),
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[5]),
      ),
      zone: havana,
      title: "Late",
      color: blue,
      payload: "Late",
    );
    final store = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[saturdays],
      zone: havana,
    );
    final shown = store.storedEntry("late@2026-03-07")!;
    final edited = movedTo(shown, tz.TZDateTime(havana, 2026, 3, 8, 1, 30));
    final rules = rulesOf(
      store,
      now: CalendarNow(
        time: DateTime(2026, 2, 1, 12),
        today: DateTime(2026, 2, 1),
      ),
    );
    final options = store.occurrenceEditOptions(
      CalendarOccurrenceEdit<String>(
        entry: edited,
        scope: CalendarEditScope.all,
      ),
      rules,
    )!;
    expect(options.movedDays, 1);
    expect(options.scopes, everyScope);
    final answer = await calendarKitWriteOccurrence(
      store,
      shown: shown,
      edited: edited,
      scope: CalendarEditScope.all,
      rules: rules,
    );
    expect(answer.occurrenceKey!.date, DateTime(2026, 3, 8));
    expect(answer, store.storedEntry("late@2026-03-08"));
    expect(
      (store.storedSeries("late")!.rule as CalendarWeeklyRecurrence)
          .weekdays
          .columns,
      <int>[6],
    );

    // Santiago's clock goes back from 24:00 to 23:00 on 2026-04-04.
    final santiago = tz.getLocation("America/Santiago");
    final daily = CalendarSeries<String>(
      id: "daily",
      start: tz.TZDateTime(santiago, 2026, 4, 2, 9),
      end: tz.TZDateTime(santiago, 2026, 4, 2, 10),
      rule: CalendarDailyRecurrence(),
      ending: CalendarRecurrenceEnd.afterCount(6),
      zone: santiago,
      title: "Daily",
      color: blue,
      payload: "Daily",
    );
    final santiagoStore = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[daily],
      zone: santiago,
    );
    final fifth = santiagoStore.storedEntry("daily@2026-04-05")!;
    expect(
      santiagoStore
          .occurrenceEditOptions(
            CalendarOccurrenceEdit<String>(
              entry: fifth,
              scope: CalendarEditScope.all,
            ),
            rulesOf(santiagoStore),
          )!
          .ending,
      CalendarRecurrenceEnd.afterCount(3),
    );
  });
}
