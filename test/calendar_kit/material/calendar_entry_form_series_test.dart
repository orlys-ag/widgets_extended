/// The entry form over a store holding a series: a refused series write's
/// words, and the form opened on an occurrence, which shows its series'
/// summary, asks which occurrences a Save or a Delete reaches and writes
/// that scope through the store's series writes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_entry_form.dart'
    show calendarKitRefusalOf;
import 'package:widgets_extended/widgets_extended.dart';

import 'series_harness.dart';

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
  }, skip: true);
}
