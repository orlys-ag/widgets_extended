/// The entry index under both stores: filing a batch of entries under the
/// days it holds open, an entry covering millions of days at a cost of
/// those days, and answering the entries booked on a set of resources from
/// each resource's filings.
library;

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/entries/calendar_entry.dart';
import 'package:widgets_extended/scheduling/entries/calendar_occurrence.dart';
import 'package:widgets_extended/scheduling/entries/calendar_resource.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/store/calendar_store.dart';

import '../class_source.dart';
import '../policy/booking_doubles.dart';

/// An entry on the 21 April 2026 plus [dayOffset] days, from [start] to
/// [end] minutes after its midnight.
CalendarEntry<String> task(
  String id,
  int start,
  int end, {
  int dayOffset = 0,
  String title = "Task",
}) {
  return CalendarEntry<String>(
    id: id,
    start: DateTime(2026, 4, 21 + dayOffset, 0, start),
    end: DateTime(2026, 4, 21 + dayOffset, 0, end),
    title: title,
    color: const Color(0xFF3060C0),
    payload: "task",
  );
}

/// The [CalendarDates.dayNumber] of the 21 April 2026 plus [offset] days.
int day(int offset) {
  return CalendarDates.dayNumber(DateTime(2026, 4, 21 + offset));
}

/// [task] booked on [resources].
CalendarEntry<String> booked(
  String id,
  int start,
  int end,
  Set<CalendarResource> resources, {
  int dayOffset = 0,
}) {
  return task(
    id,
    start,
    end,
    dayOffset: dayOffset,
  ).copyWith(resources: resources);
}

/// The resource sets [expectBookedVisits] asks about: each kind alone,
/// two stylists, a stylist and the room sharing its id, and none.
final List<Set<CalendarResource>> resourceSets = <Set<CalendarResource>>[
  <CalendarResource>{stylistA},
  <CalendarResource>{stylistB},
  <CalendarResource>{const Room("a")},
  <CalendarResource>{stylistA, stylistB},
  <CalendarResource>{stylistB, stylistA},
  <CalendarResource>{stylistA, const Room("a")},
  <CalendarResource>{},
];

/// Checks that, for each of [resourceSets], [index]'s `visitBooked` from
/// [firstOffset]'s day to [lastOffset]'s visits exactly the entries its
/// `entriesBetween` shows that are booked on one of the set, each once,
/// and that a visit answering true ends it there.
void expectBookedVisits(
  CalendarEntryIndex<String> index,
  int firstOffset,
  int lastOffset,
  String after,
) {
  final first = day(firstOffset);
  final last = day(lastOffset);
  for (final resources in resourceSets) {
    final reason = "after $after, $resources";
    final visited = <CalendarEntry<String>>[];
    final stopped = index.visitBooked(resources, first, last, (entry) {
      visited.add(entry);
      return false;
    });
    expect(stopped, isFalse, reason: reason);
    final shown = <CalendarEntry<String>>[
      for (final shown in index.entriesBetween(first, last))
        if (shown.entry.resources.any(resources.contains)) shown.entry,
    ];
    int byId(CalendarEntry<String> a, CalendarEntry<String> b) {
      return a.id!.compareTo(b.id!);
    }

    expect(visited..sort(byId), shown..sort(byId), reason: reason);
    if (shown.isEmpty) {
      continue;
    }
    var calls = 0;
    final found = index.visitBooked(resources, first, last, (entry) {
      calls++;
      return true;
    });
    expect((found, calls), (true, 1), reason: reason);
  }
}

/// The ids filed under [dayOffset]'s day, in order.
List<String> idsOn(CalendarEntryIndex<String> index, int dayOffset) {
  return <String>[
    for (final entry in index.storedOn(day(dayOffset))) entry.id!,
  ];
}

/// The [CalendarDates.dayNumber] of the date [year]-[month]-[dayOfMonth].
int dateDay(int year, int month, int dayOfMonth) {
  return CalendarDates.dayNumber(DateTime(year, month, dayOfMonth));
}

/// An entry from [start] to [end] booked on [resources].
CalendarEntry<String> spanning(
  String id,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources,
) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: "Task",
    color: const Color(0xFF3060C0),
    payload: "task",
    resources: resources,
  );
}

/// The entry "far", booked on [stylistA] from 09:00 on [first]'s date to
/// 17:00 on [last]'s, 31 December 9999 when none is given.
CalendarEntry<String> far(DateTime first, [DateTime? last]) {
  final to = last ?? DateTime(9999, 12, 31);
  return spanning(
    "far",
    DateTime(first.year, first.month, first.day, 9),
    DateTime(to.year, to.month, to.day, 17),
    <CalendarResource>{stylistA},
  );
}

/// Those of [days] from [first] to [last], in order.
List<int> daysWithin(List<int> days, int first, int last) {
  return <int>[
    for (final day in days)
      if (day >= first && day <= last) day,
  ];
}

