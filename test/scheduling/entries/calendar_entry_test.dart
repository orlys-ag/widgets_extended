/// CalendarEntry's fields, value semantics, copy, construction checks and
/// stored all-day kind, the members it does not declare, the data-source
/// contract's signatures, and the days a change of days takes.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_data_source.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_occurrence.dart';

import '../class_source.dart';
import '../dst_days.dart';
import '../zones.dart';

/// A payload compared by its text, never by identity.
@immutable
class Note {
  const Note(this.text);

  final String text;

  @override
  bool operator ==(Object other) {
    return other is Note && other.text == text;
  }

  @override
  int get hashCode {
    return text.hashCode;
  }
}

const Color blue = Color(0xFF2050A0);
const Color red = Color(0xFFA02020);

/// An entry whose fields default to one set of values, its payload built
/// anew on each call: Tuesday April 21 2026, 10:00 to 11:00, timed.
CalendarEntry<Note> entry({
  String? id = "entry-1",
  DateTime? start,
  DateTime? end,
  String title = "Review",
  Color color = blue,
  String note = "agenda",
  bool isAllDay = false,
}) {
  return CalendarEntry<Note>(
    id: id,
    start: start ?? DateTime(2026, 4, 21, 10),
    end: end ?? DateTime(2026, 4, 21, 11),
    title: title,
    color: color,
    payload: Note(note),
    isAllDay: isAllDay,
  );
}

/// Whether [body] declares a member named [name]: a field, a getter or a
/// method.
bool declares(String body, String name) {
  return RegExp(
    "(final|get|bool|int|String|DateTime|Iterable<int>|CalendarEntryTime)"
    "\\s+$name\\b",
  ).hasMatch(body);
}

/// A data source implementing the contract's members with the contract's
/// own signatures, so a change to a signature that an implementing class
/// cannot follow stops this file compiling.
class StringSource implements CalendarDataSource<String> {
  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError();
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError();
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError();
  }
}

