/// The recurrence corpus, `recurrence_corpus.json`: each case's series,
/// built through the scheduling barrel, places every occurrence of its
/// range at the instants and offsets the case lists, across the days its
/// zone's clock skips or repeats a stretch.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';

/// The corpus, from the package root, where `flutter test` runs.
const String corpusPath = "test/scheduling/entries/recurrence_corpus.json";

/// RFC 5545's two-letter days, in weekday-column order from Monday.
const List<String> weekdayNames = <String>[
  "MO",
  "TU",
  "WE",
  "TH",
  "FR",
  "SA",
  "SU",
];

/// The weekday column of [name], one of [weekdayNames].
int columnOf(Object? name) {
  final column = weekdayNames.indexOf(name! as String);
  expect(column, isNot(-1), reason: "$name");
  return column;
}

/// The rule [json] describes.
CalendarRecurrenceRule ruleOf(Map<String, Object?> json) {
  final interval = json["interval"]! as int;
  switch (json["kind"]) {
    case "daily":
      return CalendarDailyRecurrence(interval: interval);
    case "weekly":
      return CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(<int>[
          for (final name in json["weekdays"]! as List<Object?>) columnOf(name),
        ], firstColumn: columnOf(json["weekStart"])),
        interval: interval,
      );
    case "monthlyDay":
      return CalendarMonthlyRecurrence(
        day: json["day"]! as int,
        interval: interval,
      );
    case "monthlyWeekday":
      return CalendarMonthlyWeekdayRecurrence(
        weekday: columnOf(json["weekday"]),
        ordinal: json["ordinal"]! as int,
        interval: interval,
      );
    case "yearly":
      return CalendarYearlyRecurrence(
        month: json["month"]! as int,
        day: json["day"]! as int,
        interval: interval,
      );
  }
  fail("Unknown rule kind ${json["kind"]}");
}

/// The ending [json] describes.
CalendarRecurrenceEnd endingOf(Map<String, Object?> json) {
  switch (json["kind"]) {
    case "never":
      return const CalendarRecurrenceEnd.never();
    case "onDate":
      return CalendarRecurrenceEnd.onDate(
        DateTime.parse(json["date"]! as String),
      );
    case "afterCount":
      return CalendarRecurrenceEnd.afterCount(json["count"]! as int);
  }
  fail("Unknown ending kind ${json["kind"]}");
}

/// The offset an RFC 3339 time with a numeric offset names.
Duration offsetOf(String rfc3339) {
  final sign = rfc3339[rfc3339.length - 6] == "-" ? -1 : 1;
  final hours = int.parse(
    rfc3339.substring(rfc3339.length - 5, rfc3339.length - 3),
  );
  final minutes = int.parse(rfc3339.substring(rfc3339.length - 2));
  return Duration(minutes: sign * (hours * 60 + minutes));
}

/// [time] as the instant in microseconds and the offset it reads with.
(int, Duration) readingOf(DateTime time) {
  return (time.microsecondsSinceEpoch, time.timeZoneOffset);
}

/// The instant and offset [rfc3339] names.
(int, Duration) readingOfText(String rfc3339) {
  return (DateTime.parse(rfc3339).microsecondsSinceEpoch, offsetOf(rfc3339));
}

void main() {
  setUpAll(ensureZones);

  test("RX1 each corpus case's series places every occurrence of its range "
      "at the listed instants, read with the listed offsets", () {
    final corpus =
        jsonDecode(File(corpusPath).readAsStringSync()) as Map<String, Object?>;
    final cases = corpus["cases"]! as List<Object?>;
    // Setup sanity: the corpus holds its cases, each with occurrences.
    expect(cases, hasLength(greaterThanOrEqualTo(13)));
    for (final item in cases) {
      final json = item! as Map<String, Object?>;
      final name = json["name"]! as String;
      final zone = tz.getLocation(json["zone"]! as String);
      final first = DateTime.parse(json["firstStart"]! as String);
      final start = tz.TZDateTime(
        zone,
        first.year,
        first.month,
        first.day,
        first.hour,
        first.minute,
      );
      final series = CalendarSeries<String>(
        id: "case",
        start: start,
        end: start.add(Duration(minutes: json["wallLengthMinutes"]! as int)),
        rule: ruleOf(json["rule"]! as Map<String, Object?>),
        ending: endingOf(json["ending"]! as Map<String, Object?>),
        zone: zone,
        title: name,
        color: const Color(0xFF2050A0),
        payload: name,
      );
      final from = DateTime.parse(json["from"]! as String);
      final to = DateTime.parse(json["to"]! as String);
      final fromDay = CalendarDates.dayNumber(from);
      final toDay = CalendarDates.dayNumber(to);
      final found = <(String, (int, Duration), (int, Duration))>[
        for (final entry in series.occurrencesBetween(
          CalendarDates.addDays(from, -1),
          CalendarDates.addDays(to, 1),
        ))
          if (CalendarDates.dayNumber(entry.occurrenceKey!.date) >= fromDay &&
              CalendarDates.dayNumber(entry.occurrenceKey!.date) <= toDay)
            (
              CalendarDates.isoDate(entry.occurrenceKey!.date),
              readingOf(entry.start),
              readingOf(entry.end),
            ),
      ];
      final expected = <(String, (int, Duration), (int, Duration))>[
        for (final occurrence in json["occurrences"]! as List<Object?>)
          if (occurrence case final Map<String, Object?> listed)
            (
              listed["date"]! as String,
              readingOfText(listed["start"]! as String),
              readingOfText(listed["end"]! as String),
            ),
      ];
      expect(expected, isNotEmpty, reason: name);
      expect(found, unorderedEquals(expected), reason: name);
    }
  });

  test("RX2 the corpus states the placement conventions its cases pin, each "
      "case naming those it pins and each convention pinned by a case", () {
    final corpus =
        jsonDecode(File(corpusPath).readAsStringSync()) as Map<String, Object?>;
    final conventions = corpus["conventions"]! as Map<String, Object?>;
    expect(
      conventions.keys,
      unorderedEquals(<String>[
        "skipped",
        "repeated",
        "end",
        "repeatedStretchEnd",
      ]),
    );
    for (final MapEntry(:key, :value) in conventions.entries) {
      expect(
        value,
        isA<String>().having(
          (text) {
            return text.isEmpty;
          },
          "isEmpty",
          isFalse,
        ),
        reason: key,
      );
    }
    final pinned = <String>{};
    for (final item in corpus["cases"]! as List<Object?>) {
      final json = item! as Map<String, Object?>;
      final pins = (json["pins"]! as List<Object?>).cast<String>();
      expect(pins, isNotEmpty, reason: json["name"]! as String);
      expect(
        conventions.keys,
        containsAll(pins),
        reason: json["name"]! as String,
      );
      pinned.addAll(pins);
    }
    expect(pinned, unorderedEquals(conventions.keys));
  });
}