/// Those of [days] under which [index] files the entry [id], in order.
List<int> daysFiling(
  CalendarEntryIndex<String> index,
  String id,
  List<int> days,
) {
  return <int>[
    for (final day in days)
      if (index.storedOn(day).any((entry) {
        return entry.id == id;
      }))
        day,
  ];
}

/// What [call] answers and how far it moves `debugEntryIndexDayLookupCount`.
(T, int) counted<T>(T Function() call) {
  final before = debugEntryIndexDayLookupCount;
  final answer = call();
  return (answer, debugEntryIndexDayLookupCount - before);
}

void main() {
  test("IX1 putAll files entries given in any order under each open day, "
      "in order among those it holds, and files none under a closed "
      "day", () {
    final index = CalendarEntryIndex<String>(opensEveryDay: false);
    index.open(<int>[day(0)]);
    index.put(task("a", 600, 660));
    index.put(task("c", 840, 900));

    index.putAll(<CalendarEntry<String>>[
      task("e", 960, 1020),
      task("b", 720, 780),
      task("d", 900, 960),
      task("z", 540, 600),
      task("x", 600, 660, dayOffset: 1),
    ]);
    expect(idsOn(index, 0), <String>["z", "a", "b", "c", "d", "e"]);
    expect(idsOn(index, 1), isEmpty);
    expect(index.stored("x"), task("x", 600, 660, dayOffset: 1));
  });

  test("IX2 putAll unfiles the entries it replaces, and stores the last of "
      "those sharing an id", () {
    final index = CalendarEntryIndex<String>(opensEveryDay: false);
    index.open(<int>[day(0), day(1)]);
    index.put(task("x", 600, 660));

    final later = task("y", 720, 780, title: "Later");
    index.putAll(<CalendarEntry<String>>[
      task("x", 600, 660, dayOffset: 1),
      task("y", 540, 600),
      later,
    ]);
    expect(idsOn(index, 0), <String>["y"]);
    expect(index.storedOn(day(0)).single, later);
    expect(idsOn(index, 1), <String>["x"]);
  });

  test("IX3 put and putAll show the entry of a pending id that shows "
      "none", () {
    for (final batch in <bool>[false, true]) {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.open(<int>[day(0)]);
      index.lock("p", null);
      final entry = task("p", 600, 660);

      if (batch) {
        index.putAll(<CalendarEntry<String>>[entry]);
      } else {
        index.put(entry);
      }
      expect(index.entriesOn(day(0)), <CalendarShownEntry<String>>[
        CalendarShownEntry<String>(entry, pending: true),
      ], reason: batch ? "putAll" : "put");
    }
  });

  test("IX4 with opensEveryDay, putAll opens the days its entries cover "
      "and closes a day its replacements empty", () {
    final index = CalendarEntryIndex<String>(opensEveryDay: true);
    index.put(task("a", 600, 660));

    index.putAll(<CalendarEntry<String>>[
      task("a", 600, 660, dayOffset: 2),
      task("c", 720, 780, dayOffset: 1),
      task("b", 540, 600, dayOffset: 1),
    ]);
    expect(index.isOpen(day(0)), isFalse);
    expect(idsOn(index, 1), <String>["b", "c"]);
    expect(idsOn(index, 2), <String>["a"]);
  });

  group("IX6 visitBooked answers the shown entries booked on a set of "
      "resources", () {
    test("after each write, open, lock, release, refile and clear, with "
        "and without opensEveryDay, each once across days and resources, "
        "ending at the first visit that answers true", () {
      for (final opensEveryDay in <bool>[false, true]) {
        var index = CalendarEntryIndex<String>(opensEveryDay: opensEveryDay);
        String step(String name) {
          return "$name (opensEveryDay $opensEveryDay)";
        }

        if (!opensEveryDay) {
          index.open(<int>[day(0), day(1), day(2)]);
        }
        index.put(booked("a-only", 600, 660, <CalendarResource>{stylistA}));
        expectBookedVisits(index, 0, 2, step("put"));

        index.putAll(<CalendarEntry<String>>[
          // Over midnight into the next day, on both stylists.
          booked("a-and-b", 1320, 1560, <CalendarResource>{stylistA, stylistB}),
          booked("b-only", 600, 660, <CalendarResource>{
            stylistB,
          }, dayOffset: 1),
          booked("room-a", 600, 660, <CalendarResource>{const Room("a")}),
          booked("none", 600, 660, <CalendarResource>{}),
          CalendarEntry<String>(
            id: "all-day",
            start: DateTime(2026, 4, 22),
            end: DateTime(2026, 4, 24),
            isAllDay: true,
            title: "Away",
            color: const Color(0xFF3060C0),
            payload: "away",
            resources: <CalendarResource>{stylistA},
          ),
        ]);
        expectBookedVisits(index, 0, 2, step("putAll"));
        expectBookedVisits(index, 1, 1, step("putAll"));

        // A replacement booked on other resources leaves its old ones.
        index.putAll(<CalendarEntry<String>>[
          booked("a-only", 600, 660, <CalendarResource>{
            stylistB,
          }, dayOffset: 2),
        ]);
        expectBookedVisits(index, 0, 2, step("putAll replacing"));
        index.put(booked("a-only", 600, 660, <CalendarResource>{stylistA}));
        expectBookedVisits(index, 0, 2, step("put replacing"));

        index.forget("b-only");
        expectBookedVisits(index, 0, 2, step("forget"));

        index.put(
          booked("late", 600, 660, <CalendarResource>{stylistA}, dayOffset: 3),
        );
        index.open(<int>[day(3)]);
        expectBookedVisits(index, 0, 3, step("open"));

        index.lock(
          "a-only",
          booked("a-only", 720, 780, <CalendarResource>{
            stylistA,
            stylistB,
          }, dayOffset: 1),
        );
        expectBookedVisits(index, 0, 3, step("lock with an entry"));
        expectBookedVisits(index, 0, 0, step("lock with an entry"));
        index.lock("room-a", null);
        index.put(
          booked("room-a", 600, 660, <CalendarResource>{
            stylistA,
          }, dayOffset: 2),
        );
        expectBookedVisits(index, 0, 3, step("lock showing the stored"));

        index.release("a-only");
        expectBookedVisits(index, 0, 3, step("release"));

        index = index.refiled((entry) {
          return entry;
        }, days: opensEveryDay ? null : <int>[day(0), day(1), day(2)]);
        expectBookedVisits(index, 0, 3, step("refiled"));

        index.clear();
        expect(
          index.visitBooked(<CalendarResource>{stylistA}, day(0), day(3), (
            entry,
          ) {
            fail("The cleared index visited $entry");
          }),
          isFalse,
        );
      }
    });

    test("with and without opensEveryDay, a read from a day the index has "
        "not opened visits each entry it shows from a later open day, "
        "across a day it has not opened", () {
      for (final opensEveryDay in <bool>[false, true]) {
        final index = CalendarEntryIndex<String>(opensEveryDay: opensEveryDay);
        final step = "opensEveryDay $opensEveryDay";
        if (!opensEveryDay) {
          index.open(<int>[day(0), day(2)]);
        }
        index.putAll(<CalendarEntry<String>>[
          // From 23:00 on the day before day 0 to 01:00 on day 0.
          booked("from-unopened", 1380, 1500, <CalendarResource>{
            stylistA,
          }, dayOffset: -1),
          // From 23:00 two days before day 0 to 01:00 on day 2.
          booked("across", 1380, 5820, <CalendarResource>{
            stylistA,
            stylistB,
          }, dayOffset: -2),
          // From 22:00 on day 1 to 02:00 on day 2.
          booked("after-gap", 1320, 1560, <CalendarResource>{
            stylistB,
          }, dayOffset: 1),
          booked("inside", 600, 660, <CalendarResource>{stylistA}),
        ]);
        // Setup sanity: without opensEveryDay the reads start on days the
        // index has not opened, and it shows every entry from day 0 or 2.
        expect(index.isOpen(day(-1)), opensEveryDay, reason: step);
        expect(index.isOpen(day(1)), opensEveryDay, reason: step);
        expect(
          <String>[
            for (final shown in index.entriesBetween(day(-1), day(2)))
              shown.entry.id!,
          ]..sort(),
          <String>["across", "after-gap", "from-unopened", "inside"],
          reason: step,
        );
        expectBookedVisits(index, -1, 2, step);
        expectBookedVisits(index, -2, 2, step);
        expectBookedVisits(index, 1, 2, step);
        expectBookedVisits(index, -1, 0, step);
      }
    });

    test("examines an entry through its resource's heads lists, building "
        "no day of its own per entry", () {
      final body = classBody(
        File("lib/scheduling/store/calendar_store.dart").readAsStringSync(),
        "CalendarEntryIndex",
      );
      final at = body.indexOf("  bool visitBooked(");
      // Setup sanity: the scan reads the method's heads-list read and its
      // pending loop's test of a filing's days.
      expect(at, isNot(-1));
      // A checkout may end its lines with CRLF.
      final method = body.substring(
        at,
        body.indexOf(RegExp(r"\r?\n  }\r?\n"), at),
      );
      expect(method, contains("filed.firstDay"));
      expect(method, contains("_headsByResource"));
      for (final dayOfEntry in <String>[
        "_firstDayOf",
        "_lastDayOf",
        "dayNumber(",
        "DateTime(",
        "lastDayNumberOf(",
      ]) {
        expect(method, isNot(contains(dayOfEntry)), reason: dayOfEntry);
      }
    });

    test("builds no list or set of the resources it reads", () {
      final body = classBody(
        File("lib/scheduling/store/calendar_store.dart").readAsStringSync(),
        "CalendarEntryIndex",
      );
      final at = body.indexOf("  bool visitBooked(");
      // Setup sanity: the scan reads the method, which reads the resources.
      expect(at, isNot(-1));
      final method = body.substring(
        at,
        body.indexOf(RegExp(r"\r?\n  }\r?\n"), at),
      );
      expect(method, contains("in resources"));
      final collection = RegExp(
        r"\b(?:List|Set)\b|\.(?:of|from|toList|toSet)\(|<\w+>\s*[\[{]",
      );
      // Setup sanity: the pattern finds each way to build one.
      for (final built in <String>[
        "List<CalendarResource>.of(resources, growable: false)",
        "Set<CalendarResource>.from(resources)",
        "resources.toList()",
        "resources.toSet()",
        "<CalendarResource>[...resources]",
        "<CalendarResource>{...resources}",
      ]) {
        expect(collection.hasMatch(built), isTrue, reason: built);
      }
      // The body, past the parameters, which name the resources' type.
      final code = method.substring(method.indexOf("{"));
      expect(
        <String>[
          for (final match in collection.allMatches(code)) match.group(0)!,
        ],
        isEmpty,
      );
    });
  });

  test("IX5 a pending id locked with no entry shows the stored entry as "
      "put and forget change it; one locked with an entry keeps it", () {
    final index = CalendarEntryIndex<String>(opensEveryDay: false);
    index.open(<int>[day(0), day(1)]);
    index.put(task("a", 600, 660));
    index.lock("a", null);

    final moved = task("a", 600, 660, dayOffset: 1);
    index.put(moved);
    expect(index.entriesOn(day(1)), <CalendarShownEntry<String>>[
      CalendarShownEntry<String>(moved, pending: true),
    ]);
    index.forget("a");
    expect(index.entriesOn(day(1)), isEmpty);

    index.release("a");
    final requested = task("a", 720, 780);
    index.lock("a", requested);
    index.put(moved);
    expect(index.entriesOn(day(0)), <CalendarShownEntry<String>>[
      CalendarShownEntry<String>(requested, pending: true),
    ]);

    index.lock("b", null);
    index.clear();
    index.open(<int>[day(0)]);
    final kept = task("b", 720, 780);
    index.lock("b", kept);
    index.put(task("b", 600, 660));
    expect(index.entriesOn(day(0)), <CalendarShownEntry<String>>[
      CalendarShownEntry<String>(kept, pending: true),
    ]);
  });

  test("IX7 an index tracking series answers the stored ids of each "
      "series' occurrences through addIfAbsent, put and putAll, drops one "
      "at forget, at a put of its id with no key and at clear, and keeps "
      "them through refiled; one not tracking answers none", () {
    /// [task] as the occurrence of [series] on the day [offset] days after
    /// 21 April 2026.
    CalendarEntry<String> occurrence(String series, int offset) {
      final key = CalendarOccurrenceKey(
        seriesId: series,
        date: DateTime(2026, 4, 21 + offset),
      );
      return task(
        key.entryId,
        600,
        660,
        dayOffset: offset,
      ).copyWith(occurrenceKey: key);
    }

    final index = CalendarEntryIndex<String>(
      opensEveryDay: false,
      tracksSeries: true,
    );
    index.open(<int>[day(0), day(1), day(2)]);
    final first = occurrence("standup", 0);
    final second = occurrence("standup", 1);
    final third = occurrence("standup", 2);
    final retro = occurrence("retro", 0);
    expect(index.addIfAbsent(first), isTrue);
    index.put(second);
    index.putAll(<CalendarEntry<String>>[third, retro, task("plain", 0, 60)]);
    expect(index.occurrenceIdsOf("standup"), <String>{
      first.id!,
      second.id!,
      third.id!,
    });
    expect(index.occurrenceIdsOf("retro"), <String>{retro.id!});
    expect(index.occurrenceIdsOf("plain"), isEmpty);
    expect(() {
      index.occurrenceIdsOf("standup").add("x");
    }, throwsUnsupportedError);

    // Refiled under a clock that keeps the times, the ids stay tracked.
    final next = index.refiled((entry) {
      return entry;
    });
    expect(next.tracksSeries, isTrue);
    expect(next.occurrenceIdsOf("standup"), hasLength(3));
    expect(next.occurrenceIdsOf("retro"), <String>{retro.id!});

    index.forget(first.id!);
    expect(index.occurrenceIdsOf("standup"), <String>{
      second.id!,
      third.id!,
    });
    // A put of the id with no key stores a plain entry, no occurrence.
    index.put(task(second.id!, 600, 660, dayOffset: 1));
    expect(index.occurrenceIdsOf("standup"), <String>{third.id!});
    // A putAll replacing an occurrence with another series' moves its id.
    index.putAll(<CalendarEntry<String>>[
      task(third.id!, 600, 660, dayOffset: 2).copyWith(
        occurrenceKey: CalendarOccurrenceKey(
          seriesId: "other",
          date: DateTime(2026, 4, 23),
        ),
      ),
    ]);
    expect(index.occurrenceIdsOf("standup"), isEmpty);
    expect(index.occurrenceIdsOf("other"), <String>{third.id!});
    index.clear();
    expect(index.occurrenceIdsOf("retro"), isEmpty);
    expect(index.occurrenceIdsOf("other"), isEmpty);

    final untracked = CalendarEntryIndex<String>(opensEveryDay: true);
    expect(untracked.tracksSeries, isFalse);
    untracked.put(first);
    untracked.addIfAbsent(retro);
    expect(untracked.occurrenceIdsOf("standup"), isEmpty);
    expect(untracked.occurrenceIdsOf("retro"), isEmpty);
    expect(
      untracked.refiled((entry) {
        return entry;
      }).occurrenceIdsOf("standup"),
      isEmpty,
    );
  });

  group("IX8 without opensEveryDay, an entry running to 31 December 9999 "
      "is filed under the open days it covers and no other, at a cost of "
      "the days the index holds open rather than of the entry's days", () {
    // Five open days in a row, and seven far apart, from 1 January of year
    // 1 to 1 January 10000.
    final layouts = <String, List<int>>{
      "a few open days": <int>[
        for (var date = 20; date <= 24; date++) dateDay(2026, 4, date),
      ],
      "open days far apart": <int>[
        dateDay(1, 1, 1),
        dateDay(2026, 4, 20),
        dateDay(2026, 4, 21),
        dateDay(2026, 4, 22),
        dateDay(5000, 6, 15),
        dateDay(9999, 12, 31),
        dateDay(10000, 1, 1),
      ],
    };
    final farApart = layouts["open days far apart"]!;
    // The offsets from 21 April 2026 of the first and the last day of the
    // layouts, between which each booked read runs, and of 15 June 5000.
    final firstOffset = dateDay(1, 1, 1) - day(0);
    final lastOffset = dateDay(10000, 1, 1) - day(0);
    final midOffset = dateDay(5000, 6, 15) - day(0);
    // "before" is filed after "late", so the filings of stylistA hold their
    // days out of order.
    final others = <CalendarEntry<String>>[
      spanning(
        "early",
        DateTime(2026, 4, 22, 8),
        DateTime(2026, 4, 22, 8, 30),
        <CalendarResource>{stylistB},
      ),
      spanning(
        "late",
        DateTime(2026, 4, 22, 10),
        DateTime(2026, 4, 22, 10, 30),
        <CalendarResource>{stylistA},
      ),
      spanning(
        "before",
        DateTime(2026, 4, 20, 8),
        DateTime(2026, 4, 20, 9),
        <CalendarResource>{stylistA},
      ),
      spanning(
        "mid",
        DateTime(5000, 6, 15, 8),
        DateTime(5000, 6, 15, 9),
        <CalendarResource>{stylistA},
      ),
    ];

    test("put, putAll and forget file, move and unfile it under exactly "
        "those days, in order among the entries there and with booked "
        "filings to match, each walk looking up no more days than the "
        "index holds open", () {
      for (final MapEntry(key: layout, value: open) in layouts.entries) {
        final index = CalendarEntryIndex<String>(opensEveryDay: false);
        index.open(open);
        index.putAll(others);

        var step = "put, $layout";
        var lookups = counted(() {
          index.put(far(DateTime(2026, 4, 22)));
        }).$2;
        expect(
          daysFiling(index, "far", open),
          daysWithin(open, dateDay(2026, 4, 22), dateDay(9999, 12, 31)),
          reason: step,
        );
        expect(idsOn(index, 1), <String>["early", "far", "late"], reason: step);
        // A put, or a putAll of one entry, walks the open days once to
        // unfile the entry and once to file it.
        expect(lookups, lessThanOrEqualTo(2 * open.length), reason: step);
        expectBookedVisits(index, firstOffset, lastOffset, step);

        step = "put moving it, $layout";
        lookups = counted(() {
          index.put(far(DateTime(2026, 4, 23)));
        }).$2;
        expect(
          daysFiling(index, "far", open),
          daysWithin(open, dateDay(2026, 4, 23), dateDay(9999, 12, 31)),
          reason: step,
        );
        expect(idsOn(index, 1), <String>["early", "late"], reason: step);
        expect(lookups, lessThanOrEqualTo(2 * open.length), reason: step);
        expectBookedVisits(index, firstOffset, lastOffset, step);

        step = "putAll moving it, $layout";
        lookups = counted(() {
          index.putAll(<CalendarEntry<String>>[
            far(DateTime(2026, 4, 21), DateTime(5000, 6, 15)),
          ]);
        }).$2;
        expect(
          daysFiling(index, "far", open),
          daysWithin(open, dateDay(2026, 4, 21), dateDay(5000, 6, 15)),
          reason: step,
        );
        expect(idsOn(index, 1), <String>["far", "early", "late"], reason: step);
        if (open.contains(dateDay(5000, 6, 15))) {
          expect(idsOn(index, midOffset), <String>["far", "mid"], reason: step);
        }
        expect(lookups, lessThanOrEqualTo(2 * open.length), reason: step);
        expectBookedVisits(index, firstOffset, lastOffset, step);

        step = "forget, $layout";
        lookups = counted(() {
          index.forget("far");
        }).$2;
        expect(daysFiling(index, "far", open), isEmpty, reason: step);
        expect(lookups, lessThanOrEqualTo(open.length), reason: step);
        expectBookedVisits(index, firstOffset, lastOffset, step);
      }
    });

    test("a refile opening days far apart files it under those it covers, "
        "looking up no more days per stored entry than it opens", () {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.putAll(<CalendarEntry<String>>[
        ...others,
        far(DateTime(2026, 4, 22)),
      ]);

      final (next, lookups) = counted(() {
        return index.refiled((entry) {
          return entry;
        }, days: farApart);
      });
      expect(
        daysFiling(next, "far", farApart),
        daysWithin(farApart, dateDay(2026, 4, 22), dateDay(9999, 12, 31)),
      );
      expect(idsOn(next, 1), <String>["early", "far", "late"]);
      expect(idsOn(next, midOffset), <String>["far", "mid"]);
      // The refile opens its days through the spans, stepping through no
      // day.
      expect(lookups, lessThanOrEqualTo((others.length + 1) * farApart.length));
      expectBookedVisits(next, firstOffset, lastOffset, "refiled");
    });

    test("entriesBetween and visitBooked from year 1 to 10000 look up no "
        "more days than the index holds open, nor than each resource read "
        "has filings on", () {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.open(farApart);
      index.putAll(<CalendarEntry<String>>[
        ...others,
        far(DateTime(2026, 4, 22)),
      ]);
      final first = dateDay(1, 1, 1);
      final last = dateDay(10000, 1, 1);

      final (shown, shownLookups) = counted(() {
        return index.entriesBetween(first, last);
      });
      expect(
        <String>[for (final shown in shown) shown.entry.id!],
        <String>["before", "early", "far", "late", "mid"],
      );
      expect(shownLookups, lessThanOrEqualTo(farApart.length));

      final visited = <String>[];
      final (_, visitLookups) = counted(() {
        return index.visitBooked(
          <CalendarResource>{stylistA, stylistB},
          first,
          last,
          (entry) {
            visited.add(entry.id!);
            return false;
          },
        );
      });
      expect(visited..sort(), <String>[
        "before",
        "early",
        "far",
        "late",
        "mid",
      ]);
      // Each resource read walks the days it has filings on once.
      expect(visitLookups, lessThanOrEqualTo(2 * farApart.length));
    });
  });

  test("IX9 visitEntries visits each entry shown over a range once, an "
      "entry filed under three open days included, a pending move's "
      "requested entry in place of its stored one, whatever the resources, "
      "none outside the range, stopping at the first visit answering true, "
      "and counts each filing it examines", () {
    final index = CalendarEntryIndex<String>(opensEveryDay: false);
    index.open(<int>[day(0), day(1), day(2), day(3)]);
    index.putAll(<CalendarEntry<String>>[
      // From 22:00 on day 0 to 02:00 on day 2, filed under three days.
      booked("long", 1320, 1320 + 1680, <CalendarResource>{stylistA}),
      booked("onB", 600, 660, <CalendarResource>{stylistB}, dayOffset: 1),
      booked("nobody", 600, 660, <CalendarResource>{}, dayOffset: 2),
      booked("moved", 600, 660, <CalendarResource>{stylistA}, dayOffset: 1),
      booked("outside", 600, 660, <CalendarResource>{stylistA}, dayOffset: 3),
    ]);
    final requested = booked(
      "moved",
      720,
      780,
      <CalendarResource>{const Room("a")},
      dayOffset: 2,
    );
    index.lock("moved", requested);
    // Setup sanity: "long" is filed under three open days.
    expect(
      daysFiling(index, "long", <int>[day(0), day(1), day(2), day(3)]),
      <int>[day(0), day(1), day(2)],
    );

    final visited = <CalendarEntry<String>>[];
    final visits = debugBookedEntryVisitCount;
    final stopped = index.visitEntries(day(0), day(2), (entry) {
      visited.add(entry);
      return false;
    });
    expect(stopped, isFalse);
    expect(
      <String>[for (final entry in visited) entry.id!]..sort(),
      <String>["long", "moved", "nobody", "onB"],
    );
    expect(
      visited.singleWhere((entry) {
        return entry.id == "moved";
      }),
      requested,
    );
    // Day 0 files "long"; day 1 heads "moved" and "onB"; day 2 heads
    // "nobody"; then the pending list's one entry.
    expect(debugBookedEntryVisitCount - visits, 5);

    var calls = 0;
    final found = index.visitEntries(day(0), day(2), (entry) {
      calls++;
      return true;
    });
    expect((found, calls), (true, 1));
  });

  test("IX10 without opensEveryDay, open files the entries covering the days "
      "it opens, under each resource in the order the index stored them, "
      "and examines as much over 10,000 entries reaching none of those days "
      "as over 100", () {
    // The ids [index] visits booked on stylist A from [firstOffset]'s day
    // to [lastOffset]'s, in order.
    List<String> visitedOnA(
      CalendarEntryIndex<String> index,
      int firstOffset,
      int lastOffset,
    ) {
      final visited = <String>[];
      index.visitBooked(
        <CalendarResource>{stylistA},
        day(firstOffset),
        day(lastOffset),
        (entry) {
          visited.add(entry.id!);
          return false;
        },
      );
      return visited;
    }

    final index = CalendarEntryIndex<String>(opensEveryDay: false);
    index.open(<int>[
      for (var offset = -31; offset <= 31; offset++)
        if (offset != 0) day(offset),
    ]);
    final on = booked("on", 600, 660, <CalendarResource>{stylistA});
    final long = spanning(
      "long",
      DateTime(2026, 4, 21 - 30, 9),
      DateTime(2026, 4, 21 + 30, 17),
      <CalendarResource>{stylistA},
    );
    index.putAll(<CalendarEntry<String>>[
      on,
      long,
      // From 22:00 on the day before day 0 to 01:00 on day 0.
      booked("before", 1320, 1500, <CalendarResource>{stylistA}, dayOffset: -1),
      booked("onB", 720, 780, <CalendarResource>{stylistB}),
      booked("apart", 600, 660, <CalendarResource>{stylistA}, dayOffset: 5),
    ]);
    // A put stores its entry last, and a putAll over a held id keeps its
    // place: the stored order becomes on, before, onB, apart, long.
    index.put(long.copyWith(title: "Long"));
    index.putAll(<CalendarEntry<String>>[on.copyWith(title: "On")]);
    // Setup sanity: day 0 is not open and holds nothing.
    expect(index.isOpen(day(0)), isFalse);

    index.open(<int>[day(0)]);
    expect(idsOn(index, 0), <String>["long", "before", "on", "onB"]);
    expect(visitedOnA(index, 0, 0), <String>["on", "before", "long"]);
    expect(visitedOnA(index, -1, 1), <String>["before", "long", "on"]);

    // Each holds the same entries of 2, 9 and 40 days, which end before
    // day 0 or start after it, and one-hour entries on the days around
    // it, alternately on stylist A and B.
    int examinedOpening(int count) {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.putAll(<CalendarEntry<String>>[
        spanning(
          "two",
          DateTime(2026, 4, 21 - 3, 9),
          DateTime(2026, 4, 21 - 2, 17),
          <CalendarResource>{stylistA},
        ),
        spanning(
          "nine",
          DateTime(2026, 4, 21 + 2, 9),
          DateTime(2026, 4, 21 + 10, 17),
          <CalendarResource>{stylistB},
        ),
        spanning(
          "forty",
          DateTime(2026, 4, 21 - 45, 9),
          DateTime(2026, 4, 21 - 6, 17),
          <CalendarResource>{stylistA},
        ),
        for (var i = 0; i < count - 3; i++)
          booked("hour-$i", 600, 660, <CalendarResource>{
            i.isEven ? stylistA : stylistB,
          }, dayOffset: i.isEven ? -1 - (i ~/ 2) % 200 : 1 + (i ~/ 2) % 200),
      ]);
      final before = debugEntryIndexOpenExamineCount;
      index.open(<int>[day(0)]);
      final examined = debugEntryIndexOpenExamineCount - before;
      // Setup sanity: day 0 opens, and no entry reaches it.
      expect(index.isOpen(day(0)), isTrue);
      expect(index.storedOn(day(0)), isEmpty);
      return examined;
    }

    expect(examinedOpening(10000), examinedOpening(100));
  });

  group("IX11 a read examines each entry once, the whole list of the first "
      "day it reads and the heads of each later day, in the order a read "
      "of every filing visits", () {
    /// The ids [index]'s `visitBooked` of stylist A from [firstOffset]'s
    /// day to [lastOffset]'s visits, in order, and the filings it examines.
    (List<String>, int) bookedOnA(
      CalendarEntryIndex<String> index,
      int firstOffset,
      int lastOffset,
    ) {
      final visited = <String>[];
      final before = debugBookedEntryVisitCount;
      index.visitBooked(
        <CalendarResource>{stylistA},
        day(firstOffset),
        day(lastOffset),
        (entry) {
          visited.add(entry.id!);
          return false;
        },
      );
      return (visited, debugBookedEntryVisitCount - before);
    }

    /// The ids [index]'s `visitEntries` from [firstOffset]'s day to
    /// [lastOffset]'s visits, in order, and the filings it examines.
    (List<String>, int) everyEntry(
      CalendarEntryIndex<String> index,
      int firstOffset,
      int lastOffset,
    ) {
      final visited = <String>[];
      final before = debugBookedEntryVisitCount;
      index.visitEntries(day(firstOffset), day(lastOffset), (entry) {
        visited.add(entry.id!);
        return false;
      });
      return (visited, debugBookedEntryVisitCount - before);
    }

    /// Expects [read] to have visited [ids], in order, examining
    /// [examined] filings.
    void expectRead(
      (List<String>, int) read,
      List<String> ids,
      int examined, {
      String? reason,
    }) {
      expect(read.$1, ids, reason: reason);
      expect(read.$2, examined, reason: reason);
    }

    final z = booked("z", 600, 660, <CalendarResource>{stylistA});
    // From 22:00 on day 0 to 10:00 on day 5.
    final a = booked("a", 1320, 5 * 1440 + 600, <CalendarResource>{stylistA});
    final b = booked("b", 600, 660, <CalendarResource>{stylistA}, dayOffset: 3);
    final c = booked("c", 720, 780, <CalendarResource>{stylistA}, dayOffset: 3);

    test("through put and forget, whose swap moves a head, with and without "
        "opensEveryDay", () {
      for (final opensEveryDay in <bool>[false, true]) {
        final reason = "opensEveryDay $opensEveryDay";
        final index = CalendarEntryIndex<String>(opensEveryDay: opensEveryDay);
        if (!opensEveryDay) {
          index.open(<int>[
            for (var offset = 0; offset <= 5; offset++) day(offset),
          ]);
        }
        index.put(z);
        index.put(a);
        index.put(b);
        index.put(c);
        // A read of every filing examines z and a on day 0, a on days 1,
        // 2, 4 and 5, and a, b and c on day 3: 9.
        expectRead(
          bookedOnA(index, 0, 5),
          <String>["z", "a", "b", "c"],
          4,
          reason: reason,
        );
        expectRead(
          everyEntry(index, 0, 5),
          <String>["z", "a", "b", "c"],
          4,
          reason: reason,
        );
        expectRead(
          bookedOnA(index, 2, 5),
          <String>["a", "b", "c"],
          3,
          reason: reason,
        );
        expectRead(
          everyEntry(index, 2, 5),
          <String>["a", "b", "c"],
          3,
          reason: reason,
        );

        // The swap moves c into a's place under stylist A on day 3: [c, b].
        index.forget("a");
        expect(bookedOnA(index, 0, 5).$1, <String>[
          "z",
          "c",
          "b",
        ], reason: reason);
        expect(everyEntry(index, 0, 5).$1, <String>[
          "z",
          "b",
          "c",
        ], reason: reason);
      }
    });

    test("through an open of days out of order, two of them covering an "
        "entry before its head", () {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.open(<int>[day(3), day(4), day(5)]);
      index.put(
        booked("y", 600, 660, <CalendarResource>{stylistA}, dayOffset: -2),
      );
      index.put(a);
      index.put(b);
      index.put(c);
      index.open(<int>[day(1), day(-2), day(0)]);
      // Setup sanity: a is filed under day 0 now.
      expect(idsOn(index, 0), <String>["a"]);
      expectRead(bookedOnA(index, -2, 5), <String>["y", "a", "b", "c"], 4);
      expectRead(bookedOnA(index, 0, 5), <String>["a", "b", "c"], 3);
      expectRead(bookedOnA(index, 1, 5), <String>["a", "b", "c"], 3);
      expectRead(everyEntry(index, -2, 5), <String>["y", "a", "b", "c"], 4);
    });

    test("through a putAll whose swap moves a head among others of its "
        "resource's day, filing new heads under one day out of order", () {
      final index = CalendarEntryIndex<String>(opensEveryDay: false);
      index.open(<int>[
        for (var offset = 0; offset <= 5; offset++) day(offset),
      ]);
      index.put(a);
      index.put(b);
      index.put(c);
      index.put(
        booked("d", 840, 900, <CalendarResource>{stylistA}, dayOffset: 3),
      );
      // a leaves day 3, so d moves into its place: [d, b, c], then f and e
      // are filed after them.
      index.putAll(<CalendarEntry<String>>[
        booked("a", 600, 660, <CalendarResource>{stylistA}, dayOffset: 1),
        booked("f", 1080, 1140, <CalendarResource>{stylistA}, dayOffset: 3),
        booked("e", 960, 1020, <CalendarResource>{stylistA}, dayOffset: 3),
      ]);
      expect(bookedOnA(index, 0, 5).$1, <String>["a", "d", "b", "c", "f", "e"]);
      expect(everyEntry(index, 0, 5).$1, <String>[
        "a",
        "b",
        "c",
        "d",
        "e",
        "f",
      ]);
    });
  });
}