void main() {
  test("ET1 an entry holds the six fields it is given", () {
    final start = DateTime(2026, 4, 21, 9, 10);
    final end = DateTime(2026, 4, 22, 1, 50);
    final made = entry(start: start, end: end);
    expect(made.id, "entry-1");
    expect(made.start, start);
    expect(made.end, end);
    expect(made.title, "Review");
    expect(made.color, blue);
    expect(made.payload, const Note("agenda"));
  });

  test("ET2 two entries are equal when every field is, the payload by its "
      "own ==", () {
    final a = entry();
    final b = entry();
    expect(identical(a.payload, b.payload), isFalse);
    expect(a == b, isTrue);
    expect(a.hashCode, b.hashCode);
    final others = <String, CalendarEntry<Note>>{
      "id": entry(id: "entry-2"),
      "start": entry(start: DateTime(2026, 4, 21, 10, 5)),
      "end": entry(end: DateTime(2026, 4, 22, 11)),
      "title": entry(title: "Retro"),
      "color": entry(color: red),
      "payload": entry(note: "minutes"),
    };
    for (final MapEntry(key: field, value: other) in others.entries) {
      expect(a == other, isFalse, reason: field);
      expect(a.hashCode == other.hashCode, isFalse, reason: field);
    }
  });

  test("ET3 copyWith replaces each field given and keeps the others", () {
    final original = entry();
    final copy = original.copyWith(
      id: "entry-2",
      start: DateTime(2026, 4, 23, 9),
      end: DateTime(2026, 4, 24, 9, 30),
      title: "Retro",
      color: red,
    );
    expect(copy.id, "entry-2");
    expect(copy.start, DateTime(2026, 4, 23, 9));
    expect(copy.end, DateTime(2026, 4, 24, 9, 30));
    expect(copy.title, "Retro");
    expect(copy.color, red);
    expect(identical(copy.payload, original.payload), isTrue);

    final kept = original.copyWith();
    expect(kept, original);
    expect(identical(kept.payload, original.payload), isTrue);
    const payload = Note("minutes");
    expect(
      identical(original.copyWith(payload: payload).payload, payload),
      isTrue,
    );
  });

  group("the constructor throws", () {
    final start = DateTime(2026, 4, 21, 10);
    final end = DateTime(2026, 4, 21, 11);

    test("none for a whole-minute local range", () {
      expect(() => entry(start: start, end: end), returnsNormally);
    });

    test("ET4 a UTC start", () {
      expect(
        () => entry(start: DateTime.utc(2026, 4, 21, 10)),
        throwsArgumentError,
      );
    });

    test("ET5 a UTC end", () {
      expect(
        () => entry(end: DateTime.utc(2026, 4, 21, 23)),
        throwsArgumentError,
      );
    });

    test("ET6 a second on the start", () {
      expect(
        () => entry(start: start.add(const Duration(seconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET7 a second on the end", () {
      expect(
        () => entry(end: end.add(const Duration(seconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET8 a millisecond on the start", () {
      expect(
        () => entry(start: start.add(const Duration(milliseconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET9 a millisecond on the end", () {
      expect(
        () => entry(end: end.add(const Duration(milliseconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET10 a microsecond on the start", () {
      expect(
        () => entry(start: start.add(const Duration(microseconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET11 a microsecond on the end", () {
      expect(
        () => entry(end: end.add(const Duration(microseconds: 1))),
        throwsArgumentError,
      );
    });

    test("ET12 an end equal to the start", () {
      expect(() => entry(start: start, end: start), throwsArgumentError);
    });

    test("ET13 an end before the start", () {
      expect(() => entry(start: end, end: start), throwsArgumentError);
    });
  });

  test("ET14 an entry built without isAllDay is timed, from a day start to "
      "a day start too", () {
    final day = DateTime(2026, 4, 21);
    expect(entry(start: day, end: DateTime(2026, 4, 22)).isAllDay, isFalse);
    expect(entry(start: day, end: DateTime(2026, 4, 24)).isAllDay, isFalse);
    expect(
      entry(
        start: DateTime(2026, 4, 21, 9),
        end: DateTime(2026, 4, 22, 9),
      ).isAllDay,
      isFalse,
    );
    expect(
      entry(start: day, end: DateTime(2026, 4, 21, 0, 30)).isAllDay,
      isFalse,
    );
  });

  group("on the 23-hour day", skip: shortDaySkip, () {
    test("ET15 its start to the next day's start, built without isAllDay, "
        "is timed, and with isAllDay true constructs all-day", () {
      final day = shortDayStart;
      expect(
        CalendarDates.addDays(day, 1).difference(day),
        const Duration(hours: 23),
      );
      expect(
        entry(start: day, end: CalendarDates.addDays(day, 1)).isAllDay,
        isFalse,
      );
      expect(
        entry(
          start: day,
          end: CalendarDates.addDays(day, 1),
          isAllDay: true,
        ).isAllDay,
        isTrue,
      );
    });
  });

  group("on the 25-hour day", skip: longDaySkip, () {
    test("ET15 its start to the next day's start, built without isAllDay, "
        "is timed, and with isAllDay true constructs all-day", () {
      final day = longDayStart;
      expect(
        CalendarDates.addDays(day, 1).difference(day),
        const Duration(hours: 25),
      );
      expect(
        entry(start: day, end: CalendarDates.addDays(day, 1)).isAllDay,
        isFalse,
      );
      expect(
        entry(
          start: day,
          end: CalendarDates.addDays(day, 1),
          isAllDay: true,
        ).isAllDay,
        isTrue,
      );
    });
  });

  test("ET17 the kind is stored: it is compared and hashed, and copyWith "
      "sets or keeps it", () {
    final tuesday = DateTime(2026, 4, 21);
    final wednesday = DateTime(2026, 4, 22);
    final whole = entry(start: tuesday, end: wednesday);
    final allDay = entry(start: tuesday, end: wednesday, isAllDay: true);
    expect(whole.isAllDay, isFalse);
    expect(allDay.isAllDay, isTrue);
    expect(whole == allDay, isFalse);
    expect(whole.copyWith(isAllDay: true), allDay);
    expect(whole.copyWith(isAllDay: true).hashCode, allDay.hashCode);
    expect(allDay.copyWith(isAllDay: false), whole);
    expect(allDay.copyWith(title: "x").isAllDay, isTrue);
    expect(whole.copyWith(title: "x").isAllDay, isFalse);
  });

  test("ET18 an all-day entry's start and end are local day starts", () {
    final tuesday = DateTime(2026, 4, 21);
    final wednesday = DateTime(2026, 4, 22);
    expect(
      () => entry(
        start: DateTime(2026, 4, 21, 9),
        end: wednesday,
        isAllDay: true,
      ),
      throwsA(isArgumentError.having((error) => error.name, "name", "start")),
    );
    expect(
      () =>
          entry(start: tuesday, end: DateTime(2026, 4, 22, 9), isAllDay: true),
      throwsA(isArgumentError.having((error) => error.name, "name", "end")),
    );
    expect(() => entry().copyWith(isAllDay: true), throwsArgumentError);
    expect(
      entry(start: tuesday, end: wednesday, isAllDay: true).isAllDay,
      isTrue,
    );
  });

  test("ET19 the CalendarEntry class checks its times with no assert and no "
      "debug-only branch", () {
    final body = classBody(
      File("lib/scheduling/entries/calendar_entry.dart").readAsStringSync(),
      "CalendarEntry",
    );
    // The search finds the checks the class does make.
    expect(body, contains("throw ArgumentError"));
    expect(body, isNot(contains("assert(")));
    expect(body, isNot(contains("kDebugMode")));
  });

  test("ET20 an all-day entry's toString names its dates and the kind, and "
      "a timed one's its times", () {
    final allDay = entry(
      start: DateTime(2026, 4, 21),
      end: DateTime(2026, 4, 23),
      isAllDay: true,
    );
    expect(
      allDay.toString(),
      "CalendarEntry(entry-1, 2026-04-21 to 2026-04-23, all day, "
      "\"Review\", ${const Note("agenda")})",
    );
    expect(allDay.toString(), contains(", all day,"));
    final timed = entry(
      start: DateTime(2026, 4, 21),
      end: DateTime(2026, 4, 23),
    );
    expect(timed.toString(), isNot(contains(", all day,")));
    expect(timed.toString(), contains("2026-04-21 00:00 to 2026-04-23 00:00"));
  });

  test("ET21 an occurrence's key takes part in == and the hash, copyWith "
      "keeps it, and an entry without one prints and hashes as before", () {
    final key = CalendarOccurrenceKey(
      seriesId: "standup",
      date: DateTime(2026, 4, 21),
    );
    final plain = entry(id: "standup@2026-04-21");
    final occurrence = CalendarEntry<Note>(
      id: "standup@2026-04-21",
      start: plain.start,
      end: plain.end,
      title: plain.title,
      color: plain.color,
      payload: plain.payload,
      occurrenceKey: key,
    );
    expect(plain.occurrenceKey, isNull);
    expect(occurrence.occurrenceKey, key);
    expect(occurrence == plain, isFalse);
    expect(plain == occurrence, isFalse);
    expect(
      occurrence,
      plain.copyWith(occurrenceKey: key),
      reason: "copyWith sets the key",
    );
    expect(occurrence.copyWith(title: "Retro").occurrenceKey, key);
    expect(
      occurrence.copyWith(),
      occurrence,
      reason: "a null argument keeps the key",
    );
    expect(occurrence.hashCode, plain.copyWith(occurrenceKey: key).hashCode);
    expect(occurrence.toString(), contains("$key"));
    // An entry without a key hashes as the fields alone do.
    expect(
      plain.hashCode,
      Object.hash(
        plain.id,
        plain.start,
        plain.end,
        plain.isAllDay,
        plain.title,
        plain.color,
        plain.payload,
      ),
    );
    expect(
      entry(
        start: DateTime(2026, 4, 21),
        end: DateTime(2026, 4, 23),
        isAllDay: true,
      ).toString(),
      "CalendarEntry(entry-1, 2026-04-21 to 2026-04-23, all day, "
      "\"Review\", ${const Note("agenda")})",
    );
  });

  test("ET16 the CalendarEntry class declares no member of the day, minute "
      "and day-count time", () {
    final body = classBody(
      File("lib/scheduling/entries/calendar_entry.dart").readAsStringSync(),
      "CalendarEntry",
    );
    // The search finds a member the class does declare.
    expect(declares(body, "title"), isTrue);
    for (final name in const <String>[
      "day",
      "startMinute",
      "endMinute",
      "dayCount",
      "time",
      "coversDay",
      "dayNumbers",
    ]) {
      expect(declares(body, name), isFalse, reason: name);
    }
  });

  test("DS1 the data-source contract's signatures", () {
    // Compile-time only: each tear-off, read through the contract, must be
    // assignable to the contract's exact function type, so a contract that
    // narrows a parameter type or widens a return type stops this file
    // compiling, and StringSource catches the other changes.
    final CalendarDataSource<String> source = StringSource();
    final Future<List<CalendarEntry<String>>> Function(
      DateTime first,
      DateTime last,
    )
    read = source.read;
    final Future<CalendarEntry<String>> Function(CalendarEntry<String> draft)
    create = source.create;
    final Future<CalendarEntry<String>> Function(CalendarEntry<String> entry)
    replace = source.replace;
    final Future<void> Function(String id) delete = source.delete;
    <Object>[read, create, replace, delete];
  });

  test("RC13 a change of days throws an ArgumentError for a last day before "
      "the first, and takes a last day equal to the first at any time", () {
    expect(() {
      return CalendarDaysChanged<String>(
        DateTime(2026, 4, 22),
        DateTime(2026, 4, 21),
      );
    }, throwsA(isArgumentError.having((error) => error.name, "name", "last")));
    final earlierOnTheDay = CalendarDaysChanged<String>(
      DateTime(2026, 4, 21, 10),
      DateTime(2026, 4, 21, 9),
    );
    expect(earlierOnTheDay.last, DateTime(2026, 4, 21, 9));
    final oneDay = CalendarDaysChanged<String>(
      DateTime(2026, 4, 21),
      DateTime(2026, 4, 21),
    );
    expect(oneDay.last, DateTime(2026, 4, 21));
  });

  group("time zones", () {
    setUpAll(ensureZones);

    test("ME1 an entry equals another at the same instants whichever carries "
        "a zone", () {
      final on = DateTime(2025, 7, 16, 10);
      final zone = zoneAtDeviceOffset(on);
      CalendarEntry<String> entry(DateTime start, DateTime end) {
        return CalendarEntry<String>(
          id: "a",
          start: start,
          end: end,
          title: "Task",
          color: const Color(0xFF3060C0),
          payload: "task",
        );
      }

      final plain = entry(on, on.add(const Duration(hours: 1)));
      for (final location in <tz.Location>[zone, tz.UTC]) {
        final zoned = entry(
          tz.TZDateTime.from(plain.start, location),
          tz.TZDateTime.from(plain.end, location),
        );
        expect(plain == zoned, isTrue, reason: location.name);
        expect(zoned == plain, isTrue, reason: location.name);
        expect(zoned.hashCode, plain.hashCode, reason: location.name);
      }
    });
  });
}
