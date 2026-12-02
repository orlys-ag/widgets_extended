/// The words of an entry form's schedule messages: each problem's member of
/// the kit strings, the calendar's All day word, and the day limit of the
/// rules the form's check applies; each problem's own message, the
/// messages keyed `start` and `end`, and those the history lock gives a
/// change.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show scheduleEndErrorKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

/// The calendar's English strings with an All day word of their own.
final class WholeDayWords extends DefaultCalendarLocalizations {
  const WholeDayWords();

  @override
  String get allDay {
    return "Whole day";
  }
}

/// The kit's English strings with a lock message of their own.
final class HeldWords extends DefaultCalendarKitLocalizations {
  const HeldWords();

  @override
  String get scheduleLockedMessage {
    return "Held.";
  }
}

/// Fields of no widget, whose payload is the entry's.
final class BareFields extends CalendarEntryFormFields<String> {
  BareFields(super.session);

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

final class BareDelegate extends CalendarEntryFormDelegate<String> {
  const BareDelegate();

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return BareFields(session);
  }
}

/// A problem the form has no message of its own for.
final class _Unnamed extends CalendarScheduleProblem {
  const _Unnamed();

  @override
  bool get atEnd {
    return false;
  }
}

final DateTime monday = DateTime(2026, 4, 20);

final DateTime today = DateTime(2026, 4, 21);

/// 11:07 on [today].
final DateTime midMorning = DateTime(2026, 4, 21, 11, 7);

/// From [start] minutes after [day]'s midnight to [end] minutes after the
/// midnight of its [dayCount]th day.
({DateTime start, DateTime end}) shape(
  DateTime day,
  int start,
  int end, {
  int dayCount = 1,
}) {
  return (
    start: DateTime(day.year, day.month, day.day, 0, start),
    end: DateTime(day.year, day.month, day.day + dayCount - 1, 0, end),
  );
}

/// A stored entry of [shape]'s times, a change's from.
CalendarEntry<String> stored(({DateTime start, DateTime end}) shape) {
  return CalendarEntry<String>(
    id: "stored",
    start: shape.start,
    end: shape.end,
    title: "Stored",
    color: const Color(0xFF336699),
    payload: "stored",
  );
}

/// The form's messages, keyed `start` and `end`, for a change of the stored
/// [from], or of a new entry where it is null, to the times [to] under
/// [policy] at [now], in the calendar's whole day of 15-minute slots: what
/// [CalendarEntryForm.scheduleMessagesOf] makes of the check's problems.
Map<String, String> formErrorsOf<T>(
  CalendarEditPolicy<T> policy,
  CalendarNow now,
  CalendarEntry<T>? from,
  ({DateTime start, DateTime end}) to, {
  required bool isAllDay,
}) {
  return CalendarEntryForm.scheduleMessagesOf(
    CalendarScheduleCheck<T>(
      schedule: CalendarSchedule.of(to.start, to.end, isAllDay: isAllDay),
      rules: CalendarEditRules<T>(
        policy: policy,
        hours: CalendarDayHours.allDay,
        slotMinutes: CalendarDates.defaultSlotMinutes,
      ),
      now: now,
      entry: from,
    ).problems,
  );
}

