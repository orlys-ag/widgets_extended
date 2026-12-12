/// The availability source's answer, [CalendarSourceAvailability], and its
/// two change kinds, [CalendarAvailabilityDaysChanged] and
/// [CalendarAvailabilityChanged].
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../class_source.dart';
import '../policy/booking_doubles.dart';

/// The data-source contract's file, from the package root.
const String sourcePath = "lib/scheduling/entries/calendar_data_source.dart";

/// Weekly hours of [from] to [to] minutes on every weekday.
CalendarAvailability everyDay(int from, int to) {
  return CalendarAvailability(
    weekly: CalendarWeeklyHours.on(CalendarWeekdaySet.all, <CalendarDayHours>[
      CalendarDayHours(from, to),
    ]),
  );
}

void main() {
  test("SA1 a source's answer holds an unmodifiable copy of its map, and "
      "compares and hashes by both fields, the map in any order", () {
    final hoursOfA = everyDay(9 * 60, 17 * 60);
    final hoursOfB = everyDay(10 * 60, 12 * 60);
    final calendar = everyDay(8 * 60, 20 * 60);
    final given = <CalendarResource, CalendarAvailability>{stylistA: hoursOfA};
    final answer = CalendarSourceAvailability(
      resources: given,
      calendar: calendar,
    );
    given[stylistB] = hoursOfB;
    expect(answer.resources, <CalendarResource, CalendarAvailability>{
      stylistA: hoursOfA,
    });
    expect(() {
      answer.resources[stylistB] = hoursOfB;
    }, throwsUnsupportedError);

    final both = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: hoursOfA,
        stylistB: hoursOfB,
      },
      calendar: calendar,
    );
    final reversed = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        stylistB: everyDay(10 * 60, 12 * 60),
        stylistA: everyDay(9 * 60, 17 * 60),
      },
      calendar: everyDay(8 * 60, 20 * 60),
    );
    expect(reversed, both);
    expect(reversed.hashCode, both.hashCode);
    // Each field takes part.
    expect(
      CalendarSourceAvailability(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: hoursOfA,
          stylistB: everyDay(10 * 60, 13 * 60),
        },
        calendar: calendar,
      ),
      isNot(both),
    );
    final withoutCalendar = CalendarSourceAvailability(
      resources: <CalendarResource, CalendarAvailability>{
        stylistA: hoursOfA,
        stylistB: hoursOfB,
      },
    );
    expect(withoutCalendar, isNot(both));
    expect(withoutCalendar.hashCode, isNot(both.hashCode));
    expect(withoutCalendar.calendar, isNull);
    expect(CalendarSourceAvailability().resources, isEmpty);

    final text = answer.toString();
    expect(text, startsWith("CalendarSourceAvailability("));
    expect(text, contains("$stylistA"));
    expect(text, contains("calendar: $calendar"));
  });

  test("SA2 a change of the availability of days throws an ArgumentError "
      "naming last, in every build, for a last day before the first, and "
      "takes a last earlier on the first's day; a change of every day's "
      "availability is const", () {
    expect(
      () {
        return CalendarAvailabilityDaysChanged<String>(
          DateTime(2026, 4, 22),
          DateTime(2026, 4, 21, 23),
        );
      },
      throwsA(
        isA<ArgumentError>().having(
          (error) {
            return error.name;
          },
          "name",
          "last",
        ),
      ),
    );
    final sameDay = CalendarAvailabilityDaysChanged<String>(
      DateTime(2026, 4, 22, 18),
      DateTime(2026, 4, 22, 9),
    );
    expect(sameDay.first, DateTime(2026, 4, 22, 18));
    expect(sameDay.last, DateTime(2026, 4, 22, 9));
    final days = CalendarAvailabilityDaysChanged<String>(
      DateTime(2026, 4, 21),
      DateTime(2026, 5, 2),
    );
    expect(days.first, DateTime(2026, 4, 21));
    expect(days.last, DateTime(2026, 5, 2));

    final source = File(sourcePath).readAsStringSync();
    final body = classBody(source, "CalendarAvailabilityDaysChanged");
    expect(body, contains("throw ArgumentError"));
    expect(body, isNot(contains("assert(")));
    expect(body, isNot(contains("kDebugMode")));
    final constructor = constructorBody(
      sourcePath,
      "  CalendarAvailabilityDaysChanged(",
    );
    expect(constructor, contains("throw ArgumentError"));
    expect(constructor, isNot(contains("DateTime(")));
    final doc = docOf(source, "CalendarAvailabilityDaysChanged(");
    expect(doc, contains("[ArgumentError]"));
    expect(doc, contains("in every build"));

    expect(
      identical(
        const CalendarAvailabilityChanged<String>(),
        const CalendarAvailabilityChanged<String>(),
      ),
      isTrue,
    );
  });

  test("SA3 the doc of each readAvailability says each repeating entry is "
      "answered whole, with its first date and its ending", () {
    final lines = File(
      sourcePath,
    ).readAsStringSync().replaceAll("\r\n", "\n").split("\n");
    final declarations = <int>[
      for (var index = 0; index < lines.length; index++)
        if (lines[index].trimLeft().startsWith(
          "Future<CalendarSourceAvailability> readAvailability(",
        ))
          index,
    ];
    // Setup sanity: the scan finds the device and the zoned source's reads.
    expect(declarations, hasLength(2));
    for (final declaration in declarations) {
      final doc = <String>[];
      var at = declaration - 1;
      while (lines[at].trimLeft().startsWith("///")) {
        doc.insert(0, lines[at].trimLeft().substring(3).trim());
        at--;
      }
      final text = doc
          .where((line) {
            return line.isNotEmpty;
          })
          .join(" ");
      expect(
        text,
        contains("[CalendarRepeatingHours]"),
        reason: "$declaration",
      );
      expect(text, contains("whole"), reason: "$declaration");
      expect(text, contains("first date"), reason: "$declaration");
      expect(text, contains("ending"), reason: "$declaration");
    }
  }, skip: true);
}