void main() {
  testWidgets("EM1 a schedule problem's message takes the day limit it is "
      "given, the form giving its rules' limit, the calendar strings' All "
      "day word, and a kit strings subclass's override", (tester) async {
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleTooManyDays(),
        dayLimit: 366,
      ),
      "The item covers 1 to 366 days.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleKindKept(),
        calendarStrings: const WholeDayWords(),
      ),
      "An item in progress keeps its Whole day setting.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleLocked(),
        strings: const HeldWords(),
      ),
      "Held.",
    );

    // The form passes the day limit of the rules its check applies, here a
    // policy's limit of two days, for a draft over three.
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 1400.0);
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
                    showCalendarEntryCreateForm<String>(
                      context,
                      store: store,
                      range: CalendarCreateRange(
                        start: at(9),
                        end: DateTime(2026, 4, 24, 10),
                      ),
                      payload: "",
                      color: noteColor,
                      delegate: const BareDelegate(),
                      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                      policy: DayLimitPolicy<String>(2),
                      now: wednesdayStart,
                    );
                  },
                  child: const Text("Open"),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(scheduleEndErrorKey)).data,
      "The item covers 1 to 2 days.",
    );
  });

  test("SF4 every schedule problem has its own message in the form", () {
    final other = note("item-2", "Standup", at(9), at(10));
    final problems = <CalendarScheduleProblem>[
      const CalendarScheduleEndNotAfterStart(),
      const CalendarScheduleTooManyDays(),
      const CalendarScheduleSpansDays(),
      const CalendarScheduleAllDayNotAllowed(),
      const CalendarScheduleStartSkipped(),
      const CalendarScheduleEndSkipped(),
      const CalendarScheduleOutsideHours(atEnd: false),
      const CalendarSchedulePastDay(),
      const CalendarScheduleBeforeEarliest(),
      const CalendarScheduleLocked(),
      const CalendarScheduleStartKept(),
      const CalendarScheduleKindKept(),
      const CalendarScheduleEndInPast(),
      CalendarScheduleOverlapRefused<String>(other),
      const CalendarScheduleRefused(),
    ];
    final fallback = CalendarEntryForm.scheduleProblemMessage(const _Unnamed());
    for (final problem in problems) {
      expect(
        CalendarEntryForm.scheduleProblemMessage(problem),
        isNot(fallback),
        reason: "$problem",
      );
    }
    expect(
      CalendarEntryForm.scheduleProblemMessage(problems[13]),
      "Overlaps Standup.",
    );
    expect(
      CalendarEntryForm.scheduleMessagesOf(<CalendarScheduleProblem>[
        const CalendarScheduleBeforeEarliest(),
        const CalendarSchedulePastDay(),
        const CalendarScheduleEndInPast(),
      ]),
      <String, String>{
        "start": "The start can't be in the past.",
        "end": "The end can't be in the past.",
      },
    );
    // A refused overlap names no field: the overlap notice states it, and
    // the start's message is the first other problem's.
    expect(
      CalendarEntryForm.scheduleMessagesOf(<CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(other),
      ]),
      isEmpty,
    );
    expect(
      CalendarEntryForm.scheduleMessagesOf(<CalendarScheduleProblem>[
        CalendarScheduleOverlapRefused<String>(other),
        const CalendarScheduleBeforeEarliest(),
      ]),
      <String, String>{"start": "The start can't be in the past."},
    );
  });

  test("K5 the form's errors name the day of a new item on a past day, "
      "the start of one before now, a started item's moved start and "
      "past end, and nothing the lock admits", () {
    const lock = HistoryLockPolicy<String>(lockEarlierToday: true);
    final now = CalendarNow(time: midMorning, today: today);
    final running = stored(shape(today, 10 * 60, 12 * 60));
    expect(
      formErrorsOf(
        lock,
        now,
        null,
        shape(monday, 9 * 60, 10 * 60),
        isAllDay: false,
      ).keys,
      <String>["start"],
    );
    expect(
      formErrorsOf(
        lock,
        now,
        null,
        shape(today, 9 * 60, 10 * 60),
        isAllDay: false,
      ).keys,
      <String>["start"],
    );
    expect(
      formErrorsOf(
        lock,
        now,
        running,
        shape(today, 10 * 60 + 15, 11 * 60),
        isAllDay: false,
      ).keys,
      <String>["start", "end"],
    );
    expect(
      formErrorsOf(
        lock,
        now,
        running,
        shape(today, 10 * 60, 13 * 60),
        isAllDay: false,
      ),
      isEmpty,
    );
    expect(
      formErrorsOf(
        lock,
        now,
        stored(shape(today, 8 * 60, 9 * 60)),
        shape(today, 8 * 60, 9 * 60 + 15),
        isAllDay: false,
      ).keys,
      <String>["start"],
    );
  });
}
